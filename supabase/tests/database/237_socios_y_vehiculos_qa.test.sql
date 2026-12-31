-- QA del 28-dic, «Socios y vehículos»: la baja no borra la placa, dar de baja a un socio, modelo y año, cambio de categoría y la categoría
-- de un recibo ya emitido. Hoy, en la prueba: 10-jun-2027.
begin;
select plan(47);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-10' $$;

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000b', 'aux-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000b', 'AUX');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.fila(p_veh text) returns text language sql as $$
  select concat_ws(' ', coalesce(placa_actual, '-'), placa_ultima, coalesce(baja_fecha::text, 'activo'), (ultimo_titular_id = pg_temp.v('ana'))::text)
  from public.v_vehiculos where id = pg_temp.v(p_veh) $$;

select pg_temp.como('a');
select public.abrir_gestion(y) from generate_series(2026, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2024-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Disponible', 'deudora', 'activo', false), ('111', 'Disponible', 'deudora', 'activo', false),
  ('11101', 'Cajas', 'deudora', 'activo', false), ('1110101', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false), ('411', 'Ingresos', 'acreedora', 'ingreso', false),
  ('41101', 'Hojas', 'acreedora', 'ingreso', false), ('4110101', 'Venta semanal', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo('ADM', 'ADM', '2024-01-01');
select public.configurar_serie('HR', 'HR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '1110101');
select public.guardar_concepto('HOJA', 'HOJA', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON}');
select pg_temp.como('c');
select public.guardar_tarifa('HOJA', '2024-01-01', 90);
select pg_temp.como('a');
select public.guardar_regla('HOJA', 'entrada', null, '2024-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"4110101","importe":"total"}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.guardar_concepto('DERECHO', 'Derecho al trabajo', 'ingreso_libre', 'HR', null, false, true, false);
select pg_temp.como('c');
select public.guardar_tarifa('DERECHO', '2024-01-01', 90);
select pg_temp.como('a');
select public.guardar_regla('DERECHO', 'entrada', null, '2024-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"4110101","importe":"total"}]');
select public.fijar_uso_concepto('derecho_trabajo', 'DERECHO');
insert into ids select 'l120', public.guardar_linea('L120', 'Línea 120');
insert into ids select 'z12', public.guardar_linea('Z12', 'Línea Z12');
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Persona Ficticia Ana', '1234567', 'natural');
insert into ids select 'beto', public.guardar_persona(null, 'S-002', 'Persona Ficticia Beto', '7654321', 'natural');
insert into ids select 'a', public.registrar_vehiculo('A', 'hoja_ruta', pg_temp.v('l120'), '1001AAA', pg_temp.v('ana'), '2026-01-01', p_anio => 2015, p_modelo => '  Toyota   Hiace ');
insert into ids select 'b', public.registrar_vehiculo('B', 'hoja_ruta', pg_temp.v('l120'), '1002AAA', pg_temp.v('ana'), '2026-06-01');
insert into ids select 'vendido', public.registrar_vehiculo('C', 'hoja_ruta', null, '1003AAA', pg_temp.v('ana'), '2026-01-01');
select public.transferir_vehiculo(pg_temp.v('vendido'), pg_temp.v('beto'), '2027-01-01', 'venta');
select public.cambiar_placa(pg_temp.v('b'), '2002BBB', '2027-01-01', 'herramienta nueva');
select public.afiliar(pg_temp.v('ana'), pg_temp.v('l120'), '2026-01-01');
select public.afiliar(pg_temp.v('ana'), pg_temp.v('z12'), '2026-01-01');

-- ============================================================ modelo y año
select results_eq($$select anio, modelo from public.v_vehiculos where id = pg_temp.v('a')$$, $$values (2015, 'Toyota Hiace')$$, 'el alta guarda año y modelo');
select public.guardar_vehiculo(pg_temp.v('a'), null, null, null);
select is((select modelo from public.v_vehiculos where id = pg_temp.v('a')), 'Toyota Hiace', 'editar sin modelo lo conserva');
select public.guardar_vehiculo(pg_temp.v('a'), null, null, null, p_modelo => '');
select is((select modelo from public.v_vehiculos where id = pg_temp.v('a')), null, 'vacío lo borra');
select matches(pg_temp.err(format('select public.guardar_vehiculo(%L, null, null, null, p_modelo => repeat(''x'', 61))', pg_temp.v('a'))),
  '^P0001: el modelo admite hasta 60', 'hasta 60 letras');
select matches(pg_temp.err(format('select public.guardar_vehiculo(%L, null, null, null, p_modelo => chr(7) || ''x'')', pg_temp.v('a'))),
  '^P0001: el modelo contiene caracteres no permitidos', 'sin caracteres de control');
insert into ids select 'd', public.registrar_vehiculo_derecho('D', 'hoja_ruta', null, '1004AAA', pg_temp.v('beto'), 'carta de prueba', p_anio => 2020, p_modelo => 'Modelo D');
select results_eq($$select anio, modelo from public.v_vehiculos where id = pg_temp.v('d')$$, $$values (2020, 'Modelo D')$$, 'el alta con derecho al trabajo también');
insert into ids select 'viejo', public.registrar_vehiculo_baja('hoja_ruta', null, '1005AAA', pg_temp.v('ana'), '2026-02-01', 2001, null, 'lista anterior', p_modelo => 'Modelo V');
select results_eq($$select anio, modelo from public.v_vehiculos where id = pg_temp.v('viejo')$$, $$values (2001, 'Modelo V')$$, 'y el vehículo que nace de baja');

-- ============================================================ la categoría de un recibo ya emitido
select pg_temp.como('c');
select public.guardar_hojas_previas(pg_temp.v('a'), 2026, 52, false, null);
select pg_temp.como('a');
select lives_ok(format($$select public.cobrar_hojas('c0000000-0000-0000-0000-000000000001', %L, array[%L::date], null, 90, 0)$$,
  pg_temp.v('a'), app.lunes_de(pg_temp.org(), 2027, 24)), 'venta de una hoja con la categoría 120');
set constraints all immediate;
-- Toda la prueba es un mismo instante: la venta se lleva a la víspera para que el cambio de categoría sea posterior.
alter table app.operacion disable trigger user;
update app.operacion set created_at = created_at - interval '1 day';
alter table app.operacion enable trigger user;
set constraints all deferred;
insert into ids select 'r1', id from app.operacion where serie = 'HR';
create function pg_temp.impreso(p text default 'r1') returns text language sql as $$
  select public.imprimir_recibos(array[pg_temp.v(p)]) -> 0 ->> 'linea' $$;

select pg_temp.como('b');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, null, ''x'')', pg_temp.v('a'), pg_temp.v('z12'))), '^42501: ', 'AUX no cambia de categoría');
select matches(pg_temp.err(format('select public.dar_baja_socio(%L, null, ''x'')', pg_temp.v('ana'))), '^42501: ', 'ni da de baja a un socio');
select pg_temp.como('c');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, null, ''  '')', pg_temp.v('a'), pg_temp.v('z12'))), '^P0001: el motivo es obligatorio', 'pide motivo');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, ''2027-06-11'', ''x'')', pg_temp.v('a'), pg_temp.v('z12'))), '^P0001: la fecha no puede ser futura', 'sin fechas futuras');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, null, ''x'')', pg_temp.v('a'), pg_temp.v('l120'))), '^P0001: el vehículo ya está en esa categoría', 'tiene que cambiar');
select public.cambiar_categoria(pg_temp.v('a'), pg_temp.v('z12'), '2027-03-01', 'pasa a la Z12');
select results_eq($$select linea_nombre, anterior_nombre, desde, motivo from public.v_categorias_vehiculo where vehiculo_id = pg_temp.v('a')$$,
  $$values ('Línea Z12', 'Línea 120', date '2027-03-01', 'pasa a la Z12')$$, 'queda desde cuándo y por qué');
select is((select linea_nombre from public.v_vehiculos where id = pg_temp.v('a')), 'Línea Z12', 'y el vehículo está en la nueva');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, ''2027-02-28'', ''x'')', pg_temp.v('a'), pg_temp.v('l120'))),
  '^P0001: la fecha no puede ser anterior al último cambio de categoría \(01/03/2027\)', 'no antes del último cambio');
select public.cambiar_categoria(pg_temp.v('a'), pg_temp.v('z12'), '2027-02-15', 'fecha mal puesta');
select results_eq($$select linea_nombre, anterior_nombre, desde, motivo from public.v_categorias_vehiculo where vehiculo_id = pg_temp.v('a')$$,
  $$values ('Línea Z12', 'Línea 120', date '2027-02-15', 'fecha mal puesta')$$, 'elegir la que ya tiene corrige la fecha del último cambio');
select is(pg_temp.impreso(), 'L120', 'el recibo anterior sigue saliendo con su categoría');
-- Un papel: fecha anterior al cambio, digitado después de él.
select pg_temp.como('a');
select public.cobrar_hojas('c0000000-0000-0000-0000-000000000002', pg_temp.v('a'), array[app.lunes_de(pg_temp.org(), 2027, 25)], null, 90, 0);
insert into ids select 'papel', id from app.operacion where serie = 'HR' and id <> pg_temp.v('r1');
set constraints all immediate;
alter table app.operacion disable trigger user;
update app.operacion set fecha = '2026-01-15' where id = pg_temp.v('papel');
alter table app.operacion enable trigger user;
set constraints all deferred;
select pg_temp.como('c');
select is(pg_temp.impreso('papel'), 'L120', 'un papel anterior al cambio, digitado después, lleva la categoría de su fecha');
select public.guardar_vehiculo(pg_temp.v('a'), null, pg_temp.v('l120'), null);
select is(pg_temp.impreso(), 'L120', 'aunque después se vuelva a cambiar editando el vehículo');
select is(app.linea_al(pg_temp.org(), pg_temp.v('a'), now()), pg_temp.v('l120'), 'un recibo de ahora lleva la de ahora');
select is(app.linea_al(pg_temp.org(), pg_temp.v('d'), now() - interval '1 day'), null, 'sin categoría ni cambios: ninguna');
select public.cambiar_categoria(pg_temp.v('a'), pg_temp.v('z12'), '2027-04-01', 'otra vez a la Z12');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, ''2027-04-01'', ''x'')', pg_temp.v('a'), pg_temp.v('z12'))), '^P0001: el vehículo ya está en esa categoría', 'misma fecha: nada que corregir');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, ''2027-02-01'', ''x'')', pg_temp.v('a'), pg_temp.v('z12'))),
  '^P0001: la fecha no puede ser anterior al último cambio de categoría \(15/02/2027\)', 'ni corrigiendo queda antes del cambio previo');
select public.cambiar_categoria(pg_temp.v('a'), pg_temp.v('z12'), '2027-05-01', 'corregida');
select is((select string_agg(desde::text, ' ' order by desde) from public.v_categorias_vehiculo where vehiculo_id = pg_temp.v('a')), '2027-02-15 2027-05-01', 'solo se mueve la última');

-- ============================================================ dar de baja a un socio
select matches(pg_temp.err(format('select public.dar_baja_socio(%L, null, null)', pg_temp.v('ana'))), '^P0001: el motivo es obligatorio', 'pide motivo');
-- la fecha sirve para el vehículo a, pero el b cambió de placa después: no queda nada a medias
select matches(pg_temp.err(format('select public.dar_baja_socio(%L, ''2026-07-01'', ''x'')', pg_temp.v('ana'))), '^P0001: fecha de baja inválida', 'fecha que no sirve para uno');
select is((select count(*)::int from public.v_vehiculos where id in (pg_temp.v('a'), pg_temp.v('b')) and baja_fecha is null)
  + (select count(*)::int from public.v_afiliaciones where persona_id = pg_temp.v('ana') and vigente_hasta is null), 4, 'nada quedó dado de baja');
select lives_ok(format('select public.dar_baja_socio(%L, ''2027-06-01'', ''vendió todo'')', pg_temp.v('ana')), 'se da de baja de una vez');
select is(pg_temp.fila('a'), '- 1001AAA 2027-06-01 true', 'sin placa vigente, pero con la última y su titular');
select is(pg_temp.fila('b'), '- 2002BBB 2027-06-01 true', 'la última placa, no la primera');
select is(pg_temp.fila('vendido'), '1003AAA 1003AAA activo false', 'el que ya vendió no se toca');
select is((select count(*)::int from public.v_afiliaciones where persona_id = pg_temp.v('ana') and vigente_hasta = '2027-06-01'), 2, 'sus dos afiliaciones');
select is((select es_socio from public.v_personas where id = pg_temp.v('ana')), false, 'ya no es socio');
select matches(pg_temp.err(format('select public.dar_baja_socio(%L, null, ''x'')', pg_temp.v('ana'))), '^P0001: no tiene vehículos ni afiliaciones vigentes', 'no dos veces');
select matches(pg_temp.err(format('select public.cambiar_categoria(%L, %L, null, ''x'')', pg_temp.v('a'), pg_temp.v('z12'))), '^P0001: el vehículo está dado de baja', 'de baja no cambia de categoría');

-- ============================================================ el buscador
select is((select concat_ws(' ', placa_actual, placa_historica::text, baja_fecha::text) from public.buscar_socios('1001AAA')),
  '1001AAA false 2027-06-01', 'de baja se ve con su placa, que no es «anterior»');
select is((select concat_ws(' ', placa_actual, placa_coincidente, placa_historica::text) from public.buscar_socios('1002AAA')),
  '2002BBB 1002AAA true', 'por una placa vieja sí lo dice');
select ok(not has_function_privilege('anon', f, 'execute') and has_function_privilege('authenticated', f, 'execute'), f || ': solo authenticated')
from unnest(array['public.dar_baja_socio(uuid, date, text)', 'public.cambiar_categoria(uuid, uuid, date, text)']) f;

-- ============================================================ cambiar de modalidad pone la categoría (CEO, 31-dic)
select pg_temp.como('a');
insert into ids select 'm', public.registrar_vehiculo('M', 'hoja_ruta', pg_temp.v('l120'), '1009AAA', pg_temp.v('beto'), '2026-01-01');
select public.guardar_vehiculo(pg_temp.v('m'), null, null, 'camioneta');
select is((select linea_id from public.v_vehiculos where id = pg_temp.v('m')), pg_temp.v('l120'), 'sin la categoría de la modalidad queda la que tenía');
insert into ids select 'radio', public.guardar_linea('RADIOMOVIL', 'Radiomóviles');
select public.guardar_vehiculo(pg_temp.v('m'), null, null, 'radio_movil');
select public.guardar_vehiculo(pg_temp.v('m'), null, null, 'radio_movil');
select is((select linea_id from public.v_vehiculos where id = pg_temp.v('m')), pg_temp.v('radio'), 'al cambiar de modalidad el sistema pone su categoría');
select results_eq($$select anterior_nombre, motivo from public.v_categorias_vehiculo where vehiculo_id = pg_temp.v('m')$$,
  $$values ('Línea 120'::text, 'Cambio de modalidad'::text)$$, 'queda en el historial, una sola vez');
-- ida y vuelta: a hoja de ruta recupera la que tenía
select public.guardar_vehiculo(pg_temp.v('m'), null, null, 'hoja_ruta');
select is((select linea_id from public.v_vehiculos where id = pg_temp.v('m')), pg_temp.v('l120'), 'al volver a hoja de ruta recupera su categoría');
select set_eq($$select anterior_nombre, linea_nombre from public.v_categorias_vehiculo where vehiculo_id = pg_temp.v('m')$$,
  $$values ('Línea 120'::text, 'Radiomóviles'::text), ('Radiomóviles', 'Línea 120')$$, 'la vuelta también queda en el historial');
-- radiomóvil de alta que pasa por primera vez a hoja de ruta: no hay qué recuperar
insert into ids select 'r', public.registrar_vehiculo('R', 'radio_movil', pg_temp.v('radio'), '1010AAA', pg_temp.v('beto'), '2026-01-01');
select public.guardar_vehiculo(pg_temp.v('r'), null, null, 'hoja_ruta');
select is((select concat_ws('|', linea_id::text, (select count(*) from public.v_categorias_vehiculo h where h.vehiculo_id = v.id)::text) from public.v_vehiculos v where v.id = pg_temp.v('r')),
  pg_temp.v('radio')::text || '|0', 'sin categoría de hoja de ruta en su historial queda como está');
select public.dar_baja_vehiculo(pg_temp.v('m'), null, 'x');
select public.guardar_vehiculo(pg_temp.v('m'), null, null, 'radio_movil');
select is((select linea_id from public.v_vehiculos where id = pg_temp.v('m')), pg_temp.v('l120'), 'a un vehículo de baja no se le cambia la categoría');

select * from finish();
rollback;
