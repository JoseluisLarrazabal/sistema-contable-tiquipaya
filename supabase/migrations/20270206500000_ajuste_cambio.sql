-- FX-02 y FX-03: ajuste por tipo de cambio de los saldos en dólares, y pase de dólares entre cajas propias al valor de los libros
-- (docs/plan-ajuste-cambio.md). El sistema calcula y propone; el asiento sale solo cuando Contabilidad lo registra. No mueve dólares ni efectivo.

alter table app.org add column cambio_ganancia text, add column cambio_perdida text, add column cambio_fondo text;

create table app.ajuste_cambio (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  fecha date not null,
  tc numeric(18, 6) not null check (tc > 0),
  asiento_id uuid not null,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulacion_id uuid,
  anulada_motivo text check (char_length(btrim(anulada_motivo)) between 1 and 200),
  constraint ajuste_cambio_anulado check ((anulacion_id is null) = (anulada_motivo is null)),
  unique (org_id, id),
  unique (org_id, asiento_id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, anulacion_id) references app.asiento (org_id, id)
);
alter table app.ajuste_cambio enable row level security;
revoke all on app.ajuste_cambio from public, anon, authenticated;
create trigger no_borrar before delete on app.ajuste_cambio for each row execute function app.no_borrar();
select app.auditar_tabla('app.ajuste_cambio');
comment on table app.ajuste_cambio is 'bitacora:{"modulo":"Contabilidad","nombre":"ajuste por tipo de cambio","registro":["fecha","tc"]}';

-- Los ajustes van de a uno. Después del candado del plan y antes del periodo.
create function app.cambio_candado(p_org uuid) returns void language plpgsql set search_path = '' as $$
begin
  perform app.bloquear_plan_compartido(p_org);
  perform pg_advisory_xact_lock(hashtextextended('ajuste_cambio:' || p_org::text, 0));
end $$;

-- Lo que falta para que cada saldo en dólares valga la tasa: una fila por cuenta, persona, fondo y deuda. Diferencia positiva va al Debe.
-- Se compara contra lo que ya dicen los libros a esa fecha: repetirlo solo trae lo que cambió.
create function app.cambio_calculo(p_org uuid, p_fecha date, p_tc numeric)
returns table (codigo text, nombre text, persona_id uuid, centro_costo_id uuid, obligacion_id uuid, me numeric, bs numeric, diferencia numeric)
language sql stable set search_path = '' as $$
  select x.*, round(x.me * p_tc, 2) - x.bs from (
    select c.codigo, c.nombre, l.persona_id, l.centro_costo_id, l.obligacion_id,
           sum(case when l.debe > 0 then l.importe_me else -l.importe_me end) as me, sum(l.debe - l.haber) as bs
    from app.cuenta c join app.asiento_linea l on l.org_id = c.org_id and l.cuenta_id = c.id
    join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id and a.fecha <= p_fecha
    where c.org_id = p_org and c.plan_id = app.plan_vigente(p_org, p_fecha) and c.moneda = 'USD' and c.clase in ('activo', 'pasivo')
      -- Una deuda anulada después de esa fecha no se ajusta: su anulación ya la sacó por el importe original.
      and (l.obligacion_id is null or l.obligacion_id not in (
        select m.obligacion_id from app.obligacion_movimiento m where m.org_id = p_org and m.clase = 'origen'
          and (exists (select 1 from app.operacion r where r.org_id = p_org and r.revierte_a = m.operacion_id) or exists (select 1 from app.asiento r where r.org_id = p_org and r.revierte_a = m.asiento_id))))
    group by c.codigo, c.nombre, l.persona_id, l.centro_costo_id, l.obligacion_id) x
  where round(x.me * p_tc, 2) <> x.bs
$$;

-- Ganancia y pérdida. Las cajas y bancos propios se compensan entre sí: los dólares que pasaron de uno a otro entre medio no son resultado.
create function app.cambio_totales(p_org uuid, p_fecha date, p_tc numeric) returns table (ganancia numeric, perdida numeric)
language sql stable set search_path = '' as $$
  with k as materialized (
    select c.diferencia, exists (select 1 from app.caja j where j.org_id = p_org and j.cuenta_codigo = c.codigo) as caja from app.cambio_calculo(p_org, p_fecha, p_tc) c)
  select coalesce(sum(greatest(x.d, 0)), 0), coalesce(sum(greatest(-x.d, 0)), 0)
  from (select sum(k.diferencia) as d from k where k.caja union all select k.diferencia from k where not k.caja) x
$$;

-- ¿Quedan dólares en las cuentas de un plan anterior al de esa fecha? Entonces el cálculo saldría corto: primero se pasan los saldos.
create function app.cambio_plan_viejo(p_org uuid, p_fecha date) returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from app.plan_saldos_viejos(p_org, app.plan_vigente(p_org, p_fecha), p_fecha) v where v.moneda = 'USD')
    or exists (select 1 from app.plan_cuentas n join app.plan_cuentas p on p.org_id = p_org and p.vigente_desde < n.vigente_desde
               join app.cuenta c on c.org_id = p_org and c.plan_id = p.id and c.moneda = 'USD'
               join app.asiento_linea l on l.org_id = p_org and l.cuenta_id = c.id join app.asiento a on a.org_id = p_org and a.id = l.asiento_id and a.fecha <= p_fecha
               where n.org_id = p_org and n.id = app.plan_vigente(p_org, p_fecha) group by c.id
               having sum(l.debe - l.haber) <> 0 or sum(case when l.debe > 0 then l.importe_me else -l.importe_me end) <> 0)
$$;
revoke all on function app.cambio_candado(uuid), app.cambio_calculo(uuid, date, numeric), app.cambio_totales(uuid, date, numeric), app.cambio_plan_viejo(uuid, date) from public, anon, authenticated;

create function public.guardar_cuentas_cambio(p_ganancia text, p_perdida text, p_fondo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.cambio_candado(v_org);
  if p_ganancia is null or p_perdida is null or p_fondo is null then
    raise exception 'elige las dos cuentas y el fondo' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.codigo = p_fondo and coalesce(f.vigente_hasta, 'infinity') >= app.hoy(v_org)) then
    raise exception 'el fondo % no existe o está cerrado', p_fondo using errcode = 'P0001';
  end if;
  update app.org set cambio_ganancia = app.activo_cuenta(v_org, p_ganancia, 'ingreso', 'acreedora', 'la ganancia por diferencia de cambio'),
                     cambio_perdida = app.activo_cuenta(v_org, p_perdida, 'gasto', 'deudora', 'la pérdida por diferencia de cambio'),
                     cambio_fondo = p_fondo where id = v_org;
end $$;

create function public.ajuste_cambio_configuracion() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return (select jsonb_build_object('ganancia', o.cambio_ganancia, 'perdida', o.cambio_perdida, 'fondo', o.cambio_fondo) from app.org o where o.id = v_org);
end $$;

-- Con la tasa registrada de ese día. Sin tasa no hay cálculo: la pantalla lleva a registrarla.
create function public.ajuste_cambio_previo(p_fecha date) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_tc numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  select t.valor into v_tc from app.tipo_cambio t where t.org_id = v_org and t.fecha = p_fecha;
  if v_tc is null then
    return jsonb_build_object('tc', null, 'plan_viejo', false, 'ganancia', 0, 'perdida', 0, 'lineas', '[]'::jsonb);
  end if;
  return (select jsonb_build_object('tc', v_tc, 'plan_viejo', app.cambio_plan_viejo(v_org, p_fecha),
      'ganancia', (select t.ganancia from app.cambio_totales(v_org, p_fecha, v_tc) t), 'perdida', (select t.perdida from app.cambio_totales(v_org, p_fecha, v_tc) t),
      'lineas', coalesce(jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'persona', p.nombre, 'deuda', d.codigo, 'me', k.me, 'bs', k.bs, 'diferencia', k.diferencia)
                                   order by k.codigo collate "C", p.nombre, d.codigo), '[]'))
    from app.cambio_calculo(v_org, p_fecha, v_tc) k
    left join app.persona p on p.org_id = v_org and p.id = k.persona_id left join app.obligacion d on d.org_id = v_org and d.id = k.obligacion_id);
end $$;

create function public.registrar_ajuste_cambio(p_fecha date, p_ganancia numeric, p_perdida numeric) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_o app.org;
  v_tc numeric;
  v_txt text;
  v_lineas jsonb;
  v_ganancia numeric;
  v_perdida numeric;
  v_asiento uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.cambio_candado(v_org);
  if p_fecha is null or not isfinite(p_fecha) or p_fecha <> (date_trunc('month', p_fecha) + interval '1 month - 1 day')::date or p_fecha > app.hoy(v_org) then
    raise exception 'El ajuste por tipo de cambio se registra al último día de un mes ya terminado.' using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, p_fecha);
  select * into v_o from app.org o where o.id = v_org;
  if num_nulls(v_o.cambio_ganancia, v_o.cambio_perdida, v_o.cambio_fondo) > 0 then
    raise exception 'Faltan las cuentas del ajuste por tipo de cambio. Se eligen en Configuración, Traspasos y ahorro en dólares.' using errcode = 'P0001';
  end if;
  -- El de una fecha anterior cambiaría la base del posterior.
  select to_char(max(j.fecha), 'DD/MM/YYYY') into v_txt from app.ajuste_cambio j where j.org_id = v_org and j.anulacion_id is null and j.fecha > p_fecha;
  if v_txt is not null then
    raise exception 'Ya hay un ajuste al %: anúlalo primero.', v_txt using errcode = 'P0001';
  end if;
  v_tc := app.tc_del_dia(v_org, p_fecha);
  if app.cambio_plan_viejo(v_org, p_fecha) then
    raise exception 'Hay saldos en dólares en las cuentas del plan anterior al %. Pásalos primero en Configuración, Plan de cuentas; si se pasaron después de esa fecha, ajusta el mes siguiente.', to_char(p_fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  -- Una deuda que se movió después de esa fecha no admite el ajuste: la diferencia de los dólares ya cobrados caería sobre los que quedan.
  select string_agg(distinct d.codigo, ', ') into v_txt
  from app.cambio_calculo(v_org, p_fecha, v_tc) k join app.obligacion d on d.org_id = v_org and d.id = k.obligacion_id cross join lateral app.obligacion_saldo(v_org, d.id) s
  where abs(k.me) <> s.me;
  if v_txt is not null then
    raise exception 'Se cobró, pagó o cambió de cuenta después del %: %. Anula ese movimiento, registra el ajuste y vuelve a registrarlo.', to_char(p_fecha, 'DD/MM/YYYY'), v_txt using errcode = 'P0001';
  end if;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('cuenta', k.codigo, 'debe', case when k.diferencia > 0 then k.diferencia end, 'haber', case when k.diferencia < 0 then -k.diferencia end,
           'importe_me', 0, 'tc', v_tc, 'persona_id', k.persona_id, 'obligacion_id', k.obligacion_id,
           'centro_costo', (select f.codigo from app.centro_costo f where f.org_id = v_org and f.id = k.centro_costo_id)))
           order by k.codigo collate "C", k.persona_id, k.obligacion_id)
    into v_lineas from app.cambio_calculo(v_org, p_fecha, v_tc) k;
  select t.ganancia, t.perdida into v_ganancia, v_perdida from app.cambio_totales(v_org, p_fecha, v_tc) t;
  if v_lineas is null then
    raise exception 'Los saldos en dólares ya están al tipo de cambio del %.', to_char(p_fecha, 'DD/MM/YYYY') using errcode = 'P0001', hint = 'recargar';
  end if;
  if (v_ganancia, v_perdida) is distinct from (p_ganancia, p_perdida) then
    raise exception 'El cálculo cambió desde que abriste la página: recárgala y revisa los importes.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_ganancia > 0 then
    v_lineas := v_lineas || jsonb_build_object('cuenta', v_o.cambio_ganancia, 'haber', v_ganancia, 'centro_costo', v_o.cambio_fondo);
  end if;
  if v_perdida > 0 then
    v_lineas := v_lineas || jsonb_build_object('cuenta', v_o.cambio_perdida, 'debe', v_perdida, 'centro_costo', v_o.cambio_fondo);
  end if;
  v_asiento := app.crear_asiento(p_fecha, 'ajuste', 'Ajuste por tipo de cambio al ' || to_char(p_fecha, 'DD/MM/YYYY') || ', Bs ' || replace(trim_scale(v_tc)::text, '.', ',') || ' por dólar', v_lineas);
  insert into app.ajuste_cambio (org_id, fecha, tc, asiento_id) values (v_org, p_fecha, v_tc, v_asiento);
  -- El del último día del año es un ajuste de cierre: entra como tal en el balance ajustado.
  insert into app.ajuste_cierre (org_id, asiento_id, tipo)
  select v_org, v_asiento, 'cambio' from app.gestion g
  where g.org_id = v_org and g.fecha_fin = p_fecha and coalesce((select t.activo from app.ajuste_tipo t where t.org_id = v_org and t.tipo = 'cambio'), true);
  return jsonb_build_object('asiento_id', v_asiento, 'numero', (select a.numero from app.asiento a where a.org_id = v_org and a.id = v_asiento));
end $$;

create function public.ajustes_cambio()
returns table (id uuid, fecha date, tc numeric, ganancia numeric, perdida numeric, asiento_id uuid, asiento_numero bigint, por text, anulada_motivo text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select j.id, j.fecha, j.tc, coalesce(sum(l.haber) filter (where c.clase = 'ingreso'), 0), coalesce(sum(l.debe) filter (where c.clase = 'gasto'), 0),
           j.asiento_id, a.numero, (select u.email::text from auth.users u where u.id = j.creado_por), j.anulada_motivo
    from app.ajuste_cambio j join app.asiento a on a.org_id = v_org and a.id = j.asiento_id
    join app.asiento_linea l on l.org_id = v_org and l.asiento_id = j.asiento_id join app.cuenta c on c.org_id = v_org and c.id = l.cuenta_id
    where j.org_id = v_org group by j.id, a.numero order by j.fecha desc, j.created_at desc;
end $$;

create function public.anular_ajuste_cambio(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_j app.ajuste_cambio;
  v_txt text;
  v_rev uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  perform app.cambio_candado(v_org);
  select * into v_j from app.ajuste_cambio j where j.org_id = v_org and j.id = p_id;
  if not found then
    raise exception 'el ajuste no existe' using errcode = 'P0002';
  end if;
  if v_j.anulacion_id is not null then
    raise exception 'Este ajuste ya está anulado.' using errcode = 'P0001', hint = 'recargar';
  end if;
  select to_char(max(j.fecha), 'DD/MM/YYYY') into v_txt from app.ajuste_cambio j
  where j.org_id = v_org and j.anulacion_id is null and (j.fecha, j.created_at) > (v_j.fecha, v_j.created_at);
  if v_txt is not null then
    raise exception 'Anula primero el ajuste al % que se registró después.', v_txt using errcode = 'P0001';
  end if;
  -- Una deuda que después se cobró al valor ajustado no puede volver al anterior.
  select string_agg(distinct d.codigo, ', ') into v_txt
  from (select l.obligacion_id, sum(l.debe - l.haber) as bs from app.asiento_linea l where l.org_id = v_org and l.asiento_id = v_j.asiento_id and l.obligacion_id is not null group by 1) x
  join app.obligacion d on d.org_id = v_org and d.id = x.obligacion_id cross join lateral app.obligacion_saldo(v_org, d.id) s
  cross join lateral (select s.bs - case d.tipo when 'cobrar' then x.bs else -x.bs end as queda) q
  where q.queda < 0 or (q.queda = 0) <> (s.me = 0);
  if v_txt is not null then
    raise exception 'Después de este ajuste se cobró o se pagó: %. Anula primero ese movimiento.', v_txt using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  v_rev := app.revertir_asiento(v_j.asiento_id, v_j.fecha, 'Anulación: ' || v_motivo);
  update app.ajuste_cambio j set anulacion_id = v_rev, anulada_motivo = v_motivo where j.org_id = v_org and j.id = p_id;
end $$;

revoke all on function public.guardar_cuentas_cambio(text, text, text), public.ajuste_cambio_configuracion(), public.ajuste_cambio_previo(date),
  public.registrar_ajuste_cambio(date, numeric, numeric), public.ajustes_cambio(), public.anular_ajuste_cambio(uuid, text) from public, anon;
grant execute on function public.guardar_cuentas_cambio(text, text, text), public.ajuste_cambio_configuracion(), public.ajuste_cambio_previo(date),
  public.registrar_ajuste_cambio(date, numeric, numeric), public.ajustes_cambio(), public.anular_ajuste_cambio(uuid, text) to authenticated;

-- Fecha del último ajuste vigente que tocó una deuda, para los avisos; null si no hay.
create function app.cambio_de_deuda(p_org uuid, p_id uuid) returns text language sql stable set search_path = '' as $$
  select to_char(max(j.fecha), 'DD/MM/YYYY') from app.ajuste_cambio j join app.asiento_linea l on l.org_id = p_org and l.asiento_id = j.asiento_id
  where j.org_id = p_org and j.anulacion_id is null and l.obligacion_id = p_id
$$;
revoke all on function app.cambio_de_deuda(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- lo que ya existía
do $$
declare
  v_def text;
begin
  create or replace function pg_temp.parchar(p_def text, p_antes text, p_despues text) returns text language plpgsql as $f$
  begin
    if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> 1 then
      raise exception 'la función cambió: revisar la migración del ajuste por tipo de cambio (%)', left(p_antes, 60);
    end if;
    return replace(p_def, p_antes, p_despues);
  end $f$;

  -- Dólares entre cajas propias: salen y entran por lo que valen en los libros, sin ganancia ni pérdida (lineamiento de custodia).
  -- Y al cambiar dólares por bolivianos, la ganancia y la pérdida pueden ir a cuentas distintas: la línea del Haber es la ganancia.
  v_def := pg_get_functiondef('app.generar_asiento(app.operacion)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '  -- Operación de una deuda (CXC/CXP): su movimiento', '  if v_caja.moneda = ''USD'' and v_dest.moneda = ''USD'' then
    select coalesce(round(sum(l.debe - l.haber) / nullif(sum(case when l.debe > 0 then l.importe_me else -l.importe_me end), 0), 6), p_o.tc) into v_medio
    from app.cuenta c join app.asiento_linea l on l.org_id = c.org_id and l.cuenta_id = c.id
    where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_caja.cuenta_codigo;
    -- Con restos en bolivianos de otros días la media puede salir absurda: lejos de la tasa del día se usa esa.
    if v_medio between p_o.tc * 0.5 and p_o.tc * 1.5 then
      p_o.tc := v_medio; -- solo para el asiento: la operación conserva la tasa del día
    end if;
  end if;

  -- Operación de una deuda (CXC/CXP): su movimiento');
  v_def := pg_temp.parchar(v_def, '  v_dl app.regla_linea;', '  v_dl app.regla_linea;
  v_medio numeric;');
  v_def := pg_temp.parchar(v_def, '        v_j := app.armar_linea(v_plan, p_o, v_rl, v_bs_o - v_bs_d, ''BOB'', v_codigo, v_ol.centro_costo_id, null);',
'        v_dif := case v_rl.lado when ''debe'' then v_bs_o - v_bs_d else v_bs_d - v_bs_o end;
        if v_dif < 0 and exists (select 1 from app.regla_linea q where q.org_id = v_org and q.regla_id = v_regla and q.importe = ''diferencia_cambio'' and q.lado <> v_rl.lado) then
          v_dif := 0; -- la pone la otra línea
        end if;
        v_j := app.armar_linea(v_plan, p_o, v_rl, v_dif, ''BOB'', v_codigo, v_ol.centro_costo_id, null);');
  v_def := pg_temp.parchar(v_def, '  v_residuo numeric;', '  v_residuo numeric;
  v_dif numeric;');
  execute v_def;

  -- En el flujo de efectivo, el ajuste es el efecto del tipo de cambio sobre el efectivo: lo explican la ganancia y la pérdida, no las deudas del mismo asiento.
  v_def := pg_get_functiondef('public.flujo_efectivo(date)'::regprocedure);
  v_def := pg_temp.parchar(v_def, 'coalesce(g.cambio, false) as de_cambio', 'coalesce(g.cambio, false) or j.id is not null as de_cambio');
  v_def := pg_temp.parchar(v_def, 'left join regla g on g.cuenta_codigo = c.codigo where l.cuenta_id not in (select e.id from efe e))',
    'left join regla g on g.cuenta_codigo = c.codigo left join app.ajuste_cambio j on j.org_id = v_org and n.id in (j.asiento_id, j.anulacion_id)
    where l.cuenta_id not in (select e.id from efe e) and (j.id is null or c.clase in (''ingreso'', ''gasto'')))');
  execute v_def;

  -- En la conciliación, el ajuste no mueve dólares: vale en los dos lados. Y un pase de dólares entre cajas propias vale lo que dice su asiento.
  v_def := pg_get_functiondef('public.conciliacion(date)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '    where x.neto = 0 and x.neto_me = 0),', '    where x.neto = 0 and x.neto_me = 0
    union all
    select l.grupo, l.codigo, l.clave, l.aux, ''D'', l.bs, l.me from lib l
    where l.me = 0 and l.asiento_id in (select j.asiento_id from app.ajuste_cambio j where j.org_id = v_org union all select j.anulacion_id from app.ajuste_cambio j where j.org_id = v_org and j.anulacion_id is not null)),');
  v_def := pg_temp.parchar(v_def, 'case when k.moneda = ''BOB'' then m.delta
', 'case when k.moneda = ''BOB'' then m.delta
                when (select count(*) from app.caja p where p.org_id = v_org and p.id in (o.caja_id, o.caja_destino_id) and p.moneda = ''USD'') = 2 then coalesce(
                  (select sum(l.debe - l.haber) from app.asiento a join app.asiento_linea l on l.org_id = v_org and l.asiento_id = a.id
                   join app.cuenta c on c.org_id = v_org and c.id = l.cuenta_id and c.codigo = k.cuenta_codigo
                   where a.org_id = v_org and a.operacion_id = o.id), round(m.delta * o.tc, 2))
');
  execute v_def;

  -- En el informe a las bases, del ajuste solo cuenta lo que cambió el efectivo: ni las deudas ni el ahorro se cobraron o pagaron.
  v_def := pg_get_functiondef('public.informe_bases(date, date, boolean, integer)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '    with cta as materialized (', '    with fx as materialized (
      select j.asiento_id as id, 1 as signo from app.ajuste_cambio j where j.org_id = v_org
      union all select j.anulacion_id, -1 from app.ajuste_cambio j where j.org_id = v_org and j.anulacion_id is not null),
    cta as materialized (');
  v_def := pg_temp.parchar(v_def, '        and rl.importe is distinct from ''costo''), -- el costo de lo vendido no es dinero', '        and rl.importe is distinct from ''costo'' -- el costo de lo vendido no es dinero
        and asi.id <> all (array(select fx.id from fx))
      union all
      select x.id, 0, r.cuenta_id, r.centro_costo_id, null, null, x.bs
      from (select fx.id, fx.signo, sum(caj.bs) as bs from asi join fx on fx.id = asi.id join caj on caj.asiento_id = asi.id group by 1, 2 having sum(caj.bs) <> 0) x
      join lateral (select l.cuenta_id, l.centro_costo_id from app.asiento_linea l join app.cuenta c on c.org_id = v_org and c.id = l.cuenta_id
                    where l.org_id = v_org and l.asiento_id = x.id and c.clase = case when x.bs * x.signo > 0 then ''ingreso''::app.clase_cuenta else ''gasto'' end limit 1) r on true),');
  v_def := pg_temp.parchar(v_def, 'a.tipo = ''ajuste'' and a.operacion_id is null and a.fecha <= v_p[2]),', 'a.tipo = ''ajuste'' and a.operacion_id is null and a.fecha <= v_p[2] and a.id <> all (array(select fx.id from fx))),');
  v_def := pg_temp.parchar(v_def, 'join caj h on h.asiento_id = asi.id and h.bs < 0', 'join caj h on h.asiento_id = asi.id and h.bs < 0 where asi.id <> all (array(select fx.id from fx))');
  execute v_def;

  -- Anular el origen de una deuda ya ajustada: que el aviso nombre el ajuste y no un pago que no existe.
  v_def := pg_get_functiondef('app.obligacion_saldo_verificar()'::regprocedure);
  v_def := pg_temp.parchar(v_def, '  if v_d.moneda = ''USD'' and (v_s.me = 0) <> (v_s.bs = 0) then', '  if v_d.moneda = ''USD'' and v_s.me = 0 and v_s.bs <> 0 and app.cambio_de_deuda(new.org_id, v_d.id) is not null then
    raise exception ''La deuda % tiene un ajuste por tipo de cambio al %: anúlalo primero en Contabilidad, Ajuste por tipo de cambio.'', v_d.codigo, app.cambio_de_deuda(new.org_id, v_d.id) using errcode = ''P0001'';
  end if;
  if v_d.moneda = ''USD'' and (v_s.me = 0) <> (v_s.bs = 0) then');
  execute v_def;
  v_def := pg_get_functiondef('public.anular_asiento_obligacion(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '      raise exception ''la deuda % tiene pagos o movimientos vigentes: anúlalos antes que su origen'', v_d.codigo using errcode = ''P0001'';',
'      if v_d.moneda = ''USD'' and v_s.me = v_d.importe and app.cambio_de_deuda(v_org, v_d.id) is not null then
        raise exception ''La deuda % tiene un ajuste por tipo de cambio al %: anúlalo primero en Contabilidad, Ajuste por tipo de cambio.'', v_d.codigo, app.cambio_de_deuda(v_org, v_d.id) using errcode = ''P0001'';
      end if;
      raise exception ''la deuda % tiene pagos o movimientos vigentes: anúlalos antes que su origen'', v_d.codigo using errcode = ''P0001'';');
  execute v_def;

  v_def := pg_get_functiondef('app.cuenta_usos(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '    select ''el cierre de gestión'' from app.org o', '    select ''el ajuste por tipo de cambio'' from app.org o where o.id = p_org and p_codigo in (o.cambio_ganancia, o.cambio_perdida)
    union
    select ''el cierre de gestión'' from app.org o');
  execute v_def;
  v_def := pg_get_functiondef('app.cuenta_codigo_fijo(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, 'o.activo_ganancia, o.activo_perdida)', 'o.activo_ganancia, o.activo_perdida, o.cambio_ganancia, o.cambio_perdida)');
  execute v_def;
end $$;
