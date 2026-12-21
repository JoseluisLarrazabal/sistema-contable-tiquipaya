-- KAR-03 (pantallas): v_hojas_previas la leen ADM y CON de su organización; AUX, otra organización y anon no ven nada.
begin;
select plan(8);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.como('a0000000-0000-0000-0000-00000000000a');
insert into ids select 'p', public.guardar_persona(null, 'A-001', 'Pedro de A', '1111111', 'natural');
insert into ids select 'v', public.registrar_vehiculo('VA1', 'hoja_ruta', null, '1000AAA', (select v from ids where k = 'p'), date '2026-01-10');
select pg_temp.como('a0000000-0000-0000-0000-00000000000c');
select public.guardar_hojas_previas((select v from ids where k = 'v'), 2025, 40, false, null);
select public.guardar_hojas_previas((select v from ids where k = 'v'), 2026, 0, true, 'vehículo nuevo');

set local role authenticated;
select is((select count(*)::int from public.v_hojas_previas), 2, 'CON lee las hojas previas');
select is((select hojas from public.v_hojas_previas where gestion = 2025), 40, 'CON: las hojas cargadas');
select is((select motivo from public.v_hojas_previas where gestion = 2026 and exento), 'vehículo nuevo', 'CON: la exención con su motivo');
select pg_temp.como('a0000000-0000-0000-0000-00000000000a');
select is((select count(*)::int from public.v_hojas_previas), 2, 'ADM también lee');
select pg_temp.como('a0000000-0000-0000-0000-00000000000d');
select is((select count(*)::int from public.v_hojas_previas), 0, 'AUX no ve nada');
select pg_temp.como('b0000000-0000-0000-0000-00000000000b');
select is((select count(*)::int from public.v_hojas_previas), 0, 'otra organización no ve nada');
reset role;
set local role anon;
select throws_ok($$select count(*) from public.v_hojas_previas$$, '42501', null, 'anon no puede leer la vista');
reset role;
select ok(not has_table_privilege('authenticated', 'public.v_hojas_previas', 'insert') and not has_table_privilege('authenticated', 'public.v_hojas_previas', 'update'),
  'la vista no se escribe');

select * from finish();
rollback;
