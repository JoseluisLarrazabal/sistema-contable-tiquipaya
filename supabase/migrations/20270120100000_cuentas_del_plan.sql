-- CTB-10: agregar cuentas a un plan en uso, renombrarlas y apagarlas (docs/plan-cuentas.md).
-- guardar_cuenta sigue igual (crea o edita): la usan la importación a mano, las pruebas y la demo. Agregar desde la pantalla va por agregar_cuenta.

-- Quién usa hoy una cuenta, por su código (cajas, reglas, deudas, inventario y arqueo guardan el código, no el id). null = nadie.
-- De las reglas cuentan la que rige y las programadas, de conceptos activos; del inventario, además, el que todavía tiene existencias.
create function app.cuenta_usos(p_org uuid, p_codigo text) returns text
language sql stable set search_path = ''
as $$
  select string_agg(u.uso, ', ' order by u.uso) from (
    select case k.tipo when 'banco' then 'la cuenta de banco «' else 'la caja «' end || k.nombre || '»' as uso
    from app.caja k where k.org_id = p_org and k.cuenta_codigo = p_codigo
    union
    select 'las cuentas por ' || d.tipo || ' (está marcada en Cuentas de deudas)'
    from app.cuenta_deuda d where d.org_id = p_org and d.cuenta_codigo = p_codigo
    union
    select case c.naturaleza when 'ahorro' then 'el ahorro (concepto «' || c.nombre || '»)' else 'la regla contable del concepto «' || c.nombre || '»' end
    from app.regla_contable r
    join app.concepto c on c.org_id = r.org_id and c.id = r.concepto_id and c.activo
    join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.cuenta_codigo = p_codigo
    where r.org_id = p_org and r.reemplazada_en is null
      and not exists (select 1 from app.regla_contable q
                      where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.moneda is not distinct from r.moneda
                        and q.reemplazada_en is null and q.vigente_desde > r.vigente_desde and q.vigente_desde <= app.hoy(p_org))
    union
    select 'el inventario de «' || c.nombre || '»'
    from app.existencia e join app.concepto c on c.org_id = e.org_id and c.id = e.concepto_id
    where e.org_id = p_org and e.cuenta_codigo = p_codigo and (c.activo or e.cantidad > 0)
    union
    select 'el arqueo de caja (faltantes y sobrantes)'
    from (select 1) x left join app.cierre_config f on f.org_id = p_org
    where p_codigo in (coalesce(f.cuenta_faltante, '6410101'), coalesce(f.cuenta_sobrante, '4310103'))
    union
    -- Una operación sin asiento se contabiliza con la regla de SU fecha (la misma elección que app.generar_asiento), aunque ya haya otra versión.
    select 'una operación que espera asiento (concepto «' || c.nombre || '»)'
    from app.operacion_pendiente o
    join app.operacion_linea ol on ol.org_id = o.org_id and ol.operacion_id = o.id
    join app.concepto c on c.org_id = o.org_id and c.id = ol.concepto_id
    join lateral (select r.id from app.regla_contable r
                  where r.org_id = o.org_id and r.concepto_id = ol.concepto_id and r.sentido = o.sentido and r.reemplazada_en is null
                    and (r.moneda is null or r.moneda = o.moneda) and r.vigente_desde <= o.fecha
                  order by (r.moneda is not null) desc, r.vigente_desde desc limit 1) r on true
    join app.regla_linea l on l.org_id = o.org_id and l.regla_id = r.id and l.cuenta_codigo = p_codigo
    where o.org_id = p_org and o.revierte_a is null
    union
    select 'una operación que espera asiento (retención)'
    from app.operacion_pendiente o
    join app.operacion_retencion t on t.org_id = o.org_id and t.operacion_id = o.id and t.cuenta_codigo = p_codigo
    where o.org_id = p_org and o.revierte_a is null
    union
    -- No hay un cierre de la carga de saldos: mientras una siga en pie, la próxima exige la misma cuenta puente.
    select 'la carga de saldos de apertura (es su cuenta puente)'
    from app.apertura a
    where a.org_id = p_org and a.puente_codigo = p_codigo
      and not exists (select 1 from app.apertura_anulacion x where x.org_id = a.org_id and x.apertura_id = a.id)
  ) u
$$;
revoke execute on function app.cuenta_usos(uuid, text) from public, anon, authenticated;

-- app.cuenta_reservada compara el rubro por prefijo: en un grupo, «Disponibilidades» reservaría todo lo que cuelga.
create function app.rubro_de_grupo(p_imputable boolean, p_rubro text) returns void
language plpgsql set search_path = ''
as $$
begin
  if not p_imputable and lower(btrim(p_rubro)) = 'disponibilidades' then
    raise exception 'un grupo no lleva el rubro «Disponibilidades»: es el de cajas y bancos, y el asiento manual dejaría de ofrecer todas las cuentas de dentro. Ponlo en cada cuenta que recibe movimientos.'
      using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.rubro_de_grupo(boolean, text) from public, anon, authenticated;

-- Igual que guardar_cuenta, pero un código repetido se rechaza en vez de editar la cuenta que ya está.
create function public.agregar_cuenta(
  p_plan_id uuid, p_codigo text, p_nombre text, p_naturaleza text, p_clase text, p_imputable boolean,
  p_requiere_auxiliar boolean, p_moneda text, p_rubro_eeff text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.cuenta;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan(p_plan_id); -- serializa dos altas del mismo código
  select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = p_plan_id and c.codigo = p_codigo;
  if found then
    raise exception 'ya existe la cuenta %, %', v_c.codigo, v_c.nombre ||
      case when v_c.activa then '' else ' (está apagada: se puede volver a encender)' end using errcode = 'P0001';
  end if;
  perform app.rubro_de_grupo(p_imputable, p_rubro_eeff);
  return public.guardar_cuenta(p_plan_id, p_codigo, p_nombre, p_naturaleza, p_clase, p_imputable, p_requiere_auxiliar, p_moneda, p_rubro_eeff);
end $$;

-- Solo nombre y rubro de EEFF: lo demás de una cuenta no cambia.
create function public.renombrar_cuenta(p_cuenta_id uuid, p_nombre text, p_rubro_eeff text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if coalesce(btrim(p_nombre), '') = '' then
    raise exception 'la cuenta necesita un nombre' using errcode = 'P0001';
  end if;
  select c.plan_id into v_plan_id from app.cuenta c where c.id = p_cuenta_id and c.org_id = v_org;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  perform app.bloquear_plan(v_plan_id);
  perform app.rubro_de_grupo((select c.imputable from app.cuenta c where c.id = p_cuenta_id and c.org_id = v_org), p_rubro_eeff);
  update app.cuenta set nombre = btrim(p_nombre), rubro_eeff = nullif(btrim(p_rubro_eeff), '') where id = p_cuenta_id and org_id = v_org;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
end $$;

-- Última versión: 20261211150000_plan_cuentas.sql. Apagar una cuenta de un plan en uso (vigente o futuro) se rechaza si alguien la usa o
-- si tiene saldo. El candado exclusivo del plan espera a los asientos en curso (lo toman compartido).
create or replace function public.cambiar_estado_cuenta(p_cuenta_id uuid, p_activa boolean, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan_id uuid;
  v_c app.cuenta;
  v_usos text;
  v_bs numeric;
  v_usd numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_activa is null or coalesce(btrim(p_motivo), '') = '' then
    raise exception 'el cambio de estado requiere estado y motivo' using errcode = 'P0001';
  end if;
  select c.plan_id into v_plan_id from app.cuenta c where c.id = p_cuenta_id and c.org_id = v_org;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  perform app.bloquear_plan(v_plan_id);
  -- Releída con el plan bloqueado: pudo reemplazarse por una importación mientras esperaba.
  select * into v_c from app.cuenta c where c.id = p_cuenta_id and c.org_id = v_org for update;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if v_c.activa = p_activa then
    return;
  end if;
  if not p_activa and exists (
       select 1 from app.plan_cuentas p where p.id = v_plan_id and p.vigente_desde is not null
         and not exists (select 1 from app.plan_cuentas q
                         where q.org_id = p.org_id and q.vigente_desde > p.vigente_desde and q.vigente_desde <= app.hoy(v_org))) then
    v_usos := app.cuenta_usos(v_org, v_c.codigo);
    if v_usos is not null then
      raise exception 'no se puede apagar la cuenta %: la usa %', v_c.codigo, v_usos using errcode = 'P0001';
    end if;
    -- El saldo se junta por código, entre versiones del plan: así lo muestran los estados.
    select coalesce(sum(l.debe - l.haber), 0), coalesce(sum(case when l.debe > 0 then l.importe_me else -l.importe_me end), 0)
      into v_bs, v_usd
    from app.cuenta c join app.asiento_linea l on l.org_id = c.org_id and l.cuenta_id = c.id
    where c.org_id = v_org and c.codigo = v_c.codigo;
    if v_bs <> 0 or (v_c.moneda = 'USD' and v_usd <> 0) then
      raise exception 'no se puede apagar la cuenta %: tiene saldo de Bs %', v_c.codigo,
        translate(to_char(v_bs, 'FM999,999,999,999,990.00'), ',.', '.,')
        || case when v_c.moneda = 'USD' then ' ($us ' || translate(to_char(v_usd, 'FM999,999,999,999,990.00'), ',.', '.,') || ')' else '' end
        using errcode = 'P0001';
    end if;
  end if;
  perform app.fijar_contexto_auditoria(btrim(p_motivo));
  update app.cuenta set activa = p_activa where id = v_c.id;
end $$;

revoke execute on function
  public.agregar_cuenta(uuid, text, text, text, text, boolean, boolean, text, text),
  public.renombrar_cuenta(uuid, text, text)
from public, anon;
grant execute on function
  public.agregar_cuenta(uuid, text, text, text, text, boolean, boolean, text, text),
  public.renombrar_cuenta(uuid, text, text)
to authenticated;

-- Reactivar un concepto no mira su regla: la fila de conceptos dice cuál quedó con una cuenta que ya no sirve.
-- El CLI aplica todas las migraciones en una sesión: otra puede tener un parchar con esta firma, así que se reemplaza y se borra al final.
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de cuentas del plan («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
select pg_temp.parchar('public.estado_configuracion()',
  $a$case when v_b > 0 then v_b || ' sin tarifa vigente' end) || '.' end;$a$,
  $d$case when v_b > 0 then v_b || ' sin tarifa vigente' end) || '.' end;
  select string_agg(distinct k.codigo || ' (cuenta ' || l.cuenta_codigo || ')', ', ') into v_txt
  from app.concepto k
  join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.reemplazada_en is null
  join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.cuenta_codigo is not null
  where k.org_id = v_org and k.activo and v_plan is not null
    and r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                           where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.reemplazada_en is null
                             and q.moneda is not distinct from r.moneda and q.vigente_desde <= v_hoy)
    and not exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = l.cuenta_codigo and u.imputable and u.activa);
  if v_txt is not null then
    aviso := ok;
    detalle := detalle || ' Con una cuenta apagada o que no está en el plan vigente, así que sus operaciones quedan sin asiento: ' || v_txt || '.';
  end if;$d$);
drop function pg_temp.parchar(regprocedure, text, text);
