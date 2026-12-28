create function public.materiales_ventas_por_periodo(p_desde date, p_hasta date)
returns table (articulo text, nombre text, fecha date, beneficiario text, cantidad integer, valor numeric, operacion_id uuid)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_desde is null or p_hasta is null then
    raise exception 'indica el período' using errcode = 'P0001';
  end if;
  if p_desde > p_hasta then
    raise exception 'la fecha inicial no puede ser posterior a la final' using errcode = 'P0001';
  end if;
  return query
  select k.codigo, k.nombre,
         coalesce(o.fecha, (m.created_at at time zone 'America/La_Paz')::date),
         d.beneficiario,
         m.cantidad, m.valor, m.operacion_id
  from app.inventario_movimiento m
  join app.existencia e on e.org_id = m.org_id and e.id = m.existencia_id
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  left join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
  left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  where m.org_id = v_org and m.clase = 'venta'
    and coalesce(o.fecha, (m.created_at at time zone 'America/La_Paz')::date) between p_desde and p_hasta
  order by k.nombre, coalesce(o.fecha, (m.created_at at time zone 'America/La_Paz')::date), m.created_at;
end $$;

revoke execute on function public.materiales_ventas_por_periodo(date, date) from public, anon;
grant execute on function public.materiales_ventas_por_periodo(date, date) to authenticated;