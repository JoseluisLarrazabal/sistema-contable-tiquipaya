begin;
select no_plan();

-- Vehículos con «(0)» de la lista anterior: entran ya dados de baja. Todo ficticio.
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('OTRA', 'b0000000-0000-0000-0000-00000000000c');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien where rol <> 'OTRA';
insert into app.usuario_rol (org_id, user_id, rol) select 'bbbbbbbb-0000-0000-0000-000000000001', id, 'CON' from quien where rol = 'OTRA';
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2026-12-26'::date $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.baja(p_placa text, p_titular text, p_fecha date, p_motivo text default 'Código 0') returns text language plpgsql as $$
begin
  insert into ids values (p_placa || p_fecha, public.registrar_vehiculo_baja('hoja_ruta', null, p_placa, pg_temp.v(p_titular), p_fecha, 2010, 'Bloqueado', p_motivo));
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
grant execute on all functions in schema pg_temp to authenticated;

set local role authenticated;
select pg_temp.como('OTRA');
insert into ids select 'ajena', public.guardar_persona(null, null, 'Ajena Ficticia', null, 'natural');
select pg_temp.como('CON');
insert into ids select 'vende', public.guardar_persona(null, null, 'Vende Ficticio', null, 'natural');
insert into ids select 'compra', public.guardar_persona(null, null, 'Compra Ficticio', null, 'natural');
insert into ids select 'actual', public.registrar_vehiculo(null, 'hoja_ruta', null, '1111AAA', pg_temp.v('compra'), '2026-12-23');

select is(pg_temp.baja('1111 aaa', 'vende', '2026-12-22'), 'ok', 'el vendedor entra aunque el comprador tenga la placa');
select is((select array[baja_fecha::text, placa_actual, titular_id::text, nota] from public.v_vehiculos where id = pg_temp.v('1111 aaa2026-12-22')), array['2026-12-22', null, null, 'Bloqueado'], 'nace de baja, sin placa ni titular vigentes');
select is((select count(*) from public.v_historial_vehiculo where vehiculo_id = pg_temp.v('1111 aaa2026-12-22') and vigente_desde = '2026-12-22' and vigente_hasta = '2026-12-22'), 2::bigint, 'su placa y su titular quedan en el historial');
select is((select titular_nombre from public.v_vehiculos where id = pg_temp.v('actual')), 'Compra Ficticio', 'el comprador sigue igual');
select is((select count(*) from public.buscar_socios('1111AAA')), 2::bigint, 'la placa encuentra a los dos');
select is((select count(*) from public.buscar_socios('1111AAA') where baja_fecha is not null and nombre = 'Vende Ficticio'), 1::bigint, 'el vendedor sale como dado de baja');
select is(public.cobro_vehiculo(pg_temp.v('1111 aaa2026-12-22')) #>> '{vehiculo,baja}', 'true', 'la ventanilla lo ve de baja');
select is(pg_temp.baja('1111AAA', 'vende', '2026-12-21'), 'ok', 'otro vendedor anterior de la misma placa');
select matches(pg_temp.baja('1111AAA', 'vende', '2026-12-22'), '^P0001: .*placa', 'el mismo día no se repite');
select matches(pg_temp.baja('1111AAA', 'vende', '2026-12-24'), '^P0001: .*placa', 'no se cruza con el dueño actual');
select is(pg_temp.baja('2222BBB', 'vende', '2026-12-27'), 'P0001: fecha de baja inválida', 'sin fechas futuras');
select is(pg_temp.baja('2222BBB', 'vende', null), 'P0001: fecha de baja inválida', 'la fecha es obligatoria');
select is(pg_temp.baja('2222BBB', 'vende', '2026-12-22', ' '), 'P0001: el motivo es obligatorio', 'el motivo es obligatorio');
select is(pg_temp.baja('', 'vende', '2026-12-22'), 'P0001: placa inválida', 'la placa es obligatoria');
select is(pg_temp.baja('2222BBB', 'ajena', '2026-12-22'), 'P0002: persona no encontrada', 'no acepta una persona de otra organización');
select lives_ok(format('select public.reactivar_vehiculo(%L, ''9999ZZZ'', %L, ''2026-12-26'', ''volvió'')', pg_temp.v('1111 aaa2026-12-22'), pg_temp.v('vende')), 'si vuelve, se reactiva');
select pg_temp.como('AUX');
select matches(pg_temp.baja('2222BBB', 'vende', '2026-12-22'), '^42501', 'la auxiliar no registra bajas');
reset role;
select ok((select bool_and(b.motivo = 'Código 0') from app.audit_log b where b.registro_id = pg_temp.v('1111AAA2026-12-21')::text and b.tabla = 'vehiculo'), 'la bitácora guarda el motivo');
select * from finish();
rollback;
