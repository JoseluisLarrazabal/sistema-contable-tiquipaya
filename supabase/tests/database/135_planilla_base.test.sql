begin;
set search_path = public, extensions, app;
select plan(13);

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local');
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000e', 'sec-a@test.local');
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-0000000000e2', 'ven-a@test.local');
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-0000000000e3', 'fis-a@test.local');

insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');

insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'SEC');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e2', 'VEN');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e3', 'FIS');

set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;

select public.guardar_persona(null, 'P-001', 'Trabajador Ficticio', '1234567', 'natural');

select lives_ok($$insert into ids select 'trab', public.guardar_trabajador(
  (select id from public.v_personas where codigo = 'P-001'),
  'Cargo A', '2027-01-01'::date, null, 1000::numeric, '2027-01-01'::date)$$,
  'CON registra trabajador con haber inicial');

select is(public.haber_vigente_trabajador(
  (select v from ids where k = 'trab'),
  '2027-03-01'::date), 1000::numeric, 'haber vigente en marzo = 1000');

select lives_ok($$select public.guardar_trabajador(
  (select id from public.v_personas where codigo = 'P-001'),
  'Cargo A', '2027-01-01'::date, null, 1500::numeric, '2027-07-01'::date)$$,
  'CON registra aumento desde julio');

select is(public.haber_vigente_trabajador(
  (select v from ids where k = 'trab'),
  '2027-06-15'::date), 1000::numeric, 'haber en junio (antes del cambio) = 1000');

select is(public.haber_vigente_trabajador(
  (select v from ids where k = 'trab'),
  '2027-08-01'::date), 1500::numeric, 'haber en agosto (después del cambio) = 1500');

select lives_ok($$select public.guardar_parametro_planilla('SMN', 2500::numeric, '2027-01-01'::date, '2027-06-30'::date, 'BOB')$$,
  'CON crea SMN vigencia enero-junio');
select lives_ok($$select public.guardar_parametro_planilla('SMN', 2700::numeric, '2027-07-01'::date, null, 'BOB')$$,
  'CON crea SMN vigencia desde julio');

select is(public.parametro_planilla_vigente('SMN', '2027-03-01'::date), 2500::numeric, 'SMN en marzo = 2500');
select is(public.parametro_planilla_vigente('SMN', '2027-09-01'::date), 2700::numeric, 'SMN en septiembre = 2700');

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select throws_ok($$select public.guardar_trabajador(
  (select id from public.v_personas where codigo = 'P-001'),
  'X', '2027-01-01'::date)$$, '42501', null, 'AUX rechazado');

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select public.guardar_trabajador(
  (select id from public.v_personas where codigo = 'P-001'),
  'X', '2027-01-01'::date)$$, '42501', null, 'SEC rechazado');

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-0000000000e2","role":"authenticated"}';
select throws_ok($$select public.guardar_trabajador(
  (select id from public.v_personas where codigo = 'P-001'),
  'X', '2027-01-01'::date)$$, '42501', null, 'VEN rechazado');

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-0000000000e3","role":"authenticated"}';
select throws_ok($$select public.guardar_trabajador(
  (select id from public.v_personas where codigo = 'P-001'),
  'X', '2027-01-01'::date)$$, '42501', null, 'FIS rechazado');

select * from finish();
rollback;