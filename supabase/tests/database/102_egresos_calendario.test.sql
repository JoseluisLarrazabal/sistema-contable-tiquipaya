-- imprimir_recibos se reescribe en dos migraciones (calendario_hojas y egresos). Esta prueba falla si cualquiera de las dos mitades se pierde:
-- (1) el comprobante EG se imprime; (2) un AH cobrado el 28-dic-2026 imprime la semana 1 y la gestión 2027 (calendario operativo, no ISO).
begin;
select plan(11);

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
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('MATER', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'juan'), date '2026-12-01');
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

select * from finish();
rollback;
