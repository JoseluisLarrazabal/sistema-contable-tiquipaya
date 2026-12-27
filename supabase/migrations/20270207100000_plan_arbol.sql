-- Módulo «Plan de cuentas», parte 1 (solo lectura, docs/plan-modulo-plan-cuentas.md): el árbol con saldos, las personas de una cuenta y los códigos de un socio.

-- Dónde se usa cada cuenta, en un solo lugar: el árbol pide todas de una vez (p_codigo nulo) y al apagar se pide una con app.cuenta_usos.
-- Reúne lo que cuenta_usos fue sumando en migraciones anteriores: una migración que agregue un uso se hace aquí.
create function app.cuentas_usos(p_org uuid, p_codigo text) returns table (codigo text, uso text)
language sql stable set search_path = '' as $$
  -- Las operaciones sin asiento se recorren una sola vez, y ni eso si ninguna regla ni retención nombra la cuenta pedida.
  with pend as materialized (
    select o.id, o.sentido, o.moneda, o.fecha
    from app.operacion_pendiente o
    where o.org_id = p_org and o.revierte_a is null
      and (p_codigo is null
           or exists (select 1 from app.regla_linea l where l.org_id = p_org and l.cuenta_codigo = p_codigo)
           or exists (select 1 from app.operacion_retencion t where t.org_id = p_org and t.cuenta_codigo = p_codigo)))
  select u.codigo, u.uso from (
    select k.cuenta_codigo as codigo, case k.tipo when 'banco' then 'la cuenta de banco «' else 'la caja «' end || k.nombre || '»' as uso
    from app.caja k where k.org_id = p_org
    union
    select d.cuenta_codigo, 'las cuentas por ' || d.tipo || ' (está marcada en Cuentas de deudas)'
    from app.cuenta_deuda d where d.org_id = p_org
    union
    select l.cuenta_codigo, case c.naturaleza when 'ahorro' then 'el ahorro (concepto «' || c.nombre || '»)' else 'la regla contable del concepto «' || c.nombre || '»' end
    from app.regla_contable r
    join app.concepto c on c.org_id = r.org_id and c.id = r.concepto_id and c.activo
    join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
    where r.org_id = p_org and r.reemplazada_en is null
      and not exists (select 1 from app.regla_contable q
                      where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.moneda is not distinct from r.moneda
                        and q.reemplazada_en is null and q.vigente_desde > r.vigente_desde and q.vigente_desde <= app.hoy(p_org))
    union
    select e.cuenta_codigo, 'el inventario de «' || c.nombre || '»'
    from app.existencia e join app.concepto c on c.org_id = e.org_id and c.id = e.concepto_id
    where e.org_id = p_org and (c.activo or e.cantidad > 0)
    union
    select v.codigo, v.uso from app.org o cross join lateral (values
      (o.traspaso_fondo_debe, 'los traspasos entre fondos'), (o.traspaso_fondo_haber, 'los traspasos entre fondos'),
      (o.activo_ganancia, 'la venta y baja de activos fijos'), (o.activo_perdida, 'la venta y baja de activos fijos'),
      (o.cambio_ganancia, 'el ajuste por tipo de cambio'), (o.cambio_perdida, 'el ajuste por tipo de cambio'),
      (o.cierre_resultado, 'el cierre de gestión'), (o.cierre_excedente, 'el cierre de gestión'), (o.cierre_deficit, 'el cierre de gestión')) v (codigo, uso)
    where o.id = p_org
    union
    select v.codigo, 'los activos fijos de «' || c.nombre || '»'
    from app.activo_categoria c cross join lateral (values (c.cuenta_activo), (c.cuenta_gasto), (c.cuenta_acumulada)) v (codigo)
    where c.org_id = p_org
    union
    select v.codigo, 'el arqueo de caja (faltantes y sobrantes)'
    from (select 1) x left join app.cierre_config f on f.org_id = p_org
    cross join lateral (values (coalesce(f.cuenta_faltante, '6410101')), (coalesce(f.cuenta_sobrante, '4310103'))) v (codigo)
    union
    -- Una operación sin asiento se contabiliza con la regla de SU fecha (la misma elección que app.generar_asiento), aunque ya haya otra versión.
    select l.cuenta_codigo, 'una operación que espera asiento (concepto «' || c.nombre || '»)'
    from (select distinct ol.concepto_id, o.sentido, o.moneda, o.fecha
          -- Sin org_id a propósito (la clave foránea ya la garantiza): sin estadísticas, filtrarla lee todas las líneas por cada operación.
          from pend o join app.operacion_linea ol on ol.operacion_id = o.id) o
    join app.concepto c on c.org_id = p_org and c.id = o.concepto_id
    join lateral (select r.id from app.regla_contable r
                  where r.org_id = p_org and r.concepto_id = o.concepto_id and r.sentido = o.sentido and r.reemplazada_en is null
                    and (r.moneda is null or r.moneda = o.moneda) and r.vigente_desde <= o.fecha
                  order by (r.moneda is not null) desc, r.vigente_desde desc limit 1) r on true
    join app.regla_linea l on l.org_id = p_org and l.regla_id = r.id
    union
    select t.cuenta_codigo, 'una operación que espera asiento (retención)'
    from pend o join app.operacion_retencion t on t.operacion_id = o.id
    union
    -- No hay un cierre de la carga de saldos: mientras una siga en pie, la próxima exige la misma cuenta puente.
    select a.puente_codigo, 'la carga de saldos de apertura (es su cuenta puente)'
    from app.apertura a
    where a.org_id = p_org
      and not exists (select 1 from app.apertura_anulacion x where x.org_id = a.org_id and x.apertura_id = a.id)
  ) u
  where u.codigo is not null and (p_codigo is null or u.codigo = p_codigo)
$$;
revoke all on function app.cuentas_usos(uuid, text) from public, anon, authenticated;

create or replace function app.cuenta_usos(p_org uuid, p_codigo text) returns text language sql stable set search_path = '' as $$
  select string_agg(u.uso, ', ' order by u.uso) from app.cuentas_usos(p_org, p_codigo) u where p_codigo is not null
$$;

-- Las cuentas donde salen todos los socios, aunque estén en cero. Las del ahorro se deducen de sus reglas. La de cuentas por cobrar a socios no se puede:
-- está marcada igual que las de terceros, anticipos y préstamos, así que su código vive aquí y en ningún otro lugar.
create function app.cuentas_de_socios(p_org uuid) returns setof text language sql stable set search_path = '' as $$
  select l.cuenta_codigo
  from app.concepto k
  join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.reemplazada_en is null and r.vigente_desde <= app.hoy(p_org)
  join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.con_persona and l.cuenta_codigo is not null
  where k.org_id = p_org and k.naturaleza = 'ahorro' and k.activo
    and not exists (select 1 from app.regla_contable q
                    where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.moneda is not distinct from r.moneda
                      and q.reemplazada_en is null and q.vigente_desde > r.vigente_desde and q.vigente_desde <= app.hoy(p_org))
  union
  select '1120101'
$$;
revoke all on function app.cuentas_de_socios(uuid) from public, anon, authenticated;

-- La misma regla que libro_opciones: exige persona o lleva deudas.
create function app.lleva_persona(c app.cuenta) returns boolean language sql stable set search_path = '' as $$
  select c.imputable and (c.requiere_auxiliar or exists (select 1 from app.cuenta_deuda d where d.org_id = c.org_id and d.cuenta_codigo = c.codigo))
$$;
revoke all on function app.lleva_persona(app.cuenta) from public, anon, authenticated;

-- El plan que rige hoy. El saldo se junta por código entre versiones del plan (como al apagar una cuenta) y cada rama suma por el prefijo,
-- en el sentido de su naturaleza: una cuenta que resta, como una depreciación acumulada, resta dentro de su rama.
-- Además avisa dos cosas que si no quedarían calladas: saldo en códigos que este plan no tiene, e ingresos o gastos de una gestión sin cerrar.
create function public.plan_arbol() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid;
  v_hoy date;
  v_inicio date;
  v_plan app.plan_cuentas;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  v_hoy := app.hoy(v_org);
  v_inicio := coalesce((select g.fecha_inicio from app.gestion g where g.org_id = v_org and v_hoy between g.fecha_inicio and g.fecha_fin), date_trunc('year', v_hoy)::date);
  select * into v_plan from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1;
  return (
    with x as (
      select l.cuenta_id, sum(l.debe - l.haber) as v, sum(l.debe - l.haber) filter (where a.fecha < v_inicio) as previo
      from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
      where l.org_id = v_org and a.fecha <= v_hoy group by l.cuenta_id),
    mov as materialized (
      select c.codigo, c.clase, sum(x.v) as v, coalesce(sum(x.previo), 0) as previo
      from x join app.cuenta c on c.org_id = v_org and c.id = x.cuenta_id group by c.codigo, c.clase),
    s as (
      select left(m.codigo, t.largo) as pref, sum(m.v) as v
      from mov m cross join unnest(array[1, 2, 3, 5, 7]) as t (largo)
      where t.largo <= length(m.codigo)
      group by 1),
    fuera as (
      select m.codigo, sum(m.v) as v from mov m
      where v_plan.id is not null and not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan.id and c.codigo = m.codigo)
      group by m.codigo having sum(m.v) <> 0),
    todos as (select app.cuentas_de_socios(v_org) as codigo),
    usos as (select u.codigo, string_agg(u.uso, ', ' order by u.uso) as usos from app.cuentas_usos(v_org, null) u group by u.codigo)
    select jsonb_build_object(
      'hoy', v_hoy,
      'plan', case when v_plan.id is not null then jsonb_build_object('id', v_plan.id, 'codigo', v_plan.codigo, 'nombre', v_plan.nombre, 'vigente_desde', v_plan.vigente_desde) end,
      'proximo', (select min(p.vigente_desde) from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde > v_hoy),
      'fuera', (select jsonb_build_object('codigos', string_agg(f.codigo, ', ' order by f.codigo collate "C"), 'total', sum(abs(f.v))) from fuera f having count(*) > 0),
      'dos_gestiones', exists (select 1 from mov m where m.clase in ('ingreso', 'gasto') and m.previo <> 0),
      'cuentas', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', c.id, 'codigo', c.codigo, 'nombre', c.nombre, 'nivel', c.nivel, 'naturaleza', c.naturaleza, 'clase', c.clase, 'imputable', c.imputable,
          'requiere_auxiliar', c.requiere_auxiliar, 'moneda', c.moneda, 'rubro_eeff', c.rubro_eeff, 'activa', c.activa,
          'saldo', coalesce(s.v, 0) * case c.naturaleza when 'deudora' then 1 else -1 end,
          'usos', case when c.imputable then u.usos end,
          'personas', case when app.lleva_persona(c) then case when c.codigo in (select t.codigo from todos t) then 'todos' else 'movimiento' end end)
          order by c.codigo collate "C")
        from app.cuenta c left join s on s.pref = c.codigo left join usos u on u.codigo = c.codigo
        where c.org_id = v_org and c.plan_id = v_plan.id), '[]'::jsonb)));
end $$;

-- Las personas de una cuenta, de a 50. En las cuentas de socios salen todos los socios; en las demás, quien tenga movimiento.
-- Se busca por código (2140101-0007, con o sin puntos), número o nombre.
create function public.plan_personas(p_cuenta uuid, p_buscar text default null, p_pagina int default 1) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c_tam constant int := 50;
  v_org uuid;
  v_hoy date;
  v_c app.cuenta;
  v_todos boolean;
  v_sg int;
  v_pagina int := greatest(coalesce(p_pagina, 1), 1);
  v_q text := left(btrim(coalesce(p_buscar, '')), 80);
  v_m text[];
  v_num int;
  v_pats text[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  if p_cuenta is null then
    raise exception 'elige la cuenta' using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c where c.org_id = v_org and c.id = p_cuenta;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if not app.lleva_persona(v_c) then
    raise exception 'la cuenta % no lleva personas', v_c.codigo using errcode = 'P0001';
  end if;
  v_hoy := app.hoy(v_org);
  v_todos := v_c.codigo in (select app.cuentas_de_socios(v_org));
  v_sg := case v_c.naturaleza when 'deudora' then 1 else -1 end;
  v_m := regexp_match(v_q, '^(?:([0-9.]+)-)?([0-9]{1,9})(?:-[0-9]{1,9})?$');
  if v_m is not null then
    -- Un código de otra cuenta no encuentra a nadie (el número 0 no existe).
    v_num := case when replace(coalesce(v_m[1], v_c.codigo), '.', '') = v_c.codigo then v_m[2]::int else 0 end;
  elsif v_q <> '' then
    select array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%')
      into v_pats from unnest(regexp_split_to_array(lower(extensions.unaccent(v_q)), '\s+')) w;
  end if;
  return (
    with mov as materialized (
      select m.persona_id, sum(m.debe - m.haber) * v_sg as saldo
      from app.cuenta x cross join lateral app.mayor_lineas(v_org, x.id, null, null, null) m
      where x.org_id = v_org and x.codigo = v_c.codigo and m.fecha <= v_hoy
      group by m.persona_id),
    quienes as (
      select mov.persona_id as id from mov where mov.persona_id is not null
      union
      select a.persona_id from app.afiliacion a where v_todos and a.org_id = v_org and a.vigente_hasta is null),
    f as materialized (
      select p.id, p.subcuenta, p.nombre, coalesce(mov.saldo, 0) as saldo
      from quienes q join app.persona p on p.org_id = v_org and p.id = q.id left join mov on mov.persona_id = p.id
      where (v_num is null or p.subcuenta = v_num) and (v_pats is null or lower(extensions.unaccent(p.nombre)) like all (v_pats))),
    pag as (select * from f order by f.subcuenta limit c_tam offset (v_pagina - 1)::bigint * c_tam)
    select jsonb_build_object(
      'todos', v_todos, 'pagina', v_pagina, 'por_pagina', c_tam, 'total', (select count(*) from f),
      -- Lo que la cuenta tiene sin persona: sin esto la lista no sumaría el saldo de la cuenta.
      'sin_persona', coalesce((select mov.saldo from mov where mov.persona_id is null), 0),
      'filas', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'subcuenta', app.subcuenta(v_c.codigo, g.subcuenta), 'nombre', g.nombre, 'saldo', g.saldo) order by g.subcuenta) from pag g), '[]'::jsonb)));
end $$;

-- Para la ficha: el código de una persona en las cuentas de socios del plan que rige hoy.
create function public.codigos_persona(p_persona uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  return coalesce((
    select jsonb_agg(jsonb_build_object('cuenta_id', c.id, 'subcuenta', app.subcuenta(c.codigo, p.subcuenta), 'cuenta', c.nombre) order by c.codigo collate "C")
    from app.persona p
    join app.cuenta c on c.org_id = p.org_id and c.activa
      and c.plan_id = (select q.id from app.plan_cuentas q where q.org_id = v_org and q.vigente_desde <= app.hoy(v_org) order by q.vigente_desde desc limit 1)
    where p.org_id = v_org and p.id = p_persona and app.lleva_persona(c) and c.codigo in (select app.cuentas_de_socios(v_org))), '[]'::jsonb);
end $$;

revoke all on function public.plan_arbol(), public.plan_personas(uuid, text, int), public.codigos_persona(uuid) from public, anon;
grant execute on function public.plan_arbol(), public.plan_personas(uuid, text, int), public.codigos_persona(uuid) to authenticated;
