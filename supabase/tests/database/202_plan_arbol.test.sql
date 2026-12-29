begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(31);

-- Módulo «Plan de cuentas», parte 1: árbol con saldos, personas por cuenta y códigos de un socio (docs/plan-modulo-plan-cuentas.md).
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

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
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
create temp table modelo (codigo text, nombre text, nat text, clase text, aux boolean, imp boolean);
insert into modelo values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Activo corriente', 'deudora', 'activo', false, false),
  ('111', 'Disponible', 'deudora', 'activo', false, false), ('11101', 'Caja', 'deudora', 'activo', false, false),
  ('1110101', 'Caja ingresos', 'deudora', 'activo', false, true), ('1110102', 'Caja ahorro', 'deudora', 'activo', false, true),
  ('112', 'Derechos de cobro', 'deudora', 'activo', false, false), ('11201', 'Por cobrar a socios', 'deudora', 'activo', false, false),
  ('1120101', 'Cuentas por cobrar socios', 'deudora', 'activo', true, true), ('1120103', 'Nivelaciones por cobrar', 'deudora', 'activo', true, true),
  ('1120109', 'Previsión', 'acreedora', 'activo', false, true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Pasivo corriente', 'acreedora', 'pasivo', false, false),
  ('214', 'Fondos de terceros', 'acreedora', 'pasivo', false, false), ('21401', 'Ahorros', 'acreedora', 'pasivo', false, false),
  ('2140101', 'Ahorro de socios', 'acreedora', 'pasivo', true, true),
  ('2140102', 'Ahorro, regla futura', 'acreedora', 'pasivo', true, true), ('2140103', 'Ahorro, regla superada', 'acreedora', 'pasivo', true, true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false), ('31', 'Capital', 'acreedora', 'patrimonio', false, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', false, true);
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, m.imp, m.aux, 'BOB'
from app.plan_cuentas p cross join modelo m order by length(m.codigo), m.codigo;

select public.configurar_serie(s, s, 0) from unnest(array['AH', 'MV']) s;
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '1110101');
select public.guardar_caja('AHO', 'Caja ahorro', 'ahorro', 'BOB', '1110102');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.fijar_uso_concepto('ahorro', 'AHORRO');
-- Tres versiones de la regla: la superada y la futura no hacen salir a todos los socios en su cuenta.
select public.guardar_regla('AHORRO', 'entrada', null, v.desde, format(
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total","persona":true}]', v.cuenta)::jsonb)
from (values (date '2027-01-01', '2140103'), (date '2027-02-01', '2140101'), (date '2027-07-01', '2140102')) v (desde, cuenta);
select public.marcar_cuenta_deuda('1120101', 'cobrar');
select public.marcar_cuenta_deuda('1120103', 'cobrar');

insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ána Fictícia', '7654321', 'natural');
insert into ids select 'ex', public.guardar_persona(null, 'P-001', 'Exsocio con saldo', null, 'natural');
insert into ids select 'ajeno', public.guardar_persona(null, 'P-002', 'Proveedor sin nada', null, 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(pg_temp.id(p), pg_temp.id('lin'), date '2027-01-01') from unnest(array['juan', 'ana']) p;
insert into ids select 'af', public.afiliar(pg_temp.id('ex'), pg_temp.id('lin'), date '2027-01-01');

select pg_temp.como('CON');
select public.registrar_ahorro('a1', jsonb_build_object('persona_id', pg_temp.id('juan'), 'importe', 30, 'moneda', 'BOB'));
select public.registrar_ahorro('a2', jsonb_build_object('persona_id', pg_temp.id('ex'), 'importe', 12, 'moneda', 'BOB'));
select public.crear_obligacion_sin_efectivo('ob-1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '1120103', 'moneda', 'BOB', 'importe', 100,
  'persona_id', pg_temp.id('juan'), 'descripcion', 'Deuda ficticia', 'contrapartida', jsonb_build_object('cuenta', '31')));
select public.registrar_asiento_manual('m1', '{"fecha":"2027-06-15","glosa":"Previsión ficticia","respaldo":"Acta ficticia",
  "lineas":[{"cuenta":"31","debe":5},{"cuenta":"1120109","haber":5}]}');
select public.dar_baja_afiliacion(pg_temp.id('af'), '2027-06-15', 'Se retiró (ficticio)');
select pg_temp.flush();

-- ============================================================ los usos del árbol son los mismos que los de apagar una cuenta
-- Más usos para comparar: cuentas elegidas en la organización y una operación que espera asiento, con retención.
update app.org set cierre_resultado = '31', cierre_excedente = '31', cierre_deficit = '31'
where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.como('ADM');
select public.configurar_serie('EG', 'EG', 0);
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select app.registrar_operacion('{"idempotency_key":"p1","sentido":"salida","caja":"AHO","fecha":"2027-06-16","lineas":[{"concepto":"EGR","importe":20}],"retenciones":[{"cuenta":"2140103","importe":2,"respaldo":"r"}]}', false);
select app.registrar_operacion(format('{"idempotency_key":"p2","sentido":"entrada","caja":"AHO","fecha":"2027-06-16","persona_id":"%s","lineas":[{"concepto":"AHORRO","importe":7}]}', pg_temp.id('juan'))::jsonb, false);

create temp table usos as
select x.codigo, x.usos, app.cuenta_usos('aaaaaaaa-0000-0000-0000-000000000001', x.codigo) as una
from jsonb_to_recordset(public.plan_arbol() -> 'cuentas') as x (codigo text, usos text, imputable boolean) where x.imputable;
select is_empty('select codigo, usos, una from usos where usos is distinct from una', 'el árbol y cuenta_usos dicen lo mismo en todas las cuentas');
select results_eq('select codigo from usos where usos is not null order by codigo collate "C"',
  $$values ('1110101'), ('1110102'), ('1120101'), ('1120103'), ('2140101'), ('2140102'), ('2140103'), ('31')$$, 'y la comparación no está vacía');
select matches((select una from usos where codigo = '2140101'), 'una operación que espera asiento \(concepto', 'la operación pendiente cuenta');
select matches((select una from usos where codigo = '2140103'), 'una operación que espera asiento \(retención\)', 'y su retención');

grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

-- ============================================================ roles
select pg_temp.como('AUX');
select throws_ok('select public.plan_arbol()', '42501', null, 'AUX no ve el árbol');
select throws_ok('select public.plan_personas(null)', '42501', null, 'ni las personas de una cuenta');
select pg_temp.como('SEC');
select throws_ok('select public.codigos_persona(null)', '42501', null, 'SEC no ve los códigos');

-- ============================================================ árbol
select pg_temp.como('FIS');
create temp table arbol as select x.* from jsonb_to_recordset(public.plan_arbol() -> 'cuentas') as x (id uuid, codigo text, saldo numeric, usos text, personas text);
insert into ids select 'c' || codigo, id from arbol;
select is((select count(*)::int from arbol), 22, 'salen todas las cuentas del plan vigente');
select results_eq($$select codigo, saldo from arbol where codigo in ('1110101', '1110102', '11101', '1120101', '1120103', '1120109') order by codigo collate "C"$$,
  $$values ('11101', 42.00), ('1110101', 0.00), ('1110102', 42.00), ('1120101', 0.00), ('1120103', 100.00), ('1120109', 5.00)$$,
  'cada cuenta con su saldo en el sentido de su naturaleza');
select results_eq($$select codigo, saldo from arbol where codigo in ('1', '112', '2', '2140101', '3') order by codigo collate "C"$$,
  $$values ('1', 137.00), ('112', 95.00), ('2', 42.00), ('2140101', 42.00), ('3', 95.00)$$,
  'cada rama suma lo de dentro, y la cuenta que resta, resta');
select matches((select usos from arbol where codigo = '1110101'), 'Caja ingresos', 'dice en qué caja se usa');
select matches((select usos from arbol where codigo = '2140101'), 'ahorro', 'y cuál es la del ahorro');
select results_eq($$select codigo, personas from arbol where personas is not null order by codigo collate "C"$$,
  $$values ('1120101', 'todos'), ('1120103', 'movimiento'), ('2140101', 'todos'), ('2140102', 'movimiento'), ('2140103', 'movimiento')$$, 'qué cuentas llevan personas y en cuáles salen todos los socios');

-- ============================================================ personas
create function pg_temp.p(p_cuenta text, p_buscar text default null, p_pagina int default 1) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', x ->> 'subcuenta', x ->> 'saldo'), ', ' order by n), '')
  from jsonb_array_elements(public.plan_personas(pg_temp.id('c' || p_cuenta), p_buscar, p_pagina) -> 'filas') with ordinality t (x, n) $$;
select is(pg_temp.p('2140101'), '2140101-0001 30.00, 2140101-0002 0, 2140101-0003 12.00', 'en ahorro: los socios, aunque estén en cero, y quien tenga movimiento');
select is(pg_temp.p('1120101'), '1120101-0001 0, 1120101-0002 0', 'en cuentas por cobrar a socios: todos los socios');
select is(pg_temp.p('1120103'), '1120103-0001 100.00', 'en las demás: solo quien tiene movimiento');
select is(pg_temp.p('2140101', '2.1.4.01.01-0003'), '2140101-0003 12.00', 'se busca por código con puntos');
select is(pg_temp.p('2140101', '2140101-0001-0002'), '2140101-0001 30.00', 'por código con vehículo: la persona');
select is(pg_temp.p('2140101', '2'), '2140101-0002 0', 'por número');
select is(pg_temp.p('2140101', 'ana fict'), '2140101-0002 0', 'por nombre, sin tildes');
select is(pg_temp.p('2140101', '1120101-0001'), '', 'el código de otra cuenta no encuentra a nadie');
select throws_ok($$select public.plan_personas(pg_temp.id('c41'))$$, 'P0001', 'la cuenta 41 no lleva personas', 'una cuenta sin personas');

-- ============================================================ códigos de la ficha
select is((select string_agg(x ->> 'subcuenta', ', ') from jsonb_array_elements(public.codigos_persona(pg_temp.id('ana'))) x), '1120101-0002, 2140101-0002',
  'la ficha muestra los códigos de ahorro y de cuentas por cobrar, aunque no tenga movimiento');

-- ============================================================ otra organización
select pg_temp.como('ADM-B');
select is(public.plan_arbol() -> 'cuentas', '[]'::jsonb, 'otra organización no ve nada');
select throws_ok($$select public.plan_personas(pg_temp.id('c2140101'))$$, 'P0002', null, 'ni las personas de una cuenta ajena');
select is(public.codigos_persona(pg_temp.id('ana')), '[]'::jsonb, 'ni los códigos de una persona ajena');

-- ============================================================ paginado y plan nuevo
reset role;
select pg_temp.como('ADM');
with n as (select public.guardar_persona(null, 'N-' || i, 'Socio de relleno ' || i, null, 'natural') as id from generate_series(1, 60) i)
select public.afiliar(n.id, pg_temp.id('lin'), date '2027-01-01') from n;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2027-07-01', 'a0000000-0000-0000-0000-00000000000a');
select pg_temp.flush();
set local role authenticated;
select pg_temp.como('VEN');
select is((select concat_ws(' ', j ->> 'total', jsonb_array_length(j -> 'filas'), j -> 'filas' -> 0 ->> 'subcuenta') from public.plan_personas(pg_temp.id('c1120101'), null, 2) j),
  '62 12 1120101-0053', 'de a 50 por página');
select is((select concat_ws(' ', j -> 'plan' ->> 'codigo', j ->> 'proximo') from public.plan_arbol() j), 'v0 2027-07-01', 'muestra el plan vigente y avisa cuándo rige el siguiente');
select is((select concat_ws(' ', coalesce(j ->> 'fuera', '-'), j ->> 'dos_gestiones') from public.plan_arbol() j), '- false', 'sin saldos fuera del plan ni gestiones mezcladas, no avisa');

-- ============================================================ avisos: plan que deja saldos fuera y gestión anterior sin cerrar
reset role;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2028-01-02'::date $$;
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select c.org_id, p.id, c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar, c.moneda
from app.cuenta c join app.plan_cuentas p on p.org_id = c.org_id and p.codigo = 'v1'
where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo <> '1110102' order by length(c.codigo), c.codigo;
set local role authenticated;
select is((select concat_ws(' ', j -> 'fuera' ->> 'codigos', j -> 'fuera' ->> 'total', j ->> 'dos_gestiones') from public.plan_arbol() j),
  '1110102 42.00 false', 'dice qué saldo no tiene cuenta en el plan vigente');
reset role;
select pg_temp.como('ADM');
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-12-31'::date $$;
select public.guardar_centro_costo('ADM', 'Administración', '2027-01-01');
select public.registrar_asiento_manual('m2', '{"fecha":"2027-12-30","glosa":"Ingreso ficticio","respaldo":"Acta ficticia",
  "lineas":[{"cuenta":"31","debe":9},{"cuenta":"41","haber":9,"fondo":"ADM"}]}');
select pg_temp.flush();
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2028-01-02'::date $$;
set local role authenticated;
select is(public.plan_arbol() ->> 'dos_gestiones', 'true', 'avisa que los ingresos suman la gestión anterior sin cerrar');

select * from finish();
rollback;
