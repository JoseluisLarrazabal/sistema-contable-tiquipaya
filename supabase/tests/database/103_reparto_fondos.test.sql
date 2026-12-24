begin;
select plan(175);

-- CC-01 parte A: reparto de una línea de regla entre fondos. No dependen del día en que corren: las fechas salen de app.hoy()
-- y las semanas de app.semanas_cobrables(org, hoy).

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
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Caja ingresos USD', 'deudora', 'activo', true, false, 'USD'),
  ('14', 'Banco Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('22', 'Retenciones', 'acreedora', 'pasivo', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('51', 'Gasto', 'deudora', 'gasto', true, false, 'BOB'),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- Los cinco fondos genéricos, más tres de apoyo (FC se cierra en la prueba).
select public.guardar_centro_costo(c, n, '2025-01-01')
from (values ('ADM', 'Administración'), ('PCA', 'Pro-Canastón'), ('PDE', 'Pro-Deporte'), ('PFE', 'Pro-Festividad'), ('FAS', 'FAS'),
             ('FC', 'Fondo que se cierra'), ('FX', 'Fondo X'), ('FZ', 'Fondo Z'), ('FQ', 'Fondo Q')) f (c, n);
select public.guardar_centro_costo('FF', 'Fondo que empieza hoy', pg_temp.hoy());

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'CB']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_cuenta_bancaria('BCO', 'Banco Bs', 'Banco de prueba', '100-1', 'BOB', '14');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
-- El reparto por fondo solo vale en conceptos con tarifa (importe_libre = false): su suma tiene que igualar el precio.
select public.guardar_concepto(c, c, 'ingreso_libre', 'HR', null, false, true, false)
from unnest(array['CANT', 'CANT2', 'CERR', 'USDX', 'VAL', 'BLQ', 'QQ', 'PQ', 'P250', 'SD']) c;
select public.guardar_concepto('LIBRE', 'LIBRE', 'ingreso_libre', 'HR', null, false, true);
select pg_temp.con();
select public.guardar_tarifa(c, '2025-01-01', t) from (values ('CANT', 100), ('CANT2', 95), ('CERR', 100), ('USDX', 100), ('VAL', 90), ('BLQ', 90),
  ('QQ', 100), ('PQ', 50), ('P250', 90)) v (c, t);
select pg_temp.adm();
-- Egresos y traspasos no cobran por tarifa: para probar los caminos del Debe, la retención y el traspaso (que siguen en generar_asiento),
-- la regla se guarda con el concepto en tarifa y luego se pasa a libre por SQL directo (guardar_concepto lo impide a propósito).
select public.guardar_concepto(c, c, 'egreso', 'EG', null, false, true, false) from unnest(array['EGR', 'EGR2']) c;
select public.guardar_concepto('TRAS', 'Traspaso con reparto', 'traspaso', 'CB', null, false, true, false);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10)
from generate_series(1, 3) n;
-- KAR-03: estas pruebas no ejercitan el bloqueo por nivelación (eso es la 104): sus vehículos están exentos de las gestiones 2020-2030.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g;

-- Org B: un concepto y la serie, sin los fondos de A.
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
select public.guardar_concepto('XB', 'Concepto de B', 'ingreso_libre', 'HR', null, false, true, false);
select pg_temp.adm();

create temp table sem as select s.lunes, s.gestion, s.semana, s.actual from app.semanas_cobrables('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy()) s;
grant select on sem to authenticated;
-- Entre dos gestiones no hay semana actual: se usan las dos últimas ofrecidas (siempre hay al menos dos).
create function pg_temp.cur() returns date language sql as $$ select lunes from sem order by lunes desc offset 1 limit 1 $$;
create function pg_temp.sig() returns date language sql as $$ select max(lunes) from sem $$; -- la última: siempre distinta de cur()
grant execute on function pg_temp.cur(), pg_temp.sig(), pg_temp.k(int), pg_temp.hoy() to authenticated;

create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp sequence sq start 90000;
create temp table op (k text primary key, id uuid);
create function pg_temp.ro(p_k text, p jsonb) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(p || jsonb_build_object('idempotency_key', 'k-' || nextval('sq')), true);
  perform pg_temp.flush();
  insert into op values (p_k, v);
  return v;
end $$;
-- Cobro en Bs de un concepto, con fecha de hoy menos p_dias.
create function pg_temp.rl(p_k text, p_conc text, p_imp numeric, p_dias int default 0) returns uuid language sql as $$
  select pg_temp.ro(p_k, jsonb_build_object('sentido', 'entrada', 'caja', 'ING', 'fecha', (pg_temp.hoy() - p_dias)::text,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', p_conc, 'importe', p_imp)))) $$;
create function pg_temp.id(p text) returns uuid language sql as $$ select id from op where k = p $$;
create function pg_temp.cobro(p_clave uuid, p_veh uuid, p_lunes date[], p_ahorro numeric, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_hojas(p_clave, p_veh, p_lunes, p_ahorro, p_total);
  perform pg_temp.flush();
  return v;
end $$;
create function pg_temp.hoja(p_clave uuid) returns uuid language sql as $$
  select id from app.operacion where grupo_id = p_clave and serie = 'HR' and revierte_a is null $$;
create function pg_temp.an(p_id uuid, p_motivo text default 'error de cobro') returns uuid language plpgsql as $$
declare v uuid;
begin v := app.anular_operacion(p_id, pg_temp.hoy(), p_motivo); perform pg_temp.flush(); return v; end $$;
-- Reparto del asiento de una operación por fondo: 'ADM H 57.00 | FAS H 6.00 ...' (solo líneas con fondo; la caja no lleva fondo).
create function pg_temp.rep(p_op uuid) returns text language sql as $$
  select string_agg(f.codigo || case when l.debe > 0 then ' D ' || l.debe else ' H ' || l.haber end, ' | ' order by f.codigo, l.n)
  from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.centro_costo f on f.id = l.centro_costo_id
  where a.operacion_id = p_op $$;
create function pg_temp.motivo(p_op uuid) returns text language sql as $$
  select motivo from app.operacion_motivo where operacion_id = p_op $$;
create function pg_temp.nasientos(p_op uuid) returns int language sql as $$ select count(*)::int from app.asiento where operacion_id = p_op $$;
create function pg_temp.saldo_fondo(p_f text) returns numeric language sql as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.centro_costo f on f.id = l.centro_costo_id where f.codigo = p_f $$;
-- Control general: cada caja = lo contabilizado según operacion = el saldo de su cuenta en el mayor (en su moneda).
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
grant execute on function pg_temp.err(text), pg_temp.flush(), pg_temp.ro(text, jsonb), pg_temp.rl(text, text, numeric, int), pg_temp.id(text), pg_temp.cobro(uuid, uuid, date[], numeric, numeric),
  pg_temp.hoja(uuid), pg_temp.an(uuid, text), pg_temp.rep(uuid), pg_temp.motivo(uuid), pg_temp.nasientos(uuid), pg_temp.saldo_fondo(text), pg_temp.cuadre()
  to authenticated;
grant all on op to authenticated;

-- ============================================================ estructura
select ok(has_table_privilege('authenticated', 'app.regla_linea_fondo', 'select') and not has_table_privilege('authenticated', 'app.regla_linea_fondo', 'insert')
  and not has_table_privilege('authenticated', 'app.regla_linea_fondo', 'update') and not has_table_privilege('authenticated', 'app.regla_linea_fondo', 'delete')
  and not has_table_privilege('anon', 'app.regla_linea_fondo', 'select'), 'regla_linea_fondo: authenticated solo lee, anon nada (igual que regla_linea)');
select is((select relrowsecurity from pg_class where oid = 'app.regla_linea_fondo'::regclass), true, 'regla_linea_fondo con RLS');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.regla_linea_fondo'::regclass and t.tgname in ('regla_inmutable', 'regla_linea_fondo_usada')
    and t.tgenabled = 'A'), 2, 'inmutable ante UPDATE y protegida ante DELETE de una regla usada (ENABLE ALWAYS)');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.regla_linea_fondo'::regclass and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A'), 2,
  'auditada con app.auditar_tabla (alta/baja y cambio)');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.regla_linea_fondo'::regclass and t.tgname = 'auditar_no_truncar' and t.tgenabled = 'A'), 1,
  'y no se puede vaciar');
select is((select count(*)::int from pg_indexes where schemaname = 'app' and tablename = 'asiento_linea' and indexname = 'asiento_linea_regla'), 1,
  'asiento_linea tiene índice por (org_id, regla_linea_id)');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.regla_contable'::regclass and t.tgname = 'regla_inmutable' and t.tgenabled = 'A'), 1,
  'regla_contable: inmutable salvo la marca de reemplazo (ENABLE ALWAYS)');
select matches(pg_temp.err($$update app.regla_contable set reemplazada_en = null$$), '^P0001: las reglas no se modifican', 'la marca no se quita ni se cambia otra columna');
select is((select count(*)::int from pg_indexes where schemaname = 'app' and tablename = 'regla_contable' and indexname = 'regla_contable_version_viva'), 1,
  'unicidad de la versión solo entre las no reemplazadas');
select is((select confdeltype::text from pg_constraint where conrelid = 'app.regla_linea_fondo'::regclass and confrelid = 'app.regla_linea'::regclass), 'c',
  'on delete cascade desde regla_linea');
select is((select count(*)::int from pg_constraint where conrelid = 'app.regla_linea_fondo'::regclass and contype = 'f' and array_length(conkey, 1) = 2), 2,
  'las dos FK son compuestas con org_id');
select is((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_schema = 'public' and table_name = 'v_reglas'),
  'regla_id,concepto,sentido,moneda,vigente_desde,vigente,n,lado,cuenta_codigo,caja_ref,importe,con_persona,con_fondo,fondos',
  'v_reglas: las columnas de siempre y fondos al final');

-- ============================================================ guardar_regla: cada validación
select pg_temp.con();
create function pg_temp.gr(p_lineas text, p_moneda text default null) returns text language sql as $$
  select pg_temp.err(format($f$select public.guardar_regla('VAL', 'entrada', %L, '2025-01-01', %L::jsonb)$f$, p_moneda, p_lineas)) $$;
grant execute on function pg_temp.gr(text, text) to authenticated;
-- Línea con reparto: cambia solo el fragmento «fondos»; las demás líneas son fijas.
create function pg_temp.fl(p_fondos text, p_extra text default '') returns text language sql as $$
  select '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"' || p_extra || ',"fondos":' || p_fondos || '}]' $$;
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":90}]')), '^P0001: línea 2: el reparto por fondo lleva de 2 a 20 fondos', 'un solo fondo se rechaza');
select matches(pg_temp.gr(pg_temp.fl((select jsonb_agg(jsonb_build_object('fondo', 'F' || n, 'importe', 1))::text from generate_series(1, 21) n))),
  '^P0001: línea 2: el reparto por fondo lleva de 2 a 20 fondos', 'más de 20 fondos se rechazan');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"ADM","importe":40}]')), '^P0001: línea 2: hay fondos repetidos', 'fondos repetidos');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"NOEXISTE","importe":40}]')), '^P0002: línea 2: fondo NOEXISTE no encontrado', 'fondo inexistente');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"FF","importe":40}]')), '^P0001: línea 2: el fondo FF no está vigente al 2025-01-01',
  'fondo que todavía no está vigente en la fecha de la regla');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":0},{"fondo":"FAS","importe":90}]')), '^P0001: línea 2: el importe de cada fondo', 'importe cero');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":-5},{"fondo":"FAS","importe":95}]')), '^P0001: línea 2: el importe de cada fondo', 'importe negativo');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50.005},{"fondo":"FAS","importe":39.995}]')), '^P0001: línea 2: el importe de cada fondo', 'más de 2 decimales');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":"50"},{"fondo":"FAS","importe":40}]')), '^P0001: línea 2: cada fondo del reparto es', 'importe como texto');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50,"x":1},{"fondo":"FAS","importe":40}]')), '^P0001: línea 2: clave desconocida x en el reparto', 'clave desconocida dentro del reparto');
select matches(pg_temp.gr(pg_temp.fl('["ADM","FAS"]')), '^P0001: línea 2: cada fondo del reparto es', 'elemento que no es objeto');
select matches(pg_temp.gr(pg_temp.fl('{"ADM":50}')), '^P0001: línea 2: tipos inválidos', 'fondos que no es lista');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]', ',"fondo":true')), '^P0001: línea 2: el reparto por fondo no se combina con fondo: true',
  'excluye fondo: true');
select matches(pg_temp.gr(replace(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]'), '"importe":"total","fondos"', '"importe":"neto","fondos"')),
  '^P0001: línea 2: el reparto por fondo solo vale con importe total', 'solo con importe total');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]'), 'USD'), '^P0001: línea 2: el reparto por fondo solo vale en reglas en Bs', 'regla en USD');
select matches(pg_temp.err($$select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]}]')$$),
  '^P0001: línea 2: el concepto LIBRE es de importe libre', 'concepto de importe libre: el reparto se rechaza');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]', ',"clave":1')), '^P0001: línea 2: clave desconocida clave', 'las claves desconocidas de la línea siguen rechazadas');
select is((select count(*)::int from app.regla_linea_fondo where regla_linea_id in (select l.id from app.regla_linea l join app.regla_contable r on r.id = l.regla_id
    join app.concepto k on k.id = r.concepto_id where k.codigo = 'VAL')), 0, 'ninguna validación fallida dejó filas');
select lives_ok($$select public.guardar_regla('VAL', 'entrada', 'BOB', '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":50.5},{"fondo":"FAS","importe":39.5}]}]')$$, 'regla en BOB con reparto válido (decimales)');
select lives_ok($$select public.guardar_regla('VAL', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":null}]')$$, 'fondos: null equivale a sin reparto');
select is((select con_fondo from app.regla_linea l join app.regla_contable r on r.id = l.regla_id join app.concepto k on k.id = r.concepto_id
  where k.codigo = 'VAL' and r.moneda is null and l.n = 2), false, 'sin reparto, con_fondo queda en false');
select is((select l.con_fondo from app.regla_linea l join app.regla_contable r on r.id = l.regla_id join app.concepto k on k.id = r.concepto_id
  where k.codigo = 'VAL' and r.moneda = 'BOB' and l.n = 2), true, 'con reparto, la línea queda con con_fondo = true');

-- ============================================================ hoja de Bs 90 con reparto que NO suma: el cobro no se frena
-- ADM 57 + PCA 18 + PDE 3 + PFE 6 = 84 (falta FAS): el cobro se registra y queda pendiente con su motivo.
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6}]}]');
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(1), (select v from ids where k = 'v1'), pg_temp.cur()),
  'cobrar_hojas no se frena: el cobro se registra aunque el reparto no sume');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(1)), 1, 'una operación registrada');
select is(pg_temp.nasientos(pg_temp.hoja(pg_temp.k(1))), 0, 'sin asiento: pendiente');
select is(pg_temp.motivo(pg_temp.hoja(pg_temp.k(1))),
  'el reparto por fondo suma Bs 84.00 por unidad y el precio cobrado es Bs 90.00: crea una versión de la regla con el reparto nuevo',
  'el motivo lo entiende una contadora');
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = (select v from ids where k = 'v1') and anulada_por is null), 1, 'y la semana queda cobrada');
select is(pg_temp.saldo_fondo('ADM'), 0::numeric, 'ningún fondo recibió nada del asiento que no se generó');

-- estado_configuracion: el concepto de la hoja no figura «listo» a secas; el reparto desviado es un aviso, no una falta.
select pg_temp.con();
select is((select ok::text || '/' || aviso::text from public.estado_configuracion() where clave = 'uso_hoja'), 'true/true', 'uso_hoja: aviso (ok, pero con aviso)');
select matches((select detalle from public.estado_configuracion() where clave = 'uso_hoja'), 'el reparto por fondo suma Bs 84.00 y la tarifa vigente es Bs 90.00', 'con la suma y la tarifa');
select pg_temp.con();
-- Se corrige la regla (misma fecha, no usada: se reemplaza con su reparto) y la operación se contabiliza.
select pg_temp.con();
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]}]')$$,
  'reemplazar una regla con reparto que no se usó');
select is((select count(*)::int from app.regla_linea_fondo f join app.regla_linea l on l.id = f.regla_linea_id join app.regla_contable r on r.id = l.regla_id
  join app.concepto k on k.id = r.concepto_id where k.codigo = 'HOJA'), 5, 'el reparto viejo se fue con su línea (cascade): quedan solo los 5 nuevos');
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '1', 'la operación se contabiliza tras corregir la regla');
select is((select aviso::text from public.estado_configuracion() where clave = 'uso_hoja'), 'false', 'corregida la regla, el aviso de uso_hoja se va');
select is(pg_temp.rep(pg_temp.hoja(pg_temp.k(1))), 'ADM H 57.00 | FAS H 6.00 | PCA H 18.00 | PDE H 3.00 | PFE H 6.00', 'cinco líneas al Haber, una por fondo');

-- ============================================================ cobrar_hojas de punta a punta con reparto (hoja + ahorro)
select pg_temp.con();
select lives_ok(format($$select pg_temp.cobro(%L, %L, array[%L]::date[], 10, 100)$$, pg_temp.k(2), (select v from ids where k = 'v2'), pg_temp.sig()),
  'cobrar una hoja con ahorro: el reparto no se mete con el ahorro');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(2) and revierte_a is null), 2, 'dos operaciones: hoja y ahorro');
select is(pg_temp.nasientos(pg_temp.hoja(pg_temp.k(2))), 1, 'la hoja es un solo ingreso con un solo asiento');
select is((select count(*)::int from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.hoja(pg_temp.k(2))), 6,
  'seis líneas: un Debe de caja y cinco Haber');
select is((select string_agg(c.codigo || ' ' || l.debe || '/' || l.haber, ' | ' order by l.n) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
  join app.cuenta c on c.id = l.cuenta_id where a.operacion_id = pg_temp.hoja(pg_temp.k(2)) and l.debe > 0), '11 90.00/0.00', 'un solo Debe: la caja, por Bs 90');
select is((select sum(l.haber) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.hoja(pg_temp.k(2))), 90.00,
  'la suma al Haber es exactamente la tarifa');
select is((select count(*)::int from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
  where a.operacion_id = pg_temp.hoja(pg_temp.k(2)) and c.codigo = '41'), 5, 'las cinco líneas al Haber son de la misma cuenta de ingreso');
select is((select count(*)::int from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.hoja(pg_temp.k(2))
  and l.regla_linea_id is not null), 6, 'todas conservan su regla_linea_id (trazabilidad)');
select is(pg_temp.rep(pg_temp.hoja(pg_temp.k(2))), 'ADM H 57.00 | FAS H 6.00 | PCA H 18.00 | PDE H 3.00 | PFE H 6.00', 'importes por fondo: 57/6/18/3/6');
select is((select string_agg(c.codigo || ' ' || l.haber, '' order by l.n) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
  join app.operacion o on o.id = a.operacion_id where o.grupo_id = pg_temp.k(2) and o.serie = 'AH' and l.haber > 0), '21 10.00', 'el ahorro sigue siendo una sola línea sin fondo');
select is(pg_temp.saldo_fondo('ADM') + pg_temp.saldo_fondo('PCA') + pg_temp.saldo_fondo('PDE') + pg_temp.saldo_fondo('PFE') + pg_temp.saldo_fondo('FAS'), 180.00,
  'dos hojas contabilizadas: Bs 180 repartidos entre los cinco fondos');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- v_reglas muestra el reparto
select pg_temp.con();
set local role authenticated;
select is((select fondos from public.v_reglas where concepto = 'HOJA' and lado = 'haber'),
  '[{"fondo":"ADM","importe":57.00},{"fondo":"FAS","importe":6.00},{"fondo":"PCA","importe":18.00},{"fondo":"PDE","importe":3.00},{"fondo":"PFE","importe":6.00}]'::jsonb,
  'v_reglas.fondos: el reparto por código de fondo');
select is((select fondos from public.v_reglas where concepto = 'HOJA' and lado = 'debe'), null, 'v_reglas.fondos es null en la línea sin reparto');
select is((select count(*)::int from public.v_reglas where concepto = 'HOJA'), 2, 'v_reglas sigue teniendo una fila por línea (el reparto no la multiplica)');
reset role;

-- ============================================================ cantidad mayor que 1
select pg_temp.con();
select public.guardar_regla('CANT', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":40}]}]');
select lives_ok($$select pg_temp.ro('cant', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CANT","cantidad":3}]}')$$, 'venta de 3 unidades a Bs 100 (la tarifa)');
select is(pg_temp.rep(pg_temp.id('cant')), 'ADM H 180.00 | FAS H 120.00', 'importe del fondo × cantidad: 60 × 3 y 40 × 3');
select is((select sum(l.haber) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.id('cant')), 300.00, 'suma exacta: Bs 300');
-- Cantidad 2 con importe 190 contra un reparto de 100 por unidad (CANT2): no se reescala, queda pendiente.
select public.guardar_regla('CANT2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":40}]}]');
select lives_ok($$select pg_temp.ro('cant2', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CANT2","cantidad":2}]}')$$, 'el cobro se registra (tarifa 95, 2 unidades: 190)');
select is(pg_temp.nasientos(pg_temp.id('cant2')), 0, 'cantidad 2 con importe 190: no se reescala, queda pendiente');
select is(pg_temp.motivo(pg_temp.id('cant2')),
  'el reparto por fondo suma Bs 100.00 por unidad y el precio cobrado es Bs 95.00: crea una versión de la regla con el reparto nuevo', 'motivo por unidad');
-- Se reemplaza la regla (misma fecha, sin uso) por el reparto de Bs 95 y se contabiliza: 190 = 2 × 95.
select public.guardar_regla('CANT2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":55},{"fondo":"FAS","importe":40}]}]');
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '1', 'tras reemplazar la regla la operación se contabiliza');
select is(pg_temp.rep(pg_temp.id('cant2')), 'ADM H 110.00 | FAS H 80.00', 'con el reparto nuevo: 55 × 2 y 40 × 2');

-- ============================================================ fondo cerrado
-- Por la API ya no se llega a una regla vigente que reparta a un fondo cerrado (guardar_regla y el cierre lo impiden: ver más abajo).
-- Si pasara igual (SQL directo, o un cierre anterior a esta regla), el cobro no se frena: se apaga el trigger solo para armar el caso.
select public.guardar_regla('CERR', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FC","importe":50},{"fondo":"FX","importe":50}]}]');
alter table app.centro_costo disable trigger centro_costo_validar;
select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'FC'), pg_temp.hoy() - 1, 'fondo cerrado en la prueba');
alter table app.centro_costo enable trigger centro_costo_validar;
select lives_ok($$select pg_temp.ro('cerr', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CERR"}]}')$$, 'una regla vigente reparte a un fondo cerrado: el cobro no falla');
select is((select count(*)::int from app.operacion where id = pg_temp.id('cerr')), 1, 'la operación existe');
select is(pg_temp.nasientos(pg_temp.id('cerr')), 0, 'sin asiento: pendiente');
select matches(pg_temp.motivo(pg_temp.id('cerr')), '^el fondo FC no está vigente al ', 'con el motivo del fondo');
select is(pg_temp.saldo_fondo('FX'), 0::numeric, 'el otro fondo del reparto tampoco recibió nada (todo o nada)');
alter table app.centro_costo disable trigger centro_costo_validar;
select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'FC'), pg_temp.hoy(), 'cierre movido a hoy');
alter table app.centro_costo enable trigger centro_costo_validar;
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '1', 'al corregir el fondo la operación se contabiliza');
select is(pg_temp.rep(pg_temp.id('cerr')), 'FC H 50.00 | FX H 50.00', 'y reparte a ambos');
select matches(pg_temp.err($$select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'FC'), pg_temp.hoy() - 1, 'atrás')$$),
  '^P0001: el fondo tiene asientos posteriores al ', 'el mensaje de asientos posteriores no cambia (la pantalla lo traduce)');

-- Cierre bajo una regla que reparte al fondo: se rechaza hasta crear una versión sin él.
select public.guardar_regla('QQ', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FQ","importe":50},{"fondo":"FZ","importe":50}]}]');
select matches(pg_temp.err(format($$select public.cerrar_centro_costo(%L, %L, 'se cierra')$$, (select id from app.centro_costo where codigo = 'FQ'), pg_temp.hoy() - 1)),
  '^P0001: una regla contable reparte a este fondo después del .*: crea antes una versión de la regla sin este fondo', 'cerrar un fondo que una regla vigente reparte');
select public.guardar_regla('QQ', 'entrada', null, pg_temp.hoy(), '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FQ","importe":50},{"fondo":"FZ","importe":50}]}]');
select matches(pg_temp.err(format($$select public.cerrar_centro_costo(%L, %L, 'se cierra')$$, (select id from app.centro_costo where codigo = 'FQ'), pg_temp.hoy() - 1)),
  '^P0001: una regla contable reparte', 'y una versión futura (desde hoy) que lo reparte también lo impide');
select public.guardar_regla('QQ', 'entrada', null, pg_temp.hoy(), '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":50},{"fondo":"FZ","importe":50}]}]');
select lives_ok(format($$select public.cerrar_centro_costo(%L, %L, 'se cierra')$$, (select id from app.centro_costo where codigo = 'FQ'), pg_temp.hoy() - 1),
  'con una versión sin el fondo desde el día siguiente al cierre, el cierre pasa');
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"FQ","importe":50},{"fondo":"FX","importe":40}]')), '^P0001: línea 2: el fondo FQ cierra el .* y esta regla seguiría rigiendo después: crea antes la versión siguiente',
  'guardar_regla no acepta un fondo con cierre puesto si la regla sigue rigiendo después del cierre');
-- Con la versión siguiente de la misma clave a más tardar el día después del cierre (QQ cambia hoy), la regla vieja puede nombrar al fondo: igual que centro_costo_validar.
select lives_ok($$select public.guardar_regla('QQ', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FQ","importe":50},{"fondo":"FZ","importe":50}]}]')$$,
  'un fondo cerrado se acepta si otra versión de la regla empieza a más tardar el día siguiente al cierre');

-- ============================================================ anulación: la reversión reparte igual y cada fondo vuelve a cero
select pg_temp.con();
select is(pg_temp.saldo_fondo('PCA'), 36.00, 'antes de anular: PCA tiene 18 × 2');
select lives_ok(format($$select pg_temp.an(pg_temp.hoja(%L))$$, pg_temp.k(2)), 'anula la hoja cobrada con ahorro');
select is((select count(*)::int from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.asiento o on o.id = a.revierte_a
  where o.operacion_id = pg_temp.hoja(pg_temp.k(2))), 6, 'la reversión repite las seis líneas');
select is(pg_temp.saldo_fondo('PCA'), 18.00, 'PCA: baja 18 (la otra hoja sigue)');
select lives_ok(format($$select pg_temp.an(pg_temp.hoja(%L))$$, pg_temp.k(1)), 'anula la otra hoja');
select is((select string_agg(f.codigo || ' ' || s.saldo, ', ' order by f.codigo) from app.centro_costo f cross join lateral
  (select coalesce(sum(l.haber - l.debe), 0) as saldo from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
   join app.operacion o on o.id = a.operacion_id join app.operacion_linea ol on ol.operacion_id = o.id join app.concepto k on k.id = ol.concepto_id
   where l.centro_costo_id = f.id and k.codigo = 'HOJA') s where f.codigo in ('ADM', 'PCA', 'PDE', 'PFE', 'FAS')),
  'ADM 0.00, FAS 0.00, PCA 0.00, PDE 0.00, PFE 0.00', 'las hojas anuladas: cada fondo vuelve a cero');
select is(pg_temp.cuadre(), '', 'caja = mayor tras anular');

-- ============================================================ USD con regla sin moneda: error claro al generar el asiento
select public.guardar_regla('USDX', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":60},{"fondo":"FZ","importe":40}]}]');
-- Un concepto con tarifa no cobra en USD: para ejercitar la defensa de generar_asiento se pasa a libre por SQL directo.
update app.concepto set importe_libre = true where codigo = 'USDX' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select lives_ok($$select pg_temp.ro('usd', '{"sentido":"entrada","caja":"IUS","tc":6.96,"lineas":[{"concepto":"USDX","importe":100}]}')$$, 'cobro en USD: se registra');
select is(pg_temp.nasientos(pg_temp.id('usd')), 0, 'sin asiento');
select is(pg_temp.motivo(pg_temp.id('usd')), 'el reparto por fondo solo vale para operaciones en Bs y esta es en USD', 'pendiente con motivo claro');

-- ============================================================ reglas usadas: se revisan, no se editan
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]}]')$$,
  'revisar una regla usada (misma fecha) la deja reemplazada y crea otra');
select is((select count(*)::int from app.regla_linea_fondo f join app.regla_linea l on l.id = f.regla_linea_id join app.regla_contable r on r.id = l.regla_id
  join app.concepto k on k.id = r.concepto_id where k.codigo = 'HOJA' and r.reemplazada_en is not null), 5, 'el reparto de la versión reemplazada quedó intacto');
select is((select count(*)::int from app.asiento_linea al join app.regla_linea l on l.id = al.regla_linea_id join app.regla_contable r on r.id = l.regla_id
  join app.concepto k on k.id = r.concepto_id where k.codigo = 'HOJA' and r.reemplazada_en is not null), 24, 'y los asientos hechos (con sus reversiones) siguen apuntando a ella');
select pg_temp.con();
set local role authenticated;
select is((select count(*)::int from public.v_reglas where concepto = 'HOJA'), 2, 'v_reglas muestra solo la versión vigente (dos líneas)');
reset role;
select pg_temp.con();
select matches(pg_temp.err($$delete from app.regla_linea_fondo where regla_linea_id in (select id from app.regla_linea where con_fondo and importe = 'total'
  and regla_id in (select r.id from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'HOJA' and r.reemplazada_en is not null))$$),
  '^23503: la regla ya se usó en un asiento: su reparto es inmutable', 'borrar el reparto de una versión usada (SQL directo) se rechaza');
select matches(pg_temp.err($$delete from app.regla_contable where reemplazada_en is not null$$), '^23503', 'y tampoco se borra la regla (FK desde los asientos)');
select matches(pg_temp.err($$update app.regla_contable set vigente_desde = '2025-02-01' where reemplazada_en is not null$$), '^P0001: las reglas no se modifican', 'ni se edita otra columna de una reemplazada');
select is((select count(*)::int from app.audit_log where tabla = 'regla_contable' and accion = 'UPDATE' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), (select count(*)::int from app.regla_contable where reemplazada_en is not null),
  'cada reemplazo queda en la bitácora');

-- ============================================================ un asiento anulado no bloquea la regla del día
-- Las hojas de hoy (90) se contabilizaron y se anularon: tarifa y regla nuevas de 100 el mismo día, y un cobro de 100 se contabiliza.
select pg_temp.con();
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('HOJA', pg_temp.hoy(), 100, false,
  '[{"fondo":"ADM","importe":67},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]')$$,
  'tarifa de 100 desde hoy, con su reparto (las hojas de hoy están anuladas)');
select pg_temp.con();
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', null, pg_temp.hoy(), '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":67},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]}]')$$,
  'regla nueva de 100 desde hoy: el asiento anulado no la bloquea');
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro(%L, %L, array[%L]::date[], null, 100)$$, pg_temp.k(3), (select v from ids where k = 'v3'), pg_temp.cur()), 'cobro a 100');
select is(pg_temp.rep(pg_temp.hoja(pg_temp.k(3))), 'ADM H 67.00 | FAS H 6.00 | PCA H 18.00 | PDE H 3.00 | PFE H 6.00', 'contabilizado con el reparto nuevo');
select pg_temp.con();

-- ============================================================ inmutabilidad, aislamiento y permisos
select matches(pg_temp.err($$insert into app.regla_linea_fondo (org_id, regla_linea_id, centro_costo_id, importe)
  select f.org_id, f.regla_linea_id, (select id from app.centro_costo where codigo = 'FZ'), 1 from app.regla_linea_fondo f
  join app.regla_linea l on l.id = f.regla_linea_id join app.regla_contable r on r.id = l.regla_id join app.concepto k on k.id = r.concepto_id
  where k.codigo = 'HOJA' and r.vigente_desde = '2025-01-01' and r.reemplazada_en is not null limit 1$$), '^23503: la regla ya se usó en un asiento', 'agregar un fondo al reparto de una regla usada (SQL directo)');
select matches(pg_temp.err($$update app.regla_linea_fondo set importe = 1$$), '^P0001: las reglas no se modifican', 'UPDATE del reparto (SQL directo)');
select matches(pg_temp.err($$insert into app.regla_linea_fondo (org_id, regla_linea_id, centro_costo_id, importe)
  select 'bbbbbbbb-0000-0000-0000-000000000001', regla_linea_id, (select id from app.centro_costo where codigo = 'FZ'), 1
  from app.regla_linea_fondo where centro_costo_id = (select id from app.centro_costo where codigo = 'ADM') limit 1$$),
  '^23503', 'una fila de B no puede apuntar a la línea ni al fondo de A (FK compuesta)');
select matches(pg_temp.err($$insert into app.regla_linea_fondo (org_id, regla_linea_id, centro_costo_id, importe)
  select org_id, regla_linea_id, centro_costo_id, 1 from app.regla_linea_fondo limit 1$$), '^23505', 'único por línea y fondo');
select matches(pg_temp.err($$insert into app.regla_linea_fondo (org_id, regla_linea_id, centro_costo_id, importe)
  select org_id, regla_linea_id, (select id from app.centro_costo where codigo = 'FZ'), 0 from app.regla_linea_fondo limit 1$$), '^23514', 'importe mayor que cero');

select pg_temp.admb();
select matches(pg_temp.err($$select public.guardar_regla('XB', 'entrada', null, '2025-01-01', '[{"lado":"debe","cuenta":"11","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]}]')$$),
  '^P0002: línea 2: fondo ADM no encontrado', 'B no puede repartir a los fondos de A');
set local role authenticated;
select is((select count(*)::int from app.regla_linea_fondo), 0, 'B no ve el reparto de A');
reset role;

select pg_temp.aux();
select matches(pg_temp.gr(pg_temp.fl('[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]')), '^42501', 'AUX no guarda reglas');
set local role authenticated;
select is((select count(*)::int from app.regla_linea_fondo), 0, 'AUX no lee el reparto');
select is((select count(*)::int from public.v_reglas), 0, 'ni v_reglas');
reset role;
select pg_temp.con();
set local role authenticated;
select ok((select count(*) from app.regla_linea_fondo) > 0, 'CON lee el reparto');
reset role;

-- ============================================================ revisión de una regla usada
-- BLQ: tarifa 90, regla con reparto de 100. Dos cobros de 90 quedan pendientes. Hoy la tarifa pasa a 100 y ese cobro coincide con el
-- reparto: se contabiliza con la regla del día 1, que queda usada. Los pendientes se arreglan revisando la regla (versión usada: se marca
-- reemplazada y se crea otra con la misma fecha), sin esperar a nada.
select pg_temp.con();
select public.guardar_regla('BLQ', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":60},{"fondo":"FZ","importe":40}]}]');
select pg_temp.rl('b1', 'BLQ', 90, 3);
select pg_temp.rl('b2', 'BLQ', 90, 1);
select is(pg_temp.nasientos(pg_temp.id('b1')) + pg_temp.nasientos(pg_temp.id('b2')), 0, 'los dos cobros de 90 quedan pendientes');
-- La tarifa se escribe directo: guardar_tarifa ya exige el reparto y crearía una versión de la regla desde hoy, y aquí se prueba justo el desvío
-- entre una regla del día 1 que reparte 100 y una tarifa que pasó de 90 a 100.
reset role;
select lives_ok($$insert into app.tarifa (org_id, concepto_id, vigente_desde, precio)
  select org_id, id, pg_temp.hoy(), 100 from app.concepto where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'BLQ'$$, 'la tarifa pasa a 100 desde hoy');
select pg_temp.con();
select lives_ok($$select pg_temp.rl('b3', 'BLQ', 100, 0)$$, 'el cobro de hoy (100)');
select is(pg_temp.nasientos(pg_temp.id('b3')), 1, 'se contabiliza de inmediato: no espera a los cobros anteriores');
select is(pg_temp.rep(pg_temp.id('b3')), 'FX H 60.00 | FZ H 40.00', 'con el reparto de la regla del día 1');
select is((select count(*)::int from app.operacion_pendiente p join app.operacion_linea l on l.operacion_id = p.id join app.concepto k on k.id = l.concepto_id where k.codigo = 'BLQ'), 2,
  'siguen pendientes los dos de 90');
-- Revisión a 90: la versión del día 1 está usada (b3): queda intacta y marcada.
select lives_ok($$select public.guardar_regla('BLQ', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":50},{"fondo":"FZ","importe":40}]}]')$$, 'revisar la regla usada ya no se rechaza');
select is((select count(*)::int from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'BLQ' and r.vigente_desde = '2025-01-01'), 2,
  'quedan dos versiones con esa fecha');
select is((select count(*)::int from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'BLQ' and r.vigente_desde = '2025-01-01' and r.reemplazada_en is not null), 1,
  'la vieja marcada como reemplazada');
select is((select string_agg(f.importe::text, ',' order by f.importe) from app.regla_linea_fondo f join app.regla_linea l on l.id = f.regla_linea_id
  join app.regla_contable r on r.id = l.regla_id join app.concepto k on k.id = r.concepto_id where k.codigo = 'BLQ' and r.reemplazada_en is not null), '40.00,60.00',
  'y con su reparto intacto');
select is(pg_temp.rep(pg_temp.id('b3')), 'FX H 60.00 | FZ H 40.00', 'el asiento de hoy no cambia');
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '2', 'una llamada resuelve los dos pendientes, con la versión nueva');
select is(pg_temp.rep(pg_temp.id('b1')) || ' / ' || pg_temp.rep(pg_temp.id('b2')), 'FX H 50.00 | FZ H 40.00 / FX H 50.00 | FZ H 40.00', 'cada uno con el reparto de 90');
-- Segunda revisión (ahora 100): lo ya contabilizado queda como estaba.
select lives_ok($$select public.guardar_regla('BLQ', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":70},{"fondo":"FZ","importe":30}]}]')$$, 'segunda revisión (la versión de 90 está usada)');
select is((select count(*)::int from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'BLQ' and r.reemplazada_en is not null), 2, 'dos versiones reemplazadas');
select is(pg_temp.rep(pg_temp.id('b1')) || ' / ' || pg_temp.rep(pg_temp.id('b3')), 'FX H 50.00 | FZ H 40.00 / FX H 60.00 | FZ H 40.00', 'los asientos viejos no cambian');
select lives_ok($$select pg_temp.rl('b4', 'BLQ', 100, 0)$$, 'un cobro nuevo de 100');
select is(pg_temp.rep(pg_temp.id('b4')), 'FX H 70.00 | FZ H 30.00', 'usa la versión revisada vigente');
select is(pg_temp.cuadre(), '', 'caja = mayor tras las revisiones');
select is((select sum(l.haber - l.debe) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.operacion o on o.id = a.operacion_id
  join app.operacion_linea ol on ol.operacion_id = o.id join app.concepto k on k.id = ol.concepto_id where k.codigo = 'BLQ' and l.centro_costo_id is not null),
  90.00 + 90.00 + 100.00 + 100.00, 'el mayor por fondo de BLQ suma lo cobrado (90 + 90 + 100 + 100)');
-- Anular el cobro hecho con una versión reemplazada: la reversión espeja el original.
select lives_ok($$select pg_temp.an(pg_temp.id('b3'), 'prueba de espejo')$$, 'anular el asiento hecho con una versión reemplazada');
select is((select string_agg(f.codigo || ' ' || (l.debe - l.haber), ' | ' order by f.codigo) from app.asiento a join app.asiento r on r.revierte_a = a.id
  join app.asiento_linea l on l.asiento_id = r.id join app.centro_costo f on f.id = l.centro_costo_id where a.operacion_id = pg_temp.id('b3')), 'FX 60.00 | FZ 40.00',
  'la reversión espeja el original: 60 y 40 al Debe');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- Cobro equivocado y anulado el mismo día de una tarifa y regla nuevas (SD empieza hoy).
select pg_temp.con();
select public.guardar_tarifa('SD', pg_temp.hoy(), 90);
select pg_temp.con();
select public.guardar_regla('SD', 'entrada', null, pg_temp.hoy(), '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":50},{"fondo":"FZ","importe":40}]}]');
select pg_temp.rl('s1', 'SD', 90, 0);
select is(pg_temp.nasientos(pg_temp.id('s1')), 1, 'cobro de 90 contabilizado el primer día');
select lives_ok($$select pg_temp.an(pg_temp.id('s1'), 'cobro equivocado')$$, 'se anula');
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('SD', pg_temp.hoy(), 100, false, '[{"fondo":"FX","importe":60},{"fondo":"FZ","importe":40}]')$$,
  'tarifa nueva el mismo día, con su reparto (el asiento anulado no cuenta)');
select pg_temp.con();
select lives_ok($$select public.guardar_regla('SD', 'entrada', null, pg_temp.hoy(), '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":60},{"fondo":"FZ","importe":40}]}]')$$, 'y reparto nuevo el mismo día (revisión de la versión usada)');
select lives_ok($$select pg_temp.rl('s2', 'SD', 100, 0)$$, 'el cobro de 100');
select is(pg_temp.rep(pg_temp.id('s2')), 'FX H 60.00 | FZ H 40.00', 'se contabiliza con la versión nueva');
select is(pg_temp.saldo_fondo('FX') - (select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
  join app.operacion o on o.id = a.operacion_id join app.operacion_linea ol on ol.operacion_id = o.id join app.concepto k on k.id = ol.concepto_id
  join app.centro_costo f on f.id = l.centro_costo_id where k.codigo <> 'SD' and f.codigo = 'FX'), 60.00, 'el cobro equivocado y su reversión no dejan saldo: queda solo el de 100');

-- Un pendiente por otra causa no frena a los demás: PQ tiene regla solo desde hoy, el cobro de hace 5 días no tiene regla.
select public.guardar_regla('PQ', 'entrada', null, pg_temp.hoy(), '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":30},{"fondo":"FZ","importe":20}]}]');
select pg_temp.rl('q1', 'PQ', 50, 5);
select pg_temp.rl('q2', 'PQ', 50, 0);
select is(pg_temp.nasientos(pg_temp.id('q1'))::text || pg_temp.nasientos(pg_temp.id('q2')), '01', 'el cobro sin regla queda pendiente y el de hoy se contabiliza');

-- 250 pendientes se resuelven en dos llamadas (200 + 50).
select public.guardar_regla('P250', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":60},{"fondo":"FZ","importe":40}]}]');
select pg_temp.rl('m' || n, 'P250', 90, 0) from generate_series(1, 250) n;
select is((select count(*)::int from app.operacion_pendiente p join app.operacion_linea l on l.operacion_id = p.id join app.concepto k on k.id = l.concepto_id where k.codigo = 'P250'), 250,
  '250 cobros pendientes');
select lives_ok($$select public.guardar_regla('P250', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":50},{"fondo":"FZ","importe":40}]}]')$$, 'se corrige la regla (sin uso: se reemplaza)');
-- Otros pendientes (USD, sin regla) ocupan lugar en el lote y se reintentan: lo que cuenta es que dos llamadas resuelvan los 250.
select is((public.contabilizar_pendientes(200) ->> 'contabilizadas')::int + (public.contabilizar_pendientes(200) ->> 'contabilizadas')::int, 250, 'dos llamadas contabilizan los 250');
select is((select count(*)::int from app.operacion_pendiente p join app.operacion_linea l on l.operacion_id = p.id join app.concepto k on k.id = l.concepto_id where k.codigo = 'P250'), 0, 'ninguno queda pendiente');

-- ============================================================ varias líneas, reparto al Debe, retención y traspaso en Bs
select pg_temp.con();
select lives_ok($$select pg_temp.ro('multi', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CANT","cantidad":2},
  {"concepto":"LIBRE","importe":50},{"concepto":"CANT2"}]}')$$, 'una operación con dos líneas con reparto y una sin él');
select is(pg_temp.rep(pg_temp.id('multi')), 'ADM H 120.00 | ADM H 55.00 | FAS H 80.00 | FAS H 40.00', 'cada línea reparte con su propia regla y cantidad');
select is((select sum(l.haber) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.id('multi')), 345.00,
  'la suma al Haber es el total de la operación: la línea sin reparto no se pierde');

select public.guardar_regla('EGR', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total","fondos":[{"fondo":"ADM","importe":30},{"fondo":"FAS","importe":70}]},
  {"lado":"haber","caja":"origen","importe":"total"}]');
update app.concepto set importe_libre = true where codigo = 'EGR' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select lives_ok($$select pg_temp.ro('egr', '{"sentido":"salida","caja":"ING","lineas":[{"concepto":"EGR","importe":100}]}')$$, 'egreso con el reparto al Debe');
select is(pg_temp.rep(pg_temp.id('egr')), 'ADM D 30.00 | FAS D 70.00', 'una línea al Debe por fondo');

select public.guardar_regla('EGR2', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":40}]},
  {"lado":"haber","caja":"origen","importe":"neto"},{"lado":"haber","importe":"retencion"}]');
update app.concepto set importe_libre = true where codigo = 'EGR2' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select lives_ok($$select pg_temp.ro('ret', '{"sentido":"salida","caja":"ING","retenciones":[{"cuenta":"22","importe":10,"respaldo":"R-1"}],
  "lineas":[{"concepto":"EGR2","importe":100}]}')$$, 'egreso con retención y reparto');
select is(pg_temp.rep(pg_temp.id('ret')), 'ADM D 60.00 | FAS D 40.00', 'el gasto se reparte por el importe total');
select is((select string_agg(c.codigo || ' ' || l.haber, ' | ' order by c.codigo) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
  join app.cuenta c on c.id = l.cuenta_id where a.operacion_id = pg_temp.id('ret') and l.haber > 0), '11 90.00 | 22 10.00', 'la caja sale neto y la retención va a su cuenta');

select public.guardar_regla('TRAS', 'salida', null, '2025-01-01', '[{"lado":"haber","caja":"origen","importe":"total","fondos":[{"fondo":"ADM","importe":40},{"fondo":"FAS","importe":60}]},
  {"lado":"debe","caja":"destino","importe":"destino"}]');
update app.concepto set importe_libre = true where codigo = 'TRAS' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select lives_ok($$select pg_temp.ro('tras', '{"sentido":"salida","caja":"ING","caja_destino":"BCO","importe_destino":100,"lineas":[{"concepto":"TRAS","importe":100}]}')$$,
  'traspaso en Bs con reparto en la caja de origen');
select is((select tipo::text from app.asiento where operacion_id = pg_temp.id('tras')), 'traspaso', 'es un asiento de traspaso');
select is(pg_temp.rep(pg_temp.id('tras')), 'ADM H 40.00 | FAS H 60.00', 'repartido por fondo');
select is(pg_temp.cuadre(), '', 'caja = mayor tras todos los repartos');

-- ============================================================ cantidad fraccionaria
-- CANT cobra por tarifa (cantidad entera): para llegar a la defensa de generar_asiento se pasa a libre por SQL directo.
update app.concepto set importe_libre = true where codigo = 'CANT' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select lives_ok($$select pg_temp.ro('frac', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CANT","cantidad":2.5,"precio":100}]}')$$, 'cantidad 2.5: el cobro se registra');
select is(pg_temp.motivo(pg_temp.id('frac')), 'el reparto por fondo exige cantidad entera y la línea tiene 2.5', 'queda pendiente con su propio motivo');

-- estado_configuracion, fila «conceptos»: con todos los conceptos con regla y tarifa, un reparto que no suma es solo un aviso.
select public.guardar_concepto('TAR', 'Con tarifa', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON}');
select pg_temp.con();
select public.guardar_tarifa('TAR', '2025-01-01', 50);
select pg_temp.con();
select public.guardar_regla('TAR', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":30},{"fondo":"FAS","importe":15}]}]');
select pg_temp.con();
select is((select ok::text || '/' || aviso::text from public.estado_configuracion() where clave = 'conceptos'), 'true/true', 'conceptos: con un reparto que no suma, aviso');
select pg_temp.con();
select public.guardar_regla('TAR', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":30},{"fondo":"FAS","importe":20}]}]');
select pg_temp.con();
select is((select ok::text || '/' || aviso::text from public.estado_configuracion() where clave = 'conceptos'), 'true/false', 'y sin aviso cuando suma');
select pg_temp.con();

-- ============================================================ importe libre y reparto
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_concepto('BLQ', 'BLQ', 'ingreso_libre', 'HR', null, false, true, true)$$),
  '^P0001: el concepto BLQ tiene reglas que reparten por fondo', 'un concepto con reparto no pasa a importe libre');
select lives_ok($$select public.guardar_concepto('BLQ', 'BLQ', 'ingreso_libre', 'HR', null, false, true, false)$$, 'y sí se puede editar sin cambiar a libre');
select pg_temp.con();

-- ============================================================ las versiones reemplazadas no cuentan para cerrar un fondo
-- FW lo reparte la versión 1, usada y reemplazada por otra sin FW: el cierre mira solo la versión vigente.
select public.guardar_centro_costo('FW', 'Fondo W', '2025-01-01');
select public.guardar_concepto('PW', 'PW', 'ingreso_libre', 'HR', null, false, true, false);
select pg_temp.con();
select public.guardar_tarifa('PW', '2025-01-01', 10);
select pg_temp.con();
select public.guardar_regla('PW', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FW","importe":5},{"fondo":"ADM","importe":5}]}]');
select pg_temp.rl('w1', 'PW', 10, 0);
select public.guardar_regla('PW', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FX","importe":5},{"fondo":"ADM","importe":5}]}]');
select is((select count(*)::int from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'PW' and r.reemplazada_en is not null), 1, 'PW: una versión reemplazada que reparte a FW');
select lives_ok(format($$select public.cerrar_centro_costo(%L, pg_temp.hoy(), 'cierre de FW')$$, (select id from app.centro_costo where codigo = 'FW')),
  'FW se cierra: la versión que lo repartía está reemplazada y la vigente no lo nombra');

-- ============================================================ sin_resolver (activar plan) mira solo la versión vigente
-- SR: la versión 1 usa la cuenta 51 y se usa; la revisión usa la 41. Un plan sin la 51 no la reclama.
select public.guardar_concepto('SR', 'SR', 'ingreso_libre', 'HR', null, false, true, false);
select pg_temp.con();
select public.guardar_tarifa('SR', '2025-01-01', 10);
select pg_temp.con();
select public.guardar_regla('SR', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"51","importe":"total"}]');
select pg_temp.rl('sr1', 'SR', 10, 0);
select public.guardar_regla('SR', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
insert into app.plan_cuentas (org_id, codigo, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, c.codigo, c.nombre, 'acreedora', 'ingreso', c.imp, false, 'BOB' from app.plan_cuentas p
cross join (values ('4', 'Ingresos', false), ('41', 'Ingreso', true)) c (codigo, nombre, imp) where p.codigo = 'v1';
select is((select count(*)::int from jsonb_array_elements(app.sin_resolver('aaaaaaaa-0000-0000-0000-000000000001', (select id from app.plan_cuentas where codigo = 'v1')) -> 'reglas') e
  where e ->> 'concepto' = 'SR'), 0, 'activar un plan sin la cuenta 51: la versión reemplazada no cuenta, la vigente usa la 41');

-- ============================================================ auditoría
select ok((select count(*) from app.audit_log where tabla = 'regla_linea_fondo' and accion = 'INSERT' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') >= 5,
  'las altas del reparto quedan en la bitácora');
select ok((select count(*) from app.audit_log where tabla = 'regla_linea_fondo' and accion = 'DELETE' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') >= 4,
  'y las bajas por reemplazo de una regla no usada');

select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');

select * from finish();
rollback;
