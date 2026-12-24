-- CTB-07. Cambio de versión del plan de cuentas (docs/plan-cambio-plan.md): los saldos del plan viejo pasan al nuevo con asientos «traspaso_plan»,
-- por cuenta, socio, fondo y deuda. Los asientos anteriores no se tocan. Una cuenta que cambia de código lleva su equivalencia.

create table app.plan_equivalencia (
  org_id uuid not null,
  plan_id uuid not null, -- el plan nuevo
  origen text not null,
  destino text not null check (destino <> origen),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  primary key (org_id, plan_id, origen),
  foreign key (org_id, plan_id) references app.plan_cuentas (org_id, id)
);
alter table app.plan_equivalencia enable row level security;
revoke all on app.plan_equivalencia from public, anon, authenticated;
select app.auditar_tabla('app.plan_equivalencia');
comment on table app.plan_equivalencia is 'bitacora:{"modulo":"Plan de cuentas y fondos","nombre":"equivalencia de cuentas","registro":["origen","destino"]}';

-- Estas cuentas conservan su código: su detalle (caja, deuda, socio, artículo, activo) y los cierres de años anteriores las buscan por él.
create function app.cuenta_codigo_fijo(p_org uuid, p_codigo text) returns text
language sql stable set search_path = '' as $$
  select coalesce(
    case app.cuenta_reservada(p_org, p_codigo) when 'caja' then 'cajas y bancos' when 'deuda' then 'deudas' when 'ahorro' then 'ahorro de los socios' when 'inventario' then 'inventario' end,
    (select 'activos fijos' from app.activo_categoria c where c.org_id = p_org and p_codigo in (c.cuenta_activo, c.cuenta_gasto, c.cuenta_acumulada) limit 1),
    (select 'configuración de cierres, traspasos o activos' from app.org o where o.id = p_org
       and p_codigo in (o.traspaso_fondo_debe, o.traspaso_fondo_haber, o.cierre_resultado, o.cierre_excedente, o.cierre_deficit, o.activo_ganancia, o.activo_perdida)),
    (select 'arqueo de caja' from (select 1) x left join app.cierre_config f on f.org_id = p_org
     where p_codigo in (coalesce(f.cuenta_faltante, '6410101'), coalesce(f.cuenta_sobrante, '4310103'))))
$$;

-- Lo que queda en cuentas de planes anteriores a p_plan. Los ingresos y gastos de años anteriores no pasan: los salda el cierre de su gestión, en su plan.
create function app.plan_saldos_viejos(p_org uuid, p_plan uuid, p_fecha date)
returns table (cuenta_id uuid, plan text, codigo text, moneda text, persona_id uuid, centro_costo_id uuid, obligacion_id uuid, bs numeric, me numeric, tc numeric)
language sql stable set search_path = '' as $$
  select c.id, p.codigo, c.codigo, c.moneda::text, l.persona_id, l.centro_costo_id, l.obligacion_id, sum(l.debe - l.haber),
         sum(case when l.debe > 0 then coalesce(l.importe_me, 0) else -coalesce(l.importe_me, 0) end), max(l.tc)
  from app.plan_cuentas n
  join app.plan_cuentas p on p.org_id = p_org and p.vigente_desde < n.vigente_desde
  join app.cuenta c on c.org_id = p_org and c.plan_id = p.id
  join app.asiento_linea l on l.org_id = p_org and l.cuenta_id = c.id
  join app.asiento a on a.org_id = p_org and a.id = l.asiento_id
  where n.org_id = p_org and n.id = p_plan and (c.clase not in ('ingreso', 'gasto') or a.fecha >= date_trunc('year', p_fecha))
  group by c.id, p.codigo, c.codigo, c.moneda, l.persona_id, l.centro_costo_id, l.obligacion_id
  having sum(l.debe - l.haber) <> 0 or sum(case when l.debe > 0 then coalesce(l.importe_me, 0) else -coalesce(l.importe_me, 0) end) <> 0
$$;

-- Fecha del traspaso: el día en que rige el plan o, si después hubo movimientos en el viejo (una anulación, un ajuste del mes anterior), el del último.
-- Si ese mes ya se cerró, hoy.
create function app.plan_fecha_traspaso(p_org uuid, p_plan uuid) returns date
language plpgsql stable set search_path = '' as $$
declare
  v_desde date;
  v_fecha date;
begin
  select p.vigente_desde into v_desde from app.plan_cuentas p where p.org_id = p_org and p.id = p_plan;
  select greatest(v_desde, max(a.fecha)) into v_fecha
  from app.asiento a join app.asiento_linea l on l.org_id = p_org and l.asiento_id = a.id
  join app.cuenta c on c.org_id = p_org and c.id = l.cuenta_id
  join app.plan_cuentas p on p.org_id = p_org and p.id = c.plan_id and p.vigente_desde < v_desde
  where a.org_id = p_org and a.fecha >= v_desde;
  v_fecha := coalesce(v_fecha, v_desde);
  if v_fecha < app.hoy(p_org) and exists (select 1 from app.periodo q where q.org_id = p_org and v_fecha between q.fecha_inicio and q.fecha_fin and q.estado <> 'abierto') then
    v_fecha := app.hoy(p_org);
  end if;
  return v_fecha;
end $$;

-- Cada cuenta de los planes anteriores con saldo o en uso, y a cuál va: la del mismo código (si recibe movimientos, es de la misma clase y moneda y no exige un
-- socio que el saldo no tiene) o su equivalencia. Una equivalencia que dejó de servir (la cuenta se apagó, o pasó a llevar su propio detalle) cuenta como faltante.
create function app.plan_destinos(p_org uuid, p_plan uuid)
returns table (codigo text, nombre text, clase text, moneda text, saldo numeric, con_saldo boolean, destino text, fijo text, pasada boolean)
language sql stable set search_path = '' as $$
  with v as (
    select distinct on (c.codigo) c.codigo, c.nombre, c.clase, c.moneda
    from app.plan_cuentas n join app.plan_cuentas p on p.org_id = p_org and p.vigente_desde < n.vigente_desde
    join app.cuenta c on c.org_id = p_org and c.plan_id = p.id and c.imputable
    where n.org_id = p_org and n.id = p_plan order by c.codigo, p.vigente_desde desc),
  s as (select x.codigo, sum(x.bs) as saldo, bool_or(x.persona_id is null) as sin_persona
        from app.plan_saldos_viejos(p_org, p_plan, app.plan_fecha_traspaso(p_org, p_plan)) x group by x.codigo),
  -- Las cuentas del plan nuevo que pueden recibir cada saldo.
  sirve as (
    select v.codigo, c.codigo as destino from v left join s on s.codigo = v.codigo
    join app.cuenta c on c.org_id = p_org and c.plan_id = p_plan and c.imputable and c.activa and c.clase = v.clase and c.moneda = v.moneda
     and not (c.requiere_auxiliar and coalesce(s.sin_persona, false))),
  d as (
    select v.*, s.saldo, s.codigo is not null as con_saldo, e.destino as equivale,
           exists (select 1 from sirve x where x.codigo = v.codigo and x.destino = v.codigo) as misma,
           e.origen is not null and exists (select 1 from app.asiento_linea l join app.asiento a on a.org_id = p_org and a.id = l.asiento_id and a.tipo = 'traspaso_plan' and a.fecha >= n.vigente_desde
                                            join app.cuenta c on c.org_id = p_org and c.id = l.cuenta_id and c.codigo = v.codigo where l.org_id = p_org) as pasada
    from v left join s on s.codigo = v.codigo join app.plan_cuentas n on n.org_id = p_org and n.id = p_plan
    left join app.plan_equivalencia e on e.org_id = p_org and e.plan_id = p_plan and e.origen = v.codigo)
  select d.codigo, d.nombre, d.clase::text, d.moneda::text, coalesce(d.saldo, 0), d.con_saldo,
         case when d.misma and not d.pasada then d.codigo
              when app.cuenta_codigo_fijo(p_org, d.codigo) is null then (select x.destino from sirve x where x.codigo = d.codigo and x.destino = d.equivale and app.cuenta_reservada(p_org, x.destino) is null) end,
         case when not d.misma then app.cuenta_codigo_fijo(p_org, d.codigo) end, d.pasada
  from d
  -- Sin saldo y sin equivalente, solo importa si algo todavía la usa.
  where d.con_saldo or not d.misma and app.cuenta_usos(p_org, d.codigo) is not null
$$;

-- El último plan activado, si reemplaza a otro.
create function app.plan_nuevo(p_org uuid) returns app.plan_cuentas
language sql stable set search_path = '' as $$
  select p.* from app.plan_cuentas p where p.org_id = p_org and p.vigente_desde is not null
    and exists (select 1 from app.plan_cuentas q where q.org_id = p_org and q.vigente_desde < p.vigente_desde)
  order by p.vigente_desde desc limit 1
$$;

create function public.cambio_plan() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_n app.plan_cuentas;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_n := app.plan_nuevo(v_org);
  if v_n.id is null then
    return null;
  end if;
  return (
    select jsonb_build_object('plan', v_n.id, 'codigo', v_n.codigo, 'nombre', v_n.nombre, 'desde', v_n.vigente_desde, 'rige', v_n.vigente_desde <= app.hoy(v_org),
      'con_saldo', count(*) filter (where d.con_saldo),
      'faltan', count(*) filter (where d.destino is null),
      'cambian', coalesce(jsonb_agg(jsonb_build_object('codigo', d.codigo, 'nombre', d.nombre, 'clase', d.clase, 'moneda', d.moneda, 'saldo', d.saldo,
                                                       'destino', d.destino, 'fijo', d.fijo, 'pasada', d.pasada) order by d.codigo collate "C") filter (where d.destino is distinct from d.codigo), '[]'))
    from app.plan_destinos(v_org, v_n.id) d);
end $$;

-- p_equivalencias: {"41101":"41201", …}. Reemplaza las que no se usaron todavía; un destino nulo la quita.
create function public.guardar_equivalencias_plan(p_plan uuid, p_equivalencias jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_n app.plan_cuentas;
  v_destinos jsonb;
  v_e record;
  v_d jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan_compartido(v_org);
  v_n := app.bloquear_plan(p_plan);
  if v_n.id is distinct from (app.plan_nuevo(v_org)).id then
    raise exception 'Las equivalencias son del último plan activado. Recarga la página.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if p_equivalencias is null or jsonb_typeof(p_equivalencias) <> 'object' then
    raise exception 'las equivalencias deben ser un objeto' using errcode = 'P0001';
  end if;
  select coalesce(jsonb_object_agg(d.codigo, to_jsonb(d)), '{}') into v_destinos from app.plan_destinos(v_org, p_plan) d; -- recorre el libro: una sola vez
  for v_e in select x.key as origen, x.value as destino from jsonb_each_text(p_equivalencias) x order by x.key loop
    v_d := v_destinos -> v_e.origen;
    if v_d is null or v_d ->> 'destino' = v_e.origen then
      raise exception 'La cuenta % no necesita equivalencia. Recarga la página.', v_e.origen using errcode = 'P0001', hint = 'recargar';
    end if;
    continue when v_d ->> 'destino' = v_e.destino;
    if (v_d ->> 'pasada')::boolean and v_d ->> 'destino' is not null then
      raise exception 'Los saldos de la cuenta % ya pasaron a la %: esa equivalencia no se cambia.', v_e.origen, v_d ->> 'destino' using errcode = 'P0001';
    end if;
    if v_e.destino is null then
      delete from app.plan_equivalencia e where e.org_id = v_org and e.plan_id = p_plan and e.origen = v_e.origen;
      continue;
    end if;
    if v_d ->> 'fijo' is not null then
      raise exception 'La cuenta % es de %: en el plan nuevo tiene que conservar su código. Agrégala en ese plan.', v_e.origen, v_d ->> 'fijo' using errcode = 'P0001';
    end if;
    if not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = p_plan and c.codigo = v_e.destino and c.imputable and c.activa
                     and c.clase::text = v_d ->> 'clase' and c.moneda::text = v_d ->> 'moneda') then
      raise exception 'La cuenta % no puede pasar a la %: tiene que ser una cuenta de detalle activa del plan nuevo, de la misma clase y moneda.', v_e.origen, v_e.destino using errcode = 'P0001';
    end if;
    if app.cuenta_reservada(v_org, v_e.destino) is not null then
      raise exception 'La cuenta % no puede recibir saldos de otra: es de %.', v_e.destino, app.cuenta_codigo_fijo(v_org, v_e.destino) using errcode = 'P0001';
    end if;
    insert into app.plan_equivalencia (org_id, plan_id, origen, destino) values (v_org, p_plan, v_e.origen, v_e.destino)
    on conflict (org_id, plan_id, origen) do update set destino = excluded.destino;
  end loop;
  select string_agg(d.codigo || ' a la ' || (p_equivalencias ->> d.codigo), ', ') as cuentas into v_e from app.plan_destinos(v_org, p_plan) d
  where p_equivalencias ->> d.codigo is not null and d.destino is null;
  if v_e.cuentas is not null then
    raise exception 'No puede pasar la %: esa cuenta exige socio y el saldo no lo tiene. Elige otra.', v_e.cuentas using errcode = 'P0001';
  end if;
end $$;

-- Pasa lo que quede en planes anteriores. Se puede repetir: una anulación o un ajuste del mes anterior vuelve a dejar saldo en el plan viejo.
create function public.traspasar_saldos_plan(p_plan uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c_tope constant int := 200; -- saldos por asiento: comprobar un asiento cuesta el cuadrado de sus líneas
  v_org uuid := app.org_actual();
  v_n app.plan_cuentas;
  v_fecha date;
  v_falta text;
  v_destinos jsonb; -- {código viejo: código nuevo}
  v_reglas_de jsonb; -- los que las reglas dejan de usar: el código viejo no recibe movimientos en el plan nuevo
  v_lote record;
  v_r record;
  v_asientos int := 0;
  v_saldos int := 0;
  v_reglas int := 0;
begin
  perform app.exigir_rol('ADM', 'CON');
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'el libro exige aislamiento READ COMMITTED' using errcode = 'P0001';
  end if;
  -- Exclusivo: espera a los asientos en curso, y un doble envío no pasa dos veces el mismo saldo. En el orden de app.bloquear_plan_compartido.
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || v_org::text, 0));
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  v_n := app.bloquear_plan(p_plan);
  if v_n.id is distinct from (app.plan_nuevo(v_org)).id then
    raise exception 'Los saldos pasan al último plan activado. Recarga la página.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_n.vigente_desde > app.hoy(v_org) then
    raise exception 'El plan % rige desde el %: los saldos pasan desde ese día.', v_n.codigo, to_char(v_n.vigente_desde, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select jsonb_object_agg(d.codigo, d.destino), string_agg(d.codigo, ', ' order by d.codigo collate "C") filter (where d.destino is null) into v_destinos, v_falta
  from app.plan_destinos(v_org, p_plan) d;
  if v_falta is not null then
    raise exception 'Faltan equivalencias en el plan nuevo: %.', v_falta using errcode = 'P0001';
  end if;
  v_fecha := app.plan_fecha_traspaso(v_org, p_plan);
  -- Una equivalencia que sobra (la cuenta se agregó después con su mismo código) se quita: la próxima vez no debe volver a valer.
  delete from app.plan_equivalencia e where e.org_id = v_org and e.plan_id = p_plan and v_destinos ->> e.origen = e.origen;
  select coalesce(jsonb_object_agg(x.key, x.value), '{}') into v_reglas_de from jsonb_each_text(v_destinos) x
  where x.key <> x.value and not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = p_plan and c.codigo = x.key and c.imputable and c.activa);

  -- Las reglas contables que usan una cuenta con otro código: una versión nueva desde el día en que rige el plan, igual en lo demás.
  for v_r in
    select k.codigo as concepto, r.sentido, r.moneda, greatest(r.vigente_desde, v_n.vigente_desde) as desde,
           (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('lado', l.lado, 'cuenta', coalesce(v_reglas_de ->> l.cuenta_codigo, l.cuenta_codigo), 'caja', l.caja_ref, 'importe', l.importe, 'persona', l.con_persona,
                     'fondo', l.con_fondo and f.fondos is null, 'fondos', f.fondos)) order by l.n)
            from app.regla_linea l left join lateral (select jsonb_agg(jsonb_build_object('fondo', c.codigo, 'importe', x.importe) order by c.codigo) as fondos
                               from app.regla_linea_fondo x join app.centro_costo c on c.org_id = v_org and c.id = x.centro_costo_id where x.org_id = v_org and x.regla_linea_id = l.id) f on true
            where l.org_id = v_org and l.regla_id = r.id) as lineas
    from app.regla_contable r join app.concepto k on k.org_id = v_org and k.id = r.concepto_id
    where r.org_id = v_org and r.reemplazada_en is null
      and exists (select 1 from app.regla_linea l where l.org_id = v_org and l.regla_id = r.id and v_reglas_de ? l.cuenta_codigo)
      and not exists (select 1 from app.regla_contable q where q.org_id = v_org and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.moneda is not distinct from r.moneda
                        and q.reemplazada_en is null and q.vigente_desde > r.vigente_desde and q.vigente_desde <= v_n.vigente_desde)
    order by k.codigo, r.sentido, r.vigente_desde
  loop
    -- Un movimiento de ese día que no usó la cuenta cambiada (un depósito sin diferencia de cambio) ya tiene su asiento, y se queda con él.
    perform set_config('app.paso_plan', v_org::text, true);
    perform public.guardar_regla(v_r.concepto, v_r.sentido, v_r.moneda, v_r.desde, v_r.lineas);
    v_reglas := v_reglas + 1;
  end loop;
  perform set_config('app.paso_plan', '', true);

  -- Un saldo en dólares pasa a la tasa que dan sus bolivianos. Si esa tasa no sirve (compras y pagos a tasas distintas dejan bolivianos de más, de menos o de
  -- signo contrario), van los dólares a la última tasa usada y, aparte, la diferencia solo en bolivianos.
  for v_lote in
    select count(distinct z.pos)::int as saldos, jsonb_agg(l.linea order by z.pos, l.parte, l.n) as lineas
    from (select s.*, v_destinos ->> s.codigo as destino, f.codigo as fondo, row_number() over (order by s.codigo collate "C", s.plan, s.persona_id, s.centro_costo_id, s.obligacion_id) as pos,
                 coalesce(s.bs * s.me > 0 and s.bs / nullif(s.me, 0) between 0.000001 and 1000 and abs(s.bs - s.me * round(s.bs / nullif(s.me, 0), 6)) <= 0.005 * round(s.bs / nullif(s.me, 0), 6) + 0.01, false) as tasa_propia
          from app.plan_saldos_viejos(v_org, p_plan, v_fecha) s
          left join app.centro_costo f on f.org_id = v_org and f.id = s.centro_costo_id) z
    cross join lateral (select 1 as parte, z.bs, z.me, round(z.bs / nullif(z.me, 0), 6) as tc where z.moneda <> 'USD' or z.tasa_propia
                        union all select 1, round(z.me * z.tc, 2), z.me, z.tc where z.moneda = 'USD' and not z.tasa_propia and z.me <> 0
                        union all select 2, z.bs - round(z.me * z.tc, 2), 0, z.tc where z.moneda = 'USD' and not z.tasa_propia and z.bs <> round(z.me * z.tc, 2)) t
    cross join lateral (values (1, z.plan, z.codigo, -t.bs), (2, v_n.codigo, z.destino, t.bs)) m (n, plan, cuenta, importe)
    cross join lateral (select m.n, t.parte, jsonb_strip_nulls(jsonb_build_object('plan', m.plan, 'cuenta', m.cuenta, 'debe', case when m.importe > 0 then m.importe end, 'haber', case when m.importe < 0 then -m.importe end,
      'importe_me', case when z.moneda = 'USD' then abs(t.me) end, 'tc', case when z.moneda = 'USD' then t.tc end,
      'persona_id', z.persona_id, 'centro_costo', z.fondo, 'obligacion_id', z.obligacion_id)) as linea) l
    group by (z.pos - 1) / c_tope order by (z.pos - 1) / c_tope
  loop
    perform app.crear_asiento(v_fecha, 'traspaso_plan', 'Paso de saldos al plan de cuentas ' || v_n.codigo, v_lote.lineas);
    v_asientos := v_asientos + 1;
    v_saldos := v_saldos + v_lote.saldos;
  end loop;
  if v_asientos = 0 and v_reglas = 0 then
    raise exception 'No queda ningún saldo por pasar al plan %.', v_n.codigo using errcode = 'P0001', hint = 'recargar';
  end if;
  return jsonb_build_object('fecha', v_fecha, 'asientos', v_asientos, 'saldos', v_saldos, 'reglas', v_reglas);
end $$;

do $$
declare
  v_def text;
  c_antes text;
begin
  -- Un código no cambia de significado entre planes: un cobro del día del cambio caería sin aviso en otra cuenta.
  v_def := pg_get_functiondef('public.activar_plan(uuid, date)'::regprocedure);
  c_antes := '  update app.plan_cuentas set vigente_desde = p_vigente_desde, activado_por = auth.uid() where id = p_plan_id;';
  if (length(v_def) - length(replace(v_def, c_antes, ''))) / length(c_antes) <> 1 then
    raise exception 'activar_plan cambió: revisar la migración del cambio de plan';
  end if;
  execute replace(v_def, c_antes, '  select string_agg(distinct c.codigo, '', '') into v_sin_hijos from app.cuenta c
  where c.org_id = v_org and c.plan_id = p_plan_id and c.imputable
    and (exists (select 1 from app.plan_equivalencia e where e.org_id = v_org and e.plan_id <> p_plan_id and e.origen = c.codigo)
         or exists (select 1 from app.cuenta o join app.plan_cuentas p on p.org_id = v_org and p.id = o.plan_id and p.vigente_desde is not null
                    where o.org_id = v_org and o.codigo = c.codigo and o.imputable and (o.clase, o.moneda) is distinct from (c.clase, c.moneda)
                      and (exists (select 1 from app.asiento_linea l where l.org_id = v_org and l.cuenta_id = o.id) or app.cuenta_usos(v_org, o.codigo) is not null)));
  if v_sin_hijos is not null then
    raise exception ''Estos códigos ya se usaron para otra cosa en un plan anterior: %. Dales otro código en el plan nuevo.'', v_sin_hijos using errcode = ''P0001'';
  end if;
' || c_antes);

  -- El paso de saldos pone al día una regla desde el día del cambio aunque ese día ya tenga asientos: no usaron la cuenta que cambia.
  v_def := pg_get_functiondef('app.regla_validar()'::regprocedure);
  c_antes := '  select min(r.vigente_desde) into v_sig from app.regla_contable r';
  if (length(v_def) - length(replace(v_def, c_antes, ''))) / length(c_antes) <> 1 then
    raise exception 'regla_validar cambió: revisar la migración del cambio de plan';
  end if;
  execute replace(v_def, c_antes, '  if current_setting(''app.paso_plan'', true) = new.org_id::text then
    return new;
  end if;
' || c_antes);
end $$;

do $$
declare f text;
begin
  foreach f in array array['cambio_plan()', 'guardar_equivalencias_plan(uuid, jsonb)', 'traspasar_saldos_plan(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['cuenta_codigo_fijo(uuid, text)', 'plan_saldos_viejos(uuid, uuid, date)', 'plan_fecha_traspaso(uuid, uuid)', 'plan_destinos(uuid, uuid)', 'plan_nuevo(uuid)'] loop
    execute format('revoke all on function app.%s from public, anon, authenticated', f);
  end loop;
end $$;
