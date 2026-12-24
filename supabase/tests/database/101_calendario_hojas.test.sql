-- RF-02.02: calendario operativo de hojas (52 semanas por gestión, semana 1 = la que contiene el 1-ene o la configurada).
-- El reloj se simula con app.hoy(uuid) dentro de la transacción (test.hoy), como en las pruebas de AUX-01 con fecha simulada.
begin;
select plan(90);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$ ;
select set_config('test.hoy', '2026-12-28', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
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
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
-- Semana operativa de una fecha de la org A, como texto: «gestión/semana lunes» (null/null en un día sin semana).
create function pg_temp.so(d date) returns text language sql as $$
  select gestion || '/' || semana || ' ' || lunes from app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', d) $$;
-- Las semanas ya transcurridas que la ventanilla vio en lo que envía (van sin hoja); la base rechaza si no coincide.
create function pg_temp.atr(p_lunes date[]) returns int language sql security definer as $$
  select count(*)::int from unnest(p_lunes) l, (select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') as d) h where l < h.d - (extract(isodow from h.d)::int - 1) $$;
grant execute on function pg_temp.atr(date[]) to authenticated;
create function pg_temp.cob(p_k int, p_veh uuid, p_lunes date[], p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_hojas(pg_temp.k(p_k), p_veh, p_lunes, null, p_total, pg_temp.atr(p_lunes));
  perform pg_temp.flush();
  return v;
end $$;
create function pg_temp.coba(p_k int, p_veh uuid, p_lunes date, p_ahorro numeric, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_hojas(pg_temp.k(p_k), p_veh, array[p_lunes], p_ahorro, p_total, pg_temp.atr(array[p_lunes]));
  perform pg_temp.flush();
  return v;
end $$;
-- Semana y gestión que imprime el recibo de ahorro (AH) del cobro p_k, como AUX, más si es copia.
create function pg_temp.imp_ah(p_k int) returns text language sql as $$
  select coalesce(x ->> 'gestion', '-') || '/' || coalesce(x ->> 'semana', '-') || ' copia=' || (x ->> 'copia')
  from jsonb_array_elements(public.imprimir_recibos(array[(select o.id from app.operacion o where o.grupo_id = pg_temp.k(p_k) and o.serie = 'AH')])) x $$;
grant execute on function pg_temp.err(text), pg_temp.flush(), pg_temp.cob(int, uuid, date[], numeric), pg_temp.coba(int, uuid, date, numeric, numeric), pg_temp.imp_ah(int), pg_temp.k(int) to authenticated;

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on function pg_temp.v(text) to authenticated;

select pg_temp.adm();
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false), ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie('HR', 'HR', 0);
select public.configurar_serie('AH', 'AH', 0);
select public.configurar_serie('NV', 'NV', 0); -- las semanas ya transcurridas van sin hoja, en el recibo de nivelación
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('NIVEL', '2025-01-01', 90);
select pg_temp.adm();
select public.guardar_regla('NIVEL', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), date '2026-12-01')
from generate_series(1, 3) n;
-- KAR-03: las pruebas de cobro no ejercitan el bloqueo por nivelación (eso es la 104): sus vehículos están exentos de las gestiones 2020-2030.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g;

-- ============================================================ estructura
select ok(has_function_privilege('authenticated', 'public.configurar_gestion_hojas(int, date)', 'execute')
  and not has_function_privilege('anon', 'public.configurar_gestion_hojas(int, date)', 'execute'), 'configurar_gestion_hojas: solo authenticated');
select is_empty($$select f from unnest(array['app.inicio_gestion(uuid, int)', 'app.lunes_de(uuid, int, int)', 'app.semana_operativa(uuid, date)',
    'app.semanas_cobrables(uuid, date)']) f where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')$$,
  'las funciones del calendario no las ejecuta authenticated ni anon');
select ok(not has_table_privilege('authenticated', 'app.gestion_hojas', 'select') and not has_table_privilege('authenticated', 'app.gestion_hojas', 'insert')
  and (select relrowsecurity from pg_class where oid = 'app.gestion_hojas'::regclass), 'gestion_hojas: con RLS y sin permisos directos');
select is((select count(*)::int from pg_trigger t where t.tgrelid = 'app.gestion_hojas'::regclass and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A'), 2,
  'gestion_hojas se audita como las demás tablas de configuración (ENABLE ALWAYS)');

-- ============================================================ regla por defecto (sin configuración)
select is(pg_temp.so('2026-12-28'), '2027/1 2026-12-28', '28-dic-2026 es la semana 1 de 2027');
select is(pg_temp.so('2027-01-03'), '2027/1 2026-12-28', 'el domingo 3-ene-2027 sigue en la semana 1 de 2027');
select is(pg_temp.so('2026-12-27'), '2026/52 2026-12-21', '27-dic-2026 es la semana 52 de 2026');
select is(pg_temp.so('2026-11-03'), '2026/45 2026-11-02', '3-nov-2026 es la semana 45 de 2026 (el recibo real)');
select is(pg_temp.so('2027-01-01'), '2027/1 2026-12-28', '1-ene-2027 es la semana 1 de 2027');
select is(pg_temp.so('2025-12-29'), '2026/1 2025-12-29', '29-dic-2025 es la semana 1 de 2026');
select is(pg_temp.so('2027-12-26'), '2027/52 2027-12-20', '26-dic-2027 es la semana 52 de 2027 (su sábado 25-dic cierra el plazo)');
select is(pg_temp.so('2027-12-27'), '2028/1 2027-12-27', '27-dic-2027 es la semana 1 de 2028');
select is(pg_temp.so('2028-12-24'), '2028/52 2028-12-18', '24-dic-2028 es la semana 52 de 2028');
select is((select count(*)::int from app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', '2028-12-25') where gestion is null and semana is null
  and lunes = '2028-12-25'), 1, '25-dic-2028 no es de ninguna gestión: gestión y semana nulas, con su lunes');
select is((select count(*)::int from app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', '2028-12-31') where gestion is null), 1, 'ni el domingo 31-dic-2028');
select is(pg_temp.so('2029-01-01'), '2029/1 2029-01-01', 'el 1-ene-2029 (lunes) es la semana 1 de 2029');
select is((select count(*)::int from app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', '1999-06-01') where gestion is null), 1, 'fuera de 2000-2200: sin semana');
select is((select min(y) from (select y, app.inicio_gestion('aaaaaaaa-0000-0000-0000-000000000001', y)
                                - app.inicio_gestion('aaaaaaaa-0000-0000-0000-000000000001', y - 1) - 364 as hueco from generate_series(2027, 2060) y) x where hueco > 0),
  2029, 'la primera gestión con un hueco antes de ella es 2029 (2028 termina el 24-dic-2028)');
select ok((select bool_and(hueco in (0, 7)) from (select app.inicio_gestion('aaaaaaaa-0000-0000-0000-000000000001', y)
                                - app.inicio_gestion('aaaaaaaa-0000-0000-0000-000000000001', y - 1) - 364 as hueco from generate_series(2001, 2199) y) x),
  'con la regla por defecto nunca se solapan: entre gestiones hay 0 o 7 días');
select is(app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, 1), date '2026-12-28', 'lunes_de(2027, 1) = 28-dic-2026');
select is(app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, 52), date '2027-12-20', 'lunes_de(2027, 52) = 20-dic-2027');
select is(app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, 53), null, 'no hay semana 53');
select is(app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, 0), null, 'ni semana 0');
select is((select count(*)::int from generate_series('2026-01-01'::date, '2030-12-31'::date, '1 day') d
           cross join lateral app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', d::date) s
           where s.gestion is not null and (s.semana not between 1 and 52 or app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', s.gestion, s.semana) <> s.lunes)), 0,
  'cada día con semana vuelve a su lunes con lunes_de, y la semana va de 1 a 52');
select is((select count(*)::int from generate_series('2026-01-01'::date, '2030-12-31'::date, '1 day') d
           cross join lateral app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', d::date) s where s.gestion is null), 7, 'en 2026-2030 solo hay 7 días sin semana (25 al 31-dic-2028)');

-- ============================================================ semanas cobrables
create function pg_temp.sc(d date) returns table (lunes date, gestion int, semana int, actual boolean) language sql as $$
  select * from app.semanas_cobrables('aaaaaaaa-0000-0000-0000-000000000001', d) $$;
create function pg_temp.fila(d date, desde date) returns text language sql as $$
  select string_agg(lunes || ' ' || gestion || '/' || semana || ' ' || actual, ' ; ' order by lunes) from pg_temp.sc(d) where lunes >= desde $$;
select is(pg_temp.fila('2026-12-28', '2026-12-01'), '2026-12-28 2027/1 true ; 2027-01-04 2027/2 false', 'el 28-dic-2026 se ofrece la semana 1 de 2027 y la 2');
select is((select count(*)::int from pg_temp.sc('2026-12-27')), 53, 'en la semana 52 de 2026: 52 + la 1 de 2027');
select is(pg_temp.fila('2026-12-27', '2026-12-14'), '2026-12-14 2026/51 false ; 2026-12-21 2026/52 true ; 2026-12-28 2027/1 false', 'y la 52 es la actual');
select is(pg_temp.fila('2028-12-27', '2028-12-11'), '2028-12-11 2028/51 false ; 2028-12-18 2028/52 false ; 2029-01-01 2029/1 false',
  'en un día sin semana (27-dic-2028) ninguna es la actual: la 52 de 2028 y la 1 de 2029 (con su lunes real, 1-ene)');
select is((select count(*)::int from pg_temp.sc('2028-12-27') where actual), 0, 'sin semana actual');
select is((select max(c)::int from (select count(*) as c from generate_series('2020-01-01'::date, '2040-12-31'::date, '1 day') d
                                    cross join lateral pg_temp.sc(d::date) group by d) x), 53, 'como máximo 53 en cualquier fecha (el tope de cobrar_hojas)');
select is((select min(c)::int from (select count(*) as c from generate_series('2020-01-01'::date, '2040-12-31'::date, '1 day') d
                                    cross join lateral pg_temp.sc(d::date) group by d) x), 2, 'y como mínimo 2 (la semana 1 y la siguiente)');
select is((select count(*)::int from generate_series('2020-01-01'::date, '2040-12-31'::date, '1 day') d where
  (select count(*) from pg_temp.sc(d::date) where actual) > 1), 0, 'nunca hay dos semanas actuales');

-- ============================================================ cobro el 28-dic-2026 (hoy simulado): semana 1 de 2027
select pg_temp.aux();
select is((select lunes || ' ' || gestion || '/' || semana || ' ' || actual from public.semanas_vehiculo(pg_temp.v('v1')) order by lunes limit 1),
  '2026-12-28 2027/1 true', 'semanas_vehiculo: la primera es la semana 1 de 2027, la actual');
select is((select count(*)::int from public.semanas_vehiculo(pg_temp.v('v1'))), 2, 'y hay 2 (la 1 y la 2)');
set local role authenticated;
select lives_ok($$select pg_temp.cob(1, pg_temp.v('v1'), array['2026-12-28']::date[], 90)$$, 'AUX cobra el lunes 28-dic-2026');
reset role;
select is((select gestion || '/' || semana from app.kardex_hoja where vehiculo_id = pg_temp.v('v1') and anulada_por is null), '2027/1', 'queda en el kardex como la semana 1 de 2027');
select is((select o.fecha from app.operacion o join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id where h.vehiculo_id = pg_temp.v('v1')), date '2026-12-28',
  'la fecha contable de la operación sigue siendo la real (28-dic-2026)');
select is((select l.gestion || '/' || l.semana from app.operacion_linea l join app.kardex_hoja h on h.org_id = l.org_id and h.operacion_id = l.operacion_id
           where h.vehiculo_id = pg_temp.v('v1')), '2027/1', 'y la línea guarda gestión 2027 semana 1');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array['2026-12-28']::date[], null, 90)$$, pg_temp.k(2), pg_temp.v('v1'))),
  '^P0001: la semana 1 de 2027 ya está pagada \(HR 000001\)', 'la misma semana otra vez: ya está pagada');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array['2026-12-21']::date[], null, 90)$$, pg_temp.k(3), pg_temp.v('v1'))),
  '^P0001: la semana del 2026-12-21 es de una gestión anterior', 'la semana 52 de 2026 ya es de una gestión anterior');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array['2027-01-11']::date[], null, 90)$$, pg_temp.k(3), pg_temp.v('v1'))),
  '^P0001: la semana del 2027-01-11 aún no se puede cobrar', 'dos semanas adelante: aún no');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array['2026-12-29']::date[], null, 90)$$, pg_temp.k(3), pg_temp.v('v1'))),
  '^P0001: cada semana se indica por su lunes', 'un martes no es una semana');
set local role authenticated;
select lives_ok($$select pg_temp.cob(4, pg_temp.v('v1'), array['2027-01-04']::date[], 90)$$, 'y se cobra la siguiente (4-ene-2027)');
reset role;
select is((select string_agg(h.gestion || '/' || h.semana, ',' order by h.semana) from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v1')), '2027/1,2027/2', 'semana 2 de 2027');
select is((select (x ->> 'gestion') || '/' || (x ->> 'semana') from jsonb_array_elements(public.imprimir_recibos(
  array[(select h.operacion_id from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v1') and h.semana = 1)])) x), '2027/1', 'imprimir_recibos: semana 1, gestión 2027');

-- Con hojas vendidas el calendario de esa gestión no se cambia.
select pg_temp.adm();
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2027, '2026-12-28')$$), '^P0001: ya hay hojas vendidas en la gestión 2027', 'configurar 2027 con hojas vendidas: se rechaza');
select lives_ok($$select public.configurar_gestion_hojas(2030, '2029-12-31')$$, 'otra gestión sin hojas sí se configura (con su inicio por defecto)');
-- Anuladas no cuentan.
select app.anular_operacion((select h.operacion_id from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v1') and h.semana = 1), '2026-12-28', 'prueba');
select app.anular_operacion((select h.operacion_id from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v1') and h.semana = 2), '2026-12-28', 'prueba');
select pg_temp.flush();
select lives_ok($$select public.configurar_gestion_hojas(2027, '2026-12-28')$$, 'con las hojas anuladas sí se puede configurar');

-- ============================================================ configuración
select pg_temp.aux();
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2029, '2028-12-25')$$), '^42501: ', 'AUX no configura el calendario');
select pg_temp.adm();
select matches(pg_temp.err($$select public.configurar_gestion_hojas(null, '2028-12-25')$$), '^P0001: calendario inválido', 'gestión nula');
select matches(pg_temp.err($$select public.configurar_gestion_hojas(1999, '2028-12-25')$$), '^P0001: calendario inválido', 'gestión fuera de rango');
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2029, null)$$), '^P0001: calendario inválido', 'inicio nulo');
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2029, 'infinity')$$), '^P0001: calendario inválido', 'inicio infinito');
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2029, '2028-12-26')$$), '^P0001: el inicio de la gestión 2029 debe ser un lunes', 'el inicio debe ser lunes');
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2029, '2028-12-18')$$), '^P0001: la gestión 2028 empieza el 2027-12-27 y termina el 2028-12-24: la gestión 2029 no puede empezar antes del 2028-12-25',
  'no se solapa con la anterior');
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2028, '2028-01-10')$$), '^P0001: la gestión 2029 empieza el 2029-01-01: la gestión 2028 \(52 semanas\) no puede empezar después del 2028-01-03; si quieres ese inicio, configura antes la gestión 2029 con un inicio desde el 2029-01-08',
  'no se solapa con la siguiente, y dice qué hacer');
select is((select count(*)::int from app.gestion_hojas where gestion in (2028, 2029)), 0, 'los rechazos no dejaron nada');
select lives_ok($$select public.configurar_gestion_hojas(2029, '2028-12-25')$$, 'ADM adelanta el inicio de 2029 al 25-dic-2028 (sin hueco)');
select pg_temp.con();
select lives_ok($$select public.configurar_gestion_hojas(2029, '2028-12-25')$$, 'CON también configura (mismo valor: cambia el autor)');
select is(pg_temp.so('2028-12-25'), '2029/1 2028-12-25', 'ahora el 25-dic-2028 es la semana 1 de 2029');
select is(pg_temp.so('2028-12-24'), '2028/52 2028-12-18', 'y la 52 de 2028 sigue igual');
select is(pg_temp.fila('2028-12-27', '2028-12-18'), '2028-12-25 2029/1 true ; 2029-01-01 2029/2 false', 'con el hueco cerrado hay semana actual el 27-dic-2028');
select is((select count(*)::int from app.semana_operativa('bbbbbbbb-0000-0000-0000-000000000001', '2028-12-25') where gestion is null), 1, 'la otra org sigue con la regla por defecto');
select is((select string_agg(accion || ':' || rol, ',' order by accion) from app.audit_log where tabla = 'gestion_hojas' and (despues ->> 'gestion')::int = 2029), 'INSERT:ADM,UPDATE:CON',
  'la configuración queda en la bitácora: quién y con qué rol');
select lives_ok($$select public.configurar_gestion_hojas(2029, '2028-12-25')$$, 'repetir lo mismo (mismo autor) no falla');
select is((select count(*)::int from app.audit_log where tabla = 'gestion_hojas' and (despues ->> 'gestion')::int = 2029), 2, 'y no suma otra fila a la bitácora');
select pg_temp.adm();
select lives_ok($$select public.configurar_gestion_hojas(2029, '2029-01-01')$$, 'se vuelve a la regla por defecto (hueco del 25 al 31-dic-2028)');
select is((select count(*)::int from app.semana_operativa('aaaaaaaa-0000-0000-0000-000000000001', '2028-12-25') where gestion is null), 1, 'y otra vez ese día no tiene semana');

-- ============================================================ cobro en un día sin semana (hoy simulado: 27-dic-2028)
select set_config('test.hoy', '2028-12-27', true);
select public.abrir_gestion(2028), public.abrir_gestion(2029);

-- ---- recibo de ahorro: la semana y la gestión se guardan al cobrar; imprimir (original o copia) no las recalcula con el calendario de ese momento
-- Día con semana: 3-ene-2029 es la semana 1 de 2029. Se anula la hoja (libera la gestión) y se adelanta el inicio de 2029 al 25-dic-2028: hoy sería la semana 2.
select set_config('test.hoy', '2029-01-03', true);
select pg_temp.aux();
set local role authenticated;
select lives_ok($$select pg_temp.coba(20, pg_temp.v('v3'), '2029-01-01', 10, 100)$$, 'AUX cobra hoja y ahorro el 3-ene-2029');
reset role;
select is((select l.gestion || '/' || l.semana from app.operacion_linea l join app.operacion o on o.org_id = l.org_id and o.id = l.operacion_id
           where o.grupo_id = pg_temp.k(20) and o.serie = 'AH'), '2029/1', 'la línea de ahorro guarda la gestión y la semana operativas de hoy');
select is((select count(*)::int from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id where o.grupo_id = pg_temp.k(20) and o.serie = 'AH'), 0,
  'y esa línea no entra al kardex de hojas');
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id where o.grupo_id = pg_temp.k(20) and o.serie = 'AH'), 1, 'el ahorro se contabiliza con su asiento');
select pg_temp.aux();
set local role authenticated;
select is(pg_temp.imp_ah(20), '2029/1 copia=false', 'el recibo de ahorro impreso dice semana 1 de 2029');
reset role;
select pg_temp.adm();
select app.anular_operacion((select h.operacion_id from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v3') and h.gestion = 2029 and h.anulada_por is null), '2029-01-03', 'prueba');
select pg_temp.flush();
select lives_ok($$select public.configurar_gestion_hojas(2029, '2028-12-25')$$, 'se adelanta el inicio de 2029 (sin hojas vivas)');
select is(pg_temp.so('2029-01-03'), '2029/2 2029-01-01', 'con el calendario nuevo el 3-ene-2029 ya es la semana 2');
select pg_temp.aux();
set local role authenticated;
select is(pg_temp.imp_ah(20), '2029/1 copia=true', 'la copia del recibo de ahorro sigue diciendo semana 1 de 2029');
reset role;
select pg_temp.adm();
select lives_ok($$select public.configurar_gestion_hojas(2029, '2029-01-01')$$, 'se vuelve al inicio por defecto de 2029');

-- Diciembre está fuera de plazo para el ahorro (prueba 182); aquí se prueba solo la semana guardada, así que se quita ese límite.
create or replace function app.ahorro_cierre(p_org uuid, p_fecha date) returns date language sql stable set search_path = '' as $$ select null::date $$;
-- Día sin semana: el 27-dic-2028 no es de ninguna gestión, el recibo de ahorro queda en blanco (semana y gestión nulas) antes y después de configurar 2029.
select set_config('test.hoy', '2028-12-27', true);
select pg_temp.aux();
set local role authenticated;
select lives_ok($$select pg_temp.coba(21, pg_temp.v('v3'), '2028-12-18', 10, 100)$$, 'AUX cobra hoja y ahorro el 27-dic-2028 (sin semana)');
reset role;
select is((select l.gestion is null and l.semana is null from app.operacion_linea l join app.operacion o on o.org_id = l.org_id and o.id = l.operacion_id
           where o.grupo_id = pg_temp.k(21) and o.serie = 'AH'), true, 'la línea de ahorro guarda gestión y semana nulas');
select pg_temp.aux();
set local role authenticated;
select is(pg_temp.imp_ah(21), '-/- copia=false', 'el recibo de ahorro sale en blanco');
reset role;
select pg_temp.adm();
select lives_ok($$select public.configurar_gestion_hojas(2029, '2028-12-25')$$, 'se adelanta el inicio de 2029: el 27-dic-2028 pasa a ser semana 1');
select is(pg_temp.so('2028-12-27'), '2029/1 2028-12-25', 'con el calendario nuevo ese día ya tiene semana');
select pg_temp.aux();
set local role authenticated;
select is(pg_temp.imp_ah(21), '-/- copia=true', 'la copia sigue en blanco: no recalcula con el calendario nuevo');
reset role;
select pg_temp.adm();
select lives_ok($$select public.configurar_gestion_hojas(2029, '2029-01-01')$$, 'se vuelve al inicio por defecto de 2029');
select pg_temp.aux();
select is((select count(*)::int || ' ' || count(*) filter (where actual) || ' ' || max(gestion) from public.semanas_vehiculo(pg_temp.v('v2'))), '53 0 2029',
  'semanas_vehiculo en un día sin semana: 53, ninguna actual, termina en 2029');
set local role authenticated;
select lives_ok($$select pg_temp.cob(10, pg_temp.v('v2'), array['2029-01-01']::date[], 90)$$, 'se cobra la semana 1 de 2029 (lunes 1-ene-2029) desde el día sin semana');
select lives_ok($$select pg_temp.cob(11, pg_temp.v('v2'), array['2028-12-18']::date[], 90)$$, 'y la 52 de 2028');
reset role;
select is((select string_agg(h.gestion || '/' || h.semana, ',' order by h.gestion) from app.semana_pagada h where h.vehiculo_id = pg_temp.v('v2')), '2028/52,2029/1', 'quedaron en el kardex');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array['2028-12-25']::date[], null, 90)$$, pg_temp.k(12), pg_temp.v('v3'))),
  '^P0001: la semana del 2028-12-25 aún no se puede cobrar', 'el lunes 25-dic-2028 no es una semana');

select * from finish();
rollback;
