-- REP-05 «Nivelaciones por periodo» y el aviso de arqueo de la barra superior. Solo lectura, sin tablas nuevas.

-- Una fila por recibo de nivelación: la de hojas (uso 'nivelacion', por cantidad o semanas ya transcurridas) y la de una frecuencia
-- (su mismo concepto, por cantidad y sin semana). Las cajas, las fechas y las anulaciones se miran como en app.filas_ingresos, para que
-- cuadre con «Ingresos por documento»: la anulada dentro del periodo sale marcada y no suma; la de un recibo de antes sale en negativo.
create function public.reporte_nivelaciones(p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS'); -- los de reporte_ingresos
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  return (
    with f as (
      select o.fecha, o.created_at, app.recibo_texto(o.serie, o.numero) as recibo, pe.nombre as titular, c.nombre as concepto,
             (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = k.vehiculo_id
                and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha)
              order by vp.vigente_desde desc limit 1) as placa,
             k.gestiones, k.semanas, l.cantidad * s.signo as cantidad,
             case when o.moneda = 'BOB' then l.importe * s.signo else 0 end as bs,
             case when o.moneda = 'USD' then l.importe * s.signo else 0 end as usd,
             (a.id is not null and a.fecha <= v_p[2]) as anulado,
             case when r.id is not null then app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) end as anula
      from app.operacion o
      join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id and (ca.tipo = 'ingresos' or ca.tipo = 'banco' and o.serie <> 'AP')
      -- la anulación no tiene filas en el kardex: se miran las de su original
      cross join lateral (
        select (array_agg(x.vehiculo_id))[1] as vehiculo_id, jsonb_agg(distinct x.gestion) as gestiones,
               jsonb_agg(jsonb_build_object('gestion', x.gestion, 'semana', x.semana) order by x.gestion, x.semana)
                 filter (where x.semana is not null) as semanas
        from app.kardex_cobro x
        where x.org_id = o.org_id and x.operacion_id = coalesce(o.revierte_a, o.id)
          and (x.tipo = 'nivelacion' or x.semana is null and x.tipo <> 'frecuencia_anual')
        having count(*) > 0) k
      join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
      join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
      left join app.persona pe on pe.org_id = o.org_id and pe.id = o.persona_id
      left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
      left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
      cross join lateral (select case when o.revierte_a is null then 1 else -1 end as signo) s
      where o.org_id = v_org and o.sentido = 'entrada' and o.fecha between v_p[1] and v_p[2]
        and not (r.id is not null and r.fecha >= v_p[1]))
    select jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2],
      'filas', coalesce(jsonb_agg(jsonb_build_object('fecha', f.fecha, 'recibo', f.recibo, 'placa', f.placa, 'titular', f.titular,
          'concepto', f.concepto, 'gestiones', f.gestiones, 'semanas', f.semanas, 'cantidad', f.cantidad, 'bs', f.bs, 'usd', f.usd,
          'anulado', f.anulado, 'anula', f.anula) order by f.fecha, f.created_at, f.recibo), '[]'::jsonb),
      'total', jsonb_build_object('cantidad', coalesce(sum(f.cantidad) filter (where not f.anulado), 0),
          'bs', coalesce(sum(f.bs) filter (where not f.anulado), 0), 'usd', coalesce(sum(f.usd) filter (where not f.anulado), 0)))
    from f);
end $$;
revoke execute on function public.reporte_nivelaciones(date, date) from public, anon;
grant execute on function public.reporte_nivelaciones(date, date) to authenticated;

-- La campana: las cajas que quien llama puede contar (cajas_arqueo), con movimientos hoy y sin un arqueo cerrado del día de hoy.
-- El conteo de un precierre lleva la fecha en que se contó: el día contado es el del precierre.
create function public.cajas_sin_arqueo() returns table (id uuid, nombre text, moneda text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC'); -- los que cuentan (registrar_conteo)
  v_hoy := app.hoy(v_org);
  return query
  select k.id, k.nombre, k.moneda from public.cajas_arqueo() k
  -- El pase a banco que deja el cierre lleva la fecha del día siguiente: ni él ni su anulación son movimiento de quien cobra (como en resumen_dia).
  where exists (select 1 from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
                left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
                where m.org_id = v_org and m.caja_id = k.id and m.fecha = v_hoy and coalesce(o.origen, r.origen) is distinct from 'cierre_pase')
    and not exists (select 1 from app.arqueo a join app.arqueo_conteo c on c.org_id = a.org_id and c.id = a.conteo_id
                    left join app.precierre p on p.org_id = c.org_id and p.id = c.precierre_id
                    where a.org_id = v_org and a.caja_id = k.id and coalesce(p.fecha, c.fecha) = v_hoy
                      -- reabierto el día, ese conteo ya no sirve
                      and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'reapertura'))
  order by k.nombre;
end $$;
revoke execute on function public.cajas_sin_arqueo() from public, anon;
grant execute on function public.cajas_sin_arqueo() to authenticated;
