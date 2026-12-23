-- Camionetas: semanas por adelantado hasta fin del mes siguiente (20270110200000_camioneta_mes).
-- Gestión 2026: semana 1 el lunes 29-dic-2025 (la 49 es el 30-nov y la 52 el 21-dic). Gestión 2027: semana 1 el 28-dic-2026.
begin;
select plan(40);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2026-11-04', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2025-06-01');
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
select public.abrir_gestion(y) from generate_series(2025, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingreso', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON,AUX}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV'), ('FRSEM', 'FR'), ('FRCAM', 'FR'), ('FRANU', 'FR')) c (c, s);
select pg_temp.con();
select public.guardar_tarifa(c, f::date, p) from (values ('HOJA', '2025-01-01', 90), ('NIVEL', '2025-01-01', 90), ('FRSEM', '2025-01-01', 54),
  ('FRCAM', '2025-01-01', 70), ('FRCAM', '2027-01-01', 80), ('FRANU', '2025-01-01', 2000)) t (c, f, p);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIVEL', 'FRSEM', 'FRCAM', 'FRANU']) c;
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL'), ('frecuencia_semanal', 'FRSEM'),
  ('frecuencia_camioneta', 'FRCAM'), ('frecuencia_anual', 'FRANU')) x (u, c);

insert into ids select 'per', public.guardar_persona(null, 'S-001', 'Nora Vargas', '1234567', 'natural');
-- Todos exentos de 2025; p_2026: semanas pagadas de 2026 en el sistema anterior.
create function pg_temp.veh(p_k text, p_modalidad text, p_placa text, p_2026 int) returns void language plpgsql as $$
begin
  perform pg_temp.adm();
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('per'), date '2025-01-01');
  update app.vehiculo set created_at = '2025-01-15' where id = pg_temp.v(p_k);
  perform pg_temp.con();
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2025, 0, true, 'fixture');
  if p_2026 is not null then perform public.guardar_hojas_previas(pg_temp.v(p_k), 2026, p_2026, false, null); end if;
end $$;
select pg_temp.veh('nov', 'camioneta', '1001CAM', 40);
select pg_temp.veh('dic', 'camioneta', '1002CAM', 48);
select pg_temp.veh('jun', 'camioneta', '1003CAM', 48);
select pg_temp.veh('cam', 'camioneta', '1004CAM', 52);
select pg_temp.veh('ret', 'camioneta', '1008CAM', 0);
select pg_temp.veh('rad', 'radio_movil', '1005RAD', 52);
select pg_temp.veh('hoj', 'hoja_ruta', '1006HOJ', 52);
select pg_temp.veh('vol', 'volqueta', '1007VOL', 52);

create function pg_temp.sem(p_k text) returns table (lunes date, gestion int, semana int, recibo text, adelantada boolean, bloqueo text) language sql as $$
  select (s ->> 'lunes')::date, (s ->> 'gestion')::int, (s ->> 'semana')::int, s ->> 'recibo', coalesce((s ->> 'adelantada')::boolean, false), s ->> 'bloqueo'
  from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_k)) -> 'semanas') s $$;
create function pg_temp.cobrar(p_clave int, p_veh text, p_total numeric, variadic p_lunes date[]) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_frecuencias(pg_temp.k(p_clave), pg_temp.v(p_veh), p_lunes, p_total);
  perform pg_temp.flush();
  return v;
end $$;

-- ============================================================ noviembre: el adelanto no adelanta la nivelación
select pg_temp.aux();
select is((select max(lunes) from pg_temp.sem('nov')), '2026-12-28'::date, '4-nov: hasta el último lunes de diciembre (ya es la semana 1 de 2027)');
select is(public.cobro_vehiculo(pg_temp.v('nov')) -> 'nivelacion' ->> 'gestion', '2025', 'el aviso sigue mirando la gestión anterior, no 2026');
select is(public.cobro_vehiculo(pg_temp.v('nov')) -> 'nivelacion' ->> 'bloquea', 'false', 'y no bloquea nada de 2026');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(1), pg_temp.v('nov'), 2026, 840)$$),
  '^P0001: solo se pueden nivelar gestiones anteriores a la 2026', 'la gestión en curso no se nivela antes de tiempo');
select is((select bloqueo from pg_temp.sem('nov') where gestion = 2027), 'Las semanas de 2027 se cobran cuando complete la gestión 2026: le faltan 12',
  'la semana de 2027 llega bloqueada con su motivo');

-- ============================================================ diciembre: la gestión siguiente
select set_config('test.hoy', '2026-12-02', true);
-- El calendario configurado de 2027 manda; 2028 se corre antes para que quepa.
select pg_temp.con();
select public.configurar_gestion_hojas(2028, '2028-01-03');
select public.configurar_gestion_hojas(2027, '2027-01-04');
select pg_temp.aux();
select is((select string_agg(lunes || ' ' || semana, ', ' order by lunes) from pg_temp.sem('dic') where gestion = 2027),
  '2027-01-04 1, 2027-01-11 2, 2027-01-18 3, 2027-01-25 4', 'con 2027 configurada desde el 4-ene, sus semanas salen del calendario');
select pg_temp.con();
select public.configurar_gestion_hojas(2027, '2026-12-28');
select pg_temp.aux();
select is((select max(lunes) from pg_temp.sem('dic')), '2027-01-25'::date, '2-dic: hasta el último lunes de enero');
select is((select count(*)::int from pg_temp.sem('dic') where gestion = 2027 and bloqueo like '%le faltan 4'), 5, 'con el mínimo sin completar, las 5 de 2027 bloqueadas');
select is((select count(*)::int from pg_temp.sem('dic') where gestion = 2026 and bloqueo is not null), 0, 'las de 2026 no');
select matches(pg_temp.err($$select pg_temp.cobrar(2, 'dic', 70, '2027-01-04')$$),
  '^P0001: al vehículo 1002CAM le faltan 4 semanas de la gestión 2026: primero hay que pagarlas', 'y al cobrarla dice lo mismo');
select lives_ok($$select pg_temp.cobrar(3, 'dic', 280, '2026-11-30', '2026-12-07', '2026-12-14', '2026-12-21')$$,
  'las de la gestión en curso se cobran: la 49 a la 52');
select is((select count(*)::int from pg_temp.sem('dic') where bloqueo is not null), 0, 'completa 2026, 2027 se desbloquea');
-- El precio de 80 desde el 1-ene todavía no rige: el día del cobro vale 70.
select matches(pg_temp.err($$select pg_temp.cobrar(4, 'dic', 400, '2026-12-28', '2027-01-04', '2027-01-11', '2027-01-18', '2027-01-25')$$),
  '^P0001: el total cambió: ahora es Bs 350', 'un total distinto se rechaza');
select lives_ok($$select pg_temp.cobrar(4, 'dic', 350, '2026-12-28', '2027-01-04', '2027-01-11', '2027-01-18', '2027-01-25')$$,
  'enero entero por adelantado, al precio del día del cobro');
select matches(pg_temp.err($$select pg_temp.cobrar(5, 'dic', 70, '2027-02-01')$$),
  '^P0001: la semana del 2027-02-01 aún no se puede cobrar: solo hasta el final del mes siguiente', 'febrero todavía no');
select pg_temp.adm();
select matches(pg_temp.err($$select app.anular_operacion((select id from app.operacion where grupo_id = pg_temp.k(3)), '2026-12-02', 'prueba'), pg_temp.flush()$$),
  '^P0001: no se puede anular', 'con enero pagado no se anula lo que dejaría 2026 incompleta');
select pg_temp.aux();
-- Junto: lo que falta de 2026 y enero en un solo cobro.
select lives_ok($$select pg_temp.cobrar(6, 'jun', 350, '2026-11-30', '2026-12-07', '2026-12-14', '2026-12-21', '2027-01-04')$$,
  'lo que falta de 2026 y una de 2027 en el mismo cobro');

-- ============================================================ junio 2027: el tope
select set_config('test.hoy', '2027-06-01', true);
select pg_temp.aux();
select is((select concat_ws(' ', max(lunes), count(*) filter (where adelantada)) from pg_temp.sem('cam')), '2027-07-26 8', 'camioneta: hasta el 26-jul, 8 por adelantado');
select is((select concat_ws(' ', max(lunes), count(*) filter (where adelantada)) from pg_temp.sem('rad')), '2027-06-07 0', 'radiomóvil: como antes, hasta la siguiente');
select is((select concat_ws(' ', max(lunes), count(*) filter (where adelantada)) from pg_temp.sem('hoj')), '2027-06-07 0', 'hoja de ruta: como antes');
select is((select count(*)::int from pg_temp.sem('vol')), 0, 'volqueta: sin semanas');
select matches(pg_temp.err($$select pg_temp.cobrar(7, 'rad', 54, '2027-06-14')$$),
  '^P0001: la semana del 2027-06-14 aún no se puede cobrar: solo hasta la semana siguiente', 'radiomóvil no adelanta');
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(8), pg_temp.v('hoj'), array['2027-06-14']::date[], null, 90)$$),
  '^P0001: la semana del 2027-06-14 aún no se puede cobrar: solo hasta la semana siguiente', 'hoja de ruta tampoco');
select matches(pg_temp.err($$select pg_temp.cobrar(9, 'vol', 70, '2027-06-14')$$), '^P0001: la semana del 2027-06-14 aún no se puede cobrar', 'ni la volqueta');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(10), pg_temp.v('vol'), 2028, 2000)$$),
  '^P0001: la frecuencia anual de la gestión 2028 todavía no se cobra', 'ni la anual de la gestión siguiente');
select matches(pg_temp.err($$select pg_temp.cobrar(11, 'cam', 80, '2027-08-02')$$),
  '^P0001: la semana del 2027-08-02 aún no se puede cobrar: solo hasta el final del mes siguiente', 'camioneta: el 2-ago todavía no');

select pg_temp.aux();
create temp table antes as select debe from public.frecuencias_pendientes() where vehiculo_id = pg_temp.v('cam');
select is((select debe from antes), 23, 'debe de la 1 a la 23 (la actual)');
select lives_ok($$select pg_temp.cobrar(12, 'cam', 80, '2027-07-26')$$, 'la última permitida se cobra sola');
create temp table mes as select pg_temp.cobrar(13, 'cam', 320, '2027-07-05', '2027-07-12', '2027-07-19', '2027-06-28') as r;
select is((select concat_ws(' ', jsonb_array_length(r -> 'recibos'), r -> 'recibos' -> 0 ->> 'cantidad', jsonb_array_length(r -> 'recibos' -> 0 -> 'semanas'), r ->> 'total') from mes),
  '1 4 4 320.00', 'varias semanas futuras salen en un solo recibo');
select set_config('test.hoy', '2027-06-09', true);
select is(pg_temp.cobrar(13, 'cam', 320, '2027-07-05', '2027-07-12', '2027-07-19', '2027-06-28'), (select r from mes), 'el reintento con la misma clave devuelve lo mismo');
select set_config('test.hoy', '2027-06-01', true);
select is((select debe from public.frecuencias_pendientes() where vehiculo_id = pg_temp.v('cam')), 23, 'lo pagado por adelantado no cambia lo que debe hoy');
select is((select count(*)::int from pg_temp.sem('cam') where recibo is not null), 5, 'las cinco figuran pagadas');

select pg_temp.adm();
create temp table kdx as select public.kardex_vehiculo(pg_temp.v('cam'), 2027) as j;
select is((select concat_ws(' ', j -> 'resumen' ->> 'compradas', j -> 'resumen' ->> 'sin_comprar', j -> 'resumen' ->> 'por_venir') from kdx), '5 23 24',
  'kardex: las futuras pagadas salen compradas y no tocan lo que está sin pagar');
select is((select concat_ws(' ', v ->> 'compradas', v ->> 'sin_comprar') from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') v
  where v ->> 'vehiculo_id' = pg_temp.v('cam')::text), '0 23', 'semanas sin comprar: solo cuenta las transcurridas');

select lives_ok($$select public.anular_recibos(array(select (x ->> 'operacion_id')::uuid from mes, jsonb_array_elements(r -> 'recibos') x), 'prueba'), pg_temp.flush()$$,
  'el recibo del mes se anula');
select pg_temp.aux();
select is((select count(*)::int from pg_temp.sem('cam') where recibo is not null), 1, 'y libera sus semanas');
select lives_ok($$select pg_temp.cobrar(14, 'cam', 320, '2027-07-05', '2027-07-12', '2027-07-19', '2027-06-28')$$, 'que se pueden volver a cobrar');

-- Vuelta tras un año sin pagar: el adelanto no cambia qué se exige.
select pg_temp.aux();
select public.nivelar_hojas(pg_temp.k(15), pg_temp.v('ret'), 2026, 3640), pg_temp.flush();
select is((select concat_ws(' ', count(*), max(s ->> 'lunes'), count(*) filter (where s ? 'adelantada')) from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('ret')) -> 'semanas') s
  where (s ->> 'exigida')::boolean), '22 2027-05-24 0', 'se exigen las 22 transcurridas, ninguna futura');
select matches(pg_temp.err($$select pg_temp.cobrar(16, 'ret', 80, '2027-07-26')$$), '^P0001: .*para volver paga también.*faltan 22',
  'y pagar solo un adelanto no las salta');

-- El radiomóvil no lleva las claves nuevas: su respuesta es la de antes.
select is((select count(*)::int from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('rad')) -> 'semanas') s where s ?| array['adelantada', 'bloqueo']), 0,
  'radiomóvil: la respuesta no cambia');

select * from finish();
rollback;
