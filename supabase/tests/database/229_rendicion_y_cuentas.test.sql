begin;
select plan(22);

-- Solo se rinde lo entregado en una cuenta que se rinde (un préstamo no), y las cuentas apagadas del plan vigente se encienden.

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-05-31'::date $$;

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
-- Org B no tiene plan: encender no debe fallar.
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;

select pg_temp.como('a');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB', v.activa
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, true), ('19', 'Caja Bs', 'deudora', 'activo', true, true),
  ('12', 'Exigible', 'deudora', 'activo', false, true), ('121', 'Cuentas por cobrar', 'deudora', 'activo', false, true),
  ('12101', 'Préstamos', 'deudora', 'activo', false, true), ('1210101', 'Préstamos a socios', 'deudora', 'activo', true, true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, true), ('24', 'Por pagar', 'acreedora', 'pasivo', true, true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, true), ('31', 'Capital', 'acreedora', 'patrimonio', true, true),
  ('5', 'Gastos', 'deudora', 'gasto', false, true), ('51', 'Gasto', 'deudora', 'gasto', true, true),
  -- Apagadas: una cadena entera, una hoja bajo un grupo encendido y un grupo sin cuentas de movimiento.
  ('6', 'Otros gastos', 'deudora', 'gasto', false, false), ('61', 'Deterioros', 'deudora', 'gasto', false, false), ('611', 'Deterioros', 'deudora', 'gasto', false, false),
  ('61101', 'Deterioro de CxC', 'deudora', 'gasto', true, false), ('52', 'Ajustes', 'deudora', 'gasto', true, false), ('7', 'Grupo vacío', 'deudora', 'gasto', false, false))
  v (codigo, nombre, nat, clase, imp, activa)
order by length(v.codigo), v.codigo;
-- Las de anticipos con su código real (11203…).
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, 'deudora', 'activo', v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('11', 'Anticipos', false), ('112', 'Anticipos', false), ('11203', 'Anticipos y rendiciones', false), ('1120303', 'Fondos a rendir', true), ('1120304', 'Otros fondos a rendir', true)) v (codigo, nombre, imp) order by length(v.codigo);
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '19');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');
create temp table ids (k text primary key, v uuid);
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Ana Ficticia', '1000001', 'natural');
insert into ids select 'bet', public.guardar_persona(null, 'S-002', 'Beto Ficticio', '1000002', 'natural');

select pg_temp.como('c');
-- ============================================================ qué cuentas rinden
select throws_like($$select public.marcar_cuenta_deuda('24', 'pagar', true)$$, 'solo una cuenta por cobrar%', 'una cuenta por pagar no se rinde');
select lives_ok($$select public.marcar_cuenta_deuda(c, t) from (values ('1210101', 'cobrar'), ('1120303', 'cobrar'), ('24', 'pagar')) v (c, t)$$, 'sin decirlo, una cuenta no se rinde');
select is((select count(*)::int from app.cuenta_deuda where rinde), 0, 'ninguna se rinde todavía');
select app.rinde_inicial();
select is((select string_agg(cuenta_codigo, ',') from public.v_cuentas_deuda where rinde), '1120303', 'la migración enciende solo las de anticipos y fondos a rendir');
select matches((select motivo from app.audit_log where tabla = 'cuenta_deuda' and accion = 'UPDATE' order by id desc limit 1), 'se rinden', 'con su motivo en la bitácora');
select public.marcar_cuenta_deuda('1120304', 'cobrar', true);

create temp table r (k text primary key, j jsonb);
create function pg_temp.oid(p text) returns uuid language sql as $$ select (j ->> 'obligacion_id')::uuid from r where k = p $$;
create function pg_temp.o(p_k text, p_rpc text, p_datos jsonb) returns text language plpgsql as $$
declare v jsonb;
begin
  execute format('select public.%I($1, $2)', p_rpc) into v using p_k, p_datos;
  set constraints all immediate; set constraints all deferred;
  insert into r values (p_k, v);
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.entregar(p_k text, p_cuenta text) returns text language sql as $$
  select pg_temp.o(p_k, 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', (select v from ids where k = 'ana'), 'cuenta', p_cuenta, 'caja', 'ING',
    'importe', 200, 'descripcion', 'Dinero ficticio entregado')) $$;
create function pg_temp.rinde(p_k text, p_deuda text) returns text language sql as $$
  select pg_temp.o(p_k, 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid(p_deuda), 'clase', 'rendicion',
    'lineas', '[{"cuenta":"51","fondo":"F1","importe":10,"comprobante":"Factura"}]'::jsonb)) $$;
create function pg_temp.reclas(p_k text, p_deuda text, p_cuenta text) returns text language sql as $$
  select pg_temp.o(p_k, 'reclasificar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid(p_deuda), 'persona_id', (select v from ids where k = 'bet'),
    'cuenta', p_cuenta, 'motivo', 'Cambio', 'respaldo', 'Acta 2', 'saldo', 200)) $$;
create function pg_temp.ficha(p text) returns text language sql as $$ select public.ficha_obligacion(pg_temp.oid(p)) ->> 'se_rinde' $$;


-- La caja empieza vacía: entra un préstamo recibido.
select is(pg_temp.o('seed', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'pagar', 'persona_id', (select v from ids where k = 'ana'), 'cuenta', '24', 'caja', 'ING',
    'importe', 1000, 'descripcion', 'Préstamo ficticio recibido'))
  || pg_temp.entregar('pre', '1210101') || pg_temp.entregar('pre2', '1210101') || pg_temp.entregar('fon', '1120303') || pg_temp.entregar('fon2', '1120303'),
  'okokokokok', 'dos préstamos y dos fondos entregados de la caja');
select matches(pg_temp.rinde('re0', 'pre'), 'solo se rinde un anticipo o fondo a rendir', 'un préstamo no se rinde');
select is(pg_temp.ficha('pre') || pg_temp.ficha('fon'), 'falsetrue', 'la ficha dice cuál se rinde');
select is(pg_temp.rinde('re1', 'fon'), 'ok', 'un fondo a rendir sí');
select is(pg_temp.reclas('prer', 'pre2', '1120303'), 'ok', 'un préstamo se reclasifica a fondos a rendir');
select matches(pg_temp.rinde('re2', 'prer'), 'no se rinde', 'y sigue sin rendirse: manda la primera deuda');
select is(pg_temp.reclas('fonr', 'fon2', '1210101'), 'ok', 'un fondo se reclasifica a préstamos');
select matches(pg_temp.ficha('fonr') || ' ' || pg_temp.rinde('re3', 'fonr'), '^false .*no se rinde', 'y deja de rendirse: la ficha no lo ofrece y la base lo rechaza');
select is(pg_temp.entregar('fon3', '1120303') || pg_temp.reclas('fonf', 'fon3', '1120304') || pg_temp.rinde('re4', 'fonf'), 'okokok', 'entre cuentas de fondos a rendir se sigue rindiendo');

-- ============================================================ cuentas apagadas
create temp table antes (k text primary key, j text);
create function pg_temp.foto() returns table (k text, j text) language sql as $$
  select 'sumas', public.sumas_y_saldos('2027-01-01', '2027-05-31')::text
  union all select 'totales con todas', (public.sumas_y_saldos('2027-01-01', '2027-05-31', null, 5, true) -> 'totales')::text
  union all select 'estados', public.estados_financieros('2027-05-31')::text
  union all select 'flujo', public.flujo_efectivo('2027-05-31')::text
  union all select 'libros', (select jsonb_build_array(count(*), sum(debe), sum(haber))::text from app.asiento_linea)
  union all select 'deudas', (select jsonb_agg(to_jsonb(d) order by d.id)::text from app.obligacion d) $$;
insert into antes select * from pg_temp.foto();
create temp table avisos as select clave from public.estado_configuracion() where aviso or not ok;
select app.cuentas_encender();
select is((select string_agg(codigo, ',' order by codigo) from app.cuenta where not activa), '7', 'quedan encendidas las de movimiento y sus madres; el grupo vacío no');
select results_eq('select k, j from pg_temp.foto() order by k', 'select k, j from antes order by k', 'saldos, estados, sumas y saldos y deudas no cambian');
select is_empty($$select clave from public.estado_configuracion() where aviso or not ok except select clave from avisos$$, 'sin avisos nuevos en la configuración');
select is((select count(*)::int from app.audit_log where tabla = 'cuenta' and accion = 'UPDATE' and motivo like 'Todas las cuentas%'), 5, 'cada una con su motivo en la bitácora');
select ok((select (public.asiento_manual_opciones() -> 'cuentas')::text like '%61101%'), 'el asiento manual las ofrece');
select lives_ok('select app.cuentas_encender(), app.rinde_inicial()', 'se puede repetir');
select is((select count(*)::int from app.cuenta where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 0, 'una organización sin plan no estorba');


-- ============================================================ las cuentas de deudas que estaban apagadas
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.codigo, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('11206', 'deudora', 'activo', false), ('1120601', 'deudora', 'activo', true), ('1120603', 'deudora', 'activo', true),
  ('21', 'acreedora', 'pasivo', false), ('211', 'acreedora', 'pasivo', false), ('21101', 'acreedora', 'pasivo', false), ('2110104', 'acreedora', 'pasivo', true))
  v (codigo, nat, clase, imp) order by length(v.codigo);
-- La 1120603 ya tiene líneas en el libro: no se marca.
create temp table linea as select app.crear_asiento('2027-05-31', 'ajuste', 'Línea ficticia', '[{"cuenta":"1120603","debe":10},{"cuenta":"31","haber":10}]'::jsonb);
select app.deudas_apagadas_marcar();
select is((select string_agg(concat_ws(' ', cuenta_codigo, tipo, rinde), ', ' order by cuenta_codigo) from app.cuenta_deuda where cuenta_codigo in ('1120601', '1120603', '2110104')),
  '1120601 cobrar f, 2110104 pagar f', 'se marcan las que estaban apagadas, sin rendirse; la que ya tiene líneas, no');

select * from finish();
rollback;
