begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(145);

-- CTB-04: asiento manual (docs/plan-asiento-manual.md). Las cuentas son las del plan modelo y los casos, los de docs/plan-cuentas-modelo/asientos_guia.csv.
-- Las fechas salen de app.hoy(): la prueba no depende del día en que corre. Los meses cerrados son de 2025, siempre pasados.

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'con2-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'CON'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');
-- Ayudante: con un plan activo, cambiarlo pide el permiso que da el servidor (lo prueba 206).
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol in ('ADM', 'CON');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.con2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.conb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'b0000000-0000-0000-0000-00000000000b');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon, v.activa
from app.plan_cuentas p cross join (values
  ('1', 'ACTIVO', 'deudora', 'activo', false, false, 'BOB', true),
  ('2', 'PASIVO', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('4', 'INGRESOS', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('6', 'GASTOS', 'deudora', 'gasto', false, false, 'BOB', true),
  ('11', 'Activo corriente', 'deudora', 'activo', false, false, 'BOB', true),
  ('12', 'Activo no corriente', 'deudora', 'activo', false, false, 'BOB', true),
  ('21', 'Pasivo corriente', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('42', 'Ingresos financieros', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('61', 'Gastos operativos', 'deudora', 'gasto', false, false, 'BOB', true),
  ('62', 'Depreciaciones y amortizaciones', 'deudora', 'gasto', false, false, 'BOB', true),
  ('63', 'Gastos financieros', 'deudora', 'gasto', false, false, 'BOB', true),
  ('64', 'Ajustes y pérdidas', 'deudora', 'gasto', false, false, 'BOB', true),
  ('111', 'Disponibilidades', 'deudora', 'activo', false, false, 'BOB', true),
  ('112', 'Derechos de cobro', 'deudora', 'activo', false, false, 'BOB', true),
  ('113', 'Inventarios', 'deudora', 'activo', false, false, 'BOB', true),
  ('123', 'Bienes de uso', 'deudora', 'activo', false, false, 'BOB', true),
  ('124', 'Depreciación y deterioro acumulados', 'acreedora', 'activo', false, false, 'BOB', true),
  ('211', 'Proveedores y cuentas por pagar', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('212', 'Préstamos por pagar', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('213', 'Obligaciones laborales y fiscales', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('214', 'Ahorros, garantías y fondos de terceros', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('215', 'Ingresos recibidos por anticipado', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('411', 'Transporte, afiliación y trámites', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('421', 'Resultados financieros (ingresos)', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('611', 'Gastos de administración y operación', 'deudora', 'gasto', false, false, 'BOB', true),
  ('612', 'Gastos institucionales y sociales', 'deudora', 'gasto', false, false, 'BOB', true),
  ('621', 'Depreciaciones y amortizaciones', 'deudora', 'gasto', false, false, 'BOB', true),
  ('631', 'Resultados financieros (gastos)', 'deudora', 'gasto', false, false, 'BOB', true),
  ('641', 'Ajustes y pérdidas', 'deudora', 'gasto', false, false, 'BOB', true),
  ('11101', 'Caja y fondos fijos', 'deudora', 'activo', false, false, 'BOB', true),
  ('11103', 'Bancos y cooperativas', 'deudora', 'activo', false, false, 'BOB', true),
  ('11105', 'Efectivo en tránsito', 'deudora', 'activo', false, false, 'BOB', true),
  ('11201', 'Cuentas por cobrar a socios', 'deudora', 'activo', false, false, 'BOB', true),
  ('11301', 'Mercadería / almacén para venta', 'deudora', 'activo', false, false, 'BOB', true),
  ('11302', 'Materiales y bienes para distribución/consumo', 'deudora', 'activo', false, false, 'BOB', true),
  ('12308', 'Bienes de uso y otros activos fijos', 'deudora', 'activo', false, false, 'BOB', true),
  ('12401', 'Depreciaciones acumuladas', 'acreedora', 'activo', false, false, 'BOB', true),
  ('21101', 'Proveedores y cuentas por pagar', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21201', 'Préstamos recibidos', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21202', 'Intereses pendientes', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21301', 'Obligaciones laborales', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21302', 'Obligaciones fiscales, tasas y derechos', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21401', 'Ahorros reembolsables y garantías', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21501', 'Ingresos recibidos por anticipado', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('41101', 'Hojas de circulación y derechos de trabajo', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('42102', 'Diferencias de cambio y mantenimiento de valor (ganancia)', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('61101', 'Personal, directorio y órganos remunerados', 'deudora', 'gasto', false, false, 'BOB', true),
  ('61110', 'Impuestos, tasas y derechos', 'deudora', 'gasto', false, false, 'BOB', true),
  ('61201', 'Beneficios y apoyo a socios', 'deudora', 'gasto', false, false, 'BOB', true),
  ('62101', 'Depreciaciones y amortizaciones', 'deudora', 'gasto', false, false, 'BOB', true),
  ('63101', 'Gastos financieros', 'deudora', 'gasto', false, false, 'BOB', true),
  ('63102', 'Diferencias de cambio y mantenimiento de valor (pérdida)', 'deudora', 'gasto', false, false, 'BOB', true),
  ('64101', 'Pérdidas, deterioros y ajustes', 'deudora', 'gasto', false, false, 'BOB', true),
  ('43', 'Otros ingresos', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('431', 'Otros ingresos', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('43101', 'Otros ingresos', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('1110101', 'Caja moneda nacional (M/N)', 'deudora', 'activo', true, false, 'BOB', true),
  ('1110102', 'Caja chica Administración', 'deudora', 'activo', true, false, 'BOB', true),
  ('1110104', 'Caja moneda extranjera (M/E)', 'deudora', 'activo', true, false, 'USD', true),
  ('1110301', 'Bancos y cooperativas M/N', 'deudora', 'activo', true, false, 'BOB', true),
  ('1110501', 'Efectivo y depósitos en tránsito', 'deudora', 'activo', true, false, 'BOB', true),
  ('1120101', 'Cuentas por cobrar socios M/N', 'deudora', 'activo', true, true, 'BOB', true),
  ('1120102', 'Cuentas por cobrar socios M/E', 'deudora', 'activo', true, true, 'USD', true),
  ('1120103', 'Nivelaciones de hojas reconocidas M/N', 'deudora', 'activo', true, true, 'BOB', false),
  ('1130101', 'Inventario de panters', 'deudora', 'activo', true, false, 'BOB', true),
  ('1130106', 'Otros materiales para venta', 'deudora', 'activo', true, false, 'BOB', true),
  ('1130201', 'Insumos y abarrotes para Canastón', 'deudora', 'activo', true, false, 'BOB', true),
  ('1230802', 'Equipos de computación', 'deudora', 'activo', true, false, 'BOB', true),
  ('1240106', 'Depreciación acumulada de equipos de computación', 'acreedora', 'activo', true, false, 'BOB', true),
  ('2110101', 'Proveedores M/N', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('2110103', 'Proveedores Canastón M/N', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('2120105', 'Préstamos por pagar M/E corto plazo', 'acreedora', 'pasivo', true, true, 'USD', true),
  ('2120203', 'Intereses de préstamos por pagar M/N', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('2130101', 'Sueldos y salarios por pagar', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('2130102', 'Beneficios sociales por pagar', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('2130201', 'Impuesto municipal a inmuebles por pagar', 'acreedora', 'pasivo', true, false, 'BOB', true),
  ('2140101', 'Ahorros de afiliados por devolver M/N', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('2140105', 'Fondos de terceros en custodia M/N', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('2150101', 'Hojas y frecuencias cobradas por anticipado', 'acreedora', 'pasivo', true, false, 'BOB', true),
  ('4110101', 'Venta de hojas de circulación semanal', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('4110102', 'Ingresos por nivelación de hojas', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('4210202', 'Ajuste por diferencia de cambio ganada al cierre', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('6110101', 'Sueldos personal administrativo', 'deudora', 'gasto', true, false, 'BOB', true),
  ('6110105', 'Indemnizaciones del personal', 'deudora', 'gasto', true, false, 'BOB', false),
  ('6111001', 'Impuesto municipal a inmuebles', 'deudora', 'gasto', true, false, 'BOB', true),
  ('6120101', 'Insumos y abarrotes Canastón entregados', 'deudora', 'gasto', true, false, 'BOB', true),
  ('6210104', 'Depreciación equipos de computación', 'deudora', 'gasto', true, false, 'BOB', true),
  ('6310101', 'Intereses pagados/devengados de préstamos', 'deudora', 'gasto', true, false, 'BOB', true),
  ('6310202', 'Ajuste por diferencia de cambio perdida al cierre', 'deudora', 'gasto', true, false, 'BOB', true),
  ('4310103', 'Sobrantes de arqueo/inventario reconocidos', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('6410101', 'Faltantes de caja reconocidos', 'deudora', 'gasto', true, false, 'BOB', true),
  ('6410102', 'Faltantes y mermas de inventario', 'deudora', 'gasto', true, false, 'BOB', true)) v (codigo, nombre, nat, clase, imp, aux, mon, activa)
order by p.org_id, length(v.codigo), v.codigo;
-- El rubro del plan modelo: todo en B (que no configura cajas ni bancos) y, en A, solo el efectivo en tránsito, que nunca se configura.
update app.cuenta set rubro_eeff = 'Disponibilidades'
where imputable and codigo like '111%' and (org_id = 'bbbbbbbb-0000-0000-0000-000000000001' or codigo = '1110501');

select public.guardar_centro_costo('ADM', 'Administración', '2025-01-01');
-- Tasa contable de hoy; ayer queda sin registrar a propósito.
select public.guardar_tipo_cambio(pg_temp.hoy(), 11, 'BCB', 'comunicado de prueba');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'RC', 'CB']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '1110101');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '1110104');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '1110301');
select public.marcar_cuenta_deuda('1120101', 'cobrar');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '1110102');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"2140101","importe":"total","persona":true}]');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"4110101","importe":"total"}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'lin'), date '2025-01-01');
select pg_temp.admb();
insert into ids select 'ajena', public.guardar_persona(null, 'S-001', 'Persona de B', '1', 'natural');
select pg_temp.adm();
create function pg_temp.p(p_k text) returns uuid language sql as $$ select v from ids where k = p_k $$;

create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table r (k text primary key, j jsonb);
grant all on r to authenticated;
-- Registrar como lo hace la RPC real: los triggers diferidos (cuadre) se fuerzan como en el COMMIT.
create function pg_temp.reg(p_k text, p_datos jsonb) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_asiento_manual(p_k, p_datos);
  perform pg_temp.flush();
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return v;
end $$;
create function pg_temp.id(p_k text) returns uuid language sql as $$ select (j ->> 'asiento_id')::uuid from r where k = p_k $$;
-- Una línea: cuenta, debe, haber y lo que haga falta.
create function pg_temp.l(p_cuenta text, p_debe numeric, p_haber numeric, p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('cuenta', p_cuenta, 'debe', p_debe, 'haber', p_haber)) || p_mas $$;
create function pg_temp.d(p_lineas jsonb, p_fecha date default null, p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('fecha', coalesce(p_fecha, pg_temp.hoy()), 'glosa', 'Prueba', 'respaldo', 'sin respaldo', 'lineas', p_lineas) || p_mas $$;
-- Dos líneas que no tocan nada reservado: inventario contra proveedor.
create function pg_temp.simple(p numeric default 10, p_fecha date default null) returns jsonb language sql as $$
  select pg_temp.d(jsonb_build_array(pg_temp.l('1130101', p, null), pg_temp.l('2130201', null, p)), p_fecha) $$;
create function pg_temp.intento(p_datos jsonb) returns text language plpgsql as $$
begin
  return pg_temp.err(format('select pg_temp.reg(%L, %L::jsonb)', 'x' || md5(p_datos::text), p_datos));
end $$;
-- Caja = mayor, también en dólares (importe_me con el signo del lado).
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum((case o.sentido when 'entrada' then o.total else -o.total end) * (case when o.revierte_a is null then 1 else -1 end)), 0)
     from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id
       and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(case when k.moneda = 'USD' then l.importe_me * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0)
     from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and s.ops <> s.mayor $$;
create function pg_temp.mayor(p_cuenta text) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_cuenta $$;
create function pg_temp.asientos() returns bigint language sql security definer as $$
  select count(*) from app.asiento_manual where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;

select pg_temp.con();

-- ============================================================ casos de la contadora (asientos_guia.csv)
create temp table guia (caso text, linea int, cuenta text, debe numeric, haber numeric);
insert into guia values
  ('ajuste_caja_usd_100', 1, '1110104', 100, null),
  ('ajuste_caja_usd_100', 2, '4210202', null, 100),
  ('ajuste_prestamo_usd_1000', 1, '6310202', 1000, null),
  ('ajuste_prestamo_usd_1000', 2, '2120105', null, 1000),
  ('ajuste_cxc_socio_usd_100', 1, '6310202', 100, null),
  ('ajuste_cxc_socio_usd_100', 2, '1120102', null, 100),
  ('reconocer_ingreso_anticipo_90', 1, '2150101', 90, null),
  ('reconocer_ingreso_anticipo_90', 2, '4110101', null, 90),
  ('nivelacion_3_hojas_cxc_270', 1, '1120103', 270, null),
  ('nivelacion_3_hojas_cxc_270', 2, '4110102', null, 270),
  ('compra_10_panters_credito_600', 1, '1130101', 600, null),
  ('compra_10_panters_credito_600', 2, '2110101', null, 600),
  ('canaston_comprado_credito_1000', 1, '1130201', 1000, null),
  ('canaston_comprado_credito_1000', 2, '2110103', null, 1000),
  ('entrega_canaston_costo_1000', 1, '6120101', 1000, null),
  ('entrega_canaston_costo_1000', 2, '1130201', null, 1000),
  ('impuesto_inmueble_devengado_100', 1, '6111001', 100, null),
  ('impuesto_inmueble_devengado_100', 2, '2130201', null, 100),
  ('faltante_stock_30', 1, '6410102', 30, null),
  ('faltante_stock_30', 2, '1130106', null, 30),
  ('interes_mensual_devengado_1800', 1, '6310101', 1800, null),
  ('interes_mensual_devengado_1800', 2, '2120203', null, 1800),
  ('devengar_sueldos_2000', 1, '6110101', 2000, null),
  ('devengar_sueldos_2000', 2, '2130101', null, 2000),
  ('adquirir_equipo_propio_1000', 1, '1230802', 1000, null),
  ('adquirir_equipo_propio_1000', 2, '2110101', null, 1000),
  ('depreciacion_mensual_20', 1, '6210104', 20, null),
  ('depreciacion_mensual_20', 2, '1240106', null, 20),
  ('provision_beneficio_100', 1, '6110105', 100, null),
  ('provision_beneficio_100', 2, '2130102', null, 100);
grant all on guia to authenticated;
-- Lo que la pantalla agrega a cada línea: fondo en ingresos y gastos, persona donde la cuenta la exige; en dólares, 0 dólares y la tasa del día.
create function pg_temp.caso(p_caso text) returns jsonb language sql security definer as $$
  select pg_temp.d(jsonb_agg(pg_temp.l(g.cuenta, g.debe, g.haber,
    jsonb_strip_nulls(jsonb_build_object(
      'fondo', case when c.clase in ('ingreso', 'gasto') then 'ADM' end,
      'persona_id', case when c.requiere_auxiliar then pg_temp.p('juan') end,
      'importe_me', case when c.moneda = 'USD' then 0 end,
      'tc', case when c.moneda = 'USD' then 11 end))) order by g.linea), null, jsonb_build_object('glosa', g.caso))
  from guia g join app.cuenta c on c.codigo = g.cuenta and c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
  where g.caso = p_caso group by g.caso $$;

-- 1120103 y 6110105 vienen inactivas en el plan modelo: se rechazan hasta activarlas.
select matches(pg_temp.intento(pg_temp.caso('nivelacion_3_hojas_cxc_270')), '^P0001: la cuenta 1120103 está inactiva', 'una cuenta inactiva no recibe asientos');
select pg_temp.adm();
select public.cambiar_estado_cuenta(c.id, true, 'la usa la guía') from app.cuenta c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo in ('1120103', '6110105');
select pg_temp.con();

select is(pg_temp.intento(pg_temp.caso(c)), 'ok', 'guía: ' || c)
from (select distinct caso as c from guia where caso <> 'ajuste_caja_usd_100' order by 1) x;
-- Asientos extraordinarios (28-dic-2026): la caja, el banco, las deudas y el ahorro ya se aceptan (docs/plan-asiento-manual.md; prueba 223).
-- Aquí se prueban y se deshacen: lo que queda registrado y las cuadraturas de abajo siguen siendo los de los asientos corrientes.
create function pg_temp.probar(p jsonb) returns text language plpgsql as $$
declare v text;
begin
  v := pg_temp.intento(p);
  raise exception using errcode = 'ZZ999', message = v;
exception when sqlstate 'ZZ999' then return sqlerrm;
end $$;
select is(pg_temp.probar(pg_temp.caso('ajuste_caja_usd_100')), 'ok', 'guía: reexpresar la caja en dólares se acepta, como extraordinario');
select is(pg_temp.asientos(), 14::bigint, 'quedaron los otros 14 asientos de la guía');
select is(pg_temp.mayor('1110104'), 0::numeric, 'la caja en dólares no se movió');
select is(pg_temp.cuadre(), '', 'caja = mayor después de los casos de la guía');
-- El cierre del día toma «cierre» y después el plan: registrar los toma en el mismo orden. Se mira el código porque en esta transacción la
-- preparación ya retiene ese candado; la espera real la prueba concurrencia_asientos.sh (g).
select ok(strpos(prosrc, $$'cierre:'$$) between 1 and strpos(prosrc, $$'plan_cuentas:'$$), 'registrar toma el candado del cierre del día antes que el del plan')
from pg_proc where oid = 'public.registrar_asiento_manual(text,jsonb)'::regprocedure;

-- ============================================================ tipo de cambio: el registrado del día, no uno escrito a mano
create function pg_temp.usd(p_tc numeric, p_fecha date default null) returns jsonb language sql as $$
  select pg_temp.d(jsonb_build_array(pg_temp.l('6310202', 10 * p_tc, null, '{"fondo":"ADM"}'),
    pg_temp.l('2120105', null, 10 * p_tc, jsonb_build_object('importe_me', 10, 'tc', p_tc, 'persona_id', pg_temp.p('juan')))), p_fecha) $$;
select matches(pg_temp.intento(pg_temp.usd(12)), '^P0001: línea 2: el tipo de cambio registrado del .* es 11: el asiento lleva ese', 'otra tasa: rechaza');
select matches(pg_temp.intento(pg_temp.usd(11, pg_temp.hoy() - 1)), '^P0001: Falta el tipo de cambio del', 'sin tasa registrada ese día: rechaza');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null),
  pg_temp.l('2120105', null, 10, jsonb_build_object('persona_id', pg_temp.p('juan')))))), '^P0001: línea 2: el tipo de cambio registrado', 'línea en dólares sin tasa: rechaza');

-- ============================================================ lo que un asiento manual no toca
select is(pg_temp.probar(pg_temp.d(jsonb_build_array(pg_temp.l('1110101', 10, null), pg_temp.l('2130201', null, 10)))),
  'ok', 'caja en Bs: extraordinario');
select is(pg_temp.probar(pg_temp.d(jsonb_build_array(pg_temp.l('2130201', 10, null), pg_temp.l('1110301', null, 10)))),
  'ok', 'banco: extraordinario');
select is(pg_temp.probar(pg_temp.d(jsonb_build_array(pg_temp.l('1110104', 110, null, '{"importe_me":10,"tc":11}'),
  pg_temp.l('4210202', null, 110, '{"fondo":"ADM"}')))), 'ok', 'caja en dólares moviendo dólares: extraordinario');
select is(pg_temp.probar(pg_temp.d(jsonb_build_array(pg_temp.l('1120101', 10, null, jsonb_build_object('persona_id', pg_temp.p('juan'))), pg_temp.l('2130201', null, 10)))),
  'ok', 'cuenta de deudas: extraordinario, sin deuda');
select is(pg_temp.probar(pg_temp.d(jsonb_build_array(pg_temp.l('2130201', 10, null), pg_temp.l('2140101', null, 10, jsonb_build_object('persona_id', pg_temp.p('juan')))))),
  'ok', 'el ahorro de un socio: extraordinario');
select is(pg_temp.asientos(), 14::bigint, 'las pruebas deshechas no dejaron asientos');
-- La regla de ahorro no puede apropiarse de una cuenta que ya tiene asientos manuales.
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"2130201","importe":"total","persona":true}]')$$),
  '^P0001: la cuenta 2130201 ya tiene asientos manuales', 'cuenta marcada después: ahorro');
select matches(pg_temp.err($$select public.guardar_caja('OT', 'Otra', 'ingresos', 'BOB', '1130101')$$), '^P0001: .*(líneas|asientos)', 'cuenta marcada después: caja');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN2', 'x', 'x', '1', 'BOB', '1130101')$$), '^P0001: ', 'cuenta marcada después: banco');
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('1130101', 'cobrar')$$), '^P0001: .*ya tiene líneas', 'cuenta marcada después: deuda');
-- Un concepto que pasa a ser de ahorro con una regla sobre una cuenta con asientos manuales.
select public.guardar_concepto('GAR', 'Fondo de terceros', 'pasivo_tercero', 'RC', null, false, true);
select public.guardar_regla('GAR', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"2130201","importe":"total"}]');
select matches(pg_temp.err($$select public.guardar_concepto('GAR', 'Fondo de terceros', 'ahorro', 'RC', null, true, true)$$),
  '^P0001: la cuenta 2130201 ya tiene asientos manuales', 'ni por cambio de naturaleza del concepto');
-- Con el cierre del día, app.bloquear_plan_compartido toma antes su candado, y este trigger corre con el concepto ya bloqueado: no pasa por ahí.
create temp table orig as select pg_get_functiondef('app.bloquear_plan_compartido(uuid)'::regprocedure) as d;
create or replace function app.bloquear_plan_compartido(p_org uuid) returns void language plpgsql as $f$
begin raise exception 'pasó por bloquear_plan_compartido'; end $f$;
select matches(pg_temp.err($$update app.concepto set naturaleza = 'ahorro' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'GAR'$$),
  '^P0001: la cuenta 2130201 ya tiene asientos manuales', 'el trigger del ahorro toma solo el candado del plan');
do $$ begin execute (select d from orig); end $$;
select public.guardar_concepto('GAR2', 'Fondo en custodia', 'pasivo_tercero', 'RC', null, false, true);
select public.guardar_regla('GAR2', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"2140105","importe":"total","persona":true}]');
select pg_temp.con();
select lives_ok($$select pg_temp.reg('custodia', pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 4, null),
  pg_temp.l('2140105', null, 4, jsonb_build_object('persona_id', pg_temp.p('juan'))))))$$, 'un asiento en la custodia');
select matches(pg_temp.err($$update app.concepto set naturaleza = 'ahorro' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'GAR2'$$),
  '^P0001: la cuenta 2140105 ya tiene asientos manuales', 'con el asiento vivo no pasa a ser del ahorro');
select public.anular_asiento_manual(pg_temp.id('custodia'), 'cuenta equivocada');
select pg_temp.flush();
select lives_ok($$update app.concepto set naturaleza = 'ahorro' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'GAR2'$$,
  'anulado el asiento, sí puede ser la del ahorro');
select pg_temp.con();

-- Por prefijo: también lo que cuelga de una cuenta reservada y sus agrupadoras.
reset role;
select is(app.cuenta_reservada('aaaaaaaa-0000-0000-0000-000000000001', c), e, 'reservada ' || c || ' = ' || coalesce(e, 'libre'))
from (values ('1110101', 'caja'), ('11101', 'caja'), ('111', 'caja'), ('1', 'caja'), ('1120101', 'deuda'), ('11201', 'deuda'),
             ('1110102', 'caja'), ('1110501', 'caja'), ('2140101', 'ahorro'), ('21401', 'ahorro'), ('1120102', null), ('2150101', null), ('2130201', null)) v (c, e);

-- ============================================================ forma del asiento
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null), pg_temp.l('2130201', null, 9)))),
  '^P0001: el asiento \d+ no balancea', 'descuadrado: no se guarda');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null)))), '^P0001: el asiento lleva de 2 a 100 líneas', 'una línea: rechaza');
select matches(pg_temp.intento(pg_temp.d('[]'::jsonb)), '^P0001: el asiento lleva de 2 a 100', 'sin líneas: rechaza');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, 10), pg_temp.l('2130201', null, 10)))),
  '^P0001: línea 1: lleva Debe o Haber', 'un solo lado por línea');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10.001, null), pg_temp.l('2130201', null, 10.001)))),
  '^P0001: debe admite como máximo 2 decimales', 'dos decimales');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('6410102', 10, null), pg_temp.l('2130201', null, 10)))),
  '^P0001: línea 1: la cuenta 6410102 es de ingreso o gasto: exige fondo', 'gasto sin fondo');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null, '{"fondo":"ADM"}'), pg_temp.l('2130201', null, 10)))),
  '^P0001: línea 1: la cuenta 1130101 no es de ingreso ni gasto', 'activo con fondo');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null), pg_temp.l('2130101', null, 10)))),
  '^P0001: la cuenta 2130101 exige persona', 'cuenta con auxiliar sin persona');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null, jsonb_build_object('persona_id', pg_temp.p('juan'))), pg_temp.l('2130201', null, 10)))),
  '^P0001: línea 1: la cuenta 1130101 no lleva persona', 'persona donde no toca');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null), pg_temp.l('2130101', null, 10, jsonb_build_object('persona_id', pg_temp.p('ajena')))))),
  '^P0002: persona no encontrada', 'persona de otra organización');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('21302', 10, null), pg_temp.l('2130201', null, 10)))),
  'no es imputable', 'cuenta agrupadora');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('999', 10, null), pg_temp.l('2130201', null, 10)))),
  '^P0002: línea 1: cuenta 999 no encontrada', 'cuenta que no existe');
select matches(pg_temp.intento(pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 10, null, '{"obligacion_id":"00000000-0000-0000-0000-000000000000"}'), pg_temp.l('2130201', null, 10)))),
  '^P0001: clave desconocida obligacion_id', 'no se indica una deuda');
select matches(pg_temp.intento(pg_temp.simple() || '{"tipo":"apertura"}'), '^P0001: clave desconocida tipo', 'ni el tipo: siempre es ajuste');
select matches(pg_temp.intento(pg_temp.simple() || '{"glosa":"  "}'), '^P0001: el campo glosa es obligatorio', 'sin glosa');
select matches(pg_temp.intento(pg_temp.simple() - 'respaldo'), '^P0001: el campo respaldo es obligatorio', 'sin respaldo');
select matches(pg_temp.intento(pg_temp.simple() - 'fecha'), '^P0001: la fecha es obligatoria', 'sin fecha');

-- ============================================================ fecha y periodo
select matches(pg_temp.intento(pg_temp.simple(10, pg_temp.hoy() + 1)), '^P0001: la fecha .* es futura', 'sin fecha futura');
-- Un asiento de un mes que después se cierra: repetirlo sigue respondiendo.
select lives_ok($$select pg_temp.reg('mayo', pg_temp.simple(7, '2025-05-10'))$$, 'un asiento de un mes abierto y pasado');
select pg_temp.adm();
select public.cambiar_estado_periodo(id, 'en_revision') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio in ('2025-03-01', '2025-04-01', '2025-05-01');
select public.cambiar_estado_periodo(id, 'cerrado') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio in ('2025-03-01', '2025-05-01');
select pg_temp.con();
select matches(pg_temp.intento(pg_temp.simple(10, '2025-03-10')), '^P0001: el periodo de la fecha .* está cerrado', 'mes cerrado');
select matches(pg_temp.intento(pg_temp.simple(10, '2025-04-10')), '^P0001: el periodo de la fecha .* está en_revision', 'mes en revisión');

-- ============================================================ clave de reintento
select is(pg_temp.reg('mayo', pg_temp.simple(7, '2025-05-10')) ->> 'asiento_id', pg_temp.id('mayo')::text,
  'la misma clave y los mismos datos devuelven el mismo asiento, aunque el mes ya esté cerrado');
select matches(pg_temp.err($$select pg_temp.reg('mayo', pg_temp.simple(8, '2025-05-10'))$$), '^P0001: la clave mayo ya se usó con otros datos', 'misma clave, otros datos');
select pg_temp.con2();
select matches(pg_temp.err($$select pg_temp.reg('mayo', pg_temp.simple(7, '2025-05-10'))$$), '^P0001: la clave mayo ya se usó', 'la clave de otro usuario no sirve');
select is(public.asiento_manual_por_clave('mayo'), null, 'ni se consulta');
select pg_temp.con();
select is(public.asiento_manual_por_clave('mayo') ->> 'asiento_id', pg_temp.id('mayo')::text, '«¿quedó registrado?»: sí');
select is(public.asiento_manual_por_clave('nunca'), null, '«¿quedó registrado?»: no');
select is(pg_temp.asientos(), 16::bigint, 'repetir no crea otro asiento');

-- ============================================================ roles
select pg_temp.adm();
select lives_ok($$select pg_temp.reg('r1', pg_temp.simple())$$, 'ADM registra');
select is(public.asiento_manual_por_clave('r1') ->> 'asiento_id', pg_temp.id('r1')::text, 'ADM consulta su clave');
select ok(jsonb_array_length(public.asiento_manual_opciones() -> 'cuentas') > 0 and public.asientos_manuales() @> jsonb_build_array(jsonb_build_object('id', pg_temp.id('r1'))),
  'ADM ve las cuentas y la lista');
select pg_temp.aux();
select matches(pg_temp.err($$select public.registrar_asiento_manual('r2', pg_temp.simple())$$), '^42501: ', 'AUX no registra');
select matches(pg_temp.err($$select public.asientos_manuales()$$), '^42501: ', 'AUX no consulta');
select matches(pg_temp.err($$select public.asiento_manual_opciones()$$), '^42501: ', 'AUX no ve las cuentas');
select matches(pg_temp.err($$select public.asiento_manual_por_clave('mayo')$$), '^42501: ', 'AUX no pregunta por una clave');
select matches(pg_temp.err(format($$select public.anular_asiento_manual(%L, 'motivo largo')$$, pg_temp.id('mayo'))), '^42501: ', 'AUX no anula');
select is(has_function_privilege('anon', f, 'execute'), false, 'anon no ejecuta ' || f)
from unnest(array['public.registrar_asiento_manual(text,jsonb)', 'public.anular_asiento_manual(uuid,text)', 'public.asientos_manuales(date)',
                  'public.asiento_manual_opciones()', 'public.asiento_manual_por_clave(text)']) f;
grant execute on function pg_temp.aux(), pg_temp.con(), pg_temp.conb(), pg_temp.como(text) to authenticated;
set local role authenticated;
select pg_temp.aux();
select is((select count(*) from app.asiento_manual), 0::bigint, 'RLS: AUX no lee la tabla');
select pg_temp.conb();
select is((select count(*) from app.asiento_manual), 0::bigint, 'RLS: ni CON de otra organización');
select pg_temp.con();
select is((select count(*) from app.asiento_manual), 17::bigint, 'RLS: CON lee los suyos');
select throws_ok($$insert into app.asiento_manual select * from app.asiento_manual$$, '42501', null, 'y no escribe');
reset role;
select throws_ok($$update app.asiento_manual set respaldo = 'otro'$$, null, null, 'no se edita');
select throws_ok($$delete from app.asiento_manual$$, null, null, 'ni se borra');

-- ============================================================ opciones del formulario
select pg_temp.con();
select is((select string_agg(concat_ws(':', x ->> 'codigo', x ->> 'reservada'), ' ' order by x ->> 'codigo') from jsonb_array_elements(public.asiento_manual_opciones() -> 'cuentas') x
           where x ->> 'codigo' in ('1110101', '1110104', '1110301', '1120101', '1130101')),
  '1110101:caja 1110104:caja 1110301:banco 1120101:deuda 1130101', 'ofrece caja (también en dólares), banco y deudas, marcadas');

-- Sin cajas ni bancos dados de alta (organización B), el rubro «Disponibilidades» basta para marcarlas.
select pg_temp.conb();
select is((select string_agg(concat_ws(':', x ->> 'codigo', x ->> 'reservada'), ' ' order by x ->> 'codigo') from jsonb_array_elements(public.asiento_manual_opciones() -> 'cuentas') x
           where x ->> 'codigo' in ('1110101', '1110104', '1110301', '1110501', '1130101')),
  '1110101:sin_alta 1110104:sin_alta 1110301:sin_alta 1110501:sin_alta 1130101', 'sin configurar: caja, banco y tránsito salen marcados como sin alta');
select is(pg_temp.probar(pg_temp.d(jsonb_build_array(pg_temp.l(c, 1, null), pg_temp.l('2130201', null, 1)))),
  'ok', 'sin configurar: se registra en ' || c || ', como extraordinario')
from unnest(array['1110301', '1110501']) c;

-- ============================================================ anular
select pg_temp.con();
select lives_ok($$select pg_temp.reg('hoy', pg_temp.simple(20))$$, 'un asiento de hoy');
select lives_ok($$select pg_temp.reg('ayer', pg_temp.simple(30, pg_temp.hoy() - 1))$$, 'uno de ayer');
select matches(pg_temp.err(format($$select public.anular_asiento_manual(%L, 'no')$$, pg_temp.id('hoy'))), '^P0001: el motivo debe explicar', 'motivo corto');
select lives_ok(format($$select public.anular_asiento_manual(%L, 'error de carga')$$, pg_temp.id('ayer')), 'CON anula también el de ayer');
select pg_temp.conb();
select matches(pg_temp.err(format($$select public.anular_asiento_manual(%L, 'error de carga')$$, pg_temp.id('hoy'))), '^P0002: ', 'otra organización no anula');
select is(public.asientos_manuales(), '[]'::jsonb, 'ni ve los asientos');
select matches(pg_temp.err($$select public.registrar_asiento_manual('b', pg_temp.d(jsonb_build_array(pg_temp.l('1130101', 1, null), pg_temp.l('2130101', null, 1, jsonb_build_object('persona_id', pg_temp.p('juan'))))))$$),
  '^P0002: ', 'ni usa las personas de A');
select pg_temp.con();
select is(public.anular_asiento_manual(pg_temp.id('hoy'), 'error de carga') ->> 'fecha', pg_temp.hoy()::text, 'CON anula el de hoy, con fecha de hoy');
select pg_temp.flush();
select matches(pg_temp.err(format($$select public.anular_asiento_manual(%L, 'otra vez')$$, pg_temp.id('hoy'))), '^P0001: el asiento \d+ ya fue revertido', 'doble anulación');
select is(public.asiento_manual_por_clave('hoy') ->> 'anulado', 'true', 'la consulta por clave lo dice anulado');
select pg_temp.adm();
select matches(pg_temp.err(format($$select public.anular_asiento_manual(%L, 'error de carga')$$, pg_temp.id('ayer'))), '^P0001: el asiento \d+ ya fue revertido', 'ADM tampoco anula dos veces');
select pg_temp.flush();
select is((select count(*) from app.asiento a join app.asiento r on r.revierte_a = a.id where a.id in (pg_temp.id('hoy'), pg_temp.id('ayer'))), 2::bigint, 'cada uno con su asiento inverso');
select matches(pg_temp.err(format($$select public.anular_asiento_manual(%L, 'error de carga')$$,
  (select r.id from app.asiento r where r.revierte_a = pg_temp.id('ayer')))), '^P0002: asiento manual no encontrado', 'la anulación no se anula');
select is((select x -> 'anulacion' ->> 'glosa' from jsonb_array_elements(public.asientos_manuales()) x where x ->> 'id' = pg_temp.id('hoy')::text),
  'Anulación: error de carga', 'la lista muestra la anulación y su motivo');
-- Con el mes de hoy sin abrir no se anula (la anulación lleva fecha de hoy).
select public.cambiar_estado_periodo(id, 'en_revision') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
select matches(pg_temp.err(format($$select public.anular_asiento_manual(%L, 'error de carga')$$, pg_temp.id('mayo'))),
  '^P0001: el periodo de la fecha .* está en_revision', 'sin mes abierto no se anula');
select public.cambiar_estado_periodo(id, 'abierto') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;

-- ============================================================ caja = mayor y ahorro = auxiliar, con dinero de verdad
select pg_temp.con();
select lives_ok($$select public.registrar_ahorro('dep-1', jsonb_build_object('persona_id', pg_temp.p('juan'), 'importe', 25, 'moneda', 'BOB'))$$, 'un depósito de ahorro');
select pg_temp.flush();
select is(pg_temp.mayor('2140101'), -25::numeric, 'el mayor del ahorro lleva solo el depósito');
select is((select saldo from public.ahorro_de_persona(pg_temp.p('juan')) where moneda = 'BOB'), 25::numeric, 'ahorro = auxiliar del socio');
select is(pg_temp.cuadre(), '', 'caja = mayor al final');

-- ============================================================ cierre de mes (la pantalla usa periodos_cierre y cambiar_estado_periodo)
create function pg_temp.mes(p jsonb, p_fecha date default null) returns jsonb language sql as $$
  select x from jsonb_array_elements(p -> 'periodos') x
  where coalesce(p_fecha, pg_temp.hoy()) between (x ->> 'fecha_inicio')::date and (x ->> 'fecha_fin')::date $$;
select is(pg_temp.mes(public.periodos_cierre()) ->> 'pendientes', '0', 'el mes de hoy sin nada pendiente');
select is(jsonb_array_length(public.periodos_cierre(2025) -> 'periodos'), 12, 'los doce meses de la gestión pedida');
select is(pg_temp.mes(public.periodos_cierre(2025), '2025-03-15') ->> 'estado', 'cerrado', 'con su estado');
select pg_temp.adm();
select public.guardar_concepto('SINR', 'Sin regla', 'ingreso_libre', 'HR', null, false, true);
select app.registrar_operacion('{"idempotency_key":"pend-1","sentido":"entrada","caja":"ING","lineas":[{"concepto":"SINR","importe":5}]}'::jsonb);
select pg_temp.con();
select is(pg_temp.mes(public.periodos_cierre()) ->> 'pendientes', '1', 'una operación sin asiento se ve en su mes');
select public.cambiar_estado_periodo((pg_temp.mes(public.periodos_cierre()) ->> 'id')::uuid, 'en_revision');
select matches(pg_temp.err($$select public.cambiar_estado_periodo((pg_temp.mes(public.periodos_cierre()) ->> 'id')::uuid, 'cerrado')$$),
  '^P0001: el periodo tiene operaciones pendientes', 'y la base no deja cerrarlo');
select pg_temp.aux();
select matches(pg_temp.err($$select public.periodos_cierre()$$), '^42501: ', 'AUX no ve el cierre');
select pg_temp.conb();
select is(pg_temp.mes(public.periodos_cierre()) ->> 'pendientes', '0', 'otra organización no ve las pendientes de A');
select is(has_function_privilege('anon', 'public.periodos_cierre(int)', 'execute'), false, 'anon no ejecuta periodos_cierre');

-- Los meses anteriores sin cerrar, para avisar al cerrar (marzo y mayo de 2025 están cerrados; enero, febrero y abril no).
select pg_temp.con();
select is((select (x ->> 'sin_cerrar_antes') || ' desde ' || (x ->> 'sin_cerrar_desde') from pg_temp.mes(public.periodos_cierre(2025), '2025-06-15') x),
  '3 desde 2025-01-01', 'cuántos meses anteriores siguen sin cerrar');
-- Un mes que no empezó no se manda a revisión ni se cierra.
create temp table futuro as select id from app.periodo
  where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio > pg_temp.hoy() order by fecha_inicio limit 1;
select matches(pg_temp.err(format($$select public.cambiar_estado_periodo(%L, 'en_revision')$$, (select id from futuro))),
  '^P0001: Ese mes todavía no empezó', 'un mes futuro no pasa a revisión');
select matches(pg_temp.err(format($$update app.periodo set estado = 'cerrado' where id = %L$$, (select id from futuro))),
  '^P0001: Ese mes todavía no empezó', 'ni se cierra');
-- La gestión de hoy sale en la lista aunque no esté abierta (un 1 de enero hay que poder llegar a diciembre).
insert into auth.users (id, email) values ('c0000000-0000-0000-0000-00000000000a', 'adm-c@test.local');
insert into app.org (id, nombre) values ('cccccccc-0000-0000-0000-000000000001', 'Org C');
insert into app.usuario_rol (org_id, user_id, rol) values ('cccccccc-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'ADM');
select pg_temp.como('c0000000-0000-0000-0000-00000000000a');
select public.abrir_gestion(2020);
select is(public.periodos_cierre() -> 'anios', jsonb_build_array(2020, extract(year from pg_temp.hoy())::int), 'los años: las gestiones abiertas y la de hoy');
select is(public.periodos_cierre() -> 'periodos', '[]'::jsonb, 'la de hoy sin abrir: sin meses');

-- ============================================================ con el cierre del día (organización B)
-- El asiento manual no toca caja ni banco: se permite en un día en precierre o cerrado, con el mes abierto. El mes, en cambio, no se pasa a
-- revisión ni se cierra con un día en precierre: ese día ya no se podría cerrar.
create function pg_temp.fin_mes() returns date language sql as $$ select date_trunc('month', pg_temp.hoy())::date - 1 $$;
create function pg_temp.periodo_b(p_fecha date) returns uuid language sql security definer as $$
  select id from app.periodo where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and p_fecha between fecha_inicio and fecha_fin $$;
create function pg_temp.estado_b(p_fecha date, p_estado text) returns text language sql as $$
  select pg_temp.err(format('select public.cambiar_estado_periodo(%L, %L)', pg_temp.periodo_b(p_fecha), p_estado)) $$;
create function pg_temp.pre_b() returns uuid language sql security definer as $$ select (app.precierre_vigente('bbbbbbbb-0000-0000-0000-000000000001')).id $$;
create function pg_temp.ajuste_b() returns jsonb language sql as $$
  select pg_temp.d(jsonb_build_array(pg_temp.l('6410101', 3, null, '{"fondo":"ADM"}'), pg_temp.l('4310103', null, 3, '{"fondo":"ADM"}'))) $$;
create function pg_temp.cobro_b(p_k text, p_importe numeric, p_fecha date) returns void language sql as $$
  select app.registrar_operacion(jsonb_build_object('idempotency_key', p_k, 'sentido', 'entrada', 'caja', 'ING', 'fecha', p_fecha,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', p_importe)))) $$;

select pg_temp.admb();
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'CB']) s;
select public.guardar_centro_costo('ADM', 'Administración', '2025-01-01');
select public.guardar_caja('ING', 'Caja B', 'ingresos', 'BOB', '1110101');
select public.guardar_cuenta_bancaria('BN1', 'Banco B', 'Banco', '9-9', 'BOB', '1110301');
select public.fijar_destino_cierre('ING', 'BN1');
-- Estos cierres usan el día real: sin saltar el fin de semana, el pase es siempre del día siguiente.
select public.guardar_fecha_pase(false);
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"4110101","importe":"total"}]');
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'CB', null, false, true);
select public.guardar_regla('TRASP', 'salida', null, '2025-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select pg_temp.cobro_b('b-ant', 40, pg_temp.fin_mes());
select pg_temp.flush();

-- Precierre del último día del mes anterior: su pase a banco lleva fecha del 1.
select pg_temp.conb();
select lives_ok($$select public.precierre_dia('pb-ant', pg_temp.fin_mes())$$, 'precierre del último día del mes anterior');
select matches(pg_temp.estado_b(pg_temp.fin_mes(), 'en_revision'),
  '^P0001: No se puede pasar a revisión ni cerrar este mes: el día ' || to_char(pg_temp.fin_mes(), 'DD/MM/YYYY') || ' está en precierre\. Primero cierra ese día o reábrelo',
  'ni el mes de ese día');
select matches(pg_temp.estado_b(pg_temp.hoy(), 'en_revision'),
  'está en precierre y al cerrarlo el efectivo pasa a banco con fecha ' || to_char(pg_temp.fin_mes() + 1, 'DD/MM/YYYY') || ', de este mes',
  'ni el mes de su pase a banco');
select is(pg_temp.estado_b('2025-02-15', 'en_revision'), 'ok', 'otro mes sí');
select public.reabrir_dia('rb', pg_temp.pre_b(), 'prueba del mes');

-- Precierre de hoy.
select pg_temp.admb();
select pg_temp.cobro_b('b-hoy', 100, pg_temp.hoy());
select pg_temp.flush();
select pg_temp.conb();
select public.precierre_dia('pb-hoy', pg_temp.hoy());
select lives_ok($$select pg_temp.reg('b-pre', pg_temp.ajuste_b())$$, 'con el día en precierre, el asiento manual entra (también contra las cuentas del arqueo)');
select matches(pg_temp.estado_b(pg_temp.hoy(), 'en_revision'), 'el día ' || to_char(pg_temp.hoy(), 'DD/MM/YYYY') || ' está en precierre\.', 'el mes de hoy, con precierre, no pasa a revisión');
-- Falta 1 Bs: se ajusta contra 6410101, con los asientos manuales en esas cuentas, y el día se cierra.
select public.registrar_conteo('cb', (select id from app.caja where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo = 'ING'), '{"1": 139}', 'Falta un billete');
create temp table cb as select id from app.arqueo_conteo where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and clave = 'cb';
grant select on cb to authenticated;
select public.preparar_ajuste('aj-b', (select id from cb), 'Billete faltante', 'Acta ficticia');
select pg_temp.admb();
select lives_ok($$select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = (select id from cb)))$$, 'el ajuste del arqueo se autoriza');
select pg_temp.flush();
select pg_temp.conb();
select public.cerrar_arqueo((select id from cb), 'Faltante en investigación');
create temp table pases as select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', pg_temp.hoy() + 1)), '{}') as p
  from app.cierre_cajas('bbbbbbbb-0000-0000-0000-000000000001', pg_temp.hoy(), pg_temp.pre_b()) x where x.importe > 0;
select lives_ok($$select public.cerrar_dia('cb-dia', pg_temp.pre_b(), (select p from pases)), pg_temp.flush()$$, 'el día se cierra con su pase a banco');
select lives_ok($$select pg_temp.reg('b-cerrado', pg_temp.ajuste_b())$$, 'con el día cerrado y el mes abierto, el asiento manual entra');
select lives_ok($$select public.anular_asiento_manual(pg_temp.id('b-cerrado'), 'prueba de anulación'), pg_temp.flush()$$, 'y se anula');
-- Cerrado el día, el mes se cierra (la fecha del pase cae en el mes siguiente solo si hoy es fin de mes, y ya no hay precierre).
select is(pg_temp.estado_b(pg_temp.hoy(), 'en_revision') || ' ' || pg_temp.estado_b(pg_temp.hoy(), 'cerrado'), 'ok ok', 'con el día cerrado, el mes se cierra');

select * from finish();
rollback;
