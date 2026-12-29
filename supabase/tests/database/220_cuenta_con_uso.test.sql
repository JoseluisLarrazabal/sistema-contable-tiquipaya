-- «Plan de cuentas», parte 3: la cuenta nace con su uso en una sola llamada, o no nace; y después se cobra o se paga de verdad con ella.
-- El «hoy» se fija: miércoles 16-jun-2027.
begin;
select plan(51);
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

create temp table quien (k text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('VEN', 'a0000000-0000-0000-0000-00000000000e'), ('B', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(k) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when k = 'B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, case k when 'B' then 'ADM' else k end::app.rol from quien;
grant select on quien to authenticated;
create temp table ids (k text primary key, v text);
grant all on ids to authenticated;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where k = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
declare v_hint text;
begin
  execute p;
  return 'ok';
exception when others then
  get stacked diagnostics v_hint = pg_exception_hint;
  return sqlstate || coalesce(' ' || nullif(v_hint, ''), '') || ': ' || sqlerrm;
end $$;
create function pg_temp.flush() returns void language plpgsql as $$ begin set constraints all immediate; set constraints all deferred; end $$;
-- Agregar una cuenta con su uso, con los datos que la pantalla deduce del código.
create function pg_temp.sql(p_codigo text, p_nombre text, p_uso jsonb, p_moneda text default 'BOB', p_plan text default 'v0', p_aux boolean default false) returns text language sql as $$
  select format('select public.agregar_cuenta_con_uso(%L, %L, %L, %L, %L, %L, %L, null, %L)',
    (select v from ids where k = p_plan), p_codigo, p_nombre,
    case when p_codigo like '124%' or left(p_codigo, 1) in ('2', '3', '4') then 'acreedora' else 'deudora' end,
    case left(p_codigo, 1) when '1' then 'activo' when '2' then 'pasivo' when '4' then 'ingreso' else 'gasto' end, p_aux, p_moneda, p_uso) $$;
create function pg_temp.crear(p_codigo text, p_nombre text, p_uso jsonb, p_moneda text default 'BOB') returns jsonb language plpgsql as $$
declare v jsonb;
begin execute pg_temp.sql(p_codigo, p_nombre, p_uso, p_moneda) into v; return v; end $$;
-- El asiento de una operación: «cuenta debe haber».
create function pg_temp.asiento(p_clave text) returns text language sql security definer as $$
  select string_agg(concat_ws(' ', c.codigo, l.debe::text, l.haber::text), ', ' order by l.debe desc, l.haber desc, c.codigo)
  from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.operacion o on o.id = a.operacion_id
  join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where o.idempotency_key = p_clave $$;
-- Todo lo que un alta con uso puede escribir.
create function pg_temp.huella() returns text language sql security definer as $$
  select concat_ws(' ', (select count(*) from app.cuenta), (select count(*) from app.caja), (select count(*) from app.caja_usuario),
    (select count(*) from app.concepto), (select count(*) from app.regla_contable), (select count(*) from app.tarifa),
    (select count(*) from app.cuenta_deuda), (select count(*) from app.activo_categoria)) $$;
-- Lo mismo con el cobro del delegado encendido: cuántas asignaciones conserva y cuántas cajas quedan del delegado. Todo se deshace.
create function pg_temp.con_delegado(p_interruptor text, p_sql text) returns text language plpgsql as $$
declare v jsonb; v_ven int;
begin
  execute format('update app.org set %I = true where id = %L', p_interruptor, 'aaaaaaaa-0000-0000-0000-000000000001');
  execute p_sql into v;
  select count(*) into v_ven from app.caja_usuario where user_id = (select id from quien where k = 'VEN');
  raise exception '% %', v ->> 'conservan', v_ven using errcode = 'ZZ001';
exception when sqlstate 'ZZ001' then
  return sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) select 'aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', id from quien where k = 'ADM';
insert into ids select 'v0', id::text from app.plan_cuentas where codigo = 'v0';
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select 'aaaaaaaa-0000-0000-0000-000000000001', (select v from ids where k = 'v0')::uuid, v.codigo, v.nombre,
  (case when v.codigo like '124%' or left(v.codigo, 1) in ('2', '3', '4') then 'acreedora' else 'deudora' end)::app.naturaleza_cuenta,
  (case left(v.codigo, 1) when '1' then 'activo' when '2' then 'pasivo' when '4' then 'ingreso' else 'gasto' end)::app.clase_cuenta,
  length(v.codigo) = 7, false, 'BOB', v.rubro
from (values ('1', 'Activo', null), ('11', 'Corriente', null), ('111', 'Disponible', null), ('11101', 'Cajas', null), ('1110101', 'Caja general', 'Disponibilidades'),
  ('11103', 'Bancos', null), ('112', 'Derechos', null), ('11201', 'Por cobrar', null), ('12', 'No corriente', null), ('123', 'Bienes de uso', null),
  ('12301', 'Terrenos', null), ('12303', 'Obras', null), ('12308', 'Otros bienes', null), ('124', 'Depreciación', null), ('12401', 'Acumuladas', null),
  ('1240101', 'Acumulada vieja', 'Depreciación acumulada'), ('2', 'Pasivo', null), ('21', 'Pasivo corriente', null), ('211', 'Proveedores', null), ('21101', 'Por pagar', null),
  ('4', 'Ingresos', null), ('41', 'Operativos', null), ('412', 'Aportes', null), ('41201', 'Cuotas', null), ('6', 'Gastos', null), ('62', 'Otros gastos', null),
  ('621', 'Depreciaciones', null), ('62101', 'Depreciación', null), ('6210101', 'Depreciación vieja', 'Gastos de depreciación')) v (codigo, nombre, rubro)
order by length(v.codigo), v.codigo;
select public.configurar_serie(s, s, 0) from unnest(array['IN', 'EG', 'RC', 'TR']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '1110101');
select public.guardar_centro_costo('F1', 'Fondo uno', '2027-01-01');
select public.guardar_centro_costo('F2', 'Fondo dos', '2027-01-01');

set local role authenticated;

-- ============================================================ quién y con qué permiso
select pg_temp.como('AUX');
select matches(pg_temp.err(pg_temp.sql('6210102', 'Gasto', '{"tipo":"gasto","fondo":"F1"}')), '^42501', 'la auxiliar no agrega cuentas');
select pg_temp.como('CON');
insert into ids values ('antes', pg_temp.huella());
select matches(pg_temp.err(pg_temp.sql('6210102', 'Gasto', '{"tipo":"gasto","fondo":"F1"}')), '^P0001 clave_plan', 'sin la contraseña del plan no se agrega');
reset role;
select public.otorgar_permiso_plan(id) from quien where k in ('ADM', 'CON');
set local role authenticated;
select pg_temp.como('B');
select matches(pg_temp.err(pg_temp.sql('6210102', 'Gasto', '{"tipo":"gasto","fondo":"F1"}')), '^P0002', 'otra organización no toca este plan');
select pg_temp.como('CON');

-- ============================================================ lo que no queda a medias
select matches(pg_temp.err(format('select public.agregar_cuenta_con_uso(%L, %L, %L, %L, %L, false, %L, null, %L)', (select v from ids where k = 'v0'),
  '4120101', 'Al revés', 'deudora', 'ingreso', 'BOB', '{"tipo":"ingreso","cobro":"libre","fondo":"F1","roles":["CON"]}')), '^P0001: para cobrar o pagar con ella, la cuenta es de ingreso, acreedora', 'un ingreso es acreedor');
select matches(pg_temp.err(format('select public.agregar_cuenta_con_uso(%L, %L, %L, %L, %L, false, %L, null, %L)', (select v from ids where k = 'v0'),
  '6210102', 'Al revés', 'acreedora', 'gasto', 'BOB', '{"tipo":"gasto","fondo":"F1"}')), '^P0001: para cobrar o pagar con ella, la cuenta es de gasto, deudora', 'y un gasto, deudor');
select matches(pg_temp.err(pg_temp.sql('1230801', 'Con persona', '{"tipo":"activo","acumulada":{"codigo":"1240102","nombre":"A"},"gasto":{"codigo":"6210101"}}', p_aux => true)),
  '^P0001: un bien que se deprecia no lleva subcuenta por persona', 'un activo con subcuenta por persona se rechaza antes');
select matches(pg_temp.err(pg_temp.sql('1110102', 'Caja nueva', format('{"tipo":"caja","caja":"ingresos","usuarios":[{"id":"%s"}]}', (select id from quien where k = 'B'))::jsonb)),
  '^P0001: Solo se asigna una caja a un usuario activo', 'un usuario ajeno corta el alta de la caja al final');
select matches(pg_temp.err(pg_temp.sql('1110102', 'Caja nueva', '{"tipo":"caja","caja":"ingresos","usuarios":[]}')), '^P0001: elige quién usa la caja', 'ni una caja sin quién');
select matches(pg_temp.err(pg_temp.sql('4120101', 'Rifa', '{"tipo":"ingreso","cobro":"libre","fondo":"NOHAY","roles":["CON"]}')), '^P0002', 'un fondo que no existe');
select matches(pg_temp.err(pg_temp.sql('4120101', 'Rifa', '{"tipo":"ingreso","cobro":"libre","fondo":"F1","roles":["AUX"]}')), '^P0001: AUX solo', 'importe libre no lo cobra la ventanilla');
select matches(pg_temp.err(pg_temp.sql('4120101', 'Rifa', '{"tipo":"ingreso","cobro":"libre","fondo":"F1","roles":[]}')), '^P0001: elige quién lo cobra', 'sin quién no se ofrece: no se crea');
select matches(pg_temp.err(pg_temp.sql('4120101', 'Rifa', '{"tipo":"ingreso","cobro":"libre","roles":["CON"]}')), '^P0001: elige un fondo o un reparto', 'ni sin fondo');
select matches(pg_temp.err(pg_temp.sql('4120101', 'Rifa', '{"tipo":"ingreso","cobro":"precio","precio":8,"reparto":[{"fondo":"F1","importe":5},{"fondo":"F2","importe":2}],"roles":["CON"]}')),
  '^P0001: el reparto suma', 'un reparto que no suma el precio');
select matches(pg_temp.err(pg_temp.sql('412010', 'Seis cifras', '{"tipo":"gasto","fondo":"F1"}')), '^P0001: solo una cuenta de siete cifras', 'código de seis cifras');
select matches(pg_temp.err(pg_temp.sql('1110101', 'Repetida', '{"tipo":"gasto","fondo":"F1"}')), '^P0001: ya existe la cuenta 1110101', 'código repetido');
select matches(pg_temp.err(pg_temp.sql('4120101', 'Rifa', '{"tipo":"caja","caja":"ingresos","usuarios":[{}]}')), '^P0001: una caja va dentro de 11101', 'un uso que no es del grupo');
select is(pg_temp.huella(), (select v from ids where k = 'antes'), 'ningún rechazo dejó nada escrito');

-- ============================================================ cajas: en bolivianos y en dólares
reset role;
select is(pg_temp.con_delegado('delegado_hojas', pg_temp.sql('1110102', 'Caja auxiliar', format('{"tipo":"caja","caja":"ingresos","usuarios":[{"id":"%s"}]}', (select id from quien where k = 'AUX'))::jsonb)),
  '4 1', 'con las hojas del delegado encendidas, también la conserva');
set local role authenticated;
select is(pg_temp.crear('1110102', 'Caja auxiliar', format('{"tipo":"caja","caja":"ingresos","usuarios":[{"id":"%s","habitual":true}]}', (select id from quien where k = 'AUX'))::jsonb),
  '{"caja":"CJ-1110102","unica":false,"conservan":3}'::jsonb, 'segunda caja: los tres que cobraban en la única la conservan asignada (el delegado, apagado, no)');
select is(pg_temp.crear('1110103', 'Caja en dólares', format('{"tipo":"caja","caja":"ingresos","usuarios":[{"id":"%s"}]}', (select id from quien where k = 'CON'))::jsonb, 'USD') ->> 'unica',
  'false', 'la primera en dólares ya es de alguien: no se anuncia como de todos');
select pg_temp.como('AUX');
select is((select string_agg(codigo || case when habitual then '*' else '' end, ' ' order by codigo) from public.cajas_cobro() where moneda = 'BOB' and tipo = 'ingresos'),
  'CJ-1110102* ING', 'la auxiliar tiene las dos y la nueva es la habitual');
reset role;
select pg_temp.como('CON');
select is((select count(*)::int from app.caja_usuario where user_id = (select id from quien where k = 'VEN')), 0, 'al delegado apagado no se le asigna nada');
-- Las cajas se reparten solo si no son de nadie: se suelta para ver a quién le toca. En dólares no hay hojas: ni encendido.
select public.cambiar_caja_asignada((select id from quien where k = 'CON'), 'CJ-1110103', 'quitar');
select is(pg_temp.con_delegado('delegado_hojas', pg_temp.sql('1110104', 'Segunda en dólares', format('{"tipo":"caja","caja":"ingresos","usuarios":[{"id":"%s"}]}', (select id from quien where k = 'CON'))::jsonb, 'USD')),
  '3 0', 'una segunda caja en dólares no le toca al delegado');
select public.cambiar_caja_asignada((select id from quien where k = 'CON'), 'CJ-1110103', 'agregar');
set local role authenticated;
-- Ahorro: el delegado, solo con su ahorro encendido.
select pg_temp.crear('1110105', 'Caja de ahorro ficticia', format('{"tipo":"caja","caja":"ahorro","usuarios":[{"id":"%s"}]}', (select id from quien where k = 'AUX'))::jsonb);
reset role;
select public.cambiar_caja_asignada((select id from quien where k = 'AUX'), 'CJ-1110105', 'quitar');
select is(pg_temp.con_delegado('delegado_ahorro', pg_temp.sql('1110106', 'Segunda de ahorro', format('{"tipo":"caja","caja":"ahorro","usuarios":[{"id":"%s"}]}', (select id from quien where k = 'AUX'))::jsonb)),
  '4 1', 'con el ahorro del delegado encendido, también la conserva');
set local role authenticated;
select is(pg_temp.crear('1110106', 'Segunda de ahorro', format('{"tipo":"caja","caja":"ahorro","usuarios":[{"id":"%s"}]}', (select id from quien where k = 'AUX'))::jsonb) ->> 'conservan',
  '3', 'y apagado, no');
select pg_temp.como('CON');

-- ============================================================ ingresos: libre, con precio y repartido
select is(pg_temp.crear('4120101', 'Rifa ficticia', '{"tipo":"ingreso","cobro":"libre","fondo":"F1","roles":["ADM","CON"]}'),
  '{"concepto":"PC-4120101","ofrecido":true}'::jsonb, 'ingreso de importe libre');
select is(pg_temp.crear('4120102', 'Carnet ficticio', '{"tipo":"ingreso","cobro":"precio","precio":10,"fondo":"F1","roles":["CON","AUX"]}') ->> 'ofrecido', 'true', 'con precio fijo');
select pg_temp.crear('4120103', 'Cuota repartida ficticia', '{"tipo":"ingreso","cobro":"precio","precio":8,"reparto":[{"fondo":"F1","importe":5},{"fondo":"F2","importe":3}],"roles":["CON"]}');
select pg_temp.como('ADM');
select matches(pg_temp.err(pg_temp.sql('4120104', 'De ADM', '{"tipo":"ingreso","cobro":"precio","precio":10,"fondo":"F1","roles":["CON"]}')), '^P0001: el precio lo pone solo Contabilidad', 'ADM no pone precio');
select is(pg_temp.crear('4120104', 'Sin precio ficticio', '{"tipo":"ingreso","cobro":"precio","fondo":"F1","roles":["CON"]}') ->> 'ofrecido', 'false', 'sin precio queda creado y sin ofrecerse');
select is((select precio_vigente from public.v_conceptos where codigo = 'PC-4120104'), null::numeric, 'no tiene precio');
select pg_temp.como('AUX');
select public.registrar_ingreso('i-aux', '{"concepto":"PC-4120102","cantidad":1,"importe":10,"pagador":"Persona Ficticia","fondo":"F1","caja":"CJ-1110102"}');
select pg_temp.como('CON');
select public.registrar_ingreso('i-libre', '{"concepto":"PC-4120101","importe":500,"pagador":"Persona Ficticia","fondo":"F1","caja":"ING"}');
select public.registrar_ingreso('i-rep', '{"concepto":"PC-4120103","cantidad":1,"importe":8,"pagador":"Persona Ficticia","fondo":null,"caja":"ING"}');
select public.guardar_tipo_cambio('2027-06-16', 6.96, 'BCB', 'Comunicado ficticio');
select public.registrar_ingreso('i-usd', '{"concepto":"PC-4120101","importe":20,"moneda":"USD","pagador":"Persona Ficticia","fondo":"F1","caja":"CJ-1110103"}');
select pg_temp.flush();
select is(pg_temp.asiento('ingreso:i-aux'), '1110102 10.00 0.00, 4120102 0.00 10.00', 'la auxiliar cobra con precio en la caja nueva');
select is(pg_temp.asiento('ingreso:i-libre'), '1110101 500.00 0.00, 4120101 0.00 500.00', 'importe libre');
select is(pg_temp.asiento('ingreso:i-rep'), '1110101 8.00 0.00, 4120103 0.00 5.00, 4120103 0.00 3.00', 'el repartido va a sus dos fondos');
select is(pg_temp.asiento('ingreso:i-usd'), '1110103 139.20 0.00, 4120101 0.00 139.20', 'la caja en dólares recibe un cobro');

-- ============================================================ gastos: con fondo y sin fondo fijo (en Egresos el fondo no se elige)
select is(pg_temp.crear('6210102', 'Limpieza ficticia', '{"tipo":"gasto","fondo":"F1"}'), '{"concepto":"PC-6210102"}'::jsonb, 'gasto con fondo');
select pg_temp.crear('6210103', 'Gasto variado ficticio', '{"tipo":"gasto","fondo":null}');
select public.registrar_egreso('e1', '{"caja":"ING","concepto":"PC-6210102","importe":10,"beneficiario":"Persona Ficticia","glosa":"prueba","respaldo":"sin respaldo","fondo":"F1"}');
select public.registrar_egreso('e2', '{"caja":"ING","concepto":"PC-6210103","importe":7,"beneficiario":"Persona Ficticia","glosa":"prueba","respaldo":"sin respaldo","fondo":null}');
select pg_temp.flush();
select is(pg_temp.asiento('egreso:e1'), '6210102 10.00 0.00, 1110101 0.00 10.00', 'el gasto se paga');
select is(pg_temp.asiento('egreso:e2'), '6210103 7.00 0.00, 1110101 0.00 7.00', 'y el que no tiene fondo fijo, sin fondo');

-- ============================================================ banco
select is(pg_temp.crear('1110301', 'Banco ficticio', '{"tipo":"banco","banco":"Banco Ficticio","numero":"000-1","uso":"general"}'),
  '{"caja":"BCO-1110301"}'::jsonb, 'cuenta de banco');
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'TR', null, false, true);
select public.guardar_regla('TRASP', 'salida', null, '2027-06-16',
  '[{"lado":"debe","caja":"destino","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.registrar_traspaso('t1', '{"origen":"ING","destino":"BCO-1110301","importe":100,"referencia":"boleta 1","glosa":"depósito ficticio"}');
select pg_temp.flush();
select is(pg_temp.asiento('traspaso:t1'), '1110301 100.00 0.00, 1110101 0.00 100.00', 'el banco nuevo recibe un traspaso');

-- ============================================================ deudas
select pg_temp.crear('1120101', 'Por cobrar ficticia', '{"tipo":"deuda","deuda":"cobrar"}');
select pg_temp.crear('2110101', 'Por pagar ficticia', '{"tipo":"deuda","deuda":"pagar"}');
select is((select string_agg(cuenta_codigo || ' ' || tipo, ', ' order by cuenta_codigo) from app.cuenta_deuda), '1120101 cobrar, 2110101 pagar', 'quedan marcadas');
select public.guardar_concepto('DEUDAE', 'Cobros de deudas', 'cobro_cxc', 'RC', null, true, true, true, '{CON}', false, true);
select public.guardar_concepto('DEUDAS', 'Pagos de deudas', 'egreso', 'EG', null, true, true, true, '{CON}', false, true);
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-06-16', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-06-16', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
reset role;
insert into app.persona (org_id, codigo, nombre, documento, tipo, es_cliente) values ('aaaaaaaa-0000-0000-0000-000000000001', 'P1', 'Persona Ficticia', '1000001', 'natural', true);
insert into ids select 'p1', id::text from app.persona where codigo = 'P1';
set local role authenticated;
-- Entra dinero prestado (por pagar) y sale un préstamo (por cobrar): las dos cuentas nuevas quedan con su deuda.
select public.crear_obligacion_efectivo('d1', jsonb_build_object('tipo', 'pagar', 'cuenta', '2110101', 'caja', 'ING', 'importe', 80,
  'persona_id', (select v from ids where k = 'p1'), 'descripcion', 'préstamo recibido ficticio'));
select public.crear_obligacion_efectivo('d2', jsonb_build_object('tipo', 'cobrar', 'cuenta', '1120101', 'caja', 'ING', 'importe', 30,
  'persona_id', (select v from ids where k = 'p1'), 'descripcion', 'préstamo entregado ficticio'));
select pg_temp.flush();
reset role;
select is((select string_agg(concat_ws(' ', c.codigo, l.debe::text, l.haber::text), ', ' order by c.codigo)
  from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where c.codigo in ('1120101', '2110101')),
  '1120101 30.00 0.00, 2110101 0.00 80.00', 'las dos deudas entran al Mayor en sus cuentas nuevas');
set local role authenticated;

-- ============================================================ el trío de un activo
select matches(pg_temp.err(pg_temp.sql('1230104', 'Terreno', '{"tipo":"activo","acumulada":{"codigo":"1240102","nombre":"A"},"gasto":{"codigo":"6210101"}}')),
  '^P0001: la depreciación se crea solo para un bien que se deprecia', 'un terreno no se deprecia');
select matches(pg_temp.err(pg_temp.sql('1230801', 'Mueble', '{"tipo":"activo","acumulada":{"codigo":"6210108","nombre":"A"},"gasto":{"codigo":"6210101"}}')),
  '^P0001: indica la cuenta de la depreciación acumulada', 'la acumulada va dentro de 124');
insert into ids values ('antes_trio', pg_temp.huella());
select matches(pg_temp.err(pg_temp.sql('1230801', 'Muebles ficticios', '{"tipo":"activo","acumulada":{"codigo":"1240102","nombre":"A"},"gasto":{"codigo":"1110101"}}')),
  '^P0001: la cuenta 1110101 no sirve para el gasto', 'un gasto que no sirve corta el trío al final');
select is(pg_temp.huella(), (select v from ids where k = 'antes_trio'), 'sin dejar la cuenta del activo ni la acumulada');
select is(pg_temp.crear('1230801', 'Muebles ficticios',
  '{"tipo":"activo","acumulada":{"codigo":"1240102","nombre":"Depreciación acumulada ficticia"},"gasto":{"codigo":"6210104","nombre":"Depreciación ficticia"},"vida":10,"fondo":"F1"}'),
  '{"categoria":"1230801","falta":false}'::jsonb, 'trío con gasto nuevo y categoría completa');
select is(pg_temp.crear('1230802', 'Equipos ficticios',
  '{"tipo":"activo","acumulada":{"codigo":"1240103","nombre":"Otra acumulada"},"gasto":{"codigo":"6210101"}}') ->> 'falta', 'true', 'con el gasto que ya existe, sin vida ni fondo: falta completar');
reset role;
select is((select concat_ws('|', cuenta_activo, cuenta_gasto, cuenta_acumulada, coalesce(vida_util_anios::text, '-'), deprecia::text)
  from app.activo_categoria where codigo = '1230802'), '1230802|6210101|1240103|-|true', 'vida vacía, sin suponer');
select is((select string_agg(concat_ws(' ', codigo, naturaleza, clase, rubro_eeff), ', ' order by codigo) from app.cuenta where codigo in ('1240102', '6210104')),
  '1240102 acreedora activo Depreciación acumulada, 6210104 deudora gasto Gastos de depreciación', 'las dos cuentas nuevas, como sus hermanas');
set local role authenticated;
select public.guardar_activo(null, '{"categoria":"1230801","nombre":"Escritorio ficticio","fecha_compra":"2027-01-10","costo":12000}');
select ok((select sum(importe) > 0 from public.depreciacion_previa('2027-05-31')), 'y el activo de esa categoría ya se deprecia');

-- ============================================================ un borrador no lleva uso
insert into ids values ('b', public.copiar_plan('borr', 'Borrador')::text);
select matches(pg_temp.err(pg_temp.sql('6210109', 'En borrador', '{"tipo":"gasto","fondo":"F1"}', 'BOB', 'b')), '^P0001: el uso se pone solo en el plan vigente', 'ni en un borrador');

select * from finish();
rollback;
