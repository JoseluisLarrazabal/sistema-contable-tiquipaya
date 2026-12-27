begin;
select plan(37);

-- CTB-10: agregar, renombrar y apagar cuentas de un plan en uso.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000c', 'con@test.local'), ('a0000000-0000-0000-0000-00000000000d', 'aux@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
-- Ayudante: con un plan activo, cambiarlo pide el permiso que da el servidor (lo prueba 206).
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol in ('ADM', 'CON');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlerrm; end $$;

select pg_temp.como('c');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
create temp table p as select public.crear_plan('v1', 'Plan uno') as id;
grant select on p to authenticated;
select public.guardar_cuenta((select id from p), v.cod, v.nom, v.nat, v.clase, v.imp, false, 'BOB', v.rubro)
from (values
  ('1', 'Activo', 'deudora', 'activo', false, null), ('11', 'Caja ingresos', 'deudora', 'activo', true, 'Disponibilidades'),
  ('12', 'Con saldo', 'deudora', 'activo', true, null), ('13', 'Por cobrar', 'deudora', 'activo', true, null),
  ('14', 'Faltantes', 'deudora', 'activo', true, null), ('4', 'Ingresos', 'acreedora', 'ingreso', false, null),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, null), ('5', 'Gastos', 'deudora', 'gasto', false, null),
  ('51', 'Sobrantes', 'deudora', 'gasto', true, null), ('2', 'Pasivo', 'acreedora', 'pasivo', false, null), ('21', 'Por pagar', 'acreedora', 'pasivo', true, null),
  ('22', 'Retenciones', 'acreedora', 'pasivo', true, null), ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, null),
  ('31', 'Puente', 'acreedora', 'patrimonio', true, null), ('16', 'Grupo', 'deudora', 'activo', false, null), ('162', 'Hija', 'deudora', 'activo', true, null)) v (cod, nom, nat, clase, imp, rubro);
select public.activar_plan((select id from p), '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG']) s;
select public.guardar_caja('ING', 'Caja de la sede', 'ingresos', 'BOB', '11');
select public.marcar_cuenta_deuda('13', 'cobrar');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true);
select public.guardar_regla('HOJA', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_cuentas_arqueo('14', '51');
create function pg_temp.id(p_cod text) returns uuid language sql security definer as $$ select id from app.cuenta where codigo = p_cod $$;
create function pg_temp.apagar(p_cod text) returns text language sql as $$
  select pg_temp.err(format('select public.cambiar_estado_cuenta(%L, false, %L)', pg_temp.id(p_cod), 'ya no se usa')) $$;
create function pg_temp.agregar(p_cod text, p_nom text) returns text language sql as $$
  select pg_temp.err(format('select public.agregar_cuenta(%L, %L, %L, %L, %L, true, false, %L, null)', (select id from p), p_cod, p_nom, 'deudora', 'activo', 'BOB')) $$;
grant execute on function pg_temp.id(text), pg_temp.apagar(text), pg_temp.agregar(text, text), pg_temp.err(text), pg_temp.como(text) to authenticated;

set local role authenticated;

-- agregar
select is(pg_temp.agregar('15', 'Caja chica'), 'ok', 'CON agrega una cuenta a un plan en uso');
select is(pg_temp.agregar('15', 'Otra'), 'ya existe la cuenta 15, Caja chica', 'un código repetido se rechaza');
select is((select nombre from public.v_cuentas where codigo = '15'), 'Caja chica', 'y la que estaba no se toca');
select matches(pg_temp.agregar('121', 'Hija de hoja'), 'es imputable y no admite subcuentas', 'bajo una cuenta que recibe movimientos no se agrega');
select pg_temp.como('d');
select matches(pg_temp.agregar('16', 'x'), 'permiso|rol', 'AUX no agrega');
select throws_ok($$select public.renombrar_cuenta(pg_temp.id('15'), 'x', null)$$, '42501', null, 'AUX no renombra');
select pg_temp.como('c');

-- renombrar
select lives_ok($$select public.renombrar_cuenta(pg_temp.id('15'), '  Caja chica sede  ', 'Disponibilidades')$$, 'renombra');
select is((select nombre || '|' || rubro_eeff from public.v_cuentas where codigo = '15'), 'Caja chica sede|Disponibilidades', 'nombre y rubro');
select matches(pg_temp.err($$select public.renombrar_cuenta(pg_temp.id('15'), ' ', null)$$), 'necesita un nombre', 'sin nombre no');
select matches(pg_temp.err($$select public.guardar_cuenta((select id from p), '15', 'x', 'acreedora', 'pasivo', true, false, 'BOB', null)$$),
  'solo se modifican nombre y rubro|la clase', 'el tipo de una cuenta de un plan en uso no cambia');

-- apagar: quién la usa
select is(pg_temp.apagar('11'), 'no se puede apagar la cuenta 11: la usa la caja «Caja de la sede»', 'de una caja');
select matches(pg_temp.apagar('13'), 'las cuentas por cobrar', 'marcada como de deuda');
select matches(pg_temp.apagar('41'), 'la regla contable del concepto «Hoja de ruta»', 'de una regla vigente');
select matches(pg_temp.apagar('14'), 'el arqueo de caja', 'de faltantes del arqueo');
select matches(pg_temp.apagar('51'), 'el arqueo de caja', 'de sobrantes del arqueo');

-- apagar: saldo
reset role;
create temp table mov as select public.registrar_asiento_manual('k1', jsonb_build_object('fecha', '2027-06-16', 'glosa', 'saldo', 'respaldo', 'acta',
  'lineas', '[{"cuenta":"12","debe":1234.5},{"cuenta":"21","haber":1234.5}]'::jsonb)) as r;
set local role authenticated;
select is(pg_temp.apagar('12'), 'no se puede apagar la cuenta 12: tiene saldo de Bs 1.234,50', 'con saldo, dice cuánto');

-- apagar y encender
select is(pg_temp.apagar('15'), 'ok', 'sin uso ni saldo se apaga');
select is((select activa from public.v_cuentas where codigo = '15'), false, 'queda apagada, no borrada');
select matches(pg_temp.agregar('15', 'Nueva'), 'está apagada', 'su código sigue ocupado');
select lives_ok($$select public.cambiar_estado_cuenta(pg_temp.id('15'), true, 'vuelve a usarse')$$, 'se vuelve a encender');
reset role;
select is((select count(*)::int from app.audit_log where registro_id = pg_temp.id('15')::text and motivo = 'ya no se usa'), 1, 'la bitácora guarda el motivo');
select ok((select count(*) >= 4 from app.audit_log where registro_id = pg_temp.id('15')::text), 'alta, nombre, apagado y encendido en la bitácora');
set local role authenticated;

-- una cuenta que ya no está en la regla vigente se puede apagar
select lives_ok($$select public.guardar_cuenta((select id from p), '42', 'Hojas nuevas', 'acreedora', 'ingreso', true, false, 'BOB', null)$$, 'cuenta 42');
select lives_ok($$select public.guardar_regla('HOJA', 'entrada', null, '2027-06-16', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]')$$, 'la regla pasa a la 42');
select is(pg_temp.apagar('41'), 'ok', 'la cuenta de la versión anterior de la regla se apaga');
select is(pg_temp.apagar('42'), 'no se puede apagar la cuenta 42: la usa la regla contable del concepto «Hoja de ruta»', 'la nueva no');

-- operaciones sin asiento: se contabilizan con la regla de su fecha, aunque después haya otra versión
select public.cambiar_estado_cuenta(pg_temp.id('41'), true, 'vuelve');
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
reset role;
select app.registrar_operacion('{"idempotency_key":"p1","sentido":"entrada","caja":"ING","fecha":"2027-06-15","lineas":[{"concepto":"HOJA","importe":90}]}', false);
select app.registrar_operacion('{"idempotency_key":"p2","sentido":"salida","caja":"ING","fecha":"2027-06-16","lineas":[{"concepto":"EGR","importe":20}],"retenciones":[{"cuenta":"22","importe":2,"respaldo":"r"}]}', false);
set local role authenticated;
select is(pg_temp.apagar('41'), 'no se puede apagar la cuenta 41: la usa una operación que espera asiento (concepto «Hoja de ruta»)',
  'la de una versión reemplazada, con una operación de su fecha sin asiento');
select is(pg_temp.apagar('22'), 'no se puede apagar la cuenta 22: la usa una operación que espera asiento (retención)', 'una retención sin asiento');

-- cuenta puente de la apertura
create temp table carga as select '{"fecha":"2027-06-16","puente":"31","filas":[{"fila":1,"tipo":"cuenta","codigo":"12","debe":"10"},{"fila":2,"tipo":"cuenta","codigo":"21","haber":"10"}]}'::jsonb d;
select lives_ok($$select public.registrar_apertura('ap1', (select d from carga), public.revisar_apertura((select d from carga)) ->> 'revision')$$, 'carga de apertura que deja la puente en 0');
select is(pg_temp.apagar('31'), 'no se puede apagar la cuenta 31: la usa la carga de saldos de apertura (es su cuenta puente)', 'la puente no se apaga');
select public.anular_apertura((select id from app.apertura), 'prueba');
select is(pg_temp.apagar('31'), 'ok', 'anulada la carga, sí');

-- «Disponibilidades» no va en un grupo
select matches(pg_temp.err($$select public.agregar_cuenta((select id from p), '161', 'x', 'deudora', 'activo', false, false, 'BOB', ' DISPONIBILIDADES ')$$),
  'un grupo no lleva el rubro «Disponibilidades»', 'un grupo nuevo no lleva ese rubro');
select matches(pg_temp.err($$select public.renombrar_cuenta(pg_temp.id('16'), 'Grupo', 'disponibilidades')$$),
  'un grupo no lleva el rubro «Disponibilidades»', 'ni se le pone después');
select lives_ok($$select public.renombrar_cuenta(pg_temp.id('16'), 'Grupo', 'Otro rubro')$$, 'otro rubro sí');

-- reactivar un concepto cuya cuenta se apagó
select public.guardar_concepto('LIM', 'Limpieza', 'egreso', 'EG', null, false, true);
select public.agregar_cuenta((select id from p), '161', 'Limpieza', 'deudora', 'activo', true, false, 'BOB', null);
select public.guardar_regla('LIM', 'salida', null, '2027-06-16', '[{"lado":"debe","cuenta":"161","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('LIM', 'Limpieza', 'egreso', 'EG', null, false, false);
select is(pg_temp.apagar('161'), 'ok', 'con el concepto inactivo, su cuenta se apaga');
select unalike((select detalle from public.estado_configuracion() where clave = 'conceptos'), '%LIM%', 'inactivo no se avisa');
select public.guardar_concepto('LIM', 'Limpieza', 'egreso', 'EG', null, false, true);
select alike((select detalle from public.estado_configuracion() where clave = 'conceptos'), '%sin asiento: %LIM (cuenta 161)%', 'al reactivarlo, la fila de conceptos lo nombra');

select * from finish();
rollback;
