-- Agrega el rango de semanas a cada nivelación del reporte "Nivelaciones por periodos".
CREATE OR REPLACE FUNCTION public.reporte_nivelaciones(p_desde date DEFAULT NULL::date, p_hasta date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_result jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 31);
  with f as (
    select o.id as operacion_id, o.fecha, o.created_at, app.recibo_texto(o.serie, o.numero) as recibo,
           o.vehiculo_id, p.nombre as titular, l.cantidad,
           case when o.moneda = 'BOB' then l.importe else 0 end as bs,
           case when o.moneda = 'USD' then l.importe else 0 end as usd,
           (a.id is not null and a.fecha <= v_p[2]) as anulado
    from app.operacion o
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
    left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
    where o.org_id = v_org and o.sentido = 'entrada' and o.fecha between v_p[1] and v_p[2]
      and k.nombre ilike 'Nivelación%'
  ),
  w as (
    select kc.operacion_id,
           min(kc.gestion) as gestion,
           min(kc.semana) as min_sem,
           max(kc.semana) as max_sem,
           count(*) as cnt,
           count(distinct kc.semana) as dist
    from app.kardex_cobro kc
    where kc.org_id = v_org
    group by kc.operacion_id
  ),
  g as (
    select f.fecha, f.created_at, f.recibo, v.codigo as vehiculo,
      (select placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = f.vehiculo_id and vp.vigente_desde <= f.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= f.fecha) order by vp.vigente_desde desc limit 1) as placa,
      f.titular, f.cantidad, f.bs, f.usd, f.anulado,
      case
        when w.min_sem is null then case when w.gestion is not null then 'Gestión ' || w.gestion::text else '' end
        when w.min_sem = w.max_sem then w.min_sem::text || ' (' || w.gestion::text || ')'
        else w.min_sem::text || ' a ' || w.max_sem::text || ' (' || w.gestion::text || ')'
      end as semanas
    from f
    left join app.vehiculo v on v.org_id = v_org and v.id = f.vehiculo_id
    left join w on w.operacion_id = f.operacion_id
  )
  select jsonb_build_object('desde', v_p[1], 'hasta', v_p[2],
    'filas', coalesce((select jsonb_agg(jsonb_build_object(
      'fecha', g.fecha, 'recibo', g.recibo, 'vehiculo', g.vehiculo, 'placa', g.placa,
      'titular', g.titular, 'cantidad', g.cantidad, 'bs', g.bs, 'usd', g.usd, 'anulado', g.anulado,
      'semanas', g.semanas
    ) order by g.fecha, g.created_at, g.recibo) from g), '[]'::jsonb),
    'total', jsonb_build_object('cantidad', coalesce((select sum(g.cantidad) from g where not g.anulado),0), 'bs', coalesce((select sum(g.bs) from g where not g.anulado),0), 'usd', coalesce((select sum(g.usd) from g where not g.anulado),0))
  ) into v_result from g limit 1;
  if v_result is null then
    v_result := jsonb_build_object('desde', v_p[1], 'hasta', v_p[2], 'filas', '[]'::jsonb, 'total', jsonb_build_object('cantidad',0,'bs',0,'usd',0));
  end if;
  return v_result;
end $function$;
