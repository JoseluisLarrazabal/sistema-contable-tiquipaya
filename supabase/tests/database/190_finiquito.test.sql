begin;
select plan(57);

-- PLA-04, finiquito (docs/plan-planillas.md): personas, sueldos y porcentajes inventados. El «hoy» lo mueve cada paso.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-02-28')::date $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('SEC', 'a0000000-0000-0000-0000-0000000000e1', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.probar(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja Bs', 'deudora', 'activo', false), ('15', 'Anticipos de sueldos', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false), ('21', 'Sueldos por pagar', 'acreedora', 'pasivo', true), ('22', 'Retenciones por pagar', 'acreedora', 'pasivo', false), ('23', 'Beneficios por pagar', 'acreedora', 'pasivo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false), ('31', 'Apertura', 'acreedora', 'patrimonio', false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', false),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Sueldos', 'deudora', 'gasto', false), ('52', 'Bonos', 'deudora', 'gasto', false), ('53', 'Aguinaldos', 'deudora', 'gasto', false), ('54', 'Indemnizaciones', 'deudora', 'gasto', false), ('55', 'Desahucios', 'deudora', 'gasto', false), ('56', 'Vacaciones', 'deudora', 'gasto', false), ('57', 'Otros pagos', 'deudora', 'gasto', false)) m (codigo, nombre, nat, clase, aux)
order by length(m.codigo), m.codigo;
insert into app.centro_costo (org_id, codigo, nombre, vigente_desde) values ('aaaaaaaa-0000-0000-0000-000000000001', 'ADMIN', 'Administración', '2027-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'RC', 'TR', 'CXC', 'CXP']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.marcar_cuenta_deuda('15', 'cobrar');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.marcar_cuenta_deuda('23', 'pagar');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');

select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select app.contabilizar_operacion(app.registrar_operacion('{"idempotency_key":"fondo","sentido":"entrada","caja":"ING","lineas":[{"concepto":"LIBRE","cantidad":1,"importe":9000}]}', false));

insert into app.persona (id, org_id, codigo, nombre, documento, tipo, es_trabajador) values
  ('c0000000-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'T1', 'Ana Prueba', '1001', 'natural', true),
  ('c0000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'T2', 'Beto Prueba', '1002', 'natural', true),
  ('c0000000-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000001', 'T3', 'Caro Prueba', '1003', 'natural', true);
insert into app.trabajador (id, org_id, persona_id, fecha_ingreso, fecha_retiro) values
  ('d0000000-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', '2024-02-10', '2027-05-20'),
  ('d0000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000002', '2027-01-16', null),
  ('d0000000-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000003', '2026-01-01', '2026-12-31');
insert into app.trabajador_contrato (org_id, trabajador_id, desde, cargo, haber_basico) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', '2024-02-10', 'Auxiliar', 3000),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', '2027-02-01', 'Auxiliar', 3600),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000002', '2027-01-16', 'Portero', 2500);
insert into app.planilla_concepto (org_id, codigo, nombre, clase, modo) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'BONO', 'Bono de puntualidad', 'ingreso', 'fijo'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'APORTE', 'Aporte inventado', 'descuento', 'porcentaje'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'ANTIC', 'Anticipo', 'descuento', 'fijo');
insert into app.parametro_laboral (org_id, codigo, desde, valor) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'SMN', '2027-01-01', 2750),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'APORTE', '2027-02-01', 5);

create temp table r (k text primary key, v jsonb);
grant select on r to authenticated;
select pg_temp.dia('2027-05-25');
update app.persona set direccion = 'Calle Inventada 1' where id = 'c0000000-0000-0000-0000-000000000001';
insert into app.parametro_laboral (org_id, codigo, desde, valor) values ('aaaaaaaa-0000-0000-0000-000000000001', 'APORTE', '2027-01-01', 0);
update app.parametro_laboral set valor = 0 where codigo = 'APORTE';
select pg_temp.como('CON');
select public.guardar_planilla_cuenta('liquido', '21', null), public.guardar_planilla_cuenta('haber', '51', 'ADMIN'), public.guardar_planilla_cuenta('c:BONO', '52', 'ADMIN'), public.guardar_planilla_cuenta('c:APORTE', '22', null);
create function pg_temp.mes(p_mes date) returns void language plpgsql as $$
declare v_id uuid := public.abrir_planilla(p_mes);
begin
  perform public.aprobar_planilla(v_id, public.planilla_ver(v_id) ->> 'huella');
end $$;
select pg_temp.mes('2027-02-01'), pg_temp.mes('2027-03-01'), pg_temp.mes('2027-04-01');
create function pg_temp.ver() returns jsonb language sql as $$ select public.finiquito_ver((select (v ->> 'id')::uuid from r where k = 'fin')) $$;
create function pg_temp.guardar(p text) returns text language sql as $$ select pg_temp.probar(format('select public.guardar_finiquito(%L, %L)', (select v ->> 'id' from r where k = 'fin'), p)) $$;
create function pg_temp.aprobar(p_fecha date, p_huella text default null) returns text language sql as $$
  select pg_temp.probar(format('select public.aprobar_finiquito(%L, %L, %L)', (select v ->> 'id' from r where k = 'fin'), coalesce(p_huella, pg_temp.ver() ->> 'huella'), p_fecha)) $$;

-- ============================================================ borrador y cálculo
select is((select string_agg(x ->> 'nombre', ', ' order by x ->> 'nombre') from jsonb_array_elements(public.finiquitos() -> 'pendientes') x), 'Ana Prueba, Caro Prueba', 'se ofrece a quienes tienen fecha de retiro');
select matches(pg_temp.probar($$select public.abrir_finiquito('d0000000-0000-0000-0000-000000000002')$$), 'con fecha de retiro', 'quien sigue trabajando no tiene finiquito');
insert into r select 'fin', jsonb_build_object('id', public.abrir_finiquito('d0000000-0000-0000-0000-000000000001'));
select is(public.abrir_finiquito('d0000000-0000-0000-0000-000000000001')::text, (select v ->> 'id' from r where k = 'fin'), 'abrir otra vez lleva al mismo');
select matches(pg_temp.ver() ->> 'error', 'motivo del retiro', 'falta el motivo');
select is(pg_temp.guardar('{"motivo":"Retiro forzoso","forzoso":true,"vacacion_dias":37.5}'), 'ok', 'se guardan los datos');
select matches(pg_temp.ver() ->> 'error', 'INDEMNIZACION_DIAS, AGUINALDO_DIAS, DESAHUCIO_MESES', 'los mínimos y los meses son parámetros');
insert into app.parametro_laboral (org_id, codigo, desde, valor) values ('aaaaaaaa-0000-0000-0000-000000000001', 'INDEMNIZACION_DIAS', '2027-01-01', 90), ('aaaaaaaa-0000-0000-0000-000000000001', 'AGUINALDO_DIAS', '2027-01-01', 90), ('aaaaaaaa-0000-0000-0000-000000000001', 'DESAHUCIO_MESES', '2027-01-01', 3);
select is(pg_temp.ver() ->> 'error', null, 'con todo, sin errores');
select is((select jsonb_build_array(x -> 'anios', x -> 'meses', x -> 'dias') from (select pg_temp.ver() -> 'resultado') y (x)), '[3, 3, 11]'::jsonb, 'del 10/02/2024 al 20/05/2027: 3 años, 3 meses y 11 días');
select is(pg_temp.ver() -> 'resultado' ->> 'promedio', '3600.00', 'promedio de febrero, marzo y abril; mayo, incompleto, no entra');
select is(jsonb_array_length(pg_temp.ver() -> 'resultado' -> 'planillas'), 3, 'y dice de qué meses');
select is((select jsonb_build_array(x -> 'desahucio', x -> 'indemnizacion', x -> 'aguinaldo', x -> 'vacacion', x -> 'liquido') from (select pg_temp.ver() -> 'resultado') y (x)),
  '[10800.00, 11810.00, 1400.00, 4500.00, 28510.00]'::jsonb, 'desahucio 3 × 3.600; indemnización 10.800 + 900 + 110; aguinaldo 4 meses y 20 días; vacación 1 mes y 7,5 días');
select is(pg_temp.ver() -> 'resultado' ->> 'domicilio', 'Calle Inventada 1', 'el domicilio sale de la ficha');
select is(pg_temp.guardar('{"motivo":"Renuncia","forzoso":false,"promedio":3000,"promedio_motivo":"Planillas de papel"}'), 'ok', 'renuncia y promedio a mano');
select is((select jsonb_build_array(x -> 'desahucio', x -> 'indemnizacion', x -> 'planillas') from (select pg_temp.ver() -> 'resultado') y (x)), '[0, 9841.67, []]'::jsonb, 'sin desahucio; 9.000 + 750 + 91,67');
select matches(pg_temp.guardar('{"motivo":"Renuncia","forzoso":false,"promedio":3000}'), 'de dónde sale', 'el promedio a mano lleva su motivo');
select matches(pg_temp.guardar('{"motivo":"Renuncia"}'), 'forzoso', 'dice si fue forzoso');
select matches(pg_temp.guardar('{"motivo":"Renuncia","forzoso":false,"otros":[{"nombre":"X","importe":-1}]}'), 'fuera de rango', 'sin importes negativos');
select matches(pg_temp.guardar('{"motivo":"Renuncia","forzoso":false,"sueldo":1}'), 'sueldo', 'sin datos de más');

-- ============================================================ aprobar
insert into r select 'antic', public.crear_obligacion_sin_efectivo('antic', '{"tipo":"cobrar","persona_id":"c0000000-0000-0000-0000-000000000001","cuenta":"15","contrapartida":{"cuenta":"31"},"moneda":"BOB","importe":400,"fecha":"2027-04-20","descripcion":"Anticipo"}');
insert into r select 'otra', public.crear_obligacion_sin_efectivo('otra', '{"tipo":"cobrar","persona_id":"c0000000-0000-0000-0000-000000000002","cuenta":"15","contrapartida":{"cuenta":"31"},"moneda":"BOB","importe":400,"fecha":"2027-04-20","descripcion":"Anticipo"}');
select matches(pg_temp.guardar(format('{"motivo":"Retiro","forzoso":true,"descuentos":[{"nombre":"Anticipo","importe":100,"obligacion_id":"%s"}]}', (select v ->> 'obligacion_id' from r where k = 'otra'))), 'de la misma persona', 'no se descuenta la deuda de otro');
select is(pg_temp.guardar(format('{"motivo":"Retiro","forzoso":true,"descuentos":[{"nombre":"Anticipo","importe":450,"obligacion_id":"%s"}]}', (select v ->> 'obligacion_id' from r where k = 'antic'))), 'ok', 'un descuento mayor que la deuda');
select matches(pg_temp.ver() ->> 'error', 'solo tiene Bs 400.00 por descontar', 'se ve como error antes de aprobar');
select is(pg_temp.guardar(format('{"motivo":"Retiro forzoso","forzoso":true,"vacacion_dias":37.5,"otros":[{"nombre":"Devolución","importe":90}],"descuentos":[{"nombre":"Anticipo","importe":400,"obligacion_id":"%s"},{"nombre":"Llaves","importe":50}]}', (select v ->> 'obligacion_id' from r where k = 'antic'))), 'ok', 'otros pagos y descuentos');
select matches(pg_temp.aprobar('2027-05-20'), 'cuenta de: aguinaldos, beneficios por pagar, desahucios', 'sin cuentas no se aprueba');
select public.guardar_planilla_cuenta('beneficios', '23', null), public.guardar_planilla_cuenta('finiquito_descuentos', '22', null);
select public.guardar_planilla_cuenta(k, c, 'ADMIN') from (values ('aguinaldo', '53'), ('indemnizacion', '54'), ('desahucio', '55'), ('vacacion', '56'), ('finiquito_otros', '57')) x (k, c);
select matches(pg_temp.aprobar('2027-05-19'), 'entre el retiro', 'el asiento no va antes del retiro');
select matches(pg_temp.aprobar('2027-05-26'), 'entre el retiro', 'ni después de hoy');
select matches(pg_temp.aprobar('2027-05-20', 'x'), 'El cálculo cambió', 'se aprueba lo que vio quien aprueba');
select is(pg_temp.aprobar('2027-05-20'), 'ok', 'se aprueba');
select pg_temp.flush();
select results_eq($$select c.codigo, sum(l.debe), sum(l.haber) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.asiento_id = (select f.asiento_id from app.finiquito f) group by 1 order by 1$$,
  $$values ('15', 0.00, 400.00), ('22', 0.00, 50.00), ('23', 0.00, 28150.00), ('53', 1400.00, 0.00), ('54', 11810.00, 0.00), ('55', 10800.00, 0.00), ('56', 4500.00, 0.00), ('57', 90.00, 0.00)$$, 'cada rubro en su cuenta: gasto 28.600; por pagar 28.150; anticipo 400 y otros 50');
update app.parametro_laboral set valor = 1 where codigo = 'DESAHUCIO_MESES';
select is(pg_temp.ver() -> 'resultado' ->> 'liquido', '28150.00', 'lo aprobado queda congelado');
select matches(pg_temp.guardar('{"motivo":"Renuncia","forzoso":false}'), 'ya no se puede cambiar', 'y no se edita');
select matches(pg_temp.probar(format('select public.anular_asiento_obligacion(%L, %L)', (select f.asiento_id from app.finiquito f), 'por error')), 'es de un finiquito', 'desde Cuentas no se anula');

-- ============================================================ anular
insert into r select 'pago', public.cobrar_pagar_obligacion('pago', jsonb_build_object('obligacion_id', (select f.obligacion_id from app.finiquito f), 'caja', 'ING', 'importe', 1000));
select is(public.finiquitos() -> 'lista' -> 0 ->> 'por_pagar', '27150.00', 'dice cuánto falta pagar');
select matches(pg_temp.probar(format('select public.anular_finiquito(%L, %L)', (select v ->> 'id' from r where k = 'fin'), 'mal')), 'Ya hay pagos', 'con un pago no se anula');
select public.anular_recibos(array[(select (v ->> 'operacion_id')::uuid from r where k = 'pago')], 'pago repetido');
select is(pg_temp.probar(format('select public.anular_finiquito(%L, %L)', (select v ->> 'id' from r where k = 'fin'), 'mal calculado')), 'ok', 'sin pagos, se anula');
select pg_temp.flush();
select is((select sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo between '53' and '57'), 0.00, 'y no queda gasto');
select isnt(public.abrir_finiquito('d0000000-0000-0000-0000-000000000001')::text, (select v ->> 'id' from r where k = 'fin'), 'se puede volver a hacer');

-- ============================================================ mínimos: 90 días no alcanzan para la indemnización, 91 sí
update app.trabajador set fecha_ingreso = '2027-03-01', fecha_retiro = '2027-05-29' where id = 'd0000000-0000-0000-0000-000000000003';
insert into r select 'caro', jsonb_build_object('id', public.abrir_finiquito('d0000000-0000-0000-0000-000000000003'));
create function pg_temp.de(p text) returns jsonb language sql as $$ select public.finiquito_ver((select (v ->> 'id')::uuid from r where k = p)) $$;
select public.guardar_finiquito((select (v ->> 'id')::uuid from r where k = 'caro'), '{"motivo":"Renuncia","forzoso":false,"promedio":3600,"promedio_motivo":"Contrato"}');
select is((select jsonb_build_array(x -> 'indemnizacion', x -> 'aguinaldo') from (select pg_temp.de('caro') -> 'resultado') y (x)), '[0, 0]'::jsonb, '90 días de calendario: ni indemnización ni aguinaldo');
select matches(pg_temp.de('caro') ->> 'aviso', 'Trabajó 90 días: no llega al mínimo para la indemnización', 'y lo dice');
update app.trabajador set fecha_retiro = '2027-05-30' where id = 'd0000000-0000-0000-0000-000000000003';
select is((select jsonb_build_array(x -> 'indemnizacion', x -> 'aguinaldo') from (select pg_temp.de('caro') -> 'resultado') y (x)), '[900.00, 900.00]'::jsonb, '91 días, tres meses completos: las dos cosas');

-- ============================================================ aguinaldo en la planilla o en el finiquito, nunca en los dos ni en ninguno
select pg_temp.dia('2027-12-29');
select pg_temp.mes('2027-09-01'), pg_temp.mes('2027-10-01'), pg_temp.mes('2027-11-01'), pg_temp.mes('2027-12-01');
create function pg_temp.aguinaldo() returns uuid language plpgsql as $$
declare v_id uuid := public.abrir_planilla('2027-12-01', 'aguinaldo');
begin
  perform public.aprobar_planilla(v_id, public.planilla_ver(v_id) ->> 'huella');
  return v_id;
end $$;
insert into r select 'agui', jsonb_build_object('id', pg_temp.aguinaldo());
update app.trabajador set fecha_retiro = '2027-12-28' where id = 'd0000000-0000-0000-0000-000000000002';
insert into r select 'beto', jsonb_build_object('id', public.abrir_finiquito('d0000000-0000-0000-0000-000000000002'));
select public.guardar_finiquito((select (v ->> 'id')::uuid from r where k = 'beto'), '{"motivo":"Renuncia","forzoso":false}');
select is(pg_temp.de('beto') -> 'resultado' ->> 'aguinaldo', '0', 'ya cobró el aguinaldo en la planilla: el finiquito no lo repite');
select matches(pg_temp.de('beto') ->> 'aviso', 'por 345 días; trabajó 343', 'y dice por cuántos días se pagó');
select matches(pg_temp.de('beto') ->> 'aviso', 'planilla de diciembre de 2027 se aprobaron 30 días y trabajó 28', 'también avisa los días de sueldo pagados de más');
create function pg_temp.aprobar_beto() returns text language sql as $$
  select pg_temp.probar(format('select public.aprobar_finiquito(%L, %L, %L)', (select v ->> 'id' from r where k = 'beto'), pg_temp.de('beto') ->> 'huella', '2027-12-28')) $$;
select is(pg_temp.aprobar_beto(), 'ok', 'se aprueba el finiquito');
select matches(pg_temp.probar(format('select public.anular_planilla(%L, %L)', (select v ->> 'id' from r where k = 'agui'), 'mal')), 'anula primero ese finiquito', 'el aguinaldo del que depende un finiquito no se anula');
select public.anular_finiquito((select (v ->> 'id')::uuid from r where k = 'beto'), 'se rehace');
select is(pg_temp.probar(format('select public.anular_planilla(%L, %L)', (select v ->> 'id' from r where k = 'agui'), 'mal')), 'ok', 'sin finiquito, sí');
update r set v = jsonb_build_object('id', public.abrir_finiquito('d0000000-0000-0000-0000-000000000002')) where k = 'beto';
select public.guardar_finiquito((select (v ->> 'id')::uuid from r where k = 'beto'), '{"motivo":"Renuncia","forzoso":false}');
select is(pg_temp.de('beto') -> 'resultado' ->> 'aguinaldo', '2381.95', 'sin planilla de aguinaldo va en el finiquito: 11 meses y 13 días');
select is(pg_temp.aprobar_beto(), 'ok', 'se aprueba con su aguinaldo');
select matches(pg_temp.probar($$select public.guardar_trabajador_fechas('d0000000-0000-0000-0000-000000000002', null, '2028-01-05')$$), 'finiquito aprobado', 'con el finiquito aprobado no se cambian sus fechas');
update app.trabajador set fecha_retiro = '2028-01-05' where id = 'd0000000-0000-0000-0000-000000000002';
update r set v = jsonb_build_object('id', public.abrir_planilla('2027-12-01', 'aguinaldo')) where k = 'agui';
select is((select jsonb_build_array(x -> 'resultado' -> 'liquido', x -> 'aviso') from jsonb_array_elements(public.planilla_ver((select (v ->> 'id')::uuid from r where k = 'agui')) -> 'lineas') x),
  '[0, "Su aguinaldo de este año ya está en su finiquito."]'::jsonb, 'aunque cambie la fecha de retiro, no se paga otra vez');
select pg_temp.flush();

-- ============================================================ quién
create function pg_temp.ve(p_rol text) returns text language plpgsql as $$
begin perform pg_temp.como(p_rol); return pg_temp.probar('select public.finiquitos()'); end $$;
create function pg_temp.en_bitacora(p_rol text) returns int language plpgsql as $$
begin
  perform pg_temp.como(p_rol);
  return (select count(*) from jsonb_array_elements(public.bitacora(p_limite => 200) -> 'filas') f where f ->> 'objeto' = 'finiquito');
end $$;
select is(pg_temp.ve(q.rol), '42501: rol insuficiente', q.rol || ' no ve finiquitos') from quien q where q.rol in ('AUX', 'SEC', 'VEN', 'FIS') order by q.rol;
select is(pg_temp.en_bitacora(q.rol), 0, q.rol || ' tampoco en la bitácora') from quien q where q.rol = 'VEN';
select throws_ok($$select pg_temp.en_bitacora('FIS')$$, '42501', null, 'FIS no entra a la bitácora (CTO, 30-dic)');
select cmp_ok(pg_temp.en_bitacora('CON'), '>', 0, 'Contabilidad sí');
select pg_temp.como('ADM-B');
select is(pg_temp.ver(), null, 'otra organización no lo ve');

select * from finish();
rollback;
