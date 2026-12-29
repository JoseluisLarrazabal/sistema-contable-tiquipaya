-- «Falta pagar» (CEO y contadora, 28-dic): las hojas de ruta pendientes junto a las frecuencias, y en ventanilla cuántas semanas debe y
-- cuántas le faltan para el mínimo de nivelación. Solo lee: no cambia cobros ni asientos.

-- Las semanas de la gestión en curso que un vehículo de hoja de ruta debe hoy: ya empezadas, en servicio, sin hoja, sin nivelar, sin
-- derecho al trabajo ni condonación (lo mismo que el kardex llama «sin comprar»). Al bloqueado no se le venden de la semana actual en
-- adelante, así que esa no se le cuenta. Las del sistema anterior y las niveladas sin número cubren las primeras, como en frecuencias.
-- Por conjuntos: la usan la lista entera y la ventanilla (con p_vehiculo).
create function app.hojas_semanas_debidas(p_org uuid, p_hoy date, p_vehiculo uuid default null)
returns table (vehiculo_id uuid, gestion integer, semana integer, lunes date)
language sql stable set search_path = '' as $$
  with g as materialized (select app.gestion_en_curso(p_org, p_hoy) as g, p_hoy - (extract(isodow from p_hoy)::int - 1) as lunes),
  veh as materialized (
    select v.id from app.vehiculo v, g
    where v.org_id = p_org and (p_vehiculo is null or v.id = p_vehiculo) and v.modalidad = 'hoja_ruta' and v.baja_fecha is null
      and not exists (select 1 from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = v.id and hp.gestion = g.g and hp.exento)),
  cubiertas as (
    select x.vehiculo_id, sum(x.n) as n from (
      select hp.vehiculo_id, hp.hojas as n from app.hoja_previa hp, g where hp.org_id = p_org and hp.gestion = g.g
      union all
      select c.vehiculo_id, c.cantidad from app.kardex_cobro c, g
      where c.org_id = p_org and c.gestion = g.g and c.semana is null and c.anulada_por is null and c.tipo <> 'frecuencia_anual') x
    group by x.vehiculo_id),
  libres as (
    select e.vehiculo_id, g.g, e.semana, e.lunes, row_number() over (partition by e.vehiculo_id order by e.semana) as i
    from g cross join lateral app.semanas_en_servicio(p_org, g.g, p_vehiculo) e
    join veh on veh.id = e.vehiculo_id
    where e.lunes <= p_hoy
      and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = e.vehiculo_id and h.gestion = g.g and h.semana = e.semana)
      and not exists (select 1 from app.semana_condonada c where c.org_id = p_org and c.vehiculo_id = e.vehiculo_id and c.gestion = g.g and c.semana = e.semana)
      and not exists (select 1 from app.derecho_trabajo d where d.org_id = p_org and d.vehiculo_id = e.vehiculo_id and e.lunes >= d.desde and (d.hasta is null or e.lunes < d.hasta)))
  select l.vehiculo_id, l.g, l.semana, l.lunes
  from libres l cross join g
  left join cubiertas c on c.vehiculo_id = l.vehiculo_id
  where l.i > coalesce(c.n, 0) and (l.lunes < g.lunes or app.bloqueo_de(p_org, l.vehiculo_id) is null)
$$;
revoke all on function app.hojas_semanas_debidas(uuid, date, uuid) from public, anon, authenticated;

-- Mismo formato que public.frecuencias_reporte. Además, en «debe» la semana de derecho al trabajo va marcada, y «nivelar» dice cuántas
-- hojas le faltan de cada gestión pasada (sin número de semana: las que pide la ventanilla para nivelar).
create function public.hojas_reporte(p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_hasta date;
  v_gc int;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  v_hasta := coalesce(p_hasta, v_hoy);
  if p_desde > v_hasta then
    raise exception 'la fecha inicial es posterior a la final' using errcode = 'P0001';
  end if;
  v_gc := app.gestion_en_curso(v_org, v_hoy);
  with veh as materialized (
    select ve.id, ve.codigo, ve.modalidad, ve.nro_movil, ve.baja_fecha is null and ve.modalidad = 'hoja_ruta' as activo
    from app.vehiculo ve where ve.org_id = v_org),
  debe as (
    select s.vehiculo_id, s.gestion, s.semana, s.lunes, false as derecho from app.hojas_semanas_debidas(v_org, v_hoy) s
    union all
    select v.id, a.gestion, a.semana, a.lunes, true
    from veh v cross join lateral app.derecho_atrasadas(v_org, v.id, v_hoy + 7) a
    where v.activo and a.lunes <= v_hoy and (a.lunes < date_trunc('week', v_hoy)::date or app.bloqueo_de(v_org, v.id) is null)
      and exists (select 1 from app.derecho_trabajo d where d.org_id = v_org and d.vehiculo_id = v.id)),
  antes as materialized (
    select v.id as vehiculo_id, h.gestion, h.estado, h.faltante, app.inicio_gestion(v_org, h.gestion) as desde
    from veh v cross join lateral app.hojas_debidas(v_org, v.id, v_gc) h
    where v.activo),
  antes_en as (select * from antes a where a.desde <= v_hasta and (p_desde is null or a.desde + 363 >= p_desde)),
  pasadas as (
    select a.vehiculo_id,
           coalesce(jsonb_agg(jsonb_build_object('gestion', a.gestion, 'hojas', a.faltante) order by a.gestion) filter (where a.estado = 'falta'), '[]'::jsonb) as nivelar,
           coalesce(jsonb_agg(jsonb_build_object('gestion', a.gestion, 'estado', a.estado) order by a.gestion) filter (where a.estado <> 'falta'), '[]'::jsonb) as revisar
    from antes_en a group by a.vehiculo_id),
  pago as (
    select c.vehiculo_id, c.operacion_id, c.gestion, c.semana, c.cantidad,
           coalesce(app.lunes_de(v_org, c.gestion, c.semana), app.inicio_gestion(v_org, c.gestion)) as desde,
           coalesce(app.lunes_de(v_org, c.gestion, c.semana), app.inicio_gestion(v_org, c.gestion) + 363) as hasta
    from (select h.vehiculo_id, h.operacion_id, h.gestion, h.semana, 1 as cantidad from app.kardex_hoja h where h.org_id = v_org and h.anulada_por is null
          union all
          select k.vehiculo_id, k.operacion_id, k.gestion, k.semana, k.cantidad from app.kardex_cobro k
          where k.org_id = v_org and k.anulada_por is null and k.tipo in ('nivelacion', 'derecho_trabajo')) c),
  debe_en as (select * from debe d where d.lunes <= v_hasta and (p_desde is null or d.lunes >= p_desde)),
  pago_en as (select * from pago p where p.desde <= v_hasta and (p_desde is null or p.hasta >= p_desde)),
  recibos as (
    select p.vehiculo_id, jsonb_agg(jsonb_build_object('gestion', p.gestion, 'semanas', p.semanas, 'cantidad', p.cantidad, 'anual', false,
             'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), 'fecha', o.fecha) order by p.gestion, p.primera, o.fecha, o.numero) as pagadas
    from (select x.vehiculo_id, x.operacion_id, x.gestion, array_agg(x.semana order by x.semana) filter (where x.semana is not null) as semanas,
                 sum(x.cantidad)::int as cantidad, min(x.desde) as primera
          from pago_en x group by x.vehiculo_id, x.operacion_id, x.gestion) p
    join app.operacion o on o.org_id = v_org and o.id = p.operacion_id
    group by p.vehiculo_id),
  deudas as (
    select d.vehiculo_id, jsonb_agg(jsonb_build_object('gestion', d.gestion, 'semana', d.semana)
             || case when d.derecho then '{"derecho": true}'::jsonb else '{}'::jsonb end order by d.gestion, d.semana) as debe
    from debe_en d group by d.vehiculo_id)
  select jsonb_build_object(
           'hoy', v_hoy, 'gestion', v_gc, 'hasta', v_hasta,
           'desde', coalesce(p_desde, least((select min(lunes) from debe_en), (select min(desde) from pago_en),
                                            (select min(desde) from antes_en), app.inicio_gestion(v_org, v_gc), v_hasta)),
           'vehiculos', coalesce((select jsonb_agg(jsonb_build_object('vehiculo_id', v.id, 'codigo', v.codigo, 'modalidad', v.modalidad, 'movil', v.nro_movil,
                                    'placa', d.placa, 'titular', d.titular, 'linea', d.linea, 'debe', coalesce(a.debe, '[]'::jsonb),
                                    'nivelar', coalesce(x.nivelar, '[]'::jsonb), 'revisar', coalesce(x.revisar, '[]'::jsonb), 'pagadas', coalesce(r.pagadas, '[]'::jsonb))
                                    order by d.placa, v.codigo)
                                  from veh v
                                  cross join lateral app.vehiculo_datos(v_org, v.id) d
                                  left join deudas a on a.vehiculo_id = v.id
                                  left join recibos r on r.vehiculo_id = v.id
                                  left join pasadas x on x.vehiculo_id = v.id
                                  where v.activo or r.vehiculo_id is not null), '[]'::jsonb))
    into v_res;
  return v_res;
end $$;
revoke all on function public.hojas_reporte(date, date) from public, anon;
grant execute on function public.hojas_reporte(date, date) to authenticated;

-- Ventanilla (todo vehículo de hoja de ruta, pague hoja o derecho): lo que debe y lo que le falta para el mínimo, como en la lista. Mientras la base pide el total porque todavía no
-- compró, el mínimo que se muestra sale de lo que debe HOY (hasta el margen, el reducido; la contadora espera verlo así). Es solo lo que
-- se muestra: lo que se cobra lo sigue diciendo faltante_hojas_a. «reducido»: cuántas tiene que pagar para que le baje.
create function app.cobro_hoja_cuenta(p_org uuid, p_vehiculo uuid, p_hoy date) returns jsonb
language sql stable set search_path = '' as $$
  with g as (select app.gestion_en_curso(p_org, p_hoy) as g),
  p as (select coalesce(max(pg.minimo_hojas), 48) as minimo, coalesce(max(pg.minimo_hojas_cero), 52) as total, coalesce(max(pg.margen_hojas), 12) as margen
        from g join app.gestion x on x.org_id = p_org and x.anio = g.g join app.parametro_gestion pg on pg.org_id = x.org_id and pg.gestion_id = x.id),
  s as (select min(e.semana) as semana from g cross join lateral app.semanas_en_servicio(p_org, g.g, p_vehiculo) e),
  d as (select count(*)::int as debe from app.hojas_semanas_debidas(p_org, p_hoy, p_vehiculo)),
  -- las semanas de derecho al trabajo sin pagar, con la misma regla que la lista
  t as (select count(*) filter (where a.gestion = g.g) as ahora, count(*) filter (where a.gestion < g.g) as antes
        from g cross join app.derecho_atrasadas(p_org, p_vehiculo, p_hoy + 7) a
        where a.lunes <= p_hoy and (a.lunes < date_trunc('week', p_hoy)::date or app.bloqueo_de(p_org, p_vehiculo) is null))
  select jsonb_build_object('gestion', g.g, 'debe', d.debe, 'derecho', t.ahora,
      'anteriores', t.antes + (select coalesce(sum(h.faltante), 0) from app.hojas_debidas(p_org, p_vehiculo, g.g) h where h.estado = 'falta'))
    || case when f.estado <> 'sin_datos' and not f.exento then jsonb_build_object('pagadas', f.base + f.nivelado) else '{}'::jsonb end
    || case when s.semana > 1 then jsonb_build_object('desde_semana', s.semana) else '{}'::jsonb end
    || case when f.estado in ('falta', 'al_dia') and not f.exento
            then jsonb_build_object('minimo', m.minimo, 'faltan', greatest(0, f.faltante - (f.minimo - m.minimo)))
              || case when m.minimo = p.total and p.minimo < p.total
                      then jsonb_build_object('reducido', jsonb_build_object('minimo', p.minimo, 'margen', p.margen, 'paga', d.debe - p.margen)) else '{}'::jsonb end
            else '{}'::jsonb end
  from g cross join p cross join s cross join d cross join t cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, g.g) f
  cross join lateral (select case when f.minimo = p.total and d.debe <= p.margen then p.minimo else f.minimo end as minimo) m
$$;
revoke all on function app.cobro_hoja_cuenta(uuid, uuid, date) from public, anon, authenticated;

-- Parche por texto sobre la definición vigente de cobro_vehiculo: exactamente una coincidencia.
do $$
declare
  v_def text := pg_get_functiondef('public.cobro_vehiculo(uuid)'::regprocedure);
  v_viejo constant text := 'return app.cobro_vehiculo_bloqueo(';
  v_n int := (length(v_def) - length(replace(v_def, v_viejo, ''))) / length(v_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche de cobro_vehiculo esperaba 1 coincidencia y halló %', v_n;
  end if;
  execute replace(v_def, v_viejo, 'if v_veh.modalidad = ''hoja_ruta'' then
    v_res := v_res || jsonb_build_object(''cuenta'', app.cobro_hoja_cuenta(v_org, v_veh.id, v_hoy));
  end if;
  ' || v_viejo);
end $$;
