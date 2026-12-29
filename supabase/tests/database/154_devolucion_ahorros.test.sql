begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(82);

-- AHO-03: devolución de ahorros. El «hoy» se fija: miércoles 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('CON-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol
from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
-- Devuelve y guarda el id de la operación con ese nombre.
create function pg_temp.dev(p_k text, p_quien text, p_importe numeric, p_mas jsonb default '{"tipo":"ordinaria"}', p_moneda text default 'BOB') returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_devolucion_ahorro(p_k, jsonb_build_object('persona_id', pg_temp.v(p_quien), 'importe', p_importe, 'moneda', p_moneda) || p_mas);
  insert into ids values (p_k, (v ->> 'operacion_id')::uuid) on conflict (k) do nothing;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.saldo(p text, p_moneda text default 'BOB') returns numeric language sql as $$
  select coalesce((select saldo from public.ahorro_de_persona(pg_temp.v(p)) where moneda = p_moneda), 0) $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'), ('11', 'Caja ahorro contadora', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro secretaria', 'deudora', 'activo', true, false, 'BOB'), ('13', 'Caja ahorro USD', 'deudora', 'activo', true, false, 'USD'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('22', 'Ahorro de afiliados USD', 'acreedora', 'pasivo', true, true, 'USD'), ('23', 'Otra de ahorro', 'acreedora', 'pasivo', true, true, 'BOB'), ('3', 'Patrimonio', 'acreedora', 'patrimonio', true, false, 'BOB'), ('5', 'Gastos', 'deudora', 'gasto', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['AH', 'TR']) s;
select public.guardar_caja('AHO', 'Ahorro contadora', 'ahorro', 'BOB', '11');
select public.guardar_caja('ASE', 'Ahorro secretaria', 'ahorro', 'BOB', '12');
select public.guardar_caja('AHU', 'Ahorro USD', 'ahorro', 'USD', '13');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true);
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('TRASP', 'salida', null, '2026-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"5","importe":"diferencia_cambio"}]');
select public.guardar_regla('AHORRO', s.sentido, 'USD', '2026-01-01', s.l::jsonb) from (values
  ('entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]'),
  ('salida', '[{"lado":"debe","cuenta":"22","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]')) s (sentido, l);
select public.asignar_caja((select id from quien where rol = u.r), 'ahorro', 'BOB', u.c) from (values ('ADM', 'AHO'), ('CON', 'AHO'), ('SEC', 'ASE')) u (r, c);
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Ana Ficticia', '1234567', 'natural');
insert into ids select 'beto', public.guardar_persona(null, 'S-002', 'Beto Ficticio', '1234568', 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(pg_temp.v('ana'), pg_temp.v('lin'), date '2026-01-01'), public.afiliar(pg_temp.v('beto'), pg_temp.v('lin'), date '2026-01-01');

-- ============================================================ la cuenta del ahorro sirve para los dos lados
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2026-01-01');
select is((select string_agg(r.sentido || ' ' || l.lado || ' ' || coalesce(l.cuenta_codigo, l.caja_ref) || case when l.con_persona then ' persona' else '' end, ', ' order by r.sentido, l.n)
           from app.regla_contable r join app.regla_linea l on l.regla_id = r.id join app.concepto k on k.id = r.concepto_id
           where k.codigo = 'AHORRO' and r.moneda is null and r.reemplazada_en is null),
  'entrada debe origen, entrada haber 21 persona, salida debe 21 persona, salida haber origen', 'al guardar la cuenta del ahorro queda también la regla de la devolución, invertida');

select pg_temp.como('CON');
select public.guardar_tipo_cambio('2027-06-16', 6.96, 'BCB', 'Ficticio');
insert into ids select 'dep1', (public.registrar_ahorro('dep1', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 100, 'moneda', 'BOB')) ->> 'operacion_id')::uuid;
insert into ids select 'depu', (public.registrar_ahorro('depu', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 10, 'moneda', 'USD')) ->> 'operacion_id')::uuid;
select pg_temp.como('SEC');
insert into ids select 'dep2', (public.registrar_ahorro('dep2', jsonb_build_object('persona_id', pg_temp.v('beto'), 'importe', 50, 'moneda', 'BOB')) ->> 'operacion_id')::uuid;

-- ============================================================ la campaña
select is(pg_temp.dev('x', 'beto', 50), 'P0001: Hoy no hay campaña de devolución de ahorros. Contabilidad pone las fechas del comunicado en esta misma pantalla.', 'sin campaña no hay devolución ordinaria');
select is(pg_temp.err($$select public.guardar_campana_ahorro('2027-06-10', '2027-06-20', 'Comunicado 1')$$), '42501: rol insuficiente', 'la secretaria no fija las fechas');
select pg_temp.como('CON');
select is(pg_temp.err($$select public.guardar_campana_ahorro('2027-06-20', '2027-06-10', 'Comunicado 1')$$) like 'P0001: Indica desde y hasta%', true, 'fechas al revés');
select is(pg_temp.err($$select public.guardar_campana_ahorro(null, '2027-06-10', 'Comunicado 1')$$) like 'P0001: Indica desde y hasta%', true, 'falta una fecha');
select is(pg_temp.err($$select public.guardar_campana_ahorro('2027-06-10', '2027-08-10', 'Comunicado 1')$$) like 'P0001: La campaña dura%', true, 'más de 60 días');
select is(pg_temp.err($$select public.guardar_campana_ahorro('infinity', 'infinity', 'Comunicado 1')$$) like 'P0001: Indica desde y hasta%', true, 'una fecha infinita no entra');
select is(pg_temp.err($$select public.guardar_campana_ahorro('2027-06-10', '2027-06-20', '  ')$$) like 'P0001: Escribe el comunicado%', true, 'sin comunicado');
select is(pg_temp.err($$select public.guardar_campana_ahorro('2027-06-01', '2027-06-10', 'Comunicado 1')$$), 'ok', 'Contabilidad fija la campaña');
select pg_temp.como('SEC');
select is(pg_temp.dev('x', 'beto', 50) like 'P0001: Hoy no hay campaña%', true, 'pasada la última fecha ya no se devuelve');
select is((public.devolucion_ahorros() -> 'campana') - 'comunicado', '{"desde": "2027-06-01", "hasta": "2027-06-10", "abierta": false}'::jsonb, 'la pantalla sabe que está cerrada');
select pg_temp.como('CON');
select public.guardar_campana_ahorro('2027-06-10', '2027-06-16', 'Comunicado 2');
select is((select array_agg(gestion || ' ' || desde || ' ' || hasta || ' ' || comunicado) from app.campana_ahorro), array['2027 2027-06-10 2027-06-16 Comunicado 2'], 'corregir las fechas mueve la misma campaña');
reset role;
select is((select count(*)::int from app.audit_log where tabla = 'campana_ahorro' and accion = 'UPDATE'), 1, 'y el cambio queda en la bitácora');
set local role authenticated;

-- ============================================================ ordinaria: la secretaria, desde su caja y completa
select pg_temp.como('SEC');
select is((select string_agg(x ->> 'persona' || ' ' || (x ->> 'moneda') || ' ' || (x ->> 'saldo'), ', ') from jsonb_array_elements(public.devolucion_ahorros() -> 'socios') x),
  'Ana Ficticia BOB 100.00, Ana Ficticia USD 10.00, Beto Ficticio BOB 50.00', 'la lista trae a cada socio con lo que tiene');
select is(pg_temp.dev('x', 'beto', 20), 'P0001: El socio tiene ahorrado Bs 50.00: se devuelve completo. Una parte la autoriza y la registra Contabilidad.', 'la secretaria no devuelve una parte');
select is(pg_temp.dev('x', 'beto', 50.01), 'P0001: El socio tiene ahorrado Bs 50.00 y no se le puede devolver más.', 'ni un centavo más de lo ahorrado (VAL-02)');
select is(pg_temp.dev('x', 'ana', 100), 'P0001: En la caja Ahorro secretaria no alcanza el dinero para esta devolución. Trae el ahorro del banco o de otra caja con un traspaso y vuelve a intentar.', 'sin dinero en su caja se le dice qué hacer');
select is(pg_temp.dev('d-beto', 'beto', 50), 'ok', 'devuelve todo');
select is(pg_temp.saldo('beto'), 0.00, 'el socio queda en cero');
select is(pg_temp.dev('d-beto', 'beto', 50), 'ok', 'repetir la clave devuelve lo mismo');
select is(pg_temp.dev('d-beto', 'beto', 40), 'P0001: La clave d-beto ya se usó con otros datos.', 'con otro importe no');
select is(pg_temp.dev('dep2', 'beto', 50), 'P0001: La clave dep2 ya se usó con otros datos.', 'la clave de un ahorro no responde por una devolución');
select is((public.ahorro_por_clave('d-beto') ->> 'operacion_id')::uuid, pg_temp.v('d-beto'), 'la pantalla puede preguntar si quedó registrada');
select is(pg_temp.dev('x', 'beto', 50), 'P0001: El socio tiene ahorrado Bs 0.00 y no se le puede devolver más.', 'una segunda vez, no');
reset role;
select is((select count(*)::int from app.operacion where persona_id = pg_temp.v('beto') and sentido = 'salida'), 1, 'una sola salida');
select is((select string_agg(c.codigo || ' ' || l.debe || ' ' || l.haber || case when l.persona_id = pg_temp.v('beto') then ' socio' else '' end, ', ' order by l.n)
           from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id where a.operacion_id = pg_temp.v('d-beto')),
  '21 50.00 0.00 socio, 12 0.00 50.00', 'baja lo que se debe al socio y la caja de quien devolvió; no hay gasto');
select is((select row(beneficiario, glosa, respaldo)::text from app.operacion_detalle where operacion_id = pg_temp.v('d-beto')), '("Beto Ficticio","Devolución de ahorros, campaña 2027","Comunicado 2")', 'queda a quién, por qué y con qué comunicado');
set local role authenticated;
select pg_temp.como('SEC');
select is((select array_agg(importe order by importe) from public.ahorro_movimientos(pg_temp.v('beto'))), array[-50.00, 50.00], 'los movimientos muestran el ahorro y su devolución');
select is(public.devolucion_ahorros() -> 'devuelto', '[{"moneda": "BOB", "total": 50.00, "cantidad": 1}]'::jsonb, 'la campaña lleva la cuenta de lo devuelto');
select is((select (x - 'operacion_id' - 'numero')::text from jsonb_array_elements(public.devolucion_ahorros() -> 'hechas') x),
  jsonb_build_object('fecha', '2027-06-16', 'serie', 'AH', 'persona', 'Beto Ficticio', 'moneda', 'BOB', 'total', 50.00, 'glosa', 'Devolución de ahorros, campaña 2027', 'anulado', false, 'placa', null)::text, 'y la lista de las hechas');

-- ============================================================ recibo
create temp table imp as select public.imprimir_recibos(array[pg_temp.v('d-beto')]) -> 0 as r;
select is((select jsonb_build_object('s', r ->> 'serie', 'b', r ->> 'beneficiario', 'g', r ->> 'glosa', 'c', r ->> 'caja_nombre', 'copia', r -> 'copia') from imp),
  '{"s": "AH", "b": "Beto Ficticio", "g": "Devolución de ahorros, campaña 2027", "c": "Ahorro secretaria", "copia": false}'::jsonb, 'la secretaria imprime el comprobante de su devolución');
select is((select public.imprimir_recibos(array[pg_temp.v('dep2')]) -> 0 ? 'beneficiario'), false, 'el recibo del ahorro sigue con su formato');
select pg_temp.como('AUX');
select is(pg_temp.err($$select public.imprimir_recibos(array[pg_temp.v('d-beto')])$$), '42501: tu rol no imprime comprobantes de egreso', 'la auxiliar no');
select pg_temp.como('VEN');
select is(pg_temp.err($$select public.imprimir_recibos(array[pg_temp.v('d-beto')])$$), '42501: tu rol no está habilitado para imprimir ese recibo', 'el delegado tampoco');

-- ============================================================ anulaciones: el saldo del socio nunca queda negativo
select pg_temp.como('CON');
select is(pg_temp.err($$select public.anular_recibos(array[pg_temp.v('dep2')], 'Prueba de anulación')$$), 'P0001: Ese ahorro ya se devolvió al socio: anula primero la devolución.', 'un ahorro ya devuelto no se anula');
select is(pg_temp.err($$select public.anular_recibos(array[pg_temp.v('d-beto')], 'Se registró por error')$$), 'ok', 'la devolución se anula');
select is(pg_temp.saldo('beto'), 50.00, 'y el ahorro vuelve al socio');
select is(public.devolucion_ahorros() -> 'devuelto', '[]'::jsonb, 'la campaña ya no la cuenta');
select is((select x -> 'anulado' from jsonb_array_elements(public.devolucion_ahorros() -> 'hechas') x), 'true'::jsonb, 'y en la lista sale anulada');
select is(pg_temp.err($$select public.anular_recibos(array[pg_temp.v('dep2')], 'Prueba de anulación')$$), 'ok', 'ahora sí se puede anular el ahorro');
select is(pg_temp.saldo('beto'), 0.00, 'y queda en cero');

-- ============================================================ traer el dinero con un traspaso y devolver una parte
select is(pg_temp.err($$select public.registrar_traspaso('t1', '{"origen":"AHO","destino":"ASE","importe":60,"glosa":"Para la campaña"}')$$), 'ok', 'el ahorro pasa de una caja de ahorro a otra');
select is(pg_temp.saldo('ana'), 100.00, 'el traspaso no cambia lo que se debe al socio');
select is(pg_temp.dev('p1', 'ana', 40), 'ok', 'Contabilidad sí devuelve una parte');
select pg_temp.como('SEC');
select is(pg_temp.dev('p2', 'ana', 60), 'ok', 'y la secretaria, lo que queda, aunque el ahorro entró por otra caja');
select is(pg_temp.saldo('ana'), 0.00, 'entre las dos suman lo ahorrado');
select is(pg_temp.dev('x', 'ana', 10, '{"tipo":"ordinaria"}', 'USD') like 'P0001: En la caja Ahorro USD no alcanza%', false, 'los dólares van aparte');
select is(pg_temp.saldo('ana', 'USD'), 0.00, 'y se devuelven en dólares');
reset role;
select is((select string_agg(c.codigo || ' ' || l.debe || ' ' || l.haber || ' ' || coalesce(l.importe_me::text, '-'), ', ' order by l.n)
           from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id where a.operacion_id = pg_temp.v('x')),
  '22 69.60 0.00 10.00, 13 0.00 69.60 10.00', 'con la tasa del día');
set local role authenticated;

-- ============================================================ anticipada: solo Contabilidad, con motivo y carta
select pg_temp.como('CON');
select public.guardar_campana_ahorro('2027-12-01', '2027-12-15', 'Comunicado 3');
insert into ids select 'dep3', (public.registrar_ahorro('dep3', jsonb_build_object('persona_id', pg_temp.v('beto'), 'importe', 80, 'moneda', 'BOB')) ->> 'operacion_id')::uuid;
reset role;
update app.afiliacion set vigente_hasta = '2027-06-15' where persona_id = pg_temp.v('beto'); -- vendió la línea: ya no es socio
set local role authenticated;
select pg_temp.como('SEC');
select is(pg_temp.dev('x2', 'beto', 80, '{"tipo":"anticipada","motivo":"venta_linea","carta":"Carta del 15/06"}'), '42501: Tu rol no registra devoluciones anticipadas: las hace Contabilidad.', 'la secretaria no');
select pg_temp.como('ADM');
select is(pg_temp.dev('x2', 'beto', 80, '{"tipo":"anticipada","motivo":"venta_linea","carta":"Carta del 15/06"}') like '42501: Tu rol no%', true, 'ni Administración: no es un retiro discrecional');
select pg_temp.como('CON');
select is(pg_temp.dev('x2', 'beto', 80, '{"tipo":"anticipada","motivo":"viaje","carta":"Carta del 15/06"}') like 'P0001: La devolución anticipada solo procede%', true, 'solo por los dos motivos');
select is(pg_temp.dev('x2', 'beto', 80, '{"tipo":"anticipada","motivo":"salud"}') like 'P0001: Escribe la fecha%', true, 'y con carta');
select is(pg_temp.dev('x2', 'beto', 80, '{"tipo":"ordinaria","motivo":"salud"}') like 'P0001: El motivo y la carta%', true, 'la ordinaria no lleva motivo');
select is(pg_temp.dev('x2', 'beto', 80) like 'P0001: Hoy no hay campaña%', true, 'fuera de campaña la ordinaria no');
select is(pg_temp.dev('a1', 'beto', 80, '{"tipo":"anticipada","motivo":"venta_linea","carta":" Carta del 15/06 "}'), 'ok', 'fuera de campaña y a quien ya vendió su línea');
select is((select row(glosa, respaldo)::text from app.operacion_detalle where operacion_id = pg_temp.v('a1')), '("Devolución anticipada de ahorros por venta de la línea","Carta: Carta del 15/06")', 'con su motivo y su carta');

-- ============================================================ datos raros y otra organización
select is(pg_temp.err($$select public.registrar_devolucion_ahorro('y', '{"persona_id":"x","importe":1,"moneda":"BOB","tipo":"ordinaria"}')$$), 'P0001: Elige al socio.', 'persona inválida');
select is(pg_temp.err($$select public.registrar_devolucion_ahorro('y', '{"persona_id":1,"importe":1,"moneda":"BOB","tipo":"ordinaria"}')$$), 'P0001: persona_id inválido.', 'tipo de dato inválido');
select is(pg_temp.err($$select public.registrar_devolucion_ahorro('y', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 1, 'moneda', 'BOB', 'tipo', 'anticipada', 'motivo', 'salud', 'carta', 'Carta 1', 'caja', 'ASE'))$$), 'P0001: La caja ASE no está asignada a quien cobra. Recarga la página y vuelve a intentar.', 'de la caja de otra persona no se devuelve');
select pg_temp.como('CON-B');
select public.abrir_gestion(2027);
select is(pg_temp.dev('z', 'ana', 1, '{"tipo":"anticipada","motivo":"salud","carta":"Carta 1"}'), 'P0002: Socio no encontrado.', 'otra organización no ve al socio');
select is((public.devolucion_ahorros() -> 'socios', public.devolucion_ahorros() -> 'campana'), ('[]'::jsonb, 'null'::jsonb), 'ni la lista ni la campaña');

-- ============================================================ hallazgos de la revisión
select pg_temp.como('CON');
select public.guardar_campana_ahorro('2027-06-16', '2027-07-10', 'Comunicado 4');
select public.guardar_campana_ahorro('2028-01-04', '2028-01-20', 'Comunicado 5');
select is((select string_agg(gestion || ' ' || comunicado, ', ' order by desde) from app.campana_ahorro), '2028 Comunicado 5', 'postergarla al año siguiente no deja abierta la anterior');
select is((public.devolucion_ahorros() -> 'campana') - 'comunicado', '{"desde": "2028-01-04", "hasta": "2028-01-20", "abierta": false}'::jsonb, 'y hoy ya no se devuelve');

select public.guardar_campana_ahorro('2027-01-04', '2027-01-20', 'Comunicado 6');
select public.guardar_campana_ahorro('2027-06-20', '2027-07-01', 'Comunicado 7');
select is((select string_agg(comunicado, ', ' order by desde) from app.campana_ahorro), 'Comunicado 6, Comunicado 7', 'terminada una, la siguiente es otra campaña');

select public.registrar_ahorro('dep4', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 100, 'moneda', 'BOB'));
select is(pg_temp.dev('x3', 'ana', 99.95, '{"tipo":"anticipada","motivo":"salud","carta":"Carta 9"}'), 'P0001: Quedarían Bs 0.05 sin poder devolverse: devuelve 100.00 o deja al menos 0,10.', 'no se deja un resto que ningún recibo puede devolver');
select is(pg_temp.err($$select public.guardar_regla_simple('AHORRO', '23', true, false, null, '2027-06-17')$$), 'P0001: Hay ahorro por devolver en la cuenta 21: si la cambias, ese saldo queda partido entre dos cuentas.', 'con ahorro por devolver la cuenta no cambia');
select is(pg_temp.err($$select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2027-06-17')$$), 'ok', 'guardar la misma cuenta sí se puede');

-- Una carga de saldos: el ahorro del socio se cuenta en todas las cajas.
reset role;
update app.afiliacion set vigente_hasta = null where persona_id = pg_temp.v('beto');
set local role authenticated;
select pg_temp.como('CON');
create temp table carga as select jsonb_build_object('fecha', '2027-06-16', 'puente', '3', 'filas', '[{"fila":2,"tipo":"ahorro","persona":"S-002","haber":"300"}]'::jsonb) as d;
insert into ids select 'carga', (public.registrar_apertura('carga', d, public.revisar_apertura(d) ->> 'revision') ->> 'id')::uuid from carga;
select is(pg_temp.saldo('beto'), 300.00, 'la carga suma al ahorro del socio');
select pg_temp.como('SEC');
select public.registrar_ahorro('dep5', jsonb_build_object('persona_id', pg_temp.v('beto'), 'importe', 50, 'moneda', 'BOB'));
select pg_temp.como('CON');
select is(pg_temp.dev('c1', 'beto', 60, '{"tipo":"anticipada","motivo":"salud","carta":"Carta 10"}'), 'ok', 'se devuelve una parte desde otra caja');
select matches(pg_temp.err($$select public.anular_apertura(pg_temp.v('carga'), 'Carga equivocada')$$), 'quedaría con ahorro negativo', 'sin la carga faltarían 10: no se anula');
select public.anular_recibos(array[pg_temp.v('c1')], 'Se corrige el importe');
select is(pg_temp.dev('c2', 'beto', 40, '{"tipo":"anticipada","motivo":"salud","carta":"Carta 10"}'), 'ok', 'devuelto 40 de los 50 que ahorró aparte');
select is(pg_temp.err($$select public.anular_apertura(pg_temp.v('carga'), 'Carga equivocada')$$), 'ok', 'la carga sí se anula, aunque los 50 están en otra caja');

-- La devolución baja la cuenta que tiene el ahorro, o no sale: aquí la cuenta cambió pasando el uso «ahorro» a otro concepto.
select public.guardar_concepto('AHORRO2', 'Ahorro nuevo', 'ahorro', 'AH', null, true, true);
select public.guardar_regla_simple('AHORRO2', '23', true, false, null, '2026-01-01');
select public.fijar_uso_concepto('ahorro', 'AHORRO2');
select matches(pg_temp.dev('x4', 'ana', 50, '{"tipo":"anticipada","motivo":"salud","carta":"Carta 11"}'), 'no está completo en la cuenta 23', 'con el ahorro en otra cuenta no se devuelve');
select is(pg_temp.saldo('ana'), 100.00, 'y no queda nada registrado');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select is(pg_temp.dev('x4', 'ana', 50, '{"tipo":"anticipada","motivo":"salud","carta":"Carta 11"}'), 'ok', 'con la cuenta de siempre, sí');
reset role;
update app.regla_contable set reemplazada_en = now() where sentido = 'salida' and moneda is null and concepto_id = (select id from app.concepto where codigo = 'AHORRO');
set local role authenticated;
select pg_temp.como('CON');
select matches(pg_temp.dev('x5', 'beto', 10, '{"tipo":"anticipada","motivo":"salud","carta":"Carta 12"}'), 'La devolución no se puede contabilizar', 'sin la regla de la devolución tampoco sale el dinero');

-- ============================================================ CTB-12: la glosa del asiento
reset role;
select matches((select glosa from app.asiento where operacion_id = pg_temp.v('d-beto')), '^Por concepto de devolución de ahorros, campaña 2027, según comprobante AH-2027-[0-9]{6}, respaldo Comunicado 2\.$',
  'la devolución dice la campaña y el comunicado, sin el nombre del socio');

select is((select count(*)::int from app.asiento where glosa ~* 'salud'), 0, 'el motivo de salud no queda en el libro');
select ok((select count(*) from app.asiento where glosa ~ 'devolución anticipada de ahorros, según comprobante AH-2027-[0-9]{6}\.$') > 0, 'la anticipada cita el comprobante');
select is((select count(*)::int from app.asiento where glosa ~* 'carta'), 0, 'y no la carta, que puede decir la enfermedad');
select pg_temp.como('CON');
select is((select public.asiento_ficha(a.id) ->> 'respaldo' from app.asiento a where a.operacion_id = pg_temp.v('a1')), null, 'tampoco la ficha del asiento');

select * from finish();
rollback;
