begin;
select plan(434);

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
-- Filas que ve la consulta, o 0 si se le niega el acceso: según el plan, la RLS devuelve vacío o 42501.
create function pg_temp.filas_o_denegado(q text) returns int language plpgsql as $$
declare n int;
begin
  execute 'select count(*) from (' || q || ') s' into n;
  return n;
exception when insufficient_privilege then return 0;
end $$;
grant execute on function pg_temp.filas_o_denegado(text) to authenticated;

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
select lives_ok($$insert into ids select 'pedro', public.guardar_persona(null, 'PER-0010', 'Pedro 100% Fiel', '55555', 'natural', null, null, null, true)$$, 'código manual con el formato generado');
select lives_ok($$insert into ids select 'empresa', public.guardar_persona(null, null, 'Empresa SRL', 'NIT-900', 'juridica', null, null, null, true)$$, 'persona jurídica con código generado');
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

-- Actualizar: null conserva; '' borra documento y teléfono; las banderas se cambian una a una.
select lives_ok($$select public.guardar_persona((select v from ids where k = 'juan'), null, null, null, null, null, null, null, null)$$, 'actualizar con todo null');
select results_eq($$select codigo, nombre, documento, tipo, telefono, es_proveedor, es_trabajador, es_cliente from public.v_personas where id = (select v from ids where k = 'juan')$$,
  $$values ('S-001', 'Juan Pérez', '1234567', 'natural', '70011122', true, false, false)$$, 'null conserva código, nombre, documento, tipo, teléfono y banderas');
select lives_ok($$select public.guardar_persona((select v from ids where k = 'juan'), null, null, null, null, null, p_es_trabajador => true)$$, 'solo es_trabajador');
select results_eq($$select es_proveedor, es_trabajador, es_cliente, telefono from public.v_personas where id = (select v from ids where k = 'juan')$$,
  $$values (true, true, false, '70011122')$$, 'es_trabajador cambia; proveedor, cliente y teléfono se conservan');
select lives_ok($$select public.guardar_persona((select v from ids where k = 'juan'), null, null, null, null, null, p_es_cliente => true)$$, 'solo es_cliente');
select results_eq($$select es_proveedor, es_trabajador, es_cliente from public.v_personas where id = (select v from ids where k = 'juan')$$,
  $$values (true, true, true)$$, 'es_cliente cambia; las otras dos se conservan');
select lives_ok($$select public.guardar_persona((select v from ids where k = 'juan'), null, null, null, null, null, p_es_proveedor => false)$$, 'solo es_proveedor en false');
select results_eq($$select es_proveedor, es_trabajador, es_cliente from public.v_personas where id = (select v from ids where k = 'juan')$$,
  $$values (false, true, true)$$, 'false explícito apaga la bandera; las otras se conservan');
select lives_ok($$select public.guardar_persona((select v from ids where k = 'juan'), null, null, null, null, null, true, false, false)$$, 'restaurar banderas');
select lives_ok($$select public.guardar_persona((select v from ids where k = 'juan2'), null, null, null, null, p_es_cliente => true)$$, 'el homónimo pasa a ser cliente');
select lives_ok($$insert into ids select 'zeta', public.guardar_persona(null, ' zeta-1 ', ' Zeta Prueba ', '99887766', 'natural', ' 71112222 ', true)$$, 'crear con espacios y código en minúsculas');
select results_eq($$select codigo, nombre, telefono, es_proveedor, es_trabajador, es_cliente from public.v_personas where id = (select v from ids where k = 'zeta')$$,
  $$values ('ZETA-1', 'Zeta Prueba', '71112222', true, false, false)$$, 'código en mayúsculas y sin espacios; al crear las banderas no dadas son false');
select lives_ok($$select public.guardar_persona((select v from ids where k = 'zeta'), null, null, '', null, '')$$, '"" borra documento y teléfono');
select results_eq($$select documento, telefono, nombre from public.v_personas where id = (select v from ids where k = 'zeta')$$,
  $$values (null::text, null::text, 'Zeta Prueba')$$, 'documento y teléfono borrados; el nombre se conserva');
select lives_ok($$select public.guardar_persona((select v from ids where k = 'zeta'), 'zeta-2', null, '99887766', null, '71112222')$$, 'restaurar documento y teléfono; código nuevo');
select results_eq($$select codigo, documento, telefono from public.v_personas where id = (select v from ids where k = 'zeta')$$,
  $$values ('ZETA-2', '99887766', '71112222')$$, 'código actualizado en mayúsculas');
select throws_ok($$select public.guardar_persona((select v from ids where k = 'zeta'), null, ' ', null, null)$$, 'P0001', 'el nombre es obligatorio', 'actualizar con nombre en blanco');
select throws_ok($$select public.guardar_persona((select v from ids where k = 'zeta'), null, null, null, 'otro')$$, 'P0001', 'tipo inválido: otro', 'actualizar con tipo inválido');
select throws_ok($$select public.guardar_persona((select v from ids where k = 'zeta'), null, null, '---', null)$$, 'P0001', 'documento inválido', 'actualizar con documento sin alfanuméricos');
select throws_ok($$select public.guardar_persona(null, null, null, '1', 'natural')$$, 'P0001', 'el nombre es obligatorio', 'crear sin nombre');
select throws_ok($$select public.guardar_persona(null, null, 'X', '1', null)$$, 'P0001', null, 'crear sin tipo');

-- Documento: el CI con sigla de departamento es la misma persona; NIT y extranjeros quedan intactos.
select throws_ok($$select public.guardar_persona(null, 'D-1', 'Otro', '1234567 CB', 'natural')$$, 'P0001', 'ya existe una persona con ese documento', '1234567 CB = 1234567');
select throws_ok($$select public.guardar_persona(null, 'D-1', 'Otro', '1234567-cb', 'natural')$$, 'P0001', 'ya existe una persona con ese documento', '1234567-cb = 1234567');
select lives_ok($$insert into ids select 'compl', public.guardar_persona(null, 'D-2', 'Con complemento', '2222222-1A CB', 'natural')$$, 'CI con complemento y sigla');
select is((select documento from public.v_personas where id = (select v from ids where k = 'compl')), '22222221A', 'se guarda 22222221A');
select throws_ok($$select public.guardar_persona(null, 'D-3', 'Otro', '2222222 1a', 'natural')$$, 'P0001', 'ya existe una persona con ese documento', 'el complemento, con o sin sigla, es la misma persona');
select lives_ok($$select public.guardar_persona(null, 'D-4', 'Mismo CI sin complemento', '2222222', 'natural')$$, 'sin complemento es otra persona');
select lives_ok($$insert into ids select 'ext', public.guardar_persona(null, 'D-5', 'Extranjero', 'E-1234567', 'natural')$$, 'documento extranjero');
select is((select documento from public.v_personas where id = (select v from ids where k = 'ext')), 'E1234567', 'solo pierde los símbolos');
select lives_ok($$insert into ids select 'extlp', public.guardar_persona(null, 'D-6', 'Extranjero LP', 'e 1234567 lp', 'natural')$$, 'extranjero que termina en sigla: otra persona');
select is((select documento from public.v_personas where id = (select v from ids where k = 'extlp')), 'E1234567LP', 'la sigla solo se quita de un CI');
select is((select documento from public.v_personas where id = (select v from ids where k = 'empresa')), 'NIT900', 'NIT intacto salvo símbolos');
select lives_ok($$insert into ids select 'corto', public.guardar_persona(null, 'AB', 'Doc Corto', '12', 'natural', null, null, null, true)$$, 'persona con código y documento de 2 caracteres');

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

-- Fechas futuras.
select throws_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'FUT000', (select v from ids where k = 'maria'), (now() + interval '10 days')::date)$$, 'P0001',
  'la fecha no puede ser futura', 'registrar_vehiculo a fecha futura');
select throws_ok($$select public.transferir_vehiculo((select v from ids where k = 'v1'), (select v from ids where k = 'juan'), (now() + interval '10 days')::date)$$, 'P0001',
  'la fecha no puede ser futura', 'transferir a fecha futura');
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v3'), (now() + interval '10 days')::date)$$, 'P0001',
  'fecha de baja inválida', 'baja de vehículo a fecha futura');
select throws_ok($$select public.dar_baja_afiliacion((select id from app.afiliacion where vigente_hasta is null limit 1), (now() + interval '10 days')::date)$$, 'P0001',
  'fecha de baja inválida', 'baja de afiliación a fecha futura');
select is((select count(*)::int from public.v_vehiculos where baja_fecha is null and codigo = 'V-001'), 1, 'los rechazos por fecha futura no cambiaron nada');

-- Códigos consecutivos: no se truncan al pasar de 4 dígitos.
select lives_ok($$insert into ids select 'nuno', public.guardar_persona(null, 'PER-12345', 'Numerado Uno', null, 'natural')$$, 'persona con código PER-12345');
select lives_ok($$insert into ids select 'ndos', public.guardar_persona(null, null, 'Numerado Dos', null, 'natural')$$, 'persona con código generado');
select is((select codigo from public.v_personas where id = (select v from ids where k = 'ndos')), 'PER-12346', 'PER-12345 -> PER-12346 (lpad no trunca)');
select lives_ok($$select public.registrar_vehiculo(' veh-9999 ', 'camioneta', null, 'NUM001', (select v from ids where k = 'nuno'), '2023-01-01')$$, 'vehículo con código VEH-9999 (en minúsculas y con espacios)');
select lives_ok($$insert into ids select 'v5', public.registrar_vehiculo(null, 'hoja_ruta', (select v from ids where k = 'l1'), 'NUM002', (select v from ids where k = 'nuno'), '2023-01-01')$$, 'vehículo con código generado');
select is((select codigo from public.v_vehiculos where id = (select v from ids where k = 'v5')), 'VEH-10000', 'VEH-9999 -> VEH-10000 (lpad no trunca)');
select lives_ok($$insert into ids select 'l3', public.guardar_linea(' l3 ', 'Línea 3')$$, 'línea con código en minúsculas y espacios');
select is((select codigo from public.v_lineas where id = (select v from ids where k = 'l3')), 'L3', 'código de línea en mayúsculas y sin espacios');
select lives_ok($$select public.guardar_linea('L3', 'Línea Tres')$$, 'el mismo código en otra forma actualiza la misma línea');
select is((select count(*)::int from public.v_lineas where codigo = 'L3'), 1, 'sin duplicar la línea');

-- guardar_vehiculo: null conserva.
select lives_ok($$select public.guardar_vehiculo((select v from ids where k = 'v5'), null, null, null)$$, 'guardar_vehiculo con todo null');
select results_eq($$select codigo, modalidad, linea_nombre from public.v_vehiculos where id = (select v from ids where k = 'v5')$$,
  $$values ('VEH-10000', 'hoja_ruta', 'Línea Uno')$$, 'null conserva código, modalidad y línea');
select lives_ok($$select public.guardar_vehiculo((select v from ids where k = 'v5'), ' v-5b ', null, null)$$, 'solo el código');
select results_eq($$select codigo, modalidad, linea_nombre from public.v_vehiculos where id = (select v from ids where k = 'v5')$$,
  $$values ('V-5B', 'hoja_ruta', 'Línea Uno')$$, 'código en mayúsculas y sin espacios; lo demás se conserva');
select lives_ok($$select public.guardar_vehiculo((select v from ids where k = 'v5'), null, (select v from ids where k = 'l2'), 'volqueta')$$, 'línea y modalidad');
select results_eq($$select codigo, modalidad, linea_nombre from public.v_vehiculos where id = (select v from ids where k = 'v5')$$,
  $$values ('V-5B', 'volqueta', 'Línea 2')$$, 'línea y modalidad cambian; el código se conserva');
select throws_ok($$select public.guardar_vehiculo((select v from ids where k = 'v5'), null, null, 'taxi')$$, 'P0001', 'modalidad inválida: taxi', 'guardar_vehiculo: modalidad inválida');
select throws_ok($$select public.guardar_vehiculo((select v from ids where k = 'v5'), 'v-001', null, null)$$, 'P0001', 'ya existe un vehículo con ese código', 'guardar_vehiculo: código repetido');
select throws_ok($$select public.guardar_vehiculo((select v from ids where k = 'v5'), null, '99999999-0000-0000-0000-000000000000', null)$$, 'P0002', 'línea no encontrada', 'guardar_vehiculo: línea inexistente');
select throws_ok($$select public.guardar_vehiculo('99999999-0000-0000-0000-000000000000', null, null, null)$$, 'P0002', 'vehículo no encontrado', 'guardar_vehiculo: vehículo inexistente');

-- reactivar_vehiculo: mismo id, historia conservada.
select lives_ok($$insert into ids select 'v6', public.registrar_vehiculo('V-006', 'camioneta', null, 'REA006', (select v from ids where k = 'nuno'), '2023-01-01')$$, 'vehículo para reactivar');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'REA007', (select v from ids where k = 'ndos'), '2023-07-01', 'x')$$, 'P0001',
  'el vehículo no está dado de baja', 'no se reactiva un vehículo en servicio');
select lives_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'v6'), '2023-06-01', 'venta a un tercero')$$, 'baja del vehículo a reactivar');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'REA007', (select v from ids where k = 'ndos'), '2023-06-01', 'x')$$, 'P0001',
  'la fecha debe ser posterior a la baja (2023-06-01)', 'reactivar el mismo día de la baja');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'REA007', (select v from ids where k = 'ndos'), '2023-05-01', 'x')$$, 'P0001',
  'la fecha debe ser posterior a la baja (2023-06-01)', 'reactivar antes de la baja');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'REA007', (select v from ids where k = 'ndos'), (now() + interval '10 days')::date, 'x')$$, 'P0001',
  'la fecha no puede ser futura', 'reactivar a fecha futura');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'REA007', (select v from ids where k = 'ndos'), '2023-07-01', ' ')$$, 'P0001',
  'el motivo es obligatorio', 'reactivar sin motivo');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), '--', (select v from ids where k = 'ndos'), '2023-07-01', 'x')$$, 'P0001',
  'placa inválida', 'reactivar con placa inválida');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'REA007', '99999999-0000-0000-0000-000000000000', '2023-07-01', 'x')$$, 'P0002',
  'persona no encontrada', 'reactivar con titular inexistente');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'XYZ999', (select v from ids where k = 'ndos'), '2023-07-01', 'x')$$, 'P0001',
  'esa placa ya pertenece a otro vehículo en ese periodo', 'reactivar con la placa vigente de otro vehículo');
select is((select baja_fecha from public.v_vehiculos where id = (select v from ids where k = 'v6')), '2023-06-01'::date, 'los rechazos no quitaron la baja');
select lives_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v6'), 'rea-006', (select v from ids where k = 'ndos'), '2023-07-01', 'retorno al servicio')$$,
  'reactivar con la misma placa de antes (liberada) y otro titular');
select results_eq($$select baja_fecha, placa_actual, titular_nombre, codigo from public.v_vehiculos where id = (select v from ids where k = 'v6')$$,
  $$values (null::date, 'REA006', 'Numerado Dos', 'V-006')$$, 'reactivado: conserva id y código; sin baja; placa y titular nuevos');
select results_eq($$select tipo, valor, vigente_desde, vigente_hasta from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v6') order by tipo, vigente_desde$$,
  $$values ('placa', 'REA006', '2023-01-01'::date, '2023-06-01'::date), ('placa', 'REA006', '2023-07-01'::date, null::date),
           ('titular', 'Numerado Uno', '2023-01-01'::date, '2023-06-01'::date), ('titular', 'Numerado Dos', '2023-07-01'::date, null::date)$$,
  'la historia anterior a la baja queda y se abre una vigencia nueva');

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
-- Fila abierta: se corrige (placa, persona, vigente_desde) y se cierra; id, org, vehículo y created_at no cambian.
select lives_ok($$update app.vehiculo_placa set placa = 'QQQ111' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'SQL directo: la placa de la fila abierta se corrige');
select is((select placa from app.vehiculo_placa where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null), 'QQQ111', 'la corrección quedó');
select lives_ok($$update app.vehiculo_placa set placa = 'XYZ999' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'SQL directo: se vuelve a corregir');
select lives_ok($$update app.titularidad set persona_id = (select v from ids where k = 'juan') where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'SQL directo: el titular de la fila abierta se corrige');
select lives_ok($$update app.titularidad set persona_id = (select v from ids where k = 'maria2') where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'SQL directo: se vuelve a corregir el titular');
select lives_ok($$update app.titularidad set vigente_desde = '2022-05-11' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'SQL directo: vigente_desde de la fila abierta se corrige');
select lives_ok($$update app.titularidad set vigente_desde = '2022-05-10' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'SQL directo: se vuelve a corregir la fecha');
select throws_ok($$update app.vehiculo_placa set id = gen_random_uuid() where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'el id de una vigencia no cambia (placa)');
select throws_ok($$update app.vehiculo_placa set vehiculo_id = (select v from ids where k = 'v3') where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'el vehículo de una vigencia no cambia (placa)');
select throws_ok($$update app.vehiculo_placa set org_id = 'bbbbbbbb-0000-0000-0000-000000000001' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'la org de una vigencia no cambia (placa)');
select throws_ok($$update app.vehiculo_placa set created_at = now() - interval '3 days' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'created_at no cambia (placa)');
select throws_ok($$update app.titularidad set vehiculo_id = (select v from ids where k = 'v3') where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'el vehículo de una vigencia no cambia (titularidad)');
select throws_ok($$update app.titularidad set created_at = now() - interval '3 days' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'created_at no cambia (titularidad)');
select throws_ok($$update app.titularidad set org_id = 'bbbbbbbb-0000-0000-0000-000000000001' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'la org de una vigencia no cambia (titularidad)');
select throws_ok($$update app.vehiculo_placa set placa = 'QQQ111' where vehiculo_id = (select v from ids where k = 'v1') and placa = 'ABC123'$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'una placa cerrada no se corrige');
select throws_ok($$update app.vehiculo_placa set vigente_hasta = '2021-02-27' where vehiculo_id = (select v from ids where k = 'v1') and placa = 'ABC123'$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'no se reabre ni se edita una vigencia cerrada (placa)');
select throws_ok($$update app.titularidad set persona_id = (select v from ids where k = 'maria2') where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is not null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'un titular cerrado no se corrige');
select throws_ok($$update app.titularidad set vigente_hasta = '2022-01-01' where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is not null$$, 'P0001',
  'la historia no se reescribe: solo se corrige la vigencia abierta', 'no se edita una vigencia cerrada (titularidad)');
select throws_ok($$delete from app.vehiculo_placa where vehiculo_id = (select v from ids where k = 'v1') and vigente_hasta is null$$, 'P0001', 'la historia no se borra', 'no se borra una placa abierta');
select throws_ok($$delete from app.vehiculo_placa where vehiculo_id = (select v from ids where k = 'v1')$$, 'P0001', 'la historia no se borra', 'no se borran placas');
select throws_ok($$delete from app.titularidad where vehiculo_id = (select v from ids where k = 'v1')$$, 'P0001', 'la historia no se borra', 'no se borran titularidades');
set local session_replication_role = replica;
select throws_ok($$delete from app.titularidad where vehiculo_id = (select v from ids where k = 'v1')$$, 'P0001', 'la historia no se borra', 'el trigger de historia sigue activo con replica');
set local session_replication_role = origin;
-- Historia anterior al alta (carga posterior): se inserta por SQL; las exclusiones impiden solapes.
select lives_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v1'), 'OLD001', '2019-01-01', '2019-12-31')$$,
  'se inserta una placa anterior al alta del vehículo');
select lives_ok($$insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v1'), (select v from ids where k = 'juan'), '2019-01-01', '2019-12-31')$$,
  'se inserta un titular anterior al alta del vehículo');
select lives_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v3'), 'OLD015', '2015-01-01', (now() at time zone 'America/La_Paz')::date - 1)$$,
  'placa 2015 hasta ayer de un vehículo dado de alta hoy');
select lives_ok($$insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v3'), (select v from ids where k = 'juan'), '2015-01-01', (now() at time zone 'America/La_Paz')::date - 1)$$,
  'titularidad 2015 hasta ayer de un vehículo dado de alta hoy');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v1'), 'OLD002', '2019-06-01', '2020-06-01')$$, '23P01', null,
  'la historia anterior que solapa la vigencia existente se rechaza (placa)');
select throws_ok($$insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v1'), (select v from ids where k = 'maria'), '2019-06-01', '2020-06-01')$$, '23P01', null,
  'la historia anterior que solapa la vigencia existente se rechaza (titularidad)');
select throws_ok($$insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta)
  values ('aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v4'), 'OLD001', '2019-06-01', '2019-07-01')$$, '23P01', null,
  'la placa de otro vehículo en ese periodo se rechaza');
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
select throws_ok($$insert into app.persona (org_id, codigo, nombre, documento, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z1', 'Z', '1234567', 'natural')$$,
  '23505', null, 'SQL directo: documento repetido falla');
select throws_ok($$insert into app.persona (org_id, codigo, nombre, documento, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z1', 'Z', '123-4567', 'natural')$$,
  '23514', null, 'SQL directo: documento sin normalizar falla (check)');
select throws_ok($$insert into app.persona (org_id, codigo, nombre, documento, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z1', 'Z', '5555555CB', 'natural')$$,
  '23514', null, 'SQL directo: documento con sigla de departamento falla (check)');
select throws_ok($$insert into app.persona (org_id, codigo, nombre, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'z1', 'Z', 'natural')$$,
  '23514', null, 'SQL directo: código de persona en minúsculas falla (check)');
select throws_ok($$insert into app.persona (org_id, codigo, nombre, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', ' Z1', 'Z', 'natural')$$,
  '23514', null, 'SQL directo: código de persona con espacios falla (check)');
select throws_ok($$insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'z-low', 'camioneta')$$,
  '23514', null, 'SQL directo: código de vehículo en minúsculas falla (check)');
select throws_ok($$insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Z-SP ', 'camioneta')$$,
  '23514', null, 'SQL directo: código de vehículo con espacios falla (check)');
select throws_ok($$insert into app.linea (org_id, codigo, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'l7', 'x')$$,
  '23514', null, 'SQL directo: código de línea en minúsculas falla (check)');
select is(app.norm_documento('1234567 CB'), '1234567', 'norm_documento: CI con sigla separada');
select is(app.norm_documento('1234567-CB'), '1234567', 'norm_documento: CI con guion y sigla');
select is(app.norm_documento('1234567'), '1234567', 'norm_documento: CI sin sigla');
select is(app.norm_documento('1234567-1A CB'), '12345671A', 'norm_documento: CI con complemento y sigla');
select is(app.norm_documento('1234567-1a'), '12345671A', 'norm_documento: complemento sin sigla');
select is(app.norm_documento('E-1234567'), 'E1234567', 'norm_documento: extranjero intacto');
select is(app.norm_documento('NIT-1234567-LP'), 'NIT1234567LP', 'norm_documento: NIT con letras no pierde la terminación');
select is(app.norm_documento('CB'), 'CB', 'norm_documento: una sigla sola no es un CI');
select is(app.norm_documento('1234567XX'), '1234567XX', 'norm_documento: terminación que no es sigla');
select is(app.norm_documento('--'), null, 'norm_documento: solo símbolos da null');
select is(app.norm_documento(null), null, 'norm_documento: null');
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


-- ===================================================== correcciones, bajas y zona horaria (datos de relleno como dueño)
-- created_at explícito: hoy 23:30 en La Paz (ya es mañana en UTC), y ayer 23:30 en La Paz (ya es hoy en UTC).
insert into app.persona (org_id, codigo, nombre, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'COR-1', 'Titular Corrección', 'natural');
insert into app.vehiculo (org_id, codigo, modalidad) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'V-AYER', 'camioneta'), ('aaaaaaaa-0000-0000-0000-000000000001', 'V-TZ1', 'camioneta'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'V-TZ2', 'camioneta'), ('aaaaaaaa-0000-0000-0000-000000000001', 'V-BJ1', 'camioneta'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'V-BJ2', 'camioneta');
insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, created_at)
  select 'aaaaaaaa-0000-0000-0000-000000000001', id, p, d::date, c from (values
    ('V-AYER', 'AYR111', '2020-01-01', now() - interval '2 days'),
    ('V-TZ1', 'TZA111', '2020-01-01', ((now() at time zone 'America/La_Paz')::date + time '23:30') at time zone 'America/La_Paz'),
    ('V-TZ2', 'TZB111', '2020-01-01', ((now() at time zone 'America/La_Paz')::date - 1 + time '23:30') at time zone 'America/La_Paz'),
    ('V-BJ1', 'BJ1111', '2021-01-01', now()),
    ('V-BJ2', 'BJ2222', '2020-01-01', now())) x (cod, p, d, c)
  join app.vehiculo v on v.codigo = x.cod and v.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde, created_at)
  select 'aaaaaaaa-0000-0000-0000-000000000001', v.id, (select id from app.persona where codigo = 'COR-1'), d::date, c from (values
    ('V-AYER', '2020-01-01', now() - interval '2 days'),
    ('V-TZ1', '2020-01-01', ((now() at time zone 'America/La_Paz')::date + time '23:30') at time zone 'America/La_Paz'),
    ('V-TZ2', '2020-01-01', ((now() at time zone 'America/La_Paz')::date - 1 + time '23:30') at time zone 'America/La_Paz'),
    ('V-BJ1', '2020-01-01', now()),
    ('V-BJ2', '2021-01-01', now())) x (cod, d, c)
  join app.vehiculo v on v.codigo = x.cod and v.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into ids select 'vayer', id from app.vehiculo where codigo = 'V-AYER';
insert into ids select 'vtz1', id from app.vehiculo where codigo = 'V-TZ1';
insert into ids select 'vtz2', id from app.vehiculo where codigo = 'V-TZ2';
insert into ids select 'vbj1', id from app.vehiculo where codigo = 'V-BJ1';
insert into ids select 'vbj2', id from app.vehiculo where codigo = 'V-BJ2';
insert into ids select 'cor', id from app.persona where codigo = 'COR-1';

set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}'; -- CON A

-- La baja respeta el inicio de cada vigencia (placa o titularidad, la que empiece más tarde).
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'vbj1'), '2020-06-01')$$, 'P0001', 'fecha de baja inválida', 'baja anterior al inicio de la placa (la titularidad ya había empezado)');
select throws_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'vbj2'), '2020-06-01')$$, 'P0001', 'fecha de baja inválida', 'baja anterior al inicio de la titularidad (la placa ya había empezado)');
select lives_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'vbj1'), '2021-01-01')$$, 'baja el mismo día en que empieza la última vigencia');

-- CON corrige el mismo día de creación (zona de la org); ADM siempre.
select throws_ok($$select public.corregir_placa((select v from ids where k = 'vayer'), 'AYR999', null, 'tipeo')$$, 'P0001',
  'solo un administrador corrige un dato de otro día', 'CON no corrige una placa creada hace dos días');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'vayer'), (select v from ids where k = 'nuno'), null, 'tipeo')$$, 'P0001',
  'solo un administrador corrige un dato de otro día', 'CON no corrige un titular creado hace dos días');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'vtz2'), 'TZB999', null, 'tipeo')$$, 'P0001',
  'solo un administrador corrige un dato de otro día', 'CON no corrige lo creado ayer 23:30 La Paz (hoy en UTC)');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'vtz2'), (select v from ids where k = 'nuno'), null, 'tipeo')$$, 'P0001',
  'solo un administrador corrige un dato de otro día', 'CON no corrige el titular creado ayer 23:30 La Paz');
select lives_ok($$select public.corregir_placa((select v from ids where k = 'vtz1'), 'tza-999', null, 'tipeo')$$, 'CON corrige lo creado hoy 23:30 La Paz (mañana en UTC)');
select lives_ok($$select public.corregir_titular((select v from ids where k = 'vtz1'), (select v from ids where k = 'nuno'), null, 'tipeo')$$, 'CON corrige el titular creado hoy 23:30 La Paz');
select results_eq($$select placa_actual, titular_nombre from public.v_vehiculos where id = (select v from ids where k = 'vtz1')$$,
  $$values ('TZA999', 'Numerado Uno')$$, 'la corrección se aplicó');
select is((select count(*)::int from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'vtz1')), 2, 'corregir no crea historia: una placa y un titular');
select results_eq($$select valor, vigente_desde from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'vtz1') and tipo = 'placa'$$,
  $$values ('TZA999', '2020-01-01'::date)$$, 'placa nula = conservar la fecha');
select lives_ok($$select public.corregir_placa((select v from ids where k = 'v5'), null, '2023-01-05', 'fecha mal tipeada')$$, 'CON corrige solo la fecha de lo creado hoy');
select results_eq($$select valor, vigente_desde from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v5') and tipo = 'placa'$$,
  $$values ('NUM002', '2023-01-05'::date)$$, 'fecha nula = conservar la placa; fecha corregida');
select lives_ok($$select public.corregir_titular((select v from ids where k = 'v5'), null, '2023-01-06', 'fecha mal tipeada')$$, 'corregir solo la fecha del titular');
select lives_ok($$select public.corregir_titular((select v from ids where k = 'v5'), (select v from ids where k = 'ndos'), null, 'titular equivocado')$$, 'corregir solo el titular');
select results_eq($$select valor, vigente_desde from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'v5') and tipo = 'titular'$$,
  $$values ('Numerado Dos', '2023-01-06'::date)$$, 'persona nula = conservar la fecha; titular corregido');
-- Validaciones.
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), 'NUM003', null, '')$$, 'P0001', 'el motivo es obligatorio', 'corregir_placa sin motivo');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), 'NUM003', null, null)$$, 'P0001', 'el motivo es obligatorio', 'corregir_placa con motivo nulo');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v5'), null, null, ' ')$$, 'P0001', 'el motivo es obligatorio', 'corregir_titular sin motivo');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), '--', null, 'x')$$, 'P0001', 'placa inválida', 'corregir_placa con placa sin alfanuméricos');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), null, (now() + interval '10 days')::date, 'x')$$, 'P0001', 'la fecha no puede ser futura', 'corregir_placa a fecha futura');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v5'), null, (now() + interval '10 days')::date, 'x')$$, 'P0001', 'la fecha no puede ser futura', 'corregir_titular a fecha futura');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), null, 'infinity', 'x')$$, 'P0001', 'fecha inválida', 'corregir_placa con infinity');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v5'), null, '-infinity', 'x')$$, 'P0001', 'fecha inválida', 'corregir_titular con -infinity');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), 'XYZ999', null, 'x')$$, 'P0001', 'esa placa ya pertenece a otro vehículo en ese periodo', 'corregir_placa con la placa vigente de otro vehículo');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v1'), null, '2021-02-15', 'x')$$, 'P0001', 'el vehículo ya tiene una placa en ese periodo', 'corregir_placa: la fecha solapa la placa anterior');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v1'), null, '2022-01-01', 'x')$$, 'P0001', 'el vehículo ya tiene titular en ese periodo', 'corregir_titular: la fecha solapa el titular anterior');
select is((select placa_actual from public.v_vehiculos where id = (select v from ids where k = 'v1')), 'XYZ999', 'los rechazos no cambiaron la placa');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v2'), 'NEW222', null, 'x')$$, 'P0001', 'el vehículo está dado de baja', 'corregir_placa de un vehículo de baja');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v2'), null, null, 'x')$$, 'P0001', 'el vehículo está dado de baja', 'corregir_titular de un vehículo de baja');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v5'), '99999999-0000-0000-0000-000000000000', null, 'x')$$, 'P0002', 'persona no encontrada', 'corregir_titular con persona inexistente');
select throws_ok($$select public.corregir_placa('99999999-0000-0000-0000-000000000000', 'AAA111', null, 'x')$$, 'P0002', 'vehículo no encontrado', 'corregir_placa de un vehículo inexistente');
select throws_ok($$select public.corregir_titular('99999999-0000-0000-0000-000000000000', null, null, 'x')$$, 'P0002', 'vehículo no encontrado', 'corregir_titular de un vehículo inexistente');

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}'; -- ADM A
select lives_ok($$select public.corregir_placa((select v from ids where k = 'vayer'), 'ayr-999', '2020-02-02', 'placa y fecha mal tipeadas')$$, 'ADM corrige una placa de hace días');
select lives_ok($$select public.corregir_titular((select v from ids where k = 'vayer'), (select v from ids where k = 'nuno'), null, 'titular equivocado')$$, 'ADM corrige un titular de hace días');
select lives_ok($$select public.corregir_placa((select v from ids where k = 'vtz2'), 'TZB999', null, 'tipeo')$$, 'ADM corrige lo creado ayer');
select results_eq($$select valor, vigente_desde from public.v_historial_vehiculo where vehiculo_id = (select v from ids where k = 'vayer') order by tipo$$,
  $$values ('AYR999', '2020-02-02'::date), ('Numerado Uno', '2020-01-01'::date)$$, 'placa y fecha corregidas; el titular conserva la fecha');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}'; -- CON A

reset role;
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
select throws_ok($$select public.guardar_vehiculo((select v from ids where k = 'v3'), null, null, null)$$, '42501', null, 'AUX no guarda vehículos');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v2'), 'ZZZ000', (select v from ids where k = 'maria'), '2024-01-01', 'x')$$, '42501', null, 'AUX no reactiva vehículos');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), 'ZZZ000', null, 'x')$$, '42501', null, 'AUX no corrige placas');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v5'), null, null, 'x')$$, '42501', null, 'AUX no corrige titulares');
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
select results_eq($$select documento_enmascarado, es_socio from public.buscar_socios('7654321')$$, $$values (null::text, false)$$, 'AUX: documento exacto; no recibe el documento');
select is_empty($$select 1 from public.buscar_socios('76543')$$, 'AUX: documento parcial no devuelve nada (no se adivina)');
select results_eq($$select documento_enmascarado from public.buscar_socios('s-001')$$, $$values (null::text)$$, 'por código, sin documento');
select is_empty($$select 1 from public.buscar_socios('perez') where documento_enmascarado is not null$$, 'AUX nunca recibe documento_enmascarado');
select results_eq($$select distinct persona_codigo from public.buscar_socios('1234567-cb')$$, $$values ('S-001')$$, 'AUX: 1234567-cb es el documento exacto de S-001');
select results_eq($$select distinct persona_codigo from public.buscar_socios('1234567 CB')$$, $$values ('S-001')$$, 'AUX: 1234567 CB, lo mismo');
select results_eq($$select distinct persona_codigo from public.buscar_socios('1234567')$$, $$values ('S-001')$$, 'AUX: 1234567, lo mismo');
select results_eq($$select persona_codigo from public.buscar_socios('per-0011')$$, $$values ('PER-0011')$$, 'por código en minúsculas');
select results_eq($$select persona_codigo from public.buscar_socios('100%')$$, $$values ('PER-0010')$$, '% se busca como texto literal');
select is_empty($$select 1 from public.buscar_socios('%%%')$$, '%%% no es comodín');
select is_empty($$select 1 from public.buscar_socios('___')$$, '___ no es comodín');
select is_empty($$select 1 from public.buscar_socios('\\\')$$, 'barras invertidas no rompen el patrón');
select throws_ok($$select * from public.buscar_socios('zz')$$, 'P0001', 'escriba al menos 3 caracteres', 'texto demasiado corto sin coincidencia exacta');
select throws_ok($$select * from public.buscar_socios('--')$$, 'P0001', 'escriba al menos 3 caracteres', 'dos símbolos: demasiado corto');
select throws_ok($$select * from public.buscar_socios('  a ')$$, 'P0001', 'escriba al menos 3 caracteres', 'los espacios no cuentan');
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

-- ===================================================== buscar_socios: exacto, palabras y visibilidad de AUX
select lives_ok($$insert into ids select 'mamani', public.guardar_persona(null, 'PM-1', 'PEREZ  MAMANI JUAN', '4444444', 'natural', null, null, null, true)$$, 'cliente PEREZ MAMANI JUAN');
select lives_ok($$select public.guardar_persona(null, 'TRAB-1', 'Trabajador Puro', '5555556', 'natural', null, null, true)$$, 'solo trabajador');
select lives_ok($$select public.guardar_persona(null, 'PROV-1', 'Proveedor Puro', '6666667', 'natural', null, true)$$, 'solo proveedor');
select lives_ok($$insert into ids select 'cli', public.guardar_persona(null, 'CLI-1', 'Cliente Puro', '7777778', 'natural', null, null, null, true)$$, 'solo cliente');
select lives_ok($$insert into ids select 'exsocio', public.guardar_persona(null, 'EXA-1', 'Exsocio Puro', '8888889', 'natural')$$, 'persona con afiliación pasada');
select lives_ok($$select public.afiliar((select v from ids where k = 'exsocio'), (select v from ids where k = 'l1'), '2019-01-01')$$, 'afiliar al exsocio');
select lives_ok($$select public.dar_baja_afiliacion((select a.id from app.afiliacion a where a.persona_id = (select v from ids where k = 'exsocio')), '2019-12-31')$$, 'baja del exsocio');
select lives_ok($$insert into ids select 'extit', public.guardar_persona(null, 'EXT-1', 'Extitular Puro', '9999990', 'natural')$$, 'persona con titularidad pasada');
select lives_ok($$insert into ids select 'vext', public.registrar_vehiculo('V-EXT', 'camioneta', null, 'EXT111', (select v from ids where k = 'extit'), '2019-01-01')$$, 'vehículo del extitular');
select lives_ok($$select public.transferir_vehiculo((select v from ids where k = 'vext'), (select v from ids where k = 'ndos'), '2020-01-01')$$, 'transferido a otro');
select lives_ok($$select public.registrar_vehiculo(null, 'camioneta', null, 'A1', (select v from ids where k = 'cli'), '2024-01-01')$$, 'vehículo con placa de 2 caracteres');

set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}'; -- AUX A
-- Nombre: todas las palabras, cualquier orden, sin acentos ni mayúsculas ni espacios repetidos.
select results_eq($$select persona_codigo from public.buscar_socios('mamani juan perez')$$, $$values ('PM-1')$$, 'palabras en otro orden');
select results_eq($$select persona_codigo from public.buscar_socios('  PÉREZ   mamáni ')$$, $$values ('PM-1')$$, 'acentos, mayúsculas y espacios repetidos');
select bag_eq($$select distinct persona_codigo from public.buscar_socios('juan   perez')$$, $$values ('S-001'), ('S-003'), ('PM-1')$$, 'juan perez encuentra PEREZ MAMANI JUAN y los Juan Pérez');
select is_empty($$select 1 from public.buscar_socios('juan zzzzz')$$, 'una palabra que no está: nada');
select results_eq($$select persona_codigo from public.buscar_socios('fiel 100%')$$, $$values ('PER-0010')$$, 'escape por palabra: % literal en la segunda palabra');
select is_empty($$select 1 from public.buscar_socios('juan %')$$, 'una palabra % no es comodín');
select is_empty($$select 1 from public.buscar_socios('juan _')$$, 'una palabra _ no es comodín');
-- Exacto: sin mínimo de caracteres. Parcial: 3 caracteres, contados sin símbolos en placa y documento.
select results_eq($$select persona_codigo, coincidencia from public.buscar_socios('ab')$$, $$values ('AB', 'codigo')$$, 'código exacto de 2 caracteres');
select results_eq($$select persona_codigo, coincidencia from public.buscar_socios('12')$$, $$values ('AB', 'documento')$$, 'documento exacto de 2 caracteres');
select results_eq($$select persona_codigo, vehiculo_codigo, coincidencia from public.buscar_socios('a-1') where persona_codigo = 'CLI-1'$$, $$values ('CLI-1', 'VEH-10000', 'placa')$$, 'placa exacta de 2 caracteres (con símbolo)');
select is_empty($$select 1 from public.buscar_socios('1--')$$, '1-- no lista todo: una sola cifra no es parcial');
select is_empty($$select 1 from public.buscar_socios('q-1-')$$, 'q-1- tiene 4 caracteres pero 2 útiles: no es búsqueda parcial');
select is_empty($$select 1 from public.buscar_socios('---')$$, 'solo símbolos: nada');
-- AUX solo ve a quien tiene afiliación, titularidad (vigente o pasada) o es cliente.
select bag_eq($$select persona_codigo from public.buscar_socios('puro')$$, $$values ('CLI-1'), ('EXA-1'), ('EXT-1')$$, 'AUX no ve al trabajador ni al proveedor puros');
select is_empty($$select 1 from public.buscar_socios('TRAB-1')$$, 'AUX: código exacto de un trabajador puro');
select is_empty($$select 1 from public.buscar_socios('5555556')$$, 'AUX: documento exacto de un trabajador puro');
select is_empty($$select 1 from public.buscar_socios('PROV-1')$$, 'AUX: código exacto de un proveedor puro');
select is_empty($$select 1 from public.buscar_socios('zeta')$$, 'AUX: proveedor puro por nombre');
select results_eq($$select persona_codigo from public.buscar_socios('EXA-1')$$, $$values ('EXA-1')$$, 'AUX ve a quien tuvo afiliación');
select results_eq($$select persona_codigo from public.buscar_socios('EXT-1') where persona_codigo = 'EXT-1'$$, $$values ('EXT-1')$$, 'AUX ve a quien tuvo un vehículo');
select results_eq($$select persona_codigo, baja_fecha from public.buscar_socios('DEF456')$$, $$values ('S-001', '2022-01-01'::date)$$, 'baja_fecha del vehículo');
select results_eq($$select vehiculo_codigo, baja_fecha from public.buscar_socios('XYZ999')$$, $$values ('V-001', null::date)$$, 'baja_fecha nula en un vehículo en servicio');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}'; -- ADM A
select bag_eq($$select persona_codigo from public.buscar_socios('puro')$$, $$values ('CLI-1'), ('EXA-1'), ('EXT-1'), ('TRAB-1'), ('PROV-1')$$, 'ADM ve a todos');
select results_eq($$select documento_enmascarado from public.buscar_socios('5555556')$$, $$values ('****556')$$, 'ADM: documento exacto de un trabajador, enmascarado');
select results_eq($$select persona_codigo from public.buscar_socios('555555')$$, $$values ('TRAB-1')$$, 'ADM: documento parcial de 6 cifras');
select is_empty($$select 1 from public.buscar_socios('1--')$$, 'ADM: 1-- no lista todo');
select bag_eq($$select distinct persona_codigo from public.buscar_socios('1234567 CB')$$, $$values ('S-001'), ('D-5'), ('D-6')$$, 'ADM: 1234567 CB = exacto de S-001; parcial: extranjeros que lo contienen');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}'; -- CON A
select results_eq($$select documento_enmascarado from public.buscar_socios('5555556')$$, $$values ('****556')$$, 'CON: documento enmascarado');
select is_empty($$select 1 from public.buscar_socios('1--')$$, 'CON: 1-- no lista todo');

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
select throws_ok($$select public.guardar_vehiculo((select v from ids where k = 'v3'), null, null, null)$$, 'P0002', 'vehículo no encontrado', 'B no guarda un vehículo de A');
select throws_ok($$select public.guardar_vehiculo((select v from ids where k = 'bv1'), null, (select v from ids where k = 'l1'), null)$$, 'P0002', 'línea no encontrada', 'B no usa una línea de A');
select throws_ok($$select public.corregir_placa((select v from ids where k = 'v5'), 'BBB111', null, 'x')$$, 'P0002', 'vehículo no encontrado', 'B no corrige la placa de A');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'v5'), null, null, 'x')$$, 'P0002', 'vehículo no encontrado', 'B no corrige el titular de un vehículo de A');
select throws_ok($$select public.corregir_titular((select v from ids where k = 'bv1'), (select v from ids where k = 'juan'), null, 'x')$$, 'P0002', 'persona no encontrada', 'B no usa una persona de A como titular corregido');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'v2'), 'BBB111', (select v from ids where k = 'bjuan'), '2024-01-01', 'x')$$, 'P0002', 'vehículo no encontrado', 'B no reactiva un vehículo de A');
select lives_ok($$insert into ids select 'bv2', public.registrar_vehiculo(null, 'camioneta', null, 'BBB222', (select v from ids where k = 'bjuan'), '2020-01-01')$$, 'B registra otro vehículo');
select lives_ok($$select public.dar_baja_vehiculo((select v from ids where k = 'bv2'), '2021-01-01')$$, 'B da de baja su vehículo');
select throws_ok($$select public.reactivar_vehiculo((select v from ids where k = 'bv2'), 'BBB333', (select v from ids where k = 'juan'), '2024-01-01', 'x')$$, 'P0002', 'persona no encontrada', 'B no reactiva con un titular de A');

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
select throws_ok($$select public.guardar_vehiculo('99999999-0000-0000-0000-000000000000', null, null, null)$$, '42501', null, 'anon no guarda vehículos');
select throws_ok($$select public.reactivar_vehiculo('99999999-0000-0000-0000-000000000000', 'ZZZ000', '99999999-0000-0000-0000-000000000000', '2024-01-01', 'x')$$, '42501', null, 'anon no reactiva vehículos');
select throws_ok($$select public.corregir_placa('99999999-0000-0000-0000-000000000000', 'ZZZ000', null, 'x')$$, '42501', null, 'anon no corrige placas');
select throws_ok($$select public.corregir_titular('99999999-0000-0000-0000-000000000000', null, null, 'x')$$, '42501', null, 'anon no corrige titulares');

set local role authenticated;
set local request.jwt.claims = '{"sub":"c0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select * from public.buscar_socios('abc')$$, '42501', null, 'sin membresía: buscar_socios falla');
select is(pg_temp.filas_o_denegado('select 1 from public.v_personas'), 0, 'sin membresía: v_personas no muestra filas (vacío o denegado)');
select is(pg_temp.filas_o_denegado('select 1 from public.v_vehiculos'), 0, 'sin membresía: v_vehiculos no muestra filas');
select is(pg_temp.filas_o_denegado('select 1 from public.v_historial_vehiculo'), 0, 'sin membresía: v_historial_vehiculo no muestra filas');
select throws_ok($$select public.guardar_linea('L9', 'x')$$, '42501', null, 'sin membresía: guardar_linea falla');
select throws_ok($$select public.guardar_persona(null, null, 'X', '1', 'natural')$$, '42501', null, 'sin membresía: guardar_persona falla');
select throws_ok($$select public.guardar_vehiculo('99999999-0000-0000-0000-000000000000', null, null, null)$$, '42501', null, 'sin membresía: guardar_vehiculo falla');
select throws_ok($$select public.reactivar_vehiculo('99999999-0000-0000-0000-000000000000', 'ZZZ000', '99999999-0000-0000-0000-000000000000', '2024-01-01', 'x')$$, '42501', null, 'sin membresía: reactivar_vehiculo falla');
select throws_ok($$select public.corregir_placa('99999999-0000-0000-0000-000000000000', 'ZZZ000', null, 'x')$$, '42501', null, 'sin membresía: corregir_placa falla');
select throws_ok($$select public.corregir_titular('99999999-0000-0000-0000-000000000000', null, null, 'x')$$, '42501', null, 'sin membresía: corregir_titular falla');

-- ===================================================== límite de filas (datos de relleno como dueño)
reset role;
insert into app.persona (org_id, codigo, nombre, tipo, es_cliente)
  select 'aaaaaaaa-0000-0000-0000-000000000001', 'S-' || n, 'Serie ' || n, 'natural', true from generate_series(10, 199) n;
insert into app.persona (org_id, codigo, nombre, tipo, es_cliente) values ('aaaaaaaa-0000-0000-0000-000000000001', 'S-1', 'Zzz Serie Uno', 'natural', true);
insert into app.persona (org_id, codigo, nombre, tipo, es_cliente)
  select 'aaaaaaaa-0000-0000-0000-000000000001', 'MAS-' || n, 'Masivo ' || n, 'natural', true from generate_series(1, 35) n;
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select is((select count(*)::int from public.buscar_socios('masivo')), 31, 'la búsqueda devuelve como máximo 31 filas (31 = hay más)');
select is((select count(*)::int from public.buscar_socios('masivo 3')), 9, 'con menos resultados no hay corte (3, 13, 23, 30..35)');
select is((array(select persona_codigo from public.buscar_socios('S-1')))[1], 'S-1', 'S-1 va primero entre S-10…S-199 aunque su nombre sea el último');
select is(cardinality(array(select persona_codigo from public.buscar_socios('S-1'))), 31, 'el corte es de 31 filas también con la coincidencia exacta');
select is((array(select persona_codigo from public.buscar_socios('s-1')))[1], 'S-1', 'en minúsculas, igual');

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
