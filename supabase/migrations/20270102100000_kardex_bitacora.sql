-- Consultas (solo lectura): kardex por vehículo (KAR-01), elegibilidad del Canastón (KAR-02) y consulta de la bitácora (AUD-01).
-- Sin tablas nuevas y sin escribir nada: ejecutar dos veces no puede duplicar ni cambiar datos. Las cifras vienen hechas de la base (una sola respuesta jsonb:
-- PostgREST corta en 1000 filas sin avisar); pantalla, impresión y Excel solo las muestran. Roles: ADM y CON.
-- Hojas y nivelación tienen UNA regla (app.faltante_hojas, la de la ventanilla); aquí solo se le agrega la mirada «a una fecha de corte», sin tocar su resultado de siempre.

-- ================================================================ la regla del faltante, con corte
-- La regla de app.faltante_hojas (20261224) con dos parámetros más, que solo usa el Canastón:
--   p_corte:  solo cuentan las hojas y las nivelaciones registradas hasta esa fecha contable.
--   p_limite: la nivelación hecha después de esa fecha no cuenta (la ventanilla no usa límite: ahí lo nivelado libera la venta sea cuando sea).
-- previas y tarde son datos de más para mostrar; tarde = nivelado que no cuenta por llegar después del límite (y hasta el corte).
create function app.faltante_hojas_a(p_org uuid, p_vehiculo uuid, p_gestion int, p_extra int default 0, p_corte date default null, p_limite date default null)
returns table (estado text, base int, nivelado int, minimo int, faltante int, exento boolean, previas int, tarde int, motivo text)
language plpgsql stable set search_path = ''
as $$
declare
  v_prev app.hoja_previa;
  v_ini date := app.inicio_gestion(p_org, p_gestion);
  v_min int;
  v_cero int;
begin
  select * into v_prev from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion;
  select coalesce(max(pg.minimo_hojas), 48), coalesce(max(pg.minimo_hojas_cero), 52) into v_min, v_cero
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
  return query
  select case when x.faltante > 0 then 'falta' else 'al_dia' end, x.base, x.nivelado, x.minimo, x.faltante, false, coalesce(v_prev.hojas, 0), x.tarde, null::text
  from (select b.base, n.nivelado, n.tarde, m.minimo, greatest(0, m.minimo - b.base - n.nivelado) as faltante
        from (select coalesce(v_prev.hojas, 0) + p_extra
                     + (select count(*)::int from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
                        where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulada_por is null
                          and (p_corte is null or o.fecha <= p_corte)) as base) b
        cross join (select coalesce(sum(c.cantidad) filter (where p_limite is null or o.fecha <= p_limite), 0)::int as nivelado,
                           coalesce(sum(c.cantidad) filter (where p_limite is not null and o.fecha > p_limite), 0)::int as tarde
                    from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
                    where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.tipo = 'nivelacion' and c.anulada_por is null
                      and (p_corte is null or o.fecha <= p_corte)) n
        cross join lateral (select case when b.base = 0 then v_cero else v_min end as minimo) m) x;
end $$;
revoke execute on function app.faltante_hojas_a(uuid, uuid, int, int, date, date) from public, anon, authenticated;

-- La de siempre (misma firma y mismas columnas que antes): ahora es la regla de arriba sin corte ni límite.
create or replace function app.faltante_hojas(p_org uuid, p_vehiculo uuid, p_gestion int, p_extra int default 0)
returns table (estado text, base int, nivelado int, minimo int, faltante int, exento boolean)
language sql set search_path = ''
as $$
  select f.estado, f.base, f.nivelado, f.minimo, f.faltante, f.exento from app.faltante_hojas_a(p_org, p_vehiculo, p_gestion, p_extra) f
$$;

-- ================================================================ ayudas internas
-- Gestión en la que estamos: la última cuyo lunes de inicio ya pasó (entre dos gestiones, la que acaba de terminar, igual que semanas_cobrables).
create function app.gestion_en_curso(p_org uuid, p_hoy date) returns int
language sql stable set search_path = ''
as $$
  select g from generate_series(extract(year from p_hoy + 6)::int - 1, extract(year from p_hoy + 6)::int + 1) g
  where app.inicio_gestion(p_org, g) <= p_hoy - (extract(isodow from p_hoy)::int - 1) order by g desc limit 1
$$;
revoke execute on function app.gestion_en_curso(uuid, date) from public, anon, authenticated;

-- Fecha de alta de un vehículo: la primera fecha desde la que tuvo placa o titular (fecha del hecho, no de la carga en el sistema).
create function app.vehiculo_alta(p_org uuid, p_vehiculo uuid) returns date
language sql stable set search_path = ''
as $$
  select least((select min(x.vigente_desde) from app.vehiculo_placa x where x.org_id = p_org and x.vehiculo_id = p_vehiculo),
               (select min(x.vigente_desde) from app.titularidad x where x.org_id = p_org and x.vehiculo_id = p_vehiculo))
$$;
revoke execute on function app.vehiculo_alta(uuid, uuid) from public, anon, authenticated;

-- Semanas de la gestión en las que el vehículo estaba en servicio: las que cruza alguna titularidad o placa, y no posteriores a la baja vigente.
-- La baja cierra ambas y la reactivación abre otras, así que el tiempo fuera queda sin ninguna. Se miran las dos porque corregir el «desde» de una puede dejar un hueco.
-- «materialized»: sin él, app.lunes_de se evalúa por cada par vigencia × semana.
create function app.semanas_en_servicio(p_org uuid, p_gestion int, p_vehiculo uuid default null) returns table (vehiculo_id uuid, semana int, lunes date)
language sql stable set search_path = ''
as $$
  with s as materialized (select n, app.lunes_de(p_org, p_gestion, n) as lunes from generate_series(1, 52) n),
  t as (select x.vehiculo_id, x.vigente_desde, x.vigente_hasta from app.titularidad x where x.org_id = p_org and (p_vehiculo is null or x.vehiculo_id = p_vehiculo)
        union all
        select x.vehiculo_id, x.vigente_desde, x.vigente_hasta from app.vehiculo_placa x where x.org_id = p_org and (p_vehiculo is null or x.vehiculo_id = p_vehiculo))
  select distinct t.vehiculo_id, s.n, s.lunes
  from s join t on t.vigente_desde <= s.lunes + 6 and (t.vigente_hasta is null or t.vigente_hasta >= s.lunes)
  join app.vehiculo v on v.org_id = p_org and v.id = t.vehiculo_id and (v.baja_fecha is null or s.lunes <= v.baja_fecha)
$$;
revoke execute on function app.semanas_en_servicio(uuid, int, uuid) from public, anon, authenticated;

-- Gestiones del selector: las abiertas y la que se está mirando.
create function app.gestiones_para_elegir(p_org uuid, p_gestion int) returns jsonb
language sql stable set search_path = ''
as $$
  select coalesce(jsonb_agg(x.anio order by x.anio desc), '[]'::jsonb) from (select g.anio from app.gestion g where g.org_id = p_org union select p_gestion) x
$$;
revoke execute on function app.gestiones_para_elegir(uuid, int) from public, anon, authenticated;

-- Placa, titular y línea de un vehículo para mostrar: los vigentes o, si está de baja, los últimos.
create function app.vehiculo_datos(p_org uuid, p_vehiculo uuid) returns table (placa text, titular text, linea text)
language sql stable set search_path = ''
as $$
  select (select vp.placa from app.vehiculo_placa vp where vp.org_id = p_org and vp.vehiculo_id = p_vehiculo order by vp.vigente_desde desc limit 1),
         (select pe.nombre from app.titularidad ti join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
          where ti.org_id = p_org and ti.vehiculo_id = p_vehiculo order by ti.vigente_desde desc limit 1),
         (select li.nombre from app.vehiculo ve join app.linea li on li.org_id = ve.org_id and li.id = ve.linea_id where ve.org_id = p_org and ve.id = p_vehiculo)
$$;
revoke execute on function app.vehiculo_datos(uuid, uuid) from public, anon, authenticated;

-- Tarifa vigente hoy del concepto que tiene ese uso (null si falta el concepto o la tarifa).
create function app.precio_uso(p_org uuid, p_uso text, p_hoy date) returns numeric
language sql stable set search_path = ''
as $$
  select t.precio from app.concepto k join app.tarifa t on t.org_id = k.org_id and t.concepto_id = k.id and t.vigente_desde <= p_hoy
  where k.org_id = p_org and k.uso = p_uso order by t.vigente_desde desc limit 1
$$;
revoke execute on function app.precio_uso(uuid, text, date) from public, anon, authenticated;

-- Una compra del kardex: recibo, fecha contable, hora local, usuario, y el precio y el importe de la línea (el precio de entonces).
create function app.kardex_detalle(p_org uuid, p_operacion uuid, p_tz text) returns jsonb
language sql stable set search_path = ''
as $$
  select jsonb_build_object('recibo', app.recibo_texto(o.serie, o.numero), 'fecha', o.fecha, 'hora', to_char(o.created_at at time zone p_tz, 'HH24:MI'),
           'usuario', u.email::text, 'cantidad', l.cantidad, 'precio', l.precio, 'importe', l.importe)
  from app.operacion o
  left join auth.users u on u.id = o.creado_por
  left join lateral (select ll.cantidad, ll.precio, ll.importe from app.operacion_linea ll where ll.org_id = o.org_id and ll.operacion_id = o.id order by ll.n limit 1) l on true
  where o.org_id = p_org and o.id = p_operacion
$$;
revoke execute on function app.kardex_detalle(uuid, uuid, text) from public, anon, authenticated;

-- La operación que anuló una compra: su recibo, cuándo, quién y el motivo.
create function app.kardex_anulacion(p_org uuid, p_operacion uuid, p_tz text) returns jsonb
language sql stable set search_path = ''
as $$
  select jsonb_build_object('recibo', app.recibo_texto(o.serie, o.numero), 'fecha', o.fecha, 'hora', to_char(o.created_at at time zone p_tz, 'HH24:MI'),
           'usuario', u.email::text, 'motivo', o.motivo)
  from app.operacion o left join auth.users u on u.id = o.creado_por
  where o.org_id = p_org and o.id = p_operacion
$$;
revoke execute on function app.kardex_anulacion(uuid, uuid, text) from public, anon, authenticated;

-- ================================================================ KAR-01: kardex de un vehículo en una gestión
-- {vehiculo {id, codigo, placa, titular, linea, modalidad, baja_fecha, alta}, gestion, gestiones [], hoy, cobra (hoja | frecuencia_semanal | frecuencia_anual | null),
--  semanas [{semana, lunes, estado (comprada | sin_comprar | por_venir | fuera), compra {recibo, fecha, hora, usuario, cantidad, precio, importe} | null,
--            anuladas [{...igual, anulacion {recibo, fecha, hora, usuario, motivo}}]}]   (las 52 si hoy cobra por semana; si no, solo las que tienen recibo)
--  resumen {compradas, sin_comprar, por_venir, fuera, anuladas},
--  anual {compra, anuladas} | null (si hoy cobra por gestión o hay algún recibo anual),
--  previas {hojas, exento, motivo} | null, nivelaciones [{...compra, anulada, anulacion}]   (cantidades, no tienen semana)
--  nivelacion {estado, base, previas, nivelado, niveladas_tarde, minimo, faltante, precio, total, exento, motivo} | null}   (solo hoja; la misma regla de la ventanilla, sin corte ni límite)
-- Los recibos se ven aunque el vehículo haya cambiado de modalidad; lo que se juzga (sin comprar, faltante) sale de la modalidad de hoy.
-- estado «fuera»: el vehículo no estaba en servicio esa semana (antes del alta o mientras estuvo de baja); no cuenta como sin comprar.
-- niveladas_tarde: lo nivelado después de la fecha límite: cuenta para vender hojas, no para el Canastón.
-- Las compras anuladas se ven como anuladas y no cuentan. Una semana vuelta a comprar tiene su compra vigente y la anulada debajo.
create function public.kardex_vehiculo(p_vehiculo uuid, p_gestion int default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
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
  perform app.exigir_rol('ADM', 'CON');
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
  v_semanal := coalesce(v_cobra in ('hoja', 'frecuencia_semanal'), false);
  v_alta := coalesce(app.vehiculo_alta(v_org, v_veh.id), date '0001-01-01');
  select * into v_datos from app.vehiculo_datos(v_org, v_veh.id);

  -- Una fila por semana. Si tras un cambio de modalidad una semana tiene dos recibos vigentes, se muestra el de la modalidad de hoy.
  with mov as (
    select h.semana, h.operacion_id, h.anulada_por, 'hoja' as cobro from app.kardex_hoja h
    where h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = v_g
    union all
    select c.semana, c.operacion_id, c.anulada_por, c.tipo from app.kardex_cobro c
    where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_semanal'),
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
  where v_cobra = 'frecuencia_anual'
     or exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_anual');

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
                     where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'nivelacion'));
  if v_cobra = 'hoja' then
    select * into v_f from app.faltante_hojas_a(v_org, v_veh.id, v_g);
    v_precio := app.precio_uso(v_org, 'nivelacion', v_hoy);
    select pg.fecha_limite_regularizacion into v_limite
    from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = v_org and g.anio = v_g;
    v_res := v_res || jsonb_build_object(
      'nivelacion', jsonb_build_object('estado', v_f.estado, 'exento', v_f.exento, 'motivo', v_f.motivo, 'base', v_f.base, 'previas', v_f.previas, 'nivelado', v_f.nivelado,
                                       'niveladas_tarde', (select t.tarde from app.faltante_hojas_a(v_org, v_veh.id, v_g, 0, null, v_limite) t),
                                       'minimo', v_f.minimo, 'faltante', v_f.faltante, 'precio', v_precio, 'total', v_precio * v_f.faltante));
  end if;
  return v_res;
end $$;

-- ================================================================ KAR-01: semanas sin comprar de todos los vehículos
-- Solo informa: no es deuda. Vehículos con hoja de ruta, camioneta o radiomóvil que tienen semanas ya empezadas sin comprar en la gestión; la volqueta paga por gestión.
-- Una semana cuenta desde que empieza (la actual, incluida) y solo si el vehículo estaba en servicio (app.semanas_en_servicio). Lo cargado del sistema anterior y lo nivelado se muestran
-- como cantidades aparte, porque no tienen semana. Dos vehículos del mismo socio salen en filas separadas.
-- {gestion, hoy, gestiones [], transcurridas, filtros {linea, modalidad}, total {vehiculos, semanas}, vehiculos [{vehiculo_id, codigo, placa, titular, linea, modalidad, compradas,
--   sin_comprar, previas, niveladas, semanas [n]}]}  (más semanas sin comprar primero)
create function public.semanas_sin_comprar(p_gestion int default null, p_linea uuid default null, p_modalidad text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_g int;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  if p_modalidad is not null and p_modalidad not in ('hoja_ruta', 'camioneta', 'radio_movil') then
    raise exception 'la modalidad debe ser hoja de ruta, camioneta o radiomóvil: la volqueta paga por gestión, no por semana' using errcode = 'P0001';
  end if;
  if p_linea is not null and not exists (select 1 from app.linea l where l.org_id = v_org and l.id = p_linea) then
    raise exception 'línea no encontrada' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy();
  v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));

  with sem as (select n, app.lunes_de(v_org, v_g, n) as lunes from generate_series(1, 52) n),
  compras as (
    select h.vehiculo_id, h.semana from app.kardex_hoja h where h.org_id = v_org and h.gestion = v_g and h.anulada_por is null
    union
    select c.vehiculo_id, c.semana from app.kardex_cobro c where c.org_id = v_org and c.gestion = v_g and c.tipo = 'frecuencia_semanal' and c.anulada_por is null),
  veh as (
    select ve.id, ve.codigo, ve.modalidad
    from app.vehiculo ve
    where ve.org_id = v_org and ve.modalidad in ('hoja_ruta', 'camioneta', 'radio_movil')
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
           (select coalesce(sum(c.cantidad), 0)::int from app.kardex_cobro c
            where c.org_id = v_org and c.vehiculo_id = p.id and c.gestion = v_g and c.tipo = 'nivelacion' and c.anulada_por is null) as niveladas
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
end $$;

-- ================================================================ KAR-02: elegibilidad del Canastón
-- Por vehículo con hoja (hoja de ruta y camioneta, las que cobran hojas): compradas + niveladas + previas contra el mínimo de la gestión (48; 52 si no compró ninguna),
-- a la fecha de corte (por defecto hoy; no puede ser futura). Si la gestión tiene fecha límite de regularización, lo nivelado después no cuenta (liberó la venta, no el Canastón).
-- No crea cuentas por cobrar ni escribe nada. Estados: elegible | no_elegible | sin_datos | exento. «sin_datos» nunca es elegible ni no elegible.
-- exento: la exención con motivo de las hojas previas, o un vehículo registrado después de terminar la gestión. Un vehículo que entró a mitad de gestión va con su alta (alta_mitad).
-- Una gestión que no empezó (o un corte anterior a su inicio) se rechaza: diría que nadie cumple. semanas_restantes: null si la gestión ya terminó.
-- {gestion, corte, hoy, limite, semanas_restantes, minimo, minimo_cero, precio, gestiones [], resumen {total, elegibles, no_elegibles, sin_datos, exentos, faltante, monto},
--  vehiculos [{vehiculo_id, codigo, placa, titular, linea, modalidad, baja_fecha, alta, alta_mitad, estado, compradas, previas, niveladas, niveladas_tarde, minimo, faltante, monto, motivo}]}
-- Las hojas y nivelaciones anuladas no cuentan (se miran como están hoy).
create function public.elegibilidad_canaston(p_gestion int default null, p_corte date default null, p_linea uuid default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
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
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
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
  select pg.fecha_limite_regularizacion, pg.minimo_hojas, pg.minimo_hojas_cero into v_limite, v_min, v_cero
  from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = v_org and g.anio = v_g;
  v_min := coalesce(v_min, 48);
  v_cero := coalesce(v_cero, 52);
  v_precio := app.precio_uso(v_org, 'nivelacion', v_hoy);

  with veh as (
    select ve.id, ve.codigo, ve.modalidad, ve.baja_fecha, coalesce(app.vehiculo_alta(v_org, ve.id), date '0001-01-01') as alta
    from app.vehiculo ve
    where ve.org_id = v_org and app.cobra_modalidad(ve.modalidad) = 'hoja' and (p_linea is null or ve.linea_id = p_linea)
      and (ve.baja_fecha is null or ve.baja_fecha >= v_ini)),
  calc as (
    select v.*, d.placa, d.titular, d.linea, f.*,
           case when f.estado = 'sin_datos' then 'sin_datos' when f.exento then 'exento' when f.faltante > 0 then 'no_elegible' else 'elegible' end as veredicto
    from veh v
    cross join lateral app.faltante_hojas_a(v_org, v.id, v_g, 0, v_corte, v_limite) f
    cross join lateral app.vehiculo_datos(v_org, v.id) d
    where v.alta <= v_ini + 363),
  filas as (
    select c.*, case when c.veredicto = 'no_elegible' then c.faltante end as pendiente from calc c)
  select jsonb_build_object(
           'gestion', v_g, 'corte', v_corte, 'hoy', v_hoy, 'limite', v_limite,
           'semanas_restantes', case when v_hoy <= v_ini + 363 then (select count(*) from generate_series(1, 52) n where app.lunes_de(v_org, v_g, n) > v_hoy) end, 'minimo', v_min, 'minimo_cero', v_cero, 'precio', v_precio,
           'gestiones', app.gestiones_para_elegir(v_org, v_g),
           'resumen', jsonb_build_object('total', count(*), 'elegibles', count(*) filter (where f.veredicto = 'elegible'),
                                         'no_elegibles', count(*) filter (where f.veredicto = 'no_elegible'), 'sin_datos', count(*) filter (where f.veredicto = 'sin_datos'),
                                         'exentos', count(*) filter (where f.veredicto = 'exento'), 'faltante', coalesce(sum(f.pendiente), 0),
                                         'monto', v_precio * coalesce(sum(f.pendiente), 0)),
           'vehiculos', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', f.id, 'codigo', f.codigo, 'placa', f.placa, 'titular', f.titular, 'linea', f.linea,
                                    'modalidad', f.modalidad, 'baja_fecha', f.baja_fecha, 'alta', nullif(f.alta, date '0001-01-01'),
                                    'alta_mitad', f.alta > v_ini and f.alta <= v_ini + 363, 'estado', f.veredicto,
                                    'compradas', case when f.veredicto in ('elegible', 'no_elegible') then f.base - f.previas end, 'previas', f.previas,
                                    'niveladas', f.nivelado, 'niveladas_tarde', f.tarde, 'minimo', case when f.veredicto in ('elegible', 'no_elegible') then f.minimo end,
                                    'faltante', f.pendiente, 'monto', v_precio * f.pendiente, 'motivo', f.motivo)
                       order by case f.veredicto when 'no_elegible' then 0 when 'sin_datos' then 1 when 'elegible' then 2 else 3 end, f.pendiente desc nulls last, f.placa, f.codigo),
                       '[]'::jsonb))
    into v_res
  from filas f;
  return v_res;
end $$;

-- ================================================================ AUD-01: consulta de la bitácora
-- Cada tabla auditada dice cómo se llama y a qué módulo pertenece en un comentario de la propia tabla:
--   comment on table app.vehiculo is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Vehículo","registro":["codigo"]}';
-- «registro» son los campos que nombran a la fila. Una tabla auditada nueva sin ese comentario hace fallar la prueba 118: así ninguna sale con su nombre técnico.
comment on table app.org is 'bitacora:{"modulo":"Sindicato y usuarios","nombre":"Datos del sindicato","registro":["nombre"]}';
comment on table app.usuario_rol is 'bitacora:{"modulo":"Sindicato y usuarios","nombre":"Rol de usuario","registro":["user_id"]}';
comment on table app.gestion is 'bitacora:{"modulo":"Gestiones y calendario","nombre":"Gestión","registro":["anio"]}';
comment on table app.periodo is 'bitacora:{"modulo":"Gestiones y calendario","nombre":"Periodo","registro":["gestion_id","mes"]}';
comment on table app.parametro_gestion is 'bitacora:{"modulo":"Gestiones y calendario","nombre":"Parámetros de la gestión","registro":["gestion_id"]}';
comment on table app.gestion_hojas is 'bitacora:{"modulo":"Gestiones y calendario","nombre":"Calendario de hojas","registro":["gestion"]}';
comment on table app.plan_cuentas is 'bitacora:{"modulo":"Plan de cuentas y fondos","nombre":"Plan de cuentas","registro":["codigo","nombre"]}';
comment on table app.cuenta is 'bitacora:{"modulo":"Plan de cuentas y fondos","nombre":"Cuenta","registro":["codigo","nombre"]}';
comment on table app.centro_costo is 'bitacora:{"modulo":"Plan de cuentas y fondos","nombre":"Fondo","registro":["codigo","nombre"]}';
comment on table app.concepto is 'bitacora:{"modulo":"Conceptos y tarifas","nombre":"Concepto","registro":["codigo","nombre"]}';
comment on table app.tarifa is 'bitacora:{"modulo":"Conceptos y tarifas","nombre":"Tarifa","registro":["concepto_id","vigente_desde"]}';
comment on table app.regla_contable is 'bitacora:{"modulo":"Conceptos y tarifas","nombre":"Regla contable","registro":["concepto_id","vigente_desde"]}';
comment on table app.regla_linea is 'bitacora:{"modulo":"Conceptos y tarifas","nombre":"Línea de una regla contable","registro":["regla_id","n"]}';
comment on table app.regla_linea_fondo is 'bitacora:{"modulo":"Conceptos y tarifas","nombre":"Reparto por fondo","registro":["regla_linea_id","centro_costo_id"]}';
comment on table app.linea is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Línea de transporte","registro":["codigo","nombre"]}';
comment on table app.persona is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Persona","registro":["codigo","nombre"]}';
comment on table app.afiliacion is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Afiliación","registro":["persona_id","linea_id"]}';
comment on table app.vehiculo is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Vehículo","registro":["codigo"]}';
comment on table app.vehiculo_placa is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Placa del vehículo","registro":["placa"]}';
comment on table app.titularidad is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Titular del vehículo","registro":["vehiculo_id","persona_id"]}';
comment on table app.hoja_previa is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Hojas del sistema anterior","registro":["vehiculo_id","gestion"]}';
comment on table app.caja is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Caja","registro":["codigo","nombre"]}';
comment on table app.serie is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Serie de recibos","registro":["codigo","nombre"]}';
comment on table app.arqueo is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Cierre de arqueo","registro":["caja_id"]}';
comment on table app.arqueo_conteo is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Conteo de arqueo","registro":["caja_id","fecha"]}';
comment on table app.operacion_detalle is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Beneficiario y detalle de un recibo","registro":["operacion_id"]}';
comment on table app.tipo_cambio is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Tipo de cambio","registro":["fecha"]}';
comment on table app.cuenta_deuda is 'bitacora:{"modulo":"Cuentas por cobrar y por pagar","nombre":"Cuenta de deudas","registro":["cuenta_codigo"]}';
comment on table app.obligacion_cuota is 'bitacora:{"modulo":"Cuentas por cobrar y por pagar","nombre":"Cuota de una deuda","registro":["obligacion_id","n"]}';

-- Tablas con auditoría y cómo se llaman. Una auditada sin comentario sale con módulo null (la prueba 118 lo impide).
create function app.bitacora_catalogo() returns table (tabla text, modulo text, nombre text, registro text[])
language sql stable set search_path = ''
as $$
  select c.relname::text, x.m ->> 'modulo', x.m ->> 'nombre', array(select jsonb_array_elements_text(x.m -> 'registro'))
  from pg_catalog.pg_class c
  join pg_catalog.pg_namespace n on n.oid = c.relnamespace and n.nspname = 'app'
  cross join lateral (select substr(pg_catalog.obj_description(c.oid, 'pg_class'), 10)::jsonb as m
                      where pg_catalog.obj_description(c.oid, 'pg_class') like 'bitacora:{%') x
  where c.relkind = 'r'
$$;
revoke execute on function app.bitacora_catalogo() from public, anon, authenticated;

-- Tablas de la bitácora que un rol NO ve (CON no ve los roles de usuario ni los datos personales). Única lista: la usan la política audit_log_select
-- y las consultas security definer de abajo, que saltan la política. Una tabla nueva que CON no deba ver se agrega aquí.
create function app.bitacora_ocultas(p_rol app.rol) returns text[]
language sql immutable set search_path = ''
as $$ select case when p_rol = 'CON' then array['usuario_rol', 'persona'] else array[]::text[] end $$;
revoke execute on function app.bitacora_ocultas(app.rol) from public, anon;
grant execute on function app.bitacora_ocultas(app.rol) to authenticated; -- la política corre con los permisos de quien consulta

-- La política de 20261211160000 con la lista de arriba en vez de una copia. El «(select ...)» la evalúa una vez por consulta, no por fila.
alter policy audit_log_select on app.audit_log
  using (
    org_id = (select app.org_actual())
    and (select app.rol_actual()) in ('ADM', 'CON')
    and tabla <> all ((select app.bitacora_ocultas((select app.rol_actual())))::text[])
  );

-- Nombre de una columna en palabras (los identificadores terminan en «_id»: se muestra a qué apuntan).
create function app.bitacora_campo(p_clave text) returns text
language sql immutable set search_path = ''
as $$
  select coalesce(
    (select e.n from (values
      ('nombre', 'Nombre'), ('codigo', 'Código'), ('documento', 'Documento'), ('tipo', 'Tipo'), ('telefono', 'Teléfono'), ('es_proveedor', 'Es proveedor'),
      ('es_trabajador', 'Es trabajador'), ('es_cliente', 'Es cliente'), ('modalidad', 'Modalidad'), ('baja_fecha', 'Fecha de baja'), ('placa', 'Placa'),
      ('vigente_desde', 'Vigente desde'), ('vigente_hasta', 'Vigente hasta'), ('rol', 'Rol'), ('activo', 'Activo'), ('activa', 'Activa'), ('desactivado_at', 'Desactivado el'),
      ('user_id', 'Usuario'), ('persona_id', 'Persona'), ('vehiculo_id', 'Vehículo'), ('linea_id', 'Línea'), ('concepto_id', 'Concepto'), ('centro_costo_id', 'Fondo'),
      ('caja_id', 'Caja'), ('plan_id', 'Plan de cuentas'), ('padre_id', 'Cuenta superior'), ('gestion_id', 'Gestión'), ('regla_id', 'Regla'),
      ('regla_linea_id', 'Línea de la regla'), ('operacion_id', 'Recibo'), ('obligacion_id', 'Deuda'), ('conteo_id', 'Conteo'), ('numero_cuenta', 'Número de cuenta'), ('anio', 'Año'), ('mes', 'Mes'), ('gestion', 'Gestión'),
      ('fecha_inicio', 'Inicio'), ('fecha_fin', 'Fin'), ('estado', 'Estado'), ('minimo_hojas', 'Mínimo de hojas'), ('minimo_hojas_cero', 'Mínimo si no compró ninguna'),
      ('fecha_limite_regularizacion', 'Fecha límite para regularizar'), ('inicio', 'Lunes de inicio'), ('hojas', 'Hojas'), ('exento', 'Exento'), ('motivo', 'Motivo'),
      ('precio', 'Precio'), ('importe', 'Importe'), ('sentido', 'Sentido'), ('moneda', 'Moneda'), ('lado', 'Lado'), ('naturaleza', 'Naturaleza'), ('clase', 'Clase'),
      ('serie', 'Serie de recibos'), ('uso', 'Uso'), ('roles_habilitados', 'Roles habilitados'), ('importe_libre', 'Importe libre'), ('exige_persona', 'Exige persona'),
      ('precio_estable', 'Precio estable'), ('cuenta_codigo', 'Cuenta'), ('caja_ref', 'Caja'), ('con_persona', 'Con persona'), ('con_fondo', 'Con fondo'),
      ('imputable', 'Recibe movimientos'), ('requiere_auxiliar', 'Requiere auxiliar'), ('rubro_eeff', 'Rubro del balance'), ('nivel', 'Nivel'),
      ('ultimo', 'Último número'), ('usada', 'Ya se usó'), ('reemplazada_en', 'Reemplazada el'), ('contado', 'Contado'), ('esperado', 'Esperado'), ('diferencia', 'Diferencia'),
      ('saldo_inicial', 'Saldo inicial'), ('fecha', 'Fecha'), ('justificacion', 'Justificación'), ('beneficiario', 'Beneficiario'), ('glosa', 'Detalle'),
      ('respaldo', 'Respaldo'), ('nit', 'NIT'), ('zona_horaria', 'Zona horaria'), ('moneda_base', 'Moneda base')) e (k, n) where e.k = p_clave),
    upper(left(replace(regexp_replace(p_clave, '_id$', ''), '_', ' '), 1)) || substr(replace(regexp_replace(p_clave, '_id$', ''), '_', ' '), 2))
$$;
revoke execute on function app.bitacora_campo(text) from public, anon, authenticated;

-- Valores de lista que se leen mejor traducidos; el resto sale tal cual (los de la forma «algo_otro», sin guion bajo).
create function app.bitacora_texto(p_valor text) returns text
language sql immutable set search_path = ''
as $$
  select coalesce(
    (select e.n from (values
      ('ADM', 'Administración'), ('CON', 'Contabilidad'), ('AUX', 'Auxiliar de ventanilla'), ('hoja_ruta', 'Hoja de ruta'), ('camioneta', 'Camioneta'),
      ('radio_movil', 'Radiomóvil'), ('volqueta', 'Volqueta'), ('natural', 'Persona natural'), ('juridica', 'Persona jurídica'), ('deudora', 'Deudora'),
      ('acreedora', 'Acreedora'), ('abierto', 'Abierto'), ('en_revision', 'En revisión'), ('cerrado', 'Cerrado'), ('entrada', 'Entrada'), ('salida', 'Salida'),
      ('ingresos', 'Ingresos'), ('ahorro', 'Ahorro'), ('banco', 'Banco'), ('debe', 'Debe'), ('haber', 'Haber'), ('BOB', 'Bs'), ('USD', 'Dólares'),
      ('ingreso_libre', 'Ingreso libre'), ('ingreso_restringido', 'Ingreso restringido'), ('egreso', 'Egreso'), ('material', 'Material'), ('garantia', 'Garantía'),
      ('aporte_patrimonial', 'Aporte patrimonial'), ('hoja', 'Hoja de ruta'), ('nivelacion', 'Nivelación'), ('frecuencia_semanal', 'Frecuencia semanal'),
      ('frecuencia_anual', 'Frecuencia anual')) e (k, n) where e.k = p_valor),
    case when p_valor ~ '^[a-z]+(_[a-z]+)+$' then upper(left(replace(p_valor, '_', ' '), 1)) || substr(replace(p_valor, '_', ' '), 2) else p_valor end)
$$;
revoke execute on function app.bitacora_texto(text) from public, anon, authenticated;

-- El nombre que una columna «_id» apunta, dentro de la organización (esta función no pasa por la RLS: siempre filtra por org). Null si no se puede traducir.
create function app.bitacora_nombre(p_org uuid, p_clave text, p_valor text) returns text
language plpgsql stable set search_path = ''
as $$
declare
  v_id uuid;
begin
  begin
    v_id := p_valor::uuid;
  exception when others then
    return null;
  end;
  return case p_clave
    when 'persona_id' then (select x.nombre from app.persona x where x.org_id = p_org and x.id = v_id)
    when 'vehiculo_id' then (select coalesce(regexp_replace((select vp.placa from app.vehiculo_placa vp where vp.org_id = p_org and vp.vehiculo_id = x.id
                                                           order by vp.vigente_desde desc limit 1), '^(\d+)([A-Z]+)$', '\1 \2'), x.codigo) from app.vehiculo x where x.org_id = p_org and x.id = v_id)
    when 'linea_id' then (select x.nombre from app.linea x where x.org_id = p_org and x.id = v_id)
    when 'concepto_id' then (select x.codigo || ' · ' || x.nombre from app.concepto x where x.org_id = p_org and x.id = v_id)
    when 'centro_costo_id' then (select x.codigo || ' · ' || x.nombre from app.centro_costo x where x.org_id = p_org and x.id = v_id)
    when 'caja_id' then (select x.nombre from app.caja x where x.org_id = p_org and x.id = v_id)
    when 'plan_id' then (select x.codigo || ' · ' || x.nombre from app.plan_cuentas x where x.org_id = p_org and x.id = v_id)
    when 'padre_id' then (select x.codigo || ' · ' || x.nombre from app.cuenta x where x.org_id = p_org and x.id = v_id)
    when 'gestion_id' then (select x.anio::text from app.gestion x where x.org_id = p_org and x.id = v_id)
    when 'regla_id' then (select k.codigo || ' desde ' || to_char(x.vigente_desde, 'DD/MM/YYYY') from app.regla_contable x join app.concepto k on k.org_id = x.org_id and k.id = x.concepto_id
                          where x.org_id = p_org and x.id = v_id)
    when 'regla_linea_id' then (select k.codigo || ', línea ' || l.n from app.regla_linea l join app.regla_contable x on x.org_id = l.org_id and x.id = l.regla_id
                                join app.concepto k on k.org_id = x.org_id and k.id = x.concepto_id where l.org_id = p_org and l.id = v_id)
    when 'operacion_id' then (select app.recibo_texto(x.serie, x.numero) from app.operacion x where x.org_id = p_org and x.id = v_id)
    when 'obligacion_id' then (select x.codigo from app.obligacion x where x.org_id = p_org and x.id = v_id)
    when 'conteo_id' then (select 'conteo del ' || to_char(x.fecha, 'DD/MM/YYYY') from app.arqueo_conteo x where x.org_id = p_org and x.id = v_id)
    when 'user_id' then (select u.email::text from auth.users u where u.id = v_id)
  end;
end $$;
revoke execute on function app.bitacora_nombre(uuid, text, text) from public, anon, authenticated;

-- Un valor del antes o del después, en palabras: ids por su nombre, fechas en dd/mm/aaaa, horas en la zona de la organización, sí/no, números sin ceros de más.
create function app.bitacora_valor(p_org uuid, p_tz text, p_clave text, p_valor jsonb) returns text
language plpgsql stable set search_path = ''
as $$
declare
  v text;
begin
  if p_valor is null or jsonb_typeof(p_valor) = 'null' then
    return null;
  end if;
  case jsonb_typeof(p_valor)
    when 'boolean' then return case when (p_valor #>> '{}') = 'true' then 'Sí' else 'No' end;
    when 'number' then return replace(trim_scale((p_valor #>> '{}')::numeric)::text, '.', ',');
    when 'array' then return (select string_agg(app.bitacora_valor(p_org, p_tz, p_clave, e), ', ') from jsonb_array_elements(p_valor) e);
    when 'object' then return 'ver el detalle';
    else v := p_valor #>> '{}';
  end case;
  if v ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return coalesce(app.bitacora_nombre(p_org, p_clave, v), 'otro registro');
  elsif v ~ '^\d{4}-\d{2}-\d{2}$' and pg_input_is_valid(v, 'date') then -- un nombre puede parecer fecha y no serlo
    return to_char(v::date, 'DD/MM/YYYY');
  elsif v ~ '^\d{4}-\d{2}-\d{2}T' and pg_input_is_valid(v, 'timestamptz') then
    return to_char(v::timestamptz at time zone p_tz, 'DD/MM/YYYY HH24:MI');
  end if;
  return app.bitacora_texto(v);
end $$;
revoke execute on function app.bitacora_valor(uuid, text, text, jsonb) from public, anon, authenticated;

-- Una fila de la bitácora lista para leer. p_cat: el catálogo de tablas como jsonb por tabla (se arma una vez por consulta).
-- Campos técnicos que no se listan: ids propios, organización, fechas de creación y actualización, y quién la creó (ya sale como el usuario).
create function app.bitacora_fila(p_org uuid, p_tz text, p_cat jsonb, a app.audit_log) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  c_ocultos constant text[] := array['id', 'org_id', 'created_at', 'updated_at', 'creado_por', 'actualizado_por', 'activado_por', 'cerrado_por', 'desactivado_por',
                                      'huella', 'clave', 'n', 'desde_seq', 'hasta_seq'];
  v_t jsonb := p_cat -> a.tabla;
  v_fila jsonb := coalesce(a.despues, a.antes);
  v_estandar boolean := a.accion in ('INSERT', 'UPDATE', 'DELETE');
  v_registro text;
  v_cambios jsonb := '[]'::jsonb;
begin
  select string_agg(coalesce(app.bitacora_valor(p_org, p_tz, k.k, v_fila -> k.k), '—'), ' · ' order by k.ord) into v_registro
  from jsonb_array_elements_text(coalesce(v_t -> 'registro', '[]')) with ordinality k (k, ord);
  if v_estandar then
    select coalesce(jsonb_agg(jsonb_build_object('campo', app.bitacora_campo(k.k), 'antes', app.bitacora_valor(p_org, p_tz, k.k, a.antes -> k.k),
                                                 'despues', app.bitacora_valor(p_org, p_tz, k.k, a.despues -> k.k)) order by app.bitacora_campo(k.k)), '[]'::jsonb)
      into v_cambios
    from jsonb_object_keys(v_fila) k (k)
    where not (k.k = any (c_ocultos))
      and case a.accion when 'UPDATE' then (a.antes -> k.k) is distinct from (a.despues -> k.k)
                        else jsonb_typeof(v_fila -> k.k) <> 'null' end;
  end if;
  return jsonb_build_object(
    'id', a.id,
    'fecha', (a.created_at at time zone p_tz)::date,
    'hora', to_char(a.created_at at time zone p_tz, 'HH24:MI:SS'),
    'usuario', (select u.email::text from auth.users u where u.id = a.actor),
    'rol', a.rol,
    'modulo', coalesce(v_t ->> 'modulo', 'Otros'),
    'objeto', coalesce(v_t ->> 'nombre', app.bitacora_campo(a.tabla)),
    'accion', case a.accion when 'INSERT' then 'Creó' when 'UPDATE' then 'Modificó' when 'DELETE' then 'Eliminó'
                            when 'CLAVE_RESTABLECIDA' then 'Restableció la contraseña de' when 'CLAVE_RESTABLECER_FALLIDO' then 'Intentó restablecer la contraseña de (no se pudo)'
                            when 'CLAVE_PROPIA_CAMBIADA' then 'Cambió su contraseña' when 'CLAVE_PROPIA_FALLIDA' then 'Intentó cambiar su contraseña (no se pudo)'
                            when 'CLAVE_PROPIA_INTENTO' then 'Intentó cambiar su contraseña'
                            else app.bitacora_campo(lower(a.accion)) end,
    'registro', v_registro,
    'cambios', v_cambios,
    'motivo', a.motivo,
    'autorizado_por', (select u.email::text from auth.users u where u.id = a.autorizado_por));
end $$;
revoke execute on function app.bitacora_fila(uuid, text, jsonb, app.audit_log) from public, anon, authenticated;

-- Opciones de los filtros: los módulos que el rol puede ver y los usuarios que hicieron cambios que el rol puede ver.
-- {modulos [texto], usuarios [{id, nombre}]}
create function public.bitacora_opciones() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ocultas text[] := app.bitacora_ocultas(app.rol_actual());
begin
  perform app.exigir_rol('ADM', 'CON');
  return jsonb_build_object(
    'modulos', (select coalesce(jsonb_agg(m.modulo order by m.modulo), '[]'::jsonb) from (select distinct c.modulo from app.bitacora_catalogo() c where not (c.tabla = any (v_ocultas))) m),
    'usuarios', (select coalesce(jsonb_agg(jsonb_build_object('id', x.actor, 'nombre', x.nombre) order by x.nombre), '[]'::jsonb)
                 from (select a.actor, coalesce(u.email::text, 'Usuario eliminado') as nombre
                       from (select distinct l.actor from app.audit_log l where l.org_id = v_org and l.actor is not null and not (l.tabla = any (v_ocultas))) a
                       left join auth.users u on u.id = a.actor) x));
end $$;

-- Consulta de la bitácora, de la más nueva a la más vieja, por páginas de p_limite (1 a 200; 50 por defecto) paginadas por id: pasa el último id recibido en p_antes.
-- Filtros: módulo (nombre, ver bitacora_opciones), usuario, y rango de fechas en hora de la organización (inclusive). Sin ningún filtro, todo lo que el rol puede ver.
-- ADM ve todo lo de su organización; CON, lo mismo menos lo que la política de app.audit_log le oculta (app.bitacora_ocultas). Las operaciones, recibos y asientos no pasan por aquí.
-- {filas [{id, fecha, hora, usuario, rol, modulo, objeto, accion, registro, cambios [{campo, antes, despues}], motivo, autorizado_por}], hay_mas, siguiente}
create function public.bitacora(p_modulo text default null, p_usuario uuid default null, p_desde date default null, p_hasta date default null,
                                p_antes bigint default null, p_limite int default 50) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ocultas text[];
  v_tz text;
  v_cat jsonb;
  v_tablas text[];
  v_ini timestamptz;
  v_fin timestamptz;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_ocultas := app.bitacora_ocultas(app.rol_actual());
  if p_limite is null or p_limite not between 1 and 200 then
    raise exception 'pide entre 1 y 200 filas por página' using errcode = 'P0001';
  end if;
  if p_desde is not null and p_hasta is not null and p_desde > p_hasta then
    raise exception 'la fecha inicial % es posterior a la final %', to_char(p_desde, 'DD/MM/YYYY'), to_char(p_hasta, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if (p_desde is not null and not isfinite(p_desde)) or (p_hasta is not null and not isfinite(p_hasta)) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  select o.zona_horaria into v_tz from app.org o where o.id = v_org;
  select coalesce(jsonb_object_agg(c.tabla, jsonb_build_object('modulo', c.modulo, 'nombre', c.nombre, 'registro', to_jsonb(c.registro))), '{}'::jsonb) into v_cat from app.bitacora_catalogo() c;
  if p_modulo is not null then
    select array_agg(c.tabla) into v_tablas from app.bitacora_catalogo() c where c.modulo = p_modulo;
    if v_tablas is null then
      raise exception 'módulo desconocido: %', p_modulo using errcode = 'P0001';
    end if;
  end if;
  -- Día de Bolivia: de la medianoche local del primer día a la del día siguiente al último.
  v_ini := (p_desde::timestamp) at time zone v_tz;
  v_fin := ((p_hasta + 1)::timestamp) at time zone v_tz;

  with pagina as (
    select a.id from app.audit_log a
    where a.org_id = v_org and not (a.tabla = any (v_ocultas))
      and (v_tablas is null or a.tabla = any (v_tablas))
      and (p_usuario is null or a.actor = p_usuario)
      and (v_ini is null or a.created_at >= v_ini) and (v_fin is null or a.created_at < v_fin)
      and (p_antes is null or a.id < p_antes)
    order by a.id desc limit p_limite + 1),
  vista as (select p.id, row_number() over (order by p.id desc) as rn from pagina p)
  select jsonb_build_object(
           'filas', coalesce(jsonb_agg(app.bitacora_fila(v_org, v_tz, v_cat, l) order by v.id desc) filter (where v.rn <= p_limite), '[]'::jsonb),
           'hay_mas', count(*) > p_limite,
           'siguiente', case when count(*) > p_limite then min(v.id) filter (where v.rn <= p_limite) end)
    into v_res
  from vista v join app.audit_log l on l.id = v.id;
  return v_res;
end $$;

-- ================================================================ permisos
revoke execute on function
  public.kardex_vehiculo(uuid, int),
  public.semanas_sin_comprar(int, uuid, text),
  public.elegibilidad_canaston(int, date, uuid),
  public.bitacora_opciones(),
  public.bitacora(text, uuid, date, date, bigint, int)
from public, anon;
grant execute on function
  public.kardex_vehiculo(uuid, int),
  public.semanas_sin_comprar(int, uuid, text),
  public.elegibilidad_canaston(int, date, uuid),
  public.bitacora_opciones(),
  public.bitacora(text, uuid, date, date, bigint, int)
to authenticated;
