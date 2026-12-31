-- CEO, 31-dic (punto 2): fuera de hoja de ruta la categoría la pone el sistema, también al cambiar la modalidad de un vehículo. Al volver a hoja
-- de ruta recupera la última de hoja de ruta que tuvo según su historial. Si la que toca no existe (o nunca tuvo), queda la que tenía y se
-- asigna desde la ficha. A un vehículo de baja no se le toca.
do $do$
declare
  v text := pg_get_functiondef('public.guardar_vehiculo(uuid,text,uuid,text,integer,text,boolean,text,text)'::regprocedure);
  v_antes text := '  perform app.fijar_contexto_auditoria(null);
  update app.vehiculo set';
begin
  if position(v_antes in v) = 0 then
    raise exception 'guardar_vehiculo cambió: revisar';
  end if;
  execute replace(v, v_antes, '  perform app.fijar_contexto_auditoria(null);
  -- Las mismas categorías por modalidad que pone el alta (src/lib/socios-entrada.ts); las demás son de hoja de ruta.
  if p_linea_id is null then
    with x as (
      select y.id, y.linea_id, a.codigo from app.vehiculo y left join app.linea a on a.org_id = y.org_id and a.id = y.linea_id
      where y.id = p_id and y.org_id = v_org and y.modalidad <> p_modalidad and y.baja_fecha is null),
    nueva as (
      select x.id as vehiculo_id, x.linea_id as anterior, l.id as linea_id
      from x
      cross join lateral (
        select m.id from app.linea m where m.org_id = v_org and m.codigo = case p_modalidad
          when ''camioneta'' then ''CAMIONETAS'' when ''radio_movil'' then ''RADIOMOVIL'' when ''volqueta'' then ''VOLQUETAS'' end
        union all
        (select c.id
         from app.vehiculo_categoria h
         cross join lateral (values (h.linea_id, 1), (h.linea_anterior_id, 2)) t (id, n)
         join app.linea c on c.org_id = h.org_id and c.id = t.id and c.codigo not in (''CAMIONETAS'', ''RADIOMOVIL'', ''VOLQUETAS'')
         where p_modalidad = ''hoja_ruta'' and coalesce(x.codigo, ''CAMIONETAS'') in (''CAMIONETAS'', ''RADIOMOVIL'', ''VOLQUETAS'')
           and h.org_id = v_org and h.vehiculo_id = x.id
         order by h.desde desc, h.created_at desc, t.n limit 1)) l
      where l.id is distinct from x.linea_id),
    historia as (
      insert into app.vehiculo_categoria (org_id, vehiculo_id, linea_anterior_id, linea_id, desde, motivo)
      select v_org, n.vehiculo_id, n.anterior, n.linea_id, app.hoy(v_org), ''Cambio de modalidad'' from nueva n)
    select n.linea_id into p_linea_id from nueva n;
  end if;
  update app.vehiculo set');
end $do$;
