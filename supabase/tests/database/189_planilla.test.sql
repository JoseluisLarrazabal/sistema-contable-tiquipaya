begin;
select plan(85);

-- PLA-02 y PLA-03 (docs/plan-planillas.md): personas, sueldos y porcentajes inventados. El «hoy» lo mueve cada paso.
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
create function pg_temp.huella(p text) returns text language sql as $$ select public.planilla_ver(p::uuid) ->> 'huella' $$;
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
  ('d0000000-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', '2026-03-10', null),
  ('d0000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000002', '2027-01-16', null),
  ('d0000000-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000003', '2026-01-01', '2026-12-31');
insert into app.trabajador_contrato (org_id, trabajador_id, desde, cargo, haber_basico) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', '2026-03-10', 'Auxiliar', 3000),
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
create function pg_temp.fila(p text, p_nombre text) returns jsonb language sql as $$
  select x -> 'resultado' from jsonb_array_elements(public.planilla_ver((select (v ->> 'id')::uuid from r where k = p)) -> 'lineas') x where x -> 'resultado' ->> 'nombre' = p_nombre $$;

-- ============================================================ días de un mes de 30
select is(app.planilla_dias('2027-01-01', '2026-03-10', null), 30, 'el mes completo son 30 días aunque tenga 31');
select is(app.planilla_dias('2027-02-01', '2026-03-10', null), 30, 'febrero también son 30');
select is(app.planilla_dias('2027-01-01', '2027-01-16', null), 15, 'quien entra el 16 trabaja 15');
select is(app.planilla_dias('2027-01-01', '2027-01-31', null), 1, 'quien entra el 31 trabaja 1');
select is(app.planilla_dias('2027-01-01', '2026-01-01', '2027-01-10'), 10, 'quien se retira el 10 trabajó 10');
select is(app.planilla_dias('2027-02-01', '2026-01-01', '2027-02-28'), 30, 'quien se retira el último día trabajó el mes completo');
select is(app.planilla_dias('2027-01-01', '2027-01-05', '2027-01-10'), 6, 'entra y se retira el mismo mes');

-- ============================================================ borrador
select pg_temp.como('CON');
select matches(pg_temp.probar($$select public.abrir_planilla('2027-03-01')$$), '^P0001: Elige un mes que ya empezó', 'un mes futuro no se abre');
select matches(pg_temp.probar($$select public.abrir_planilla('2027-01-15')$$), '^P0001: Elige un mes', 'el mes va por su primer día');
select matches(pg_temp.probar($$select public.abrir_planilla('2026-12-01')$$), '^P0001: El sistema empieza en 2027', 'nada anterior a 2027');
insert into r select 'ene', jsonb_build_object('id', public.abrir_planilla('2027-01-01'));
select is(public.abrir_planilla('2027-01-01')::text, (select v ->> 'id' from r where k = 'ene'), 'abrir otra vez el mismo mes lleva a la misma planilla');
select is((select count(*)::int from jsonb_array_elements(public.planilla_ver((select (v ->> 'id')::uuid from r where k = 'ene')) -> 'lineas')), 2, 'entran quienes trabajaron ese mes: la retirada en diciembre no');
select is(pg_temp.fila('ene', 'Ana Prueba') ->> 'haber', '3000.00', 'enero usa el haber de enero, no el aumento de febrero');
select is(pg_temp.fila('ene', 'Beto Prueba') ->> 'haber', '1250.00', 'quien entró el 16 cobra 15 días: 2.500 ÷ 30 × 15');
select is((select x ->> 'error' from jsonb_array_elements(public.planilla_ver((select (v ->> 'id')::uuid from r where k = 'ene')) -> 'lineas') x where x -> 'resultado' ->> 'nombre' = 'Ana Prueba'),
  'Falta el porcentaje de «Aporte inventado» para este mes.', 'sin parámetro vigente, el error va en la fila');
select matches((select x ->> 'aviso' from jsonb_array_elements(public.planilla_ver((select (v ->> 'id')::uuid from r where k = 'ene')) -> 'lineas') x where x -> 'resultado' ->> 'nombre' = 'Beto Prueba'),
  'menor al salario mínimo', 'el salario mínimo es un aviso');
select matches(pg_temp.probar(format('select public.aprobar_planilla(%L, %L)', (select v ->> 'id' from r where k = 'ene'), 'x')), '^P0001: Ana Prueba: Falta el porcentaje', 'con un error no se aprueba');
insert into app.parametro_laboral (org_id, codigo, desde, valor) values ('aaaaaaaa-0000-0000-0000-000000000001', 'APORTE', '2027-01-01', 10);

-- Un anticipo de Bs 400, por cobrar en Cuentas.
insert into r select 'antic', public.crear_obligacion_sin_efectivo('antic', '{"tipo":"cobrar","persona_id":"c0000000-0000-0000-0000-000000000001","cuenta":"15","contrapartida":{"cuenta":"31"},"moneda":"BOB","importe":400,"fecha":"2027-01-20","descripcion":"Anticipo"}');
create function pg_temp.linea(p_t int, p_dias int, p_nov text) returns text language sql as $$
  select pg_temp.probar(format('select public.guardar_planilla_linea(%L, %L, %L, %L)', (select v ->> 'id' from r where k = 'ene'), 'd0000000-0000-0000-0000-00000000000' || p_t, p_dias,
    replace(p_nov, '@D', (select v ->> 'obligacion_id' from r where k = 'antic')))) $$;
select is(pg_temp.linea(1, null, '[{"concepto":"BONO","importe":200},{"concepto":"ANTIC","importe":150,"obligacion_id":"@D"}]'), 'ok', 'bono y descuento del anticipo');
select matches(pg_temp.linea(2, null, '[{"concepto":"ANTIC","importe":150,"obligacion_id":"@D"}]'), 'de la misma persona', 'no se descuenta la deuda de otro');
select matches(pg_temp.linea(1, null, '[{"concepto":"BONO","importe":5,"obligacion_id":"@D"}]'), 'solo un descuento', 'un ingreso no baja una deuda');
select matches(pg_temp.linea(1, null, '[{"concepto":"APORTE","importe":5}]'), 'se calcula solo', 'un porcentaje no se escribe a mano');
select matches(pg_temp.linea(1, null, '[{"concepto":"BONO","importe":-5}]'), 'fuera de rango', 'sin importes negativos');
select matches(pg_temp.linea(1, 31, '[]'), 'de 0 a 30', 'hasta 30 días');
select matches(pg_temp.linea(3, null, '[]'), 'no trabajó ese mes', 'quien no trabajó ese mes no entra');
select is((select jsonb_build_array(f -> 'ganado', f -> 'descuentos', f -> 'liquido') from pg_temp.fila('ene', 'Ana Prueba') f), '[3200.00, 470.00, 2730.00]'::jsonb,
  '3.000 + 200 de bono; 10 % sobre lo ganado (320) y 150 de anticipo: quedan 2.730');

-- Los días escritos a mano mandan, pero si pasan de lo que dan las fechas se avisa; vacíos, siguen a las fechas.
select is(pg_temp.linea(1, 30, '[{"concepto":"BONO","importe":200},{"concepto":"ANTIC","importe":150,"obligacion_id":"@D"}]'), 'ok', 'días escritos a mano');
update app.trabajador set fecha_retiro = '2027-01-10' where id = 'd0000000-0000-0000-0000-000000000001';
create function pg_temp.fila_ene(p text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.planilla_ver((select (v ->> 'id')::uuid from r where k = 'ene')) -> 'lineas') x where x -> 'resultado' ->> 'nombre' = p $$;
select matches(pg_temp.fila_ene('Ana Prueba') ->> 'aviso', 'Se escribieron 30 días y sus fechas de ingreso y retiro dan 10', 'un retiro posterior se avisa');
select is(pg_temp.linea(1, null, '[{"concepto":"BONO","importe":200},{"concepto":"ANTIC","importe":450,"obligacion_id":"@D"}]'), 'ok', 'días vacíos');
select is(pg_temp.fila('ene', 'Ana Prueba') ->> 'dias', '10', 'vacíos, bajan solos con el retiro');
update app.trabajador set fecha_retiro = null where id = 'd0000000-0000-0000-0000-000000000001';
select matches(pg_temp.fila_ene('Ana Prueba') ->> 'error', 'solo tiene Bs 400.00 por descontar', 'descontar más que la deuda se ve en la fila');
update app.planilla_concepto set modo = 'porcentaje' where codigo = 'BONO';
insert into app.parametro_laboral (org_id, codigo, desde, valor) values ('aaaaaaaa-0000-0000-0000-000000000001', 'BONO', '2027-01-01', 1);
select matches(pg_temp.fila_ene('Ana Prueba') ->> 'error', 'Cambió un concepto', 'un concepto que cambió no se pierde en silencio');
update app.planilla_concepto set modo = 'fijo' where codigo = 'BONO';
select is(pg_temp.linea(1, null, '[{"concepto":"BONO","importe":200},{"concepto":"ANTIC","importe":150,"obligacion_id":"@D"}]'), 'ok', 'se corrige');

-- ============================================================ aprobar
select matches(pg_temp.probar(format('select public.aprobar_planilla(%L, %L)', (select v ->> 'id' from r where k = 'ene'), pg_temp.huella((select v ->> 'id' from r where k = 'ene')))), 'Falta elegir la cuenta de: .*Aporte inventado', 'sin cuentas no se aprueba');
select is(pg_temp.probar($$select public.guardar_planilla_cuenta('liquido', '21', null), public.guardar_planilla_cuenta('haber', '51', 'ADMIN'), public.guardar_planilla_cuenta('c:BONO', '52', 'ADMIN'), public.guardar_planilla_cuenta('c:APORTE', '22', null)$$), 'ok', 'se eligen las cuentas');
select matches(pg_temp.probar($$select public.guardar_planilla_cuenta('liquido', '22', null)$$), 'marcada como deuda por pagar', 'los sueldos por pagar llevan el saldo por persona');
select matches(pg_temp.probar($$select public.guardar_planilla_cuenta('haber', '22', null)$$), 'cuenta de gasto', 'el sueldo es un gasto');
select matches(pg_temp.probar(format('select public.aprobar_planilla(%L, %L)', (select v ->> 'id' from r where k = 'ene'), 'x')), 'El cálculo cambió', 'se aprueba lo que vio quien aprueba');
insert into r select 'ok', public.aprobar_planilla((select (v ->> 'id')::uuid from r where k = 'ene'), pg_temp.huella((select v ->> 'id' from r where k = 'ene')));
select pg_temp.flush();
select is((select v ->> 'fecha' from r where k = 'ok'), '2027-01-31', 'el asiento lleva el último día del mes');
select results_eq($$select c.codigo, sum(l.debe), sum(l.haber) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.asiento_id = (select (v ->> 'asiento_id')::uuid from r where k = 'ok') group by 1 order by 1$$,
  $$values ('15', 0.00, 150.00), ('21', 0.00, 3855.00), ('22', 0.00, 445.00), ('51', 4250.00, 0.00), ('52', 200.00, 0.00)$$,
  'gasto 4.450; por pagar 3.855 (2.730 + 1.125), retenido 445 (320 + 125) y anticipo 150');
select is((select saldo from app.obligacion_resumen('aaaaaaaa-0000-0000-0000-000000000001', array[(select (v ->> 'obligacion_id')::uuid from r where k = 'antic')])), 250.00, 'del anticipo quedan 250');
select is((select array_agg(d.importe order by d.importe) from app.obligacion d where d.tipo = 'pagar'), array[1125.00, 2730.00], 'una deuda por pagar por cada trabajador');
insert into app.trabajador_contrato (org_id, trabajador_id, desde, cargo, haber_basico) values ('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', '2027-01-01', 'Otro', 9999);
update app.parametro_laboral set valor = 50 where codigo = 'APORTE';
select is(pg_temp.fila('ene', 'Ana Prueba') ->> 'liquido', '2730.00', 'un haber o un porcentaje nuevo no altera el mes aprobado');
select matches(pg_temp.linea(1, 10, '[]'), 'ya no se puede cambiar', 'aprobada no se edita');
select matches(pg_temp.probar(format('select public.anular_asiento_obligacion(%L, %L)', (select v ->> 'asiento_id' from r where k = 'ok'), 'por error')), 'es de una planilla', 'desde Cuentas no se anula el asiento de todos');

-- ============================================================ pagar no repite el gasto
insert into r select 'pago', public.cobrar_pagar_obligacion('pago', jsonb_build_object('obligacion_id', (select d.id from app.obligacion d where d.tipo = 'pagar' and d.importe = 1125), 'caja', 'ING', 'importe', 1125));
select is((select sum(l.debe) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.clase = 'gasto'), 4450.00, 'pagar un sueldo no crea otro gasto');
select is((select x ->> 'por_pagar' from jsonb_array_elements(public.planillas()) x), '2730.00', 'la planilla dice cuánto falta pagar');
select matches(pg_temp.probar(format('select public.anular_planilla(%L, %L)', (select v ->> 'id' from r where k = 'ene'), 'mal')), 'Ya hay pagos', 'con un pago no se anula');
select public.anular_recibos(array[(select (v ->> 'operacion_id')::uuid from r where k = 'pago')], 'pago repetido');
select is(pg_temp.probar(format('select public.anular_planilla(%L, %L)', (select v ->> 'id' from r where k = 'ene'), 'mal calculada')), 'ok', 'anulado el pago, se anula la planilla');
select pg_temp.flush();
select is((select sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.asiento a on a.id = l.asiento_id where c.clase = 'gasto' and a.fecha <= '2027-01-31'), 0.00, 'enero queda sin gasto de sueldos');
select is((select saldo from app.obligacion_resumen('aaaaaaaa-0000-0000-0000-000000000001', array[(select (v ->> 'obligacion_id')::uuid from r where k = 'antic')])), 400.00, 'el anticipo vuelve a deberse entero');
select isnt(public.abrir_planilla('2027-01-01')::text, (select v ->> 'id' from r where k = 'ene'), 'el mes se puede volver a hacer');

-- ============================================================ aguinaldo
select is(app.dias_360('2027-01-01', '2027-12-31'), 360, 'el año entero son 360 días');
select is(app.dias_360('2027-01-16', '2027-12-31'), 345, 'quien entró el 16 de enero tiene 345');
select is(app.dias_360('2024-02-10', '2027-02-28'), 1101, 'tres años y 21 días, con febrero de 30');
select pg_temp.como('CON');
select pg_temp.dia('2027-12-20');
update app.parametro_laboral set valor = 10 where codigo = 'APORTE';
create function pg_temp.mes(p_mes date) returns void language plpgsql as $$
declare v_id uuid := public.abrir_planilla(p_mes);
begin
  if p_mes = '2027-10-01' then
    perform public.guardar_planilla_linea(v_id, 'd0000000-0000-0000-0000-000000000001', null, '[{"concepto":"BONO","importe":300}]');
  end if;
  perform public.aprobar_planilla(v_id, public.planilla_ver(v_id) ->> 'huella');
end $$;
select pg_temp.mes('2027-09-01'), pg_temp.mes('2027-10-01');
select matches(pg_temp.probar($$select public.abrir_planilla('2027-11-01', 'aguinaldo')$$), '^P0001: Elige un mes', 'el aguinaldo va en diciembre');
insert into r select 'agui', jsonb_build_object('id', public.abrir_planilla('2027-12-01', 'aguinaldo'));
select isnt(public.abrir_planilla('2027-12-01')::text, (select v ->> 'id' from r where k = 'agui'), 'la de sueldos de diciembre es otra');
create function pg_temp.agui(p_nombre text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.planilla_ver((select (v ->> 'id')::uuid from r where k = 'agui')) -> 'lineas') x where x -> 'resultado' ->> 'nombre' = p_nombre $$;
select matches(pg_temp.agui('Ana Prueba') ->> 'error', 'AGUINALDO_DIAS', 'el mínimo de días es un parámetro');
insert into app.parametro_laboral (org_id, codigo, desde, valor) values ('aaaaaaaa-0000-0000-0000-000000000001', 'AGUINALDO_DIAS', '2027-01-01', 90);
select matches(pg_temp.agui('Ana Prueba') ->> 'error', 'No hay tres meses', 'con dos planillas no hay promedio');
update app.trabajador_contrato set haber_basico = 9000 where trabajador_id = 'd0000000-0000-0000-0000-000000000001' and desde = '2027-02-01';
-- Agosto se aprueba con 29 días y noviembre se aprueba y se anula: ninguno entra al promedio.
insert into r select 'ago', jsonb_build_object('id', public.abrir_planilla('2027-08-01'));
select public.guardar_planilla_linea((select (v ->> 'id')::uuid from r where k = 'ago'), 'd0000000-0000-0000-0000-000000000001', 29, '[]');
select pg_temp.mes('2027-08-01'), pg_temp.mes('2027-11-01');
select public.anular_planilla((select x ->> 'id' from jsonb_array_elements(public.planillas()) x where x ->> 'mes' = '2027-11-01')::uuid, 'mal hecha');
select matches(pg_temp.agui('Ana Prueba') ->> 'error', 'No hay tres meses', 'un mes de 29 días y uno anulado no cuentan');
update app.trabajador_contrato set haber_basico = 3600 where trabajador_id = 'd0000000-0000-0000-0000-000000000001' and desde = '2027-02-01';
select pg_temp.mes('2027-07-01');
select matches(pg_temp.agui('Ana Prueba') ->> 'aviso', 'no usa noviembre de 2027', 'si falta el último mes, se avisa que el promedio usa otros');
select pg_temp.mes('2027-11-01');
select is(pg_temp.agui('Ana Prueba') ->> 'aviso', null, 'con noviembre aprobado ya no hay aviso');
update app.trabajador set fecha_retiro = '2027-12-31' where id = 'd0000000-0000-0000-0000-000000000003';
select is(pg_temp.agui('Caro Prueba'), null, 'quien se retira hasta el 31 de diciembre cobra el aguinaldo en su finiquito');
update app.trabajador set fecha_retiro = '2026-12-31' where id = 'd0000000-0000-0000-0000-000000000003';
select is(pg_temp.agui('Ana Prueba') -> 'resultado' ->> 'liquido', '3700.00', 'promedio de septiembre a noviembre: (3.600 + 3.900 + 3.600) ÷ 3, año entero');
select is(pg_temp.agui('Ana Prueba') -> 'resultado' -> 'meses' -> 1 ->> 'otros', '300.00', 'y dice de qué meses salió');
select is(pg_temp.agui('Beto Prueba') -> 'resultado' ->> 'liquido', '2395.83', 'quien entró en enero cobra por los días trabajados: 2.500 × 345 ÷ 360');
create function pg_temp.fijar(p_t int, p_dias int, p_prom numeric, p_motivo text) returns text language sql as $$
  select pg_temp.probar(format('select public.guardar_aguinaldo_linea(%L, %L, %L, %L, %L)', (select v ->> 'id' from r where k = 'agui'), 'd0000000-0000-0000-0000-00000000000' || p_t, p_dias, p_prom, p_motivo)) $$;
select matches(pg_temp.fijar(2, null, 2600, ' '), 'es obligatorio', 'un promedio escrito a mano dice de dónde sale');
select is(pg_temp.fijar(2, 80, null, null), 'ok', 'se corrigen los días del año');
select matches(pg_temp.agui('Beto Prueba') ->> 'aviso', 'no le corresponde', 'con menos del mínimo no hay aguinaldo');
select is(pg_temp.fijar(2, 180, 2600, 'Planillas de papel'), 'ok', 'y el promedio, con su motivo');
select is(pg_temp.agui('Beto Prueba') -> 'resultado' ->> 'liquido', '1300.00', '2.600 × 180 ÷ 360');
select matches(pg_temp.probar(format('select public.guardar_planilla_linea(%L, %L, 30, %L)', (select v ->> 'id' from r where k = 'agui'), 'd0000000-0000-0000-0000-000000000001', '[]')), 'no lleva ingresos ni descuentos', 'sin descuentos');
select matches(pg_temp.probar(format('select public.aprobar_planilla(%L, %L)', (select v ->> 'id' from r where k = 'agui'), pg_temp.huella((select v ->> 'id' from r where k = 'agui')))), 'cuenta de: aguinaldos, beneficios por pagar', 'tiene sus propias cuentas');
select public.guardar_planilla_cuenta('aguinaldo', '53', 'ADMIN'), public.guardar_planilla_cuenta('beneficios', '23', null);
insert into r select 'aguiok', public.aprobar_planilla((select (v ->> 'id')::uuid from r where k = 'agui'), pg_temp.huella((select v ->> 'id' from r where k = 'agui')));
select pg_temp.flush();
select is((select v ->> 'fecha' from r where k = 'aguiok'), '2027-12-20', 'pagado antes de fin de año, lleva la fecha de hoy');
select results_eq($$select c.codigo, sum(l.debe), sum(l.haber) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.asiento_id = (select (v ->> 'asiento_id')::uuid from r where k = 'aguiok') group by 1 order by 1$$,
  $$values ('23', 0.00, 5000.00), ('53', 5000.00, 0.00)$$, 'en sus propias cuentas, el gasto contra lo que se debe a cada uno');

-- ============================================================ quién
create function pg_temp.ve(p_rol text) returns text language plpgsql as $$
begin perform pg_temp.como(p_rol); return pg_temp.probar('select public.planillas()'); end $$;
create function pg_temp.en_bitacora(p_rol text) returns int language plpgsql as $$
begin
  perform pg_temp.como(p_rol);
  return (select count(*) from jsonb_array_elements(public.bitacora(p_limite => 200) -> 'filas') f where f ->> 'objeto' in ('trabajador', 'contrato de trabajador', 'planilla de sueldos', 'trabajador en la planilla'));
end $$;
select is(pg_temp.ve(q.rol), '42501: rol insuficiente', q.rol || ' no ve sueldos') from quien q where q.rol in ('AUX', 'SEC', 'VEN', 'FIS') order by q.rol;
select is(pg_temp.en_bitacora(q.rol), 0, q.rol || ' tampoco los ve en la bitácora') from quien q where q.rol = 'VEN';
select throws_ok($$select pg_temp.en_bitacora('FIS')$$, '42501', null, 'FIS no entra a la bitácora (CTO, 30-dic)');
select cmp_ok(pg_temp.en_bitacora('CON'), '>', 0, 'Contabilidad sí ve los cambios');
select pg_temp.como('CON');
select public.guardar_boleta_encabezado(array[' Fundado en 2000 ', '', 'Resolución 1/2000']);
select is(public.planilla_cuentas() ->> 'encabezado', E'Fundado en 2000\nResolución 1/2000', 'el encabezado de la boleta guarda sus líneas');
select is(pg_temp.probar($q$select public.guardar_boleta_encabezado(array['a','b','c','d','e'])$q$), 'P0001: El encabezado admite hasta 4 líneas.', 'con un máximo de líneas');
select public.guardar_boleta_encabezado(array['']);
select is(public.planilla_cuentas() ->> 'encabezado', null, 'y se puede vaciar');
select pg_temp.como('ADM-B');
select is(public.planilla_ver((select (v ->> 'id')::uuid from r where k = 'ene')), null, 'otra organización no ve la planilla');

select * from finish();
rollback;
