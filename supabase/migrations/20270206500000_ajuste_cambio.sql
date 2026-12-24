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
    group by c.codigo, c.nombre, l.persona_id, l.centro_costo_id, l.obligacion_id) x
  where round(x.me * p_tc, 2) <> x.bs
$$;
revoke all on function app.cambio_candado(uuid), app.cambio_calculo(uuid, date, numeric) from public, anon, authenticated;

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
    return jsonb_build_object('tc', null, 'ganancia', 0, 'perdida', 0, 'lineas', '[]'::jsonb);
  end if;
  return (select jsonb_build_object('tc', v_tc, 'ganancia', coalesce(sum(k.diferencia) filter (where k.diferencia > 0), 0), 'perdida', coalesce(-sum(k.diferencia) filter (where k.diferencia < 0), 0),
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
  -- Una deuda pagada del todo después de esa fecha ya no admite el ajuste: quedaría en bolivianos sin dólares.
  select string_agg(distinct d.codigo, ', ') into v_txt
  from app.cambio_calculo(v_org, p_fecha, v_tc) k join app.obligacion d on d.org_id = v_org and d.id = k.obligacion_id cross join lateral app.obligacion_saldo(v_org, d.id) s
  where k.me <> 0 and s.me = 0;
  if v_txt is not null then
    raise exception 'Se terminó de pagar después del %: %. Anula ese pago, registra el ajuste y vuelve a registrar el pago.', to_char(p_fecha, 'DD/MM/YYYY'), v_txt using errcode = 'P0001';
  end if;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('cuenta', k.codigo, 'debe', case when k.diferencia > 0 then k.diferencia end, 'haber', case when k.diferencia < 0 then -k.diferencia end,
           'importe_me', 0, 'tc', v_tc, 'persona_id', k.persona_id, 'obligacion_id', k.obligacion_id,
           'centro_costo', (select f.codigo from app.centro_costo f where f.org_id = v_org and f.id = k.centro_costo_id)))
           order by k.codigo collate "C", k.persona_id, k.obligacion_id),
         coalesce(sum(k.diferencia) filter (where k.diferencia > 0), 0), coalesce(-sum(k.diferencia) filter (where k.diferencia < 0), 0)
    into v_lineas, v_ganancia, v_perdida from app.cambio_calculo(v_org, p_fecha, v_tc) k;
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
  perform app.fijar_contexto_auditoria(v_motivo);
  v_rev := app.revertir_asiento(v_j.asiento_id, v_j.fecha, 'Anulación: ' || v_motivo);
  update app.ajuste_cambio j set anulacion_id = v_rev, anulada_motivo = v_motivo where j.org_id = v_org and j.id = p_id;
end $$;

revoke all on function public.guardar_cuentas_cambio(text, text, text), public.ajuste_cambio_configuracion(), public.ajuste_cambio_previo(date),
  public.registrar_ajuste_cambio(date, numeric, numeric), public.ajustes_cambio(), public.anular_ajuste_cambio(uuid, text) from public, anon;
grant execute on function public.guardar_cuentas_cambio(text, text, text), public.ajuste_cambio_configuracion(), public.ajuste_cambio_previo(date),
  public.registrar_ajuste_cambio(date, numeric, numeric), public.ajustes_cambio(), public.anular_ajuste_cambio(uuid, text) to authenticated;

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
    if v_medio > 0 and v_medio <= 1000 then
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

  v_def := pg_get_functiondef('app.cuenta_usos(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '    select ''el cierre de gestión'' from app.org o', '    select ''el ajuste por tipo de cambio'' from app.org o where o.id = p_org and p_codigo in (o.cambio_ganancia, o.cambio_perdida)
    union
    select ''el cierre de gestión'' from app.org o');
  execute v_def;
  v_def := pg_get_functiondef('app.cuenta_codigo_fijo(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, 'o.activo_ganancia, o.activo_perdida)', 'o.activo_ganancia, o.activo_perdida, o.cambio_ganancia, o.cambio_perdida)');
  execute v_def;
end $$;
