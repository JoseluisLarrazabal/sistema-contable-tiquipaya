begin;
select no_plan();

-- Fichas (PR #140): datos nuevos de persona, vehículo y usuario; quién ve la fecha de nacimiento, el C.I. y el celular. Todo es ficticio.
-- «Hoy» es el jueves 17-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-17'::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.id(p text) returns uuid language sql as $$ select id from quien where rol = p $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.habitual(p uuid) returns numeric language sql security definer as $$ select importe from app.ahorro_habitual where persona_id = p $$;
-- Cuántos cambios de la bitácora de personas nombran la fecha de nacimiento, por la consulta y por la vista.
create function pg_temp.en_bitacora() returns text language sql as $$
  select (select count(*) from jsonb_array_elements(public.bitacora(p_limite => 200) -> 'filas') f, jsonb_array_elements(f -> 'cambios') c
          where c ->> 'campo' = 'Fecha de nacimiento')::text
    || ' ' || (select count(*) from public.v_bitacora where coalesce(antes, '{}') ? 'fecha_nacimiento' or coalesce(despues, '{}') ? 'fecha_nacimiento')::text $$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

-- ============================================================ persona
select pg_temp.como('CON');
insert into ids select 'ana', public.registrar_persona_con_ahorro('P-1', 'Ana Ficticia', '111', 'natural', null, 'Calle Falsa 1', 20, '1990-05-04', 'Traspaso');
select results_eq($$select fecha_nacimiento, tipo_ingreso, direccion from public.v_personas where id = pg_temp.v('ana')$$,
  $$values ('1990-05-04'::date, 'Traspaso', 'Calle Falsa 1')$$, 'el alta con ahorro guarda nacimiento, tipo de ingreso y dirección');
select is(pg_temp.habitual(pg_temp.v('ana')), 20.00, 'y el ahorro va a app.ahorro_habitual (AHO-06)');
select lives_ok($$select public.registrar_persona_con_ahorro('P-2', 'Beto Ficticio', '222', 'natural', null, null, 5)$$,
  'la llamada de la web publicada (7 datos) sigue funcionando');
insert into ids select 'beto', id from public.v_personas where codigo = 'P-2';
select lives_ok($$select public.guardar_persona(p_id => pg_temp.v('ana'), p_codigo => null, p_nombre => 'Ana Ficticia', p_documento => '111', p_tipo => 'natural', p_telefono => '700', p_direccion => 'Calle Falsa 2')$$,
  'editar como la web publicada');
select results_eq($$select fecha_nacimiento, tipo_ingreso, direccion, subcuenta > 0 from public.v_personas where id = pg_temp.v('ana')$$,
  $$values ('1990-05-04'::date, 'Traspaso', 'Calle Falsa 2', true)$$, 'no toca lo que no manda');
select lives_ok($$select public.guardar_persona(pg_temp.v('beto'), null, 'Beto Ficticio', null, 'natural', p_fecha_nacimiento => '2000-01-31', p_tipo_ingreso => 'Nuevo')$$, 'pone los datos');
select lives_ok($$select public.guardar_persona(pg_temp.v('beto'), null, 'Beto Ficticio', null, 'natural', p_fecha_nacimiento => '', p_tipo_ingreso => '')$$, 'y los borra');
select results_eq($$select fecha_nacimiento, tipo_ingreso from public.v_personas where id = pg_temp.v('beto')$$, $$values (null::date, null::text)$$, 'quedan vacíos');
select matches(pg_temp.err($$select public.guardar_persona(pg_temp.v('beto'), null, null, null, null, p_fecha_nacimiento => '2027-06-18')$$), 'fecha de nacimiento no es válida', 'no futura');
select matches(pg_temp.err($$select public.guardar_persona(pg_temp.v('beto'), null, null, null, null, p_fecha_nacimiento => '2001-02-30')$$), 'fecha de nacimiento no es válida', 'ni imposible');
select matches(pg_temp.err($$select public.guardar_persona(pg_temp.v('beto'), null, null, null, null, p_fecha_nacimiento => 'today')$$), 'fecha de nacimiento no es válida', 'ni una palabra');
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.guardar_persona(pg_temp.v('beto'), null, null, null, null, p_tipo_ingreso => 'x')$$), '^42501', 'AUX no edita fichas');
select is((select count(*)::int from public.v_personas), 0, 'ni lee personas por la vista');

-- ============================================================ quién ve la fecha de nacimiento
select pg_temp.como('ADM');
select is((select fecha_nacimiento from public.v_personas where id = pg_temp.v('ana')), '1990-05-04'::date, 'ADM la ve');
select isnt(split_part(pg_temp.en_bitacora(), ' ', 1), '0', 'ADM la ve en la bitácora');
select pg_temp.como('CON');
select isnt(split_part(pg_temp.en_bitacora(), ' ', 2), '0', 'CON también por la vista de la bitácora');
select pg_temp.como('VEN');
select results_eq($$select nombre, documento, fecha_nacimiento from public.v_personas where id = pg_temp.v('ana')$$,
  $$values ('Ana Ficticia', '111', null::date)$$, 'el delegado ve la ficha sin la fecha');
select is(pg_temp.en_bitacora(), '0 0', 'ni por la bitácora');
select pg_temp.como('FIS');
select is((select count(fecha_nacimiento)::int from public.v_personas), 0, 'fiscalización tampoco');
select is(pg_temp.en_bitacora(), '0 0', 'ni por la bitácora');
select ok((select count(*) from public.v_bitacora where tabla = 'persona') > 0, 'y sigue viendo el resto de la bitácora de personas');

-- ============================================================ vehículo
select pg_temp.como('CON');
select matches(pg_temp.err($$select public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001AAA', pg_temp.v('ana'), '2027-01-01', p_nro_movil => '7')$$), 'solo para radio móvil', 'el móvil es de radio móvil');
insert into ids select 'r1', public.registrar_vehiculo('R1', 'radio_movil', null, '2001RRR', pg_temp.v('ana'), '2027-01-01', 2015, 'nota', true, ' 7 ');
select results_eq($$select anio, nota, es_doble, nro_movil from public.v_vehiculos where id = pg_temp.v('r1')$$, $$values (2015, 'nota', true, '7')$$, 'alta completa');
select matches(pg_temp.err($$select public.registrar_vehiculo('R0', 'radio_movil', null, '2000RRR', pg_temp.v('ana'), '2027-01-01', p_nro_movil => '07')$$), 'solo en números, sin ceros', '7 y 07 no conviven');
select matches(pg_temp.err($$select public.guardar_vehiculo(pg_temp.v('r1'), null, null, null, p_nro_movil => 'Móvil 7')$$), 'solo en números', 'ni «Móvil 7»');
select is((select string_agg(format('%s %s %s', q, x.vehiculo_codigo, x.coincidencia), '; ' order by q) from unnest(array['7', 'móvil 7', 'Movil 7']) q
  cross join lateral public.buscar_socios(q) x), '7 R1 movil; Movil 7 R1 movil; móvil 7 R1 movil', 'la búsqueda lo encuentra por su número');
select is((select count(*)::int from public.buscar_socios('99')), 0, 'un número que nadie tiene: vacío, sin error');
select matches(pg_temp.err($$select * from public.buscar_socios('zz')$$), 'al menos 3', 'las letras siguen pidiendo 3');
select matches(pg_temp.err($$select public.registrar_vehiculo('R2', 'radio_movil', null, '2002RRR', pg_temp.v('ana'), '2027-01-01', p_nro_movil => '7')$$), 'ya está en otro vehículo activo', 'no se repite entre activos');
select lives_ok($$select public.registrar_vehiculo('R2', 'radio_movil', null, '2002RRR', pg_temp.v('ana'), '2027-01-01')$$, 'sin número, como la carga de socios');
select lives_ok($$select public.guardar_vehiculo(p_id => pg_temp.v('r1'), p_codigo => 'R1', p_linea_id => null, p_modalidad => 'radio_movil', p_anio => 2016, p_nota => 'nota')$$, 'la web publicada edita');
select results_eq($$select anio, nota, es_doble, nro_movil from public.v_vehiculos where id = pg_temp.v('r1')$$, $$values (2016, 'nota', true, '7')$$, 'sin perder doble ni móvil');
select lives_ok($$select public.guardar_vehiculo(pg_temp.v('r1'), null, null, null, p_nro_movil => '8')$$, 'cambia solo el móvil');
select results_eq($$select anio, nota, nro_movil from public.v_vehiculos where id = pg_temp.v('r1')$$, $$values (2016, 'nota', '8')$$, 'sin perder año ni nota');
select lives_ok($$select public.guardar_vehiculo(pg_temp.v('r1'), null, null, 'camioneta')$$, 'deja de ser radio móvil');
select results_eq($$select anio, es_doble, nro_movil from public.v_vehiculos where id = pg_temp.v('r1')$$, $$values (2016, true, null::text)$$, 'y el número se quita solo');
select matches(pg_temp.err($$select public.guardar_vehiculo(pg_temp.v('r1'), null, null, null, p_nro_movil => '9')$$), 'solo para radio móvil', 'ni se le pone a una camioneta');
select lives_ok($$select public.guardar_vehiculo(pg_temp.v('r1'), null, null, 'radio_movil', p_nro_movil => '9')$$, 'vuelve a radio móvil');
select lives_ok($$select public.dar_baja_vehiculo(pg_temp.v('r1'), '2027-06-01', 'baja ficticia')$$, 'de baja');
select lives_ok($$select public.registrar_vehiculo('R3', 'radio_movil', null, '2003RRR', pg_temp.v('ana'), '2027-01-01', p_nro_movil => '9')$$, 'el número queda libre');
select matches(pg_temp.err($$select public.reactivar_vehiculo(pg_temp.v('r1'), '2001RRR', pg_temp.v('ana'), '2027-06-02', 'vuelve')$$), 'ya está en otro vehículo activo', 'y el dado de baja no vuelve con un número ocupado');
select is((select string_agg(vehiculo_codigo, ',') from public.buscar_socios('9')), 'R3', 'el dado de baja ya no sale por su número');

-- ============================================================ usuario
select pg_temp.como('ADM');
create function pg_temp.firma(p text) returns text language sql as $$ select firma from public.listar_usuarios() where user_id = pg_temp.id(p) $$;
select lives_ok($$select public.guardar_nombre_usuario(pg_temp.id('CON'), 'Carla', 'Pérez', 'Soto', '70000001', '9999999')$$, 'guarda los datos');
select is(pg_temp.firma('CON'), 'Carla Pérez', 'firma con el primer apellido');
select lives_ok($$select public.guardar_nombre_usuario(pg_temp.id('CON'), 'Carla PEREZ Soto')$$, 'la llamada de la web publicada (solo el nombre)');
select results_eq($$select primer_apellido, segundo_apellido, celular, ci, firma from public.listar_usuarios() where user_id = pg_temp.id('CON')$$,
  $$values ('Pérez', 'Soto', '70000001', '9999999', 'Carla PEREZ Soto')$$, 'no borra lo demás ni repite el apellido');
select lives_ok($$select public.guardar_nombre_usuario(pg_temp.id('CON'), 'Carla Pereza')$$, 'un apellido dentro de otra palabra no cuenta');
select is(pg_temp.firma('CON'), 'Carla Pereza Pérez', 'se agrega');
select lives_ok($$select public.guardar_nombre_usuario(pg_temp.id('CON'), 'Carla', 'Pérez')$$, 'vuelve');
select lives_ok($$select public.asignar_rol(pg_temp.id('CON'), 'AUX')$$, 'cambia de rol');
select results_eq($$select nombre, primer_apellido, ci, celular, firma from public.listar_usuarios() where user_id = pg_temp.id('CON')$$,
  $$values ('Carla', 'Pérez', '9999999', '70000001', 'Carla Pérez')$$, 'los datos siguen a la persona sin pegar el apellido al nombre');
select lives_ok($$select public.asignar_rol(pg_temp.id('CON'), 'CON')$$, 'y vuelve');
select lives_ok($$select public.guardar_nombre_usuario(pg_temp.id('CON'), '', '', '', '', '')$$, 'vacío lo quita todo');
select results_eq($$select nombre, primer_apellido, segundo_apellido, celular, ci, firma from public.listar_usuarios() where user_id = pg_temp.id('CON')$$,
  $$values (null::text, null::text, null::text, null::text, null::text, null::text)$$, 'queda en blanco');
select public.guardar_nombre_usuario(pg_temp.id('AUX'), 'Dora', 'Rojas', null, '70000002', '8888888');
select is((select nombre from public.usuarios_de_caja() where id = pg_temp.id('AUX')), 'Dora Rojas', 'en Configuración › Cajas sale el mismo nombre completo');
select ok((select public.bitacora(p_limite => 200)::text ~ '8888888'), 'ADM ve el C.I. en la bitácora, como en la pantalla');
select pg_temp.como('CON');
select matches(pg_temp.err($$select * from public.listar_usuarios()$$), '^42501', 'CON no lista usuarios');
select matches(pg_temp.err($$select public.guardar_nombre_usuario(pg_temp.id('AUX'), 'x', p_ci => '1')$$), '^42501', 'ni los cambia');
select is((select public.bitacora(p_limite => 200)::text ~ '(8888888|70000002)'), false, 'ni ve C.I. o celular en la bitácora');
select is_empty($$select 1 from public.v_bitacora where coalesce(despues, '{}')::text ~ '(8888888|70000002)'$$, 'ni por la vista');
select pg_temp.como('VEN');
select is((select public.bitacora(p_limite => 200)::text ~ '(8888888|70000002)'), false, 'el delegado tampoco');
select pg_temp.como('FIS');
select is((select public.bitacora(p_limite => 200)::text ~ '(8888888|70000002)'), false, 'fiscalización tampoco');

select * from finish();
rollback;
