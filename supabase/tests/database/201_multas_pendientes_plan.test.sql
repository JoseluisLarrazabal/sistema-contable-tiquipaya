-- El resultado lo cubren las pruebas del Canastón y de los ajustes controlados. Aquí, que nadie las devuelva a lenguaje sql ni quite «materialized»:
-- con cientos de vehículos, la pantalla del Canastón vuelve a cortarse.
begin;
select plan(6);
select is((select l.lanname::text from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'app.multas_pendientes(uuid,uuid)'::regprocedure), 'plpgsql', 'guarda su plan entre llamadas');
select ok(not has_function_privilege('authenticated', 'app.multas_pendientes(uuid,uuid)', 'execute'), 'sigue cerrada a los usuarios');
select is(app.multas_pendientes(gen_random_uuid(), gen_random_uuid()), 0::numeric, 'sin deudas, cero');
select is((select l.lanname::text from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'app.vehiculo_alta(uuid,uuid)'::regprocedure), 'plpgsql', 'la fecha de alta también guarda su plan');
select ok(not has_function_privilege('authenticated', 'app.vehiculo_alta(uuid,uuid)', 'execute'), 'y sigue cerrada a los usuarios');
select ok((select prosrc like '%with veh as materialized (%' and prosrc like '%calc as materialized (%' from pg_proc where oid = 'public.elegibilidad_canaston(integer,date,uuid)'::regprocedure),
  'la lista calcula cada vehículo una sola vez');
select * from finish();
rollback;
