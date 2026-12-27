-- Un vehículo nuevo (creado después del fin de la gestión, sin placa ni titularidad previa ni reutilización de placa) queda exento
-- aunque la organización sea nueva: antes, la comprobación de la organización nueva marcaba sin_datos antes de llegar a la del vehículo.
create or replace function app.faltante_hojas_a(p_org uuid, p_vehiculo uuid, p_gestion int, p_extra int default 0, p_corte date default null, p_limite date default null)
returns table (estado text, base int, nivelado int, minimo int, faltante int, exento boolean, previas int, tarde int, motivo text)
language plpgsql stable set search_path = ''
as $$
declare
  v_prev app.hoja_previa;
  v_ini date := app.inicio_gestion(p_org, p_gestion);
  v_min int;
  v_cero int;
begin
  select * into v_prev from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion;
  select coalesce(max(pg.minimo_hojas), 48), coalesce(max(pg.minimo_hojas_cero), 52) into v_min, v_cero
  from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = p_org and g.anio = p_gestion;
  if v_prev.exento then
    return query select 'al_dia', 0, 0, 0, 0, true, 0, 0, v_prev.motivo;
    return;
  end if;
  if v_prev.vehiculo_id is null then
    -- Vehículo nuevo: creado después del fin de la gestión, sin placa/titularidad previa ni reutilización de placa.
    if (select (v.created_at at time zone o.zona_horaria)::date from app.vehiculo v join app.org o on o.id = v.org_id
        where v.org_id = p_org and v.id = p_vehiculo) > v_ini + 363 then
      if not (exists (select 1 from app.vehiculo_placa x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.titularidad x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.vehiculo_placa mp join app.vehiculo_placa vp on vp.org_id = mp.org_id and vp.placa = mp.placa and vp.vehiculo_id <> mp.vehiculo_id
                 where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo and vp.vigente_desde <= v_ini + 363
                   and (vp.vigente_hasta is null or vp.vigente_hasta >= v_ini))) then
        return query select 'al_dia', 0, 0, 0, 0, true, 0, 0, 'El vehículo se registró después de terminar la gestión'::text;
        return;
      end if;
      return query select 'sin_datos', 0, 0, 0, 0, false, 0, 0, null::text;
      return;
    end if;
    -- Organización nueva: sin datos de la gestión.
    if (select (o.created_at at time zone o.zona_horaria)::date from app.org o where o.id = p_org) > v_ini then
      return query select 'sin_datos', 0, 0, 0, 0, false, 0, 0, null::text;
      return;
    end if;
  end if;
  return query
  select case when x.faltante > 0 then 'falta' else 'al_dia' end, x.base, x.nivelado, x.minimo, x.faltante, false, coalesce(v_prev.hojas, 0), x.tarde, null::text
  from (select b.base, n.nivelado, n.tarde, m.minimo, greatest(0, m.minimo - b.base - n.nivelado) as faltante
        from (select coalesce(v_prev.hojas, 0) + p_extra
                     + (select count(*)::int from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
                        where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulada_por is null
                          and (p_corte is null or o.fecha <= p_corte)) as base) b
        cross join (select coalesce(sum(c.cantidad) filter (where p_limite is null or o.fecha <= p_limite), 0)::int as nivelado,
                           coalesce(sum(c.cantidad) filter (where p_limite is not null and o.fecha > p_limite), 0)::int as tarde
                    from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
                    where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.tipo = 'nivelacion' and c.anulada_por is null
                      and (p_corte is null or o.fecha <= p_corte)) n
        cross join lateral (select case when b.base = 0 then v_cero else v_min end as minimo) m) x;
end $$;
revoke execute on function app.faltante_hojas_a(uuid, uuid, int, int, date, date) from public, anon, authenticated;