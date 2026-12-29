begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- AHO-07: la glosa de cada pase la puede escribir la contadora, y el ahorro contado pasa solo a su banco de ahorros. «Hoy» se mueve con un ajuste de sesión; empieza el jueves 17-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select coalesce(nullif(current_setting('x.hoy', true), ''), '2027-06-17')::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('CON-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.codigo = '21', 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja', 'deudora', 'activo', true), ('12', 'Banco', 'deudora', 'activo', true),
  ('13', 'Caja de ahorro', 'deudora', 'activo', true), ('14', 'Banco de ahorros', 'deudora', 'activo', true), ('15', 'Caja de la auxiliar', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false), ('21', 'Ahorro de socios', 'acreedora', 'pasivo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Aportes', 'acreedora', 'ingreso', true),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Limpieza', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC', 'TR', 'AH']) s;
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_cuenta_bancaria('BCO', 'Banco Uno', 'Banco Ficticio', '100-1', 'BOB', '12');
select public.guardar_concepto('APORTE', 'Aporte', 'ingreso_libre', 'RC', 'F1', false, true, true, '{CON}');
select public.guardar_concepto('LIMP', 'Limpieza', 'egreso', 'EG', 'F1', false, true, true, '{CON}');
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('APORTE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('LIMP', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, '2027-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '13');
select public.guardar_cuenta_bancaria('BAH', 'Banco de ahorros', 'Banco Ficticio', '100-2', 'BOB', '14', 'ahorro');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.fijar_destino_cierre('ING', 'BCO');
create temp table socio as select public.guardar_persona(null, 'S-001', 'Socio Ficticio', '1234567', 'natural') as id;
select public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select id from socio), '2027-01-01');
grant select on socio to authenticated;

create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where codigo = p and org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.saldo(p text, p_hasta date default 'infinity') returns numeric language sql security definer as $$
  select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = pg_temp.caja(p) and fecha <= p_hasta $$;
create function pg_temp.mayor(p text, p_hasta date default 'infinity') returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
  join app.caja k on k.org_id = c.org_id and k.cuenta_codigo = c.codigo where k.id = pg_temp.caja(p) and a.fecha <= p_hasta $$;
create function pg_temp.pase(p_caja text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.cierre_estado() -> 'ultimo_cierre' -> 'pases') x where x ->> 'caja' = p_caja $$;
create function pg_temp.glosa(p_caja text) returns text language sql security definer as $$
  select d.glosa from app.operacion_detalle d where d.operacion_id = (pg_temp.pase(p_caja) ->> 'id')::uuid $$;
create function pg_temp.asiento(p_caja text) returns text language sql security definer as $$
  select a.glosa from app.asiento a where a.operacion_id = (pg_temp.pase(p_caja) ->> 'id')::uuid $$;
-- Contar lo que dice el libro; cerrar el arqueo si se pide.
create function pg_temp.contar(p_clave text, p_caja text, p_cerrar boolean default true) returns void language plpgsql as $$
declare v uuid;
begin
  v := (public.registrar_conteo(p_clave, pg_temp.caja(p_caja), jsonb_build_object('10', (pg_temp.saldo(p_caja) / 10)::int), null) ->> 'conteo_id')::uuid;
  if p_cerrar then perform public.cerrar_arqueo(v, null); end if;
end $$;
-- Lo que manda la pantalla, con las glosas escritas por caja (o ninguna).
create function pg_temp.pases(p_glosas jsonb default '{}') returns jsonb language sql as $$
  select coalesce(jsonb_object_agg(x ->> 'caja_id', jsonb_strip_nulls(jsonb_build_object('importe', x -> 'importe', 'destino', x ->> 'destino_id', 'fecha', v ->> 'manana', 'glosa', p_glosas -> (x ->> 'codigo')))), '{}')
  from public.cierre_estado() v, jsonb_array_elements(v -> 'cajas') x where (x ->> 'importe')::numeric > 0 $$;
create function pg_temp.cerrar(p_clave text, p_pases jsonb) returns text language sql as $$
  select pg_temp.err(format('select public.cerrar_dia(%L, %L, %L)', p_clave, public.cierre_estado() -> 'precierre' ->> 'id', p_pases)) $$;
create function pg_temp.ahorrar(p_clave text, p_importe numeric) returns jsonb language sql as $$
  select public.registrar_ahorro(p_clave, jsonb_build_object('persona_id', (select id from socio), 'importe', p_importe, 'moneda', 'BOB')) $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.como('CON');
set local role authenticated;
-- ============================================================ a qué banco pasa el ahorro
select matches(pg_temp.err($$select public.fijar_destino_cierre('AHO', 'BCO')$$), '^P0001: El ahorro es dinero de los socios', 'el ahorro no pasa al banco general');
select matches(pg_temp.err($$select public.fijar_destino_cierre('ING', 'BAH')$$), '^P0001: El ahorro es dinero de los socios', 'ni los ingresos al de ahorros');
select matches(pg_temp.err($$select public.fijar_destino_cierre('AHO', 'ING')$$), '^P0001: El destino', 'ni a otra caja');
select is(pg_temp.err($$select public.fijar_destino_cierre('AHO', 'BAH')$$), 'ok', 'al de ahorros, sí');

-- ============================================================ con glosa escrita
select public.registrar_ingreso('i1', '{"concepto":"APORTE","importe":1000,"fondo":"F1","pagador":"Ficticio"}');
select pg_temp.ahorrar('a1', 200);
select public.precierre_dia('p1', '2027-06-17');
select pg_temp.contar('c1', 'ING');
select pg_temp.contar('c2', 'AHO');
select is((select count(*)::int from jsonb_object_keys(pg_temp.pases())), 2, 'pasan las dos cajas');
select matches(pg_temp.cerrar('d1', pg_temp.pases('{"ING":5}')), '^P0001: La glosa del pase debe ser texto', 'la glosa es texto');
select matches(pg_temp.cerrar('d1', pg_temp.pases(jsonb_build_object('ING', repeat('x', 151)))), '^P0001: La glosa del pase admite hasta 150', 'de hasta 150 caracteres');
select matches(pg_temp.cerrar('d1', pg_temp.pases(jsonb_build_object('ING', 'a' || chr(8238) || 'b'))), '^P0001: La glosa del pase contiene caracteres no permitidos', 'sin caracteres invisibles');
select matches(pg_temp.cerrar('d1', jsonb_set(pg_temp.pases('{"ING":"Con glosa"}'), array[pg_temp.caja('ING')::text, 'importe'], '999')), '^P0001: Lo que pasa a banco cambió', 'la glosa no tapa un importe distinto');
select is(public.cierre_estado() -> 'precierre' ->> 'fecha', '2027-06-17', 'nada de eso cerró el día');
select is(pg_temp.cerrar('d1', pg_temp.pases('{"ING":"  Depósito de la recaudación   del jueves ","AHO":"Ahorro de los socios"}')), 'ok', 'se cierra con las glosas escritas');
select is(pg_temp.glosa('Caja principal'), 'Depósito de la recaudación del jueves', 'queda la glosa escrita, sin espacios de más');
select is(pg_temp.glosa('Caja de ahorro'), 'Ahorro de los socios', 'cada caja con la suya');
select matches(pg_temp.asiento('Caja principal'), 'de Caja principal a Banco Uno: Depósito de la recaudación del jueves, según comprobante TR', 'el asiento la dice, con las cajas y el comprobante');
select is(pg_temp.pase('Caja de ahorro') ->> 'banco', 'Banco de ahorros', 'el ahorro va a su banco');
select is(array[pg_temp.saldo('ING'), pg_temp.saldo('BCO'), pg_temp.saldo('AHO'), pg_temp.saldo('BAH')], array[0, 1000, 0, 200]::numeric[], 'cada dinero en su banco');
select is(array[pg_temp.mayor('ING'), pg_temp.mayor('BCO'), pg_temp.mayor('AHO'), pg_temp.mayor('BAH')], array[0, 1000, 0, 200]::numeric[], 'y el Mayor dice lo mismo');
reset role;
select is((select count(*)::int from app.operacion where origen = 'cierre_pase'), 2, 'un pase por caja');
create temp table pre1 as select id from app.precierre where fecha = '2027-06-17';
grant select on pre1 to authenticated;
set local role authenticated;
select is(pg_temp.err($$select public.cerrar_dia('d1', (select id from pre1), jsonb_build_object(pg_temp.caja('AHO'), '{"glosa":" Ahorro de los  socios"}'::jsonb))$$), 'ok', 'repetir el envío no falla');
select matches(pg_temp.err($$select public.cerrar_dia('d1', (select id from pre1), '{}')$$), '^P0001: El día ya se había cerrado', 'repetirlo sin la marca del ahorro avisa que ya pasó');
reset role;
select is((select count(*)::int from app.operacion where origen = 'cierre_pase'), 2, 'ni duplica');

-- ============================================================ cambiar la fecha conserva la glosa
set local role authenticated;
select is(pg_temp.err(format('select public.cambiar_fecha_pase(%L, ''2027-06-21'', ''Bloqueo'')', pg_temp.pase('Caja de ahorro') ->> 'id')), 'ok', 'el pase del ahorro también cambia de fecha');
select is(pg_temp.glosa('Caja de ahorro'), 'Ahorro de los socios, antes con fecha 18/06/2027 (Bloqueo)', 'con su glosa y el motivo');
select is(pg_temp.err(format('select public.cambiar_fecha_pase(%L, ''2027-06-22'', %L)', pg_temp.pase('Caja de ahorro') ->> 'id', repeat('m', 300))), 'ok', 'y otra vez, con el motivo más largo');
select is(pg_temp.glosa('Caja de ahorro'), 'Ahorro de los socios, antes con fecha 21/06/2027 (' || repeat('m', 300) || ')', 'sin arrastrar el cambio anterior');

-- ============================================================ ahorro sin contar, sin arqueo cerrado y sin glosa
select set_config('x.hoy', '2027-06-22', true);
select public.registrar_ingreso('i2', '{"concepto":"APORTE","importe":50,"fondo":"F1","pagador":"Ficticio"}');
select pg_temp.ahorrar('a2', 30);
select public.precierre_dia('p2', '2027-06-22');
select pg_temp.contar('c3', 'ING');
select pg_temp.contar('c4', 'AHO', false);
select is(pg_temp.pases() -> pg_temp.caja('AHO')::text, null, 'contada y con el arqueo sin cerrar no pasa');
select is(pg_temp.cerrar('d2', pg_temp.pases('{"ING":"   "}')), 'ok', 'y no frena el cierre');
select is(pg_temp.glosa('Caja principal'), 'Pase del cierre del día 22/06/2027', 'una glosa vacía deja la propuesta');
select is(pg_temp.pase('Caja de ahorro'), null, 'el ahorro se quedó en su caja');
select is(pg_temp.saldo('AHO'), 30.00, 'con sus 30');
select set_config('x.hoy', '2027-06-23', true);
select public.registrar_ingreso('i3', '{"concepto":"APORTE","importe":10,"fondo":"F1","pagador":"Ficticio"}');
select public.precierre_dia('p3', '2027-06-23');
select pg_temp.contar('c5', 'ING');
select pg_temp.contar('c6', 'AHO');
select is(pg_temp.cerrar('d3', pg_temp.pases()), 'ok', 'al día siguiente, contada, pasa');
select is(array[pg_temp.saldo('AHO'), pg_temp.saldo('BAH')], array[0, 230]::numeric[], 'todo el ahorro en su banco');
select is(pg_temp.glosa('Caja de ahorro'), 'Pase del cierre del día 23/06/2027', 'sin glosa (una pantalla abierta antes del cambio) queda la propuesta');

-- ============================================================ el mismo envío con otra glosa
reset role;
create temp table pre3 as select id from app.precierre where fecha = '2027-06-23';
grant select on pre3 to authenticated;
create temp table otra as select jsonb_build_object(pg_temp.caja('AHO'), '{"glosa":"Corregida"}'::jsonb) as j;
grant select on otra to authenticated;
set local role authenticated;
select matches(pg_temp.err($$select public.cerrar_dia('d3', (select id from pre3), (select j from otra))$$), '^P0001: El día ya se había cerrado con el envío anterior', 'quitar la marca del ahorro o corregir la glosa y repetir avisa que quedó la primera');
select is(pg_temp.glosa('Caja de ahorro'), 'Pase del cierre del día 23/06/2027', 'y no la cambia');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BAH', 'Banco de ahorros', 'Banco Ficticio', '100-2', 'BOB', '14', 'general')$$), '^P0001: La cuenta BAH ya tiene movimientos o recibe el pase', 'el banco de ahorros no se vuelve general');

-- ============================================================ devolución después del día que se cierra; faltante; dejar el ahorro en la caja
select set_config('x.hoy', '2027-06-24', true);
select public.registrar_ingreso('i4', '{"concepto":"APORTE","importe":70,"fondo":"F1","pagador":"Ficticio"}');
select pg_temp.ahorrar('a4', 100);
select public.precierre_dia('p4', '2027-06-24');
select pg_temp.contar('c7', 'ING');
select pg_temp.contar('c8', 'AHO');
select set_config('x.hoy', '2027-06-25', true);
reset role;
-- Sale ahorro con fecha del 25 (una devolución o un traspaso a mano) y después entra más: cuenta lo menos que hubo.
set local role authenticated;
select public.registrar_traspaso('t1', '{"origen":"AHO","destino":"BAH","importe":30,"glosa":"prueba","referencia":"boleta ficticia"}');
select pg_temp.ahorrar('a5', 500);
reset role;
select is((select importe from app.cierre_cajas('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-24', (select id from app.precierre where fecha = '2027-06-24')) where codigo = 'AHO'), 100.00, 'con más ahorro el mismo día 25 alcanza para todo lo contado');
set local role authenticated;
select is(pg_temp.cerrar('d4x', '{}'), 'P0001: Lo que pasa a banco cambió desde que lo viste (importe, banco o fecha): revisa y vuelve a cerrar.', 'los ingresos no se pueden dejar en la caja');
select is(pg_temp.cerrar('d4', pg_temp.pases() - pg_temp.caja('AHO')::text), 'ok', 'el ahorro sí');
select is(pg_temp.pase('Caja de ahorro'), null, 'no hubo pase de ahorro');
select is(pg_temp.saldo('AHO'), 570.00, 'y el dinero sigue en su caja');
select is((pg_temp.pase('Caja principal') ->> 'importe')::numeric, 70.00, 'los ingresos pasaron');

select set_config('x.hoy', '2027-06-25', true);
select public.precierre_dia('p5', '2027-06-25');
select (public.registrar_conteo('c9', pg_temp.caja('AHO'), '{"10":56}', null) ->> 'conteo_id') is not null as contado;
reset role;
create temp table cont as select id from app.arqueo_conteo where clave = 'c9';
grant select on cont to authenticated;
set local role authenticated;
select public.cerrar_arqueo((select id from cont), 'Faltan 10');
select is(pg_temp.pases() -> pg_temp.caja('AHO')::text ->> 'importe', '560.00', 'pasa lo contado, no lo que dice el libro');
select set_config('x.hoy', '2027-06-28', true);
select public.registrar_traspaso('t2', '{"origen":"AHO","destino":"BAH","importe":200,"glosa":"prueba","referencia":"boleta ficticia"}');
select is(pg_temp.pases() -> pg_temp.caja('AHO')::text ->> 'importe', '360.00', 'pasa lo que queda de verdad: lo contado menos lo que ya salió el lunes');
select is(pg_temp.cerrar('d5', pg_temp.pases()), 'ok', 'y no frena el cierre del viernes');
select is(pg_temp.saldo('AHO'), 10.00, 'en el libro queda el faltante, para regularizarlo');

-- Si el dinero salió antes de contar, el conteo ya salió corto: no se resta otra vez.
select pg_temp.ahorrar('a6', 100);
select public.precierre_dia('p6', '2027-06-28');
select set_config('x.hoy', '2027-06-29', true);
select public.registrar_traspaso('t3', '{"origen":"AHO","destino":"BAH","importe":40,"glosa":"prueba","referencia":"boleta ficticia"}');
select (public.registrar_conteo('c10', pg_temp.caja('AHO'), '{"10":6}', null) ->> 'conteo_id') is not null as contado;
reset role;
create temp table cont6 as select id from app.arqueo_conteo where clave = 'c10';
grant select on cont6 to authenticated;
set local role authenticated;
select public.cerrar_arqueo((select id from cont6), 'Faltan 50');
select is(pg_temp.pases() -> pg_temp.caja('AHO')::text ->> 'importe', '60.00', 'lo que salió antes de contar no se resta dos veces');

select * from finish();
rollback;
