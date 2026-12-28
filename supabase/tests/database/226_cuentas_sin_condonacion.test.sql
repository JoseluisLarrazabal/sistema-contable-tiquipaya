begin;
select plan(22);

-- Cuentas (28-dic): sin condonación, hasta 100 cuotas, la deuda en dólares a su tasa y, sin la tasa del día, la última anterior.

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-05-31')::date $$;

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;

select pg_temp.como('a');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'), ('11', 'Caja Bs', 'deudora', 'activo', true, 'BOB'), ('13', 'Caja USD', 'deudora', 'activo', true, 'USD'),
  ('14', 'Por cobrar Bs', 'deudora', 'activo', true, 'BOB'), ('15', 'Por cobrar USD', 'deudora', 'activo', true, 'USD'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB'), ('24', 'Por pagar Bs', 'acreedora', 'pasivo', true, 'BOB'), ('25', 'Por pagar USD', 'acreedora', 'pasivo', true, 'USD'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB'), ('31', 'Capital', 'acreedora', 'patrimonio', true, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'), ('42', 'Ganancia cambio', 'acreedora', 'ingreso', true, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, 'BOB'), ('51', 'Gasto', 'deudora', 'gasto', true, 'BOB'), ('52', 'Perdida cambio', 'deudora', 'gasto', true, 'BOB'))
  v (codigo, nombre, nat, clase, imp, mon);
select public.marcar_cuenta_deuda(c, t) from (values ('14', 'cobrar'), ('15', 'cobrar'), ('24', 'pagar'), ('25', 'pagar')) v (c, t);
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11'), public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"52","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01',
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"52","importe":"diferencia_cambio"}]');
create temp table ids (k text primary key, v uuid);
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Ana Ficticia', '1000001', 'natural');
-- La única tasa del BCB es de hace tres días: hoy no hay.
insert into app.tipo_cambio (org_id, fecha, valor, evidencia) values ('aaaaaaaa-0000-0000-0000-000000000001', '2027-05-28', 11.68, 'prueba');

select pg_temp.como('c');
create temp table r (k text primary key, j jsonb);
create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.oid(p text) returns uuid language sql as $$ select (j ->> 'obligacion_id')::uuid from r where k = p $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.o(p_k text, p_rpc text, p_datos jsonb) returns text language plpgsql as $$
declare v jsonb;
begin
  execute format('select public.%I($1, $2)', p_rpc) into v using p_k, p_datos;
  perform pg_temp.flush();
  insert into r values (p_k, v);
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.sin(p_k text, p jsonb) returns text language sql as $$
  select pg_temp.o(p_k, 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.id('ana'), 'cuenta', '14',
    'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 100, 'descripcion', 'Deuda ficticia') || p) $$;
create function pg_temp.caja(p_k text, p jsonb) returns text language sql as $$
  select pg_temp.o(p_k, 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.id('ana'), 'cuenta', '15', 'caja', 'IUS',
    'importe', 1000, 'descripcion', 'Préstamo ficticio') || p) $$;
create function pg_temp.pago(p_k text, p_deuda text, p jsonb) returns text language sql as $$
  select pg_temp.o(p_k, 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid(p_deuda)) || p) $$;
create function pg_temp.asi(p_k text) returns text language sql as $$
  select string_agg(concat_ws(' ', c.codigo, l.debe - l.haber), ', ' order by c.codigo) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
  where l.asiento_id = (select (j ->> 'asiento_id')::uuid from r where k = p_k) $$;
create function pg_temp.saldo(p_k text) returns text language sql as $$
  select s.me || '/' || s.bs from app.obligacion_saldo('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.oid(p_k)) s $$;

-- ============================================================ sin condonación
select is(pg_temp.sin('mc', '{}') || pg_temp.sin('mp', '{"tipo":"pagar","cuenta":"24"}'), 'okok', 'una deuda por cobrar y otra por pagar');
select is(pg_temp.o('c1', 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid(k), 'clase', 'condonacion',
  'lineas', '[{"cuenta":"51","fondo":"F1","importe":10,"comprobante":"Acta"}]'::jsonb)), 'P0001: Las deudas no se condonan.', 'la base no condona: ' || k)
from unnest(array['mc', 'mp']) k;
select is(pg_temp.o('re', 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('mc'), 'clase', 'rendicion',
  'lineas', '[{"cuenta":"51","fondo":"F1","importe":10,"comprobante":"Factura"}]'::jsonb)), 'ok', 'la rendición de fondos sigue igual');

-- ============================================================ hasta 100 cuotas
create function pg_temp.cuotas(n int) returns jsonb language sql as $$
  select jsonb_build_object('importe', n, 'cuotas', jsonb_agg(jsonb_build_object('vencimiento', '2027-06-30', 'importe', 1))) from generate_series(1, n) $$;
select is(pg_temp.sin('q100', pg_temp.cuotas(100)), 'ok', 'un plan de 100 cuotas');
select matches(pg_temp.sin('q101', pg_temp.cuotas(101)), 'una lista de 1 a 100', 'y no de 101');

-- ============================================================ la deuda en dólares a su tasa
select is(pg_temp.sin('u0', '{"cuenta":"15","moneda":"USD","importe":1000}'), 'P0001: Escribe la tasa de la deuda: Bs por dólar.', 'sin tasa no se registra');
select matches(pg_temp.sin('u0', '{"cuenta":"15","moneda":"USD","importe":1000,"tasa_pactada":7.5,"tc":11.68}'), 'se registra a su tasa \(7.5\), no a 11.68', 'ni con dos tasas');
select is(pg_temp.sin('u1', '{"cuenta":"15","moneda":"USD","importe":1000,"tasa_pactada":7.5}'), 'ok', 'USD 1.000 a 7,50 con el BCB en 11,68');
select is(pg_temp.asi('u1') || ' · ' || pg_temp.saldo('u1'), '15 7500.00, 31 -7500.00 · 1000.00/7500.00', 'el asiento de origen va a la tasa de la deuda');
select is(pg_temp.pago('u1p', 'u1', '{"caja":"ING","importe":7500,"tc_real":7.5}'), 'ok', 'se cobra completa en Bs a 7,50');
select is(pg_temp.asi('u1p') || ' · ' || pg_temp.saldo('u1'), '11 7500.00, 15 -7500.00 · 0.00/0.00', 'sin diferencia de cambio');

-- Con dólares en efectivo: la caja va a su valor en libros (el del BCB), la deuda a la suya.
select is(pg_temp.caja('rec', '{"tipo":"pagar","cuenta":"25","importe":5000,"tasa_pactada":11.68}'), 'ok', 'entran dólares a la caja, con la última tasa: hoy no hay');
select is(pg_temp.caja('pre', '{"tasa_pactada":7.5}'), 'ok', 'préstamo de USD 1.000 a 7,50 desde la caja');
select is(pg_temp.asi('pre'), '13 -11680.00, 15 7500.00, 52 4180.00', 'sale la caja a 11,68, nace la deuda a 7,50 y la diferencia es pérdida');
select is(pg_temp.pago('pre1', 'pre', '{"caja":"IUS","importe":1000}'), 'ok', 'se cobra en dólares');
select is(pg_temp.asi('pre1'), '13 11680.00, 15 -7500.00, 42 -4180.00', 'y la ganancia compensa la pérdida');
select is(pg_temp.pago('rec1', 'rec', '{"caja":"ING","importe":1168,"tc_real":11.68}'), 'ok', 'una deuda por pagar en dólares también se paga en Bs');

-- ============================================================ fuera del ajuste por tipo de cambio
-- Una deuda como la anterior al 28-dic: tasa pactada 7 solo informativa, asiento a la del BCB.
reset role;
create function pg_temp.vieja() returns void language plpgsql as $$
declare v_org uuid := 'aaaaaaaa-0000-0000-0000-000000000001'; d uuid; a uuid;
begin
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, tasa_pactada, tasa_en_libros, fecha, descripcion)
  values (v_org, 'cobrar', 'CXC', app.siguiente_numero('CXC'), pg_temp.id('ana'), '15', 'USD', 100, 7, false, '2027-05-31', 'Anterior') returning id into d;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, importe) values (v_org, d, 1, 100);
  a := app.crear_asiento('2027-05-31', 'ajuste', 'Deuda anterior', jsonb_build_array(
    jsonb_build_object('cuenta', '15', 'debe', 1168, 'importe_me', 100, 'tc', 11.68, 'persona_id', pg_temp.id('ana'), 'obligacion_id', d),
    jsonb_build_object('cuenta', '31', 'haber', 1168)));
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella) values (v_org, d, 'origen', a, 100, 'vieja', 'x');
  perform pg_temp.flush();
  insert into r values ('vieja', jsonb_build_object('obligacion_id', d));
end $$;
select pg_temp.vieja();
select public.guardar_cuentas_cambio('42', '52', 'F1');
select set_config('test.hoy', '2027-07-01', true);
select public.guardar_tipo_cambio('2027-06-30', 12, 'BCB', 'comunicado de prueba', null, true);
select is((select string_agg(x ->> 'codigo', ',' order by x ->> 'codigo') from jsonb_array_elements(public.ajuste_cambio_previo('2027-06-30') -> 'lineas') x),
  '13', 'se ajusta la caja en dólares y ninguna deuda con tasa pactada');
select is((select count(*)::int from jsonb_array_elements(public.conciliacion() -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c where not (c ->> 'coincide')::boolean), 0,
  'auxiliar = mayor con deudas a su tasa y la anterior');
select is(pg_temp.pago('v1', 'vieja', '{"caja":"ING","importe":700,"tc_real":7}'), 'ok', 'la anterior se cobra a su tasa pactada');
select is(pg_temp.asi('v1') || ' · ' || pg_temp.saldo('vieja'), '11 700.00, 15 -1168.00, 52 468.00 · 0.00/0.00', 'baja su valor en libros y la diferencia es pérdida');

select * from finish();
rollback;
