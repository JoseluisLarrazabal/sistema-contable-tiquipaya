begin;
select no_plan();

-- AHO-06: el ahorro habitual de cada socio. Guardar, cambiar, quitar, quién puede, la bitácora, la lista, los responsables y lo que recibe la ventanilla.
create or replace function app.hoy(p_org uuid) returns date language sql stable set search_path = '' as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, '2027-06-16'::date) $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.codigo = '21', 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos', 'deudora', 'activo', true), ('12', 'Caja ahorro', 'deudora', 'activo', true),
  ('13', 'Caja ahorro 2', 'deudora', 'activo', true), ('2', 'Pasivo', 'acreedora', 'pasivo', false), ('21', 'Ahorro', 'acreedora', 'pasivo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Hojas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH']) s;
select public.guardar_caja('ING', 'Ingresos', 'ingresos', 'BOB', '11'), public.guardar_caja('AHO', 'Ahorro', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM}');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('HOJA', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2027-01-01');
select pg_temp.como('CON');
select public.guardar_tarifa('HOJA', '2027-01-01', 90);
select pg_temp.como('ADM');
-- Ana es titular de su hoja de ruta y de una radiomóvil; Beto es socio por afiliación; Rojas es un proveedor.
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Ana Ficticia Núñez', '1234567', 'natural');
insert into ids select 'beto', public.guardar_persona(null, 'S-002', 'Beto Ficticio', '2345678', 'natural');
insert into ids select 'prov', public.guardar_persona(null, 'P-001', 'Proveedor Rojas', '7654321', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', pg_temp.v('ana'), '2027-01-01');
insert into ids select 'radio', public.registrar_vehiculo('R1', 'radio_movil', null, '2001RDM', pg_temp.v('ana'), '2027-01-01');
insert into ids select 'v2', public.registrar_vehiculo('V2', 'hoja_ruta', null, '1002ABC', pg_temp.v('beto'), '2027-01-01');
select public.guardar_linea('L1', 'Línea ficticia');
select public.afiliar(pg_temp.v('beto'), (select id from app.linea), '2027-01-01');
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

create function pg_temp.lista(p_texto text default null) returns text language sql as $$
  select coalesce(string_agg(codigo || ' ' || importe, ', ' order by codigo), '') from public.ahorro_habitual_lista(p_texto) $$;
create function pg_temp.guardar(p_socio text, p_importe text) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_ahorro_habitual(%L, %L)', pg_temp.v(p_socio), p_importe)) $$;
grant execute on function pg_temp.lista(text), pg_temp.guardar(text, text) to authenticated;

-- ============================================================ guardar, cambiar, quitar
select pg_temp.como('AUX');
select is(public.cobro_vehiculo(pg_temp.v('v1')) -> 'habitual', jsonb_build_object('persona', pg_temp.v('ana'), 'importe', null, 'inicio', '2027-01-04', 'desde', null, 'puede', true, 'con_ahorro', '[]'::jsonb, 'primera', null),
  'sin habitual: el titular, desde cuándo cuenta y que puede registrar ahorro');
select is(public.guardar_ahorro_habitual(pg_temp.v('ana'), 10), null, 'la auxiliar lo pone');
select is((public.cobro_vehiculo(pg_temp.v('v1')) -> 'habitual' ->> 'importe')::numeric, 10.00, 'la ventanilla recibe el habitual del titular');
select ok(not public.cobro_vehiculo(pg_temp.v('radio')) ? 'habitual', 'una radiomóvil no lleva ahorro con el cobro: no se propone');
select is(public.guardar_ahorro_habitual(pg_temp.v('ana'), 15.50), 10.00, 'cambiarlo devuelve el anterior');
select is(pg_temp.lista(), 'S-001 15.50', 'en la lista, con el nuevo');
select pg_temp.como('SEC');
select is(pg_temp.guardar('beto', '20'), 'ok', 'la secretaría también');
select is(pg_temp.lista(), 'S-001 15.50, S-002 20.00', 'los dos');
select is(public.guardar_ahorro_habitual(pg_temp.v('ana'), null), 15.50, 'quitar devuelve el que tenía');
select is(pg_temp.lista(), 'S-002 20.00', 'y sale de la lista');
select pg_temp.como('CON');
select is(public.cobro_vehiculo(pg_temp.v('v1')) -> 'habitual' -> 'importe', 'null'::jsonb, 'y de la ventanilla');
select is(public.guardar_ahorro_habitual(pg_temp.v('ana'), 12), null, 'se vuelve a poner sobre la misma fila');

-- ============================================================ importes y personas que no valen
select is(array(select pg_temp.guardar('ana', m) from unnest(array['0', '-5', '0.09', '10.005', '1000000', 'NaN', 'Infinity']) m),
  array_fill('P0001: El ahorro habitual va de 0,10 a 999.999,99, con dos decimales como máximo.'::text, array[7]), 'importe inválido: se rechaza');
select is(pg_temp.guardar('ana', '0.10'), 'ok', 'el mínimo del recibo vale');
select is(pg_temp.guardar('ana', '12'), 'ok', 'y vuelve a 12');
select matches(pg_temp.err($$select public.guardar_ahorro_habitual(null, 10)$$), '^P0001: Elige el vehículo', 'sin socio ni vehículo');
select is(pg_temp.guardar('prov', null), 'ok', 'quitar a quien no tiene no hace nada');
select is((select count(*)::int from public.ahorro_habitual_lista(p_persona => pg_temp.v('prov'))), 0, 'ni le crea una fila');

-- ============================================================ al registrar a la persona
select matches(pg_temp.err($$select public.registrar_persona_con_ahorro('S-003', 'Carla Ficticia', null, 'natural', null, null, 8)$$),
  '^P0001: El ahorro habitual ahora se pone en la ficha de cada vehículo', 'en el alta no hay vehículo: ya no se pone');
insert into ids select 'sin', public.registrar_persona_con_ahorro('S-004', 'Dino Ficticio', null, 'natural', null, null, null);
select is((select count(*)::int from public.ahorro_habitual_lista(p_persona => pg_temp.v('sin'))), 0, 'vacío: no se guarda nada');
select is((select count(*)::int from public.v_personas where codigo = 'S-003'), 0, 'tampoco se crea la persona');
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.registrar_persona_con_ahorro('S-006', 'Fito Ficticio', null, 'natural', null, null, 5)$$), '^42501: ', 'quien no registra personas no entra por aquí');

-- ============================================================ desde cuándo se propone
reset role;
select is(array(select app.inicio_ahorro('aaaaaaaa-0000-0000-0000-000000000001', d) from unnest(array['2026-12-25', '2026-12-28', '2027-01-03', '2027-01-04', '2027-12-28']::date[]) d),
  array['2027-01-04', '2027-01-04', '2027-01-04', '2027-01-04', '2028-01-03']::date[], 'el primer lunes de enero de la gestión, desde 2027');
create or replace function app.hoy(p_org uuid) returns date language sql stable set search_path = '' as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, '2027-01-03'::date) $$;
set local role authenticated;
select is(public.cobro_vehiculo(pg_temp.v('v1')) -> 'habitual' ->> 'desde', '2027-01-04', 'el día anterior todavía no empezó');
reset role;
create or replace function app.hoy(p_org uuid) returns date language sql stable set search_path = '' as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, '2027-01-04'::date) $$;
set local role authenticated;
select is(public.cobro_vehiculo(pg_temp.v('v1')) -> 'habitual' -> 'desde', 'null'::jsonb, 'el mismo día ya se propone');
reset role;
create or replace function app.hoy(p_org uuid) returns date language sql stable set search_path = '' as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, '2027-06-16'::date) $$;
set local role authenticated;

-- ============================================================ permisos
select pg_temp.como('FIS');
select matches(pg_temp.guardar('ana', '10'), '^42501: ', 'fiscalización no cambia nada');
select is(pg_temp.lista(), 'S-001 12.00, S-002 20.00', 'pero lee la lista');
select pg_temp.como('VEN');
select matches(pg_temp.guardar('ana', '10'), '^P0001: El delegado solo mira: no registra ahorro', 'el delegado apagado no puede');
select matches(pg_temp.guardar('ana', null), '^P0001: El delegado solo mira', 'ni quitarlo');
select pg_temp.como('ADM');
select public.guardar_delegado_cobro(false, true);
select pg_temp.como('VEN');
select is(pg_temp.guardar('beto', '25'), 'ok', 'habilitado para el ahorro, sí');
select throws_ok($$select * from app.ahorro_habitual$$, '42501', null, 'la tabla no se lee directo');

-- ============================================================ otra organización
select pg_temp.como('ADM-B');
select matches(pg_temp.guardar('ana', '10'), '^P0002: Socio no encontrado', 'no toca al socio de otra');
select matches(pg_temp.guardar('ana', null), '^P0002: ', 'ni se lo quita');
select is(pg_temp.lista(), '', 'su lista está vacía');
select is((select string_agg(email, ' ') from public.ahorro_responsables()), null, 'y no ve responsables de la otra');
select matches(pg_temp.err(format('select public.cobro_vehiculo(%L)', pg_temp.v('v1'))), '^P0002: ', 'ni el vehículo');

-- ============================================================ búsqueda y páginas
select pg_temp.como('AUX');
select is(pg_temp.lista('nunez ana'), 'S-001 12.00', 'por nombre, sin acentos y en cualquier orden');
select is(pg_temp.lista('s-002'), 'S-002 25.00', 'por código');
select is(pg_temp.lista('1001 abc'), 'S-001 12.00', 'por placa');
select is(pg_temp.lista('nadie'), '', 'sin coincidencias');
select is(pg_temp.lista('%'), '', 'un comodín se busca como texto');
select is((select total::int from public.ahorro_habitual_lista() limit 1), 2, 'dice cuántos hay en total');
select is((select count(*)::int from public.ahorro_habitual_lista(p_pagina => 2)), 0, 'la segunda página de dos socios está vacía');
select is((select count(*)::int from public.ahorro_habitual_lista(p_pagina => 2000000000)), 0, 'una página enorme no falla');
select is((select placas from public.ahorro_habitual_lista(p_persona => pg_temp.v('ana'))), '1001ABC', 'con la placa del vehículo que ahorra');

-- ============================================================ responsables y sus cajas
select is((select string_agg(concat_ws(' ', email, rol, propio, caja_ingresos, caja_ahorro), ' | ') from public.ahorro_responsables()),
  'aux@test.local AUX t Ingresos Ahorro', 'la auxiliar ve solo lo suyo; con una caja de cada tipo, esa');
select pg_temp.como('SEC');
select is((select string_agg(email, ' ') from public.ahorro_responsables()), 'sec@test.local', 'la secretaría, solo lo suyo');
select pg_temp.como('ADM');
select public.guardar_caja('AH2', 'Ahorro 2', 'ahorro', 'BOB', '13');
select public.asignar_caja((select id from quien where rol = 'CON'), 'ahorro', 'BOB', 'AH2');
select is((select string_agg(concat_ws(' ', email, rol, caja_ingresos, coalesce(caja_ahorro, 'sin')), ' | ') from public.ahorro_responsables()),
  'con@test.local CON Ingresos Ahorro 2 | aux@test.local AUX Ingresos sin | sec@test.local SEC Ingresos sin',
  'Administración ve a la contadora, a la auxiliar y a la secretaría, con la caja asignada o sin ella');
select pg_temp.como('VEN');
select is((select string_agg(concat_ws(' ', email, coalesce(rol, 'sin rol')), ' | ') from public.ahorro_responsables()),
  'con@test.local sin rol', 'el delegado: solo quien lleva una caja y sin su rol');
select pg_temp.como('FIS');
select is((select string_agg(concat_ws(' ', email, coalesce(rol, 'sin rol')), ' | ') from public.ahorro_responsables()),
  'con@test.local sin rol', 'fiscalización: solo quien lleva una caja y sin su rol, como en Configuración');

-- ============================================================ bitácora
select pg_temp.como('CON');
select is((select count(*)::int from public.v_bitacora where tabla = 'ahorro_habitual' and accion = 'UPDATE'
             and antes ->> 'persona_id' = pg_temp.v('ana')::text and antes ->> 'importe' is not null and despues ->> 'importe' is null
             and actor = (select id from quien where rol = 'SEC')), 1, 'quitarlo queda en la bitácora, con quién y cuánto era');
select ok((select count(*) from public.v_bitacora where tabla = 'ahorro_habitual' and accion = 'INSERT') = 2, 'y el alta de cada vehículo');
select matches(public.bitacora(p_modulo => 'Cajas y recibos')::text, 'Ahorro habitual', 'sale con su nombre en la pantalla de bitácora');
reset role;
select matches(pg_temp.err($$delete from app.ahorro_habitual$$), '^P0001: no se borran registros', 'las filas no se borran');

-- ============================================================ quién puede, otro vehículo, cambio de titular y el recibo
select pg_temp.como('ADM');
set local role authenticated;
create function pg_temp.hab(p_dato text) returns text language sql as $$ select public.cobro_vehiculo(pg_temp.v('v1')) -> 'habitual' ->> p_dato $$;
create function pg_temp.hoja(p_lunes date, p_ahorro numeric) returns text language plpgsql as $$
begin
  perform public.cobrar_hojas(gen_random_uuid(), pg_temp.v('v1'), array[p_lunes], p_ahorro, 90 + coalesce(p_ahorro, 0));
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
grant execute on function pg_temp.hab(text), pg_temp.hoja(date, numeric) to authenticated;
select pg_temp.como('CON');
select is(pg_temp.hab('puede'), 'false', 'el concepto de ahorro no habilita a su rol: no se le propone');
select pg_temp.como('AUX');
select is(pg_temp.hab('puede'), 'false', 'dos cajas de ahorro y ninguna asignada: no se le propone');
select is(pg_temp.hoja('2027-06-14', null), 'ok', 'y la hoja se cobra igual, sin ahorro');
select matches(pg_temp.hoja('2027-06-21', 10), '^P0001: No tienes una caja de ahorro', 'si lo escribe a mano, el error de siempre');
select pg_temp.como('ADM');
select public.asignar_caja((select id from quien where rol = 'AUX'), 'ahorro', 'BOB', 'AHO');
select pg_temp.como('AUX');
select is(pg_temp.hab('puede'), 'true', 'con su caja asignada, sí');
select pg_temp.como('ADM');
insert into ids select 'v3', public.registrar_vehiculo('V3', 'hoja_ruta', null, '1003ABC', pg_temp.v('ana'), '2027-01-01');
select is((public.cobro_vehiculo(pg_temp.v('v3')) -> 'habitual' -> 'importe'), 'null'::jsonb, 'cada vehículo tiene su habitual: el nuevo empieza sin monto');
select matches(pg_temp.err(format('select public.guardar_ahorro_habitual(%L, 5)', pg_temp.v('ana'))), '^P0001: El ahorro habitual va por vehículo', 'con dos vehículos, sin decir cuál no se guarda');
select public.transferir_vehiculo(pg_temp.v('v1'), pg_temp.v('beto'), '2027-06-01', 'Venta ficticia');
select is(pg_temp.hab('persona'), pg_temp.v('beto')::text, 'transferido: propone lo del titular nuevo');
select is(pg_temp.hab('importe'), null, 'sin heredar el monto del anterior');
select public.guardar_ahorro_habitual(null, 25, pg_temp.v('v1'));
select is(pg_temp.hab('importe')::numeric, 25.00, 'con el que se le pone en ese vehículo');
select pg_temp.como('AUX');
select is(pg_temp.hoja('2027-06-21', 25), 'ok', 'cobra la hoja con el ahorro propuesto');
reset role;
select is((select array_agg(persona_id) from app.operacion where serie = 'AH'), array[pg_temp.v('beto')], 'el recibo de ahorro sale a nombre de quien devolvió la ventanilla');

-- ============================================================ con el talonario no se propone
select pg_temp.como('CON');
set local role authenticated;
select ok(not public.contingencia_vehiculo('2027-06-15', pg_temp.v('v1')) ? 'habitual', 'en un recibo de talonario vale lo que dice el papel');

select * from finish();
rollback;
