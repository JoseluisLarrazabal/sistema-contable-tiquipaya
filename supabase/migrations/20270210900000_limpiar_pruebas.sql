-- Borra de producción lo cargado al probar el sistema el 27 y el 28-dic-2026 (autorizado por el CTO el 28-dic). En cualquier otra base no hace nada.
-- Es la única vez que se borra: apaga las protecciones, borra exactamente lo inventariado y las vuelve a encender en la misma transacción.
-- Si hay una fila de más o de menos, se detiene y no cambia nada. Lo borrado queda copiado en la bitácora.
do $limpiar$
declare
  v_org constant uuid := 'fa43debd-70eb-4f39-8340-0942c2e6241b';
  v_personas constant uuid[] := '{22ab8b65-751c-4d87-b36d-25f562a8a199,f24b3019-bf73-4048-af75-477c93b97c84,6be23f20-bf39-46f1-8990-91c85e01c08b,0adb3824-9482-4fa8-be81-0e20c3fcf93f,bb0065ac-f2a8-40ed-8364-63a42473378a}';
  v_vehiculos constant uuid[] := '{4bcf9848-c647-43de-abab-32811f081f1d,a10df1eb-d4cd-4d5b-8da4-176b88338368,5aa3db76-4032-45b6-bb08-8557c0f6ea26,58b22ea9-3710-4e98-9fa5-e449b66d3807,a3b49fe5-95fa-4bec-9d71-53eaf23d04aa}';
  -- Datos de la lista real que las pruebas cambiaron.
  v_afiliacion constant uuid := '9250aa27-e442-4208-b35b-e781c232eb8a';
  v_vehiculo constant uuid := '8d5f2677-6b21-4844-8c20-79a38249294f';
  v_placa constant uuid := 'b447f832-f247-4499-b403-1badd1e6a489';
  v_titularidad constant uuid := 'c9436c55-b192-456a-aa6f-fa6bb44f3233';
  v_periodo constant uuid := 'a49922ee-28d7-4693-b031-1475d93f1d59';
  -- tabla, filas esperadas, condición; de la que apunta a la apuntada.
  v_borrar constant text[] := array[
    ['cierre_caja', '12', 'true'], ['arqueo', '12', 'true'], ['arqueo_ajuste_hecho', '2', 'true'], ['arqueo_ajuste', '2', 'true'],
    ['arqueo_conteo', '13', 'true'], ['precierre_fin', '2', 'true'], ['precierre_saldo', '12', 'true'], ['precierre', '2', 'true'],
    ['activo_fijo', '2', 'true'], ['obligacion_movimiento', '2', 'true'], ['obligacion_cuota', '15', 'true'], ['asiento_linea', '8', 'true'],
    ['asiento', '4', 'true'], ['obligacion', '2', 'true'], ['operacion_linea', '2', 'true'], ['operacion_detalle', '2', 'true'], ['operacion', '2', 'true'],
    ['ahorro_habitual', '2', 'x.persona_id = any ($2)'], ['afiliacion', '7', 'x.persona_id = any ($2) or x.id = $4'],
    ['titularidad', '5', 'x.vehiculo_id = any ($3)'], ['vehiculo_placa', '6', 'x.vehiculo_id = any ($3)'],
    ['vehiculo', '5', 'x.id = any ($3)'], ['persona', '5', 'x.id = any ($2)']];
  v_motivo constant text := 'Limpieza de los datos de prueba del 27 y 28-dic-2026, autorizada por el CTO';
  v_adm uuid;
  v_n int;
  t record;
begin
  if not exists (select 1 from app.org where id = v_org) then
    return;
  end if;
  select user_id into strict v_adm from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo; -- strict: exige una sola persona
  perform app.fijar_contexto_auditoria(v_motivo, v_adm);

  create temp table protecciones on commit drop as
    select c.relname, g.tgname, g.tgenabled from pg_trigger g join pg_class c on c.oid = g.tgrelid
    where c.relnamespace = 'app'::regnamespace and not g.tgisinternal and g.tgname in ('inmutable', 'no_borrar', 'historia')
      and c.relname in (select v_borrar[i][1] from generate_subscripts(v_borrar, 1) i);
  for t in select * from protecciones loop -- también impide que alguien registre algo mientras dura
    execute format('alter table app.%I disable trigger %I', t.relname, t.tgname);
  end loop;

  for i in 1 .. array_length(v_borrar, 1) loop
    -- Las tablas del libro no se auditan solas: se copian aquí a la bitácora.
    if not exists (select 1 from pg_trigger where tgrelid = format('app.%I', v_borrar[i][1])::regclass and tgname = 'auditar_ins_del') then
      execute format('insert into app.audit_log (org_id, tabla, registro_id, accion, antes, motivo, autorizado_por)
                      select x.org_id, %L, coalesce(to_jsonb(x) ->> ''id'', to_jsonb(x) ->> ''asiento_id'', to_jsonb(x) ->> ''operacion_id''), ''DELETE'', to_jsonb(x), $5, $6
                      from app.%I x where x.org_id = $1 and (%s)', v_borrar[i][1], v_borrar[i][1], v_borrar[i][3])
        using v_org, v_personas, v_vehiculos, v_afiliacion, v_motivo, v_adm;
    end if;
    execute format('delete from app.%I x where x.org_id = $1 and (%s)', v_borrar[i][1], v_borrar[i][3]) using v_org, v_personas, v_vehiculos, v_afiliacion;
    get diagnostics v_n = row_count;
    if v_n <> v_borrar[i][2]::int then
      raise exception 'limpieza detenida: % tiene % filas y se esperaban %', v_borrar[i][1], v_n, v_borrar[i][2];
    end if;
  end loop;

  -- Las tres series que usaron las pruebas vuelven a empezar en 1.
  update app.serie set ultimo = 0, usada = false where org_id = v_org and (codigo, ultimo) in (('AJ', 2), ('AS', 4), ('CXC', 2));
  get diagnostics v_n = row_count;
  if v_n <> 3 then raise exception 'limpieza detenida: % series y se esperaban 3', v_n; end if;

  update app.vehiculo set baja_fecha = null where org_id = v_org and id = v_vehiculo and baja_fecha = date '2026-12-28';
  if not found then raise exception 'limpieza detenida: el vehículo ya cambió'; end if;
  update app.vehiculo_placa set vigente_hasta = null where org_id = v_org and id = v_placa and vigente_hasta = date '2026-12-28';
  if not found then raise exception 'limpieza detenida: la placa ya cambió'; end if;
  update app.titularidad set vigente_hasta = null where org_id = v_org and id = v_titularidad and vigente_hasta = date '2026-12-28';
  if not found then raise exception 'limpieza detenida: la titularidad ya cambió'; end if;
  update app.periodo set estado = 'abierto' where org_id = v_org and id = v_periodo and estado = 'cerrado';
  if not found then raise exception 'limpieza detenida: enero de 2026 ya cambió'; end if;

  set constraints all immediate;
  for t in select * from protecciones loop
    execute format('alter table app.%I enable %s trigger %I', t.relname, case t.tgenabled when 'A' then 'always' else '' end, t.tgname);
  end loop;
  if exists (select 1 from protecciones p join pg_trigger g on g.tgrelid = format('app.%I', p.relname)::regclass and g.tgname = p.tgname
             where g.tgenabled <> p.tgenabled) then
    raise exception 'limpieza detenida: una protección no volvió a su estado';
  end if;

  if row((select count(*) from app.persona where org_id = v_org), (select count(*) from app.vehiculo where org_id = v_org),
             (select count(*) from app.vehiculo_placa where org_id = v_org), (select count(*) from app.titularidad where org_id = v_org),
             (select count(*) from app.afiliacion where org_id = v_org), (select count(*) from app.hoja_previa where org_id = v_org))
     is distinct from row(967::bigint, 988::bigint, 988::bigint, 988::bigint, 874::bigint, 853::bigint) then
    raise exception 'limpieza detenida: la lista de socios no queda completa';
  end if;
end $limpiar$;
