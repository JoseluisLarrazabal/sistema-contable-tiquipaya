begin;
select plan(22);

-- Org A: ADM, CON, AUX; Org B: ADM; un usuario nuevo sin membresía.
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nuevo@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

select is_empty(
  $$select accion from app.permiso_rol where rol = 'AUX'
    except select unnest(array['venta_hoja','cobro_frecuencia','cobro_reposicion','venta_panter','venta_letrero','emitir_recibo','reimprimir_recibo'])$$,
  'AUX: el catálogo no tiene acciones fuera de DEC-03');
select is((select count(*)::int from app.permiso_rol where rol = 'AUX'), 7, 'AUX: exactamente 7 acciones');

-- ADM A.
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select lives_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX')$$, 'ADM asigna rol a un usuario sin membresía');
select lives_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'CON')$$, 'ADM cambia el rol en su org');
select results_eq(
  $$select rol::text, activo from app.usuario_rol where user_id = 'c0000000-0000-0000-0000-00000000000e' order by created_at, rol$$,
  $$values ('AUX', false), ('CON', true)$$,
  'el cambio conserva el historial: AUX inactivo, CON activo');
select throws_ok($$select public.asignar_rol('b0000000-0000-0000-0000-00000000000b', 'AUX')$$, 'P0001', null,
  'ADM A no asigna a un usuario activo en la org B');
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

-- CON (ahora ADM) pasa a ser el único; probamos CON/AUX con usuarios nuevos vía permisos.
-- CON real: el usuario nuevo quedó CON.
set local request.jwt.claims = '{"sub":"c0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'ADM')$$, '42501', null, 'CON no ejecuta asignar_rol');
select throws_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000c')$$, '42501', null, 'CON no ejecuta desactivar_usuario');
select lives_ok($$select app.exigir_permiso('registrar_egreso')$$, 'CON: registrar_egreso permitido');

-- AUX: se reasigna desde ADM (c, que ahora es ADM).
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX');
set local request.jwt.claims = '{"sub":"c0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'ADM')$$, '42501', null, 'AUX no ejecuta asignar_rol');
select throws_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000c')$$, '42501', null, 'AUX no ejecuta desactivar_usuario');
select lives_ok($$select app.exigir_permiso('venta_hoja')$$, 'AUX: venta_hoja permitido');
select throws_ok($$select app.exigir_permiso('registrar_egreso')$$, '42501', null, 'AUX: registrar_egreso denegado');
select throws_ok($$select app.exigir_permiso('registrar_ahorro')$$, '42501', null, 'AUX: registrar_ahorro denegado');

-- anon.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select public.asignar_rol('c0000000-0000-0000-0000-00000000000e', 'AUX')$$, '42501', null, 'anon no ejecuta asignar_rol');
select throws_ok($$select app.exigir_permiso('venta_hoja')$$, '42501', null, 'anon no ejecuta exigir_permiso');

select * from finish();
rollback;
