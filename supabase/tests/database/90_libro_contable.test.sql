begin;
select plan(232);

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
-- Ayudante: con un plan activo, cambiarlo pide el permiso que da el servidor (lo prueba 206).
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol in ('ADM', 'CON');

-- Gestiones 2025..2030 (A) y 2025 (B) con la RPC real.
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select public.abrir_gestion(y) from generate_series(2025, 2030) y;
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select public.abrir_gestion(2025);

-- Planes activos: v0 desde 2025-01-01 y v1 desde 2025-07-01 (A); v0 (B).
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2025-07-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'v0', 'Plan B', '2025-01-01', 'b0000000-0000-0000-0000-00000000000b');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja USD', 'deudora', 'activo', true, false, 'USD'),
  ('13', 'Cuentas por cobrar', 'deudora', 'activo', true, true, 'BOB'),
  ('14', 'Cuenta que se inactiva', 'deudora', 'activo', true, false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingreso 1', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('42', 'Ingreso 2', 'acreedora', 'ingreso', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon);
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
select p.org_id, p.id, '19', 'Solo en B', 'deudora', 'activo', true from app.plan_cuentas p where p.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
insert into app.centro_costo (org_id, codigo, nombre, vigente_desde, vigente_hasta) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'F1', 'Fondo 1', '2025-01-01', null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'F2', 'Fondo 2 (cerrado)', '2025-01-01', '2025-03-31'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'F3', 'Fondo 3', '2025-01-01', null),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'FB', 'Fondo B', '2025-01-01', null);
insert into app.persona (org_id, codigo, nombre, tipo) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'P1', 'Persona 1', 'natural'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'P2', 'Persona 2', 'natural'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'PB', 'Persona B', 'natural');

-- ids para el SQL directo
create temp table k (k text primary key, id uuid);
insert into k select 'v0.' || c.codigo, c.id from app.cuenta c join app.plan_cuentas p on p.id = c.plan_id
  where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v0';
insert into k select 'v1.' || c.codigo, c.id from app.cuenta c join app.plan_cuentas p on p.id = c.plan_id
  where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v1';
insert into k select 'b.' || c.codigo, c.id from app.cuenta c where c.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
insert into k select 'f.' || codigo, id from app.centro_costo;
insert into k select 'p.' || codigo, id from app.persona;

create temp sequence sq start 9000;
create function pg_temp.kid(p text) returns uuid language sql as $$ select id from k where k = p $$;
-- Ejecuta y devuelve 'ok' o 'SQLSTATE: mensaje' (el SAVEPOINT implícito deshace lo fallido).
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
-- Dispara ahora los triggers diferidos y vuelve al modo diferido.
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
-- crear_asiento + flush: el error de balance aparece aquí en vez de en el COMMIT.
create function pg_temp.ca(p_fecha text, p_tipo text, p_lineas text, p_glosa text default 'prueba') returns uuid
language plpgsql as $$
declare v uuid;
begin
  v := app.crear_asiento(p_fecha::date, p_tipo::app.tipo_asiento, p_glosa, p_lineas::jsonb);
  perform pg_temp.flush();
  return v;
end $$;
create function pg_temp.rv(p_id uuid, p_fecha text) returns uuid language plpgsql as $$
declare v uuid;
begin v := app.revertir_asiento(p_id, p_fecha::date, 'reversión'); perform pg_temp.flush(); return v; end $$;
-- Asiento de 2 líneas por SQL directo (100 Debe en c1, 100 Haber en c2), con su flush.
create function pg_temp.directo(p_fecha text, p_tipo text, c1 uuid, c2 uuid, p_fondo uuid default null,
  p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001') returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into app.asiento (org_id, numero, fecha, tipo, glosa) values (p_org, nextval('sq'), p_fecha::date, p_tipo::app.tipo_asiento, 'directo') returning id into v;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, centro_costo_id) values
    (p_org, v, 1, c1, 100, 0, p_fondo), (p_org, v, 2, c2, 0, 100, null);
  perform pg_temp.flush();
  return v;
end $$;
-- Espejo correcto de un asiento, como jsonb de columnas; los casos lo alteran.
create function pg_temp.espejo(p_orig uuid) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('n', n, 'cuenta_id', cuenta_id, 'debe', haber, 'haber', debe, 'importe_me', importe_me,
    'tc', tc, 'centro_costo_id', centro_costo_id, 'persona_id', persona_id) order by n)
  from app.asiento_linea where asiento_id = p_orig $$;
create function pg_temp.rev_directo(p_orig uuid, p_lineas jsonb, p_fecha text default null, p_tipo text default null)
returns uuid language plpgsql as $$
declare v uuid; o app.asiento;
begin
  select * into o from app.asiento where id = p_orig;
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, revierte_a)
  values (o.org_id, nextval('sq'), coalesce(p_fecha::date, o.fecha), coalesce(p_tipo::app.tipo_asiento, o.tipo), 'rev directa', o.id) returning id into v;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc, centro_costo_id, persona_id)
  select o.org_id, v, x.n, x.cuenta_id, x.debe, x.haber, x.importe_me, x.tc, x.centro_costo_id, x.persona_id
  from jsonb_to_recordset(p_lineas) x (n int, cuenta_id uuid, debe numeric, haber numeric, importe_me numeric, tc numeric, centro_costo_id uuid, persona_id uuid);
  perform pg_temp.flush();
  return v;
end $$;

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- ============================================================ guardas estructurales
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'app'::regnamespace
    and p.proname in ('asiento_validar', 'asiento_linea_validar', 'asiento_verificar', 'libro_inmutable', 'plan_cuentas_validar', 'centro_costo_validar')
    and not (p.prosecdef and p.proconfig @> array['search_path=""'])$$,
  'toda función de trigger del libro es SECURITY DEFINER con search_path vacío');
select is_empty($$select f::text from unnest(array[
    'app.crear_asiento(date, app.tipo_asiento, text, jsonb)', 'app.revertir_asiento(uuid, date, text, uuid)',
    'app.insertar_asiento(date, app.tipo_asiento, text, uuid, jsonb, uuid)', 'app.num_json(jsonb, text, int)',
    'app.asiento_validar()', 'app.asiento_linea_validar()', 'app.asiento_verificar()', 'app.libro_inmutable()',
    'app.plan_cuentas_validar()', 'app.centro_costo_validar()', 'app.bloquear_plan_compartido(uuid)', 'app.hoy(uuid)',
    'app.plan_vigente(uuid, date)', 'app.exigir_periodo_abierto(uuid, date)']::regprocedure[]) f
    where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')$$,
  'ni authenticated ni anon ejecutan las funciones del libro');
select is((select provolatile::text from pg_proc where oid = 'app.plan_vigente(uuid, date)'::regprocedure), 'v',
  'plan_vigente(org, fecha) es VOLATILE (un STABLE reutilizaría el snapshot del llamador)');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.asiento'::regclass, 'app.asiento_linea'::regclass)
    and t.tgname in ('inmutable', 'inmutable_truncar') and t.tgenabled = 'A'), 4, 'inmutabilidad ENABLE ALWAYS en ambas tablas');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.asiento'::regclass, 'app.asiento_linea'::regclass)
    and t.tgname = 'asiento_balance' and t.tgdeferrable and t.tginitdeferred), 2, 'trigger de balance diferido en asiento y en asiento_linea');
select is_empty($$select 1 from pg_trigger t where t.tgrelid in ('app.asiento'::regclass, 'app.asiento_linea'::regclass)
    and t.tgfoid = 'app.auditar'::regproc$$, 'asiento y asiento_linea no se auditan (excepción explícita)');
select ok((select bool_and(relrowsecurity) from pg_class where oid in ('app.asiento'::regclass, 'app.asiento_linea'::regclass)), 'RLS activa en ambas tablas');

-- ============================================================ crear_asiento: camino feliz y numeración
select is(pg_temp.err($$insert into k select 'a1', pg_temp.ca('2025-02-10', 'ingreso',
  '[{"cuenta":"11","debe":100,"glosa":"caja"},{"cuenta":"41","haber":100,"centro_costo":"F1"}]', '  venta  ')$$), 'ok', 'asiento de 2 líneas');
select results_eq($$select numero, tipo::text, glosa, creado_por, revierte_a is null from app.asiento where id = pg_temp.kid('a1')$$,
  $$values (1::bigint, 'ingreso', 'venta', 'a0000000-0000-0000-0000-00000000000a'::uuid, true)$$, 'número 1, glosa recortada, autor');
select results_eq($$select n, debe, haber, centro_costo_id, glosa from app.asiento_linea where asiento_id = pg_temp.kid('a1') order by n$$,
  $$values (1, 100.00, 0.00, null::uuid, 'caja'), (2, 0.00, 100.00, pg_temp.kid('f.F1'), null::text)$$, 'líneas por orden del arreglo');
select results_eq($$select codigo, nombre, ultimo from app.serie where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'AS'$$,
  $$values ('AS', 'Asientos', 1::bigint)$$, 'la serie AS se crea sola');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":100},{"cuenta":"41","haber":90}]')$$),
  '^P0001: .*no balancea', 'desbalanceado: rechazado por función');
select is(pg_temp.err($$insert into k select 'a2', pg_temp.ca('2025-02-10', 'egreso', '[{"cuenta":"41","debe":10.5},{"cuenta":"11","haber":10.50}]')$$), 'ok', 'segundo asiento');
select is((select numero from app.asiento where id = pg_temp.kid('a2')), 2::bigint, 'el fallido devolvió su número: el siguiente es 2');
select is((select txid = pg_current_xact_id() and created_at = now() from app.asiento where id = pg_temp.kid('a1')), true, 'txid y created_at fijados por el trigger');
create function pg_temp.forjado() returns void language plpgsql as $$
declare v boolean;
begin
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, txid, created_at) values
    ('aaaaaaaa-0000-0000-0000-000000000001', 9990, '2025-02-10', 'ingreso', 'x', '1', '2000-01-01');
  select txid = pg_current_xact_id() and created_at = now() into v from app.asiento where numero = 9990;
  raise exception 'forjado:%', v;
end $$;
create function pg_temp.forjado_autor() returns void language plpgsql as $$
declare v boolean;
begin
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, creado_por) values
    ('aaaaaaaa-0000-0000-0000-000000000001', 9989, '2025-02-10', 'ingreso', 'x', 'b0000000-0000-0000-0000-00000000000b');
  select creado_por = auth.uid() into v from app.asiento where numero = 9989;
  raise exception 'forjado:%', v;
end $$;
select is(pg_temp.err($$select pg_temp.forjado()$$), 'P0001: forjado:t', 'un txid o created_at falsos se pisan en el trigger');
select is(pg_temp.err($$select pg_temp.forjado_autor()$$), 'P0001: forjado:t', 'un creado_por falso se pisa con auth.uid()');

-- ============================================================ argumentos de crear_asiento
select matches(pg_temp.err($$select app.crear_asiento('2025-02-10', 'ingreso', '  ', '[]')$$), '^P0001: la glosa', 'glosa obligatoria');
select matches(pg_temp.err($$select app.crear_asiento(null, 'ingreso', 'g', '[]')$$), '^P0001: ', 'fecha obligatoria');
select matches(pg_temp.err($$select app.crear_asiento('2025-02-10', 'ingreso', 'g', '{}')$$), '^P0001: las líneas', 'líneas no es lista');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":1,"foo":1},{"cuenta":"41","haber":1}]')$$),
  '^P0001: .*clave desconocida foo', 'clave desconocida');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":1,"plan":"v0"},{"cuenta":"41","haber":1}]')$$),
  '^P0001: .*plan solo', 'plan solo en traspaso_plan');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"77","debe":1},{"cuenta":"41","haber":1}]')$$),
  '^P0002: .*cuenta 77', 'cuenta inexistente: P0002');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":1,"centro_costo":"ZZ"},{"cuenta":"41","haber":1}]')$$),
  '^P0002: .*fondo ZZ', 'fondo inexistente: P0002');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":"NaN"},{"cuenta":"41","haber":1}]')$$),
  '^P0001: debe debe ser un número', 'NaN como texto rechazado');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":"Infinity"},{"cuenta":"41","haber":1}]')$$),
  '^P0001: debe debe ser un número', 'Infinity como texto rechazado');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":10.005},{"cuenta":"41","haber":10.01}]')$$),
  '^P0001: debe admite como máximo 2 decimales', 'más de 2 decimales: error, no redondeo');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":1e20},{"cuenta":"41","haber":1}]')$$),
  '^P0001: debe fuera de rango', 'fuera de rango');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":-5},{"cuenta":"41","haber":5}]')$$),
  '^P0001: debe fuera de rango', 'negativo');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":10,"haber":10},{"cuenta":"41","haber":10}]')$$),
  '^P0001: .*Debe o Haber', 'Debe y Haber a la vez (función)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11"},{"cuenta":"41","haber":10}]')$$),
  '^P0001: .*Debe o Haber', 'sin Debe ni Haber (función)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":1,"persona_id":"xx"},{"cuenta":"41","haber":1}]')$$),
  '^P0001: .*persona_id', 'persona_id inválido');

-- ============================================================ balance, mínimo de líneas, asiento sin líneas
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":100}]')$$), '^P0001: .*menos de 2 líneas', 'una sola línea (función)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[]')$$), '^P0001: .*menos de 2 líneas', 'asiento sin líneas (función)');
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 9991, '2025-02-10', 'ingreso', 'x'); select pg_temp.flush()$$),
  '^P0001: .*menos de 2 líneas', 'asiento sin líneas (SQL directo)');
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', 9992, '2025-02-10', 'ingreso', 'x');
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber) select org_id, id, 1, pg_temp.kid('v0.11'), 100, 0 from app.asiento where numero = 9992;
  select pg_temp.flush()$$), '^P0001: .*menos de 2 líneas', 'una línea (SQL directo)');
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', 9993, '2025-02-10', 'ingreso', 'x');
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber) select org_id, id, n, pg_temp.kid(c), d, h from app.asiento,
    (values (1, 'v0.11', 100, 0), (2, 'v0.41', 0, 99)) v (n, c, d, h) where numero = 9993;
  select pg_temp.flush()$$), '^P0001: .*no balancea', 'desbalanceado (SQL directo)');
select lives_ok($$select pg_temp.directo('2025-02-10', 'ingreso', pg_temp.kid('v0.11'), pg_temp.kid('v0.41'))$$, 'balanceado (SQL directo) pasa');
-- Línea añadida tras SET CONSTRAINTS ALL IMMEDIATE: el trigger de asiento_linea la verifica.
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', 9994, '2025-02-10', 'ingreso', 'x');
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber) select org_id, id, n, pg_temp.kid(c), d, h from app.asiento,
    (values (1, 'v0.11', 100, 0), (2, 'v0.41', 0, 100)) v (n, c, d, h) where numero = 9994;
  set constraints all immediate;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber) select org_id, id, 3, pg_temp.kid('v0.11'), 5, 0 from app.asiento where numero = 9994$$),
  '^P0001: .*no balancea', 'línea añadida tras SET CONSTRAINTS IMMEDIATE: verificada por el trigger de asiento_linea');
set constraints all deferred;
-- Línea añadida en otra transacción: se simula un asiento previo con un txid ajeno (replica salta el BEFORE).
set local session_replication_role = replica;
insert into app.asiento (org_id, numero, fecha, tipo, glosa, txid) values ('aaaaaaaa-0000-0000-0000-000000000001', 9995, '2025-02-10', 'ingreso', 'ajeno', '1');
set local session_replication_role = origin;
select matches(pg_temp.err($$insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber)
  select org_id, id, 1, pg_temp.kid('v0.11'), 5, 0 from app.asiento where numero = 9995$$),
  '^P0001: las líneas solo se agregan', 'línea de otra transacción (txid distinto): rechazada');

-- ============================================================ Debe y Haber, importes (SQL directo)
-- Cada fila se inserta con un asiento de apoyo; las CHECK fallan antes que los triggers diferidos.
create function pg_temp.linea(p_debe text, p_haber text, p_me text default null, p_tc text default null, p_cuenta text default 'v0.11')
returns void language plpgsql as $$
declare v uuid;
begin
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, txid) values ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-10', 'ingreso', 'x', pg_current_xact_id()) returning id into v;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc)
  values ('aaaaaaaa-0000-0000-0000-000000000001', v, 1, pg_temp.kid(p_cuenta), p_debe::numeric, p_haber::numeric, p_me::numeric, p_tc::numeric);
end $$;
select matches(pg_temp.err($$select pg_temp.linea('10', '10')$$), '^23514: ', 'Debe y Haber a la vez (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('0', '0')$$), '^23514: ', 'ni Debe ni Haber (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('-1', '0')$$), '^23514: ', 'importe negativo (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('NaN', '0')$$), '^23514: ', 'NaN (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('Infinity', '0')$$), '^(23514|22003): ', 'Infinity (SQL directo)');
-- Las CHECK de moneda solo reciben filas si el trigger BEFORE se salta (replica): son la red de seguridad.
set local session_replication_role = replica;
select matches(pg_temp.err($$select pg_temp.linea('1', '0', '5', null)$$), '^23514: ', 'importe_me sin tc (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('1', '0', null, '6.96')$$), '^23514: ', 'tc sin importe_me (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('1', '0', '5', '0')$$), '^23514: ', 'tc cero (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('1', '0', '5', 'NaN')$$), '^23514: ', 'tc NaN (SQL directo)');
select matches(pg_temp.err($$select pg_temp.linea('1', '0', '-5', '6.96', 'v0.12')$$), '^23514: ', 'importe_me negativo (SQL directo)');
set local session_replication_role = origin;

-- ============================================================ moneda: la cuenta manda
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":696},{"cuenta":"41","haber":696}]')$$),
  '^P0001: .*USD: exige importe_me y tc', 'cuenta USD sin importe_me ni tc (función)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":696,"importe_me":100},{"cuenta":"41","haber":696}]')$$),
  '^P0001: .*exige importe_me y tc|^23514', 'cuenta USD con importe_me sin tc (función)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":696,"importe_me":100,"tc":6.96},{"cuenta":"41","haber":696}]')$$),
  '^P0001: .*es en Bs', 'cuenta Bs con importe_me y tc (función)');
select is(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":696,"importe_me":100,"tc":6.96},{"cuenta":"41","haber":696}]')$$), 'ok', 'cuenta USD correcta');
-- Borde: tc 7, me 100 => 700; tolerancia 0,005 * 7 + 0,01 = 0,045.
select is(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":700.04,"importe_me":100,"tc":7},{"cuenta":"41","haber":700.04}]')$$), 'ok', 'dentro de la tolerancia (0,04 < 0,045)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":700.05,"importe_me":100,"tc":7},{"cuenta":"41","haber":700.05}]')$$),
  '^P0001: .*no coincide con importe_me', 'fuera de la tolerancia (0,05 > 0,045)');
-- Borde exacto: tc 2, me 50 => 100; tolerancia 0,02.
select is(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":100.02,"importe_me":50,"tc":2},{"cuenta":"41","haber":100.02}]')$$), 'ok', 'justo en el borde (+0,02)');
select is(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","haber":99.98,"importe_me":50,"tc":2},{"cuenta":"41","debe":99.98}]')$$), 'ok', 'justo en el borde (-0,02)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":100.03,"importe_me":50,"tc":2},{"cuenta":"41","haber":100.03}]')$$),
  '^P0001: .*no coincide con importe_me', 'un centavo sobre el borde');
-- importe_me = 0 solo en ajuste, apertura, cierre y traspaso_plan.
select matches(pg_temp.err(format($$select pg_temp.ca('2025-02-10', %L, '[{"cuenta":"12","debe":0.04,"importe_me":0,"tc":6.96},{"cuenta":"41","haber":0.04}]')$$, t)),
  '^P0001: importe_me = 0 solo', 'importe_me = 0 rechazado en ' || t)
from unnest(array['ingreso', 'egreso', 'traspaso']) t;
select is(pg_temp.err(format($$select pg_temp.ca('2025-02-10', %L, '[{"cuenta":"12","debe":0.04,"importe_me":0,"tc":6.96},{"cuenta":"41","haber":0.04}]')$$, t)),
  'ok', 'importe_me = 0 admitido en ' || t)
from unnest(array['ajuste', 'apertura', 'cierre']) t;
select is(pg_temp.err($$select pg_temp.ca('2025-02-10', 'traspaso_plan', '[{"cuenta":"12","plan":"v0","debe":0.04,"importe_me":0,"tc":6.96},{"cuenta":"41","plan":"v1","haber":0.04}]')$$),
  'ok', 'importe_me = 0 admitido en traspaso_plan (y usa cuentas de dos planes)');
-- Con importe_me = 0 no rige la tolerancia contra importe_me × tc: un ajuste de Bs 50 pasa.
select is(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ajuste', '[{"cuenta":"12","debe":50,"importe_me":0,"tc":6.96},{"cuenta":"41","haber":50}]')$$),
  'ok', 'ajuste con importe_me = 0 y diferencia en Bs de 50');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":50,"importe_me":0,"tc":6.96},{"cuenta":"41","haber":50}]')$$),
  '^P0001: importe_me = 0 solo', 'ME = 0 con importe real sigue vedado en ingreso');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ajuste', '[{"cuenta":"12","debe":50,"importe_me":1,"tc":6.96},{"cuenta":"41","haber":50}]')$$),
  '^P0001: .*no coincide con importe_me', 'con importe_me > 0 la tolerancia sigue vigente');
-- tc con tope 1000.
select is(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":1000,"importe_me":1,"tc":1000},{"cuenta":"41","haber":1000}]')$$), 'ok', 'tc = 1000 (el tope) pasa');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"12","debe":1000.01,"importe_me":1,"tc":1000.01},{"cuenta":"41","haber":1000.01}]')$$),
  '^23514: ', 'tc sobre el tope de 1000: CHECK');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'traspaso_plan', '[{"cuenta":"12","debe":1,"importe_me":0,"tc":6.96},{"cuenta":"41","haber":1}]')$$),
  '^P0001: .*exige el plan', 'traspaso_plan exige el plan en cada línea');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'traspaso_plan', '[{"cuenta":"11","plan":"zz","debe":1},{"cuenta":"41","plan":"v1","haber":1}]')$$),
  '^P0002: .*plan zz', 'plan inexistente en traspaso_plan');
-- SQL directo: ME = 0 por tipo.
create function pg_temp.usd0(p_tipo text) returns void language plpgsql as $$
declare v uuid;
begin
  insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', nextval('sq'), '2025-02-10', p_tipo::app.tipo_asiento, 'x') returning id into v;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc) values
    ('aaaaaaaa-0000-0000-0000-000000000001', v, 1, pg_temp.kid('v0.12'), 0.04, 0, 0, 6.96),
    ('aaaaaaaa-0000-0000-0000-000000000001', v, 2, pg_temp.kid('v0.41'), 0, 0.04, null, null);
  perform pg_temp.flush();
end $$;
select matches(pg_temp.err(format($$select pg_temp.usd0(%L)$$, t)), '^P0001: importe_me = 0 solo', 'ME = 0 rechazado en ' || t || ' (SQL directo)')
from unnest(array['ingreso', 'egreso', 'traspaso']) t;
select is(pg_temp.err(format($$select pg_temp.usd0(%L)$$, t)), 'ok', 'ME = 0 admitido en ' || t || ' (SQL directo)')
from unnest(array['ajuste', 'apertura', 'cierre', 'traspaso_plan']) t;

-- ============================================================ cuenta: imputable, activa, plan vigente, fondo vigente
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"1","debe":1},{"cuenta":"41","haber":1}]')$$),
  '^P0001: .*no es imputable', 'cuenta no imputable (función)');
select matches(pg_temp.err($$select pg_temp.directo('2025-02-10', 'ingreso', pg_temp.kid('v0.1'), pg_temp.kid('v0.41'))$$),
  '^P0001: .*no es imputable', 'cuenta no imputable (SQL directo)');
-- Para probar la reversión exenta: asiento con cuenta 14 y fondo F2 (aún válidos el 15-mar), luego se inactiva 14.
select is(pg_temp.err($$insert into k select 'r0', pg_temp.ca('2025-03-15', 'ingreso',
  '[{"cuenta":"14","debe":50,"centro_costo":"F2"},{"cuenta":"41","haber":50}]')$$), 'ok', 'asiento con cuenta 14 y fondo F2 (vigentes el 15-mar)');
update app.cuenta set activa = false where id = pg_temp.kid('v0.14');
select matches(pg_temp.err(format($$select pg_temp.ca('2025-05-10', %L, '[{"cuenta":"14","debe":10},{"cuenta":"41","haber":10}]')$$, t)),
  '^P0001: la cuenta 14 está inactiva', 'cuenta inactiva rechazada en ' || t)
from unnest(array['ingreso', 'egreso', 'traspaso', 'ajuste', 'apertura']) t;
select is(pg_temp.err($$select pg_temp.ca('2025-05-10', 'cierre', '[{"cuenta":"14","debe":10},{"cuenta":"41","haber":10}]')$$), 'ok', 'cuenta inactiva: cierre exento');
select is(pg_temp.err($$select pg_temp.ca('2025-05-10', 'traspaso_plan', '[{"cuenta":"14","plan":"v0","debe":10},{"cuenta":"41","plan":"v1","haber":10}]')$$), 'ok', 'cuenta inactiva: traspaso_plan exento');
select matches(pg_temp.err($$select pg_temp.directo('2025-05-10', 'ingreso', pg_temp.kid('v0.14'), pg_temp.kid('v0.41'))$$),
  '^P0001: la cuenta 14 está inactiva', 'cuenta inactiva (SQL directo)');
-- Plan vigente: v1 rige desde 2025-07-01; el 10-may rige v0.
select matches(pg_temp.err(format($$select pg_temp.directo('2025-05-10', %L, pg_temp.kid('v1.11'), pg_temp.kid('v1.41'))$$, t)),
  '^P0001: la cuenta 11 no es del plan vigente', 'cuenta de otro plan rechazada en ' || t)
from unnest(array['ingreso', 'egreso', 'traspaso', 'ajuste', 'apertura', 'cierre']) t;
select is(pg_temp.err($$select pg_temp.directo('2025-05-10', 'traspaso_plan', pg_temp.kid('v1.11'), pg_temp.kid('v0.41'))$$), 'ok', 'cuentas de dos planes: traspaso_plan exento');
select is(pg_temp.err($$select pg_temp.directo('2025-08-10', 'ingreso', pg_temp.kid('v1.11'), pg_temp.kid('v1.41'))$$), 'ok', 'a partir del 1-jul rige v1');
select matches(pg_temp.err($$select pg_temp.directo('2025-08-10', 'ingreso', pg_temp.kid('v0.11'), pg_temp.kid('v1.41'))$$),
  '^P0001: la cuenta 11 no es del plan vigente', 'v0 ya no rige el 10-ago');
-- Fondo vigente: F2 cerró el 31-mar.
select matches(pg_temp.err(format($$select pg_temp.directo('2025-05-10', %L, pg_temp.kid('v0.11'), pg_temp.kid('v0.41'), pg_temp.kid('f.F2'))$$, t)),
  '^P0001: el fondo F2 no está vigente', 'fondo cerrado rechazado en ' || t)
from unnest(array['ingreso', 'egreso', 'traspaso', 'ajuste', 'apertura']) t;
select is(pg_temp.err(format($$select pg_temp.directo('2025-05-10', %L, pg_temp.kid('v0.11'), pg_temp.kid('v0.41'), pg_temp.kid('f.F2'))$$, t)),
  'ok', 'fondo cerrado: ' || t || ' exento')
from unnest(array['cierre', 'traspaso_plan']) t;
select matches(pg_temp.err($$select pg_temp.ca('2025-05-10', 'ingreso', '[{"cuenta":"11","debe":1,"centro_costo":"F2"},{"cuenta":"41","haber":1}]')$$),
  '^P0001: el fondo F2 no está vigente', 'fondo cerrado (función)');

-- ============================================================ auxiliar obligatorio y persona
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"13","debe":10},{"cuenta":"41","haber":10}]')$$),
  '^P0001: la cuenta 13 exige persona', 'requiere_auxiliar sin persona (función)');
select matches(pg_temp.err($$select pg_temp.directo('2025-02-10', 'ingreso', pg_temp.kid('v0.13'), pg_temp.kid('v0.41'))$$),
  '^P0001: la cuenta 13 exige persona', 'requiere_auxiliar sin persona (SQL directo)');
select is(pg_temp.err(format($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"13","debe":10,"persona_id":"%s"},{"cuenta":"41","haber":10}]')$$, pg_temp.kid('p.P1'))),
  'ok', 'requiere_auxiliar con persona');

-- ============================================================ aislamiento entre orgs
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is(pg_temp.err($$insert into k select 'b1', pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":10},{"cuenta":"41","haber":10}]')$$), 'ok', 'B crea su asiento');
select is((select numero from app.asiento where id = pg_temp.kid('b1')), 1::bigint, 'la serie AS de B es propia: empieza en 1');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"19","debe":10},{"cuenta":"41","haber":10}]')$$),
  '^P0002: .*cuenta 19', 'cuenta solo de B (función)');
select matches(pg_temp.err($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":10,"centro_costo":"FB"},{"cuenta":"41","haber":10}]')$$),
  '^P0002: .*fondo FB', 'fondo de B (función)');
select matches(pg_temp.err(format($$select pg_temp.ca('2025-02-10', 'ingreso', '[{"cuenta":"11","debe":10,"persona_id":"%s"},{"cuenta":"41","haber":10}]')$$, pg_temp.kid('p.PB'))),
  '^P0002: persona no encontrada', 'persona de B (función)');
select matches(pg_temp.err($$select pg_temp.directo('2025-02-10', 'ingreso', pg_temp.kid('b.11'), pg_temp.kid('v0.41'))$$),
  '^P0002: cuenta no encontrada', 'cuenta de B en un asiento de A (SQL directo)');
select matches(pg_temp.err($$select pg_temp.directo('2025-02-10', 'ingreso', pg_temp.kid('v0.11'), pg_temp.kid('v0.41'), pg_temp.kid('f.FB'))$$),
  '^P0002: fondo no encontrado', 'fondo de B en un asiento de A (SQL directo)');
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', 9996, '2025-02-10', 'ingreso', 'x');
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, persona_id) select org_id, id, 1, pg_temp.kid('v0.11'), 1, 0, pg_temp.kid('p.PB') from app.asiento where numero = 9996$$),
  '^P0002: persona no encontrada', 'persona de B en un asiento de A (SQL directo)');
select matches(pg_temp.err($$select app.revertir_asiento(pg_temp.kid('b1'), '2025-03-01', 'x')$$), '^P0002: asiento no encontrado', 'revertir el asiento de B (función): P0002');

-- ============================================================ reversión: función
select is(pg_temp.err($$insert into k select 'o2', pg_temp.ca('2025-02-12', 'egreso', '[{"cuenta":"41","debe":30,"glosa":"x"},{"cuenta":"11","haber":30}]')$$), 'ok', 'asiento a revertir');
select matches(pg_temp.err($$select pg_temp.rv(pg_temp.kid('o2'), '2025-02-11')$$), '^P0001: la reversión no puede ser anterior', 'reversión con fecha anterior (función)');
select is(pg_temp.err($$insert into k select 'r2', pg_temp.rv(pg_temp.kid('o2'), '2025-02-12')$$), 'ok', 'reversión el mismo día');
select results_eq($$select a.tipo::text, a.revierte_a, l.n, l.cuenta_id, l.debe, l.haber, l.glosa from app.asiento a join app.asiento_linea l on l.asiento_id = a.id
    where a.id = pg_temp.kid('r2') order by l.n$$,
  $$values ('egreso', pg_temp.kid('o2'), 1, pg_temp.kid('v0.41'), 0.00, 30.00, 'x'), ('egreso', pg_temp.kid('o2'), 2, pg_temp.kid('v0.11'), 30.00, 0.00, null::text)$$,
  'la reversión conserva el tipo y es el espejo');
select matches(pg_temp.err($$select pg_temp.rv(pg_temp.kid('o2'), '2025-02-20')$$), '^P0001: el asiento \d+ ya fue revertido', 'doble reversión: P0001 legible');
select matches(pg_temp.err($$select pg_temp.rv(pg_temp.kid('r2'), '2025-02-20')$$), '^P0001: una reversión no se revierte', 'reversión de reversión (función)');
select matches(pg_temp.err($$select app.revertir_asiento(pg_temp.kid('o2'), '2025-02-20', ' ')$$), '^P0001: ', 'reversión sin glosa');
select matches(pg_temp.err($$select app.revertir_asiento('00000000-0000-0000-0000-000000000000', '2025-02-20', 'x')$$), '^P0002: ', 'reversión de un asiento inexistente');
-- Reversión con cuenta ya inactiva, fondo ya cerrado y plan ya reemplazado: exenta.
select is(pg_temp.err($$insert into k select 'r0r', pg_temp.rv(pg_temp.kid('r0'), '2025-08-05')$$), 'ok', 'reversión exenta: cuenta 14 inactiva, fondo F2 cerrado, plan v0 ya reemplazado');
-- Reversión de un asiento USD con importe_me = 0 (cierre).
select is(pg_temp.err($$insert into k select 'c0', pg_temp.ca('2025-02-14', 'cierre', '[{"cuenta":"12","debe":0.04,"importe_me":0,"tc":6.96},{"cuenta":"41","haber":0.04}]')$$), 'ok', 'cierre con ME = 0');
select is(pg_temp.err($$select pg_temp.rv(pg_temp.kid('c0'), '2025-02-14')$$), 'ok', 'su reversión conserva ME = 0');

-- ============================================================ reversión: espejo por SQL directo
select is(pg_temp.err($$insert into k select 'o3', pg_temp.ca('2025-02-12', 'ingreso', format('[
  {"cuenta":"12","debe":695.97,"importe_me":100,"tc":6.96,"centro_costo":"F1","persona_id":"%s"},
  {"cuenta":"41","haber":400,"centro_costo":"F1"},
  {"cuenta":"42","haber":295.97}]', pg_temp.kid('p.P1')))$$), 'ok', 'original de 3 líneas con ME, TC, fondo y persona');
create function pg_temp.alterar(p_campo text) returns uuid language plpgsql as $$
declare m jsonb := pg_temp.espejo(pg_temp.kid('o3')); o uuid := pg_temp.kid('o3'); f text := null; t text := null;
begin
  case p_campo
    when 'cuenta' then m := jsonb_set(m, '{1,cuenta_id}', to_jsonb(pg_temp.kid('v0.42')));
    when 'sin invertir' then m := (select jsonb_agg(e || jsonb_build_object('debe', e -> 'haber', 'haber', e -> 'debe')) from jsonb_array_elements(m) e);
    when 'importe' then m := jsonb_set(jsonb_set(m, '{1,debe}', '401'), '{2,debe}', '294.97');
    when 'importe_me' then m := jsonb_set(m, '{0,importe_me}', '99.99');
    when 'tc' then m := jsonb_set(m, '{0,tc}', '6.9601');
    when 'fondo' then m := jsonb_set(m, '{1,centro_costo_id}', to_jsonb(pg_temp.kid('f.F3')));
    when 'fondo nulo' then m := jsonb_set(m, '{1,centro_costo_id}', 'null');
    when 'persona' then m := jsonb_set(m, '{0,persona_id}', to_jsonb(pg_temp.kid('p.P2')));
    when 'persona nula' then m := jsonb_set(m, '{0,persona_id}', 'null');
    when 'menos líneas' then m := jsonb_build_array(m -> 0, jsonb_build_object('n', 2, 'cuenta_id', pg_temp.kid('v0.41'), 'debe', 695.97, 'haber', 0));
    when 'más líneas' then m := m || jsonb_build_array(jsonb_build_object('n', 4, 'cuenta_id', pg_temp.kid('v0.41'), 'debe', 1, 'haber', 0),
                                                       jsonb_build_object('n', 5, 'cuenta_id', pg_temp.kid('v0.41'), 'haber', 1, 'debe', 0));
    when 'numeración' then m := (select jsonb_agg(jsonb_set(e, '{n}', to_jsonb((e ->> 'n')::int + 1))) from jsonb_array_elements(m) e);
    when 'fecha anterior' then f := '2025-02-11';
    when 'tipo' then t := 'egreso';
    else null;
  end case;
  return pg_temp.rev_directo(o, m, f, t);
end $$;
select matches(pg_temp.err(format($$select pg_temp.alterar(%L)$$, c)), '^P0001: ', 'espejo alterado: ' || c)
from unnest(array['cuenta', 'sin invertir', 'importe', 'importe_me', 'tc', 'fondo', 'fondo nulo', 'persona', 'persona nula',
                  'menos líneas', 'más líneas', 'numeración', 'fecha anterior', 'tipo']) c;
select is((select count(*)::int from app.asiento where revierte_a = pg_temp.kid('o3')), 0, 'ninguna reversión alterada quedó guardada');
select is(pg_temp.err($$insert into k select 'r3', pg_temp.alterar('exacto')$$), 'ok', 'el espejo exacto por SQL directo pasa');
select matches(pg_temp.err($$select pg_temp.alterar('exacto')$$), '^23505: ', 'doble reversión por SQL directo: índice único');
select matches(pg_temp.err($$select pg_temp.rv(pg_temp.kid('o3'), '2025-03-01')$$), '^P0001: el asiento \d+ ya fue revertido', 'doble reversión por función tras la directa');
select matches(pg_temp.err($$select pg_temp.rev_directo(pg_temp.kid('r3'), pg_temp.espejo(pg_temp.kid('r3')))$$),
  '^P0001: una reversión no se revierte', 'reversión de reversión (SQL directo)');
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa, revierte_a) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 9997, '2025-02-10', 'ingreso', 'x', pg_temp.kid('b1'))$$), '^23503: ', 'revierte_a de otra org: la FK compuesta lo rechaza (SQL directo)');

-- ============================================================ periodo, fecha futura y zona horaria
select is(pg_temp.err($$insert into k select 'o4', pg_temp.ca('2025-02-13', 'ingreso', '[{"cuenta":"11","debe":3},{"cuenta":"41","haber":3}]')$$), 'ok', 'asiento para revertir en periodo cerrado');
update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-11-01';
select matches(pg_temp.err($$select pg_temp.ca('2025-11-10', 'ingreso', '[{"cuenta":"11","debe":1},{"cuenta":"41","haber":1}]')$$),
  '^P0001: el periodo de la fecha 2025-11-10 está cerrado', 'periodo cerrado (función)');
select matches(pg_temp.err($$select pg_temp.directo('2025-11-10', 'ingreso', pg_temp.kid('v1.11'), pg_temp.kid('v1.41'))$$),
  '^P0001: el periodo de la fecha 2025-11-10 está cerrado', 'periodo cerrado (SQL directo)');
select matches(pg_temp.err($$select pg_temp.rv(pg_temp.kid('o4'), '2025-11-20')$$), '^P0001: el periodo', 'reversión en periodo cerrado');
update app.periodo set estado = 'en_revision' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-11-01';
select matches(pg_temp.err($$select pg_temp.ca('2025-11-10', 'ingreso', '[{"cuenta":"11","debe":1},{"cuenta":"41","haber":1}]')$$), '^P0001: .*en_revision', 'periodo en revisión');
update app.periodo set estado = 'abierto' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-11-01';
select matches(pg_temp.err($$select pg_temp.ca('2030-06-10', 'ingreso', '[{"cuenta":"11","debe":1},{"cuenta":"41","haber":1}]')$$),
  '^P0001: la fecha 2030-06-10 es futura', 'fecha futura (función)');
select matches(pg_temp.err($$select pg_temp.directo('2030-06-10', 'ingreso', pg_temp.kid('v1.11'), pg_temp.kid('v1.41'))$$),
  '^P0001: la fecha 2030-06-10 es futura', 'fecha futura (SQL directo)');
select matches(pg_temp.err(format($$select pg_temp.ca(%L, 'ingreso', '[{"cuenta":"11","debe":1},{"cuenta":"41","haber":1}]')$$, (app.hoy('aaaaaaaa-0000-0000-0000-000000000001') + 1)::text)),
  '^P0001: la fecha .* es futura', 'mañana es futuro');
select is(pg_temp.err(format($$select pg_temp.ca(%L, 'ingreso', '[{"cuenta":"11","debe":1},{"cuenta":"41","haber":1}]')$$, app.hoy('aaaaaaaa-0000-0000-0000-000000000001')::text)),
  'ok', 'hoy es válido');
-- La zona es la de la org: la misma fecha es válida en UTC+14 y futura en UTC-12.
update app.org set zona_horaria = 'Etc/GMT-14' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
create temp table dia as select app.hoy('aaaaaaaa-0000-0000-0000-000000000001')::text as d;
select is(pg_temp.err($$select pg_temp.ca((select d from dia), 'ingreso', '[{"cuenta":"11","debe":1},{"cuenta":"41","haber":1}]')$$), 'ok', 'zona UTC+14: su "hoy" es válido');
update app.org set zona_horaria = 'Etc/GMT+12' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select matches(pg_temp.err($$select pg_temp.ca((select d from dia), 'ingreso', '[{"cuenta":"11","debe":1},{"cuenta":"41","haber":1}]')$$),
  '^P0001: la fecha .* es futura', 'zona UTC-12: el mismo día es futuro');
update app.org set zona_horaria = 'America/La_Paz' where id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- ============================================================ inmutabilidad (también con replica)
create function pg_temp.mutar(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
select matches(pg_temp.mutar(s), '^P0001: el libro contable es inmutable', 'rechazado: ' || s)
from unnest(array[
  $$update app.asiento set glosa = 'MUTADO'$$,
  $$delete from app.asiento$$,
  $$truncate app.asiento cascade$$,
  $$update app.asiento_linea set glosa = 'MUTADO'$$,
  $$delete from app.asiento_linea$$,
  $$truncate app.asiento_linea$$]) s;
set local session_replication_role = replica;
select matches(pg_temp.mutar(s), '^P0001: el libro contable es inmutable', 'con replica sigue rechazado: ' || s)
from unnest(array[
  $$update app.asiento set glosa = 'MUTADO'$$,
  $$delete from app.asiento$$,
  $$truncate app.asiento cascade$$,
  $$update app.asiento_linea set glosa = 'MUTADO'$$,
  $$delete from app.asiento_linea$$,
  $$truncate app.asiento_linea$$]) s;
set local session_replication_role = origin;
select is((select count(*)::int from app.asiento where glosa = 'MUTADO'), 0, 'nada se modificó');

-- ============================================================ roles y RLS
-- Los helpers de pg_temp no son visibles para otros roles: el rol se cambia dentro de la función.
create function pg_temp.como(p_rol text, p_jwt text, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', p_jwt, true);
  execute 'set local role ' || p_rol;
  execute p_sql into v;
  reset role;
  return coalesce(v, 'ok');
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.jwt(p_sub text) returns text language sql as $$ select format('{"sub":"%s","role":"authenticated"}', p_sub) $$;
create temp table jw as select
  'a0000000-0000-0000-0000-00000000000a' as adm, 'a0000000-0000-0000-0000-00000000000c' as con,
  'a0000000-0000-0000-0000-00000000000d' as aux, 'b0000000-0000-0000-0000-00000000000b' as admb;
select is(pg_temp.como('authenticated', pg_temp.jwt((select aux from jw)), 'select count(*) from app.asiento'), '0', 'AUX no lee asientos');
select is(pg_temp.como('authenticated', pg_temp.jwt((select aux from jw)), 'select count(*) from app.asiento_linea'), '0', 'AUX no lee líneas');
select ok(pg_temp.como('authenticated', pg_temp.jwt((select con from jw)), 'select count(*) from app.asiento')::int > 10, 'CON lee asientos');
select ok(pg_temp.como('authenticated', pg_temp.jwt((select con from jw)), 'select count(*) from app.asiento_linea')::int > 20, 'CON lee líneas');
select is(pg_temp.como('authenticated', pg_temp.jwt((select con from jw)), $$select count(*) from app.asiento where org_id <> 'aaaaaaaa-0000-0000-0000-000000000001'$$), '0', 'CON solo ve su org');
select ok(pg_temp.como('authenticated', pg_temp.jwt((select adm from jw)), 'select count(*) from app.asiento')::int > 10, 'ADM lee asientos');
select is(pg_temp.como('authenticated', pg_temp.jwt((select adm from jw)), $$select count(*) from app.asiento_linea where org_id <> 'aaaaaaaa-0000-0000-0000-000000000001'$$), '0', 'ADM A no ve líneas de B');
select is(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), 'select count(*) from app.asiento'), '1', 'ADM B ve solo su asiento');
select is(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), 'select count(*) from app.asiento_linea'), '2', 'ADM B ve solo sus líneas');
select matches(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), $$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('bbbbbbbb-0000-0000-0000-000000000001', 5, '2025-02-10', 'ingreso', 'x') returning 'x'$$), '^42501: ', 'authenticated no inserta asientos');
select matches(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), $$insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber) select org_id, id, 9, (select id from k where k = 'b.11'), 1, 0 from app.asiento returning 'x'$$), '^42501: ', 'authenticated no inserta líneas');
select matches(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), $$update app.asiento set glosa = 'MUTADO' returning 'x'$$), '^42501: ', 'authenticated no actualiza');
select matches(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), $$delete from app.asiento_linea returning 'x'$$), '^42501: ', 'authenticated no borra');
select matches(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), $$truncate app.asiento_linea$$), '^42501: ', 'authenticated no trunca');
select matches(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), $$select app.crear_asiento('2025-02-10', 'ingreso', 'x', '[]')$$), '^42501: ', 'authenticated no ejecuta crear_asiento');
select matches(pg_temp.como('authenticated', pg_temp.jwt((select admb from jw)), $$select app.revertir_asiento(gen_random_uuid(), '2025-02-10', 'x')$$), '^42501: ', 'authenticated no ejecuta revertir_asiento');
select matches(pg_temp.como('anon', '{}', 'select count(*) from app.asiento'), '^42501: ', 'anon no lee asientos');
select matches(pg_temp.como('anon', '{}', 'select count(*) from app.asiento_linea'), '^42501: ', 'anon no lee líneas');
select matches(pg_temp.como('anon', '{}', $$select app.crear_asiento('2025-02-10', 'ingreso', 'x', '[]')$$), '^42501: ', 'anon no ejecuta crear_asiento');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- ============================================================ bitácora de serie
create temp table au as select count(*)::int n from app.audit_log where tabla = 'serie' and accion = 'UPDATE';
select is((select count(*)::int from app.audit_log where tabla = 'serie' and accion = 'INSERT' and despues ->> 'codigo' = 'AS'
  and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 1, 'la creación de la serie AS queda auditada una vez');
select is((select count(*)::int from app.audit_log where tabla = 'serie' and accion = 'UPDATE'), 0, 'el avance de ultimo/usada por 20+ asientos no se audita');
select lives_ok($$select public.configurar_serie('XX', 'Prueba', 5)$$, 'ADM crea la serie XX');
select lives_ok($$select public.configurar_serie('XX', 'Prueba', 9)$$, 'fija el número inicial (usada = false)');
select is((select count(*)::int from app.audit_log where tabla = 'serie' and accion = 'UPDATE' and antes ->> 'ultimo' = '5' and despues ->> 'ultimo' = '9'),
  1, 'configurar_serie sigue auditado al fijar el número inicial');
select lives_ok($$select public.configurar_serie('XX', 'Prueba 2', 9)$$, 'renombra');
select is((select count(*)::int from app.audit_log where tabla = 'serie' and accion = 'UPDATE' and despues ->> 'nombre' = 'Prueba 2'), 1, 'el cambio de nombre se audita');
select is((select count(*)::int from app.audit_log where tabla = 'serie' and accion = 'UPDATE'), 2, 'hasta aquí 2 auditorías de UPDATE');
select is(app.siguiente_numero('XX', app.hoy()), 10::bigint, 'siguiente_numero avanza');
select is((select count(*)::int from app.audit_log where tabla = 'serie' and accion = 'UPDATE'), 2, 'el primer uso (usada false -> true) y el avance no se auditan');
update app.serie set codigo = 'YY' where codigo = 'XX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is((select count(*)::int from app.audit_log where tabla = 'serie' and accion = 'UPDATE' and despues ->> 'codigo' = 'YY'), 1, 'el cambio de código se audita');
update app.serie set codigo = 'XX' where codigo = 'YY' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is((select tgenabled::text from pg_trigger where tgrelid = 'app.serie'::regclass and tgname = 'auditar_upd'), 'A', 'el trigger de UPDATE de serie sigue ENABLE ALWAYS');

-- Solo el avance exacto queda sin auditar; retroceso, reinicio y avance con otro cambio sí.
create temp table au2 as select count(*)::int n from app.audit_log where tabla = 'serie' and accion = 'UPDATE';
create function pg_temp.delta() returns int language sql as $$ select (count(*) - (select n from au2))::int from app.audit_log where tabla = 'serie' and accion = 'UPDATE' $$;
update app.serie set ultimo = ultimo + 1, usada = true where codigo = 'XX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.delta(), 0, 'avance exacto (ultimo + 1): no se audita');
update app.serie set ultimo = ultimo - 1 where codigo = 'XX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.delta(), 1, 'retroceso de ultimo (usada = true): se audita');
update app.serie set ultimo = 0 where codigo = 'XX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.delta(), 2, 'reinicio de ultimo a 0: se audita');
update app.serie set ultimo = ultimo + 2 where codigo = 'XX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.delta(), 3, 'salto de ultimo + 2: se audita');
update app.serie set ultimo = ultimo + 1, nombre = 'otro' where codigo = 'XX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.delta(), 4, 'avance que cambia además el nombre: se audita');
update app.serie set usada = false where codigo = 'XX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.delta(), 5, 'volver usada a false: se audita');

-- ============================================================ cambios en lo ya mergeado (punto 13)
-- activar_plan: un plan nuevo no puede regir desde una fecha con asientos.
select is(pg_temp.err($$insert into k select 'o5', pg_temp.ca('2025-10-05', 'ingreso', '[{"cuenta":"11","debe":5},{"cuenta":"41","haber":5}]')$$), 'ok', 'asiento del 5-oct (plan v1)');
select lives_ok($$select public.crear_plan('v2', 'Plan 2')$$, 'borrador v2');
select lives_ok($$select public.guardar_cuenta((select id from public.v_planes where codigo = 'v2'), c.cod, c.nom, 'deudora', 'activo', c.imp, false, 'BOB', null)
  from (values ('1', 'Activo', false), ('11', 'Caja', true)) c (cod, nom, imp)$$, 'cuentas de v2');
-- traspaso_plan no admite cuentas de un plan borrador (v2 aún lo es).
insert into k select 'v2.' || c.codigo, c.id from app.cuenta c join app.plan_cuentas p on p.id = c.plan_id
  where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v2';
select matches(pg_temp.err($$select pg_temp.ca('2025-10-05', 'traspaso_plan', '[{"cuenta":"11","plan":"v2","debe":1},{"cuenta":"41","plan":"v1","haber":1}]')$$),
  '^P0002: .*plan v2 no encontrado', 'traspaso_plan con un plan borrador (función)');
select matches(pg_temp.err($$select pg_temp.directo('2025-10-05', 'traspaso_plan', pg_temp.kid('v2.11'), pg_temp.kid('v1.41'))$$),
  '^P0001: la cuenta 11 es de un plan borrador', 'traspaso_plan con una cuenta de plan borrador (SQL directo)');
select matches(pg_temp.err($$select public.activar_plan((select id from public.v_planes where codigo = 'v2'), '2025-10-01')$$),
  '^P0001: ya hay asientos con fecha igual o posterior', 'activar_plan rechaza si hay asientos desde esa fecha');
select matches(pg_temp.err($$update app.plan_cuentas set vigente_desde = '2025-10-01', activado_por = auth.uid() where codigo = 'v2' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^P0001: ya hay asientos', 'lo mismo por SQL directo');
select lives_ok($$select public.activar_plan((select id from public.v_planes where codigo = 'v2'), '2030-01-01')$$, 'desde una fecha posterior a todos los asientos sí se activa');
-- desactivar_plan: v1 tiene líneas.
select lives_ok($$select public.desactivar_plan((select id from public.v_planes where codigo = 'v2'), 'sin uso')$$, 'v2 sin asientos vuelve a borrador');
select matches(pg_temp.err($$select public.desactivar_plan((select id from public.v_planes where codigo = 'v1'), 'x')$$),
  '^P0001: el plan tiene asientos', 'desactivar_plan rechaza un plan con líneas');
select matches(pg_temp.err($$update app.plan_cuentas set vigente_desde = null, activado_por = null where codigo = 'v1' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^P0001: el plan tiene asientos', 'lo mismo por SQL directo');
-- fondos: cerrar_centro_costo y guardar_centro_costo.
select is(pg_temp.err($$insert into k select 'o6', pg_temp.ca('2025-06-10', 'ingreso', '[{"cuenta":"11","debe":5,"centro_costo":"F3"},{"cuenta":"41","haber":5}]')$$), 'ok', 'asiento con F3 el 10-jun');
select matches(pg_temp.err($$select public.cerrar_centro_costo(pg_temp.kid('f.F3'), '2025-06-09', 'x')$$),
  '^P0001: el fondo tiene asientos posteriores', 'cerrar_centro_costo rechaza si deja líneas fuera de vigencia');
select matches(pg_temp.err($$update app.centro_costo set vigente_hasta = '2025-06-09' where codigo = 'F3' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^P0001: el fondo tiene asientos posteriores', 'lo mismo por SQL directo');
select lives_ok($$select public.cerrar_centro_costo(pg_temp.kid('f.F3'), '2025-06-10', 'x')$$, 'cerrar justo el día de la última línea sí');
select lives_ok($$select pg_temp.rv(pg_temp.kid('o6'), '2025-09-01')$$, 'reversión posterior al cierre del fondo (exenta)');
-- Cierre entre el original (10-jun) y su reversión (1-sep): solo pasa si las reversiones no cuentan.
select lives_ok($$select public.cerrar_centro_costo(pg_temp.kid('f.F3'), '2025-07-15', 'mover el cierre')$$, 'las líneas de reversión no impiden mover el cierre entre el original y la reversión');
select matches(pg_temp.err($$select public.guardar_centro_costo('F1', 'Fondo 1', '2025-02-01')$$),
  '^P0001: el inicio de vigencia no cambia', 'guardar_centro_costo no puede mover el inicio (no deja líneas fuera de vigencia)');
select lives_ok($$select public.guardar_centro_costo('F1', 'Fondo 1 renombrado')$$, 'renombrar un fondo con líneas sí');
