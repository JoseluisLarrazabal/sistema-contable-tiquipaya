begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(23);

-- FX-04 (lineamiento de caja en dólares, 3.1): «Otros ingresos» en dólares y la moneda en los recibos impresos.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-06-01')::date $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('SEC', 'a0000000-0000-0000-0000-0000000000e1', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001'),
  ('nadie', 'a0000000-0000-0000-0000-0000000000ff', null);
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien where org is not null;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
create temp table modelo (codigo text, nombre text, nat text, clase text, aux boolean, moneda text);
insert into modelo values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'), ('10', 'Caja de ahorro USD', 'deudora', 'activo', false, 'USD'),
  ('11', 'Caja Bs', 'deudora', 'activo', false, 'BOB'), ('12', 'Caja de ahorro Bs', 'deudora', 'activo', false, 'BOB'),
  ('13', 'Caja USD', 'deudora', 'activo', false, 'USD'), ('18', 'Dólares en custodia', 'deudora', 'activo', false, 'USD'), ('14', 'Banco Uno', 'deudora', 'activo', false, 'BOB'),
  ('15', 'Por cobrar Bs', 'deudora', 'activo', true, 'BOB'), ('16', 'Por cobrar USD', 'deudora', 'activo', true, 'USD'),
  ('17', 'Inventario panters', 'deudora', 'activo', false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB'), ('21', 'Por pagar', 'acreedora', 'pasivo', true, 'BOB'),
  ('22', 'Ahorro de socios', 'acreedora', 'pasivo', false, 'BOB'), ('23', 'Ahorro de socios USD', 'acreedora', 'pasivo', true, 'USD'),
  ('25', 'Ahorro de socios (plan nuevo)', 'acreedora', 'pasivo', false, 'BOB'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB'), ('31', 'Saldos de apertura', 'acreedora', 'patrimonio', false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'), ('41', 'Ingresos varios', 'acreedora', 'ingreso', false, 'BOB'),
  ('42', 'Ganancia de cambio', 'acreedora', 'ingreso', false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, 'BOB'), ('51', 'Gastos varios', 'deudora', 'gasto', false, 'BOB'),
  ('43', 'Ingresos varios (código nuevo)', 'acreedora', 'ingreso', false, 'BOB'), ('54', 'Gastos varios (código nuevo)', 'deudora', 'gasto', false, 'BOB'),
  ('52', 'Costo de materiales', 'deudora', 'gasto', false, 'BOB'), ('53', 'Pérdida de cambio', 'deudora', 'gasto', false, 'BOB'),
  ('55', 'Pérdida de cambio (código nuevo)', 'deudora', 'gasto', false, 'BOB');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, m.moneda
from app.plan_cuentas p cross join modelo m
order by length(m.codigo), m.codigo;

select public.guardar_tipo_cambio('2027-06-01', 6.96, 'BCB', 'comunicado de prueba');
select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'RC', 'TR']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_caja('AUS', 'Caja de ahorro USD', 'ahorro', 'USD', '10');
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.marcar_cuenta_deuda('15', 'cobrar');
select public.marcar_cuenta_deuda('16', 'cobrar');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select public.guardar_regla('AHORRO', 'entrada', 'USD', '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"23","importe":"total","persona":true}]');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_concepto('EGR', 'Gasto', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('EGR', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('TRAS', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('TRAS', 'salida', null, '2027-01-01',
  '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01',
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');

create temp table ids (k text primary key, v uuid);
create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Quispe', '7654321', 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(pg_temp.id(p), pg_temp.id('lin'), date '2027-01-01') from unnest(array['juan', 'ana']) p;
select public.guardar_concepto('CARNET', 'Carnet', 'ingreso_libre', 'MV', null, false, true, false, '{ADM,CON}');
select pg_temp.como('CON');
select public.guardar_tarifa('CARNET', '2027-01-01', 7);
create function pg_temp.err(p text) returns text language plpgsql as $$
declare h text;
begin execute p; perform pg_temp.flush(); return 'ok'; exception when others then get stacked diagnostics h = pg_exception_hint; return concat_ws(' ', sqlstate || ': ' || sqlerrm, '[' || nullif(h, '') || ']'); end $$;
create function pg_temp.cobrar(p_clave text, p_datos jsonb, p_igual boolean default false) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_ingreso(%L, %L, %L)', p_clave, jsonb_build_object('concepto', 'LIBRE', 'fondo', null) || p_datos, p_igual)) $$;
create function pg_temp.lineas(p_clave text) returns text language sql as $$
  select string_agg(concat_ws(' ', c.codigo, l.debe - l.haber, l.importe_me, l.tc), ', ' order by l.n) from app.operacion o join app.asiento a on a.operacion_id = o.id
  join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id where o.idempotency_key = 'ingreso:' || p_clave $$;

-- ============================================================ el ejemplo del lineamiento: 1.000 dólares a 6,96
select is(pg_temp.cobrar('d1', jsonb_build_object('importe', 1000, 'moneda', 'USD', 'persona_id', pg_temp.id('ana'), 'glosa', 'ingreso de una línea')), 'ok', 'se cobra en dólares');
select is(pg_temp.lineas('d1'), '13 6960.00 1000.00 6.960000, 41 -6960.00', 'entra a la caja en dólares y el ingreso va en bolivianos a la tasa del día');
select is(pg_temp.cobrar('d1', jsonb_build_object('importe', 1000, 'moneda', 'USD', 'persona_id', pg_temp.id('ana'), 'glosa', 'ingreso de una línea')), 'ok', 'el reintento devuelve el mismo');
select is((select count(*)::int from app.operacion), 1, 'y no cobra dos veces');
select matches(pg_temp.cobrar('d1', jsonb_build_object('importe', 1000, 'persona_id', pg_temp.id('ana'), 'glosa', 'ingreso de una línea')), '^P0001: la clave d1 ya se usó con otros datos', 'la misma clave en bolivianos es otro cobro');
select is(public.registrar_ingreso('d2', jsonb_build_object('concepto', 'LIBRE', 'fondo', null, 'importe', 50, 'moneda', 'USD', 'persona_id', pg_temp.id('ana')), false) ->> 'duplicado', 'true', 'un segundo cobro en dólares del mismo día se avisa');
select is(public.registrar_ingreso('b1', jsonb_build_object('concepto', 'LIBRE', 'fondo', null, 'importe', 50, 'persona_id', pg_temp.id('ana')), false) ->> 'duplicado', 'false', 'uno en bolivianos no es el mismo cobro');
select is(pg_temp.lineas('b1'), '11 50.00, 41 -50.00', 'y sin moneda sigue entrando a la caja en bolivianos');

-- ============================================================ rechazos
select matches(pg_temp.cobrar('e1', '{"importe":7,"moneda":"USD","concepto":"CARNET","pagador":"Taller"}'), '^P0001: el concepto Carnet tiene precio en bolivianos', 'lo que tiene precio no se cobra en dólares');
select matches(pg_temp.cobrar('e2', '{"importe":7,"moneda":"EUR","pagador":"Taller"}'), '^P0001: Elige la moneda', 'solo bolivianos o dólares');
select set_config('test.hoy', '2027-06-02', true);
savepoint ultima;
select is(pg_temp.cobrar('e3', '{"importe":7,"moneda":"USD","pagador":"Taller"}') || ' ' || pg_temp.lineas('e3'), 'ok 13 48.72 7.00 6.960000, 41 -48.72', 'sin la tasa del día vale la última registrada antes');
rollback to ultima;
select is(pg_temp.cobrar('b2', '{"importe":7,"pagador":"Taller"}'), 'ok', 'en bolivianos sí');
select set_config('test.hoy', '2027-06-01', true);
savepoint custodia;
select pg_temp.como('ADM');
select public.guardar_concepto('GAR', 'Garantía', 'garantia', 'MV', null, false, true, true, '{ADM,CON}');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select org_id, id, '19', 'Dólares en custodia', 'deudora', 'activo', true, false, 'USD' from app.plan_cuentas;
select public.guardar_caja('CUS', 'Dólares en custodia', 'ingresos', 'USD', '19');
select matches(app.sin_caja('aaaaaaaa-0000-0000-0000-000000000001'), 'con@test.local \(ingresos \$us\)', 'con la custodia creada, Configuración avisa que falta asignar la caja en dólares');
select pg_temp.como('CON');
select matches(pg_temp.cobrar('e5', '{"importe":7,"moneda":"USD","pagador":"Taller"}'), '^P0001: No tienes una caja general en dólares asignada', 'y no entra a la custodia por error');
select pg_temp.como('ADM');
select public.asignar_caja((select id from quien where rol = 'CON'), 'ingresos', 'USD', 'IUS');
select pg_temp.como('CON');
select is(pg_temp.cobrar('e5', '{"importe":7,"moneda":"USD","pagador":"Taller"}'), 'ok', 'con la suya, cobra');
select matches(pg_temp.cobrar('e6', '{"importe":7,"moneda":"USD","pagador":"Taller","concepto":"GAR"}'), '^P0001: Una garantía o dinero de otra persona en dólares se registra en Cuentas', 'una garantía en dólares va como deuda');
rollback to custodia;
select pg_temp.como('ADM-B');
select public.abrir_gestion(2027);
select matches(pg_temp.cobrar('e4', '{"importe":7,"moneda":"USD","pagador":"Taller"}'), '^P0001: no hay una caja general en dólares configurada', 'sin caja en dólares lo dice');
select pg_temp.como('CON');

-- ============================================================ recibo impreso y anulación
insert into ids select k, o.id from (values ('od', 'ingreso:d1'), ('ob', 'ingreso:b1')) v (k, c) join app.operacion o on o.idempotency_key = v.c;
select is((select string_agg(concat_ws(' ', j ->> 'moneda', j ->> 'total', j ->> 'tc'), ', ' order by n) from jsonb_array_elements(public.imprimir_recibos(array[pg_temp.id('od'), pg_temp.id('ob')])) with ordinality t (j, n)),
  'USD 1000.00 6.960000, BOB 50.00', 'el recibo dice la moneda y, en dólares, la tasa');
select public.registrar_ahorro('a1', jsonb_build_object('persona_id', pg_temp.id('juan'), 'importe', 20, 'moneda', 'USD'));
select is((select j ->> 'moneda' from jsonb_array_elements(public.imprimir_recibos(array[(select o.id from app.operacion o where o.serie = 'AH')])) j), 'USD', 'el de ahorro también');
select is(pg_temp.err(format('select public.anular_recibos(array[%L::uuid], %L)', pg_temp.id('od'), 'mal cobrado')), 'ok', 'se anula');
select is((select coalesce(sum(l.debe - l.haber), 0) || ' / ' || coalesce(sum(case when l.debe > 0 then l.importe_me else -l.importe_me end), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = '13'), '0.00 / 0.00', 'y la caja vuelve a cero en las dos monedas');

-- ============================================================ auxiliar
select pg_temp.como('AUX');
select matches(pg_temp.cobrar('x1', '{"importe":30,"moneda":"USD","pagador":"Taller"}'), '^42501', 'la auxiliar no: los conceptos de importe libre son de Contabilidad');
select pg_temp.como('VEN');
select matches(pg_temp.cobrar('x2', '{"importe":30,"moneda":"USD","pagador":"Taller"}'), '^42501', 'el delegado no');
select * from finish();
rollback;
