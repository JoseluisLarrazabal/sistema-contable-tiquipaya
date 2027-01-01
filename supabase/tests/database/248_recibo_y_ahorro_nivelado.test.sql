-- CTO, 30-dic: al nivelar semanas se puede nivelar también su ahorro (un segundo depósito, con sus semanas), y el recibo en rollo de un
-- cobro ya no repite las hojas de ruta.
begin;
select plan(73);

insert into auth.users (id, email)
select ('a2480000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, rol || '@test.local'
from unnest(array['adm', 'con', 'aux', 'sec', 'ven']) with ordinality u (rol, n);
insert into app.org (id, nombre) values ('a2480000-0000-0000-0000-0000000000f0', 'Org');
insert into app.usuario_rol (org_id, user_id, rol)
select 'a2480000-0000-0000-0000-0000000000f0', id, upper(split_part(email, '@', 1))::app.rol from auth.users where id::text like 'a2480000-%';

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select coalesce((app.contingencia() ->> 'fecha')::date, date '2027-06-16') $$;
create function pg_temp.como(n int) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a2480000-0000-0000-0000-%s","role":"authenticated"}', lpad(n::text, 12, '0')), true) $$;

select pg_temp.como(1);
select public.abrir_gestion(y) from generate_series(2025, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('a2480000-0000-0000-0000-0000000000f0', 'v0', 'Plan 0', '2025-01-01', 'a2480000-0000-0000-0000-000000000001');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false), ('16', 'Banco', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'a2480000-0000-0000-0000-0000000000f0';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_cuenta_bancaria('BCO', 'Banco', 'Banco ficticio', '1', 'BOB', '16');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_concepto('NIV', 'Hoja atrasada', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.fijar_uso_concepto('nivelacion', 'NIV');
select pg_temp.como(2);
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_tarifa('NIV', '2025-01-01', 90);
select pg_temp.como(1);
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2025-01-01'); -- entrada y devolución
select public.guardar_regla('NIV', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_delegado_cobro(true, true);

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Rojas', '7654321', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), date '2027-06-01') from generate_series(1, 5) n;
insert into ids select 'va', public.registrar_vehiculo('VA', 'hoja_ruta', null, '2000ABC', (select v from ids where k = 'ana'), date '2027-06-01');
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture' from app.vehiculo v cross join generate_series(2020, 2030) g where v.org_id = 'a2480000-0000-0000-0000-0000000000f0';
create temp table junio as select s.gestion, s.semana from app.semanas_cobrables('a2480000-0000-0000-0000-0000000000f0', date '2027-06-16') s where s.lunes = date '2027-06-14';
grant select on junio to authenticated;
create temp table sem as select s.lunes from app.semanas_cobrables('a2480000-0000-0000-0000-0000000000f0', date '2027-06-16') s where s.actual;
grant select on sem to authenticated;


create function pg_temp.g(n int) returns uuid language sql as $$ select ('a2480000-1111-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
-- Tres atrasadas y la actual (la del 14-jun), con los dos ahorros.
create function pg_temp.cobra(p_grupo int, p_veh text, p_actual numeric, p_niv numeric, p_total numeric) returns jsonb language sql as $$
  select public.cobrar_hojas(pg_temp.g(p_grupo), pg_temp.v(p_veh), array[date '2027-05-24', date '2027-05-31', date '2027-06-07', date '2027-06-14'],
    p_actual, p_total, 3, null, null, null, p_niv) $$;
create function pg_temp.op(p_grupo int, p_que text) returns uuid language sql security definer as $$
  select o.id from app.operacion o join app.caja k on k.id = o.caja_id where o.grupo_id = pg_temp.g(p_grupo) and o.revierte_a is null
    and case p_que when 'hoja' then exists (select 1 from app.kardex_hoja h where h.operacion_id = o.id)
      when 'atrasadas' then exists (select 1 from app.kardex_cobro c where c.operacion_id = o.id)
      when 'nivelado' then k.tipo = 'ahorro' and exists (select 1 from app.ahorro_nivelado n where n.operacion_id = o.id)
      else k.tipo = 'ahorro' and not exists (select 1 from app.ahorro_nivelado n where n.operacion_id = o.id) end limit 1 $$;
create function pg_temp.ref(p_id uuid) returns text language sql security definer as $$ select app.recibo_texto(serie, numero) from app.operacion where id = p_id $$;
create function pg_temp.anula(variadic p_ids uuid[]) returns text language sql as $$ select format('select public.anular_recibos(%L::uuid[], ''se cobró mal'')', p_ids) $$;
create function pg_temp.saldo_aho() returns numeric language sql security definer as $$
  select coalesce(sum(m.delta), 0) from app.caja_movimiento m join app.caja k on k.id = m.caja_id where k.org_id = 'a2480000-0000-0000-0000-0000000000f0' and k.codigo = 'AHO' $$;
create function pg_temp.semanas(p_grupo int) returns jsonb language sql security definer as $$
  select n.semanas from app.ahorro_nivelado n join app.operacion o on o.id = n.operacion_id where o.grupo_id = pg_temp.g(p_grupo) and o.revierte_a is null $$;
grant execute on function pg_temp.como(int), pg_temp.g(int), pg_temp.v(text), pg_temp.cobra(int, text, numeric, numeric, numeric), pg_temp.op(int, text), pg_temp.ref(uuid),
  pg_temp.anula(uuid[]), pg_temp.saldo_aho(), pg_temp.semanas(int) to authenticated;
set local role authenticated;
select pg_temp.como(3);

-- ============================================================ el reparto
select throws_ok($$select pg_temp.cobra(1, 'v1', 10, 0, 370)$$, 'P0001', 'el ahorro nivelado debe ser mayor que cero, con hasta 2 decimales', 'cero no es un nivelado');
select throws_ok($$select pg_temp.cobra(1, 'v1', 10, 0.001, 370.001)$$, 'P0001', null, 'ni con tres decimales');
select throws_ok($$select public.cobrar_hojas(pg_temp.g(1), pg_temp.v('v1'), array[date '2027-06-14'], 10, 130, 0, null, null, null, 30)$$,
  'P0001', 'el ahorro nivelado va con semanas atrasadas: este cobro no tiene ninguna', 'sin atrasadas no hay ahorro nivelado');
select throws_like($$select pg_temp.cobra(1, 'v1', 10, 30, 370)$$, '%el total cambió%', 'el total incluye los dos ahorros');

create temp table c1 as select pg_temp.cobra(1, 'v1', 10, 30, 400) as r;
select is((select (r ->> 'total')::numeric from c1), 400::numeric, '270 de atrasadas + 90 de la hoja + 30 nivelado + 10 de la actual');
select results_eq($$select x ->> 'uso', (x ->> 'importe')::numeric, x ? 'nivelado' from c1, jsonb_array_elements(r -> 'recibos') x order by 1, 2$$,
  $$values ('ahorro', 10::numeric, false), ('ahorro', 30, true), ('atrasadas', 270, false), ('hoja', 90, false)$$, 'cuatro recibos y solo uno marcado nivelado');
select is(pg_temp.semanas(1), (select jsonb_agg(jsonb_build_object('gestion', 2027, 'semana', n) order by n) from generate_series(x.semana - 3, x.semana - 1) n), 'sus semanas son las tres atrasadas') from junio x;
select is(pg_temp.saldo_aho(), 40::numeric, 'a la caja de ahorro entran los dos');
reset role;
select is((select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.grupo_id = pg_temp.g(1) and o.serie = 'AH'), 2::bigint, 'cada ahorro con su asiento');
select is((select count(distinct numero) from app.operacion where grupo_id = pg_temp.g(1) and serie = 'AH'), 2::bigint, 'y su número');
set local role authenticated;

-- repetir la clave
select is(pg_temp.cobra(1, 'v1', 10, 30, 400), (select r from c1), 'repetir la clave devuelve lo mismo');
select throws_like($$select pg_temp.cobra(1, 'v1', 30, 10, 400)$$, '%ya se usó con otros datos%', 'con los importes cambiados, no');
select throws_like($$select pg_temp.cobra(1, 'v1', 40, null, 400)$$, '%ya se usó con otros datos%', 'ni todo en uno');
select throws_like($$select pg_temp.cobra(1, 'v1', null, 40, 400)$$, '%ya se usó con otros datos%', 'ni todo nivelado');
reset role;
select is((select count(*) from app.operacion where grupo_id = pg_temp.g(1)), 4::bigint, 'sin duplicar');
set local role authenticated;

-- ============================================================ la web publicada y el cobro sin nivelado siguen igual
create temp table c2 as select public.cobrar_hojas(p_clave => pg_temp.g(2), p_vehiculo => pg_temp.v('v2'), p_lunes => array[date '2027-06-07', date '2027-06-14'],
  p_ahorro => 20, p_total_esperado => 200, p_atrasadas => 1) as r;
select is((select count(*) from c2, jsonb_array_elements(r -> 'recibos') x where x ? 'nivelado'), 0::bigint, 'sin el parámetro nuevo no hay nivelado');
select is(pg_temp.semanas(2), null, 'ni marca guardada');
-- solo nivelado, sin ahorro de la actual, y nivelación sin semana actual
create temp table c3 as select public.cobrar_hojas(pg_temp.g(3), pg_temp.v('v3'), array[date '2027-05-31', date '2027-06-07'], null, 200, 2, null, null, null, 20) as r;
select is((select count(*) from c3, jsonb_array_elements(r -> 'recibos') x where x ->> 'uso' = 'ahorro' and x ? 'nivelado'), 1::bigint, 'nivelación sin semana actual, con su ahorro');

-- ============================================================ impresión
create temp table imp as select public.imprimir_recibos(array[pg_temp.op(1, 'atrasadas'), pg_temp.op(1, 'nivelado'), pg_temp.op(1, 'actual')]) as r;
select results_eq($$select (x ->> 'importe')::numeric, coalesce(jsonb_array_length(x -> 'nivelado'), 0) from imp, jsonb_array_elements(r) x$$,
  $$values (270::numeric, 0), (30, 3), (10, 0)$$, 'imprimir_recibos dice cuál es el nivelado y de qué semanas');
select lives_ok(format('select public.imprimir_recibos(array[%L]::uuid[])', pg_temp.op(1, 'nivelado')), 'se reimprime solo');
select ok(not pg_temp.op(1, 'hoja') = any (public.recibos_de_grupo(pg_temp.g(1), true)), 'el recibo en rollo del cobro no pide la hoja de ruta');
select is(cardinality(public.recibos_de_grupo(pg_temp.g(1), true)), 3, 'sí lo demás');
select is(cardinality(public.recibos_de_grupo(pg_temp.g(1))), 4, 'y la llamada anterior los trae todos');
create temp table c4 as select public.cobrar_hojas(pg_temp.g(4), pg_temp.v('v4'), array[date '2027-06-14'], null, 90) as r;
select throws_ok($$select public.recibos_de_grupo(pg_temp.g(4), true)$$, 'P0002', 'Este cobro no tiene recibo en rollo: imprime la hoja de ruta.', 'solo hoja: nada para el rollo');
select results_eq($$select con_hoja, con_rollo from public.ultimos_cobros(10) where grupo in (pg_temp.g(1), pg_temp.g(4)) order by con_rollo$$,
  $$values (true, false), (true, true)$$, 'últimos cobros lo dice');
reset role;
update app.org set imprimir_hoja_ruta = false where id = 'a2480000-0000-0000-0000-0000000000f0';
set local role authenticated;
select is(cardinality(public.recibos_de_grupo(pg_temp.g(4), true)), 1, 'con la hoja apagada, su recibo va en rollo');
select is((select con_rollo from public.ultimos_cobros(10) where grupo = pg_temp.g(4)), true, 'y se ofrece');
reset role;
update app.org set imprimir_hoja_ruta = true where id = 'a2480000-0000-0000-0000-0000000000f0';

-- ============================================================ anular, con dos ahorros en el cobro
select pg_temp.como(2);
set local role authenticated;
select matches((select string_agg(concepto, '|') from public.recibos_anulables(p_grupo => pg_temp.g(1))), 'Ahorro nivelado', 'la ventana de anular distingue el nivelado');
select lives_ok(pg_temp.anula(pg_temp.op(1, 'atrasadas')), 'la nivelación se anula sola: queda la hoja actual');
select is(pg_temp.saldo_aho(), 80::numeric, 'y el ahorro no se mueve'); -- 40 del cobro 1, 20 del 2 y 20 del 3
select lives_ok(pg_temp.anula(pg_temp.op(1, 'nivelado')), 'solo el ahorro nivelado');
select lives_ok(pg_temp.anula(pg_temp.op(1, 'actual')), 'solo el de la actual');
select lives_ok(pg_temp.anula(pg_temp.op(1, 'hoja')), 'y la hoja');

create temp table c5 as select pg_temp.cobra(5, 'v1', 10, 30, 400) as r;
select throws_like(pg_temp.anula(pg_temp.op(5, 'atrasadas'), pg_temp.op(5, 'hoja')), 'El ahorro va con la hoja: anula también el recibo %', 'las hojas sin sus ahorros, no');
select throws_like(pg_temp.anula(pg_temp.op(5, 'atrasadas'), pg_temp.op(5, 'hoja'), pg_temp.op(5, 'actual')),
  'El ahorro va con la hoja: anula también el recibo ' || pg_temp.ref(pg_temp.op(5, 'nivelado')) || '.', 'ni dejando vivo el nivelado');
select throws_like(pg_temp.anula(pg_temp.op(5, 'atrasadas'), pg_temp.op(5, 'hoja'), pg_temp.op(5, 'nivelado')),
  'El ahorro va con la hoja: anula también el recibo ' || pg_temp.ref(pg_temp.op(5, 'actual')) || '.', 'ni dejando vivo el de la actual');
select lives_ok(pg_temp.anula(pg_temp.op(5, 'atrasadas'), pg_temp.op(5, 'hoja'), pg_temp.op(5, 'nivelado'), pg_temp.op(5, 'actual')), 'todo el cobro junto, sí');

-- ============================================================ pasar a otro vehículo y devolver
create temp table c6 as select pg_temp.cobra(6, 'v1', 10, 30, 400) as r;
create temp table pasado as select public.corregir_ahorro(pg_temp.op(6, 'nivelado'), pg_temp.v('ana'), 'era de otra socia', pg_temp.v('va')) as r;
select ok((select r ->> 'operacion_id' is not null from pasado), 'el nivelado se pasa a otra socia');
select is((select (public.imprimir_recibos(array[(r ->> 'operacion_id')::uuid]) -> 0) ? 'nivelado' from pasado), false, 'y allí es un ahorro sin semanas');
select public.guardar_campana_ahorro('2027-06-10', '2027-06-20', 'Comunicado 1');
select lives_ok($$select public.registrar_devolucion_ahorro('dev-248', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 30, 'moneda', 'BOB', 'tipo', 'ordinaria'))$$, 'y se devuelve');

-- ============================================================ con el recibo del talonario
select lives_ok($$select public.registrar_contingencia('2027-06-15', 'a2480000-0000-0000-0000-000000000002', '248', 'cobrar_hojas',
  jsonb_build_object('p_clave', pg_temp.g(7), 'p_vehiculo', pg_temp.v('v2'), 'p_lunes', jsonb_build_array('2027-05-31', '2027-06-21'), 'p_ahorro', 10, 'p_ahorro_nivelado', 15,
    'p_total_esperado', 205, 'p_atrasadas', 1))$$, 'el talonario pasa el ahorro nivelado');
select is(jsonb_array_length(pg_temp.semanas(7)), 1, 'con su semana');

-- ============================================================ qué semanas tienen ya ahorro: no se propone dos veces
select pg_temp.como(3);
create temp table c8 as select pg_temp.cobra(8, 'v5', 10, 30, 400) as r;
reset role;
create function pg_temp.con_ahorro(p_veh text) returns text language sql security definer as $$
  select coalesce(string_agg((semana - (select semana from junio))::text, ',' order by gestion, semana), '')
  from app.semanas_con_ahorro('a2480000-0000-0000-0000-0000000000f0', pg_temp.v(p_veh), pg_temp.v('juan')) $$;
grant execute on function pg_temp.con_ahorro(text) to authenticated;
set local role authenticated;
select is(pg_temp.con_ahorro('v5'), '-3,-2,-1,0', 'las tres niveladas y la actual');
select pg_temp.como(2);
select lives_ok(pg_temp.anula(pg_temp.op(8, 'atrasadas')), 'se anula la nivelación y queda vivo su ahorro');
select is((select jsonb_array_length(public.cobro_vehiculo(pg_temp.v('v5')) -> 'habitual' -> 'con_ahorro')), 4, 'Cobrar las recibe: no las vuelve a proponer');
select lives_ok(pg_temp.anula(pg_temp.op(8, 'nivelado')), 'se anula el ahorro nivelado');
select is(pg_temp.con_ahorro('v5'), '0', 'queda solo la actual');
reset role;
select ok(not has_function_privilege('authenticated', 'app.semanas_con_ahorro(uuid,uuid,uuid)', 'execute'), 'la ayuda no se llama desde la web');
set local role authenticated;

-- ============================================================ nadie lo escribe por fuera
select throws_ok($$select * from app.ahorro_nivelado$$, '42501', null, 'la marca no se lee desde la web');
reset role;
select throws_like($$delete from app.ahorro_nivelado$$, '%inmutable%', 'ni se borra');
select ok(not has_function_privilege('authenticated', 'app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text,numeric)', 'execute'), 'app.cobrar no se llama desde la web');

-- ============================================================ desde qué semana ahorra (31-dic, puntos 14 y 15) y la marca DH (punto 12)
reset role;
select pg_temp.como(1);
create function pg_temp.desde(p_veh text, p_persona text default 'juan') returns text language sql as $$
  select concat_ws('/', d ->> 'gestion', (d ->> 'semana')::int - (select semana from junio))
  from (select app.ahorra_desde('a2480000-0000-0000-0000-0000000000f0', pg_temp.v(p_veh), pg_temp.v(p_persona)) as d) x $$;
select is(pg_temp.desde('v3'), '2027/-2', 'solo nivelado: desde la primera semana que niveló');
select is(pg_temp.desde('v2'), '2027/-2', 'con varios cobros, la semana más antigua');
select is(pg_temp.desde('v4'), '', 'solo compró hojas: no ahorra');
select lives_ok($$select public.registrar_ahorro('sin-hoja', jsonb_build_object('persona_id', pg_temp.v('juan'), 'vehiculo_id', pg_temp.v('v4'), 'importe', 10, 'moneda', 'BOB'))$$, 'ahorro sin hoja');
select is(pg_temp.desde('v4'), '2027/0', 'sin hoja ni semanas niveladas: la semana de su fecha');
select is(pg_temp.desde('va', 'ana'), '', 'devuelto todo: ya no ahorra desde ninguna');
select lives_ok($$select public.registrar_ahorro('de-nuevo', jsonb_build_object('persona_id', pg_temp.v('ana'), 'vehiculo_id', pg_temp.v('va'), 'importe', 10, 'moneda', 'BOB'))$$, 'vuelve a ahorrar');
select is(pg_temp.desde('va', 'ana'), '2027/0', 'y cuenta de nuevo');
select is((select semana - (select semana from junio) from public.ahorro_desde(p_vehiculo => pg_temp.v('v2'))), -2, 'las fichas leen lo mismo');
select is((select (public.cobro_vehiculo(pg_temp.v('v2')) #>> '{habitual,primera,semana}')::int - semana from junio), -2, 'Cobrar también');
update app.vehiculo set es_doble = true where id = pg_temp.v('v2');
select is((select string_agg(concat_ws(' ', x ->> 'dh', (x -> 'ahorra_desde' ->> 'semana')::int - (select semana from junio)), '; ' order by x ->> 'serie')
  from jsonb_array_elements(public.imprimir_recibos(array[pg_temp.op(2, 'actual'), pg_temp.op(2, 'hoja')])) x), 'true 0; true', -- como estaba al cobrar: el cobro del talonario (dos semanas antes) vino después
  'el recibo del ahorro lo dice; la hoja trae la marca DH');
select is((public.imprimir_recibos(array[pg_temp.op(8, 'actual')]) -> 0 ->> 'dh'), 'false', 'sin doble herramienta no hay marca');


-- ============================================================ desde qué semana ahorra: atrasadas, corrección, reimpresión y dos gestiones
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, nullif(current_setting('test.hoy', true), '')::date, date '2027-06-16') $$;
create function pg_temp.ahorra(p_clave text, p_veh text, p_persona text default 'juan', p_mas jsonb default '{}') returns jsonb language sql as $$
  select public.registrar_ahorro(p_clave, jsonb_build_object('persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh), 'importe', 10, 'moneda', 'BOB') || p_mas) $$;
create function pg_temp.deposito(p_veh text) returns uuid language sql security definer as $$
  select id from app.operacion where vehiculo_id = pg_temp.v(p_veh) and serie = 'AH' and sentido = 'entrada' and revierte_a is null order by seq limit 1 $$;
select pg_temp.como(1);
insert into ids select 'rita', public.guardar_persona(null, 'S-003', 'Rita Soto', '2345678', 'natural');
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), 'hoja_ruta', null, x.placa, pg_temp.v(x.dueno), date '2027-06-01')
from (values ('vt', '3001ABC', 'juan'), ('vu', '3002ABC', 'juan'), ('vw', '3003ABC', 'juan'), ('vr', '3004ABC', 'rita'), ('vg', '3005ABC', 'juan')) x (k, placa, dueno);
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture' from app.vehiculo v cross join generate_series(2020, 2030) g where v.id in (select i.v from ids i where i.k in ('vt', 'vu', 'vw', 'vr', 'vg'));
select public.cobrar_hojas(pg_temp.g(20), pg_temp.v('vt'), array[date '2027-05-24', date '2027-05-31', date '2027-06-07'], 10, 280, 3);
select is(pg_temp.desde('vt'), '2027/-3', 'un cobro de solo atrasadas: ahorra desde la primera de ellas');

select pg_temp.ahorra('i3', 'vu');
select set_config('test.hoy', '2027-07-07', true);
select pg_temp.como(2);
select public.corregir_ahorro(pg_temp.deposito('vu'), pg_temp.v('juan'), 'era del otro vehículo', pg_temp.v('vw'));
select is(pg_temp.desde('vw'), '2027/0', 'corregido: la semana del depósito, no la de la corrección');

select set_config('test.hoy', '2027-06-16', true);
select pg_temp.como(1);
select pg_temp.ahorra('i4', 'vr', 'rita');
select public.registrar_devolucion_ahorro('i4-dev', jsonb_build_object('persona_id', pg_temp.v('rita'), 'importe', 10, 'moneda', 'BOB', 'tipo', 'ordinaria'));
select is(pg_temp.desde('vr', 'rita'), '', 'devuelto: hoy no ahorra');
select is((public.imprimir_recibos(array[pg_temp.deposito('vr')]) -> 0 #>> '{ahorra_desde,semana}')::int - (select semana from junio), 0,
  'el recibo reimpreso dice lo mismo que el original');

select set_config('test.hoy', '2027-12-08', true); -- semana 50
select pg_temp.como(1);
select public.abrir_gestion(2028);
select pg_temp.como(2);
select pg_temp.ahorra('i1a', 'vg', 'juan', '{"motivo": "fuera de plazo de prueba"}');
select set_config('test.hoy', '2028-01-05', true); -- semana 2 de 2028
select pg_temp.ahorra('i1b', 'vg');
select is((select d ->> 'gestion' || '/' || (d ->> 'semana') from (select app.ahorra_desde('a2480000-0000-0000-0000-0000000000f0', pg_temp.v('vg'), pg_temp.v('juan')) d) x),
  '2027/50', 'en dos gestiones manda la gestión, no el número de semana');


-- ============================================================ el botón del asiento: la hoja de ruta como hoja, y a cada rol lo suyo
select set_config('test.hoy', '2027-06-16', true);
create function pg_temp.imprime(p uuid, p_que text) returns boolean language plpgsql as $$
begin
  if p_que = 'hoja' then perform public.imprimir_hojas(array[p]); else perform public.imprimir_recibos(array[p]); end if;
  return true;
exception when others then return false;
end $$;
-- Con la hoja encendida, una hoja de ruta anulada no ofrece nada (ni hoja ni rollo).
create function pg_temp.difiere() returns setof text language plpgsql as $$
declare n int; o app.operacion; q text;
begin
  foreach n in array array[1, 2, 5] loop
    perform pg_temp.como(n);
    for o in select * from app.operacion where org_id = 'a2480000-0000-0000-0000-0000000000f0' loop
      q := app.recibo_del_asiento(o.org_id, o.id);
      if (q is not null and not pg_temp.imprime(o.id, q))
         or (q is null and pg_temp.imprime(o.id, 'recibo') and not (o.serie = 'HR' and exists (select 1 from app.operacion r where r.revierte_a = o.id))) then
        return next concat_ws(' ', n, o.serie, o.numero, q);
      end if;
    end loop;
  end loop;
end $$;
create function pg_temp.boton(p_op uuid) returns jsonb language sql as $$
  select public.asiento_ficha(a.id) -> 'recibo' from app.asiento a where a.operacion_id = p_op $$;
select is_empty('select pg_temp.difiere()', 'el botón del asiento = lo que cada rol puede imprimir, hojas incluidas');
select pg_temp.como(5);
select is(pg_temp.boton(pg_temp.op(2, 'hoja')) ->> 'hoja', 'true', 'el asiento de una hoja de ruta imprime la hoja');
update app.org set imprimir_hoja_ruta = false where id = 'a2480000-0000-0000-0000-0000000000f0';
select is(pg_temp.boton(pg_temp.op(2, 'hoja')) - 'operacion_id' - 'texto', '{"egreso": false}'::jsonb, 'con la hoja apagada, el recibo en rollo');
update app.org set imprimir_hoja_ruta = true where id = 'a2480000-0000-0000-0000-0000000000f0';
select ok(pg_temp.boton(pg_temp.op(2, 'actual')) is not null, 'Venta con el ahorro delegado lo imprime');
select pg_temp.como(1);
select public.guardar_delegado_cobro(true, false);
select pg_temp.como(5);
select is(pg_temp.boton(pg_temp.op(2, 'actual')), null, 'sin la delegación, no se le ofrece');

select * from finish();
rollback;
