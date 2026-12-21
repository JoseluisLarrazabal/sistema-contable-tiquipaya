begin;
select plan(45);

-- ============================================================ fixture (resumen de 97_cobro_hoja)
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nadie@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

-- Fecha fija (un día con semana actual): la prueba no depende del día en que corre. Los cambios de año los cubre 101_calendario_hojas.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create temp table h as select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') as d;
grant select on h to authenticated;
create function pg_temp.hoy() returns date language sql as $$ select d from h $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table sem as select * from app.semanas_cobrables('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy());
grant select on sem to authenticated;
create function pg_temp.nimp(p uuid) returns int language sql security definer as $$ select count(*)::int from app.impresion where operacion_id = p $$;
create function pg_temp.quien(p uuid) returns uuid language sql security definer as $$ select impreso_por from app.impresion where operacion_id = p limit 1 $$;
grant execute on function pg_temp.nimp(uuid), pg_temp.quien(uuid) to authenticated;
grant execute on function pg_temp.err(text), pg_temp.hoy(), pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.admb() to authenticated;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;
select public.configurar_serie('HR', 'HR', 0);
select public.configurar_serie('AH', 'AH', 0);
select public.guardar_concepto('HOJA', 'Hoja de B', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'lin', public.guardar_linea('120', 'Línea 120');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', (select v from ids where k = 'lin'), '1001ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10);
-- KAR-03: las pruebas de cobro no ejercitan el bloqueo por nivelación (eso es la 104): sus vehículos están exentos de las gestiones 2020-2030.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g;

-- Un cobro de hoy: la semana actual más un ahorro de 10.
select pg_temp.aux();
create temp table cobro as
  select public.cobrar_hojas('c0000000-0000-0000-0000-000000000001',
    (select v from ids where k = 'v1'), array[(select lunes from sem where actual)], 10, 100) r;
create temp table op as
  select (x ->> 'operacion_id')::uuid as id, x ->> 'serie' as serie
  from cobro, jsonb_array_elements(r -> 'recibos') x;
grant select on op, cobro to authenticated;
create function pg_temp.id(p_serie text) returns uuid language sql as $$ select id from op where serie = p_serie $$;
grant execute on function pg_temp.id(text) to authenticated;
-- Un egreso (serie EG) sin detalle: no se imprime.
select pg_temp.adm();
create temp table eg as select app.registrar_operacion(jsonb_build_object('idempotency_key', 'eg1', 'sentido', 'salida', 'caja', 'ING', 'grupo_id', 'c0000000-0000-0000-0000-000000000001',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGRESO', 'cantidad', 1, 'importe', 5))), false) as id;
grant select on eg to authenticated;
-- Una salida de una serie sin formato (IN, no es EG): no se imprime. Las entradas de una línea sí tienen recibo de ingreso (107).
select public.configurar_serie('IN', 'IN', 0);
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
create temp table libre as select app.registrar_operacion(jsonb_build_object('idempotency_key', 'libre1', 'sentido', 'salida', 'caja', 'ING',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'cantidad', 1, 'importe', 5))), false) as id;
grant select on libre to authenticated;

-- ============================================================ primera impresión
set local role authenticated;
select pg_temp.aux();
create temp table p1 as select public.imprimir_recibos(array[pg_temp.id('HR'), pg_temp.id('AH')]) r;
grant select on p1 to authenticated;
select is((select jsonb_array_length(r) from p1), 2, 'AUX imprime HR y AH de su cobro');
select is((select r -> 0 ->> 'serie' from p1), 'HR', 'respeta el orden pedido');
select is((select (r -> 0 ->> 'copia')::boolean from p1), false, 'primera impresión: no es copia');
select is((select (r -> 0 ->> 'anulado')::boolean from p1), false, 'no está anulado');
select is((select r -> 0 ->> 'numero_texto' from p1), '000001', 'número con el formato de los recibos');
select is((select r -> 0 ->> 'titular' from p1), 'Juan Pérez', 'titular');
select is((select r -> 0 ->> 'placa' from p1), '1001ABC', 'placa vigente a la fecha de la operación');
select is((select r -> 0 ->> 'linea' from p1), '120', 'línea del vehículo');
select is((select r -> 0 ->> 'fecha' from p1), pg_temp.hoy()::text, 'fecha de la operación');
select matches((select r -> 0 ->> 'hora' from p1), '^[0-2][0-9]:[0-5][0-9]$', 'hora HH:MM');
select is((select r -> 0 ->> 'semana' from p1)::int, (select semana from sem where actual), 'HR: semana del kardex');
select is((select r -> 0 ->> 'gestion' from p1)::int, (select gestion from sem where actual), 'HR: gestión del kardex');
select results_eq($$select r -> 0 ->> 'concepto_codigo', (r -> 0 ->> 'precio')::numeric, (r -> 0 ->> 'importe')::numeric, (r -> 0 ->> 'total')::numeric from p1$$,
  $$values ('HOJA'::text, 90::numeric, 90::numeric, 90::numeric)$$, 'HR: concepto, precio, importe y total');
select results_eq($$select r -> 1 ->> 'serie', r -> 1 ->> 'concepto_nombre', (r -> 1 ->> 'importe')::numeric, (r -> 1 ->> 'cantidad')::numeric from p1$$,
  $$values ('AH'::text, 'Ahorro'::text, 10::numeric, 1::numeric)$$, 'AH: concepto, importe y cantidad');
select is((select sum(pg_temp.nimp(id))::int from op), 2, 'una fila de impresión por recibo');
select is(pg_temp.quien(pg_temp.id('HR')), 'a0000000-0000-0000-0000-00000000000d'::uuid, 'queda quién imprimió');

-- ============================================================ reimpresión
create temp table p2 as select public.imprimir_recibos(array[pg_temp.id('HR')]) r;
grant select on p2 to authenticated;
select is((select (r -> 0 ->> 'copia')::boolean from p2), true, 'segunda impresión: copia');
select is(pg_temp.nimp(pg_temp.id('HR')), 2, 'la reimpresión también se registra');
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid, %L::uuid])$$, pg_temp.id('HR'), pg_temp.id('HR')), 'P0001', 'hay recibos repetidos', 'ids duplicados: rechazado');
select is(pg_temp.nimp(pg_temp.id('HR')), 2, '... y no deja filas');

-- recibos_de_grupo: hojas primero, ahorro al final
select is((select public.recibos_de_grupo('c0000000-0000-0000-0000-000000000001')), array[pg_temp.id('HR'), pg_temp.id('AH')], 'recibos_de_grupo: HR y luego AH (sin el egreso del mismo grupo)');
select throws_ok($$select public.recibos_de_grupo('c0000000-0000-0000-0000-0000000000ff')$$, 'P0002', 'cobro no encontrado', 'grupo desconocido');

-- ============================================================ rechazos
select throws_ok($$select public.imprimir_recibos(array[]::uuid[])$$, 'P0001', 'indica de 1 a 60 recibos', 'cero recibos');
select throws_ok($$select public.imprimir_recibos(null)$$, 'P0001', 'indica de 1 a 60 recibos', 'nulo');
select throws_ok($$select public.imprimir_recibos(array(select gen_random_uuid() from generate_series(1, 61)))$$, 'P0001', 'indica de 1 a 60 recibos', '61 recibos');
select throws_ok($$select public.imprimir_recibos(array[null]::uuid[])$$, 'P0001', 'los recibos no pueden ser nulos', 'elemento nulo');
select throws_ok($$select public.imprimir_recibos(array[gen_random_uuid()])$$, 'P0002', 'recibo no encontrado', 'id desconocido');
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid, %L::uuid])$$, pg_temp.id('HR'), gen_random_uuid()), 'P0002', 'recibo no encontrado', 'uno desconocido entre buenos: nada se imprime');
select is(pg_temp.nimp(pg_temp.id('AH')), 1, '... y el rechazo no deja filas');
reset role;
select pg_temp.admb();
set local role authenticated;
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, pg_temp.id('HR')), 'P0002', 'recibo no encontrado', 'recibo de otra org: mismo error que un id desconocido');
reset role;
select pg_temp.adm();
set local role authenticated;
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select id from eg)), 'P0001', 'este egreso no tiene detalle: no se puede imprimir', 'EG sin detalle: no se imprime');
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select id from libre)), 'P0001', 'este recibo aún no tiene formato', 'salida sin formato (IN): no se imprime');

-- Recibo con dos líneas (AH): no se imprime a medias ni queda registrado.
reset role;
select pg_temp.adm();
create temp table dos as select app.registrar_operacion(jsonb_build_object('idempotency_key', 'dos1', 'sentido', 'entrada', 'caja', 'AHO', 'persona_id', (select v from ids where k = 'juan'),
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'cantidad', 1, 'importe', 3), jsonb_build_object('concepto', 'AHORRO', 'cantidad', 1, 'importe', 4))), false) as id;
grant select on dos to authenticated;
set local role authenticated;
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid, %L::uuid])$$, pg_temp.id('HR'), (select id from dos)), 'P0001', 'este recibo no tiene el formato de una sola línea', 'recibo con dos líneas: rechazado');
select is(pg_temp.nimp((select id from dos)), 0, '... y no queda impreso');

-- Total fuera del rango del monto en letras (AH de 0,05): no se imprime.
reset role;
select pg_temp.adm();
create temp table chico as select app.registrar_operacion(jsonb_build_object('idempotency_key', 'chico1', 'sentido', 'entrada', 'caja', 'AHO', 'persona_id', (select v from ids where k = 'juan'),
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'cantidad', 1, 'importe', 0.05))), false) as id;
grant select on chico to authenticated;
set local role authenticated;
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select id from chico)), 'P0001', 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)', 'AH con total fuera de rango: rechazado');

-- ============================================================ anulado y CON/ADM
reset role;
select app.anular_operacion(pg_temp.id('AH'), pg_temp.hoy(), 'ahorro equivocado');
set local role authenticated;
select pg_temp.con();
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select o.id from app.operacion o where o.revierte_a = pg_temp.id('AH'))), 'P0001', 'este recibo aún no tiene formato', 'la anulación misma no tiene formato: no se imprime');
select is((select (public.imprimir_recibos(array[pg_temp.id('AH')])) -> 0 ->> 'anulado')::boolean, true, 'CON reimprime un recibo anulado marcado como anulado');
select is((select (public.imprimir_recibos(array[pg_temp.id('HR')])) -> 0 ->> 'anulado')::boolean, false, 'el HR no anulado sigue sin marca');
select pg_temp.adm();
select is((select jsonb_array_length(public.imprimir_recibos(array[pg_temp.id('HR')]))), 1, 'ADM imprime');

-- ============================================================ acceso y guardas
select pg_temp.como('c0000000-0000-0000-0000-00000000000e');
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, pg_temp.id('HR')), '42501', null, 'sin membresía: 42501');
select throws_ok(format($$select public.recibos_de_grupo(%L::uuid)$$, 'c0000000-0000-0000-0000-000000000001'), '42501', null, 'recibos_de_grupo sin membresía: 42501');
select throws_ok($$select * from app.impresion$$, '42501', null, 'authenticated no lee la tabla de impresiones');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select public.imprimir_recibos(array[gen_random_uuid()])$$, '42501', null, 'anon no imprime');
reset role;
select throws_ok($$update app.impresion set impreso_por = null$$, '42501', 'el registro de impresiones es append-only', 'el registro no se actualiza');
select throws_ok($$delete from app.impresion$$, '42501', 'el registro de impresiones es append-only', 'ni se borra');

select * from finish();
rollback;
