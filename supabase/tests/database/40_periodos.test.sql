begin;
select plan(34);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

-- B abre su gestión (abril a marzo: configurable) y se captura el id de uno de sus periodos.
set local role authenticated;
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select lives_ok($$select public.abrir_gestion(2026, '2026-04-01')$$, 'ADM B abre gestión abril-marzo');
reset role;
create temp table b_periodo as select id from app.periodo where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' limit 1;
grant select on b_periodo to authenticated;

-- CON de A abre gestión.
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select lives_ok($$select public.abrir_gestion(2026)$$, 'CON A abre gestión 2026');
select results_eq($$select count(*)::int from public.v_periodos$$, array[12], '12 periodos, solo los de A');
select results_eq($$select min(fecha_inicio)::text, max(fecha_fin)::text from public.v_periodos$$,
  $$values ('2026-01-01', '2026-12-31')$$, 'año calendario por defecto');
select results_eq($$select minimo_hojas from app.parametro_gestion$$, array[48], 'parametro_gestion con mínimo 48');
select throws_ok($$select public.abrir_gestion(2026)$$, 'P0001', null, 'no duplica la gestión');
select throws_ok($$select public.abrir_gestion(2027, '2027-01-01', '2027-06-30')$$, 'P0001', null, 'gestión de menos de 12 meses rechazada');
select throws_ok($$select public.abrir_gestion(2027, '2027-01-15')$$, 'P0001', null, 'inicio que no es día 1 rechazado');
select throws_ok($$select public.abrir_gestion(2028, '2027-01-01')$$, 'P0001', null, 'año distinto al de la fecha de inicio rechazado');
select throws_ok($$select public.abrir_gestion(2028)$$, 'P0001', null, 'gestión no contigua (salto de año) rechazada');
select throws_ok($$select public.abrir_gestion(2025)$$, 'P0001', null, 'gestión con fecha anterior/superpuesta rechazada');
select lives_ok($$select public.abrir_gestion(2027)$$, 'gestión contigua aceptada');

-- La exclusión impide superposición aunque se salte la RPC (concurrencia).
reset role;
select throws_ok($$insert into app.gestion (org_id, anio, fecha_inicio, fecha_fin)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 2099, '2026-06-01', '2027-05-31')$$, '23P01', null, 'constraint de exclusión contra superposición');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';

-- Cerrar enero: abierto -> en_revision -> cerrado.
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'en_revision')$$, 'CON: abierto -> en_revision');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'cerrado')$$, 'CON: en_revision -> cerrado');
select throws_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'abierto')$$,
  'P0001', null, 'CON reabre (ROL-04), pero solo con motivo');
select throws_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 2), 'cerrado')$$,
  'P0001', null, 'abierto -> cerrado directo no permitido');

-- CON devuelve a corrección: en_revision -> abierto.
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 3), 'en_revision')$$, 'CON: abierto -> en_revision (marzo)');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 3), 'abierto')$$, 'CON: en_revision -> abierto');

-- Cruce de orgs: el id de un periodo de B no existe para A.
select throws_ok($$select public.cambiar_estado_periodo((select id from b_periodo), 'en_revision')$$,
  'P0002', null, 'id de periodo de otra org rechazado');

-- AUX no cambia estados ni abre gestión.
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select throws_ok($$select public.abrir_gestion(2030)$$, '42501', null, 'AUX no abre gestión');

-- ADM reabre (con motivo).
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select throws_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'abierto')$$,
  'P0001', null, 'reabrir sin motivo rechazado');
select throws_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'abierto', '  ')$$,
  'P0001', null, 'reabrir con motivo vacío rechazado');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'abierto', 'corrección de asiento')$$, 'ADM reabre periodo cerrado con motivo');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'en_revision')$$, 'ADM vuelve a revisión');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2026 and mes = 1), 'cerrado')$$, 'ADM cierra');

-- anon.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.v_periodos$$, '42501', null, 'anon no lee v_periodos');

-- exigir_periodo_abierto (no ejecutable por authenticated: se prueba como dueño con el JWT de A).
reset role;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select throws_ok($$select app.exigir_periodo_abierto('2026-01-15')$$, 'P0001', null, 'periodo cerrado rechazado (VAL-11)');
select lives_ok($$select app.exigir_periodo_abierto('2026-02-15')$$, 'periodo abierto aceptado');
select throws_ok($$select app.exigir_periodo_abierto('2035-01-15')$$, 'P0001', null, 'fecha sin periodo rechazada');
select throws_ok($$select app.exigir_periodo_abierto(null)$$, 'P0001', null, 'fecha nula rechazada');
select is(app.hoy(), (now() at time zone 'America/La_Paz')::date, 'app.hoy() en la zona horaria de la org');

-- authenticated no ejecuta los helpers internos.
set local role authenticated;
select throws_ok($$select app.exigir_periodo_abierto('2026-02-15')$$, '42501', null, 'authenticated no ejecuta exigir_periodo_abierto');
select throws_ok($$select app.hoy()$$, '42501', null, 'authenticated no ejecuta app.hoy');

select * from finish();
rollback;
