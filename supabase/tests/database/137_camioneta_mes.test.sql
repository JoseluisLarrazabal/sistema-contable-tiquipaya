-- Camionetas: semanas por adelantado hasta fin del mes siguiente, sin cruzar de año ni de gestión (20270110200000_camioneta_mes).
-- Gestión 2026: semana 1 el lunes 29-dic-2025 (la 49 es el 30-nov y la 52 el 21-dic). Gestión 2027: semana 1 el 28-dic-2026.
begin;
select plan(48);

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

create function pg_temp.sem(p_k text) returns table (lunes date, gestion int, semana int, recibo text, adelantada boolean) language sql as $$
  select (s ->> 'lunes')::date, (s ->> 'gestion')::int, (s ->> 'semana')::int, s ->> 'recibo', coalesce((s ->> 'adelantada')::boolean, false)
  from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_k)) -> 'semanas') s $$;
create function pg_temp.cobrar(p_clave int, p_veh text, p_total numeric, variadic p_lunes date[]) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_frecuencias(pg_temp.k(p_clave), pg_temp.v(p_veh), p_lunes, p_total);
  perform pg_temp.flush();
  return v;
end $$;

-- ============================================================ el tope, fecha por fecha: nunca más de 53 ni de otra gestión
select is((select concat_ws(' ', max(n), min(n) > 0) from (select count(*) as n from generate_series(date '2025-12-29', date '2027-12-31', '1 day') d
    cross join lateral app.semanas_vendibles(pg_temp.org(), 'frecuencia_camioneta', d::date) v group by d) x),
  '53 t', 'en dos años, día por día, nunca se ofrecen más de 53 semanas (app.cobrar no acepta más)');
select is((select count(*)::int from generate_series(date '2025-12-29', date '2027-12-31', '1 day') d
    cross join lateral app.semanas_vendibles(pg_temp.org(), 'frecuencia_camioneta', d::date) v
    where v.lunes not in (select c.lunes from app.semanas_cobrables(pg_temp.org(), d::date) c)
      and (v.gestion is distinct from (select c.gestion from app.semanas_cobrables(pg_temp.org(), d::date) c where c.actual)
        or v.lunes >= date_trunc('year', d) + interval '1 year' or v.lunes >= date_trunc('month', d) + interval '2 months')), 0,
  'lo adelantado es siempre de la gestión actual, de este año y no pasa del mes siguiente');

-- Una gestión que termina en enero (calendario puesto a mano, sin correr las siguientes): el adelanto se corta en el 1-ene.
insert into app.gestion_hojas (org_id, gestion, inicio) values (pg_temp.org(), 2027, '2027-01-11');
select is((select concat_ws(' ', max(lunes), max(gestion)) from app.semanas_vendibles(pg_temp.org(), 'frecuencia_camioneta', '2027-12-01')), '2027-12-27 2027',
  '1-dic-2027: la semana del 3-ene-2028 es de la misma gestión pero de otro año: no se vende');
-- Entre dos gestiones (2027 empieza el 4-ene): no hay semana actual y no hay adelanto.
update app.gestion_hojas set inicio = '2027-01-04' where org_id = pg_temp.org() and gestion = 2027;
select is((select concat_ws(' ', max(lunes), count(*) filter (where actual), count(*) filter (where adelantada))
  from app.semanas_vendibles(pg_temp.org(), 'frecuencia_camioneta', '2026-12-30')), '2027-01-04 0 1', 'entre dos gestiones solo queda la siguiente');
select is((select count(*)::int from app.semanas_vendibles(pg_temp.org(), 'frecuencia_camioneta', '2026-12-30')),
  (select count(*)::int from app.semanas_cobrables(pg_temp.org(), '2026-12-30')), 'las mismas que para los demás');
select pg_temp.con();
select public.configurar_gestion_hojas(2027, '2026-12-28');

-- ============================================================ noviembre: las atrasadas se cobran en orden, sin nivelación
select pg_temp.aux();
select is((select concat_ws(' ', max(lunes), max(gestion)) from pg_temp.sem('nov')), '2026-12-21 2026', '4-nov: hasta la última semana de 2026');
select is(public.cobro_vehiculo(pg_temp.v('nov')) -> 'nivelacion', null, 'la frecuencia no lleva aviso de nivelación');
select is((select count(*)::int from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('nov')) -> 'semanas') s where (s ->> 'debe')::boolean), 4,
  'las 4 transcurridas sin pagar (41 a 44) llegan como atrasadas');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(1), pg_temp.v('nov'), 2026, 840)$$),
  '^P0001: la frecuencia no se nivela', 'la frecuencia no se nivela');

-- ============================================================ diciembre: el adelanto no cruza de año
select set_config('test.hoy', '2026-12-02', true);
select is((select concat_ws(' ', max(lunes), max(gestion)) from pg_temp.sem('dic')), '2026-12-21 2026', '2-dic: ninguna semana de enero');
select matches(pg_temp.err($$select pg_temp.cobrar(2, 'dic', 70, '2027-01-04')$$),
  '^P0001: la semana del 2027-01-04 aún no se puede cobrar: solo hasta el final del mes siguiente, sin pasar de año', 'enero no se cobra en diciembre');
select matches(pg_temp.err($$select pg_temp.cobrar(3, 'dic', 70, '2026-12-28')$$),
  '^P0001: la semana del 2026-12-28 aún no se puede cobrar', 'ni la semana 1 de 2027, aunque su lunes sea de diciembre');
select lives_ok($$select pg_temp.cobrar(4, 'dic', 280, '2026-11-30', '2026-12-07', '2026-12-14', '2026-12-21')$$,
  'las de la gestión en curso se cobran: la 49 a la 52');
-- En la semana 52 y en la 1 la «siguiente» es la de siempre y no hay más.
select set_config('test.hoy', '2026-12-23', true);
select is((select concat_ws(' ', max(lunes), count(*), count(*) filter (where adelantada)) from pg_temp.sem('dic')), '2026-12-28 5 1',
  '23-dic: las 4 pagadas y la siguiente; las 48 del sistema anterior no se deben y no se ofrecen');
select set_config('test.hoy', '2026-12-28', true);
select is((select concat_ws(' ', max(lunes), count(*) filter (where adelantada)) from pg_temp.sem('dic')), '2027-01-04 1', '28-dic: solo la siguiente');
select set_config('test.hoy', '2027-01-02', true);
select is((select max(lunes) from pg_temp.sem('dic')), '2027-02-22'::date, '2-ene: vuelve el adelanto, hasta fin de febrero');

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
select matches(pg_temp.err($$select pg_temp.cobrar(40, 'cam', 80, '2027-07-26')$$),
  '^P0001: el vehículo 1004CAM debe la semana 1 de 2027: la frecuencia se paga en orden', 'ni por adelantado se salta lo atrasado');
select pg_temp.cobrar(41, 'cam', 1760, variadic (select array_agg(app.lunes_de(pg_temp.org(), 2027, n) order by n) from generate_series(1, 22) n));
select matches(pg_temp.err($$select pg_temp.cobrar(42, 'cam', 80, '2027-07-26')$$),
  '^P0001: el vehículo 1004CAM debe la semana 23 de 2027', 'una semana futura sola no: primero la semana en curso');
select lives_ok($$select pg_temp.cobrar(12, 'cam', 320, '2027-05-31', '2027-06-07', '2027-06-14', '2027-06-21')$$, 'la semana en curso y las que siguen');
create temp table mes as select pg_temp.cobrar(13, 'cam', 320, '2027-07-05', '2027-07-12', '2027-07-19', '2027-06-28') as r;
select lives_ok($$select pg_temp.cobrar(42, 'cam', 80, '2027-07-26')$$, 'la última permitida se cobra sola con todo lo anterior pagado');
select is((select concat_ws(' ', jsonb_array_length(r -> 'recibos'), r -> 'recibos' -> 0 ->> 'cantidad', jsonb_array_length(r -> 'recibos' -> 0 -> 'semanas'), r ->> 'total') from mes),
  '1 4 4 320.00', 'varias semanas futuras salen en un solo recibo');
-- El reintento llega cuando esas semanas ya no se venden (la gestión siguiente): devuelve el recibo, no valida de nuevo.
select set_config('test.hoy', '2028-06-07', true);
select matches(pg_temp.err($$select pg_temp.cobrar(17, 'cam', 320, '2027-07-05', '2027-07-12', '2027-07-19', '2027-06-28')$$),
  '^P0001: la semana del 2027-06-28 no se debe', 'en 2028 esas semanas, ya pagadas, no se vuelven a vender');
select is(pg_temp.cobrar(13, 'cam', 320, '2027-07-05', '2027-07-12', '2027-07-19', '2027-06-28'), (select r from mes), 'el reintento con la misma clave devuelve lo mismo');
select set_config('test.hoy', '2027-06-01', true);
select is((select count(*)::int from public.frecuencias_pendientes() where vehiculo_id = pg_temp.v('cam')), 0, 'con la semana en curso pagada ya no está en la lista');
select is((select count(*)::int from pg_temp.sem('cam') where recibo is not null), 31, 'las 22 atrasadas, la actual y las ocho adelantadas figuran pagadas');

select pg_temp.adm();
create temp table kdx as select public.kardex_vehiculo(pg_temp.v('cam'), 2027) as j;
select is((select concat_ws(' ', j -> 'resumen' ->> 'compradas', j -> 'resumen' ->> 'sin_comprar', j -> 'resumen' ->> 'por_venir') from kdx), '31 0 21',
  'kardex: las futuras pagadas salen compradas y no tocan lo que está sin pagar');
select is((select count(*)::int from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') v
  where v ->> 'vehiculo_id' = pg_temp.v('cam')::text), 0, 'semanas sin comprar: con las transcurridas pagadas no figura');

-- Con semanas futuras pagadas la modalidad no cambia: quedarían al precio de camioneta y, en hoja de ruta, sin hoja.
select matches(pg_temp.err($$select public.guardar_vehiculo(pg_temp.v('cam'), null, null, 'hoja_ruta')$$),
  '^P0001: el vehículo pagó por adelantado hasta la semana 31 de 2027 \(recibo FR [0-9]+\): para cambiar la modalidad hay que anular primero ese recibo',
  'no cambia la modalidad');
select lives_ok($$select public.guardar_vehiculo(pg_temp.v('cam'), 'cam-b', null, 'camioneta')$$, 'los demás datos sí se guardan');
select lives_ok($$select public.anular_recibos(array(select (x ->> 'operacion_id')::uuid from mes, jsonb_array_elements(r -> 'recibos') x), 'prueba'), pg_temp.flush()$$,
  'el recibo del mes se anula');
select pg_temp.aux();
select is((select count(*)::int from pg_temp.sem('cam') where recibo is not null), 27, 'y libera sus semanas');
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_vehiculo(pg_temp.v('cam'), null, null, 'radio_movil')$$),
  '^P0001: el vehículo pagó por adelantado hasta la semana 31 de 2027', 'queda el otro recibo con la semana 31');
select public.anular_recibos(array(select id from app.operacion where grupo_id in (pg_temp.k(12), pg_temp.k(42))), 'prueba'), pg_temp.flush();
select lives_ok($$select pg_temp.cobrar(18, 'cam', 160, '2027-05-31', '2027-06-07')$$, 'la semana en curso y la siguiente, como cualquiera');
select lives_ok($$select public.guardar_vehiculo(pg_temp.v('cam'), null, null, 'radio_movil')$$, 'con lo pagado hasta la siguiente la modalidad cambia');
select public.guardar_vehiculo(pg_temp.v('cam'), null, null, 'camioneta');
select lives_ok($$select pg_temp.cobrar(14, 'cam', 480, '2027-07-05', '2027-07-12', '2027-07-19', '2027-06-28', '2027-06-14', '2027-06-21')$$, 'que se pueden volver a cobrar');

-- Vuelta tras un año sin pagar: primero lo de 2026, a su precio; el adelanto no salta lo atrasado.
select pg_temp.aux();
select pg_temp.cobrar(15, 'ret', 3640, variadic (select array_agg(app.lunes_de(pg_temp.org(), 2026, n) order by n) from generate_series(1, 52) n));
select is((select concat_ws(' ', count(*), max(s ->> 'lunes'), count(*) filter (where s ? 'adelantada')) from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('ret')) -> 'semanas') s
  where (s ->> 'debe')::boolean), '22 2027-05-24 0', 'quedan las 22 transcurridas de 2027 como atrasadas, ninguna futura');
select matches(pg_temp.err($$select pg_temp.cobrar(16, 'ret', 80, '2027-07-26')$$), '^P0001: el vehículo 1008CAM debe la semana 1 de 2027',
  'y pagar solo un adelanto no las salta');

-- El radiomóvil no lleva las claves nuevas: su respuesta es la de antes.
select is((select count(*)::int from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('rad')) -> 'semanas') s where s ? 'adelantada'), 0,
  'radiomóvil: la respuesta no cambia');

select * from finish();
rollback;
