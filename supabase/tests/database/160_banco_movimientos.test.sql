begin;
select no_plan();

-- BAN-06 y OPE-05: egresos por cheque o transferencia, comisiones e intereses del banco. El «hoy» se fija: miércoles 16-jun-2027.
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
-- Movimiento del banco y egreso: devuelven 'ok' o el error, y guardan el id con el nombre de su clave.
create function pg_temp.mov(p_k text, p_concepto text, p_importe numeric, p_mas jsonb default '{}', p_banco text default 'BCO') returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_movimiento_banco(p_k, jsonb_build_object('banco', p_banco, 'concepto', p_concepto, 'importe', p_importe, 'referencia', 'Extracto junio', 'fondo', 'F1') || p_mas);
  insert into ids values (p_k, (v ->> 'operacion_id')::uuid) on conflict (k) do nothing;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.eg(p_k text, p_caja text, p_importe numeric, p_respaldo text default 'Cheque 000123', p_concepto text default 'LIMP') returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_egreso(p_k, jsonb_build_object('caja', p_caja, 'concepto', p_concepto, 'importe', p_importe, 'fondo', null, 'beneficiario', 'Empresa de limpieza ' || p_k,
    'glosa', 'Limpieza de la sede', 'respaldo', p_respaldo));
  insert into ids values (p_k, (v ->> 'operacion_id')::uuid) on conflict (k) do nothing;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.saldo(p text) returns numeric language sql as $$ select saldo_final from public.caja_diaria() where codigo = p $$;
-- Saldo contable de la cuenta de una caja: el Mayor debe decir lo mismo que la caja.
create function pg_temp.mayor(p text) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.caja k on k.org_id = c.org_id and k.cuenta_codigo = c.codigo
  where k.codigo = p and k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.glosa(p text) returns text language sql security definer as $$ select glosa from app.asiento where operacion_id = pg_temp.v(p) $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'), ('11', 'Caja', 'deudora', 'activo', true, 'BOB'), ('12', 'Banco general', 'deudora', 'activo', true, 'BOB'),
  ('13', 'Banco de ahorros', 'deudora', 'activo', true, 'BOB'), ('14', 'Banco en dólares', 'deudora', 'activo', true, 'USD'), ('15', 'Caja de ahorro', 'deudora', 'activo', true, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB'), ('21', 'Depósitos por identificar', 'acreedora', 'pasivo', true, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'), ('41', 'Aportes', 'acreedora', 'ingreso', true, 'BOB'), ('42', 'Intereses bancarios', 'acreedora', 'ingreso', true, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, 'BOB'), ('51', 'Limpieza', 'deudora', 'gasto', true, 'BOB'), ('52', 'Comisiones bancarias', 'deudora', 'gasto', true, 'BOB')) v (codigo, nombre, nat, clase, imp, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('F1', 'Fondo Uno', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC', 'TR', 'AP']) s;
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '15');
select public.guardar_cuenta_bancaria('BCO', 'Banco Uno', 'Banco Ficticio', '100-1', 'BOB', '12');
select public.guardar_cuenta_bancaria('BAH', 'Banco de ahorros', 'Banco Ficticio', '100-2', 'BOB', '13', 'ahorro');
select public.guardar_cuenta_bancaria('BUS', 'Banco en dólares', 'Banco Ficticio', '100-3', 'USD', '14');
select public.guardar_concepto('APORTE', 'Aporte', 'ingreso_libre', 'RC', null, false, true, true, '{CON}');
select public.guardar_concepto('SOCIO', 'Aporte de socio', 'ingreso_libre', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('SINID', 'Depósito por identificar', 'pasivo_tercero', 'RC', null, false, true, true, '{CON}');
select public.guardar_concepto('LIMP', 'Limpieza', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select public.guardar_concepto('COMIS', 'Comisión bancaria', 'egreso', 'EG', null, false, true, true, '{CON}');
select public.guardar_concepto('INTER', 'Interés bancario', 'ingreso_libre', 'RC', null, false, true, true, '{CON}');
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla(c, 'entrada', null, '2026-01-01', format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total"}]', h)::jsonb)
from (values ('APORTE', '41'), ('SOCIO', '41'), ('SINID', '21'), ('INTER', '42')) x (c, h);
select public.guardar_regla(c, 'salida', null, '2026-01-01', format('[{"lado":"debe","cuenta":"%s","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]', d)::jsonb)
from (values ('LIMP', '51')) x (c, d);
select public.guardar_regla('TRASP', 'salida', null, '2026-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"51","importe":"diferencia_cambio"}]');

-- ============================================================ usos del concepto
select matches(pg_temp.err($$select public.fijar_uso_concepto('banco_comision', 'APORTE')$$), '^(P0001|23514)', 'la comisión exige un egreso');
select matches(pg_temp.err($$select public.fijar_uso_concepto('banco_interes', 'COMIS')$$), '^(P0001|23514)', 'el interés exige un ingreso');
select matches(pg_temp.err($$select public.fijar_uso_concepto('banco_otro', 'COMIS')$$), '^P0001: uso inválido', 'no hay otros usos de banco');
select is(pg_temp.err($$select public.fijar_uso_concepto('banco_comision', 'COMIS')$$), 'ok', 'comisión del banco');
select is(pg_temp.err($$select public.fijar_uso_concepto('banco_interes', 'INTER')$$), 'ok', 'interés del banco');

select pg_temp.como('CON');
set local role authenticated;
select public.registrar_ingreso('i1', '{"concepto":"APORTE","importe":5000,"fondo":null,"pagador":"Aporte inicial"}');
select public.registrar_traspaso('t1', '{"origen":"ING","destino":"BCO","importe":1000,"referencia":"Boleta 1","glosa":"Depósito"}');
select is(pg_temp.saldo('BCO'), 1000.00, 'el banco parte con 1.000');

-- ============================================================ egreso por banco
select is(pg_temp.eg('e1', 'BCO', 300), 'ok', 'egreso con cheque desde el banco general');
select is(pg_temp.saldo('BCO'), 700.00, 'sale del banco');
select is(pg_temp.saldo('ING'), 4000.00, 'la caja no cambia');
select is(pg_temp.mayor('BCO'), 700.00, 'el Mayor del banco dice lo mismo');
select matches(pg_temp.glosa('e1'), 'respaldo Cheque 000123', 'la glosa cita el cheque');
select matches(pg_temp.eg('e2', 'BCO', 50, 'sin respaldo'), 'número del cheque o de la transferencia', 'sin número de cheque se rechaza');
select matches(pg_temp.eg('e3', 'BCO', 700.01), 'saldo insuficiente', 'el banco no queda en negativo');
select matches(pg_temp.eg('e4', 'BAH', 10), 'dinero de los socios', 'el banco de ahorros no paga egresos');
select matches(pg_temp.eg('e5', 'AHO', 10), '^P0001: los egresos salen de una caja de ingresos', 'la caja de ahorro tampoco');
select matches(pg_temp.eg('e6', 'BCO', 10, 'Cheque 5', 'COMIS'), 'se registra en Movimientos del banco', 'la comisión tiene su propio registro');
select matches(pg_temp.eg('e7', 'BUS', 10), '^P0001', 'un banco en dólares no paga egresos');
select is(pg_temp.eg('e8', 'ING', 20, 'sin respaldo'), 'ok', 'desde la caja sigue igual, también sin respaldo');
reset role;
select pg_temp.como('ADM');
set local role authenticated;
select matches(pg_temp.eg('e9', 'BCO', 10), '^P0001: Los egresos por banco los registra Contabilidad', 'ADM no paga por banco');
select is(pg_temp.eg('e10', 'ING', 10), 'ok', 'y sí por caja');

-- ============================================================ comisión e interés
select matches(pg_temp.mov('x1', 'COMIS', 15), '^42501', 'ADM no registra movimientos del banco');
reset role;
select pg_temp.como('CON');
set local role authenticated;
select matches(pg_temp.mov('m0', 'COMIS', 15), 'No se pudo contabilizar', 'sin cuenta contable no se registra a medias');
select is(pg_temp.saldo('BCO'), 700.00, 'y el saldo no se movió');
reset role;
select pg_temp.como('ADM');
select public.guardar_regla('COMIS', 'salida', null, '2026-01-01', '[{"lado":"debe","cuenta":"52","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select pg_temp.como('CON');
set local role authenticated;
select is(pg_temp.mov('m1', 'COMIS', 15), 'ok', 'comisión de Bs 15');
select is(pg_temp.saldo('BCO'), 685.00, 'baja el banco');
select is(pg_temp.mov('m1', 'COMIS', 15), 'ok', 'repetir la clave no duplica');
select is(pg_temp.saldo('BCO'), 685.00, 'mismo saldo');
select matches(pg_temp.mov('m1', 'COMIS', 16), 'ya se usó con otros datos', 'la misma clave con otro importe se rechaza');
select matches(pg_temp.mov('m2', 'COMIS', 15), 'ya está registrado con el comprobante EG-2027-', 'el mismo cargo desde otra pestaña se rechaza');
select is(pg_temp.mov('m3', 'COMIS', 15, '{"referencia":"Extracto junio, línea 9"}'), 'ok', 'otro cargo igual entra con otra referencia');
select is(pg_temp.mov('m4', 'INTER', 0.05), 'ok', 'interés de cinco centavos');
select is(pg_temp.saldo('BCO'), 670.05, 'sube el banco');
select is(pg_temp.mayor('BCO'), 670.05, 'y el Mayor también');
select matches(pg_temp.glosa('m1'), '^Por concepto de comisión bancaria, según comprobante EG-2027-\d{6}, respaldo Extracto junio\.$', 'glosa de la comisión');
select matches(pg_temp.glosa('m4'), '^Por concepto de interés bancario, según recibo RC-2027-', 'glosa del interés');
select matches(pg_temp.mov('m5', 'COMIS', 670.06), 'saldo insuficiente', 'la comisión no deja el banco en negativo');
select matches(pg_temp.mov('m6', 'COMIS', 0), 'El importe va de', 'importe cero');
select matches(pg_temp.mov('m7', 'COMIS', 5, '{"referencia":" "}'), '^P0001', 'la referencia es obligatoria');
select matches(pg_temp.mov('m8', 'COMIS', 5, '{"caja":"ING"}'), '^P0001', 'una clave desconocida se rechaza');
select matches(pg_temp.mov('m9', 'COMIS', 5, '{}', 'ING'), 'es una caja', 'una caja no es un banco');
select matches(pg_temp.mov('m10', 'COMIS', 5, '{}', 'NADA'), '^P0002', 'banco inexistente');
select matches(pg_temp.mov('m11', 'COMIS', 5, '{}', 'BUS'), 'en bolivianos', 'banco en dólares');
select matches(pg_temp.mov('m12', 'LIMP', 5), 'se registra en Egresos', 'un pago va por Egresos');
select matches(pg_temp.err($$select public.registrar_ingreso('i2', '{"concepto":"INTER","importe":5,"fondo":null,"pagador":"Banco"}')$$), '^P0001', 'el interés no entra por caja');

-- ============================================================ otros abonos, solo en el banco general
select matches(pg_temp.mov('a1', 'APORTE', 100), 'quién hizo el depósito', 'un abono ajeno exige depositante');
select is(pg_temp.mov('a2', 'SINID', 100, '{"depositante":"Sin identificar"}'), 'ok', 'depósito por identificar');
select matches(pg_temp.mov('a3', 'SOCIO', 100, '{"depositante":"X"}'), 'se cobra en ventanilla', 'lo que exige socio no entra por aquí');
select matches(pg_temp.mov('a4', 'APORTE', 100, '{"depositante":"X"}', 'BAH'), 'dinero de los socios', 'el banco de ahorros no recibe otros abonos');
select is(pg_temp.mov('a5', 'INTER', 8, '{}', 'BAH'), 'ok', 'su interés sí');
select is(pg_temp.mov('a6', 'COMIS', 3, '{}', 'BAH'), 'ok', 'y su comisión');
select is(pg_temp.mayor('BAH'), pg_temp.saldo('BAH'), 'el Mayor del banco de ahorros coincide');

-- ============================================================ fecha del extracto y cierre del día
reset role;
insert into app.precierre (org_id, fecha, clave) values ('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-15', 'pre-1');
set local role authenticated;
select matches(pg_temp.mov('f0', 'COMIS', 2, '{"fecha":"2027-06-10"}'), 'saldo insuficiente', 'ese día el banco no tenía dinero');
select is(pg_temp.mov('f1', 'INTER', 2, '{"fecha":"2027-06-10"}'), 'ok', 'entra con la fecha del extracto aunque ese día ya se cerró');
select is((select fecha from public.v_banco_movimientos where operacion_id = pg_temp.v('f1')), '2027-06-10'::date, 'con esa fecha');
select matches(pg_temp.mov('f2', 'COMIS', 2, '{"fecha":"2027-06-17"}'), 'futura', 'una fecha futura no');
select matches(pg_temp.mov('f3', 'COMIS', 2, '{"fecha":"2028-01-05"}'), '^P0', 'ni una sin gestión abierta');
reset role;
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"ing:1","sentido":"entrada","caja":"ING","fecha":"2027-06-10","lineas":[{"concepto":"APORTE","importe":5}]}')$$), 'precierre|cerrado', 'el efectivo sigue protegido');
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"ingreso:1","sentido":"entrada","caja":"BCO","lineas":[{"concepto":"APORTE","importe":5}]}')$$), '^P0001: Una cuenta de banco se mueve con', 'otra vía no mueve el banco');

-- La corrección va en la fecha del movimiento: el día cerrado no la frena y el saldo de esa fecha queda bien.
set local role authenticated;
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.v('f1'), 'Importe equivocado')), 'ok', 'un movimiento de un día cerrado se anula');
reset role;
select is((select fecha from app.operacion where revierte_a = pg_temp.v('f1')), '2027-06-10'::date, 'con la fecha del movimiento');
set local role authenticated;
select is(pg_temp.mov('f4', 'INTER', 2, '{"fecha":"2027-06-10"}'), 'ok', 'y se registra de nuevo, ya corregido');
-- Un movimiento posterior depende de este: se corrige en otro orden, y el mensaje lo dice.
select is(pg_temp.mov('n1', 'INTER', 7, '{"fecha":"2027-06-05"}', 'BAH') || pg_temp.mov('n2', 'COMIS', 7, '{"fecha":"2027-06-06"}', 'BAH'), 'okok', 'un interés y una comisión que lo gasta');
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.v('n1'), 'Importe equivocado')),
  'P0001: Sin este movimiento, la cuenta queda en negativo el 06/06/2027. Registra primero el movimiento correcto o el que falta, y después anula este.', 'anular el interés solo deja en negativo el día de la comisión');
select is(pg_temp.err(format('select public.anular_recibos(array[%L, %L]::uuid[], %L)', pg_temp.v('n1'), pg_temp.v('n2'), 'Importe equivocado')), 'ok', 'los dos juntos sí');
reset role;
alter table app.precierre disable trigger user;
delete from app.precierre where clave = 'pre-1';
alter table app.precierre enable trigger user;

-- Lo que mueve solo el banco no abre un día por cerrar.
select is(app.fechas_precierre('aaaaaaaa-0000-0000-0000-000000000001'), array['2027-06-16']::date[], 'el 10 de junio solo se movió el banco: no hay que cerrarlo');

-- Con el periodo de la fecha cerrado, la anulación va con fecha de hoy.
set local role authenticated;
select is(pg_temp.mov('p1', 'INTER', 4, '{"fecha":"2027-05-20"}'), 'ok', 'interés de mayo, con mayo abierto');
reset role;
alter table app.periodo disable trigger user;
update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and '2027-05-20' between fecha_inicio and fecha_fin;
alter table app.periodo enable trigger user;
set local role authenticated;
select matches(pg_temp.mov('p2', 'INTER', 4, '{"fecha":"2027-05-21"}'), 'cerrado', 'en un mes cerrado no entra nada');
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.v('p1'), 'No era de aquí')), 'ok', 'anular lo de un mes cerrado');
reset role;
select is((select fecha from app.operacion where revierte_a = pg_temp.v('p1')), '2027-06-16'::date, 'va con fecha de hoy');

-- ============================================================ fondo, reportes y saldo de apertura
set local role authenticated;
select matches(pg_temp.mov('g1', 'INTER', 1, '{"fondo":null,"referencia":"g"}'), 'Elige el fondo', 'sin fondo en el concepto, hay que elegirlo');
select matches(pg_temp.mov('g2', 'INTER', 1, '{"fondo":"NADA","referencia":"g"}'), 'fondo no encontrado', 'un fondo que no existe se rechaza');
reset role;
select is((select f.codigo from app.operacion_linea l join app.centro_costo f on f.id = l.centro_costo_id where l.operacion_id = pg_temp.v('a2')), 'F1', 'el depósito queda en el fondo elegido');
set local role authenticated;
select is((public.reporte_ingresos('2027-06-01', '2027-06-16', 'BCO') -> 'total' ->> 'bs')::numeric, 98.05, 'los reportes de ingresos suman lo del banco: 100 + 2 + 0,05, menos los 4 de mayo anulados hoy');
select is((public.reporte_ingresos('2027-06-01', '2027-06-16') -> 'total' ->> 'bs')::numeric, 5106.05, 'junto con la caja (5.000) y el banco de ahorros (8)');
reset role;
insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, origen, idempotency_key)
select k.org_id, '2027-06-14', 'entrada', k.id, 'BOB', 50, 'AP', 1, 'apertura', 'apertura:fixture' from app.caja k where k.codigo = 'BAH' and k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
set local role authenticated;
select matches(pg_temp.mov('s1', 'INTER', 3, '{"fecha":"2027-06-13"}', 'BAH'), 'anterior al saldo de apertura', 'lo anterior a la apertura ya está en su saldo');
select is(pg_temp.mov('s2', 'INTER', 3, '{"fecha":"2027-06-14","referencia":"s2"}', 'BAH'), 'ok', 'desde su fecha, sí');
reset role;
select pg_temp.como('ADM');
select public.guardar_concepto('SINCTA', 'Gasto sin cuenta', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select pg_temp.como('CON');
set local role authenticated;
select matches(pg_temp.eg('z1', 'BCO', 10, 'Cheque 9', 'SINCTA'), 'No se pudo contabilizar', 'un egreso por banco no queda sin asiento');
reset role;

-- ============================================================ anulación, impresión y lectura
set local role authenticated;
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.v('e1'), 'Cheque devuelto')), 'ok', 'anular un egreso por banco');
select is(pg_temp.saldo('BCO'), 1072.05, 'devuelve el importe al banco');
select is(pg_temp.mayor('BCO'), pg_temp.saldo('BCO'), 'y el Mayor coincide');
select is((select public.imprimir_recibos(array[pg_temp.v('e8')]) -> 0 ->> 'caja_nombre'), 'Caja principal', 'el comprobante dice la caja');
select is((select public.imprimir_recibos(array[pg_temp.v('a5')]) -> 0 ->> 'pagador'), 'Banco Ficticio', 'el recibo del interés se imprime a nombre del banco');
reset role;
select pg_temp.como('FIS');
set local role authenticated;
select is((select count(*)::int from public.v_banco_movimientos), 13, 'fiscalización lee: e1, m1, m3, m4, a2, a5, a6, f1, f4, n1, n2, p1 y s2');
reset role;
select pg_temp.como('AUX');
set local role authenticated;
select is((select count(*)::int from public.v_banco_movimientos), 0, 'la auxiliar no');
reset role;
select pg_temp.como('CON-B');
set local role authenticated;
select is((select count(*)::int from public.v_banco_movimientos), 0, 'otra organización tampoco');

-- Con el día de hoy cerrado, lo del banco se sigue corrigiendo y lo de la caja no: la ventana «Anular» y la base coinciden.
reset role;
insert into app.precierre (org_id, fecha, clave) values ('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-16', 'pre-2');
select pg_temp.como('CON');
set local role authenticated;
select is((select anulable from public.recibos_anulables(pg_temp.v('f4'))), true, 'la ventana deja anular el movimiento del banco');
select matches((select motivo_no from public.recibos_anulables(pg_temp.v('e8'))), 'precierre|cerrado', 'y no un egreso de la caja');
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.v('f4'), 'Importe equivocado')), 'ok', 'y la base lo anula');
reset role;

select * from finish();
rollback;
