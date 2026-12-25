-- imprimir_recibos se reescribe en dos migraciones (calendario_hojas y egresos). Esta prueba falla si cualquiera de las dos mitades se pierde:
-- (1) el comprobante EG se imprime; (2) un AH cobrado el 28-dic-2026 imprime la semana 1 y la gestión 2027 (calendario operativo, no ISO);
-- (3) la semana y la gestión impresas son las guardadas: si luego cambia el inicio de la gestión, la reimpresión no se recalcula.
begin;
select plan(15);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$ ;
select set_config('test.hoy', '2026-12-28', true);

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
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
grant execute on function pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux() to authenticated;

select pg_temp.adm();
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('5', 'Gastos', 'deudora', 'gasto', false, false),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false), ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false),
  ('51', 'Gastos generales', 'deudora', 'gasto', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('MATER', 'Material de escritorio', 'egreso', 'EG', null, false, true);
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('MATER', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'juan'), date '2026-12-01');
-- KAR-03: estas pruebas no ejercitan el bloqueo por nivelación (eso es la 104): sus vehículos están exentos de las gestiones 2020-2030.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g;
create temp table res (k text primary key, r jsonb);
grant all on res to authenticated;

-- Cobro el 28-dic-2026 (semana 1 de 2027 con ahorro) y un egreso del mismo día.
select pg_temp.aux();
set local role authenticated;
insert into res select 'cobro', public.cobrar_hojas('c0000000-0000-0000-0000-000000000001', (select v from ids where k = 'v1'), array['2026-12-28']::date[], 10, 100);
reset role;
select pg_temp.con();
set local role authenticated;
insert into res select 'eg', public.registrar_egreso('c1', '{"caja":"ING","concepto":"MATER","importe":25.5,"beneficiario":"Tiqueo Ortiz","glosa":"Papel","respaldo":"F-1"}');
create temp table imp as select public.imprimir_recibos(array[
  (select (x ->> 'operacion_id')::uuid from res, jsonb_array_elements(r -> 'recibos') x where k = 'cobro' and x ->> 'serie' = 'HR'),
  (select (x ->> 'operacion_id')::uuid from res, jsonb_array_elements(r -> 'recibos') x where k = 'cobro' and x ->> 'serie' = 'AH'),
  (select (r ->> 'operacion_id')::uuid from res where k = 'eg')]) r;
grant select on imp to authenticated;

-- Mitad egresos: el EG se imprime con su detalle.
select is((select r -> 2 ->> 'serie' from imp), 'EG', 'el comprobante EG se imprime');
select is((select r -> 2 ->> 'beneficiario' from imp), 'Tiqueo Ortiz', '... con su beneficiario');
select is((select (r -> 2 ->> 'total')::numeric from imp), 25.5::numeric, '... y su importe');
select is((select r -> 2 ->> 'caja_codigo' from imp), 'ING', '... y su caja');
select is((select r -> 2 ->> 'fecha' from imp), '2026-12-28', '... con la fecha del día');
-- Mitad calendario: AH y HR del 28-dic-2026 son la semana 1 de 2027, no la 53 de 2026 (ISO).
select is((select r -> 1 ->> 'serie' from imp), 'AH', 'el segundo recibo es el AH');
select is((select (r -> 1 ->> 'semana')::int from imp), 1, 'el AH cobrado el 28-dic-2026 imprime la semana 1');
select is((select (r -> 1 ->> 'gestion')::int from imp), 2027, '... y la gestión 2027');
select is((select (r -> 0 ->> 'semana')::int || '/' || (r -> 0 ->> 'gestion') from imp), '1/2027', 'el HR también: semana 1 de 2027');
-- El detalle de egresos no se filtra a los cobros ni al revés.
select is((select r -> 1 ? 'beneficiario' from imp), false, 'el AH no trae campos de egreso');
select is((select jsonb_array_length(r) from imp), 3, 'tres recibos en una sola llamada');

-- Mitad calendario, parte 2: el 27-dic-2028 no es de ninguna gestión (la 2028 termina el 24-dic y la 2029 empieza el 1-ene-2029): el AH guarda semana y
-- gestión nulas. Si después se configura la gestión 2029 desde el 25-dic-2028, ese día pasa a ser la semana 1, pero la reimpresión sigue en blanco.
reset role;
-- Diciembre está fuera de plazo para el ahorro (prueba 182); aquí se prueba solo la semana guardada, así que se quita ese límite.
create or replace function app.ahorro_cierre(p_org uuid, p_fecha date) returns date language sql stable set search_path = '' as $$ select null::date $$;
select pg_temp.adm();
select public.abrir_gestion(2028);
select set_config('test.hoy', '2028-12-27', true);
select pg_temp.aux();
set local role authenticated;
insert into res select 'hueco', public.cobrar_hojas('c0000000-0000-0000-0000-000000000002', (select v from ids where k = 'v1'), array['2029-01-01']::date[], 10, 100);
reset role;
insert into app.gestion_hojas (org_id, gestion, inicio) values ('aaaaaaaa-0000-0000-0000-000000000001', 2029, '2028-12-25');
select is((select semana from app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', '2028-12-27')), 1, 'con el calendario nuevo, el 27-dic-2028 es la semana 1 de 2029');
select pg_temp.aux();
set local role authenticated;
create temp table imp2 as select public.imprimir_recibos(array[(select (x ->> 'operacion_id')::uuid from res, jsonb_array_elements(r -> 'recibos') x where k = 'hueco' and x ->> 'serie' = 'AH')]) r;
grant select on imp2 to authenticated;
select is((select r -> 0 ->> 'serie' from imp2), 'AH', 'se reimprime el AH del día sin gestión');
select is((select r -> 0 -> 'semana' from imp2), 'null'::jsonb, 'su semana sigue en blanco: no se recalcula con el calendario de hoy');
select is((select r -> 0 -> 'gestion' from imp2), 'null'::jsonb, '... ni su gestión');

select * from finish();
rollback;
