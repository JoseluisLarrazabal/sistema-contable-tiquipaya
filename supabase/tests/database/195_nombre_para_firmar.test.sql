begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- ARQ-09 y COM-04: el nombre de quien firma en arqueos y pagos. Todos los nombres son ficticios. «Hoy» es el jueves 17-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-17'::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('CON-B', 'b0000000-0000-0000-0000-00000000000b'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000a');
grant select on quien to authenticated, anon;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.id(p text) returns uuid language sql as $$ select id from quien where rol = p $$;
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
  ('13', 'Caja de ahorro', 'deudora', 'activo', true), ('15', 'Caja de la auxiliar', 'deudora', 'activo', true), ('16', 'Caja del delegado', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false), ('21', 'Ahorro de socios', 'acreedora', 'pasivo', true), ('22', 'Cuentas por pagar', 'acreedora', 'pasivo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Aportes', 'acreedora', 'ingreso', true),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Limpieza', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC', 'TR', 'AH']) s;
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '13');
select public.guardar_cuenta_bancaria('BCO', 'Banco Uno', 'Banco Ficticio', '100-1', 'BOB', '12');
select public.guardar_concepto('APORTE', 'Aporte', 'ingreso_libre', 'RC', 'F1', false, true, true, '{CON}');
select public.guardar_concepto('CUOTA', 'Cuota', 'ingreso_libre', 'RC', 'F1', false, true, false, '{AUX,CON}');
select public.guardar_regla('CUOTA', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_concepto('LIMP', 'Limpieza', 'egreso', 'EG', 'F1', false, true, true, '{CON}');
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.guardar_regla('APORTE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('LIMP', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, '2027-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_caja('IA', 'Caja de la auxiliar', 'ingresos', 'BOB', '15');
select public.guardar_caja('ID', 'Caja del delegado', 'ingresos', 'BOB', '16');
select public.asignar_caja(pg_temp.id('VEN'), 'ingresos', 'BOB', 'ID');
select public.asignar_caja(pg_temp.id('AUX'), 'ingresos', 'BOB', 'IA');
select public.asignar_caja(pg_temp.id('CON'), 'ingresos', 'BOB', 'ING');
select public.marcar_cuenta_deuda('22', 'pagar');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');
select public.fijar_destino_cierre('ING', 'BCO');
create temp table socio as select public.guardar_persona(null, 'S-001', 'Socio Ficticio', '1234567', 'natural') as id;
grant select on socio to authenticated;
select public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select id from socio), '2027-01-01');

create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where codigo = p and org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.saldo(p text) returns numeric language sql security definer as $$
  select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = pg_temp.caja(p) $$;
create function pg_temp.nombre(p text) returns text language sql security definer as $$
  select nombre from app.usuario_rol where user_id = pg_temp.id(p) and activo $$;
create function pg_temp.nombrar(p text, p_nombre text) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_nombre_usuario(%L, %L)', pg_temp.id(p), p_nombre)) $$;
create function pg_temp.delegado(p_nombre text) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_delegado_supervisor(%L)', p_nombre)) $$;
create temp table conteo (clave text primary key, id uuid);
grant all on conteo to authenticated;
create function pg_temp.contar(p_clave text, p_caja text) returns void language sql as $$
  insert into conteo values (p_clave, (public.registrar_conteo(p_clave, pg_temp.caja(p_caja), jsonb_build_object('10', (pg_temp.saldo(p_caja) / 10)::int),
    case when exists (select 1 from conteo) then 'Otro conteo' end) ->> 'conteo_id')::uuid) $$;
create function pg_temp.cerrar(p_clave text) returns text language sql as $$
  select pg_temp.err(format('select public.cerrar_arqueo(%L, null)', (select id from conteo where clave = p_clave))) $$;
-- responsable|supervisor de un arqueo, como los recibe el impreso.
create function pg_temp.firman(p_clave text) returns text language sql as $$
  select coalesce(j ->> 'responsable_nombre', '—') || ' / ' || coalesce(j ->> 'supervisor_nombre', '—')
  from public.arqueo_detalle((select id from conteo where clave = p_clave)) j $$;
create function pg_temp.recibo(p_op jsonb) returns jsonb language sql as $$
  select public.imprimir_recibos(array[(p_op ->> 'operacion_id')::uuid]) -> 0 $$;
grant execute on all functions in schema pg_temp to authenticated, anon;
select pg_temp.como('CON');
select public.guardar_tarifa('CUOTA', '2027-01-01', 15);

set local role authenticated;
-- ============================================================ el nombre de cada usuario: solo Administración
select matches(pg_temp.nombrar('AUX', 'Auxiliar Ficticia'), '^42501', r || ' no pone nombres') from unnest(array['CON', 'AUX', 'SEC', 'VEN', 'FIS']) r, lateral (select pg_temp.como(r)) x;
select pg_temp.como('ADM');
select is(pg_temp.nombrar('CON', '  Contadora   Ficticia  '), 'ok', 'Administración lo pone');
select is(pg_temp.nombre('CON'), 'Contadora Ficticia', 'sin espacios de más');
select matches(pg_temp.nombrar('CON-B', 'Ajena'), '^P0002', 'no a alguien de otra organización');
select matches(pg_temp.err($$select public.guardar_nombre_usuario(gen_random_uuid(), 'Nadie')$$), '^P0002', 'ni a quien no existe');
select matches(pg_temp.nombrar('AUX', repeat('x', 81)), '^P0001: El nombre admite hasta 80', 'demasiado largo');
select is(pg_temp.nombrar('AUX', repeat('x', 80)), 'ok', '80 caracteres entran');
select matches(pg_temp.nombrar('AUX', 'Ana' || chr(8203) || 'Ficticia'), '^P0001: El nombre contiene caracteres no permitidos', 'sin caracteres invisibles');
select matches(pg_temp.nombrar('AUX', 'Ana ' || chr(8238) || 'Ficticia'), '^P0001: El nombre contiene caracteres no permitidos', 'ni de dirección de texto');
select is(pg_temp.nombrar('AUX', '   '), 'ok', 'uno en blanco');
select is(pg_temp.nombre('AUX'), null, 'lo quita');
select is(pg_temp.nombrar('ADM', 'Administrador Ficticio'), 'ok', 'también el propio');
select is((select nombre from public.listar_usuarios() where correo = 'con@test.local'), 'Contadora Ficticia', 'la lista de usuarios lo trae');
select public.asignar_rol(pg_temp.id('CON'), 'AUX');
select is(pg_temp.nombre('CON'), 'Contadora Ficticia', 'un cambio de rol conserva el nombre');
select public.asignar_rol(pg_temp.id('CON'), 'CON');
select public.desactivar_usuario(pg_temp.id('CON'));
select public.asignar_rol(pg_temp.id('CON'), 'CON');
select is(pg_temp.nombre('CON'), 'Contadora Ficticia', 'y una reactivación también');
reset role;
select is((select count(*)::int from app.audit_log where tabla = 'usuario_rol' and accion = 'UPDATE' and despues ->> 'nombre' = 'Contadora Ficticia'
           and antes ->> 'nombre' is null and actor = pg_temp.id('ADM')), 1, 'queda en la bitácora quién lo puso');
set local role authenticated;
select pg_temp.como('CON');
select is((select count(*)::int from public.bitacora() x where x::text like '%Administrador Ficticio%'), 0, 'Contabilidad no ve esos cambios en la bitácora');
reset role;

-- ============================================================ sin nombres cargados, como antes
set local role authenticated;
select pg_temp.como('CON');
select public.registrar_ingreso('i1', '{"concepto":"APORTE","importe":1000,"fondo":"F1","pagador":"Ficticio"}');
select public.registrar_ahorro('a1', jsonb_build_object('persona_id', (select id from socio), 'importe', 200, 'moneda', 'BOB'));
select pg_temp.como('ADM');
select public.guardar_nombre_usuario(pg_temp.id('CON'), '');
select pg_temp.como('CON');
select pg_temp.contar('c0', 'ING');
select is(pg_temp.firman('c0'), '— / —', 'sin nombres, las líneas quedan en blanco');
select is(pg_temp.cerrar('c0'), 'ok', 'y se cierra igual');

-- ============================================================ el delegado: Contabilidad y Administración
select matches(pg_temp.delegado('Otro'), '^42501', r || ' no configura al delegado') from unnest(array['AUX', 'SEC', 'VEN', 'FIS']) r, lateral (select pg_temp.como(r)) x;
select pg_temp.como('CON');
select matches(pg_temp.delegado(repeat('x', 81)), '^P0001: El nombre del delegado admite hasta 80', 'demasiado largo');
select matches(pg_temp.delegado('De' || chr(65279) || 'legado'), '^P0001: El nombre del delegado contiene caracteres no permitidos', 'sin caracteres invisibles');
select is(pg_temp.delegado('Delegado Uno'), 'ok', 'Contabilidad lo pone');
select is(public.cierre_configuracion() ->> 'delegado_supervisor', 'Delegado Uno', 'la pantalla lo lee');
select is(public.cierre_configuracion() ->> 'faltante', '6410101', 'sin tocar las cuentas del ajuste');
select pg_temp.como('CON-B');
select is(public.cierre_configuracion() ->> 'delegado_supervisor', null, 'otra organización no lo ve');
select is(pg_temp.delegado('Delegado de B'), 'ok', 'y tiene el suyo');
select pg_temp.como('CON');
select is(public.cierre_configuracion() ->> 'delegado_supervisor', 'Delegado Uno', 'que no pisa el nuestro');
select is(pg_temp.firman('c0'), '— / —', 'un arqueo cerrado sin nombre guardado queda en blanco, aunque después se cargue uno');

-- ============================================================ en la caja del delegado firma quien la tiene asignada
select pg_temp.contar('d0', 'ID');
select is(pg_temp.firman('d0'), '— / —', 'sin nombre cargado va en blanco, nunca el supervisor configurado');
select pg_temp.como('ADM');
select public.guardar_nombre_usuario(pg_temp.id('VEN'), 'Delegado De Caja Ficticio');
select pg_temp.como('CON');
select is(pg_temp.firman('d0'), '— / Delegado De Caja Ficticio', 'con nombre, el del usuario de esa caja');
select is(pg_temp.cerrar('d0'), 'ok', 'se cierra');
select is(pg_temp.firman('d0'), '— / Delegado De Caja Ficticio', 'y cerrado, igual');

-- ============================================================ cada arqueo guarda quién supervisaba
select pg_temp.como('ADM');
select public.guardar_nombre_usuario(pg_temp.id('CON'), 'Contadora Ficticia');
select pg_temp.como('CON');
select pg_temp.contar('c1', 'ING');
select is(pg_temp.firman('c1'), 'Contadora Ficticia / Delegado Uno', 'sin cerrar, los de hoy');
select is(pg_temp.cerrar('c1'), 'ok', 'se cierra');
select pg_temp.como('ADM');
select is(pg_temp.delegado('Delegado Dos'), 'ok', 'Administración cambia el delegado');
select is(pg_temp.firman('c1'), 'Contadora Ficticia / Delegado Uno', 'el arqueo viejo conserva al que supervisaba');
select pg_temp.como('FIS');
select is(pg_temp.firman('c1'), 'Contadora Ficticia / Delegado Uno', 'Fiscalización lo reimprime igual');
select pg_temp.como('CON-B');
select throws_ok($$select public.arqueo_detalle((select id from conteo where clave = 'c1'))$$, 'P0002', null, 'otra organización no lo abre');

-- ============================================================ los arqueos del último cierre
select pg_temp.como('CON');
select public.precierre_dia('p1', '2027-06-17');
select pg_temp.contar('c2', 'ING');
select is(pg_temp.cerrar('c2'), 'ok', 'caja principal contada en el precierre');
select pg_temp.contar('a0', 'IA');
select is(pg_temp.err(format('select public.cerrar_dia(%L, %L, %L)', 'd1', public.cierre_estado() -> 'precierre' ->> 'id',
  (select jsonb_object_agg(x ->> 'caja_id', jsonb_build_object('importe', x -> 'importe', 'destino', x ->> 'destino_id', 'fecha', v ->> 'manana'))
   from public.cierre_estado() v, jsonb_array_elements(v -> 'cajas') x where (x ->> 'importe')::numeric > 0))), 'ok', 'se cierra el día');
select is(public.cierre_estado() -> 'ultimo_cierre' -> 'arqueos', jsonb_build_array((select id from conteo where clave = 'c2')), 'el último cierre dice qué arqueos imprimir');
select is(public.cierre_estado() -> 'ultimo_cierre' -> 'sin_arqueo', '["Caja de ahorro", "Caja de la auxiliar"]'::jsonb,
  'y cuáles quedaron sin arqueo: con dinero, o contadas sin cerrar aunque estén en cero; la de cero sin contar no sale');
select is(pg_temp.firman('c2'), 'Contadora Ficticia / Delegado Dos', 'con el delegado de ese día');
select is(pg_temp.delegado(''), 'ok', 'quitarlo');
select is(pg_temp.firman('c2'), 'Contadora Ficticia / Delegado Dos', 'no borra el de los ya cerrados');

-- ============================================================ pagos y otros ingresos en carta
reset role;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-18'::date $$;
set local role authenticated;
select pg_temp.como('CON');
select public.registrar_ingreso('i2', '{"concepto":"APORTE","importe":500,"fondo":"F1","pagador":"Nombre Suelto"}');
create temp table pago as select public.registrar_egreso('e1', jsonb_build_object('caja', 'ING', 'concepto', 'LIMP', 'importe', 20, 'fondo', 'F1',
  'persona_id', (select id from socio), 'glosa', 'Limpieza', 'respaldo', 'Nota 1')) as socio,
  public.registrar_egreso('e2', '{"caja":"ING","concepto":"LIMP","importe":30,"fondo":"F1","beneficiario":"Proveedor Ficticio","glosa":"Limpieza","respaldo":"Nota 2"}') as suelto;
select is(array[r ->> 'beneficiario', r ->> 'documento', r ->> 'responsable'], array['Socio Ficticio', '1234567', 'Contadora Ficticia'],
  'egreso a una persona registrada: nombre, C.I. y responsable') from (select pg_temp.recibo(socio) r from pago) x;
select is(array[r ->> 'beneficiario', r ->> 'documento', r ->> 'responsable'], array['Proveedor Ficticio', null, 'Contadora Ficticia'],
  'a un nombre suelto: el C.I. queda en blanco') from (select pg_temp.recibo(suelto) r from pago) x;
select pg_temp.como('AUX');
create temp table mio as select public.registrar_ingreso('i3', '{"concepto":"CUOTA","cantidad":1,"importe":15,"fondo":"F1","pagador":"Otro Suelto"}') as op;
select is(array[r ->> 'pagador', r ->> 'documento', r ->> 'responsable'], array['Otro Suelto', null, null],
  'otro ingreso de una auxiliar sin nombre cargado: responsable en blanco') from (select pg_temp.recibo(op) r from mio) x;
create temp table mio_socio as select public.registrar_ingreso('i4', jsonb_build_object('concepto', 'CUOTA', 'cantidad', 1, 'importe', 15, 'fondo', 'F1',
  'persona_id', (select id from socio))) as op;
select is(array[r ->> 'pagador', r ->> 'documento'], array['Socio Ficticio', null],
  'la auxiliar no saca el C.I. completo por el impreso') from (select pg_temp.recibo(op) r from mio_socio) x;
select pg_temp.como('CON');
select is(pg_temp.recibo(op) ->> 'documento', '1234567', 'quien ve datos personales sí lo imprime') from mio_socio;
select pg_temp.como('AUX');
select pg_temp.como('ADM');
select public.guardar_nombre_usuario(pg_temp.id('AUX'), 'Auxiliar Ficticia');
select pg_temp.como('CON');
select is(pg_temp.recibo(op) ->> 'responsable', 'Auxiliar Ficticia', 'el responsable es quien registró, no quien imprime') from mio;
create temp table talonario as select public.registrar_contingencia('2027-06-18', pg_temp.id('AUX'), '12', 'registrar_ingreso', jsonb_build_object(
  'p_clave', 'c0000000-0000-0000-0000-000000000001', 'p_datos', '{"concepto":"CUOTA","cantidad":1,"importe":15,"fondo":"F1","pagador":"Pagador Ficticio"}'::jsonb, 'p_aceptar_duplicado', true)) as op;
select is(pg_temp.recibo(op) ->> 'responsable', 'Auxiliar Ficticia', 'en lo pasado del talonario, el responsable es quien cobró, no quien lo pasó') from talonario;

select ok(not pg_temp.recibo(op) ? 'deuda', 'un recibo sin deuda no la menciona') from talonario;

-- Una deuda que cobra otra persona: su nombre no lleva el C.I. del acreedor.
create temp table deuda as select public.crear_obligacion_efectivo('k1', jsonb_build_object('tipo', 'pagar', 'cuenta', '22', 'caja', 'ING', 'importe', 80,
  'persona_id', (select id from socio), 'descripcion', 'Préstamo ficticio')) ->> 'obligacion_id' as id;
create temp table pagos as select
  public.cobrar_pagar_obligacion('k2', jsonb_build_object('obligacion_id', (select id from deuda), 'caja', 'ING', 'importe', 10)) as propio,
  public.cobrar_pagar_obligacion('k3', jsonb_build_object('obligacion_id', (select id from deuda), 'caja', 'ING', 'importe', 10, 'a_nombre_de', 'Cobrador Ficticio')) as otro;
select is(array[r ->> 'beneficiario', r ->> 'documento'], array['Socio Ficticio', '1234567'], 'pago de una deuda a su titular: con C.I.')
  from (select pg_temp.recibo(propio) r from pagos) x;
select is(array[r ->> 'beneficiario', r ->> 'documento'], array['Cobrador Ficticio', null], 'a nombre de otra persona: sin C.I.')
  from (select pg_temp.recibo(otro) r from pagos) x;

-- ============================================================ sin sesión
reset role;
set local role anon;
select matches(pg_temp.err($$select public.guardar_nombre_usuario(gen_random_uuid(), 'X')$$), '^42501', 'anon no pone nombres');
select matches(pg_temp.err($$select public.guardar_delegado_supervisor('X')$$), '^42501', 'ni el delegado');

select * from finish();
rollback;
