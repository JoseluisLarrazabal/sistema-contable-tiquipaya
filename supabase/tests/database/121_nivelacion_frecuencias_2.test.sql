-- KAR-03, AUX-02 (docs/plan-nivelacion-frecuencias-2.md): todas las gestiones, un recibo por varias semanas y la misma regla para todas las
-- modalidades. Gestión 2027: la semana 1 empieza el lunes 28-dic-2026; el 1-jun-2027 es la semana 23.
begin;
select plan(172);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-06-01', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'sinrol-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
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
create function pg_temp.sinrol() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
select pg_temp.adm();
select public.abrir_gestion(2022), public.abrir_gestion(2023), public.abrir_gestion(2024), public.abrir_gestion(2025), public.abrir_gestion(2026), public.abrir_gestion(2027), public.abrir_gestion(2028), public.abrir_gestion(2029);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie('HR', 'HR', 0), public.configurar_serie('NV', 'NV', 0), public.configurar_serie('FR', 'FR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRVOL', 'Frecuencia de volquetas', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_tarifa('NIVEL', '2025-01-01', 90);
select public.guardar_tarifa('FRVOL', '2025-01-01', 60);
select public.guardar_tarifa('FRSEM', '2025-01-01', 50);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIVEL', 'FRSEM', 'FRVOL']) c;
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
select public.fijar_uso_concepto('frecuencia_volqueta', 'FRVOL');
-- Lunes de la semana n de la gestión g.
create function pg_temp.lun(n int, g int default 2027) returns date language sql as $$ select app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', g, n) $$;
create function pg_temp.precio(p_veh text) returns numeric language sql security definer as $$
  select app.precio_uso('aaaaaaaa-0000-0000-0000-000000000001', app.cobra_modalidad(x.modalidad), current_setting('test.hoy')::date) from app.vehiculo x where x.id = pg_temp.v(p_veh) $$;
-- Vende las semanas pedidas de una gestión con lo que corresponde al vehículo (hoja o frecuencia).
create function pg_temp.vender(p_k int, p_veh text, p_sem int[], p_g int default 2027) returns jsonb language plpgsql as $$
declare v_l date[]; v jsonb;
begin
  select array_agg(pg_temp.lun(n, p_g) order by ord) into v_l from unnest(p_sem) with ordinality x (n, ord);
  if (select x.modalidad from app.vehiculo x where x.id = pg_temp.v(p_veh)) in ('hoja_ruta', 'camioneta') then
    v := public.cobrar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), v_l, null, pg_temp.precio(p_veh) * cardinality(v_l));
  else
    v := public.cobrar_frecuencias(pg_temp.k(p_k), pg_temp.v(p_veh), v_l, pg_temp.precio(p_veh) * cardinality(v_l));
  end if;
  perform pg_temp.flush();
  return v;
end $$;
create function pg_temp.niv(p_k int, p_veh text, p_g int, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.nivelar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), p_g, p_total); perform pg_temp.flush(); return v; end $$;
create function pg_temp.anular(p_k int) returns void language plpgsql as $$
begin
  perform app.anular_operacion((select o.id from app.operacion o where o.grupo_id = pg_temp.k(p_k) and o.revierte_a is null), current_setting('test.hoy')::date, 'prueba');
  perform pg_temp.flush();
end $$;
create function pg_temp.f(p_veh text, p_g int) returns text language sql as $$
  select estado || ':' || faltante || ':' || base || ':' || nivelado from app.faltante_hojas('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v(p_veh), p_g) $$;
create function pg_temp.canaston(p_veh text, p_g int) returns text language sql as $$
  select concat_ws(' ', e ->> 'estado', 'faltan=' || (e ->> 'faltante'), 'bs=' || (e ->> 'monto'), 'tarde=' || nullif(e ->> 'niveladas_tarde', '0'))
  from jsonb_array_elements(public.elegibilidad_canaston(p_g) -> 'vehiculos') e where e ->> 'vehiculo_id' = pg_temp.v(p_veh)::text $$;
grant execute on all functions in schema pg_temp to authenticated;

insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Nora Vargas', '1234567', 'natural');
-- Las tres modalidades con la misma batería: 48, 47, 0 semanas y sin datos de 2026. Placa desde 2020.
create temp table mods (m text, modalidad text, n int, precio int);
grant select on mods to authenticated;
insert into mods values ('h', 'hoja_ruta', 1, 90), ('r', 'radio_movil', 2, 50), ('v', 'volqueta', 3, 60);
insert into ids select m || c.c, public.registrar_vehiculo(upper(m || c.c), modalidad, null, (1000 + n * 100 + c.i)::text || 'ABC', (select v from ids where k = 'juan'), date '2020-01-01')
from mods cross join (values ('48', 1), ('47', 2), ('0', 3), ('sin', 4)) c (c, i);
-- Otros casos.
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), x.modalidad, null, x.placa, (select v from ids where k = 'juan'), date '2020-01-01')
from (values ('tres', 'hoja_ruta', '5001DDD'), ('tresr', 'radio_movil', '5002DDD'), ('hueco', 'volqueta', '5003DDD'), ('uno', 'radio_movil', '5004DDD'),
             ('largo', 'volqueta', '5005DDD'), ('tarde', 'radio_movil', '5006DDD'), ('cambia', 'hoja_ruta', '5007DDD'), ('viejo', 'camioneta', '5008DDD')) x (k, modalidad, placa);
-- Registrados en 2026: de las gestiones anteriores solo cuenta lo que Contabilidad cargue. Los «sin», cargados tarde: sin datos de 2026.
update app.vehiculo set created_at = '2026-01-15' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo not like '%SIN';
update app.vehiculo set created_at = '2028-02-01' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo like '%SIN';
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v(m || '48'), 2026, 48, false, null), public.guardar_hojas_previas(pg_temp.v(m || '47'), 2026, 47, false, null) from mods;
select public.guardar_hojas_previas(pg_temp.v(x), 2026, 48, false, null) from unnest(array['uno', 'largo', 'tarde', 'cambia']) x;
select pg_temp.adm();

-- ============================================================ la misma regla en las tres modalidades
select is(pg_temp.f(m || '48', 2026) || ' ' || pg_temp.f(m || '47', 2026) || ' ' || pg_temp.f(m || '0', 2026) || ' ' || pg_temp.f(m || 'sin', 2026),
  'al_dia:0:48:0 falta:1:47:0 falta:52:0:0 sin_datos:0:0:0', modalidad || ': 48 al día, 47 falta 1, 0 faltan 52, sin datos') from mods order by n;
select is(pg_temp.canaston(m || '48', 2026), 'elegible', modalidad || ': 48 en 2026, elegible') from mods order by n;
select is(pg_temp.canaston(m || '47', 2026), 'no_elegible faltan=1 bs=' || precio || '.00', modalidad || ': 47, no elegible') from mods order by n;
select is(pg_temp.canaston(m || '0', 2026), 'no_elegible faltan=52 bs=' || (52 * precio) || '.00', modalidad || ': 0, faltan las 52') from mods order by n;
select is(pg_temp.canaston(m || 'sin', 2026), 'sin_datos', modalidad || ': sin datos') from mods order by n;
select lives_ok(format($$select pg_temp.vender(%s, %L, '{1}')$$, 10 * n, m || '48'), modalidad || ': con 48 compra la semana 1') from mods order by n;
select matches(pg_temp.err(format($$select pg_temp.vender(%s, %L, '{1}')$$, 10 * n + 1, m || '47')),
  '^P0001: al vehículo ....ABC le faltan 1 ' || case when m = 'h' then 'hojas' else 'semanas' end || ' de la gestión 2026: primero hay que nivelar', modalidad || ': con 47 se bloquea') from mods order by n;
select matches(pg_temp.err(format($$select pg_temp.vender(%s, %L, '{1}')$$, 10 * n + 2, m || '0')), '^P0001: al vehículo ....ABC le faltan 52 ', modalidad || ': con 0 le faltan las 52') from mods order by n;
select matches(pg_temp.err(format($$select pg_temp.vender(%s, %L, '{1}')$$, 10 * n + 3, m || 'sin')),
  '^P0001: falta cargar cuántas ' || case when m = 'h' then 'hojas compró' else 'semanas pagó' end || ' el vehículo ....ABC en 2026', modalidad || ': sin datos, pide cargarlos') from mods order by n;
select is(pg_temp.canaston(m || '48', 2027), 'no_elegible faltan=47 bs=' || (47 * precio) || '.00', modalidad || ': en la gestión en curso cuenta lo pagado, a su tarifa') from mods order by n;
-- Nivelar con el concepto y la tarifa de su modalidad.
select is((select concat_ws(' ', r ->> 'uso', r ->> 'unidad', r ->> 'cantidad', r ->> 'importe', r ->> 'serie') from jsonb_array_elements(pg_temp.niv(10 * n + 4, m || '47', 2026, precio) -> 'recibos') r),
  'nivelacion ' || case when m = 'h' then 'hojas 1 90.00 NV' else 'semanas 1 ' || precio || '.00 FR' end, modalidad || ': nivela 1') from mods order by n;
select is((select concat_ws(' ', c.uso, x.tipo, x.semana is null) from app.operacion o
    join app.operacion_linea l on l.operacion_id = o.id join app.concepto c on c.id = l.concepto_id join app.kardex_cobro x on x.operacion_id = o.id
    where o.grupo_id = pg_temp.k(10 * q.n + 4)),
  concat_ws(' ', u, u, 't'), modalidad || ': con su concepto, sin semana')
from (select m.*, case m.m when 'h' then 'nivelacion' when 'r' then 'frecuencia_semanal' else 'frecuencia_volqueta' end as u from mods m) q order by n;
select lives_ok(format($$select pg_temp.vender(%s, %L, '{1}')$$, 10 * n + 5, m || '47'), modalidad || ': nivelado, ya compra 2027') from mods order by n;
select lives_ok(format($$select pg_temp.niv(%s, %L, 2026, %s)$$, 10 * n + 6, m || '0', 52 * precio), modalidad || ': con 0 nivela las 52') from mods order by n;
select is(pg_temp.canaston(m || '0', 2026), 'no_elegible faltan=52 bs=' || (52 * precio) || '.00 tarde=52', modalidad || ': nivelar después del último sábado de la semana 52 no da Canastón') from mods order by n;

-- ============================================================ varias gestiones: tres deudas, de la más antigua a la más nueva
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v(x), g, h, false, null) from unnest(array['tres', 'tresr']) x cross join (values (2024, 26), (2025, 40), (2026, 0)) p (g, h);
select pg_temp.aux();
select is(public.cobro_vehiculo(pg_temp.v('tres')) -> 'nivelacion' -> 'pendientes',
  '[{"gestion": 2024, "faltante": 22, "total": 1980.00}, {"gestion": 2025, "faltante": 8, "total": 720.00}, {"gestion": 2026, "faltante": 52, "total": 4680.00}]'::jsonb, 'cobro_vehiculo lista las tres deudas con su importe (26, 40 y 0)');
select is((select concat_ws(' ', n ->> 'gestion', n ->> 'faltante', n ->> 'total', n ->> 'total_pendiente', n ->> 'bloquea_desde') from (select public.cobro_vehiculo(pg_temp.v('tres')) -> 'nivelacion' as n) x),
  '2024 22 1980.00 7380.00 2027', 'toca la más antigua; total y gestión bloqueada');
select matches(pg_temp.err($$select pg_temp.vender(100, 'tres', '{1}')$$), '^P0001: al vehículo 5001DDD le faltan 22 hojas de la gestión 2024', 'la venta nombra la más antigua');
select matches(pg_temp.err($$select pg_temp.niv(101, 'tres', 2025, 720)$$), '^P0001: primero hay que nivelar la gestión 2024 del vehículo 5001DDD', 'saltarse la más antigua se rechaza');
select matches(pg_temp.err($$select pg_temp.niv(101, 'tres', 2026, 4680)$$), '^P0001: primero hay que nivelar la gestión 2024', 'también desde la más nueva');
select lives_ok($$select pg_temp.niv(102, 'tres', 2024, 1980)$$, 'nivela 2024');
select matches(pg_temp.err($$select pg_temp.vender(100, 'tres', '{1}')$$), '^P0001: al vehículo 5001DDD le faltan 8 hojas de la gestión 2025', 'queda 2025');
select lives_ok($$select pg_temp.niv(103, 'tres', 2025, 720)$$, 'nivela 2025');
select matches(pg_temp.err($$select pg_temp.vender(100, 'tres', '{1}')$$), '^P0001: al vehículo 5001DDD le faltan 52 hojas de la gestión 2026', 'queda 2026');
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.anular(102)$$), '^P0001: no se puede anular: la nivelación de la gestión 2025 se cobró después', 'no se anula 2024 con la de 2025 viva');
select pg_temp.aux();
select lives_ok($$select pg_temp.niv(104, 'tres', 2026, 4680)$$, 'nivela 2026');
select lives_ok($$select pg_temp.vender(100, 'tres', array(select generate_series(1, 22)))$$, 'con las tres al día, compra (2026 en 0: con las semanas de 2027 ya transcurridas)');
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.anular(104)$$), '^P0001: no se puede anular: a la gestión 2026 del vehículo le faltarían 52 hojas y ya compró hojas de la gestión 2027', 'con semanas de 2027 no se anula la de 2026');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2022, 52, false, null)$$, pg_temp.v('tres'))), '^P0001: el vehículo 5001DDD ya compró hojas de la gestión 2027: las hojas previas de 2022', 'ni se cargan previas antiguas con semanas posteriores');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2025, 41, false, null)$$, pg_temp.v('tres'))), '^P0001: el vehículo 5001DDD ya compró hojas de la gestión 2027', 'ni se corrige una intermedia');
-- El radiomóvil, igual.
select pg_temp.aux();
select lives_ok($$select pg_temp.niv(110, 'tresr', 2024, 1100), pg_temp.niv(111, 'tresr', 2025, 400), pg_temp.niv(112, 'tresr', 2026, 2600)$$, 'radiomóvil: nivela las tres en orden');
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.anular(111)$$), '^P0001: no se puede anular: la nivelación de la gestión 2026 se cobró después', 'radiomóvil: se anula al revés del cobro');
select lives_ok($$select pg_temp.anular(112), pg_temp.anular(111), pg_temp.anular(110)$$, 'y en orden inverso sí');
select is(pg_temp.f('tresr', 2024) || ' ' || pg_temp.f('tresr', 2026), 'falta:22:26:0 falta:52:0:0', 'vuelven a faltar');

-- Hueco sin datos en el medio: 2025 no se inventa; 2024 cargada sí bloquea.
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('hueco'), g, h, false, null) from (values (2024, 40), (2026, 48)) p (g, h);
select is(public.cobro_vehiculo(pg_temp.v('hueco')) -> 'nivelacion' -> 'pendientes', '[{"gestion": 2024, "faltante": 8, "total": 480.00}]'::jsonb, 'volqueta con 2025 sin datos: solo se le cobra 2024');
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.vender(120, 'hueco', '{1}')$$), '^P0001: al vehículo 5003DDD le faltan 8 semanas de la gestión 2024', 'la antigua con datos bloquea');
select lives_ok($$select pg_temp.niv(121, 'hueco', 2024, 480)$$, 'la nivela');
select lives_ok($$select pg_temp.vender(120, 'hueco', '{1}')$$, 'y compra: el hueco sin datos no bloquea');
-- La anterior sin datos sigue bloqueando aunque lo más antiguo se deba.
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('viejo'), 2024, 40, false, null);
update app.vehiculo set created_at = '2028-02-01' where id = pg_temp.v('viejo');
select is((select concat_ws(' ', n ->> 'gestion', n ->> 'estado', n ->> 'sin_datos_de') from (select public.cobro_vehiculo(pg_temp.v('viejo')) -> 'nivelacion' as n) x), '2024 falta 2026', 'dice lo que se cobra y lo que falta cargar');
select pg_temp.aux();
select lives_ok($$select pg_temp.niv(130, 'viejo', 2024, 720)$$, 'lo antiguo se puede nivelar');
select matches(pg_temp.err($$select pg_temp.vender(131, 'viejo', '{1}')$$), '^P0001: falta cargar cuántas hojas compró el vehículo 5008DDD en 2026', 'pero la anterior sigue siendo obligatoria');

-- ============================================================ un recibo por varias semanas
select is((select concat_ws(' ', r ->> 'uso', r ->> 'cantidad', r ->> 'importe', r ->> 'semana', jsonb_array_length(r -> 'semanas')) from jsonb_array_elements(pg_temp.vender(200, 'uno', '{1}') -> 'recibos') r),
  'frecuencia_semanal 1 50.00 1 1', 'una semana: con su semana en la línea');
select is((select concat_ws(' ', count(*), min(r ->> 'cantidad'), min(r ->> 'importe'), min((r -> 'semanas')::text)) from jsonb_array_elements(pg_temp.vender(201, 'uno', '{5,3,4,2}') -> 'recibos') r),
  '1 4 200.00 [{"semana": 2, "gestion": 2027}, {"semana": 3, "gestion": 2027}, {"semana": 4, "gestion": 2027}, {"semana": 5, "gestion": 2027}]', 'cuatro semanas: un recibo, cantidad 4, Bs 200, con sus semanas');
select is((select concat_ws(' ', count(*), count(distinct operacion_id), sum(cantidad)) from app.kardex_cobro where vehiculo_id = pg_temp.v('uno') and semana between 2 and 5), '4 1 4', 'una fila de kardex por semana');
select is((select concat_ws(' ', count(*), min(l.cantidad)::int, coalesce(min(l.semana)::text, '-'), coalesce(min(l.gestion)::text, '-')) from app.operacion_linea l join app.operacion o on o.id = l.operacion_id where o.grupo_id = pg_temp.k(201)),
  '1 4 - -', 'la línea lleva la cantidad, sin semana ni gestión');
select is(current_setting('app.frecuencia_semanas', true), '', 'el ajuste con las semanas se consume');
select is(pg_temp.vender(201, 'uno', '{2,4,3,5}') -> 'recibos' -> 0 ->> 'operacion_id', (select id::text from app.operacion where grupo_id = pg_temp.k(201)), 'reintento con la misma clave y otro orden: el mismo recibo');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(201)), 1, 'sin duplicar');
select matches(pg_temp.err($$select pg_temp.vender(201, 'uno', '{2,3,4,6}')$$), '^P0001: la clave .* ya se usó con otros datos', 'la misma clave con otras semanas');
select matches(pg_temp.err($$select pg_temp.vender(202, 'uno', '{6,7,4}')$$), '^P0001: la frecuencia de la semana 4 de 2027 ya está pagada \(FR ', 'una semana ya pagada rechaza todo el cobro');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('uno') and semana in (6, 7)), 0, 'sin dejar nada a medias');
set local role authenticated;
select is((select concat_ws(' ', r ->> 'frecuencia', r ->> 'cantidad', r ->> 'precio', r ->> 'importe', jsonb_array_length(r -> 'semanas'), r ->> 'semana_cobro', r ->> 'gestion_cobro', r ->> 'semana')
  from jsonb_array_elements(public.imprimir_recibos(public.recibos_de_grupo(pg_temp.k(201)))) r), 'frecuencia_semanal 4.0000 50.00 200.00 4 23 2027', 'el recibo impreso: cantidad, precio, semanas y la semana del día del cobro');
reset role;
select pg_temp.adm();
select ok((select concepto like '% · semanas 2, 3, 4, 5 de 2027' from public.recibos_anulables(null, pg_temp.k(201))), 'la anulación dice qué semanas libera');
select is((select concat_ws(' ', s -> 'compra' ->> 'cantidad', s -> 'compra' ->> 'importe', s ->> 'estado') from (select public.kardex_vehiculo(pg_temp.v('uno'), 2027) -> 'semanas' -> 2 as s) x), '1 50.00 comprada', 'el kardex da a cada semana su parte');
select lives_ok($$select pg_temp.anular(201)$$, 'se anula el recibo');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('uno') and anulada_por is null), 1, 'libera las cuatro');
select pg_temp.aux();
select lives_ok($$select pg_temp.vender(203, 'uno', '{2,3,4,5}')$$, 'y se vuelven a cobrar');
-- La unicidad por semana la pone la base, aunque falle el control de app.cobrar: se prueba sin la guardia (el archivo termina en rollback).
reset role;
alter table app.kardex_cobro disable trigger kardex_escritura;
select throws_ok(format($$insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
  select c.org_id, %L, c.vehiculo_id, c.tipo, c.gestion, c.semana, 1 from app.kardex_cobro c where c.vehiculo_id = %L and c.semana = 2 and c.anulada_por is null$$,
  (select id from app.operacion where grupo_id = pg_temp.k(200)), pg_temp.v('uno')), '23505', null, 'la misma semana viva no puede estar en dos recibos');
alter table app.kardex_cobro enable trigger kardex_escritura;
-- La línea de varias semanas solo la puede armar app.cobrar.
select pg_temp.adm();
select matches(pg_temp.err(format($$select app.registrar_operacion(jsonb_build_object('idempotency_key', 'x-1', 'sentido', 'entrada', 'caja', 'ING', 'persona_id', %L, 'vehiculo_id', %L,
  'lineas', '[{"concepto":"FRSEM","cantidad":4}]'::jsonb), false), pg_temp.flush()$$, pg_temp.v('juan'), pg_temp.v('uno'))), 'una semana por unidad cobrada', 'cantidad sin semanas: el kardex la rechaza');

-- ============================================================ 53 semanas y cruce de gestión (semana 52: hasta la 1 de 2028)
select set_config('test.hoy', '2027-12-22', true);
select pg_temp.aux();
create function pg_temp.todas(p_k int, p_veh text) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_frecuencias(pg_temp.k(p_k), pg_temp.v(p_veh), (select array_agg(pg_temp.lun(n)) from generate_series(1, 52) n) || pg_temp.lun(1, 2028), 53 * pg_temp.precio(p_veh));
  perform pg_temp.flush();
  return v;
end $$;
grant execute on function pg_temp.todas(int, text) to authenticated;
select is((select concat_ws(' ', count(*), min(r ->> 'cantidad'), min(r ->> 'importe'), min(jsonb_array_length(r -> 'semanas'))) from jsonb_array_elements(pg_temp.todas(300, 'largo') -> 'recibos') r),
  '1 53 3180.00 53', '53 semanas en un recibo');
select pg_temp.adm();
select ok((select concepto like '% de 2027; 1 de 2028' from public.recibos_anulables(null, pg_temp.k(300))), 'cruza de gestión: cada grupo con la suya');
select is(public.kardex_vehiculo(pg_temp.v('largo'), 2027) -> 'resumen' ->> 'compradas', '52', 'las 52 de 2027');
select is(pg_temp.canaston('largo', 2027), 'elegible', 'quien paga el año junto queda elegible');
select lives_ok($$select pg_temp.anular(300)$$, 'anular libera las 53');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('largo') and anulada_por is null), 0, 'ninguna queda');

-- ============================================================ Canastón: nivelación tardía, con y sin fecha límite
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('tarde'), 2027, 47, false, null);
select set_config('test.hoy', '2027-12-27', true); -- lunes de la semana 1 de 2028
select pg_temp.aux();
select lives_ok($$select pg_temp.niv(400, 'tarde', 2027, 50)$$, 'nivela 2027 después de que terminó');
select lives_ok($$select pg_temp.vender(401, 'tarde', '{1}', 2028)$$, 'la venta queda libre');
select pg_temp.adm();
select is(public.elegibilidad_canaston(2027) ->> 'limite', '2027-12-25', 'sin fecha configurada: el último sábado de la semana 52');
select is(pg_temp.canaston('tarde', 2027), 'no_elegible faltan=1 bs=50.00 tarde=1', 'pero no tiene Canastón');
update app.parametro_gestion set fecha_limite_regularizacion = '2027-12-31' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
  and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2027);
select is(pg_temp.canaston('tarde', 2027), 'elegible', 'con una fecha límite posterior, cuenta');
select is(public.kardex_vehiculo(pg_temp.v('tarde'), 2027) -> 'nivelacion' ->> 'faltante', '0', 'y el kardex dice lo mismo');

-- ============================================================ cambio de modalidad a mitad de gestión: las semanas pagadas cuentan todas
select set_config('test.hoy', '2027-06-01', true);
select pg_temp.aux();
select lives_ok($$select pg_temp.vender(500, 'cambia', '{1,2,3}')$$, 'compra 3 hojas');
select pg_temp.adm();
select public.guardar_vehiculo(pg_temp.v('cambia'), null, null, 'radio_movil');
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.vender(501, 'cambia', '{3,4}')$$), '^P0001: la frecuencia de la semana 3 de 2027 ya está pagada \(HR ', 'ya radiomóvil: no paga dos veces la misma semana');
select lives_ok($$select pg_temp.vender(502, 'cambia', '{4,5}')$$, 'paga 2 frecuencias');
select is(pg_temp.f('cambia', 2027), 'falta:43:5:0', '3 hojas y 2 frecuencias: 5 semanas');
select pg_temp.adm();
select public.guardar_vehiculo(pg_temp.v('cambia'), null, null, 'volqueta');
select is(public.cobro_vehiculo(pg_temp.v('cambia')) ->> 'precio', '60.00', 'desde el cambio se cobra la tarifa de volqueta');
select is((select count(*)::int from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('cambia')) -> 'semanas') s where s ->> 'recibo' is not null), 5, 'sus 5 semanas salen pagadas');
select is(pg_temp.canaston('cambia', 2027), 'no_elegible faltan=43 bs=2580.00', 'el faltante a la tarifa de hoy');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2027, 50, false, null)$$, pg_temp.v('cambia'))), '^42501: ', 'las previas son de Contabilidad');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2027, 50, false, null)$$, pg_temp.v('cambia'))), '^P0001: las semanas previas más las pagadas en el sistema pasarían de 52', 'previas más pagadas no pasan de 52');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2027, 53, false, null)$$, pg_temp.v('cambia'))), '^P0001: las semanas previas van de 0 a 52', 'para una volqueta los mensajes hablan de semanas');

-- ============================================================ pendientes y semanas sin comprar incluyen volquetas
select pg_temp.aux();
select is((select debe from public.frecuencias_pendientes() where codigo = 'CAMBIA'), 18, 'la volqueta sale con lo que debe (23 - 5)');
select pg_temp.adm();
select ok((public.semanas_sin_comprar(2027, null, 'volqueta') -> 'total' ->> 'vehiculos')::int > 0, 'semanas sin comprar acepta volqueta');

-- ============================================================ recibo de otro año calendario: se cita con su año (NUM-01)
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('viejo'), g, 48, false, null) from unnest(array[2026, 2027]) g;
select set_config('test.hoy', '2027-12-27', true); -- semana 1 de 2028 cobrada con fecha de 2027
select pg_temp.aux();
select lives_ok($$select pg_temp.vender(600, 'viejo', '{1}', 2028)$$, 'hoja de 2028 vendida en 2027');
select set_config('test.hoy', '2028-01-05', true);
select matches(pg_temp.err($$select pg_temp.vender(601, 'viejo', '{1}', 2028)$$), '^P0001: la semana 1 de 2028 ya está pagada \(HR \d{6} \(2027\)\)', 'el bloqueo de la hoja dice el año del recibo');
select matches(pg_temp.err($$select pg_temp.vender(602, 'tarde', '{1}', 2028)$$), '^P0001: la frecuencia de la semana 1 de 2028 ya está pagada \(FR \d{6} \(2027\)\)', 'y el de la frecuencia');
select matches((select s ->> 'recibo' from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('tarde')) -> 'semanas') s where s ->> 'gestion' = '2028' and s ->> 'semana' = '1'),
  '^FR \d{6} \(2027\)$', 'la semana pagada de la ventanilla');
select pg_temp.adm();
select matches(public.kardex_vehiculo(pg_temp.v('tarde'), 2028) -> 'semanas' -> 0 -> 'compra' ->> 'recibo', '^FR \d{6} \(2027\)$', 'y el kardex');
-- Los choques simultáneos (unique_violation) no se alcanzan desde una sola sesión: ninguna cita puede quedar sin año.
select is_empty($$select f::regprocedure::text from unnest(array['public.cobro_vehiculo', 'app.kardex_hoja_registrar', 'app.kardex_detalle']::regproc[]) f
  where pg_get_functiondef(f) ~ 'app\.recibo_texto\('$$, 'ninguna de estas cita un recibo sin año');

-- ============================================================ vuelta de una inactividad total: 0 semanas en G-1 paga G-1 y lo transcurrido de G
select pg_temp.adm();
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), x.modalidad, null, x.placa, (select v from ids where k = 'juan'), x.desde)
from (values ('rh', 'hoja_ruta', '6001RET', date '2020-01-01'), ('rr', 'radio_movil', '6002RET', date '2020-01-01'), ('rv', 'volqueta', '6003RET', date '2020-01-01'),
             ('run', 'hoja_ruta', '6004RET', date '2020-01-01'), ('rex', 'hoja_ruta', '6005RET', date '2020-01-01'), ('rpg', 'hoja_ruta', '6006RET', date '2020-01-01'),
             ('rnu', 'hoja_ruta', '6007RET', date '2027-03-01')) x (k, modalidad, placa, desde);
update app.vehiculo set created_at = '2026-01-15' where codigo in ('RH', 'RR', 'RV', 'RUN', 'REX', 'RPG');
update app.vehiculo set created_at = '2027-03-01' where codigo = 'RNU';
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v(x), 2026, 0, false, null) from unnest(array['rh', 'rr', 'rv', 'rpg']) x;
select public.guardar_hojas_previas(pg_temp.v('run'), 2026, 1, false, null);
select public.guardar_hojas_previas(pg_temp.v('rex'), 2026, 0, true, 'vehículo nuevo');
select public.guardar_hojas_previas(pg_temp.v('rpg'), 2027, 10, false, null);
-- Semanas de la gestión que el vehículo está obligado a llevar: cuántas, la primera y la última.
create function pg_temp.exig(p_veh text) returns text language sql as $$
  select concat_ws(' ', count(*), min((s ->> 'semana')::int), max((s ->> 'semana')::int)) from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'semanas') s where (s ->> 'exigida')::boolean $$;
create function pg_temp.vuelve(p_k int, p_veh text, p_sem int[]) returns jsonb language sql as $$ select pg_temp.vender(p_k, p_veh, p_sem) $$;
grant execute on all functions in schema pg_temp to authenticated;
select set_config('test.hoy', '2026-12-29', true); -- semana 1 de 2027
select pg_temp.aux();
select is(pg_temp.exig('rh'), '0', 'vuelve en la semana 1: no hay transcurridas');
select set_config('test.hoy', '2027-06-30', true); -- semana 27 de 2027
select is(pg_temp.exig(x), '26 1 26', x || ': 0 semanas en 2026, vuelve en la 27: exige de la 1 a la 26') from unnest(array['rh', 'rr', 'rv']) x;
select matches(pg_temp.err($$select pg_temp.vuelve(700, 'rh', '{27}')$$), '^P0001: al vehículo 6001RET le faltan 52 hojas de la gestión 2026', 'antes hay que nivelar las 52');
select lives_ok($$select pg_temp.niv(701, 'rh', 2026, 4680)$$, 'nivela las 52 de 2026: Bs 4.680');
select is(pg_temp.exig('rh'), '26 1 26', 'haber nivelado no quita la regla');
select matches(pg_temp.err($$select pg_temp.vuelve(700, 'rh', '{27}')$$), '^P0001: el vehículo 6001RET no compró ninguna hoja en 2026: para volver paga también las semanas ya transcurridas de 2027 \(en este cobro faltan 26, desde la semana 1\)', 'solo la semana de vuelta se rechaza');
select matches(pg_temp.err($$select pg_temp.vuelve(700, 'rh', array(select generate_series(1, 25)) || 27)$$), 'faltan 1, desde la semana 26\)', 'omitir una exigida se rechaza');
select lives_ok($$select pg_temp.vuelve(702, 'rh', array(select generate_series(1, 27)))$$, 'las 26 transcurridas y la 27 en un cobro');
select pg_temp.adm();
select is((select concat_ws(' ', sum(o.total) filter (where l.semana is null), sum(o.total) filter (where l.semana < 27), sum(o.total) filter (where l.semana = 27), sum(o.total))
  from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.vehiculo_id = pg_temp.v('rh')), '4680.00 2340.00 90.00 7110.00', '52 + 26 = 78 semanas, Bs 7.020; más la 27, Bs 90');
select is(public.kardex_vehiculo(pg_temp.v('rh'), 2027) -> 'resumen' ->> 'compradas', '27', 'cuentan como semanas de 2027');
select is(pg_temp.canaston('rh', 2027), 'no_elegible faltan=21 bs=1890.00', 'y para su Canastón');
select is(pg_temp.canaston('rh', 2026), 'no_elegible faltan=52 bs=4680.00 tarde=52', 'las de 2026 no dan Canastón');
select pg_temp.aux();
select is(pg_temp.exig('rh'), '0', 'pagadas, no se exige nada');
select set_config('test.hoy', '2027-07-21', true); -- semana 30
select lives_ok($$select pg_temp.vuelve(703, 'rh', '{30}')$$, 'después de volver, saltarse semanas es como siempre');
select pg_temp.adm();
select lives_ok($$select app.anular_operacion((select h.operacion_id from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('rh') and h.gestion = 2027 and h.semana = 3 and h.anulada_por is null),
  current_setting('test.hoy')::date, 'prueba'), pg_temp.flush()$$, 'se anula una exigida');
select pg_temp.aux();
select is(pg_temp.exig('rh'), '1 3 3', 'se vuelve a exigir');
select matches(pg_temp.err($$select pg_temp.vuelve(704, 'rh', '{31}')$$), 'faltan 1, desde la semana 3\)', 'no se vende otra sin ella');
select lives_ok($$select pg_temp.vuelve(705, 'rh', '{3,31}')$$, 'con ella sí');
-- Radiomóvil y volqueta: su concepto y tarifa, en un recibo.
select set_config('test.hoy', '2027-06-30', true);
select lives_ok($$select pg_temp.niv(710, 'rr', 2026, 2600), pg_temp.niv(720, 'rv', 2026, 3120)$$, 'radiomóvil y volqueta nivelan las 52');
select matches(pg_temp.err($$select pg_temp.vuelve(711, 'rr', '{27}')$$), 'no pagó ninguna semana en 2026: .*faltan 26, desde la semana 1\)', 'radiomóvil: igual');
select matches(pg_temp.err($$select pg_temp.vuelve(721, 'rv', '{27}')$$), 'no pagó ninguna semana en 2026: .*faltan 26, desde la semana 1\)', 'volqueta: igual');
select is((select concat_ws(' ', r ->> 'cantidad', r ->> 'importe') from jsonb_array_elements(pg_temp.vuelve(712, 'rr', array(select generate_series(1, 27))) -> 'recibos') r), '27 1350.00', 'radiomóvil: 27 semanas, Bs 1.350');
select is((select concat_ws(' ', r ->> 'cantidad', r ->> 'importe') from jsonb_array_elements(pg_temp.vuelve(722, 'rv', array(select generate_series(1, 27))) -> 'recibos') r), '27 1620.00', 'volqueta: 27 semanas, Bs 1.620');
-- A quién no se le aplica.
select is(pg_temp.exig(x.k), '0', x.n) from (values ('run', 'compró una semana en 2026: no aplica'), ('rex', 'exento: no aplica'), ('rnu', 'incorporado durante 2027: no aplica'),
  ('rpg', 'con semanas de 2027 del sistema anterior: no se sabe cuáles, no se exige')) x (k, n);
select lives_ok($$select pg_temp.niv(730, 'run', 2026, 4230), pg_temp.vuelve(731, 'run', '{27}')$$, 'con una semana en 2026 solo completa las 48 y compra la 27');
select lives_ok($$select pg_temp.vuelve(732, 'rex', '{27}'), pg_temp.vuelve(733, 'rnu', '{27}')$$, 'exento e incorporado compran solo la 27');

-- La semana exigida no depende de la vigencia de placa o titular: se paga todo el tiempo sin trabajar (semana 23 = 1-jun-2027).
select set_config('test.hoy', '2027-06-01', true);
select pg_temp.adm();
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), x.modalidad, null, x.placa, (select v from ids where k = 'juan'), x.desde)
from (values ('ri', 'hoja_ruta', '6011RET', date '2027-06-01'), ('rba', 'volqueta', '6012RET', date '2020-01-01'), ('rne', 'radio_movil', '6013RET', date '2027-06-01')) x (k, modalidad, placa, desde);
update app.vehiculo set created_at = '2027-06-01' where codigo in ('RI', 'RNE');
update app.vehiculo set created_at = '2026-01-15' where codigo = 'RBA';
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v(x), 2026, 0, false, null) from unnest(array['ri', 'rba']) x;
select public.dar_baja_vehiculo(pg_temp.v('rba'), '2026-01-31', 'Sale de servicio');
select public.reactivar_vehiculo(pg_temp.v('rba'), '6012RET', pg_temp.v('juan'), '2027-06-01', 'Vuelve');
select pg_temp.aux();
select is(pg_temp.exig(x), '22 1 22', x || ': inactivo en 2026 y en alta recién hoy, exige las 22 de 2027') from unnest(array['ri', 'rba']) x;
select is(pg_temp.exig('rne'), '0', 'vehículo de verdad nuevo (registrado después de 2026, sin previas): no se le exige nada');
select lives_ok($$select pg_temp.niv(740, 'ri', 2026, 4680), pg_temp.niv(741, 'rba', 2026, 3120)$$, 'nivelan 2026');
select matches(pg_temp.err($$select pg_temp.vuelve(742, 'ri', '{23}')$$), 'faltan 22, desde la semana 1\)', 'registrado el día que vuelve: el cobro exige lo mismo que la pantalla');
select matches(pg_temp.err($$select pg_temp.vuelve(743, 'rba', '{23}')$$), 'faltan 22, desde la semana 1\)', 'baja y reactivación: igual');
select lives_ok($$select pg_temp.vuelve(742, 'ri', array(select generate_series(1, 23))), pg_temp.vuelve(743, 'rba', array(select generate_series(1, 23)))$$,
  'las semanas anteriores a la placa se venden');
select lives_ok($$select pg_temp.vuelve(744, 'rne', '{23}')$$, 'el nuevo compra solo la de hoy');

-- Anular la primera venta no mueve la semana de vuelta: solo se vuelve a exigir lo anulado.
select pg_temp.adm();
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), x.modalidad, null, x.placa, (select v from ids where k = 'juan'), date '2020-01-01')
from (values ('ran', 'hoja_ruta', '6021RET'), ('rar', 'radio_movil', '6022RET'), ('rvn', 'hoja_ruta', '6023RET')) x (k, modalidad, placa);
update app.vehiculo set created_at = '2026-01-15' where codigo in ('RAN', 'RAR', 'RVN');
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v(x), 2026, 0, false, null) from unnest(array['ran', 'rar', 'rvn']) x;
select set_config('test.hoy', '2027-01-12', true); -- semana 3
select pg_temp.aux();
select lives_ok($$select pg_temp.niv(750, 'ran', 2026, 4680), pg_temp.niv(751, 'rar', 2026, 2600), pg_temp.niv(752, 'rvn', 2026, 4680)$$, 'los tres nivelan en enero');
select is(pg_temp.exig(x), '2 1 2', x || ': vuelve en la semana 3, se le exigen 2') from unnest(array['ran', 'rar']) x;
select lives_ok($$select pg_temp.vuelve(753, 'ran', '{1,2,3}'), pg_temp.vuelve(754, 'rar', '{1,2,3}'), pg_temp.vuelve(755, 'rvn', '{1,2,3}')$$, 'pagan de la 1 a la 3');
select set_config('test.hoy', '2027-06-01', true);
select lives_ok($$select pg_temp.vuelve(756, 'ran', '{23}'), pg_temp.vuelve(757, 'rar', '{23}')$$, 'en junio pagan la 23');
select pg_temp.adm();
select lives_ok($$select app.anular_operacion(h.operacion_id, current_setting('test.hoy')::date, 'prueba') from app.kardex_hoja h
  where h.vehiculo_id in (pg_temp.v('ran'), pg_temp.v('rvn')) and h.gestion = 2027 and h.semana <= 3 and h.anulada_por is null$$, 'se anulan las hojas de enero');
select lives_ok($$select pg_temp.anular(754), pg_temp.flush()$$, 'y el recibo de enero del radiomóvil');
select pg_temp.aux();
select is(pg_temp.exig(x), '2 1 2', x || ': con una venta viva posterior se exigen solo las 2 de antes, no 21') from unnest(array['ran', 'rar']) x;
select is(pg_temp.exig('rvn'), '22 1 22', 'vender y anular en enero, sin nada vivo, no evita pagar de la 1 a la 22');

-- El concepto del pago anual no pasa a cobrarse por semana: se ejecuta la sentencia de la migración sobre un concepto con ese uso.
select pg_temp.adm();
alter table app.concepto drop constraint concepto_uso_valor, drop constraint concepto_uso_naturaleza;
alter table app.concepto disable trigger user;
update app.concepto set uso = 'frecuencia_anual' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'FRVOL';
do $$
declare v text;
begin
  select x into strict v from supabase_migrations.schema_migrations m, unnest(m.statements) x
  where m.version = '20270105100000' and x ~ 'where uso = ''frecuencia_anual''';
  execute v;
end $$;
alter table app.concepto enable trigger user;
select is((select concat_ws(' ', coalesce(k.uso, 'sin uso'), (select count(*) from app.tarifa t where t.concepto_id = k.id))
  from app.concepto k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'FRVOL'), 'sin uso 1', 'queda sin uso, con su tarifa e historial');
select pg_temp.aux();
select is(public.cobro_vehiculo(pg_temp.v('rv')) ->> 'motivo', 'falta configurar el concepto', 'la ventanilla de una volqueta queda bloqueada');
select matches(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(760), pg_temp.v('rv'), array[pg_temp.lun(23)], 60)$$),
  '^P0001: falta configurar el concepto de la frecuencia de volquetas', 'y el cobro también, con mensaje claro');
select pg_temp.adm();
select is((select concat_ws(' ', e.ok, e.aviso) from public.estado_configuracion() e where e.clave = 'uso_frecuencia_volqueta'), 't t', 'configuración lo muestra pendiente');

select * from finish();
rollback;
