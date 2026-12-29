-- CC-02: informe económico a las bases (docs/plan-informe-bases.md). Todo ficticio; las cifras esperadas están hechas a mano.
begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(53);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
-- Las condonaciones de antes del 28-dic se siguen leyendo: para tener una se quita el rechazo solo dentro de esta prueba (se deshace al final).
do $$ begin execute replace(pg_get_functiondef('public.rendir_condonar_obligacion(text,jsonb)'::regprocedure), $a$if v_clase = 'condonacion' then$a$, 'if false then'); end $$;
select set_config('test.hoy', '2027-02-10', true);

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien select r, ('a0000000-0000-0000-0000-00000000000' || n)::uuid, 'aaaaaaaa-0000-0000-0000-000000000001'::uuid
from (values ('ADM', 1), ('CON', 2), ('AUX', 3), ('SEC', 4), ('VEN', 5), ('FIS', 6)) x (r, n)
union all select 'CON-B', 'b0000000-0000-0000-0000-000000000002', 'bbbbbbbb-0000-0000-0000-000000000001';
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp table res (k text primary key, j jsonb);
create function pg_temp.op(p text) returns uuid language sql as $$ select coalesce(j ->> 'operacion_id', j #>> '{operacion,id}')::uuid from res where k = p $$;
create function pg_temp.ob(p text) returns text language sql as $$ select j ->> 'obligacion_id' from res where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan', '2027-01-01', 'a0000000-0000-0000-0000-000000000001');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select p.org_id, p.id, v.cod, v.nom, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, v.mon, v.rubro
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB', null), ('11', 'Caja Bs', 'deudora', 'activo', true, 'BOB', 'Disponibilidades'), ('12', 'Caja de ahorro', 'deudora', 'activo', true, 'BOB', 'Disponibilidades'),
  ('16', 'Banco', 'deudora', 'activo', true, 'BOB', 'Disponibilidades'), ('17', 'Caja dólares', 'deudora', 'activo', true, 'USD', 'Disponibilidades'),
  ('13', 'Deudores', 'deudora', 'activo', true, 'BOB', 'Derechos de cobro'), ('15', 'Materiales', 'deudora', 'activo', true, 'BOB', 'Inventarios'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB', null), ('21', 'Ahorros de socios', 'acreedora', 'pasivo', true, 'BOB', 'Ahorros'), ('22', 'Acreedores', 'acreedora', 'pasivo', true, 'BOB', 'Proveedores'), ('23', 'Sueldos por pagar', 'acreedora', 'pasivo', true, 'BOB', 'Laborales'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB', null), ('31', 'Capital', 'acreedora', 'patrimonio', true, 'BOB', 'Capital'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB', null), ('41', 'Cuotas', 'acreedora', 'ingreso', true, 'BOB', 'Aportes'), ('42', 'Alquileres', 'acreedora', 'ingreso', true, 'BOB', 'Alquileres'),
  ('43', 'Multas', 'acreedora', 'ingreso', true, 'BOB', 'Aportes'), ('44', 'Venta de materiales', 'acreedora', 'ingreso', true, 'BOB', null), ('45', 'Cambio ganado', 'acreedora', 'ingreso', true, 'BOB', 'Cambio'),
  ('5', 'Gastos', 'deudora', 'gasto', false, 'BOB', null), ('51', 'Oficina', 'deudora', 'gasto', true, 'BOB', 'Administración'), ('52', 'Viajes', 'deudora', 'gasto', true, 'BOB', 'Administración'),
  ('53', 'Cambio perdido', 'deudora', 'gasto', true, 'BOB', 'Cambio'), ('54', 'Costo de materiales', 'deudora', 'gasto', true, 'BOB', 'Costo'),
  ('6', 'Gastos de administración', 'deudora', 'gasto', false, 'BOB', null), ('61', 'Gastos', 'deudora', 'gasto', false, 'BOB', null), ('611', 'Gastos', 'deudora', 'gasto', false, 'BOB', null),
  ('61101', 'Materiales y suministros', 'deudora', 'gasto', false, 'BOB', null), ('6110101', 'Papelería', 'deudora', 'gasto', true, 'BOB', 'Administración')) v (cod, nom, nat, clase, imp, mon, rubro)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' order by length(v.cod);
select public.guardar_centro_costo(c, n, '2027-01-01') from (values ('ADM', 'Administración'), ('FAS', 'FAS')) x (c, n);
select public.configurar_serie(s, s, 0) from unnest(array['IN', 'EG', 'RC', 'TR', 'AH', 'MV']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11'), public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '12'), public.guardar_caja('CJU', 'Caja dólares', 'ingresos', 'USD', '17');
select public.guardar_cuenta_bancaria('BNU', 'Banco', 'Banco ficticio', '1-FICTICIO', 'BOB', '16');
select public.marcar_cuenta_deuda('13', 'cobrar', true), public.marcar_cuenta_deuda('22', 'pagar');
select public.guardar_concepto('CUOTA', 'Cuota', 'ingreso_restringido', 'IN', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('ALQ', 'Alquiler', 'ingreso_libre', 'IN', 'ADM', false, true);
select public.guardar_concepto('PAPEL', 'Papelería', 'egreso', 'EG', 'ADM', false, true);
select public.guardar_concepto('SUELDO', 'Pago de sueldos', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}'), public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true);
select public.fijar_uso_concepto(u, c) from (values ('ahorro', 'AHORRO'), ('deuda_entrada', 'DEUDAE'), ('deuda_salida', 'DEUDAS')) x (u, c);
select pg_temp.como('CON');
select public.guardar_tarifa('CUOTA', '2027-01-01', 90);
select pg_temp.como('ADM');
select public.guardar_regla('CUOTA', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":30}]}]');
select public.guardar_regla('ALQ', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total","fondo":true}]');
select public.guardar_regla('PAPEL', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"6110101","importe":"total","fondo":true},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('SUELDO', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"23","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');
select public.guardar_regla('TRASP', 'salida', null, '2027-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"45","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');
select pg_temp.como('CON');
insert into res select 'socio', jsonb_build_object('id', public.guardar_persona(null, 'S-1', 'Nora Vargas', '1234567', 'natural'));
select public.registrar_vehiculo('V-1', 'hoja_ruta', null, '1001AAA', (select (j ->> 'id')::uuid from res where k = 'socio'), date '2027-01-02');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":35,"cuenta_inventario":"15","cuenta_venta":"44","cuenta_costo":"54"}');
create function pg_temp.deuda(p_k text, p jsonb) returns void language sql as $$
  insert into res select p_k, public.crear_obligacion_sin_efectivo(p_k, p || jsonb_build_object('moneda', 'BOB', 'persona_id', (select j ->> 'id' from res where k = 'socio'), 'descripcion', p_k)) $$;
create function pg_temp.presta(p_k text, p_importe numeric) returns void language sql as $$
  insert into res select p_k, public.crear_obligacion_efectivo(p_k, jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'caja', 'ING', 'importe', p_importe, 'persona_id', (select j ->> 'id' from res where k = 'socio'), 'descripcion', p_k)) $$;
create function pg_temp.paga(p_k text, p_de text, p_importe numeric) returns void language sql as $$
  insert into res select p_k, public.cobrar_pagar_obligacion(p_k, jsonb_build_object('obligacion_id', pg_temp.ob(p_de), 'caja', 'ING', 'importe', p_importe)) $$;
create function pg_temp.alq(p_k text, p_importe numeric) returns void language sql as $$
  insert into res select p_k, public.registrar_ingreso(p_k, jsonb_build_object('concepto', 'ALQ', 'importe', p_importe, 'fondo', 'ADM', 'pagador', 'Club ficticio', 'glosa', p_k, 'respaldo', 'Nota ' || p_k), true) $$;

-- Febrero: Bs 5.070 en caja y tres deudas nacidas sin dinero.
select pg_temp.alq('base', 5000), pg_temp.alq('feb', 70);
select pg_temp.deuda('multa', '{"tipo":"cobrar","cuenta":"13","importe":120,"contrapartida":{"cuenta":"43","fondo":"FAS"}}');
select pg_temp.deuda('vieja', '{"tipo":"cobrar","cuenta":"13","importe":250,"contrapartida":{"cuenta":"31"}}');
select pg_temp.deuda('credito', '{"tipo":"pagar","cuenta":"22","importe":800,"respaldo":"Factura 1","contrapartida":{"cuenta":"51","fondo":"ADM"}}');
select pg_temp.flush();

-- Marzo: un movimiento de cada clase.
select set_config('test.hoy', '2027-03-05', true);
insert into res select 'cuota', public.registrar_ingreso('cuota', '{"concepto":"CUOTA","importe":90,"fondo":null,"pagador":"Nora Vargas"}');
select pg_temp.paga('c-multa', 'multa', 50), pg_temp.paga('c-vieja', 'vieja', 100);
select pg_temp.presta('prestamo', 500), pg_temp.paga('c-prestamo', 'prestamo', 200);
select pg_temp.presta('rendir', 300);
insert into res select 'rinde', public.rendir_condonar_obligacion('rinde', jsonb_build_object('obligacion_id', pg_temp.ob('rendir'), 'clase', 'rendicion',
  'lineas', '[{"cuenta":"52","fondo":"ADM","importe":200,"comprobante":"Factura 2"}]'::jsonb));
select pg_temp.paga('p-credito', 'credito', 400);
insert into res select 'papel', public.registrar_egreso('papel', '{"caja":"ING","concepto":"PAPEL","importe":45,"fondo":"ADM","beneficiario":"Librería ficticia","glosa":"Papel","respaldo":"Factura 3"}');
insert into res select 'compra', public.comprar_articulos('compra', '{"forma":"contado","respaldo":"Factura 4","lineas":[{"articulo":"PANTER","cantidad":10,"importe":200}]}');
insert into res select 'venta', public.vender('venta', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":35}');
insert into res select 'traspaso', public.registrar_traspaso('traspaso', '{"origen":"ING","destino":"BNU","importe":100,"referencia":"Boleta 1","glosa":"Depósito"}', false);
insert into res select 'ahorro', public.registrar_ahorro('ahorro', jsonb_build_object('persona_id', (select j ->> 'id' from res where k = 'socio'), 'importe', 30, 'moneda', 'BOB'));
select pg_temp.alq('mar', 77), pg_temp.alq('mar2', 11);
select public.anular_recibos(array[pg_temp.op('mar')], 'prueba');
select public.anular_recibos(array[pg_temp.op('feb')], 'prueba');
select pg_temp.flush();
-- Abril: se anula uno de marzo.
select set_config('test.hoy', '2027-04-06', true);
select public.anular_recibos(array[pg_temp.op('mar2')], 'prueba');
select pg_temp.flush();

create function pg_temp.inf(d date, h date) returns jsonb language sql as $$ select public.informe_bases(d, h, true) $$;
create function pg_temp.t(r jsonb) returns text language sql as $$
  select concat_ws(' ', x ->> 'antes', x ->> 'ingresos', x ->> 'egresos', x ->> 'otros', x ->> 'final', x ->> 'diferencia') from (select r -> 'total') y (x) $$;
create function pg_temp.c(r jsonb, p text) returns text language sql as $$
  select concat_ws(' ', c ->> 'seccion', c ->> 'rubro', c ->> 'bs') from jsonb_array_elements(r -> 'cuentas') c where c ->> 'codigo' = p $$;
create function pg_temp.f(r jsonb, p text) returns text language sql as $$
  select concat_ws(' ', f ->> 'ingresos', f ->> 'egresos', f ->> 'resultado') from jsonb_array_elements(r -> 'fondos') f where f ->> 'codigo' is not distinct from p $$;
create temp table m as select pg_temp.inf('2027-03-01', '2027-03-31') r;

-- ============================================================ totales
-- 90 cuota + 50 multa + 35 venta + 11 alquiler - 70 anulado de febrero = 116; 200 viaje + 400 crédito + 45 papel = 645;
-- 100 deuda vieja - 500 + 200 préstamo - 300 + 200 por rendir - 200 materiales + 30 ahorro = -470.
select is((select count(*)::int from app.operacion_pendiente where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 0, 'todo tiene asiento');
select is((select pg_temp.t(r) from m), '5070.00 116.00 645.00 -470.00 4071.00 0.00', 'marzo: saldo anterior, ingresos, egresos, lo demás, saldo final y sin diferencia');
select is((select sum(s.saldo) from app.caja k cross join lateral (select app.caja_saldo(k.org_id, k.id) as saldo) s where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  (pg_temp.inf('2027-04-01', '2027-04-06') #>> '{total,final}')::numeric, 'el saldo final es el de las cajas y bancos');
select is((select sum((c ->> 'fin_deudor')::numeric) from jsonb_array_elements(public.sumas_y_saldos('2027-03-01', '2027-03-31') -> 'cuentas') c where c ->> 'codigo' in ('11', '12', '16', '17')),
  4071.00, 'y el de Sumas y Saldos');

-- ============================================================ cada clase de movimiento
select is((select pg_temp.c(r, '41') from m), 'ingresos Cuotas 90.00', 'cuota');
select is((select pg_temp.c(r, '43') from m), 'ingresos Multas 50.00', 'cobrar una multa ya reconocida es el ingreso que la originó, por lo cobrado');
select is((select pg_temp.c(r, '42') from m), 'ingresos Alquileres -59.00', 'el alquiler de febrero anulado en marzo resta; el de marzo anulado en marzo no sale');
select is((select pg_temp.c(r, '44') from m), 'ingresos Venta de materiales 35.00', 'venta de materiales');
select is((select pg_temp.c(r, '54') from m), null, 'el costo de lo vendido no es dinero');
select is((select pg_temp.c(r, '51') from m), 'egresos Oficina 400.00', 'lo pagado de la compra a crédito es el gasto que la originó');
select is((select pg_temp.c(r, '6110101') from m), 'egresos Materiales y suministros 45.00', 'papelería, en el grupo de nivel 4 de su cuenta');
select is((select concat_ws(' · ', x ->> 'persona', x ->> 'glosa') from m, jsonb_array_elements(r -> 'cuentas') c, jsonb_array_elements(c -> 'docs') x where c ->> 'codigo' = '6110101'),
  'Librería ficticia · Papel', 'con su beneficiario y su glosa');
select is((select x ->> 'persona' from m, jsonb_array_elements(r -> 'cuentas') c, jsonb_array_elements(c -> 'docs') x where c ->> 'codigo' = '42' and (x ->> 'bs')::numeric < 0),
  'Club ficticio', 'y la anulación, el pagador de lo que anula');
select is((select pg_temp.c(r, '22') from m), null, 'y el proveedor no sale aparte');
select is((select pg_temp.c(r, '52') from m), 'egresos Viajes 200.00', 'lo rendido es gasto');
select is((select concat_ws(' | ', x ->> 'persona', regexp_replace(x ->> 'glosa', 'CXC-\d+', 'CXC')) from m, jsonb_array_elements(r -> 'cuentas') c, jsonb_array_elements(c -> 'docs') x where c ->> 'codigo' = '52'),
  'Nora Vargas | Rendición de CXC · Factura 2', 'con quién rindió y su comprobante');
select is((select r -> 'devengadas' from m), '[]'::jsonb, 'sin pasivos devengados aparte, sin aviso');
select is((select pg_temp.c(r, '13') from m), 'otros Deudores -300.00', 'préstamo, por rendir y deuda anterior al sistema: ni ingreso ni gasto');
select is((select (c ->> 'entra') || ' ' || (c ->> 'sale') from m, jsonb_array_elements(r -> 'cuentas') c where c ->> 'codigo' = '13'), '500.00 800.00', 'con lo que entró y lo que salió');
select is((select pg_temp.c(r, '31') from m), null, 'la deuda anterior no se presenta como capital');
select is((select pg_temp.c(r, '15') from m), 'otros Materiales -200.00', 'comprar materiales no es gasto');
select is((select pg_temp.c(r, '21') from m), 'otros Ahorros de socios 30.00', 'el ahorro del socio no es ingreso');
select is((select r -> 'traspasos' from m), '[{"a": "Banco", "bs": 100.00, "de": "Caja Bs", "cantidad": 1}]'::jsonb, 'el depósito va aparte');
select is((select string_agg(concat_ws(' ', c ->> 'nombre', c ->> 'antes', c ->> 'final', c ->> 'ahorro'), ' | ') from m, jsonb_array_elements(r -> 'cajas') c),
  'Caja Bs 5070.00 3941.00 false | Banco 0 100.00 false | Caja de ahorro 0 30.00 true', 'cada caja, y cuál es de ahorros');

-- ============================================================ fondos
select is((select pg_temp.f(r, 'ADM') from m), '1.00 645.00 -644.00', 'fondo ADM: 60 de la cuota y el alquiler neto, menos sus gastos');
select is((select pg_temp.f(r, 'FAS') from m), '80.00 0 80.00', 'fondo FAS: 30 de la cuota y 50 de la multa');
select is((select pg_temp.f(r, null) from m), '35.00 0 35.00', 'y lo que no tiene fondo');

-- ============================================================ detalle = resumen
select is((select count(*)::int from m, jsonb_array_elements(r -> 'cuentas') c
           where (c ->> 'bs')::numeric <> (select sum((x ->> 'bs')::numeric) from jsonb_array_elements(c -> 'docs') x)), 0, 'los documentos de cada cuenta suman su importe');
select is((select x ->> 'fondo' from m, jsonb_array_elements(r -> 'cuentas') c, jsonb_array_elements(c -> 'docs') x where c ->> 'codigo' = '41'), 'Varios', 'un documento repartido sale una vez');
select ok((select bool_and(x ->> 'recibo' is not null) from m, jsonb_array_elements(r -> 'cuentas') c, jsonb_array_elements(c -> 'docs') x where c ->> 'codigo' = '43'), 'con su recibo');
select is((select public.informe_bases('2027-03-01', '2027-03-31') #> '{cuentas,0,docs}'), 'null'::jsonb, 'el resumen no trae documentos');
select is((select (r ->> 'excede') || ' ' || (r #>> '{cuentas,0,docs}' is null) from (select public.informe_bases('2027-03-01', '2027-03-31', true, 3) r) x), 'true true', 'pasado el tope avisa y no los arma');
select is((select pg_temp.t(public.informe_bases('2027-03-01', '2027-03-31', true, 3))), (select pg_temp.t(r) from m), 'con los mismos totales');

-- ============================================================ periodos
select is(pg_temp.t(pg_temp.inf('2027-02-01', '2027-02-28')), '0 5070.00 0 0 5070.00 0.00', 'febrero: las deudas sin dinero no salen');
select is(pg_temp.t(pg_temp.inf('2027-04-01', '2027-04-06')), '4071.00 -11.00 0 0 4060.00 0.00', 'abril: solo la anulación de marzo');
select is(pg_temp.t(pg_temp.inf('2027-02-01', '2027-04-06')), '0 5175.00 645.00 -470.00 4060.00 0.00', 'todo junto: lo anulado desaparece');

-- ============================================================ apertura
select pg_temp.como('ADM');
select app.crear_asiento('2027-04-01', 'apertura', 'Apertura', '[{"cuenta":"16","debe":500},{"cuenta":"31","haber":500}]');
select pg_temp.flush();
select is(pg_temp.t(pg_temp.inf('2027-04-01', '2027-04-06')), '4571.00 -11.00 0 0 4560.00 0.00', 'una apertura dentro del periodo es saldo anterior');

-- ============================================================ deudas que no nacieron en caja (mayo)
select set_config('test.hoy', '2027-05-10', true);
create function pg_temp.nace(p_k text, p_tipo text, p_importe numeric, p_contra jsonb) returns void language plpgsql as $$
declare v_org uuid := 'aaaaaaaa-0000-0000-0000-000000000001'; v_p uuid := (select (j ->> 'id')::uuid from res where k = 'socio'); v_d uuid; v_a uuid;
begin
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, fecha, descripcion)
  values (v_org, 'cobrar', 'CXC', app.siguiente_numero('CXC'), v_p, '13', 'BOB', p_importe, app.hoy(v_org), p_k) returning id into v_d;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, importe) values (v_org, v_d, 1, p_importe);
  v_a := app.crear_asiento(app.hoy(v_org), p_tipo::app.tipo_asiento, p_k, jsonb_build_array(jsonb_build_object('cuenta', '13', 'debe', p_importe, 'persona_id', v_p, 'obligacion_id', v_d)) || p_contra);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella) values (v_org, v_d, 'origen', v_a, p_importe, 'n:' || p_k, 'x');
  perform pg_temp.flush();
  insert into res values (p_k, jsonb_build_object('obligacion_id', v_d));
end $$;
select pg_temp.nace('hojas', 'ajuste', 100, '[{"cuenta":"41","haber":33.33,"centro_costo":"ADM"},{"cuenta":"41","haber":66.67,"centro_costo":"FAS"}]');
select pg_temp.nace('ap', 'apertura', 300, '[{"cuenta":"31","haber":300}]'), pg_temp.nace('apm', 'apertura', 40, '[{"cuenta":"31","haber":40}]');
select app.crear_asiento('2027-05-10', 'ajuste', 'Sueldos de abril', '[{"cuenta":"51","debe":500,"centro_costo":"ADM"},{"cuenta":"23","haber":500}]');
select pg_temp.como('CON');
select pg_temp.paga('h1', 'hojas', 0.10), pg_temp.paga('h2', 'hojas', 33.35), pg_temp.paga('h3', 'hojas', 66.55);
insert into res select 'rinde-ap', public.rendir_condonar_obligacion('rinde-ap', jsonb_build_object('obligacion_id', pg_temp.ob('ap'), 'clase', 'rendicion',
  'lineas', '[{"cuenta":"52","fondo":"ADM","importe":300,"comprobante":"Factura 9"}]'::jsonb));
insert into res select 'condona', public.rendir_condonar_obligacion('condona', jsonb_build_object('obligacion_id', pg_temp.ob('apm'), 'clase', 'condonacion',
  'lineas', '[{"cuenta":"52","fondo":"ADM","importe":40,"comprobante":"Acta 1"}]'::jsonb));
insert into res select 'sueldo', public.registrar_egreso('sueldo', '{"caja":"ING","concepto":"SUELDO","importe":500,"fondo":null,"beneficiario":"Personal ficticio","glosa":"Sueldos","respaldo":"Planilla 4"}');
select pg_temp.flush();
create temp table y as select pg_temp.inf('2027-05-01', '2027-05-10') r;
select is((select pg_temp.t(r) from y), '4560.00 100.00 300.00 -200.00 4160.00 0.00', 'mayo: hojas cobradas en partes, rendición de un dinero anterior al sistema y sueldos');
select is((select pg_temp.f(r, 'ADM') || ' / ' || pg_temp.f(r, 'FAS') from y), '33.33 300.00 -266.67 / 66.67 0 66.67', 'los cobros parciales reparten entre fondos sin perder centavos');
select is((select pg_temp.c(r, '52') from y), 'egresos Viajes 300.00', 'rendir dinero de la apertura es gasto; perdonar una deuda de la apertura no aparece');
select is((select pg_temp.c(r, '23') || ' ' || (r ->> 'devengadas') from y), 'otros Sueldos por pagar -500.00 ["Sueldos por pagar"]', 'un pasivo con el gasto registrado aparte se avisa');
-- Junio: se anula la rendición y después la apertura de abril.
select set_config('test.hoy', '2027-06-05', true);
select public.anular_asiento_obligacion((select (j ->> 'asiento_id')::uuid from res where k = 'rinde-ap'), 'prueba');
select pg_temp.flush();
select is(pg_temp.t(pg_temp.inf('2027-06-01', '2027-06-05')), '4160.00 0 -300.00 -300.00 4160.00 0.00', 'una rendición anulada en otro periodo resta en el suyo');
select is(pg_temp.inf('2027-04-01', '2027-04-06') ->> 'apertura_corregida', 'false', 'apertura vigente, sin aviso');
select pg_temp.como('ADM');
select app.revertir_asiento((select id from app.asiento where glosa = 'Apertura'), '2027-06-05', 'Corrección');
select pg_temp.flush();
select is(pg_temp.inf('2027-04-01', '2027-04-06') ->> 'apertura_corregida', 'true', 'apertura corregida después del periodo: se avisa');
select is(pg_temp.inf('2027-04-01', '2027-06-05') ->> 'apertura_corregida', 'false', 'y no si el periodo llega a la corrección');

-- ============================================================ un plan posterior no cambia lo ya presentado
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 2', '2027-08-01', 'a0000000-0000-0000-0000-000000000001');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.cod, v.nom, 'acreedora', 'pasivo', v.imp, false, 'BOB' from app.plan_cuentas p cross join (values ('4', 'Otra cosa', false), ('42', 'Otra cosa', true)) v (cod, nom, imp) where p.codigo = 'v1';
select is(pg_temp.t(pg_temp.inf('2027-03-01', '2027-03-31')), '5070.00 116.00 645.00 -470.00 4071.00 0.00', 'marzo sigue igual');

-- ============================================================ quién
create function pg_temp.puede(p text) returns text language plpgsql as $$
begin perform pg_temp.como(p); return left(pg_temp.err($q$select public.informe_bases('2027-03-01', '2027-03-31')$q$), 5); end $$;
select ok(not has_function_privilege('anon', 'public.informe_bases(date, date, boolean, int)', 'execute'), 'sin sesión, nada');
select is((select string_agg(pg_temp.puede(r), ' ' order by n) from unnest(array['ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC']) with ordinality x (r, n)), 'ok ok ok ok 42501 42501', 'los seis roles');
select pg_temp.como('CON-B');
select is(pg_temp.t(public.informe_bases('2027-03-01', '2027-03-31', true)), '0 0 0 0 0 0', 'otra organización no ve nada');
select is(public.informe_bases('2027-03-01', '2027-03-31', true) -> 'cuentas', '[]'::jsonb, 'ni sus cuentas');
select pg_temp.como('CON');
select matches(pg_temp.err($$select public.informe_bases('2027-03-02', '2027-03-01')$$), 'es posterior a la final', 'periodo al revés');
select matches(pg_temp.err($$select public.informe_bases('2027-03-01', '2027-12-31')$$), 'es futura', 'fecha futura');
select matches(pg_temp.err($$select public.informe_bases('2026-01-01', '2027-03-01')$$), 'supera 366', 'más de un año');

select * from finish();
rollback;
