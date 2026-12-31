-- CEO y CTO, 31-dic: la búsqueda y el cobro dicen si el vehículo es doble herramienta, y el cobro trae los vehículos de su titular.
begin;
select plan(11);

insert into auth.users (id, email) select ('a0000000-0000-0000-0000-00000000000' || k)::uuid, k || '@test.local' from unnest(array['a', 'b', 'c', 'd', 'e', 'f']) k;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol)
select 'aaaaaaaa-0000-0000-0000-000000000001', ('a0000000-0000-0000-0000-00000000000' || k)::uuid, r::app.rol
from (values ('a', 'ADM'), ('b', 'FIS'), ('c', 'CON'), ('d', 'AUX'), ('e', 'SEC'), ('f', 'VEN')) v (k, r);
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;

select pg_temp.como('a');
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'lin', public.guardar_linea('L1', 'Línea ficticia');
-- Dos: titular y doble. Sola: un vehículo. SinTit: solo una doble (dato ambiguo, se muestra tal cual).
insert into ids select k, public.guardar_persona(null, c, n, d, 'natural') from (values
  ('dos', 'S-001', 'Rosa Ficticia', '1000001'), ('sola', 'S-002', 'Carla Ficticia', '1000002'), ('sintit', 'S-003', 'Mario Ficticio', '1000003')) v (k, c, n, d);
select public.afiliar(v, (select v from ids where k = 'lin'), date '2025-01-01') from ids where k in ('dos', 'sola', 'sintit');
insert into ids select k, public.registrar_vehiculo(c, 'hoja_ruta', (select v from ids where k = 'lin'), p, (select v from ids where k = t), date '2025-06-01', p_es_doble => e)
from (values ('tit', 'V1', '1001ABC', 'dos', false), ('doble', 'V2', '1002ABC', 'dos', true), ('solo', 'V3', '1003ABC', 'sola', false), ('huerfano', 'V4', '1004ABC', 'sintit', true)) v (k, c, p, t, e);

select public.registrar_vehiculo('V5', 'radio_movil', (select v from ids where k = 'lin'), '1005ABC',
  public.guardar_persona(null, 'S-004', 'Elena Ficticia', '1000004', 'natural'), date '2025-06-01', p_es_doble => true, p_nro_movil => '7');

create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.suyos(p text) returns text language sql as $$
  select coalesce(string_agg((s ->> 'vehiculo_codigo') || ':' || (s ->> 'es_doble') || ':' || (s ->> 'placa_actual'), ' ' order by n), '')
  from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p)) -> 'suyos') with ordinality x (s, n) $$;
create function pg_temp.doble(p text) returns text language sql as $$
  select coalesce(public.cobro_vehiculo(pg_temp.v(p)) -> 'vehiculo' ->> 'es_doble', '-') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

select pg_temp.como('d');
select is(pg_temp.doble('tit') || ' ' || pg_temp.doble('doble'), 'false true', 'el cobro dice cuál es titular y cuál doble');
select is(pg_temp.suyos('doble'), 'V1:false:1001ABC V2:true:1002ABC', 'trae todos los del titular, primero el vehículo titular');
select is(pg_temp.suyos('solo'), 'V3:false:1003ABC', 'una persona con un solo vehículo: solo ese');
select is(pg_temp.suyos('huerfano'), 'V4:true:1004ABC', 'doble sin vehículo titular: se muestra tal cual');
select results_eq($$select vehiculo_codigo, es_doble from public.buscar_socios('Rosa Ficticia') order by 1$$, $$values ('V1', false), ('V2', true)$$, 'la búsqueda por nombre lo dice');
select results_eq($$select es_doble from public.buscar_socios('1002ABC')$$, $$values (true)$$, 'y por placa');
select results_eq($$select es_doble from public.buscar_socios('7')$$, $$values (true)$$, 'y por número de móvil');
select pg_temp.como('e');
select results_eq($$select es_doble from public.buscar_socios('1002ABC')$$, $$values (null::boolean)$$, 'SEC busca pero no recibe el dato: no cobra ni ve fichas');
select matches(pg_temp.err($$select public.cobro_vehiculo(pg_temp.v('tit'))$$), '^42501', 'ni el cobro');

-- Uno de baja ya no sale entre los vehículos del titular.
select pg_temp.como('a');
select public.dar_baja_vehiculo(pg_temp.v('tit'), null, 'Venta ficticia');
select is(pg_temp.suyos('doble'), 'V2:true:1002ABC', 'el de baja sale de la lista');
select pg_temp.como('f');
select is(pg_temp.doble('doble'), 'true', 'el delegado lo ve al cobrar, como antes veía el vehículo');

select * from finish();
rollback;
