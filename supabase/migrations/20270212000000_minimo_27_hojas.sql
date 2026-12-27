-- Regla nueva (kardex de socio): si el vehículo se registró después del medio semestre (1-julio de la gestión),
-- el mínimo de hojas de ruta de esa gestión es 27. Si le faltan 12 o más hojas para las 52, completa las 52; si no, 48.
-- Solo aplica a hojas de ruta (app.faltante_hojas_a).
do $$
declare
  v_def text := pg_get_functiondef('app.faltante_hojas_a(uuid, uuid, int, int, date, date)'::regprocedure);
  v_viejo text := $q$cross join lateral (select case when b.base = 0 then v_cero else v_min end as minimo) m$q$;
  v_nuevo text := $q$cross join lateral (select case
        when (select (v.created_at at time zone o.zona_horaria)::date
                from app.vehiculo v join app.org o on o.id = v.org_id
               where v.org_id = p_org and v.id = p_vehiculo) > make_date(p_gestion, 7, 1) then 27
        when (52 - b.base) >= 12 then v_cero
        else v_min
      end as minimo) m$q$;
begin
  if (length(v_def) - length(replace(v_def, v_viejo, ''))) <> length(v_viejo) then
    raise exception 'faltante_hojas_a cambió: revisar esta migración';
  end if;
  execute replace(v_def, v_viejo, v_nuevo);
end $$;
