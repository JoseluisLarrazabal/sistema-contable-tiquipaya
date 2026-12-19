begin;
select plan(95);

-- CC-01 parte A: reparto de una línea de regla entre fondos. No dependen del día en que corren: las fechas salen de app.hoy()
-- y las semanas de app.semanas_cobrables(hoy).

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
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- Los cinco fondos genéricos, más tres de apoyo (FC se cierra en la prueba).
select public.guardar_centro_costo(c, n, '2025-01-01')
from (values ('ADM', 'Administración'), ('PCA', 'Pro-Canastón'), ('PDE', 'Pro-Deporte'), ('PFE', 'Pro-Festividad'), ('FAS', 'FAS'),
             ('FC', 'Fondo que se cierra'), ('FX', 'Fondo X'), ('FZ', 'Fondo Z')) f (c, n);

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto(c, c, 'ingreso_libre', 'HR', null, false, true) from unnest(array['CANT', 'CANT2', 'CERR', 'USDX', 'VAL']) c;
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10)
from generate_series(1, 3) n;

-- Org B: un concepto y la serie, sin los fondos de A.
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
select public.guardar_concepto('XB', 'Concepto de B', 'ingreso_libre', 'HR', null, false, true);
select pg_temp.adm();

create temp table sem as select s.lunes, s.gestion, s.semana, s.actual from app.semanas_cobrables(pg_temp.hoy()) s;
grant select on sem to authenticated;
create function pg_temp.cur() returns date language sql as $$ select lunes from sem where actual $$;
create function pg_temp.sig() returns date language sql as $$ select max(lunes) from sem $$; -- la siguiente: siempre distinta de la actual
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
grant execute on function pg_temp.err(text), pg_temp.flush(), pg_temp.ro(text, jsonb), pg_temp.id(text), pg_temp.cobro(uuid, uuid, date[], numeric, numeric),
  pg_temp.hoja(uuid), pg_temp.an(uuid, text), pg_temp.rep(uuid), pg_temp.motivo(uuid), pg_temp.nasientos(uuid), pg_temp.saldo_fondo(text), pg_temp.cuadre()
  to authenticated;
grant all on op to authenticated;

-- ============================================================ estructura
select ok(has_table_privilege('authenticated', 'app.regla_linea_fondo', 'select') and not has_table_privilege('authenticated', 'app.regla_linea_fondo', 'insert')
  and not has_table_privilege('authenticated', 'app.regla_linea_fondo', 'update') and not has_table_privilege('authenticated', 'app.regla_linea_fondo', 'delete')
  and not has_table_privilege('anon', 'app.regla_linea_fondo', 'select'), 'regla_linea_fondo: authenticated solo lee, anon nada (igual que regla_linea)');
select is((select relrowsecurity from pg_class where oid = 'app.regla_linea_fondo'::regclass), true, 'regla_linea_fondo con RLS');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.regla_linea_fondo'::regclass and t.tgname in ('regla_inmutable', 'regla_linea_fondo_borrar')
    and t.tgenabled = 'A'), 2, 'inmutable ante UPDATE y protegida ante DELETE de una regla usada (ENABLE ALWAYS)');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.regla_linea_fondo'::regclass and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A'), 2,
  'auditada con app.auditar_tabla (alta/baja y cambio)');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.regla_linea_fondo'::regclass and t.tgname = 'auditar_no_truncar' and t.tgenabled = 'A'), 1,
  'y no se puede vaciar');
select is((select confdeltype::text from pg_constraint where conrelid = 'app.regla_linea_fondo'::regclass and confrelid = 'app.regla_linea'::regclass), 'c',
  'on delete cascade desde regla_linea');
select is((select count(*)::int from pg_constraint where conrelid = 'app.regla_linea_fondo'::regclass and contype = 'f' and array_length(conkey, 1) = 2), 2,
  'las dos FK son compuestas con org_id');
select is((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_schema = 'public' and table_name = 'v_reglas'),
  'regla_id,concepto,sentido,moneda,vigente_desde,vigente,n,lado,cuenta_codigo,caja_ref,importe,con_persona,con_fondo,fondos',
  'v_reglas: las columnas de siempre y fondos al final');

-- ============================================================ guardar_regla: cada validación
select pg_temp.adm();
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

-- Se corrige la regla (misma fecha, no usada: se reemplaza con su reparto) y la operación se contabiliza.
select pg_temp.adm();
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]}]')$$,
  'reemplazar una regla con reparto que no se usó');
select is((select count(*)::int from app.regla_linea_fondo f join app.regla_linea l on l.id = f.regla_linea_id join app.regla_contable r on r.id = l.regla_id
  join app.concepto k on k.id = r.concepto_id where k.codigo = 'HOJA'), 5, 'el reparto viejo se fue con su línea (cascade): quedan solo los 5 nuevos');
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '1', 'la operación se contabiliza tras corregir la regla');
select is(pg_temp.rep(pg_temp.hoja(pg_temp.k(1))), 'ADM H 57.00 | FAS H 6.00 | PCA H 18.00 | PDE H 3.00 | PFE H 6.00', 'cinco líneas al Haber, una por fondo');

-- ============================================================ cobrar_hojas de punta a punta con reparto (hoja + ahorro)
select pg_temp.adm();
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
select pg_temp.adm();
select public.guardar_regla('CANT', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":40}]}]');
select lives_ok($$select pg_temp.ro('cant', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CANT","cantidad":3,"precio":100}]}')$$, 'venta de 3 unidades a Bs 100');
select is(pg_temp.rep(pg_temp.id('cant')), 'ADM H 180.00 | FAS H 120.00', 'importe del fondo × cantidad: 60 × 3 y 40 × 3');
select is((select sum(l.haber) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = pg_temp.id('cant')), 300.00, 'suma exacta: Bs 300');
-- Cantidad 2 con importe 190 contra un reparto de 100 por unidad (CANT2): no se reescala, queda pendiente.
select public.guardar_regla('CANT2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":40}]}]');
select lives_ok($$select pg_temp.ro('cant2', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CANT2","cantidad":2,"importe":190}]}')$$, 'el cobro se registra');
select is(pg_temp.nasientos(pg_temp.id('cant2')), 0, 'cantidad 2 con importe 190: no se reescala, queda pendiente');
select is(pg_temp.motivo(pg_temp.id('cant2')),
  'el reparto por fondo suma Bs 100.00 por unidad y el precio cobrado es Bs 95.00: crea una versión de la regla con el reparto nuevo', 'motivo por unidad');
-- Se reemplaza la regla (misma fecha, sin uso) por el reparto de Bs 95 y se contabiliza: 190 = 2 × 95.
select public.guardar_regla('CANT2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":55},{"fondo":"FAS","importe":40}]}]');
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '1', 'tras reemplazar la regla la operación se contabiliza');
select is(pg_temp.rep(pg_temp.id('cant2')), 'ADM H 110.00 | FAS H 80.00', 'con el reparto nuevo: 55 × 2 y 40 × 2');

-- ============================================================ fondo cerrado
select public.guardar_regla('CERR', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"FC","importe":50},{"fondo":"FX","importe":50}]}]');
select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'FC'), pg_temp.hoy() - 1, 'fondo cerrado en la prueba');
select lives_ok($$select pg_temp.ro('cerr', '{"sentido":"entrada","caja":"ING","lineas":[{"concepto":"CERR","importe":100}]}')$$, 'una regla vigente reparte a un fondo cerrado: el cobro no falla');
select is((select count(*)::int from app.operacion where id = pg_temp.id('cerr')), 1, 'la operación existe');
select is(pg_temp.nasientos(pg_temp.id('cerr')), 0, 'sin asiento: pendiente');
select matches(pg_temp.motivo(pg_temp.id('cerr')), '^el fondo FC no está vigente al ', 'con el motivo del fondo');
select is(pg_temp.saldo_fondo('FX'), 0::numeric, 'el otro fondo del reparto tampoco recibió nada (todo o nada)');
-- Se mueve el cierre a hoy (corrección) y la operación se contabiliza.
select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'FC'), pg_temp.hoy(), 'cierre movido a hoy');
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '1', 'al corregir el fondo la operación se contabiliza');
select is(pg_temp.rep(pg_temp.id('cerr')), 'FC H 50.00 | FX H 50.00', 'y reparte a ambos');
select matches(pg_temp.err($$select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'FC'), pg_temp.hoy() - 1, 'atrás')$$),
  '^P0001: el fondo tiene asientos posteriores', 'ahora el fondo no se puede cerrar antes de sus movimientos (centro_costo_validar)');

-- ============================================================ anulación: la reversión reparte igual y cada fondo vuelve a cero
select pg_temp.adm();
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
select lives_ok($$select pg_temp.ro('usd', '{"sentido":"entrada","caja":"IUS","tc":6.96,"lineas":[{"concepto":"USDX","importe":100}]}')$$, 'cobro en USD: se registra');
select is(pg_temp.nasientos(pg_temp.id('usd')), 0, 'sin asiento');
select is(pg_temp.motivo(pg_temp.id('usd')), 'el reparto por fondo solo vale para operaciones en Bs y esta es en USD', 'pendiente con motivo claro');

-- ============================================================ reglas usadas son inmutables, también su reparto
select matches(pg_temp.err($$select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]}]')$$),
  '^P0001: la regla ya se usó en un asiento', 'el cambio de una regla usada se rechaza');
select is((select count(*)::int from app.regla_linea_fondo f join app.regla_linea l on l.id = f.regla_linea_id join app.regla_contable r on r.id = l.regla_id
  join app.concepto k on k.id = r.concepto_id where k.codigo = 'HOJA'), 5, 'y su reparto quedó intacto');
select matches(pg_temp.err($$delete from app.regla_linea_fondo where regla_linea_id in (select id from app.regla_linea where con_fondo and importe = 'total'
  and regla_id in (select r.id from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'HOJA'))$$),
  '^23503: la regla ya se usó en un asiento: su reparto es inmutable', 'borrar el reparto de una regla usada (SQL directo) se rechaza');

-- ============================================================ inmutabilidad, aislamiento y permisos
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

-- ============================================================ auditoría
select ok((select count(*) from app.audit_log where tabla = 'regla_linea_fondo' and accion = 'INSERT' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') >= 5,
  'las altas del reparto quedan en la bitácora');
select ok((select count(*) from app.audit_log where tabla = 'regla_linea_fondo' and accion = 'DELETE' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') >= 4,
  'y las bajas por reemplazo de una regla no usada');

select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');

select * from finish();
rollback;
