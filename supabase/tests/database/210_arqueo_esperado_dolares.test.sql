begin;
select plan(20);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- ARQ-08 (esperado a la vista) y los dólares, que se arquean solo en la caja en dólares (28-dic-2026). Lo contado antes se conserva.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
select pg_temp.como('a');
select public.abrir_gestion(y) from generate_series(2025, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, 'BOB'), ('13', 'Caja ingresos USD', 'deudora', 'activo', true, 'USD'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'), ('41', 'Ingreso', 'acreedora', 'ingreso', true, 'BOB')) v (codigo, nombre, nat, clase, imp, mon);
select public.configurar_serie('HR', 'HR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
-- La auxiliar cuenta solo lo que tiene asignado; «la única» ya no la hace suya en el arqueo.
select public.asignar_caja('a0000000-0000-0000-0000-00000000000d', t, 'BOB', c) from (values ('ingresos', 'ING'), ('ahorro', 'AHO')) v (t, c);
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select app.registrar_operacion(jsonb_build_object('sentido', 'entrada', 'caja', 'ING', 'idempotency_key', 'k-1',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 100))), true);

create temp table ids as select codigo, id from app.caja;
create temp table e (k text primary key, j jsonb);
create temp table antes as select (select count(*) from app.asiento) as asientos, (select sum(delta) from app.caja_movimiento) as saldo;
create function pg_temp.caja(p text) returns uuid language sql as $$ select id from ids where codigo = p $$;
create function pg_temp.datos(p text) returns jsonb language sql as $$ select public.arqueo_datos(pg_temp.caja(p)) $$;
create function pg_temp.j(p text) returns jsonb language sql as $$ select j from e where k = p $$;
grant select on ids, antes to authenticated;
grant all on e to authenticated;
grant execute on all functions in schema pg_temp to authenticated;

select is((select count(*)::int from pg_proc where pronamespace = 'public'::regnamespace and proname = 'registrar_conteo'), 1, 'una sola registrar_conteo');
select ok(not has_function_privilege('anon', 'public.registrar_conteo(text, uuid, jsonb, text, jsonb, date)', 'execute'), 'anon no la ejecuta');
select ok(has_function_privilege('authenticated', 'public.registrar_conteo(text, uuid, jsonb, text, jsonb, date)', 'execute'), 'authenticated sí');

set local role authenticated;
-- La auxiliar cuenta su caja y ve el esperado; ahí no se cuentan dólares.
select pg_temp.como('d');
select is((pg_temp.datos('ING') ->> 'esperado')::numeric, 100.00, 'esperado: el saldo de la caja');
select ok(pg_temp.datos(k) -> 'cortes_usd' = 'null'::jsonb and pg_temp.datos(k) -> 'tasa_usd' = 'null'::jsonb, k || ': sin dólares aparte')
from unnest(array['ING', 'AHO']) k;
select is((pg_temp.datos('AHO') ->> 'esperado')::numeric, 0.00, 'sin movimientos el esperado es cero');

-- La caja en dólares se cuenta en su propia moneda: es la única con dólares.
reset role;
select pg_temp.como('c');
set local role authenticated;
select is(pg_temp.datos('IUS') -> 'cortes', '[100, 50, 20, 10, 5, 2, 1]'::jsonb, 'la caja en dólares: cortes de dólar');
insert into e select 'u1', public.registrar_conteo('u1', pg_temp.caja('IUS'), '{"100": 2, "20": 1}');
select is(array[pg_temp.j('u1') ->> 'contado', pg_temp.j('u1') ->> 'esperado', pg_temp.j('u1') ->> 'contado_usd'], array['220.00', '0.00', '0.00'],
  'lo contado va en su propio total');
select pg_temp.como('d');

-- Llamadas de la web publicada (sin p_cortes_usd).
insert into e select 'c3', public.registrar_conteo(p_clave => 'c3', p_caja => pg_temp.caja('ING'), p_cortes => '{"50": 1}');
select is(array[pg_temp.j('c3') ->> 'contado', pg_temp.j('c3') ->> 'diferencia', pg_temp.j('c3') ->> 'contado_usd'], array['50.00', '-50.00', '0.00'],
  'con cuatro argumentos sigue contando');
select ok(pg_temp.j('c3') -> 'tasa_usd' = 'null'::jsonb, 'sin dólares no se guarda tasa');
select lives_ok(format($$select public.registrar_conteo('c4', %L, '{}')$$, pg_temp.caja('AHO')), 'y con tres');

-- Mandar dólares a una caja que no es en dólares se rechaza; en cero se acepta.
select pg_temp.como('c');
select throws_ok(format($$select public.registrar_conteo('x-' || %L, %L, '{}', 'motivo', '{"1": 1}')$$, k, pg_temp.caja(k)),
  'P0001', 'En esta caja no se cuentan dólares aparte.', k || ' no cuenta dólares aparte')
from unnest(array['ING', 'AHO', 'IUS']) k;
select lives_ok(format($$select public.registrar_conteo('x5', %L, '{}', 'motivo', '{"1": 0}')$$, pg_temp.caja('ING')), 'la pantalla anterior, sin dólares, sigue contando');

reset role;
select is((select count(*) from app.asiento), (select asientos from antes), 'contar no crea asientos');
select is((select sum(delta) from app.caja_movimiento), (select saldo from antes), 'ni mueve el saldo');
-- Un conteo de antes, con dólares, se sigue viendo completo.
alter table app.arqueo_conteo disable trigger user;
update app.arqueo_conteo set detalle_usd = '[{"corte": 100, "cantidad": 2}]', contado_usd = 200, tasa_usd = 6.96 where id = (pg_temp.j('c3') ->> 'conteo_id')::uuid;
alter table app.arqueo_conteo enable trigger user;
select pg_temp.como('c');
insert into e select 'viejo', public.arqueo_detalle((pg_temp.j('c3') ->> 'conteo_id')::uuid);
select is(array[pg_temp.j('viejo') ->> 'contado_usd', pg_temp.j('viejo') ->> 'equivalente_usd'], array['200.00', '1392.00'], 'un conteo guardado con dólares los conserva');

reset role;
select is((select huella from app.arqueo_conteo where id = (pg_temp.j('c3') ->> 'conteo_id')::uuid),
  (select md5(caja_id::text || detalle::text) from app.arqueo_conteo where id = (pg_temp.j('c3') ->> 'conteo_id')::uuid),
  'sin dólares la huella es la de antes');

select * from finish();
rollback;
