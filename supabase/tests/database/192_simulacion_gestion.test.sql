begin;
select plan(26);

-- QA-04: la gestión simulada del capítulo 9, de la apertura al cierre, solo con las operaciones del sistema. Personas y placa inventadas.
-- El capítulo es de 2026; aquí es la gestión 2027. El «hoy» lo mueve cada paso y nunca retrocede.
create temp table reloj (hoy date);
insert into reloj values ('2027-01-02');
grant select on reloj to public;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;
create function pg_temp.dia(p date) returns void language sql as $$ update reloj set hoy = greatest(hoy, p) $$;

-- ============================================================ configuración
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
insert into app.org (id, nombre, created_at) values (pg_temp.org(), 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) select pg_temp.org(), id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$ begin set constraints all immediate; set constraints all deferred; end $$;
create temp table r (k text primary key, v jsonb);
create function pg_temp.id(p text, p_campo text default 'id') returns uuid language sql as $$ select (v ->> p_campo)::uuid from r where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(y) from generate_series(2027, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values (pg_temp.org(), 'v0', 'Plan', '2026-01-01', (select id from quien where rol = 'ADM'));
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) = 5, v.aux, 'BOB', v.rubro
from app.plan_cuentas p cross join (values
  ('1', 'ACTIVO', 'deudora', 'activo', false, null), ('11', 'Corriente', 'deudora', 'activo', false, null), ('111', 'Disponible', 'deudora', 'activo', false, null),
  ('11101', 'Caja', 'deudora', 'activo', false, 'Disponibilidades'), ('11102', 'Caja de ahorro', 'deudora', 'activo', false, 'Disponibilidades'), ('11103', 'Banco', 'deudora', 'activo', false, 'Disponibilidades'),
  ('112', 'Por cobrar', 'deudora', 'activo', false, null), ('11201', 'Cuentas por cobrar', 'deudora', 'activo', true, 'Derechos de cobro'),
  ('113', 'Almacén', 'deudora', 'activo', false, null), ('11301', 'Inventarios', 'deudora', 'activo', false, 'Inventarios'),
  ('12', 'No corriente', 'deudora', 'activo', false, null), ('123', 'Bienes', 'deudora', 'activo', false, null),
  ('12304', 'Activos fijos', 'deudora', 'activo', false, 'Bienes de uso'), ('12305', 'Depreciación acumulada', 'acreedora', 'activo', false, 'Bienes de uso'),
  ('2', 'PASIVO', 'acreedora', 'pasivo', false, null), ('21', 'Corriente', 'acreedora', 'pasivo', false, null), ('211', 'Comerciales', 'acreedora', 'pasivo', false, null),
  ('21101', 'Proveedores', 'acreedora', 'pasivo', true, 'Proveedores'), ('213', 'Laborales', 'acreedora', 'pasivo', false, null),
  ('21301', 'Obligaciones laborales', 'acreedora', 'pasivo', false, 'Laborales'), ('21302', 'Sueldos por pagar', 'acreedora', 'pasivo', true, 'Laborales'),
  ('214', 'Socios', 'acreedora', 'pasivo', false, null), ('21401', 'Ahorros por devolver', 'acreedora', 'pasivo', true, 'Ahorros'),
  ('3', 'PATRIMONIO', 'acreedora', 'patrimonio', false, null), ('31', 'Patrimonio', 'acreedora', 'patrimonio', false, null), ('311', 'Patrimonio', 'acreedora', 'patrimonio', false, null),
  ('31101', 'Patrimonio inicial', 'acreedora', 'patrimonio', false, 'Capital'), ('31102', 'Resultado de la gestión', 'acreedora', 'patrimonio', false, 'Resultados'),
  ('31103', 'Excedentes acumulados', 'acreedora', 'patrimonio', false, 'Resultados'), ('31104', 'Déficit acumulado', 'acreedora', 'patrimonio', false, 'Resultados'), ('31105', 'Saldos iniciales por cuadrar', 'acreedora', 'patrimonio', false, 'Capital'),
  ('4', 'INGRESOS', 'acreedora', 'ingreso', false, null), ('41', 'Ingresos', 'acreedora', 'ingreso', false, null), ('411', 'Ingresos', 'acreedora', 'ingreso', false, null),
  ('41101', 'Ingresos por hojas', 'acreedora', 'ingreso', false, 'Transporte'), ('41102', 'Ingresos por ventas', 'acreedora', 'ingreso', false, 'Ventas'),
  ('5', 'COSTOS', 'deudora', 'gasto', false, null), ('51', 'Costos', 'deudora', 'gasto', false, null), ('511', 'Costos', 'deudora', 'gasto', false, null), ('51101', 'Costo de ventas', 'deudora', 'gasto', false, 'Costo'),
  ('6', 'GASTOS', 'deudora', 'gasto', false, null), ('61', 'Gastos', 'deudora', 'gasto', false, null), ('611', 'Gastos', 'deudora', 'gasto', false, null),
  ('61101', 'Bonos', 'deudora', 'gasto', false, 'Bonos'), ('61102', 'Papelería', 'deudora', 'gasto', false, 'Administración'), ('61103', 'Gastos laborales', 'deudora', 'gasto', false, 'Personal'),
  ('61104', 'Depreciación del periodo', 'deudora', 'gasto', false, 'Depreciación')) v (codigo, nombre, nat, clase, aux, rubro)
order by length(v.codigo), v.codigo;
select public.guardar_centro_costo('FON', 'Fondo único', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'AH', 'EG', 'MV', 'RC', 'TR', 'CXC', 'CXP']) s;
select public.guardar_caja('ING', 'Caja', 'ingresos', 'BOB', '11101');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '11102');
select public.guardar_cuenta_bancaria('BCO', 'Banco', 'Banco ficticio', '0001', 'BOB', '11103');
select public.marcar_cuenta_deuda('11201', 'cobrar'), public.marcar_cuenta_deuda('21101', 'pagar'), public.marcar_cuenta_deuda('21302', 'pagar');
select public.guardar_concepto(c, n, t, s, null, p, true, t <> 'ingreso_restringido', case when t = 'ingreso_restringido' then '{ADM,CON,AUX}' else '{ADM,CON}' end::text[]) from (values
  ('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', false), ('NIVEL', 'Nivelación', 'ingreso_restringido', 'NV', false), ('AHORRO', 'Ahorro', 'ahorro', 'AH', true),
  ('COBRO', 'Cobro de deuda', 'cobro_cxc', 'RC', true), ('PAGO', 'Pago de deuda', 'egreso', 'EG', true), ('BONO', 'Bono de cumpleaños', 'egreso', 'EG', false),
  ('PAPEL', 'Papelería', 'egreso', 'EG', false), ('EQUIPO', 'Compra de equipo', 'egreso', 'EG', false), ('TRASP', 'Traspaso', 'traspaso', 'TR', false)) x (c, n, t, s, p);
select pg_temp.como('CON');
select public.guardar_tarifa(c, '2026-01-01', 90) from unnest(array['HOJA', 'NIVEL']) c;
select pg_temp.como('ADM');
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL'), ('ahorro', 'AHORRO'), ('deuda_entrada', 'COBRO'), ('deuda_salida', 'PAGO')) x (u, c);
select public.guardar_regla(c, s, null, '2026-01-01', l::jsonb) from (values
  ('HOJA', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41101","importe":"total"}]'),
  ('NIVEL', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41101","importe":"total"}]'),
  ('AHORRO', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21401","importe":"total","persona":true}]'),
  ('AHORRO', 'salida', '[{"lado":"debe","cuenta":"21401","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]'),
  ('COBRO', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]'),
  ('PAGO', 'salida', '[{"lado":"debe","importe":"obligacion"},{"lado":"haber","caja":"origen","importe":"total"}]'),
  ('BONO', 'salida', '[{"lado":"debe","cuenta":"61101","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]'),
  ('PAPEL', 'salida', '[{"lado":"debe","cuenta":"61102","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]'),
  ('EQUIPO', 'salida', '[{"lado":"debe","cuenta":"12304","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]'),
  ('TRASP', 'salida', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"}]')) x (c, s, l);
select public.asignar_caja(q.id, t, 'BOB', c) from quien q cross join (values ('ingresos', 'ING'), ('ahorro', 'AHO')) x (t, c) where q.rol in ('CON', 'AUX');

insert into r select k, jsonb_build_object('id', public.guardar_persona(null, c, n, d, 'natural')) from (values
  ('socio', 'S-001', 'Socio Ficticio', '1000001'), ('otro', 'S-002', 'Otro Ficticio', '1000002'), ('prov', 'P-001', 'Proveedor Ficticio', '1000003')) x (k, c, n, d);
insert into r select 'linea', jsonb_build_object('id', public.guardar_linea('L1', 'Línea uno'));
select public.afiliar(pg_temp.id(k), pg_temp.id('linea'), date '2026-01-01') from unnest(array['socio', 'otro']) k;
insert into r select 'veh', jsonb_build_object('id', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', pg_temp.id('socio'), date '2026-06-01'));

select pg_temp.como('CON');
select public.guardar_hojas_previas(pg_temp.id('veh'), 2026, 0, true, 'La simulación empieza en 2027');
select public.crear_articulo('{"codigo":"LETRERO","nombre":"Letrero","precio":50,"cuenta_inventario":"11301","cuenta_venta":"41102","cuenta_costo":"51101"}');

-- ============================================================ apertura: activo 32.500, pasivo 2.700, patrimonio 29.800
create function pg_temp.apertura() returns jsonb language sql as $$
  select jsonb_build_object('fecha', '2027-01-02', 'puente', '31105', 'filas', jsonb_agg(jsonb_strip_nulls(jsonb_build_object('fila', n + 1, 'tipo', t, 'codigo', c, 'persona', p, 'debe', d, 'haber', h)) order by n))
  from (values (1, 'caja', 'ING', null, '8800', null), (2, 'caja', 'BCO', null, '15000', null), (3, 'ahorro', null, 'S-002', null, '1200'), (4, 'deuda', '11201', 'S-001', '900', null),
    (5, 'cuenta', '12304', null, '8000', null), (6, 'cuenta', '12305', null, null, '2000'), (7, 'deuda', '21101', 'P-001', null, '1500'), (8, 'cuenta', '31101', null, null, '29800')) x (n, t, c, p, d, h) $$;
select is(public.revisar_apertura(pg_temp.apertura()) -> 'errores', '[]'::jsonb, 'la apertura no tiene errores');
insert into r select 'apertura', public.registrar_apertura('apertura', pg_temp.apertura(), public.revisar_apertura(pg_temp.apertura()) ->> 'revision');
insert into r select 'existencia', public.cargar_existencia_inicial('existencia', '{"articulo":"LETRERO","cantidad":20,"valor":600,"cuenta":"31105"}');
select pg_temp.flush();
create function pg_temp.balance(p_corte date default null) returns text language sql as $$
  select concat_ws(' ', e #>> '{activo,total}', e #>> '{pasivo,total}', e #>> '{patrimonio,total}', e ->> 'excedente', e ->> 'cuadra') from public.estados_financieros(p_corte) e $$;
select is(pg_temp.balance(), '32500.00 2700.00 29800.00 0 true', 'situación inicial del capítulo');

select is((public.apertura_estado() ->> 'queda')::numeric, 0.00, 'no queda nada por cuadrar');

-- ============================================================ operaciones 1 a 9, repartidas en el año
-- Una semana por vez, cada una en su lunes: hoja de Bs 90 y Bs 10 de ahorro. La semana 1 empezó el 28-dic: se vende el 2 de enero.
create function pg_temp.semanas(p_de int, p_a int) returns void language plpgsql as $$
declare v_l date;
begin
  perform pg_temp.como('AUX');
  for n in p_de .. p_a loop
    v_l := app.lunes_de(pg_temp.org(), 2027, n);
    perform pg_temp.dia(v_l);
    perform public.cobrar_hojas(('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, pg_temp.id('veh'), array[v_l], 10, 100, 0);
    perform pg_temp.flush();
  end loop;
  perform pg_temp.como('CON');
end $$;
create function pg_temp.saldo(p_cuentas text) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = any (string_to_array(p_cuentas, ' ')) $$;
create function pg_temp.deuda(p_persona text, p_cuenta text) returns uuid language sql as $$
  select d.id from app.obligacion d where d.persona_id = pg_temp.id(p_persona) and d.cuenta_codigo = p_cuenta $$;

select pg_temp.semanas(1, 10);
insert into r select 'cobro', public.cobrar_pagar_obligacion('cobro', jsonb_build_object('obligacion_id', pg_temp.deuda('socio', '11201'), 'caja', 'ING', 'importe', 900));
select is(pg_temp.saldo('11201'), 0.00, '03: la deuda anterior queda cobrada');
insert into r select 'compra', public.comprar_articulos('compra', jsonb_build_object('forma', 'credito', 'cuenta', '21101', 'persona_id', pg_temp.id('prov'), 'respaldo', 'F-1', 'lineas', '[{"articulo":"LETRERO","cantidad":30,"importe":900}]'::jsonb));
select pg_temp.flush();
select is((select cantidad || ' ' || valor from app.existencia), '50 1500.00', '04: 50 letreros');
select pg_temp.semanas(11, 20);
insert into r select 'venta', public.vender('venta', '{"lineas":[{"articulo":"LETRERO","cantidad":10}],"total":500}');
select pg_temp.flush();
select is((select cantidad || ' ' || valor from app.existencia), '40 1200.00', '05: quedan 40 por Bs 1.200');
insert into r select 'pago', public.cobrar_pagar_obligacion('pago', jsonb_build_object('obligacion_id', pg_temp.deuda('prov', '21101'), 'caja', 'ING', 'importe', 1000))
  from (select 1) x;
insert into r select k, public.registrar_egreso(k, jsonb_build_object('caja', 'ING', 'concepto', c, 'importe', i, 'beneficiario', 'Persona Ficticia', 'glosa', g, 'respaldo', 'Doc 1'))
  from (values ('bono', 'BONO', 200, 'Bono de cumpleaños'), ('papel', 'PAPEL', 100, 'Papelería')) x (k, c, i, g);
select pg_temp.semanas(21, 28); -- hasta julio
insert into r select 'equipo', public.registrar_egreso('equipo', '{"caja":"BCO","concepto":"EQUIPO","importe":4000,"beneficiario":"Tienda Ficticia","glosa":"Computadora","respaldo":"F-2"}');
select pg_temp.semanas(29, 45);
select is(pg_temp.saldo('41101'), -4050.00, '01: 45 hojas son Bs 4.050');
select is(pg_temp.saldo('21401'), -1650.00, '02: y Bs 450 de ahorro, sobre los 1.200 que ya había');

-- 08: planilla de noviembre. El aporte patronal no sale de la planilla: la contadora lo asienta aparte.
select pg_temp.dia('2027-11-30');
insert into app.persona (id, org_id, codigo, nombre, documento, tipo, es_trabajador) values ('c0000000-0000-0000-0000-0000000000f1', pg_temp.org(), 'T1', 'Trabajador Ficticio', '1000004', 'natural', true);
-- Trabaja solo noviembre: con trabajadores registrados, la gestión no va a revisión con meses o aguinaldo sin planilla.
insert into app.trabajador (id, org_id, persona_id, fecha_ingreso, fecha_retiro) values ('d0000000-0000-0000-0000-000000000001', pg_temp.org(), 'c0000000-0000-0000-0000-0000000000f1', '2027-11-01', '2027-11-30');
insert into app.trabajador_contrato (org_id, trabajador_id, desde, cargo, haber_basico) values (pg_temp.org(), 'd0000000-0000-0000-0000-000000000001', '2027-11-01', 'Portería', 1000);
insert into app.planilla_concepto (org_id, codigo, nombre, clase, modo) values (pg_temp.org(), 'DESC', 'Descuento del ejemplo', 'descuento', 'porcentaje');
insert into app.parametro_laboral (org_id, codigo, desde, valor) values (pg_temp.org(), 'DESC', '2027-01-01', 10), (pg_temp.org(), 'SMN', '2027-01-01', 1000);
select public.guardar_planilla_cuenta('liquido', '21302', null), public.guardar_planilla_cuenta('haber', '61103', 'FON'), public.guardar_planilla_cuenta('c:DESC', '21301', null);
insert into r select 'planilla', jsonb_build_object('id', public.abrir_planilla('2027-11-01'));
insert into r select 'aprobada', public.aprobar_planilla(pg_temp.id('planilla'), public.planilla_ver(pg_temp.id('planilla')) ->> 'huella');
insert into r select 'sueldo', public.cobrar_pagar_obligacion('sueldo', jsonb_build_object('obligacion_id', (select id from app.obligacion where cuenta_codigo = '21302'), 'caja', 'ING', 'importe', 900));
insert into r select 'patronal', public.registrar_asiento_manual('patronal', '{"fecha":"2027-11-30","glosa":"Aporte patronal del ejemplo","respaldo":"Planilla de noviembre","lineas":[{"cuenta":"61103","debe":150,"fondo":"FON"},{"cuenta":"21301","haber":150}]}');
select pg_temp.flush();
select is(pg_temp.saldo('61103') || ' ' || pg_temp.saldo('21301') || ' ' || pg_temp.saldo('21302'), '1150.00 -250.00 0.00', '08: costo laboral 1.150, obligaciones 250 y el sueldo pagado');

-- 09: a banco no gana ni pierde nada.
insert into r select 'traspaso', public.registrar_traspaso('traspaso', '{"origen":"ING","destino":"BCO","importe":2000,"glosa":"Depósito en banco","referencia":"Boleta 1"}');
-- Cierre del kardex: 45 compradas y 3 regularizadas; devolución de todo el ahorro.
select pg_temp.dia('2027-12-10');
select public.guardar_campana_ahorro('2027-12-10', '2027-12-20', 'Comunicado de prueba');
insert into r select k, public.registrar_devolucion_ahorro('dev-' || k, jsonb_build_object('persona_id', pg_temp.id(p), 'importe', i, 'moneda', 'BOB', 'tipo', 'ordinaria')) from (values ('dev1', 'socio', 450), ('dev2', 'otro', 1200)) x (k, p, i);
select pg_temp.dia('2027-12-28');
insert into r select 'nivel', public.nivelar_hojas('c0000000-0000-0000-0000-000000000900', pg_temp.id('veh'), 2027, 270);
select pg_temp.flush();
select is(pg_temp.saldo('21401'), 0.00, 'el ahorro se devolvió entero');
select is(pg_temp.saldo('41101'), -4320.00, '48 hojas computadas');
select is(pg_temp.saldo('11101 11102') || ' ' || pg_temp.saldo('11103'), '10320.00 13000.00', 'caja 10.320 y banco 13.000');

-- ============================================================ cierre: depreciación, sumas y saldos, y los estados del capítulo
select pg_temp.dia('2027-12-31');
select public.iniciar_ajustes(2027);
select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":10,"cuenta_activo":"12304","cuenta_gasto":"61104","cuenta_acumulada":"12305","fondo":"FON"}');
insert into r select 'viejo', jsonb_build_object('id', public.guardar_activo(null, '{"categoria":"EQ","nombre":"Equipos anteriores","fecha_compra":"2024-07-15","costo":8000,"dep_inicial":2000,"dep_inicial_hasta":"2026-12-31"}'));
insert into r select 'nuevo', jsonb_build_object('id', public.guardar_activo(null, '{"categoria":"EQ","nombre":"Computadora","fecha_compra":"2027-07-05","costo":4000}'));
insert into r select 'dep', public.registrar_depreciacion('2027-12-31', 1000);
select pg_temp.flush();
select is((select bool_and((x ->> 'registro')::numeric = (x ->> 'libros')::numeric) from jsonb_array_elements(public.reporte_activos('2027-12-31') -> 'cuadre') x), true, '07: el registro de activos cuadra con el libro');

-- Cuenta por cuenta, como el balance de comprobación del capítulo. La caja son dos cuentas: la de ingresos y la de ahorro.
create temp table sys as select x ->> 'codigo' as codigo, (x ->> 'debe')::numeric as debe, (x ->> 'haber')::numeric as haber, (x ->> 'fin_deudor')::numeric as deudor, (x ->> 'fin_acreedor')::numeric as acreedor
  from jsonb_array_elements(public.sumas_y_saldos('2027-01-01', '2027-12-31') -> 'cuentas') x where (x ->> 'imputable')::boolean;
select results_eq($$select case codigo when '11102' then '11101' else codigo end, sum(debe), sum(haber), sum(deudor), sum(acreedor) from sys where codigo not in ('21302', '31105') group by 1 order by 1$$,
  $$values ('11101', 16170.00, 5850.00, 10320.00, 0.00), ('11103', 17000.00, 4000.00, 13000.00, 0.00), ('11201', 900.00, 900.00, 0.00, 0.00), ('11301', 1500.00, 300.00, 1200.00, 0.00),
    ('12304', 12000.00, 0.00, 12000.00, 0.00), ('12305', 0.00, 3000.00, 0.00, 3000.00), ('21101', 1000.00, 2400.00, 0.00, 1400.00), ('21301', 0.00, 250.00, 0.00, 250.00), ('21401', 1650.00, 1650.00, 0.00, 0.00),
    ('31101', 0.00, 29800.00, 0.00, 29800.00), ('41101', 0.00, 4320.00, 0.00, 4320.00), ('41102', 0.00, 500.00, 0.00, 500.00), ('51101', 300.00, 0.00, 300.00, 0.00),
    ('61101', 200.00, 0.00, 200.00, 0.00), ('61102', 100.00, 0.00, 100.00, 0.00), ('61103', 1150.00, 0.00, 1150.00, 0.00), ('61104', 1000.00, 0.00, 1000.00, 0.00)$$, 'las 17 cuentas del capítulo, con sus sumas y sus saldos');
-- Dos cuentas de paso que el capítulo no usa: los saldos iniciales entran contra una cuenta que queda en cero, y el sueldo pasa por lo que se debe antes de pagarse.
-- Lo que entra y sale por ellas sube las dos sumas; los saldos son los del capítulo.
select results_eq($$select codigo, debe, haber, deudor, acreedor from sys where codigo in ('21302', '31105') order by 1$$, $$values ('21302', 900.00, 900.00, 0.00, 0.00), ('31105', 33300.00, 33300.00, 0.00, 0.00)$$, 'las dos cuentas de paso quedan en cero');
select is((select concat_ws(' ', sum(debe), sum(haber)) from sys where codigo not in ('21302', '31105')), '52970.00 52970.00', 'sumas de 52.970');
select is((select concat_ws(' ', t ->> 'fin_deudor', t ->> 'fin_acreedor') from public.sumas_y_saldos('2027-01-01', '2027-12-31') s, jsonb_extract_path(s, 'total') t), '39270.00 39270.00', 'saldos de 39.270');
select is(pg_temp.balance(), '33520.00 1650.00 31870.00 2070.00 true', 'activo 33.520 = pasivo 1.650 + patrimonio 31.870; excedente 2.070');
select is((select concat_ws(' ', e #>> '{ingresos,total}', e #>> '{costos,total}', e #>> '{gastos,total}') from public.estados_financieros() e), '4820.00 300.00 2450.00', 'ingresos 4.820, costo 300 y gastos 2.450');
select is((select concat_ws(' ', f ->> 'inicial', f ->> 'variacion', f ->> 'final', f ->> 'cuadra') from public.flujo_efectivo() f), '25000.00 -1680.00 23320.00 true', 'el efectivo baja 1.680 aunque hay excedente');
select is((select string_agg((f #>> array[p, 'entradas'])::numeric - (f #>> array[p, 'salidas'])::numeric || '', ' ' order by n) from public.flujo_efectivo() f, unnest(array['operacion', 'inversion', 'financiamiento']) with ordinality x (p, n)), '3520.00 -4000.00 -1200.00', 'operación, inversión y financiamiento');
select is((select concat_ws(' ', c ->> 'inicial', c ->> 'resultado', c ->> 'final') from public.cambios_patrimonio() c), '29800.00 2070.00 31870.00', 'el excedente pasa al patrimonio');

-- ============================================================ cerrar y abrir la gestión siguiente
select pg_temp.dia('2028-01-03');
do $$
begin
  perform public.cambiar_estado_periodo(p.id, 'en_revision', 'Simulación'), public.cambiar_estado_periodo(p.id, 'cerrado', 'Simulación')
  from app.periodo p join app.gestion g on g.id = p.gestion_id where g.anio = 2027;
end $$;
select public.guardar_cuentas_cierre('31102', '31103', '31104');
select public.enviar_a_revision(2027);
select pg_temp.como('ADM');
select public.aprobar_eeff(2027, 'Profesional Ficticio', 'MAT-1');
select pg_temp.como('CON');
select public.cerrar_gestion(2027);
select pg_temp.flush();
select is(pg_temp.balance('2027-12-31'), '33520.00 1650.00 31870.00 2070.00 true', 'el balance de la gestión no cambia al cerrarla');
select is(pg_temp.balance(), '33520.00 1650.00 31870.00 0 true', 'la gestión nueva empieza con los mismos saldos y sin ingresos ni gastos');
select is(pg_temp.saldo('41101 41102 51101 61101 61102 61103 61104'), 0.00, 'las cuentas de resultado quedan en cero');
select is(pg_temp.saldo('31103'), -2070.00, 'el excedente queda en los acumulados');

select * from finish();
rollback;
