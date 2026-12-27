-- SIS: otros ingresos por período (mes a mes) para exportar PDF y listar por cuenta.
create function public.ingresos_por_periodo(p_desde date, p_hasta date)
returns table (operacion_id uuid, serie text, numero bigint, pagador text, placa text, concepto text, total numeric, anulado boolean, created_at timestamptz, moneda text, fecha date, cantidad numeric)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  if p_desde is null or p_hasta is null then
    raise exception 'indica el período' using errcode = 'P0001';
  end if;
  if p_desde > p_hasta then
    raise exception 'la fecha inicial no puede ser posterior a la final' using errcode = 'P0001';
  end if;
  return query
  select o.id, o.serie, o.numero, d.beneficiario,
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
            and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
         k.nombre, o.total,
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id), o.created_at, o.moneda, o.fecha, l.cantidad
  from app.operacion o
  join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where o.org_id = v_org and o.sentido = 'entrada' and o.serie not in ('HR', 'AH', 'EG') and o.revierte_a is null
    and o.fecha between p_desde and p_hasta and (v_rol in ('ADM', 'CON') or o.creado_por = auth.uid())
  order by o.fecha desc, o.created_at desc, o.numero desc
  limit 500;
end $$;

revoke execute on function public.ingresos_por_periodo(date, date) from public, anon;
grant execute on function public.ingresos_por_periodo(date, date) to authenticated;
