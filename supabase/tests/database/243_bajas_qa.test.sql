-- QA del 29-dic, entrega A: la baja pide motivo y se deshace el mismo día; nombre repetido; lista de socios. Hoy, en la prueba: 10-jun-2027.
begin;
select plan(37);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select coalesce(nullif(current_setting('prueba.hoy', true), '')::date, date '2027-06-10') $$;

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000b', 'aux-a@test.local'), ('a0000000-0000-0000-0000-00000000000f', 'fis-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000b', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000f', 'FIS');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.fila(p_veh text) returns text language sql as $$
  select concat_ws(' ', coalesce(placa_actual, '-'), coalesce(titular_codigo, '-'), coalesce(baja_fecha::text, 'activo'))
  from public.v_vehiculos where id = pg_temp.v(p_veh) $$;

select pg_temp.como('a');
insert into ids select 'l1', public.guardar_linea('L1', 'Línea 1');
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Persona Ficticia Ána', '1234567', 'natural');
insert into ids select 'beto', public.guardar_persona(null, 'S-002', 'Persona Ficticia Beto', null, 'natural');
insert into ids select 'sola', public.guardar_persona(null, 'S-003', 'Persona Sin Vehículo', null, 'natural');
insert into ids select 'a', public.registrar_vehiculo('A', 'radio_movil', pg_temp.v('l1'), '1001AAA', pg_temp.v('ana'), '2026-01-01', p_nro_movil => '7');
insert into ids select 'b', public.registrar_vehiculo('B', 'hoja_ruta', pg_temp.v('l1'), '1002AAA', pg_temp.v('ana'), '2026-01-01');
insert into ids select 'c', public.registrar_vehiculo('C', 'hoja_ruta', pg_temp.v('l1'), '1003AAA', pg_temp.v('beto'), '2026-01-01');
select public.afiliar(pg_temp.v('ana'), pg_temp.v('l1'), '2026-01-01');
-- autorización vigente para seguir comprando: la baja la anula
insert into app.autorizacion_hojas (org_id, vehiculo_id, persona_id, motivo) values (pg_temp.org(), pg_temp.v('a'), pg_temp.v('ana'), 'autorizada');

-- ============================================================ baja y deshacer
select matches(pg_temp.err(format('select public.dar_baja_vehiculo(%L, null, ''  '')', pg_temp.v('a'))), '^P0001: el motivo es obligatorio', 'la baja pide motivo');
select matches(pg_temp.err(format('select public.deshacer_baja_vehiculo(%L, ''x'')', pg_temp.v('a'))), '^P0001: el vehículo no está dado de baja', 'activo: nada que deshacer');
select public.dar_baja_vehiculo(pg_temp.v('a'), null, 'error de dedo');
select is((select count(*)::int from app.autorizacion_hojas where vehiculo_id = pg_temp.v('a') and anulado_at is null), 0, 'la baja anula la autorización');
select pg_temp.como('b');
select matches(pg_temp.err(format('select public.deshacer_baja_vehiculo(%L, ''x'')', pg_temp.v('a'))), '^42501: ', 'AUX no deshace una baja');
select matches(pg_temp.err(format('select public.deshacer_baja_socio(%L, ''x'')', pg_temp.v('ana'))), '^42501: ', 'ni la de un socio');
select matches(pg_temp.err('select public.lista_socios()'), '^42501: ', 'AUX no lista socios');
select pg_temp.como('c');
select matches(pg_temp.err(format('select public.deshacer_baja_vehiculo(%L, '' '')', pg_temp.v('a'))), '^P0001: el motivo es obligatorio', 'deshacer pide motivo');

-- el número de móvil pasó a otro mientras tanto: mensaje claro y nada a medias
insert into ids select 'otro', public.registrar_vehiculo('D', 'radio_movil', null, '1004AAA', pg_temp.v('beto'), null, p_nro_movil => '7');
select matches(pg_temp.err(format('select public.deshacer_baja_vehiculo(%L, ''x'')', pg_temp.v('a'))), '^P0001: ese número de móvil ya está en otro vehículo', 'móvil ya usado');
select is(pg_temp.fila('a'), '- - 2027-06-10', 'sigue de baja');
select public.guardar_vehiculo(pg_temp.v('otro'), null, null, null, p_nro_movil => '8');

-- la historia cerrada sigue protegida: solo vigente_hasta de hoy a null
select matches(pg_temp.err(format('update app.titularidad set vigente_hasta = null, persona_id = %L where vehiculo_id = %L', pg_temp.v('beto'), pg_temp.v('a'))),
  '^P0001: la historia no se reescribe', 'reabrir cambiando otra columna, no');
select matches(pg_temp.err(format('update app.vehiculo_placa set vigente_hasta = ''2027-06-09'' where vehiculo_id = %L', pg_temp.v('a'))),
  '^P0001: la historia no se reescribe', 'mover el cierre, no');

select lives_ok(format('select public.deshacer_baja_vehiculo(%L, ''me equivoqué'')', pg_temp.v('a')), 'se deshace el mismo día');
select is(pg_temp.fila('a'), '1001AAA S-001 activo', 'la misma placa y el mismo titular');
select is((select count(*)::int from public.v_historial_vehiculo where vehiculo_id = pg_temp.v('a')), 2, 'sin filas nuevas en la historia');
select is((select motivo from app.autorizacion_hojas where vehiculo_id = pg_temp.v('a') and anulado_at is null), 'autorizada', 'la autorización vuelve');
select ok(exists (select 1 from app.audit_log where tabla = 'vehiculo' and registro_id = pg_temp.v('a')::text and motivo = 'me equivoqué'), 'el motivo queda en la bitácora');

-- de otro día, no
select public.dar_baja_vehiculo(pg_temp.v('c'), '2027-06-09', 'vendido');
select matches(pg_temp.err(format('select public.deshacer_baja_vehiculo(%L, ''x'')', pg_temp.v('c'))), '^P0001: la baja del 09/06/2027 solo se podía deshacer ese mismo día', 'baja anterior');
select set_config('prueba.hoy', '2027-06-11', true);
select matches(pg_temp.err(format('update app.titularidad set vigente_hasta = null where vehiculo_id = %L', pg_temp.v('c'))),
  '^P0001: la historia no se reescribe', 'al día siguiente la fila cerrada no se reabre');
select set_config('prueba.hoy', '', true);

-- ============================================================ socio
select public.dar_baja_socio(pg_temp.v('ana'), null, 'se va');
select is((select es_socio from public.v_personas where id = pg_temp.v('ana')), false, 'de baja');
select lives_ok(format('select public.deshacer_baja_socio(%L, ''no se iba'')', pg_temp.v('ana')), 'se deshace');
select is(pg_temp.fila('a') || ' / ' || pg_temp.fila('b'), '1001AAA S-001 activo / 1002AAA S-001 activo', 'sus dos vehículos');
select is((select es_socio from public.v_personas where id = pg_temp.v('ana')), true, 'y su afiliación');
select is(pg_temp.fila('c'), '- - 2027-06-09', 'la baja anterior de otro no se toca');
select matches(pg_temp.err(format('select public.deshacer_baja_socio(%L, ''x'')', pg_temp.v('ana'))), '^P0001: no hay nada dado de baja hoy', 'no dos veces');
select public.dar_baja_afiliacion((select id from public.v_afiliaciones where persona_id = pg_temp.v('ana') and vigente_hasta is null), null, null);
select lives_ok(format('select public.deshacer_baja_socio(%L, ''x'')', pg_temp.v('ana')), 'la baja de una afiliación sola, por el mismo camino');

-- ============================================================ nombre repetido
select is(public.persona_con_nombre('  persona   FICTICIA ana '), 'S-001', 'sin mayúsculas, tildes ni espacios');
select is(public.persona_con_nombre('Persona Ficticia Ana', pg_temp.v('ana')), null, 'al editar no se cuenta a sí misma');

-- ============================================================ lista
create function pg_temp.lista(p jsonb) returns text language sql as $$
  select concat(r ->> 'total', ': ', (select string_agg(concat_ws(' ', f ->> 'codigo', coalesce(f ->> 'placa', '-'), f ->> 'estado',
    case when (f ->> 'titular_bloqueado')::boolean then 'titular-bloqueado' end), ', ') from jsonb_array_elements(r -> 'filas') f))
  from public.lista_socios(p ->> 't', p ->> 'e', p ->> 'm', coalesce((p ->> 's')::boolean, false), coalesce((p ->> 'p')::int, 1)) r $$;
-- S-003 no tiene nada (un proveedor): no sale. S-004 solo afiliación. S-005 afiliada con su único vehículo de baja. S-006 ya transfirió el suyo.
insert into ids select 'afi', public.guardar_persona(null, 'S-004', 'Persona Q4 Afiliada', null, 'natural');
insert into ids select 'dina', public.guardar_persona(null, 'S-005', 'Persona Q5 Dina', null, 'natural');
insert into ids select 'ex', public.guardar_persona(null, 'S-006', 'Persona Q6 Ex', null, 'natural');
select public.afiliar(pg_temp.v('afi'), pg_temp.v('l1'), '2026-01-01');
select public.afiliar(pg_temp.v('dina'), pg_temp.v('l1'), '2026-01-01');
insert into ids select 'g', public.registrar_vehiculo('G', 'hoja_ruta', pg_temp.v('l1'), '1007AAA', pg_temp.v('dina'), '2026-01-01');
select public.dar_baja_vehiculo(pg_temp.v('g'), '2027-06-09', 'vendido');
insert into ids select 'h', public.registrar_vehiculo('H', 'hoja_ruta', pg_temp.v('l1'), '1008AAA', pg_temp.v('ex'), '2026-01-01');
select public.transferir_vehiculo(pg_temp.v('h'), pg_temp.v('beto'));
select public.bloquear_socio(pg_temp.v('ana'), pg_temp.v('b'), 'debe');
-- bloqueo a la persona: los vehículos que ya eran suyos siguen comprando
select public.bloquear_socio(pg_temp.v('beto'), null, 'debe');
select pg_temp.como('f');
select is(pg_temp.lista('{}'), '9: S-001 1001AAA activo, S-001 1002AAA bloqueado, S-002 1003AAA baja, S-002 1004AAA activo titular-bloqueado, '
  || 'S-002 1008AAA activo titular-bloqueado, S-004 - activo, S-005 1007AAA baja, S-005 - activo, S-006 - baja',
  'por vehículo y por socio sin vehículo en servicio; el proveedor no sale; la ve Fiscalización');
select is(pg_temp.lista('{"e":"baja"}'), '3: S-002 1003AAA baja, S-005 1007AAA baja, S-006 - baja', 'de baja');
select is(pg_temp.lista('{"e":"bloqueados"}'), '3: S-001 1002AAA bloqueado, S-002 1004AAA activo titular-bloqueado, S-002 1008AAA activo titular-bloqueado',
  'bloqueados: el vehículo, y el titular aunque el vehículo sí pueda comprar');
select is(pg_temp.lista('{"m":"radio_movil","s":true}'), '1: S-002 1004AAA activo titular-bloqueado', 'por modalidad y sin carnet');
select is(pg_temp.lista('{"t":"ficticia ana"}') || ' | ' || pg_temp.lista('{"t":"1003-aaa"}') || ' | ' || pg_temp.lista('{"t":"%"}'),
  '2: S-001 1001AAA activo, S-001 1002AAA bloqueado | 1: S-002 1003AAA baja | 0: ', 'por nombre y placa; los comodines son texto');
select is(pg_temp.lista('{"p":2}'), '9: ', 'la página 2 está vacía y dice el total');

-- ============================================================ placa y titular cambiados hoy mismo y después la baja
-- el cambio cierra la fila anterior en ayer: hoy solo cierra la baja
select pg_temp.como('a');
insert into ids select 'e', public.registrar_vehiculo('E', 'hoja_ruta', pg_temp.v('l1'), '1006AAA', pg_temp.v('ana'), '2026-01-01');
select public.cambiar_placa(pg_temp.v('e'), '1005AAA');
select public.transferir_vehiculo(pg_temp.v('e'), pg_temp.v('beto'));
select public.dar_baja_vehiculo(pg_temp.v('e'), null, 'error');
select lives_ok(format('select public.deshacer_baja_vehiculo(%L, ''x'')', pg_temp.v('e')), 'se deshace tras cambios del mismo día');
select is(pg_temp.fila('e'), '1005AAA S-002 activo', 'vuelven la placa y el titular últimos');
select is((select count(*)::int from app.vehiculo_placa where vehiculo_id = pg_temp.v('e') and vigente_hasta is null)
  + (select count(*)::int from app.titularidad where vehiculo_id = pg_temp.v('e') and vigente_hasta is null), 2, 'una sola abierta de cada una');

-- ============================================================ bloqueo puesto a la persona mientras el vehículo estaba de baja
select pg_temp.como('c');
insert into ids select 'fa', public.guardar_persona(null, 'S-007', 'Persona Q7 Fabi', null, 'natural');
insert into ids select 'f', public.registrar_vehiculo('F', 'hoja_ruta', pg_temp.v('l1'), '1009AAA', pg_temp.v('fa'), '2026-01-01');
select public.dar_baja_vehiculo(pg_temp.v('f'), null, 'error');
select public.bloquear_socio(pg_temp.v('fa'), null, 'debe frecuencias');
select public.deshacer_baja_vehiculo(pg_temp.v('f'), 'x');
select is(app.bloqueo_de(pg_temp.org(), pg_temp.v('f')), 'debe frecuencias', 'deshacer no se salta el bloqueo puesto mientras estaba de baja');

select * from finish();
rollback;
