-- Reglas del 22-dic-2026 (docs/plan-reglas-hojas.md): mínimo por modalidad, pago anual de la volqueta, precio de cada gestión y feriados.
-- Gestión 2027: la semana 1 empieza el lunes 28-dic-2026; el 1-jun-2027 es la semana 23.
begin;
select plan(178);
-- Estas pruebas arman semanas ya cumplidas con la carga del sistema anterior en gestiones 2027+: aquí se abre su tope (233 lo prueba).
create or replace function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as $$ select 2200 $$;

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-06-01', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2022, 2029) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2022-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingreso', 'acreedora', 'ingreso', true), ('42', 'Otro ingreso', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo(c, c, '2022-01-01') from unnest(array['ADM', 'FAS']) c;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON,AUX}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV'), ('FRSEM', 'FR'), ('FRCAM', 'FR'), ('FRANU', 'FR')) c (c, s);
-- Precios: uno por gestión, con un cambio a mitad de 2026 y otro desde el primer día de 2027 (no vale para 2026).
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2023-01-01', 90);
select public.guardar_tarifa(c, f::date, p) from (values
  ('NIVEL', '2023-01-01', 70), ('NIVEL', '2025-01-01', 80), ('NIVEL', '2026-06-01', 90), ('NIVEL', '2026-12-28', 100),
  ('FRSEM', '2023-01-01', 30), ('FRSEM', '2025-01-01', 40), ('FRSEM', '2026-06-01', 45), ('FRSEM', '2026-12-28', 50),
  ('FRCAM', '2023-01-01', 35), ('FRCAM', '2026-12-28', 60),
  ('FRANU', '2023-01-01', 500), ('FRANU', '2025-01-01', 600), ('FRANU', '2026-06-01', 700), ('FRANU', '2026-12-28', 800)) t (c, f, p);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2023-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'FRSEM', 'FRCAM', 'FRANU']) c;
-- La nivelación reparte por fondo, con un reparto distinto cuando cambió el precio (menos en 2025: ahí quedó el de Bs 70).
select pg_temp.con(); -- el reparto lo cambia Contabilidad
select public.guardar_regla('NIVEL', 'entrada', null, f::date, format(
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":%s},{"fondo":"FAS","importe":%s}]}]', a, b)::jsonb)
from (values ('2023-01-01', 50, 20), ('2026-06-01', 60, 30), ('2026-12-28', 70, 30)) r (f, a, b);
select pg_temp.adm();
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL'), ('frecuencia_semanal', 'FRSEM'),
  ('frecuencia_camioneta', 'FRCAM'), ('frecuencia_anual', 'FRANU')) x (u, c);

insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Nora Vargas', '1234567', 'natural');
create function pg_temp.veh(p_k text, p_modalidad text, p_placa text) returns void language plpgsql as $$
begin
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('juan'), date '2020-01-01');
  update app.vehiculo set created_at = '2022-01-15' where id = pg_temp.v(p_k);
end $$;
create function pg_temp.prev(p_k text, p_g int, p_n int) returns void language sql as $$
  select public.guardar_hojas_previas(pg_temp.v(p_k), p_g, p_n, false, null) $$;
-- De 2022 a 2025 completas (o exentas), para que solo cuente lo que cada caso carga.
create function pg_temp.antes(p_k text, p_hasta int default 2025) returns void language sql as $$
  select public.guardar_hojas_previas(pg_temp.v(p_k), g, 0, true, 'fixture') from generate_series(2022, p_hasta) g $$;

-- ============================================================ mínimos: 0 a 52 semanas, con previas y con pagos del sistema
create temp table mods (m text primary key, modalidad text, base int, esperado int[]);
insert into mods values
  ('h', 'hoja_ruta', 1, '{52,51,22,13,8,1,0,0,0}'),     -- completa a 48 solo si le faltan 12 o menos para 52
  ('r', 'radio_movil', 2, '{52,51,22,13,12,5,4,1,0}'),  -- las 52
  ('c', 'camioneta', 3, '{52,51,22,13,12,5,4,1,0}');
create temp table ns (i int primary key, n int);
insert into ns select row_number() over (order by n), n from unnest(array[0, 1, 30, 39, 40, 47, 48, 51, 52]) n;
grant select on mods, ns to authenticated;
-- p = todo en previas de 2026; s = 52 en 2026 y las n compradas en 2027; x = 2027 mitad previas y mitad compradas.
select pg_temp.veh(x.t || m.m || ns.i, m.modalidad, (ascii(x.t) * 1000 + m.base * 100 + ns.i)::text || 'PL')
from mods m cross join ns cross join (values ('p'), ('s'), ('x')) x (t);
select pg_temp.con();
select pg_temp.antes(x.t || m.m || ns.i) from mods m cross join ns cross join (values ('p'), ('s'), ('x')) x (t);
select pg_temp.prev('p' || m.m || ns.i, 2026, ns.n) from mods m cross join ns;
select pg_temp.prev(x.t || m.m || ns.i, 2026, 52) from mods m cross join ns cross join (values ('s'), ('x')) x (t);
select pg_temp.prev('x' || m.m || ns.i, 2027, ns.n / 2) from mods m cross join ns;
create function pg_temp.comprar(p_k int, p_veh text, p_n int) returns void language plpgsql as $$
declare v_l date[]; v_precio numeric; v_atr int;
begin
  if p_n = 0 then return; end if;
  select array_agg(app.lunes_de(pg_temp.org(), 2027, n)) into v_l from generate_series(1, p_n) n;
  if (select x.modalidad from app.vehiculo x where x.id = pg_temp.v(p_veh)) = 'hoja_ruta' then
    -- El 22-dic-2027 (semana 52) las 51 transcurridas van sin hoja, a la nivelación vigente (Bs 100); la 52, con hoja (Bs 90).
    v_atr := least(p_n, 51);
    perform public.cobrar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), v_l, null, v_atr * 100 + (p_n - v_atr) * 90, v_atr);
  else
    v_precio := case when (select x.modalidad from app.vehiculo x where x.id = pg_temp.v(p_veh)) = 'radio_movil' then 50 else 60 end;
    -- las que debe: las del sistema anterior cubren las primeras y esas no se venden
    select array_agg(a.lunes) into v_l from (select f.lunes from app.frecuencias_atrasadas(pg_temp.org(), pg_temp.v(p_veh), current_setting('test.hoy')::date,
      current_setting('test.hoy')::date + 7) f where f.gestion = 2027 order by f.lunes limit p_n) a;
    perform public.cobrar_frecuencias(pg_temp.k(p_k), pg_temp.v(p_veh), v_l, p_n * v_precio);
  end if;
  perform pg_temp.flush();
end $$;
select set_config('test.hoy', '2027-12-22', true); -- solo aquí: para poder comprar hasta la semana 52
select pg_temp.aux();
select pg_temp.comprar(1000 + m.base * 100 + ns.i, 's' || m.m || ns.i, ns.n) from mods m cross join ns;
select pg_temp.comprar(2000 + m.base * 100 + ns.i, 'x' || m.m || ns.i, ns.n - ns.n / 2) from mods m cross join ns;
select set_config('test.hoy', '2027-06-01', true);
select pg_temp.adm();
create function pg_temp.faltan(p_t text, p_m text, p_g int) returns int[] language sql as $$
  select array_agg(f.faltante order by ns.i) from ns cross join lateral app.faltante_hojas_a(pg_temp.org(), pg_temp.v(p_t || p_m || ns.i), p_g) f $$;
select is(pg_temp.faltan('p', m, 2026), esperado, modalidad || ': con 0, 1, 30, 39, 40, 47, 48, 51 y 52 previas') from mods order by base;
-- Desde 2027 la hoja de ruta completa 52 si le faltan 12 o más (20270208600000): con 40 debe 12, no 8.
create function pg_temp.desde27(p_m text, p int[]) returns int[] language sql as $$ select case when p_m = 'h' then p[1:4] || 12 || p[6:] else p end $$;
select is(pg_temp.faltan('s', m, 2027), pg_temp.desde27(m, esperado), modalidad || ': las mismas cantidades compradas en el sistema') from mods order by base;
select is(pg_temp.faltan('x', m, 2027), pg_temp.desde27(m, esperado), modalidad || ': mitad previas y mitad compradas') from mods order by base;
create function pg_temp.canaston(p_g int, p_veh text) returns text language sql as $$
  select concat_ws(' ', e ->> 'estado', e ->> 'faltante') from jsonb_array_elements(public.elegibilidad_canaston(p_g) -> 'vehiculos') e
  where e ->> 'vehiculo_id' = pg_temp.v(p_veh)::text $$;
select is((select array_agg(pg_temp.canaston(2026, 'p' || m.m || ns.i) order by ns.i) from ns),
  (select array_agg(case when m.m = 'c' then 'no_corresponde' when m.esperado[ns.i] = 0 then 'elegible' else 'no_elegible ' || m.esperado[ns.i] end order by ns.i) from ns),
  m.modalidad || ': el Canastón usa el mismo mínimo (la camioneta no tiene)') from mods m order by base;

-- Los números salen de la gestión, no del código.
create function pg_temp.param(p_col text, p_v int) returns void language plpgsql as $$
begin
  execute format('update app.parametro_gestion set %I = $1 where org_id = pg_temp.org() and gestion_id = (select id from app.gestion where org_id = pg_temp.org() and anio = 2026)', p_col) using p_v;
end $$;
select is((select concat_ws(' ', margen_hojas, minimo_hojas, minimo_hojas_cero, minimo_radio_movil, minimo_camioneta) from app.parametro_gestion p
  join app.gestion g on g.org_id = p.org_id and g.id = p.gestion_id where g.org_id = pg_temp.org() and g.anio = 2026), '12 48 52 52 52', 'valores por defecto');
select pg_temp.param('margen_hojas', 5);
select is((pg_temp.faltan('p', 'h', 2026))[5], 12, 'con margen 5, quien compró 40 paga 12');
select pg_temp.param('margen_hojas', 13);
select is((pg_temp.faltan('p', 'h', 2026))[4], 9, 'con margen 13, quien compró 39 paga 9');
select pg_temp.param('margen_hojas', 52);
select is((pg_temp.faltan('p', 'h', 2026))[1], 52, 'sin haber comprado nada no hay mínimo rebajado, sea cual sea el margen');
select pg_temp.param('margen_hojas', 12);
select pg_temp.param('minimo_hojas', 45);
select is((pg_temp.faltan('p', 'h', 2026))[5], 5, 'con mínimo 45, quien compró 40 paga 5');
select pg_temp.param('minimo_hojas', 48);
select pg_temp.param('minimo_radio_movil', 50);
select is((pg_temp.faltan('p', 'r', 2026))[7], 2, 'radiomóvil: su mínimo');
select pg_temp.param('minimo_camioneta', 40);
select is((pg_temp.faltan('p', 'c', 2026))[4], 1, 'camioneta: su mínimo');
select pg_temp.param('minimo_radio_movil', 52);
select pg_temp.param('minimo_camioneta', 52);

-- ============================================================ cada gestión a su precio
select pg_temp.veh('tres', 'hoja_ruta', '7001TRE');
select pg_temp.con();
select pg_temp.antes('tres', 2023);
select pg_temp.prev('tres', g, n) from (values (2024, 40), (2025, 39), (2026, 0)) p (g, n);
select pg_temp.aux();
select is(public.cobro_vehiculo(pg_temp.v('tres')) -> 'nivelacion' -> 'pendientes',
  '[{"gestion": 2024, "faltante": 8, "precio": 70.00, "total": 560.00}, {"gestion": 2025, "faltante": 13, "precio": 80.00, "total": 1040.00}, {"gestion": 2026, "faltante": 52, "precio": 90.00, "total": 4680.00}]'::jsonb,
  'tres gestiones, tres precios: el del último día de cada una');
select is(public.cobro_vehiculo(pg_temp.v('tres')) -> 'nivelacion' ->> 'total_pendiente', '6280.00', 'y el total pendiente los suma');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(1), pg_temp.v('tres'), 2024, 800)$$), '^P0001: el total cambió: ahora es Bs 560.00', 'no se cobra al precio de hoy');
select lives_ok($$select public.nivelar_hojas(pg_temp.k(1), pg_temp.v('tres'), 2024, 560), pg_temp.flush()$$, '2024 a Bs 70');
select lives_ok($$select public.nivelar_hojas(pg_temp.k(1), pg_temp.v('tres'), 2024, 560)$$, 'repetir la clave no cobra otra vez');
select lives_ok($$select public.nivelar_hojas(pg_temp.k(2), pg_temp.v('tres'), 2025, 1040), pg_temp.flush()$$, '2025 a Bs 80');
select lives_ok($$select public.nivelar_hojas(pg_temp.k(3), pg_temp.v('tres'), 2026, 4680), pg_temp.flush()$$, '2026 a Bs 90 (cambió a mitad de gestión; el de 2027 no vale)');
select pg_temp.adm();
select is((select string_agg(concat_ws(' ', l.gestion, l.cantidad::int, l.precio, l.fecha_precio), ' | ' order by l.gestion) from app.operacion o
  join app.operacion_linea l on l.operacion_id = o.id where o.vehiculo_id = pg_temp.v('tres')),
  '2024 8 70.00 2024-12-29 | 2025 13 80.00 2025-12-28 | 2026 52 90.00 2026-12-27', 'una línea por gestión, con su precio y la fecha de la que salió');
select is((select string_agg(concat_ws(' ', d ->> 'gestion', d ->> 'precio', d ->> 'importe'), ' | ' order by d ->> 'gestion')
  from jsonb_array_elements(public.imprimir_recibos(array(select o.id from app.operacion o where o.vehiculo_id = pg_temp.v('tres')))) d),
  '2024 70.00 560.00 | 2025 80.00 1040.00 | 2026 90.00 4680.00', 'el recibo impreso, igual');
select is((select string_agg(concat_ws(' ', d ->> 'gestion', d ->> 'precio'), ' | ' order by d ->> 'gestion')
  from jsonb_array_elements(public.reporte_ingresos('2027-06-01', '2027-06-01') -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c, jsonb_array_elements(c -> 'documentos') d
  where c ->> 'codigo' = 'NIVEL' and d ->> 'gestion' in ('2024', '2025', '2026') and (d ->> 'precio')::numeric in (70, 80, 90)),
  '2024 70.00 | 2025 80.00 | 2026 90.00', 'y el reporte de ingresos');
-- El reparto por fondo es el que regía con ese precio.
create function pg_temp.op(p_k int) returns uuid language sql security definer as $$ select id from app.operacion where grupo_id = pg_temp.k(p_k) and revierte_a is null $$;
create function pg_temp.rep(p_op uuid) returns text language sql as $$
  select string_agg(f.codigo || ' ' || l.haber, ' | ' order by f.codigo) from app.asiento a join app.asiento_linea l on l.asiento_id = a.id
  join app.centro_costo f on f.id = l.centro_costo_id where a.operacion_id = p_op $$;
select is(pg_temp.rep(pg_temp.op(1)), 'ADM 400.00 | FAS 160.00', '2024: 8 × (50 + 20)');
select is(pg_temp.rep(pg_temp.op(3)), 'ADM 3120.00 | FAS 1560.00', '2026: 52 × (60 + 30)');
select is((select count(*)::int from app.asiento where operacion_id = pg_temp.op(2)), 0, '2025: aquel reparto no suma Bs 80: queda cobrado y sin asiento');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.op(2)), 'reparto por fondo suma Bs 100.00 por unidad y el precio cobrado es Bs 80.00: carga el reparto del precio del 01/01/2025', 'con el motivo y la fecha que hay que arreglar');
-- Una tarifa con fecha pasada no reescribe lo ya cobrado a ese precio.
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('NIVEL', '2024-01-01', 75, false, '[{"fondo":"ADM","importe":55},{"fondo":"FAS","importe":20}]')$$),
  '^P0001: hay operaciones del concepto NIVEL desde el 2024-01-01', 'hay un cobro que usó el precio de 2024');

-- La contadora arregla el reparto de 2025 y lo pendiente se contabiliza.
select pg_temp.adm();
select pg_temp.con();
select lives_ok($$select public.guardar_regla('NIVEL', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":20}]}]'), public.contabilizar_pendientes(), pg_temp.flush()$$, 'reparto de 2025 corregido');
select pg_temp.adm();
select is(pg_temp.rep(pg_temp.op(2)), 'ADM 780.00 | FAS 260.00', '2025: 13 × (60 + 20)');

-- Sin precio de esa gestión no se cobra; la contadora lo carga con fecha pasada.
select pg_temp.veh('viejo', 'hoja_ruta', '7002VIE');
select pg_temp.con();
select pg_temp.prev('viejo', 2022, 40);
select public.guardar_hojas_previas(pg_temp.v('viejo'), g, 0, true, 'fixture') from generate_series(2023, 2026) g;
select pg_temp.aux();
select is(public.cobro_vehiculo(pg_temp.v('viejo')) -> 'nivelacion' ->> 'total', null, 'sin precio de 2022 no hay total');
select matches(public.cobro_vehiculo(pg_temp.v('viejo')) -> 'nivelacion' ->> 'motivo', '2022', 'y el motivo dice la gestión');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(10), pg_temp.v('viejo'), 2022, 800)$$),
  '^P0001: falta el precio que regía en la gestión 2022 \(al 25/12/2022\) del concepto NIVEL', 'se rechaza diciendo gestión y concepto');
-- Desde que se cobraba ese precio cambiaron la cuenta y los fondos: hoy la nivelación va a la 42 y entra un fondo nuevo.
select pg_temp.adm();
select public.guardar_centro_costo('NUE', 'NUE', '2026-12-01');
select set_config('test.hoy', '2027-12-23', true); -- después del último cobro de la nivelación
select pg_temp.con();
select public.guardar_regla('NIVEL', 'entrada', null, '2027-12-23',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total","fondos":[{"fondo":"ADM","importe":70},{"fondo":"NUE","importe":30}]}]');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('NIVEL', '2022-01-01', 60, false, '[{"fondo":"ADM","importe":40},{"fondo":"NOPE","importe":20}]')$$),
  '^P0001: reparto inválido', 'un fondo que no existe no entra en el reparto');
select matches(pg_temp.err($$select public.guardar_tarifa('NIVEL', '2022-01-01', 60)$$), '^P0001: la regla de NIVEL reparte por fondo', 'la fecha pasada también pide su reparto');
select lives_ok($$select public.guardar_tarifa('NIVEL', '2022-01-01', 60, false, '[{"fondo":"ADM","importe":40},{"fondo":"NUE","importe":20}]')$$, 'la contadora carga el precio de 2022 con el fondo nuevo');
select pg_temp.adm();
select is((select concat_ws(' ', t.precio, t.reparto -> 1 ->> 'fondo', t.reparto -> 1 ->> 'importe',
    (select count(*) from app.regla_contable r where r.org_id = t.org_id and r.concepto_id = t.concepto_id and r.vigente_desde = t.vigente_desde))
  from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'NIVEL' and t.vigente_desde = '2022-01-01'),
  '60.00 NUE 20 0', 'el reparto queda con la tarifa y no se crea ninguna regla en 2022');
select pg_temp.aux();
select lives_ok($$select public.nivelar_hojas(pg_temp.k(10), pg_temp.v('viejo'), 2022, 480), pg_temp.flush()$$, 'y se cobra a ese precio');
select pg_temp.adm();
select is(pg_temp.rep(pg_temp.op(10)), 'ADM 320.00 | NUE 160.00', 'con los importes de ese precio');
select is((select string_agg(distinct c.codigo, ',') from app.asiento a join app.asiento_linea l on l.asiento_id = a.id
  join app.cuenta c on c.id = l.cuenta_id where a.operacion_id = pg_temp.op(10) and l.haber > 0), '42', 'en la cuenta de hoy');

-- Un precio pasado igual al de hoy también se reparte como entonces, aunque el reparto de hoy sume lo mismo.
select pg_temp.adm();
select pg_temp.veh('igual', 'hoja_ruta', '7003IGU');
select pg_temp.con();
select public.guardar_tarifa('NIVEL', '2021-01-01', 100, false, '[{"fondo":"ADM","importe":90},{"fondo":"NUE","importe":10}]');
select pg_temp.prev('igual', 2021, 40);
select public.guardar_hojas_previas(pg_temp.v('igual'), g, 0, true, 'fixture') from generate_series(2022, 2026) g;
select pg_temp.aux();
select lives_ok($$select public.nivelar_hojas(pg_temp.k(11), pg_temp.v('igual'), 2021, 800), pg_temp.flush()$$, '2021 a Bs 100, como hoy');
select pg_temp.adm();
select is(pg_temp.rep(pg_temp.op(11)), 'ADM 720.00 | NUE 80.00', 'con el reparto de entonces, no con el de hoy');

-- ============================================================ precio con sucesor: manda su reparto, y se corrige aunque haya cobros
create function pg_temp.nivelar(p_k int, p_veh text, p_placa text, p_g int) returns text language plpgsql as $$
begin
  perform pg_temp.con();
  perform pg_temp.veh(p_veh, 'hoja_ruta', p_placa);
  perform public.guardar_hojas_previas(pg_temp.v(p_veh), g, 0, true, 'fixture') from generate_series(2022, 2026) g where g <> p_g;
  perform pg_temp.prev(p_veh, p_g, 40);
  perform pg_temp.aux();
  perform public.nivelar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), p_g, (public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'nivelacion' ->> 'total')::numeric);
  perform pg_temp.flush();
  return coalesce(pg_temp.rep(pg_temp.op(p_k)), 'pendiente');
end $$;
create function pg_temp.tar(p_f date, p numeric, p_a numeric, p_b numeric, p_fondo text default 'FAS', p_c text default 'NIVEL') returns text language sql as $$
  select pg_temp.err(format('select public.guardar_tarifa(%L, %L, %s, false, %L), pg_temp.flush()', p_c, p_f, p,
    jsonb_build_array(jsonb_build_object('fondo', 'ADM', 'importe', p_a), jsonb_build_object('fondo', p_fondo, 'importe', p_b)))) $$;
select pg_temp.con();
select is(pg_temp.tar('2026-06-01', 90, 60, 30), 'ok', 'precio con sucesor y cobros: su reparto se guarda');
select matches(pg_temp.tar('2026-06-01', 95, 65, 30), '^P0001: hay operaciones del concepto NIVEL', 'el importe no');
select matches(pg_temp.err($$select public.guardar_tarifa('NIVEL', '2026-06-01', 90)$$), '^P0001: hay operaciones', 'ni sin decir el reparto');
select pg_temp.adm();
select is(pg_temp.rep(pg_temp.op(3)), 'ADM 3120.00 | FAS 1560.00', 'lo ya asentado no cambia');
select pg_temp.con();
select public.guardar_regla('NIVEL', 'entrada', null, '2026-06-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":40}]}]');
select pg_temp.adm();
select is(pg_temp.nivelar(60, 'man1', '7101MAN', 2026), 'ADM 480.00 | FAS 240.00', 'con reparto en el precio manda el precio, aunque la regla se corrija después');
select pg_temp.con();
select is(pg_temp.tar('2026-06-01', 90, 55, 35), 'ok', 'la contadora vuelve a corregir');
select is(pg_temp.nivelar(61, 'man2', '7102MAN', 2026), 'ADM 440.00 | FAS 280.00', 'y lo siguiente sale así');
select pg_temp.adm();
select pg_temp.con();
select public.guardar_regla('NIVEL', 'entrada', null, '2024-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select pg_temp.adm();
select is(pg_temp.nivelar(62, 'man3', '7103MAN', 2024), 'pendiente', 'la regla de 2024 no reparte: no se usa la de 2023');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.op(62)),
  'precio cobrado es Bs 70.00: carga el reparto del precio del 01/01/2023 \(Conceptos y tarifas', 'con sucesor, manda a cargar el reparto de ese precio');
select pg_temp.con();
select is(pg_temp.tar('2023-01-01', 70, 45, 25), 'ok', 'el mensaje se puede obedecer');
select public.contabilizar_pendientes();
select pg_temp.flush();
select pg_temp.adm();
select is(pg_temp.rep(pg_temp.op(62)), 'ADM 360.00 | FAS 200.00', 'y el pendiente sale con ese reparto');

-- Un fondo que reparte un precio guardado no se cierra, ni uno cerrado o con cierre programado entra en una corrección.
select public.guardar_centro_costo('TMP', 'TMP', '2022-01-01');
select public.guardar_centro_costo('PRG', 'PRG', '2022-01-01');
select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'PRG' and org_id = pg_temp.org()), '2028-12-31', 'fin programado');
select pg_temp.con();
select matches(pg_temp.tar('2021-01-01', 100, 90, 10, 'PRG'), '^P0001: reparto inválido', 'un fondo con fecha de cierre no entra: el reparto se usa sin límite');
select is(pg_temp.tar('2021-01-01', 100, 90, 10, 'TMP'), 'ok', 'un precio usado pasa a repartir a TMP');
create function pg_temp.cerrar_tmp() returns text language sql as $$
  select pg_temp.err(format('select public.cerrar_centro_costo(%L, %L, ''fin'')', (select id from app.centro_costo where codigo = 'TMP' and org_id = pg_temp.org()), '2027-12-22')) $$;
grant select on app.centro_costo to authenticated;
select matches(pg_temp.cerrar_tmp(), '^P0001: el fondo reparte un precio guardado \(NIVEL, precio de Bs 100.00 del 01/01/2021\)', 'no se cierra, y dice qué precio corregir');
select is(pg_temp.tar('2021-01-01', 100, 90, 10, 'NUE'), 'ok', 'se corrige el reparto');
select is(pg_temp.cerrar_tmp(), 'ok', 'y ahí se cierra');
select matches(pg_temp.tar('2021-01-01', 100, 90, 10, 'TMP'), '^P0001: reparto inválido', 'un fondo cerrado no entra');
select is((select count(*)::int from app.regla_contable r join app.concepto k on k.id = r.concepto_id
  where k.codigo = 'NIVEL' and r.vigente_desde = current_setting('test.hoy')::date), 1, 'ninguna corrección de un precio pasado creó reglas');

-- Un concepto cuya única regla empieza en dic-2026: los precios anteriores se cargan sin crear reglas atrás.
select public.guardar_concepto('PAS', 'PAS', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_regla('PAS', 'entrada', null, '2026-12-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":6},{"fondo":"NUE","importe":4}]}]');
create function pg_temp.pas(p_k text, p_fecha date, p_concepto text default 'PAS') returns text language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(jsonb_build_object('idempotency_key', p_k, 'sentido', 'entrada', 'caja', 'ING', 'fecha', p_fecha,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', p_concepto, 'cantidad', 1))), false);
  perform public.contabilizar_pendientes();
  perform pg_temp.flush();
  return pg_temp.rep(v);
end $$;
select pg_temp.con();
select public.guardar_tarifa('PAS', '2026-01-01', 10, false, '[{"fondo":"ADM","importe":6},{"fondo":"NUE","importe":4}]');
select pg_temp.adm();
select is(pg_temp.pas('pas-1', '2027-12-23'), 'ADM 6.00 | NUE 4.00', 'precio vigente cargado con fecha pasada: se cobra hoy');
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('PAS', '2025-01-01', 8, false, '[{"fondo":"ADM","importe":5},{"fondo":"NUE","importe":3}]')$$,
  'un precio de 2025 con el de 2026 ya usado: no choca con el precio siguiente');
select pg_temp.adm();
select is((select string_agg(f.importe::int::text, '/' order by c.codigo) from app.regla_linea_fondo f join app.centro_costo c on c.id = f.centro_costo_id
  where f.regla_linea_id = (select l.id from app.regla_contable r join app.regla_linea l on l.regla_id = r.id join app.concepto k on k.id = r.concepto_id
    where k.codigo = 'PAS' and r.reemplazada_en is null and r.vigente_desde <= current_setting('test.hoy')::date and l.lado = 'haber' order by r.vigente_desde desc limit 1)),
  '6/4', 'y no toca el reparto que rige hoy');
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('PAS', '2027-01-01', 12, false, '[{"fondo":"ADM","importe":8},{"fondo":"NUE","importe":4}]')$$),
  '^P0001: hay operaciones', 'con un cobro posterior no se cambia');
select lives_ok($$select public.guardar_tarifa('PAS', '2027-12-24', 12, false, '[{"fondo":"ADM","importe":8},{"fondo":"NUE","importe":4}]')$$, 'precio futuro: con su regla, como siempre');
select is((select string_agg(concat_ws(' ', t.vigente_desde, t.reparto is not null,
    (select count(*) from app.regla_contable r where r.org_id = t.org_id and r.concepto_id = t.concepto_id and r.vigente_desde = t.vigente_desde and r.reemplazada_en is null)), ' | ' order by t.vigente_desde)
  from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'PAS'),
  '2025-01-01 t 0 | 2026-01-01 f 0 | 2027-12-24 f 1', 'solo el precio futuro crea regla en su fecha');
select is((select count(*)::int from app.regla_contable r join app.concepto k on k.id = r.concepto_id
  where k.codigo = 'PAS' and r.vigente_desde = '2027-12-23' and r.reemplazada_en is null), 1, 'el vigente con fecha pasada crea la versión de hoy');

-- Precio vigente: manda la regla. No guarda reparto, ni cargado con fecha pasada.
select public.guardar_concepto('CON', 'CON', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.adm();
select public.guardar_regla('CON', 'entrada', null, '2026-12-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":6},{"fondo":"NUE","importe":4}]}]');
select pg_temp.con();
select public.guardar_tarifa('CON', '2027-01-01', 12, false, '[{"fondo":"ADM","importe":8},{"fondo":"NUE","importe":4}]');
select is((select t.reparto from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'CON'), null, 'el vigente no guarda reparto');
select pg_temp.adm();
-- La contingencia anterior a la versión de hoy sigue la regla de su día (6 + 4): se arregla en la cuenta del concepto, con fecha del precio.
select is(pg_temp.pas('con-1', '2027-02-01', 'CON'), null, 'contingencia anterior a la regla de hoy: pendiente');
select matches((select m.motivo from app.operacion_motivo m join app.operacion o on o.id = m.operacion_id where o.idempotency_key = 'con-1'),
  'precio cobrado es Bs 12.00: crea una versión de la regla', 'y el mensaje de siempre');
select pg_temp.con();
select public.guardar_regla('CON', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":8},{"fondo":"NUE","importe":4}]}]'),
  public.contabilizar_pendientes(), pg_temp.flush();
select pg_temp.adm();
select is((select pg_temp.rep(id) from app.operacion where idempotency_key = 'con-1'), 'ADM 8.00 | NUE 4.00', 'con la versión fechada sale');
select is(pg_temp.pas('con-2', '2027-12-23', 'CON'), 'ADM 8.00 | NUE 4.00', 'y hoy manda la regla de hoy');
select pg_temp.con();
select matches(pg_temp.tar('2027-01-01', 12, 9, 3, 'NUE', 'CON'), '^P0001: hay operaciones', 'con cobros, el reparto del vigente no se toca desde el precio');

-- Un precio con sucesor que ya lleva reparto lo sigue pidiendo aunque la regla de hoy ya no reparta.
select pg_temp.adm();
select set_config('test.hoy', '2027-12-25', true);
select pg_temp.con();
select public.guardar_regla('PAS', 'entrada', null, '2027-12-25',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select pg_temp.adm();
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('PAS', '2025-01-01', 8)$$), '^P0001: la regla de PAS reparte por fondo', 'no se pierde el reparto por volver a guardar');
select is(pg_temp.tar('2025-01-01', 8, 4, 4, 'NUE', 'PAS'), 'ok', 'y se corrige');
select matches(pg_temp.err($$select public.guardar_tarifa('PAS', '2025-01-01', 8, false, '[]')$$), '^P0001: la regla de PAS reparte por fondo', 'una lista vacía no borra el reparto');
select is(pg_temp.tar('2026-01-01', 10, 7, 3, 'NUE', 'PAS'), 'ok', 'uno que todavía no lo lleva, con cobros, también lo recibe');
select matches(pg_temp.tar('2023-01-01', 30, 20, 10, 'NUE', 'FRSEM'), '^P0001: el concepto FRSEM no reparte', 'a un concepto que nunca repartió no se le pone');
select set_config('test.hoy', '2027-12-23', true);

-- Un reparto guardado con un fondo que no existía el día del cobro: pendiente, y se corrige ese precio.
select pg_temp.adm();
select public.guardar_concepto('SIN', 'SIN', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_regla('SIN', 'entrada', null, '2022-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]}]');
select pg_temp.con();
select public.guardar_tarifa('SIN', '2026-01-01', 10, false, '[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]');
select public.guardar_tarifa('SIN', '2025-01-01', 8, false, '[{"fondo":"ADM","importe":5},{"fondo":"NUE","importe":3}]');
select pg_temp.adm();
select is(pg_temp.pas('sin-1', '2025-03-01', 'SIN'), null, 'fondo que no existía ese día: pendiente');
select is((select m.motivo from app.operacion_motivo m join app.operacion o on o.id = m.operacion_id where o.idempotency_key = 'sin-1'),
  'el fondo NUE no está vigente el 01/03/2025: corrige el reparto del precio del 01/01/2025 (Conceptos y tarifas, con el mismo importe y la misma fecha)', 'y dice qué corregir');
select pg_temp.con();
select is(pg_temp.tar('2025-01-01', 8, 5, 3, 'FAS', 'SIN'), 'ok', 'se corrige');
select public.contabilizar_pendientes();
select pg_temp.flush();
select pg_temp.adm();
select is((select pg_temp.rep(id) from app.operacion where idempotency_key = 'sin-1'), 'ADM 5.00 | FAS 3.00', 'y sale');

-- Un solo precio desde 2023, sin sucesor, cobrando gestiones pasadas.
select public.guardar_centro_costo(c, c, '2022-01-01') from unnest(array['NA', 'NB', 'NC']) c;
select public.guardar_concepto('NIV2', 'NIV2', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('NIV2', '2023-01-01', 90);
select pg_temp.con();
create function pg_temp.regla_niv2(p_f date, p jsonb) returns uuid language sql as $$
  select public.guardar_regla('NIV2', 'entrada', null, p_f, jsonb_build_array(jsonb_build_object('lado', 'debe', 'caja', 'origen', 'importe', 'total'),
    jsonb_strip_nulls(jsonb_build_object('lado', 'haber', 'cuenta', '41', 'importe', 'total', 'fondos', p)))) $$;
select pg_temp.regla_niv2('2023-01-01', null);
select pg_temp.regla_niv2('2026-06-01', '[{"fondo":"NA","importe":60},{"fondo":"NB","importe":30}]');
select pg_temp.regla_niv2('2027-02-01', '[{"fondo":"NA","importe":45},{"fondo":"NB","importe":45}]');
select public.fijar_uso_concepto('nivelacion', 'NIV2');
select is(pg_temp.nivelar(80, 'uni1', '7201UNI', 2024), 'NA 360.00 | NB 360.00', 'la regla de 2024 no reparte: la de hoy, que suma');
select is(pg_temp.nivelar(81, 'uni2', '7202UNI', 2026), 'NA 480.00 | NB 240.00', 'precio vigente de 2026 con la regla corregida después: la que regía en su fecha');
select pg_temp.con();
select pg_temp.regla_niv2('2028-01-01', '[{"fondo":"NA","importe":10},{"fondo":"NC","importe":80}]');
select is(pg_temp.nivelar(82, 'uni3', '7203UNI', 2024), 'NA 360.00 | NB 360.00', 'una regla programada a futuro no cambia nada');
-- Se cierra un fondo de la regla de 2026 y la de hoy reparte entre otros.
select pg_temp.con();
select set_config('test.hoy', '2027-12-24', true);
select pg_temp.regla_niv2('2027-12-24', '[{"fondo":"NA","importe":70},{"fondo":"NC","importe":20}]');
select public.cerrar_centro_costo((select id from app.centro_costo where codigo = 'NB' and org_id = pg_temp.org()), '2027-12-23', 'fin');
select is(pg_temp.nivelar(83, 'uni4', '7204UNI', 2026), 'NA 560.00 | NC 160.00', 'la regla de su fecha usa un fondo cerrado: la de hoy, que suma');
select pg_temp.con();
select set_config('test.hoy', '2027-12-25', true);
select pg_temp.regla_niv2('2027-12-25', '[{"fondo":"NA","importe":50},{"fondo":"NC","importe":20}]');
select is(pg_temp.nivelar(84, 'uni5', '7205UNI', 2026), 'pendiente', 'y si la de hoy tampoco suma, pendiente');
select matches((select motivo from app.operacion_motivo where operacion_id = pg_temp.op(84)),
  'suma Bs 70.00 por unidad y el precio cobrado es Bs 90.00: crea una versión de la regla', 'con qué corregir');
select pg_temp.con();
select public.fijar_uso_concepto('nivelacion', 'NIVEL');

-- Importe libre: el reparto guardado de cuando tenía precio no ata el fondo.
select public.guardar_centro_costo('LB', 'LB', '2022-01-01');
select public.guardar_concepto('LIB', 'LIB', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_regla('LIB', 'entrada', null, '2022-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]}]');
select pg_temp.con();
select public.guardar_tarifa('LIB', '2026-01-01', 10, false, '[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]');
select public.guardar_tarifa('LIB', '2025-01-01', 8, false, '[{"fondo":"ADM","importe":5},{"fondo":"LB","importe":3}]');
select pg_temp.con();
create function pg_temp.cerrar_lb() returns text language sql as $$
  select pg_temp.err(format('select public.cerrar_centro_costo(%L, ''2027-12-24'', ''fin'')', (select id from app.centro_costo where codigo = 'LB' and org_id = pg_temp.org()))) $$;
select matches(pg_temp.cerrar_lb(), '^P0001: el fondo reparte un precio guardado \(LIB', 'con precio, ata el fondo');
-- Para pasar a importe libre la regla deja de repartir.
select public.guardar_regla('LIB', 'entrada', null, '2027-12-25',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select pg_temp.con();
select public.guardar_concepto('LIB', 'LIB', 'ingreso_restringido', 'NV', null, false, true, true, '{ADM,CON}');
select is(pg_temp.cerrar_lb(), 'ok', 'sin precio (importe libre), no');

-- Cobro anulado: no cuenta como cobro a ese precio.
select public.guardar_concepto('ANU', 'ANU', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_regla('ANU', 'entrada', null, '2022-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]}]');
select pg_temp.con();
select public.guardar_tarifa('ANU', '2027-12-01', 10, false, '[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]');
select pg_temp.con();
select pg_temp.pas('anu-1', '2027-12-25', 'ANU');
create function pg_temp.anu() returns text language sql as $$ select pg_temp.tar('2027-12-01', 12, 8, 4, 'FAS', 'ANU') $$;
select pg_temp.con();
select matches(pg_temp.anu(), '^P0001: hay operaciones', 'con el cobro vivo, no');
select pg_temp.con();
select app.anular_operacion((select id from app.operacion where idempotency_key = 'anu-1'), '2027-12-25', 'prueba'), pg_temp.flush();
select pg_temp.con();
select is(pg_temp.anu(), 'ok', 'anulado, el precio se corrige');
select pg_temp.con();
select is(pg_temp.pas('anu-2', '2027-12-25', 'ANU'), 'ADM 8.00 | FAS 4.00', 'con la versión de hoy');
select set_config('test.hoy', '2027-06-01', true);

-- Con otro precio ya programado a futuro, el vigente sigue siendo vigente: no guarda reparto y cambia la regla de hoy.
select public.guardar_concepto('FUT', 'FUT', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_regla('FUT', 'entrada', null, '2022-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]}]');
select pg_temp.con();
select public.guardar_tarifa('FUT', '2027-01-01', 10, false, '[{"fondo":"ADM","importe":6},{"fondo":"FAS","importe":4}]');
select public.guardar_tarifa('FUT', '2028-01-01', 12, false, '[{"fondo":"ADM","importe":8},{"fondo":"FAS","importe":4}]');
select is(pg_temp.tar('2027-01-01', 10, 7, 3, 'FAS', 'FUT'), 'ok', 'el vigente con uno futuro cargado se corrige');
select is((select concat_ws(' ', coalesce(t.reparto::text, 'sin reparto'), (select string_agg(f.importe::int::text, '/' order by c.codigo)
    from app.regla_contable r join app.regla_linea l on l.regla_id = r.id join app.regla_linea_fondo f on f.regla_linea_id = l.id
    join app.centro_costo c on c.id = f.centro_costo_id
    where r.concepto_id = t.concepto_id and r.reemplazada_en is null and r.vigente_desde = current_setting('test.hoy')::date))
  from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = 'FUT' and t.vigente_desde = '2027-01-01'),
  'sin reparto 7/3', 'sin reparto guardado, con la versión de la regla de hoy');

-- Al ganar sucesor, el precio que regía no pierde su reparto. Todo el mismo día, con una regla vieja que no suma esos importes.
create function pg_temp.concepto(p_c text) returns void language plpgsql as $$
begin
  perform pg_temp.adm();
  perform public.guardar_concepto(p_c, p_c, 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
  perform public.guardar_regla(p_c, 'entrada', null, '2022-01-01',
    '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":30},{"fondo":"FAS","importe":20}]}]');
  perform pg_temp.con();
end $$;
create function pg_temp.carga(p_f date, p numeric, p_a numeric, p_b numeric, p_fondo text, p_c text) returns void language plpgsql as $$
declare v text := pg_temp.tar(p_f, p, p_a, p_b, p_fondo, p_c);
begin if v <> 'ok' then raise exception '% %: %', p_c, p_f, v; end if; end $$;
create function pg_temp.guardados(p_c text) returns text language sql security definer as $$
  select string_agg(extract(year from t.vigente_desde) || ' ' || coalesce((select string_agg(trim_scale((x ->> 'importe')::numeric)::text, '/' order by x ->> 'fondo')
    from jsonb_array_elements(t.reparto) x), '-'), ' | ' order by t.vigente_desde)
  from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = p_c $$;
create function pg_temp.usa(p_c text) returns void language plpgsql as $$
begin perform pg_temp.adm(); perform public.fijar_uso_concepto('nivelacion', p_c); end $$;

select pg_temp.concepto('SUBE');
select pg_temp.carga('2024-01-01', 70, 45, 25, 'FAS', 'SUBE');
select pg_temp.carga('2025-01-01', 80, 50, 30, 'FAS', 'SUBE');
select is(pg_temp.guardados('SUBE'), '2024 45/25 | 2025 -', 'del más viejo al más nuevo: el anterior se queda con su reparto');
select pg_temp.usa('SUBE');
select is(pg_temp.nivelar(85, 'suc85', '7301SUC', 2024), 'ADM 360.00 | FAS 200.00', 'y 2024 sale asentado');

select pg_temp.concepto('IGUAL');
select pg_temp.carga('2024-01-01', 70, 45, 25, 'FAS', 'IGUAL');
select pg_temp.carga('2025-01-01', 70, 50, 20, 'FAS', 'IGUAL');
select pg_temp.usa('IGUAL');
select is(pg_temp.nivelar(86, 'suc86', '7302SUC', 2024), 'ADM 360.00 | FAS 200.00', 'mismo importe, otro reparto: no toma los fondos del nuevo');

select pg_temp.concepto('TRIO');
select pg_temp.carga('2023-01-01', 60, 40, 20, 'FAS', 'TRIO');
select pg_temp.carga('2024-01-01', 70, 45, 25, 'FAS', 'TRIO');
select pg_temp.carga('2025-01-01', 80, 50, 30, 'FAS', 'TRIO');
select is(pg_temp.guardados('TRIO'), '2023 40/20 | 2024 45/25 | 2025 -', 'tres precios seguidos: cada uno con el suyo');
select pg_temp.carga('2025-01-01', 80, 55, 25, 'FAS', 'TRIO');
select is(pg_temp.guardados('TRIO'), '2023 40/20 | 2024 45/25 | 2025 -', 'corregir el vigente no toca el anterior');

select pg_temp.concepto('BAJA');
select pg_temp.carga('2025-01-01', 80, 50, 30, 'FAS', 'BAJA');
select pg_temp.carga('2024-01-01', 70, 45, 25, 'FAS', 'BAJA');
select is(pg_temp.guardados('BAJA'), '2024 45/25 | 2025 -', 'del más nuevo al más viejo: igual');

-- Un precio futuro todavía no es sucesor, y corregir un precio que ya existe no le pasa su reparto al anterior.
select pg_temp.concepto('FUTU');
select pg_temp.carga('2024-01-01', 70, 45, 25, 'FAS', 'FUTU');
select pg_temp.carga('2028-01-01', 70, 50, 20, 'FAS', 'FUTU');
select is(pg_temp.guardados('FUTU'), '2024 - | 2028 -', 'con el sucesor a futuro, el vigente sigue sin reparto guardado');
select set_config('test.hoy', '2028-01-02', true);
select pg_temp.carga('2028-01-01', 70, 55, 15, 'FAS', 'FUTU');
select is(pg_temp.guardados('FUTU'), '2024 - | 2028 -', 'corregir no es dar sucesor');
select set_config('test.hoy', '2027-06-01', true);
-- Si la regla de la fecha del precio ya suma su importe, esa sigue mandando: tener sucesor no cambia los fondos.
select pg_temp.concepto('HIST');
select pg_temp.con();
select public.guardar_regla('HIST', 'entrada', null, '2024-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":45},{"fondo":"FAS","importe":25}]}]');
select pg_temp.con();
select pg_temp.carga('2024-01-01', 70, 60, 10, 'FAS', 'HIST');
select pg_temp.carga('2025-01-01', 80, 50, 30, 'FAS', 'HIST');
select pg_temp.usa('HIST');
select is(pg_temp.nivelar(87, 'suc87', '7303SUC', 2024), 'ADM 360.00 | FAS 200.00', 'la regla de su fecha');

-- Una regla que reparte distinto en cada línea no impide corregir un precio viejo: ahí no se toca ninguna regla.
select pg_temp.concepto('DOS');
select pg_temp.carga('2024-01-01', 70, 45, 25, 'FAS', 'DOS');
select pg_temp.carga('2025-01-01', 80, 50, 30, 'FAS', 'DOS');
select pg_temp.con();
select public.guardar_regla('DOS', 'entrada', null, '2027-06-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":50},{"fondo":"FAS","importe":30}]},
    {"lado":"debe","cuenta":"42","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":40},{"fondo":"FAS","importe":40}]}]');
select pg_temp.con();
select is(pg_temp.tar('2024-01-01', 70, 40, 30, 'FAS', 'DOS'), 'ok', 'el precio viejo se corrige');
select matches(pg_temp.tar('2025-01-01', 80, 55, 25, 'FAS', 'DOS'), '^P0001: la regla de DOS reparte distinto', 'el vigente sigue protegido');
select pg_temp.usa('NIVEL');

-- ============================================================ volqueta: un pago por gestión
select pg_temp.veh('vol', 'volqueta', '8001VOL');
select pg_temp.veh('vol1', 'volqueta', '8002VOL');
select pg_temp.veh('volm', 'volqueta', '8003VOL');
select pg_temp.con();
select pg_temp.antes('vol', 2023);
select pg_temp.prev('vol', g, 0) from generate_series(2024, 2026) g;
select pg_temp.antes('vol1');
select pg_temp.prev('vol1', 2026, 0);
select pg_temp.antes('volm');
select matches(pg_temp.err($$select public.guardar_hojas_previas(pg_temp.v('volm'), 2026, 30, false, null)$$), '^P0001: la volqueta paga por año', 'una volqueta no anota semanas sueltas');
-- Cargadas cuando era hoja de ruta y cambiada después: no se sabe cuánto falta.
select public.guardar_vehiculo(pg_temp.v('volm'), null, null, 'hoja_ruta');
select pg_temp.prev('volm', 2026, 30);
select public.guardar_vehiculo(pg_temp.v('volm'), null, null, 'volqueta');
select pg_temp.aux();
select is((select concat_ws(' ', e ->> 'cobra', (select string_agg(concat_ws(':', d ->> 'gestion', d ->> 'estado', d ->> 'precio'), ' ' order by d ->> 'gestion') from jsonb_array_elements(e -> 'anual' -> 'debidas') d),
    jsonb_array_length(e -> 'semanas')) from (select public.cobro_vehiculo(pg_temp.v('vol')) as e) x),
  'frecuencia_anual 2024:falta:500.00 2025:falta:600.00 2026:falta:700.00 2027:falta:800.00 0', 'volqueta: debe tres gestiones y la actual, cada una a su precio, sin semanas');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(20), pg_temp.v('vol'), 2025, 600)$$), '^P0001: primero .*2024', 'de la más antigua a la más nueva');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(20), pg_temp.v('vol'), 2024, 800)$$), '^P0001: el total cambió: ahora es Bs 500.00', 'no al precio de hoy');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(20), pg_temp.v('vol'), 2024, 500), pg_temp.flush()$$, 'paga 2024');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(20), pg_temp.v('vol'), 2024, 500)$$, 'repetir la clave devuelve el mismo recibo');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(21), pg_temp.v('vol'), 2024, 500)$$), '^P0001: .*2024.*ya está pagada', 'no se cobra dos veces');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(22), pg_temp.v('vol'), 2025, 600), pg_temp.flush()$$, 'paga 2025');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(23), pg_temp.v('vol'), 2026, 700), pg_temp.flush()$$, 'paga 2026');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(24), pg_temp.v('vol'), 2027, 800), pg_temp.flush()$$, 'y la actual');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(25), pg_temp.v('vol'), 2029, 800)$$), '^P0001', 'una gestión que todavía no se cobra, no');
select matches(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(25), pg_temp.v('vol'), array[app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, 23)], 60)$$),
  '^P0001: el vehículo 8001VOL es volqueta', 'ni por semana');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(25), pg_temp.v('pc1'), 2026, 700)$$), '^P0001: .*camioneta', 'ni una camioneta por año');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('vol') and tipo = 'frecuencia_anual' and semana is null and anulada_por is null and cantidad = 1), 4, 'cuatro gestiones, un pago cada una');
select pg_temp.con();
select is(pg_temp.canaston(2026, 'vol'), 'no_corresponde', 'la volqueta no tiene Canastón');
select is((select f.estado || ':' || f.faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('vol'), 2026) f), 'al_dia:0', 'al día');
select matches(pg_temp.err($$select app.anular_operacion(pg_temp.op(23), '2027-06-01', 'prueba'), pg_temp.flush()$$), '^P0001: no se puede anular', 'no se anula 2026 con 2027 pagada');
select lives_ok($$select app.anular_operacion(pg_temp.op(24), '2027-06-01', 'prueba'), pg_temp.flush()$$, 'se anula primero la más nueva');
select lives_ok($$select app.anular_operacion(pg_temp.op(23), '2027-06-01', 'prueba'), pg_temp.flush()$$, 'y después la anterior');
select is((select f.estado || ':' || f.faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('vol'), 2026) f), 'falta:1', '2026 vuelve a deberse');
select pg_temp.aux();
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(26), pg_temp.v('vol'), 2026, 700), pg_temp.flush()$$, 'y se vuelve a cobrar');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(27), pg_temp.v('vol1'), 2027, 800)$$), '^P0001: primero .*2026', 'con una sola gestión debida, igual de obligatoria');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(27), pg_temp.v('vol1'), 2026, 700), pg_temp.flush()$$, 'la paga');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(28), pg_temp.v('volm'), 2026, 700)$$), '^P0001: .*revisar', 'con 30 previas no se sabe cuánto falta: se revisa, no se cobra');
-- Una gestión que quedó completa con la regla de antes no se revisa ni se vuelve a cobrar.
select pg_temp.con();
select pg_temp.veh('volm2', 'hoja_ruta', '8004VOL');
select pg_temp.con();
select pg_temp.antes('volm2');
select pg_temp.prev('volm2', 2026, 40);
select pg_temp.aux();
select lives_ok($$select public.nivelar_hojas(pg_temp.k(29), pg_temp.v('volm2'), 2026, 720), pg_temp.flush()$$, 'como hoja de ruta completa 2026 con la nivelación');
select pg_temp.con();
select public.guardar_vehiculo(pg_temp.v('volm2'), null, null, 'volqueta');
select pg_temp.con();
select is((select f.estado || ':' || f.faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('volm2'), 2026) f), 'al_dia:0', 'al pasar a volqueta, esa gestión sigue al día');

-- ============================================================ feriados: fecha en que pasa el dinero a banco
select pg_temp.con();
select public.guardar_fecha_pase(false);
create function pg_temp.pase(p date) returns date language sql security definer as $$ select app.fecha_pase('aaaaaaaa-0000-0000-0000-000000000001', p) $$;
select is(pg_temp.pase('2027-06-01'), date '2027-06-02', 'sin feriados: el día siguiente');
select lives_ok($$select public.guardar_feriados('[{"fecha":"2027-06-02","nombre":"Feriado ficticio"}]')$$, 'la contadora carga un feriado');
select is(pg_temp.pase('2027-06-01'), date '2027-06-03', 'un feriado suelto');
select public.guardar_feriados('[{"fecha":"2027-06-03","nombre":"Puente ficticio"},{"fecha":"2027-06-05","nombre":"Sábado ficticio"}]');
select is(pg_temp.pase('2027-06-01'), date '2027-06-04', 'dos seguidos');
select is(pg_temp.pase('2027-06-04'), date '2027-06-06', 'feriado en sábado y el domingo cuenta: pasa el domingo');
select public.guardar_fecha_pase(true);
select is(pg_temp.pase('2027-06-04'), date '2027-06-07', 'feriado y domingo seguidos');
select public.guardar_feriados('[{"fecha":"2027-06-30","nombre":"Fin de mes"},{"fecha":"2027-12-31","nombre":"Fin de año"},{"fecha":"2028-01-01","nombre":"Año Nuevo"}]');
select is(pg_temp.pase('2027-06-29'), date '2027-07-01', 'cruza de mes');
select is(pg_temp.pase('2027-12-30'), date '2028-01-03', 'cruza de año: dos feriados y un domingo');
select matches(pg_temp.err($$select public.guardar_feriados('[{"fecha":"2027-06-08","nombre":"x"}]')$$), '^P0001: Escribe el nombre', 'nombre muy corto');
select matches(pg_temp.err($$select public.guardar_feriados('[{"fecha":"08/06/2027","nombre":"Feriado"}]')$$), '^P0001: Cada feriado lleva una fecha', 'fecha mal escrita');
select matches(pg_temp.err($$select public.guardar_feriados('[]')$$), '^P0001: Indica de 1 a 60', 'lista vacía');
select lives_ok($$select public.guardar_feriados('[{"fecha":"2027-06-02","nombre":"Nombre corregido"}]')$$, 'volver a guardar corrige el nombre');
select is((select nombre from public.v_feriados where fecha = '2027-06-02'), 'Nombre corregido', 'una fila por fecha');
select matches(pg_temp.err($$select public.borrar_feriado('2027-06-01')$$), '^P0001: Solo se borran', 'hoy o antes no se borra');
select lives_ok($$select public.borrar_feriado('2027-06-02')$$, 'uno futuro sí');
select is(pg_temp.pase('2027-06-01'), date '2027-06-02', 'y el pase vuelve');
select matches(pg_temp.err($$select public.borrar_feriado('2027-06-02')$$), '^P0002', 'ya no está');
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_feriados('[{"fecha":"2027-06-09","nombre":"Feriado"}]')$$), '^42501', 'AUX no carga feriados');
select matches(pg_temp.err($$select public.borrar_feriado('2027-06-05')$$), '^42501', 'ni los borra');
-- El feriado no bloquea el cobro.
select set_config('test.hoy', '2027-06-05', true);
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(31), pg_temp.v('vol1'), 2027, 800), pg_temp.flush()$$, 'en feriado se cobra igual');
select pg_temp.con();
select is((select count(*)::int from app.audit_log where org_id = pg_temp.org() and tabla = 'feriado' and accion = 'DELETE'), 1, 'borrar un feriado queda en la bitácora');

-- ============================================================ semana 52: no se nivela la gestión en curso con su 52 por vender
select set_config('test.hoy', '2027-12-22', true);
select pg_temp.con();
select pg_temp.veh('s52', 'hoja_ruta', '9001SEM');
select pg_temp.veh('r52', 'radio_movil', '9002SEM');
select pg_temp.con();
select pg_temp.antes(x), pg_temp.prev(x, 2026, 52), pg_temp.prev(x, 2027, 39) from unnest(array['s52', 'r52']) x;
select pg_temp.aux();
select matches((select concat_ws(' ', n ->> 'antes52', n ->> 'faltante', n ->> 'motivo') from (select public.cobro_vehiculo(pg_temp.v('s52')) -> 'nivelacion' as n) x),
  '^true 13 primero vende la hoja de la semana 52 de 2027', 'la pantalla lleva a vender primero la hoja');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(50), pg_temp.v('s52'), 2027, 1300)$$), '^P0001: primero vende la hoja de la semana 52 de 2027', 'y la base no deja nivelar');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(50), pg_temp.v('r52'), 2027, 650)$$), '^P0001: la frecuencia no se nivela', 'el radiomóvil no se nivela');
select lives_ok($$select public.cobrar_hojas(pg_temp.k(51), pg_temp.v('s52'), array[app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, 52)], null, 90, 0), pg_temp.flush()$$, 'se vende la 52');
select is((select concat_ws(' ', n ->> 'faltante', n ->> 'antes52') from (select public.cobro_vehiculo(pg_temp.v('s52')) -> 'nivelacion' as n) x), '12', 'quedan 40, le faltan 12: completa las 52');
select lives_ok($$select public.nivelar_hojas(pg_temp.k(50), pg_temp.v('s52'), 2027, 1200), pg_temp.flush()$$, 'y ahí se nivela');

-- ============================================================ cambio de modalidad con la gestión cubierta para la de hoy
select pg_temp.con();
select pg_temp.veh('cam48', 'radio_movil', '9003CAM');
select pg_temp.con();
select pg_temp.antes('cam48', 2026);
select pg_temp.aux();
select pg_temp.comprar(52, 'cam48', 48);
select pg_temp.con();
select public.guardar_vehiculo(pg_temp.v('cam48'), null, null, 'hoja_ruta');
select pg_temp.con();
select is((select f.estado || ':' || f.faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('cam48'), 2027) f), 'revisar:4',
  'radiomóvil con 48 de 52 que pasa a hoja de ruta: no está al día');
-- Cobrar lo que falta sin anular recibos válidos: se vuelve a la modalidad anterior, se cobran las semanas atrasadas y se cambia de nuevo.
select set_config('test.hoy', '2028-01-05', true);
select pg_temp.con();
select public.guardar_vehiculo(pg_temp.v('cam48'), null, null, 'radio_movil');
select pg_temp.aux();
select lives_ok($$select public.cobrar_frecuencias(pg_temp.k(71), pg_temp.v('cam48'),
  (select array_agg(app.lunes_de(pg_temp.org(), 2027, n)) from generate_series(49, 52) n), 200), pg_temp.flush()$$,
  'con la modalidad anterior se cobran sus semanas 49 a 52 de 2027 como frecuencia');
select pg_temp.con();
select public.guardar_vehiculo(pg_temp.v('cam48'), null, null, 'hoja_ruta');
select pg_temp.con();
select is((select f.estado || ':' || f.faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('cam48'), 2027) f), 'al_dia:0',
  'y de vuelta en hoja de ruta, 2027 está al día');
-- Perdonar: con solo pagos semanales de esa gestión se marca exenta sin anular nada.
select pg_temp.veh('per48', 'radio_movil', '9008PER');
select set_config('test.hoy', '2027-12-22', true);
select pg_temp.con();
select pg_temp.antes('per48', 2026);
select pg_temp.aux();
select pg_temp.comprar(72, 'per48', 48);
select pg_temp.con();
select public.guardar_vehiculo(pg_temp.v('per48'), null, null, 'hoja_ruta');
select lives_ok($$select public.guardar_hojas_previas(pg_temp.v('per48'), 2027, 0, true, 'fixture: se perdona')$$, 'exenta sin anular los recibos');

-- ============================================================ huecos anteriores al sistema: no se piden
-- El sistema arrancó en 2027: de antes solo se sabe lo que se cargue.
update app.org set created_at = '2027-01-01' where id = pg_temp.org();
select pg_temp.veh('hue', 'hoja_ruta', '9004HUE');
select pg_temp.veh('vhue', 'volqueta', '9005HUE');
select pg_temp.con();
select pg_temp.prev('hue', 2023, 52), pg_temp.prev('hue', 2025, 40), pg_temp.prev('hue', 2026, 52);
select pg_temp.prev('vhue', 2023, 52), pg_temp.prev('vhue', 2025, 0), pg_temp.prev('vhue', 2026, 52);
select pg_temp.con();
select is((select string_agg(d.gestion || ':' || d.estado, ' ' order by d.gestion) from app.hojas_debidas(pg_temp.org(), pg_temp.v('hue'), 2027) d),
  '2025:falta', 'solo se debe la gestión cargada con faltante; el hueco de 2024 no se pide');
select pg_temp.aux();
select is((select concat_ws(' ', n ->> 'gestion', n ->> 'estado') from (select public.cobro_vehiculo(pg_temp.v('hue')) -> 'nivelacion' as n) x), '2025 falta', 'la pantalla cobra lo cargado');
select lives_ok($$select public.nivelar_hojas(pg_temp.k(53), pg_temp.v('hue'), 2025, 640)$$, 'se nivela sin pedir el hueco');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(54), pg_temp.v('vhue'), 2025, 600)$$, 'la volqueta igual');

-- ============================================================ anular atrás con una frecuencia anual posterior
select pg_temp.con();
update app.org set created_at = '2020-01-01' where id = pg_temp.org();
select pg_temp.veh('atr', 'radio_movil', '9006ATR');
select pg_temp.con();
select pg_temp.antes('atr', 2026);
select pg_temp.aux();
select pg_temp.comprar(55, 'atr', 52);
select pg_temp.con();
select public.guardar_vehiculo(pg_temp.v('atr'), null, null, 'volqueta');
select pg_temp.aux();
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(56), pg_temp.v('atr'), 2028, 800), pg_temp.flush()$$, 'paga 2028 por año');
select pg_temp.con();
select matches(pg_temp.err($$select app.anular_operacion(pg_temp.op(55), '2027-12-22', 'prueba'), pg_temp.flush()$$),
  '^P0001: no se puede anular: la gestión 2027 quedaría sin completar y ya pagó la frecuencia anual de la 2028', 'no se anulan las semanas de 2027');

-- ============================================================ volqueta con la anual pagada que pasa a hoja de ruta
select pg_temp.veh('vh', 'volqueta', '9007VOL');
select pg_temp.con();
select pg_temp.antes('vh', 2026);
select pg_temp.aux();
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(57), pg_temp.v('vh'), 2027, 800), pg_temp.flush()$$, 'paga 2027 por año');
select pg_temp.con();
select public.guardar_vehiculo(pg_temp.v('vh'), null, null, 'hoja_ruta');
select pg_temp.aux();
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(58), pg_temp.v('vh'), array[app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, 52)], null, 90, 0)$$),
  '^P0001: el vehículo 9007VOL ya pagó toda la gestión 2027 con la frecuencia anual \(recibo FR .*primero hay que anular ese recibo', 'dice qué hay que anular');

-- ============================================================ la fecha del precio solo la pone la base
select pg_temp.con();
create function pg_temp.fp() returns text language plpgsql as $$
declare v_r text; v_op uuid := (select o.id from app.operacion o where o.idempotency_key = 'con-1');
begin
  begin
    insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, centro_costo_id, fecha_precio)
    select l.org_id, l.operacion_id, 2, l.concepto_id, 1, l.precio, l.precio, l.centro_costo_id, '2000-01-01' from app.operacion_linea l where l.operacion_id = v_op;
    select coalesce(l.fecha_precio::text, 'sin fecha') into v_r from app.operacion_linea l where l.operacion_id = v_op and l.n = 2;
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v_r;
end $$;
select is(pg_temp.fp(), 'sin fecha', 'una fecha de precio mandada desde fuera se descarta');

select * from finish();
rollback;
