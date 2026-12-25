begin;
select plan(68);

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
select public.guardar_concepto('NIVEL', 'Nivelación', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
-- Las tarifas se escriben directo: solo CON guarda tarifas y aquí no hay CON en esa org (la prueba es de estado_configuracion).
reset role;
insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) select org_id, id, '2025-01-01', 90 from app.concepto where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo in ('HOJA', 'NIVEL');
set local role authenticated;
select pg_temp.admb();
select public.guardar_regla('NIVEL', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');

-- ============================================================ A vacía: todo pendiente
set local role authenticated;
select pg_temp.adm();
select is((select count(*)::int from public.estado_configuracion()), 17, 'diecisiete requisitos');
select is((select count(*)::int from public.estado_configuracion() where ok and clave not like 'uso_frecuencia%'), 0, 'org vacía: ninguno está hecho (las frecuencias no hacen falta sin vehículos de su modalidad)');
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
select is((select count(*)::int from public.estado_configuracion() where ok and clave not like 'uso_frecuencia%'), 0, 'A sigue vacía tras configurar B');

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
-- La tarifa se escribe directo: solo CON guarda tarifas y aquí no hay CON en esa org (la prueba es de estado_configuracion).
reset role;
insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) select org_id, id, '2025-01-01', 90 from app.concepto where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'HOJA';
set local role authenticated;
select pg_temp.adm();
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select is(pg_temp.ok('conceptos'), true, 'concepto con regla y tarifa');
select is(pg_temp.ok('uso_hoja'), false, 'uso hoja aún no');
select public.fijar_uso_concepto('hoja', 'HOJA');
select is(pg_temp.ok('uso_hoja'), true, 'uso hoja');

-- nivelación y frecuencias (KAR-03, AUX-02): la nivelación es requisito; las frecuencias, aviso solo si hay vehículos de su modalidad.
select is(pg_temp.ok('uso_nivelacion'), false, 'uso nivelación aún no');
select public.guardar_concepto('NIVEL', 'Nivelación', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON}');
reset role;
insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) select org_id, id, '2025-01-01', 90 from app.concepto where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'NIVEL';
set local role authenticated;
select pg_temp.adm();
select public.guardar_regla('NIVEL', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select is(pg_temp.det('uso_nivelacion'), 'El concepto NIVEL no está habilitado para la ventanilla (AUX): habilítalo en el concepto.', 'la nivelación debe poder cobrarla AUX');
select public.guardar_concepto('NIVEL', 'Nivelación', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select is(pg_temp.ok('uso_nivelacion'), true, 'uso nivelación');
select is(pg_temp.det('uso_frecuencia_semanal'), 'No hay vehículos de esta modalidad: no hace falta.', 'sin radiomóviles: no hace falta');
select is(pg_temp.aviso('uso_frecuencia_semanal'), false, 'y sin aviso');
reset role;
insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'R1', 'radio_movil');
set local role authenticated;
select pg_temp.adm();
select is(pg_temp.aviso('uso_frecuencia_semanal'), true, 'con un radiomóvil y sin concepto: aviso');
select is(pg_temp.ok('uso_frecuencia_semanal'), true, 'que no bloquea');
select is(pg_temp.aviso('uso_frecuencia_anual'), false, 'sin volquetas: sin aviso');
select is(pg_temp.aviso('uso_frecuencia_camioneta'), false, 'sin camionetas: sin aviso');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
select is(pg_temp.det('uso_frecuencia_semanal'), 'Aviso: hay vehículos de esta modalidad y el concepto FRSEM no tiene una tarifa vigente: créala en el concepto; y no tiene una regla contable de entrada vigente en Bs: créala en el concepto.', 'el concepto sin tarifa ni regla avisa');

-- usuarios: ADM solo no alcanza
select is(pg_temp.ok('usuarios'), false, 'sin AUX: pendiente');
reset role;
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
set local role authenticated;
select pg_temp.adm();
select is(pg_temp.ok('usuarios'), true, 'ADM y AUX: hecho');

-- ============================================================ lecturas: CON con membresía, aislamiento y AUX en las vistas
reset role;
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
set local role authenticated;
select pg_temp.admb();
select public.abrir_gestion(extract(year from pg_temp.hoy())::int + 1); -- B tiene dos gestiones; A, una
select pg_temp.con();
select is((select count(*)::int from public.estado_configuracion()), 17, 'CON con membresía lee el estado');
select is((select count(*)::int from public.v_gestiones), 1, 'CON de A ve solo la gestión de A');
select is((select count(*)::int from public.v_cajas_catalogo), 2, 'CON de A ve solo las 2 cajas de A');
select pg_temp.admb();
select is((select count(*)::int from public.v_gestiones), 2, 'ADM de B ve sus dos gestiones');
select is((select count(*)::int from public.v_cajas_catalogo), 2, 'ADM de B ve solo sus 2 cajas');
select pg_temp.auxb();
select is((select count(*)::int from public.v_gestiones), 2, 'AUX lee las gestiones de su org');
select is((select count(*)::int from public.v_cajas_catalogo), 0, 'AUX no ve las cajas (la RLS de caja es de ADM y CON)');
reset role;
select pg_temp.adm();
select app.siguiente_numero('HR', app.hoy()); -- HR de A pasa a «usada»
set local role authenticated;
select pg_temp.con();
select is((select usada from public.v_series where codigo = 'HR'), true, 'v_series: HR emitió un número, usada');
select is((select usada from public.v_series where codigo = 'AH'), false, 'v_series: AH sin emitir, no usada');
select pg_temp.admb();
select is((select count(*)::int from public.v_series where usada), 0, 'v_series: la serie usada de A no se ve en B');

-- ============================================================ el estado no miente: cada caso rompe el cobro y debe apagar su ítem (org B, toda hecha)
-- (a) rol: la hoja debe estar habilitada para AUX; el ahorro no lo necesita (cobrar_hojas exime a AUX)
reset role;
update app.concepto set roles_habilitados = '{ADM,CON}' where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo = 'HOJA';
set local role authenticated;
select pg_temp.admb();
select is(pg_temp.ok('uso_hoja'), false, 'hoja sin AUX habilitado: no está listo');
select matches(pg_temp.det('uso_hoja'), 'ventanilla \(AUX\)', 'el detalle dice que falta habilitar AUX');
select is(pg_temp.ok('uso_ahorro'), true, 'ahorro: AUX no necesita habilitación');
reset role;
update app.concepto set roles_habilitados = '{ADM,CON,AUX}' where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo = 'HOJA';
set local role authenticated;

-- (b) fondo: el fondo por defecto de los conceptos de uso debe estar vigente hoy
select pg_temp.admb();
reset role;
update app.concepto set centro_costo_id = (select id from app.centro_costo f where f.org_id = concepto.org_id and f.codigo = 'F1')
where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo in ('HOJA', 'AHORRO');
set local role authenticated;
select is((pg_temp.ok('uso_hoja'), pg_temp.ok('uso_ahorro')), (true, true), 'con el fondo vigente, los dos usos están listos');
select throws_like($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F1'), pg_temp.hoy() - 1, 'prueba')$$,
  'el concepto AHORRO va a este fondo después del %', 'un fondo que usa un concepto activo no se cierra');
-- Un cierre anterior a esa regla: se simula sin el control.
reset role;
alter table app.centro_costo disable trigger user;
update app.centro_costo set vigente_hasta = pg_temp.hoy() - 1 where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo = 'F1';
alter table app.centro_costo enable trigger user;
set local role authenticated;
select is((pg_temp.ok('uso_hoja'), pg_temp.ok('uso_ahorro')), (false, false), 'fondo por defecto cerrado ayer: ningún uso está listo');
select matches(pg_temp.det('uso_hoja'), 'fondo por defecto F1 no está vigente hoy', 'el detalle nombra el fondo');

-- (c) periodo: no basta una gestión abierta; el periodo de hoy debe estar abierto
select public.cambiar_estado_periodo((select id from public.v_periodos where pg_temp.hoy() between fecha_inicio and fecha_fin), 'en_revision');
select is(pg_temp.ok('gestion'), false, 'periodo de hoy en revisión: la gestión abierta no alcanza');
select matches(pg_temp.det('gestion'), 'en revisión', 'el detalle dice el estado del periodo');
select public.cambiar_estado_periodo((select id from public.v_periodos where pg_temp.hoy() between fecha_inicio and fecha_fin), 'abierto');
select is(pg_temp.ok('gestion'), true, 'periodo devuelto a abierto: listo');

-- sentido de la regla: un egreso con regla solo de entrada no está listo
select public.guardar_concepto('EGR', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_regla('EGR', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select is(pg_temp.ok('conceptos'), false, 'egreso con regla de entrada: sentido equivocado');
select matches(pg_temp.det('conceptos'), '1 con regla del sentido contrario', 'el detalle lo explica');
select public.guardar_regla('EGR', 'salida', null, '2025-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"41","importe":"total"}]');
select is(pg_temp.ok('conceptos'), true, 'con regla de salida: listo');

-- moneda: una caja en USD sobre una cuenta en BOB da aviso (guardar_caja lo impide solo si la cuenta ya existe al guardar)
reset role;
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, '13', 'Caja USD', 'deudora', 'activo', true, false, 'BOB' from app.plan_cuentas p where p.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo) values ('bbbbbbbb-0000-0000-0000-000000000001', 'CU', 'Caja USD', 'ingresos', 'USD', '13');
set local role authenticated;
select pg_temp.admb();
select is((pg_temp.ok('cajas'), pg_temp.aviso('cajas')), (true, true), 'caja con cuenta de otra moneda: hecho con aviso');
select matches(pg_temp.det('cajas'), 'otra moneda', 'el aviso nombra la moneda');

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
