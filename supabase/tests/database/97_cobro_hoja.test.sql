begin;
select plan(245);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'aux2-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');

-- Fecha fija (un día con semana actual): la prueba no depende del día en que corre. Los cambios de año los cubre 101_calendario_hojas.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.aux2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.conb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false),
  ('5', 'Gastos', 'deudora', 'gasto', false, false),
  ('51', 'Gasto', 'deudora', 'gasto', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- Catálogo de A con las RPC reales. Todavía sin uso: lo fija la prueba.
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FREC', 'Otra con tarifa', 'ingreso_libre', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select pg_temp.con();
select public.guardar_tarifa('FREC', '2025-01-01', 40);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'FREC', 'LIBRE']) c;
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');

-- Socios y vehículos de A. Titularidad desde hace 10 días para poder transferir hoy.
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'maria', public.guardar_persona(null, 'S-002', 'María Gómez', '7654321', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10)
from generate_series(1, 9) n;
insert into ids select 'vbaja', public.registrar_vehiculo('VBAJA', 'hoja_ruta', null, '2000XYZ', (select v from ids where k = 'juan'), pg_temp.hoy() - 10);
select public.dar_baja_vehiculo((select v from ids where k = 'vbaja'), null, 'prueba');
insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'VSIN', 'hoja_ruta');
insert into ids select 'vsin', id from app.vehiculo where codigo = 'VSIN';
-- KAR-03: las pruebas de cobro no ejercitan el bloqueo por nivelación (eso es la 104): sus vehículos están exentos de las gestiones 2020-2030.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g;

-- Org B: un vehículo propio y su concepto de hoja, sin plan, cajas ni uso (se configura durante la prueba).
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
select public.configurar_serie('AH', 'AH', 0);
select public.guardar_concepto('HOJA', 'Hoja de B', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
insert into ids select 'pb', public.guardar_persona(null, 'B-001', 'Pedro de B', '9999999', 'natural');
insert into ids select 'vb', public.registrar_vehiculo('VB1', 'hoja_ruta', null, '3000BBB', (select v from ids where k = 'pb'), pg_temp.hoy() - 10);
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g on conflict do nothing;
select pg_temp.adm();

-- Semanas de hoy según la función pura (una vez: el reloj no se toca) y ayudantes.
create temp table sem as select s.lunes, s.gestion, s.semana, s.actual, row_number() over (order by s.lunes) as rn from app.semanas_cobrables('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy()) s;
grant select on sem to authenticated;
create function pg_temp.cur() returns date language sql as $$ select lunes from sem where actual $$;
-- La semana siguiente a la actual: +7 días, o +14 si el 25-31-dic-2028 queda sin semana entre las dos gestiones.
create function pg_temp.sig() returns date language sql as $$ select max(lunes) from sem $$;
-- Las semanas que llevan hoja (la actual y la siguiente), hasta n. Las ya transcurridas van sin hoja, en el recibo de nivelación:
-- las cubre 121_nivelacion_frecuencias_2.
create function pg_temp.ult(n int) returns date[] language sql as $$
  select array_agg(lunes order by lunes) from (select lunes from sem where lunes >= pg_temp.cur() order by lunes desc limit n) x $$;
grant execute on function pg_temp.cur(), pg_temp.sig(), pg_temp.ult(int), pg_temp.k(int), pg_temp.hoy() to authenticated;

create temp table res (k text primary key, r jsonb);
grant all on res to authenticated;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
-- Cobra y guarda el resultado bajo la clave de la prueba k (con el COMMIT diferido simulado).
create function pg_temp.cobro(p_k text, p_clave uuid, p_veh uuid, p_lunes date[], p_ahorro numeric, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_hojas(p_clave, p_veh, p_lunes, p_ahorro, p_total);
  perform pg_temp.flush();
  insert into res values (p_k, v) on conflict (k) do update set r = excluded.r;
  return v;
end $$;
grant execute on function pg_temp.err(text), pg_temp.flush(), pg_temp.cobro(text, uuid, uuid, date[], numeric, numeric) to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.r(p text) returns jsonb language sql as $$ select r from res where k = p $$;
grant execute on function pg_temp.v(text), pg_temp.r(text) to authenticated;
create function pg_temp.n_ops(p_grupo uuid) returns int language sql as $$ select count(*)::int from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and grupo_id = p_grupo and revierte_a is null $$;
create function pg_temp.ultimo(p_serie text, p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001') returns bigint language sql as $$
  select ultimo from app.serie where org_id = p_org and codigo = p_serie $$;
create function pg_temp.saldo(p_caja text) returns numeric language sql as $$
  select app.caja_saldo(org_id, id) from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p_caja $$;
-- Control general: cada caja = lo contabilizado según operacion = el saldo de su cuenta en el mayor.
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
create temp sequence sq start 90000;
-- Hoja por SQL directo (sin pasar por cobrar_hojas): operación y línea, con su flush.
create function pg_temp.hd(p_veh uuid, p_sem int, p_gest int, p_cant numeric default 1, p_sentido text default 'entrada', p_nlineas int default 1,
  p_extra text default null) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, vehiculo_id, serie, numero)
  select k.org_id, pg_temp.hoy(), p_sentido, k.id, k.moneda, 90 * p_cant, p_veh, 'HR', nextval('sq')
  from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'ING' returning id into v;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, semana, gestion)
  select c.org_id, v, 1, c.id, p_cant, 90, 90 * p_cant, p_sem, p_gest from app.concepto c
  where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = 'HOJA';
  if p_nlineas > 1 then
    insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
    select c.org_id, v, 2, c.id, 10 from app.concepto c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = coalesce(p_extra, 'LIBRE');
  end if;
  perform pg_temp.flush();
  return v;
end $$;

-- ============================================================ estructura
select ok(has_function_privilege('authenticated', 'public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, integer, numeric, text, text, numeric)', 'execute')
  and not has_function_privilege('anon', 'public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, integer, numeric, text, text, numeric)', 'execute'), 'cobrar_hojas: solo authenticated');
select ok(has_function_privilege('authenticated', 'public.semanas_vehiculo(uuid)', 'execute')
  and not has_function_privilege('anon', 'public.semanas_vehiculo(uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.ultimos_cobros(int)', 'execute')
  and not has_function_privilege('anon', 'public.ultimos_cobros(int)', 'execute')
  and has_function_privilege('authenticated', 'public.fijar_uso_concepto(text, text)', 'execute')
  and not has_function_privilege('anon', 'public.fijar_uso_concepto(text, text)', 'execute'), 'semanas_vehiculo, ultimos_cobros y fijar_uso_concepto: solo authenticated');
select is_empty($$select f from unnest(array['app.semanas_cobrables(uuid, date)', 'app.cobro_resultado(uuid, uuid)', 'app.kardex_hoja_registrar()',
    'app.kardex_hoja_guardia()', 'app.recibo_texto(text, bigint)']) f where has_function_privilege('authenticated', f, 'execute')$$,
  'las funciones internas de AUX-01 no las ejecuta authenticated');
select ok(not has_table_privilege('authenticated', 'app.kardex_hoja', 'insert') and not has_table_privilege('authenticated', 'app.kardex_hoja', 'update')
  and not has_table_privilege('authenticated', 'app.kardex_hoja', 'delete') and has_table_privilege('authenticated', 'app.kardex_hoja', 'select'),
  'kardex_hoja: authenticated solo lee');
select is((select relrowsecurity from pg_class where oid = 'app.kardex_hoja'::regclass), true, 'kardex_hoja con RLS');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.kardex_hoja'::regclass and t.tgfoid = 'app.auditar'::regproc), 0,
  'kardex_hoja no se audita (deriva de operaciones inmutables con autor y fecha)');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.kardex_hoja'::regclass and t.tgname in ('kardex_escritura', 'kardex_truncar') and t.tgenabled = 'A'), 2,
  'sus triggers de guarda son ENABLE ALWAYS');

-- ============================================================ semanas operativas: la función pura con la fecha como argumento (calendario por defecto: la semana 1 contiene el 1-ene)
create function pg_temp.sc(d date) returns table (lunes date, gestion int, semana int, actual boolean) language sql as $$
  select * from app.semanas_cobrables('aaaaaaaa-0000-0000-0000-000000000001', d) $$;
create function pg_temp.fila(d date, desde date) returns text language sql as $$
  select string_agg(lunes || ' ' || gestion || '/' || semana || ' ' || actual, ' ; ' order by lunes) from pg_temp.sc(d) where lunes >= desde $$;
select is(pg_temp.fila('2026-12-28', '2026-12-21'), '2026-12-28 2027/1 true ; 2027-01-04 2027/2 false',
  'el 28-dic-2026 (lunes) abre la semana 1 de 2027: solo ella y la siguiente');
select is(pg_temp.fila('2026-12-27', '2026-12-14'), '2026-12-14 2026/51 false ; 2026-12-21 2026/52 true ; 2026-12-28 2027/1 false',
  'el domingo 27-dic-2026 sigue en la semana 52 de 2026; la siguiente es la 1 de 2027');
select is((select count(*)::int || ' ' || min(gestion) || ' ' || max(gestion) from pg_temp.sc('2026-12-27')), '53 2026 2027', '2026 tiene 52 semanas: 52 + la siguiente (semana 1 de 2027)');
select is((select lunes || ' ' || gestion || '/' || semana from pg_temp.sc('2026-12-27') order by lunes limit 1), '2025-12-29 2026/1',
  'la semana 1 de 2026 empieza el lunes 29-dic-2025 (el 1-ene es jueves)');
select is(pg_temp.fila('2027-01-02', '2026-12-21'), '2026-12-28 2027/1 true ; 2027-01-04 2027/2 false', 'el sábado 2-ene-2027 es la semana 1 de 2027 (28-dic a 3-ene)');
select is(pg_temp.fila('2027-01-04', '2026-12-21'), '2026-12-28 2027/1 false ; 2027-01-04 2027/2 true ; 2027-01-11 2027/3 false'
  , 'el 4-ene-2027 es la semana 2 de 2027; la 1 (28-dic) sigue cobrable por ser de la gestión actual');
select is(pg_temp.fila('2026-01-01', '2025-12-01'), '2025-12-29 2026/1 true ; 2026-01-05 2026/2 false', 'el 1-ene-2026 (jueves) está en la semana 1 de 2026, que empezó en 2025');
select is((select count(*)::int || ' ' || min(gestion) || ' ' || max(gestion) from pg_temp.sc('2025-12-28')), '53 2025 2026', '2025 tiene 52 semanas: 52 + la siguiente (semana 1 de 2026)');
select is(pg_temp.fila('2027-12-26', '2027-12-13'), '2027-12-13 2027/51 false ; 2027-12-20 2027/52 true ; 2027-12-27 2028/1 false', 'el 26-dic-2027 es la semana 52 de 2027');
select is(pg_temp.fila('2028-12-27', '2028-12-11'), '2028-12-11 2028/51 false ; 2028-12-18 2028/52 false ; 2029-01-01 2029/1 false',
  'el 27-dic-2028 no es de ninguna gestión (2029 empieza el 1-ene-2029): ninguna semana es la actual; se ofrece la 52 de 2028 y la 1 de 2029');
select is(pg_temp.fila('2028-12-24', '2028-12-11'), '2028-12-11 2028/51 false ; 2028-12-18 2028/52 true ; 2029-01-01 2029/1 false',
  'el domingo 24-dic-2028 es la semana 52 de 2028; la siguiente es la 1 de 2029 (hay un hueco de una semana)');
select is((select count(*)::int from pg_temp.sc('2028-12-24')), 53, 'en la semana 52 se cobran 53 semanas (la gestión completa y la 1 de la siguiente)');
select is((select count(*)::int from pg_temp.sc('2026-12-28') s where extract(isodow from s.lunes) <> 1
    or app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', s.gestion, s.semana) is distinct from s.lunes), 0, 'todas son lunes y concuerdan con lunes_de');
-- Lo que se muestra se puede cobrar: nunca más de 53 semanas (el tope de cobrar_hojas), en ninguna fecha.
select is((select max(c)::int from (select count(*) as c from generate_series('2020-01-01'::date, '2040-12-31'::date, '1 day') d
                                    cross join lateral pg_temp.sc(d::date) group by d) x), 53, 'semanas_cobrables: como máximo 53 en cualquier fecha');
select is((select count(*)::int from sem where actual), 1, 'hoy hay una sola semana actual');
select is((select max(lunes) from sem), pg_temp.sig(), 'y la última cobrable es la siguiente');

-- ============================================================ sin uso configurado
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(900), pg_temp.v('v9'), pg_temp.cur())),
  '^P0001: falta configurar el concepto de hoja de ruta', 'sin concepto con uso hoja: dice qué falta');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], 5, 95)$$, pg_temp.k(900), pg_temp.v('v9'), pg_temp.cur())),
  '^P0001: falta configurar el concepto de hoja de ruta', 'con ahorro, también (primero la hoja)');
select is(pg_temp.ultimo('HR'), 0::bigint, 'y no se gastó ningún número');

-- ============================================================ concepto.uso: constraints (SQL directo) y fijar_uso_concepto
select pg_temp.adm();
-- Con el trigger de mensajes apagado se prueba el constraint de fondo; con el trigger, el mensaje claro.
alter table app.concepto disable trigger concepto_uso_validar;
select matches(pg_temp.err($$update app.concepto set uso = 'otro' where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: .*concepto_uso_(valor|naturaleza)', 'uso desconocido: rechazado (SQL directo)');
select matches(pg_temp.err($$update app.concepto set uso = 'hoja' where codigo = 'LIBRE' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: .*concepto_uso_naturaleza', 'hoja en un concepto de importe libre (SQL directo)');
select matches(pg_temp.err($$update app.concepto set uso = 'hoja' where codigo = 'EGRESO' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: .*concepto_uso_naturaleza', 'hoja en un egreso (SQL directo)');
select matches(pg_temp.err($$update app.concepto set uso = 'ahorro' where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: .*concepto_uso_naturaleza', 'ahorro en un ingreso (SQL directo)');
select matches(pg_temp.err($$update app.concepto set uso = 'hoja' where codigo = 'AHORRO' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23514: .*concepto_uso_naturaleza', 'hoja en el ahorro (SQL directo)');
alter table app.concepto enable trigger concepto_uso_validar;
select matches(pg_temp.err($$update app.concepto set uso = 'hoja' where codigo = 'LIBRE' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^P0001: el uso hoja exige', 'con el trigger: el mismo caso da el mensaje claro (SQL directo)');
select pg_temp.aux();
select matches(pg_temp.err($$select public.fijar_uso_concepto('hoja', 'HOJA')$$), '^42501: rol insuficiente', 'AUX no fija usos');
select pg_temp.adm();
select matches(pg_temp.err($$select public.fijar_uso_concepto('otro', 'HOJA')$$), '^P0001: uso inválido', 'uso inválido');
select matches(pg_temp.err($$select public.fijar_uso_concepto(null, 'HOJA')$$), '^P0001: uso inválido', 'uso nulo');
select matches(pg_temp.err($$select public.fijar_uso_concepto('hoja', 'NOEXISTE')$$), '^P0002: concepto NOEXISTE no encontrado', 'concepto inexistente');
select matches(pg_temp.err($$select public.fijar_uso_concepto('hoja', 'LIBRE')$$), '^P0001: el uso hoja exige un concepto de ingreso', 'hoja en un concepto de importe libre: mensaje claro');
select matches(pg_temp.err($$select public.fijar_uso_concepto('hoja', 'EGRESO')$$), '^P0001: el uso hoja exige un concepto de ingreso', 'hoja en un egreso: mensaje claro');
select matches(pg_temp.err($$select public.fijar_uso_concepto('ahorro', 'HOJA')$$), '^P0001: el uso hoja exige.*el uso ahorro', 'ahorro en un ingreso: mensaje claro');
select is((select count(*)::int from app.concepto where uso is not null), 0, 'ningún intento fallido dejó un uso');
select lives_ok($$select public.fijar_uso_concepto('hoja', 'FREC')$$, 'ADM fija hoja en FREC');
select pg_temp.con();
select lives_ok($$select public.fijar_uso_concepto('hoja', 'HOJA')$$, 'CON mueve el uso hoja a HOJA');
select is((select string_agg(codigo || '=' || coalesce(uso, '-'), ' ' order by codigo) from app.concepto
  where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo in ('HOJA', 'FREC')), 'FREC=- HOJA=hoja', 'FREC lo perdió y HOJA lo tiene');
select matches(pg_temp.err($$update app.concepto set uso = 'hoja' where codigo = 'FREC' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$),
  '^23505: .*concepto_uso_unico', 'un solo concepto por uso en la org (SQL directo)');
select lives_ok($$select public.fijar_uso_concepto('ahorro', 'AHORRO')$$, 'fija ahorro');
select lives_ok($$select public.fijar_uso_concepto('hoja', 'HOJA')$$, 'fijar el uso que ya tiene es idempotente');
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, true, '{ADM,CON}')$$),
  '^P0001: el uso hoja exige', 'guardar_concepto no deja romper el uso: mensaje claro');
select matches(pg_temp.err($$select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, false, '{ADM,CON}')$$),
  '^P0001: el uso hoja exige', 'ni al ahorro');
select is((select importe_libre::text || '/' || uso from app.concepto where codigo = 'HOJA' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'false/hoja', 'y HOJA no cambió');
select lives_ok($$select public.guardar_concepto('HOJA', 'Hoja de ruta 2026', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}')$$,
  'editar otros datos del concepto con uso sí se puede');
set local role authenticated;
select is((select uso from public.v_conceptos where codigo = 'HOJA'), 'hoja', 'v_conceptos muestra el uso');
reset role;
-- Aislamiento: el uso de A no toca a B y A no alcanza los conceptos de B.
select pg_temp.admb();
select is((select count(*)::int from app.concepto where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and uso is not null), 0, 'B no tiene usos');
select pg_temp.adm();
select lives_ok($$select public.fijar_uso_concepto('hoja', null)$$, 'p_concepto nulo quita el uso');
select is((select count(*)::int from app.concepto where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and uso = 'hoja'), 0, 'y nadie lo tiene');
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(901), pg_temp.v('v9'), pg_temp.cur())),
  '^P0001: falta configurar el concepto de hoja de ruta', 'sin uso hoja no se cobra');
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJA');
select is((select count(*)::int from app.concepto where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and uso is not null), 0, 'fijar en A sigue sin tocar a B');

-- ============================================================ cobrar: una semana, como AUX con el rol authenticated
select pg_temp.aux();
set local role authenticated;
select lives_ok(format($$select pg_temp.cobro('a1', %L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(1), pg_temp.v('v1'), pg_temp.cur()),
  'AUX cobra la semana actual (rol authenticated, triggers diferidos al flush)');
reset role;
select is((select r ->> 'total' from res where k = 'a1')::numeric, 90::numeric, 'total Bs 90');
select is((select r -> 'recibos' -> 0 ->> 'serie' || ' ' || (r -> 'recibos' -> 0 ->> 'numero') || ' ' || (r -> 'recibos' -> 0 ->> 'uso') || ' ' ||
  (r -> 'recibos' -> 0 ->> 'importe') from res where k = 'a1'), 'HR 1 hoja 90.00', 'un recibo HR 1 de hoja, Bs 90');
select is((select (r -> 'recibos' -> 0 ->> 'gestion') || '/' || (r -> 'recibos' -> 0 ->> 'semana') from res where k = 'a1'),
  (select gestion || '/' || semana from sem where actual), 'con la gestión y la semana operativas de hoy');
select is((select r ->> 'grupo' from res where k = 'a1'), pg_temp.k(1)::text, 'el grupo es la clave');
select is((select o.grupo_id::text || ' ' || o.fecha || ' ' || o.sentido || ' ' || o.moneda || ' ' || o.total || ' ' || o.creado_por || ' ' || o.idempotency_key
  || ' ' || o.persona_id::text || ' ' || o.vehiculo_id::text from app.operacion o where o.id = (select (r -> 'recibos' -> 0 ->> 'operacion_id')::uuid from res where k = 'a1')),
  pg_temp.k(1)::text || ' ' || pg_temp.hoy() || ' entrada BOB 90.00 a0000000-0000-0000-0000-00000000000d cobro:' || pg_temp.k(1) || ':1 '
  || pg_temp.v('juan')::text || ' ' || pg_temp.v('v1')::text, 'operación de hoy, entrada en Bs, del AUX, del titular y el vehículo, con su clave derivada');
select is((select k.codigo from app.operacion o join app.caja k on k.id = o.caja_id where o.grupo_id = pg_temp.k(1)), 'ING', 'en la caja general');
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id where o.grupo_id = pg_temp.k(1)), 1, 'contabilizada: tiene su asiento');
select is((select h.gestion || '/' || h.semana || ' ' || h.vehiculo_id::text || ' ' || coalesce(h.anulada_por::text, '-') from app.kardex_hoja h
  join app.operacion o on o.id = h.operacion_id where o.grupo_id = pg_temp.k(1)),
  (select gestion || '/' || semana from sem where actual) || ' ' || pg_temp.v('v1')::text || ' -', 'el kardex la registró, vigente');
select is(pg_temp.saldo('ING'), 90::numeric, 'la caja general suma Bs 90');
select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');

-- ============================================================ cobrar: varias semanas y ahorro
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro('b1', %L, %L, %L::date[], 10.25, %s)$$, pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 90 * cardinality(pg_temp.ult(4)) + 10.25),
  'AUX cobra hasta 4 semanas más un ahorro de Bs 10.25');
select is(jsonb_array_length(pg_temp.r('b1') -> 'recibos'), cardinality(pg_temp.ult(4)) + 1, 'un recibo por semana y uno de ahorro');
select is((select string_agg(x ->> 'serie' || ':' || (x ->> 'uso'), ' ' order by ord) from jsonb_array_elements(pg_temp.r('b1') -> 'recibos') with ordinality t(x, ord)),
  (select string_agg('HR:hoja', ' ') from generate_series(1, cardinality(pg_temp.ult(4)))) || ' AH:ahorro', 'hojas primero y el ahorro al final');
select is((select string_agg((x ->> 'numero')::bigint::text, ',' order by ord) from jsonb_array_elements(pg_temp.r('b1') -> 'recibos') with ordinality t(x, ord) where x ->> 'uso' = 'hoja'),
  (select string_agg((1 + g)::text, ',' order by g) from generate_series(1, cardinality(pg_temp.ult(4))) g), 'los números de las hojas siguen al HR 1 y suben');
select is((select string_agg((x ->> 'gestion') || '/' || (x ->> 'semana'), ',' order by ord) from jsonb_array_elements(pg_temp.r('b1') -> 'recibos') with ordinality t(x, ord) where x ->> 'uso' = 'hoja'),
  (select string_agg(s.gestion || '/' || s.semana, ',' order by s.lunes) from sem s where s.lunes = any (pg_temp.ult(4))), 'cada hoja con su semana, de la más antigua a la más nueva');
select is((pg_temp.r('b1') ->> 'total')::numeric, (90 * cardinality(pg_temp.ult(4)) + 10.25)::numeric, 'total = hojas + ahorro');
select is(pg_temp.n_ops(pg_temp.k(2)), cardinality(pg_temp.ult(4)) + 1, 'operaciones del grupo: una por hoja y la del ahorro');
select is((select count(*)::int from app.operacion o where o.grupo_id = pg_temp.k(2) and o.persona_id = pg_temp.v('juan') and o.vehiculo_id = pg_temp.v('v2') and o.creado_por = 'a0000000-0000-0000-0000-00000000000d'),
  cardinality(pg_temp.ult(4)) + 1, 'todas del titular, del vehículo y del AUX');
select is((select o.total || ' ' || k.codigo || ' ' || o.serie from app.operacion o join app.caja k on k.id = o.caja_id where o.grupo_id = pg_temp.k(2) and o.serie = 'AH'),
  '10.25 AHO AH', 'el ahorro va a la caja de ahorro, con su serie');
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id where o.grupo_id = pg_temp.k(2)), cardinality(pg_temp.ult(4)) + 1, 'todas contabilizadas');
select is((select sum(l.haber - l.debe) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = '21' and l.persona_id = pg_temp.v('juan')), 10.25,
  'el ahorro quedó en la cuenta 21 a nombre del titular');
select is(pg_temp.saldo('AHO'), 10.25, 'la caja de ahorro suma Bs 10.25');
select is(pg_temp.saldo('ING'), (90 + 90 * cardinality(pg_temp.ult(4)))::numeric, 'y la de ingresos las hojas');
select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');
select is((select count(*)::int from app.kardex_hoja h join app.operacion o on o.id = h.operacion_id where o.grupo_id = pg_temp.k(2)), cardinality(pg_temp.ult(4)), 'el kardex tiene una fila por hoja, ninguna por el ahorro');
select is((select count(distinct o.id)::int from app.operacion o where o.grupo_id = pg_temp.k(2) and o.created_at = (select min(created_at) from app.operacion where grupo_id = pg_temp.k(2))),
  cardinality(pg_temp.ult(4)) + 1, 'todo en una sola transacción');
-- La semana siguiente también se cobra (aunque caiga en otra gestión).
select lives_ok(format($$select pg_temp.cobro('b2', %L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(3), pg_temp.v('v3'), pg_temp.sig()), 'se cobra la semana siguiente');
select is((select (r -> 'recibos' -> 0 ->> 'gestion') || '/' || (r -> 'recibos' -> 0 ->> 'semana') from res where k = 'b2'),
  (select gestion || '/' || semana from sem where lunes = pg_temp.sig()), 'con la gestión y semana de esa semana');
-- Orden de entrada: las semanas se pueden pasar desordenadas.
select lives_ok(format($$select pg_temp.cobro('b3', %L, %L, %L::date[], null, 180)$$, pg_temp.k(4), pg_temp.v('v4'), array[pg_temp.sig(), pg_temp.cur()]), 'las semanas llegan desordenadas');
select is((select string_agg(x ->> 'semana', ',' order by ord) from jsonb_array_elements(pg_temp.r('b3') -> 'recibos') with ordinality t(x, ord)),
  (select string_agg(semana::text, ',' order by lunes) from sem where lunes in (pg_temp.cur(), pg_temp.sig())), 'y se registran de la más antigua a la más nueva');

-- ============================================================ idempotencia por p_clave
select is(pg_temp.n_ops(pg_temp.k(2)) || '/' || pg_temp.ultimo('HR') || '/' || pg_temp.ultimo('AH'), (cardinality(pg_temp.ult(4)) + 1) || '/' || (1 + cardinality(pg_temp.ult(4)) + 1 + 2) || '/1', 'contadores antes de repetir');
select is(pg_temp.cobro('b1r', pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 10.25, 90 * cardinality(pg_temp.ult(4)) + 10.25), pg_temp.r('b1'), 'repetir con los mismos datos devuelve los mismos recibos');
select is(pg_temp.n_ops(pg_temp.k(2)) || '/' || pg_temp.ultimo('HR') || '/' || pg_temp.ultimo('AH'), (cardinality(pg_temp.ult(4)) + 1) || '/' || (1 + cardinality(pg_temp.ult(4)) + 1 + 2) || '/1', 'sin crear nada ni gastar números');
select is(pg_temp.cobro('b1r2', pg_temp.k(2), pg_temp.v('v2'), array(select unnest(pg_temp.ult(4)) order by 1 desc), 10.25, 90 * cardinality(pg_temp.ult(4)) + 10.25), pg_temp.r('b1'),
  'también con las semanas en otro orden');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, %L::date[], 10.25, %s)$$, pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 90 * cardinality(pg_temp.ult(4)) + 11.25)),
  '^P0001: la clave .* ya se usó con otros datos', 'la misma clave con otro total: error');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, %L::date[], null, %s)$$, pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 90 * cardinality(pg_temp.ult(4)))),
  '^P0001: la clave .* ya se usó con otros datos', 'sin el ahorro: error');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, %L::date[], 10.25, %s)$$, pg_temp.k(2), pg_temp.v('v5'), pg_temp.ult(4), 90 * cardinality(pg_temp.ult(4)) + 10.25)),
  '^P0001: la clave .* ya se usó con otros datos', 'con otro vehículo: error');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], 10.25, %s)$$, pg_temp.k(2), pg_temp.v('v2'), pg_temp.cur(), 100.25)),
  '^P0001: la clave .* ya se usó con otros datos', 'con otras semanas: error');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, %L::date[], 10.25, %s)$$, pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 90 * cardinality(pg_temp.ult(4)) + 10.25)),
  'ok', 'y la repetición exacta sigue valiendo');
select pg_temp.aux2();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, %L::date[], 10.25, %s)$$, pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 90 * cardinality(pg_temp.ult(4)) + 10.25)),
  '^P0001: la clave .* ya se usó con otros datos', 'con los mismos datos pero otro usuario: error');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, %L::date[], 10.25, %s)$$, pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 90 * cardinality(pg_temp.ult(4)) + 10.25)),
  '^P0001: la clave .* ya se usó con otros datos', 'ni siquiera un CON repite el grupo de otro');
select is(pg_temp.n_ops(pg_temp.k(2)), cardinality(pg_temp.ult(4)) + 1, 'ningún intento rechazado creó operaciones');

-- ============================================================ total esperado
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 85)$$, pg_temp.k(10), pg_temp.v('v5'), pg_temp.cur())),
  '^P0001: el total cambió: ahora es Bs 90.00 y esperabas Bs 85', 'total distinto: error con el total actual');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], 5, 90)$$, pg_temp.k(10), pg_temp.v('v5'), pg_temp.cur())),
  '^P0001: el total cambió: ahora es Bs 95.00', 'el ahorro entra en el total');
select is(pg_temp.n_ops(pg_temp.k(10)), 0, 'y no se cobró nada');
-- guardar_tarifa ya no permite cambiar el precio de hoy con ventas vivas de hoy (CAT-01): se simula el cambio con SQL directo (misma fila que escribiría).
insert into app.tarifa (org_id, concepto_id, vigente_desde, precio)
  select k.org_id, k.id, pg_temp.hoy(), 100 from app.concepto k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'HOJA';
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(10), pg_temp.v('v5'), pg_temp.cur())),
  '^P0001: el total cambió: ahora es Bs 100.00', 'la tarifa subió después de que el cajero vio Bs 90: no cobra otro precio');
select lives_ok(format($$select pg_temp.cobro('c1', %L, %L, array[%L]::date[], null, 100)$$, pg_temp.k(10), pg_temp.v('v5'), pg_temp.cur()), 'con el total nuevo sí');
select is((select l.precio::text from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.grupo_id = pg_temp.k(10)), '100.00', 'y a Bs 100');
-- Repetir un cobro hecho con el precio anterior devuelve lo cobrado aunque hoy valga otro.
select is(pg_temp.cobro('a1r', pg_temp.k(1), pg_temp.v('v1'), array[pg_temp.cur()], null, 90), pg_temp.r('a1'), 'repetir un cobro viejo devuelve lo que se cobró, no el precio de hoy');
delete from app.tarifa t using app.concepto k where t.concepto_id = k.id and k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'HOJA' and t.vigente_desde = pg_temp.hoy();
select pg_temp.aux();

-- ============================================================ validación de semanas, ahorro y datos
create function pg_temp.c(p_veh text, p_lunes text, p_ahorro text, p_total text) returns text language plpgsql as $$
begin
  return pg_temp.err(format('select public.cobrar_hojas(%L, %L, %s, %s, %s)', pg_temp.k(950), pg_temp.v(p_veh), p_lunes, p_ahorro, p_total));
end $$;
grant execute on function pg_temp.c(text, text, text, text), pg_temp.v(text) to authenticated;
select matches(pg_temp.c('v6', 'null::date[]', 'null', '90'), '^P0001: las semanas deben ser una lista de 1 a 53 lunes', 'semanas nulas');
select matches(pg_temp.c('v6', 'array[]::date[]', 'null', '90'), '^P0001: las semanas deben ser una lista de 1 a 53 lunes', 'semanas vacías');
select matches(pg_temp.c('v6', format('array(select %L::date + 7 * g from generate_series(1, 54) g)', pg_temp.cur()), 'null', '90'), '^P0001: las semanas deben ser una lista de 1 a 53 lunes', 'más de 53 semanas');
select matches(pg_temp.c('v6', format('array[%L::date, null]', pg_temp.cur()), 'null', '90'), '^P0001: las semanas no pueden ser nulas', 'un nulo entre las semanas');
select matches(pg_temp.c('v6', 'array[''infinity''::date]', 'null', '90'), '^P0001: las semanas no pueden ser nulas', 'fecha infinita');
select matches(pg_temp.c('v6', format('array[%L::date, %L::date]', pg_temp.cur(), pg_temp.cur()), 'null', '180'), '^P0001: hay semanas repetidas', 'semanas repetidas');
select matches(pg_temp.c('v6', format('array[%L::date + 1]', pg_temp.cur()), 'null', '90'), '^P0001: cada semana se indica por su lunes', 'un martes');
select matches(pg_temp.c('v6', format('array[%L::date - 1]', pg_temp.cur()), 'null', '90'), '^P0001: cada semana se indica por su lunes', 'un domingo');
select matches(pg_temp.c('v6', format('array[(select min(lunes) - 7 from sem)]'), 'null', '90'), '^P0001: la semana del .* es de una gestión anterior: se regulariza aparte', 'semana de la gestión anterior: es regularización');
select matches(pg_temp.c('v6', format('array[%L::date + 7]', pg_temp.sig()), 'null', '90'), '^P0001: la semana del .* aún no se puede cobrar', 'dos semanas adelante: aún no');
select matches(pg_temp.c('v6', format('array[%L::date + 7, %L::date]', pg_temp.sig(), pg_temp.cur()), 'null', '180'), '^P0001: la semana del .* aún no se puede cobrar', 'una buena y una futura: se rechaza todo');
select matches(pg_temp.c('v6', format('array[%L::date]', pg_temp.cur()), '0', '90'), '^P0001: el ahorro debe ser mayor que cero', 'ahorro cero');
select matches(pg_temp.c('v6', format('array[%L::date]', pg_temp.cur()), '-5', '85'), '^P0001: el ahorro debe ser mayor que cero', 'ahorro negativo');
select matches(pg_temp.c('v6', format('array[%L::date]', pg_temp.cur()), '5.001', '95'), '^P0001: el ahorro debe ser mayor que cero, con hasta 2 decimales', 'ahorro con 3 decimales');
select matches(pg_temp.c('v6', format('array[%L::date]', pg_temp.cur()), 'null', 'null'), '^P0001: indica el total que viste en pantalla', 'sin total esperado');
select matches(pg_temp.c('v6', format('array[%L::date]', pg_temp.cur()), 'null', '0'), '^P0001: indica el total que viste en pantalla', 'total esperado cero');
select matches(pg_temp.err(format($$select public.cobrar_hojas(null, %L, array[%L]::date[], null, 90)$$, pg_temp.v('v6'), pg_temp.cur())), '^P0001: la clave y el vehículo son obligatorios', 'sin clave');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, null, array[%L]::date[], null, 90)$$, pg_temp.k(950), pg_temp.cur())), '^P0001: la clave y el vehículo son obligatorios', 'sin vehículo');
select is(pg_temp.n_ops(pg_temp.k(950)), 0, 'nada de lo anterior creó operaciones');
select is(pg_temp.ultimo('HR'), 5::bigint + cardinality(pg_temp.ult(4)), 'ni gastó números HR (solo los cobros buenos)');

-- ============================================================ vehículo y titular
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(951), gen_random_uuid(), pg_temp.cur())),
  '^P0002: vehículo no encontrado', 'vehículo inexistente');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(951), pg_temp.v('vb'), pg_temp.cur())),
  '^P0002: vehículo no encontrado', 'vehículo de otra organización');
select matches(pg_temp.c('vbaja', format('array[%L::date]', pg_temp.cur()), 'null', '90'), '^P0001: el vehículo está dado de baja', 'vehículo con baja');
select matches(pg_temp.c('vsin', format('array[%L::date]', pg_temp.cur()), 'null', '90'), '^P0001: el vehículo no tiene titular vigente', 'vehículo sin titular vigente');
-- La persona de todas las operaciones es el titular vigente: tras una transferencia, el nuevo.
select pg_temp.adm();
select public.transferir_vehiculo(pg_temp.v('v7'), pg_temp.v('maria'), pg_temp.hoy());
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro('d1', %L, %L, array[%L]::date[], 3, 93)$$, pg_temp.k(11), pg_temp.v('v7'), pg_temp.cur()), 'cobra un vehículo recién transferido');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(11) and persona_id = pg_temp.v('maria')), 2, 'hoja y ahorro a nombre del nuevo titular');
select is((select sum(l.haber - l.debe) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = '21' and l.persona_id = pg_temp.v('maria')), 3.00,
  'el ahorro se acredita al titular');

-- ============================================================ semana ya pagada y todo o nada
select is(pg_temp.ultimo('HR'), 6::bigint + cardinality(pg_temp.ult(4)), 'números HR usados hasta aquí');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(12), pg_temp.v('v1'), pg_temp.cur())),
  format('^P0001: la semana %s de %s ya está pagada \(HR 000001\)', (select semana from sem where actual), (select gestion from sem where actual)), 'la semana ya pagada: mensaje claro con el recibo');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L, %L]::date[], 5, 185)$$, pg_temp.k(12), pg_temp.v('v1'), pg_temp.cur(), pg_temp.sig())),
  '^P0001: la semana .* ya está pagada \(HR 000001\)', 'con una semana libre y otra pagada: todo se rechaza');
select is(pg_temp.n_ops(pg_temp.k(12)) || '/' || pg_temp.ultimo('HR') || '/' || pg_temp.ultimo('AH'), '0/' || (6 + cardinality(pg_temp.ult(4))) || '/2',
  'todo o nada: ni operaciones ni números gastados');
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('v1')), 1, 'el kardex de v1 sigue con una sola semana');
-- La pagada va ÚLTIMA: v3 ya pagó la semana siguiente (b2) y la actual está libre, que se registra primero; la falla llega después y nada debe quedar.
-- (Con la semana siguiente y no la anterior: en la semana 1 la anterior es de otra gestión y no se cobra.)
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L, %L]::date[], null, 180)$$, pg_temp.k(16), pg_temp.v('v3'), pg_temp.cur(), pg_temp.sig())),
  '^P0001: la semana .* ya está pagada \(HR 0000\d+\)', 'con la semana pagada al final: se rechaza todo');
select is(pg_temp.n_ops(pg_temp.k(16)) || '/' || pg_temp.ultimo('HR') || '/' || pg_temp.ultimo('AH') || '/' || (select count(*) from app.kardex_hoja where vehiculo_id = pg_temp.v('v3')),
  '0/' || (6 + cardinality(pg_temp.ult(4))) || '/2/1', 'todo o nada con la pagada al final: sin operaciones, sin fila en el kardex y sin hueco en las series');
-- Otro vehículo, misma semana: no choca.
select lives_ok(format($$select pg_temp.cobro('e1', %L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(13), pg_temp.v('v8'), pg_temp.cur()), 'otro vehículo, la misma semana: sin problema');

-- ============================================================ anulación y recompra
select pg_temp.adm();
select lives_ok($$select pg_temp.flush()$$, 'preparado');
reset role;
select app.anular_operacion((select id from app.operacion where grupo_id = pg_temp.k(1) and revierte_a is null), pg_temp.hoy(), 'cobro equivocado');
select pg_temp.flush();
select is((select count(*)::int from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v1') and h.anulada_por is not null), 1, 'la anulación marcó el kardex');
select is((select h.anulada_por = a.id from app.kardex_hoja h join app.operacion a on a.revierte_a = h.operacion_id where h.vehiculo_id = pg_temp.v('v1')), true, 'con la operación que anuló');
select pg_temp.aux();
select is((select recibo from public.semanas_vehiculo(pg_temp.v('v1')) where actual), null, 'la semana vuelve a estar libre en semanas_vehiculo');
select lives_ok(format($$select pg_temp.cobro('f1', %L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(14), pg_temp.v('v1'), pg_temp.cur()), 'y se puede volver a cobrar');
select is((select count(*)::int || '/' || count(*) filter (where anulada_por is null) from app.kardex_hoja where vehiculo_id = pg_temp.v('v1')), '2/1',
  'el kardex guarda las dos hojas; una vigente');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(15), pg_temp.v('v1'), pg_temp.cur())),
  '^P0001: la semana .* ya está pagada \(HR 0000', 'y la recompra vuelve a bloquear la semana');
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v1'), (select semana from sem where actual), (select gestion from sem where actual))$$),
  '^P0001: la semana .* ya está pagada \(HR 0000', 'por SQL directo, el trigger también dice cuál recibo la tiene');

-- ============================================================ semanas_vehiculo
select pg_temp.aux();
select is((select count(*)::int from public.semanas_vehiculo(pg_temp.v('v2'))), (select count(*)::int from sem), 'una fila por cada semana cobrable');
select is((select string_agg(lunes::text, ',' order by lunes) from public.semanas_vehiculo(pg_temp.v('v2'))), (select string_agg(lunes::text, ',' order by lunes) from sem), 'en orden y con los mismos lunes');
select is((select count(*)::int from public.semanas_vehiculo(pg_temp.v('v2')) where actual), 1, 'una sola es la actual');
select is((select string_agg(coalesce(recibo, '-'), ',' order by lunes) from public.semanas_vehiculo(pg_temp.v('v2')) where lunes = any (pg_temp.ult(4))),
  (select string_agg('HR ' || lpad((1 + g)::text, 6, '0'), ',' order by g) from generate_series(1, cardinality(pg_temp.ult(4))) g), 'las pagadas traen su recibo con formato HR 000002');
select is((select count(*)::int from public.semanas_vehiculo(pg_temp.v('v2')) where recibo is null), (select count(*)::int from sem) - cardinality(pg_temp.ult(4)), 'y las demás están libres');
select ok((select bool_and((recibo is null) = (pagada_el is null)) from public.semanas_vehiculo(pg_temp.v('v2'))), 'pagada_el solo en las pagadas');
select is((select gestion || '/' || semana from public.semanas_vehiculo(pg_temp.v('v2')) where actual), (select gestion || '/' || semana from sem where actual), 'gestión y semana operativas');
select matches(pg_temp.err(format($$select * from public.semanas_vehiculo(%L)$$, gen_random_uuid())), '^P0002: vehículo no encontrado', 'vehículo inexistente');
select matches(pg_temp.err(format($$select * from public.semanas_vehiculo(%L)$$, pg_temp.v('vb'))), '^P0002: vehículo no encontrado', 'vehículo de otra org');
-- AUX no lee el kardex de otros, pero semanas_vehiculo (definer) sí le muestra lo pagado por CON.
select pg_temp.con();
select lives_ok(format($$select pg_temp.cobro('g1', %L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(16), pg_temp.v('v9'), pg_temp.cur()), 'CON cobra');
select pg_temp.aux();
set local role authenticated;
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('v9')), 0, 'AUX no lee el kardex de un cobro de CON');
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('v2')), cardinality(pg_temp.ult(4)), 'pero sí el de sus propios recibos');
select is((select count(*)::int from public.semanas_vehiculo(pg_temp.v('v9')) where recibo is not null), 1, 'semanas_vehiculo sí le muestra la semana pagada por CON');
reset role;
select pg_temp.con();
set local role authenticated;
select is((select count(*)::int from app.kardex_hoja), (select count(*)::int from app.kardex_hoja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'CON lee el kardex de su org');
select ok((select count(*)::int from app.kardex_hoja) > 5, 'y todo');
reset role;
select pg_temp.admb();
set local role authenticated;
select is((select count(*)::int from app.kardex_hoja), 0, 'B no ve el kardex de A');
reset role;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from app.kardex_hoja$$, '42501', null, 'anon no lee el kardex');
select throws_ok($$select * from public.semanas_vehiculo(gen_random_uuid())$$, '42501', null, 'anon no ejecuta semanas_vehiculo');
reset role;

-- ============================================================ lo que fija el servidor (nada de esto viene del cliente)
select is((select count(*)::int from app.operacion o where o.grupo_id = pg_temp.k(2) and o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
    and o.sentido = 'entrada' and o.fecha = pg_temp.hoy() and o.caja_destino_id is null and o.importe_destino is null and o.moneda = 'BOB'
    and o.tc is null and o.tc_real is null and o.numero_externo is null and not o.contingencia and o.corrige_a is null and o.revierte_a is null),
  cardinality(pg_temp.ult(4)) + 1, 'sentido entrada, fecha de hoy, en Bs, sin caja destino, sin tc, sin número externo ni contingencia');
select is((select count(*)::int from app.operacion_retencion r join app.operacion o on o.id = r.operacion_id where o.grupo_id = pg_temp.k(2)), 0, 'sin retenciones');
select is((select string_agg(distinct k.tipo || '/' || k.moneda, ',') from app.operacion o join app.caja k on k.id = o.caja_id where o.grupo_id = pg_temp.k(2)),
  'ahorro/BOB,ingresos/BOB', 'cajas ingresos/BOB y ahorro/BOB');
select is((select count(*)::int from app.operacion_linea l join app.operacion o on o.id = l.operacion_id join app.concepto c on c.id = l.concepto_id
    where o.grupo_id = pg_temp.k(2) and l.centro_costo_id is distinct from c.centro_costo_id), 0, 'el fondo de cada línea es el del concepto');
select is((select count(*)::int from app.operacion_linea l join app.operacion o on o.id = l.operacion_id where o.grupo_id = pg_temp.k(2) and l.cantidad <> 1), 0, 'cantidad 1 en cada línea');

-- ============================================================ roles
select pg_temp.adm();
select lives_ok(format($$select pg_temp.cobro('h1', %L, %L, array[%L]::date[], 4, 94)$$, pg_temp.k(17), pg_temp.v('v6'), pg_temp.cur()), 'ADM cobra con ahorro');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON}');
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(18), pg_temp.v('v3'), pg_temp.cur())),
  '^42501: tu rol no está habilitado para cobrar hojas de ruta', 'AUX no habilitado en la hoja: rechazado');
select pg_temp.adm();
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{CON}');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], 5, 95)$$, pg_temp.k(19), pg_temp.v('v3'), pg_temp.cur())),
  '^42501: tu rol no está habilitado para registrar ahorro', 'ADM no habilitado en el ahorro: rechazado');
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro('i1', %L, %L, array[%L]::date[], 5, 95)$$, pg_temp.k(960), pg_temp.v('v3'), pg_temp.cur()),
  'AUX registra ahorro aunque no esté habilitado en el concepto (única vía, junto a una hoja)');
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{CON,AUX}')$$),
  '^P0001: AUX solo se habilita', 'y AUX no puede habilitarse en el ahorro');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select pg_temp.como('a0000000-0000-0000-0000-0000000000ff');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(961), pg_temp.v('v3'), pg_temp.cur())),
  '^42501: ', 'un usuario sin membresía no cobra');
select is(pg_temp.n_ops(pg_temp.k(961)) + pg_temp.n_ops(pg_temp.k(18)) + pg_temp.n_ops(pg_temp.k(19)), 0, 'ningún intento rechazado dejó operaciones');

-- ============================================================ SQL directo: el trigger de las líneas y el kardex
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.hd(null, (select semana from sem where actual), (select gestion from sem where actual))$$),
  '^P0001: una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión', 'hoja sin vehículo');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v8'), null, (select gestion from sem where actual))$$),
  '^P0001: una hoja de ruta es una entrada', 'hoja sin semana');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v8'), (select semana from sem where actual), null)$$),
  '^P0001: una hoja de ruta es una entrada', 'hoja sin gestión');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v8'), 1, 2025, 2)$$),
  '^P0001: una hoja de ruta es una entrada', 'hoja de cantidad 2');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v8'), 1, 2025, 1, 'entrada', 2)$$),
  '^P0001: una hoja de ruta va sola en su operación', 'hoja seguida de otra línea');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v8'), 1, 2025, 1, 'salida')$$), '^P0001: ', 'hoja en una salida');
create function pg_temp.hd2() returns void language plpgsql as $$
declare vo uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, vehiculo_id, serie, numero)
  select k.org_id, pg_temp.hoy(), 'entrada', k.id, k.moneda, 100, (select i.v from ids i where i.k = 'v8'), 'HR', nextval('sq')
  from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'ING' returning id into vo;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
  select c.org_id, vo, 1, c.id, 10 from app.concepto c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = 'LIBRE';
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, precio, importe, semana, gestion)
  select c.org_id, vo, 2, c.id, 90, 90, 1, 2025 from app.concepto c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = 'HOJA';
  perform pg_temp.flush();
end $$;
select matches(pg_temp.err($$select pg_temp.hd2()$$), '^P0001: una hoja de ruta es una entrada de una sola línea', 'hoja como segunda línea');
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('v8') and gestion = 2025), 0, 'los rechazos no dejaron filas en el kardex');
select lives_ok($$select pg_temp.hd((select v from ids where k = 'v8'), 1, 2025)$$, 'una hoja válida por SQL directo entra al kardex (semana 1 de 2025)');
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('v8') and gestion = 2025 and semana = 1 and anulada_por is null), 1, 'y quedó vigente');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v8'), 1, 2025)$$), '^P0001: la semana 1 de 2025 ya está pagada \(HR 0', 'repetirla por SQL directo: semana ya pagada');
select lives_ok($$select pg_temp.hd((select v from ids where k = 'v7'), 1, 2025)$$, 'la misma semana de otro vehículo entra');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v7'), 53, 2025)$$), '^P0001: la gestión 2025 no tiene semana 53 \(una gestión operativa tiene 52 semanas\)', 'la semana 53: toda gestión operativa tiene 52 semanas, mensaje claro');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v7'), 53, 2026)$$), '^P0001: la gestión 2026 no tiene semana 53', 'tampoco la 53 de 2026 (con ISO sí existía)');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v7'), 54, 2026)$$), '^23514: ', 'la semana 54: la rechaza el check de la línea');
select matches(pg_temp.err($$select pg_temp.hd((select v from ids where k = 'v7'), 1, 1999)$$), '^23514: ', 'gestión fuera de rango: la rechaza el check de la línea');
select matches(pg_temp.err($$insert into app.kardex_hoja (org_id, operacion_id, vehiculo_id, gestion, semana)
  select org_id, id, vehiculo_id, 2025, 9 from app.operacion where vehiculo_id is not null limit 1$$), '^P0001: el kardex de hojas lo escribe el sistema', 'nadie inserta en el kardex a mano');
select matches(pg_temp.err($$update app.kardex_hoja set anulada_por = operacion_id$$), '^P0001: el kardex de hojas lo escribe el sistema', 'ni lo anula a mano');
select matches(pg_temp.err($$update app.kardex_hoja set semana = 2$$), '^P0001: el kardex de hojas lo escribe el sistema', 'ni lo corrige');
select matches(pg_temp.err($$delete from app.kardex_hoja$$), '^P0001: el kardex de hojas lo escribe el sistema', 'ni lo borra');
select matches(pg_temp.err($$truncate app.kardex_hoja$$), '^P0001: el kardex de hojas lo escribe el sistema', 'ni lo trunca');
select matches(pg_temp.err($$set local session_replication_role = replica; delete from app.kardex_hoja$$), '^P0001: el kardex', 'ni con session_replication_role = replica');
reset session_replication_role;
-- Anular una hoja por SQL directo libera su semana; anular una anulación no existe.
select app.anular_operacion((select h.operacion_id from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v7') and h.gestion = 2025 and h.semana = 1), pg_temp.hoy(), 'prueba');
select pg_temp.flush();
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('v7') and gestion = 2025 and semana = 1 and anulada_por is null), 0, 'la semana de v7 quedó libre tras anular');
select lives_ok($$select pg_temp.hd((select v from ids where k = 'v7'), 1, 2025)$$, 'y se vuelve a vender por SQL directo');

-- ============================================================ ultimos_cobros
select pg_temp.admb();
select is((select count(*)::int from public.ultimos_cobros()), 0, 'B no ve cobros de A');
select pg_temp.aux();
select is((select count(*)::int from public.ultimos_cobros(50)),
  (select count(distinct o.grupo_id)::int from app.operacion o where o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and o.creado_por = 'a0000000-0000-0000-0000-00000000000d'
     and o.idempotency_key like 'cobro:%' and o.revierte_a is null), 'AUX ve sus cobros por grupo (los de hoy)');
select is((select count(*)::int from public.ultimos_cobros(3)), 3, 'el límite se respeta');
select is((select count(*)::int from public.ultimos_cobros()), 9, 'el límite por defecto es 10 (aquí hay 9)');
select matches(pg_temp.err($$select * from public.ultimos_cobros(0)$$), '^P0001: el límite es de 1 a 50 cobros', 'límite 0');
select matches(pg_temp.err($$select * from public.ultimos_cobros(51)$$), '^P0001: el límite es de 1 a 50 cobros', 'límite 51');
select matches(pg_temp.err($$select * from public.ultimos_cobros(null)$$), '^P0001: el límite es de 1 a 50 cobros', 'límite nulo');
-- Orden: del más nuevo al más viejo. Se fechan a mano (las operaciones son inmutables: se apaga el trigger dentro de la transacción).
reset role;
alter table app.operacion disable trigger inmutable;
update app.operacion set created_at = now() + interval '1 minute' where grupo_id = pg_temp.k(14) and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
update app.operacion set created_at = now() - interval '1 hour' where grupo_id = pg_temp.k(1) and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
alter table app.operacion enable always trigger inmutable;
select pg_temp.aux();
select is((select grupo from public.ultimos_cobros(50) limit 1), pg_temp.k(14), 'primero el más nuevo');
select is((select grupo from public.ultimos_cobros(50) offset 8 limit 1), pg_temp.k(1), 'último el más viejo');
select is((select anulado::text || '/' || parcial::text || '/' || total from public.ultimos_cobros(50) where grupo = pg_temp.k(1)), 'true/false/0', 'el cobro anulado entero: anulado, no parcial, total 0');
select is((select recibos from public.ultimos_cobros(50) where grupo = pg_temp.k(2)),
  (select array_agg(x ->> 'serie' || ' ' || lpad(x ->> 'numero', 6, '0') order by ord) from jsonb_array_elements(pg_temp.r('b1') -> 'recibos') with ordinality t(x, ord)),
  'los recibos en el orden del cobro, con su formato');
select is((select placa || '/' || titular || '/' || total || '/' || anulado::text || '/' || parcial::text from public.ultimos_cobros(50) where grupo = pg_temp.k(2)),
  '1002ABC/Juan Pérez/' || (90 * cardinality(pg_temp.ult(4)) + 10.25) || '/false/false', 'placa, titular y total de un cobro vigente');
reset role;
-- Anulación parcial: solo el ahorro.
select pg_temp.adm();
select app.anular_operacion((select id from app.operacion where grupo_id = pg_temp.k(2) and serie = 'AH' and revierte_a is null), pg_temp.hoy(), 'ahorro equivocado');
select pg_temp.flush();
select pg_temp.aux();
select is((select anulado::text || '/' || parcial::text || '/' || total from public.ultimos_cobros(50) where grupo = pg_temp.k(2)), 'false/true/' || (90 * cardinality(pg_temp.ult(4)))::numeric(18,2),
  'anulado solo el ahorro: parcial, y el total no cuenta lo anulado');
select is(pg_temp.saldo('AHO'), 5.00 + 3.00 + 4.00, 'la caja de ahorro bajó los 10.25 anulados');
select pg_temp.con();
select is((select count(*)::int from public.ultimos_cobros(50)), 1, 'CON solo ve su cobro');
select pg_temp.aux2();
select is((select count(*)::int from public.ultimos_cobros(50)), 0, 'otro AUX no ve los de AUX');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.ultimos_cobros()$$, '42501', null, 'anon no ejecuta ultimos_cobros');
reset role;
select pg_temp.como('a0000000-0000-0000-0000-0000000000ff');
select matches(pg_temp.err($$select * from public.ultimos_cobros()$$), '^42501: ', 'sin membresía tampoco');

-- ============================================================ aislamiento y configuración incompleta (org B)
select pg_temp.admb();
select matches(pg_temp.err(format($$select public.fijar_uso_concepto('hoja', 'FREC')$$)), '^P0002: concepto FREC no encontrado', 'B no alcanza los conceptos de A');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 70)$$, pg_temp.k(1), pg_temp.v('vb'), pg_temp.cur())),
  '^P0001: falta configurar la caja general en Bs', 'B sin caja general: dice qué falta');
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 70)$$, pg_temp.k(1), pg_temp.v('vb'), pg_temp.cur())),
  '^P0001: falta configurar el concepto de hoja de ruta', 'sin concepto de hoja');
select public.fijar_uso_concepto('hoja', 'HOJA');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 70)$$, pg_temp.k(1), pg_temp.v('vb'), pg_temp.cur())),
  '^P0001: falta la tarifa vigente del concepto HOJA', 'sin tarifa');
select pg_temp.conb();
select public.guardar_tarifa('HOJA', '2025-01-01', 70);
select pg_temp.admb();
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], 5, 75)$$, pg_temp.k(1), pg_temp.v('vb'), pg_temp.cur())),
  '^P0001: falta configurar la caja de ahorro en Bs', 'con ahorro y sin caja de ahorro');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], 5, 75)$$, pg_temp.k(1), pg_temp.v('vb'), pg_temp.cur())),
  '^P0001: falta configurar el concepto de ahorro', 'y sin concepto de ahorro');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 70)$$, pg_temp.k(1), pg_temp.v('v1'), pg_temp.cur())),
  '^P0002: vehículo no encontrado', 'B no cobra un vehículo de A');
select is(pg_temp.n_ops(pg_temp.k(1)), 1, 'nada de lo anterior creó operaciones en B (en A, el grupo k1 sigue con una)');
-- Sin plan ni reglas: los cobros se registran y quedan pendientes.
select lives_ok(format($$select pg_temp.cobro('j1', %L, %L, array[%L]::date[], 5, 75)$$, pg_temp.k(1), pg_temp.v('vb'), pg_temp.cur()),
  'B cobra sin plan ni reglas, con la misma clave que usó A: la clave es por organización');
select is((select count(*)::int from app.operacion where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and grupo_id = pg_temp.k(1)), 2, 'dos operaciones de B (hoja y ahorro)');
select is((select count(*)::int from app.operacion_pendiente where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 2, 'las dos quedan pendientes');
select is((select count(*)::int from public.v_operaciones_pendientes where motivo is not null), 2, 'con su motivo');
select is(pg_temp.n_ops(pg_temp.k(1)), 1, 'y A no se enteró');
-- Llega el plan: se contabilizan.
reset role;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('bbbbbbbb-0000-0000-0000-000000000001', 'v0', 'Plan B', '2025-01-01', 'b0000000-0000-0000-0000-00000000000b');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos', 'deudora', 'activo', true, false),
  ('12', 'Caja ahorro', 'deudora', 'activo', true, false), ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
  ('21', 'Ahorro', 'acreedora', 'pasivo', true, true), ('4', 'Ingresos', 'acreedora', 'ingreso', false, false),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
select pg_temp.admb();
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select is(public.contabilizar_pendientes(200) ->> 'contabilizadas', '2', 'contabilizar_pendientes contabiliza las dos');
select is((select count(*)::int from app.operacion_pendiente where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 0, 'ya no hay pendientes');
select is((select sum(l.haber - l.debe) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = '21' and l.persona_id = pg_temp.v('pb')), 5.00, 'el ahorro quedó a nombre del titular de B');

-- ============================================================ repetir un cobro que se anuló después
select pg_temp.aux();
select is(pg_temp.r('a1') -> 'recibos' -> 0 ->> 'anulado', 'false', 'un cobro recién hecho: anulado = false');
select is(pg_temp.cobro('a1r2', pg_temp.k(1), pg_temp.v('v1'), array[pg_temp.cur()], null, 90) -> 'recibos' -> 0 ->> 'anulado', 'true',
  'repetir un cobro anulado devuelve el recibo con anulado = true');
select is((select string_agg((x ->> 'uso') || ':' || (x ->> 'anulado'), ',' order by ord)
           from jsonb_array_elements(pg_temp.cobro('b1r3', pg_temp.k(2), pg_temp.v('v2'), pg_temp.ult(4), 10.25, 90 * cardinality(pg_temp.ult(4)) + 10.25) -> 'recibos') with ordinality t(x, ord)),
  (select string_agg('hoja:false', ',') from unnest(pg_temp.ult(4))) || ',ahorro:true', 'anulado solo el ahorro: la repetición marca solo ese recibo');

-- ============================================================ anular después de mover el uso del concepto
select pg_temp.adm();
insert into ids select 'vuso', public.registrar_vehiculo('VUSO', 'hoja_ruta', null, '4000UUU', (select v from ids where k = 'juan'), pg_temp.hoy() - 10);
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g on conflict do nothing;
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro('u1', %L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(970), pg_temp.v('vuso'), pg_temp.cur()), 'cobra una hoja');
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'FREC');
reset role;
select app.anular_operacion((select id from app.operacion where grupo_id = pg_temp.k(970) and revierte_a is null), pg_temp.hoy(), 'error');
select pg_temp.flush();
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('vuso') and anulada_por is not null), 1,
  'anular con el uso ya movido a otro concepto libera igual la semana');
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJA');
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro('u2', %L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(971), pg_temp.v('vuso'), pg_temp.cur()), 'y la semana se puede cobrar otra vez');
select is((select count(*)::int from app.kardex_hoja where vehiculo_id = pg_temp.v('vuso') and anulada_por is null), 1, 'una sola vigente');

-- ============================================================ control caja contra mayor
select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');

select * from finish();
rollback;
