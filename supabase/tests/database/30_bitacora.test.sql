begin;
select plan(18);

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

-- AUX A.
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}', true);
select is_empty($$select 1 from public.v_bitacora$$, 'AUX A: no ve nada');

-- ADM B solo ve lo suyo.
select set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
select is_empty($$select 1 from public.v_bitacora where org_id <> 'bbbbbbbb-0000-0000-0000-000000000001'$$,
  'ADM B: solo filas de su org');

-- anon.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.v_bitacora$$, '42501', null, 'anon no lee v_bitacora');

select * from finish();
rollback;
