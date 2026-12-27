begin;
select no_plan();

-- OPE-06: garantías de alquiler. Recibir, devolver y retener una parte, sobre las deudas por pagar.

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create temp table r (k text primary key, j jsonb);
grant all on r to authenticated;
-- 'ok' o el error; guarda la respuesta con el nombre de su clave y cierra los controles diferidos.
create function pg_temp.rpc(p_k text, p_f text, p_datos jsonb) returns text language plpgsql as $$
declare v jsonb;
begin
  execute format('select public.%I($1, $2)', p_f) into v using p_k, p_datos;
  set constraints all immediate; set constraints all deferred;
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.id(p_k text, p_c text) returns uuid language sql as $$ select (j ->> p_c)::uuid from r where k = p_k $$;
create function pg_temp.recibir(p_k text, p_persona text, p_importe numeric, p_que text) returns text language sql as $$
  select pg_temp.rpc(p_k, 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'pagar', 'persona_id', pg_temp.v(p_persona), 'cuenta', '23', 'caja', 'ING', 'importe', p_importe, 'descripcion', p_que)) $$;
create function pg_temp.pagar(p_k text, p_deuda text, p_importe numeric, p_ret jsonb default null) returns text language sql as $$
  select pg_temp.rpc(p_k, 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.id(p_deuda, 'obligacion_id'), 'caja', 'ING', 'importe', p_importe)
    || case when p_ret is null then '{}'::jsonb else jsonb_build_object('retencion', p_ret) end) $$;
-- Líneas del asiento de una operación: «cuenta debe/haber fondo», en orden.
create function pg_temp.lineas(p_op uuid) returns text language sql security definer as $$
  select string_agg(c.codigo || ' ' || l.debe || '/' || l.haber || coalesce(' ' || f.codigo, ''), ', ' order by l.debe desc, c.codigo)
  from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id left join app.centro_costo f on f.id = l.centro_costo_id
  where a.operacion_id = p_op $$;
create function pg_temp.mayor(p text) returns numeric language sql security definer as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p and c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.abiertas() returns numeric language sql as $$
  select coalesce((public.lista_obligaciones('{"tipo":"pagar","cuenta":"23"}') -> 'totales' -> 0 ->> 'saldo')::numeric, 0) $$;
create function pg_temp.caja() returns numeric language sql security definer as $$
  select app.caja_saldo(k.org_id, k.id) from app.caja k where k.codigo = 'ING' and k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.glosa(p_op uuid) returns text language sql security definer as $$ select glosa from app.asiento where operacion_id = p_op $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('22', 'Préstamos por pagar', 'acreedora', 'pasivo', true, false), ('23', 'Garantías recibidas', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Otros ingresos', 'acreedora', 'ingreso', true, false), ('42', 'Ganancia de cambio', 'acreedora', 'ingreso', true, false),
  ('6', 'Gastos', 'deudora', 'gasto', false, false), ('62', 'Pérdida de cambio', 'deudora', 'gasto', true, false),
  ('13', 'Préstamos por cobrar', 'deudora', 'activo', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('BC', 'Bolsa Común', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC']) s;
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_concepto('DEUDAE', 'Préstamo recibido', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE'), public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},
  {"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2026-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},
  {"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
select public.marcar_cuenta_deuda('23', 'pagar'), public.marcar_cuenta_deuda('22', 'pagar'), public.marcar_cuenta_deuda('13', 'cobrar');
insert into ids select 'ana', public.guardar_persona(null, 'P-001', 'Ana Ficticia', '111', 'natural');
insert into ids select 'beto', public.guardar_persona(null, 'P-002', 'Beto Ficticio', '222', 'natural');
grant execute on all functions in schema pg_temp to authenticated;
select pg_temp.como('CON');
set local role authenticated;

-- ============================================================ los tres asientos del CEO
select is(pg_temp.recibir('g1', 'ana', 1000, 'Garantía del departamento 3'), 'ok', 'recibir una garantía de 1.000');
select is(pg_temp.lineas(pg_temp.id('g1', 'operacion_id')), '11 1000.00/0.00, 23 0.00/1000.00', 'Debe caja, Haber garantías: no es un ingreso');
select is(pg_temp.recibir('g2', 'beto', 1000, 'Garantía del local 1'), 'ok', 'otra garantía');
select is(pg_temp.pagar('d2', 'g2', 1000), 'ok', 'devolver todo');
select is(pg_temp.lineas(pg_temp.id('d2', 'operacion_id')), '23 1000.00/0.00, 11 0.00/1000.00', 'Debe garantías, Haber caja');
select is(pg_temp.pagar('d1', 'g1', 800, '{"importe":200,"cuenta":"41","fondo":"BC","motivo":"Vidrio roto de la ventana"}'), 'ok', 'devolver 800 y retener 200 por daños');
select is(pg_temp.lineas(pg_temp.id('d1', 'operacion_id')), '23 1000.00/0.00, 11 0.00/800.00, 41 0.00/200.00 BC', 'un solo asiento: Debe garantías 1.000, Haber caja 800 e ingreso 200 con su fondo');
select matches(pg_temp.glosa(pg_temp.id('d1', 'operacion_id')), 'Garantía del departamento 3\), con retención de Bs 200,00 por vidrio roto de la ventana', 'la glosa dice cuánto y por qué se retuvo');
select is(pg_temp.caja(), 200.00, 'de la caja salió solo lo entregado');
select is(pg_temp.mayor('23') || ' ' || pg_temp.abiertas(), '0.00 0.00', 'el Mayor de garantías y las garantías abiertas quedan en cero');
select is((select x ->> 'estado' from jsonb_array_elements(public.lista_obligaciones('{"tipo":"pagar","cuenta":"23"}') -> 'filas') x where x ->> 'id' = pg_temp.id('g1', 'obligacion_id')::text), 'pagada', 'la garantía queda cerrada');
select is((select (i ->> 'total') || ' ' || (i ->> 'importe') || ' ' || (i ->> 'retenido') || ' ' || (i ->> 'retenido_por') from (select public.imprimir_recibos(array[pg_temp.id('d1', 'operacion_id')]) -> 0 as i) z),
  '800.00 1000.00 200.00 Vidrio roto de la ventana', 'el comprobante trae lo entregado, la garantía y lo retenido');

-- ============================================================ ni de más ni dos veces
select matches(pg_temp.pagar('d3', 'g1', 1), 'supera el saldo', 'no se devuelve dos veces');
select is(pg_temp.recibir('g3', 'ana', 500, 'Garantía del garaje'), 'ok', 'una tercera');
select matches(pg_temp.pagar('d4', 'g3', 500.01), 'supera el saldo', 'ni más de lo recibido');
select matches(pg_temp.pagar('d5', 'g3', 400, '{"importe":100.01,"cuenta":"41","fondo":"BC","motivo":"Daños"}'), 'supera el saldo', 'contando lo retenido');
select is(pg_temp.pagar('d6', 'g3', 300, '{"importe":50,"cuenta":"41","fondo":"BC","motivo":"Llave perdida"}'), 'ok', 'devolver una parte');
select is(pg_temp.mayor('23') || ' ' || pg_temp.abiertas(), '150.00 150.00', 'queda abierta por el resto, igual que el Mayor');
select is(pg_temp.pagar('d6', 'g3', 300, '{"importe":50,"cuenta":"41","fondo":"BC","motivo":"Llave perdida"}'), 'ok', 'repetir el envío');
select is(pg_temp.mayor('23'), 150.00, 'no paga otra vez');

-- ============================================================ qué se rechaza al retener
select matches(pg_temp.pagar('e1', 'g3', 10, '{"importe":10,"cuenta":"41","motivo":"Daños"}'), 'exige fondo', 'un ingreso exige fondo');
select matches(pg_temp.pagar('e2', 'g3', 10, '{"importe":10,"cuenta":"41","fondo":"BC"}'), 'motivo de la retención', 'el motivo es obligatorio');
select matches(pg_temp.pagar('e3', 'g3', 10, '{"importe":0,"cuenta":"41","fondo":"BC","motivo":"Daños"}'), 'mayor que cero', 'el importe también');
select matches(pg_temp.pagar('e4', 'g3', 10, '{"importe":10,"cuenta":"11","motivo":"Daños"}'), 'es de cajas y bancos', 'no se retiene contra una caja');
select matches(pg_temp.pagar('e5', 'g3', 10, '{"importe":10,"cuenta":"22","motivo":"Daños"}'), 'lleva el saldo por deuda', 'ni contra otra cuenta de deudas');
select matches(pg_temp.pagar('e8', 'g3', 10, '{"importe":10,"cuenta":"62","fondo":"BC","motivo":"Daños"}'), 'cuenta de ingreso', 'ni contra un gasto');
select matches(pg_temp.pagar('e9', 'g3', 10, '{"importe":10,"cuenta":"41","fondo":"BC","motivo":"..."}'), 'Escribe el motivo', 'un motivo sin palabras no sirve');
select matches(pg_temp.pagar('e6', 'g3', 10, '{"importe":10,"cuenta":"41","fondo":"BC","motivo":"Daños","otra":1}'), '^P0001', 'ni con datos de más');
select is(pg_temp.rpc('c1', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.v('beto'), 'cuenta', '13', 'caja', 'ING', 'importe', 20, 'descripcion', 'Préstamo')), 'ok', 'una deuda por cobrar');
select matches(pg_temp.pagar('e7', 'c1', 10, '{"importe":10,"cuenta":"41","fondo":"BC","motivo":"Daños"}'), 'solo se retiene al pagar', 'al cobrar no se retiene');
select is(pg_temp.mayor('23'), 150.00, 'nada de eso movió la garantía');

-- ============================================================ anular la devolución
select is((select jsonb_array_length(public.anular_recibos(array[pg_temp.id('d1', 'operacion_id')], 'Se devolvió a otra persona'))), 1, 'anular la devolución con retención');
select is(pg_temp.mayor('23') || ' ' || pg_temp.abiertas(), '1150.00 1150.00', 'la garantía vuelve a estar abierta entera');
select is(pg_temp.mayor('41'), 50.00, 'y el ingreso retenido se deshace');
select is(pg_temp.pagar('d7', 'g1', 1000), 'ok', 'se puede devolver de nuevo');

-- ============================================================ pagar desde el banco general
reset role;
select pg_temp.como('ADM');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, c, 'Banco ' || c, 'deudora', 'activo', true, false, 'BOB' from app.plan_cuentas p, unnest(array['14', '15']) c where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_cuenta_bancaria('BCO', 'Banco Uno', 'Banco Ficticio', '100-1', 'BOB', '14'), public.guardar_cuenta_bancaria('BAH', 'Banco de ahorros', 'Banco Ficticio', '100-2', 'BOB', '15', 'ahorro');
select public.configurar_serie('TR', 'TR', 0);
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{CON}');
select public.guardar_regla('TRASP', 'salida', null, '2026-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"}]');
create function pg_temp.del_banco(p_k text, p_deuda text, p_importe numeric, p_mas jsonb default '{"respaldo":"Cheque 77"}') returns text language sql as $$
  select pg_temp.rpc(p_k, 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.id(p_deuda, 'obligacion_id'), 'caja', 'BCO', 'importe', p_importe) || p_mas) $$;
create function pg_temp.banco() returns numeric language sql security definer as $$
  select app.caja_saldo(k.org_id, k.id) from app.caja k where k.codigo = 'BCO' and k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.extracto(p_n text) returns boolean language sql as $$
  select (public.cargar_extracto((select id from public.v_cajas_catalogo where codigo = 'BCO'), p_n, jsonb_build_array(jsonb_build_object('fecha', '2027-06-16', 'descripcion', 'Cargo', 'numero_operacion', p_n, 'importe', -100, 'saldo', null)), true, md5(p_n)) ->> 'aplicado')::boolean $$;
create function pg_temp.probar_motor() returns text language plpgsql as $$
begin
  perform app.registrar_operacion('{"idempotency_key":"pago:falso","sentido":"entrada","caja":"BCO","lineas":[{"concepto":"DEUDAE","importe":5}]}'::jsonb || jsonb_build_object('persona_id', pg_temp.v('ana')));
  return 'ok';
exception when others then return sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to authenticated;
select pg_temp.como('CON');
set local role authenticated;
select is(pg_temp.recibir('g9', 'beto', 400, 'Garantía del local 9'), 'ok', 'una garantía para devolver con cheque');
select public.registrar_traspaso('t9', '{"origen":"ING","destino":"BCO","importe":300,"referencia":"Boleta 9","glosa":"Depósito"}');
select matches(pg_temp.del_banco('b1', 'g9', 100, '{}'), 'número del cheque', 'sin respaldo no sale del banco');
select matches(pg_temp.del_banco('b1', 'g9', 100, '{"respaldo":"cheque"}'), 'número del cheque', 'ni con un respaldo sin número');
select matches(pg_temp.del_banco('b1', 'g9', 100, '{"caja":"BAH","respaldo":"Cheque 1"}'), 'no paga deudas', 'el banco de ahorros no paga deudas');
select matches(pg_temp.del_banco('b1', 'g9', 350), 'saldo insuficiente', 'ni más de lo que hay en el banco');
select matches(pg_temp.del_banco('b1', 'c1', 10), 'las deudas se cobran con una caja general', 'cobrar no entra directo al banco');
select is(pg_temp.del_banco('b1', 'g9', 200, '{"respaldo":"Cheque 77","retencion":{"importe":50,"cuenta":"41","fondo":"BC","motivo":"Vidrio roto"}}'), 'ok', 'devolver 200 con cheque y retener 50');
select is(pg_temp.lineas(pg_temp.id('b1', 'operacion_id')), '23 250.00/0.00, 14 0.00/200.00, 41 0.00/50.00 BC', 'el asiento acredita la cuenta del banco');
select is(pg_temp.banco(), 100.00, 'del banco sale lo entregado');
select matches(pg_temp.glosa(pg_temp.id('b1', 'operacion_id')), 'respaldo Cheque 77', 'la glosa lleva el número del cheque');
select is((select referencia || ' ' || total from public.v_banco_movimientos where operacion_id = pg_temp.id('b1', 'operacion_id')), 'Cheque 77 200.00', 'sale en los movimientos del banco');
select is(pg_temp.del_banco('b1', 'g9', 200, '{"respaldo":"Cheque 77","retencion":{"importe":50,"cuenta":"41","fondo":"BC","motivo":"Vidrio roto"}}'), 'ok', 'repetir el envío');
select is(pg_temp.banco(), 100.00, 'no paga dos veces');
select matches(pg_temp.del_banco('b1', 'g9', 200, '{"respaldo":"Cheque 78","retencion":{"importe":50,"cuenta":"41","fondo":"BC","motivo":"Vidrio roto"}}'), 'ya se usó con otros datos', 'la misma clave con otro cheque se rechaza');
select is((select jsonb_array_length(public.anular_recibos(array[pg_temp.id('b1', 'operacion_id')], 'Cheque devuelto'))), 1, 'anular el pago');
select is(pg_temp.banco(), 300.00, 'el dinero vuelve al banco');
-- La conciliación compara el número del cheque con el del extracto.
select is(pg_temp.del_banco('b2', 'g9', 100, '{"respaldo":"Cheque 81"}'), 'ok', 'un cheque de 100');
select is(pg_temp.extracto('99'), true, 'el banco carga otros 100 con otro número');
select is(public.relacionar_banco_auto((select id from public.v_cajas_catalogo where codigo = 'BCO'), '2027-06-16'), 1, 'solo se relaciona el pago anulado con su anulación');
select is(pg_temp.extracto('0081'), true, 'llega el cheque');
select is(public.relacionar_banco_auto((select id from public.v_cajas_catalogo where codigo = 'BCO'), '2027-06-16'), 1, 'y se junta por su número');
select pg_temp.como('ADM');
select matches(pg_temp.del_banco('b3', 'g9', 10), '^42501', 'Administración no paga desde el banco');
select pg_temp.como('CON');
reset role;
select matches(pg_temp.probar_motor(), 'Una cuenta de banco se mueve', 'la clave de un pago no sirve para hacer entrar dinero al banco');
set local role authenticated;

-- ============================================================ quién
select pg_temp.como('AUX');
select matches(pg_temp.pagar('x1', 'g3', 10, '{"importe":10,"cuenta":"41","fondo":"BC","motivo":"Daños"}'), '^42501', 'la auxiliar no devuelve garantías');

select * from finish();
rollback;
