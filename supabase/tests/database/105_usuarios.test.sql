begin;
select plan(71);

-- ============================================================ fixture: A con ADM, CON, AUX y un usuario sin rol; B con ADM y AUX
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'nuevo-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('b0000000-0000-0000-0000-00000000000d', 'aux-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol, created_at) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM', '2026-01-01'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON', '2026-01-02'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX', '2026-01-03'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM', '2026-01-01'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000d', 'AUX', '2026-01-01');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
grant execute on function pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.admb() to authenticated;

-- ============================================================ guardas de forma
select ok(not has_function_privilege('anon', 'public.listar_usuarios()', 'execute'), 'anon no ejecuta listar_usuarios');
select ok(not has_function_privilege('anon', 'public.registrar_clave_usuario(uuid, boolean)', 'execute'), 'anon no ejecuta registrar_clave_usuario');
select ok(has_function_privilege('authenticated', 'public.listar_usuarios()', 'execute'), 'authenticated ejecuta listar_usuarios');
select ok(not has_table_privilege('anon', 'public.v_planes_cuentas', 'select'), 'anon no lee v_planes_cuentas');
select ok(has_table_privilege('authenticated', 'public.v_planes_cuentas', 'select')
          and not has_table_privilege('authenticated', 'public.v_planes_cuentas', 'insert'), 'v_planes_cuentas: solo lectura');

-- ============================================================ listar_usuarios
set local role authenticated;
select pg_temp.adm();
select is((select count(*)::int from public.listar_usuarios()), 3, 'ADM A ve a los 3 de su organización');
select is((select array_agg(correo order by correo) from public.listar_usuarios()),
          array['adm-a@test.local', 'aux-a@test.local', 'con-a@test.local'], 'con su correo, sin gente de B');
select is((select count(*)::int from public.listar_usuarios() where correo like '%-b@%'), 0, 'ningún correo de otra organización');
select is((select alta::date from public.listar_usuarios() where correo = 'con-a@test.local'), '2026-01-02'::date, 'alta = primera membresía');

-- permisos: CON, AUX, usuario sin membresía y anon
select pg_temp.con();
select throws_ok($$select * from public.listar_usuarios()$$, '42501', null, 'CON no lista usuarios');
select pg_temp.aux();
select throws_ok($$select * from public.listar_usuarios()$$, '42501', null, 'AUX no lista usuarios');
select pg_temp.como('a0000000-0000-0000-0000-00000000000e');
select throws_ok($$select * from public.listar_usuarios()$$, '42501', null, 'sin membresía: 42501');

-- ============================================================ cambio de rol: una fila por persona, con el rol nuevo
select pg_temp.adm();
select public.asignar_rol('a0000000-0000-0000-0000-00000000000c', 'AUX');
select is((select count(*)::int from public.listar_usuarios()), 3, 'cambiar el rol no duplica a la persona');
select is((select rol::text from public.listar_usuarios() where correo = 'con-a@test.local'), 'AUX', 'muestra el rol nuevo');
select is((select alta::date from public.listar_usuarios() where correo = 'con-a@test.local'), '2026-01-02'::date, 'el alta sigue siendo la primera');
select public.asignar_rol('a0000000-0000-0000-0000-00000000000c', 'CON');

-- alta de alguien sin historial (lo que hace la acción tras crear la cuenta en Auth)
select public.asignar_rol('a0000000-0000-0000-0000-00000000000e', 'AUX');
select is((select rol::text from public.listar_usuarios() where correo = 'nuevo-a@test.local'), 'AUX', 'alta nueva aparece con su rol');

-- ============================================================ aislamiento: ADM de B con ids de A
select pg_temp.admb();
select is((select count(*)::int from public.listar_usuarios()), 2, 'ADM B solo ve a los suyos');
select throws_ok($$select public.asignar_rol('a0000000-0000-0000-0000-00000000000d', 'ADM')$$, 'P0002', 'usuario no disponible', 'B no captura a un usuario de A');
select throws_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000d')$$, 'P0002', 'sin membresía activa en la organización', 'B no desactiva a uno de A');
select throws_ok($$select public.registrar_clave_usuario('a0000000-0000-0000-0000-00000000000d', true)$$, 'P0002', 'sin membresía activa en la organización', 'B no registra claves de uno de A');
select pg_temp.adm();
select is((select rol::text from public.listar_usuarios() where correo = 'aux-a@test.local'), 'AUX', 'el usuario de A quedó intacto');

-- ============================================================ último ADM
select throws_ok($$select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000a')$$, 'P0001', 'no se puede desactivar al último ADM de la organización', 'no se desactiva al último ADM');
select throws_ok($$select public.asignar_rol('a0000000-0000-0000-0000-00000000000a', 'CON')$$, 'P0001', 'no se puede quitar el último ADM de la organización', 'no se degrada al último ADM');

-- ============================================================ desactivar y reactivar; la sesión de un desactivado queda sin acceso
select public.desactivar_usuario('a0000000-0000-0000-0000-00000000000d');
select is((select activo from public.listar_usuarios() where correo = 'aux-a@test.local'), false, 'desactivado figura como no activo');
select isnt((select desactivado_at from public.listar_usuarios() where correo = 'aux-a@test.local'), null, 'con su fecha de baja');
select is((select count(*)::int from public.listar_usuarios()), 4, 'el desactivado sigue en la lista');
select pg_temp.aux();
select throws_ok($$select * from public.mi_contexto()$$, '42501', null, 'el desactivado ya no tiene contexto (su JWT vivo no le sirve)');
select throws_ok($$select * from public.estado_configuracion()$$, '42501', null, 'ni usa las RPC de la organización');
select pg_temp.adm();
select throws_ok($$select public.registrar_clave_usuario('a0000000-0000-0000-0000-00000000000d', true)$$, 'P0002', null, 'no se restablece la clave de un desactivado');
select public.asignar_rol('a0000000-0000-0000-0000-00000000000d', 'AUX');
select is((select activo from public.listar_usuarios() where correo = 'aux-a@test.local'), true, 'reactivar con asignar_rol');
select is((select count(*)::int from public.listar_usuarios()), 4, 'reactivar no duplica a la persona');

-- ============================================================ registrar_clave_usuario
select public.registrar_clave_usuario('a0000000-0000-0000-0000-00000000000c', true);
select public.registrar_clave_usuario('a0000000-0000-0000-0000-00000000000c', false);
select pg_temp.con();
select throws_ok($$select public.registrar_clave_usuario('a0000000-0000-0000-0000-00000000000d', true)$$, '42501', null, 'CON no registra restablecimientos');
select pg_temp.adm();
select is((select count(*)::int from public.v_bitacora where accion = 'CLAVE_RESTABLECIDA' and despues ->> 'user_id' = 'a0000000-0000-0000-0000-00000000000c'
           and actor = 'a0000000-0000-0000-0000-00000000000a' and rol = 'ADM'), 1, 'queda registrado quién restableció la clave de quién');
select is((select count(*)::int from public.v_bitacora where accion = 'CLAVE_RESTABLECER_FALLIDO'), 1, 'y el intento fallido');
select is((select count(*)::int from public.v_bitacora where accion like 'CLAVE_%' and (despues::text ~* 'pass|clave|contrase' or motivo is not null)), 0, 'sin contraseña ni texto libre en el registro');
select pg_temp.con();
select is((select count(*)::int from public.v_bitacora where tabla = 'usuario_rol'), 0, 'CON no ve la bitácora de usuarios');
select pg_temp.adm();

-- ============================================================ bitácora de altas, cambios de rol y desactivaciones (trigger de usuario_rol)
select cmp_ok((select count(*)::int from public.v_bitacora where tabla = 'usuario_rol' and accion = 'INSERT' and actor = 'a0000000-0000-0000-0000-00000000000a'
               and despues ->> 'user_id' = 'a0000000-0000-0000-0000-00000000000e'), '>=', 1, 'el alta queda con su autor');
select cmp_ok((select count(*)::int from public.v_bitacora where tabla = 'usuario_rol' and accion = 'UPDATE' and actor = 'a0000000-0000-0000-0000-00000000000a'
               and antes ->> 'user_id' = 'a0000000-0000-0000-0000-00000000000d' and despues ->> 'desactivado_por' = 'a0000000-0000-0000-0000-00000000000a'), '>=', 1, 'la desactivación queda con su autor');

-- ============================================================ v_planes_cuentas
reset role;
insert into app.plan_cuentas (id, org_id, codigo, nombre) values
  ('a1000000-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan A'),
  ('b1000000-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'v1', 'Plan B');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001', '1', 'Activo', 'deudora', 'activo', false),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001', '11', 'Caja', 'deudora', 'activo', true),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', '1', 'Activo', 'deudora', 'activo', true);
set local role authenticated;
select pg_temp.adm();
select is((select (cuentas, imputables) from public.v_planes_cuentas where plan_id = 'a1000000-0000-0000-0000-000000000001'), (2, 1), 'cuenta las cuentas y las de movimiento');
select is((select count(*)::int from public.v_planes_cuentas), 1, 'solo los planes de su organización');
select pg_temp.aux();
select is((select count(*)::int from public.v_planes_cuentas), 0, 'AUX no ve los planes (la RLS de cuenta es de ADM y CON)');

-- ============================================================ registrar_cambio_clave (cualquier rol con membresía)
select pg_temp.aux();
select lives_ok($$select public.registrar_cambio_clave(true)$$, 'AUX registra el cambio de su contraseña');
select pg_temp.con();
select lives_ok($$select public.registrar_cambio_clave(false)$$, 'CON registra un intento fallido');
select pg_temp.como('a0000000-0000-0000-0000-00000000000e');
select lives_ok($$select public.registrar_cambio_clave(true)$$, 'AUX reactivado/alta nueva también');
select pg_temp.adm();
select is((select count(*)::int from public.v_bitacora where accion = 'CLAVE_PROPIA_CAMBIADA' and actor = 'a0000000-0000-0000-0000-00000000000d'
           and despues ->> 'user_id' = 'a0000000-0000-0000-0000-00000000000d' and rol = 'AUX'), 1, 'queda quién cambió su propia contraseña');
select is((select count(*)::int from public.v_bitacora where accion like 'CLAVE_PROPIA_%' and (despues::text ~* 'pass|contrase' or motivo is not null)), 0, 'sin contraseña en el registro');
select pg_temp.con();
select is((select count(*)::int from public.v_bitacora where accion like 'CLAVE_PROPIA_%'), 0, 'CON no ve la bitácora de usuarios');
select pg_temp.como('99999999-0000-0000-0000-000000000000');
select throws_ok($$select public.registrar_cambio_clave(true)$$, '42501', null, 'sin membresía: 42501');
select pg_temp.admb();
select lives_ok($$select public.registrar_cambio_clave(true) from generate_series(1, 40)$$, 'registrar el resultado no tiene tope (lo tiene reservar_intento_clave)');

-- ============================================================ reservar_intento_clave: el intento queda registrado antes de comprobar nada
select pg_temp.aux();
select lives_ok($$select public.reservar_intento_clave()$$, 'AUX reserva un intento');
select pg_temp.como('99999999-0000-0000-0000-000000000000');
select throws_ok($$select public.reservar_intento_clave()$$, '42501', null, 'sin membresía: 42501');
select pg_temp.con();
select lives_ok($$select public.reservar_intento_clave() from generate_series(1, 30)$$, '30 intentos por hora');
select throws_ok($$select public.reservar_intento_clave()$$, 'P0001', 'demasiados intentos de cambiar la contraseña: espera una hora', 'el 31 se rechaza antes de comprobar nada');
select pg_temp.adm();
select ok((select count(*) from public.v_bitacora where accion = 'CLAVE_PROPIA_INTENTO') >= 31, 'cada intento queda en la bitácora');
select pg_temp.adm();

-- ============================================================ sin_resolver_plan
select is((select jsonb_typeof(public.sin_resolver_plan('a1000000-0000-0000-0000-000000000001')) ), 'object', 'devuelve el objeto de app.sin_resolver');
select ok((public.sin_resolver_plan('a1000000-0000-0000-0000-000000000001') ? 'reglas') and (public.sin_resolver_plan('a1000000-0000-0000-0000-000000000001') ? 'cajas'), 'con reglas y cajas');
select throws_ok($$select public.sin_resolver_plan('b1000000-0000-0000-0000-000000000001')$$, 'P0002', 'plan de cuentas no encontrado', 'no mira planes de otra organización');
select pg_temp.aux();
select throws_ok($$select public.sin_resolver_plan('a1000000-0000-0000-0000-000000000001')$$, '42501', null, 'AUX: 42501');
select pg_temp.adm();

-- ============================================================ importar_plan_cuentas_si: no pisa lo que otra persona hizo (huella del contenido)
select ok((select huella from public.huellas_planes() where plan_id = 'a1000000-0000-0000-0000-000000000001') ~ '^[0-9a-f]{32}$', 'huellas_planes da el hash del plan');
select throws_ok($$select * from public.importar_plan_cuentas_si('a1000000-0000-0000-0000-000000000001',
  '[{"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false}]'::jsonb, true, 'vieja')$$,
  'P0001', 'otra persona cambió este borrador mientras lo revisabas. Recarga la página y revisa de nuevo.', 'aplicar con una huella vieja se rechaza');
select is((select count(*)::int from public.importar_plan_cuentas_si('a1000000-0000-0000-0000-000000000001',
  '[{"codigo":"1","nombre":"Activo","naturaleza":"rara","clase":"activo","imputable":false}]'::jsonb, false, '')), 1, 'revisar (sin aplicar) no exige la huella y devuelve los errores');
select is((select count(*)::int from app.cuenta where plan_id = 'a1000000-0000-0000-0000-000000000001'), 2, 'el rechazo no tocó el borrador');
select ok(set_config('t.h1', (select huella from public.huellas_planes() where plan_id = 'a1000000-0000-0000-0000-000000000001'), true) is not null, 'guardo la huella que vio la primera persona');
select is((select count(*)::int from public.importar_plan_cuentas_si('a1000000-0000-0000-0000-000000000001',
  '[{"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false},{"codigo":"11","nombre":"Caja nueva","naturaleza":"deudora","clase":"activo","imputable":true},{"codigo":"12","nombre":"Banco","naturaleza":"deudora","clase":"activo","imputable":true}]'::jsonb, true, current_setting('t.h1'))), 0, 'con la huella vista aplica sin errores');
select is((select count(*)::int from public.v_cuentas where plan_id = 'a1000000-0000-0000-0000-000000000001'), 3, 'y reemplaza las cuentas');
select ok((select huella from public.huellas_planes() where plan_id = 'a1000000-0000-0000-0000-000000000001') <> current_setting('t.h1'), 'la huella cambió');
-- Otro archivo con la MISMA cantidad de filas: con la huella vieja se rechaza (comparar solo el conteo lo dejaba pasar).
select throws_ok($$select * from public.importar_plan_cuentas_si('a1000000-0000-0000-0000-000000000001',
  '[{"codigo":"1","nombre":"Otro","naturaleza":"deudora","clase":"activo","imputable":false},{"codigo":"11","nombre":"Caja","naturaleza":"deudora","clase":"activo","imputable":true},{"codigo":"12","nombre":"Banco","naturaleza":"deudora","clase":"activo","imputable":true}]'::jsonb, true, current_setting('t.h1'))$$,
  'P0001', 'otra persona cambió este borrador mientras lo revisabas. Recarga la página y revisa de nuevo.', 'mismas filas, distinto contenido: se rechaza');
select throws_ok($$select * from public.importar_plan_cuentas_si('b1000000-0000-0000-0000-000000000001', '[]'::jsonb, false, '')$$, 'P0002', 'plan de cuentas no encontrado', 'plan de otra organización: P0002');
select pg_temp.aux();
select throws_ok($$select * from public.importar_plan_cuentas_si('a1000000-0000-0000-0000-000000000001', '[]'::jsonb, false, '')$$, '42501', null, 'AUX: 42501');
select throws_ok($$select * from public.huellas_planes()$$, '42501', null, 'AUX: huellas_planes 42501');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.listar_usuarios()$$, '42501', null, 'anon: 42501');

select * from finish();
rollback;
