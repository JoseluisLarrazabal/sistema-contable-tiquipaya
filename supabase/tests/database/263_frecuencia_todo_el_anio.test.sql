-- Una frecuencia se paga por adelantado toda la gestión desde Cobrar (31-dic, punto 16): radiomóvil, camioneta y volqueta.
-- Hoy, en la prueba: 31-dic-2026, que ya es la semana 1 de la gestión 2027.
begin;
select plan(10);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2026-12-31', true);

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
-- Exentos de 2026: no hay deuda cargada, que no es lo mismo que «no debe».
select pg_temp.veh('exc', 'camioneta', '1009CAM', null);
select pg_temp.veh('exh', 'hoja_ruta', '1010HOJ', null);
select public.guardar_hojas_previas(pg_temp.v(k), 2026, 0, true, 'lista sin llegar') from unnest(array['exc', 'exh']) k;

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

select pg_temp.aux();
select is((select concat_ws(' ', count(*) filter (where gestion = 2027), max(semana) filter (where gestion = 2027), count(*) filter (where adelantada)) from pg_temp.sem('rad')),
  '52 52 51', 'radiomóvil: se ofrecen las 52 semanas de 2027');
select is((select count(*)::int from pg_temp.sem('cam') where gestion = 2027), 52, 'camioneta: también');
create function pg_temp.todo(p_clave int, p_veh text, p_precio numeric) returns jsonb language sql as $$
  select pg_temp.cobrar(p_clave, p_veh, 52 * p_precio, variadic (select array_agg(lunes order by lunes) from pg_temp.sem(p_veh) where gestion = 2027)) $$;
select lives_ok($$select pg_temp.todo(1, 'rad', 54)$$, 'el radiomóvil paga las 52 de una vez');
select lives_ok($$select pg_temp.todo(2, 'cam', 70)$$, 'la camioneta, al precio de hoy');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(3), pg_temp.v('vol'), 2027, 2000)$$, 'la volqueta paga el año 2027');
select is((select count(*) filter (where recibo is not null) || ' ' || (select count(*) filter (where recibo is not null) from pg_temp.sem('cam')) from pg_temp.sem('rad')),
  '52 52', 'las dos quedan pagadas todo el año');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('vol') and gestion = 2027 and tipo = 'frecuencia_anual' and anulada_por is null), 1,
  'y la volqueta su gestión');
select is(public.cobro_vehiculo(pg_temp.v('rad')) -> 'anterior', '{"gestion": 2026, "estado": "al_dia", "faltante": 0}'::jsonb, 'y Cobrar dice que no debe nada de 2026');
select is(public.cobro_vehiculo(pg_temp.v('nov')) -> 'anterior', '{"gestion": 2026, "estado": "falta", "faltante": 12}'::jsonb, 'y cuántas debe quien pagó 40 de las 52');

select is((select string_agg(public.cobro_vehiculo(pg_temp.v(k)) #>> '{anterior,estado}', ' ' order by k) from unnest(array['exc', 'exh']) k), 'exento exento',
  'del exento, camioneta o de hoja de ruta, no se afirma que no debe');

select * from finish();
rollback;
