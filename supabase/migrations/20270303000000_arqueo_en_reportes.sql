-- Arqueo en Reportes (pedido de Anett): los conteos de una caja de efectivo en un periodo y los nombres para las firmas.
-- Solo lectura y para quien entra a Reportes. public.arqueos_anteriores no sirve aquí: trae los últimos 100 sin mirar fechas,
-- y de un periodo viejo diría «no se contó». El dinero del reporte sigue saliendo de public.reporte_caja.
create function public.arqueos_periodo(p_caja uuid, p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_delegados int;
  v_delegado text;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 31);
  if not exists (select 1 from app.caja k where k.org_id = v_org and k.id = p_caja and k.tipo <> 'banco') then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  select count(*), min(app.nombre_de(r.org_id, r.user_id)) into v_delegados, v_delegado
  from app.caja_usuario x join app.usuario_rol r on r.org_id = x.org_id and r.user_id = x.user_id
  where x.org_id = v_org and x.caja_id = p_caja and r.activo and r.rol = 'VEN';
  return jsonb_build_object(
    'del_delegado', v_delegados > 0,
    -- El mismo criterio que app.arqueo_conteo_json, para firmar aunque no haya conteos.
    'supervisor_nombre', case when v_delegados = 0 then (select x.delegado_supervisor from app.cierre_config x where x.org_id = v_org)
                              when v_delegados = 1 then v_delegado end,
    'conteos', coalesce((select jsonb_agg(app.arqueo_conteo_json(v_org, c.id) order by c.n) from app.arqueo_conteo c
                         where c.org_id = v_org and c.caja_id = p_caja and c.fecha between v_p[1] and v_p[2]), '[]'::jsonb));
end $$;
revoke execute on function public.arqueos_periodo(uuid, date, date) from public, anon;
grant execute on function public.arqueos_periodo(uuid, date, date) to authenticated;
