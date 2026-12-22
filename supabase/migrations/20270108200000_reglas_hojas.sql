-- Reglas de cobro de hojas y frecuencias, precio por gestión, ajuste de arqueo de una sola persona y feriados.
-- Plan: docs/plan-reglas-hojas.md. Cada función parte de su última versión (incluida la reescritura de 20270108100100_roles).
-- Sirve con datos: no borra ni reescribe operaciones, kardex ni asientos ya registrados.

-- ================================================================ A. Modalidades y mínimos
alter table app.parametro_gestion
  add column margen_hojas int not null default 12 check (margen_hojas between 0 and 52),
  add column minimo_radio_movil int not null default 52 check (minimo_radio_movil between 0 and 52),
  add column minimo_camioneta int not null default 52 check (minimo_camioneta between 0 and 52);

-- Vuelve el pago anual (volqueta) y entra la frecuencia de camioneta. 'frecuencia_volqueta' deja de ser un uso de concepto:
-- las filas del kardex cobradas así se conservan y siguen contando como semanas pagadas.
alter table app.concepto drop constraint concepto_uso_valor, drop constraint concepto_uso_naturaleza;
update app.concepto set uso = null, activo = false where uso = 'frecuencia_volqueta';
alter table app.concepto add constraint concepto_uso_valor
  check (uso in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta', 'deuda_entrada', 'deuda_salida'));
alter table app.concepto add constraint concepto_uso_naturaleza check (uso is null
  or (uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre)
  or (uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta')
      and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not importe_libre)
  or (uso = 'deuda_entrada' and naturaleza = 'cobro_cxc' and importe_libre and serie not in ('HR', 'AH', 'EG'))
  or (uso = 'deuda_salida' and naturaleza = 'egreso' and importe_libre and serie = 'EG'));

alter table app.kardex_cobro drop constraint kardex_cobro_tipo_check, drop constraint kardex_cobro_semana_tipo;
alter table app.kardex_cobro
  add constraint kardex_cobro_tipo_check check (tipo in ('nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta', 'frecuencia_anual', 'frecuencia_camioneta')),
  add constraint kardex_cobro_semana_tipo check (semana is null or tipo in ('nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta', 'frecuencia_camioneta'));
-- Una gestión se paga una sola vez por año. Ya existe desde 20261224; se deja explícito.
create unique index if not exists kardex_cobro_anual on app.kardex_cobro (org_id, vehiculo_id, gestion) where tipo = 'frecuencia_anual' and anulada_por is null;

CREATE OR REPLACE FUNCTION app.cobra_modalidad(p_modalidad text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ select case p_modalidad when 'hoja_ruta' then 'hoja' when 'camioneta' then 'frecuencia_camioneta' when 'radio_movil' then 'frecuencia_semanal'
                              when 'volqueta' then 'frecuencia_anual' end $function$
;

CREATE OR REPLACE FUNCTION app.concepto_uso_validar()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.serie in ('CXC', 'CXP') then
    raise exception 'la serie % es de las deudas: elige otra serie para el concepto', new.serie using errcode = 'P0001';
  end if;
  if new.uso is not null and not (
       (new.uso = 'ahorro' and new.naturaleza = 'ahorro' and new.importe_libre)
       or (new.uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta') and new.naturaleza in ('ingreso_libre', 'ingreso_restringido') and not new.importe_libre)
       or (new.uso = 'deuda_entrada' and new.naturaleza = 'cobro_cxc' and new.importe_libre and new.serie not in ('HR', 'AH', 'EG'))
       or (new.uso = 'deuda_salida' and new.naturaleza = 'egreso' and new.importe_libre and new.serie = 'EG')) then
    raise exception 'el uso hoja exige un concepto de ingreso (libre o restringido) con tarifa (importe_libre = false), igual que nivelacion, frecuencia_semanal, frecuencia_anual '
      'y frecuencia_camioneta; el uso ahorro, naturaleza ahorro con importe libre; deuda_entrada, naturaleza cobro_cxc con importe libre y una serie que no sea HR, AH ni EG; '
      'deuda_salida, naturaleza egreso con importe libre y serie EG. Quita o mueve el uso con fijar_uso_concepto' using errcode = 'P0001';
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION app.faltante_hojas_a(p_org uuid, p_vehiculo uuid, p_gestion integer, p_extra integer DEFAULT 0, p_corte date DEFAULT NULL::date, p_limite date DEFAULT NULL::date)
 RETURNS TABLE(estado text, base integer, nivelado integer, minimo integer, faltante integer, exento boolean, previas integer, tarde integer, motivo text)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_prev app.hoja_previa;
  v_ini date := app.inicio_gestion(p_org, p_gestion);
  v_min int;
  v_cero int;
  v_margen int;
  v_radio int;
  v_camioneta int;
  v_mia text;       -- lo que cobra hoy la modalidad del vehículo
  v_sem int;        -- semanas pagadas (con las previas)
  v_niv int;        -- semanas niveladas
  v_tarde int;
  v_anual int;      -- pago anual vigente (0 o 1)
  v_base int;
  v_hecho int;
  v_minimo int;
  v_falta int;
  v_otras text[];
  v_otra int;
  v_propia boolean;
  v_estado text;
  v_motivo text;
begin
  select * into v_prev from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion;
  select coalesce(max(pg.minimo_hojas), 48), coalesce(max(pg.minimo_hojas_cero), 52), coalesce(max(pg.margen_hojas), 12),
         coalesce(max(pg.minimo_radio_movil), 52), coalesce(max(pg.minimo_camioneta), 52)
    into v_min, v_cero, v_margen, v_radio, v_camioneta
  from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = p_org and g.anio = p_gestion;
  if v_prev.exento then
    return query select 'al_dia', 0, 0, 0, 0, true, 0, 0, v_prev.motivo;
    return;
  end if;
  if v_prev.vehiculo_id is null then
    if (select (o.created_at at time zone o.zona_horaria)::date from app.org o where o.id = p_org) > v_ini then
      return query select 'sin_datos', 0, 0, 0, 0, false, 0, 0, null::text;
      return;
    end if;
    if (select (v.created_at at time zone o.zona_horaria)::date from app.vehiculo v join app.org o on o.id = v.org_id
        where v.org_id = p_org and v.id = p_vehiculo) > v_ini + 363 then
      -- Una baja y un alta con la misma placa no es un vehículo nuevo: si esa placa ya circulaba en la gestión, la contadora carga lo que corresponda.
      -- Cargado tarde: su placa o su titular ya valían antes del fin de G. Y una baja y un alta con la misma placa tampoco es un vehículo nuevo.
      if exists (select 1 from app.vehiculo_placa x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.titularidad x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.vehiculo_placa mp join app.vehiculo_placa vp on vp.org_id = mp.org_id and vp.placa = mp.placa and vp.vehiculo_id <> mp.vehiculo_id
                 where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo and vp.vigente_desde <= v_ini + 363
                   and (vp.vigente_hasta is null or vp.vigente_hasta >= v_ini)) then
        return query select 'sin_datos', 0, 0, 0, 0, false, 0, 0, null::text;
        return;
      end if;
      return query select 'al_dia', 0, 0, 0, 0, true, 0, 0, 'El vehículo se registró después de terminar la gestión'::text;
      return;
    end if;
  end if;
  select coalesce(v_prev.hojas, 0) + p_extra + count(*)::int into v_sem
  from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and (p_corte is null or o.fecha <= p_corte);
  select coalesce(sum(c.cantidad) filter (where c.tipo <> 'frecuencia_anual' and (p_limite is null or o.fecha <= p_limite)), 0)::int,
         coalesce(sum(case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end) filter (where p_limite is not null and o.fecha > p_limite), 0)::int,
         count(*) filter (where c.tipo = 'frecuencia_anual' and (p_limite is null or o.fecha <= p_limite))::int
    into v_niv, v_tarde, v_anual
  from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
  where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana is null and c.anulada_por is null
    and (p_corte is null or o.fecha <= p_corte);
  select app.cobra_modalidad(v.modalidad) into v_mia from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo;

  if v_mia = 'frecuencia_anual' then
    -- La volqueta paga la gestión de una vez: se cuenta en pagos (1), no en semanas. 52 previas = ya la pagó antes del sistema.
    v_base := case when coalesce(v_prev.hojas, 0) >= 52 then 1 else 0 end;
    v_hecho := v_anual;
    v_minimo := 1;
  else
    v_base := v_sem;
    v_hecho := v_niv + 52 * v_anual;
    v_minimo := case v_mia when 'frecuencia_semanal' then v_radio when 'frecuencia_camioneta' then v_camioneta
                  -- hoja de ruta: si compró algo y le faltan hasta `margen` para llegar al total, completa hasta el mínimo; si no, hasta el total
                  else case when v_sem > 0 and v_cero - v_sem <= v_margen then v_min else v_cero end end;
  end if;
  v_falta := greatest(0, v_minimo - v_base - v_hecho);
  v_estado := case when v_falta > 0 then 'falta' else 'al_dia' end;

  -- Cambio de modalidad: una gestión pagada solo con otra modalidad se juzga con el mínimo de aquella, aunque con la de hoy no
  -- falte nada. Si no queda completa, se revisa a mano (nunca se cobra a ciegas).
  select coalesce(bool_or(x.f = v_mia), false) or p_extra > 0, array_agg(distinct x.f) filter (where x.f <> v_mia) into v_propia, v_otras
  from (select 'hoja' as f from app.kardex_hoja h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulada_por is null
        union all
        select case c.tipo when 'nivelacion' then 'hoja' else c.tipo end from app.kardex_cobro c
        where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.anulada_por is null) x;
  -- Lo que le falta con la modalidad en la que más cerca quedó (null si no hay pagos solo de otra).
  select case when count(*) > 0 then greatest(0, min(case f when 'hoja' then case when v_sem > 0 and v_cero - v_sem <= v_margen then v_min else v_cero end
                                when 'frecuencia_semanal' then v_radio when 'frecuencia_camioneta' then v_camioneta
                                when 'frecuencia_volqueta' then v_min else 52 end) - v_sem - v_niv - 52 * v_anual) end
    into v_otra
  from unnest(v_otras) f where not v_propia;
  -- La volqueta que niveló la gestión cuando pagaba por semana ya la completó.
  if v_otra = 0 or (v_mia = 'frecuencia_anual' and v_falta > 0 and v_niv > 0 and v_sem + v_niv >= v_min) then
    v_estado := 'al_dia';
    v_falta := 0;
  elsif v_otra > 0 or (v_mia = 'frecuencia_anual' and v_falta > 0 and coalesce(v_prev.hojas, 0) between 1 and 51) then
    v_estado := 'revisar';
    v_falta := coalesce(nullif(v_falta, 0), v_otra);
    v_motivo := 'Se pagó en parte con otra modalidad: Contabilidad tiene que revisar esta gestión';
  end if;
  return query select v_estado, v_base, v_hecho, v_minimo, v_falta, false, coalesce(v_prev.hojas, 0), v_tarde, v_motivo;
end $function$
;

-- La gestión más antigua en la que este vehículo tiene algo anotado o cobrado.
create function app.primera_gestion(p_org uuid, p_vehiculo uuid) returns int
language sql stable set search_path = ''
as $$
  select min(x.g)
  from (select hp.gestion as g from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo
        union all
        select h.gestion from app.kardex_hoja h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.anulada_por is null
        union all
        select c.gestion from app.kardex_cobro c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.anulada_por is null) x
$$;
revoke execute on function app.primera_gestion(uuid, uuid) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION app.hojas_debidas(p_org uuid, p_vehiculo uuid, p_antes integer, p_extra integer DEFAULT 0)
 RETURNS TABLE(gestion integer, estado text, faltante integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with d as (select app.primera_gestion(p_org, p_vehiculo) as primera)
  select g.g, f.estado, f.faltante
  from (select hp.gestion as g from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion < p_antes
        union
        select generate_series(extract(year from o.created_at at time zone o.zona_horaria)::int, p_antes - 1) from app.org o where o.id = p_org
        union
        select p_antes - 1
        union
        select generate_series(d.primera, p_antes - 1) from d) g
  cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, g.g, case when g.g = p_antes - 1 then p_extra else 0 end) f
  -- Sin datos se informa la gestión anterior y cualquier hueco desde la primera con datos: un hueco no se salta en silencio.
  where f.estado in ('falta', 'revisar') or (f.estado = 'sin_datos' and (g.g = p_antes - 1 or g.g >= (select d.primera from d)))
  order by g.g
$function$
;

-- ================================================================ B. Precio de cada gestión
-- Pagos anuales que debe un vehículo, de la gestión más antigua a la más nueva: las anteriores, la de hoy y, si ya se cobra su
-- primera semana, la siguiente.
create function app.anual_debidas(p_org uuid, p_vehiculo uuid, p_hoy date)
returns table (gestion int, estado text)
language sql stable set search_path = ''
as $$
  with c as (select min(s.gestion) as actual, max(s.gestion) as ultima from app.semanas_cobrables(p_org, p_hoy) s)
  select d.gestion, d.estado from c cross join lateral app.hojas_debidas(p_org, p_vehiculo, c.actual) d
  union all
  select g.g, f.estado from c cross join lateral generate_series(c.actual, c.ultima) g (g)
  cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, g.g) f where f.estado <> 'al_dia'
  order by 1
$$;
revoke execute on function app.anual_debidas(uuid, uuid, date) from public, anon, authenticated;

-- Precio de cada gestión: la nivelación y el pago anual de la gestión G cuestan lo que regía el último día de G (el domingo antes
-- de que empiece la siguiente), no lo de hoy. Mientras G no terminó, rige la fecha del cobro. Se reconoce por el uso del concepto y la
-- línea (con gestión y sin semana): la fecha nunca llega desde fuera, la pone la base.
create function app.fecha_precio(p_org uuid, p_uso text, p_semana int, p_gestion int, p_fecha date) returns date
language sql stable set search_path = ''
as $$
  select case when p_uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta') and p_semana is null and p_gestion is not null
              then least(app.inicio_gestion(p_org, p_gestion + 1) - 1, p_fecha) else p_fecha end
$$;
revoke execute on function app.fecha_precio(uuid, text, int, int, date) from public, anon, authenticated;

create function app.precio_gestion(p_org uuid, p_uso text, p_gestion int, p_hoy date) returns numeric
language sql stable set search_path = ''
as $$ select app.precio_uso(p_org, p_uso, app.fecha_precio(p_org, p_uso, null, p_gestion, p_hoy)) $$;
revoke execute on function app.precio_gestion(uuid, text, int, date) from public, anon, authenticated;

-- Con qué fecha se tomó el precio de una línea de nivelación o de pago anual (null: la de la operación). La escribe solo el trigger.
alter table app.operacion_linea add column fecha_precio date;
-- Reparto por fondo de un precio cargado con fecha pasada: [{fondo, importe}] por unidad. Lo escribe solo guardar_tarifa.
alter table app.tarifa add column reparto jsonb check (reparto is null or jsonb_typeof(reparto) = 'array');
-- Entre la regla y el reparto de la tarifa manda lo guardado al final: hora real, no la del inicio de la transacción.
alter table app.regla_contable alter column created_at set default clock_timestamp();

-- Última versión: 20261223100000_reparto_fondos.sql (sin cambios salvo el final): un fondo que reparte un precio guardado no se cierra.
create or replace function app.centro_costo_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_precio text;
begin
  if new.codigo <> old.codigo or new.vigente_desde <> old.vigente_desde then
    raise exception 'el código y el inicio de vigencia de un fondo no cambian' using errcode = 'P0001';
  end if;
  if new.vigente_hasta is not null and new.vigente_hasta is distinct from old.vigente_hasta then
    if exists (
         select 1 from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
         where l.org_id = new.org_id and l.centro_costo_id = new.id and a.fecha > new.vigente_hasta
           and a.revierte_a is null and a.tipo not in ('cierre', 'traspaso_plan')) then
      raise exception 'el fondo tiene asientos posteriores al %', new.vigente_hasta using errcode = 'P0001';
    end if;
    if exists (
         select 1 from app.operacion_linea l join app.operacion_pendiente o on o.org_id = l.org_id and o.id = l.operacion_id
         where l.org_id = new.org_id and l.centro_costo_id = new.id and o.fecha > new.vigente_hasta and o.revierte_a is null) then
      raise exception 'el fondo tiene operaciones pendientes de contabilizar posteriores al %', new.vigente_hasta using errcode = 'P0001';
    end if;
    if exists (
         select 1 from app.regla_linea_fondo f
         join app.regla_linea l on l.org_id = f.org_id and l.id = f.regla_linea_id
         join app.regla_contable r on r.org_id = l.org_id and r.id = l.regla_id
         where f.org_id = new.org_id and f.centro_costo_id = new.id and r.reemplazada_en is null
           and app.regla_sin_sucesora(r.org_id, r.concepto_id, r.sentido, r.moneda, r.vigente_desde, new.vigente_hasta + 1)) then
      raise exception 'una regla contable reparte a este fondo después del %: crea antes una versión de la regla sin este fondo, desde el % o antes',
        new.vigente_hasta, new.vigente_hasta + 1 using errcode = 'P0001';
    end if;
    -- El reparto de un precio se usa al cobrar gestiones pasadas, sin fecha límite.
    select format('%s, precio de Bs %s del %s', k.codigo, to_char(t.precio, 'FM999999999999990.00'), to_char(t.vigente_desde, 'DD/MM/YYYY')) into v_precio
    from app.tarifa t join app.concepto k on k.org_id = t.org_id and k.id = t.concepto_id
    where t.org_id = new.org_id and t.reparto @> jsonb_build_array(jsonb_build_object('fondo', new.codigo))
    order by k.codigo, t.vigente_desde limit 1;
    if found then
      raise exception 'el fondo reparte un precio guardado (%): corrige antes el reparto de ese precio en Conceptos y tarifas', v_precio using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

CREATE OR REPLACE FUNCTION app.registrar_operacion(p_datos jsonb, p_contabilizar boolean DEFAULT true)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_perm text[] := array['idempotency_key', 'sentido', 'caja', 'caja_destino', 'importe_destino', 'fecha', 'tc', 'tc_real',
                         'persona_id', 'vehiculo_id', 'numero_externo', 'contingencia', 'grupo_id', 'lineas', 'retenciones'];
  v_perm_l text[] := array['concepto', 'cantidad', 'precio', 'importe', 'costo_unitario', 'fondo', 'semana', 'gestion'];
  v_perm_r text[] := array['cuenta', 'base', 'importe', 'respaldo'];
  v_k text;
  v_key text;
  v_huella text;
  v_prev app.operacion;
  v_fecha date;
  v_sentido text;
  v_caja uuid;
  v_dest uuid;
  v_imp_dest numeric;
  v_moneda text;
  v_tc numeric;
  v_tc_real numeric;
  v_pers uuid;
  v_veh uuid;
  v_grupo uuid;
  v_ext text;
  v_cont boolean;
  v_lineas jsonb[] := '{}'::jsonb[];
  v_rets jsonb[] := '{}'::jsonb[];
  v_l jsonb;
  v_n int;
  v_id uuid;
  v_cant numeric;
  v_prec numeric;
  v_imp numeric;
  v_sum numeric := 0;
  v_ret numeric := 0;
  v_serie text;
  v_series int;
  v_fondos uuid[];
  v_conceptos uuid[];
  v_libre boolean;
  v_cod text;
  v_uso text;
  v_fp date;
begin
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'los datos de la operación deben ser un objeto' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'clave desconocida %', v_k using errcode = 'P0001';
  end loop;

  -- Forma de los datos (sin leer ni bloquear nada).
  if jsonb_typeof(p_datos -> 'idempotency_key') is distinct from 'string' or btrim(p_datos ->> 'idempotency_key') = ''
     or length(p_datos ->> 'idempotency_key') > 100 then
    raise exception 'idempotency_key es obligatoria (texto de hasta 100 caracteres)' using errcode = 'P0001';
  end if;
  v_key := p_datos ->> 'idempotency_key';
  v_sentido := p_datos ->> 'sentido';
  if jsonb_typeof(p_datos -> 'sentido') is distinct from 'string' or v_sentido not in ('entrada', 'salida') then
    raise exception 'sentido debe ser entrada o salida' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_datos -> 'caja') is distinct from 'string' then
    raise exception 'la caja es obligatoria (código)' using errcode = 'P0001';
  end if;
  if p_datos ? 'fecha' and (jsonb_typeof(p_datos -> 'fecha') <> 'string' or not pg_input_is_valid(p_datos ->> 'fecha', 'date')) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  v_fecha := (p_datos ->> 'fecha')::date;
  if v_fecha is not null and not isfinite(v_fecha) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  v_tc := app.num_json(p_datos -> 'tc', 'tc', 6);
  v_tc_real := app.num_json(p_datos -> 'tc_real', 'tc_real', 6);
  v_imp_dest := app.num_json(p_datos -> 'importe_destino', 'importe_destino', 2);
  if coalesce(jsonb_typeof(p_datos -> 'caja_destino') = 'string', false) <> (v_imp_dest is not null) then
    raise exception 'caja_destino e importe_destino van juntos' using errcode = 'P0001';
  end if;
  if p_datos ? 'caja_destino' and jsonb_typeof(p_datos -> 'caja_destino') not in ('string', 'null') then
    raise exception 'la caja destino se indica por código' using errcode = 'P0001';
  end if;
  foreach v_k in array array['persona_id', 'vehiculo_id', 'grupo_id'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) <> 'null'
       and (jsonb_typeof(p_datos -> v_k) <> 'string' or not pg_input_is_valid(p_datos ->> v_k, 'uuid')) then
      raise exception '% inválido', v_k using errcode = 'P0001';
    end if;
  end loop;
  v_pers := (p_datos ->> 'persona_id')::uuid;
  v_veh := (p_datos ->> 'vehiculo_id')::uuid;
  v_grupo := (p_datos ->> 'grupo_id')::uuid;
  if p_datos ? 'numero_externo' and jsonb_typeof(p_datos -> 'numero_externo') not in ('string', 'null') then
    raise exception 'numero_externo debe ser texto' using errcode = 'P0001';
  end if;
  v_ext := nullif(btrim(p_datos ->> 'numero_externo'), '');
  if p_datos ? 'contingencia' and jsonb_typeof(p_datos -> 'contingencia') <> 'boolean' then
    raise exception 'contingencia debe ser booleano' using errcode = 'P0001';
  end if;
  v_cont := coalesce((p_datos ->> 'contingencia')::boolean, false);

  if jsonb_typeof(p_datos -> 'lineas') is distinct from 'array' or jsonb_array_length(p_datos -> 'lineas') not between 1 and 50 then
    raise exception 'lineas debe ser una lista de 1 a 50' using errcode = 'P0001';
  end if;
  v_n := 0;
  for v_l in select value from jsonb_array_elements(p_datos -> 'lineas') loop
    v_n := v_n + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception 'línea %: no es un objeto', v_n using errcode = 'P0001';
    end if;
    for v_k in select k from jsonb_object_keys(v_l) k where k <> all (v_perm_l) order by k loop
      raise exception 'línea %: clave desconocida %', v_n, v_k using errcode = 'P0001';
    end loop;
    if jsonb_typeof(v_l -> 'concepto') is distinct from 'string' then
      raise exception 'línea %: el concepto es obligatorio (código)', v_n using errcode = 'P0001';
    end if;
    if v_l ? 'fondo' and jsonb_typeof(v_l -> 'fondo') not in ('string', 'null') then
      raise exception 'línea %: el fondo se indica por código', v_n using errcode = 'P0001';
    end if;
    foreach v_k in array array['semana', 'gestion'] loop
      if v_l ? v_k and jsonb_typeof(v_l -> v_k) <> 'null' then
        if jsonb_typeof(v_l -> v_k) <> 'number' then
          raise exception 'línea %: % debe ser un entero', v_n, v_k using errcode = 'P0001';
        elsif (v_l ->> v_k)::numeric <> trunc((v_l ->> v_k)::numeric) then
          raise exception 'línea %: % debe ser un entero', v_n, v_k using errcode = 'P0001';
        end if;
      end if;
    end loop;
    v_cant := coalesce(app.num_json(v_l -> 'cantidad', 'cantidad', 4), 1);
    v_prec := app.num_json(v_l -> 'precio', 'precio', 2);
    v_imp := app.num_json(v_l -> 'importe', 'importe', 2);
    -- Sin precio ni importe se decide con el concepto ya bloqueado: si cobra por tarifa, el precio sale de ella.
    if v_imp is null and v_prec is not null then
      v_imp := round(v_cant * v_prec, 2);
    end if;
    v_lineas[v_n] := jsonb_build_object('n', v_n, 'concepto', v_l ->> 'concepto', 'cantidad', v_cant, 'precio', v_prec, 'importe', v_imp,
      'costo_unitario', app.num_json(v_l -> 'costo_unitario', 'costo_unitario', 4), 'fondo', v_l ->> 'fondo',
      'semana', (v_l ->> 'semana')::int, 'gestion', (v_l ->> 'gestion')::int);
  end loop;
  if p_datos ? 'retenciones' then
    if jsonb_typeof(p_datos -> 'retenciones') <> 'array' or jsonb_array_length(p_datos -> 'retenciones') > 20 then
      raise exception 'retenciones debe ser una lista de hasta 20' using errcode = 'P0001';
    end if;
    v_n := 0;
    for v_l in select value from jsonb_array_elements(p_datos -> 'retenciones') loop
      v_n := v_n + 1;
      if jsonb_typeof(v_l) <> 'object' then
        raise exception 'retención %: no es un objeto', v_n using errcode = 'P0001';
      end if;
      for v_k in select k from jsonb_object_keys(v_l) k where k <> all (v_perm_r) order by k loop
        raise exception 'retención %: clave desconocida %', v_n, v_k using errcode = 'P0001';
      end loop;
      if jsonb_typeof(v_l -> 'cuenta') is distinct from 'string' or jsonb_typeof(v_l -> 'respaldo') is distinct from 'string' then
        raise exception 'retención %: cuenta (código) y respaldo son obligatorios', v_n using errcode = 'P0001';
      end if;
      v_imp := app.num_json(v_l -> 'importe', 'importe', 2);
      if v_imp is null or v_imp = 0 then
        raise exception 'retención %: el importe debe ser mayor que cero', v_n using errcode = 'P0001';
      end if;
      v_ret := v_ret + v_imp;
      v_rets[v_n] := jsonb_build_object('n', v_n, 'cuenta', v_l ->> 'cuenta', 'base', app.num_json(v_l -> 'base', 'base', 2),
                                        'importe', v_imp, 'respaldo', btrim(v_l ->> 'respaldo'));
    end loop;
  end if;
  v_huella := md5(p_datos::text);

  -- 0) Clave de idempotencia: dos sesiones con la misma clave se serializan y la segunda ve la operación de la primera.
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_prev from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    if v_prev.huella is distinct from v_huella then
      raise exception 'la clave de idempotencia % ya se usó con otros datos', v_key using errcode = 'P0001';
    end if;
    return v_prev.id;
  end if;

  -- 1) plan (compartido) 2) periodo 3) cajas por id
  perform app.bloquear_plan_compartido(v_org);
  v_fecha := coalesce(v_fecha, app.hoy(v_org));
  if v_fecha > app.hoy(v_org) then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, v_fecha);
  select k.id into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_datos -> 'caja_destino') = 'string' then
    if v_sentido <> 'salida' then
      raise exception 'un cambio o traspaso entre cajas es una salida de la caja de origen' using errcode = 'P0001';
    end if;
    select k.id into v_dest from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja_destino';
    if not found then
      raise exception 'caja % no encontrada', p_datos ->> 'caja_destino' using errcode = 'P0002';
    end if;
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_caja, v_dest) order by k.id for update;
  select k.moneda into v_moneda from app.caja k where k.org_id = v_org and k.id = v_caja;
  if v_moneda = 'USD' and v_tc is null then
    raise exception 'una operación en USD exige tc' using errcode = 'P0001';
  end if;

  -- 4) conceptos (por id), personas, vehículos y fondos
  select array_agg(distinct k.id), count(distinct k.serie), min(k.serie) into v_conceptos, v_series, v_serie
  from app.concepto k where k.org_id = v_org and k.codigo in (select x ->> 'concepto' from unnest(v_lineas) x);
  if coalesce(array_length(v_conceptos, 1), 0) <> (select count(distinct x ->> 'concepto') from unnest(v_lineas) x) then
    raise exception 'concepto no encontrado' using errcode = 'P0002';
  end if;
  perform 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) order by k.id for share;
  -- Releído con el bloqueo: un concepto pudo cambiar de serie o desactivarse mientras se esperaba.
  select count(distinct k.serie), min(k.serie) into v_series, v_serie from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos);
  if v_series <> 1 then
    raise exception 'los conceptos de una operación deben ser de una sola serie' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) and not k.activo) then
    raise exception 'hay un concepto inactivo' using errcode = 'P0001';
  end if;
  -- Precio de las líneas: libre (el payload debe traer precio o importe) o el de la tarifa vigente a la fecha de la operación
  -- (no a hoy: recibos de contingencia), con el concepto ya bloqueado FOR SHARE.
  for v_i in 1 .. array_length(v_lineas, 1) loop
    v_l := v_lineas[v_i];
    select k.importe_libre, k.codigo into v_libre, v_cod from app.concepto k where k.org_id = v_org and k.codigo = v_l ->> 'concepto';
    if v_libre then
      if v_l ->> 'importe' is null then
        raise exception 'línea %: indica el importe o el precio', v_i using errcode = 'P0001';
      end if;
    else
      if v_moneda <> 'BOB' then
        raise exception 'el concepto % cobra por tarifa: solo en caja BOB', v_cod using errcode = 'P0001';
      end if;
      if v_sentido <> 'entrada' or v_dest is not null then
        raise exception 'línea %: el concepto % cobra por tarifa: solo en ventas (entrada, sin caja destino)', v_i, v_cod using errcode = 'P0001';
      end if;
      if (v_l ->> 'cantidad')::numeric <> trunc((v_l ->> 'cantidad')::numeric) then
        raise exception 'línea %: el concepto % cobra por tarifa: la cantidad debe ser entera', v_i, v_cod using errcode = 'P0001';
      end if;
      select k.uso into v_uso from app.concepto k where k.org_id = v_org and k.codigo = v_cod;
      v_fp := app.fecha_precio(v_org, v_uso, (v_l ->> 'semana')::int, (v_l ->> 'gestion')::int, v_fecha);
      select t.precio into v_prec from app.tarifa t join app.concepto k on k.org_id = t.org_id and k.id = t.concepto_id
      where t.org_id = v_org and k.codigo = v_cod and t.vigente_desde <= v_fp order by t.vigente_desde desc limit 1;
      if not found then
        raise exception 'el concepto % no tiene tarifa vigente al %', v_cod, v_fp using errcode = 'P0001';
      end if;
      v_cant := (v_l ->> 'cantidad')::numeric;
      if ((v_l ->> 'precio') is not null and (v_l ->> 'precio')::numeric <> v_prec)
         or ((v_l ->> 'importe') is not null and (v_l ->> 'importe')::numeric <> round(v_cant * v_prec, 2)) then
        raise exception 'línea %: el concepto % cobra por tarifa (Bs %): omite el precio y el importe o usa los de la tarifa', v_i, v_cod, v_prec using errcode = 'P0001';
      end if;
      v_lineas[v_i] := v_l || jsonb_build_object('precio', v_prec, 'importe', round(v_cant * v_prec, 2));
    end if;
    v_sum := v_sum + (v_lineas[v_i] ->> 'importe')::numeric;
  end loop;
  if v_sentido = 'entrada' and exists (
       select 1 from unnest(v_lineas) x join app.concepto k on k.org_id = v_org and k.codigo = x ->> 'concepto'
       where k.naturaleza = 'material' and x ->> 'costo_unitario' is null) then
    raise exception 'una venta de material exige costo_unitario en cada línea (0 si no tiene costo)' using errcode = 'P0001';
  end if;
  if v_pers is null and exists (select 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) and k.exige_persona) then
    raise exception 'el concepto exige persona' using errcode = 'P0001';
  end if;
  if v_pers is not null then
    perform 1 from app.persona p where p.org_id = v_org and p.id = v_pers for share;
    if not found then
      raise exception 'persona no encontrada' using errcode = 'P0002';
    end if;
  end if;
  if v_veh is not null then
    perform 1 from app.vehiculo v where v.org_id = v_org and v.id = v_veh for share;
    if not found then
      raise exception 'vehículo no encontrado' using errcode = 'P0002';
    end if;
  end if;
  select array_agg(distinct f.id) into v_fondos from app.centro_costo f
  where f.org_id = v_org and (f.codigo in (select x ->> 'fondo' from unnest(v_lineas) x)
                              or f.id in (select k.centro_costo_id from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos)));
  if (select count(distinct x ->> 'fondo') from unnest(v_lineas) x) > (select count(*) from app.centro_costo f
       where f.org_id = v_org and f.codigo in (select x ->> 'fondo' from unnest(v_lineas) x)) then
    raise exception 'fondo no encontrado' using errcode = 'P0002';
  end if;
  perform 1 from app.centro_costo f where f.org_id = v_org and f.id = any (v_fondos) order by f.id for share;

  -- 5) serie del documento (el número se toma al final: la fila de la serie se retiene hasta el COMMIT)
  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, tc_real,
                             persona_id, vehiculo_id, serie, numero, numero_externo, contingencia, idempotency_key, huella, grupo_id)
  values (v_org, v_fecha, v_sentido, v_caja, v_dest, v_moneda, v_sum - v_ret, v_imp_dest, v_tc, v_tc_real,
          v_pers, v_veh, v_serie, app.siguiente_numero(v_serie, v_fecha), v_ext, v_cont, v_key, v_huella, v_grupo)
  returning id into v_id;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion)
  select v_org, v_id, x.n, k.id, x.cantidad, x.precio, x.importe, x.costo_unitario, coalesce(f.id, k.centro_costo_id), x.semana, x.gestion
  from jsonb_to_recordset(to_jsonb(v_lineas)) as x (n int, concepto text, cantidad numeric, precio numeric, importe numeric,
                                                  costo_unitario numeric, fondo text, semana int, gestion int)
  join app.concepto k on k.org_id = v_org and k.codigo = x.concepto
  left join app.centro_costo f on f.org_id = v_org and f.codigo = x.fondo
  order by x.n;
  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo)
  select v_org, v_id, x.n, x.cuenta, x.base, x.importe, x.respaldo
  from jsonb_to_recordset(to_jsonb(v_rets)) as x (n int, cuenta text, base numeric, importe numeric, respaldo text)
  order by x.n;
  perform app.operacion_verificar_id(v_org, v_id);

  if p_contabilizar then
    perform app.contabilizar_operacion(v_id);
  end if;
  return v_id;
end $function$
;

CREATE OR REPLACE FUNCTION app.operacion_hija_validar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_o app.operacion;
  v_k app.concepto;
  v_f app.centro_costo;
  v_plan uuid;
  v_c app.cuenta;
  v_precio numeric;
  v_fp date;
begin
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  if not found or v_o.txid <> pg_current_xact_id() or v_o.created_at <> now() then
    raise exception 'las líneas solo se agregan en la transacción que crea la operación' using errcode = 'P0001';
  end if;
  if tg_table_name = 'operacion_linea' then
    new.fecha_precio := null; -- nadie la manda desde fuera
    select * into v_k from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id for share;
    if not found then
      raise exception 'concepto no encontrado' using errcode = 'P0002';
    end if;
    -- La anulación copia las líneas del original: no exige concepto activo ni fondo vigente.
    if v_o.revierte_a is null then
      if not v_k.activo and v_o.origen is distinct from 'arqueo_ajuste' then
        raise exception 'el concepto % está inactivo', v_k.codigo using errcode = 'P0001';
      end if;
      -- Concepto con tarifa: el precio es el vigente a la fecha de la operación (también por SQL directo; el concepto ya está bloqueado).
      if not v_k.importe_libre then
        if v_o.moneda <> 'BOB' then
          raise exception 'el concepto % cobra por tarifa: solo en caja BOB', v_k.codigo using errcode = 'P0001';
        end if;
        -- Un traspaso o cambio siempre es salida (check de la tabla): basta el sentido.
        if v_o.sentido <> 'entrada' then
          raise exception 'el concepto % cobra por tarifa: solo en ventas (entrada, sin caja destino)', v_k.codigo using errcode = 'P0001';
        end if;
        if new.cantidad <> trunc(new.cantidad) then
          raise exception 'el concepto % cobra por tarifa: la cantidad debe ser entera', v_k.codigo using errcode = 'P0001';
        end if;
        v_fp := app.fecha_precio(new.org_id, v_k.uso, new.semana, new.gestion, v_o.fecha);
        select t.precio into v_precio from app.tarifa t
        where t.org_id = new.org_id and t.concepto_id = new.concepto_id and t.vigente_desde <= v_fp order by t.vigente_desde desc limit 1;
        if not found then
          raise exception 'el concepto % no tiene tarifa vigente al %', v_k.codigo, v_fp using errcode = 'P0001';
        end if;
        if v_k.uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta') and new.semana is null and new.gestion is not null then
          new.fecha_precio := v_fp;
        end if;
        if new.precio is distinct from v_precio then
          raise exception 'el concepto % cobra por tarifa (Bs %): la línea no puede llevar otro precio', v_k.codigo, v_precio using errcode = 'P0001';
        end if;
      end if;
      if new.centro_costo_id is not null then
        select * into v_f from app.centro_costo f where f.org_id = new.org_id and f.id = new.centro_costo_id for share;
        if not found then
          raise exception 'fondo no encontrado' using errcode = 'P0002';
        end if;
        if v_o.fecha not between v_f.vigente_desde and coalesce(v_f.vigente_hasta, 'infinity') then
          raise exception 'el fondo % no está vigente al %', v_f.codigo, v_o.fecha using errcode = 'P0001';
        end if;
      end if;
    end if;
  elsif v_o.revierte_a is null then
    -- Retención: la cuenta es un pasivo, nunca la de una caja (el efectivo no saldría de la caja que dice) y, si ya hay plan
    -- para la fecha, debe servir. Sin plan se resuelve al contabilizar.
    if exists (select 1 from app.caja k where k.org_id = new.org_id and k.cuenta_codigo = new.cuenta_codigo) then
      raise exception 'la cuenta % es de una caja: no puede ser la de una retención', new.cuenta_codigo using errcode = 'P0001';
    end if;
    select p.id into v_plan from app.plan_cuentas p where p.org_id = new.org_id and p.vigente_desde <= v_o.fecha
    order by p.vigente_desde desc limit 1;
    if v_plan is not null then
      select * into v_c from app.cuenta c where c.org_id = new.org_id and c.plan_id = v_plan and c.codigo = new.cuenta_codigo for share;
      if not found then
        raise exception 'la cuenta % de la retención no existe en el plan vigente al %', new.cuenta_codigo, v_o.fecha using errcode = 'P0001';
      end if;
      if not v_c.imputable or not v_c.activa then
        raise exception 'la cuenta % de la retención debe ser imputable y estar activa', new.cuenta_codigo using errcode = 'P0001';
      end if;
    end if;
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION app.generar_asiento(p_o app.operacion)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := p_o.org_id;
  v_plan uuid;
  v_orig uuid;
  v_ol app.operacion_linea;
  v_rl app.regla_linea;
  v_regla uuid;
  v_ret app.operacion_retencion;
  v_caja app.caja;
  v_dest app.caja;
  v_k app.caja;
  v_cid uuid;
  v_cajas uuid[]; -- cuentas de caja del plan
  v_esp numeric;
  v_mov numeric;
  v_nret int;
  v_res jsonb[] := '{}'::jsonb[]; -- asignación por índice: O(1) por línea
  v_n int := 0;
  v_j jsonb;
  v_neto numeric;
  v_ret_total numeric;
  v_bs_o numeric;
  v_bs_d numeric;
  v_residuo numeric;
  v_mayor int;
  v_glosa text;
  v_codigo text;
  v_f record;
  v_rep jsonb; v_alt jsonb; -- importes por fondo y por unidad del precio cobrado
  v_sf numeric;
  v_su numeric;
  v_om app.obligacion_movimiento;
  v_d app.obligacion;
  v_difs app.regla_linea[] := '{}'::app.regla_linea[];
  v_nob int := 0;
  v_falta numeric;
  v_dl app.regla_linea;
begin
  if p_o.revierte_a is not null then
    select a.id into v_orig from app.asiento a where a.org_id = v_org and a.operacion_id = p_o.revierte_a;
    if not found then
      raise exception 'la operación original aún no está contabilizada' using errcode = 'P0001';
    end if;
    select format('Anulación de %s-%s%s: %s', o.serie, o.numero,
                  case when extract(year from o.fecha) <> extract(year from p_o.fecha) then ' (' || extract(year from o.fecha) || ')' end,
                  p_o.motivo) into v_glosa
    from app.operacion o where o.org_id = v_org and o.id = p_o.revierte_a;
    return app.revertir_asiento(v_orig, p_o.fecha, v_glosa, p_o.id);
  end if;

  v_plan := app.plan_vigente(v_org, p_o.fecha);
  select * into v_caja from app.caja k where k.org_id = v_org and k.id = p_o.caja_id for share;
  select * into v_dest from app.caja k where k.org_id = v_org and k.id = p_o.caja_destino_id for share; -- sin destino: campos nulos
  for v_k in select * from app.caja k where k.org_id = v_org and k.id in (p_o.caja_id, p_o.caja_destino_id) loop
    if exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_k.cuenta_codigo
               and c.moneda <> v_k.moneda) then
      raise exception 'la cuenta % de la caja % no es en %', v_k.cuenta_codigo, v_k.codigo, v_k.moneda using errcode = 'P0001';
    end if;
  end loop;

  -- Operación de una deuda (CXC/CXP): su movimiento dice qué deuda y cuánto; la regla pone la línea con importe 'obligacion'.
  select * into v_om from app.obligacion_movimiento m where m.org_id = v_org and m.operacion_id = p_o.id;
  if found then
    select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_om.obligacion_id;
    if (select count(*) from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id) <> 1 then
      raise exception 'la operación de una deuda lleva una sola línea' using errcode = 'P0001';
    end if;
  end if;

  for v_ol in select * from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id order by l.n loop
    select r.id into v_regla from app.regla_contable r
    where r.org_id = v_org and r.concepto_id = v_ol.concepto_id and r.sentido = p_o.sentido and r.reemplazada_en is null
      and (r.moneda is null or r.moneda = p_o.moneda) and r.vigente_desde <= p_o.fecha
    order by (r.moneda is not null) desc, r.vigente_desde desc limit 1; -- la de moneda específica gana siempre
    if v_regla is null then
      select k.codigo into v_codigo from app.concepto k where k.org_id = v_org and k.id = v_ol.concepto_id;
      raise exception 'no hay regla contable para el concepto % (%, %) al %', v_codigo, p_o.sentido, p_o.moneda, p_o.fecha
        using errcode = 'P0001';
    end if;
    select coalesce(sum(r.importe), 0), count(*) into v_ret_total, v_nret from app.operacion_retencion r where r.org_id = v_org and r.operacion_id = p_o.id;
    v_neto := v_ol.importe - v_ret_total;
    -- Sin línea de retención, lo retenido desaparecería del pasivo aunque el asiento balancee.
    if v_nret > 0 and not exists (select 1 from app.regla_linea l where l.org_id = v_org and l.regla_id = v_regla and l.importe = 'retencion') then
      raise exception 'la operación tiene retenciones y su regla no tiene línea de retención' using errcode = 'P0001';
    end if;

    for v_rl in select * from app.regla_linea l where l.org_id = v_org and l.regla_id = v_regla order by l.n loop
      if v_rl.importe = 'retencion' then
        for v_ret in select * from app.operacion_retencion r where r.org_id = v_org and r.operacion_id = p_o.id order by r.n loop
          v_j := app.armar_linea(v_plan, p_o, v_rl, v_ret.importe, p_o.moneda, v_ret.cuenta_codigo, v_ol.centro_costo_id, null);
          if v_j is not null then
            v_n := v_n + 1;
            v_res[v_n] := v_j || jsonb_build_object('n', v_n);
          end if;
        end loop;
        continue;
      end if;
      if v_rl.importe = 'obligacion' then
        if v_om.id is null then
          raise exception 'la regla usa la deuda y la operación no tiene deuda' using errcode = 'P0001';
        end if;
        v_n := v_n + 1;
        v_nob := v_nob + 1;
        v_res[v_n] := app.armar_linea_obligacion(v_plan, p_o, v_om, v_d, v_rl) || jsonb_build_object('n', v_n);
        continue;
      end if;
      -- En la operación de una deuda, la diferencia de cambio es lo que falta para balancear: se arma al final, en el lado que falte.
      if v_rl.importe = 'diferencia_cambio' and p_o.caja_destino_id is null and v_om.id is not null then
        v_difs := array_append(v_difs, v_rl);
        continue;
      end if;
      if v_rl.importe in ('destino', 'diferencia_cambio') and p_o.caja_destino_id is null then
        raise exception 'la regla usa la caja destino y la operación no tiene' using errcode = 'P0001';
      end if;
      if v_rl.importe = 'costo' and v_ol.costo_unitario is null then
        raise exception 'la línea % no tiene costo_unitario y la regla genera costo', v_ol.n using errcode = 'P0001';
      end if;
      v_codigo := case when v_rl.cuenta_codigo is not null then v_rl.cuenta_codigo
                       when v_rl.caja_ref = 'origen' then v_caja.cuenta_codigo else v_dest.cuenta_codigo end;
      -- Reparto por fondo (CC-01): una línea por fondo, con la misma cuenta y lado. El reparto de la regla manda sobre el fondo de la
      -- línea de operación. La suma tiene que ser exactamente el importe de la línea: no se reescala ni se ajusta en silencio.
      if v_rl.importe = 'total' and v_rl.con_fondo then
        select jsonb_agg(jsonb_build_object('fondo', c.codigo, 'importe', f.importe)), sum(f.importe) into v_rep, v_su
        from app.regla_linea_fondo f join app.centro_costo c on c.org_id = f.org_id and c.id = f.centro_costo_id
        where f.org_id = v_org and f.regla_linea_id = v_rl.id;
        if v_rep is not null then
          -- Regla, cuentas y fondos son los del día de la operación; del precio cobrado solo vienen los importes por fondo. Manda lo
          -- último que la contadora guardó entre LA regla que regía en la fecha del precio (si reparte; nunca una anterior) y el
          -- reparto de esa tarifa, siempre que sume lo cobrado. Si ninguno sirve, queda el de la regla del día.
          select c.rep into v_alt from (
            select t.reparto as rep, t.created_at as guardado, 1 as desempate
            from (select t.* from app.tarifa t where t.org_id = v_org and t.concepto_id = v_ol.concepto_id
                    and t.vigente_desde <= coalesce(v_ol.fecha_precio, p_o.fecha) order by t.vigente_desde desc limit 1) t
            union all
            select (select jsonb_agg(jsonb_build_object('fondo', c.codigo, 'importe', f.importe))
                    from app.regla_linea_fondo f join app.centro_costo c on c.org_id = f.org_id and c.id = f.centro_costo_id
                    where f.org_id = v_org and f.regla_linea_id = (
                      select l.id from app.regla_linea l where l.org_id = v_org and l.regla_id = r.id
                        and exists (select 1 from app.regla_linea_fondo z where z.org_id = v_org and z.regla_linea_id = l.id)
                      order by (l.n = v_rl.n) desc, (l.lado = v_rl.lado) desc, l.n limit 1)),
                   r.created_at, 2
            from (select r.id, r.created_at from app.regla_contable r
                  where r.org_id = v_org and r.concepto_id = v_ol.concepto_id and r.sentido = p_o.sentido and r.reemplazada_en is null
                    and (r.moneda is null or r.moneda = p_o.moneda) and r.vigente_desde <= coalesce(v_ol.fecha_precio, p_o.fecha)
                  order by (r.moneda is not null) desc, r.vigente_desde desc limit 1) r) c
          where (select sum(x.importe) from jsonb_to_recordset(c.rep) x (importe numeric)) * v_ol.cantidad = v_ol.importe
          order by c.guardado desc, c.desempate limit 1;
          v_rep := coalesce(v_alt, v_rep);
          select coalesce(sum(x.importe * v_ol.cantidad), 0), coalesce(sum(x.importe), 0) into v_sf, v_su
          from jsonb_to_recordset(v_rep) x (fondo text, importe numeric);
          if p_o.moneda <> 'BOB' then
            raise exception 'el reparto por fondo solo vale para operaciones en Bs y esta es en %', p_o.moneda using errcode = 'P0001';
          end if;
          if v_ol.cantidad <> trunc(v_ol.cantidad) then
            raise exception 'el reparto por fondo exige cantidad entera y la línea tiene %', trim_scale(v_ol.cantidad) using errcode = 'P0001';
          end if;
          if v_sf <> v_ol.importe then
            raise exception 'el reparto por fondo suma Bs % por unidad y el precio cobrado es Bs %: corrige el reparto del precio del % (Conceptos y tarifas, con el mismo importe y la misma fecha)',
              to_char(v_su, 'FM999999999999990.00'), to_char(round(v_ol.importe / v_ol.cantidad, 2), 'FM999999999999990.00'),
              (select to_char(max(t.vigente_desde), 'DD/MM/YYYY') from app.tarifa t where t.org_id = v_org and t.concepto_id = v_ol.concepto_id
                 and t.vigente_desde <= coalesce(v_ol.fecha_precio, p_o.fecha))
              using errcode = 'P0001';
          end if;
          for v_f in select c.id as centro_costo_id, x.importe from jsonb_to_recordset(v_rep) x (fondo text, importe numeric)
                     join app.centro_costo c on c.org_id = v_org and c.codigo = x.fondo order by c.codigo loop
            v_n := v_n + 1;
            v_res[v_n] := app.armar_linea(v_plan, p_o, v_rl, v_f.importe * v_ol.cantidad, 'BOB', v_codigo, v_f.centro_costo_id, null)
                          || jsonb_build_object('n', v_n);
          end loop;
          continue;
        end if;
      end if;
      if v_rl.importe = 'diferencia_cambio' then
        v_bs_o := case when p_o.moneda = 'USD' then round(p_o.total * p_o.tc, 2) else p_o.total end;
        v_bs_d := case when v_dest.moneda = 'USD' then round(p_o.importe_destino * p_o.tc, 2) else p_o.importe_destino end;
        v_j := app.armar_linea(v_plan, p_o, v_rl, v_bs_o - v_bs_d, 'BOB', v_codigo, v_ol.centro_costo_id, null);
      else
        v_j := app.armar_linea(v_plan, p_o, v_rl,
          case v_rl.importe when 'total' then v_ol.importe when 'neto' then v_neto
                            when 'costo' then round(v_ol.cantidad * v_ol.costo_unitario, 2)
                            when 'destino' then p_o.importe_destino end,
          case v_rl.importe when 'destino' then v_dest.moneda when 'costo' then 'BOB' else p_o.moneda end, -- el costo es en Bs (DEC-07)
          v_codigo, v_ol.centro_costo_id, null);
      end if;
      if v_j is not null then
        v_n := v_n + 1;
        v_res[v_n] := v_j || jsonb_build_object('n', v_n);
      end if;
    end loop;
    if v_om.id is not null then
      select coalesce(sum((x ->> 'debe')::numeric - (x ->> 'haber')::numeric), 0) into v_falta from unnest(v_res) x;
      if v_falta <> 0 then
        if v_d.moneda = 'BOB' then
          raise exception 'la regla no balancea: el efectivo y la deuda % difieren en Bs % y en bolivianos no hay diferencia de cambio', v_d.codigo, abs(v_falta)
            using errcode = 'P0001';
        end if;
        v_dl := null;
        foreach v_rl in array v_difs loop
          if v_rl.lado = (case when v_falta > 0 then 'haber' else 'debe' end) then
            v_dl := v_rl;
          end if;
        end loop;
        if v_dl.id is null then
          raise exception 'el efectivo y la deuda difieren en Bs %: la regla necesita una línea de diferencia de cambio al %', abs(v_falta),
            case when v_falta > 0 then 'Haber' else 'Debe' end using errcode = 'P0001';
        end if;
        v_n := v_n + 1;
        v_res[v_n] := app.armar_linea(v_plan, p_o, v_dl, abs(v_falta), 'BOB', v_dl.cuenta_codigo, v_ol.centro_costo_id, null) || jsonb_build_object('n', v_n);
      end if;
    end if;
  end loop;
  if v_om.id is not null and v_nob <> 1 then
    raise exception 'la regla de una operación de deuda lleva exactamente una línea de deuda' using errcode = 'P0001';
  end if;
  if v_n < 2 then
    raise exception 'la regla genera menos de 2 líneas' using errcode = 'P0001';
  end if;

  select coalesce(array_agg(c.id), '{}') into v_cajas from app.cuenta c
  where c.org_id = v_org and c.plan_id = v_plan and c.codigo in (select k.cuenta_codigo from app.caja k where k.org_id = v_org);

  -- Residuo de redondeo: solo nace de convertir USD a Bs línea por línea (con todo en Bs, cualquier residuo es una regla mal
  -- armada). Va a la línea mayor que no sea de caja, mejor si es de una cuenta en Bs; la caja nunca se toca.
  select sum((x ->> 'debe')::numeric) - sum((x ->> 'haber')::numeric) into v_residuo from unnest(v_res) x;
  if v_residuo <> 0 then
    if abs(v_residuo) > 0.05 or (p_o.moneda <> 'USD' and v_dest.moneda is distinct from 'USD') then
      raise exception 'la regla no balancea: diferencia de %', v_residuo using errcode = 'P0001';
    end if;
    select (x ->> 'n')::int into v_mayor from unnest(v_res) x
    where (x ->> 'cuenta_id')::uuid <> all (v_cajas)
    order by (x ->> 'importe_me') is null desc, greatest((x ->> 'debe')::numeric, (x ->> 'haber')::numeric) desc, (x ->> 'n')::int limit 1;
    if not found then
      raise exception 'la regla no balancea (diferencia de %) y no hay una línea fuera de las cajas donde ajustarla', v_residuo using errcode = 'P0001';
    end if;
    v_j := v_res[v_mayor];
    if (v_j ->> 'debe')::numeric > 0 then
      v_j := v_j || jsonb_build_object('debe', (v_j ->> 'debe')::numeric - v_residuo);
    else
      v_j := v_j || jsonb_build_object('haber', (v_j ->> 'haber')::numeric + v_residuo);
    end if;
    v_res[v_mayor] := v_j;
  end if;

  -- C1: cada caja se mueve exactamente como la operación: ±total en la de origen, +importe_destino en la de destino, 0 en las demás
  -- (en su moneda: importe_me con signo en las de USD, Bs en las de Bs). Si no, la regla desviaría el efectivo del mayor.
  for v_k in select * from app.caja k where k.org_id = v_org order by k.codigo loop
    select c.id into v_cid from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_k.cuenta_codigo;
    v_esp := case when v_k.id = p_o.caja_id then (case p_o.sentido when 'entrada' then p_o.total else -p_o.total end)
                  when v_k.id = p_o.caja_destino_id then p_o.importe_destino else 0 end;
    select coalesce(sum(case when v_k.moneda = 'USD' then coalesce((x ->> 'importe_me')::numeric, 0) * (case when (x ->> 'debe')::numeric > 0 then 1 else -1 end)
                             else (x ->> 'debe')::numeric - (x ->> 'haber')::numeric end), 0)
    into v_mov from unnest(v_res) x where (x ->> 'cuenta_id')::uuid = v_cid;
    if v_mov <> v_esp then
      raise exception 'la regla mueve la caja % en % y la operación en %', v_k.codigo, v_mov, v_esp using errcode = 'P0001';
    end if;
  end loop;

  select format('%s-%s %s', p_o.serie, p_o.numero, left(string_agg(k.nombre, ', ' order by l.n), 150)) into v_glosa
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = v_org and l.operacion_id = p_o.id;
  return app.insertar_asiento(p_o.fecha, case when p_o.caja_destino_id is not null then 'traspaso'
                                              when p_o.sentido = 'entrada' then 'ingreso' else 'egreso' end::app.tipo_asiento,
                              v_glosa, null, to_jsonb(v_res), p_o.id);
end $function$
;

CREATE OR REPLACE FUNCTION public.guardar_tarifa(p_concepto text, p_vigente_desde date, p_precio numeric, p_confirmar boolean DEFAULT false, p_fondos jsonb DEFAULT NULL::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_k app.concepto;
  v_sig date;
  v_id uuid;
  v_r app.regla_contable;
  v_reparte boolean;
  v_suma numeric;
  v_lineas jsonb;
  v_hoy date := app.hoy(app.org_actual());
  v_pasado boolean;
  v_en_vigor boolean; -- ¿es el precio que se cobra hoy?
  v_desde date;       -- desde cuándo rige la versión de la regla, si hace falta una
  v_usado boolean;    -- ¿ya hay cobros a este precio? Entonces solo se le puede corregir el reparto
  v_mismo boolean;    -- ¿es el mismo importe en la misma fecha?
  v_nueva boolean;    -- ¿este cambio crea una versión de la regla?
begin
  perform app.exigir_rol('CON');
  if p_concepto is null or p_vigente_desde is null or not isfinite(p_vigente_desde) or p_precio is null
     or p_precio <= 0 or p_precio <> round(p_precio, 2) or p_precio > 9999999999999999.99 then
    raise exception 'tarifa inválida: concepto, vigencia y precio mayor que cero con hasta 2 decimales' using errcode = 'P0001';
  end if;
  -- Registrar toma el concepto FOR SHARE: la tarifa espera a las operaciones en curso y las ve al despertar.
  select * into v_k from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;
  if v_k.importe_libre then
    raise exception 'el concepto % tiene importe libre: no lleva tarifa', p_concepto using errcode = 'P0001';
  end if;
  if v_k.precio_estable and p_confirmar is not true
     and exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = v_k.id) then
    raise exception 'el concepto % es de precio estable: confirma que quieres cambiar su precio', p_concepto using errcode = 'P0001';
  end if;
  -- Un precio con fecha pasada guarda su reparto con la tarifa: una regla con fecha pasada arrastraría las cuentas de entonces,
  -- chocaría con fondos que empezaron después y con el reparto del precio siguiente. Solo si además es el precio que se cobra hoy
  -- se crea la versión de la regla, con fecha de hoy.
  v_pasado := p_vigente_desde < v_hoy;
  v_en_vigor := not exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = v_k.id
                              and t.vigente_desde > p_vigente_desde and t.vigente_desde <= v_hoy);
  v_desde := greatest(p_vigente_desde, v_hoy);
  -- Sin operaciones futuras (el trigger las rechaza), para una fecha futura la búsqueda da falso.
  select min(t.vigente_desde) into v_sig from app.tarifa t
  where t.org_id = v_org and t.concepto_id = v_k.id and t.vigente_desde > p_vigente_desde;
  -- La regla que generar_asiento elegiría para un cobro en Bs ese día (la de moneda propia gana).
  select r.* into v_r from app.regla_contable r
  where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = 'entrada' and r.reemplazada_en is null
    and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde <= v_desde
  order by (r.moneda is not null) desc, r.vigente_desde desc limit 1;
  if not found then
    -- Precio de una fecha anterior a la primera regla (gestiones pasadas): la primera sirve de modelo para pedir su reparto.
    select r.* into v_r from app.regla_contable r
    where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = 'entrada' and r.reemplazada_en is null
      and (r.moneda is null or r.moneda = 'BOB')
    order by r.vigente_desde, (r.moneda is not null) desc limit 1;
  end if;
  v_reparte := found and exists (select 1 from app.regla_linea l join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
                                 where l.org_id = v_org and l.regla_id = v_r.id);
  v_usado := exists (select 1 from app.operacion_linea l join app.operacion o on o.org_id = l.org_id and o.id = l.operacion_id
             where l.org_id = v_org and l.concepto_id = v_k.id and o.revierte_a is null
               -- lo que cuenta es la fecha con la que se tomó el precio: una nivelación de hoy puede haber usado el de otra gestión
               and coalesce(l.fecha_precio, o.fecha) >= p_vigente_desde and (v_sig is null or coalesce(l.fecha_precio, o.fecha) < v_sig)
               and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id));
  -- Con cobros no cambia el importe, pero el reparto sí se corrige: los asientos hechos quedan y los pendientes lo toman.
  v_mismo := exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = v_k.id and t.vigente_desde = p_vigente_desde and t.precio = p_precio);
  -- Una regla con fecha anterior o igual a un asiento no entra: en ese caso basta el reparto de la tarifa, que es lo último guardado.
  v_nueva := v_reparte and v_en_vigor and not (v_mismo and exists (
    select 1 from app.asiento a join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
    where a.org_id = v_org and l.concepto_id = v_k.id and a.revierte_a is null and a.fecha >= v_desde and o.sentido = 'entrada'));
  if v_usado then
    -- La regla de hoy puede haber dejado de repartir: queda pendiente lo de días en que sí repartía.
    v_reparte := v_reparte or exists (select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
      join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
      where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = 'entrada' and r.reemplazada_en is null);
    if not v_mismo or not v_reparte or p_fondos is null then
      raise exception 'hay operaciones del concepto % desde el %: una tarifa no reescribe la historia%', p_concepto, p_vigente_desde,
        case when p_vigente_desde = v_hoy then '; el cambio de precio puede empezar mañana' else '' end
        using errcode = 'P0001';
    end if;
  end if;
  if v_reparte then
    -- El reparto nuevo se pone igual en todas las líneas que repartían: si hoy difieren, igualarlos cambiaría la regla sin avisar.
    if v_nueva and (select count(distinct r.rep) from (
          select (select string_agg(c.codigo || '=' || f.importe, ',' order by c.codigo) from app.regla_linea_fondo f
                  join app.centro_costo c on c.org_id = f.org_id and c.id = f.centro_costo_id where f.org_id = l.org_id and f.regla_linea_id = l.id) as rep
          from app.regla_linea l where l.org_id = v_org and l.regla_id = v_r.id) r where r.rep is not null) > 1 then
      raise exception 'la regla de % reparte distinto en cada línea: un cambio de precio no puede igualarlos; revisa antes la regla', p_concepto using errcode = 'P0001';
    end if;
    if p_fondos is null or jsonb_typeof(p_fondos) <> 'array'
       or exists (select 1 from jsonb_array_elements(p_fondos) x
                  where jsonb_typeof(x) <> 'object' or jsonb_typeof(x -> 'importe') is distinct from 'number') then
      raise exception 'la regla de % reparte por fondo: indica el reparto de cada fondo, que debe sumar el precio', p_concepto using errcode = 'P0001';
    end if;
    -- Sin versión de regla nadie valida el reparto guardado: fondos vigentes hoy, bloqueados contra un cierre simultáneo.
    if (v_pasado or v_usado) and not v_nueva then
      perform 1 from app.centro_costo f where f.org_id = v_org and f.codigo in (select x ->> 'fondo' from jsonb_array_elements(p_fondos) x)
      order by f.id for share;
      if exists (select 1 from jsonb_array_elements(p_fondos) x
                 where not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.codigo = x ->> 'fondo'
                                     and v_hoy between f.vigente_desde and coalesce(f.vigente_hasta, 'infinity'))
                    or (x ->> 'importe')::numeric <= 0 or (x ->> 'importe')::numeric <> round((x ->> 'importe')::numeric, 2))
         or (select count(distinct x ->> 'fondo') from jsonb_array_elements(p_fondos) x) <> jsonb_array_length(p_fondos) then
        raise exception 'reparto inválido: cada fondo una sola vez, vigente hoy, con un importe mayor que cero y hasta 2 decimales' using errcode = 'P0001';
      end if;
    end if;
    select sum((x ->> 'importe')::numeric) into v_suma from jsonb_array_elements(p_fondos) x;
    if v_suma <> p_precio then
      raise exception 'el reparto suma Bs % y el precio es Bs %: % Bs %', to_char(v_suma, 'FM999999999999990.00'), to_char(p_precio, 'FM999999999999990.00'),
        case when v_suma < p_precio then 'falta' else 'sobra' end, to_char(abs(p_precio - v_suma), 'FM999999999999990.00') using errcode = 'P0001';
    end if;
  elsif p_fondos is not null then
    raise exception 'el concepto % no reparte por fondo en la regla de esa fecha: quita el reparto, o crea antes la regla que reparte', p_concepto using errcode = 'P0001';
  end if;

  -- created_at dice cuándo se guardó este reparto (manda lo último, contra la regla).
  insert into app.tarifa (org_id, concepto_id, vigente_desde, precio, reparto, created_at)
  values (v_org, v_k.id, p_vigente_desde, p_precio, case when (v_pasado or v_usado) and v_reparte then p_fondos end, clock_timestamp())
  on conflict (org_id, concepto_id, vigente_desde) do update set precio = excluded.precio, reparto = excluded.reparto, creado_por = auth.uid(), created_at = excluded.created_at
  returning id into v_id;

  if v_nueva then
    -- Mismas líneas, con el reparto nuevo en las que repartían. Una versión con otra fecha deja la anterior intacta; con la misma, la reemplaza.
    select jsonb_agg(
             jsonb_build_object('lado', l.lado, 'importe', l.importe, 'persona', l.con_persona)
             || case when l.cuenta_codigo is not null then jsonb_build_object('cuenta', l.cuenta_codigo) else '{}'::jsonb end
             || case when l.caja_ref is not null then jsonb_build_object('caja', l.caja_ref) else '{}'::jsonb end
             || case when exists (select 1 from app.regla_linea_fondo f where f.org_id = l.org_id and f.regla_linea_id = l.id)
                       then jsonb_build_object('fondos', p_fondos)
                     when l.con_fondo then jsonb_build_object('fondo', true)
                     else '{}'::jsonb end
             order by l.n)
      into v_lineas from app.regla_linea l where l.org_id = v_org and l.regla_id = v_r.id;
    perform public.guardar_regla(p_concepto, v_r.sentido, v_r.moneda, v_desde, v_lineas);
  end if;
  -- Un precio pasado que ya tiene sucesor no toca ninguna regla.
  if v_nueva or (not v_usado and (v_en_vigor or not v_pasado)) then
    perform app.verificar_reparto_futuro(v_org, v_k.id, v_desde);
  end if;
  return v_id;
end $function$
;

-- ================================================================ A y B. Cobro, kardex y consultas
create function app.semana_52_por_vender(p_org uuid, p_vehiculo uuid, p_gestion int, p_hoy date) returns boolean
language sql stable set search_path = ''
as $$
  select exists (select 1 from app.semanas_cobrables(p_org, p_hoy) s where s.gestion = p_gestion and s.semana = 52)
     and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = 52)
$$;
revoke execute on function app.semana_52_por_vender(uuid, uuid, int, date) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION app.cobrar(p_uso text, p_clave uuid, p_vehiculo uuid, p_lunes date[], p_gestion integer, p_ahorro numeric, p_total_esperado numeric, p_atrasadas integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_semanal boolean := p_uso in ('hoja', 'frecuencia_semanal'); -- p_uso 'frecuencia_semanal': la de radiomóvil o la de volqueta
  v_uso text;  -- el uso del concepto que cobra
  v_mod text;  -- lo que cobra la modalidad del vehículo
  v_et text;
  v_pal text;  -- 'hojas' o 'semanas', para los mensajes
  v_hoy date;
  v_lunes date[];
  v_l date;
  v_i int;
  v_ci app.caja;
  v_ca app.caja;
  v_con app.concepto;
  v_aho app.concepto;
  v_precio numeric;
  v_total numeric;
  v_cant int := 1;
  v_np int := 0;  -- semanas ya transcurridas de un cobro de hojas: no llevan hoja, van en un recibo con el concepto de la nivelación
  v_atr app.concepto;
  v_patr numeric;
  v_junto int;    -- semanas (las más antiguas) que salen en un solo recibo
  v_gestional boolean := p_uso in ('nivelacion', 'frecuencia_anual'); -- se cobra una gestión, al precio de esa gestión
  v_fp date;
  v_veh app.vehiculo;
  v_placa text;
  v_corresponde text;
  v_titular uuid;
  v_gs int[];
  v_ss int[];
  v_f record;
  v_g int;
  v_n bigint;
  v_ids uuid[] := array[]::uuid[];
  v_id uuid;
  v_anual_ref text;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN');
  v_rol := app.rol_actual();
  if p_uso is null or p_uso not in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual') then
    raise exception 'uso de cobro inválido' using errcode = 'P0001';
  end if;
  if p_clave is null or p_vehiculo is null then
    raise exception 'la clave y el vehículo son obligatorios' using errcode = 'P0001';
  end if;
  if p_total_esperado is null or p_total_esperado <= 0 or p_total_esperado <> round(p_total_esperado, 2) then
    raise exception 'indica el total que viste en pantalla (mayor que cero, hasta 2 decimales)' using errcode = 'P0001';
  end if;
  if v_semanal then
    if p_lunes is null or array_ndims(p_lunes) is distinct from 1 or cardinality(p_lunes) not between 1 and 53 then
      raise exception 'las semanas deben ser una lista de 1 a 53 lunes' using errcode = 'P0001';
    end if;
    if exists (select 1 from unnest(p_lunes) l where l is null or not isfinite(l)) then
      raise exception 'las semanas no pueden ser nulas' using errcode = 'P0001';
    end if;
    if (select count(distinct l) from unnest(p_lunes) l) <> cardinality(p_lunes) then
      raise exception 'hay semanas repetidas' using errcode = 'P0001';
    end if;
    if exists (select 1 from unnest(p_lunes) l where extract(isodow from l) <> 1) then
      raise exception 'cada semana se indica por su lunes' using errcode = 'P0001';
    end if;
  elsif p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  if p_ahorro is not null and (p_uso <> 'hoja' or p_ahorro <= 0 or p_ahorro <> round(p_ahorro, 2) or p_ahorro > 9999999999999999.99) then
    raise exception 'el ahorro debe ser mayor que cero, con hasta 2 decimales' using errcode = 'P0001';
  end if;

  -- 0) Clave del grupo: dos llamadas con la misma clave se serializan y la segunda ve los recibos de la primera.
  perform pg_advisory_xact_lock(hashtextextended('cobro_grupo:' || v_org::text || ':' || p_clave::text, 0));
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) then
    -- Repetición: solo vale con los mismos datos y el mismo usuario (el precio de hoy ya no importa: manda lo cobrado).
    if exists (select 1 from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
               and (o.creado_por is distinct from auth.uid() or o.vehiculo_id is distinct from p_vehiculo
                    or o.idempotency_key is null or o.idempotency_key not like 'cobro:' || p_clave::text || ':%'))
       or (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) <> p_total_esperado
       or (select sum(l.importe) from app.operacion o join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
           where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
             and not exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
             and not exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id)) is distinct from p_ahorro
       -- lo cobrado (uso:gestión:semana de cada recibo que no es ahorro) debe ser lo que se pide ahora
       or (select coalesce(array_agg(y.t order by y.t), '{}') from (
             select 'hoja:' || h.gestion || ':' || h.semana as t from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
             where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
             union all
             select case when c.tipo = 'frecuencia_anual' then 'frecuencia_anual' when c.semana is null then 'nivelacion' when c.tipo = 'nivelacion' then 'hoja' else 'frecuencia_semanal' end || ':' || c.gestion || ':' || coalesce(c.semana, 0) from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
             where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) y)
          is distinct from (select coalesce(array_agg(p_uso || ':' || x.gestion || ':' || coalesce(x.semana, 0) order by p_uso || ':' || x.gestion || ':' || coalesce(x.semana, 0)), '{}')
                            from app.cobro_items(v_org, p_uso, p_lunes, p_gestion) x) then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    return app.cobro_resultado(v_org, p_clave);
  end if;

  -- El calendario no cambia mientras se cobra (configurar_gestion_hojas lo pide exclusivo).
  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  v_hoy := app.hoy(v_org);
  if v_semanal then
    -- Semanas cobrables con la fecha de hoy (zona de la org).
    select array_agg(l order by l) into v_lunes from unnest(p_lunes) l;
    select l into v_l from unnest(v_lunes) l where l not in (select s.lunes from app.semanas_cobrables(v_org, v_hoy) s) order by l limit 1;
    if found then
      if v_l < (select min(s.lunes) from app.semanas_cobrables(v_org, v_hoy) s) then
        raise exception 'la semana del % es de una gestión anterior: se regulariza aparte', v_l using errcode = 'P0001';
      end if;
      raise exception 'la semana del % aún no se puede cobrar: solo hasta la semana siguiente', v_l using errcode = 'P0001';
    end if;
  elsif p_uso = 'nivelacion' then
    -- Se nivela cualquier gestión anterior a alguna de las que se cobran ahora (en la semana 52 también la actual).
    if p_gestion >= (select max(s.gestion) from app.semanas_cobrables(v_org, v_hoy) s) then
      raise exception 'solo se pueden nivelar gestiones anteriores a la %, no la %',
        (select max(s.gestion) from app.semanas_cobrables(v_org, v_hoy) s), p_gestion using errcode = 'P0001';
    end if;
  elsif p_uso = 'frecuencia_anual' then
    if p_gestion > (select max(s.gestion) from app.semanas_cobrables(v_org, v_hoy) s) then
      raise exception 'la frecuencia anual de la gestión % todavía no se cobra', p_gestion using errcode = 'P0001';
    end if;
  end if;
  -- El concepto de la frecuencia (y el de su nivelación) es el de la modalidad del vehículo; se confirma con el vehículo ya bloqueado.
  select app.cobra_modalidad(v.modalidad) into v_mod from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  v_uso := case when p_uso in ('nivelacion', 'frecuencia_semanal') and v_mod in ('frecuencia_semanal', 'frecuencia_camioneta') then v_mod else p_uso end;
  v_et := case v_uso when 'hoja' then 'hojas de ruta' when 'nivelacion' then 'la nivelación' when 'frecuencia_anual' then 'la frecuencia anual'
                     when 'frecuencia_camioneta' then 'la frecuencia de camionetas' else 'la frecuencia semanal' end;
  v_pal := case when v_mod = 'hoja' then 'hojas' else 'semanas' end;
  select array_agg(x.gestion order by x.gestion, x.semana), array_agg(x.semana order by x.gestion, x.semana) into v_gs, v_ss
  from app.cobro_items(v_org, p_uso, v_lunes, p_gestion) x;
  if p_uso = 'hoja' then
    select count(*) into v_np from unnest(v_lunes) l where l < v_hoy - (extract(isodow from v_hoy)::int - 1);
    -- La pantalla pudo cargarse antes de que cambiara la semana: con las dos tarifas iguales el total no lo delata y saldría sin hoja sin avisar.
    if v_np is distinct from coalesce(p_atrasadas, 0) then
      raise exception 'cambió la semana: %revisa el cobro',
        case when v_np > coalesce(p_atrasadas, 0) and p_atrasadas >= 0
             then format('la semana %s de %s ya transcurrió y no lleva hoja; ', v_ss[p_atrasadas + 1], v_gs[p_atrasadas + 1])
             else 'las semanas sin hoja ya no son las que viste; ' end using errcode = 'P0001';
    end if;
  end if;

  -- 1) plan (compartido) 2) periodo 3) todas las cajas por id, antes de la primera operación
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_ci from app.caja k where k.org_id = v_org and k.tipo = 'ingresos' and k.moneda = 'BOB';
  if not found then
    raise exception 'falta configurar la caja de ingresos en Bs (guardar_caja)' using errcode = 'P0001';
  end if;
  if p_ahorro is not null then
    select * into v_ca from app.caja k where k.org_id = v_org and k.tipo = 'ahorro' and k.moneda = 'BOB';
    if not found then
      raise exception 'falta configurar la caja de ahorro en Bs (guardar_caja)' using errcode = 'P0001';
    end if;
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_ci.id, v_ca.id) order by k.id for update;

  -- 4) conceptos (por id; con ellos bloqueados, la tarifa leída es la que registrar_operacion aplicará)
  perform 1 from app.concepto k where k.org_id = v_org and (k.uso = v_uso or (v_np > 0 and k.uso = 'nivelacion') or (p_ahorro is not null and k.uso = 'ahorro')) order by k.id for share;
  select * into v_con from app.concepto k where k.org_id = v_org and k.uso = v_uso;
  if not found then
    raise exception 'falta configurar el concepto de % (fijar_uso_concepto)', replace(v_et, 'hojas de ruta', 'hoja de ruta') using errcode = 'P0001';
  end if;
  if p_ahorro is not null then
    select * into v_aho from app.concepto k where k.org_id = v_org and k.uso = 'ahorro';
    if not found then
      raise exception 'falta configurar el concepto de ahorro (fijar_uso_concepto)' using errcode = 'P0001';
    end if;
  end if;
  if not v_con.activo then
    raise exception 'el concepto de % % está inactivo', replace(v_et, 'hojas de ruta', 'hoja de ruta'), v_con.codigo using errcode = 'P0001';
  end if;
  if not (app.rol_habilitado(v_con.roles_habilitados, v_rol)) then
    raise exception 'tu rol no está habilitado para cobrar %', v_et using errcode = '42501';
  end if;
  if p_ahorro is not null then
    if not v_aho.activo then
      raise exception 'el concepto de ahorro % está inactivo', v_aho.codigo using errcode = 'P0001';
    end if;
    -- AUX registra ahorro solo por aquí (junto a la hoja): no está ni puede estar habilitado en el concepto.
    if v_rol <> 'AUX' and not (v_rol = any (v_aho.roles_habilitados)) then
      raise exception 'tu rol no está habilitado para registrar ahorro' using errcode = '42501';
    end if;
  end if;
  v_fp := app.fecha_precio(v_org, v_con.uso, null, case when v_gestional then p_gestion end, v_hoy);
  select t.precio into v_precio from app.tarifa t
  where t.org_id = v_org and t.concepto_id = v_con.id and t.vigente_desde <= v_fp order by t.vigente_desde desc limit 1;
  if not found then
    if v_fp < v_hoy then
      raise exception 'falta el precio que regía en la gestión % (al %) del concepto %: la contadora lo carga en Configuración, Conceptos, con una fecha de esa gestión',
        p_gestion, to_char(v_fp, 'DD/MM/YYYY'), v_con.codigo using errcode = 'P0001';
    end if;
    raise exception 'falta la tarifa vigente del concepto % (guardar_tarifa)', v_con.codigo using errcode = 'P0001';
  end if;
  if v_np > 0 then
    select * into v_atr from app.concepto k where k.org_id = v_org and k.uso = 'nivelacion';
    if not found then
      raise exception 'falta configurar el concepto de nivelación: con él se cobran las semanas ya transcurridas, sin hoja de ruta (fijar_uso_concepto)' using errcode = 'P0001';
    end if;
    if not v_atr.activo then
      raise exception 'el concepto de nivelación % está inactivo: sin él no se cobran las semanas ya transcurridas', v_atr.codigo using errcode = 'P0001';
    end if;
    if not (app.rol_habilitado(v_atr.roles_habilitados, v_rol)) then
      raise exception 'tu rol no está habilitado para cobrar las semanas ya transcurridas (concepto de nivelación %)', v_atr.codigo using errcode = '42501';
    end if;
    select t.precio into v_patr from app.tarifa t
    where t.org_id = v_org and t.concepto_id = v_atr.id and t.vigente_desde <= v_hoy order by t.vigente_desde desc limit 1;
    if not found then
      raise exception 'falta la tarifa vigente del concepto % (guardar_tarifa): con ella se cobran las semanas ya transcurridas', v_atr.codigo using errcode = 'P0001';
    end if;
  end if;

  -- 4b) vehículo y titular. Compartido en las ventas (la transferencia, la baja y la corrección de hojas previas esperan a este cobro y
  -- viceversa); exclusivo al nivelar. Entre cobros (dos nivelaciones, nivelación y venta) ya serializan las cajas; este candado es el que ordena a la nivelación
  -- frente a guardar_hojas_previas y a la transferencia.
  if v_gestional then
    select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  else
    select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for share;
  end if;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if v_veh.baja_fecha is not null then
    raise exception 'el vehículo está dado de baja' using errcode = 'P0001';
  end if;
  select coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = p_vehiculo and vp.vigente_hasta is null limit 1), v_veh.codigo)
    into v_placa;
  v_corresponde := app.cobra_modalidad(v_veh.modalidad);
  if v_corresponde is null or (p_uso = 'hoja' and v_corresponde <> 'hoja')
     or (p_uso = 'frecuencia_semanal' and v_corresponde not in ('frecuencia_semanal', 'frecuencia_camioneta'))
     or (p_uso = 'frecuencia_anual' and v_corresponde <> 'frecuencia_anual') or (p_uso = 'nivelacion' and v_corresponde = 'frecuencia_anual') then
    raise exception 'el vehículo % es %: corresponde cobrar %', v_placa, replace(v_veh.modalidad, '_', ' '),
      case v_corresponde when 'hoja' then 'hojas de ruta y su nivelación' when 'frecuencia_semanal' then 'la frecuencia semanal'
           when 'frecuencia_camioneta' then 'la frecuencia de camionetas' when 'frecuencia_anual' then 'la frecuencia anual'
           else 'nada (esta modalidad aún no tiene cobro)' end using errcode = 'P0001';
  end if;
  if v_corresponde is distinct from v_mod then
    raise exception 'la modalidad del vehículo % acaba de cambiar: vuelve a cargarlo', v_placa using errcode = 'P0001';
  end if;
  select t.persona_id into v_titular from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null;
  if not found then
    raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001';
  end if;
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_titular for share;

  -- Reglas de la nivelación (con el vehículo ya bloqueado: lo que se lee aquí no cambia hasta el commit). Valen para hojas y frecuencias.
  if v_semanal then
    for v_g in select distinct g from unnest(v_gs) g loop
      select coalesce((select hp.hojas from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = p_vehiculo and hp.gestion = v_g), 0)
           + (select count(*) from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = v_g)
           + (select coalesce(sum(case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end), 0) from app.kardex_cobro c
              where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = v_g and c.semana is null and c.anulada_por is null)
           -- las semanas pedidas que ya están pagadas no suman: las rechaza el kardex con el recibo que las tiene
           + (select count(*) from unnest(v_gs, v_ss) x (g, s) where x.g = v_g
              and not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = x.g and h.semana = x.s))
           into v_n;
      if v_n > 52 then
        select app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) into v_anual_ref
        from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
        where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = v_g and c.tipo = 'frecuencia_anual' and c.anulada_por is null;
        if found then
          raise exception 'el vehículo % ya pagó toda la gestión % con la frecuencia anual (recibo %): para cobrarle % de esa gestión primero hay que anular ese recibo',
            v_placa, v_g, v_anual_ref, v_pal using errcode = 'P0001';
        end if;
        raise exception 'las % previas, las niveladas y las % de la gestión % pasarían de 52 (%)', v_pal,
          case when v_pal = 'hojas' then 'vendidas' else 'pagadas' end, v_g, v_placa using errcode = 'P0001';
      end if;
      -- Primera semana viva de la gestión: todas las anteriores con datos al día (G-1 con las suyas que se compran en este mismo cobro).
      if not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = v_g) then
        select * into v_f from app.hojas_debidas(v_org, p_vehiculo, v_g, (select count(*)::int from unnest(v_gs) x where x = v_g - 1)) d
        order by d.gestion limit 1;
        if found and v_f.estado = 'falta' then
          raise exception 'al vehículo % le faltan % % de la gestión %: primero hay que nivelar', v_placa, v_f.faltante, v_pal, v_f.gestion using errcode = 'P0001';
        elsif found and v_f.estado = 'revisar' then
          raise exception 'la gestión % del vehículo % se pagó en parte con otra modalidad y no está completa: Contabilidad tiene que revisarla antes de cobrar',
            v_f.gestion, v_placa using errcode = 'P0001';
        elsif found then
          raise exception 'falta cargar cuántas % % el vehículo % en %: lo carga la contadora', v_pal,
            case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_placa, v_f.gestion using errcode = 'P0001';
        end if;
      end if;
      -- Quien vuelve sin haber comprado nada el año anterior lleva en el mismo cobro las semanas ya transcurridas.
      select count(*), min(r.semana) into v_n, v_i from app.semanas_retorno(v_org, p_vehiculo, v_g, v_hoy) r
      where not exists (select 1 from unnest(v_gs, v_ss) x (g, s) where x.g = v_g and x.s = r.semana);
      if v_n > 0 then
        raise exception 'el vehículo % no % ninguna % en %: para volver paga también las semanas ya transcurridas de % (en este cobro faltan %, desde la semana %)',
          v_placa, case when v_pal = 'hojas' then 'compró' else 'pagó' end, case when v_pal = 'hojas' then 'hoja' else 'semana' end, v_g - 1, v_g, v_n, v_i
          using errcode = 'P0001';
      end if;
    end loop;
  elsif p_uso = 'frecuencia_anual' then
    -- Una gestión se paga una vez, y de la más antigua a la más nueva.
    if exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.tipo = 'frecuencia_anual'
               and c.gestion = p_gestion and c.anulada_por is null) then
      raise exception 'la frecuencia anual de la gestión % ya está pagada (%)', p_gestion,
        (select app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
         where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.tipo = 'frecuencia_anual' and c.gestion = p_gestion and c.anulada_por is null)
        using errcode = 'P0001';
    end if;
    select d.gestion, d.estado into v_f from app.anual_debidas(v_org, p_vehiculo, v_hoy) d order by d.gestion limit 1;
    if not found or v_f.gestion > p_gestion then
      raise exception 'el vehículo % no debe la frecuencia anual de la gestión %', v_placa, p_gestion using errcode = 'P0001';
    elsif v_f.estado = 'sin_datos' then
      raise exception 'falta cargar si el vehículo % pagó la gestión %: lo carga la contadora (52 si la pagó, 0 si no)', v_placa, v_f.gestion using errcode = 'P0001';
    elsif v_f.estado = 'revisar' then
      raise exception 'la gestión % del vehículo % se pagó en parte con otra modalidad y no está completa: Contabilidad tiene que revisarla antes de cobrar',
        v_f.gestion, v_placa using errcode = 'P0001';
    elsif v_f.gestion < p_gestion then
      raise exception 'primero hay que pagar la frecuencia anual de la gestión % del vehículo %: se paga de la más antigua a la más nueva', v_f.gestion, v_placa using errcode = 'P0001';
    end if;
  else
    select * into v_f from app.faltante_hojas(v_org, p_vehiculo, p_gestion);
    if v_f.estado = 'sin_datos' then
      raise exception 'falta cargar cuántas % % el vehículo % en %: lo carga la contadora', v_pal,
        case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_placa, p_gestion using errcode = 'P0001';
    elsif v_f.estado = 'revisar' then
      raise exception 'la gestión % del vehículo % se pagó en parte con otra modalidad y no está completa: Contabilidad tiene que revisarla antes de cobrar',
        p_gestion, v_placa using errcode = 'P0001';
    elsif v_f.faltante = 0 then
      raise exception 'al vehículo % no le falta ninguna % de la gestión %', v_placa, case when v_pal = 'hojas' then 'hoja' else 'semana' end, p_gestion using errcode = 'P0001';
    end if;
    v_cant := v_f.faltante;
    -- En la semana 52 esa hoja todavía se vende y cuenta para el mínimo: nivelar antes cobraría de más y ya no dejaría dársela.
    if app.semana_52_por_vender(v_org, p_vehiculo, p_gestion, v_hoy) then
      raise exception 'primero % la semana 52 de % al vehículo %: cuenta para el mínimo y después se nivela lo que falte',
        case when v_pal = 'hojas' then 'vende la hoja de' else 'cobra' end, p_gestion, v_placa using errcode = 'P0001';
    end if;
    -- De la más antigua a la más nueva, una gestión por recibo.
    -- Un hueco entre gestiones con datos no se salta; antes de la primera con datos no hay hueco.
    select d.gestion, d.estado into v_f from app.hojas_debidas(v_org, p_vehiculo, p_gestion) d
    where d.estado <> 'sin_datos' or d.gestion > app.primera_gestion(v_org, p_vehiculo) order by d.gestion limit 1;
    if found and v_f.estado = 'sin_datos' then
      raise exception 'falta cargar cuántas % % el vehículo % en %: lo carga la contadora', v_pal,
        case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_placa, v_f.gestion using errcode = 'P0001';
    elsif found then
      v_g := v_f.gestion;
      raise exception 'primero hay que nivelar la gestión % del vehículo %: se nivela de la más antigua a la más nueva', v_g, v_placa using errcode = 'P0001';
    end if;
  end if;

  v_total := v_precio * case when v_semanal then cardinality(v_lunes) - v_np else v_cant end + coalesce(v_patr * v_np, 0) + coalesce(p_ahorro, 0);
  if v_total <> p_total_esperado then
    raise exception 'el total cambió: ahora es Bs % y esperabas Bs %', v_total, p_total_esperado using errcode = 'P0001';
  end if;

  -- Operaciones (sin contabilizar), de la semana más antigua a la más nueva. Una semana ya pagada la rechaza el trigger del kardex
  -- con el recibo que la tiene, y todo el cobro se deshace.
  -- Van en UN recibo las semanas de frecuencia y, de las hojas de ruta, las ya transcurridas; la actual y la siguiente llevan una hoja cada una.
  -- El recibo conjunto lleva cantidad N, sin semana ni gestión en la línea: el trigger del kardex toma las semanas de este ajuste de la
  -- transacción y escribe una fila por semana, que es donde quedan guardadas.
  v_junto := case when p_uso = 'frecuencia_semanal' then cardinality(v_gs) else v_np end;
  if v_junto > 1 then
    perform set_config('app.semanas_recibo',
      (select jsonb_agg(jsonb_build_array(x.g, x.s)) from unnest(v_gs[1:v_junto], v_ss[1:v_junto]) x (g, s))::text, true);
  end if;
  for v_k in greatest(v_junto, 1) .. cardinality(v_gs) loop -- la vuelta v_junto es el recibo conjunto
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':' || v_k, 'sentido', 'entrada', 'caja', v_ci.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', case when v_k = v_junto and v_np > 0 then v_atr.codigo else v_con.codigo end,
        'cantidad', case when v_k = v_junto then v_junto else v_cant end,
        'semana', case when v_k <> v_junto or v_junto = 1 then v_ss[v_k] end, 'gestion', case when v_k <> v_junto or v_junto = 1 then v_gs[v_k] end))), false);
  end loop;
  if p_ahorro is not null then
    -- El recibo de ahorro lleva la semana y la gestión operativas de hoy, guardadas en su línea: imprimirlo (original o copia) no recalcula con el calendario
    -- de ese momento. En un día sin semana (entre dos gestiones) quedan nulas y el recibo las deja en blanco, antes y después.
    select so.gestion, so.semana into v_g, v_i from app.semana_operativa(v_org, v_hoy) so;
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':ahorro', 'sentido', 'entrada', 'caja', v_ca.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_aho.codigo, 'cantidad', 1, 'importe', p_ahorro,
        'semana', v_i, 'gestion', v_g))), false);
  end if;
  -- Defensa barata contra una carrera estrecha (el uso del concepto cambió a mitad de camino y la tarifa se leyó sin bloqueo):
  -- lo registrado debe sumar lo que el cajero vio.
  if (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) is distinct from p_total_esperado then
    raise exception 'el total cambió: ahora es Bs % y esperabas Bs %',
      (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null), p_total_esperado
      using errcode = 'P0001';
  end if;
  -- Después de todas las operaciones, los asientos. Sin plan o regla quedan pendientes: la ventanilla no se frena.
  foreach v_id in array v_ids loop
    perform app.contabilizar_operacion(v_id);
  end loop;
  return app.cobro_resultado(v_org, p_clave);
end $function$
;

CREATE OR REPLACE FUNCTION app.kardex_hoja_registrar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_o app.operacion;
  v_uso text;
  v_pagada text;
  v_g int;
  v_f record;
  v_sig int;
  v_pal text;
  v_niv boolean;
  v_semanas jsonb;
  v_s int;
begin
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  if v_o.revierte_a is not null then
    -- Manda la fila del kardex, no el uso actual del concepto (pudo cambiar después de la venta).
    update app.kardex_hoja set anulada_por = v_o.id where org_id = new.org_id and operacion_id = v_o.revierte_a and anulada_por is null;
    update app.kardex_cobro set anulada_por = v_o.id where org_id = new.org_id and operacion_id = v_o.revierte_a and anulada_por is null;
    -- Anular semanas o una nivelación de G puede dejar a G en falta; si el vehículo ya pagó semanas de una gestión posterior, el bloqueo
    -- ya no actuaría: se rechaza. Un recibo de varias semanas puede tocar dos gestiones.
    if v_o.vehiculo_id is not null then
      v_niv := exists (select 1 from app.kardex_cobro k where k.org_id = new.org_id and k.operacion_id = v_o.revierte_a and k.semana is null);
      for v_g in select h.gestion from app.kardex_hoja h where h.org_id = new.org_id and h.operacion_id = v_o.revierte_a
                 union
                 select c.gestion from app.kardex_cobro c where c.org_id = new.org_id and c.operacion_id = v_o.revierte_a loop
        -- Una nivelación no se anula si hay otra viva de una gestión posterior cobrada después: se nivela en orden y se anula al revés.
        if v_niv then
          select c.gestion into v_sig from app.kardex_cobro c
          join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
          join app.operacion orig on orig.org_id = c.org_id and orig.id = v_o.revierte_a
          where c.org_id = new.org_id and c.vehiculo_id = v_o.vehiculo_id and c.semana is null
            and c.anulada_por is null and c.gestion > v_g and o.seq > orig.seq
          order by c.gestion desc limit 1;
          if found then
            raise exception 'no se puede anular: % de la gestión % se cobró después; anula primero esa',
              case when exists (select 1 from app.kardex_cobro k where k.org_id = new.org_id and k.operacion_id = v_o.revierte_a and k.tipo = 'frecuencia_anual')
                   then 'la frecuencia anual' else 'la nivelación' end, v_sig using errcode = 'P0001';
          end if;
        end if;
        select least(
                 (select min(h.gestion) from app.semana_pagada h
                  where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion > v_g),
                 (select min(c.gestion) from app.kardex_cobro c where c.org_id = new.org_id and c.vehiculo_id = v_o.vehiculo_id
                  and c.tipo = 'frecuencia_anual' and c.anulada_por is null and c.gestion > v_g)) into v_sig;
        if v_sig is not null then
          select * into v_f from app.faltante_hojas(new.org_id, v_o.vehiculo_id, v_g);
          if v_f.estado in ('falta', 'revisar') then
            if exists (select 1 from app.kardex_cobro c where c.org_id = new.org_id and c.vehiculo_id = v_o.vehiculo_id
                       and c.tipo = 'frecuencia_anual' and c.anulada_por is null and c.gestion = v_sig) then
              raise exception 'no se puede anular: la gestión % quedaría sin completar y ya pagó la frecuencia anual de la %; anula primero esa', v_g, v_sig
                using errcode = 'P0001';
            end if;
            select case when app.cobra_modalidad(v.modalidad) = 'hoja' then 'hojas' else 'semanas' end into v_pal
            from app.vehiculo v where v.org_id = new.org_id and v.id = v_o.vehiculo_id;
            raise exception 'no se puede anular: a la gestión % del vehículo le faltarían % % y ya % % de la gestión %; anula primero esas % de %',
              v_g, v_f.faltante, v_pal, case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_pal, v_sig, v_pal, v_sig using errcode = 'P0001';
          end if;
        end if;
      end loop;
    end if;
    return null;
  end if;
  select k.uso into v_uso from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id;
  if v_uso is null or v_uso not in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta') then
    select k.uso into v_uso from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    where l.org_id = new.org_id and l.operacion_id = new.operacion_id and k.uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta') limit 1;
    if found then
      raise exception '% va sola en su operación', case v_uso when 'hoja' then 'una hoja de ruta' else 'una nivelación o frecuencia' end using errcode = 'P0001';
    end if;
    return null;
  end if;
  if v_o.sentido <> 'entrada' or v_o.vehiculo_id is null or (new.gestion is null and v_uso = 'hoja') or new.cantidad <> trunc(new.cantidad)
     or exists (select 1 from app.operacion_linea l where l.org_id = new.org_id and l.operacion_id = new.operacion_id and l.n <> new.n) then
    raise exception '%', case when v_uso = 'hoja' then 'una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión'
                              else 'un cobro de nivelación o frecuencia es una entrada de una sola línea, con vehículo, gestión y cantidad entera' end using errcode = 'P0001';
  end if;
  if v_uso = 'hoja' then
    if new.semana is null or new.cantidad <> 1 then
      raise exception 'una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión' using errcode = 'P0001';
    end if;
    if new.semana < 1 or new.semana > 52 then
      raise exception 'la gestión % no tiene semana % (una gestión operativa tiene 52 semanas)', new.gestion, new.semana using errcode = 'P0001';
    end if;
    select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
    from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
    where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana;
    if found then -- también la pagada como frecuencia antes de un cambio de modalidad
      raise exception 'la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
    end if;
    begin
      insert into app.kardex_hoja (org_id, operacion_id, vehiculo_id, gestion, semana)
      values (new.org_id, new.operacion_id, v_o.vehiculo_id, new.gestion, new.semana);
    exception when unique_violation then
      select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
      from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
      where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana and h.anulada_por is null;
      raise exception 'la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
    end;
    return null;
  end if;
  if not (new.semana is null and new.gestion is not null) then
    -- Semanas de frecuencia, o ya transcurridas de una hoja de ruta: una (en la línea) o varias en un recibo (las trae app.cobrar y se consumen una sola vez).
    if new.semana is not null and new.gestion is not null and new.cantidad = 1 then
      v_semanas := jsonb_build_array(jsonb_build_array(new.gestion, new.semana));
    elsif new.semana is null and new.gestion is null and new.cantidad between 2 and 53 then
      v_semanas := nullif(current_setting('app.semanas_recibo', true), '')::jsonb;
      perform set_config('app.semanas_recibo', '', true);
    end if;
    if v_semanas is null or jsonb_array_length(v_semanas) <> new.cantidad then
      raise exception 'el recibo por semanas lleva una semana por unidad cobrada' using errcode = 'P0001';
    end if;
    for v_g, v_s in select (x ->> 0)::int, (x ->> 1)::int from jsonb_array_elements(v_semanas) x order by 1, 2 loop
      select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
      from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
      where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = v_g and h.semana = v_s;
      if found then
        raise exception '% % de % ya está pagada (%)', case when v_uso = 'nivelacion' then 'la semana' else 'la frecuencia de la semana' end,
          v_s, v_g, v_pagada using errcode = 'P0001';
      end if;
      insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
      values (new.org_id, new.operacion_id, v_o.vehiculo_id, v_uso, v_g, v_s, 1);
    end loop;
    return null;
  end if;
  if v_uso = 'frecuencia_anual' and (new.semana is not null or new.cantidad <> 1) then
    raise exception 'la frecuencia anual se cobra una gestión por recibo, cantidad 1' using errcode = 'P0001';
  end if;
  -- Nivelación por cantidad: la de hojas (uso 'nivelacion') o la de una frecuencia (su mismo concepto, sin semana).
  if new.cantidad not between 1 and 52 then
    raise exception 'la nivelación lleva gestión y cantidad (1 a 52), sin semana' using errcode = 'P0001';
  end if;
  insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
  values (new.org_id, new.operacion_id, v_o.vehiculo_id, v_uso, new.gestion, null, new.cantidad);
  return null;
end $function$
;

CREATE OR REPLACE FUNCTION public.cobro_vehiculo(p_vehiculo uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_veh app.vehiculo;
  v_cobra text;
  v_c record;
  v_n record;
  v_f record;
  v_gmax int;
  v_g int;
  v_ng int;
  v_bloquea boolean;
  v_pend jsonb;
  v_primera int;
  v_sin_datos int;
  v_revisar int;
  v_ref int;
  v_52 boolean; -- la gestión que toca es la en curso y su semana 52 está por vender
  v_precio numeric;
  v_semanal boolean;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN', 'FIS');
  v_rol := app.rol_actual();
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  if p_vehiculo is null or not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy(v_org);
  v_cobra := app.cobra_modalidad(v_veh.modalidad);
  v_semanal := coalesce(v_cobra <> 'frecuencia_anual', false);
  select k.codigo, k.nombre, t.precio,
         case when k.id is null then 'falta configurar el concepto'
              when not k.activo then 'el concepto ' || k.codigo || ' está inactivo'
              -- el pago anual lleva el precio de cada gestión: el de hoy puede faltar y no estorba a las anteriores
              when t.precio is null and k.uso <> 'frecuencia_anual' then 'falta la tarifa vigente del concepto ' || k.codigo
              when not app.rol_habilitado(k.roles_habilitados, v_rol) or (v_rol = 'VEN' and k.uso <> 'hoja') then 'tu rol no está habilitado para este cobro' end as motivo
    into v_c
  from (select 1) u left join app.concepto k on k.org_id = v_org and k.uso = v_cobra
  left join lateral (select tt.precio from app.tarifa tt where tt.org_id = v_org and tt.concepto_id = k.id and tt.vigente_desde <= v_hoy
                     order by tt.vigente_desde desc limit 1) t on true;
  v_res := jsonb_build_object(
    'vehiculo', jsonb_build_object('id', v_veh.id, 'codigo', v_veh.codigo, 'modalidad', v_veh.modalidad, 'baja', v_veh.baja_fecha is not null,
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = v_veh.id and vp.vigente_hasta is null limit 1),
      'titular', (select pe.nombre from app.titularidad ti join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
                  where ti.org_id = v_org and ti.vehiculo_id = v_veh.id and ti.vigente_hasta is null)),
    'cobra', v_cobra,
    'concepto', case when v_c.codigo is not null then jsonb_build_object('codigo', v_c.codigo, 'nombre', v_c.nombre) end,
    'precio', v_c.precio,
    'motivo', case when v_cobra is null then 'esta modalidad aún no tiene cobro'
                   when v_veh.baja_fecha is not null then 'el vehículo está dado de baja'
                   when not exists (select 1 from app.titularidad ti where ti.org_id = v_org and ti.vehiculo_id = v_veh.id and ti.vigente_hasta is null)
                     then 'el vehículo no tiene titular vigente'
                   else v_c.motivo end,
    'semanas', '[]'::jsonb);
  if v_cobra = 'frecuencia_anual' then
    v_res := v_res || jsonb_build_object('anual', jsonb_build_object(
      'debidas', (select coalesce(jsonb_agg(jsonb_build_object('gestion', d.gestion, 'estado', d.estado,
                           'precio', app.precio_gestion(v_org, v_cobra, d.gestion, v_hoy)) order by d.gestion), '[]'::jsonb)
                  from app.anual_debidas(v_org, v_veh.id, v_hoy) d),
      'pagadas', (select coalesce(jsonb_agg(jsonb_build_object('gestion', c.gestion, 'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy),
                           'pagada_el', o.created_at) order by c.gestion), '[]'::jsonb)
                  from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
                  where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.tipo = 'frecuencia_anual' and c.anulada_por is null)));
  end if;
  if v_semanal then
    -- Una semana pagada lo está con cualquier modalidad.
    v_res := v_res || jsonb_build_object('semanas', (
      with r as materialized (select g.gestion, x.semana from (select distinct c.gestion from app.semanas_cobrables(v_org, v_hoy) c) g
                              cross join lateral app.semanas_retorno(v_org, v_veh.id, g.gestion, v_hoy) x)
      select coalesce(jsonb_agg(jsonb_build_object('lunes', s.lunes, 'gestion', s.gestion, 'semana', s.semana, 'actual', s.actual, 'exigida', r.semana is not null,
               'atrasada', v_cobra = 'hoja' and s.lunes < v_hoy - (extract(isodow from v_hoy)::int - 1),
               'operacion_id', o.id, 'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), 'pagada_el', o.created_at) order by s.lunes), '[]'::jsonb)
      from app.semanas_cobrables(v_org, v_hoy) s
      left join app.semana_pagada h on h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = s.gestion and h.semana = s.semana
      left join app.operacion o on o.org_id = v_org and o.id = h.operacion_id
      left join r on r.gestion = s.gestion and r.semana = s.semana));
    -- La gestión que bloquea de verdad: la más antigua de las que se cobran ahora, sin semana viva, con algo pendiente antes.
    select max(s.gestion) into v_gmax from app.semanas_cobrables(v_org, v_hoy) s;
    v_ng := null;
    for v_g in select distinct s.gestion from app.semanas_cobrables(v_org, v_hoy) s order by 1 loop
      if not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = v_g)
         and exists (select 1 from app.hojas_debidas(v_org, v_veh.id, v_g)) then
        v_ng := v_g;
        exit;
      end if;
    end loop;
    v_bloquea := v_ng is not null;
    v_ng := coalesce(v_ng, v_gmax);
    -- Todo lo que se debe antes, de la más antigua a la más nueva; se cobra la primera.
    select min(d.gestion) filter (where d.estado = 'falta'), min(d.gestion) filter (where d.estado = 'sin_datos'), min(d.gestion) filter (where d.estado = 'revisar')
      into v_primera, v_sin_datos, v_revisar from app.hojas_debidas(v_org, v_veh.id, v_ng) d;
    v_ref := coalesce(least(v_primera, v_sin_datos, v_revisar), v_ng - 1); -- la más antigua, sea cual sea lo que le pasa
    select * into v_f from app.faltante_hojas(v_org, v_veh.id, v_ref);
    -- precio: el de hoy (semanas ya transcurridas de la gestión en curso); el de cada gestión que se nivela sale de precio_gestion.
    select k.codigo, k.uso, t.precio,
           case when k.id is null then 'falta configurar el concepto de nivelación'
                when not k.activo then 'el concepto ' || k.codigo || ' está inactivo'
                when not app.rol_habilitado(k.roles_habilitados, v_rol) then 'tu rol no está habilitado para la nivelación' end as motivo
      into v_n
    from (select 1) u left join app.concepto k on k.org_id = v_org and k.uso = case when v_cobra = 'hoja' then 'nivelacion' else v_cobra end
    left join lateral (select tt.precio from app.tarifa tt where tt.org_id = v_org and tt.concepto_id = k.id and tt.vigente_desde <= v_hoy
                       order by tt.vigente_desde desc limit 1) t on true;
    v_precio := app.precio_gestion(v_org, v_n.uso, v_ref, v_hoy);
    select coalesce(jsonb_agg(jsonb_build_object('gestion', d.gestion, 'faltante', d.faltante, 'precio', p.precio, 'total', p.precio * d.faltante)
                              || case when app.semana_52_por_vender(v_org, v_veh.id, d.gestion, v_hoy) then '{"antes52": true}'::jsonb else '{}'::jsonb end
                              order by d.gestion), '[]'::jsonb)
      into v_pend from app.hojas_debidas(v_org, v_veh.id, v_ng) d
      cross join lateral (select app.precio_gestion(v_org, v_n.uso, d.gestion, v_hoy) as precio) p
      where d.estado = 'falta';
    v_52 := v_f.estado = 'falta' and v_n.motivo is null and v_precio is not null and v_rol <> 'VEN'
            and app.semana_52_por_vender(v_org, v_veh.id, v_ref, v_hoy);
    v_res := v_res || jsonb_build_object('nivelacion', jsonb_build_object(
      'gestion', v_ref, 'pendientes', v_pend,
      'total_pendiente', (select case when bool_or(x ->> 'total' is null) then null else sum((x ->> 'total')::numeric) end from jsonb_array_elements(v_pend) x),
      'sin_datos_de', case when v_primera is not null then v_sin_datos end,
      'bloquea_desde', case when v_bloquea then v_ng end, 'estado', v_f.estado, 'exento', v_f.exento, 'base', v_f.base, 'nivelado', v_f.nivelado, 'minimo', v_f.minimo,
      'faltante', v_f.faltante, 'precio', v_precio, 'total', v_precio * v_f.faltante,
      'bloquea', v_bloquea,
      'motivo', case when v_f.estado = 'revisar' then 'la gestión ' || v_ref || ' se pagó en parte con otra modalidad: Contabilidad tiene que revisarla'
                     when v_f.estado = 'falta' then coalesce(v_n.motivo,
                       case when v_precio is null then 'falta el precio que regía en la gestión ' || v_ref || ' del concepto ' || v_n.codigo || ': lo carga la contadora'
                            when v_rol = 'VEN' then 'tu rol no cobra la nivelación suelta: la cobra la ventanilla'
                            when v_52 then format('primero %s la semana 52 de %s: cuenta para el mínimo y después se nivela lo que falte',
                                                  case when v_cobra = 'hoja' then 'vende la hoja de' else 'cobra' end, v_ref) end) end)
      || case when v_52 then '{"antes52": true}'::jsonb else '{}'::jsonb end);
    -- Las semanas ya transcurridas de una hoja de ruta se cobran con la nivelación, sin hoja.
    if v_cobra = 'hoja' then
      v_res := v_res || jsonb_build_object('atrasadas', jsonb_build_object('precio', v_n.precio,
        'motivo', coalesce(v_n.motivo, case when v_n.precio is null then 'falta la tarifa vigente del concepto ' || v_n.codigo end)));
    end if;
  end if;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION app.cobro_resultado(p_org uuid, p_grupo uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object('grupo', p_grupo, 'total', coalesce(sum(r.importe), 0),
    'recibos', coalesce(jsonb_agg(jsonb_build_object('operacion_id', r.id, 'serie', r.serie, 'numero', r.numero, 'uso', r.uso,
                                                      'gestion', r.gestion, 'semana', r.semana, 'cantidad', r.cantidad::int, 'precio', r.precio, 'importe', r.importe,
                                                      'anulado', r.anulado, 'semanas', r.semanas, 'unidad', r.unidad)
                                  order by (r.uso = 'ahorro'), (r.uso <> 'atrasadas'), r.numero), '[]'::jsonb))
  from (select o.id, o.serie, o.numero, case when h.operacion_id is not null then 'hoja' when c.tipo is null then 'ahorro' when c.tipo = 'frecuencia_anual' then c.tipo
                    when c.semanas is null then 'nivelacion' when c.tipo = 'nivelacion' then 'atrasadas' else 'frecuencia_semanal' end as uso,
               l.gestion, l.semana, l.cantidad, coalesce(l.precio, l.importe) as precio, l.importe, c.semanas,
               case when c.tipo like 'frecuencia%' then 'semanas' else 'hojas' end as unidad,
               exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado
        from app.operacion o
        join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
        left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
        -- una fila por recibo: el de varias semanas tiene una fila de kardex por semana
        left join lateral (select min(k.tipo) as tipo,
                             jsonb_agg(jsonb_build_object('gestion', k.gestion, 'semana', k.semana) order by k.gestion, k.semana) filter (where k.semana is not null) as semanas
                           from app.kardex_cobro k where k.org_id = o.org_id and k.operacion_id = o.id) c on true
        where o.org_id = p_org and o.grupo_id = p_grupo and o.revierte_a is null) r
$function$
;

CREATE OR REPLACE FUNCTION public.kardex_vehiculo(p_vehiculo uuid, p_gestion integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_tz text;
  v_hoy date;
  v_veh app.vehiculo;
  v_cobra text;
  v_semanal boolean;
  v_limite date;
  v_g int;
  v_alta date;
  v_datos record;
  v_res jsonb;
  v_semanas jsonb;
  v_resumen jsonb;
  v_anual jsonb;
  v_prev app.hoja_previa;
  v_f record;
  v_precio numeric;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  if p_vehiculo is null or not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  v_hoy := app.hoy();
  select o.zona_horaria into v_tz from app.org o where o.id = v_org;
  v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));
  v_cobra := app.cobra_modalidad(v_veh.modalidad);
  v_semanal := coalesce(v_cobra <> 'frecuencia_anual', false);
  v_alta := coalesce(app.vehiculo_alta(v_org, v_veh.id), date '0001-01-01');
  select * into v_datos from app.vehiculo_datos(v_org, v_veh.id);

  -- Una fila por semana. Si tras un cambio de modalidad una semana tiene dos recibos vigentes, se muestra el de la modalidad de hoy.
  with mov as (
    select h.semana, h.operacion_id, h.anulada_por, 'hoja' as cobro from app.kardex_hoja h
    where h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = v_g
    union all
    select c.semana, c.operacion_id, c.anulada_por, c.tipo from app.kardex_cobro c
    where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.semana is not null),
  vivas as (
    select distinct on (m.semana) m.semana, m.operacion_id from mov m where m.anulada_por is null order by m.semana, m.cobro is distinct from v_cobra, m.cobro),
  serv as (select e.semana from app.semanas_en_servicio(v_org, v_g, v_veh.id) e),
  filas as (
    select s.n, s.lunes, vivo.operacion_id as vivo,
           case when vivo.operacion_id is not null then 'comprada'
                when not v_semanal or not exists (select 1 from serv where serv.semana = s.n) then 'fuera' -- quien hoy no paga por semana no debe ninguna
                when s.lunes <= v_hoy then 'sin_comprar'
                else 'por_venir' end as estado
    from (select n, app.lunes_de(v_org, v_g, n) as lunes from generate_series(1, 52) n) s
    left join vivas vivo on vivo.semana = s.n
    where v_semanal or exists (select 1 from mov m where m.semana = s.n))
  select coalesce(jsonb_agg(jsonb_build_object('semana', f.n, 'lunes', f.lunes, 'estado', f.estado,
           'compra', case when f.vivo is not null then app.kardex_detalle(v_org, f.vivo, v_tz) end,
           'anuladas', coalesce((select jsonb_agg(app.kardex_detalle(v_org, a.operacion_id, v_tz) || jsonb_build_object('anulacion', app.kardex_anulacion(v_org, a.anulada_por, v_tz))
                                                  order by r.created_at)
                                 from mov a join app.operacion r on r.org_id = v_org and r.id = a.anulada_por where a.semana = f.n and a.anulada_por is not null), '[]'::jsonb))
           order by f.n), '[]'::jsonb),
         jsonb_build_object('compradas', count(*) filter (where f.estado = 'comprada'), 'sin_comprar', count(*) filter (where f.estado = 'sin_comprar'),
                            'por_venir', count(*) filter (where f.estado = 'por_venir'), 'fuera', count(*) filter (where f.estado = 'fuera'),
                            'anuladas', (select count(*) from mov a where a.anulada_por is not null))
    into v_semanas, v_resumen
  from filas f;

  select jsonb_build_object(
           'compra', (select app.kardex_detalle(v_org, c.operacion_id, v_tz) from app.kardex_cobro c
                      where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_anual' and c.anulada_por is null),
           'anuladas', coalesce((select jsonb_agg(app.kardex_detalle(v_org, c.operacion_id, v_tz) || jsonb_build_object('anulacion', app.kardex_anulacion(v_org, c.anulada_por, v_tz))
                                                  order by r.created_at)
                                 from app.kardex_cobro c join app.operacion r on r.org_id = v_org and r.id = c.anulada_por
                                 where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_anual'), '[]'::jsonb))
    into v_anual
  -- Solo pagos anuales ya cargados (antes de la regla por semanas).
  where exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_anual');

  v_res := jsonb_build_object(
    'vehiculo', jsonb_build_object('id', v_veh.id, 'codigo', v_veh.codigo, 'placa', v_datos.placa, 'titular', v_datos.titular, 'linea', v_datos.linea,
                                   'modalidad', v_veh.modalidad, 'baja_fecha', v_veh.baja_fecha, 'alta', nullif(v_alta, date '0001-01-01')),
    'gestion', v_g, 'hoy', v_hoy, 'cobra', v_cobra,
    'gestiones', app.gestiones_para_elegir(v_org, v_g),
    'semanas', v_semanas,
    'resumen', v_resumen,
    'anual', v_anual,
    'previas', null, 'nivelaciones', '[]'::jsonb, 'nivelacion', null);

  select * into v_prev from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = v_veh.id and hp.gestion = v_g;
  v_res := v_res || jsonb_build_object(
    'previas', case when v_prev.vehiculo_id is not null then jsonb_build_object('hojas', v_prev.hojas, 'exento', v_prev.exento, 'motivo', v_prev.motivo) end,
    'nivelaciones', (select coalesce(jsonb_agg(app.kardex_detalle(v_org, c.operacion_id, v_tz)
                                               || jsonb_build_object('anulada', c.anulada_por is not null,
                                                                     'anulacion', case when c.anulada_por is not null then app.kardex_anulacion(v_org, c.anulada_por, v_tz) end)
                                               order by o.created_at), '[]'::jsonb)
                     from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
                     where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.semana is null and c.tipo <> 'frecuencia_anual'));
  if v_cobra is not null then
    select * into v_f from app.faltante_hojas_a(v_org, v_veh.id, v_g);
    v_precio := app.precio_gestion(v_org, case when v_cobra = 'hoja' then 'nivelacion' else v_cobra end, v_g, v_hoy);
    select pg.fecha_limite_regularizacion into v_limite
    from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = v_org and g.anio = v_g;
    v_limite := coalesce(v_limite, app.lunes_de(v_org, v_g, 52) + 5);
    v_res := v_res || jsonb_build_object(
      'nivelacion', jsonb_build_object('estado', v_f.estado, 'exento', v_f.exento, 'motivo', v_f.motivo, 'base', v_f.base, 'previas', v_f.previas, 'nivelado', v_f.nivelado,
                                       'niveladas_tarde', (select t.tarde from app.faltante_hojas_a(v_org, v_veh.id, v_g, 0, null, v_limite) t),
                                       'minimo', v_f.minimo, 'faltante', v_f.faltante, 'precio', v_precio, 'total', v_precio * v_f.faltante));
  end if;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.elegibilidad_canaston(p_gestion integer DEFAULT NULL::integer, p_corte date DEFAULT NULL::date, p_linea uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_g int;
  v_corte date;
  v_ini date;
  v_limite date;
  v_min int;
  v_cero int;
  v_precio numeric;
  v_semanal numeric;
  v_margen int;
  v_radio int;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  if p_linea is not null and not exists (select 1 from app.linea l where l.org_id = v_org and l.id = p_linea) then
    raise exception 'línea no encontrada' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy();
  v_corte := coalesce(p_corte, v_hoy);
  if not isfinite(v_corte) or v_corte > v_hoy then
    raise exception 'la fecha de corte no puede ser futura: hoy es %', to_char(v_hoy, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));
  v_ini := app.inicio_gestion(v_org, v_g);
  if v_corte < v_ini then
    raise exception 'la gestión % empieza el %', v_g, to_char(v_ini, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select pg.fecha_limite_regularizacion, pg.minimo_hojas, pg.minimo_hojas_cero, pg.margen_hojas, pg.minimo_radio_movil into v_limite, v_min, v_cero, v_margen, v_radio
  from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = v_org and g.anio = v_g;
  v_limite := coalesce(v_limite, app.lunes_de(v_org, v_g, 52) + 5); -- sin fecha configurada: el último sábado de la semana 52
  v_min := coalesce(v_min, 48);
  v_cero := coalesce(v_cero, 52);
  v_margen := coalesce(v_margen, 12);
  v_radio := coalesce(v_radio, 52);
  v_precio := app.precio_gestion(v_org, 'nivelacion', v_g, v_hoy);
  v_semanal := app.precio_gestion(v_org, 'frecuencia_semanal', v_g, v_hoy);

  with veh as (
    select ve.id, ve.codigo, ve.modalidad, app.cobra_modalidad(ve.modalidad) as cobra, ve.baja_fecha, coalesce(app.vehiculo_alta(v_org, ve.id), date '0001-01-01') as alta
    from app.vehiculo ve
    where ve.org_id = v_org and app.cobra_modalidad(ve.modalidad) is not null and (p_linea is null or ve.linea_id = p_linea)
      and (ve.baja_fecha is null or ve.baja_fecha >= v_ini)),
  calc as (
    select v.*, d.placa, d.titular, d.linea, f.*,
           -- camioneta y volqueta no tienen Canastón
           case when v.cobra in ('frecuencia_camioneta', 'frecuencia_anual') then 'no_corresponde' when f.estado = 'revisar' then 'revisar' when f.estado = 'sin_datos' then 'sin_datos' when f.exento then 'exento' when f.faltante > 0 then 'no_elegible' else 'elegible' end as veredicto
    from veh v
    cross join lateral app.faltante_hojas_a(v_org, v.id, v_g, 0, v_corte, v_limite) f
    cross join lateral app.vehiculo_datos(v_org, v.id) d
    where v.alta <= v_ini + 363),
  filas as (
    select c.*, case when c.veredicto = 'no_elegible' then c.faltante end as pendiente,
           case c.cobra when 'hoja' then v_precio when 'frecuencia_semanal' then v_semanal end as precio_fila
    from calc c)
  select jsonb_build_object(
           'gestion', v_g, 'corte', v_corte, 'hoy', v_hoy, 'limite', v_limite,
           'semanas_restantes', case when v_hoy <= v_ini + 363 then (select count(*) from generate_series(1, 52) n where app.lunes_de(v_org, v_g, n) > v_hoy) end, 'minimo', v_min, 'minimo_cero', v_cero, 'margen', v_margen, 'minimo_radio', v_radio, 'precio', v_precio, 'precio_semanal', v_semanal,
           'gestiones', app.gestiones_para_elegir(v_org, v_g),
           'resumen', jsonb_build_object('total', count(*), 'elegibles', count(*) filter (where f.veredicto = 'elegible'),
                                         'no_elegibles', count(*) filter (where f.veredicto = 'no_elegible'), 'sin_datos', count(*) filter (where f.veredicto = 'sin_datos'),
                                         'exentos', count(*) filter (where f.veredicto = 'exento'), 'revisar', count(*) filter (where f.veredicto = 'revisar'),
                                         'no_corresponde', count(*) filter (where f.veredicto = 'no_corresponde'), 'faltante', coalesce(sum(f.pendiente), 0),
                                         'monto', case when coalesce(bool_or(f.pendiente is not null and f.precio_fila is null), false) then null
                                                       else coalesce(sum(f.precio_fila * f.pendiente), 0) end),
           'vehiculos', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', f.id, 'codigo', f.codigo, 'placa', f.placa, 'titular', f.titular, 'linea', f.linea,
                                    'modalidad', f.modalidad, 'cobra', f.cobra, 'baja_fecha', f.baja_fecha, 'alta', nullif(f.alta, date '0001-01-01'),
                                    'alta_mitad', f.alta > v_ini and f.alta <= v_ini + 363, 'estado', f.veredicto,
                                    'compradas', case when f.veredicto in ('elegible', 'no_elegible') then f.base - f.previas end, 'previas', f.previas,
                                    'niveladas', f.nivelado, 'niveladas_tarde', f.tarde, 'minimo', case when f.veredicto in ('elegible', 'no_elegible') then f.minimo end,
                                    'faltante', f.pendiente, 'monto', f.precio_fila * f.pendiente, 'motivo', f.motivo)
                       order by case f.veredicto when 'no_elegible' then 0 when 'revisar' then 1 when 'sin_datos' then 2 when 'elegible' then 3 when 'exento' then 4 else 5 end, f.pendiente desc nulls last, f.placa, f.codigo),
                       '[]'::jsonb))
    into v_res
  from filas f;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.semanas_sin_comprar(p_gestion integer DEFAULT NULL::integer, p_linea uuid DEFAULT NULL::uuid, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_g int;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  if p_modalidad is not null and p_modalidad not in ('hoja_ruta', 'camioneta', 'radio_movil', 'volqueta') then
    raise exception 'la modalidad debe ser hoja de ruta, camioneta, radiomóvil o volqueta' using errcode = 'P0001';
  end if;
  if p_linea is not null and not exists (select 1 from app.linea l where l.org_id = v_org and l.id = p_linea) then
    raise exception 'línea no encontrada' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy();
  v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));

  with sem as (select n, app.lunes_de(v_org, v_g, n) as lunes from generate_series(1, 52) n),
  compras as (select distinct h.vehiculo_id, h.semana from app.semana_pagada h where h.org_id = v_org and h.gestion = v_g),
  veh as (
    select ve.id, ve.codigo, ve.modalidad
    from app.vehiculo ve
    where ve.org_id = v_org and ve.modalidad in ('hoja_ruta', 'camioneta', 'radio_movil') -- la volqueta paga por año
      and (p_modalidad is null or ve.modalidad = p_modalidad) and (p_linea is null or ve.linea_id = p_linea)),
  por_veh as (
    select v.id, v.codigo, v.modalidad,
           count(*) filter (where k.semana is not null)::int as compradas,
           count(*) filter (where k.semana is null)::int as sin_comprar,
           array_agg(s.semana order by s.semana) filter (where k.semana is null) as semanas
    from veh v
    join app.semanas_en_servicio(v_org, v_g) s on s.vehiculo_id = v.id and s.lunes <= v_hoy
    left join compras k on k.vehiculo_id = v.id and k.semana = s.semana
    group by v.id, v.codigo, v.modalidad
    having count(*) filter (where k.semana is null) > 0),
  filas as (
    select p.*, d.placa, d.titular, d.linea,
           coalesce((select hp.hojas from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = p.id and hp.gestion = v_g), 0) as previas,
           (select coalesce(sum(case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end), 0)::int from app.kardex_cobro c
            where c.org_id = v_org and c.vehiculo_id = p.id and c.gestion = v_g and c.semana is null and c.anulada_por is null) as niveladas
    from por_veh p cross join lateral app.vehiculo_datos(v_org, p.id) d)
  select jsonb_build_object(
           'gestion', v_g, 'hoy', v_hoy,
           'gestiones', app.gestiones_para_elegir(v_org, v_g),
           'transcurridas', (select count(*) from sem s where s.lunes <= v_hoy),
           'filtros', jsonb_build_object('linea', p_linea, 'modalidad', p_modalidad),
           'total', jsonb_build_object('vehiculos', count(*), 'semanas', coalesce(sum(f.sin_comprar), 0)),
           'vehiculos', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', f.id, 'codigo', f.codigo, 'placa', f.placa, 'titular', f.titular, 'linea', f.linea,
                                    'modalidad', f.modalidad, 'compradas', f.compradas, 'sin_comprar', f.sin_comprar, 'previas', f.previas, 'niveladas', f.niveladas,
                                    'semanas', to_jsonb(f.semanas)) order by f.sin_comprar desc, f.placa, f.codigo), '[]'::jsonb))
    into v_res
  from filas f;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.frecuencias_pendientes()
 RETURNS TABLE(vehiculo_id uuid, codigo text, placa text, titular text, gestion integer, semana integer, debe integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN', 'FIS');
  return query
  select ve.id, ve.codigo, vp.placa, pe.nombre, a.gestion, a.semana, a.semana - p.n::int
  from app.semana_operativa(v_org, app.hoy(v_org)) a
  join app.vehiculo ve on ve.org_id = v_org and ve.modalidad in ('radio_movil', 'camioneta') and ve.baja_fecha is null
  left join app.vehiculo_placa vp on vp.org_id = ve.org_id and vp.vehiculo_id = ve.id and vp.vigente_hasta is null
  left join app.titularidad ti on ti.org_id = ve.org_id and ti.vehiculo_id = ve.id and ti.vigente_hasta is null
  left join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
  -- Cuentan las pagadas hasta la semana actual, las niveladas y las previas; un exento no debe ninguna.
  cross join lateral (
    select coalesce((select hp.hojas from app.hoja_previa hp where hp.org_id = ve.org_id and hp.vehiculo_id = ve.id and hp.gestion = a.gestion), 0)
         + (select count(*) from app.semana_pagada h where h.org_id = ve.org_id and h.vehiculo_id = ve.id and h.gestion = a.gestion and h.semana <= a.semana)
         + (select coalesce(sum(case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end), 0) from app.kardex_cobro c
            where c.org_id = ve.org_id and c.vehiculo_id = ve.id and c.gestion = a.gestion and c.semana is null and c.anulada_por is null) as n) p
  where a.gestion is not null and a.semana - p.n > 0
    and not exists (select 1 from app.hoja_previa hp where hp.org_id = ve.org_id and hp.vehiculo_id = ve.id and hp.gestion = a.gestion and hp.exento)
  order by a.semana - p.n desc, vp.placa, ve.codigo;
end $function$
;

CREATE OR REPLACE FUNCTION public.guardar_hojas_previas(p_vehiculo uuid, p_gestion integer, p_hojas integer, p_exento boolean, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_veh app.vehiculo;
  v_placa text;
  v_sig int;
  v_pal text;  -- 'hojas' o 'semanas', para los mensajes
begin
  perform app.exigir_rol('CON');
  v_pal := case when (select app.cobra_modalidad(v.modalidad) from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo) like 'frecuencia%' then 'semanas' else 'hojas' end;

  if p_vehiculo is null or p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica el vehículo y la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  if coalesce(p_exento, false) then
    if coalesce(p_hojas, 0) <> 0 or btrim(coalesce(p_motivo, '')) = '' then
      raise exception 'una exención lleva 0 % y el motivo (por ejemplo, vehículo nuevo)', v_pal using errcode = 'P0001';
    end if;
  elsif p_hojas is null or p_hojas not between 0 and 52 then
    raise exception 'las % previas van de 0 a 52', v_pal using errcode = 'P0001';
  end if;
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if app.cobra_modalidad(v_veh.modalidad) = 'frecuencia_anual' and not coalesce(p_exento, false) and p_hojas not in (0, 52) then
    raise exception 'la volqueta paga por año: anota 52 si la gestión % está pagada y 0 si no', p_gestion using errcode = 'P0001';
  end if;
  select coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = p_vehiculo and vp.vigente_hasta is null limit 1), v_veh.codigo)
    into v_placa;
  select min(h.gestion) into v_sig from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion > p_gestion;
  if v_sig is not null then
    raise exception 'el vehículo % ya % % de la gestión %: las % previas de % ya no se corrigen (anula esas primero)',
      v_placa, case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_pal, v_sig, v_pal, p_gestion using errcode = 'P0001';
  end if;
  select min(c.gestion) into v_sig from app.kardex_cobro c
  where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion > p_gestion and c.tipo = 'frecuencia_anual' and c.anulada_por is null;
  if v_sig is not null then
    raise exception 'el vehículo % ya pagó la gestión %: la gestión % ya no se corrige (anula ese pago primero)', v_placa, v_sig, p_gestion using errcode = 'P0001';
  end if;
  if exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana is null and c.anulada_por is null) then
    raise exception 'el vehículo % tiene una nivelación vigente de la gestión %: anúlala antes de corregir las % previas', v_placa, p_gestion, v_pal using errcode = 'P0001';
  end if;
  if coalesce(p_hojas, 0) + (select count(*) from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion) > 52 then
    raise exception 'las % previas más las % en el sistema pasarían de 52 en la gestión %', v_pal, case when v_pal = 'hojas' then 'vendidas' else 'pagadas' end, p_gestion using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
  values (v_org, p_vehiculo, p_gestion, coalesce(p_hojas, 0), coalesce(p_exento, false), nullif(btrim(p_motivo), ''))
  on conflict (org_id, vehiculo_id, gestion) do update
    set hojas = excluded.hojas, exento = excluded.exento, motivo = excluded.motivo, actualizado_por = auth.uid(), updated_at = now();
end $function$
;

CREATE OR REPLACE FUNCTION public.imprimir_recibos(p_operaciones uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN');
  if p_operaciones is null or array_ndims(p_operaciones) is distinct from 1 or cardinality(p_operaciones) not between 1 and 60 then
    raise exception 'indica de 1 a 60 recibos' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(p_operaciones) x where x is null) then
    raise exception 'los recibos no pueden ser nulos' using errcode = 'P0001';
  end if;
  select array_agg(distinct x order by x) into v_ids from unnest(p_operaciones) x;
  if cardinality(v_ids) <> cardinality(p_operaciones) then
    raise exception 'hay recibos repetidos' using errcode = 'P0001';
  end if;
  if (select count(*) from app.operacion o where o.org_id = v_org and o.id = any (v_ids)) <> cardinality(v_ids) then
    raise exception 'recibo no encontrado' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (o.revierte_a is not null or not (o.serie in ('HR', 'AH', 'EG')
                  -- Las series son libres (las fija cada concepto): lo que da formato es el concepto. Cobros de ingreso (los mismos que registrar_ingreso admite) y nivelación o frecuencias.
                  or (o.sentido = 'entrada' and o.caja_destino_id is null and exists (
                        select 1 from app.obligacion_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id))
                  or (o.sentido = 'entrada' and o.caja_destino_id is null and exists (
                        select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
                        where l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
                          and (k.uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta')
                               or (k.uso is null and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia', 'aporte_patrimonial')))))))) then
    raise exception 'este recibo aún no tiene formato' using errcode = 'P0001';
  end if;
  if app.rol_actual() in ('SEC', 'VEN') and exists (
       -- Por lo que quedó registrado, no por el uso que hoy tiene el concepto (Contabilidad puede moverlo): el kardex para hojas y nivelación,
       -- la serie y la caja para el ahorro.
       select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and (o.sentido <> 'entrada' or not case app.rol_actual()
         when 'SEC' then o.serie = 'AH' and exists (select 1 from app.caja k where k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro')
         else exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
              or exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and c.tipo = 'nivelacion')
         end)) then
    raise exception 'tu rol no está habilitado para imprimir ese recibo' using errcode = '42501';
  end if;
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.sentido = 'salida') then
    raise exception 'tu rol no imprime comprobantes de egreso' using errcode = '42501';
  end if;
  -- AUX imprime solo lo que registró cuando hay detalle (pagador, glosa): sin él (hojas, ahorros, nivelaciones, frecuencias) no hay nada ajeno que leer.
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
                                          where o.org_id = v_org and o.id = any (v_ids) and o.creado_por is distinct from auth.uid()) then
    raise exception 'solo puedes imprimir los ingresos que registraste tú' using errcode = '42501';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie <> 'HR' and (o.total < 0.10 or o.total > 999999.99)) then
    raise exception 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)' using errcode = 'P0001';
  end if;
  -- El formato imprime una sola línea por recibo: si no, no se imprime a medias.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (select count(*) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id) <> 1) then
    raise exception 'este recibo no tiene el formato de una sola línea' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie = 'EG'
             and not exists (select 1 from app.operacion_detalle d where d.org_id = o.org_id and d.operacion_id = o.id)) then
    raise exception 'este egreso no tiene detalle: no se puede imprimir' using errcode = 'P0001';
  end if;
  -- Dos impresiones simultáneas del mismo recibo se serializan: solo una es el original.
  perform pg_advisory_xact_lock(hashtextextended('impresion:' || v_org::text || ':' || x::text, 0)) from unnest(v_ids) x;

  select coalesce(jsonb_agg(r.j order by r.ord), '[]'::jsonb) into v_res
  from (
    select p.ord, jsonb_build_object(
      'operacion_id', o.id, 'serie', o.serie, 'numero', o.numero, 'numero_texto', lpad(o.numero::text, 6, '0'),
      'copia', exists (select 1 from app.impresion i where i.org_id = o.org_id and i.operacion_id = o.id),
      'anulado', exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id),
      'fecha', o.fecha, 'hora', to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
      'titular', pe.nombre,
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
                  and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
      'linea', li.codigo,
      'semana', coalesce(h.semana, l.semana), 'gestion', coalesce(h.gestion, l.gestion), -- solo lo guardado: nunca se recalcula con el calendario de hoy
      'concepto_codigo', k.codigo, 'concepto_nombre', k.nombre,
      'cantidad', l.cantidad, 'precio', coalesce(l.precio, l.importe), 'importe', l.importe, 'total', o.total)
      || case when o.serie = 'EG' then jsonb_build_object(
           'caja_codigo', ca.codigo, 'caja_nombre', ca.nombre, 'moneda', o.moneda,
           'beneficiario', coalesce(d.beneficiario, pe.nombre), 'glosa', d.glosa, 'respaldo', d.respaldo,
           'fondo_codigo', f.codigo, 'fondo_nombre', f.nombre)
         when o.serie not in ('HR', 'AH') then jsonb_build_object(
           'caja_nombre', ca.nombre, 'pagador', coalesce(d.beneficiario, pe.nombre), 'glosa', coalesce(d.glosa, k.nombre), 'respaldo', d.respaldo,
           'fondo_codigo', fa.codigo, 'fondo_nombre', fa.nombre)
         else '{}'::jsonb end
      -- Frecuencia (la decide el kardex): sus semanas y la semana operativa del día del cobro (el calendario de una gestión con ventas no se mueve).
      || case when fr.tipo is not null then jsonb_build_object('frecuencia', fr.tipo, 'semanas', coalesce(fr.semanas, '[]'::jsonb),
           'semana_cobro', so.semana, 'gestion_cobro', so.gestion) else '{}'::jsonb end as j
    from unnest(p_operaciones) with ordinality p (id, ord)
    join app.operacion o on o.org_id = v_org and o.id = p.id
    join app.org g on g.id = o.org_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id
    left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
    -- Fondo del recibo de ingreso: el que el asiento usó (un solo fondo). Si la regla reparte entre varios o no lleva fondo, no se imprime ninguno.
    left join lateral (select max(c.codigo) as codigo, max(c.nombre) as nombre from app.asiento a
                       join app.asiento_linea al on al.org_id = a.org_id and al.asiento_id = a.id and al.centro_costo_id is not null
                       join app.centro_costo c on c.org_id = al.org_id and c.id = al.centro_costo_id
                       where a.org_id = o.org_id and a.operacion_id = o.id having count(distinct al.centro_costo_id) = 1) fa on true
    left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
    left join lateral (select min(c.tipo) as tipo,
                         jsonb_agg(jsonb_build_object('gestion', c.gestion, 'semana', c.semana) order by c.gestion, c.semana) filter (where c.semana is not null) as semanas
                       from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and (c.tipo <> 'nivelacion' or c.semana is not null)) fr on true
    left join lateral app.semana_operativa(v_org, o.fecha) so on true
    left join app.persona pe on pe.org_id = o.org_id and pe.id = o.persona_id
    left join app.vehiculo ve on ve.org_id = o.org_id and ve.id = o.vehiculo_id
    left join app.linea li on li.org_id = ve.org_id and li.id = ve.linea_id
  ) r;
  if jsonb_array_length(v_res) <> cardinality(v_ids) then
    raise exception 'no se pudieron preparar todos los recibos' using errcode = 'P0001';
  end if;
  insert into app.impresion (org_id, operacion_id) select v_org, x from unnest(v_ids) x;
  return v_res;
end $function$
;

CREATE OR REPLACE FUNCTION public.fijar_uso_concepto(p_uso text, p_concepto text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_otro text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_uso is null or p_uso not in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta', 'deuda_entrada', 'deuda_salida') then
    raise exception 'uso inválido: hoja, ahorro, nivelacion, frecuencia_semanal, frecuencia_anual, frecuencia_camioneta, deuda_entrada o deuda_salida' using errcode = 'P0001';
  end if;
  -- Dos cambios del mismo uso se serializan: el segundo ve el resultado del primero.
  perform pg_advisory_xact_lock(hashtextextended('concepto_uso:' || v_org::text, 0));
  -- Todos los conceptos afectados (el destino y el que hoy tiene el uso) se bloquean juntos y por id: un solo orden, sin deadlock con el cobro.
  perform 1 from app.concepto k where k.org_id = v_org and (k.codigo = p_concepto or k.uso = p_uso) order by k.id for update;
  if p_concepto is not null then
    select k.id into v_id from app.concepto k where k.org_id = v_org and k.codigo = p_concepto;
    if not found then
      raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
    end if;
  end if;
  if v_id is not null then
    select k.uso into v_otro from app.concepto k where k.id = v_id;
    if v_otro is not null and v_otro <> p_uso then
      raise exception 'el concepto % ya tiene el uso %: quítalo primero con fijar_uso_concepto(''%'', null)', p_concepto, v_otro, v_otro using errcode = 'P0001';
    end if;
  end if;
  update app.concepto set uso = null where org_id = v_org and uso = p_uso and id is distinct from v_id;
  if v_id is not null then
    update app.concepto set uso = p_uso where id = v_id;
  end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.estado_configuracion()
 RETURNS TABLE(clave text, titulo text, ok boolean, aviso boolean, detalle text, ruta text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_n int;
  v_a int;
  v_b int;
  v_c int;
  v_d int;
  v_m int;
  v_txt text;
  v_plan uuid;
  v_pest text;
  v_pmes int;
  v_prob text[];
  v_rep text;
  v_listo boolean;
  v_hay boolean;
  v_nrep int;
  s record;
  kc app.concepto;
  fc app.centro_costo;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_hoy := app.hoy();

  -- Gestión abierta que cubre hoy y, dentro de ella, un periodo abierto que contenga hoy (cobrar exige el periodo, no solo la gestión).
  select g.anio::text, p.estado::text, p.mes into v_txt, v_pest, v_pmes
  from app.gestion g left join app.periodo p on p.org_id = g.org_id and p.gestion_id = g.id and v_hoy between p.fecha_inicio and p.fecha_fin
  where g.org_id = v_org and g.estado = 'abierto' and v_hoy between g.fecha_inicio and g.fecha_fin;
  clave := 'gestion'; titulo := 'Gestión contable abierta'; ruta := '/configuracion/gestion'; aviso := false;
  ok := v_txt is not null and v_pest = 'abierto';
  detalle := case when v_txt is null then 'No hay una gestión abierta que cubra hoy.'
                  when v_pest is distinct from 'abierto' then 'El periodo de hoy (' || lpad(coalesce(v_pmes, 0)::text, 2, '0') || '/' || v_txt || ') '
                       || case v_pest when 'cerrado' then 'está cerrado: Contabilidad o Administración debe reabrirlo para poder cobrar.'
                                      when 'en_revision' then 'está en revisión: devuélvelo a abierto para poder cobrar.'
                                      else 'no existe: revisa la gestión.' end
                  else 'Gestión ' || v_txt || ' abierta, con el periodo de hoy abierto.' end;
  return next;

  -- Plan de cuentas que rige hoy.
  select p.codigo, p.id into v_txt, v_plan from app.plan_cuentas p
  where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1;
  clave := 'plan'; titulo := 'Plan de cuentas activo'; ruta := '/configuracion/plan'; aviso := false;
  ok := v_txt is not null;
  detalle := case when ok then 'Plan «' || v_txt || '» vigente.' else 'Ningún plan de cuentas está activo.' end;
  return next;

  -- Series con número inicial confirmado: existir en app.serie ya significa que alguien lo fijó con configurar_serie.
  for s in select * from (values ('HR', 'hojas de ruta'), ('AH', 'ahorro'), ('MV', 'materiales y otros cobros'), ('EG', 'egresos')) t (codigo, uso) loop
    select case when e.anual and e.anio < extract(year from v_hoy) then 0 else e.ultimo end into v_n from app.serie e where e.org_id = v_org and e.codigo = s.codigo;
    clave := 'serie_' || lower(s.codigo); titulo := 'Serie ' || s.codigo || ' (' || s.uso || ')'; ruta := '/configuracion/series'; aviso := false;
    ok := v_n is not null;
    detalle := case when ok then 'El próximo recibo será el N.º ' || (v_n + 1) || '.' else 'Falta fijar el número inicial.' end;
    return next;
  end loop;

  -- Cajas: ingresos y ahorro en Bs son las que usa la ventanilla. Aviso: una caja cuya cuenta no sirve en el plan vigente.
  select count(*) filter (where c.tipo = 'ingresos' and c.moneda = 'BOB'),
         count(*) filter (where c.tipo = 'ahorro' and c.moneda = 'BOB'),
         count(*) filter (where c.tipo <> 'banco')
    into v_a, v_b, v_n from app.caja c where c.org_id = v_org;
  -- Cuenta ausente o no imputable en el plan vigente (v_c) y cuenta en otra moneda que la caja (v_m).
  select count(*) filter (where not exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.imputable and u.activa)),
         count(*) filter (where exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.moneda <> c.moneda))
    into v_c, v_m from app.caja c where c.org_id = v_org and c.tipo <> 'banco' and v_plan is not null;
  clave := 'cajas'; titulo := 'Cajas de ingresos y de ahorro (Bs)'; ruta := '/configuracion/cajas';
  ok := v_a > 0 and v_b > 0;
  aviso := ok and (v_c > 0 or v_m > 0);
  detalle := case when not ok then 'Faltan: ' || concat_ws(' y ', case when v_a = 0 then 'caja de ingresos en Bs' end, case when v_b = 0 then 'caja de ahorro en Bs' end) || '.'
                  when aviso then concat_ws(' ', case when v_c > 0 then v_c || ' caja(s) usan una cuenta que no existe o no es imputable en el plan vigente.' end,
                                                 case when v_m > 0 then v_m || ' caja(s) usan una cuenta de otra moneda que la caja.' end)
                  else v_n || ' caja(s) configuradas.' end;
  return next;

  select count(*) into v_n from app.centro_costo f where f.org_id = v_org and f.vigente_desde <= v_hoy and (f.vigente_hasta is null or f.vigente_hasta >= v_hoy);
  clave := 'fondos'; titulo := 'Fondos'; ruta := '/configuracion/fondos'; aviso := false;
  ok := v_n > 0;
  detalle := case when ok then v_n || ' fondo(s) vigentes.' else 'No hay fondos vigentes.' end;
  return next;

  select count(*) into v_n from app.linea l where l.org_id = v_org;
  clave := 'lineas'; titulo := 'Líneas'; ruta := '/configuracion/lineas'; aviso := false;
  ok := v_n > 0;
  detalle := case when ok then v_n || ' línea(s).' else 'No hay líneas registradas.' end;
  return next;

  -- Conceptos activos: cada uno necesita regla contable vigente del sentido que usa (cobros: entrada; egresos: salida)
  -- y, si no es de importe libre, tarifa vigente. El sentido solo se exige a las naturalezas que lo fijan.
  select count(*),
         count(*) filter (where not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy)),
         count(*) filter (where not k.importe_libre and not exists (select 1 from app.tarifa t where t.org_id = k.org_id and t.concepto_id = k.id and t.vigente_desde <= v_hoy)),
         count(*) filter (where exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy)
                            and not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy
                                              and r.sentido = case when k.naturaleza = 'egreso' then 'salida' else 'entrada' end)
                            and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'material', 'cobro_cxc', 'aporte_patrimonial', 'ahorro', 'egreso'))
    into v_n, v_a, v_b, v_d from app.concepto k where k.org_id = v_org and k.activo;
  clave := 'conceptos'; titulo := 'Conceptos con regla contable y tarifa'; ruta := '/configuracion/conceptos'; aviso := false;
  ok := v_n > 0 and v_a = 0 and v_b = 0 and v_d = 0;
  select count(*) into v_nrep from app.concepto k where k.org_id = v_org and k.activo and app.reparto_no_suma(v_org, k.id, v_hoy) is not null;
  aviso := ok and v_nrep > 0;
  detalle := case when v_n = 0 then 'No hay conceptos activos.'
                  when ok then v_n || ' concepto(s) activos, todos con regla' || (case when exists (select 1 from app.concepto z where z.org_id = v_org and z.activo and not z.importe_libre) then ' y tarifa' else '' end) || '.'
                       || case when aviso then ' Aviso: ' || v_nrep || ' con un reparto por fondo que no suma la tarifa vigente (sus cobros quedan pendientes).' else '' end
                  else concat_ws(' · ', case when v_a > 0 then v_a || ' sin regla vigente' end,
                                        case when v_d > 0 then v_d || ' con regla del sentido contrario (los cobros usan «entrada»; los egresos, «salida»)' end,
                                        case when v_b > 0 then v_b || ' sin tarifa vigente' end) || '.' end;
  return next;

  -- Concepto de la hoja y del ahorro: lo que cobrar_hojas exige de ellos. AUX es el rol de la ventanilla: la hoja debe estar habilitada para AUX;
  -- el ahorro no (cobrar_hojas exime a AUX de su habilitación: solo ahorra dentro del cobro, y el constraint concepto_aux_solo_venta lo prohíbe).
  for s in select * from (values ('hoja', 'Concepto de la hoja de ruta (uso «hoja»)', null), ('ahorro', 'Concepto del ahorro (uso «ahorro»)', null),
                                 ('nivelacion', 'Concepto de la nivelación (uso «nivelacion»)', null),
                                 ('frecuencia_semanal', 'Concepto de la frecuencia semanal (uso «frecuencia_semanal»)', 'radio_movil'),
                                 ('frecuencia_anual', 'Concepto de la frecuencia anual de volquetas (uso «frecuencia_anual»)', 'volqueta'),
                                 ('frecuencia_camioneta', 'Concepto de la frecuencia de camionetas (uso «frecuencia_camioneta»)', 'camioneta')) t (uso, tit, modalidad) loop
    select * into kc from app.concepto z where z.org_id = v_org and z.uso = s.uso and z.activo;
    clave := 'uso_' || s.uso; titulo := s.tit; ruta := '/configuracion/conceptos'; aviso := false;
    v_prob := array[]::text[];
    if found then
      if s.uso <> 'ahorro' and not ('AUX'::app.rol = any (kc.roles_habilitados)) then
        v_prob := v_prob || 'no está habilitado para la ventanilla (AUX): habilítalo en el concepto'::text;
      end if;
      if kc.centro_costo_id is not null then
        select * into fc from app.centro_costo z where z.org_id = v_org and z.id = kc.centro_costo_id;
        if fc.vigente_desde > v_hoy or fc.vigente_hasta < v_hoy then
          v_prob := v_prob || ('su fondo por defecto ' || fc.codigo || ' no está vigente hoy (rige del ' || to_char(fc.vigente_desde, 'DD/MM/YYYY')
                     || coalesce(' al ' || to_char(fc.vigente_hasta, 'DD/MM/YYYY'), ' en adelante') || '): elige otro fondo en el concepto o crea uno vigente');
        end if;
      end if;
      if s.uso <> 'ahorro' and not exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = kc.id and t.vigente_desde <= v_hoy) then
        v_prob := v_prob || 'no tiene una tarifa vigente: créala en el concepto'::text;
      end if;
      if not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = v_org and r.concepto_id = kc.id and r.sentido = 'entrada'
                       and r.vigente_desde <= v_hoy and (r.moneda is null or r.moneda = 'BOB')) then
        v_prob := v_prob || 'no tiene una regla contable de entrada vigente en Bs: créala en el concepto'::text;
      end if;
    end if;
    v_listo := kc.id is not null and cardinality(v_prob) = 0;
    -- Frecuencias: solo hacen falta si hay vehículos de esa modalidad; sin concepto listo es un aviso, no un bloqueo.
    v_hay := s.modalidad is not null and exists (select 1 from app.vehiculo ve where ve.org_id = v_org and ve.modalidad = s.modalidad and ve.baja_fecha is null);
    ok := v_listo or s.modalidad is not null;
    v_rep := case when kc.id is not null then app.reparto_no_suma(v_org, kc.id, v_hoy) end;
    aviso := (v_listo and v_rep is not null) or (not v_listo and v_hay);
    detalle := case when not v_listo and s.modalidad is not null and not v_hay then 'No hay vehículos de esta modalidad: no hace falta.'
                    when not v_listo and s.modalidad is not null and kc.id is null then 'Aviso: hay vehículos de esta modalidad y ningún concepto activo tiene este uso.'
                    when not v_listo and s.modalidad is not null then 'Aviso: hay vehículos de esta modalidad y el concepto ' || kc.codigo || ' ' || array_to_string(v_prob, '; y ') || '.'
                    when kc.id is null then 'Ningún concepto activo tiene este uso.'
                    when aviso then 'Concepto ' || kc.codigo || '. Aviso: ' || v_rep || ' (los cobros quedan pendientes hasta corregir la regla).'
                    when ok then 'Concepto ' || kc.codigo || '.'
                    else 'El concepto ' || kc.codigo || ' ' || array_to_string(v_prob, '; y ') || '.' end;
    return next;
  end loop;

  -- Traspasos y ahorro en dólares (BAN-01): no hacen falta para cobrar, así que solo aparecen si hay con qué usarlos y, sin configurar, avisan.
  if exists (select 1 from app.caja c where c.org_id = v_org and (c.tipo = 'banco' or (c.tipo = 'ingresos' and c.moneda = 'USD'))) then
    select * into kc from app.concepto z where z.org_id = v_org and z.naturaleza = 'traspaso' and z.activo order by z.codigo limit 1;
    v_listo := kc.id is not null
      and (select count(*) from app.concepto z where z.org_id = v_org and z.naturaleza = 'traspaso' and z.activo) = 1
      and exists (select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.importe = 'diferencia_cambio'
                  where r.org_id = v_org and r.concepto_id = kc.id and r.sentido = 'salida' and r.moneda is null and r.reemplazada_en is null
                    and r.vigente_desde <= v_hoy);
    clave := 'traspasos'; titulo := 'Traspasos entre cajas y bancos'; ruta := '/configuracion/traspasos'; ok := true; aviso := not v_listo;
    detalle := case when v_listo then 'Concepto ' || kc.codigo || '.'
                    else 'Aviso: hay cuentas de banco o cajas en dólares y los traspasos todavía no se pueden registrar: falta su cuenta de diferencia de cambio.' end;
    return next;
  end if;
  if exists (select 1 from app.caja c where c.org_id = v_org and c.tipo = 'ahorro' and c.moneda = 'USD') then
    v_listo := exists (
      select 1 from app.concepto k
      join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.sentido = 'entrada' and r.reemplazada_en is null
        and (r.moneda = 'USD' or r.moneda is null) and r.vigente_desde <= v_hoy
      join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.lado = 'haber'
      join app.cuenta u on u.org_id = k.org_id and u.plan_id = v_plan and u.codigo = l.cuenta_codigo and u.moneda = 'USD'
      where k.org_id = v_org and k.uso = 'ahorro' and k.activo);
    clave := 'ahorro_usd'; titulo := 'Ahorro en dólares'; ruta := '/configuracion/traspasos'; ok := true; aviso := not v_listo;
    detalle := case when v_listo then 'La cuenta del ahorro en dólares está configurada.'
                    else 'Aviso: hay una caja de ahorro en dólares y falta la cuenta donde se registra: esos ahorros quedarían sin asiento.' end;
    return next;
  end if;

  -- Usuarios: hace falta al menos un ADM y un AUX; sin CON es solo aviso.
  select count(*) filter (where u.rol = 'ADM'), count(*) filter (where u.rol = 'CON'), count(*) filter (where u.rol = 'AUX')
    into v_a, v_b, v_c from app.usuario_rol u where u.org_id = v_org and u.activo;
  clave := 'usuarios'; titulo := 'Usuarios con rol'; ruta := '/configuracion/usuarios';
  ok := v_a > 0 and v_c > 0;
  aviso := ok and v_b = 0;
  detalle := 'ADM ' || v_a || ' · CON ' || v_b || ' · AUX ' || v_c || case when not ok then '. Hace falta al menos un ADM y un AUX.' when aviso then '. Sin usuario de Contabilidad.' else '.' end;
  if app.rol_actual() in ('ADM', 'CON') then return next; end if;

  -- Deudas (opcional): solo aparece si algo de ellas está configurado; avisa si quedó a medias.
  select count(*) into v_a from app.concepto k where k.org_id = v_org and k.activo and k.uso in ('deuda_entrada', 'deuda_salida');
  select count(*) into v_b from app.cuenta_deuda d where d.org_id = v_org;
  if v_a > 0 or v_b > 0 then
    clave := 'deudas'; titulo := 'Cuentas por cobrar y por pagar'; ruta := case when v_b = 0 then '/configuracion/plan' else '/configuracion/conceptos' end;
    ok := true; aviso := v_a < 2 or v_b = 0;
    detalle := case when v_b = 0 then 'Aviso: hay un concepto de deudas y ninguna cuenta marcada como cuenta de deudas.'
                    when v_a < 2 then 'Aviso: hay cuentas de deudas y falta un concepto activo con uso «deuda_entrada» o «deuda_salida».'
                    else v_b || ' cuenta(s) de deudas y sus dos conceptos.' end;
    return next;
  end if;
end $function$
;

CREATE OR REPLACE FUNCTION app.bitacora_texto(p_valor text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(
    (select e.n from (values
      ('ADM', 'Administración'), ('CON', 'Contabilidad'), ('AUX', 'Auxiliar de ventanilla'), ('SEC', 'Secretaría de ahorro'), ('VEN', 'Delegado'), ('FIS', 'Fiscalización'), ('hoja_ruta', 'Hoja de ruta'), ('camioneta', 'Camioneta'),
      ('radio_movil', 'Radiomóvil'), ('volqueta', 'Volqueta'), ('natural', 'Persona natural'), ('juridica', 'Persona jurídica'), ('deudora', 'Deudora'),
      ('acreedora', 'Acreedora'), ('abierto', 'Abierto'), ('en_revision', 'En revisión'), ('cerrado', 'Cerrado'), ('entrada', 'Entrada'), ('salida', 'Salida'),
      ('ingresos', 'Ingresos'), ('ahorro', 'Ahorro'), ('banco', 'Banco'), ('debe', 'Debe'), ('haber', 'Haber'), ('BOB', 'Bs'), ('USD', 'Dólares'),
      ('ingreso_libre', 'Ingreso libre'), ('ingreso_restringido', 'Ingreso restringido'), ('egreso', 'Egreso'), ('material', 'Material'), ('garantia', 'Garantía'),
      ('aporte_patrimonial', 'Aporte patrimonial'), ('hoja', 'Hoja de ruta'), ('nivelacion', 'Nivelación'), ('frecuencia_semanal', 'Frecuencia semanal'),
      ('frecuencia_volqueta', 'Frecuencia de volquetas'), ('frecuencia_anual', 'Frecuencia anual'), ('frecuencia_camioneta', 'Frecuencia de camionetas')) e (k, n) where e.k = p_valor),
    case when p_valor ~ '^[a-z]+(_[a-z]+)+$' then upper(left(replace(p_valor, '_', ' '), 1)) || substr(replace(p_valor, '_', ' '), 2) else p_valor end)
$function$
;


-- La volqueta: una gestión por recibo, al precio de esa gestión (app.fecha_precio). Mismos roles que las demás frecuencias.
create function public.cobrar_frecuencia_anual(p_clave uuid, p_vehiculo uuid, p_gestion int, p_total_esperado numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('frecuencia_anual', p_clave, p_vehiculo, null, p_gestion, null, p_total_esperado);
end $$;
revoke execute on function public.cobrar_frecuencia_anual(uuid, uuid, int, numeric) from public, anon;
grant execute on function public.cobrar_frecuencia_anual(uuid, uuid, int, numeric) to authenticated;

-- ================================================================ B. Reportes de ingresos: gestión y precio de cada línea cobrada por gestión
drop function app.filas_ingresos(uuid, date, date);
CREATE FUNCTION app.filas_ingresos(p_org uuid, p_desde date, p_hasta date)
 RETURNS TABLE(grupo text, concepto_id uuid, codigo text, nombre text, fecha date, creado timestamp with time zone, recibo text, cliente text, cantidad numeric, bs numeric, usd numeric, anulado boolean, anula text, gestion integer, precio numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  -- Es de deudas por lo que pasó (tiene movimiento; la anulación, el de su original), no por el uso que el concepto tenga hoy.
  select case when exists (select 1 from app.obligacion_movimiento m where m.org_id = o.org_id and m.operacion_id = coalesce(o.revierte_a, o.id)) then 'deudas'
              else case k.naturaleza when 'ingreso_libre' then 'servicios' when 'ingreso_restringido' then 'servicios' when 'cobro_cxc' then 'servicios'
                     when 'material' then 'materiales' else 'otras' end end,
         k.id, k.codigo, k.nombre, o.fecha, o.created_at, app.recibo_texto(o.serie, o.numero), p.nombre,
         l.cantidad * s.signo,
         case when o.moneda = 'BOB' then l.importe * s.signo else 0 end,
         case when o.moneda = 'USD' then l.importe * s.signo else 0 end,
         (a.id is not null and a.fecha <= p_hasta),
         case when r.id is not null then app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) end,
         -- solo las líneas cobradas por gestión (nivelación o pago anual); la anulación toma las de su original
         case when coalesce(l.fecha_precio, ol.fecha_precio) is not null then l.gestion end,
         case when coalesce(l.fecha_precio, ol.fecha_precio) is not null then l.precio end
  from app.operacion o
  join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id and ca.tipo = 'ingresos'
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
  left join app.operacion_linea ol on ol.org_id = o.org_id and ol.operacion_id = o.revierte_a and ol.n = l.n
  left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
  cross join lateral (select case when o.revierte_a is null then 1 else -1 end as signo) s
  where o.org_id = p_org and o.sentido = 'entrada' and o.fecha between p_desde and p_hasta
    and not (r.id is not null and r.fecha >= p_desde);
$function$
;
revoke execute on function app.filas_ingresos(uuid, date, date) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION app.ingresos_json(p_org uuid, p_desde date, p_hasta date, p_detalle boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with f as (select * from app.filas_ingresos(p_org, p_desde, p_hasta)),
  c as (
    select f.grupo, f.codigo, f.nombre,
           coalesce(sum(f.cantidad) filter (where not f.anulado), 0) as cantidad,
           coalesce(sum(f.bs) filter (where not f.anulado), 0) as bs,
           coalesce(sum(f.usd) filter (where not f.anulado), 0) as usd,
           jsonb_agg(jsonb_build_object('fecha', f.fecha, 'recibo', f.recibo, 'cliente', f.cliente, 'cantidad', f.cantidad,
                'bs', f.bs, 'usd', f.usd, 'anulado', f.anulado, 'anula', f.anula, 'gestion', f.gestion, 'precio', f.precio) order by f.fecha, f.creado, f.recibo) filter (where p_detalle) as documentos
    from f group by f.grupo, f.codigo, f.nombre),
  g as (
    select c.grupo, sum(c.cantidad) as cantidad, sum(c.bs) as bs, sum(c.usd) as usd,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre, 'cantidad', c.cantidad, 'bs', c.bs, 'usd', c.usd,
                'documentos', c.documentos)) order by c.codigo) as conceptos
    from c group by c.grupo)
  select jsonb_build_object(
    'desde', p_desde, 'hasta', p_hasta,
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.grupo,
        'nombre', case g.grupo when 'servicios' then 'Servicios' when 'materiales' then 'Materiales' when 'deudas' then 'Cobros de deudas y préstamos' else 'Otras entradas' end,
        'cantidad', g.cantidad, 'bs', g.bs, 'usd', g.usd, 'conceptos', g.conceptos)
        order by case g.grupo when 'servicios' then 1 when 'materiales' then 2 when 'otras' then 3 else 4 end) from g), '[]'::jsonb),
    -- El grupo 'deudas' sale en su renglón y no suma al total de ingresos.
    'total', jsonb_build_object('cantidad', coalesce((select sum(g.cantidad) from g where g.grupo <> 'deudas'), 0),
                                'bs', coalesce((select sum(g.bs) from g where g.grupo <> 'deudas'), 0),
                                'usd', coalesce((select sum(g.usd) from g where g.grupo <> 'deudas'), 0)));
$function$
;


-- ================================================================ C. Ajuste de arqueo: la contadora lo registra y aprueba sola
create or replace function app.puede_autorizar_ajuste() returns boolean
language sql stable security definer set search_path = ''
as $$ select coalesce(app.rol_actual() = any (array['ADM', 'CON']::app.rol[]), false) $$;

-- Ya no hacen falta dos personas.
drop trigger ajuste_hecho_validar on app.arqueo_ajuste_hecho;
drop function app.ajuste_hecho_validar();

-- Un solo paso: registra y aprueba el ajuste de un conteo en la misma transacción. Los preparados antes se aprueban con autorizar_ajuste.
create function public.registrar_ajuste(p_clave text, p_conteo uuid, p_motivo text, p_respaldo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.arqueo_conteo;
  v_pre app.precierre;
  v_j uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if not app.puede_autorizar_ajuste() then
    raise exception 'rol insuficiente' using errcode = '42501';
  end if;
  -- Candados en el orden de siempre (plan y periodo antes que la caja, que preparar_ajuste ya bloquea).
  perform app.bloquear_plan_compartido(v_org);
  select * into v_c from app.arqueo_conteo c where c.org_id = v_org and c.id = p_conteo;
  if found and not exists (select 1 from app.arqueo_ajuste j join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id
                           where j.org_id = v_org and j.clave = p_clave) then
    v_pre := app.precierre_vigente(v_org);
    perform app.exigir_periodo_abierto(v_org, case when v_pre.id is not null and v_c.precierre_id = v_pre.id then v_pre.fecha else app.hoy(v_org) end);
  end if;
  perform public.preparar_ajuste(p_clave, p_conteo, p_motivo, p_respaldo);
  select j.id into v_j from app.arqueo_ajuste j where j.org_id = v_org and j.clave = p_clave;
  return public.autorizar_ajuste(v_j);
end $$;
revoke execute on function public.registrar_ajuste(text, uuid, text, text) from public, anon;
grant execute on function public.registrar_ajuste(text, uuid, text, text) to authenticated;

CREATE OR REPLACE FUNCTION app.operacion_cierre()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_msg text;
begin
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || new.org_id::text, 0));
  -- Deshacer un ajuste vale lo mismo que autorizarlo: si no, quien cuenta lo anula y saca el sobrante sin que quede diferencia.
  if new.revierte_a is not null and not app.puede_autorizar_ajuste()
     and exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = 'arqueo_ajuste') then
    raise exception 'Un ajuste de arqueo solo lo anula Contabilidad o Administración.' using errcode = 'P0001';
  end if;
  if new.origen = 'arqueo_ajuste' then
    -- Solo el ajuste preparado, por el importe de su conteo, que sigue siendo el último de la caja.
    if new.revierte_a is not null or new.caja_destino_id is not null or not exists (
         select 1 from app.arqueo_ajuste a join app.arqueo_conteo c on c.org_id = a.org_id and c.id = a.conteo_id
         where a.org_id = new.org_id and new.idempotency_key = 'ajuste:' || a.id and c.caja_id = new.caja_id
           and new.total = abs(c.diferencia) and new.sentido = case when c.diferencia > 0 then 'entrada' else 'salida' end
           and not exists (select 1 from app.arqueo_ajuste_hecho h where h.org_id = a.org_id and h.ajuste_id = a.id)
           and not exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n)) then
      raise exception 'el ajuste no corresponde a un conteo vigente' using errcode = 'P0001';
    end if;
    -- Lo único que entra durante el precierre (punto 8): el ajuste de un conteo de ESE precierre, con su fecha.
    if exists (select 1 from app.precierre p
               join app.arqueo_conteo c on c.org_id = p.org_id and c.precierre_id = p.id
               join app.arqueo_ajuste a on a.org_id = c.org_id and a.conteo_id = c.id
               where p.org_id = new.org_id and new.idempotency_key = 'ajuste:' || a.id and new.fecha = p.fecha
                 and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)) then
      return new;
    end if;
  elsif new.origen = 'cierre_pase' then
    if new.revierte_a is not null or not exists (
         select 1 from app.precierre_fin f
         join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
         join app.caja k on k.org_id = f.org_id and k.id = new.caja_id
         where f.org_id = new.org_id and f.tipo = 'cierre' and f.txid = pg_current_xact_id() and new.fecha = app.fecha_pase(new.org_id, p.fecha)
           and k.tipo <> 'banco' and k.destino_id = new.caja_destino_id) then
      raise exception 'el pase a banco solo nace del cierre del día' using errcode = 'P0001';
    end if;
  elsif new.serie = 'AJ' and new.revierte_a is null then
    raise exception 'la serie AJ es de los ajustes de arqueo' using errcode = 'P0001';
  end if;
  v_msg := app.rechazo_cierre(new.org_id, new.fecha);
  if v_msg is not null then
    raise exception '%', v_msg using errcode = 'P0001', hint = 'precierre';
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION public.recibos_anulables(p_operacion uuid DEFAULT NULL::uuid, p_grupo uuid DEFAULT NULL::uuid)
 RETURNS TABLE(operacion_id uuid, recibo text, serie text, concepto text, semana integer, gestion integer, total numeric, moneda text, caja text, fecha date, hora text, usuario text, anulado boolean, anulable boolean, motivo_no text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_rechazo text;
  v_grupo uuid := p_grupo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  v_rechazo := app.rechazo_cierre(v_org, v_hoy);
  if (p_operacion is null) = (p_grupo is null) then
    raise exception 'Indica el recibo o el cobro.' using errcode = 'P0001';
  end if;
  if p_operacion is not null then
    select o.grupo_id into v_grupo from app.operacion o where o.org_id = v_org and o.id = p_operacion;
    if not found then
      raise exception 'Recibo no encontrado.' using errcode = 'P0002';
    end if;
  end if;
  if not exists (select 1 from app.operacion o where o.org_id = v_org and o.revierte_a is null
                 and (o.id = p_operacion or (v_grupo is not null and o.grupo_id = v_grupo))) then
    raise exception 'Cobro no encontrado.' using errcode = 'P0002';
  end if;
  return query
  select o.id, app.recibo_texto(o.serie, o.numero), o.serie,
         (select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end
          from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
          where l.org_id = o.org_id and l.operacion_id = o.id)
         || coalesce((select ' · semanas ' || string_agg(g.lista, '; ' order by g.gestion)
                      from (select c.gestion, string_agg(c.semana::text, ', ' order by c.semana) || ' de ' || c.gestion as lista, count(*) as n
                            from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and c.semana is not null group by c.gestion) g
                      having sum(g.n) > 1), ''),
         (select min(l.semana) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         (select min(l.gestion) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         o.total, o.moneda, k.codigo, o.fecha, to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
         (select u.email::text from auth.users u where u.id = o.creado_por),
         x.anulado,
         not x.anulado and not x.sin_asiento and v_rechazo is null and o.fecha <= v_hoy
           and (o.origen is distinct from 'arqueo_ajuste' or app.puede_autorizar_ajuste()),
         case when x.anulado then 'Ya está anulado.'
              when o.origen = 'arqueo_ajuste' and not app.puede_autorizar_ajuste() then 'Es un ajuste de arqueo: solo lo anula Contabilidad o Administración.'
              when v_rechazo is not null then v_rechazo
              when o.fecha > v_hoy then 'Es del ' || to_char(o.fecha, 'DD/MM/YYYY') || ': se puede anular desde ese día.'
              when x.sin_asiento then 'Es de un mes anterior y todavía no tiene asiento: primero hay que contabilizarlo.'
              end
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  join app.org g on g.id = o.org_id
  cross join lateral (select exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado,
                             (date_trunc('month', o.fecha) < date_trunc('month', v_hoy)
                              and not exists (select 1 from app.asiento s where s.org_id = o.org_id and s.operacion_id = o.id)) as sin_asiento) x
  where o.org_id = v_org and o.revierte_a is null and (o.id = p_operacion or (v_grupo is not null and o.grupo_id = v_grupo))
  order by o.serie <> 'HR', o.numero;
end $function$
;


-- ================================================================ D. Feriados: el pase a banco salta al primer día hábil
create table app.feriado (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null default app.org_actual() references app.org(id),
  fecha date not null check (fecha between date '2000-01-01' and date '2200-12-31'),
  nombre text not null check (length(nombre) between 3 and 80 and nombre = btrim(nombre)),
  creado_por uuid default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  unique (org_id, fecha)
);
alter table app.feriado enable row level security;
revoke all on app.feriado from public, anon, authenticated;
grant select on app.feriado to authenticated;
create policy feriado_select on app.feriado for select to authenticated using (org_id = app.org_actual() and app.rol_actual() <> 'SEC');
comment on table app.feriado is 'bitacora:{"modulo":"Gestiones y calendario","nombre":"Feriado","registro":["fecha","nombre"]}';
select app.auditar_tabla('app.feriado');

create view public.v_feriados with (security_invoker = true) as select f.fecha, f.nombre from app.feriado f;
revoke all on public.v_feriados from public, anon, authenticated;
grant select on public.v_feriados to authenticated;

-- El banco atiende de lunes a viernes (SIS-175, contadora, 22-dic): pase_salta_domingo salta sábado y domingo (conserva el nombre) y
-- viene activado.
alter table app.cierre_config alter column pase_salta_domingo set default true;
update app.cierre_config set pase_salta_domingo = true;

-- El primer día después de p_dia que no sea feriado ni, salvo que se desactive, fin de semana. No frena cobrar: solo mueve el pase.
create or replace function app.fecha_pase(p_org uuid, p_dia date) returns date
language sql stable security definer set search_path = ''
as $$
  select p_dia + n from generate_series(1, 60) n
  where not exists (select 1 from app.feriado f where f.org_id = p_org and f.fecha = p_dia + n)
    and not (extract(isodow from p_dia + n) > 5
             and coalesce((select x.pase_salta_domingo from app.cierre_config x where x.org_id = p_org), true))
  order by n limit 1
$$;

-- Última versión de estas tres: 20270106100000_cierre_dia.sql (cierre_configuracion, en 20270108100100_roles.sql).
create or replace function public.guardar_fecha_pase(p_salta_domingo boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_cierre(v_org); -- no cambia la fecha a mitad de un cierre
  insert into app.cierre_config (org_id, pase_salta_domingo) values (v_org, coalesce(p_salta_domingo, true))
  on conflict (org_id) do update set pase_salta_domingo = excluded.pase_salta_domingo;
end $$;

-- Se parcha el texto vigente: la migración de roles le cambió quién puede leerla.
do $$
declare
  v_def text := pg_get_functiondef('public.cierre_configuracion()'::regprocedure);
  v_viejo constant text := 'where x.org_id = v_org), false));';
begin
  if position(v_viejo in v_def) = 0 then
    raise exception 'cierre_configuracion: no está el texto «%»', v_viejo;
  end if;
  execute replace(v_def, v_viejo, 'where x.org_id = v_org), true));');
end $$;

drop function app.cierre_cajas(uuid, date, uuid);
create function app.cierre_cajas(p_org uuid, p_fecha date, p_precierre uuid)
returns table (caja_id uuid, codigo text, nombre text, moneda text, saldo numeric, requerida boolean, conteo_id uuid, contado numeric,
               diferencia numeric, sirve boolean, cerrado boolean, destino_id uuid, destino_codigo text, destino_nombre text, importe numeric, posterior numeric,
               comprometido numeric)
language sql stable security definer set search_path = ''
as $$
  with previo as (
    select max(p.fecha) as fecha from app.precierre p
    join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
    where p.org_id = p_org and p.fecha < p_fecha
  )
  select k.id, k.codigo, k.nombre, k.moneda, s.saldo,
         s.saldo <> 0 or exists (select 1 from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
             where m.org_id = p_org and m.caja_id = k.id and m.fecha <= p_fecha and m.fecha > coalesce(previo.fecha, '-infinity')
               and o.origen is distinct from 'cierre_pase'),
         c.id, c.contado, c.diferencia,
         c.precierre_id is not distinct from p_precierre and c.id is not null and p_precierre is not null,
         a.id is not null,
         b.id, b.codigo, b.nombre,
         -- Lo contado, sin pasar del saldo según libros HASTA D (puntos 17 y 26).
         case when b.id is not null and c.precierre_id = p_precierre and a.id is not null then greatest(least(c.contado, s.saldo) - t.comprometido, 0) else 0 end,
         -- Lo que entró o salió con fecha posterior a D: está en la caja física y no en el saldo de D.
         (select coalesce(sum(m.delta), 0) from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
          left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
          where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha and coalesce(r.origen, o.origen) is distinct from 'cierre_pase'),
         t.comprometido
  from app.caja k
  cross join previo
  cross join lateral (select coalesce(sum(m.delta), 0) as saldo from app.caja_movimiento m
                      where m.org_id = p_org and m.caja_id = k.id and m.fecha <= p_fecha) s
  -- Pases de cierres anteriores con fecha posterior a D: ese dinero sigue en la caja y en su saldo, pero ya no se vuelve a pasar.
  cross join lateral (select greatest(-coalesce(sum(m.delta), 0), 0) as comprometido from app.caja_movimiento m
                      join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
                      left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
                      where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha and coalesce(r.origen, o.origen) = 'cierre_pase') t
  left join lateral (select x.* from app.arqueo_conteo x where x.org_id = p_org and x.caja_id = k.id order by x.n desc limit 1) c on true
  left join app.arqueo a on a.org_id = p_org and a.conteo_id = c.id
  left join app.caja b on b.org_id = p_org and b.id = k.destino_id
  where k.org_id = p_org and k.tipo <> 'banco'
$$;
revoke execute on function app.cierre_cajas(uuid, date, uuid) from public, anon, authenticated;

create or replace function app.fechas_precierre(p_org uuid) returns date[]
language sql stable security definer set search_path = ''
as $$
  with x as (
    select app.hoy(p_org) as hoy,
      (select max(o.fecha) from app.operacion o where o.org_id = p_org and o.origen is distinct from 'cierre_pase') as ultima,
      (select b.fecha from app.barrera_cierre(p_org) b) as cerrada
  )
  select coalesce(array_agg(f order by f desc), '{}') from x,
    lateral (select x.hoy as f union select x.ultima where x.ultima < x.hoy) d
  -- Un pase ya fechado para después (el lunes, por un cierre de viernes) no impide cerrar el sábado: cierre_cajas lo descuenta.
  where (x.cerrada is null or f > x.cerrada)
$$;

-- p_feriados: [{fecha, nombre}]. Si la fecha ya está, cambia el nombre.
-- Un pase ya hecho no se recalcula solo: si el calendario nuevo le daría otra fecha, se avisa.
create function app.aviso_pase(p_org uuid, p_fechas date[]) returns text
language sql stable set search_path = ''
as $$
  select 'Ojo: ' || string_agg(t.linea, '; ') || '. Ese pase no se cambia solo: avisa a Contabilidad.'
  from (select distinct p.fecha, format('el cierre del %s pasó el dinero a banco con fecha %s y con este cambio le tocaría el %s',
          to_char(p.fecha, 'DD/MM/YYYY'), to_char(o.fecha, 'DD/MM/YYYY'), to_char(n.dia, 'DD/MM/YYYY')) as linea
        from app.precierre p
        join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
        join app.cierre_caja cc on cc.org_id = f.org_id and cc.fin_id = f.id
        join app.operacion o on o.org_id = cc.org_id and o.id = cc.operacion_id
        cross join lateral (select app.fecha_pase(p_org, p.fecha) as dia) n
        where p.org_id = p_org and o.fecha <> n.dia
          and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)
          and exists (select 1 from unnest(p_fechas) d where d > p.fecha and d <= greatest(o.fecha, n.dia))
        order by p.fecha) t
$$;
revoke execute on function app.aviso_pase(uuid, date[]) from public, anon, authenticated;

create function public.guardar_feriados(p_feriados jsonb) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_x jsonb;
  v_nombre text;
  v_mal constant text := '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_feriados is null or jsonb_typeof(p_feriados) <> 'array' or jsonb_array_length(p_feriados) not between 1 and 60 then
    raise exception 'Indica de 1 a 60 feriados.' using errcode = 'P0001';
  end if;
  perform app.bloquear_cierre(v_org); -- la fecha del pase no cambia a mitad de un cierre
  for v_x in select value from jsonb_array_elements(p_feriados) loop
    v_nombre := btrim(v_x ->> 'nombre');
    if jsonb_typeof(v_x) <> 'object' or not coalesce(pg_input_is_valid(v_x ->> 'fecha', 'date'), false)
       or v_x ->> 'fecha' !~ '^\d{4}-\d{2}-\d{2}$' then
      raise exception 'Cada feriado lleva una fecha válida.' using errcode = 'P0001';
    end if;
    if v_nombre is null or length(v_nombre) not between 3 and 80 or v_nombre ~ v_mal then
      raise exception 'Escribe el nombre del feriado (de 3 a 80 letras).' using errcode = 'P0001';
    end if;
    insert into app.feriado (org_id, fecha, nombre) values (v_org, (v_x ->> 'fecha')::date, v_nombre)
    on conflict (org_id, fecha) do update set nombre = excluded.nombre where app.feriado.nombre <> excluded.nombre;
  end loop;
  return app.aviso_pase(v_org, array(select (x ->> 'fecha')::date from jsonb_array_elements(p_feriados) x));
end $$;

create function public.borrar_feriado(p_fecha date) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_fecha is null or p_fecha <= app.hoy(v_org) then
    raise exception 'Solo se borran los feriados que todavía no llegaron.' using errcode = 'P0001';
  end if;
  perform app.bloquear_cierre(v_org);
  delete from app.feriado where org_id = v_org and fecha = p_fecha;
  if not found then
    raise exception 'Ese feriado no está cargado.' using errcode = 'P0002';
  end if;
  return app.aviso_pase(v_org, array[p_fecha]);
end $$;
revoke execute on function public.guardar_feriados(jsonb), public.borrar_feriado(date) from public, anon;
grant execute on function public.guardar_feriados(jsonb), public.borrar_feriado(date) to authenticated;
