begin;
select plan(244);

-- ============================================================ fixture
insert into auth.users (id, email, raw_user_meta_data) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local', '{}'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local', '{}'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local', '{}'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local', '{}');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

-- Fecha fija: las operaciones se insertan por SQL directo y se anulan en su mes (operacion_validar).
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2026, 2027) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2020-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Activo corriente', 'deudora', 'activo', false, false, 'BOB'),
  ('111', 'Disponibilidades', 'deudora', 'activo', false, false, 'BOB'),
  ('11101', 'Caja ingresos Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('11102', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('11103', 'Bancos', 'deudora', 'activo', true, false, 'BOB'),
  ('11104', 'Caja en dólares', 'deudora', 'activo', true, false, 'USD'),
  ('11190', 'Previsión acumulada', 'acreedora', 'activo', true, false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Pasivo corriente', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('211', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false, 'BOB'),
  ('31', 'Capital', 'acreedora', 'patrimonio', false, false, 'BOB'),
  ('311', 'Capital social', 'acreedora', 'patrimonio', true, false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('411', 'Servicios', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41101', 'Hojas de ruta', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('41102', 'Otros ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('4110201', 'Alquileres', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('51', 'Gastos de administración', 'deudora', 'gasto', false, false, 'BOB'),
  ('511', 'Gastos de oficina', 'deudora', 'gasto', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie('HR', 'HR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11101');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '11102');
select public.guardar_centro_costo('F1', 'Fondo uno', '2020-01-01');
select public.guardar_centro_costo('F2', 'Fondo dos', '2020-01-01');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON}');
select public.guardar_concepto('SINREGLA', 'Concepto sin regla', 'ingreso_libre', 'HR', null, false, true);
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2020-01-01', 90);
select pg_temp.adm();
select public.guardar_regla('HOJA', 'entrada', null, '2020-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41101","importe":"total","fondos":[{"fondo":"F1","importe":60},{"fondo":"F2","importe":30}]}]');
insert into app.persona (org_id, codigo, nombre, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'P1', 'Persona 1', 'natural');
insert into app.persona (org_id, codigo, nombre, tipo) values ('bbbbbbbb-0000-0000-0000-000000000001', 'PB', 'Persona B', 'natural');

create temp sequence sq start 90000;
create temp table ase (k text primary key, id uuid);
create temp table op (k text primary key, id uuid);

-- Línea de asiento por códigos; null se omite.
create function pg_temp.l(p_cuenta text, p_debe numeric, p_haber numeric, p_fondo text default null, p_persona text default null,
  p_me numeric default null, p_tc numeric default null) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('cuenta', p_cuenta, 'debe', p_debe, 'haber', p_haber, 'centro_costo', p_fondo,
    'persona_id', (select id from app.persona where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p_persona),
    'importe_me', p_me, 'tc', p_tc)) $$;
create function pg_temp.asi(p_k text, p_fecha date, p_tipo app.tipo_asiento, p_glosa text, p_lineas jsonb[]) returns uuid language plpgsql as $$
declare v uuid;
begin v := app.crear_asiento(p_fecha, p_tipo, p_glosa, to_jsonb(p_lineas)); perform pg_temp.flush(); insert into ase values (p_k, v); return v; end $$;
create function pg_temp.rev(p_k text, p_orig text, p_fecha date) returns uuid language plpgsql as $$
declare v uuid;
begin v := app.revertir_asiento((select id from ase where k = p_orig), p_fecha, 'Reversión de ' || p_orig); perform pg_temp.flush(); insert into ase values (p_k, v); return v; end $$;
create function pg_temp.num(p_k text) returns bigint language sql as $$ select numero from app.asiento where id = (select id from ase where k = p_k) $$;
-- Operación de una línea por SQL directo (sin asiento todavía).
create function pg_temp.ins(p_k text, p_fecha date, p_caja text, p_total numeric, p_concepto text) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select k.org_id, p_fecha, 'entrada', k.id, k.moneda, p_total, 'HR', nextval('sq')
  from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = p_caja returning id into v;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, precio, importe)
  select c.org_id, v, 1, c.id, case when c.codigo = 'HOJA' then p_total end, p_total from app.concepto c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_concepto;
  perform pg_temp.flush();
  insert into op values (p_k, v);
  return v;
end $$;
create function pg_temp.cta(p text) returns uuid language sql as $$
  select c.id from app.cuenta c join app.plan_cuentas pl on pl.id = c.plan_id where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pl.codigo = 'v0' and c.codigo = p $$;
create function pg_temp.fon(p text) returns uuid language sql as $$ select id from app.centro_costo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
create function pg_temp.rec(p_k text) returns text language sql as $$
  select app.comprobante(serie, numero, fecha) from app.operacion where id = (select id from op where k = p_k) $$;
create function pg_temp.f(p text) returns date language sql as $$ select p::date $$;
-- Cuerpo de un asiento en el Diario, por la clave del asiento.
create function pg_temp.dia(r jsonb, p_k text) returns jsonb language sql as $$
  select a from jsonb_array_elements(r -> 'asientos') a where (a ->> 'numero')::bigint = pg_temp.num(p_k) $$;
create function pg_temp.fila(r jsonb, p_codigo text) returns jsonb language sql as $$
  select c from jsonb_array_elements(r -> 'cuentas') c where c ->> 'codigo' = p_codigo and c ->> 'plan' = 'v0' $$;
create function pg_temp.numero(p jsonb, p_campo text) returns numeric language sql as $$ select (p ->> p_campo)::numeric $$;

-- Asientos manuales
select pg_temp.con();
select pg_temp.asi('a1', pg_temp.f('2027-04-10'), 'apertura', 'Apertura de bancos', array[pg_temp.l('11103', 5000, 0), pg_temp.l('311', 0, 5000)]);
select pg_temp.asi('a2', pg_temp.f('2027-05-20'), 'ajuste', 'Gasto de mayo', array[pg_temp.l('511', 300, 0, 'F1'), pg_temp.l('11103', 0, 300)]);
select pg_temp.asi('a3', pg_temp.f('2027-06-10'), 'ajuste', 'Aporte', array[pg_temp.l('11103', 1000, 0, 'F1'), pg_temp.l('311', 0, 1000, 'F1')]);
select pg_temp.asi('a4', pg_temp.f('2027-06-11'), 'ajuste', 'Compra de papel', array[pg_temp.l('511', 200, 0, 'F1'), pg_temp.l('11103', 0, 200)]);
select pg_temp.asi('a5', pg_temp.f('2027-06-12'), 'ajuste', 'Dólares', array[pg_temp.l('11104', 696, 0, null, null, 100, 6.96), pg_temp.l('311', 0, 696)]);
select pg_temp.asi('a6', pg_temp.f('2027-06-12'), 'ajuste', 'Ahorro de afiliado', array[pg_temp.l('11103', 80, 0), pg_temp.l('211', 0, 80, null, 'P1')]);
select pg_temp.rev('a7', 'a3', pg_temp.f('2027-06-13')); -- otro día del periodo
select pg_temp.asi('a8', pg_temp.f('2027-06-14'), 'ajuste', 'Gasto mayor al registrado', array[pg_temp.l('11103', 600, 0), pg_temp.l('511', 0, 600)]);
select pg_temp.asi('a9', pg_temp.f('2027-06-15'), 'ajuste', 'Cargo errado', array[pg_temp.l('511', 40, 0), pg_temp.l('11103', 0, 40)]);
select pg_temp.rev('a10', 'a9', pg_temp.f('2027-06-15')); -- el mismo día
select pg_temp.rev('a11', 'a4', pg_temp.f('2027-06-16')); -- fuera de los periodos que terminan el 15

-- Operaciones: tres cobros en la caja de ingresos (uno se anula) y dos sin asiento en la de ahorro
select pg_temp.ins('o1', pg_temp.f('2027-06-12'), 'ING', 90, 'HOJA');
select pg_temp.ins('o2', pg_temp.f('2027-06-12'), 'ING', 90, 'HOJA');
select pg_temp.ins('o3', pg_temp.f('2027-06-14'), 'ING', 90, 'HOJA');
select pg_temp.ins('p1', pg_temp.f('2027-06-13'), 'AHO', 10, 'SINREGLA');
create temp table c1 as select public.contabilizar_pendientes(200) r;
select pg_temp.ins('p2', pg_temp.f('2027-06-15'), 'AHO', 20, 'SINREGLA'); -- nunca se intentó
select pg_temp.ins('p3', pg_temp.f('2027-06-16'), 'AHO', 30, 'SINREGLA'); -- después del periodo
select app.anular_operacion((select id from op where k = 'o2'), pg_temp.f('2027-06-14'), 'error de cobro');
select pg_temp.flush();

-- Recibos anulados antes de contabilizarse: ni el original ni su anulación tienen asiento y ninguno queda pendiente (misma caja, mismo mes).
select pg_temp.ins('q_viejo', pg_temp.f('2027-05-10'), 'AHO', 15, 'SINREGLA');
select app.anular_operacion((select id from op where k = 'q_viejo'), pg_temp.f('2027-05-12'), 'cobro duplicado');
select pg_temp.ins('q_dentro', pg_temp.f('2027-06-11'), 'AHO', 25, 'SINREGLA');
select app.anular_operacion((select id from op where k = 'q_dentro'), pg_temp.f('2027-06-12'), 'cobro duplicado');
select pg_temp.ins('q_borde', pg_temp.f('2027-06-15'), 'AHO', 35, 'SINREGLA'); -- la anulación cae fuera de los periodos que terminan el 15
select app.anular_operacion((select id from op where k = 'q_borde'), pg_temp.f('2027-06-16'), 'cobro duplicado');
-- Un par que rodea el periodo que se mira: cobrado el 3 de mayo y anulado el 28, sin asiento ninguno.
select pg_temp.ins('q_rodea', pg_temp.f('2027-05-03'), 'AHO', 45, 'SINREGLA');
select app.anular_operacion((select id from op where k = 'q_rodea'), pg_temp.f('2027-05-28'), 'cobro duplicado');
select pg_temp.flush();

-- Otra organización con plan, cuentas y asientos propios (mismos códigos y mismas fechas que A): si algo se filtra, los totales de A cambian.
select pg_temp.admb();
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('bbbbbbbb-0000-0000-0000-000000000001', 'vb', 'Plan B', '2020-01-01', 'b0000000-0000-0000-0000-00000000000b');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo B', 'deudora', 'activo', false), ('11', 'Corriente B', 'deudora', 'activo', false), ('111', 'Disponible B', 'deudora', 'activo', false),
  ('11103', 'Bancos B', 'deudora', 'activo', true), ('3', 'Patrimonio B', 'acreedora', 'patrimonio', false), ('31', 'Capital B', 'acreedora', 'patrimonio', false),
  ('311', 'Capital social B', 'acreedora', 'patrimonio', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
select app.crear_asiento(pg_temp.f('2027-06-12'), 'ajuste', 'Asiento de la otra organización', '[{"cuenta":"11103","debe":777},{"cuenta":"311","haber":777}]');
select pg_temp.flush();
select pg_temp.con();

-- ============================================================ las funciones existen y solo las ve quien debe
select ok(has_function_privilege('authenticated', 'public.libro_diario(date, date, uuid, uuid, boolean, text, text, text, boolean, int, int)', 'execute') and not has_function_privilege('anon', 'public.libro_diario(date, date, uuid, uuid, boolean, text, text, text, boolean, int, int)', 'execute')
  and has_function_privilege('authenticated', 'public.libro_mayor(uuid, date, date, uuid, int, uuid, uuid)', 'execute') and not has_function_privilege('anon', 'public.libro_mayor(uuid, date, date, uuid, int, uuid, uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.sumas_y_saldos(date, date, uuid, int, boolean)', 'execute') and not has_function_privilege('anon', 'public.sumas_y_saldos(date, date, uuid, int, boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.libro_opciones()', 'execute') and not has_function_privilege('anon', 'public.libro_opciones()', 'execute'),
  'permisos: solo authenticated');
select ok(not has_function_privilege('authenticated', 'app.libro_pendientes(uuid, date, date)', 'execute') and not has_function_privilege('authenticated', 'app.libro_cuenta(uuid, uuid)', 'execute')
  and not has_function_privilege('authenticated', 'app.libro_fondo(uuid, uuid)', 'execute'), 'los ayudantes de app no se pueden llamar desde fuera');
select is((select proconfig::text from pg_proc where oid = 'public.libro_diario(date, date, uuid, uuid, boolean, text, text, text, boolean, int, int)'::regprocedure), '{"search_path=\"\""}', 'search_path vacío');

-- ============================================================ Diario (06-10 a 06-15)
select pg_temp.con();
create temp table d1 as select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) r;
select is((select r -> 'total' ->> 'asientos' from d1), '12', 'Diario: 8 asientos manuales y 4 de operaciones (3 cobros y una anulación)');
select is((select r -> 'total' ->> 'lineas' from d1), '28', 'el total cuenta las 28 líneas contabilizadas aunque salgan agrupadas');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l), 24, 'Diario: 24 renglones (16 de los manuales y 8 de las operaciones: la caja y los dos fondos de la misma cuenta, juntos)');
select is((select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, null, true) -> 'total' ->> 'lineas'), '28', 'Diario detallado: 28 líneas, cada fondo en la suya');
select is((select (r -> 'total' ->> 'debe')::numeric from d1), 4016.00, 'Diario: total del Debe, sumado por la base');
select is((select (r -> 'total' ->> 'haber')::numeric from d1), 4016.00, 'Diario: Debe = Haber');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a where (a ->> 'debe')::numeric <> (a ->> 'haber')::numeric), 0, 'cada asiento del Diario cuadra');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where (a ->> 'fecha')::date < '2027-06-10' or (a ->> 'fecha')::date > '2027-06-15'), 0, 'solo fechas del periodo');
-- Orden: por fecha y después por número, no por el orden en que se contabilizaron
select is((select string_agg(a ->> 'numero', ',' order by o) from d1, jsonb_array_elements(r -> 'asientos') with ordinality t (a, o)),
          (select string_agg(numero::text, ',' order by fecha, numero) from app.asiento where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha between '2027-06-10' and '2027-06-15'), 'orden: fecha y número');
select ok((select (a ->> 'fecha')::date from d1, jsonb_array_elements(r -> 'asientos') with ordinality t (a, o) where o = 5)
        < (select (a ->> 'fecha')::date from d1, jsonb_array_elements(r -> 'asientos') with ordinality t (a, o) where o = 9)
  and (select (a ->> 'numero')::bigint from d1, jsonb_array_elements(r -> 'asientos') with ordinality t (a, o) where o = 5)
    > (select (a ->> 'numero')::bigint from d1, jsonb_array_elements(r -> 'asientos') with ordinality t (a, o) where o = 4), 'el asiento de una operación contabilizada después sale en su fecha, no al final');
select is(pg_temp.dia((select r from d1), 'a6') ->> 'glosa', 'Ahorro de afiliado', 'glosa del asiento');
select is(pg_temp.dia((select r from d1), 'a6') ->> 'tipo', 'ajuste', 'tipo del asiento');
select is((select l ->> 'persona' from d1, jsonb_array_elements(pg_temp.dia(r, 'a6') -> 'lineas') l where l ->> 'codigo' = '211'), 'Persona 1', 'persona de la línea');
select is((select l ->> 'cuenta' from d1, jsonb_array_elements(pg_temp.dia(r, 'a6') -> 'lineas') l where l ->> 'codigo' = '211'), 'Ahorro de afiliados', 'nombre de la cuenta');
select is((select l ->> 'fondo' from d1, jsonb_array_elements(pg_temp.dia(r, 'a3') -> 'lineas') l where l ->> 'codigo' = '311'), 'F1', 'fondo de la línea');
select is((select l ->> 'importe_me' || '|' || (l ->> 'tc') from d1, jsonb_array_elements(pg_temp.dia(r, 'a5') -> 'lineas') l where l ->> 'codigo' = '11104'), '100.00|6.960000', 'dólares y tasa son datos de la línea');
select is((select (a ->> 'debe')::numeric from d1, jsonb_array_elements(r -> 'asientos') a where a -> 'lineas' @> '[{"codigo":"11104"}]'), 696.00, 'el asiento en dólares suma sus bolivianos, no los dólares');
select is(pg_temp.dia((select r from d1), 'a3') ->> 'revertido_por', pg_temp.num('a7')::text, 'el original dice por cuál asiento fue revertido (otro día del periodo)');
select is(pg_temp.dia((select r from d1), 'a7') ->> 'revierte', pg_temp.num('a3')::text, 'la reversión dice a cuál anula');
select is(pg_temp.dia((select r from d1), 'a9') ->> 'revertido_por', pg_temp.num('a10')::text, 'reversión el mismo día: el original');
select is(pg_temp.dia((select r from d1), 'a10') ->> 'revierte', pg_temp.num('a9')::text, 'reversión el mismo día: la reversión');
select is(pg_temp.dia((select r from d1), 'a4') ->> 'revertido_por', pg_temp.num('a11')::text, 'reversión fuera del periodo: el original igual dice por cuál fue revertido');
select is(pg_temp.dia((select r from d1), 'a11'), null, 'y la reversión de fuera no sale');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a where a ? 'revierte'), 3, 'tres reversiones visibles: a7, a10 y la anulación de la operación; ninguna se oculta ni compensa');
select is((select a ->> 'comprobante' from d1, jsonb_array_elements(r -> 'asientos') a where a ->> 'comprobante' = pg_temp.rec('o1')), pg_temp.rec('o1'), 'el asiento de una operación dice su recibo');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a where a ? 'comprobante'), 4, 'solo los asientos de operaciones llevan recibo');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a where a ->> 'comprobante' = (select app.comprobante(serie, numero, fecha) from app.operacion where revierte_a = (select id from op where k = 'o2'))), 1, 'la anulación lleva el recibo de la anulación');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where l ? 'coincide'), 0, 'sin filtro las líneas no llevan marca');
select is((select r ? 'coincidentes' from d1), false, 'sin filtro no hay totales de coincidentes');
-- Filtros
create temp table d2 as select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), pg_temp.cta('211')) r;
select is((select r -> 'total' ->> 'asientos' from d2), '1', 'filtro de cuenta: solo el asiento que la usa');
select is((select jsonb_array_length(pg_temp.dia(r, 'a6') -> 'lineas') from d2), 2, 'filtro de cuenta: el asiento sale entero');
select is((select string_agg(l ->> 'codigo', ',' order by l ->> 'codigo') from d2, jsonb_array_elements(pg_temp.dia(r, 'a6') -> 'lineas') l where (l ->> 'coincide')::boolean), '211', 'filtro de cuenta: solo su línea va marcada');
select is((select (r -> 'coincidentes' ->> 'haber')::numeric || '|' || (r -> 'coincidentes' ->> 'debe')::numeric from d2), '80.00|0.00', 'coincidentes suma solo las líneas marcadas');
select is((select (r -> 'total' ->> 'debe')::numeric from d2), 80.00, 'y el total del asiento entero cuadra');
select is((select r -> 'cuenta' ->> 'codigo' from d2), '211', 'la respuesta dice qué cuenta se filtró');
create temp table d3 as select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, pg_temp.fon('F2')) r;
select is((select r -> 'total' ->> 'asientos' from d3), '4', 'filtro de fondo F2: los cuatro asientos de las operaciones');
select is((select (r -> 'coincidentes' ->> 'haber')::numeric || '|' || (r -> 'coincidentes' ->> 'debe')::numeric from d3), '90.00|30.00', 'F2 pone 30 en cada cobro y se devuelven 30 en la anulación');
select is((select count(*)::int from d3, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where (l ->> 'coincide')::boolean is not true), 8, 'las líneas que no son del fondo (la caja y F1) salen sin marca');
create temp table d4 as select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), pg_temp.cta('41101'), pg_temp.fon('F1')) r;
select is((select (r -> 'coincidentes' ->> 'haber')::numeric - (r -> 'coincidentes' ->> 'debe')::numeric from d4), 120.00, 'cuenta y fondo se piden sobre la misma línea: 41101 con F1, 60 por cobro y -60 en la anulación');
select is((select r -> 'total' ->> 'asientos' from public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), pg_temp.cta('211'), pg_temp.fon('F1')) r), '0', 'cuenta y fondo que no coinciden en una línea: sin asientos');
select is(public.libro_diario(pg_temp.f('2027-01-04'), pg_temp.f('2027-01-04')) -> 'asientos', '[]'::jsonb, 'un periodo sin movimientos: lista vacía');
select is((public.libro_diario(pg_temp.f('2027-01-04'), pg_temp.f('2027-01-04')) -> 'total' ->> 'debe')::numeric, 0.00 + 0, 'y total cero');

-- ============================================================ Mayor
create function pg_temp.mayor(p_codigo text, p_desde text, p_hasta text, p_fondo text default null) returns jsonb language sql as $$
  select public.libro_mayor(pg_temp.cta(p_codigo), p_desde::date, p_hasta::date, case when p_fondo is null then null else pg_temp.fon(p_fondo) end) $$;
create temp table m1 as select pg_temp.mayor('11103', '2027-06-10', '2027-06-15') r;
select is((select (r ->> 'saldo_anterior')::numeric from m1), 4700.00, 'Mayor Bancos: saldo anterior = apertura 5000 - gasto 300');
select is((select r -> 'total' ->> 'movimientos' from m1), '7', 'Mayor Bancos: 7 movimientos');
select is((select (r -> 'total' ->> 'debe')::numeric || '|' || (r -> 'total' ->> 'haber')::numeric from m1), '1720.00|1240.00', 'Mayor Bancos: sumas del Debe y del Haber');
select is((select (r ->> 'saldo_final')::numeric from m1), 5180.00, 'Mayor Bancos: saldo final = anterior + Debe - Haber');
select is((select string_agg(m ->> 'saldo', ',' order by o) from m1, jsonb_array_elements(r -> 'movimientos') with ordinality t (m, o)),
          '5700.00,5500.00,5580.00,4580.00,5180.00,5140.00,5180.00', 'saldo corrido movimiento a movimiento');
select is((select (r -> 'movimientos' -> 6 ->> 'saldo')::numeric from m1), (select (r ->> 'saldo_final')::numeric from m1), 'el último saldo corrido es el saldo final');
select is((select string_agg(m ->> 'numero', ',' order by o) from m1, jsonb_array_elements(r -> 'movimientos') with ordinality t (m, o)),
          (select string_agg(numero::text, ',' order by fecha, numero) from app.asiento a join app.asiento_linea l on l.asiento_id = a.id
           where l.cuenta_id = pg_temp.cta('11103') and fecha between '2027-06-10' and '2027-06-15'), 'movimientos por fecha y número');
select is((select m ->> 'revierte' from m1, jsonb_array_elements(r -> 'movimientos') m where (m ->> 'numero')::bigint = pg_temp.num('a7')), pg_temp.num('a3')::text, 'el movimiento de una reversión dice a cuál anula');
select is((select m ->> 'revertido_por' from m1, jsonb_array_elements(r -> 'movimientos') m where (m ->> 'numero')::bigint = pg_temp.num('a4')), pg_temp.num('a11')::text, 'el original dice por cuál se revirtió aunque sea de fuera del periodo');
select is((select r -> 'cuenta' ->> 'naturaleza' || '|' || (r -> 'cuenta' ->> 'plan') from m1), 'deudora|v0', 'cuenta, naturaleza y plan');
select is((select (r ->> 'saldo_anterior')::numeric from pg_temp.mayor('311', '2027-06-10', '2027-06-15') r), 5000.00, 'Mayor acreedora: el saldo va según su naturaleza (Haber - Debe)');
select is((select (r ->> 'saldo_final')::numeric from pg_temp.mayor('311', '2027-06-10', '2027-06-15') r), 5696.00, 'Mayor Capital: 5000 + 1000 + 696 - 1000 de la reversión');
select is((select (r ->> 'saldo_final')::numeric from pg_temp.mayor('511', '2027-06-10', '2027-06-15') r), -100.00, 'Mayor Gastos: saldo contrario a su naturaleza, negativo y a la vista');
select is((select (r ->> 'saldo_anterior')::numeric from pg_temp.mayor('511', '2027-06-10', '2027-06-15') r), 300.00, 'Mayor Gastos: saldo anterior');
select is((select r -> 'movimientos' -> 0 ->> 'importe_me' || '|' || (r -> 'movimientos' -> 0 ->> 'tc') from pg_temp.mayor('11104', '2027-06-10', '2027-06-15') r), '100.00|6.960000', 'Mayor en dólares: importe y tasa de la línea');
select is((select (r -> 'movimientos' -> 0 ->> 'saldo')::numeric from pg_temp.mayor('11104', '2027-06-10', '2027-06-15') r), 696.00, 'y el saldo corrido sigue en bolivianos');
select is((select r -> 'movimientos' -> 0 ->> 'persona' from pg_temp.mayor('211', '2027-06-10', '2027-06-15') r), 'Persona 1', 'persona del movimiento');
select is((select r -> 'movimientos' -> 0 ->> 'glosa' from pg_temp.mayor('211', '2027-06-10', '2027-06-15') r), 'Ahorro de afiliado', 'la glosa es la del asiento');
select is((select (r ->> 'saldo_final')::numeric from pg_temp.mayor('511', '2027-06-10', '2027-06-15', 'F1') r), 500.00, 'filtro de fondo: solo las líneas de F1 (300 + 200 + reversión...)');
select is((select r -> 'total' ->> 'movimientos' from pg_temp.mayor('511', '2027-06-10', '2027-06-15', 'F1') r), '1', 'filtro de fondo: un movimiento');
select is((select r -> 'fondo' ->> 'codigo' from pg_temp.mayor('511', '2027-06-10', '2027-06-15', 'F1') r), 'F1', 'la respuesta dice el fondo');
select is((select (r ->> 'saldo_anterior')::numeric || '|' || (r ->> 'saldo_final')::numeric from pg_temp.mayor('11103', '2027-06-16', '2027-06-16') r), '5180.00|5380.00', 'el 16: saldo anterior y final');
select is((select jsonb_array_length(r -> 'movimientos') from pg_temp.mayor('11103', '2027-06-16', '2027-06-16') r), 1, 'la reversión de la compra de papel es su único movimiento del 16');
-- La caja del sistema y el libro dicen lo mismo
select is((select (r ->> 'saldo_final')::numeric from pg_temp.mayor('11101', '2026-06-17', '2027-06-16') r), (select app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', id) from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'el saldo del Mayor de la caja de ingresos = el saldo de la caja');
select is((select (r ->> 'saldo_final')::numeric from pg_temp.mayor('11101', '2027-06-10', '2027-06-16') r), 180.00, 'caja de ingresos: 90 + 90 - 90 + 90');
select is((select (r ->> 'saldo_final')::numeric from pg_temp.mayor('11102', '2026-06-17', '2027-06-16') r) + 60, (select app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', id) from app.caja where codigo = 'AHO' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'caja de ahorro: la diferencia con la caja son sus 60 sin asiento');

-- ============================================================ Sumas y Saldos
create temp table s1 as select public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) r;
select is((select (r -> 'total' ->> 'debe')::numeric from s1), 4016.00, 'Sumas: total del Debe = total del Diario');
select is((select (r -> 'total' ->> 'debe')::numeric - (r -> 'total' ->> 'haber')::numeric from s1), 0.00, 'Sumas: Debe = Haber');
select is((select (r -> 'total' ->> 'ant_deudor')::numeric || '|' || (r -> 'total' ->> 'ant_acreedor')::numeric from s1), '5000.00|5000.00', 'Sumas: saldos anteriores Deudor = Acreedor');
select is((select (r -> 'total' ->> 'fin_deudor')::numeric || '|' || (r -> 'total' ->> 'fin_acreedor')::numeric from s1), '6056.00|6056.00', 'Sumas: saldos finales Deudor = Acreedor');
select is((select (r -> 'total' ->> 'debe')::numeric from s1), (select (r -> 'total' ->> 'debe')::numeric from d1), 'Sumas y Diario suman lo mismo');
select is((select r ->> 'descuadre' from s1), 'false', 'Sumas sin filtro: cuadra');
select is((select (pg_temp.fila(r, '11103') ->> 'ant_deudor')::numeric || '|' || (pg_temp.fila(r, '11103') ->> 'fin_deudor')::numeric from s1), '4700.00|5180.00', 'Sumas Bancos: anterior y final, columna Deudor');
select is((select (pg_temp.fila(r, '311') ->> 'fin_acreedor')::numeric from s1), 5696.00, 'Sumas Capital: columna Acreedor');
select is((select pg_temp.fila(r, '511') ->> 'fin_acreedor' || '|' || (pg_temp.fila(r, '511') ->> 'contrario') from s1), '100.00|true', 'Sumas Gastos: el saldo contrario cae en la otra columna y va marcado');
select is((select pg_temp.fila(r, '511') ->> 'contrario_ant' from s1), 'false', 'Gastos: el saldo anterior no era contrario');
select is((select pg_temp.fila(r, '11103') ->> 'contrario' from s1), 'false', 'Bancos: saldo según su naturaleza, sin marca');
select is((select (pg_temp.fila(r, '11103') ->> 'debe')::numeric || '|' || (pg_temp.fila(r, '11103') ->> 'haber')::numeric from s1), '1720.00|1240.00', 'Sumas Bancos: sumas del periodo');
select is((select (pg_temp.fila(r, '11104') ->> 'debe')::numeric from s1), 696.00, 'Sumas Caja en dólares: en bolivianos');
select is((select pg_temp.fila(r, '4110201') is null from s1), true, 'una cuenta sin saldo anterior ni movimiento no sale');
-- Los mismos números que cada Mayor
select is((select sum((public.libro_mayor(c.id, pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'total' ->> 'debe')::numeric) from app.cuenta c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.imputable), 4016.00,
  'la suma del Debe de todos los Mayores = Sumas = Diario');
select is((select count(*)::int from s1, jsonb_array_elements(r -> 'cuentas') c where (c ->> 'imputable')::boolean and
  (c ->> 'debe')::numeric <> (public.libro_mayor((c ->> 'id')::uuid, pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'total' ->> 'debe')::numeric), 0, 'cada cuenta de Sumas tiene el mismo Debe que su Mayor');
select is((select count(*)::int from s1, jsonb_array_elements(r -> 'cuentas') c where (c ->> 'imputable')::boolean and
  (c ->> 'fin_deudor')::numeric - (c ->> 'fin_acreedor')::numeric <> (case c ->> 'naturaleza' when 'deudora' then 1 else -1 end) * (public.libro_mayor((c ->> 'id')::uuid, pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) ->> 'saldo_final')::numeric), 0,
  'y el mismo saldo final');
-- Subtotales por nivel
select is((select count(*)::int from s1 x, jsonb_array_elements(x.r -> 'cuentas') p
  where (select count(*) from jsonb_array_elements(x.r -> 'cuentas') h where h ->> 'codigo' like (p ->> 'codigo') || '%' and (h ->> 'nivel')::int = (p ->> 'nivel')::int + 1 and h ->> 'plan' = p ->> 'plan') > 0
    and (p ->> 'fin_deudor')::numeric - (p ->> 'fin_acreedor')::numeric <>
        (select coalesce(sum((h ->> 'fin_deudor')::numeric - (h ->> 'fin_acreedor')::numeric), 0) from jsonb_array_elements(x.r -> 'cuentas') h
         where h ->> 'codigo' like (p ->> 'codigo') || '%' and (h ->> 'nivel')::int > (p ->> 'nivel')::int
           and not exists (select 1 from jsonb_array_elements(x.r -> 'cuentas') z where z ->> 'codigo' like (p ->> 'codigo') || '%' and (z ->> 'nivel')::int > (p ->> 'nivel')::int
                           and (z ->> 'nivel')::int < (h ->> 'nivel')::int and h ->> 'codigo' like (z ->> 'codigo') || '%'))), 0,
  'cada nivel es la suma de sus hijas (en neto)');
select is((select (pg_temp.fila(r, '1') ->> 'fin_deudor')::numeric from s1), 6056.00, 'Activo: 5180 + 696 + 180');
select is((select (pg_temp.fila(r, '5') ->> 'fin_acreedor')::numeric from s1), 100.00, 'Gastos: el neto de sus hijas');
select is((select string_agg(c ->> 'codigo', ',' order by o) from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 1) x, jsonb_array_elements(x -> 'cuentas') with ordinality t (c, o)), '1,2,3,4,5', 'nivel 1: solo las clases');
select is((select string_agg(c ->> 'codigo', ',' order by o) from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 2) x, jsonb_array_elements(x -> 'cuentas') with ordinality t (c, o)), '1,11,2,21,3,31,4,41,5,51', 'nivel 2: ordenadas por código, cada hija bajo su padre');
select is((select count(*)::int from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 5) x, jsonb_array_elements(x -> 'cuentas') c where c ->> 'codigo' = '11104'), 1, 'nivel 5: las imputables salen');
select is((select (x -> 'total')::text from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 1) x), (select (r -> 'total')::text from s1), 'el total no cambia con el nivel');
-- Con filtro de fondo puede no cuadrar y la respuesta lo dice
create temp table s2 as select public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), pg_temp.fon('F1')) r;
select is((select r ->> 'descuadre' from s2), 'true', 'Sumas con fondo F1: no cuadra (la compra de papel solo marca una línea) y lo dice');
select is((select (r -> 'total' ->> 'debe')::numeric - (r -> 'total' ->> 'haber')::numeric from s2), 80.00, 'diferencia del fondo: 200 de la compra - 120 netos de los cobros');
select is((select r -> 'fondo' ->> 'codigo' from s2), 'F1', 'la respuesta dice el fondo');
select is((select (pg_temp.fila(r, '41101') ->> 'fin_acreedor')::numeric from s2), 120.00, 'Sumas F1: solo la parte del fondo de los cobros (60 + 60 - 60 + 60)');
select is((select (pg_temp.fila(r, '511') ->> 'ant_deudor')::numeric from s2), 300.00, 'Sumas F1: saldo anterior del fondo');
-- Reversión en distintos periodos: el libro suma lo que hay, sin ocultar ni compensar
select is((select (r -> 'total' ->> 'debe')::numeric from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-16')) r), 4016.00 + 200.00, 'con el 16: la reversión de la compra suma su Debe');
select is((select r ->> 'descuadre' from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-16')) r), 'false', 'y sigue cuadrando');
select is((select (pg_temp.fila(r, '511') ->> 'fin_acreedor')::numeric || '|' || (pg_temp.fila(r, '511') ->> 'fin_deudor')::numeric from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-16')) r), '300.00|0', 'Gastos al 16: la reversión de 200 deja el saldo en -300');

-- ============================================================ Diario agrupado y detallado
select pg_temp.con();
create temp table dd as select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, null, true) r;
select is((select r ->> 'detalle' from d1), 'false', 'el Diario sale agrupado por defecto');
select is((select r ->> 'detalle' from dd), 'true', 'y detallado si se pide');
select is((select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') || '|' || (r -> 'total' ->> 'asientos') from d1),
          (select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') || '|' || (r -> 'total' ->> 'asientos') from dd), 'agrupado y detallado: mismo Debe, mismo Haber, mismos asientos');
select is((select count(*)::int from d1 a, dd b, jsonb_array_elements(a.r -> 'asientos') x, jsonb_array_elements(b.r -> 'asientos') y
           where x ->> 'id' = y ->> 'id' and ((x ->> 'debe')::numeric <> (y ->> 'debe')::numeric or (x ->> 'haber')::numeric <> (y ->> 'haber')::numeric)), 0, 'y cada asiento suma lo mismo en los dos modos');
select is((select count(*)::int from d1, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where l ->> 'codigo' = '41101' and a ->> 'comprobante' is not null), 4,
          'agrupado: la cuenta de ingreso sale en una sola línea por cobro (3 cobros y la anulación)');
select is((select count(*)::int from dd, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where l ->> 'codigo' = '41101'), 8, 'detallado: una línea por fondo');
select is((select l ->> 'fondo' || '|' || (l ->> 'haber') from d1, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l
           where a ->> 'comprobante' = pg_temp.rec('o1') and l ->> 'codigo' = '41101'), '2 fondos|90.00', 'agrupado: los importes se suman y el fondo dice «2 fondos»');
select is((select string_agg(l ->> 'fondo' || ':' || (l ->> 'haber'), ',' order by l ->> 'fondo') from dd, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l
           where a ->> 'comprobante' = pg_temp.rec('o1') and l ->> 'codigo' = '41101'), 'F1:60.00,F2:30.00', 'detallado: cada fondo con su importe');
-- Con filtro de fondo se detalla siempre: hay que marcar la línea que cumple
create temp table dg as select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, pg_temp.fon('F1'), false) r;
select is((select r ->> 'detalle' from dg), 'true', 'con filtro de fondo se detalla aunque no se pida');
select is((select count(*)::int from dg, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where l ->> 'codigo' = '41101' and a ->> 'comprobante' is not null), 8, 'y las dos líneas del ingreso salen separadas');
select is((select count(*)::int from dg, jsonb_array_elements(r -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where (l ->> 'coincide')::boolean and a ->> 'comprobante' is not null), 4, 'una sola línea marcada en cada asiento de operación (la del fondo F1)');
-- Páginas de asientos enteros: los totales son de todo el periodo
create function pg_temp.pag(p int, t int, f uuid default null) returns jsonb language sql as $$
  select public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), p_fondo => f, p_pagina => p, p_tam => t) $$;
select is((select string_agg(jsonb_array_length(pg_temp.pag(p, 5) -> 'asientos')::text, ',' order by p) from generate_series(1, 3) p), '5,5,2', '12 asientos de a 5: tres páginas');
select is((select string_agg(a ->> 'numero', ',' order by p, o) from generate_series(1, 3) p, jsonb_array_elements(pg_temp.pag(p, 5) -> 'asientos') with ordinality t (a, o)),
          (select string_agg(a ->> 'numero', ',' order by o) from d1, jsonb_array_elements(r -> 'asientos') with ordinality t (a, o)), 'juntas son el libro, en el mismo orden y sin repetir');
select is((select count(*)::int from generate_series(1, 3) p, jsonb_array_elements(pg_temp.pag(p, 5) -> 'asientos') a where (a ->> 'debe')::numeric <> (a ->> 'haber')::numeric), 0, 'ningún asiento se parte entre dos páginas');
select is(pg_temp.pag(2, 5) -> 'total', (select r -> 'total' from d1), 'los totales son de todo el periodo, no de la página');
select is(pg_temp.pag(2, 5) -> 'pendientes', (select r -> 'pendientes' from d1), 'y los mismos avisos');
select is((select concat_ws('|', r ->> 'pagina', r ->> 'paginas') from pg_temp.pag(99, 5) r), '3|3', 'una página de más abre la última');
select is((select r ? 'paginas' from d1), false, 'sin página viene todo');
select is(pg_temp.err('select pg_temp.pag(0, 5)'), 'P0001', 'la página 0 es un error');
select is(pg_temp.pag(1, 1, pg_temp.fon('F2')) -> 'coincidentes' ->> 'haber', '90.00', 'con página y filtro, los coincidentes son de todo');
select is(pg_temp.err(format('select public.libro_diario(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), %L)', pg_temp.cta('111'))), 'P0001', 'el Diario rechaza una cuenta no imputable igual que el Mayor');

-- ============================================================ Mayor agrupado
create temp table mi as select pg_temp.mayor('41101', '2027-06-10', '2027-06-15') r;
select is((select r -> 'total' ->> 'movimientos' from mi), '4', 'Mayor de ingresos: un movimiento por asiento (3 cobros y la anulación), no uno por fondo');
select is((select (select count(*) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where l.cuenta_id = pg_temp.cta('41101') and a.fecha between '2027-06-10' and '2027-06-15')::int), 8, 'aunque hay 8 líneas');
select is((select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') from mi), (select sum(l.debe)::text || '|' || sum(l.haber)::text from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
           where l.cuenta_id = pg_temp.cta('41101') and a.fecha between '2027-06-10' and '2027-06-15'), 'y los totales son los de las líneas');
select is((select r ->> 'saldo_final' from mi), '180.00', 'saldo final: 90 + 90 - 90 + 90');
select is((select string_agg(m ->> 'saldo', ',' order by o) from mi, jsonb_array_elements(r -> 'movimientos') with ordinality t (m, o)), '90.00,180.00,270.00,180.00', 'saldo corrido por movimiento');
select is((select string_agg(distinct m ->> 'fondo', ',') from mi, jsonb_array_elements(r -> 'movimientos') m), '2 fondos', 'la columna Fondo dice «2 fondos»');
create temp table mf as select pg_temp.mayor('41101', '2027-06-10', '2027-06-15', 'F1') r;
select is((select string_agg(distinct m ->> 'fondo', ',') from mf, jsonb_array_elements(r -> 'movimientos') m), 'F1', 'con filtro de fondo: solo las líneas de ese fondo y su código');
select is((select (r -> 'total' ->> 'haber') || '|' || (r -> 'total' ->> 'debe') from mf), '180.00|60.00', 'con filtro de fondo: 3 cobros de 60 y la anulación de 60');
select is((select r ->> 'saldo_final' from mf), '120.00', 'con filtro de fondo: saldo final del fondo');
select is((select r ->> 'excede' from public.libro_mayor(pg_temp.cta('41101'), pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 3) r), 'true', 'Mayor: 4 movimientos pasan de un tope de 3');
select is((select r -> 'movimientos' from public.libro_mayor(pg_temp.cta('41101'), pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 3) r), '[]'::jsonb, 'sin filas');
select is((select (r ->> 'filas') || '|' || (r ->> 'saldo_final') || '|' || (r ->> 'saldo_anterior') || '|' || (r -> 'total')::text from public.libro_mayor(pg_temp.cta('41101'), pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 3) r),
          (select '4|' || (r ->> 'saldo_final') || '|' || (r ->> 'saldo_anterior') || '|' || (r -> 'total')::text from mi), 'pero con el mismo saldo final, saldo anterior y totales');
select is((select r ? 'excede' from public.libro_mayor(pg_temp.cta('41101'), pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15'), null, 4) r), false, 'con el tope justo se arma');
select is((select r ? 'excede' from mi), false, 'sin tope se arma siempre');
select is((select (r -> 'movimientos' -> 0 ->> 'importe_me') from pg_temp.mayor('11104', '2027-06-10', '2027-06-15') r), '100.00', 'el Mayor en dólares sigue mostrando importe y tasa de la línea');

-- ============================================================ recibos anulados antes de contabilizarse
select is((select r -> 'pendientes' ->> 'anuladas' from d1), '2', 'periodo 10 al 15: el par de dentro y el que se anuló el 16 (su original es del 15); el de mayo y el de una operación con asiento no cuentan');
select is((select (r -> 'pendientes' ->> 'cantidad') || '|' || (r -> 'pendientes' ->> 'atascadas') from d1), '2|1', 'y no son pendientes: el aviso de operaciones sin asiento no cambia');
select is(public.libro_diario(pg_temp.f('2027-06-16'), pg_temp.f('2027-06-16')) -> 'pendientes' ->> 'anuladas', '1', 'periodo del 16: la anulación cae dentro aunque el original sea del 15');
select is(public.libro_diario(pg_temp.f('2027-05-01'), pg_temp.f('2027-05-31')) -> 'pendientes' ->> 'anuladas', '2', 'mayo: el par del 10 y el que rodea del 3 al 28');
select is(public.libro_diario(pg_temp.f('2027-05-14'), pg_temp.f('2027-05-20')) -> 'pendientes' ->> 'anuladas', '1', 'periodo del 14 al 20: el par del 3 al 28 lo rodea (cobro antes y anulación después) y también cuenta');
select is((select r -> 'pendientes' ->> 'anuladas' from pg_temp.mayor('11103', '2027-05-14', '2027-05-20') r), '1', 'Mayor: la nota también sale si el par rodea el periodo');
select is((select r -> 'pendientes' ->> 'anuladas' from public.sumas_y_saldos(pg_temp.f('2027-05-14'), pg_temp.f('2027-05-20')) r), '1', 'Sumas: igual');
select is(public.libro_diario(pg_temp.f('2027-05-29'), pg_temp.f('2027-05-31')) -> 'pendientes' ->> 'anuladas', '0', 'después de la anulación: cero');
select is(public.libro_diario(pg_temp.f('2027-04-25'), pg_temp.f('2027-05-02')) -> 'pendientes' ->> 'anuladas', '0', 'antes del cobro: cero');
select is(public.libro_diario(pg_temp.f('2027-06-12'), pg_temp.f('2027-06-14')) -> 'pendientes' ->> 'anuladas', '1', 'periodo 12 al 14: el par que se anuló el 12; el de la operación que sí tenía asiento (anulada el 14) no cuenta');
select is(public.libro_diario(pg_temp.f('2027-06-01'), pg_temp.f('2027-06-09')) -> 'pendientes' ->> 'anuladas', '0', 'un periodo sin esos recibos: cero');
select is((select r -> 'pendientes' ->> 'anuladas' from pg_temp.mayor('11103', '2027-06-10', '2027-06-15') r), '2', 'Mayor: la misma nota');
select is((select r -> 'pendientes' ->> 'anuladas' from s1), '2', 'Sumas: la misma nota');
select is((select count(*)::int from app.operacion_pendiente where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and id in (select id from op where k like 'q%')), 0, 'ninguno de esos recibos queda pendiente');

-- ============================================================ operaciones sin asiento
select is((select r -> 'pendientes' ->> 'cantidad' from d1), '2', 'Diario: dos operaciones sin asiento hasta el 15 (la del 16 no cuenta)');
select is((select r -> 'pendientes' ->> 'atascadas' from d1), '1', 'una ya se intentó y no pasó');
select is((select r -> 'pendientes' -> 'motivos' -> 0 ->> 'cantidad' from d1), '1', 'el motivo de la atascada, con cuántas');
select ok((select r -> 'pendientes' -> 'motivos' -> 0 ->> 'motivo' from d1) is not null, 'el motivo viene con texto');
select is((select r -> 'pendientes' ->> 'cantidad' from m1), '2', 'Mayor: el mismo aviso');
select is((select r -> 'pendientes' ->> 'cantidad' from s1), '2', 'Sumas: el mismo aviso');
select is(public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-12')) -> 'pendientes' ->> 'cantidad', '0', 'hasta el 12 no hay pendientes de esa fecha');
select is(public.libro_diario(pg_temp.f('2027-06-16'), pg_temp.f('2027-06-16')) -> 'pendientes' ->> 'cantidad', '3', 'al 16 son tres: cuentan las de fechas anteriores al periodo también');
select is((select v.motivo from public.v_operaciones_pendientes v where v.numero = (select numero from app.operacion where id = (select id from op where k = 'p1'))), (select r -> 'pendientes' -> 'motivos' -> 0 ->> 'motivo' from d1), 'el motivo es el de v_operaciones_pendientes');
select pg_temp.adm();
select public.guardar_regla('SINREGLA', 'entrada', null, '2020-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41101","importe":"total"}]');
select pg_temp.con();
select is(public.contabilizar_pendientes(200) ->> 'pendientes', '0', 'con la regla, las pendientes se contabilizan con la función que ya existe');
select pg_temp.flush();
select is(public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-16')) -> 'pendientes' ->> 'cantidad', '0', 'y el aviso desaparece');
select is((select (r -> 'total' ->> 'debe')::numeric from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-16')) r), 4016.00 + 200.00 + 60.00, 'el libro incluye los asientos nuevos');

-- ============================================================ el plan cambia de versión: la cuenta se identifica por id
select pg_temp.adm();
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2027-07-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, 'acreedora', 'patrimonio', v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('3', 'Patrimonio nuevo', false), ('31', 'Capital nuevo', false), ('311', 'Capital social nuevo', true)) v (codigo, nombre, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v1';
select pg_temp.con();
select is((select jsonb_array_length(public.libro_opciones() -> 'planes')), 2, 'opciones: dos planes con asientos posibles');
select is((select p ->> 'codigo' from jsonb_array_elements(public.libro_opciones() -> 'planes') p limit 1), 'v1', 'opciones: el plan más reciente primero');
select is((select jsonb_array_length(p -> 'cuentas') from jsonb_array_elements(public.libro_opciones() -> 'planes') p where p ->> 'codigo' = 'v0'), 10, 'opciones: solo cuentas imputables');
select is((select jsonb_array_length(public.libro_opciones() -> 'fondos')), 2, 'opciones: fondos');
select is((select (public.libro_mayor(c.id, pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) ->> 'saldo_final')::numeric from app.cuenta c join app.plan_cuentas p on p.id = c.plan_id
           where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = '311' and p.codigo = 'v1'), 0.00, 'el mismo código 311 de otro plan es otra cuenta, sin movimientos');
select is((select (public.libro_mayor(pg_temp.cta('311'), pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) ->> 'saldo_final')::numeric), 5696.00, 'y el 311 del plan v0 conserva el suyo');
select is((select r -> 'cuenta' ->> 'plan' from pg_temp.mayor('311', '2027-06-10', '2027-06-15') r), 'v0', 'el Mayor dice de qué plan es');

-- ============================================================ dos versiones del plan, traspaso_plan y saldos contrarios (hoy pasa al 20 de julio)
select pg_temp.adm();
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-07-20' $$;
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo nuevo', 'deudora', 'activo', false), ('11', 'Corriente nuevo', 'deudora', 'activo', false), ('111', 'Disponible nuevo', 'deudora', 'activo', false),
  ('11103', 'Bancos nuevo', 'deudora', 'activo', true), ('5', 'Gastos nuevo', 'deudora', 'gasto', false), ('51', 'Admin nuevo', 'deudora', 'gasto', false), ('511', 'Gastos de oficina nuevo', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v1';
select pg_temp.con();
create function pg_temp.fila1(r jsonb, p_plan text, p_codigo text) returns jsonb language sql as $$
  select c from jsonb_array_elements(r -> 'cuentas') c where c ->> 'codigo' = p_codigo and c ->> 'plan' = p_plan $$;
-- v1: saldo contrario antes del periodo (gasto acreditado el 2), un asiento con varias líneas de la misma cuenta y persona (el 5), un traspaso de plan (el 6)
select pg_temp.asi('b1', pg_temp.f('2027-07-02'), 'ajuste', 'Devolución de gasto', array[jsonb_build_object('cuenta', '11103', 'debe', 7), jsonb_build_object('cuenta', '511', 'haber', 7)]);
select pg_temp.asi('b2', pg_temp.f('2027-07-05'), 'ajuste', 'Gastos por fondo', array[pg_temp.l('511', 10, 0, 'F1', 'P1'), pg_temp.l('511', 20, 0, 'F2', 'P1'), pg_temp.l('511', 5, 0, 'F1'), pg_temp.l('11103', 0, 35)]);
select pg_temp.asi('b3', pg_temp.f('2027-07-06'), 'traspaso_plan', 'Traspaso al plan nuevo',
  array[jsonb_build_object('cuenta', '311', 'plan', 'v0', 'debe', 100), jsonb_build_object('cuenta', '311', 'plan', 'v1', 'haber', 100)]);
create temp table s3 as select public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-07-10')) r;
select is((select (pg_temp.fila1(r, 'v0', '311') ->> 'fin_acreedor')::numeric from s3), 5596.00, 'Sumas con dos planes: el 311 del plan v0 queda con 5696 - 100 del traspaso');
select is((select (pg_temp.fila1(r, 'v1', '311') ->> 'fin_acreedor')::numeric from s3), 100.00, 'y el 311 del plan v1 con los 100 del traspaso: cada cuenta en su plan');
select is((select (pg_temp.fila1(r, 'v0', '3') ->> 'fin_acreedor')::numeric || '|' || (pg_temp.fila1(r, 'v1', '3') ->> 'fin_acreedor')::numeric from s3), '5596.00|100.00', 'los subtotales de cada plan no se mezclan con los del otro');
select is((select r ->> 'descuadre' from s3), 'false', 'el total cuadra');
select is((select (r -> 'total' ->> 'debe')::numeric - (r -> 'total' ->> 'haber')::numeric from s3), 0.00, 'Debe = Haber con dos planes');
select is((select count(*)::int from s3, jsonb_array_elements(r -> 'cuentas') c where c ->> 'plan' = 'v1'), (select count(*)::int from s3, jsonb_array_elements(r -> 'cuentas') c where c ->> 'plan' = 'v1' and (c ->> 'codigo') in ('1','11','111','11103','5','51','511','3','31','311')), 'v1: solo cuentas de v1');
-- Todas las columnas de cada cuenta de Sumas contra su Mayor
select is((select count(*)::int from s3, jsonb_array_elements(r -> 'cuentas') c where (c ->> 'imputable')::boolean), (select count(*)::int from s3, jsonb_array_elements(r -> 'cuentas') c where (c ->> 'imputable')::boolean and (c ->> 'debe')::numeric >= 0), 'hay cuentas imputables que comparar');
select cmp_ok((select count(*)::int from s3, jsonb_array_elements(r -> 'cuentas') c where (c ->> 'imputable')::boolean), '>=', 9, 'y son varias (no es una comparación vacía)');
select is((select count(*)::int from s3, jsonb_array_elements(r -> 'cuentas') c, lateral (select public.libro_mayor((c ->> 'id')::uuid, pg_temp.f('2027-06-10'), pg_temp.f('2027-07-10')) m) x
           where (c ->> 'imputable')::boolean and (
             (c ->> 'debe')::numeric <> (x.m -> 'total' ->> 'debe')::numeric or (c ->> 'haber')::numeric <> (x.m -> 'total' ->> 'haber')::numeric
             or (c ->> 'ant_deudor')::numeric - (c ->> 'ant_acreedor')::numeric <> (case c ->> 'naturaleza' when 'deudora' then 1 else -1 end) * (x.m ->> 'saldo_anterior')::numeric
             or (c ->> 'fin_deudor')::numeric - (c ->> 'fin_acreedor')::numeric <> (case c ->> 'naturaleza' when 'deudora' then 1 else -1 end) * (x.m ->> 'saldo_final')::numeric)), 0,
  'cada cuenta de Sumas coincide con su Mayor en saldo anterior, Debe, Haber y saldo final');
-- Saldo anterior contrario a la naturaleza
create temp table s4 as select public.sumas_y_saldos(pg_temp.f('2027-07-03'), pg_temp.f('2027-07-10')) r;
select is((select pg_temp.fila1(r, 'v1', '511') ->> 'contrario_ant' from s4), 'true', 'contrario_ant: el gasto acreditado antes del periodo');
select is((select (pg_temp.fila1(r, 'v1', '511') ->> 'ant_acreedor')::numeric from s4), 7.00, 'su saldo anterior cae en la columna Acreedor');
select is((select pg_temp.fila1(r, 'v1', '511') ->> 'contrario' from s4), 'false', 'y al final del periodo ya no es contrario (7 acreditados, 35 debitados)');
select is((select (pg_temp.fila1(r, 'v1', '511') ->> 'fin_deudor')::numeric from s4), 28.00, 'saldo final 35 - 7');
-- Un asiento con varias líneas de la misma cuenta: agrupado y detallado
create temp table g1 as select public.libro_diario(pg_temp.f('2027-07-05'), pg_temp.f('2027-07-05')) r;
create temp table g2 as select public.libro_diario(pg_temp.f('2027-07-05'), pg_temp.f('2027-07-05'), null, null, true) r;
select is((select jsonb_array_length(pg_temp.dia(r, 'b2') -> 'lineas') from g1), 3, 'agrupado: 511 con persona (2 líneas juntas), 511 sin persona y Bancos');
select is((select jsonb_array_length(pg_temp.dia(r, 'b2') -> 'lineas') from g2), 4, 'detallado: las 4 líneas');
select is((select l ->> 'debe' || '|' || (l ->> 'fondo') || '|' || (l ->> 'persona') from g1, jsonb_array_elements(pg_temp.dia(r, 'b2') -> 'lineas') l where l ->> 'persona' is not null), '30.00|2 fondos|Persona 1', 'las dos líneas de la persona suman 30 y dicen «2 fondos»');
select is((select l ->> 'fondo' from g1, jsonb_array_elements(pg_temp.dia(r, 'b2') -> 'lineas') l where l ->> 'codigo' = '511' and l ->> 'persona' is null), 'F1', 'la de sin persona no se junta con la otra y dice su fondo');
select is((select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') from g1), (select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') from g2), 'mismos totales agrupado y detallado');
select is((select r -> 'total' ->> 'movimientos' from public.libro_mayor((select c.id from app.cuenta c join app.plan_cuentas p on p.id = c.plan_id where c.codigo = '511' and p.codigo = 'v1' and c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  pg_temp.f('2027-07-05'), pg_temp.f('2027-07-05')) r), '2', 'Mayor: 2 movimientos (con persona y sin persona), no 3 líneas');
-- Agrupación exacta. La cuenta 312 (acreedora) en un asiento: al Debe F1, F2, sin fondo (sin glosa) y sin fondo con otra glosa; al Haber F1 dos veces.
-- La 11190 al Debe con F1 y sin fondo (un solo fondo y una línea sin fondo). Una cuenta en dólares con las tasas 6,96 y 7 (6,96 dos veces).
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, true, false, v.mon
from app.plan_cuentas p cross join (values ('312', 'Reservas nuevas', 'acreedora', 'patrimonio', 'BOB'), ('11190', 'Previsión nueva', 'acreedora', 'activo', 'BOB'),
  ('11104', 'Caja en dólares nueva', 'deudora', 'activo', 'USD')) v (codigo, nombre, nat, clase, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v1';
create function pg_temp.mayor1(p_codigo text, p_desde text, p_hasta text, p_fondo text default null) returns jsonb language sql as $$
  select public.libro_mayor((select c.id from app.cuenta c join app.plan_cuentas p on p.id = c.plan_id where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v1' and c.codigo = p_codigo),
    p_desde::date, p_hasta::date, case when p_fondo is null then null else pg_temp.fon(p_fondo) end) $$;
select pg_temp.asi('g1', pg_temp.f('2027-07-12'), 'ajuste', 'Prueba de agrupación', array[
  pg_temp.l('312', 10, 0, 'F1'), pg_temp.l('312', 20, 0, 'F2'), pg_temp.l('312', 5, 0), jsonb_build_object('cuenta', '312', 'debe', 3, 'glosa', 'Descuento'),
  pg_temp.l('312', 0, 100, 'F1'), pg_temp.l('312', 0, 50, 'F1'),
  pg_temp.l('11190', 4, 0, 'F1'), pg_temp.l('11190', 6, 0), pg_temp.l('11103', 102, 0)]);
select pg_temp.asi('g2', pg_temp.f('2027-07-13'), 'ajuste', 'Dólares a dos tasas', array[
  pg_temp.l('11104', 696, 0, null, null, 100, 6.96), pg_temp.l('11104', 70, 0, null, null, 10, 7), pg_temp.l('11104', 348, 0, null, null, 50, 6.96), pg_temp.l('311', 0, 1114)]);
create temp table gd as select public.libro_diario(pg_temp.f('2027-07-12'), pg_temp.f('2027-07-12')) r;
create temp table gx as select public.libro_diario(pg_temp.f('2027-07-12'), pg_temp.f('2027-07-12'), null, null, true) r;
create function pg_temp.lin(r jsonb, p_k text) returns text language sql as $$
  select string_agg((l ->> 'codigo') || ':' || (l ->> 'debe') || '/' || (l ->> 'haber') || ':' || coalesce(l ->> 'fondo', '-') || ':' || coalesce(l ->> 'glosa', '-')
                    || ':' || coalesce(l ->> 'importe_me', '-') || '@' || coalesce(l ->> 'tc', '-'), ' ; ' order by o)
  from jsonb_array_elements(pg_temp.dia(r, p_k) -> 'lineas') with ordinality t (l, o) $$;
select is((select pg_temp.lin(r, 'g1') from gd),
  '312:35.00/0.00:2 fondos y sin fondo:-:-@- ; 312:3.00/0.00:-:Descuento:-@- ; 312:0.00/150.00:F1:-:-@- ; 11190:10.00/0.00:F1 y sin fondo:-:-@- ; 11103:102.00/0.00:-:-:-@-',
  'Diario agrupado: el Debe separado del Haber, la glosa de la línea separa y el fondo dice «2 fondos y sin fondo» y «F1 y sin fondo»');
select is((select pg_temp.lin(r, 'g1') from gx),
  '312:10.00/0.00:F1:-:-@- ; 312:20.00/0.00:F2:-:-@- ; 312:5.00/0.00:-:-:-@- ; 312:3.00/0.00:-:Descuento:-@- ; 312:0.00/100.00:F1:-:-@- ; 312:0.00/50.00:F1:-:-@- ; 11190:4.00/0.00:F1:-:-@- ; 11190:6.00/0.00:-:-:-@- ; 11103:102.00/0.00:-:-:-@-',
  'Diario detallado: las nueve líneas tal cual');
select is((select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') from gd), (select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') from gx), 'mismos totales en los dos modos');
create temp table gm as select pg_temp.mayor1('312', '2027-07-12', '2027-07-12') r;
select is((select string_agg((m ->> 'debe') || '/' || (m ->> 'haber') || ':' || (m ->> 'saldo') || ':' || coalesce(m ->> 'fondo', '-') || ':' || (m ->> 'glosa') || coalesce(' + ' || (m ->> 'glosa_linea'), ''), ' ; ' order by o)
           from gm, jsonb_array_elements(r -> 'movimientos') with ordinality t (m, o)),
  '35.00/0.00:-35.00:2 fondos y sin fondo:Prueba de agrupación ; 3.00/0.00:-38.00:-:Prueba de agrupación + Descuento ; 0.00/150.00:112.00:F1:Prueba de agrupación',
  'Mayor: tres movimientos (el Debe sin glosa, el del descuento y el Haber) con su saldo corrido exacto en el orden de la hoja');
select is((select (r -> 'total' ->> 'debe') || '|' || (r -> 'total' ->> 'haber') || '|' || (r ->> 'saldo_final') || '|' || (r ->> 'saldo_anterior') from gm), '38.00|150.00|112.00|0', 'Mayor: totales y saldos');
create temp table gf as select pg_temp.mayor1('312', '2027-07-12', '2027-07-12', 'F1') r;
select is((select string_agg((m ->> 'debe') || '/' || (m ->> 'haber') || ':' || (m ->> 'saldo') || ':' || (m ->> 'fondo'), ' ; ' order by o) from gf, jsonb_array_elements(r -> 'movimientos') with ordinality t (m, o)),
  '10.00/0.00:-10.00:F1 ; 0.00/150.00:140.00:F1', 'Mayor con fondo F1: solo sus líneas, los dos Haber juntos');
select is((select m ->> 'fondo' from pg_temp.mayor1('11190', '2027-07-12', '2027-07-12') r, jsonb_array_elements(r -> 'movimientos') m), 'F1 y sin fondo', 'Mayor: un fondo y una línea sin fondo dicen «F1 y sin fondo»');
create temp table gu as select pg_temp.mayor1('11104', '2027-07-13', '2027-07-13') r;
select is((select string_agg((m ->> 'debe') || ':' || (m ->> 'importe_me') || '@' || (m ->> 'tc') || ':' || (m ->> 'saldo'), ' ; ' order by o) from gu, jsonb_array_elements(r -> 'movimientos') with ordinality t (m, o)),
  '1044.00:150.00@6.960000:1044.00 ; 70.00:10.00@7.000000:1114.00', 'Mayor en dólares: una fila por tasa (las dos de 6,96 juntas con sus 150 USD) y saldo corrido exacto');
select is((select r ->> 'saldo_anterior' from gu), '0', 'Mayor en dólares: sin saldo anterior');
select is((select string_agg((l ->> 'debe') || ':' || (l ->> 'importe_me') || '@' || (l ->> 'tc'), ' ; ' order by o) from public.libro_diario(pg_temp.f('2027-07-13'), pg_temp.f('2027-07-13')) r,
           jsonb_array_elements(pg_temp.dia(r, 'g2') -> 'lineas') with ordinality t (l, o) where l ->> 'codigo' = '11104'), '1044.00:150.00@6.960000 ; 70.00:10.00@7.000000', 'Diario agrupado en dólares: una línea por tasa');
select is((select count(*)::int from public.libro_diario(pg_temp.f('2027-07-13'), pg_temp.f('2027-07-13'), null, null, true) r, jsonb_array_elements(pg_temp.dia(r, 'g2') -> 'lineas') l where l ->> 'codigo' = '11104'), 3, 'Diario detallado en dólares: tres líneas');

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;

-- ============================================================ periodos, argumentos y errores
select is(pg_temp.err('select public.libro_diario(pg_temp.f(''2026-06-15''), pg_temp.f(''2027-06-16''))'), 'P0001', 'Diario: 367 días');
select is(pg_temp.err('select public.libro_diario(pg_temp.f(''2026-06-16''), pg_temp.f(''2027-06-16''))'), 'ok', 'Diario: 366 días justos, una gestión completa');
select is(pg_temp.err('select public.libro_diario(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-17''))'), 'P0001', 'Diario: fecha futura');
select is(pg_temp.err('select public.libro_diario(pg_temp.f(''2027-06-15''), pg_temp.f(''2027-06-10''))'), 'P0001', 'Diario: periodo invertido');
select is(pg_temp.err('select public.libro_diario(''-infinity'', pg_temp.f(''2027-06-10''))'), 'P0001', 'Diario: fecha infinita');
select is(public.libro_diario() ->> 'desde', '2027-06-16', 'sin fechas: hoy');
select is(pg_temp.err('select public.libro_mayor(null, pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''))'), 'P0001', 'Mayor: la cuenta es obligatoria');
select is(pg_temp.err(format('select public.libro_mayor(%L, pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''))', pg_temp.cta('111'))), 'P0001', 'Mayor: una cuenta no imputable no tiene Mayor');
select is(pg_temp.err('select public.libro_mayor(gen_random_uuid(), pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''))'), 'P0002', 'Mayor: cuenta inexistente');
select is(pg_temp.err(format('select public.libro_mayor(%L, pg_temp.f(''2026-06-15''), pg_temp.f(''2027-06-16''))', pg_temp.cta('311'))), 'P0001', 'Mayor: 367 días');
select is(pg_temp.err(format('select public.libro_mayor(%L, pg_temp.f(''2026-06-16''), pg_temp.f(''2027-06-16''))', pg_temp.cta('311'))), 'ok', 'Mayor: 366 días justos');
select is(pg_temp.err(format('select public.libro_mayor(%L, pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-17''))', pg_temp.cta('311'))), 'P0001', 'Mayor: fecha futura');
select is(pg_temp.err(format('select public.libro_mayor(%L, pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), gen_random_uuid())', pg_temp.cta('311'))), 'P0002', 'Mayor: fondo inexistente');
select is(pg_temp.err('select public.libro_diario(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), gen_random_uuid())'), 'P0002', 'Diario: cuenta inexistente');
select is(pg_temp.err('select public.libro_diario(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), null, gen_random_uuid())'), 'P0002', 'Diario: fondo inexistente');
select is(pg_temp.err('select public.sumas_y_saldos(pg_temp.f(''2026-06-15''), pg_temp.f(''2027-06-16''))'), 'P0001', 'Sumas: más de 366 días');
select is(pg_temp.err('select public.sumas_y_saldos(pg_temp.f(''2026-06-16''), pg_temp.f(''2027-06-16''))'), 'ok', 'Sumas: 366 días justos');
select is(pg_temp.err('select public.sumas_y_saldos(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), null, 0)'), 'P0001', 'Sumas: nivel 0');
select is(pg_temp.err('select public.sumas_y_saldos(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), null, 6)'), 'P0001', 'Sumas: nivel 6');
select is(pg_temp.err('select public.sumas_y_saldos(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), null, null)'), 'P0001', 'Sumas: nivel nulo');
select is(pg_temp.err('select public.sumas_y_saldos(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), gen_random_uuid())'), 'P0002', 'Sumas: fondo inexistente');
select is(pg_temp.err('select public.sumas_y_saldos(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-17''))'), 'P0001', 'Sumas: fecha futura');

-- ============================================================ roles y otra organización
select pg_temp.con();
select is((select (r -> 'total' ->> 'debe')::numeric from public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) r), 4016.00 + 30.00, 'A no suma nada de B (el asiento de 777 el mismo día); los 30 son las dos operaciones ya contabilizadas');
select is((select count(*)::int from jsonb_array_elements(public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'asientos') a where a ->> 'glosa' like '%otra organización%'), 0, 'ni lo ve en su Diario');
select is((select count(*)::int from jsonb_array_elements(public.libro_opciones() -> 'planes') p where p ->> 'codigo' = 'vb'), 0, 'ni el plan de B en las opciones');
select pg_temp.adm();
select is(pg_temp.err('select public.libro_diario()'), 'ok', 'ADM puede el Diario');
select is(pg_temp.err(format('select public.libro_mayor(%L)', pg_temp.cta('311'))), 'ok', 'ADM puede el Mayor');
select is(pg_temp.err('select public.sumas_y_saldos()'), 'ok', 'ADM puede Sumas y Saldos');
select pg_temp.aux();
select is(pg_temp.err('select public.libro_diario()'), '42501', 'AUX no ve el Diario');
select is(pg_temp.err(format('select public.libro_mayor(%L)', pg_temp.cta('311'))), '42501', 'AUX no ve el Mayor');
select is(pg_temp.err('select public.sumas_y_saldos()'), '42501', 'AUX no ve Sumas y Saldos');
select is(pg_temp.err('select public.libro_opciones()'), '42501', 'AUX no ve las opciones');
select pg_temp.admb();
select is((select jsonb_agg(a ->> 'glosa') from jsonb_array_elements(public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'asientos') a), '["Asiento de la otra organización"]'::jsonb, 'otra organización: su Diario solo tiene lo suyo');
select is((public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'total' ->> 'debe')::numeric, 777.00, 'otra organización: Sumas suma solo lo suyo');
select is((select count(*)::int from jsonb_array_elements(public.sumas_y_saldos(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'cuentas') c where c ->> 'plan' <> 'vb'), 0, 'otra organización: ninguna cuenta de otro plan');
select is((public.libro_mayor((select id from app.cuenta where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo = '311'), pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) ->> 'saldo_final')::numeric, 777.00, 'otra organización: el 311 de B no suma el de A');
select is(public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'pendientes' ->> 'anuladas', '0', 'otra organización: no cuenta los recibos anulados de A');
select is(public.libro_diario(pg_temp.f('2027-06-10'), pg_temp.f('2027-06-15')) -> 'pendientes' ->> 'cantidad', '0', 'otra organización: ningún aviso de pendientes');
select is(pg_temp.err(format('select public.libro_mayor(%L, pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''))', pg_temp.cta('311'))), 'P0002', 'otra organización: la cuenta de A no existe');
select is(pg_temp.err(format('select public.libro_diario(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), %L)', pg_temp.cta('311'))), 'P0002', 'otra organización: tampoco como filtro del Diario');
select is(pg_temp.err(format('select public.sumas_y_saldos(pg_temp.f(''2027-06-10''), pg_temp.f(''2027-06-15''), %L)', pg_temp.fon('F1'))), 'P0002', 'otra organización: ni el fondo de A');
select is((select jsonb_agg(p ->> 'codigo') from jsonb_array_elements(public.libro_opciones() -> 'planes') p), '["vb"]'::jsonb, 'otra organización: solo su plan');

select * from finish();
rollback;
