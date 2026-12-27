-- El resultado lo cubren las pruebas del Canastón y de los ajustes controlados. Aquí, que nadie la devuelva a lenguaje sql:
-- con cientos de vehículos, la pantalla del Canastón vuelve a cortarse.
begin;
select plan(3);
select is((select l.lanname::text from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'app.multas_pendientes(uuid,uuid)'::regprocedure), 'plpgsql', 'guarda su plan entre llamadas');
select ok(not has_function_privilege('authenticated', 'app.multas_pendientes(uuid,uuid)', 'execute'), 'sigue cerrada a los usuarios');
select is(app.multas_pendientes(gen_random_uuid(), gen_random_uuid()), 0::numeric, 'sin deudas, cero');
select * from finish();
rollback;
