-- Borra de producción los movimientos registrados al probar el sistema del 28 al 30-dic-2026 (pedido del CEO y del CTO, 31-dic). En cualquier otra base no hace nada.
-- Como 20270210900000: apaga las protecciones, borra exactamente lo inventariado y las vuelve a encender en la misma transacción.
-- Si hay una fila de más o de menos (alguien registró algo después del inventario), se detiene y no cambia nada. Lo borrado queda copiado en la bitácora.
-- No toca socios, vehículos, líneas, semanas previas, bloqueos, configuración, cajas, tipo de cambio ni descargas.
do $limpiar$
declare
  v_org constant uuid := 'fa43debd-70eb-4f39-8340-0942c2e6241b';
  -- tabla, filas esperadas; de la que apunta a la apuntada. Se borra la tabla entera: todo lo que tiene es de esos días.
  v_borrar constant text[] := array[
    ['arqueo', '2'], ['arqueo_conteo', '7'], ['precierre_fin', '1'], ['precierre_saldo', '7'], ['precierre', '1'],
    ['impresion', '55'], ['kardex_hoja', '10'], ['kardex_cobro', '2'], ['correccion', '1'],
    ['inventario_envio', '2'], ['inventario_movimiento', '2'], ['obligacion_movimiento', '2'], ['obligacion_cuota', '1'],
    ['asiento_linea', '101'], ['asiento', '29'], ['obligacion', '1'], ['operacion_linea', '28'], ['operacion_detalle', '6'],
    ['operacion', '28'], ['ahorro_habitual', '1']];
  v_motivo constant text := 'Limpieza de los movimientos de prueba del 28 al 30-dic-2026, pedida por el CEO y el CTO';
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
    where c.relnamespace = 'app'::regnamespace and not g.tgisinternal
      and g.tgname in ('inmutable', 'no_borrar', 'impresion_inmutable', 'kardex_escritura')
      and c.relname in (select v_borrar[i][1] from generate_subscripts(v_borrar, 1) i);
  for t in select * from protecciones loop -- también impide que alguien registre algo mientras dura
    execute format('alter table app.%I disable trigger %I', t.relname, t.tgname);
  end loop;

  for i in 1 .. array_length(v_borrar, 1) loop
    -- Las tablas que no se auditan solas se copian aquí a la bitácora.
    if not exists (select 1 from pg_trigger where tgrelid = format('app.%I', v_borrar[i][1])::regclass and tgname = 'auditar_ins_del') then
      execute format('insert into app.audit_log (org_id, tabla, registro_id, accion, antes, motivo, autorizado_por)
                      select x.org_id, %L, coalesce(to_jsonb(x) ->> ''id'', to_jsonb(x) ->> ''asiento_id'', to_jsonb(x) ->> ''operacion_id''), ''DELETE'', to_jsonb(x), $2, $3
                      from app.%I x where x.org_id = $1', v_borrar[i][1], v_borrar[i][1])
        using v_org, v_motivo, v_adm;
    end if;
    execute format('delete from app.%I x where x.org_id = $1', v_borrar[i][1]) using v_org;
    get diagnostics v_n = row_count;
    if v_n <> v_borrar[i][2]::int then
      raise exception 'limpieza detenida: % tiene % filas y se esperaban %', v_borrar[i][1], v_n, v_borrar[i][2];
    end if;
  end loop;

  -- Las series que usaron las pruebas vuelven a empezar en 1.
  update app.serie set ultimo = 0, usada = false
  where org_id = v_org and (codigo, ultimo) in (('MV', 8), ('EG', 1), ('RC', 1), ('CXC', 1), ('HR', 10), ('AH', 8), ('AS', 29));
  get diagnostics v_n = row_count;
  if v_n <> 7 then raise exception 'limpieza detenida: % series y se esperaban 7', v_n; end if;

  -- El material comprado y vendido en la prueba vuelve a cero, como estaba.
  update app.existencia set cantidad = 0, valor = 0
  where org_id = v_org and id = '9199b23d-157f-4768-8870-60c6893af712' and cantidad = 1 and valor = 10;
  if not found then raise exception 'limpieza detenida: el material ya cambió'; end if;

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
     is distinct from row(1044::bigint, 1092::bigint, 1177::bigint, 1177::bigint, 1152::bigint, 1016::bigint, 169::bigint) then
    raise exception 'limpieza detenida: la lista de socios no queda completa';
  end if;
end $limpiar$;
