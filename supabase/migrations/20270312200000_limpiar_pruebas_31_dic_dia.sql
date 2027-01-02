-- Borra de producción los movimientos registrados al probar el sistema del 31-dic-2026 (autorizado por el CTO, 2-ene-2027, antes de cargar la base del sistema anterior). En cualquier otra base no hace nada.
-- Como 20270305000000: apaga las protecciones, borra exactamente lo inventariado y las vuelve a encender en la misma transacción.
-- Si hay una fila de más o de menos (alguien registró algo después del inventario), se detiene y no cambia nada.
-- Tampoco deja rastro en la bitácora: quita los registros de esas pruebas y no copia lo borrado. Queda el respaldo cifrado previo.
-- No toca socios, vehículos, líneas, semanas previas, bloqueos, configuración, cajas, tipo de cambio ni descargas, ni sus registros en la bitácora.
do $limpiar$
declare
  v_org constant uuid := 'fa43debd-70eb-4f39-8340-0942c2e6241b';
  -- tabla, filas esperadas; de la que apunta a la apuntada. Se borra la tabla entera: todo lo que tiene es de ese día.
  v_borrar constant text[] := array[
    ['arqueo', '1'], ['arqueo_conteo', '1'], ['impresion', '30'], ['kardex_hoja', '5'], ['kardex_cobro', '3'], ['hoja_condonada', '1'], ['inventario_envio', '4'], ['inventario_movimiento', '5'], ['obligacion_movimiento', '5'], ['obligacion_cuota', '8'], ['asiento_linea', '75'], ['asiento', '23'], ['obligacion', '2'], ['operacion_linea', '21'], ['operacion_detalle', '6'], ['operacion', '20'], ['ahorro_habitual', '2']];
  v_motivo constant text := 'Limpieza de los movimientos de prueba del 31-dic-2026, autorizada por el CTO';
  v_previa constant timestamptz := '2026-12-31 08:40+00'; -- antes de la primera prueba de ese día
  v_adm uuid;
  v_n int;
  t record;
begin
  if not exists (select 1 from app.org where id = v_org) then
    return;
  end if;
  select user_id into strict v_adm from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo; -- strict: exige una sola persona
  perform app.fijar_contexto_auditoria(v_motivo, v_adm);

  perform app.bloquear_cierre(v_org); -- espera a que termine un cobro en curso, sin interbloqueo
  create temp table protecciones on commit drop as
    select c.relname, g.tgname, g.tgenabled from pg_trigger g join pg_class c on c.oid = g.tgrelid
    where c.relnamespace = 'app'::regnamespace and not g.tgisinternal
      and (g.tgname in ('inmutable', 'no_borrar', 'impresion_inmutable', 'kardex_escritura') and c.relname in (select v_borrar[i][1] from generate_subscripts(v_borrar, 1) i)
           or g.tgname = 'audit_log_no_mutar' and c.relname = 'audit_log');
  for t in select * from protecciones loop -- también impide que alguien registre algo mientras dura
    execute format('alter table app.%I disable trigger %I', t.relname, t.tgname);
  end loop;

  for i in 1 .. array_length(v_borrar, 1) loop
    execute format('delete from app.%I x where x.org_id = $1', v_borrar[i][1]) using v_org;
    get diagnostics v_n = row_count;
    if v_n <> v_borrar[i][2]::int then
      raise exception 'limpieza detenida: % tiene % filas y se esperaban %', v_borrar[i][1], v_n, v_borrar[i][2];
    end if;
  end loop;

  -- Las series que usaron las pruebas vuelven a empezar en 1.
  update app.serie set ultimo = 0, usada = false
  where org_id = v_org and (codigo, ultimo) in (('MV', 6), ('EG', 2), ('RC', 4), ('CXC', 2), ('HR', 5), ('AH', 3), ('AS', 23));
  get diagnostics v_n = row_count;
  if v_n <> 7 then raise exception 'limpieza detenida: % series y se esperaban 7', v_n; end if;

  -- El material comprado y vendido en la prueba vuelve a cero, como estaba.
  update app.existencia set cantidad = 0, valor = 0
  where org_id = v_org and (id, cantidad, valor) in (('4ebdceb8-19e7-4b17-b7a4-9890fad7aef3', 10, 330), ('5f5ba76d-6d3b-45b1-8cb2-6508bd547b3e', 9, 900),
    ('9199b23d-157f-4768-8870-60c6893af712', 4, 40));
  get diagnostics v_n = row_count;
  if v_n <> 3 then raise exception 'limpieza detenida: el material ya cambió'; end if;

  -- Bitácora: primero lo que acaba de anotar esta limpieza, después los registros de las pruebas.
  delete from app.audit_log a where a.org_id = v_org and a.created_at = now() and a.motivo = v_motivo;
  delete from app.audit_log a where a.org_id = v_org and a.created_at > v_previa
    and (a.tabla in (select v_borrar[i][1] from generate_subscripts(v_borrar, 1) i)
         or a.tabla = 'existencia' and a.antes ->> 'cantidad' <> a.despues ->> 'cantidad');
  get diagnostics v_n = row_count;
  if v_n <> 33 then raise exception 'limpieza detenida: % registros de la bitácora y se esperaban 33', v_n; end if;

  set constraints all immediate;
  for t in select * from protecciones loop
    execute format('alter table app.%I enable %s trigger %I', t.relname, case t.tgenabled when 'A' then 'always' else '' end, t.tgname);
  end loop;
  if exists (select 1 from protecciones p join pg_trigger g on g.tgrelid = format('app.%I', p.relname)::regclass and g.tgname = p.tgname
             where g.tgenabled <> p.tgenabled) then
    raise exception 'limpieza detenida: una protección no volvió a su estado';
  end if;

  if exists (select 1 from app.caja_movimiento where org_id = v_org) or exists (select 1 from app.serie where org_id = v_org and (ultimo <> 0 or usada))
     or exists (select 1 from app.existencia where org_id = v_org and (cantidad <> 0 or valor <> 0)) then
    raise exception 'limpieza detenida: quedó un movimiento, un número usado o un material con saldo';
  end if;
  if row((select count(*) from app.persona where org_id = v_org), (select count(*) from app.vehiculo where org_id = v_org),
             (select count(*) from app.vehiculo_placa where org_id = v_org), (select count(*) from app.titularidad where org_id = v_org),
             (select count(*) from app.afiliacion where org_id = v_org), (select count(*) from app.hoja_previa where org_id = v_org),
             (select count(*) from app.bloqueo where org_id = v_org))
     is distinct from row(1044::bigint, 1093::bigint, 1178::bigint, 1178::bigint, 1152::bigint, 1016::bigint, 169::bigint) then
    raise exception 'limpieza detenida: la lista de socios no queda completa';
  end if;
end $limpiar$;
