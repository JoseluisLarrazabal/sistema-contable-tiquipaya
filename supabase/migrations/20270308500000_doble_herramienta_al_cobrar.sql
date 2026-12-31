-- CEO y CTO, 31-dic: al buscar y al cobrar se avisa si el vehículo es la doble herramienta del propietario, y Cobrar muestra todos los
-- vehículos de su titular. Es el mismo dato de la ficha (vehiculo.es_doble); no se deduce nada.
-- La búsqueda gana una columna (la web publicada la ignora). SEC no la recibe: no cobra ni ve fichas.
do $do$
declare
  v text := pg_get_functiondef('public.buscar_socios(text)'::regprocedure);
  r record;
begin
  for r in select * from (values
    ('bloqueado boolean)', 'bloqueado boolean, es_doble boolean)'),
    (E'b.anulado_at is null) end\n  from uno u', E'b.anulado_at is null) end,\n    case when v_rol <> ''SEC'' then ve.es_doble end\n  from uno u')
  ) as t(antes, despues) loop
    if position(r.antes in v) = 0 then
      raise exception 'buscar_socios cambió: revisar «%»', r.antes;
    end if;
    v := replace(v, r.antes, r.despues);
  end loop;
  drop function public.buscar_socios(text);
  execute v;
  revoke all on function public.buscar_socios(text) from public, anon;
  grant execute on function public.buscar_socios(text) to authenticated;

  -- El cobro dice si el vehículo es doble y trae, en la misma lectura, los vehículos en servicio de su titular (el último que tuvo, como la
  -- búsqueda). Siempre los de hoy, también con un recibo del talonario.
  v := pg_get_functiondef('public.cobro_vehiculo(uuid)'::regprocedure);
  for r in select * from (values
    ('''modalidad'', v_veh.modalidad, ''baja''', '''modalidad'', v_veh.modalidad, ''es_doble'', v_veh.es_doble, ''baja'''),
    ('''semanas'', ''[]''::jsonb);', $nuevo$'semanas', '[]'::jsonb);
  v_res := v_res || jsonb_build_object('suyos', (
    select coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', v.id, 'vehiculo_codigo', v.codigo, 'modalidad', v.modalidad, 'linea', l.nombre,
             'nro_movil', v.nro_movil, 'es_doble', v.es_doble,
             'placa_actual', (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = v.id order by vp.vigente_desde desc limit 1))
           order by v.es_doble, v.codigo), '[]'::jsonb)
    from app.titularidad t
    join app.vehiculo v on v.org_id = t.org_id and v.id = t.vehiculo_id and v.baja_fecha is null
    left join app.linea l on l.org_id = v.org_id and l.id = v.linea_id
    where t.org_id = v_org and t.vigente_hasta is null
      and t.persona_id = (select x.persona_id from app.titularidad x where x.org_id = v_org and x.vehiculo_id = v_veh.id order by x.vigente_desde desc limit 1)));$nuevo$)
  ) as t(antes, despues) loop
    if position(r.antes in v) = 0 then
      raise exception 'cobro_vehiculo cambió: revisar «%»', r.antes;
    end if;
    v := replace(v, r.antes, r.despues);
  end loop;
  execute v;
end $do$;
