-- Compras de materiales por periodo (CTO, 31-dic): una fila por artículo comprado, con las reglas del informe de ventas (20270208500000):
-- totales de todo el periodo, la anulada en el periodo no suma y la anulación de una compra anterior a p_desde sale en negativo en su fecha.
-- Sale de los movimientos de inventario de clase 'compra': al contado cuelgan de una operación (se anula con otra operación) y por pagar, de un
-- asiento (se anula con su reversión). Existencia inicial, ajustes, valor y ventas son de otra clase. Solo bolivianos.
create function public.informe_compras_materiales(p_desde date, p_hasta date, p_articulo text default null, p_pagina int default 1,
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
  with c as materialized (
    select coalesce(o.id, a.id) as id, m.orden, coalesce(o.fecha, a.fecha) as fecha, m.cantidad, m.valor, k.codigo, k.nombre,
           case when o.id is not null then 'contado' else 'credito' end as forma,
           case when o.id is not null then app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) else coalesce(d.codigo, 'asiento ' || a.numero) end as doc,
           case when o.id is not null then o.numero_externo else d.respaldo end as respaldo, p.nombre as proveedor,
           coalesce(r.id, ra.id) as anulacion, coalesce(r.fecha, ra.fecha) as anulada_el,
           case when r.id is not null then app.recibo_ref(r.serie, r.numero, r.fecha, v_hoy) else 'asiento ' || ra.numero end as doc_anulacion
    from app.inventario_movimiento m
    join app.existencia e on e.org_id = m.org_id and e.id = m.existencia_id
    join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
    left join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
    left join app.operacion r on r.org_id = o.org_id and r.revierte_a = o.id
    left join app.asiento a on a.org_id = m.org_id and a.id = m.asiento_id
    left join app.asiento ra on ra.org_id = a.org_id and ra.revierte_a = a.id
    left join app.obligacion_movimiento om on om.org_id = a.org_id and om.asiento_id = a.id and om.clase = 'origen'
    left join app.obligacion d on d.org_id = om.org_id and d.id = om.obligacion_id
    left join app.persona p on p.org_id = m.org_id and p.id = coalesce(o.persona_id, d.persona_id)
    where m.org_id = v_org and m.clase = 'compra'
  ), v as materialized (
    select id, orden, fecha, codigo, nombre, forma, doc, respaldo, proveedor, cantidad, valor as costo,
           coalesce(anulada_el <= p_hasta, false) as anulado, null::text as anula
    from c where fecha between p_desde and p_hasta
    union all
    select anulacion, orden, anulada_el, codigo, nombre, forma, doc_anulacion, respaldo, proveedor, -cantidad, -valor, false, doc
    from c where fecha < p_desde and anulada_el between p_desde and p_hasta
  ), f as materialized (
    select * from v x where p_articulo is null or x.codigo = p_articulo
  )
  select jsonb_build_object(
    'lineas', t.lineas, 'anuladas', t.anuladas, 'cantidad', t.cantidad, 'bs', t.bs,
    'grupos', coalesce((select jsonb_agg(to_jsonb(g) order by g.nombre, g.codigo) from (
        select codigo, nombre, coalesce(sum(cantidad) filter (where not anulado), 0) as cantidad,
               coalesce(sum(costo) filter (where not anulado), 0) as bs
        from f group by 1, 2) g), '[]'),
    'articulos', coalesce((select jsonb_agg(jsonb_build_object('codigo', x.codigo, 'nombre', x.nombre) order by x.nombre, x.codigo)
        from (select distinct codigo, nombre from v) x), '[]'),
    'filas', coalesce((select jsonb_agg(jsonb_build_object(
          'id', x.id, 'n', x.orden, 'fecha', x.fecha, 'recibo', x.doc, 'persona', x.proveedor, 'respaldo', x.respaldo, 'forma', x.forma,
          'articulo', x.codigo, 'cantidad', x.cantidad, 'unitario', round(x.costo / x.cantidad, 2), 'costo', x.costo, -- el que manda es el total
          'anulado', x.anulado, 'anula', x.anula)
          order by x.nombre, x.codigo, x.fecha, x.orden)
        from (select * from f order by nombre, codigo, fecha, orden
              limit p_por_pagina offset (p_pagina - 1)::bigint * p_por_pagina) x), '[]'))
  into v_res
  from (select count(*) as lineas, count(*) filter (where anulado) as anuladas,
               coalesce(sum(cantidad) filter (where not anulado), 0) as cantidad,
               coalesce(sum(costo) filter (where not anulado), 0) as bs
        from f) t;
  return v_res;
end $$;
revoke execute on function public.informe_compras_materiales(date, date, text, int, int) from public, anon;
grant execute on function public.informe_compras_materiales(date, date, text, int, int) to authenticated;

notify pgrst, 'reload schema';
