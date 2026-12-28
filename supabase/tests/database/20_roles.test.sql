begin;
select plan(23);

-- Org A: ADM, CON, AUX; Org B: ADM; un usuario nuevo sin membresía.
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nuevo@test.local'),
  ('d0000000-0000-0000-0000-00000000000f', 'ex-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
-- Ex miembro de la org B (inactivo allí): su última membresía es de B.
insert into app.usuario_rol (org_id, user_id, rol, activo, desactivado_at) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-00000000000f', 'AUX', false, now());

-- Guarda: toda función SECURITY DEFINER propia en public valida rol u org.
select is_empty(
  $$select p.proname from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prosecdef
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
      and p.proname <> 'crear_adm_inicial' -- arranque: solo service_role, se niega si ya hay un ADM (probada en 106_adm_inicial)
      and p.proname <> 'registrar_error' -- registro técnico: solo service_role (probada en 155_registro_errores)
      and not (p.proname = 'registrar_tasa_bcb' and not has_function_privilege('authenticated', p.oid, 'execute')) -- sin usuario: solo service_role (227)
      and p.prosrc !~ 'app\.(exigir_rol|org_actual)\('$$,
  'toda función SECURITY DEFINER de public referencia app.exigir_rol( o app.org_actual(');

-- ADM A.
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select lives_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX')$$, 'ADM asigna rol a un usuario sin membresía');
select lives_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'CON')$$, 'ADM cambia el rol en su org');
select results_eq(
  $$select rol::text, activo from app.usuario_rol where user_id = 'c0000000-0000-0000-0000-00000000000e' order by created_at, rol$$,
  $$values ('AUX', false), ('CON', true)$$,
  'el cambio conserva el historial: AUX inactivo, CON activo');
select is((select count(*)::int from app.usuario_rol where user_id = 'c0000000-0000-0000-0000-00000000000e'), 2, 'antes del no-op: 2 filas');
select lives_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'CON')$$, 'asignar el mismo rol es no-op');
select is((select count(*)::int from app.usuario_rol where user_id = 'c0000000-0000-0000-0000-00000000000e'), 2, 'el no-op no agrega historial');
select is((select count(*) from app.usuario_rol where user_id = 'c0000000-0000-0000-0000-00000000000e'
             and creado_por = 'a0000000-0000-0000-0000-00000000000a'
             and (activo or desactivado_por = 'a0000000-0000-0000-0000-00000000000a')), 2::bigint,
  'creado_por y desactivado_por/at quedan registrados');
select throws_ok($$select public.asignar_rol('b0000000-0000-0000-0000-00000000000b', 'AUX')$$, 'P0002', 'usuario no disponible',
  'ADM A no asigna a un usuario activo en la org B');
select throws_ok($$select public.asignar_rol('d0000000-0000-0000-0000-00000000000f', 'AUX')$$, 'P0002', 'usuario no disponible',
  'ADM A no asigna a quien tiene su última membresía (inactiva) en la org B');
select throws_ok($$select public.asignar_rol('99999999-0000-0000-0000-000000000000', 'AUX')$$, 'P0002', 'usuario no disponible',
  'usuario inexistente: mismo error');
select throws_ok($$select public.asignar_rol('a0000000-0000-0000-0000-00000000000a', 'CON')$$, 'P0001', null,
  'el último ADM no puede quitarse el rol ADM');
select throws_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000a')$$, 'P0001', null,
  'el último ADM no puede desactivarse');
select throws_ok($$select public.desactivar_usuario('b0000000-0000-0000-0000-00000000000b')$$, 'P0002', null,
  'ADM A no desactiva a un usuario de la org B');
select lives_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000d')$$, 'ADM desactiva a un usuario de su org');
select results_eq($$select activo from app.usuario_rol where user_id = 'a0000000-0000-0000-0000-00000000000d'$$,
  array[false], 'desactivar conserva la fila (historial)');

-- Con dos ADM, uno sí puede desactivarse.
select public.asignar_rol('a0000000-0000-0000-0000-00000000000c', 'ADM');
select lives_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000a')$$, 'con otro ADM activo, un ADM puede desactivarse');
select throws_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX')$$, '42501', null, 'un ADM desactivado ya no ejecuta asignar_rol');

-- CON (ahora ADM) pasa a ser el único; probamos CON/AUX con usuarios nuevos vía permisos.
-- CON real: el usuario nuevo quedó CON.
set local request.jwt.claims = '{"sub":"c0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'ADM')$$, '42501', null, 'CON no ejecuta asignar_rol');
select throws_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000c')$$, '42501', null, 'CON no ejecuta desactivar_usuario');

-- AUX: se reasigna desde ADM (c, que ahora es ADM).
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX');
set local request.jwt.claims = '{"sub":"c0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'ADM')$$, '42501', null, 'AUX no ejecuta asignar_rol');
select throws_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000c')$$, '42501', null, 'AUX no ejecuta desactivar_usuario');

-- anon.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX')$$, '42501', null, 'anon no ejecuta asignar_rol');

select * from finish();
rollback;
