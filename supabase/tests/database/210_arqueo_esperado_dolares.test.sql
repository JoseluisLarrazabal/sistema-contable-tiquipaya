begin;
select plan(33);

-- ARQ-08 (esperado a la vista) y dólares contados en una caja de ingresos en bolivianos, a título informativo.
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
select ok(not has_function_privilege('anon', 'public.registrar_conteo(text, uuid, jsonb, text, jsonb)', 'execute'), 'anon no la ejecuta');
select ok(has_function_privilege('authenticated', 'public.registrar_conteo(text, uuid, jsonb, text, jsonb)', 'execute'), 'authenticated sí');

set local role authenticated;
-- La auxiliar cuenta su caja, ve el esperado y sabe que ahí puede contar dólares.
select pg_temp.como('d');
select is((pg_temp.datos('ING') ->> 'esperado')::numeric, 100.00, 'esperado: el saldo de la caja');
select is(pg_temp.datos('ING') -> 'cortes_usd', '[100, 50, 20, 10, 5, 2, 1]'::jsonb, 'caja de ingresos en Bs: cortes en dólares');
select is(pg_temp.datos('ING') -> 'tasa_usd', 'null'::jsonb, 'sin tasa registrada: nula');
select is(pg_temp.datos('AHO') -> 'cortes_usd', 'null'::jsonb, 'la de ahorro no cuenta dólares aparte');
select is((pg_temp.datos('AHO') ->> 'esperado')::numeric, 0.00, 'sin movimientos el esperado es cero');

-- Sin tasa se cuenta igual, sin equivalente.
insert into e select 'c1', public.registrar_conteo('c1', pg_temp.caja('ING'), '{"100": 1}', p_cortes_usd => '{"100": 2, "20": 1}');
select is((pg_temp.j('c1') ->> 'contado_usd')::numeric, 220.00, 'guarda los dólares contados');
select is(pg_temp.j('c1') -> 'cortes_usd', '[{"corte": 100, "cantidad": 2}, {"corte": 20, "cantidad": 1}]'::jsonb, 'con sus cortes');
select ok(pg_temp.j('c1') -> 'tasa_usd' = 'null'::jsonb and pg_temp.j('c1') -> 'equivalente_usd' = 'null'::jsonb, 'sin tasa ni equivalente');
select is(array[pg_temp.j('c1') ->> 'contado', pg_temp.j('c1') ->> 'esperado', pg_temp.j('c1') ->> 'diferencia'], array['100.00', '100.00', '0.00'],
  'los dólares no entran en contado, esperado ni diferencia');
select is(public.registrar_conteo('c1', pg_temp.caja('ING'), '{"100": 1}', null, '{"20": 1, "100": 2}') ->> 'conteo_id', pg_temp.j('c1') ->> 'conteo_id',
  'repetir la clave con los mismos datos devuelve el mismo conteo');
select throws_ok(format($$select public.registrar_conteo('c1', %L, '{"100": 1}', null, '{"100": 1}')$$, pg_temp.caja('ING')),
  'P0001', 'La clave c1 ya se usó con otros datos.', 'con otros dólares se rechaza');

-- Con la tasa registrada, la base la lee y la guarda.
reset role;
select public.guardar_tipo_cambio('2027-06-16', 6.96, 'BCB', 'prueba') from (select pg_temp.como('c')) x;
set local role authenticated;
select pg_temp.como('d');
select is((pg_temp.datos('ING') ->> 'tasa_usd')::numeric, 6.96, 'arqueo_datos trae la tasa del día');
insert into e select 'c2', public.registrar_conteo('c2', pg_temp.caja('ING'), '{"100": 1}', 'faltaban los dólares', '{"100": 2, "20": 1}');
select is((pg_temp.j('c2') ->> 'tasa_usd')::numeric, 6.96, 'guarda la tasa registrada');
select is((pg_temp.j('c2') ->> 'equivalente_usd')::numeric, 1531.20, 'y el equivalente en Bs');
select lives_ok(format($$select public.cerrar_arqueo(%L, null)$$, pg_temp.j('c2') ->> 'conteo_id'), 'cuadra en Bs: se cierra sin justificar aunque haya dólares');

-- Llamadas de la web publicada (sin p_cortes_usd).
insert into e select 'c3', public.registrar_conteo(p_clave => 'c3', p_caja => pg_temp.caja('ING'), p_cortes => '{"50": 1}', p_motivo => 'otra vez');
select is(array[pg_temp.j('c3') ->> 'contado', pg_temp.j('c3') ->> 'diferencia', pg_temp.j('c3') ->> 'contado_usd'], array['50.00', '-50.00', '0.00'],
  'con cuatro argumentos sigue contando');
select ok(pg_temp.j('c3') -> 'tasa_usd' = 'null'::jsonb, 'sin dólares no se guarda tasa');
select lives_ok(format($$select public.registrar_conteo('c4', %L, '{}')$$, pg_temp.caja('AHO')), 'y con tres');

-- Validaciones de los dólares.
select pg_temp.como('c');
select throws_ok(format($$select public.registrar_conteo('x1', %L, '{}', null, '{"1": 1}')$$, pg_temp.caja('AHO')),
  'P0001', 'En esta caja no se cuentan dólares aparte.', 'la caja de ahorro no');
select throws_ok(format($$select public.registrar_conteo('x2', %L, '{}', null, '{"1": 1}')$$, pg_temp.caja('IUS')),
  'P0001', 'En esta caja no se cuentan dólares aparte.', 'la caja en dólares se cuenta en su propia columna');
select throws_ok(format($$select public.registrar_conteo('x3', %L, '{}', 'motivo', '{"200": 1}')$$, pg_temp.caja('ING')),
  'P0001', 'En USD no existe el corte de 200.', 'corte que no existe en dólares');
select throws_ok(format($$select public.registrar_conteo('x4', %L, '{}', 'motivo', '{"1": -1}')$$, pg_temp.caja('ING')),
  'P0001', 'La cantidad del corte de 1 debe ser un entero de 0 a 1.000.000.', 'cantidad negativa');
select throws_ok(format($$select public.registrar_conteo('x5', %L, '{}', 'motivo', '[]')$$, pg_temp.caja('ING')),
  'P0001', 'Los cortes deben ser un objeto: {"200": 3, "0.5": 2}.', 'no es un objeto');

reset role;
select is((select count(*) from app.asiento), (select asientos from antes), 'contar no crea asientos');
select is((select sum(delta) from app.caja_movimiento), (select saldo from antes), 'ni mueve el saldo');
-- Corregir la tasa después no cambia lo ya guardado.
select pg_temp.como('c');
select public.guardar_tipo_cambio('2027-06-16', 6.97, 'BCB', 'prueba', 'se registró mal');
select is((public.arqueo_detalle((pg_temp.j('c2') ->> 'conteo_id')::uuid) ->> 'tasa_usd')::numeric, 6.96, 'el conteo conserva la tasa con la que se contó');

-- En precierre manda el día que se cuenta: su tasa y su saldo, no los de hoy.
insert into app.precierre (org_id, fecha, clave) values ('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-15', 'pre');
select is(array[public.arqueo_datos(pg_temp.caja('ING')) ->> 'esperado', public.arqueo_datos(pg_temp.caja('ING')) ->> 'tasa_usd'], array['0', null],
  'precierre de ayer: el saldo y la tasa (falta) de ese día');
select public.guardar_tipo_cambio('2027-06-15', 6.965, 'BCB', 'prueba');
insert into e select 'c5', public.registrar_conteo('c5', pg_temp.caja('ING'), '{}', 'precierre', '{"1": 1}');
select is((pg_temp.j('c5') ->> 'tasa_usd')::numeric, 6.965, 'guarda la tasa del día en precierre');
select is((pg_temp.j('c5') ->> 'equivalente_usd')::numeric, 6.97, 'el equivalente se redondea a centavos: 1 USD a 6,965');

reset role;
select is((select huella from app.arqueo_conteo where id = (pg_temp.j('c3') ->> 'conteo_id')::uuid),
  (select md5(caja_id::text || detalle::text) from app.arqueo_conteo where id = (pg_temp.j('c3') ->> 'conteo_id')::uuid),
  'sin dólares la huella es la de antes');

select * from finish();
rollback;
