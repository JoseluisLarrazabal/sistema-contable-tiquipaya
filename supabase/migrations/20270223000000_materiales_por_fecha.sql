-- QA del 28-dic, parte E: el stock de materiales de fecha a fecha y el reporte de varias cajas. Parámetros nuevos con default: la web publicada
-- sigue llamando como antes.

create function pg_temp.parchar_fecha(p_f regprocedure, variadic p_pares text[]) returns text language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  i int;
begin
  for i in 1 .. array_length(p_pares, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p_pares[i], ''))) / length(p_pares[i]) <> 1 then
      raise exception '% cambió: revisar la migración de materiales por fecha («%»)', p_f, p_pares[i];
    end if;
    v_def := replace(v_def, p_pares[i], p_pares[i + 1]);
  end loop;
  return v_def;
end $$;

-- ---------------------------------------------------------------- stock de fecha a fecha
-- La fecha de un movimiento es la de su operación o su asiento. Lo registrado y anulado dentro del rango no suma en entradas ni salidas; anular en el
-- rango algo anterior sí: lo que vuelve es una entrada y lo que se devuelve, una salida. Siempre: inicial + entró - salió = final.
create function public.materiales_periodo(p_desde date default null, p_hasta date default null)
returns table (codigo text, nombre text, activo boolean, unidad text, inicial int, inicial_valor numeric, entro int, entro_valor numeric,
               salio int, salio_valor numeric, final int, final_valor numeric)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 2147483647); -- sin tope de días
  return query
  with m as (
    select x.id, x.existencia_id, x.cantidad, x.valor, x.operacion_id, x.asiento_id, x.n, coalesce(o.fecha, a.fecha) as fecha,
           o.revierte_a as op_anulada, a.revierte_a as asiento_anulado
    from app.inventario_movimiento x
    left join app.operacion o on o.org_id = x.org_id and o.id = x.operacion_id
    left join app.asiento a on a.org_id = x.org_id and a.id = x.asiento_id
    where x.org_id = v_org),
  par as (
    select r.id as anulacion, r.fecha as anulado_el, y.id as original, y.fecha
    from m r join m y on y.existencia_id = r.existencia_id and y.operacion_id = r.op_anulada and y.n = r.n
    union all
    select r.id, r.fecha, y.id, y.fecha
    from m r join m y on y.existencia_id = r.existencia_id and y.asiento_id = r.asiento_anulado),
  fuera as (
    select u.id from par p cross join lateral (values (p.anulacion), (p.original)) u (id) where p.fecha >= v_p[1] and p.anulado_el <= v_p[2]),
  s as (
    select m.existencia_id,
           coalesce(sum(m.cantidad) filter (where m.fecha < v_p[1]), 0) as q0,
           coalesce(sum(m.valor) filter (where m.fecha < v_p[1]), 0) as v0,
           coalesce(sum(m.cantidad) filter (where d.entra), 0) as qe,
           coalesce(sum(m.valor) filter (where d.entra), 0) as ve,
           coalesce(-sum(m.cantidad) filter (where not d.entra), 0) as qs,
           coalesce(-sum(m.valor) filter (where not d.entra), 0) as vs,
           coalesce(sum(m.cantidad), 0) as q1,
           coalesce(sum(m.valor), 0) as v1
    from m
    -- sin unidades (ajuste de valor), manda el signo del valor; d es null para lo que no es un movimiento del rango
    cross join lateral (select case when m.fecha >= v_p[1] and m.id not in (select f.id from fuera f)
                                    then m.cantidad > 0 or m.cantidad = 0 and m.valor > 0 end as entra) d
    where m.fecha <= v_p[2]
    group by m.existencia_id)
  select k.codigo, k.nombre, k.activo, e.unidad,
         coalesce(s.q0, 0)::int, coalesce(s.v0, 0), coalesce(s.qe, 0)::int, coalesce(s.ve, 0),
         coalesce(s.qs, 0)::int, coalesce(s.vs, 0), coalesce(s.q1, 0)::int, coalesce(s.v1, 0)
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  left join s on s.existencia_id = e.id
  where e.org_id = v_org
  order by k.nombre;
end $$;
revoke all on function public.materiales_periodo(date, date) from public, anon;
grant execute on function public.materiales_periodo(date, date) to authenticated;

-- ---------------------------------------------------------------- movimientos de un artículo, por el mismo rango
do $m$
declare
  v_def text := pg_temp.parchar_fecha('public.inventario_movimientos(text)',
    'inventario_movimientos(p_articulo text)', 'inventario_movimientos(p_articulo text, p_desde date DEFAULT NULL::date, p_hasta date DEFAULT NULL::date)',
    'where m.org_id = v_org and k.codigo = p_articulo', $w$where m.org_id = v_org and k.codigo = p_articulo
    and coalesce(o.fecha, a.fecha) between coalesce(p_desde, '-infinity') and coalesce(p_hasta, 'infinity')$w$);
begin
  drop function public.inventario_movimientos(text);
  execute v_def;
end $m$;
revoke all on function public.inventario_movimientos(text, date, date) from public, anon;
grant execute on function public.inventario_movimientos(text, date, date) to authenticated;

-- ---------------------------------------------------------------- reportes de varias cajas
-- p_caja admite varios códigos separados por coma (un código no lleva comas: caja_codigo_check).
do $m$
begin
  execute pg_temp.parchar_fecha('app.filas_ingresos(uuid, date, date)',
    $a$ca.codigo = coalesce(nullif(current_setting('app.reporte_caja', true), ''), ca.codigo)$a$,
    $b$ca.codigo = any (coalesce(string_to_array(nullif(current_setting('app.reporte_caja', true), ''), ','), array[ca.codigo]))$b$);
end $m$;

-- Cada caja dice además con quién fueron sus entregas: así un reporte de algunas cajas descuenta solo lo movido entre ellas.
do $m$
begin
  execute pg_temp.parchar_fecha('public.reporte_caja(text, date, date)',
    'from m group by m.caja_id)', $b$from m group by m.caja_id),
    par as (select x.caja_id, x.con, coalesce(sum(x.delta) filter (where x.base > 0), 0) as recibidas,
                   -coalesce(sum(x.delta) filter (where x.base < 0), 0) as hechas
            from (select m.caja_id, m.base, m.delta, z.codigo as con from m
                  join k z on z.id = case when m.caja_id = m.origen_id then m.caja_destino_id else m.origen_id end
                  where m.entrega and not m.anulado and m.anula is null) x
            group by x.caja_id, x.con)$b$,
    $a$'entregas_hechas', coalesce(t.hechas, 0),$a$, $b$'entregas_hechas', coalesce(t.hechas, 0),
          'entregas', coalesce((select jsonb_agg(jsonb_build_object('caja', p.con, 'recibidas', p.recibidas, 'hechas', p.hechas) order by p.con)
                                from par p where p.caja_id = k.id), '[]'::jsonb),$b$);
end $m$;

drop function pg_temp.parchar_fecha(regprocedure, text[]);
