-- Informes por periodo (PR #140): otros ingresos, egresos y ventas de materiales. Una fila por línea de recibo, con la fecha de la operación.
-- Los totales salen de la base sobre todo el periodo filtrado, aunque las filas vayan paginadas; bolivianos y dólares van aparte.
-- Anulaciones, con la misma regla que app.filas_ingresos (Resumen de ingresos) y los libros: un recibo sale anulado (y no suma) solo si su
-- anulación es de fecha <= p_hasta; la anulación de un recibo anterior a p_desde sale en negativo en su propia fecha. Los ve quien hoy ve egresos (ADM, CON, VEN, FIS), los mismos que pueden descargar.

create function app.informe_exigir(p_desde date, p_hasta date, p_pagina int, p_por_pagina int) returns void
language plpgsql immutable set search_path = ''
as $$
begin
  if p_desde is null or p_hasta is null or not isfinite(p_desde) or not isfinite(p_hasta) then
    raise exception 'indica el periodo' using errcode = 'P0001';
  end if;
  if p_desde > p_hasta then
    raise exception 'la fecha inicial no puede ser posterior a la final' using errcode = 'P0001';
  end if;
  if p_hasta - p_desde > 365 then
    raise exception 'el periodo puede tener hasta 366 días' using errcode = 'P0001';
  end if;
  if coalesce(p_pagina, 0) < 1 or coalesce(p_por_pagina, 0) not between 1 and 100000 then
    raise exception 'página no válida' using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.informe_exigir(date, date, int, int) from public, anon, authenticated;

-- El número de recibo se arma igual que app.recibo_ref: llamarla en cada fila (lleva set search_path) cuesta 1,5 s en 50.000.
-- p_tipo: 'ingresos' (lo mismo que lista /ingresos: entradas que no son hojas, ahorro ni egresos) o 'egresos' (serie EG). p_caja: el medio.
-- En egresos el importe es lo que salió de la caja, como en v_egresos: sin lo retenido (cobrar_pagar_obligacion lo suma a la línea, que es una sola).
create function public.informe_movimientos(p_tipo text, p_desde date, p_hasta date, p_concepto text default null, p_caja text default null,
  p_pagina int default 1, p_por_pagina int default 1000) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_tipo is null or p_tipo not in ('ingresos', 'egresos') then
    raise exception 'informe no válido' using errcode = 'P0001';
  end if;
  perform app.informe_exigir(p_desde, p_hasta, p_pagina, p_por_pagina);
  v_hoy := app.hoy(v_org);
  with ops as materialized (
    select o.id, o.fecha, o.serie, o.numero, o.moneda, o.caja_id, o.vehiculo_id, coalesce(d.beneficiario, p.nombre) as persona,
           case when r.id is null then 1 else -1 end as signo,
           case when o.sentido = 'salida' then coalesce((select sum(q.importe) from app.operacion_retencion q where q.org_id = v_org and q.operacion_id = o.id), 0)
                else 0 end as retenido,
           exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = o.id and a.fecha <= p_hasta) as anulado,
           case when r.id is not null then app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) end as anula
    from app.operacion o
    join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = coalesce(o.revierte_a, o.id) -- la anulación no tiene detalle propio
    left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
    left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
    where o.org_id = v_org and o.fecha between p_desde and p_hasta and not (r.id is not null and r.fecha >= p_desde)
      and case when p_tipo = 'egresos' then o.serie = 'EG' and o.sentido = 'salida'
               else o.sentido = 'entrada' and o.serie not in ('HR', 'AH', 'EG') end
  ), lineas as materialized (
    select o.id, o.fecha, o.serie, o.numero, o.moneda, o.vehiculo_id, o.persona, o.anulado, o.anula, l.n, l.cantidad * o.signo as cantidad,
           (l.importe - case when l.n = 1 then o.retenido else 0 end) * o.signo as importe,
           k.codigo as concepto_codigo, k.nombre as concepto, c.codigo as caja_codigo, c.nombre as caja
    from ops o
    join app.operacion_linea l on l.org_id = v_org and l.operacion_id = o.id
    join app.concepto k on k.org_id = v_org and k.id = l.concepto_id
    join app.caja c on c.org_id = v_org and c.id = o.caja_id
  ), f as materialized (
    select * from lineas x where (p_concepto is null or x.concepto_codigo = p_concepto) and (p_caja is null or x.caja_codigo = p_caja)
  )
  select jsonb_build_object(
    'lineas', t.lineas, 'anuladas', t.anuladas, 'bs', t.bs, 'usd', t.usd,
    'grupos', coalesce((select jsonb_agg(to_jsonb(g) order by g.nombre, g.codigo) from (
        select concepto_codigo as codigo, concepto as nombre, coalesce(sum(cantidad) filter (where not anulado), 0) as cantidad,
               coalesce(sum(importe) filter (where not anulado and moneda = 'BOB'), 0) as bs,
               coalesce(sum(importe) filter (where not anulado and moneda = 'USD'), 0) as usd
        from f group by 1, 2) g), '[]'),
    'conceptos', coalesce((select jsonb_agg(jsonb_build_object('codigo', x.concepto_codigo, 'nombre', x.concepto) order by x.concepto, x.concepto_codigo)
        from (select distinct concepto_codigo, concepto from lineas) x), '[]'),
    'medios', coalesce((select jsonb_agg(jsonb_build_object('codigo', x.caja_codigo, 'nombre', x.caja) order by x.caja)
        from (select distinct caja_codigo, caja from lineas) x), '[]'),
    'filas', coalesce((select jsonb_agg(jsonb_build_object(
          'id', x.id, 'n', x.n, 'fecha', x.fecha, 'recibo', x.serie || ' ' || lpad(x.numero::text, 6, '0') || case when extract(year from x.fecha) <> extract(year from v_hoy) then ' (' || extract(year from x.fecha) || ')' else '' end, 'persona', x.persona,
          'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = x.vehiculo_id
                      and vp.vigente_desde <= x.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= x.fecha) limit 1),
          'concepto', x.concepto_codigo, 'medio', x.caja, 'cantidad', x.cantidad, 'importe', x.importe, 'moneda', x.moneda, 'anulado', x.anulado, 'anula', x.anula)
          order by x.concepto, x.concepto_codigo, x.fecha, x.serie, x.numero, x.n)
        from (select * from f order by concepto, concepto_codigo, fecha, serie, numero, n
              limit p_por_pagina offset (p_pagina - 1)::bigint * p_por_pagina) x), '[]'))
  into v_res
  from (select count(*) as lineas, count(*) filter (where anulado) as anuladas,
               coalesce(sum(importe) filter (where not anulado and moneda = 'BOB'), 0) as bs,
               coalesce(sum(importe) filter (where not anulado and moneda = 'USD'), 0) as usd
        from f) t;
  return v_res;
end $$;
revoke execute on function public.informe_movimientos(text, date, date, text, text, int, int) from public, anon;
grant execute on function public.informe_movimientos(text, date, date, text, text, int, int) to authenticated;

-- Venta: el precio es el importe de la línea; el costo (siempre en Bs) es lo que salió del inventario. La diferencia solo se saca en Bs.
create function public.informe_ventas_materiales(p_desde date, p_hasta date, p_articulo text default null, p_pagina int default 1,
  p_por_pagina int default 1000) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS'); -- los que ven el costo en /materiales
  perform app.informe_exigir(p_desde, p_hasta, p_pagina, p_por_pagina);
  v_hoy := app.hoy(v_org);
  with v as materialized (
    -- La anulación de una venta tiene su propio movimiento de inventario, con cantidad y costo al revés.
    select m.operacion_id as id, m.n, o.fecha, o.serie, o.numero, o.moneda, k.codigo, k.nombre, coalesce(d.beneficiario, p.nombre) as persona,
           -m.cantidad as cantidad, case when r.id is null then l.importe else -l.importe end as venta, -m.valor as costo,
           exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = o.id and a.fecha <= p_hasta) as anulado,
           case when r.id is not null then app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) end as anula
    from app.operacion o
    left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
    join app.inventario_movimiento m on m.org_id = o.org_id and m.operacion_id = o.id and m.clase = case when r.id is null then 'venta' else 'anulacion' end
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = m.n
    join app.existencia e on e.org_id = m.org_id and e.id = m.existencia_id
    join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
    left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = coalesce(o.revierte_a, o.id)
    left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
    where o.org_id = v_org and o.sentido = 'entrada' and o.fecha between p_desde and p_hasta and not (r.id is not null and r.fecha >= p_desde)
  ), f as materialized (
    select * from v x where p_articulo is null or x.codigo = p_articulo
  )
  select jsonb_build_object(
    'lineas', t.lineas, 'anuladas', t.anuladas, 'cantidad', t.cantidad, 'bs', t.bs, 'usd', t.usd, 'costo', t.costo, 'diferencia', t.diferencia,
    'grupos', coalesce((select jsonb_agg(to_jsonb(g) order by g.nombre, g.codigo) from (
        select codigo, nombre, coalesce(sum(cantidad) filter (where not anulado), 0) as cantidad,
               coalesce(sum(venta) filter (where not anulado and moneda = 'BOB'), 0) as bs,
               coalesce(sum(venta) filter (where not anulado and moneda = 'USD'), 0) as usd,
               coalesce(sum(costo) filter (where not anulado), 0) as costo,
               coalesce(sum(venta - costo) filter (where not anulado and moneda = 'BOB'), 0) as diferencia
        from f group by 1, 2) g), '[]'),
    'articulos', coalesce((select jsonb_agg(jsonb_build_object('codigo', x.codigo, 'nombre', x.nombre) order by x.nombre, x.codigo)
        from (select distinct codigo, nombre from v) x), '[]'),
    'filas', coalesce((select jsonb_agg(jsonb_build_object(
          'id', x.id, 'n', x.n, 'fecha', x.fecha, 'recibo', x.serie || ' ' || lpad(x.numero::text, 6, '0') || case when extract(year from x.fecha) <> extract(year from v_hoy) then ' (' || extract(year from x.fecha) || ')' else '' end, 'persona', x.persona,
          'articulo', x.codigo, 'cantidad', x.cantidad, 'venta', x.venta, 'moneda', x.moneda, 'costo', x.costo,
          'diferencia', case when x.moneda = 'BOB' then x.venta - x.costo end, 'anulado', x.anulado, 'anula', x.anula)
          order by x.nombre, x.codigo, x.fecha, x.serie, x.numero, x.n)
        from (select * from f order by nombre, codigo, fecha, serie, numero, n
              limit p_por_pagina offset (p_pagina - 1)::bigint * p_por_pagina) x), '[]'))
  into v_res
  from (select count(*) as lineas, count(*) filter (where anulado) as anuladas,
               coalesce(sum(cantidad) filter (where not anulado), 0) as cantidad,
               coalesce(sum(venta) filter (where not anulado and moneda = 'BOB'), 0) as bs,
               coalesce(sum(venta) filter (where not anulado and moneda = 'USD'), 0) as usd,
               coalesce(sum(costo) filter (where not anulado), 0) as costo,
               coalesce(sum(venta - costo) filter (where not anulado and moneda = 'BOB'), 0) as diferencia
        from f) t;
  return v_res;
end $$;
revoke execute on function public.informe_ventas_materiales(date, date, text, int, int) from public, anon;
grant execute on function public.informe_ventas_materiales(date, date, text, int, int) to authenticated;

notify pgrst, 'reload schema';
