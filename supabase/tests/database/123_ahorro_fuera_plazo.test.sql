begin;
select plan(17);

-- AHO-05: la recepción ordinaria de ahorros cierra el 30 de noviembre y se reanuda en la semana 1.
-- La regla rige desde la gestión 2027 (la primera del sistema); la gestión 2026 no se bloquea.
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

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create temp table h as select app.hoy(pg_temp.org()) as hoy,
  app.ahorro_fuera_plazo(pg_temp.org(), app.hoy(pg_temp.org())) as fuera;
grant select on h to authenticated;
create function pg_temp.hoy() returns date language sql as $$ select hoy from h $$;
create function pg_temp.fuera() returns boolean language sql as $$ select fuera from h $$;
grant execute on function pg_temp.como(text), pg_temp.con(), pg_temp.aux(), pg_temp.admb(), pg_temp.org(), pg_temp.hoy(), pg_temp.fuera() to authenticated;

-- Regla por fecha, con el calendario por defecto (semana 1 = lunes en o antes del 1-ene).
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2026-12-22'), false, 'gestión 2026: no se bloquea');
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2026-12-28'), false, 'semana 1 de 2027: recepción abierta');
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2027-11-30'), false, 'hasta el 30-nov-2027: abierta');
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2027-12-01'), true, '01-dic-2027: cerrada');
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2027-12-26'), true, 'última semana de 2027: cerrada');
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2027-12-27'), false, 'semana 1 de 2028: reabierta');
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2028-11-30'), false, 'hasta el 30-nov-2028: abierta');
select is(app.ahorro_fuera_plazo(pg_temp.org(), date '2028-12-01'), true, '01-dic-2028: cerrada');

set local role authenticated;
select pg_temp.con();
select is((public.ahorro_recepcion() ->> 'abierta')::boolean, not pg_temp.fuera(), 'ahorro_recepcion coincide con la fecha contable de hoy');
select is((public.ahorro_recepcion() ->> 'fecha')::date, pg_temp.hoy(), 'ahorro_recepcion devuelve la fecha contable');
select pg_temp.aux();
select is((public.ahorro_recepcion() ->> 'abierta')::boolean, not pg_temp.fuera(), 'AUX también consulta la recepción');
select pg_temp.admb();
select is((public.ahorro_recepcion() ->> 'abierta')::boolean, true, 'cada organización consulta su propia recepción');

reset role;
select ok(not has_function_privilege('anon', 'public.ahorro_recepcion()', 'execute'), 'anon no ejecuta ahorro_recepcion');
select ok(has_function_privilege('authenticated', 'public.ahorro_recepcion()', 'execute'), 'authenticated sí ejecuta ahorro_recepcion');
select ok(not has_function_privilege('authenticated', 'app.ahorro_fuera_plazo(uuid, date)', 'execute'), 'la función interna no se expone');
select ok((select relrowsecurity from pg_class where relname = 'ahorro_autorizacion' and relnamespace = 'app'::regnamespace), 'RLS activo en ahorro_autorizacion');
select ok(exists (select 1 from pg_trigger where tgname = 'operacion_ahorro_autorizacion'), 'trigger de autorización instalado');

select * from finish();
rollback;
