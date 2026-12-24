begin;
select plan(64);

-- REP-08 y REP-09: el ejemplo de la especificación del CEO (04/01/2027: hoja 90, cuota sindical 60 y garantía 1.000), los filtros del Diario y el Mayor
-- por persona y por vehículo.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-01-04', true);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'), ('a0000000-0000-0000-0000-00000000000f', 'fis-a@test.local'), ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'), ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'), ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000f', 'FIS'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$ select set_config('request.jwt.claims', format('{"sub":"%s-0000-0000-0000-%s","role":"authenticated"}', case p when 'b' then 'b0000000' else 'a0000000' end, '00000000000' || p), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$ begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
create function pg_temp.flush() returns void language plpgsql as $$ begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('b');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
select pg_temp.como('a');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false),
  ('11', 'Activo', 'deudora', 'activo', false),
  ('111', 'Activo', 'deudora', 'activo', false),
  ('11101', 'Activo', 'deudora', 'activo', false),
  ('1110109', 'Caja de la auxiliar', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false),
  ('21', 'Pasivo', 'acreedora', 'pasivo', false),
  ('214', 'Pasivo', 'acreedora', 'pasivo', false),
  ('21401', 'Pasivo', 'acreedora', 'pasivo', false),
  ('2140103', 'Garantías recibidas', 'acreedora', 'pasivo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false),
  ('41', 'Ingresos', 'acreedora', 'ingreso', false),
  ('411', 'Ingresos', 'acreedora', 'ingreso', false),
  ('41101', 'Ingresos', 'acreedora', 'ingreso', false),
  ('412', 'Ingresos', 'acreedora', 'ingreso', false),
  ('41201', 'Ingresos', 'acreedora', 'ingreso', false),
  ('4110101', 'Venta de hojas', 'acreedora', 'ingreso', true),
  ('4120101', 'Cuota sindical', 'acreedora', 'ingreso', true),
  ('5', 'Gastos', 'deudora', 'gasto', false),
  ('51', 'Gastos', 'deudora', 'gasto', false),
  ('511', 'Gasto', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo(c, n, '2026-01-01') from (values ('ADM', 'Administración'), ('PCA', 'Pro-Canastón'), ('PDE', 'Pro-Deporte'), ('PFE', 'Pro-Festividad'), ('FAS', 'FAS')) f (c, n);
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'IN']) s;
select public.guardar_caja('AUX', 'Caja de la auxiliar', 'ingresos', 'BOB', '1110109');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('CUOTA', 'Cuota sindical', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_concepto('GARANTIA', 'Recepción de garantía de alquiler', 'ingreso_libre', 'IN', null, false, true);
select pg_temp.como('c');
select public.guardar_tarifa('HOJA', '2026-01-01', 90);
select pg_temp.como('a');
select public.guardar_regla('HOJA', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"4110101","importe":"total","fondos":[
  {"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]}]');
select public.guardar_regla('CUOTA', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"4120101","importe":"total","fondo":true}]');
select public.guardar_regla('GARANTIA', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"2140103","importe":"total"}]');
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Ana Peña Ficticia', '1234567', 'natural');
insert into ids select 'luis', public.guardar_persona(null, 'S-002', 'Luis Rojas Ficticio', '7654321', 'natural');
insert into ids select 'trufi', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1234ABC', pg_temp.v('ana'), '2020-01-01');
insert into ids select 'taxi', public.registrar_vehiculo('V2', 'hoja_ruta', null, '5678DEF', pg_temp.v('luis'), '2020-01-01');
create function pg_temp.op(p_k text, p_concepto text, p_importe numeric, p_persona text, p_veh text, p_extra jsonb default '{}') returns void language plpgsql as $$
begin
  insert into ids values (p_k, app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object('idempotency_key', p_k, 'sentido', 'entrada', 'caja', 'AUX', 'persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh),
    'lineas', jsonb_build_array(jsonb_build_object('concepto', p_concepto, 'importe', p_importe) || p_extra)))));
  perform pg_temp.flush();
end $$;
create function pg_temp.d(p jsonb default '{}') returns jsonb language sql as $$
  select public.libro_diario('2027-01-04', '2027-01-04', (p ->> 'cuenta')::uuid, (p ->> 'fondo')::uuid, coalesce((p ->> 'det')::boolean, true), p ->> 'tipo', p ->> 'origen', p ->> 'buscar', (p ->> 'sin')::boolean) $$;
create function pg_temp.nums(p jsonb) returns text language sql as $$ select coalesce((select string_agg(a ->> 'numero', ',' order by o) from jsonb_array_elements(p -> 'asientos') with ordinality t (a, o)), '') $$;
create function pg_temp.cta(p text) returns uuid language sql as $$ select id from app.cuenta where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
create function pg_temp.fon(p text) returns uuid language sql as $$ select id from app.centro_costo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;

select pg_temp.op('hoja', 'HOJA', 90, 'ana', 'trufi', '{"semana": 2, "gestion": 2027}');
select pg_temp.op('cuota', 'CUOTA', 60, 'luis', 'taxi', '{"gestion": 2027, "fondo": "ADM"}');
select pg_temp.op('garantia', 'GARANTIA', 1000, 'luis', null);

-- ============================================================ el ejemplo del CEO
select pg_temp.como('c');
create temp table e as select pg_temp.d() r;
select is((select r -> 'total' from e), '{"debe": 1150.00, "haber": 1150.00, "lineas": 10, "asientos": 3}'::jsonb, 'tres asientos: 1.150,00 en el Debe y en el Haber');
select is((select string_agg(concat_ws('|', a ->> 'numero', a ->> 'tipo', a ->> 'comprobante', a ->> 'debe', a ->> 'haber'), ' ; ' order by o) from e, jsonb_array_elements(r -> 'asientos') with ordinality t (a, o)),
  '1|ingreso|HR-2027-000001|90.00|90.00 ; 2|ingreso|IN-2027-000001|60.00|60.00 ; 3|ingreso|IN-2027-000002|1000.00|1000.00', 'número, tipo, comprobante con año y subtotal de cada asiento');
select is((select string_agg(concat_ws('|', l ->> 'codigo', l ->> 'cuenta', l ->> 'debe', l ->> 'haber', coalesce(l ->> 'fondo_nombre', '—')), ' ; ' order by l ->> 'n') from e, jsonb_array_elements(r #> '{asientos,0,lineas}') l),
  '1110109|Caja de la auxiliar|90.00|0.00|— ; 4110101|Venta de hojas|0.00|57.00|Administración ; 4110101|Venta de hojas|0.00|6.00|FAS ; 4110101|Venta de hojas|0.00|18.00|Pro-Canastón ; 4110101|Venta de hojas|0.00|3.00|Pro-Deporte ; 4110101|Venta de hojas|0.00|6.00|Pro-Festividad',
  'la hoja de Bs 90 se reparte 57, 18, 3, 6 y 6 sin duplicar el ingreso');
select is((select r #>> '{asientos,0,glosa}' from e), 'Por concepto de hoja de ruta, semana 2, gestión 2027, placa 1234ABC, según recibo HR-2027-000001.', 'glosa con semana, gestión, placa y recibo');
select is((select r #>> '{asientos,1,glosa}' from e), 'Por concepto de cuota sindical, gestión 2027, placa 5678DEF, según recibo IN-2027-000001.', 'glosa de la cuota sindical');
select is((select string_agg(concat_ws('|', l ->> 'codigo', l ->> 'debe', l ->> 'haber', coalesce(l ->> 'fondo', '—')), ' ; ' order by l ->> 'n') from e, jsonb_array_elements(r #> '{asientos,2,lineas}') l),
  '1110109|1000.00|0.00|— ; 2140103|0.00|1000.00|—', 'la garantía es un pasivo, sin fondo ni ingreso');
select is((select pg_temp.d('{"det": false}') -> 'total'), (select r -> 'total' from e), 'agrupar los fondos no cambia los totales');
select is((select jsonb_array_length(pg_temp.d('{"det": false}') #> '{asientos,0,lineas}')), 2, 'agrupada, la hoja son dos líneas');

-- ============================================================ filtros
select public.registrar_asiento_manual('m1', jsonb_build_object('fecha', '2027-01-04', 'glosa', 'Ajuste de redondeo', 'respaldo', 'Acta 1', 'lineas', jsonb_build_array(
  jsonb_build_object('cuenta', '511', 'debe', 5, 'fondo', 'ADM'), jsonb_build_object('cuenta', '4120101', 'haber', 5, 'fondo', 'ADM'))));
select pg_temp.flush();
select is(pg_temp.nums(pg_temp.d()), '1,2,3,4', 'con un asiento manual son cuatro');
select is(pg_temp.nums(pg_temp.d('{"origen": "manual"}')), '4', 'solo los manuales');
select is(pg_temp.nums(pg_temp.d('{"origen": "automatico"}')), '1,2,3', 'solo los automáticos');
select is(pg_temp.d('{"origen": "manual"}') #> '{asientos,0,manual}', 'true'::jsonb, 'el manual lo dice');
select is(pg_temp.nums(pg_temp.d('{"tipo": "ajuste"}')), '4', 'por tipo');
select is(pg_temp.nums(pg_temp.d('{"sin": true}')), '3', 'sin fondo: la garantía');
create temp table pc as select pg_temp.d(jsonb_build_object('fondo', pg_temp.fon('PCA'))) r;
select is((select pg_temp.nums(r) || ' ' || jsonb_array_length(r #> '{asientos,0,lineas}') || ' ' || (r -> 'total' ->> 'debe') || ' ' || (r -> 'coincidentes' ->> 'haber') from pc), '1 6 90.00 18.00',
  'por Pro-Canastón sale el asiento completo de la hoja; el importe del fondo va aparte');
select is(pg_temp.nums(pg_temp.d(jsonb_build_object('buscar', q))), r, 'buscar «' || q || '»') from (values
  ('1234-abc', '1'), ('1234ABC', '1'), ('5678', '2'), ('PEÑA', '1'), ('pena', '1'), ('luis rojas', '2,3'), ('HR-2027-000001', '1'), ('hr 000001', '1'), ('in-000002', '3'), ('garantías', '3'),
  ('redondeo', '4'), ('4110101', '1'), ('000004', '4'), ('semana 2', '1'), ('mana', ''), ('(', ''), ('sindical', '2,4'), ('%', ''), ('_', ''), ('nada de esto', '')) x (q, r);
select is(pg_temp.nums(pg_temp.d('{"buscar": "   "}')), '1,2,3,4', 'solo espacios: sin filtro');
select is(pg_temp.err($$select pg_temp.d('{"tipo": "raro"}')$$), 'P0001', 'un tipo desconocido se rechaza');
select is(pg_temp.err($$select pg_temp.d('{"origen": "raro"}')$$), 'P0001', 'un origen desconocido también');
select is(pg_temp.err(format($$select pg_temp.d('{"sin": true, "fondo": "%s"}')$$, pg_temp.fon('PCA'))), 'P0001', 'un fondo y «sin fondo» a la vez, no');
select is(pg_temp.err(format($$select pg_temp.d('{"buscar": "%s"}')$$, repeat('a', 81))), 'P0001', 'un texto de más de 80 letras, no');

-- ============================================================ Mayor por persona y por vehículo
create function pg_temp.m(p_cuenta text, p_persona text default null, p_veh text default null) returns jsonb language sql as $$
  select public.libro_mayor(pg_temp.cta(p_cuenta), '2027-01-04', '2027-01-04', p_tope => 1000, p_persona => pg_temp.v(p_persona), p_vehiculo => pg_temp.v(p_veh)) $$;
select is((select concat_ws('|', r #>> '{total,movimientos}', r #>> '{total,debe}', r ->> 'saldo_final') from pg_temp.m('1110109') r), '3|1150.00|1150.00', 'el Mayor de la caja: tres movimientos');
select is(pg_temp.m('1110109', 'ana') ->> 'saldo_final', '90.00', 'de Ana, la hoja');
select is(pg_temp.m('1110109', 'luis') ->> 'saldo_final', '1060.00', 'de Luis, la cuota y la garantía');
select is((pg_temp.m('1110109', 'ana') ->> 'saldo_final')::numeric + (pg_temp.m('1110109', 'luis') ->> 'saldo_final')::numeric, (pg_temp.m('1110109') ->> 'saldo_final')::numeric, 'los Mayores por persona suman el de la cuenta');
select is(pg_temp.m('4110101', null, 'trufi') ->> 'saldo_final', '90.00', 'por vehículo');
select is(pg_temp.m('4110101', null, 'taxi') #>> '{total,movimientos}', '0', 'el que no tiene movimientos, cero');
select is((select string_agg(x ->> 'nombre', ', ') from jsonb_array_elements(pg_temp.m('2140103') -> 'personas') x), 'Luis Rojas Ficticio', 'para elegir salen solo las personas de esa cuenta');
select is(pg_temp.m('4110101') -> 'vehiculos' #>> '{0,placa}', '1234ABC', 'y sus placas');
select is(pg_temp.m('2140103', 'luis') #>> '{persona,nombre}', 'Luis Rojas Ficticio', 'el Mayor dice de quién es');
select is(pg_temp.m('2140103') #>> '{movimientos,0,comprobante}', 'IN-2027-000002', 'cada movimiento lleva su comprobante');

-- ============================================================ ficha del asiento
create temp table fi as select (a ->> 'numero')::int n, public.asiento_ficha((a ->> 'id')::uuid) r from jsonb_array_elements(pg_temp.d() -> 'asientos') a;
select is((select concat_ws('|', r ->> 'origen', r ->> 'caja', r ->> 'comprobante', r ->> 'usuario', r ->> 'persona', r ->> 'placa') from fi where n = 1),
  'Cobro en caja|Caja de la auxiliar|HR-2027-000001|adm-a@test.local|Ana Peña Ficticia|1234ABC', 'la ficha dice origen, caja, comprobante, usuario, persona y placa');
select is((select r #>> '{conceptos,0,semana}' || '/' || (r #>> '{conceptos,0,gestion}') from fi where n = 1), '2/2027', 'y la semana y gestión de la hoja');
select is((select concat_ws('|', r ->> 'origen', r ->> 'respaldo', r ->> 'usuario') from fi where n = 4), 'Asiento manual de Contabilidad|Acta 1|con-a@test.local', 'del manual, su respaldo y quién lo registró');
select is((select count(*)::int from fi where jsonb_array_length(r -> 'lineas') <> (select count(*) from app.asiento_linea l where l.asiento_id = (r ->> 'id')::uuid)), 0, 'con todas sus líneas');
select matches((select r ->> 'registrado' from fi where n = 1), '^[0-9]{2}/[0-9]{2}/[0-9]{4} [0-9]{2}:[0-9]{2}$', 'y la fecha y hora reales de registro');

select pg_temp.como('a');
select public.anular_recibos(array[(select o.id from app.operacion o where o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and o.serie = 'IN' and o.numero = 2)], 'Se cobró dos veces');
select pg_temp.flush();
select pg_temp.como('c');
select is((select public.asiento_ficha(a.id) ->> 'origen' from app.asiento a where a.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and a.revierte_a is not null), 'Anulación', 'la ficha de una anulación dice que lo es');

select is(pg_temp.nums(pg_temp.d('{"buscar": "IN-2027-000003"}')), '5', 'la anulación se encuentra por su propio comprobante con año');
select is(pg_temp.nums(pg_temp.d('{"buscar": "HR-2026-000001"}')), '', 'el de otro año, no');

-- ============================================================ acceso
select pg_temp.como('f');
select is(pg_temp.err($$select pg_temp.d()$$), 'ok', 'fiscalización lo ve');
select pg_temp.como('d');
select is(pg_temp.err($$select pg_temp.d()$$), '42501', 'la auxiliar no');
select is(pg_temp.err(format('select public.asiento_ficha(%L)', (select r ->> 'id' from fi where n = 1))), '42501', 'ni la ficha');
select pg_temp.como('b');
select is(pg_temp.nums(pg_temp.d()), '', 'otra organización no ve nada');
select is(pg_temp.err(format('select public.libro_mayor(%L, p_persona => %L)', pg_temp.cta('1110109'), pg_temp.v('ana'))), 'P0002', 'ni con el identificador de la cuenta');

select is(pg_temp.err(format('select public.asiento_ficha(%L)', (select r ->> 'id' from fi where n = 1))), 'P0002', 'ni la ficha de un asiento ajeno');

select * from finish();
rollback;
