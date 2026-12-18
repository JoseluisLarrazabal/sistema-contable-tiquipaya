begin;
select plan(33);

-- ============================================================ fixture: A vacía (solo un ADM); B con un AUX y la configuración completa
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('b0000000-0000-0000-0000-00000000000d', 'aux-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000d', 'AUX');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.auxb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000d') $$;
-- ok / aviso de un ítem para el usuario actual
create function pg_temp.ok(p text) returns boolean language sql as $$ select ok from public.estado_configuracion() where clave = p $$;
create function pg_temp.aviso(p text) returns boolean language sql as $$ select aviso from public.estado_configuracion() where clave = p $$;
create function pg_temp.det(p text) returns text language sql as $$ select detalle from public.estado_configuracion() where clave = p $$;
create temp table h as select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') as d;
grant select on h to authenticated;
create function pg_temp.hoy() returns date language sql as $$ select d from h $$;
grant execute on function pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.admb(), pg_temp.auxb(), pg_temp.ok(text), pg_temp.aviso(text), pg_temp.det(text), pg_temp.hoy() to authenticated;

-- Org B: configuración completa.
select pg_temp.admb();
select public.abrir_gestion(extract(year from pg_temp.hoy())::int);
select public.configurar_serie(s, s, 99) from unnest(array['HR', 'AH', 'MV', 'EG']) s;
select public.guardar_centro_costo('F1', 'Fondo uno', pg_temp.hoy() - 5);
select public.guardar_linea('L1', 'Línea uno');
reset role;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('bbbbbbbb-0000-0000-0000-000000000001', 'pb', 'Plan B', '2025-01-01', 'b0000000-0000-0000-0000-00000000000b');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('4', 'Ingresos', 'acreedora', 'ingreso', false),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true), ('12', 'Caja ahorro Bs', 'deudora', 'activo', true),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
select pg_temp.admb();
select public.guardar_caja('CI', 'Caja ingresos', 'ingresos', 'BOB', '11');
select public.guardar_caja('CA', 'Caja ahorro', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');

-- ============================================================ A vacía: todo pendiente
set local role authenticated;
select pg_temp.adm();
select is((select count(*)::int from public.estado_configuracion()), 13, 'trece requisitos');
select is((select count(*)::int from public.estado_configuracion() where ok), 0, 'org vacía: ninguno está hecho');
select is((select count(*)::int from public.estado_configuracion() where ruta is null or detalle is null or titulo is null), 0, 'todos traen título, detalle y ruta');
select is(pg_temp.det('serie_hr'), 'Falta fijar el número inicial.', 'detalle de serie pendiente');

-- ============================================================ aislamiento: B completa no cambia A
select pg_temp.admb();
select is((select count(*)::int from public.estado_configuracion() where not ok), 0, 'org B: todo hecho');
select is(pg_temp.det('serie_hr'), 'El próximo recibo será el N.º 100.', 'serie con número inicial 99: el próximo es 100');
select is(pg_temp.aviso('cajas'), false, 'cajas sin aviso');
select is(pg_temp.det('usuarios'), 'ADM 1 · CON 0 · AUX 1. Sin usuario de Contabilidad.', 'sin CON es aviso, no pendiente');
select is(pg_temp.aviso('usuarios'), true, 'aviso de usuarios');
select pg_temp.adm();
select is((select count(*)::int from public.estado_configuracion() where ok), 0, 'A sigue vacía tras configurar B');

-- ============================================================ A: cada configuración enciende su ítem
select public.abrir_gestion(extract(year from pg_temp.hoy())::int);
select is(pg_temp.ok('gestion'), true, 'gestión abierta');
select is(pg_temp.ok('plan'), false, 'plan aún no');
select public.configurar_serie('HR', 'HR', 18705);
select is(pg_temp.ok('serie_hr'), true, 'serie HR');
select is(pg_temp.det('serie_hr'), 'El próximo recibo será el N.º 18706.', 'detalle de HR');
select is(pg_temp.ok('serie_ah'), false, 'AH aún no');
select public.configurar_serie(s, s, 0) from unnest(array['AH', 'MV', 'EG']) s;
select is((select count(*)::int from public.estado_configuracion() where clave like 'serie_%' and ok), 4, 'las 4 series');
select public.guardar_centro_costo('F1', 'Fondo uno', pg_temp.hoy());
select is(pg_temp.ok('fondos'), true, 'fondo vigente');
select public.guardar_linea('L1', 'Línea uno');
select is(pg_temp.ok('lineas'), true, 'línea');

-- cajas: sin plan no hay aviso; con caja de ingresos sola falta la de ahorro
select public.guardar_caja('CI', 'Caja ingresos', 'ingresos', 'BOB', '11');
select is(pg_temp.ok('cajas'), false, 'solo caja de ingresos: falta la de ahorro');
select is(pg_temp.det('cajas'), 'Faltan: caja de ahorro en Bs.', 'dice cuál falta');
select public.guardar_caja('CA', 'Caja ahorro', 'ahorro', 'BOB', '12');
select is(pg_temp.ok('cajas'), true, 'las dos cajas');
select is(pg_temp.aviso('cajas'), false, 'sin plan no hay aviso de cuentas');

-- plan activo: la caja con cuenta inexistente en el plan da aviso
reset role;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'pa', 'Plan A', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('4', 'Ingresos', 'acreedora', 'ingreso', false),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
set local role authenticated;
select pg_temp.adm();
select is(pg_temp.ok('plan'), true, 'plan vigente');
select is((pg_temp.aviso('cajas'), pg_temp.ok('cajas')), (true, true), 'la caja de ahorro apunta a una cuenta que el plan no tiene: hecho con aviso');

-- conceptos: sin tarifa o sin regla no cuentan
select public.guardar_concepto('HOJA', 'Hoja', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select is(pg_temp.det('conceptos'), '1 sin regla vigente · 1 sin tarifa vigente.', 'concepto sin regla ni tarifa');
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select is(pg_temp.ok('conceptos'), true, 'concepto con regla y tarifa');
select is(pg_temp.ok('uso_hoja'), false, 'uso hoja aún no');
select public.fijar_uso_concepto('hoja', 'HOJA');
select is(pg_temp.ok('uso_hoja'), true, 'uso hoja');

-- usuarios: ADM solo no alcanza
select is(pg_temp.ok('usuarios'), false, 'sin AUX: pendiente');
reset role;
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
set local role authenticated;
select pg_temp.adm();
select is(pg_temp.ok('usuarios'), true, 'ADM y AUX: hecho');

-- ============================================================ permisos
select pg_temp.auxb();
select throws_ok($$select * from public.estado_configuracion()$$, '42501', null, 'AUX: 42501');
select pg_temp.como('c0000000-0000-0000-0000-00000000000e');
select throws_ok($$select * from public.estado_configuracion()$$, '42501', null, 'sin membresía: 42501');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.estado_configuracion()$$, '42501', null, 'anon: 42501');

select * from finish();
rollback;
