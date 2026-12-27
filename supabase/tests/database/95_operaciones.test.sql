begin;
select plan(396);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;

-- Org B: gestiones 2024 y 2025 (el primer plan y las fechas anteriores a él).
select pg_temp.admb();
select public.abrir_gestion(2024);
select public.abrir_gestion(2025);
-- Org A: gestión 2025.
select pg_temp.adm();
select public.abrir_gestion(2025);

-- Plan v0 de A, activo desde 2025-01-01.
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Caja ingresos USD', 'deudora', 'activo', true, false, 'USD'),
  ('14', 'Inventario', 'deudora', 'activo', true, false, 'BOB'),
  ('15', 'Caja ahorro USD', 'deudora', 'activo', true, false, 'USD'),
  ('16', 'Caja USD inactiva', 'deudora', 'activo', true, false, 'USD'),
  ('17', 'Cuenta en Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('19', 'Caja ahorro Bs 2', 'deudora', 'activo', true, false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('22', 'Retención IT', 'acreedora', 'pasivo', true, false, 'BOB'),
  ('23', 'Retención IUE', 'acreedora', 'pasivo', true, false, 'BOB'),
  ('24', 'Retención inactiva', 'acreedora', 'pasivo', true, false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('42', 'Ingreso material', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('43', 'Ingreso en USD', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('44', 'Ingreso hojas v2', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('51', 'Gasto', 'deudora', 'gasto', true, false, 'BOB'),
  ('52', 'Costo de ventas', 'deudora', 'gasto', true, false, 'BOB'),
  ('53', 'Diferencia de cambio', 'deudora', 'gasto', true, false, 'BOB'),
  ('54', 'Gasto en USD', 'deudora', 'gasto', true, false, 'USD')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
update app.cuenta set activa = false where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo in ('16', '24');
insert into app.centro_costo (org_id, codigo, nombre, vigente_desde, vigente_hasta) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'F1', 'Fondo 1', '2025-01-01', null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'F2', 'Fondo 2 (cerrado)', '2025-01-01', '2025-01-31');
insert into app.persona (org_id, codigo, nombre, tipo) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'P1', 'Persona 1', 'natural'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'P2', 'Persona 2', 'natural'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'PB', 'Persona B', 'natural');
insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'V1', 'hoja_ruta');

-- Catálogos de A con las RPC reales.
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'MV', 'EG', 'CB']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_caja('AH2', 'Caja ahorro Bs 2', 'ahorro', 'BOB', '19');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_libre', 'HR', 'F1', false, true);
select public.guardar_concepto('AHORRO', 'Ahorro del afiliado', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('MATERIAL', 'Venta de material', 'material', 'MV', null, false, true);
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('CAMBIO', 'Cambio de moneda', 'traspaso', 'CB', null, false, true);
select public.guardar_concepto('SINREGLA', 'Sin regla', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('SINREGLA2', 'Sin regla 2', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('APARTE', 'De otra serie', 'ingreso_libre', 'MV', null, false, true);
select public.guardar_concepto('INACTIVO', 'Concepto inactivo', 'ingreso_libre', 'HR', null, false, false);
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondo":true}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('MATERIAL', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"},
    {"lado":"debe","cuenta":"52","importe":"costo"},{"lado":"haber","cuenta":"14","importe":"costo"}]');
select public.guardar_regla('EGRESO', 'salida', null, '2025-01-01',
  '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"neto"},{"lado":"haber","importe":"retencion"}]');
select public.guardar_regla('CAMBIO', 'salida', null, '2025-01-01',
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"},
    {"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');
-- Reglas mal armadas y conceptos de las pruebas de revisión (CTB-02b).
select public.guardar_concepto(c, c, n, s, null, false, true)
from (values ('CSER', 'ingreso_libre', 'HR'), ('CONT', 'ingreso_libre', 'HR'), ('CONT2', 'ingreso_libre', 'HR'), ('DESVIO', 'ingreso_libre', 'HR'),
  ('DESVIO2', 'ingreso_libre', 'HR'), ('DESVIO3', 'ingreso_libre', 'HR'), ('RES', 'ingreso_libre', 'HR'),
  ('EGSINRET', 'egreso', 'EG'), ('EGUSD', 'egreso', 'EG'), ('CAMBIO2', 'traspaso', 'CB')) v (c, n, s);
select public.guardar_regla(c, sent, null, '2025-01-01', l::jsonb)
from (values
  ('CSER', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]'),
  ('DESVIO', 'entrada', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]'),
  ('DESVIO2', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]'),
  ('DESVIO3', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"},{"lado":"debe","cuenta":"12","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]'),
  ('RES', 'entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"},{"lado":"debe","cuenta":"52","importe":"costo"}]'),
  ('EGSINRET', 'salida', '[{"lado":"debe","cuenta":"51","importe":"neto"},{"lado":"haber","caja":"origen","importe":"neto"}]'),
  ('EGUSD', 'salida', '[{"lado":"debe","cuenta":"54","importe":"total"},{"lado":"haber","caja":"origen","importe":"neto"},{"lado":"haber","importe":"retencion"}]'),
  ('CAMBIO2', 'salida', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]')) v (c, sent, l);

-- ids y utilidades
create temp table op (k text primary key, id uuid);
create temp sequence sq start 90000;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
-- registrar_operacion + flush (el COMMIT diferido corre aquí). La clave de idempotencia se arma sola salvo que venga.
create function pg_temp.ro(p jsonb, p_cont boolean default true) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(case when p ? 'idempotency_key' then p else p || jsonb_build_object('idempotency_key', 'auto-' || nextval('sq')) end, p_cont);
  perform pg_temp.flush();
  return v;
end $$;
create function pg_temp.an(p_id uuid, p_fecha text, p_motivo text default 'error de cobro') returns uuid language plpgsql as $$
declare v uuid;
begin v := app.anular_operacion(p_id, p_fecha::date, p_motivo); perform pg_temp.flush(); return v; end $$;
create function pg_temp.id(p text) returns uuid language sql as $$ select id from op where k = p $$;
-- Líneas del asiento de una operación: 'cuenta D|H importe | ...' en el orden del asiento.
create function pg_temp.lineas(p_op uuid) returns text language sql as $$
  select string_agg(c.codigo || case when l.debe > 0 then ' D ' || l.debe else ' H ' || l.haber end, ' | ' order by l.n)
  from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id
  where a.operacion_id = p_op $$;
create function pg_temp.saldo(p_caja text, p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001') returns numeric language sql as $$
  select app.caja_saldo(org_id, id) from app.caja where org_id = p_org and codigo = p_caja $$;
create function pg_temp.n_asientos(p_op uuid) returns int language sql as $$ select count(*)::int from app.asiento where operacion_id = p_op $$;
-- Control general: para cada caja, lo contabilizado según operacion (las que tienen asiento) = el saldo del mayor de su cuenta
-- (importe_me con signo si la caja es USD). Devuelve las cajas que no cuadran, o '' si todas cuadran.
create function pg_temp.cuadre() returns text language sql as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum((case when o.caja_id = k.id then (case o.sentido when 'entrada' then o.total else -o.total end) else o.importe_destino end)
                         * (case when o.revierte_a is null then 1 else -1 end)), 0)
     from app.operacion o where o.org_id = k.org_id and (o.caja_id = k.id or o.caja_destino_id = k.id)
       and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(case when k.moneda = 'USD' then l.importe_me * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0)
     from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where s.ops <> s.mayor $$;
-- Operación por SQL directo (caja en Bs, una línea), con su flush.
create function pg_temp.od(p_fecha text, p_sentido text, p_caja text default 'ING', p_total numeric default 10,
  p_concepto text default 'HOJA', p_serie text default 'HR', p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001')
returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select p_org, p_fecha::date, p_sentido, k.id, k.moneda, p_total, p_serie, nextval('sq') from app.caja k where k.org_id = p_org and k.codigo = p_caja
  returning id into v;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
  select p_org, v, 1, c.id, p_total from app.concepto c where c.org_id = p_org and c.codigo = p_concepto;
  perform pg_temp.flush();
  return v;
end $$;

-- ============================================================ guardas estructurales
select is_empty($$select f::text from unnest(array[
    'app.registrar_operacion(jsonb, boolean)', 'app.anular_operacion(uuid, date, text, boolean)', 'app.contabilizar_operacion(uuid)',
    'app.generar_asiento(app.operacion)', 'app.armar_linea(uuid, app.operacion, app.regla_linea, numeric, text, text, uuid, text)',
    'app.operacion_validar()', 'app.operacion_saldo()', 'app.operacion_hija_validar()', 'app.operacion_verificar()',
    'app.operacion_verificar_id(uuid, uuid)', 'app.regla_validar()', 'app.regla_inmutable()', 'app.periodo_validar()',
    'app.sin_resolver(uuid, uuid)', 'app.insertar_asiento(date, app.tipo_asiento, text, uuid, jsonb, uuid)',
    'app.revertir_asiento(uuid, date, text, uuid)', 'app.caja_validar()', 'app.concepto_validar()', 'app.caja_dia_negativo(uuid, uuid, date)',
    'app.cuenta_con_lineas(uuid, text)']::regprocedure[]) f
    where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')$$,
  'ni authenticated ni anon ejecutan las funciones internas de operaciones');
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'app'::regnamespace
    and p.proname in ('registrar_operacion', 'anular_operacion', 'contabilizar_operacion', 'generar_asiento', 'armar_linea', 'operacion_validar',
      'operacion_saldo', 'operacion_hija_validar', 'operacion_verificar', 'operacion_verificar_id', 'regla_validar', 'periodo_validar', 'sin_resolver')
    and not (p.prosecdef and p.proconfig @> array['search_path=""'])$$,
  'las funciones de operaciones son SECURITY DEFINER con search_path vacío');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.operacion'::regclass, 'app.operacion_linea'::regclass, 'app.operacion_retencion'::regclass)
    and t.tgname in ('inmutable', 'inmutable_truncar') and t.tgenabled = 'A'), 6, 'inmutabilidad ENABLE ALWAYS en las tres tablas de operación');
select is((select count(*)::int from pg_trigger t where t.tgname = 'operacion_verificar' and t.tgdeferrable and t.tginitdeferred), 3,
  'verificación diferida en operacion, operacion_linea y operacion_retencion');
select is_empty($$select 1 from pg_trigger t where t.tgrelid in ('app.operacion'::regclass, 'app.operacion_linea'::regclass, 'app.operacion_retencion'::regclass)
    and t.tgfoid = 'app.auditar'::regproc$$, 'operacion* no se auditan (excepción explícita)');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.regla_contable'::regclass, 'app.regla_linea'::regclass)
    and t.tgname = 'regla_inmutable' and t.tgenabled = 'A'), 2, 'las reglas no se actualizan (ENABLE ALWAYS)');
select is_empty($$select c.relname from pg_class c where c.relnamespace = 'app'::regnamespace and c.relkind = 'r'
    and c.relname in ('caja', 'concepto', 'regla_contable', 'regla_linea')
    and not exists (select 1 from pg_trigger t where t.tgrelid = c.oid and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A')$$,
  'los catálogos sí se auditan');
select is_empty($$select 1 from pg_trigger t where t.tgrelid = 'app.operacion_motivo'::regclass and t.tgfoid = 'app.auditar'::regproc$$,
  'operacion_motivo no se audita: es un diagnóstico que se reescribe en cada intento (excepción explícita)');
select is_empty($$select 1 from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname = 'par_cancelado'$$,
  'la vista de pendientes no llama a una función por fila: par_cancelado ya no existe');
select is((select count(*)::int from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname in ('insertar_asiento', 'revertir_asiento')), 2,
  'una sola firma de insertar_asiento y de revertir_asiento (sin envoltorios)');
select ok(not exists (select 1 from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname in ('insertar_asiento', 'revertir_asiento')
    and (has_function_privilege('public', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))),
  'nadie ejecuta insertar_asiento ni revertir_asiento (ni public)');
select ok(not has_function_privilege('anon', 'public.contabilizar_pendientes(int)', 'execute')
      and has_function_privilege('authenticated', 'public.contabilizar_pendientes(int)', 'execute'), 'contabilizar_pendientes: solo authenticated');
select ok(not has_function_privilege('anon', 'public.guardar_regla(text, text, text, date, jsonb)', 'execute'), 'anon no ejecuta guardar_regla');

-- ============================================================ catálogos: guardar_caja / guardar_concepto / guardar_regla
select is((select count(*)::int from public.v_cajas), 4, 'ADM ve las 4 cajas');
select is(public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11'), (select id from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'guardar_caja con código existente devuelve la misma caja');
select is((select nombre from public.v_cajas where codigo = 'ING'), 'Caja principal', 'y le cambia el nombre');
select matches(pg_temp.err($$select public.guardar_caja('ING', 'x', 'ahorro', 'BOB', '11')$$), '^P0001: el tipo y la moneda', 'el tipo de una caja no cambia (RPC)');
select matches(pg_temp.err($$select public.guardar_caja('ING', 'x', 'ingresos', 'USD', '11')$$), '^P0001: el tipo y la moneda', 'la moneda de una caja no cambia (RPC)');
select matches(pg_temp.err($$update app.caja set tipo = 'ahorro' where codigo = 'ING'$$), '^P0001: el código, el tipo y la moneda', 'el tipo no cambia (SQL directo)');
select matches(pg_temp.err($$update app.caja set codigo = 'XX' where codigo = 'ING'$$), '^P0001: el código, el tipo y la moneda', 'el código no cambia (SQL directo)');
select matches(pg_temp.err($$select public.guardar_caja('OTRA', 'x', 'ingresos', 'BOB', '11')$$), '^P0001: ya existe una caja', 'una segunda caja sobre la cuenta de otra se rechaza');
select matches(pg_temp.err($$select public.guardar_caja('OTRA', 'x', 'ahorro', 'USD', '13')$$), '^P0001: ya existe una caja', 'dos cajas sobre la misma cuenta se rechazan');
-- A6: la cuenta de la caja debe servir en el plan vigente de hoy (imputable, activa, de su moneda).
select matches(pg_temp.err($$select public.guardar_caja('AUS', 'x', 'ahorro', 'USD', '1')$$), '^P0001: la cuenta 1 del plan vigente debe ser imputable, activa y en USD', 'cuenta no imputable');
select matches(pg_temp.err($$select public.guardar_caja('AUS', 'x', 'ahorro', 'USD', '16')$$), '^P0001: la cuenta 16 del plan vigente debe ser imputable, activa y en USD', 'cuenta inactiva');
select matches(pg_temp.err($$select public.guardar_caja('AUS', 'x', 'ahorro', 'USD', '17')$$), '^P0001: la cuenta 17 del plan vigente debe ser imputable, activa y en USD', 'cuenta de otra moneda');
select is((select count(*)::int from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 4, 'y ninguna de las rechazadas dejó una caja');
-- B1: la serie AS es la de los asientos.
select matches(pg_temp.err($$select public.guardar_concepto('X1', 'x', 'ingreso_libre', 'AS', null, false, true)$$), '^P0001: la serie AS es de los asientos', 'un concepto no usa la serie AS (RPC)');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Y', 'y', 'ingreso_libre', 'AS')$$),
  '^23514: ', 'ni por SQL directo (CHECK)');
select matches(pg_temp.err($$select public.guardar_caja('Z', 'x', 'otro', 'BOB', '19')$$), '^P0001: caja inválida', 'tipo inválido');
select matches(pg_temp.err($$select public.guardar_caja('Z', 'x', 'ahorro', 'BOB', 'abc')$$), '^P0001: caja inválida', 'cuenta inválida');
select matches(pg_temp.err($$insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Q', 'q', 'ahorro', 'BOB', '9999')$$),
  '^23514: ', 'cuenta_codigo de 4 dígitos: CHECK (SQL directo)');
select matches(pg_temp.err($$select public.guardar_concepto('X1', 'x', 'ingreso_libre', 'NOEXISTE', null, false, true)$$), '^P0002: serie NOEXISTE', 'concepto con serie inexistente');
select matches(pg_temp.err($$select public.guardar_concepto('X1', 'x', 'ingreso_libre', 'HR', 'FZ', false, true)$$), '^P0002: fondo FZ', 'concepto con fondo inexistente');
select matches(pg_temp.err($$select public.guardar_concepto('X1', 'x', 'raro', 'HR', null, false, true)$$), '^P0001: concepto inválido', 'naturaleza inválida');
select is(public.guardar_concepto('HOJA', 'Hoja de ruta 2026', 'ingreso_libre', 'HR', 'F1', false, true), (select id from app.concepto where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'guardar_concepto con código existente edita el mismo');
select is((select nombre from public.v_conceptos where codigo = 'HOJA'), 'Hoja de ruta 2026', 'y cambia el nombre');
select is((select fondo from public.v_conceptos where codigo = 'HOJA'), 'F1', 'v_conceptos muestra el fondo por defecto');
select matches(pg_temp.err($$update app.concepto set codigo = 'OTRO' where codigo = 'HOJA'$$), '^P0001: el código de un concepto no cambia', 'el código del concepto no cambia (SQL directo)');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Y', 'y', 'ingreso_libre', 'ZZ')$$),
  '^23503: ', 'concepto con serie inexistente: FK compuesta (SQL directo)');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Y', 'y', 'raro', 'HR')$$),
  '^23514: ', 'naturaleza inválida: CHECK (SQL directo)');
-- Reglas: validaciones de forma.
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-06-01', '[{"lado":"debe","caja":"origen","importe":"total"}]')$$),
  '^P0001: las líneas deben ser una lista de 2 a 20', 'una regla de una línea');
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-06-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"41","importe":"total"}]')$$),
  '^P0001: la regla necesita al menos una línea al Debe y una al Haber', 'sin línea al Haber');
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-06-01',
  '[{"lado":"debe","caja":"origen","importe":"total","foo":1},{"lado":"haber","cuenta":"41","importe":"total"}]')$$),
  '^P0001: línea 1: clave desconocida foo', 'clave desconocida en la regla');
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-06-01',
  '[{"lado":"debe","caja":"origen","cuenta":"11","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$),
  '^P0001: línea 1: valores inválidos', 'cuenta y caja a la vez');
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-06-01',
  '[{"lado":"debe","caja":"origen","importe":"raro"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$),
  '^P0001: línea 1: valores inválidos', 'importe desconocido');
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-06-01',
  '[{"lado":"debe","caja":"origen","importe":"diferencia_cambio"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$),
  '^P0001: línea 1: valores inválidos', 'diferencia_cambio exige cuenta fija');
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-06-01',
  '[{"lado":"debe","cuenta":"11","importe":"retencion"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$),
  '^P0001: línea 1: valores inválidos', 'la retención toma su cuenta de cada retención');
select matches(pg_temp.err($$select public.guardar_regla('NOEXISTE', 'entrada', null, '2025-06-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$),
  '^P0002: concepto NOEXISTE', 'concepto inexistente');
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'otro', null, '2025-06-01', '[]')$$), '^P0001: regla inválida', 'sentido inválido');
select matches(pg_temp.err($$update app.regla_linea set importe = 'costo' where n = 1$$), '^P0001: las reglas no se modifican', 'UPDATE de una línea de regla (SQL directo)');
select matches(pg_temp.err($$update app.regla_contable set vigente_desde = '2025-02-01'$$), '^P0001: las reglas no se modifican', 'UPDATE de una regla (SQL directo)');
-- Una regla sin usar se reemplaza; una versión más vieja que otra no entra.
select lives_ok($$select public.guardar_regla('SINREGLA', 'entrada', null, '2025-03-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$, 'regla nueva');
select lives_ok($$select public.guardar_regla('SINREGLA', 'entrada', null, '2025-03-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]')$$,
  'la misma versión sin usar se reemplaza');
select is((select string_agg(cuenta_codigo, ',') from public.v_reglas where concepto = 'SINREGLA' and cuenta_codigo is not null), '42', 'y queda solo la nueva');
-- M1: sin asientos entre medias, una versión puede ser anterior a otras (recibos de contingencia anteriores a la primera regla).
select lives_ok($$select public.guardar_regla('SINREGLA', 'entrada', null, '2025-02-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$,
  'una versión anterior a otra existente, sin asientos entre ambas (RPC)');
select lives_ok($$insert into app.regla_contable (org_id, concepto_id, sentido, vigente_desde) select org_id, id, 'entrada', '2025-01-15' from app.concepto where codigo = 'SINREGLA'$$,
  'ni por SQL directo');
select is((select count(*)::int from app.regla_contable where concepto_id = (select id from app.concepto where codigo = 'SINREGLA')), 3, 'SINREGLA tiene 3 versiones: 15-ene, 1-feb y 1-mar');
-- Se retira la regla de prueba para que SINREGLA siga sin regla.
delete from app.regla_linea where regla_id in (select id from app.regla_contable where concepto_id = (select id from app.concepto where codigo = 'SINREGLA'));
delete from app.regla_contable where concepto_id = (select id from app.concepto where codigo = 'SINREGLA');
select is(pg_temp.cuadre(), '', 'control general: sin operaciones todavía, las cajas cuadran');

-- ============================================================ registrar_operacion: forma de los datos
select matches(pg_temp.err($$select pg_temp.ro('{"foo":1}')$$), '^P0001: clave desconocida foo', 'clave desconocida');
select matches(pg_temp.err($$select pg_temp.ro('[]')$$), '^P0001: los datos de la operación deben ser un objeto', 'no es un objeto');
select matches(pg_temp.err($$select app.registrar_operacion('{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOJA","importe":90}]}')$$),
  '^P0001: idempotency_key es obligatoria', 'sin idempotency_key');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"otro","caja":"ING","lineas":[{"concepto":"HOJA","importe":90}]}')$$), '^P0001: sentido', 'sentido inválido');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"NOEXISTE","fecha":"2025-02-10","lineas":[{"concepto":"HOJA","importe":90}]}')$$), '^P0002: caja NOEXISTE', 'caja inexistente');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"NOEXISTE","importe":90}]}')$$), '^P0002: concepto no encontrado', 'concepto inexistente');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-01-10","lineas":[{"concepto":"HOJA"}]}')$$), '^P0001: línea 1: indica el importe o el precio', 'línea sin importe ni precio');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOJA","importe":90,"foo":1}]}')$$), '^P0001: línea 1: clave desconocida foo', 'clave desconocida en la línea');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","lineas":[]}')$$), '^P0001: lineas debe ser una lista', 'sin líneas');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOJA","importe":90.005}]}')$$), '^P0001: importe admite como máximo 2 decimales', 'tres decimales');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOJA","importe":"90"}]}')$$), '^P0001: importe debe ser un número', 'importe como texto');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"HOJA","importe":0}]}')$$), '^23514: ', 'importe cero: CHECK');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"HOJA","precio":90,"cantidad":2000000}]}')$$), '^23514: ', 'cantidad sobre el tope');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOJA","importe":90,"semana":1.5}]}')$$), '^P0001: línea 1: semana debe ser un entero', 'semana fraccionaria');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2099-01-01","lineas":[{"concepto":"HOJA","importe":90}]}')$$), '^P0001: la fecha 2099-01-01 es futura', 'fecha futura (función)');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"no es fecha","lineas":[{"concepto":"HOJA","importe":90}]}')$$), '^P0001: fecha inválida', 'fecha inválida');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"AHORRO","importe":10}]}')$$), '^P0001: el concepto exige persona', 'el concepto exige persona (función)');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"INACTIVO","importe":10}]}')$$), '^P0001: hay un concepto inactivo', 'concepto inactivo (función)');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"HOJA","importe":10},{"concepto":"APARTE","importe":10}]}')$$),
  '^P0001: los conceptos de una operación deben ser de una sola serie', 'conceptos de dos series (función)');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"IUS","fecha":"2025-02-10","lineas":[{"concepto":"HOJA","importe":10}]}')$$), '^P0001: una operación en USD exige tc', 'USD sin tc');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","caja_destino":"AHO","lineas":[{"concepto":"HOJA","importe":10}]}')$$),
  '^P0001: caja_destino e importe_destino van juntos', 'caja_destino sin importe_destino');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","caja_destino":"AHO","importe_destino":10,"lineas":[{"concepto":"CAMBIO","importe":10}]}')$$),
  '^P0001: un cambio o traspaso entre cajas es una salida', 'un traspaso es una salida');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"salida","caja":"ING","fecha":"2025-02-10","caja_destino":"AHO","importe_destino":11,"lineas":[{"concepto":"CAMBIO","importe":10}]}')$$),
  '^P0001: entre cajas de la misma moneda el importe destino es el total', 'misma moneda: importe destino distinto');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"salida","caja":"ING","fecha":"2025-02-10","caja_destino":"IUS","importe_destino":1,"lineas":[{"concepto":"CAMBIO","importe":10}]}')$$),
  '^P0001: el cambio entre monedas exige tc', 'cambio entre monedas sin tc');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","persona_id":"bbbbbbbb-0000-0000-0000-000000000001","lineas":[{"concepto":"HOJA","importe":10}]}')$$),
  '^P0002: persona no encontrada', 'persona que no es de la org');
select matches(pg_temp.err(format($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","persona_id":"%s","lineas":[{"concepto":"HOJA","importe":10}]}')$$,
  (select id from app.persona where codigo = 'PB'))), '^P0002: persona no encontrada', 'persona de la org B');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","vehiculo_id":"00000000-0000-0000-0000-000000000009","lineas":[{"concepto":"HOJA","importe":10}]}')$$),
  '^P0002: vehículo no encontrado', 'vehículo inexistente');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"HOJA","importe":10,"fondo":"FZ"}]}')$$),
  '^P0002: fondo no encontrado', 'fondo inexistente');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"HOJA","importe":10,"fondo":"F2"}]}')$$),
  '^P0001: el fondo F2 no está vigente', 'fondo cerrado (función)');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","retenciones":[{"cuenta":"22","importe":1,"respaldo":"x"}],"lineas":[{"concepto":"HOJA","importe":10}]}')$$),
  '^P0001: las retenciones van en un egreso', 'retención en una entrada');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"salida","caja":"ING","fecha":"2025-02-10","retenciones":[{"cuenta":"22","importe":1}],"lineas":[{"concepto":"EGRESO","importe":10}]}')$$),
  '^P0001: retención 1: cuenta \(código\) y respaldo', 'retención sin respaldo');
select is((select count(*)::int from app.operacion), 0, 'ninguno de los intentos fallidos dejó una operación');

-- ============================================================ caso: cobro de hoja Bs 90 y ahorro Bs 10 en operaciones y asientos separados
insert into op values ('f1', pg_temp.ro('{"idempotency_key":"k-f1","sentido":"entrada","caja":"ING","fecha":"2025-02-03","lineas":[{"concepto":"HOJA","importe":5000}]}'));
select is(pg_temp.lineas(pg_temp.id('f1')), '11 D 5000.00 | 41 H 5000.00', 'fondeo de la caja general');
insert into op values
  ('h1', pg_temp.ro(format('{"idempotency_key":"k-h1","sentido":"entrada","caja":"ING","fecha":"2025-02-10","grupo_id":"11111111-0000-0000-0000-000000000001",
     "persona_id":"%s","lineas":[{"concepto":"HOJA","cantidad":1,"precio":90,"semana":6,"gestion":2025}]}', (select id from app.persona where codigo = 'P1'))::jsonb)),
  ('a1', pg_temp.ro(format('{"idempotency_key":"k-a1","sentido":"entrada","caja":"AHO","fecha":"2025-02-10","grupo_id":"11111111-0000-0000-0000-000000000001",
     "persona_id":"%s","lineas":[{"concepto":"AHORRO","importe":10}]}', (select id from app.persona where codigo = 'P1'))::jsonb));
select results_eq($$select serie, numero, total, moneda, sentido, caja_id = (select id from app.caja where codigo = 'ING') from app.operacion where id = pg_temp.id('h1')$$,
  $$values ('HR', 2::bigint, 90.00, 'BOB', 'entrada', true)$$, 'la hoja es la operación HR número 2 por Bs 90 en la caja general');
select results_eq($$select serie, numero, total, caja_id = (select id from app.caja where codigo = 'AHO') from app.operacion where id = pg_temp.id('a1')$$,
  $$values ('AH', 1::bigint, 10.00, true)$$, 'el ahorro es otra operación (AH) por Bs 10 en la caja de ahorro');
select is(pg_temp.lineas(pg_temp.id('h1')), '11 D 90.00 | 41 H 90.00', 'asiento de la hoja: Caja 90 / Ingreso 90');
select is(pg_temp.lineas(pg_temp.id('a1')), '12 D 10.00 | 21 H 10.00', 'asiento del ahorro: Caja ahorro 10 / Ahorro del afiliado 10');
select isnt((select id from app.asiento where operacion_id = pg_temp.id('h1')), (select id from app.asiento where operacion_id = pg_temp.id('a1')), 'son dos asientos distintos');
select results_eq($$select tipo::text, fecha, creado_por is not null from app.asiento where operacion_id = pg_temp.id('h1')$$,
  $$values ('ingreso', '2025-02-10'::date, true)$$, 'el asiento es de tipo ingreso, con la fecha de la operación');
select results_eq($$select l.n, l.persona_id is not null, l.centro_costo_id is not null from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
    where a.operacion_id = pg_temp.id('h1') order by l.n$$,
  $$values (1, false, false), (2, false, true)$$, 'la línea de ingreso lleva el fondo del concepto (F1) y la caja no');
select results_eq($$select l.n, l.persona_id is not distinct from (select id from app.persona where codigo = 'P1') from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
    where a.operacion_id = pg_temp.id('a1') order by l.n$$,
  $$values (1, false), (2, true)$$, 'el pasivo de ahorro lleva a la persona (auxiliar)');
select is((select count(*)::int from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.id('h1') and l.regla_linea_id is not null), 2,
  'cada línea del asiento guarda la regla que la generó');
select results_eq($$select semana, gestion, cantidad, precio, importe from app.operacion_linea where operacion_id = pg_temp.id('h1')$$,
  $$values (6, 2025, 1.0000, 90.00, 90.00)$$, 'la línea guarda semana, gestión, cantidad y precio');
select results_eq($$select count(*)::int, count(distinct grupo_id)::int from app.operacion where grupo_id = '11111111-0000-0000-0000-000000000001'$$,
  $$values (2, 1)$$, 'la hoja y el ahorro comparten grupo_id');
select is(pg_temp.saldo('ING'), 5090.00, 'saldo de la caja general: 5000 + 90');
select is(pg_temp.saldo('AHO'), 10.00, 'saldo de la caja de ahorro: 10');
select is(pg_temp.cuadre(), '', 'control general tras la hoja y el ahorro: cada caja = su cuenta en el mayor');

-- ============================================================ caso: venta de material con 4 líneas
insert into op values ('m1', pg_temp.ro('{"idempotency_key":"k-m1","sentido":"entrada","caja":"ING","fecha":"2025-02-11",
  "lineas":[{"concepto":"MATERIAL","cantidad":2,"precio":25,"costo_unitario":15}]}'));
select is(pg_temp.lineas(pg_temp.id('m1')), '11 D 50.00 | 42 H 50.00 | 52 D 30.00 | 14 H 30.00', 'venta de material: Caja / Ingreso / Costo / Inventario');
select is((select count(*)::int from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.id('m1')), 4, 'son 4 líneas');
select is((select sum(l.debe) - sum(l.haber) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.id('m1')), 0.00, 'y balancean');
-- M4: una venta de material exige costo_unitario (0 explícito vale); el par con costo cero se omite.
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-m2n","sentido":"entrada","caja":"ING","fecha":"2025-02-11","lineas":[{"concepto":"MATERIAL","importe":20}]}')$$),
  '^P0001: una venta de material exige costo_unitario', 'material sin costo_unitario se rechaza');
insert into op values ('m2', pg_temp.ro('{"idempotency_key":"k-m2","sentido":"entrada","caja":"ING","fecha":"2025-02-11","lineas":[{"concepto":"MATERIAL","importe":20,"costo_unitario":0}]}'));
select is(pg_temp.lineas(pg_temp.id('m2')), '11 D 20.00 | 42 H 20.00', 'costo cero explícito: los pares en cero se omiten');
select is(pg_temp.cuadre(), '', 'control general tras el material: cada caja = su cuenta en el mayor');

-- ============================================================ caso: cobro de Bs 90 con USD 50 y vuelto (cambio entre cajas)
insert into op values
  ('c1', pg_temp.ro('{"idempotency_key":"k-c1","sentido":"entrada","caja":"ING","fecha":"2025-02-12","grupo_id":"11111111-0000-0000-0000-000000000002","lineas":[{"concepto":"HOJA","importe":90}]}')),
  ('c2', pg_temp.ro('{"idempotency_key":"k-c2","sentido":"salida","caja":"ING","caja_destino":"IUS","importe_destino":50,"tc":6.96,"fecha":"2025-02-12",
     "grupo_id":"11111111-0000-0000-0000-000000000002","lineas":[{"concepto":"CAMBIO","importe":348}]}'));
select is(pg_temp.lineas(pg_temp.id('c1')), '11 D 90.00 | 41 H 90.00', 'la hoja de Bs 90 entra a la caja en Bs');
select is(pg_temp.lineas(pg_temp.id('c2')), '11 H 348.00 | 13 D 348.00', 'el cambio saca Bs 348 y mete USD 50 (sin diferencia de cambio)');
select results_eq($$select l.importe_me, l.tc from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
    where a.operacion_id = pg_temp.id('c2') and c.codigo = '13'$$, $$values (50.00, 6.960000)$$, 'la línea en USD lleva importe_me y tc');
select is((select tipo::text from app.asiento where operacion_id = pg_temp.id('c2')), 'traspaso', 'el cambio es un asiento de tipo traspaso');
select is(pg_temp.saldo('IUS'), 50.00, 'la caja en USD recibe USD 50');
select is(pg_temp.saldo('ING'), 5090.00 + 50 + 20 + 90 - 348, 'la caja en Bs queda 258 por debajo: el vuelto (348 - 90)');
select results_eq($$select count(*)::int, count(distinct grupo_id)::int from app.operacion where grupo_id = '11111111-0000-0000-0000-000000000002'$$,
  $$values (2, 1)$$, 'el cobro y el cambio van unidos por grupo_id');
-- Con diferencia de cambio: positiva (Debe) y negativa (Haber).
insert into op values
  ('c3', pg_temp.ro('{"idempotency_key":"k-c3","sentido":"salida","caja":"ING","caja_destino":"IUS","importe_destino":50,"tc":6.96,"fecha":"2025-02-12","lineas":[{"concepto":"CAMBIO","importe":350}]}')),
  ('c4', pg_temp.ro('{"idempotency_key":"k-c4","sentido":"salida","caja":"ING","caja_destino":"IUS","importe_destino":50,"tc":6.96,"fecha":"2025-02-12","lineas":[{"concepto":"CAMBIO","importe":340}]}'));
select is(pg_temp.lineas(pg_temp.id('c3')), '11 H 350.00 | 13 D 348.00 | 53 D 2.00', 'cambio caro: la diferencia de Bs 2 va al Debe');
select is(pg_temp.lineas(pg_temp.id('c4')), '11 H 340.00 | 13 D 348.00 | 53 H 8.00', 'cambio barato: la diferencia de Bs 8 va al Haber');
select is(pg_temp.saldo('IUS'), 150.00, 'USD 150 en la caja de USD');
-- Un traspaso entre cajas en Bs (misma moneda), entre dos de ahorro: el ahorro no se cruza con ingresos (CAJ-01).
select pg_temp.ro(format('{"idempotency_key":"k-ah2","sentido":"entrada","caja":"AH2","fecha":"2025-02-12","persona_id":"%s","lineas":[{"concepto":"AHORRO","importe":100}]}', (select id from app.persona where codigo = 'P1'))::jsonb);
select lives_ok($$select pg_temp.ro('{"idempotency_key":"k-t1","sentido":"salida","caja":"AH2","caja_destino":"AHO","importe_destino":100,"fecha":"2025-02-12","lineas":[{"concepto":"CAMBIO","importe":100}]}')$$,
  'traspaso entre cajas en Bs (la regla no usa la cuenta de diferencia: sin diferencia)');
select is(pg_temp.saldo('AHO'), 110.00, 'la caja de ahorro recibe 100');
select is(pg_temp.cuadre(), '', 'control general tras los cambios y traspasos: cada caja = su cuenta en el mayor');

-- ============================================================ caso: egreso con dos retenciones
insert into op values ('e1', pg_temp.ro(format('{"idempotency_key":"k-e1","sentido":"salida","caja":"ING","fecha":"2025-02-13","persona_id":"%s",
  "lineas":[{"concepto":"EGRESO","importe":1000}],
  "retenciones":[{"cuenta":"22","base":1000,"importe":30,"respaldo":"RET-001"},{"cuenta":"23","base":1000,"importe":50,"respaldo":"RET-002"}]}',
  (select id from app.persona where codigo = 'P2'))::jsonb));
select is(pg_temp.lineas(pg_temp.id('e1')), '51 D 1000.00 | 11 H 920.00 | 22 H 30.00 | 23 H 50.00', 'egreso: Gasto 1000 / Caja 920 (neto) / Retención IT 30 / Retención IUE 50');
select is((select total from app.operacion where id = pg_temp.id('e1')), 920.00, 'la operación mueve el neto de la caja');
select is((select count(*)::int from app.operacion_retencion where operacion_id = pg_temp.id('e1')), 2, 'dos retenciones guardadas');
select results_eq($$select n, cuenta_codigo, base, importe, respaldo from app.operacion_retencion where operacion_id = pg_temp.id('e1') order by n$$,
  $$values (1, '22', 1000.00, 30.00, 'RET-001'), (2, '23', 1000.00, 50.00, 'RET-002')$$, 'con cuenta, base, importe y respaldo');
select is(pg_temp.saldo('ING'), 5090.00 + 50 + 20 + 90 - 348 - 350 - 340 - 920, 'la caja baja 920');
-- Un egreso en USD con redondeo: el residuo de Bs 0,01 va a la línea mayor.
insert into op values ('e2', pg_temp.ro('{"idempotency_key":"k-e2","sentido":"salida","caja":"IUS","tc":7.5,"fecha":"2025-02-13",
  "lineas":[{"concepto":"EGRESO","importe":10}],"retenciones":[{"cuenta":"22","importe":1.01,"respaldo":"RET-003"}]}'));
select is(pg_temp.lineas(pg_temp.id('e2')), '51 D 75.01 | 13 H 67.43 | 22 H 7.58', 'residuo de redondeo (75,00 vs 75,01) en la línea mayor');
select results_eq($$select l.importe_me, l.tc from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
    where a.operacion_id = pg_temp.id('e2') and c.codigo = '13'$$, $$values (8.99, 7.500000)$$, 'la cuenta en USD conserva USD 8,99 y la tasa');
select is(pg_temp.saldo('IUS'), 150.00 - 8.99, 'la caja en USD baja el neto en USD');
select is(pg_temp.cuadre(), '', 'control general tras el egreso con retenciones: cada caja = su cuenta en el mayor');
-- Regla específica por moneda: gana a la general.
select pg_temp.con(); -- deja de llevar el fondo: solo Contabilidad
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', 'USD', '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"43","importe":"total"}]')$$,
  'regla de HOJA solo en USD, aunque ya haya asientos en Bs');
select pg_temp.adm();
insert into op values ('u1', pg_temp.ro('{"idempotency_key":"k-u1","sentido":"entrada","caja":"IUS","tc":6.96,"fecha":"2025-02-14","lineas":[{"concepto":"HOJA","importe":33.33}]}'));
select is(pg_temp.lineas(pg_temp.id('u1')), '13 D 231.98 | 43 H 231.98', 'una operación en USD usa la regla de moneda USD (43)');
select is(pg_temp.lineas(pg_temp.id('h1')), '11 D 90.00 | 41 H 90.00', 'y la de Bs sigue con la general (41)');
select is(pg_temp.cuadre(), '', 'control general tras la regla en USD: cada caja = su cuenta en el mayor');
insert into op values ('h2', pg_temp.ro('{"idempotency_key":"k-h2","sentido":"entrada","caja":"ING","fecha":"2025-02-14","lineas":[{"concepto":"HOJA","importe":90}]}'));
select is(pg_temp.lineas(pg_temp.id('h2')), '11 D 90.00 | 41 H 90.00', 'una hoja en Bs sigue con la regla general');
select is(pg_temp.ro(format('{"idempotency_key":"k-h1","sentido":"entrada","caja":"ING","fecha":"2025-02-10","grupo_id":"11111111-0000-0000-0000-000000000001",
     "persona_id":"%s","lineas":[{"concepto":"HOJA","cantidad":1,"precio":90,"semana":6,"gestion":2025}]}', (select id from app.persona where codigo = 'P1'))::jsonb),
  pg_temp.id('h1'), 'repetir la clave con los mismos datos devuelve la misma operación');
select is((select count(*)::int from app.operacion where idempotency_key = 'k-h1'), 1, 'sin duplicar la operación');
select is((select ultimo from app.serie where codigo = 'HR' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), (select max(numero) from app.operacion where serie = 'HR'),
  'ni gastar un número de la serie');
select matches(pg_temp.err(format($$select pg_temp.ro('{"idempotency_key":"k-h1","sentido":"entrada","caja":"ING","fecha":"2025-02-10","grupo_id":"11111111-0000-0000-0000-000000000001",
     "persona_id":"%s","lineas":[{"concepto":"HOJA","cantidad":1,"precio":91,"semana":6,"gestion":2025}]}')$$, (select id from app.persona where codigo = 'P1'))),
  '^P0001: la clave de idempotencia k-h1 ya se usó con otros datos', 'repetir la clave con otros datos es un error');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, idempotency_key)
  select org_id, fecha, sentido, caja_id, moneda, total, serie, nextval('sq'), 'k-h1' from app.operacion where idempotency_key = 'k-h1'$$),
  '^23505: .*operacion_clave_unica', 'la clave es única por org (SQL directo)');
-- La clave puede reutilizarse en otra org.
select pg_temp.admb();
select lives_ok($$select public.guardar_caja('ING', 'Caja B', 'ingresos', 'BOB', '11')$$, 'la org B crea su caja (mismo código que la de A)');
select pg_temp.adm();

-- ============================================================ contabilizar dos veces no duplica
select is(app.contabilizar_operacion(pg_temp.id('h1')), (select id from app.asiento where operacion_id = pg_temp.id('h1')), 'contabilizar una operación ya contabilizada devuelve su asiento');
select is(pg_temp.n_asientos(pg_temp.id('h1')), 1, 'y no crea otro');
select is(public.contabilizar_pendientes(), '{"procesadas":0,"contabilizadas":0,"pendientes":0}'::jsonb, 'contabilizar_pendientes sin pendientes no hace nada');

-- ============================================================ anular: saldo en cero
select is(pg_temp.saldo('AHO'), 110.00, 'caja de ahorro antes de anular');
insert into op values ('a1x', pg_temp.an(pg_temp.id('a1'), '2025-02-10', 'el afiliado no quiso ahorrar'));
select results_eq($$select revierte_a = pg_temp.id('a1'), serie, motivo, sentido, total from app.operacion where id = pg_temp.id('a1x')$$,
  $$values (true, 'AH', 'el afiliado no quiso ahorrar', 'entrada', 10.00)$$, 'la anulación es una operación espejo con revierte_a y motivo');
select is(pg_temp.saldo('AHO'), 100.00, 'la anulación resta su ahorro: 110 - 10');
select is(pg_temp.lineas(pg_temp.id('a1x')), '12 H 10.00 | 21 D 10.00', 'su asiento es el espejo: Debe y Haber invertidos');
select results_eq($$select a.revierte_a = (select id from app.asiento where operacion_id = pg_temp.id('a1')), a.tipo::text from app.asiento a where a.operacion_id = pg_temp.id('a1x')$$,
  $$values (true, 'ingreso')$$, 'el asiento de la anulación revierte el de la original y conserva el tipo');
select is((select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
           join app.cuenta c on c.id = l.cuenta_id where c.codigo = '21' and a.operacion_id in (pg_temp.id('a1'), pg_temp.id('a1x'))), 0.00,
  'la cuenta del afiliado queda en cero con el par original + anulación');
-- Una caja limpia: entrada y anulación dejan saldo cero.
insert into op values ('z1', pg_temp.ro(format('{"idempotency_key":"k-z1","sentido":"entrada","caja":"AHO","fecha":"2025-02-15","persona_id":"%s","lineas":[{"concepto":"AHORRO","importe":25}]}', (select id from app.persona where codigo = 'P2'))::jsonb));
select is(pg_temp.saldo('AHO'), 125.00, 'entrada de 25');
insert into op values ('z1x', pg_temp.an(pg_temp.id('z1'), '2025-02-15'));
select is(pg_temp.saldo('AHO'), 100.00, 'anulada: vuelve a 100');
select is((select sum(case when o.revierte_a is null then o.total else -o.total end) from app.operacion o where o.id in (pg_temp.id('z1'), pg_temp.id('z1x'))), 0.00, 'el par suma cero');
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2025-02-16')$$, pg_temp.id('a1'))), '^P0001: la operación \d+ ya fue anulada', 'una operación se anula una sola vez');
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2025-02-16')$$, pg_temp.id('a1x'))), '^P0001: una anulación no se anula', 'una anulación no se anula');
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2025-02-09')$$, pg_temp.id('h1'))), '^P0001: la anulación no puede ser anterior', 'fecha anterior a la original');
select matches(pg_temp.err(format($$select app.anular_operacion('%s', '2025-02-16', '  ')$$, pg_temp.id('h1'))), '^P0001: la fecha y el motivo son obligatorios', 'motivo obligatorio');
select matches(pg_temp.err($$select pg_temp.an('00000000-0000-0000-0000-000000000000', '2025-02-16')$$), '^P0002: operación no encontrada', 'operación inexistente');
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2099-01-01')$$, pg_temp.id('h1'))), '^P0001: la fecha 2099-01-01 es futura', 'anulación con fecha futura');
-- Anular una operación de otra org.
select pg_temp.admb();
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2025-02-16')$$, pg_temp.id('h1'))), '^P0002: operación no encontrada', 'B no anula una operación de A');
select pg_temp.adm();
-- Anular el cobro y su cambio (con el cambio deshecho primero, la caja en USD no queda negativa).
insert into op values ('c2x', pg_temp.an(pg_temp.id('c2'), '2025-02-12', 'cliente pagó en Bs'));
select is(pg_temp.lineas(pg_temp.id('c2x')), '11 D 348.00 | 13 H 348.00', 'la anulación del cambio es el espejo');
select is(pg_temp.saldo('IUS'), 150.00 - 8.99 + 33.33 - 50, 'la caja en USD recupera su origen: -50 USD');
select is(pg_temp.cuadre(), '', 'control general tras las anulaciones: cada caja = su cuenta en el mayor');

select results_eq($$select (select count(*) from app.asiento a where a.operacion_id in (pg_temp.id('c2'), pg_temp.id('c2x')))::int$$, $$values (2)$$, 'dos asientos: el cambio y su reversión');

-- ============================================================ VAL-01: la caja no queda en negativo
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-neg","sentido":"salida","caja":"AHO","fecha":"2025-02-16","lineas":[{"concepto":"EGRESO","importe":100.01}]}')$$),
  '^P0001: saldo insuficiente en la caja AHO', 'una salida mayor al saldo se rechaza (función)');
select is((select count(*)::int from app.operacion where idempotency_key = 'k-neg'), 0, 'y no deja operación');
select matches(pg_temp.err($$select pg_temp.od('2025-02-16', 'salida', 'AHO', 100.01, 'EGRESO', 'EG')$$), '^P0001: saldo insuficiente en la caja AHO', 'una salida mayor al saldo se rechaza (SQL directo)');
insert into op values ('s1', pg_temp.ro('{"idempotency_key":"k-s1","sentido":"salida","caja":"AHO","fecha":"2025-02-16","lineas":[{"concepto":"EGRESO","importe":100}]}'));
select is(pg_temp.saldo('AHO'), 0.00, 'una salida exacta al saldo es válida y deja cero');
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-neg2","sentido":"salida","caja":"AHO","fecha":"2025-02-16","lineas":[{"concepto":"EGRESO","importe":0.01}]}')$$),
  '^P0001: saldo insuficiente', 'con saldo cero no sale ni un centavo');
select matches(pg_temp.err($$select pg_temp.an((select id from app.operacion where idempotency_key = 'k-t1'), '2025-02-16')$$), '^P0001: saldo insuficiente en la caja AHO',
  'anular el traspaso que recibió la caja de ahorro, cuando ya se gastó, la deja negativa');
-- Dos cajas: el traspaso baja la de origen.
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-neg3","sentido":"salida","caja":"AHO","caja_destino":"AH2","importe_destino":1,"fecha":"2025-02-16","lineas":[{"concepto":"CAMBIO","importe":1}]}')$$),
  '^P0001: saldo insuficiente en la caja AHO', 'un traspaso no saca de una caja sin saldo');
select is(pg_temp.cuadre(), '', 'control general tras VAL-01: cada caja = su cuenta en el mayor');
-- A3: el saldo no es negativo ningún día desde la fecha de la operación, no solo al final.
savepoint a3;
insert into op values ('v1', pg_temp.ro(format('{"idempotency_key":"k-v1","sentido":"entrada","caja":"AHO","fecha":"2025-02-20","persona_id":"%s","lineas":[{"concepto":"AHORRO","importe":50}]}',
  (select id from app.persona where codigo = 'P1'))::jsonb));
select is(pg_temp.saldo('AHO'), 50.00, 'A3: la caja de ahorro recibe 50 el 20-feb');
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-v2","sentido":"salida","caja":"AHO","fecha":"2025-02-18","lineas":[{"concepto":"EGRESO","importe":30}]}')$$),
  '^P0001: saldo insuficiente en la caja AHO al 2025-02-18', 'A3: una salida del 18-feb no cabe aunque el saldo final (20) sea positivo');
select matches(pg_temp.err($$select pg_temp.od('2025-02-18', 'salida', 'AHO', 30, 'EGRESO', 'EG')$$),
  '^P0001: saldo insuficiente en la caja AHO al 2025-02-18', 'A3: ni por SQL directo');
select is(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-v3","sentido":"salida","caja":"AHO","fecha":"2025-02-20","lineas":[{"concepto":"EGRESO","importe":30}]}')$$), 'ok',
  'A3: el mismo día del fondeo sí cabe (se mira el cierre de cada día)');
select is(pg_temp.saldo('AHO'), 20.00, 'A3: saldo final 20');
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2025-02-21')$$, pg_temp.id('v1'))), '^P0001: saldo insuficiente en la caja AHO al 2025-02-21', 'A3: anular el fondeo cuando ya se gastó (30 de 50) deja negativo');
rollback to savepoint a3;
select is(pg_temp.saldo('AHO'), 0.00, 'A3: tras deshacer el bloque, la caja de ahorro vuelve a 0');

-- ============================================================ operación por SQL directo
select is(pg_temp.err($$select pg_temp.od('2025-02-17', 'entrada')$$), 'ok', 'una operación directa válida pasa');
select matches(pg_temp.err($$select pg_temp.od('2099-01-01', 'entrada')$$), '^P0001: la fecha 2099-01-01 es futura', 'fecha futura (SQL directo)');
select matches(pg_temp.err($$select pg_temp.od('2024-12-31', 'entrada')$$), '^P0001: no existe periodo', 'sin periodo (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'USD', 10, 'HR', nextval('sq') from app.caja where codigo = 'IUS' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: ', 'moneda USD sin tc: CHECK (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, tc)
  select org_id, '2025-02-17', 'entrada', id, 'USD', 10, 'HR', nextval('sq'), 6.96 from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^P0001: la moneda de la operación debe ser la de la caja ING', 'moneda distinta a la de la caja (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select 'aaaaaaaa-0000-0000-0000-000000000001', '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'$$),
  '^P0002: caja no encontrada', 'caja de otra org (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, persona_id)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq'), (select id from app.persona where codigo = 'PB') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23503: ', 'persona de otra org: FK compuesta (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'NOHAY', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23503: ', 'serie inexistente: FK compuesta (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, caja_destino_id, importe_destino)
  select k.org_id, '2025-02-17', 'entrada', k.id, 'BOB', 10, 'HR', nextval('sq'), k.id, 10 from app.caja k where k.codigo = 'ING' and k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: ', 'un traspaso es salida y a otra caja: CHECK (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 0, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: ', 'total cero: CHECK (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 1e16, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^(23514|22003): ', 'total sobre el tope (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, tc)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 1, 'HR', nextval('sq'), 1001 from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: ', 'tc sobre el tope de 1000 (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', 2 from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23505: .*operacion_numero_unico', 'serie y número únicos (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'; select pg_temp.flush()$$),
  '^P0001: la operación \d+ lleva al menos una línea', 'operación sin líneas (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe) select o.org_id, o.id, 1, (select id from app.concepto where codigo = 'HOJA'), 11 from app.operacion o where o.numero = currval('sq');
  select pg_temp.flush()$$), '^P0001: el total 10.00 no coincide con las líneas \(11.00\)', 'total distinto de la suma de líneas (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe) select o.org_id, o.id, 1, (select id from app.concepto where codigo = 'APARTE'), 10 from app.operacion o where o.numero = currval('sq');
  select pg_temp.flush()$$), '^P0001: los conceptos de la operación deben ser de su serie HR', 'concepto de otra serie (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe) select o.org_id, o.id, 1, (select id from app.concepto where codigo = 'INACTIVO'), 10 from app.operacion o where o.numero = currval('sq')$$),
  '^P0001: el concepto INACTIVO está inactivo', 'concepto inactivo (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe, centro_costo_id) select o.org_id, o.id, 1, (select id from app.concepto where codigo = 'HOJA'), 10,
    (select id from app.centro_costo where codigo = 'F2') from app.operacion o where o.numero = currval('sq')$$),
  '^P0001: el fondo F2 no está vigente', 'fondo cerrado (SQL directo)');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe) select o.org_id, o.id, 1, (select id from app.concepto where codigo = 'HOJA'), 10 from app.operacion o where o.numero = currval('sq');
  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, importe, respaldo) select o.org_id, o.id, 1, '22', 1, 'x' from app.operacion o where o.numero = currval('sq');
  select pg_temp.flush()$$), '^P0001: las retenciones van en un egreso', 'retención en una entrada (SQL directo)');
-- Líneas y retenciones sobre una operación de OTRA transacción (se simula con un txid ajeno; replica salta el BEFORE).
savepoint ajena;
set local session_replication_role = replica;
insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, txid)
select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', 95001, '1' from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
set local session_replication_role = origin;
select matches(pg_temp.err($$insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
  select o.org_id, o.id, 1, (select id from app.concepto where codigo = 'HOJA'), 10 from app.operacion o where o.numero = 95001$$),
  '^P0001: las líneas solo se agregan en la transacción que crea la operación', 'una línea sobre una operación de otra transacción se rechaza (txid)');
select matches(pg_temp.err($$insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, importe, respaldo)
  select o.org_id, o.id, 1, '22', 1, 'x' from app.operacion o where o.numero = 95001$$),
  '^P0001: las líneas solo se agregan en la transacción que crea la operación', 'una retención sobre una operación de otra transacción se rechaza (txid)');
rollback to savepoint ajena;
-- creado_por y created_at no se falsean.
create function pg_temp.forjada() returns void language plpgsql as $$
declare v boolean;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, creado_por, created_at, txid)
  select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', nextval('sq'), 'b0000000-0000-0000-0000-00000000000b', '2000-01-01', '1'
  from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
  select creado_por = auth.uid() and created_at = now() and txid = pg_current_xact_id() into v from app.operacion where numero = currval('sq');
  raise exception 'forjada:%', v;
end $$;
select is(pg_temp.err($$select pg_temp.forjada()$$), 'P0001: forjada:t', 'creado_por, created_at y txid se pisan en el trigger');
-- Inmutabilidad.
create function pg_temp.mutar(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
select matches(pg_temp.mutar(s), '^P0001: el libro contable es inmutable', 'rechazado: ' || s)
from unnest(array['update app.operacion set total = 1', 'delete from app.operacion', 'truncate app.operacion cascade',
  'update app.operacion_linea set importe = 1', 'delete from app.operacion_linea', 'truncate app.operacion_linea',
  'update app.operacion_retencion set importe = 1', 'delete from app.operacion_retencion', 'truncate app.operacion_retencion']) s;
set local session_replication_role = replica;
select matches(pg_temp.mutar(s), '^P0001: el libro contable es inmutable', 'con replica sigue rechazado: ' || s)
from unnest(array['update app.operacion set total = 1', 'delete from app.operacion_linea', 'truncate app.operacion_retencion']) s;
set local session_replication_role = origin;

-- ============================================================ anulación por SQL directo: debe ser el espejo exacto
-- Original de un solo cliente; las anulaciones alteradas se rechazan al flush.
create function pg_temp.anul_directa(p_orig uuid, p_alterar text, p_fecha text default '2025-02-17') returns uuid language plpgsql as $$
declare v uuid; o app.operacion;
begin
  select * into o from app.operacion where id = p_orig;
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, tc, persona_id, serie, numero, revierte_a, motivo)
  values (o.org_id, p_fecha::date, o.sentido, o.caja_id, o.moneda, case when p_alterar = 'total' then o.total + 1 else o.total end, o.tc, o.persona_id,
          o.serie, nextval('sq'), o.id, 'prueba') returning id into v;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion)
  select org_id, v, n, concepto_id, cantidad, precio, case when p_alterar in ('importe', 'total') then importe + 1 else importe end, costo_unitario, centro_costo_id, semana, gestion
  from app.operacion_linea where operacion_id = o.id;
  if p_alterar = 'extra' then
    insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe) select org_id, v, 9, concepto_id, 1 from app.operacion_linea where operacion_id = o.id limit 1;
  end if;
  perform pg_temp.flush();
  return v;
end $$;
select matches(pg_temp.err(format($$select pg_temp.anul_directa('%s', %L)$$, pg_temp.id('h2'), a)), '^P0001: ', 'anulación alterada (' || a || ') rechazada')
from unnest(array['importe', 'extra']) a;
select matches(pg_temp.err(format($$select pg_temp.anul_directa('%s', 'total')$$, pg_temp.id('h2'))), '^P0001: la anulación no es el espejo exacto', 'anulación con otro total');
select matches(pg_temp.err(format($$select pg_temp.anul_directa('%s', 'ninguno', '2025-02-13')$$, pg_temp.id('h2'))), '^P0001: la anulación no puede ser anterior', 'anulación anterior a la original (SQL directo)');
select matches(pg_temp.err(format($$select pg_temp.anul_directa('%s', 'ninguno')$$, pg_temp.id('c2x'))), '^P0001: una anulación no se anula', 'anulación de una anulación (SQL directo)');
select matches(pg_temp.err(format($$select pg_temp.anul_directa('%s', 'ninguno')$$, pg_temp.id('a1'))), '^23505: .*operacion_revierte_unico', 'doble anulación (SQL directo): índice único');
select is(pg_temp.err(format($$select pg_temp.anul_directa('%s', 'ninguno')$$, pg_temp.id('h2'))), 'ok', 'una anulación espejo por SQL directo pasa');
select is(pg_temp.n_asientos((select id from app.operacion where revierte_a = pg_temp.id('h2'))), 0, 'y queda pendiente: sin asiento');

-- ============================================================ asiento <-> operación (SQL directo y funciones)
select matches(pg_temp.err(format($$insert into app.asiento (org_id, numero, fecha, tipo, glosa, operacion_id) values
  ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-10', 'ingreso', 'otro', '%s')$$, pg_temp.id('h1'))),
  '^23505: .*asiento_operacion_unico', 'un solo asiento por operación (SQL directo)');
select matches(pg_temp.err(format($$insert into app.asiento (org_id, numero, fecha, tipo, glosa, operacion_id) values
  ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-11', 'ingreso', 'otro', '%s')$$, pg_temp.id('h1'))),
  '^P0001: el asiento lleva la fecha de su operación', 'el asiento lleva la fecha de la operación');
select matches(pg_temp.err(format($$insert into app.asiento (org_id, numero, fecha, tipo, glosa, operacion_id) values
  ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-10', 'egreso', 'otro', '%s')$$, pg_temp.id('h1'))),
  '^P0001: el tipo del asiento no corresponde a la operación', 'el tipo sale de la operación');
select matches(pg_temp.err(format($$select app.revertir_asiento((select id from app.asiento where operacion_id = '%s'), '2025-02-20', 'x')$$, pg_temp.id('h1'))),
  '^P0001: el asiento pertenece a una operación', 'un asiento con operación no se revierte por revertir_asiento (función)');
select matches(pg_temp.err(format($$insert into app.asiento (org_id, numero, fecha, tipo, glosa, revierte_a) values
  ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-20', 'ingreso', 'reversión suelta', (select id from app.asiento where operacion_id = '%s'))$$, pg_temp.id('h1'))),
  '^P0001: el asiento pertenece a una operación', 'ni por SQL directo sin operación');
select matches(pg_temp.err(format($$select app.insertar_asiento('2025-02-20', 'ingreso', 'x', (select id from app.asiento where operacion_id = '%s'), '[]'::jsonb)$$, pg_temp.id('h1'))),
  '^P0001: el asiento pertenece a una operación', 'ni por insertar_asiento');
select matches(pg_temp.err(format($$insert into app.asiento (org_id, numero, fecha, tipo, glosa, operacion_id) values
  ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-17', 'ingreso', 'anulación disfrazada', '%s')$$, (select id from app.operacion where revierte_a = pg_temp.id('h2')))),
  '^P0001: la anulación revierte el asiento de su operación original', 'el asiento de una anulación debe revertir el de la original');
select matches(pg_temp.err(format($$insert into app.asiento (org_id, numero, fecha, tipo, glosa, operacion_id, revierte_a) values
  ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-14', 'ingreso', 'otro', '%s', (select id from app.asiento where operacion_id = '%s'))$$,
  pg_temp.id('h2'), pg_temp.id('h1'))), '^P0001: solo la anulación de una operación revierte', 'una operación normal no revierte asientos');
-- Cuentas de caja: solo con operación (salvo apertura y traspaso_plan).
select matches(pg_temp.err($$select app.crear_asiento('2025-02-20', 'ajuste', 'x', '[{"cuenta":"11","debe":5},{"cuenta":"41","haber":5}]')$$),
  '^P0001: la cuenta de caja 11 solo recibe líneas de una operación', 'un ajuste no toca la cuenta de caja (función)');
select matches(pg_temp.err($$select app.crear_asiento('2025-02-20', 'ingreso', 'x', '[{"cuenta":"41","debe":5},{"cuenta":"12","haber":5}]')$$),
  '^P0001: la cuenta de caja 12 solo recibe líneas de una operación', 'ni un asiento de ingreso sin operación');
select matches(pg_temp.err($$select app.crear_asiento('2025-02-20', 'cierre', 'x', '[{"cuenta":"41","debe":5},{"cuenta":"11","haber":5}]')$$),
  '^P0001: la cuenta de caja 11 solo recibe', 'ni un cierre');
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-20', 'ajuste', 'x');
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc) select a.org_id, a.id, 1, (select id from app.cuenta where codigo = '13' and org_id = a.org_id), 0, 6.96, 1, 6.96 from app.asiento a where a.numero = currval('sq')$$),
  '^P0001: la cuenta de caja 13 solo recibe', 'la caja en USD tampoco (SQL directo)');
select is(pg_temp.err($$select app.crear_asiento('2025-02-20', 'ajuste', 'x', '[{"cuenta":"41","debe":5},{"cuenta":"42","haber":5}]')$$), 'ok', 'un ajuste sin cuentas de caja sí pasa');
savepoint apertura;
select is(pg_temp.err($$select app.crear_asiento('2025-02-20', 'apertura', 'saldo inicial', '[{"cuenta":"11","debe":5},{"cuenta":"41","haber":5}]'); set constraints all immediate; set constraints all deferred$$),
  'ok', 'la apertura sí puede tocar la cuenta de caja');
rollback to savepoint apertura; -- la apertura movería el mayor sin operación: se deshace para el control general
-- M5: la reexpresión de una caja en USD (ajuste solo en Bs, importe_me = 0) sí puede tocar su cuenta; con dólares, no.
select is(pg_temp.err($$select app.crear_asiento('2025-02-20', 'ajuste', 'reexpresión', '[{"cuenta":"13","debe":3,"importe_me":0,"tc":6.96},{"cuenta":"53","haber":3}]'); set constraints all immediate; set constraints all deferred$$),
  'ok', 'M5: ajuste con importe_me = 0 en la cuenta de caja en USD (reexpresión)');
select is((select l.debe from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id where a.glosa = 'reexpresión' and c.codigo = '13'), 3.00,
  'M5: movió Bs 3 en la cuenta 13');
select matches(pg_temp.err($$select app.crear_asiento('2025-02-20', 'ajuste', 'x', '[{"cuenta":"13","debe":7.5,"importe_me":1,"tc":7.5},{"cuenta":"53","haber":7.5}]')$$),
  '^P0001: la cuenta de caja 13 solo recibe', 'M5: con importe_me <> 0 la caja en USD sigue vedada');
select matches(pg_temp.err($$select app.crear_asiento('2025-02-20', 'ajuste', 'x', '[{"cuenta":"11","debe":3},{"cuenta":"53","haber":3}]')$$),
  '^P0001: la cuenta de caja 11 solo recibe', 'M5: y la caja en Bs no admite reexpresión');
select matches(pg_temp.err(format($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-20', 'ajuste', 'x');
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, regla_linea_id) select a.org_id, a.id, 1, (select id from app.cuenta where codigo = '41' and org_id = a.org_id), 0, 5,
    (select id from app.regla_linea limit 1) from app.asiento a where a.numero = currval('sq')$$)),
  '^P0001: regla_linea_id solo se indica en asientos de una operación', 'regla_linea_id sin operación');
select matches(pg_temp.err($$delete from app.regla_linea where id = (select regla_linea_id from app.asiento_linea where regla_linea_id is not null limit 1)$$),
  '^23503: ', 'una línea de regla usada no se borra (FK de asiento_linea)');

-- ============================================================ reglas: versión nueva rige después del último asiento
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-02-05',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total"}]')$$),
  '^P0001: la versión debe regir después del último asiento del concepto', 'una versión desde antes del último asiento se rechaza (RPC)');
select matches(pg_temp.err($$insert into app.regla_contable (org_id, concepto_id, sentido, vigente_desde) select org_id, id, 'entrada', '2025-02-14' from app.concepto where codigo = 'HOJA'$$),
  '^P0001: la versión debe regir después del último asiento del concepto', 'ni el mismo día del último asiento (SQL directo)');
-- Una regla usada se revisa: la versión queda intacta (reemplazada) y los cobros nuevos usan la nueva, con la misma fecha.
select pg_temp.con();
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total"}]')$$,
  'una regla usada se revisa');
select pg_temp.adm();
select pg_temp.con();
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', null, '2025-03-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total","fondo":true}]')$$, 'versión nueva desde el 1-mar');
select pg_temp.adm();
select is((select count(*)::int from public.v_reglas where concepto = 'HOJA' and sentido = 'entrada' and moneda is null and vigente), 2,
  'v_reglas marca la vigente de hoy (la del 1-mar, con sus 2 líneas)');
select is((select string_agg(distinct vigente_desde::text, ',') from public.v_reglas where concepto = 'HOJA' and sentido = 'entrada' and moneda is null and vigente), '2025-03-01', 'y es la nueva');
insert into op values ('h3', pg_temp.ro('{"idempotency_key":"k-h3","sentido":"entrada","caja":"ING","fecha":"2025-02-20","lineas":[{"concepto":"HOJA","importe":90}]}'));
insert into op values ('h4', pg_temp.ro('{"idempotency_key":"k-h4","sentido":"entrada","caja":"ING","fecha":"2025-03-05","lineas":[{"concepto":"HOJA","importe":90}]}'));
select is(pg_temp.lineas(pg_temp.id('h3')), '11 D 90.00 | 44 H 90.00', 'una hoja de febrero usa la versión revisada (los asientos anteriores no cambian)');
select is(pg_temp.lineas(pg_temp.id('h4')), '11 D 90.00 | 44 H 90.00', 'una hoja de marzo usa la versión nueva');
select isnt((select rl.regla_id from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.regla_linea rl on rl.id = l.regla_linea_id where a.operacion_id = pg_temp.id('h3') limit 1),
            (select rl.regla_id from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.regla_linea rl on rl.id = l.regla_linea_id where a.operacion_id = pg_temp.id('h4') limit 1),
  'cada asiento apunta a la versión que lo generó');

-- ============================================================ pendiente sin regla; el periodo con pendientes no se cierra
insert into op values ('p1', pg_temp.ro('{"idempotency_key":"k-p1","sentido":"entrada","caja":"ING","fecha":"2025-03-10","lineas":[{"concepto":"SINREGLA","importe":15}]}'));
select is((select count(*)::int from app.operacion where idempotency_key = 'k-p1'), 1, 'se registra aunque no haya regla');
select is(pg_temp.n_asientos(pg_temp.id('p1')), 0, 'sin asiento: queda pendiente');
select matches((select motivo from public.v_operaciones_pendientes where id = pg_temp.id('p1')), '^no hay regla contable para el concepto SINREGLA', 'con su motivo consultable');
select is((select count(*)::int from public.v_operaciones_pendientes), 3, 'v_operaciones_pendientes: la sin regla, la anulación espejo de h2 y la operación directa (sin asiento)');
select is(pg_temp.saldo('ING') - 15, (select coalesce(sum(case o.sentido when 'entrada' then o.total else -o.total end * case when o.revierte_a is null then 1 else -1 end), 0)
  from app.operacion o where o.caja_id = (select id from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') and o.id <> pg_temp.id('p1')),
  'el saldo de la caja ya incluye la operación pendiente (sale de operacion)');
-- La anulación espejo de h2 (SQL directo, febrero) se contabiliza porque h2 ya tiene asiento.
select is(public.contabilizar_pendientes(), '{"procesadas":3,"contabilizadas":2,"pendientes":1}'::jsonb, 'contabilizar_pendientes contabiliza la operación directa y la anulación de h2; la sin regla sigue pendiente');
select is(pg_temp.n_asientos((select id from app.operacion where revierte_a = pg_temp.id('h2'))), 1, 'la anulación de h2 tiene su asiento');
select is(pg_temp.lineas((select id from app.operacion where revierte_a = pg_temp.id('h2'))), '11 H 90.00 | 41 D 90.00', 'y es el espejo');
select is(public.contabilizar_pendientes(), '{"procesadas":1,"contabilizadas":0,"pendientes":1}'::jsonb, 'reintentar la que no tiene regla no la contabiliza');
-- M3: cada intento fallido actualiza intentado_en (aunque el motivo sea el mismo) y los nunca intentados van primero.
update app.operacion_motivo set intentado_en = '2000-01-01' where operacion_id = pg_temp.id('p1');
select is(public.contabilizar_pendientes() ->> 'contabilizadas', '0', 'M3: otro intento fallido');
select ok((select intentado_en from app.operacion_motivo where operacion_id = pg_temp.id('p1')) > '2000-01-01', 'M3: el intento fallido actualiza intentado_en aunque el motivo no cambie');
insert into op values ('q1', pg_temp.ro('{"idempotency_key":"k-q1","sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA","importe":7}]}', false));
update app.operacion_motivo set intentado_en = '2000-01-01' where operacion_id = pg_temp.id('p1');
select is(public.contabilizar_pendientes(1), '{"procesadas":1,"contabilizadas":1,"pendientes":1}'::jsonb,
  'M3: con lote de 1 se intenta primero la nunca intentada (q1, más nueva) y no la atascada (p1, más vieja)');
select is(pg_temp.n_asientos(pg_temp.id('q1')), 1, 'M3: q1 se contabilizó');
select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01'), 'en_revision');
select matches(pg_temp.err($$select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01'), 'cerrado')$$),
  '^P0001: el periodo tiene operaciones pendientes de contabilizar', 'un periodo con pendientes no se cierra (RPC)');
select matches(pg_temp.err($$update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01'$$),
  '^P0001: el periodo tiene operaciones pendientes de contabilizar', 'ni por SQL directo');
select is((select estado::text from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01'), 'en_revision', 'sigue en revisión');
-- En revisión no se puede contabilizar: queda pendiente con ese motivo.
select is((public.contabilizar_pendientes() ->> 'contabilizadas')::int, 0, 'en revisión no se contabiliza');
select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01'), 'abierto');
select lives_ok($$select public.guardar_regla('SINREGLA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]')$$,
  'la contadora crea la regla que faltaba (desde antes de la operación: aún no hay asientos de ese concepto)');
select is(public.contabilizar_pendientes(), '{"procesadas":1,"contabilizadas":1,"pendientes":0}'::jsonb, 'ahora se contabiliza');
select is(pg_temp.lineas(pg_temp.id('p1')), '11 D 15.00 | 42 H 15.00', 'con la regla nueva');
select is(public.contabilizar_pendientes(), '{"procesadas":0,"contabilizadas":0,"pendientes":0}'::jsonb, 'repetir no duplica');
select is(pg_temp.n_asientos(pg_temp.id('p1')), 1, 'un solo asiento');
select lives_ok($$select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01'), 'en_revision')$$, 'sin pendientes se puede revisar');
select lives_ok($$select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01'), 'cerrado')$$, 'y cerrar');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-03-20","lineas":[{"concepto":"HOJA","importe":90}]}')$$), '^P0001: el periodo de la fecha 2025-03-20 está cerrado', 'registrar en un periodo cerrado (función)');
select matches(pg_temp.err($$select pg_temp.od('2025-03-20', 'entrada')$$), '^P0001: el periodo de la fecha 2025-03-20 está cerrado', 'registrar en un periodo cerrado (SQL directo)');
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2025-03-20')$$, pg_temp.id('h4'))), '^P0001: el periodo de la fecha 2025-03-20 está cerrado', 'anular con fecha en un periodo cerrado');
select lives_ok($$select public.guardar_regla('SINREGLA2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"99999","importe":"total"}]')$$,
  'regla con una cuenta que el plan no tiene');
insert into op values ('p2', pg_temp.ro('{"idempotency_key":"k-p2","sentido":"entrada","caja":"ING","fecha":"2025-04-02","lineas":[{"concepto":"SINREGLA2","importe":7}]}'));
select matches((select motivo from public.v_operaciones_pendientes where id = pg_temp.id('p2')), '^la cuenta 99999 no existe en el plan vigente al 2025-04-02', 'pendiente: la cuenta no existe en el plan');
-- Par cancelado: pendiente + anulación en el mismo periodo no quedan pendientes.
insert into op values ('p2x', pg_temp.an(pg_temp.id('p2'), '2025-04-05', 'registrada por error'));
select is((select count(*)::int from public.v_operaciones_pendientes where id in (pg_temp.id('p2'), pg_temp.id('p2x'))), 0, 'pendiente + anulación del mismo periodo: el par queda cancelado');
select is(app.contabilizar_operacion(pg_temp.id('p2')), null, 'contabilizar la cancelada no hace nada');
select is(app.contabilizar_operacion(pg_temp.id('p2x')), null, 'ni su anulación');
select is(pg_temp.n_asientos(pg_temp.id('p2')) + pg_temp.n_asientos(pg_temp.id('p2x')), 0, 'sin asientos');
select is((select sum(case when o.revierte_a is null then o.total else -o.total end) from app.operacion o where o.id in (pg_temp.id('p2'), pg_temp.id('p2x'))), 0.00, 'y el saldo del par suma cero');
select is(public.contabilizar_pendientes() ->> 'procesadas', '0', 'contabilizar_pendientes las ignora');
-- A4: una operación sin asiento solo se anula dentro de su mes (así el mes sigue abierto por sus pendientes y el par se cancela).
insert into op values ('p3', pg_temp.ro('{"idempotency_key":"k-p3","sentido":"entrada","caja":"ING","fecha":"2025-04-10","lineas":[{"concepto":"SINREGLA2","importe":9}]}'));
select matches(pg_temp.err(format($$select pg_temp.an('%s', '2025-05-03', 'otro mes')$$, pg_temp.id('p3'))),
  '^P0001: la operación \d+ aún no tiene asiento: anúlala con una fecha de su mismo mes \(2025-04\) o contabilízala antes', 'A4: anular una pendiente en otro mes se rechaza (RPC)');
select matches(pg_temp.err(format($$select pg_temp.anul_directa('%s', 'ninguno', '2025-05-03')$$, pg_temp.id('p3'))),
  '^P0001: la operación \d+ aún no tiene asiento: anúlala con una fecha de su mismo mes', 'A4: ni por SQL directo');
select is((select count(*)::int from app.operacion where revierte_a = pg_temp.id('p3')), 0, 'A4: p3 sigue sin anulación');
select is((select count(*)::int from public.v_operaciones_pendientes where id = pg_temp.id('p3')), 1, 'p3 queda pendiente');
-- M6: cerrar un fondo no puede dejar fuera operaciones pendientes que lo usan.
savepoint m6;
select public.guardar_centro_costo('F3', 'Fondo 3', '2025-01-01');
insert into op values ('f3', pg_temp.ro('{"idempotency_key":"k-f3","sentido":"entrada","caja":"ING","fecha":"2025-04-12","lineas":[{"concepto":"SINREGLA2","importe":4,"fondo":"F3"}]}'));
select is(pg_temp.n_asientos(pg_temp.id('f3')), 0, 'M6: la operación con fondo F3 queda pendiente');
select matches(pg_temp.err($$select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'F3'), '2025-04-11', 'cierre')$$),
  '^P0001: el fondo tiene operaciones pendientes de contabilizar posteriores al 2025-04-11', 'M6: cerrar el fondo antes de la fecha de una pendiente se rechaza (RPC)');
select matches(pg_temp.err($$update app.centro_costo set vigente_hasta = '2025-04-11' where codigo = 'F3'$$),
  '^P0001: el fondo tiene operaciones pendientes de contabilizar posteriores al 2025-04-11', 'M6: ni por SQL directo');
select lives_ok($$select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'F3'), '2025-04-12', 'cierre')$$, 'M6: cerrar el mismo día de la pendiente sí (sigue vigente)');
rollback to savepoint m6;
select lives_ok($$select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-04-01'), 'en_revision')$$, 'abril en revisión');
select matches(pg_temp.err($$select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-04-01'), 'cerrado')$$),
  '^P0001: el periodo tiene operaciones pendientes', 'abril tiene la pendiente p3 (y no la cancelada)');
select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-04-01'), 'abierto');
select lives_ok($$select public.guardar_regla('SINREGLA2', 'entrada', null, '2025-04-15', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$,
  'versión nueva con cuenta válida, desde el 15-abr (después de la fecha de p3: p3 y la regla vieja siguen sin resolver)');
select is((public.contabilizar_pendientes() ->> 'contabilizadas')::int, 0, 'p3 (10-abr) sigue con la regla vieja y no contabiliza');
select lives_ok($$delete from app.regla_linea where regla_id in (select id from app.regla_contable where concepto_id = (select id from app.concepto where codigo = 'SINREGLA2') and vigente_desde = '2025-04-15');
  delete from app.regla_contable where concepto_id = (select id from app.concepto where codigo = 'SINREGLA2') and vigente_desde = '2025-04-15';
  select public.guardar_regla('SINREGLA2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$,
  'la contadora corrige la regla sin usar (se reemplaza en su misma fecha)');
select is(public.contabilizar_pendientes(), '{"procesadas":1,"contabilizadas":1,"pendientes":0}'::jsonb, 'se contabiliza la original');
-- Ya con asiento, sí se anula en otro mes: la anulación nace contabilizada.
insert into op values ('p3x', pg_temp.an(pg_temp.id('p3'), '2025-05-03', 'otro mes'));
select is(pg_temp.lineas(pg_temp.id('p3')) || ' / ' || pg_temp.lineas(pg_temp.id('p3x')), '11 D 9.00 | 41 H 9.00 / 11 H 9.00 | 41 D 9.00', 'original y espejo');
select is((select a.revierte_a from app.asiento a where a.operacion_id = pg_temp.id('p3x')), (select a.id from app.asiento a where a.operacion_id = pg_temp.id('p3')), 'la anulación revierte el asiento de la original');
select is(pg_temp.cuadre(), '', 'control general tras los pendientes: cada caja = su cuenta en el mayor');

-- ============================================================ primer plan: org B (sin plan)
select pg_temp.admb();
select public.configurar_serie('HR', 'Hojas', 0);
select public.guardar_caja('ING', 'Caja B', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Ahorro B', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja USD B', 'ingresos', 'USD', '15');
select public.guardar_concepto('HOJA', 'Hoja', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('OTRO', 'Otro', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('OTRO', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]');
select public.crear_plan('v0', 'Plan B');
select public.guardar_cuenta((select id from app.plan_cuentas where codigo = 'v0' and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), c, 'Cuenta ' || c, n, cl, i, false, 'BOB', null)
from (values ('1', 'deudora', 'activo', false), ('11', 'deudora', 'activo', true), ('15', 'deudora', 'activo', true), ('4', 'acreedora', 'ingreso', false), ('41', 'acreedora', 'ingreso', true)) v (c, n, cl, i);
insert into op values ('b1', pg_temp.ro('{"idempotency_key":"k-b1","sentido":"entrada","caja":"ING","fecha":"2025-01-15","lineas":[{"concepto":"HOJA","importe":40}]}'));
select is(pg_temp.n_asientos(pg_temp.id('b1')), 0, 'sin plan: la operación se registra y queda pendiente');
-- A6: con operaciones pendientes pero ningún asiento, la caja sí puede cambiar de cuenta (aún no hay plan oficial).
select lives_ok($$select public.guardar_caja('ING', 'Caja B', 'ingresos', 'BOB', '10')$$, 'A6: con una operación pendiente y sin asientos, la caja cambia de cuenta');
select is((select cuenta_codigo from app.caja where codigo = 'ING' and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), '10', 'A6: quedó con la cuenta 10');
select lives_ok($$select public.guardar_caja('ING', 'Caja B', 'ingresos', 'BOB', '11')$$, 'A6: y vuelve a la 11');
-- Una retención en una org sin plan no se valida contra el plan (se resuelve al contabilizar).
savepoint sin_plan;
select is(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-bret","sentido":"salida","caja":"ING","fecha":"2025-01-16","retenciones":[{"cuenta":"99999","importe":1,"respaldo":"x"}],"lineas":[{"concepto":"HOJA","importe":10}]}')$$), 'ok',
  'A4: sin plan vigente, la cuenta de una retención no se valida todavía');
rollback to savepoint sin_plan;
select matches((select motivo from public.v_operaciones_pendientes where id = pg_temp.id('b1')), '^no hay plan de cuentas vigente al 2025-01-15', 'con el motivo «sin plan»');
select matches(pg_temp.err($$select public.activar_plan((select id from app.plan_cuentas where codigo = 'v0' and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), '2025-02-01')$$),
  '^P0001: hay operaciones desde el 2025-01-15: el primer plan debe regir desde esa fecha o antes', 'el primer plan no puede regir después de la operación más antigua (RPC)');
select matches(pg_temp.err($$update app.plan_cuentas set vigente_desde = '2025-02-01', activado_por = 'b0000000-0000-0000-0000-00000000000b' where codigo = 'v0' and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'$$),
  '^P0001: hay operaciones desde el 2025-01-15', 'ni por SQL directo');
select is((select count(*)::int from app.plan_cuentas where vigente_desde is not null and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 0, 'el plan sigue en borrador');
select is(public.activar_plan((select id from app.plan_cuentas where codigo = 'v0' and org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), '2025-01-01'),
  '{"reglas":[{"concepto":"OTRO","sentido":"entrada","moneda":null,"cuenta":"42"}],"cajas":[{"caja":"AHO","cuenta":"12"},{"caja":"IUS","cuenta":"15"}],"deudas":[],"otras":[{"cuenta":"4310103","usos":"el arqueo de caja (faltantes y sobrantes)"},{"cuenta":"6410101","usos":"el arqueo de caja (faltantes y sobrantes)"}]}'::jsonb,
  'activar_plan informa las reglas y cajas que no resuelven en el plan nuevo (incluida la caja cuya cuenta es de otra moneda)');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2024-12-15","lineas":[{"concepto":"HOJA","importe":40}]}')$$),
  '^P0001: la fecha 2024-12-15 es anterior al primer plan de cuentas', 'con plan activo, una fecha anterior al primero no se admite');
select is(public.contabilizar_pendientes(), '{"procesadas":1,"contabilizadas":1,"pendientes":0}'::jsonb, 'con el plan activo, la pendiente se contabiliza');
select is(pg_temp.lineas(pg_temp.id('b1')), '11 D 40.00 | 41 H 40.00', 'con el plan recién activado');
select is(pg_temp.saldo('ING', 'bbbbbbbb-0000-0000-0000-000000000001'), 40.00, 'saldo de la caja de B');
select is(pg_temp.cuadre(), '', 'control general tras el primer plan: cada caja = su cuenta en el mayor');

-- ============================================================ correcciones de revisión: caja contra mayor, residuo, costo, reglas
select pg_temp.adm();
-- C1: la regla no puede desviar el efectivo. Las operaciones que no pasan quedan pendientes con su motivo (se deshacen al final).
savepoint c1;
insert into op values
  ('d1', pg_temp.ro('{"idempotency_key":"k-d1","sentido":"entrada","caja":"ING","fecha":"2025-02-18","lineas":[{"concepto":"DESVIO","importe":90}]}')),
  ('d2', pg_temp.ro('{"idempotency_key":"k-d2","sentido":"entrada","caja":"ING","fecha":"2025-02-18","lineas":[{"concepto":"DESVIO2","importe":90}]}')),
  ('d3', pg_temp.ro('{"idempotency_key":"k-d3","sentido":"entrada","caja":"ING","fecha":"2025-02-18","lineas":[{"concepto":"DESVIO3","importe":90}]}')),
  ('d4', pg_temp.ro('{"idempotency_key":"k-d4","sentido":"salida","caja":"ING","fecha":"2025-02-18","retenciones":[{"cuenta":"22","importe":10,"respaldo":"RET-9"}],"lineas":[{"concepto":"EGSINRET","importe":100}]}'));
select is((select count(*)::int from app.asiento where operacion_id in (pg_temp.id('d1'), pg_temp.id('d2'), pg_temp.id('d3'), pg_temp.id('d4'))), 0, 'C1: ninguna de las cuatro reglas mal armadas generó asiento');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('d1')), '^la regla mueve la caja ING en 0 y la operación en 90\.00$',
  'C1: el asiento no toca la caja (el efectivo iría a otra cuenta)');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('d2')), '^la regla mueve la caja ING en 180\.00 y la operación en 90\.00$',
  'C1: el asiento mueve la caja el doble');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('d3')), '^la regla mueve la caja AHO en 90\.00 y la operación en 0$',
  'C1: el asiento mueve otra caja (la de ahorro) y no la de la operación');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('d4')), '^la operación tiene retenciones y su regla no tiene línea de retención$',
  'C1: con retenciones, la regla debe tener su línea (si no, desaparecerían del pasivo aunque balancee)');
rollback to savepoint c1;
-- C1: la cuenta de una caja debe ser de su moneda. Se simula con SQL directo un plan que cambió la moneda de la cuenta.
savepoint c1m;
select public.guardar_caja('AUS', 'Ahorro USD', 'ahorro', 'USD', '15');
update app.caja set cuenta_codigo = '17' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'AUS';
insert into op values ('aus', pg_temp.ro(format('{"idempotency_key":"k-aus","sentido":"entrada","caja":"AUS","tc":6.96,"fecha":"2025-02-18","persona_id":"%s","lineas":[{"concepto":"AHORRO","importe":5}]}',
  (select id from app.persona where codigo = 'P1'))::jsonb));
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('aus')), '^la cuenta 17 de la caja AUS no es en USD$', 'C1: la cuenta de la caja en USD es en Bs: queda pendiente');
-- A6: con líneas en el libro, la cuenta de una caja ni se cambia ni se asigna a otra.
select matches(pg_temp.err($$select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '19')$$),
  '^P0001: la cuenta 11 de la caja ya tiene líneas en el libro: no se cambia', 'A6: la cuenta de una caja con líneas no se cambia');
select matches(pg_temp.err($$select public.guardar_caja('AUS', 'Ahorro USD', 'ahorro', 'USD', '41')$$),
  '^P0001: la cuenta 41 ya tiene líneas en el libro: no se asigna a una caja', 'A6: ni se asigna una cuenta con líneas');
select is(pg_temp.err($$select public.guardar_caja('AUS', 'Ahorro USD 2', 'ahorro', 'USD', '15')$$), 'ok', 'A6: una cuenta sin líneas, imputable, activa y en USD sí');
rollback to savepoint c1m;
select is((select count(*)::int from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 4, 'las cajas de A siguen siendo 4');
-- A1: residuo de redondeo.
savepoint a1;
insert into op values
  ('r1', pg_temp.ro('{"idempotency_key":"k-r1","sentido":"entrada","caja":"ING","fecha":"2025-02-18","lineas":[{"concepto":"RES","importe":20,"costo_unitario":0.01}]}')),
  ('r2', pg_temp.ro('{"idempotency_key":"k-r2","sentido":"salida","caja":"IUS","caja_destino":"ING","importe_destino":348.01,"tc":6.96,"fecha":"2025-02-18","lineas":[{"concepto":"CAMBIO2","importe":50}]}')),
  ('r3', pg_temp.ro('{"idempotency_key":"k-r3","sentido":"salida","caja":"IUS","tc":7.5,"fecha":"2025-02-18","lineas":[{"concepto":"EGUSD","importe":10}],"retenciones":[{"cuenta":"22","importe":1.01,"respaldo":"RET-4"}]}'));
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('r1')), '^la regla no balancea: diferencia de 0\.01$', 'A1: todo en Bs, cualquier residuo (0,01) es error');
select is(pg_temp.n_asientos(pg_temp.id('r1')), 0, 'A1: y no se ajusta ninguna línea');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('r2')), '^la regla no balancea \(diferencia de 0\.01\) y no hay una línea fuera de las cajas',
  'A1: un cambio con residuo y sin línea de diferencia_cambio no ajusta las cajas: queda pendiente');
select is(pg_temp.lineas(pg_temp.id('r3')), '54 D 75.00 | 13 H 67.43 | 22 H 7.57', 'A1: el residuo (-0,01) va a la línea en Bs (22), no a la mayor en USD (54) ni a la caja (13)');
select results_eq($$select l.importe_me, l.debe from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
    where a.operacion_id = pg_temp.id('r3') and c.codigo = '54'$$, $$values (10.00, 75.00)$$, 'A1: la línea en USD queda intacta: USD 10 = Bs 75.00');
select is(pg_temp.cuadre(), '', 'control general tras el residuo: cada caja = su cuenta en el mayor');
rollback to savepoint a1;
-- A2: el costo es en Bs aunque la venta sea en USD (DEC-07).
savepoint a2;
insert into op values ('mu', pg_temp.ro('{"idempotency_key":"k-mu","sentido":"entrada","caja":"IUS","tc":7,"fecha":"2025-02-18","lineas":[{"concepto":"MATERIAL","cantidad":2,"precio":2.5,"costo_unitario":15}]}'));
select is(pg_temp.lineas(pg_temp.id('mu')), '13 D 35.00 | 42 H 35.00 | 52 D 30.00 | 14 H 30.00', 'A2: venta de USD 5 (Bs 35): el costo 2 x 15 son Bs 30, no se multiplica por el tc');
select is(pg_temp.cuadre(), '', 'control general tras la venta de material en USD: cada caja = su cuenta en el mayor');
rollback to savepoint a2;
-- M4: en generar_asiento, una línea de costo sin costo_unitario es error (no 0). Se registra por SQL directo, que no lo exige.
savepoint m4;
insert into op values ('mn', pg_temp.od('2025-02-18', 'entrada', 'ING', 10, 'MATERIAL', 'MV'));
select is(app.contabilizar_operacion(pg_temp.id('mn')), null, 'M4: una venta de material sin costo (SQL directo) no se contabiliza');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.id('mn')), '^la línea 1 no tiene costo_unitario y la regla genera costo$', 'M4: con su motivo');
rollback to savepoint m4;
-- A5: el control de serie solo aplica a la operación original; una anulación copia a la suya aunque el concepto haya cambiado de serie.
savepoint a5;
insert into op values ('s5', pg_temp.ro('{"idempotency_key":"k-s5","sentido":"entrada","caja":"ING","fecha":"2025-02-18","lineas":[{"concepto":"CSER","importe":10}]}'));
select public.guardar_concepto('CSER', 'CSER', 'ingreso_libre', 'MV', null, false, true);
select is(pg_temp.err(format($$select pg_temp.an('%s', '2025-02-19')$$, pg_temp.id('s5'))), 'ok', 'A5: se anula una operación cuyo concepto cambió de serie');
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-s5b","sentido":"entrada","caja":"ING","fecha":"2025-02-19","lineas":[{"concepto":"CSER","importe":10},{"concepto":"HOJA","importe":10}]}')$$),
  '^P0001: los conceptos de una operación deben ser de una sola serie', 'A5: pero una operación original sigue exigiendo una sola serie');
rollback to savepoint a5;
-- M1 y M7: versiones de regla.
savepoint reglas;
select public.guardar_regla('CONT', 'entrada', null, '2025-05-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select lives_ok($$select public.guardar_regla('CONT', 'entrada', null, '2025-04-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]')$$,
  'M1: una versión anterior a la primera, sin asientos, se admite (recibos de contingencia)');
insert into op values
  ('ct', pg_temp.ro('{"idempotency_key":"k-ct","sentido":"entrada","caja":"ING","fecha":"2025-04-18","contingencia":true,"lineas":[{"concepto":"CONT","importe":10}]}')),
  ('ct2', pg_temp.ro('{"idempotency_key":"k-ct2","sentido":"entrada","caja":"ING","fecha":"2025-05-05","lineas":[{"concepto":"CONT","importe":10}]}'));
select is(pg_temp.lineas(pg_temp.id('ct')) || ' / ' || pg_temp.lineas(pg_temp.id('ct2')), '11 D 10.00 | 42 H 10.00 / 11 D 10.00 | 41 H 10.00', 'M1: el recibo de abril usa la versión del 1-abr y el de mayo la del 1-may');
select matches(pg_temp.err($$select public.guardar_regla('CONT', 'entrada', null, '2025-04-10', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total"}]')$$),
  '^P0001: la versión cubriría asientos del concepto anteriores a la versión del 2025-05-01', 'M1: no si cubre un asiento (18-abr) hasta la versión siguiente (RPC)');
select matches(pg_temp.err($$insert into app.regla_contable (org_id, concepto_id, sentido, vigente_desde) select org_id, id, 'entrada', '2025-04-18' from app.concepto where codigo = 'CONT'$$),
  '^P0001: la versión cubriría asientos del concepto anteriores a la versión del 2025-05-01', 'M1: ni por SQL directo');
select lives_ok($$select public.guardar_regla('CONT', 'entrada', null, '2025-04-19', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total"}]')$$,
  'M1: después del último asiento antes de la versión siguiente sí (el asiento del 5-may es de la versión siguiente y no cuenta)');
select matches(pg_temp.err($$select public.guardar_regla('CONT', 'entrada', null, '2025-05-02', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total"}]')$$),
  '^P0001: la versión debe regir después del último asiento del concepto', 'M1: sin versión siguiente, sigue valiendo la regla de después del último asiento (5-may)');
-- M7: la regla de moneda específica gana siempre, aunque la general tenga una versión más nueva.
select public.guardar_regla('CONT2', 'entrada', 'USD', '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"43","importe":"total"}]');
select public.guardar_regla('CONT2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('CONT2', 'entrada', null, '2025-02-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total"}]');
insert into op values
  ('m7u', pg_temp.ro('{"idempotency_key":"k-m7u","sentido":"entrada","caja":"IUS","tc":7,"fecha":"2025-02-18","lineas":[{"concepto":"CONT2","importe":10}]}')),
  ('m7b', pg_temp.ro('{"idempotency_key":"k-m7b","sentido":"entrada","caja":"ING","fecha":"2025-02-18","lineas":[{"concepto":"CONT2","importe":10}]}'));
select is(pg_temp.lineas(pg_temp.id('m7u')), '13 D 70.00 | 43 H 70.00', 'M7: en USD gana la específica (43) aunque la general sea más nueva (1-feb)');
select is(pg_temp.lineas(pg_temp.id('m7b')), '11 D 10.00 | 44 H 10.00', 'M7: en Bs rige la versión más nueva de la general (44)');
select is(pg_temp.cuadre(), '', 'control general tras las versiones de regla: cada caja = su cuenta en el mayor');
rollback to savepoint reglas;
-- A4: la cuenta de una retención.
savepoint ret;
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-ret1","sentido":"salida","caja":"ING","fecha":"2025-02-18","retenciones":[{"cuenta":"11","importe":5,"respaldo":"x"}],"lineas":[{"concepto":"EGRESO","importe":100}]}')$$),
  '^P0001: la cuenta 11 es de una caja: no puede ser la de una retención', 'A4: la cuenta de una retención no es la de una caja');
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-ret2","sentido":"salida","caja":"ING","fecha":"2025-02-18","retenciones":[{"cuenta":"99999","importe":5,"respaldo":"x"}],"lineas":[{"concepto":"EGRESO","importe":100}]}')$$),
  '^P0001: la cuenta 99999 de la retención no existe en el plan vigente al 2025-02-18', 'A4: debe existir en el plan');
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-ret3","sentido":"salida","caja":"ING","fecha":"2025-02-18","retenciones":[{"cuenta":"2","importe":5,"respaldo":"x"}],"lineas":[{"concepto":"EGRESO","importe":100}]}')$$),
  '^P0001: la cuenta 2 de la retención debe ser imputable y estar activa', 'A4: imputable');
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-ret4","sentido":"salida","caja":"ING","fecha":"2025-02-18","retenciones":[{"cuenta":"24","importe":5,"respaldo":"x"}],"lineas":[{"concepto":"EGRESO","importe":100}]}')$$),
  '^P0001: la cuenta 24 de la retención debe ser imputable y estar activa', 'A4: y activa');
select matches(pg_temp.err($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, '2025-02-18', 'salida', id, 'BOB', 95, 'EG', nextval('sq') from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe) select o.org_id, o.id, 1, (select id from app.concepto where codigo = 'EGRESO'), 100 from app.operacion o where o.numero = currval('sq');
  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, importe, respaldo) select o.org_id, o.id, 1, '12', 5, 'x' from app.operacion o where o.numero = currval('sq')$$),
  '^P0001: la cuenta 12 es de una caja', 'A4: ni por SQL directo');
select is(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"k-ret5","sentido":"salida","caja":"ING","fecha":"2025-02-18","retenciones":[{"cuenta":"22","importe":5,"respaldo":"x"}],"lineas":[{"concepto":"EGRESO","importe":100}]}')$$), 'ok',
  'A4: una cuenta de pasivo imputable y activa sirve');
rollback to savepoint ret;
select is(pg_temp.cuadre(), '', 'control general al cerrar las correcciones: cada caja = su cuenta en el mayor');

-- ============================================================ roles y aislamiento
-- AUX registra por la función (como lo hará AUX-01) y solo lee sus propios recibos.
select pg_temp.aux();
insert into op values ('x1', pg_temp.ro('{"idempotency_key":"k-x1","sentido":"entrada","caja":"ING","fecha":"2025-02-18","lineas":[{"concepto":"HOJA","importe":90}]}'));
select is((select creado_por from app.operacion where id = pg_temp.id('x1')), 'a0000000-0000-0000-0000-00000000000d'::uuid, 'creado_por es el AUX (auth.uid())');
reset role;
select pg_temp.aux();
set local role authenticated;
select is((select count(*)::int from app.operacion), 1, 'AUX solo lee su propio recibo (RLS creado_por = auth.uid())');
select is((select count(*)::int from app.operacion_linea), 1, 'y las líneas de su recibo');
select is((select count(*)::int from app.asiento), 0, 'AUX no lee asientos');
select is((select count(*)::int from app.caja), 0, 'AUX no lee cajas');
select is((select count(*)::int from app.regla_contable) + (select count(*)::int from app.regla_linea), 0, 'AUX no lee reglas');
select is((select count(*)::int from app.operacion_retencion), 0, 'AUX no lee retenciones');
select is((select count(*)::int from public.v_cajas) + (select count(*)::int from public.v_reglas) + (select count(*)::int from public.v_operaciones_pendientes), 0, 'ni las vistas de cajas, reglas y pendientes');
select ok((select count(*) from public.v_conceptos) >= 8, 'AUX lee los conceptos (los necesita para vender)');
select throws_ok($$select public.contabilizar_pendientes()$$, '42501', null, 'AUX no ejecuta contabilizar_pendientes');
select throws_ok($$select public.guardar_caja('Q', 'q', 'ahorro', 'USD', '14')$$, '42501', null, 'AUX no guarda cajas');
select throws_ok($$select public.guardar_concepto('Q', 'q', 'ingreso_libre', 'HR', null, false, true)$$, '42501', null, 'AUX no guarda conceptos');
select throws_ok($$select public.guardar_regla('HOJA', 'entrada', null, '2026-01-01', '[]')$$, '42501', null, 'AUX no guarda reglas');
select throws_ok($$select app.registrar_operacion('{}')$$, '42501', null, 'authenticated no ejecuta registrar_operacion directamente');
select throws_ok($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero) select org_id, '2025-02-17', 'entrada', id, 'BOB', 10, 'HR', 99 from app.caja$$,
  '42501', null, 'authenticated no inserta en operacion');
select throws_ok($$update app.caja set nombre = 'x'$$, '42501', null, 'authenticated no actualiza cajas');
select throws_ok($$delete from app.concepto$$, '42501', null, 'authenticated no borra conceptos');
reset role;
-- CON y ADM leen todo lo de su org.
select pg_temp.con();
set local role authenticated;
select is((select count(*)::int from app.operacion), (select count(*)::int from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'CON ve todas las operaciones de su org (y solo de ella)');
select ok((select count(*) from app.asiento) > 0 and (select count(*) from app.caja) = 4 and (select count(*) from app.regla_linea) > 0, 'CON ve asientos, cajas y reglas');
select is((select count(*)::int from app.operacion_retencion), 3, 'CON ve las retenciones');
select ok((select saldo from public.v_cajas where codigo = 'AHO') = 0, 'v_cajas: saldo de la caja de ahorro (0 tras el egreso)');
select ok((select count(*) from public.v_operaciones_pendientes) = 0, 'sin pendientes');
select lives_ok($$select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13')$$, 'CON guarda cajas');
select ok((select count(*) from public.v_cajas) = 4, 'v_cajas');
reset role;
select pg_temp.adm();
set local role authenticated;
select is((select count(*)::int from app.operacion), (select count(*)::int from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'ADM ve todas las operaciones de su org');
reset role;
-- B no ve nada de A, y A no ve nada de B.
select pg_temp.admb();
set local role authenticated;
select is((select count(*)::int from app.operacion where org_id <> 'bbbbbbbb-0000-0000-0000-000000000001'), 0, 'ADM B no ve operaciones de A');
select is((select count(*)::int from app.caja where org_id <> 'bbbbbbbb-0000-0000-0000-000000000001') + (select count(*)::int from app.concepto where org_id <> 'bbbbbbbb-0000-0000-0000-000000000001')
        + (select count(*)::int from app.regla_contable where org_id <> 'bbbbbbbb-0000-0000-0000-000000000001') + (select count(*)::int from app.operacion_motivo where org_id <> 'bbbbbbbb-0000-0000-0000-000000000001'), 0,
  'ni cajas, conceptos, reglas ni motivos de A');
select is((select count(*)::int from public.v_cajas), 3, 'v_cajas de B: sus 3 cajas');
reset role;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.v_cajas$$, '42501', null, 'anon no lee v_cajas');
select throws_ok($$select * from app.operacion$$, '42501', null, 'anon no lee operacion');
reset role;

-- ============================================================ contabilizar_pendientes: argumentos y bitácora
select pg_temp.adm();
select throws_ok($$select public.contabilizar_pendientes(0)$$, 'P0001', null, 'lote de 0');
select throws_ok($$select public.contabilizar_pendientes(201)$$, 'P0001', null, 'lote de 201');
select throws_ok($$select public.contabilizar_pendientes(null)$$, 'P0001', null, 'lote nulo');
select is(public.contabilizar_pendientes(1) ->> 'procesadas', '0', 'lote de 1 sin pendientes');
select ok(exists (select 1 from app.audit_log where tabla = 'caja' and accion = 'INSERT' and actor = 'a0000000-0000-0000-0000-00000000000a'), 'guardar_caja deja rastro en la bitácora');
select ok(exists (select 1 from app.audit_log where tabla = 'regla_contable' and accion = 'INSERT'), 'y guardar_regla');
select is((select count(*)::int from app.audit_log where tabla = 'operacion_motivo'), 0, 'M3: el motivo de un pendiente no se audita (diagnóstico: cada reintento llenaría la bitácora)');
select is((select count(*)::int from app.audit_log where tabla in ('operacion', 'operacion_linea', 'operacion_retencion')), 0, 'las operaciones no se auditan');

select * from finish();
rollback;
