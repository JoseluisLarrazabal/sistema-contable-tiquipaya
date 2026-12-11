begin;
select plan(212);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nadie@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

-- Ids creados por los RPC, para usarlos en las pruebas siguientes.
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;

-- ===================================================== CON A: líneas y personas
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';

select lives_ok($$insert into ids select 'l1', public.guardar_linea('L1', 'Línea 1')$$, 'CON crea línea');
select lives_ok($$insert into ids select 'l1b', public.guardar_linea('L1', 'Línea Uno')$$, 'guardar_linea con el mismo código no duplica');
select is((select v from ids where k = 'l1b'), (select v from ids where k = 'l1'), 'mismo id de línea');
select is((select nombre from public.v_lineas where codigo = 'L1'), 'Línea Uno', 'guardar_linea actualiza el nombre');
select lives_ok($$insert into ids select 'l2', public.guardar_linea('L2', 'Línea 2')$$, 'segunda línea');
select throws_ok($$select public.guardar_linea('', 'x')$$, 'P0001', 'código y nombre de la línea son obligatorios', 'línea sin código');

select lives_ok($$insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural', '70011122')$$, 'CON crea persona con código del legado');
select results_eq($$select codigo, documento, tipo, telefono from public.v_personas where id = (select v from ids where k = 'juan')$$,
  $$values ('S-001', '1234567', 'natural', '70011122')$$, 'datos de la persona');
select throws_ok($$select public.guardar_persona(null, 'S-002', 'Otro', '123-4567', 'natural')$$, 'P0001', 'ya existe una persona con ese documento',
  'documento duplicado (normalizado) -> mensaje legible');
select throws_ok($$select public.guardar_persona(null, 'S-001', 'Otro', '999', 'natural')$$, 'P0001', 'ya existe una persona con ese código',
  'código duplicado -> mensaje legible');
select lives_ok($$insert into ids select 'juan2', public.guardar_persona(null, 'S-003', 'Juan Pérez', '7654321', 'natural')$$, 'homónimo con otro documento: permitido');
select is((select count(*)::int from public.v_personas where nombre = 'Juan Pérez'), 2, 'dos homónimos conviven');
select lives_ok($$insert into ids select 'maria', public.guardar_persona(null, null, 'María Gómez', null, 'natural')$$, 'persona sin documento ni código');
select is((select codigo from public.v_personas where id = (select v from ids where k = 'maria')), 'PER-0001', 'código generado PER-0001');
select lives_ok($$insert into ids select 'maria2', public.guardar_persona(null, null, 'Maria Gomez', null, 'natural')$$, 'dos personas sin documento (homónimas casi)');
select is((select codigo from public.v_personas where id = (select v from ids where k = 'maria2')), 'PER-0002', 'siguiente PER-0002');
select lives_ok($$insert into ids select 'pedro', public.guardar_persona(null, 'PER-0010', 'Pedro 100% Fiel', '55555', 'natural')$$, 'código manual con el formato generado');
select lives_ok($$insert into ids select 'empresa', public.guardar_persona(null, null, 'Empresa SRL', 'NIT-900', 'juridica')$$, 'persona jurídica con código generado');
select results_eq($$select codigo, tipo from public.v_personas where id = (select v from ids where k = 'empresa')$$,
  $$values ('PER-0011', 'juridica')$$, 'el generado sigue al mayor existente (sin choque con PER-0010)');
select throws_ok($$select public.guardar_persona(null, null, 'X', '1', 'otro')$$, 'P0001', 'tipo inválido: otro', 'tipo inválido');
select throws_ok($$select public.guardar_persona(null, null, ' ', '1', 'natural')$$, 'P0001', 'el nombre es obligatorio', 'nombre vacío');
select throws_ok($$select public.guardar_persona(null, null, 'X', '---', 'natural')$$, 'P0001', 'documento inválido', 'documento sin caracteres alfanuméricos');
select throws_ok($$select public.guardar_persona('99999999-0000-0000-0000-000000000000', null, 'X', '1', 'natural')$$, 'P0002', 'persona no encontrada', 'actualizar persona inexistente');
select throws_ok($$select public.guardar_persona((select v from ids where k = 'juan2'), null, 'Juan Pérez', '1234567', 'natural')$$, 'P0001',
  'ya existe una persona con ese documento', 'actualizar con el documento de otra persona');

-- Socio y proveedor a la vez: una sola persona.
select lives_ok($$select public.guardar_persona((select v from ids where k = 'juan'), null, 'Juan Pérez', '1234567', 'natural', '70011122', true)$$,
  'marcar a un socio como proveedor actualiza la misma persona');
select results_eq($$select codigo, es_proveedor, es_cliente from public.v_personas where id = (select v from ids where k = 'juan')$$,
  $$values ('S-001', true, false)$$, 'actualizar conserva el código y fija la bandera');
select is((select count(*)::int from public.v_personas where documento = '1234567'), 1, 'sin duplicar a la persona');

-- ===================================================== afiliación
select lives_ok($$insert into ids select 'af1', public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'l1'), '2020-01-01')$$, 'afiliar a la línea 1');
select throws_ok($$select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'l1'), '2020-06-01')$$, 'P0001',
  'la persona ya está afiliada a esa línea en ese periodo', 'afiliación solapada en la misma línea -> mensaje legible');
select lives_ok($$select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'l2'), '2020-01-01')$$, 'misma persona en otra línea: permitido');
select results_eq($$select es_socio, es_proveedor from public.v_personas where id = (select v from ids where k = 'juan')$$,
  $$values (true, true)$$, 'socio y proveedor a la vez');
select is((select es_socio from public.v_personas where id = (select v from ids where k = 'maria')), false, 'sin afiliación no es socio');
select throws_ok($$select public.afiliar((select v from ids where k = 'maria'), (select v from ids where k = 'l1'), (now() + interval '10 days')::date)$$,
  'P0001', 'la fecha no puede ser futura', 'afiliación a fecha futura');
select lives_ok($$select public.dar_baja_afiliacion((select v from ids where k = 'af1'), '2020-12-31', 'retiro voluntario')$$, 'dar de baja la afiliación');
select throws_ok($$select public.dar_baja_afiliacion((select v from ids where k = 'af1'), '2021-01-31')$$, 'P0001', 'la afiliación ya tiene baja', 'segunda baja');
select throws_ok($$select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'l1'), '2020-12-31')$$, 'P0001',
  'la persona ya está afiliada a esa línea en ese periodo', 'reingreso que solapa el último día de la afiliación anterior');
select lives_ok($$select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'l1'), '2021-01-01')$$, 'reingreso = fila nueva');
select is((select count(*)::int from public.v_afiliaciones where persona_id = (select v from ids where k = 'juan') and linea_codigo = 'L1'), 2, 'historia de afiliaciones conservada');
select lives_ok($$insert into ids select 'af3', public.afiliar((select v from ids where k = 'maria'), (select v from ids where k = 'l1'), '2020-03-01')$$, 'afiliar a María');
select throws_ok($$select public.dar_baja_afiliacion((select v from ids where k = 'af3'), '2020-02-01')$$, 'P0001', 'fecha de baja inválida', 'baja anterior al inicio');
select is((select es_socio from public.v_personas where id = (select v from ids where k = 'maria')), true, 'con afiliación abierta es socio');
select lives_ok($$select public.dar_baja_afiliacion((select v from ids where k = 'af3'), '2020-04-01')$$, 'baja de María');
select is((select es_socio from public.v_personas where id = (select v from ids where k = 'maria')), false, 'sin afiliación abierta deja de ser socio');
select throws_ok($$select public.afiliar('99999999-0000-0000-0000-000000000000', (select v from ids where k = 'l1'))$$, 'P0002', 'persona no encontrada', 'afiliar persona inexistente');
select throws_ok($$select public.afiliar((select v from ids where k = 'maria'), '99999999-0000-0000-0000-000000000000')$$, 'P0002', 'línea no encontrada', 'afiliar a línea inexistente');

-- ===================================================== vehículos
select lives_ok($$insert into ids select 'v1', public.registrar_vehiculo('V-001', 'hoja_ruta', (select v from ids where k = 'l1'), 'abc-123', (select v from ids where k = 'juan'), '2020-01-01')$$,
  'registrar vehículo con placa y titular iniciales');
select results_eq($$select codigo, modalidad, linea_nombre, placa_actual, titular_nombre from public.v_vehiculos where id = (select v from ids where k = 'v1')$$,
  $$values ('V-001', 'hoja_ruta', 'Línea Uno', 'ABC123', 'Juan Pérez')$$, 'placa normalizada, línea y titular actuales');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'ABC 123', (select v from ids where k = 'maria'), '2020-06-01')$$, 'P0001',
  'esa placa ya pertenece a otro vehículo en ese periodo', 'placa duplicada con otro formato -> mensaje legible');
select is((select count(*)::int from public.v_vehiculos), 1, 'el rechazo no deja un vehículo a medias');
select throws_ok($$select public.registrar_vehiculo(null, 'taxi', null, 'ZZZ000', (select v from ids where k = 'maria'))$$, 'P0001', 'modalidad inválida: taxi', 'modalidad inválida');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, '--', (select v from ids where k = 'maria'))$$, 'P0001', 'placa inválida', 'placa vacía');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'ZZZ000', '99999999-0000-0000-0000-000000000000')$$, 'P0002', 'persona no encontrada', 'titular inexistente');
select lives_ok($$insert into ids select 'v2', public.registrar_vehiculo(null, 'camioneta', null, 'DEF456', (select v from ids where k = 'juan'), '2020-02-01')$$, 'segundo vehículo del mismo titular');
select is((select codigo from public.v_vehiculos where id = (select v from ids where k = 'v2')), 'VEH-0001', 'código de vehículo generado');
select throws_ok($$select public.registrar_vehiculo('V-001', 'camioneta', null, 'ZZZ000', (select v from ids where k = 'maria'))$$, 'P0001',
  'ya existe un vehículo con ese código', 'código de vehículo duplicado');
select is((select count(*)::int from public.v_vehiculos where titular_id = (select v from ids where k = 'juan')), 2, 'una persona con varios vehículos');
select lives_ok($$insert into ids select 'v3', public.registrar_vehiculo(null, 'volqueta', null, 'GHI789', (select v from ids where k = 'maria'))$$, 'fecha por defecto = hoy de la org');
select is((select vigente_desde from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v3') and tipo = 'placa'),
  (now() at time zone 'America/La_Paz')::date, 'la vigencia inicia hoy en la zona de la org');

-- T12: cambio de placa y de titular conserva ids e historia.
select lives_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'xyz-999', '2021-03-01', 'cambio de placa por reposición')$$, 'cambiar placa');
select results_eq($$select placa_actual, codigo from public.v_vehiculos where id = (select v from ids where k = 'v1')$$,
  $$values ('XYZ999', 'V-001')$$, 'T12: el vehículo conserva su id y código; la placa actual cambia');
select results_eq($$select valor, vigente_desde, vigente_hasta from public.v_historial_vehiculo
  where vehiculo_id = (select v from ids where k = 'v1') and tipo = 'placa' order by vigente_desde$$,
  $$values ('ABC123', '2020-01-01'::date, '2021-02-28'::date), ('XYZ999', '2021-03-01'::date, null::date)$$,
  'T12: la vigencia anterior cierra el día previo y se abre otra');
select lives_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'maria2'), '2022-05-10', 'venta')$$, 'transferir');
select results_eq($$select valor, vigente_desde, vigente_hasta from public.v_historial_vehiculo
  where vehiculo_id = (select v from ids where k = 'v1') and tipo = 'titular' order by vigente_desde$$,
  $$values ('Juan Pérez', '2020-01-01'::date, '2022-05-09'::date), ('Maria Gomez', '2022-05-10'::date, null::date)$$,
  'T12: la titularidad anterior cierra el día previo');
select results_eq($$select tipo, valor from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v1')
  and vigente_desde <= '2020-06-01' and coalesce(vigente_hasta, 'infinity') >= '2020-06-01' order by tipo$$,
  $$values ('placa', 'ABC123'), ('titular', 'Juan Pérez')$$, 'T12: a una fecha pasada, la placa y el titular de entonces');
select results_eq($$select tipo, valor from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v1')
  and vigente_desde <= '2021-06-01' and coalesce(vigente_hasta, 'infinity') >= '2021-06-01' order by tipo$$,
  $$values ('placa', 'XYZ999'), ('titular', 'Juan Pérez')$$, 'T12: 2021-06-01 nueva placa, mismo titular');
select results_eq($$select tipo, valor from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v1')
  and vigente_desde <= '2022-06-01' and coalesce(vigente_hasta, 'infinity') >= '2022-06-01' order by tipo$$,
  $$values ('placa', 'XYZ999'), ('titular', 'Maria Gomez')$$, 'T12: 2022-06-01 nuevo titular');
select is((select count(*)::int from public.v_vehiculos where id = (select v from ids where k = 'v1')), 1, 'T12: sigue siendo un solo vehículo');

select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'AAA111', '2021-03-01')$$, 'P0001',
  'la fecha debe ser posterior al inicio de la placa vigente (2021-03-01)', 'fecha igual al inicio de la placa vigente');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'AAA111', '2020-05-01')$$, 'P0001',
  'la fecha debe ser posterior al inicio de la placa vigente (2021-03-01)', 'fecha anterior al inicio de la placa vigente');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'xyz 999', '2023-01-01')$$, 'P0001', 'la placa no cambia', 'misma placa');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'AAA111', (now() + interval '10 days')::date)$$, 'P0001',
  'la fecha no puede ser futura', 'cambio de placa a futuro');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'GHI-789', '2023-01-01')$$, 'P0001',
  'esa placa ya pertenece a otro vehículo en ese periodo', 'placa vigente de otro vehículo');
select is((select placa_actual from public.v_vehiculos where id = (select v from ids where k = 'v1')), 'XYZ999', 'el rechazo no cerró la placa vigente');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'juan'), '2022-05-10')$$, 'P0001',
  'la fecha debe ser posterior al inicio de la titularidad vigente (2022-05-10)', 'fecha igual al inicio de la titularidad vigente');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'juan'), '2022-01-01')$$, 'P0001',
  'la fecha debe ser posterior al inicio de la titularidad vigente (2022-05-10)', 'fecha anterior al inicio de la titularidad vigente');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'maria2'), '2023-01-01')$$, 'P0001',
  'la persona ya es el titular', 'transferir al mismo titular');

-- Una placa liberada puede reasignarse; solapada no.
select lives_ok($$insert into ids select 'v4', public.registrar_vehiculo('V-004', 'camioneta', null, 'ABC123', (select v from ids where k = 'juan'), '2021-03-01')$$,
  'la placa vieja, ya liberada, la usa otro vehículo');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'ABC123', (select v from ids where k = 'juan'), '2020-06-01')$$, 'P0001',
  'esa placa ya pertenece a otro vehículo en ese periodo', 'esa placa, en un periodo que solapa, se rechaza');

-- Baja de vehículo.
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v2'), '2020-01-15')$$, 'P0001', 'fecha de baja inválida', 'baja anterior al inicio de sus vigencias');
select lives_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v2'), '2022-01-01', 'chatarra')$$, 'dar de baja el vehículo');
select results_eq($$select baja_fecha, placa_actual, titular_id from public.v_vehiculos where id = (select v from ids where k = 'v2')$$,
  $$values ('2022-01-01'::date, null::text, null::uuid)$$, 'baja con fecha; sin placa ni titular vigentes');
select results_eq($$select vigente_hasta from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v2') order by tipo$$,
  $$values ('2022-01-01'::date), ('2022-01-01'::date)$$, 'la baja cierra placa y titularidad; la historia queda');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v2'), 'NEW111', '2023-01-01')$$, 'P0001', 'el vehículo está dado de baja', 'no se cambia la placa de un vehículo de baja');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v2'), (select v from ids where k = 'maria'), '2023-01-01')$$, 'P0001', 'el vehículo está dado de baja', 'no se transfiere un vehículo de baja');
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v2'), '2023-01-01')$$, 'P0001', 'el vehículo ya está dado de baja', 'segunda baja');

-- Fechas infinitas: rechazadas antes de escribir.
select throws_ok($$select public.afiliar((select v from ids where k = 'maria'), (select v from ids where k = 'l2'), '-infinity')$$, 'P0001', 'fecha inválida', 'afiliar rechaza -infinity');
select throws_ok($$select public.dar_baja_afiliacion((select id from app.afiliacion where vigente_hasta is null limit 1), '-infinity')$$, 'P0001', 'fecha inválida', 'baja de afiliación rechaza -infinity');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'INF000', (select v from ids where k = 'maria'), '-infinity')$$, 'P0001', 'fecha inválida', 'registrar_vehiculo rechaza -infinity');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'INF111', '-infinity')$$, 'P0001', 'fecha inválida', 'cambiar_placa rechaza -infinity');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'juan'), '-infinity')$$, 'P0001', 'fecha inválida', 'transferir rechaza -infinity');
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v3'), '-infinity')$$, 'P0001', 'fecha inválida', 'baja de vehículo rechaza -infinity');
select throws_ok($$select public.afiliar((select v from ids where k = 'maria'), (select v from ids where k = 'l2'), 'infinity')$$, 'P0001', 'fecha inválida', 'afiliar rechaza infinity');
select throws_ok($$select public.dar_baja_afiliacion((select id from app.afiliacion where vigente_hasta is null limit 1), 'infinity')$$, 'P0001', 'fecha inválida', 'baja de afiliación rechaza infinity');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'INF000', (select v from ids where k = 'maria'), 'infinity')$$, 'P0001', 'fecha inválida', 'registrar_vehiculo rechaza infinity');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'INF111', 'infinity')$$, 'P0001', 'fecha inválida', 'cambiar_placa rechaza infinity');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'juan'), 'infinity')$$, 'P0001', 'fecha inválida', 'transferir rechaza infinity');
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v3'), 'infinity')$$, 'P0001', 'fecha inválida', 'baja de vehículo rechaza infinity');

-- ===================================================== SQL directo (dueño): la historia no se reescribe
reset role;
select throws_ok($$update app.vehiculo_placa set placa = 'QQQ111' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se cierra la vigencia abierta', 'no se cambia la placa de una fila');
select throws_ok($$update app.vehiculo_placa set vigente_hasta = '2021-02-27' where vehiculo_id = (select v from ids where k = 'v1') and placa = 'ABC123'$$, 'P0001',
  'la historia no se reescribe: solo se cierra la vigencia abierta', 'no se reabre ni se edita una vigencia cerrada (placa)');
select throws_ok($$update app.titularidad set persona_id = (select v from ids where k = 'juan') where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se cierra la vigencia abierta', 'no se cambia el titular de una fila');
select throws_ok($$update app.titularidad set vigente_hasta = '2022-01-01' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is not null$$, 'P0001',
  'la historia no se reescribe: solo se cierra la vigencia abierta', 'no se edita una vigencia cerrada (titularidad)');
select throws_ok($$delete from app.vehiculo_placa where vehiculo_id = (select v from ids where k = 'v1')$$, 'P0001', 'la historia no se borra', 'no se borran placas');
select throws_ok($$delete from app.titularidad where vehiculo_id = (select v from ids where k = 'v1')$$, 'P0001', 'la historia no se borra', 'no se borran titularidades');
set local session_replication_role = replica;
select throws_ok($$delete from app.titularidad where vehiculo_id = (select v from ids where k = 'v1')$$, 'P0001', 'la historia no se borra', 'el trigger de historia sigue activo con replica');
set local session_replication_role = origin;
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v1'), 'OLD001', '2019-01-01', '2019-12-31')$$, 'P0001',
  'la fecha debe ser posterior al inicio de la vigencia vigente', 'no se inserta una placa anterior a la historia');
select throws_ok($$insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v1'), (select v from ids where k = 'juan'), '2019-01-01', '2019-12-31')$$, 'P0001',
  'la fecha debe ser posterior al inicio de la vigencia vigente', 'no se inserta un titular anterior a la historia');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v3'), 'XYZ999', (now() + interval '1 day')::date)$$, '23P01', null,
  'SQL directo: la misma placa en dos vehículos a la vez falla (exclusión)');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v3'), 'JKL012', (now() + interval '1 day')::date)$$, '23P01', null,
  'SQL directo: dos placas vigentes para un vehículo fallan (exclusión)');
select throws_ok($$insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v3'), (select v from ids where k = 'juan'), (now() + interval '1 day')::date)$$, '23P01', null,
  'SQL directo: dos titulares a la vez fallan (exclusión)');
select throws_ok($$insert into app.afiliacion (org_id, persona_id, linea_id, vigente_desde)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'juan'), (select v from ids where k = 'l2'), '2020-05-05')$$, '23P01', null,
  'SQL directo: afiliación solapada falla (exclusión)');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v3'), 'abc 1', '2030-01-01')$$, '23514', null, 'SQL directo: placa sin normalizar falla (check)');
select throws_ok($$insert into app.persona (org_id, codigo, nombre, documento, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z1', 'Z', '123-4567', 'natural')$$,
  '23505', null, 'SQL directo: documento repetido (normalizado) falla');
select throws_ok($$insert into app.persona (org_id, codigo, nombre, documento, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z1', 'Z', '--', 'natural')$$,
  '23514', null, 'SQL directo: documento sin alfanuméricos falla (check)');
select throws_ok($$insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z1', 'taxi')$$,
  '23514', null, 'SQL directo: modalidad inválida falla (check)');
select throws_ok($$insert into app.afiliacion (org_id, persona_id, linea_id, vigente_desde)
  values ('bbbbbbbb-0000-0000-0000-000000000001', (select v from ids where k = 'juan'), (select v from ids where k = 'l2'), '2030-01-01')$$, '23503', null,
  'SQL directo: FK compuesta rechaza persona de otra org');
select throws_ok($$delete from app.persona where id = (select v from ids where k = 'maria')$$, 'P0001', 'no se borran registros de persona', 'no se borran personas');
select throws_ok($$delete from app.vehiculo where id = (select v from ids where k = 'v3')$$, 'P0001', 'no se borran registros de vehiculo', 'no se borran vehículos');
select throws_ok($$delete from app.afiliacion where persona_id = (select v from ids where k = 'juan')$$, 'P0001', 'no se borran registros de afiliacion', 'no se borran afiliaciones');
select throws_ok($$truncate app.persona cascade$$, '42501', null, 'TRUNCATE de persona falla (auditoría)');

-- Fechas infinitas con SQL directo (check isfinite).
insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z-INF', 'camioneta');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values ('aaaaaaaa-0000-0000-0000-000000000001', (select id from app.vehiculo where codigo = 'Z-INF'), 'INF1', '-infinity')$$, '23514', null, 'SQL directo: placa desde -infinity');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values ('aaaaaaaa-0000-0000-0000-000000000001', (select id from app.vehiculo where codigo = 'Z-INF'), 'INF1', 'infinity')$$, '23514', null, 'SQL directo: placa desde infinity');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta) values ('aaaaaaaa-0000-0000-0000-000000000001', (select id from app.vehiculo where codigo = 'Z-INF'), 'INF1', '2040-01-01', 'infinity')$$, '23514', null, 'SQL directo: placa hasta infinity');
select throws_ok($$insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values ('aaaaaaaa-0000-0000-0000-000000000001', (select id from app.vehiculo where codigo = 'Z-INF'), (select v from ids where k = 'juan'), '-infinity')$$, '23514', null, 'SQL directo: titularidad desde -infinity');
select throws_ok($$insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde, vigente_hasta) values ('aaaaaaaa-0000-0000-0000-000000000001', (select id from app.vehiculo where codigo = 'Z-INF'), (select v from ids where k = 'juan'), '2040-01-01', 'infinity')$$, '23514', null, 'SQL directo: titularidad hasta infinity');
select throws_ok($$insert into app.afiliacion (org_id, persona_id, linea_id, vigente_desde) values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'maria'), (select v from ids where k = 'l2'), '-infinity')$$, '23514', null, 'SQL directo: afiliación desde -infinity');
select throws_ok($$insert into app.afiliacion (org_id, persona_id, linea_id, vigente_desde, vigente_hasta) values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'maria'), (select v from ids where k = 'l2'), '2040-01-01', 'infinity')$$, '23514', null, 'SQL directo: afiliación hasta infinity');
select throws_ok($$update app.vehiculo set baja_fecha = 'infinity' where codigo = 'Z-INF'$$, '23514', null, 'SQL directo: baja_fecha infinity');
select throws_ok($$update app.vehiculo set baja_fecha = '-infinity' where codigo = 'Z-INF'$$, '23514', null, 'SQL directo: baja_fecha -infinity');

-- ===================================================== roles
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}'; -- AUX A

select throws_ok($$select public.guardar_linea('L9', 'x')$$, '42501', null, 'AUX no guarda líneas');
select throws_ok($$select public.guardar_persona(null, null, 'X', '1', 'natural')$$, '42501', null, 'AUX no guarda personas');
select throws_ok($$select public.afiliar((select v from ids where k = 'maria'), (select v from ids where k = 'l1'))$$, '42501', null, 'AUX no afilia');
select throws_ok($$select public.dar_baja_afiliacion((select v from ids where k = 'af3'))$$, '42501', null, 'AUX no da de baja afiliaciones');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'ZZZ000', (select v from ids where k = 'maria'))$$, '42501', null, 'AUX no registra vehículos');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v1'), 'ZZZ000')$$, '42501', null, 'AUX no cambia placas');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'maria'))$$, '42501', null, 'AUX no transfiere');
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v3'))$$, '42501', null, 'AUX no da de baja vehículos');
select throws_ok($$insert into app.persona (org_id, codigo, nombre, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Q', 'Q', 'natural')$$, '42501', null, 'AUX no inserta directo');
select is_empty($$select 1 from app.persona union all select 1 from app.afiliacion union all select 1 from app.vehiculo
  union all select 1 from app.vehiculo_placa union all select 1 from app.titularidad union all select 1 from app.linea$$, 'AUX no lee las tablas (RLS)');
select is_empty($$select 1 from public.v_personas union all select 1 from public.v_vehiculos union all select 1 from public.v_historial_vehiculo
  union all select 1 from public.v_afiliaciones union all select 1 from public.v_lineas$$, 'AUX no lee las vistas');
select ok(not exists (select 1 from pg_proc p, unnest(p.proargnames) n
  where p.oid = 'public.buscar_socios(text)'::regprocedure and (n like '%telefono%' or n = 'documento')),
  'buscar_socios no devuelve teléfono ni documento completo');

-- ===================================================== buscar_socios (AUX)
select results_eq($$select persona_codigo, vehiculo_codigo, placa_historica, placa_actual, linea, modalidad, coincidencia from public.buscar_socios('abc-123')$$,
  $$values ('S-001', 'V-004', false, 'ABC123', null, 'camioneta', 'placa'), ('PER-0002', 'V-001', true, 'XYZ999', 'Línea Uno', 'hoja_ruta', 'placa')$$,
  'por placa: actual primero, histórica marcada, con titular y placa actual de cada vehículo');
select results_eq($$select vehiculo_codigo from public.buscar_socios('XYZ 999')$$, $$values ('V-001')$$, 'placa actual, otro formato');
select bag_eq($$select persona_codigo, vehiculo_codigo from public.buscar_socios('perez')$$,
  $$values ('S-001', 'V-004'), ('S-003', null)$$, 'homónimos: dos personas distintas, una con vehículo y otra sin');
select is((select count(*)::int from public.buscar_socios('PÉREZ')), 2, 'sin acentos ni mayúsculas (entrada con tilde)');
select is((select count(*)::int from public.buscar_socios('juan PEREZ')), 2, 'sin acentos ni mayúsculas (nombre completo)');
select bag_eq($$select persona_codigo, vehiculo_codigo from public.buscar_socios('maria gomez')$$,
  $$values ('PER-0002', 'V-001'), ('PER-0001', 'VEH-0002')$$,
  'una fila por persona-vehículo: V-001 pasó a Maria Gomez; María Gómez tiene VEH-0002');
select results_eq($$select documento_enmascarado, es_socio from public.buscar_socios('7654321')$$, $$values ('****321', false)$$, 'AUX: documento exacto, enmascarado (últimos 3)');
select is_empty($$select 1 from public.buscar_socios('76543')$$, 'AUX: documento parcial no devuelve nada (no se adivina)');
select results_eq($$select documento_enmascarado from public.buscar_socios('s-001')$$, $$values ('****567')$$, 'por código, documento enmascarado');
select results_eq($$select persona_codigo from public.buscar_socios('per-0011')$$, $$values ('PER-0011')$$, 'por código en minúsculas');
select results_eq($$select persona_codigo from public.buscar_socios('100%')$$, $$values ('PER-0010')$$, '% se busca como texto literal');
select is_empty($$select 1 from public.buscar_socios('%%%')$$, '%%% no es comodín');
select is_empty($$select 1 from public.buscar_socios('___')$$, '___ no es comodín');
select is_empty($$select 1 from public.buscar_socios('\\\')$$, 'barras invertidas no rompen el patrón');
select throws_ok($$select * from public.buscar_socios('ab')$$, 'P0001', 'escriba al menos 3 caracteres', 'texto demasiado corto');
select throws_ok($$select * from public.buscar_socios(null)$$, 'P0001', 'escriba al menos 3 caracteres', 'texto nulo');
select is((select es_socio from public.buscar_socios('s-001')), true, 'es_socio sale de la afiliación abierta');
select is_empty($$select 1 from public.buscar_socios('V-004')$$, 'el código de vehículo no se busca (solo placa)');

-- ===================================================== ADM / CON
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}'; -- ADM A
select lives_ok($$select public.guardar_persona(null, 'ADM-1', 'Hecho por ADM', '88888', 'natural')$$, 'ADM guarda personas');
select results_eq($$select documento_enmascarado from public.buscar_socios('88888')$$, $$values ('**888')$$, 'ADM también recibe el documento enmascarado');
select is((select count(*)::int from public.buscar_socios('76543')), 1, 'ADM busca documento parcial');
select ok((select count(*) from public.v_personas) > 0, 'ADM lee v_personas');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}'; -- CON A
select ok((select count(*) from public.v_vehiculos) > 0 and (select count(*) from app.titularidad) > 0, 'CON lee vistas y tablas');
select is((select count(*)::int from public.buscar_socios('76543')), 1, 'CON busca documento parcial');

-- ===================================================== aislamiento: Org B
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}'; -- ADM B
select lives_ok($$insert into ids select 'bl1', public.guardar_linea('L1', 'Línea B')$$, 'B crea su línea L1 (mismo código que A)');
select isnt((select v from ids where k = 'bl1'), (select v from ids where k = 'l1'), 'líneas distintas por org');
select lives_ok($$insert into ids select 'bjuan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural')$$, 'B crea persona con el mismo código y documento que A');
select lives_ok($$insert into ids select 'bnueva', public.guardar_persona(null, null, 'Sin código B', null, 'natural')$$, 'B genera su propio consecutivo');
select is((select codigo from public.v_personas where id = (select v from ids where k = 'bnueva')), 'PER-0001', 'el consecutivo es por org');
select lives_ok($$insert into ids select 'bv1', public.registrar_vehiculo('V-001', 'hoja_ruta', (select v from ids where k = 'bl1'), 'XYZ999', (select v from ids where k = 'bjuan'), '2020-01-01')$$,
  'B usa la misma placa que A en su propia org');

select throws_ok($$select public.guardar_persona((select v from ids where k = 'juan'), null, 'Hackeado', '1', 'natural')$$, 'P0002', 'persona no encontrada', 'B no actualiza una persona de A');
select throws_ok($$select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'bl1'))$$, 'P0002', 'persona no encontrada', 'B no afilia a una persona de A');
select throws_ok($$select public.afiliar((select v from ids where k = 'bjuan'), (select v from ids where k = 'l1'))$$, 'P0002', 'línea no encontrada', 'B no afilia a una línea de A');
select throws_ok($$select public.dar_baja_afiliacion((select v from ids where k = 'af1'))$$, 'P0002', 'afiliación no encontrada', 'B no da de baja una afiliación de A');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'BBB111', (select v from ids where k = 'juan'))$$, 'P0002', 'persona no encontrada', 'B no registra con titular de A');
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', (select v from ids where k = 'l1'), 'BBB111', (select v from ids where k = 'bjuan'))$$, 'P0002', 'línea no encontrada', 'B no registra con línea de A');
select throws_ok($$select public.cambiar_placa((select v from ids where k = 'v3'), 'BBB111')$$, 'P0002', 'vehículo no encontrado', 'B no cambia la placa de un vehículo de A');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v3'), (select v from ids where k = 'bjuan'))$$, 'P0002', 'vehículo no encontrado', 'B no transfiere un vehículo de A');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'bv1'), (select v from ids where k = 'juan'))$$, 'P0002', 'persona no encontrada', 'B no transfiere a una persona de A');
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v3'))$$, 'P0002', 'vehículo no encontrado', 'B no da de baja un vehículo de A');
select results_eq($$select count(*)::int from public.v_personas$$, array[2], 'B ve solo sus 2 personas');
select results_eq($$select count(*)::int from public.v_vehiculos$$, array[1], 'B ve solo su vehículo');
select is_empty($$select 1 from public.v_personas where id in (select v from ids where k in ('juan', 'maria'))$$, 'B: ids de personas de A no devuelven nada');
select is_empty($$select 1 from public.v_vehiculos where id in (select v from ids where k in ('v1', 'v3'))$$, 'B: ids de vehículos de A no devuelven nada');
select is_empty($$select 1 from public.v_historial_vehiculo where vehiculo_id in (select v from ids where k in ('v1', 'v3'))$$, 'B: historial de vehículos de A vacío');
select is_empty($$select 1 from public.v_afiliaciones where id in (select v from ids where k in ('af1', 'af3'))$$, 'B: afiliaciones de A vacías');
select is_empty($$select 1 from public.v_lineas where id in (select v from ids where k in ('l1', 'l2'))$$, 'B: líneas de A vacías');
select is_empty($$select 1 from app.titularidad where vehiculo_id in (select v from ids where k in ('v1', 'v3'))$$, 'B: titularidades de A vacías');
select is_empty($$select 1 from public.buscar_socios('perez') where persona_codigo <> 'S-001'$$, 'B: la búsqueda no trae personas de A');
select results_eq($$select vehiculo_codigo from public.buscar_socios('XYZ999')$$, $$values ('V-001')$$, 'B: la placa que A también tiene solo trae el vehículo de B');
select is_empty($$select 1 from public.buscar_socios('maria')$$, 'B: no encuentra a María de A');
select results_eq($$select persona_id from public.buscar_socios('1234567')$$, array[(select v from ids where k = 'bjuan')], 'B: documento igual al de A devuelve solo a su persona');

-- ===================================================== anon y sin membresía
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.buscar_socios('abc')$$, '42501', null, 'anon no busca socios');
select throws_ok($$select public.guardar_persona(null, null, 'X', '1', 'natural')$$, '42501', null, 'anon no guarda personas');
select throws_ok($$select public.cambiar_placa('99999999-0000-0000-0000-000000000000', 'ZZZ000')$$, '42501', null, 'anon no cambia placas');
select throws_ok($$select * from public.v_personas$$, '42501', null, 'anon no lee v_personas');
select throws_ok($$select * from public.v_vehiculos$$, '42501', null, 'anon no lee v_vehiculos');
select throws_ok($$select * from public.v_historial_vehiculo$$, '42501', null, 'anon no lee v_historial_vehiculo');
select throws_ok($$select * from app.persona$$, '42501', null, 'anon no lee app.persona');

set local role authenticated;
set local request.jwt.claims = '{"sub":"c0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select * from public.buscar_socios('abc')$$, '42501', null, 'sin membresía: buscar_socios falla');
select throws_ok($$select * from public.v_personas$$, '42501', null, 'sin membresía: v_personas falla');
select throws_ok($$select public.guardar_linea('L9', 'x')$$, '42501', null, 'sin membresía: guardar_linea falla');

-- ===================================================== límite de filas (datos de relleno como dueño)
reset role;
insert into app.persona (org_id, codigo, nombre, tipo)
  select 'aaaaaaaa-0000-0000-0000-000000000001', 'MAS-' || n, 'Masivo ' || n, 'natural' from generate_series(1, 35) n;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select is((select count(*)::int from public.buscar_socios('masivo')), 30, 'la búsqueda devuelve como máximo 30 filas');

-- ===================================================== auditoría
reset role;
select ok(exists (select 1 from app.audit_log where tabla = 'persona' and accion = 'INSERT' and registro_id = (select v::text from ids where k = 'juan')
  and actor = 'a0000000-0000-0000-0000-00000000000c' and rol = 'CON' and despues ->> 'documento' = '1234567'),
  'alta de persona auditada con actor y rol');
select ok(exists (select 1 from app.audit_log where tabla = 'vehiculo_placa' and accion = 'UPDATE' and motivo = 'cambio de placa por reposición'
  and antes ->> 'vigente_hasta' is null and despues ->> 'vigente_hasta' = '2021-02-28'),
  'cambio de placa: cierre auditado con motivo');
select ok(exists (select 1 from app.audit_log where tabla = 'titularidad' and accion = 'UPDATE' and motivo = 'venta' and despues ->> 'vigente_hasta' = '2022-05-09'),
  'transferencia: cierre auditado con motivo');
select ok(exists (select 1 from app.audit_log where tabla = 'afiliacion' and accion = 'UPDATE' and motivo = 'retiro voluntario'),
  'baja de afiliación auditada con motivo');
select ok(exists (select 1 from app.audit_log where tabla = 'vehiculo' and accion = 'UPDATE' and motivo = 'chatarra' and despues ->> 'baja_fecha' = '2022-01-01'),
  'baja de vehículo auditada con motivo');
select ok(exists (select 1 from app.audit_log where tabla = 'linea' and accion = 'INSERT'), 'línea auditada');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}'; -- CON A
select is_empty($$select 1 from public.v_bitacora where tabla = 'persona'$$, 'CON no ve la bitácora de persona (datos personales)');
select ok((select count(*) from public.v_bitacora where tabla = 'vehiculo_placa') > 0, 'CON sí ve la bitácora de vehiculo_placa');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}'; -- ADM A
select ok((select count(*) from public.v_bitacora where tabla = 'persona') > 0, 'ADM ve la bitácora de persona');
reset role;

select * from finish();
rollback;
