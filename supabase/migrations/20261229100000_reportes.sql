-- Reportes diarios (REP-01 a REP-04). Solo lectura sobre app.operacion; sin tablas nuevas.
-- Una sola respuesta jsonb por reporte (PostgREST corta en 1000 filas sin avisar y un mes tiene ~3000). Las cifras de pantalla, impresión y Excel
-- salen de aquí. Los saldos usan app.caja_movimiento, la misma vista que /caja. Ingresos y ahorro nunca se suman, ni Bs con USD.

-- Periodo de un reporte: sin fechas = hoy; solo una = ese día. Nunca futuro, nunca invertido, con tope de días.
create function app.periodo_reporte(p_org uuid, p_desde date, p_hasta date, p_max int) returns date[]
language plpgsql stable set search_path = ''
as $$
declare
  v_hoy date := app.hoy(p_org);
  v_desde date := coalesce(p_desde, p_hasta, v_hoy);
  v_hasta date := coalesce(p_hasta, p_desde, v_hoy);
begin
  if not isfinite(v_desde) or not isfinite(v_hasta) then
    raise exception 'periodo inválido' using errcode = 'P0001';
  end if;
  if v_desde > v_hasta then
    raise exception 'la fecha inicial % es posterior a la final %', v_desde, v_hasta using errcode = 'P0001';
  end if;
  if v_hasta > v_hoy then
    raise exception 'la fecha % es futura', v_hasta using errcode = 'P0001';
  end if;
  if v_hasta - v_desde + 1 > p_max then
    raise exception 'el periodo supera %', p_max || ' días' using errcode = 'P0001';
  end if;
  return array[v_desde, v_hasta];
end $$;
revoke execute on function app.periodo_reporte(uuid, date, date, int) from public, anon, authenticated;

-- Líneas de ingreso de las cajas de ingresos en el periodo (fuente de REP-01 y REP-02). Una fila por línea de operación.
-- Un traspaso es una operación de sentido salida: nunca entra aquí. signo: la anulación (revierte_a) resta.
-- anulado: la operación se anuló dentro del periodo; su fila sale marcada y no suma. La anulación de esa operación no sale aparte.
-- La anulación de una operación de antes del periodo sí sale, en negativo, con el recibo que anula.
create function app.filas_ingresos(p_org uuid, p_desde date, p_hasta date)
returns table (grupo text, concepto_id uuid, codigo text, nombre text, fecha date, creado timestamptz, recibo text, cliente text,
               cantidad numeric, bs numeric, usd numeric, anulado boolean, anula text)
language sql stable set search_path = ''
as $$
  select case k.naturaleza when 'ingreso_libre' then 'servicios' when 'ingreso_restringido' then 'servicios' when 'cobro_cxc' then 'servicios'
           when 'material' then 'materiales' else 'otras' end,
         k.id, k.codigo, k.nombre, o.fecha, o.created_at, app.recibo_texto(o.serie, o.numero), p.nombre,
         l.cantidad * s.signo,
         case when o.moneda = 'BOB' then l.importe * s.signo else 0 end,
         case when o.moneda = 'USD' then l.importe * s.signo else 0 end,
         (a.id is not null and a.fecha <= p_hasta),
         case when r.id is not null then app.recibo_texto(r.serie, r.numero) end
  from app.operacion o
  join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id and ca.tipo = 'ingresos'
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
  left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
  cross join lateral (select case when o.revierte_a is null then 1 else -1 end as signo) s
  where o.org_id = p_org and o.sentido = 'entrada' and o.fecha between p_desde and p_hasta
    and not (r.id is not null and r.fecha >= p_desde);
$$;
revoke execute on function app.filas_ingresos(uuid, date, date) from public, anon, authenticated;

-- jsonb de REP-01 (p_detalle) y REP-02: grupos → conceptos (→ documentos). REP-02 es REP-01 sin documentos: mismas filas, mismas sumas.
create function app.ingresos_json(p_org uuid, p_desde date, p_hasta date, p_detalle boolean) returns jsonb
language sql stable set search_path = ''
as $$
  with f as (select * from app.filas_ingresos(p_org, p_desde, p_hasta)),
  c as (
    select f.grupo, f.codigo, f.nombre,
           coalesce(sum(f.cantidad) filter (where not f.anulado), 0) as cantidad,
           coalesce(sum(f.bs) filter (where not f.anulado), 0) as bs,
           coalesce(sum(f.usd) filter (where not f.anulado), 0) as usd,
           jsonb_agg(jsonb_build_object('fecha', f.fecha, 'recibo', f.recibo, 'cliente', f.cliente, 'cantidad', f.cantidad,
                'bs', f.bs, 'usd', f.usd, 'anulado', f.anulado, 'anula', f.anula) order by f.fecha, f.creado, f.recibo) filter (where p_detalle) as documentos
    from f group by f.grupo, f.codigo, f.nombre),
  g as (
    select c.grupo, sum(c.cantidad) as cantidad, sum(c.bs) as bs, sum(c.usd) as usd,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre, 'cantidad', c.cantidad, 'bs', c.bs, 'usd', c.usd,
                'documentos', c.documentos)) order by c.codigo) as conceptos
    from c group by c.grupo)
  select jsonb_build_object(
    'desde', p_desde, 'hasta', p_hasta,
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.grupo,
        'nombre', case g.grupo when 'servicios' then 'Servicios' when 'materiales' then 'Materiales' else 'Otras entradas' end,
        'cantidad', g.cantidad, 'bs', g.bs, 'usd', g.usd, 'conceptos', g.conceptos)
        order by case g.grupo when 'servicios' then 1 when 'materiales' then 2 else 3 end) from g), '[]'::jsonb),
    'total', jsonb_build_object('cantidad', coalesce((select sum(g.cantidad) from g), 0), 'bs', coalesce((select sum(g.bs) from g), 0),
                                'usd', coalesce((select sum(g.usd) from g), 0)));
$$;
revoke execute on function app.ingresos_json(uuid, date, date, boolean) from public, anon, authenticated;

-- REP-01: ingresos por documento, hasta 31 días.
create function public.reporte_ingresos(p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 31);
  return app.ingresos_json(v_org, v_p[1], v_p[2], true);
end $$;

-- REP-02: resumen de ingresos por concepto, hasta 366 días.
create function public.resumen_ingresos(p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  return app.ingresos_json(v_org, v_p[1], v_p[2], false);
end $$;

-- REP-03 (p_tipo 'ahorro') y REP-04 ('ingresos'): control de ingresos y egresos de las cajas de ese tipo, hasta 31 días.
-- Un ingreso es lo que suma a la caja y un egreso lo que resta (traspasos incluidos); la anulación sale con signo opuesto, como en /caja.
-- Una operación anulada dentro del periodo sale una sola vez, marcada, y no suma; la anulación de una de antes sale en negativo.
-- anulaciones_previas: la anulación de una operación de antes del periodo, aparte, como en /caja. saldo_final = saldo_inicial + ingresos - egresos + anulaciones_previas, en la moneda de cada caja: no hay total entre cajas.
create function public.reporte_caja(p_tipo text, p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_zona text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_tipo is null or p_tipo not in ('ingresos', 'ahorro') then
    raise exception 'tipo de caja inválido: ingresos o ahorro' using errcode = 'P0001';
  end if;
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 31);
  select o.zona_horaria into v_zona from app.org o where o.id = v_org;
  return (
    with k as (select * from app.caja c where c.org_id = v_org and c.tipo = p_tipo),
    m as (
      select k.codigo, k.moneda, cm.caja_id, cm.fecha, cm.base, cm.delta, o.id as operacion_id, o.created_at, o.serie, o.numero,
             o.persona_id, o.vehiculo_id, o.caja_id as origen_id, o.caja_destino_id,
             (a.id is not null and a.fecha <= v_p[2]) as anulado, app.recibo_texto(r.serie, r.numero) as anula
      from k
      join app.caja_movimiento cm on cm.org_id = k.org_id and cm.caja_id = k.id and cm.fecha between v_p[1] and v_p[2]
      join app.operacion o on o.org_id = cm.org_id and o.id = cm.operacion_id
      left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
      left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
      where not (r.id is not null and r.fecha >= v_p[1])),
    ini as (select cm.caja_id, sum(cm.delta) as saldo from app.caja_movimiento cm
            where cm.org_id = v_org and cm.caja_id in (select id from k) and cm.fecha < v_p[1] group by cm.caja_id),
    tot as (select m.caja_id, coalesce(sum(m.delta) filter (where m.base > 0 and not m.anulado and m.anula is null), 0) as ingresos,
                   -coalesce(sum(m.delta) filter (where m.base < 0 and not m.anulado and m.anula is null), 0) as egresos,
                   coalesce(sum(m.delta) filter (where m.anula is not null), 0) as anulaciones_previas
            from m group by m.caja_id)
    select jsonb_build_object(
      'tipo', p_tipo, 'desde', v_p[1], 'hasta', v_p[2],
      'cajas', coalesce((select jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'moneda', k.moneda,
          'saldo_inicial', coalesce(i.saldo, 0), 'ingresos', coalesce(t.ingresos, 0), 'egresos', coalesce(t.egresos, 0),
          'anulaciones_previas', coalesce(t.anulaciones_previas, 0),
          'neto', coalesce(t.ingresos, 0) - coalesce(t.egresos, 0) + coalesce(t.anulaciones_previas, 0),
          'saldo_final', coalesce(i.saldo, 0) + coalesce(t.ingresos, 0) - coalesce(t.egresos, 0) + coalesce(t.anulaciones_previas, 0)) order by k.moneda, k.codigo)
        from k left join ini i on i.caja_id = k.id left join tot t on t.caja_id = k.id), '[]'::jsonb),
      'movimientos', coalesce((select jsonb_agg(jsonb_build_object(
          'fecha', m.fecha, 'hora', to_char(m.created_at at time zone v_zona, 'HH24:MI'), 'caja', m.codigo, 'moneda', m.moneda,
          'operacion', x.concepto, 'cliente', coalesce(pe.nombre, d.beneficiario),
          'detalle', case when m.caja_destino_id is not null
                          then case when m.caja_id = m.origen_id then 'Traspaso a ' else 'Traspaso desde ' end
                               || (select z.codigo from app.caja z where z.org_id = v_org and z.id = (case when m.caja_id = m.origen_id then m.caja_destino_id else m.origen_id end))
                          else coalesce(d.glosa, (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = m.vehiculo_id
                                                   and vp.vigente_desde <= m.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= m.fecha)
                                                   order by vp.vigente_desde desc limit 1)) end,
          'recibo', app.recibo_texto(m.serie, m.numero),
          'ingreso', case when m.base > 0 then case when m.anulado then m.base else m.delta end end,
          'egreso', case when m.base < 0 then case when m.anulado then -m.base else -m.delta end end,
          'anulado', m.anulado, 'anula', m.anula) order by m.fecha, m.created_at, m.serie, m.numero, m.codigo)
        from m
        left join app.persona pe on pe.org_id = v_org and pe.id = m.persona_id
        left join app.operacion_detalle d on d.org_id = v_org and d.operacion_id = m.operacion_id
        cross join lateral (
          select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end as concepto
          from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
          where l.org_id = v_org and l.operacion_id = m.operacion_id) x), '[]'::jsonb))
  );
end $$;

revoke execute on function public.reporte_ingresos(date, date), public.resumen_ingresos(date, date), public.reporte_caja(text, date, date) from public, anon;
grant execute on function public.reporte_ingresos(date, date), public.resumen_ingresos(date, date), public.reporte_caja(text, date, date) to authenticated;
