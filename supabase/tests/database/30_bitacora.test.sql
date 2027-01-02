begin;
select plan(38);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nadie@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (id, org_id, user_id, rol) values
  ('11111111-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('11111111-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('11111111-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('22222222-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

-- Escrituras del setup: sin sesión => actor y rol nulos (sistema).
select results_eq(
  $$select accion, actor, rol::text, motivo, antes is null, despues ->> 'nombre' from app.audit_log
    where tabla = 'org' and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'$$,
  $$values ('INSERT', null::uuid, null::text, null::text, true, 'Org B')$$,
  'INSERT de org sin sesión: actor/rol/motivo nulos, org_id = id de la org');

-- Simula un RPC: ADM A con motivo.
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select set_config('app.motivo', 'alta de prueba', true);
insert into app.usuario_rol (id, org_id, user_id, rol)
  values ('11111111-0000-0000-0000-000000000004', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000e', 'AUX');
select results_eq(
  $$select accion, actor, rol::text, motivo, antes is null, despues ->> 'rol', registro_id from app.audit_log
    where tabla = 'usuario_rol' and registro_id = '11111111-0000-0000-0000-000000000004'$$,
  $$values ('INSERT', 'a0000000-0000-0000-0000-00000000000a'::uuid, 'ADM', 'alta de prueba', true, 'AUX', '11111111-0000-0000-0000-000000000004')$$,
  'INSERT de usuario_rol registra actor, rol, motivo y despues');

select set_config('app.motivo', 'cambio de rol', true);
update app.usuario_rol set rol = 'CON' where id = '11111111-0000-0000-0000-000000000004';
select results_eq(
  $$select accion, motivo, antes ->> 'rol', despues ->> 'rol' from app.audit_log
    where registro_id = '11111111-0000-0000-0000-000000000004' and accion = 'UPDATE'$$,
  $$values ('UPDATE', 'cambio de rol', 'AUX', 'CON')$$,
  'UPDATE registra antes y despues');

select set_config('app.motivo', '', true);
delete from app.usuario_rol where id = '11111111-0000-0000-0000-000000000004';
select results_eq(
  $$select motivo, antes ->> 'rol', despues from app.audit_log
    where registro_id = '11111111-0000-0000-0000-000000000004' and accion = 'DELETE'$$,
  $$values (null::text, 'CON', null::jsonb)$$,
  'DELETE registra antes, despues nulo y motivo vacío como nulo');

-- Append-only, incluso como postgres.
select throws_ok($$update app.audit_log set motivo = 'x'$$, '42501', 'la bitácora es append-only', 'postgres no actualiza la bitácora');
select throws_ok($$delete from app.audit_log$$, '42501', 'la bitácora es append-only', 'postgres no borra de la bitácora');
select throws_ok($$truncate app.audit_log$$, '42501', 'la bitácora es append-only', 'postgres no vacía la bitácora');

select throws_ok($$truncate app.usuario_rol$$, '42501', null, 'TRUNCATE de una tabla auditada falla');
select throws_ok($$truncate app.org cascade$$, '42501', null, 'TRUNCATE de app.org falla');
update app.usuario_rol set rol = rol where id = '11111111-0000-0000-0000-000000000001';
select is_empty($$select 1 from app.audit_log where accion = 'UPDATE' and registro_id = '11111111-0000-0000-0000-000000000001'$$,
  'UPDATE sin cambios no escribe fila de bitácora');
select throws_ok($$update app.usuario_rol set org_id = 'bbbbbbbb-0000-0000-0000-000000000001' where id = '11111111-0000-0000-0000-000000000003'$$,
  '42501', 'no se puede cambiar de organización', 'cambiar org_id de una fila auditada falla');

-- ADM A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select ok((select count(*) from public.v_bitacora) > 0, 'ADM A: ve la bitácora');
select is_empty($$select 1 from public.v_bitacora where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'$$,
  'ADM A: no ve filas de la org B');
select results_eq($$select count(*)::int from public.v_bitacora where tabla = 'usuario_rol' and actor = 'a0000000-0000-0000-0000-00000000000a' and created_at >= now() - interval '1 day'$$,
  array[3], 'ADM A: filtra por tabla, actor y fecha (3 cambios propios)');
select throws_ok($$insert into app.audit_log (org_id, tabla, accion) values ('aaaaaaaa-0000-0000-0000-000000000001', 'x', 'INSERT')$$,
  '42501', null, 'authenticated no inserta en la bitácora');
select throws_ok($$update app.audit_log set motivo = 'x'$$, '42501', null, 'authenticated no actualiza la bitácora');
select throws_ok($$delete from app.audit_log$$, '42501', null, 'authenticated no borra de la bitácora');

-- CON A.
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select ok((select count(*) from public.v_bitacora) > 0, 'CON A: ve la bitácora');
select is_empty($$select 1 from public.v_bitacora where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'$$,
  'CON A: no ve filas de la org B');
select is_empty($$select 1 from public.v_bitacora where tabla = 'usuario_rol'$$,
  'CON A: no ve cambios de usuario_rol (RLS más estricta que CON)');

-- AUX A.
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}', true);
select is_empty($$select 1 from public.v_bitacora$$, 'AUX A: no ve nada');

-- ADM B solo ve lo suyo.
select set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select ok((select count(*) from public.v_bitacora) > 0, 'ADM B: ve su bitácora');
select is_empty($$select 1 from public.v_bitacora where org_id <> 'bbbbbbbb-0000-0000-0000-000000000001'$$,
  'ADM B: solo filas de su org');

-- anon.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.v_bitacora$$, '42501', null, 'anon no lee v_bitacora');

-- Autocambio (como dueño con claims): se registra el rol anterior, no el posterior. Contexto con autorizado_por.
reset role;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}', true);
select app.fijar_contexto_auditoria('autoascenso de prueba', 'a0000000-0000-0000-0000-00000000000a');
update app.usuario_rol set rol = 'CON' where id = '11111111-0000-0000-0000-000000000003';
select results_eq(
  $$select rol::text, antes ->> 'rol', despues ->> 'rol', motivo, autorizado_por from app.audit_log
    where registro_id = '11111111-0000-0000-0000-000000000003' and accion = 'UPDATE'$$,
  $$values ('AUX', 'AUX', 'CON', 'autoascenso de prueba', 'a0000000-0000-0000-0000-00000000000a'::uuid)$$,
  'autocambio registra el rol anterior y autorizado_por');

-- RPC reales: gestión/periodos (CON abre y cierra, ADM reabre con motivo) y asignar_rol (ADM).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select lives_ok($$select public.abrir_gestion(2026)$$, 'CON abre gestión');
select lives_ok($$select public.cambiar_estado_periodo((select id from app.periodo order by fecha_inicio limit 1), 'en_revision')$$, 'CON: abierto -> en_revision');
select lives_ok($$select public.cambiar_estado_periodo((select id from app.periodo order by fecha_inicio limit 1), 'cerrado')$$, 'CON: en_revision -> cerrado');
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select lives_ok($$select public.cambiar_estado_periodo((select id from app.periodo order by fecha_inicio limit 1), 'abierto', 'motivo X')$$, 'ADM reabre el periodo cerrado');
select lives_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX')$$, 'ADM asigna rol');
reset role;
select ok(exists (select 1 from app.audit_log where tabla = 'periodo' and accion = 'UPDATE' and motivo = 'motivo X'
  and actor = 'a0000000-0000-0000-0000-00000000000a' and antes ->> 'estado' = 'cerrado' and despues ->> 'estado' = 'abierto'),
  'reabrir un periodo cerrado registra motivo y actor ADM');
select ok(exists (select 1 from app.audit_log where tabla = 'usuario_rol'
  and actor = 'a0000000-0000-0000-0000-00000000000a' and despues ->> 'user_id' = 'c0000000-0000-0000-0000-00000000000e'),
  'asignar_rol registra filas de usuario_rol con actor ADM');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select is_empty($$select 1 from public.v_bitacora where tabla = 'usuario_rol'$$, 'CON sigue sin ver usuario_rol');
select ok((select count(*) from public.v_bitacora where tabla = 'periodo') > 0, 'CON ve las filas de periodo');
reset role;

-- Guardas estructurales.
select is_empty(
  $$select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'app' and c.relkind in ('r', 'p') and c.relname <> 'audit_log'
      and c.relname not in ('asiento', 'asiento_linea', 'operacion', 'operacion_linea', 'operacion_retencion') -- inmutables con autor y fecha: no se auditan (CTB-02)
      and c.relname not in ('kardex_hoja', 'kardex_cobro') -- derivan de operaciones inmutables que ya guardan autor y fecha (AUX-01)
      and c.relname <> 'ahorro_nivelado' -- marca inmutable de una operación, que ya guarda autor y fecha
      and c.relname not in ('obligacion', 'obligacion_movimiento') -- inmutables con autor y fecha: no se auditan (CXC-01, como asiento y operacion)
      and c.relname <> 'impresion' -- registro inmutable que ya guarda autor y fecha (AUX-06)
      and c.relname <> 'operacion_motivo' -- diagnóstico que se reescribe en cada intento de contabilizar: auditarlo llenaría la bitácora (CTB-02b)
      and c.relname <> 'eeff_contenido' -- copia fija inmutable: la contadora lee la bitácora y no debe recibir por ahí el detalle (EF-32)
      and c.relname <> 'error_sistema' -- registro técnico sin sindicato que se reescribe en cada fallo (DEV-03)
      and c.relname not in ('anterior_movimiento', 'anterior_asiento') -- historial del sistema viejo: entra una vez y no cambia; auditarlo lo duplicaría
      and not exists (select 1 from pg_trigger t where t.tgrelid = c.oid
        and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A')$$,
  'toda tabla de app (salvo audit_log, las inmutables asiento y operacion*, kardex_hoja y kardex_cobro, ahorro_nivelado, impresion, operacion_motivo, eeff_contenido, error_sistema y anterior_*) tiene trigger app.auditar ENABLE ALWAYS');
select ok(not has_function_privilege('authenticated', 'app.auditar()', 'execute'), 'authenticated no ejecuta app.auditar');
select ok(not has_function_privilege('authenticated', 'app.auditar_tabla(regclass, text)', 'execute'), 'authenticated no ejecuta app.auditar_tabla');
select ok(not has_function_privilege('authenticated', 'app.fijar_contexto_auditoria(text, uuid)', 'execute'), 'authenticated no ejecuta app.fijar_contexto_auditoria');

select * from finish();
rollback;
