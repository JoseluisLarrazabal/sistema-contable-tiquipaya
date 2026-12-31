-- CEO, 31-dic (punto 2): fuera de hoja de ruta la categoría la pone el sistema, también al cambiar la modalidad de un vehículo.
-- Si la categoría de la modalidad nueva todavía no existe, queda la que tenía y se asigna después desde la ficha.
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
  -- Las mismas categorías que pone el alta (src/lib/socios-entrada.ts).
  if p_linea_id is null then
    with nueva as (
      select x.id as vehiculo_id, x.linea_id as anterior, l.id as linea_id
      from app.vehiculo x
      join app.linea l on l.org_id = x.org_id and l.codigo = case p_modalidad
        when ''camioneta'' then ''CAMIONETAS'' when ''radio_movil'' then ''RADIOMOVIL'' when ''volqueta'' then ''VOLQUETAS'' end
      where x.id = p_id and x.org_id = v_org and x.modalidad <> p_modalidad and x.linea_id is distinct from l.id),
    historia as (
      insert into app.vehiculo_categoria (org_id, vehiculo_id, linea_anterior_id, linea_id, desde, motivo)
      select v_org, n.vehiculo_id, n.anterior, n.linea_id, app.hoy(v_org), ''Cambio de modalidad'' from nueva n)
    select n.linea_id into p_linea_id from nueva n;
  end if;
  update app.vehiculo set');
end $do$;
