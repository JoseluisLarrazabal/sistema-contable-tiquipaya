begin;
select plan(150);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000f', 'con2-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000f', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.con2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000f') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.conb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;

-- Org B: sin tarifas; su HOJA es de importe libre.
select pg_temp.admb();
select public.abrir_gestion(2025);
-- Org A: de 2025 a la gestión de hoy.
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, 'BOB'),
  ('13', 'Caja ingresos USD', 'deudora', 'activo', true, 'USD'),
  ('14', 'Inventario', 'deudora', 'activo', true, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB'),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'),
  ('41', 'Ingreso', 'acreedora', 'ingreso', true, 'BOB'),
  ('42', 'Ingreso material', 'acreedora', 'ingreso', true, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, 'BOB'),
  ('51', 'Gasto', 'deudora', 'gasto', true, 'BOB'),
  ('52', 'Costo de ventas', 'deudora', 'gasto', true, 'BOB')) v (codigo, nombre, nat, clase, imp, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- Catálogo de A con las RPC reales. Sin importe_libre ni roles, los defaults (libre, ADM y CON).
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'MV', 'EG']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('SOLOADM', 'Solo ADM', 'ingreso_libre', 'HR', null, false, true, true, '{ADM}');
-- Conceptos con tarifa (importe_libre = false), habilitados para AUX.
select public.guardar_concepto(c, c, n, s, null, false, true, false, '{ADM,CON,AUX}')
from (values ('HOJA', 'ingreso_libre', 'HR'), ('FREC', 'ingreso_restringido', 'HR'), ('MAT', 'material', 'MV'),
  ('NUEVA', 'ingreso_libre', 'HR'), ('HOY', 'ingreso_libre', 'HR'), ('SINREGLA', 'ingreso_libre', 'HR'), ('CORR', 'ingreso_libre', 'HR')) v (c, n, s);
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['LIBRE', 'SOLOADM', 'HOJA', 'FREC', 'NUEVA', 'HOY', 'CORR']) c;
select public.guardar_regla('MAT', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"},
    {"lado":"debe","cuenta":"52","importe":"costo"},{"lado":"haber","cuenta":"14","importe":"costo"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total"}]');

-- Org B: su HOJA es de importe libre; no tiene FREC.
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
select public.guardar_concepto('HOJA', 'Hoja de B', 'ingreso_libre', 'HR', null, false, true);
select pg_temp.adm();

create temp table op (k text primary key, id uuid);
create temp sequence sq start 90000;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.ro(p jsonb, p_cont boolean default true) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(case when p ? 'idempotency_key' then p else p || jsonb_build_object('idempotency_key', 'auto-' || nextval('sq')) end, p_cont);
  perform pg_temp.flush();
  return v;
end $$;
-- Registra una venta de una línea a tarifa (sin precio ni importe) y la guarda en op bajo la clave k.
create function pg_temp.venta(p_k text, p_concepto text, p_fecha text, p_cant numeric default 1) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := pg_temp.ro(jsonb_build_object('idempotency_key', p_k, 'sentido', 'entrada', 'caja', 'ING', 'fecha', p_fecha,
    'lineas', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('concepto', p_concepto, 'cantidad', p_cant,
      'costo_unitario', case when p_concepto = 'MAT' then 3.5 end)))));
  insert into op values (p_k, v);
  return v;
end $$;
create function pg_temp.an(p_id uuid, p_fecha text) returns uuid language plpgsql as $$
declare v uuid;
begin v := app.anular_operacion(p_id, p_fecha::date, 'error de cobro'); perform pg_temp.flush(); return v; end $$;
create function pg_temp.id(p text) returns uuid language sql as $$ select id from op where k = p $$;
create function pg_temp.linea(p_k text) returns text language sql as $$
  select l.cantidad || 'x' || l.precio || '=' || l.importe || ' total ' || o.total
  from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.id = pg_temp.id(p_k) and l.n = 1 $$;
create function pg_temp.saldo() returns numeric language sql as $$
  select app.caja_saldo(org_id, id) from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'ING' $$;
create function pg_temp.n_ops() returns int language sql as $$ select count(*)::int from app.operacion $$;
-- Control general (igual que en 95): cada caja = lo contabilizado según operacion = el saldo de su cuenta en el mayor.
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
-- Operación por SQL directo con una línea al precio dado (null = solo importe).
create function pg_temp.od(p_fecha text, p_concepto text, p_precio numeric, p_caja text default 'ING', p_serie text default 'HR', p_sentido text default 'entrada', p_cant numeric default 1) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, tc, serie, numero)
  select k.org_id, p_fecha::date, p_sentido, k.id, k.moneda, 90, case when k.moneda = 'USD' then 6.96 end, p_serie, nextval('sq')
  from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = p_caja returning id into v;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe)
  select c.org_id, v, 1, c.id, p_cant, p_precio, 90 from app.concepto c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_concepto;
  perform pg_temp.flush();
  return v;
end $$;

-- ============================================================ estructura
select hasnt_function('public', 'guardar_concepto', array['text', 'text', 'text', 'text', 'text', 'boolean', 'boolean'], 'la firma vieja de guardar_concepto ya no existe');
select has_function('public', 'guardar_concepto', array['text', 'text', 'text', 'text', 'text', 'boolean', 'boolean', 'boolean', 'text[]', 'boolean'], 'y existe la nueva, con importe_libre, roles y precio estable');
select hasnt_function('public', 'guardar_concepto', array['text', 'text', 'text', 'text', 'text', 'boolean', 'boolean', 'boolean', 'text[]'], 'ni la de nueve parámetros: una sola sobrecarga');
select hasnt_function('public', 'guardar_tarifa', array['text', 'date', 'numeric'], 'guardar_tarifa: la firma de tres parámetros ya no existe');
select ok(not has_function_privilege('anon', 'public.guardar_tarifa(text, date, numeric, boolean, jsonb)', 'execute')
  and has_function_privilege('authenticated', 'public.guardar_tarifa(text, date, numeric, boolean, jsonb)', 'execute'), 'guardar_tarifa: solo authenticated');
select ok(not has_function_privilege('anon', 'public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean)', 'execute'),
  'guardar_concepto nueva: solo authenticated');
select ok(not has_function_privilege('authenticated', 'app.roles_validos(app.rol[])', 'execute'), 'roles_validos es interna');
select ok(not has_table_privilege('authenticated', 'app.tarifa', 'insert') and not has_table_privilege('authenticated', 'app.tarifa', 'update')
  and not has_table_privilege('authenticated', 'app.tarifa', 'delete') and has_table_privilege('authenticated', 'app.tarifa', 'select'),
  'tarifa: authenticated solo lee; escribe por RPC');
select is((select relrowsecurity from pg_class where oid = 'app.tarifa'::regclass), true, 'tarifa con RLS');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.tarifa'::regclass and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A'), 2,
  'tarifa se audita (insert/delete y update, ENABLE ALWAYS)');
select ok((select 'security_invoker=true' = any (reloptions) from pg_class where oid = 'public.v_tarifas'::regclass), 'v_tarifas es security_invoker');

-- ============================================================ concepto: defaults y constraints (T01, DEC-03)
select is((select importe_libre || '/' || roles_habilitados::text from app.concepto where codigo = 'LIBRE' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'true/{ADM,CON}', 'guardar_concepto sin los parámetros nuevos: importe libre y roles ADM y CON');
select is((select importe_libre || '/' || roles_habilitados::text from app.concepto where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'false/{ADM,CON,AUX}', 'HOJA: por tarifa y habilitada para los tres roles');
-- SQL directo: las ocho naturalezas que AUX no puede tener, y las tres que sí.
select is((select count(*)::int from unnest(array['pasivo_tercero', 'garantia', 'aporte_patrimonial', 'cobro_cxc', 'ahorro', 'egreso', 'traspaso']) n
    where pg_temp.err(format($f$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, importe_libre, roles_habilitados)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'X%1$s', 'x', %1$L, 'HR', false, '{AUX}')$f$, n)) ~ '^23514: .*concepto_aux_solo_venta'), 7,
  'AUX no puede estar en pasivo de tercero, garantía, aporte, cobro de CxC, ahorro, egreso ni traspaso (SQL directo)');
select is((select count(*)::int from unnest(array['ingreso_libre', 'ingreso_restringido', 'material']) n
    where pg_temp.err(format($f$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, importe_libre, roles_habilitados)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Y%1$s', 'y', %1$L, 'HR', true, '{ADM,AUX}')$f$, n)) ~ '^23514: .*concepto_aux_solo_venta'), 3,
  'AUX con importe libre tampoco, ni en las tres naturalezas de venta (SQL directo)');
select is((select count(*)::int from unnest(array['ingreso_libre', 'ingreso_restringido', 'material']) n
    where pg_temp.err(format($f$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, importe_libre, roles_habilitados)
      values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z%1$s', 'z', %1$L, 'HR', false, '{ADM,CON,AUX}')$f$, n)) = 'ok'), 3,
  'AUX sí en ingreso libre, restringido y material con importe por tarifa');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, roles_habilitados)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'R1', 'r', 'ingreso_libre', 'HR', '{}')$$), '^23514: .*concepto_roles_validos', 'roles vacíos (SQL directo)');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, roles_habilitados)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'R2', 'r', 'ingreso_libre', 'HR', '{ADM,ADM}')$$), '^23514: .*concepto_roles_validos', 'roles repetidos (SQL directo)');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, roles_habilitados)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'R3', 'r', 'ingreso_libre', 'HR', '{ADM,NULL}')$$), '^23514: .*concepto_roles_validos', 'rol nulo dentro de la lista (SQL directo)');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, roles_habilitados)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'R4', 'r', 'ingreso_libre', 'HR', null)$$), '^23502: ', 'roles nulos (SQL directo)');
-- RPC: mensajes claros.
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'egreso', 'EG', null, false, true, false, '{ADM,AUX}')$$),
  '^P0001: AUX solo se habilita en conceptos ingreso_libre, ingreso_restringido o material con importe_libre = false', 'AUX en un egreso: mensaje claro');
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'ahorro', 'AH', null, true, true, true, '{AUX}')$$),
  '^P0001: AUX solo se habilita', 'AUX en ahorro');
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'ingreso_libre', 'HR', null, false, true, true, '{AUX}')$$),
  '^P0001: AUX solo se habilita', 'AUX con importe libre');
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'ingreso_libre', 'HR', null, false, true, true, '{}')$$),
  '^P0001: p_roles debe ser una lista no vacía, sin nulos ni repetidos', 'roles vacíos (RPC)');
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'ingreso_libre', 'HR', null, false, true, true, '{CON,CON}')$$),
  '^P0001: p_roles debe ser una lista no vacía', 'roles repetidos (RPC)');
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'ingreso_libre', 'HR', null, false, true, true, array['ADM', null])$$),
  '^P0001: p_roles debe ser una lista no vacía', 'rol nulo (RPC)');
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'ingreso_libre', 'HR', null, false, true, true, '{GERENTE}')$$),
  '^P0001: rol desconocido', 'rol que no existe (RPC)');
select is((select count(*)::int from app.concepto where codigo = 'E1'), 0, 'ninguno de los rechazados dejó un concepto');
-- null = valor por defecto al crear, valor actual al editar.
select public.guardar_concepto('NUL', 'Nul', 'ingreso_libre', 'HR', null, false, true, null, null);
select is((select importe_libre || '/' || roles_habilitados::text from app.concepto where codigo = 'NUL' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'true/{ADM,CON}', 'crear con importe_libre y roles nulos: libre y {ADM,CON}');
select public.guardar_concepto('HOJA', 'Hoja renombrada', 'ingreso_libre', 'HR', null, false, true);
select is((select nombre || '/' || importe_libre || '/' || roles_habilitados::text from app.concepto where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'Hoja renombrada/false/{ADM,CON,AUX}', 'renombrar con 7 argumentos no cambia ni la tarifa ni AUX');
select public.guardar_concepto('HOJA', 'HOJA', 'ingreso_libre', 'HR', null, false, true, null, null);
select is((select importe_libre || '/' || roles_habilitados::text from app.concepto where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'false/{ADM,CON,AUX}', 'y con nulos explícitos tampoco');
-- Pasar a importe libre un concepto con AUX lo rechaza la constraint.
select public.guardar_concepto('FLIP', 'Flip', 'ingreso_libre', 'HR', null, false, true, false, '{ADM,AUX}');
select matches(pg_temp.err($$select public.guardar_concepto('FLIP', 'Flip', 'ingreso_libre', 'HR', null, false, true, true, '{ADM,AUX}')$$),
  '^P0001: AUX solo se habilita', 'pasar a importe libre un concepto con AUX se rechaza');
select is((select importe_libre from app.concepto where codigo = 'FLIP' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), false, 'y el concepto no cambió');
select lives_ok($$select public.guardar_concepto('FLIP', 'Flip', 'ingreso_libre', 'HR', null, false, true, true, '{ADM,CON}')$$, 'quitando AUX sí puede pasar a importe libre');
select is((select importe_libre || '/' || roles_habilitados::text from app.concepto where codigo = 'FLIP' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'true/{ADM,CON}', 'y quedó así');

-- ============================================================ guardar_tarifa: validación y permisos
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('LIBRE', '2025-01-01', 10)$$), '^P0001: el concepto LIBRE tiene importe libre', 'un concepto de importe libre no lleva tarifa');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('FLIP', '2025-01-01', 10)$$), '^P0001: el concepto FLIP tiene importe libre', 'tampoco el que acaba de pasar a libre');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('NOEXISTE', '2025-01-01', 10)$$), '^P0002: concepto NOEXISTE', 'concepto inexistente');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', 0)$$), '^P0001: tarifa inválida', 'precio cero');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', -5)$$), '^P0001: tarifa inválida', 'precio negativo');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', 10.005)$$), '^P0001: tarifa inválida', 'precio con 3 decimales');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', null)$$), '^P0001: tarifa inválida', 'precio nulo');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', null, 10)$$), '^P0001: tarifa inválida', 'vigencia nula');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', 'infinity', 10)$$), '^P0001: tarifa inválida', 'vigencia infinita');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa(null, '2025-01-01', 10)$$), '^P0001: tarifa inválida', 'concepto nulo');
select pg_temp.adm();
select is((select count(*)::int from app.tarifa), 0, 'ninguna de las rechazadas dejó una tarifa');
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', 90)$$), '^42501: ', 'AUX no guarda tarifas');
select matches(pg_temp.err($$select public.guardar_concepto('E1', 'e', 'ingreso_libre', 'HR', null, false, true)$$), '^42501: ', 'ni conceptos');
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', 90)$$), '^42501: ', 'ADM tampoco: solo CON guarda tarifas');
select pg_temp.conb();
select matches(pg_temp.err($$select public.guardar_tarifa('FREC', '2025-01-01', 10)$$), '^P0002: concepto FREC', 'B no ve los conceptos de A');
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', 10)$$), '^P0001: el concepto HOJA tiene importe libre', 'y su HOJA es libre');
select pg_temp.adm();

-- ============================================================ tarifas: alta, reemplazo y bitácora
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-06-01', 100);
select pg_temp.adm();
select pg_temp.con();
select public.guardar_tarifa('FREC', '2025-01-01', 54.50);
select public.guardar_tarifa('MAT', '2025-01-01', 7.25);
select public.guardar_tarifa('NUEVA', '2025-03-01', 30);
select public.guardar_tarifa('NUEVA', '2025-04-01', 40);
select public.guardar_tarifa('SINREGLA', '2025-01-01', 5);
select public.guardar_tarifa('CORR', '2025-01-01', 10);
select pg_temp.adm();
select is((select count(*)::int from app.tarifa), 8, 'ADM y CON guardaron 8 tarifas');
select is((select creado_por from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'FREC'), 'a0000000-0000-0000-0000-00000000000c'::uuid, 'la tarifa guarda su autor');
select pg_temp.con();
select is(public.guardar_tarifa('CORR', '2025-01-01', 12), (select t.id from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'CORR'),
  'misma fecha: reemplaza y devuelve la misma tarifa');
select pg_temp.adm();
select is((select count(*)::int || '/' || min(t.precio) from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'CORR'), '1/12.00', 'una sola fila, con el precio nuevo');
select results_eq($$select accion, antes ->> 'precio', despues ->> 'precio' from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and tabla = 'tarifa' and accion = 'UPDATE'$$,
  $$values ('UPDATE', '10.00', '12.00')$$, 'el reemplazo queda en la bitácora con el precio anterior y el nuevo');
select is((select count(*)::int from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and tabla = 'tarifa' and accion = 'INSERT'), 8, 'y las altas también');
-- Reemplazar una tarifa deja al autor y la hora del reemplazo (se envejece la fila: dentro de la transacción now() no cambia).
update app.tarifa set creado_por = 'a0000000-0000-0000-0000-00000000000c', created_at = '2020-01-01'
where concepto_id = (select id from app.concepto where codigo = 'CORR' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001');
select pg_temp.con2();
select public.guardar_tarifa('CORR', '2025-01-01', 12);
select pg_temp.adm();
select is((select t.creado_por::text || '/' || (t.created_at > '2020-01-01') from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'CORR'),
  'a0000000-0000-0000-0000-00000000000f/true', 'reemplazar la tarifa actualiza creado_por y created_at');

-- ============================================================ registrar: el precio sale de la tarifa vigente a la fecha de la operación
select pg_temp.venta('o1', 'HOJA', '2025-03-10');
select is(pg_temp.linea('o1'), '1.0000x90.00=90.00 total 90.00', 'HOJA en marzo: tarifa de enero, Bs 90');
select pg_temp.venta('o2', 'HOJA', '2025-07-01', 2);
select is(pg_temp.linea('o2'), '2.0000x100.00=200.00 total 200.00', 'HOJA en julio, 2 unidades: Bs 100 cada una, 200');
select pg_temp.venta('o3', 'HOJA', '2025-05-31');
select pg_temp.venta('o4', 'HOJA', '2025-06-01');
select is(pg_temp.linea('o3') || ' | ' || pg_temp.linea('o4'), '1.0000x90.00=90.00 total 90.00 | 1.0000x100.00=100.00 total 100.00',
  'el 31-may rige la tarifa vieja y el 1-jun la nueva (vigente_desde incluido)');
select pg_temp.venta('o5', 'FREC', '2025-02-01', 2);
select is(pg_temp.linea('o5'), '2.0000x54.50=109.00 total 109.00', 'FREC con decimales: 2 x 54.50 = 109.00');
select pg_temp.venta('o6', 'MAT', '2025-02-02', 4);
select is(pg_temp.linea('o6'), '4.0000x7.25=29.00 total 29.00', 'material: 4 x 7.25 = 29.00');
-- Una operación con tres líneas: dos a tarifa y una de importe libre.
select pg_temp.ro('{"idempotency_key":"o7","sentido":"entrada","caja":"ING","fecha":"2025-07-02","lineas":[{"concepto":"HOJA"},{"concepto":"FREC"},{"concepto":"LIBRE","importe":10}]}'::jsonb);
select is((select string_agg(coalesce(l.precio::text, '') || '/' || l.importe, ' ; ' order by l.n) || ' total ' || min(o.total)
  from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.idempotency_key = 'o7'),
  '100.00/100.00 ; 54.50/54.50 ; /10.00 total 164.50', 'tres líneas: 100 + 54.50 + 10 libre = 164.50');
-- Precio o importe explícitos solo si coinciden con la tarifa.
select pg_temp.ro('{"idempotency_key":"o8","sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA","precio":90}]}'::jsonb);
select pg_temp.ro('{"idempotency_key":"o9","sentido":"entrada","caja":"ING","fecha":"2025-03-12","lineas":[{"concepto":"HOJA","importe":90}]}'::jsonb);
select is((select count(*)::int from app.operacion where idempotency_key in ('o8', 'o9') and total = 90), 2, 'el payload con el precio o el importe de la tarifa se acepta');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA","precio":91}]}')$$),
  '^P0001: línea 1: el concepto HOJA cobra por tarifa \(Bs 90.00\)', 'otro precio: rechazado, con la tarifa en el mensaje');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA","importe":91}]}')$$),
  '^P0001: línea 1: el concepto HOJA cobra por tarifa', 'otro importe: rechazado');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA","cantidad":2,"importe":90}]}')$$),
  '^P0001: línea 1: el concepto HOJA cobra por tarifa', 'importe de una unidad con cantidad 2: rechazado');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA","precio":90,"importe":91}]}')$$),
  '^P0001: línea 1: el concepto HOJA cobra por tarifa', 'precio de la tarifa con otro importe: rechazado');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-02-10","lineas":[{"concepto":"NUEVA"}]}')$$),
  '^P0001: el concepto NUEVA no tiene tarifa vigente al 2025-02-10', 'sin tarifa vigente a la fecha (la primera rige desde marzo)');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"IUS","tc":6.96,"fecha":"2025-03-11","lineas":[{"concepto":"HOJA"}]}')$$),
  '^P0001: el concepto HOJA cobra por tarifa: solo en caja BOB', 'a tarifa solo en caja BOB');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"LIBRE"}]}')$$),
  '^P0001: línea 1: indica el importe o el precio', 'importe libre: sigue exigiendo precio o importe');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"salida","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA"}]}')$$),
  '^P0001: línea 1: el concepto HOJA cobra por tarifa: solo en ventas', 'a tarifa solo en entrada: una salida se rechaza');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"salida","caja":"ING","caja_destino":"AHO","importe_destino":90,"fecha":"2025-03-11","lineas":[{"concepto":"HOJA"}]}')$$),
  '^P0001: línea 1: el concepto HOJA cobra por tarifa: solo en ventas', 'ni un traspaso entre cajas');
select matches(pg_temp.err($$select pg_temp.ro('{"sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"HOJA","cantidad":0.5}]}')$$),
  '^P0001: línea 1: el concepto HOJA cobra por tarifa: la cantidad debe ser entera', 'ni una cantidad fraccionaria');
select is(pg_temp.n_ops(), 9, 'los rechazos no dejaron operaciones');
select pg_temp.ro('{"idempotency_key":"o10","sentido":"entrada","caja":"ING","fecha":"2025-03-11","lineas":[{"concepto":"LIBRE","precio":12.5,"cantidad":2}]}'::jsonb);
select is((select string_agg(l.precio || '/' || l.importe, ' ') from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.idempotency_key = 'o10'),
  '12.50/25.00', 'importe libre con precio: igual que antes');
-- Concepto sin regla: se usa igual y queda pendiente.
select pg_temp.venta('o11', 'SINREGLA', '2025-03-13');
select is((select count(*)::int from app.operacion_pendiente where id = pg_temp.id('o11')), 1, 'concepto con tarifa y sin regla: la operación queda pendiente');
-- registrar_operacion es interna y no valida roles_habilitados: lo harán las RPC públicas.
select pg_temp.con();
select lives_ok($$select pg_temp.ro('{"idempotency_key":"o12","sentido":"entrada","caja":"ING","fecha":"2025-03-13","lineas":[{"concepto":"SOLOADM","importe":7}]}')$$,
  'registrar no valida roles_habilitados (CON registra un concepto solo de ADM)');
select pg_temp.adm();
select is(pg_temp.saldo(), 90 + 200 + 90 + 100 + 109 + 29 + 164.50 + 90 + 90 + 25 + 5 + 7::numeric, 'saldo de la caja: Bs 999.50');
select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');

-- ============================================================ la fecha de la operación, no hoy; idempotencia y cambios de tarifa
select pg_temp.con();
select public.guardar_tarifa('HOY', pg_temp.hoy(), 50);
select pg_temp.adm();
select pg_temp.ro('{"idempotency_key":"kh","sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOY"}]}'::jsonb);
select is((select l.precio::text from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.idempotency_key = 'kh'), '50.00', 'sin fecha rige la tarifa de hoy');
-- (b) reemplazar la tarifa de hoy con una venta de hoy: rechazado, y el cambio puede empezar mañana.
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOY', pg_temp.hoy(), 55)$$), '^P0001: hay operaciones del concepto HOY desde el .*; el cambio de precio puede empezar mañana$',
  'reemplazar la tarifa de hoy con ventas de hoy: rechazado');
select pg_temp.adm();
select is((select count(*)::int || '/' || min(t.precio) from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'HOY'), '1/50.00', 'queda una sola, de Bs 50');
select is(pg_temp.ro('{"idempotency_key":"kh","sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOY"}]}'::jsonb),
  (select id from app.operacion where idempotency_key = 'kh'), 'repetir el payload devuelve la operación');
select is((select count(*)::int || '/' || min(l.precio) from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.idempotency_key = 'kh'), '1/50.00',
  'sin duplicar y con su precio');
select pg_temp.ro('{"idempotency_key":"kh2","sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOY"}]}'::jsonb);
select is((select l.precio::text from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.idempotency_key = 'kh2'), '50.00', 'otra venta de hoy toma la misma tarifa');
select matches(pg_temp.err($$select pg_temp.ro('{"idempotency_key":"kh","sentido":"entrada","caja":"ING","lineas":[{"concepto":"HOY","precio":55}]}')$$),
  '^P0001: la clave de idempotencia kh ya se usó con otros datos', 'la huella sigue siendo la del payload recibido');
-- Recibo de contingencia: fecha pasada con la tarifa de entonces, aunque hoy rija otra (HOJA vale 100 desde junio).
select is(pg_temp.linea('o1'), '1.0000x90.00=90.00 total 90.00', 'una venta fechada en marzo se cobra a 90 aunque hoy rija 100');

-- ============================================================ guardar_tarifa: una tarifa nunca reescribe la historia
-- Operaciones de HOJA: 10, 11 y 12-mar, 31-may, 1-jun, 1 y 2-jul. Tarifas: 1-ene (90) y 1-jun (100).
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-03-01', 95)$$), '^P0001: hay operaciones del concepto HOJA desde el 2025-03-01', 'tarifa pasada que cubre operaciones: rechazada');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-01-01', 91)$$), '^P0001: hay operaciones del concepto HOJA', 'reemplazar la del 1-ene con operaciones bajo ella: rechazado');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2025-06-01', 101)$$), '^P0001: hay operaciones del concepto HOJA', 'y la del 1-jun');
select pg_temp.adm();
select is((select string_agg(t.precio::text, ' ' order by t.vigente_desde) from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'HOJA'), '90.00 100.00', 'las tarifas no cambiaron');
-- NUEVA: tarifas 1-mar (30) y 1-abr (40); operaciones el 5-mar y el 1-abr.
select pg_temp.venta('n1', 'NUEVA', '2025-03-05');
select pg_temp.venta('n2', 'NUEVA', '2025-04-01');
select is(pg_temp.linea('n1') || ' | ' || pg_temp.linea('n2'), '1.0000x30.00=30.00 total 30.00 | 1.0000x40.00=40.00 total 40.00', 'NUEVA: 30 en marzo y 40 desde el 1-abr');
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('NUEVA', '2025-03-15', 35)$$, 'la operación del 1-abr cae en la tarifa siguiente (excluida): 15-mar se admite');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('NUEVA', '2025-03-05', 33)$$), '^P0001: hay operaciones', 'pero no sobre la operación del 5-mar (mismo día)');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('NUEVA', '2025-03-02', 31)$$), '^P0001: hay operaciones', 'ni antes de ella');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('NUEVA', '2025-03-01', 31)$$), '^P0001: hay operaciones', 'ni corrigiendo la primera');
select pg_temp.adm();
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('NUEVA', '2025-03-06', 36)$$, 'después de la última operación de su tramo sí');
select pg_temp.adm();
select is(pg_temp.linea('n1') || ' | ' || pg_temp.linea('n2'), '1.0000x30.00=30.00 total 30.00 | 1.0000x40.00=40.00 total 40.00', 'y las ventas pasadas conservan su precio');
-- Después de la última operación, o desde hoy, siempre se admite.
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('FREC', '2025-07-03', 60)$$, 'FREC: tarifa posterior a todas sus operaciones');
select pg_temp.adm();
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('HOJA', pg_temp.hoy() + 30, 110)$$, 'HOJA: tarifa futura aunque haya operaciones');
select pg_temp.adm();
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('HOJA', pg_temp.hoy(), 105)$$, 'y la de hoy');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('FREC', '2025-04-01', 58)$$), '^P0001: hay operaciones del concepto FREC', 'FREC: el 1-abr cubriría la operación del 2-jul');
select pg_temp.adm();
-- Una venta anulada no es historia: la tarifa se corrige; con otra venta viva en el tramo, se rechaza.
select pg_temp.venta('v1', 'CORR', '2025-05-01');
select pg_temp.venta('v2', 'CORR', '2025-05-02');
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('CORR', '2025-05-01', 20)$$), '^P0001: hay operaciones del concepto CORR', 'dos ventas vivas en el tramo: rechazada');
select pg_temp.adm();
select pg_temp.an(pg_temp.id('v1'), '2025-05-03');
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('CORR', '2025-05-01', 20)$$), '^P0001: hay operaciones del concepto CORR', 'anulada una, la otra sigue viva: rechazada');
select pg_temp.adm();
select pg_temp.an(pg_temp.id('v2'), '2025-05-03');
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('CORR', '2025-05-01', 20)$$, 'con las dos ventas anuladas la tarifa se corrige');
select pg_temp.adm();
-- Una anulación no cuenta: copia a su original y no lo vuelve a cobrar.
select pg_temp.venta('a1', 'CORR', '2025-02-01');
select pg_temp.con();
select public.guardar_tarifa('CORR', '2025-03-01', 14);
select pg_temp.adm();
select pg_temp.an(pg_temp.id('a1'), '2025-03-10');
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('CORR', '2025-03-05', 15)$$, 'CORR: la anulación del 10-mar no bloquea una tarifa del 5-mar (lo que cuenta es la venta original, del 1-feb)');
select pg_temp.adm();
-- Tarifa de hoy y ventas del día: el cambio de precio a media jornada rige desde mañana.
select pg_temp.venta('h1', 'CORR', pg_temp.hoy()::text);
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('CORR', pg_temp.hoy(), 25)$$), '^P0001: hay operaciones del concepto CORR desde el .*; el cambio de precio puede empezar mañana$',
  '(a) venta de hoy y tarifa nueva fechada hoy: rechazada');
select pg_temp.adm();
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('CORR', pg_temp.hoy() + 1, 25)$$, '(d) con ventas hoy, la tarifa de mañana se admite');
select pg_temp.adm();
select is(pg_temp.linea('h1'), '1.0000x20.00=20.00 total 20.00', 'y la venta de hoy conserva su precio');
select pg_temp.an(pg_temp.id('h1'), pg_temp.hoy()::text);
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('CORR', pg_temp.hoy(), 30)$$, '(e) la venta de hoy anulada no cuenta: la tarifa de hoy se admite');
select pg_temp.adm();
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('MAT', pg_temp.hoy(), 8)$$, '(c) sin ventas hoy, la tarifa de hoy se admite');
select pg_temp.adm();

-- ============================================================ la naturaleza de un concepto con operaciones no cambia
select matches(pg_temp.err($$select public.guardar_concepto('HOJA', 'Hoja', 'egreso', 'HR', null, false, true, false, '{ADM,CON}')$$),
  '^P0001: el concepto HOJA tiene operaciones: su naturaleza no cambia', 'HOJA tiene operaciones: no se reclasifica');
select is((select naturaleza from app.concepto where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'ingreso_libre', 'y sigue igual');
select lives_ok($$select public.guardar_concepto('FLIP', 'Flip', 'ingreso_restringido', 'HR', null, false, true, true, '{ADM,CON}')$$, 'sin operaciones la naturaleza sí cambia');

-- Un concepto que tuvo tarifa y pasó a importe libre no muestra precio vigente.
select public.guardar_concepto('FLIP', 'Flip', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON}');
select pg_temp.con();
select public.guardar_tarifa('FLIP', '2025-01-01', 8);
select pg_temp.adm();
select public.guardar_concepto('FLIP', 'Flip', 'ingreso_restringido', 'HR', null, false, true, true, null);

-- ============================================================ vistas (con el rol authenticated: la RLS y security_invoker deciden)
set local role authenticated;
select is((select string_agg(vigente::text, ' ' order by vigente_desde) from public.v_tarifas where concepto = 'HOJA'), 'false false true false',
  'v_tarifas: vigente solo la que rige hoy (la de hoy, 105)');
select is((select string_agg(precio::text, ' ' order by vigente_desde) from public.v_tarifas where concepto = 'HOJA'), '90.00 100.00 105.00 110.00', 'y trae todas las versiones');
select is((select precio_vigente from public.v_conceptos where codigo = 'HOJA'), 105.00, 'v_conceptos: precio vigente hoy de HOJA = 105');
select is((select precio_vigente from public.v_conceptos where codigo = 'FREC'), 60.00, 'FREC = 60');
select is((select precio_vigente from public.v_conceptos where codigo = 'LIBRE'), null, 'un concepto libre no tiene precio');
select is((select precio_vigente from public.v_conceptos where codigo = 'FLIP'), null, 'ni uno libre que conserva una tarifa vieja');
select is((select importe_libre || '/' || roles_habilitados::text || '/' || tiene_regla from public.v_conceptos where codigo = 'HOJA'), 'false/{ADM,CON,AUX}/true', 'v_conceptos trae importe_libre, roles y tiene_regla');
select is((select tiene_regla from public.v_conceptos where codigo = 'SINREGLA'), false, 'SINREGLA no tiene regla');
reset role;
select pg_temp.con();
set local role authenticated;
select is((select tiene_regla from public.v_conceptos where codigo = 'HOJA'), true, 'CON ve tiene_regla');
reset role;
select pg_temp.aux();
set local role authenticated;
select is((select count(*)::int from public.v_conceptos), (select count(*)::int from app.concepto where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'AUX ve todos los conceptos de la org (tiene_regla no filtra)');
select is((select count(*)::int from public.v_conceptos where tiene_regla is not null), 0, 'y para AUX tiene_regla es null, no un falso «no»');
select is((select precio_vigente from public.v_conceptos where codigo = 'HOJA'), 105.00, 'AUX ve el precio vigente');
select is((select count(*)::int from public.v_tarifas), 21, 'AUX lee las tarifas de la org (21 versiones)');
select is((select count(*)::int from app.regla_contable), 0, 'pero no las reglas');
select throws_ok($$insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) select org_id, id, '2030-01-01', 1 from app.concepto limit 1$$, '42501', null, 'AUX no escribe tarifas por SQL directo');
select throws_ok($$update app.tarifa set precio = 1$$, '42501', null, 'ni las actualiza');
reset role;
select pg_temp.admb();
set local role authenticated;
select is((select count(*)::int from public.v_tarifas), 0, 'B no ve ninguna tarifa de A');
select is((select string_agg(codigo, ',') from public.v_conceptos), 'HOJA', 'ni sus conceptos');
select is((select precio_vigente from public.v_conceptos where codigo = 'HOJA'), null, 'y la HOJA de B no hereda precio de la HOJA de A');
reset role;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.v_tarifas$$, '42501', null, 'anon no lee v_tarifas');
reset role;

-- ============================================================ SQL directo: el trigger exige la tarifa
select pg_temp.adm();
select lives_ok($$select pg_temp.od('2025-03-20', 'HOJA', 90)$$, 'línea al precio de la tarifa vigente: se acepta');
select matches(pg_temp.err($$select pg_temp.od('2025-03-20', 'HOJA', 89)$$), '^P0001: el concepto HOJA cobra por tarifa \(Bs 90.00\)', 'otro precio: rechazado');
select matches(pg_temp.err($$select pg_temp.od('2025-07-20', 'HOJA', 90)$$), '^P0001: el concepto HOJA cobra por tarifa \(Bs 100.00\)', 'la tarifa es la de la fecha de la operación (julio: 100)');
select matches(pg_temp.err($$select pg_temp.od('2025-03-20', 'HOJA', null)$$), '^P0001: el concepto HOJA cobra por tarifa', 'línea sin precio: rechazada');
select matches(pg_temp.err($$select pg_temp.od('2025-02-10', 'NUEVA', 30)$$), '^P0001: el concepto NUEVA no tiene tarifa vigente al 2025-02-10', 'sin tarifa vigente');
select matches(pg_temp.err($$select pg_temp.od('2025-03-20', 'HOJA', 90, 'IUS')$$), '^P0001: el concepto HOJA cobra por tarifa: solo en caja BOB', 'en una caja USD');
select matches(pg_temp.err($$select pg_temp.od('2025-03-20', 'HOJA', 90, 'ING', 'HR', 'salida')$$), '^P0001: el concepto HOJA cobra por tarifa: solo en ventas', 'una salida por SQL directo: rechazada');
select matches(pg_temp.err($$select pg_temp.od('2025-03-20', 'HOJA', 90, 'ING', 'HR', 'entrada', 0.5)$$), '^P0001: el concepto HOJA cobra por tarifa: la cantidad debe ser entera', 'cantidad 0,5 por SQL directo: rechazada');
select lives_ok($$select pg_temp.od('2025-03-20', 'LIBRE', null)$$, 'importe libre por SQL directo: sin cambios');
-- Las anulaciones copian al original y quedan exentas: el 3-jul rige 100 y la copia de o1 conserva 90.
select pg_temp.an(pg_temp.id('o1'), '2025-07-03');
select is((select l.precio::text || '/' || o.total from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.revierte_a = pg_temp.id('o1')), '90.00/90.00',
  'anular una venta de marzo en julio: la copia conserva Bs 90, no toma los 100 de julio');
select is(pg_temp.saldo(), 999.50 + 50 + 50 + 30 + 40 + 90 + 90 - 90::numeric, 'saldo final de la caja: Bs 1259.50');

-- ============================================================ control caja contra mayor
select public.contabilizar_pendientes(200);
select is((select count(*)::int from app.operacion_pendiente), 1, 'las operaciones por SQL directo se contabilizaron; queda pendiente solo la del concepto sin regla');
select is((select count(*)::int from app.operacion_pendiente where id = pg_temp.id('o11')), 1, 'la de SINREGLA');
select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');

select * from finish();
rollback;
