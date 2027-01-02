-- «Falta pagar» pasaba de 7 s con los vehículos reales y se cortaba a los 8 s (5 fallos el 30-dic). Estas funciones, en lenguaje sql, se planificaban de nuevo
-- en cada llamada, una o varias por vehículo; en plpgsql guardan su plan (como en 20270210800000). El cuerpo es el mismo, salvo que el inicio de la
-- gestión se pide una vez y no por cada semana. Con 962 vehículos en local: hojas 0,89 a 0,49 s, frecuencias 1,93 a 0,64 s, semanas 2,08 a 0,73 s, y el mismo resultado.

CREATE OR REPLACE FUNCTION app.bloqueos_de(p_org uuid, p_vehiculo uuid)
 RETURNS SETOF app.bloqueo
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
begin
  return query
  select b.* from app.bloqueo b
  where b.org_id = p_org and b.anulado_at is null and (
    b.vehiculo_id = p_vehiculo
    or exists (select 1 from app.vehiculo_placa a
               join app.vehiculo bv on bv.org_id = a.org_id and bv.id = a.vehiculo_id
               join app.vehiculo_placa n on n.org_id = a.org_id and n.placa = a.placa
               where a.org_id = p_org and a.vehiculo_id = b.vehiculo_id and (a.vigente_hasta is null or a.vigente_hasta = bv.baja_fecha)
                 and n.vehiculo_id = p_vehiculo and n.vigente_hasta is null)
    -- el que ya se le copió a este al registrarlo no cuenta dos veces, y levantado aquí no vuelve por la placa
      and not exists (select 1 from app.bloqueo c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.origen = coalesce(b.origen, b.id))
    or (b.vehiculo_id is null
        and exists (select 1 from app.titularidad t where t.org_id = p_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null and t.persona_id = b.persona_id)
        and not exists (select 1 from app.titularidad t0 where t0.org_id = p_org and t0.persona_id = b.persona_id and t0.vehiculo_id = p_vehiculo
                        and t0.created_at <= b.created_at and (t0.vigente_hasta is null or t0.vigente_hasta >= b.desde))));
end $function$;

CREATE OR REPLACE FUNCTION app.semanas_retorno(p_org uuid, p_vehiculo uuid, p_gestion integer, p_hoy date)
 RETURNS TABLE(semana integer)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  return query
  with ventas as (
    select o.fecha, o.seq, m.anulada_por
    from (select h.operacion_id, h.semana, h.anulada_por from app.kardex_hoja h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion
          union all
          select c.operacion_id, c.semana, c.anulada_por from app.kardex_cobro c
          where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana is not null) m
    join app.operacion o on o.org_id = p_org and o.id = m.operacion_id
    where app.lunes_de(p_org, p_gestion, m.semana) >= o.fecha - (extract(isodow from o.fecha)::int - 1))
  select s.n
  from (select coalesce((select min(v.fecha) from ventas v left join app.operacion a on a.org_id = p_org and a.id = v.anulada_por
                         where v.anulada_por is null or a.seq > (select min(l.seq) from ventas l where l.anulada_por is null)), p_hoy) as d) f
  cross join generate_series(1, 52) s(n)
  where app.lunes_de(p_org, p_gestion, s.n) < f.d - (extract(isodow from f.d)::int - 1)
    and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = s.n)
    and not exists (select 1 from app.semana_condonada cd where cd.org_id = p_org and cd.vehiculo_id = p_vehiculo and cd.gestion = p_gestion and cd.semana = s.n)
    and not app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, p_gestion, s.n))
    and app.semanas_derecho(p_org, p_vehiculo, p_gestion - 1) = 0
    -- exento (también el incorporado después) y sin datos no entran
    and exists (select 1 from app.faltante_hojas_a(p_org, p_vehiculo, p_gestion - 1) g where not g.exento and g.estado <> 'sin_datos' and g.base = (select count(*) from app.semana_pagada h
                 join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
               where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion - 1 and o.fecha >= app.inicio_gestion(p_org, p_gestion)))
    -- Con semanas de p_gestion del sistema anterior, niveladas o pagadas por año no se sabe cuáles son: no se exige ninguna.
    and not exists (select 1 from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion and (hp.exento or hp.hojas > 0))
    and not exists (select 1 from app.kardex_cobro c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.anulada_por is null and c.semana is null
                    and (c.gestion = p_gestion or (c.gestion = p_gestion - 1 and c.tipo = 'frecuencia_anual')))
    and not exists (select 1 from app.placa_anterior(p_org, p_vehiculo, p_gestion - 1) x(id)
                    join app.semana_pagada h on h.org_id = p_org and h.vehiculo_id = x.id and h.gestion = p_gestion - 1)
  order by s.n;
end $function$;

CREATE OR REPLACE FUNCTION app.semanas_en_servicio(p_org uuid, p_gestion integer, p_vehiculo uuid DEFAULT NULL::uuid)
 RETURNS TABLE(vehiculo_id uuid, semana integer, lunes date)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  return query
  with s as materialized (select n, (select app.inicio_gestion(p_org, p_gestion)) + 7 * (n - 1) as lunes from generate_series(1, 52) n),
  t as (select x.vehiculo_id, x.vigente_desde, x.vigente_hasta from app.titularidad x where x.org_id = p_org and (p_vehiculo is null or x.vehiculo_id = p_vehiculo)
        union all
        select x.vehiculo_id, x.vigente_desde, x.vigente_hasta from app.vehiculo_placa x where x.org_id = p_org and (p_vehiculo is null or x.vehiculo_id = p_vehiculo))
  select distinct t.vehiculo_id, s.n, s.lunes
  from s join t on t.vigente_desde <= s.lunes + 6 and (t.vigente_hasta is null or t.vigente_hasta >= s.lunes)
  join app.vehiculo v on v.org_id = p_org and v.id = t.vehiculo_id and (v.baja_fecha is null or s.lunes <= v.baja_fecha);
end $function$;

CREATE OR REPLACE FUNCTION app.frecuencia_semanas(p_org uuid, p_vehiculo uuid, p_gestion integer, p_corte date)
 RETURNS TABLE(semana integer)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  return query
  select n from generate_series(1, 52) n
  where exists (select 1 from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion)
    and (select app.inicio_gestion(p_org, p_gestion)) + 7 * (n - 1) < (select coalesce(app.vehiculo_alta(p_org, p_vehiculo), date '9999-12-31'))
  union
  select e.semana from app.semanas_en_servicio(p_org, p_gestion, p_vehiculo) e
  union
  select r.semana from app.semanas_retorno(p_org, p_vehiculo, p_gestion, p_corte) r
  where not exists (select 1 from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo and v.baja_fecha < app.lunes_de(p_org, p_gestion, r.semana));
end $function$;

CREATE OR REPLACE FUNCTION app.primera_gestion(p_org uuid, p_vehiculo uuid)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
begin
  return (
  select min(x.g)
  from (select hp.gestion as g from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo
        union all
        select h.gestion from app.kardex_hoja h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.anulada_por is null
        union all
        select c.gestion from app.kardex_cobro c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.anulada_por is null) x);
end $function$;

CREATE OR REPLACE FUNCTION app.placa_anterior(p_org uuid, p_vehiculo uuid, p_gestion integer)
 RETURNS SETOF uuid
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
begin
  return query
  select distinct a.vehiculo_id from app.vehiculo_placa mp
  join app.vehiculo_placa a on a.org_id = mp.org_id and a.placa = mp.placa and a.vehiculo_id <> mp.vehiculo_id
  join app.vehiculo anterior on anterior.org_id = a.org_id and anterior.id = a.vehiculo_id and anterior.baja_fecha is not null
  join app.vehiculo este on este.org_id = mp.org_id and este.id = mp.vehiculo_id and anterior.created_at < este.created_at
  where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo
    and a.vigente_hasta = anterior.baja_fecha and mp.vigente_desde > anterior.baja_fecha -- la base no deja una placa en dos el mismo día
    and not exists (select 1 from app.vehiculo_placa p0 where p0.org_id = mp.org_id and p0.vehiculo_id = mp.vehiculo_id and p0.vigente_desde < mp.vigente_desde)
    and a.vigente_desde <= app.inicio_gestion(p_org, p_gestion) + 363
    and a.vigente_hasta >= app.inicio_gestion(p_org, p_gestion);
end $function$;

CREATE OR REPLACE FUNCTION app.hojas_debidas(p_org uuid, p_vehiculo uuid, p_antes integer, p_extra integer DEFAULT 0)
 RETURNS TABLE(gestion integer, estado text, faltante integer)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  return query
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
  order by g.g;
end $function$;

CREATE OR REPLACE FUNCTION app.frecuencias_atrasadas(p_org uuid, p_vehiculo uuid, p_hoy date, p_corte date DEFAULT NULL::date)
 RETURNS TABLE(gestion integer, semana integer, lunes date)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  return query
  with c as (select app.gestion_en_curso(p_org, p_hoy) as g, x.corte, x.corte - (extract(isodow from x.corte)::int - 1) as lunes
             from (select coalesce(p_corte, p_hoy) as corte) x),
  d as materialized (
    select x.g, x.faltante, f.previas + f.nivelado as cubiertas, app.inicio_gestion(p_org, x.g) as ini
    from (select h.gestion as g, h.faltante from c cross join lateral app.hojas_debidas(p_org, p_vehiculo, c.g) h where h.estado = 'falta'
          union all
          select n.g, null from c cross join lateral generate_series(c.g, greatest(c.g, app.gestion_en_curso(p_org, c.lunes - 7))) n (g)) x
    cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, x.g) f
    where not f.exento),
  -- una vez por gestión: preguntarlo por cada semana tardaba 18 s con 105 radiomóviles
  sv as materialized (select d.g, s.semana as n from d cross join c cross join lateral app.frecuencia_semanas(p_org, p_vehiculo, d.g, c.corte) s),
  libres as (
    select d.g, d.ini + 7 * (sv.n - 1) as lunes, sv.n, d.faltante, d.cubiertas, row_number() over (partition by d.g order by sv.n) as i
    from d join sv on sv.g = d.g cross join c
    where not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = d.g and h.semana = sv.n)
      and d.ini + 7 * (sv.n - 1) < c.lunes)
  select l.g, l.n, l.lunes from libres l
  where l.i > l.cubiertas and (l.faltante is null or l.i <= l.cubiertas + l.faltante)
  order by 1, 2;
end $function$;
