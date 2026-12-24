begin;
select plan(17);
-- Ficha de socios: dirección de la persona, año y notas del vehículo. Quien llama a las funciones como antes no cambia nada.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'), ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'), ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on function pg_temp.v(text) to authenticated;

set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
insert into ids select 'p', public.guardar_persona(p_id => null, p_codigo => null, p_nombre => 'Socio Ficticio Uno', p_documento => '1234567', p_tipo => 'natural', p_direccion => '  Calle  Inventada 12 ');
select is((select direccion from public.v_personas where id = pg_temp.v('p')), 'Calle Inventada 12', 'la dirección se guarda sin espacios de más');
select lives_ok($$select public.guardar_persona(pg_temp.v('p'), null, 'Socio Ficticio Uno', '1234567', 'natural', '70000000')$$, 'editar sin decir la dirección');
select is((select direccion from public.v_personas where id = pg_temp.v('p')), 'Calle Inventada 12', 'no la cambia');
select lives_ok($$select public.guardar_persona(pg_temp.v('p'), null, null, null, null, p_direccion => '')$$, 'editar con la dirección vacía');
select is((select direccion from public.v_personas where id = pg_temp.v('p')), null, 'la borra');
select throws_ok($$select public.guardar_persona(pg_temp.v('p'), null, null, null, null, p_direccion => repeat('x', 201))$$, 'P0001', 'la dirección admite hasta 200 caracteres', 'más de 200 no');

insert into ids select 'v', public.registrar_vehiculo(null, 'radio_movil', null, '1234ABC', pg_temp.v('p'), '2027-01-01', 2012, 'Móvil 46');
select results_eq($$select anio, nota, titular_nombre from public.v_vehiculos where id = pg_temp.v('v')$$, $$values (2012, 'Móvil 46', 'Socio Ficticio Uno')$$, 'el vehículo guarda su año y sus notas');
select lives_ok($$select public.guardar_vehiculo(pg_temp.v('v'), null, null, null)$$, 'editar sin decir año ni notas');
select results_eq($$select anio, nota from public.v_vehiculos where id = pg_temp.v('v')$$, $$values (2012, 'Móvil 46')$$, 'no los cambia');
select lives_ok($$select public.guardar_vehiculo(pg_temp.v('v'), null, null, null, 0, '')$$, 'año 0 y notas vacías');
select results_eq($$select anio, nota from public.v_vehiculos where id = pg_temp.v('v')$$, $$values (null::int, null::text)$$, 'los borran');
select throws_ok($$select public.guardar_vehiculo(pg_temp.v('v'), null, null, null, 2029)$$, 'P0001', 'el año del vehículo no es válido', 'un año futuro no');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, '9999ZZZ', pg_temp.v('p'), '2027-01-01', 1800)$$, 'P0001', 'el año del vehículo no es válido', 'uno imposible tampoco');
select is((select count(*)::int from public.v_vehiculos where placa_actual = '9999ZZZ'), 0, 'y no queda nada registrado');
insert into ids select 'v2', public.registrar_vehiculo(null, 'camioneta', null, '5678XYZ', pg_temp.v('p'), '2027-01-01');
select results_eq($$select anio, nota from public.v_vehiculos where id = pg_temp.v('v2')$$, $$values (null::int, null::text)$$, 'se registra igual que antes, sin los datos nuevos');

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select is((select count(*)::int from public.v_personas), 0, 'la auxiliar no ve direcciones');
select is((select count(*)::int from public.v_vehiculos), 0, 'ni notas');
reset role;
select * from finish();
rollback;
