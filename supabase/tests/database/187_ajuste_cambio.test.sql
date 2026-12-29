begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(67);

-- FX-02 y FX-03 (docs/plan-ajuste-cambio.md): ajuste por tipo de cambio y dólares entre cajas propias. El «hoy» lo mueve cada paso.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-06-01')::date $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;
create function pg_temp.sin_coincidir() returns int language sql as $$
  select count(*)::int from public.conciliacion() j, jsonb_array_elements(j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c where not (c ->> 'coincide')::boolean $$;

-- Las deudas en dólares sin tasa propia (apertura y anteriores al 28-dic) se siguen ajustando. Para crearlas por la RPC se quita la exigencia solo
-- dentro de esta prueba (se deshace al final); las que nacen con tasa quedan fuera (226).
do $$ begin execute replace(replace(pg_get_functiondef('public.crear_obligacion_sin_efectivo(text,jsonb)'::regprocedure),
  'if v_tasa is null or v_tasa <= 0', 'if v_tasa <= 0'), 'v_tc := v_tasa;', 'v_tc := coalesce(v_tasa, app.obl_tasa(v_org, v_fecha, v_tc));'); end $$;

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
-- Ayudante: con un plan activo, cambiarlo pide el permiso que da el servidor (lo prueba 206).
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol in ('ADM', 'CON');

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
select public.guardar_caja('CUS', 'Dólares en custodia', 'ingresos', 'USD', '18');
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
-- El ingreso en dólares entra por el motor: la prueba no depende de la pantalla
create function pg_temp.dolares(n numeric) returns void language sql as $$
  select app.contabilizar_operacion(app.registrar_operacion(jsonb_build_object('idempotency_key', 'usd' || n, 'sentido', 'entrada', 'caja', 'IUS', 'tc', 6.96,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', n))), false)) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; perform pg_temp.flush(); return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
-- Bs / USD de una cuenta en los libros
create function pg_temp.s(p text) returns text language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) || ' / ' || coalesce(sum(case when l.debe > 0 then l.importe_me else -l.importe_me end), 0)
  from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p and l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.ajustar(p_fecha date) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_ajuste_cambio(%L, %s, %s)', p_fecha, j ->> 'ganancia', j ->> 'perdida')) from public.ajuste_cambio_previo(p_fecha) j $$;
create function pg_temp.anular() returns text language sql as $$
  select pg_temp.err(format('select public.anular_ajuste_cambio(%L, %L)', id, 'error de tasa')) from public.ajustes_cambio() where anulada_motivo is null limit 1 $$;
create function pg_temp.flujo() returns text language sql as $$
  select concat_ws(' ', f ->> 'cuadra', f #>> '{operacion,neto}', f #>> '{financiamiento,neto}', f #>> '{cambio,neto}') from public.flujo_efectivo(app.hoy('aaaaaaaa-0000-0000-0000-000000000001')) f $$;

-- ============================================================ el ejemplo del lineamiento: 1.000 dólares a 6,96, a custodia, y 10,00 al cierre
savepoint ejemplo;
select pg_temp.como('CON');
select pg_temp.dolares(1000);
select pg_temp.flush();
select is(pg_temp.s('13'), '6960.00 / 1000.00', 'cobro en dólares');
select pg_temp.dia('2027-09-10');
select public.guardar_tipo_cambio('2027-09-10', 8, 'BCB', 'comunicado de prueba', null, true);
select public.registrar_traspaso('t1', '{"origen":"IUS","destino":"CUS","importe":1000,"glosa":"a custodia"}', false);
select pg_temp.flush();
select is(pg_temp.s('13') || ' y ' || pg_temp.s('18'), '0.00 / 0.00 y 6960.00 / 1000.00', 'a custodia pasan los mismos dólares y los mismos bolivianos, sin resultado');
select is((select o.tc from app.operacion o where o.caja_destino_id is not null), 8.000000, 'la operación conserva la tasa del día');
savepoint anulado;
select public.anular_recibos(array[(select o.id from app.operacion o where o.caja_destino_id is not null)], 'no se movió');
select pg_temp.flush();
select is(pg_temp.s('13') || ' y ' || pg_temp.s('18') || ', sin coincidir ' || pg_temp.sin_coincidir(), '6960.00 / 1000.00 y 0.00 / 0.00, sin coincidir 0', 'anulado, vuelven por el mismo valor');
rollback to anulado;
select pg_temp.dia('2028-01-05');
select public.abrir_gestion(2028);
select is((public.ajuste_cambio_previo('2027-12-31') ->> 'tc')::numeric, 8::numeric, 'sin la tasa del cierre vale la última registrada antes');
select matches(pg_temp.err($$select public.registrar_ajuste_cambio('2027-12-31', 0, 0)$$), '^P0001: Faltan las cuentas del ajuste', 'primero se eligen las cuentas');
select matches(pg_temp.err($$select public.guardar_cuentas_cambio('53', '42', 'F1')$$), '^P0001: la cuenta 53 no sirve para la ganancia', 'cada una en su clase');
select matches(pg_temp.err($$select public.guardar_cuentas_cambio('42', '53', 'NO')$$), '^P0001: el fondo NO no existe', 'con un fondo que existe');
select is(pg_temp.err($$select public.guardar_cuentas_cambio('42', '53', 'F1')$$), 'ok', 'cuentas elegidas');
select matches(pg_temp.err($$select public.registrar_ajuste_cambio('2027-12-31', 0, 0)$$), '^P0001: El cálculo cambió', 'y el cálculo sale con esa tasa');
select public.guardar_tipo_cambio('2027-12-31', 10, 'BCB', 'comunicado de prueba', null, true);
select is((select concat_ws(' ', j ->> 'ganancia', j ->> 'perdida', jsonb_array_length(j -> 'lineas')) from public.ajuste_cambio_previo('2027-12-31') j), '3040.00 0 1', 'ganancia de 3.040');
select matches(pg_temp.err($$select public.registrar_ajuste_cambio('2027-12-31', 3000, 0)$$), '^P0001: El cálculo cambió', 'solo se registra lo que se vio');
select matches(pg_temp.err($$select public.registrar_ajuste_cambio('2027-12-30', 3040, 0)$$), '^P0001: El ajuste por tipo de cambio se registra al último día', 'solo a fin de mes');
select is(pg_temp.ajustar('2027-12-31'), 'ok', 'ajuste registrado');
select is(pg_temp.s('18'), '10000.00 / 1000.00', 'los mismos dólares valen 10.000');
select is((select count(*)::int from app.ajuste_cierre where tipo = 'cambio'), 1, 'es un ajuste de cierre');
select matches(pg_temp.ajustar('2027-12-31'), '^P0001: Los saldos en dólares ya están', 'no se registra dos veces');
select pg_temp.dia('2027-12-31');
select is(pg_temp.flujo(), 'true 6960.00 0 3040.00', 'en el flujo de efectivo va aparte, como diferencia de cambio');
select is((select concat_ws(' ', e ->> 'cuadra', e ->> 'excedente') from public.estados_financieros() e), 'true 10000.00', 'y suma al excedente');
select pg_temp.dia('2028-01-05');
select matches(pg_temp.err($$select public.guardar_tipo_cambio('2027-12-31', 6.5, 'BCB', 'comunicado de prueba', 'mal copiada', true)$$), '^P0001: La tasa del 31/12/2027 ya se usó', 'la tasa usada no se cambia');
select is(pg_temp.anular(), 'ok', 'se anula con motivo');
select is(pg_temp.sin_coincidir(), 0, 'el pase a custodia, el ajuste y su anulación concilian');
select is(pg_temp.s('18'), '6960.00 / 1000.00', 'y vuelve a lo anterior');
select is(pg_temp.err($$select public.guardar_tipo_cambio('2027-12-31', 6.5, 'BCB', 'comunicado de prueba', 'mal copiada', true)$$), 'ok', 'entonces sí se corrige la tasa');
select is((select concat_ws(' ', j ->> 'ganancia', j ->> 'perdida') from public.ajuste_cambio_previo('2027-12-31') j), '0 460.00', 'a 6,50, pérdida de 460');
select is(pg_temp.ajustar('2027-12-31'), 'ok', 'ajuste con pérdida');
select is(pg_temp.s('18'), '6500.00 / 1000.00', 'los dólares valen 6.500');
select pg_temp.dia('2027-12-31');
select is(pg_temp.flujo(), 'true 6960.00 0 -460.00', 'la anulación y el nuevo ajuste también cuadran en el flujo');
select is((select string_agg(concat_ws(' ', tc, ganancia, perdida, anulada_motivo), ' | ' order by anulada_motivo nulls last) from public.ajustes_cambio()), '10.000000 3040.00 0 error de tasa | 6.500000 0 460.00', 'el historial conserva los dos');
rollback to ejemplo;

-- ============================================================ lo que pasa entre la fecha del ajuste y el día en que se registra
savepoint entremedio;
select pg_temp.como('CON');
select pg_temp.dolares(1000);
insert into ids values ('d1', (public.crear_obligacion_sin_efectivo('d1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '16', 'moneda', 'USD', 'importe', 50,
  'persona_id', pg_temp.id('ana'), 'descripcion', 'venta al crédito', 'contrapartida', jsonb_build_object('cuenta', '31'))) ->> 'obligacion_id')::uuid);
select pg_temp.flush();
select public.guardar_cuentas_cambio('42', '53', 'F1');
select pg_temp.dia('2027-08-02');
select public.guardar_tipo_cambio(d, 10, 'BCB', 'comunicado de prueba', null, true) from unnest(array['2027-06-30', '2027-07-31', '2027-08-02']::date[]) d;
select public.registrar_traspaso('t1', '{"origen":"IUS","destino":"CUS","importe":1000,"glosa":"a custodia"}', false);
select public.cobrar_pagar_obligacion('c1', jsonb_build_object('obligacion_id', pg_temp.id('d1'), 'caja', 'IUS', 'importe', 40));
select pg_temp.flush();
select matches(pg_temp.ajustar('2027-06-30'), '^P0001: Se cobró, pagó o cambió de cuenta después del 30/06/2027', 'un cobro parcial posterior también se avisa');
select public.anular_recibos(array[(select m.operacion_id from app.obligacion_movimiento m where m.clase = 'aplicacion')], 'mal cobrado');
savepoint viva;
select is(pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', (select m.asiento_id from app.obligacion_movimiento m where m.clase = 'origen'), 'no era deuda')), 'ok', 'la deuda se anula después de la fecha');
select is(pg_temp.ajustar('2027-06-30'), 'ok', 'y ya no frena el ajuste');
rollback to viva;
select is(pg_temp.ajustar('2027-06-30'), 'ok', 'ajuste al 30/06 con el pase a custodia ya hecho');
select matches(pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', (select m.asiento_id from app.obligacion_movimiento m where m.clase = 'origen'), 'no era deuda')),
  '^P0001: La deuda .* tiene un ajuste por tipo de cambio al 30/06/2027', 'para anular una deuda ya ajustada, primero el ajuste');
select is(concat_ws(' y ', pg_temp.s('13'), pg_temp.s('18')), '3040.00 / 0.00 y 6960.00 / 1000.00', 'el ajuste quedó en la caja de donde salieron');
select is((select concat_ws(' ', j ->> 'ganancia', j ->> 'perdida', jsonb_array_length(j -> 'lineas')) from public.ajuste_cambio_previo('2027-07-31') j), '0 0 0', 'antes del pase no hay nada más que ajustar');
savepoint medio;
select public.registrar_traspaso('t2', '{"origen":"CUS","destino":"IUS","importe":10,"glosa":"devuelve"}', false);
select public.registrar_traspaso('t3', '{"origen":"IUS","destino":"CUS","importe":10,"glosa":"a custodia"}', false);
select pg_temp.flush();
select is((select sum(l.debe) from app.asiento a join app.asiento_linea l on l.asiento_id = a.id where a.glosa like '%a custodia%' and l.importe_me = 10), 100.00, 'una media absurda no se usa: vale la tasa del día');
rollback to medio;
select pg_temp.dia('2027-09-01');
select public.guardar_tipo_cambio('2027-08-31', 10, 'BCB', 'comunicado de prueba', null, true);
select is((select concat_ws(' ', j ->> 'ganancia', j ->> 'perdida', jsonb_array_length(j -> 'lineas')) from public.ajuste_cambio_previo('2027-08-31') j), '0.00 0.00 2', 'dos cajas propias que se compensan');
select is(pg_temp.ajustar('2027-08-31'), 'ok', 'se registra sin ganancia ni pérdida');
select is(concat_ws(' y ', pg_temp.s('13'), pg_temp.s('18'), pg_temp.s('42')), '0.00 / 0.00 y 10000.00 / 1000.00 y -3192.00 / 0', 'cada caja queda a la tasa; la ganancia, una sola vez');
select is(pg_temp.anular(), 'ok', 'se anula el último');
select public.guardar_tipo_cambio('2027-09-01', 10, 'BCB', 'comunicado de prueba', null, true);
select public.cobrar_pagar_obligacion('c2', jsonb_build_object('obligacion_id', pg_temp.id('d1'), 'caja', 'IUS', 'importe', 50));
select matches(pg_temp.anular(), '^P0001: Después de este ajuste se cobró o se pagó: .* Anula primero ese movimiento', 'con la deuda ya cobrada al valor ajustado, primero el cobro');
rollback to entremedio;

-- ============================================================ cambio de plan entre la fecha del ajuste y el día en que se registra
savepoint plan_nuevo;
select pg_temp.como('CON');
select pg_temp.dolares(1000);
select pg_temp.flush();
select public.guardar_cuentas_cambio('42', '53', 'F1');
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2027-07-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, m.moneda
from app.plan_cuentas p cross join modelo m where p.codigo = 'v1' order by length(m.codigo), m.codigo;
select pg_temp.dia('2027-08-02');
select public.guardar_tipo_cambio(d, 10, 'BCB', 'comunicado de prueba', null, true) from unnest(array['2027-06-30', '2027-07-31', '2027-08-02']::date[]) d;
create function pg_temp.pasar() returns text language sql as $$ select pg_temp.err(format('select public.traspasar_saldos_plan(%L)', (select id from app.plan_cuentas where codigo = 'v1'))) $$;
select is(public.ajuste_cambio_previo('2027-07-31') ->> 'plan_viejo', 'true', 'con los saldos en el plan anterior, el cálculo lo dice');
select matches(pg_temp.ajustar('2027-07-31'), '^P0001: Hay saldos en dólares en las cuentas del plan anterior', 'y no se registra');
select is(pg_temp.pasar(), 'ok', 'pasan los saldos');
select is(pg_temp.ajustar('2027-06-30'), 'ok', 'el ajuste anterior al cambio va a las cuentas de ese plan');
select matches(pg_temp.ajustar('2027-07-31'), '^P0001: Hay saldos en dólares en las cuentas del plan anterior', 'y sus bolivianos también tienen que pasar');
select is(pg_temp.pasar(), 'ok', 'pasan');
select is((select concat_ws(' ', j ->> 'plan_viejo', j ->> 'ganancia', j ->> 'perdida', jsonb_array_length(j -> 'lineas')) from public.ajuste_cambio_previo('2027-07-31') j), 'false 0 0 0', 'la ganancia no se registra dos veces');
rollback to plan_nuevo;

-- ============================================================ caja, deudas y ahorro a la vez, por socio
select pg_temp.como('CON');
select pg_temp.dolares(100);
insert into ids values ('d1', (public.crear_obligacion_sin_efectivo('d1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '16', 'moneda', 'USD', 'importe', 50,
  'persona_id', pg_temp.id('ana'), 'descripcion', 'venta al crédito', 'contrapartida', jsonb_build_object('cuenta', '31'))) ->> 'obligacion_id')::uuid);
select public.registrar_ahorro('a1', jsonb_build_object('persona_id', pg_temp.id('juan'), 'importe', 20, 'moneda', 'USD'));
select public.registrar_ahorro('a2', jsonb_build_object('persona_id', pg_temp.id('ana'), 'importe', 5, 'moneda', 'USD'));
select pg_temp.flush();
select public.guardar_cuentas_cambio('42', '53', 'F1');
select pg_temp.dia('2027-07-02');
select public.guardar_tipo_cambio('2027-06-30', 7.96, 'BCB', 'comunicado de prueba', null, true);
select public.guardar_tipo_cambio('2027-07-02', 7.96, 'BCB', 'comunicado de prueba', null, true);
select is((select string_agg(concat_ws(' ', x ->> 'codigo', split_part(x ->> 'persona', ' ', 1), x ->> 'me', x ->> 'diferencia'), ', ' order by n) from public.ajuste_cambio_previo('2027-06-30') j, jsonb_array_elements(j -> 'lineas') with ordinality t (x, n)),
  '10 25.00 25.00, 13 100.00 100.00, 16 Ana 50.00 50.00, 23 Ana -5.00 -5.00, 23 Juan -20.00 -20.00', 'una fila por cuenta, socio y deuda');
savepoint pagada;
select public.cobrar_pagar_obligacion('c1', jsonb_build_object('obligacion_id', pg_temp.id('d1'), 'caja', 'IUS', 'importe', 50));
select pg_temp.flush();
select is(pg_temp.s('42'), '-50.00 / 0', 'cobrar a otra tasa ya registra la ganancia realizada');
select matches(pg_temp.ajustar('2027-06-30'), '^P0001: Se cobró, pagó o cambió de cuenta después del 30/06/2027', 'una deuda pagada después del corte no se ajusta: explica qué hacer');
rollback to pagada;
select is(pg_temp.ajustar('2027-06-30'), 'ok', 'se registran juntos');
select is(concat_ws(' y ', pg_temp.s('10'), pg_temp.s('23')), '199.00 / 25.00 y -199.00 / -25.00', 'el ahorro en caja y lo que se debe a los socios siguen iguales');
select is(pg_temp.sin_coincidir(), 0, 'la conciliación coincide');
select is(pg_temp.flujo(), 'true 696.00 174.00 125.00', 'en el flujo, solo lo que cambió el efectivo');
select is((select concat_ws(' ', j #>> '{total,ingresos}', j #>> '{total,egresos}', j #>> '{total,otros}', j #>> '{total,diferencia}', j ->> 'devengadas', j ->> 'traspasos')
           from public.informe_bases('2027-06-02', '2027-06-30') j), '125.00 0 0 0.00 [] []', 'en el informe a las bases, solo lo que cambió el efectivo');
select is((select count(*)::int from app.ajuste_cierre), 0, 'a mitad de año no es ajuste de cierre');
select is(pg_temp.err(format('select public.cobrar_pagar_obligacion(%L, %L)', 'c1', jsonb_build_object('obligacion_id', pg_temp.id('d1'), 'caja', 'IUS', 'importe', 50))), 'ok', 'la deuda se cobra después del ajuste');
select is(pg_temp.s('16'), '0.00 / 0.00', 'y queda en cero en las dos monedas');
select public.guardar_tipo_cambio('2027-05-31', 7, 'BCB', 'comunicado de prueba', null, true);
select matches(pg_temp.err($$select public.registrar_ajuste_cambio('2027-05-31', 0, 0)$$), '^P0001: Ya hay un ajuste al 30/06/2027', 'no se ajusta una fecha anterior al último ajuste');
select matches(pg_temp.err($$select public.cambiar_estado_cuenta((select id from app.cuenta where codigo = '42' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), false, 'prueba')$$), 'el ajuste por tipo de cambio', 'la cuenta elegida no se apaga');

-- ============================================================ cambiar dólares por bolivianos: ganancia y pérdida en cuentas distintas
create temp table antes as select pg_temp.s('42') as g, pg_temp.s('53') as p;
select public.registrar_traspaso('v1', '{"origen":"IUS","destino":"ING","importe":10,"recibido":80,"glosa":"venta de dólares"}', false);
select public.registrar_traspaso('v2', '{"origen":"IUS","destino":"ING","importe":10,"recibido":79,"glosa":"venta de dólares"}', false);
select pg_temp.flush();
select is((select string_agg(c.codigo || ' ' || (l.debe - l.haber), ', ' order by a.numero) from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id
           where a.tipo = 'traspaso' and c.codigo in ('42', '53')), '42 -0.40, 53 0.60', 'la ganancia va a la de ganancia y la pérdida a la de pérdida');

-- ============================================================ permisos
select pg_temp.como('FIS');
select is((select count(*)::int from public.ajustes_cambio()), 1, 'FIS ve los registrados');
select matches(pg_temp.err($$select public.ajuste_cambio_previo('2027-06-30')$$), '^42501', 'y no calcula');
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.registrar_ajuste_cambio('2027-06-30', 1, 1)$$), '^42501', 'AUX no registra');
select pg_temp.como('ADM-B');
select is((select count(*)::int from public.ajustes_cambio()), 0, 'otra organización no los ve');
select * from finish();
rollback;
