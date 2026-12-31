begin;
select no_plan();

-- «Nuevo activo» registra la compra: activo, egreso y asiento a la vez. Todo es ficticio.
create temp table reloj (hoy date);
insert into reloj values ('2027-06-10');
grant select on reloj to authenticated;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;

-- ============================================================ fixture
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'), ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000f', 'fis-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000f', 'FIS');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('c');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000c');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, v.moneda, v.rubro
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, null, 'BOB'),
  ('11', 'Caja', 'deudora', 'activo', true, 'Disponibilidades', 'BOB'),
  ('15', 'Banco', 'deudora', 'activo', true, 'Disponibilidades', 'BOB'),
  ('14', 'Caja dólares', 'deudora', 'activo', true, 'Disponibilidades', 'USD'),
  ('12', 'Activo no corriente', 'deudora', 'activo', false, null, 'BOB'),
  ('123', 'Bienes de uso', 'deudora', 'activo', false, null, 'BOB'),
  ('12301', 'Terrenos', 'deudora', 'activo', false, null, 'BOB'),
  ('1230101', 'Terreno', 'deudora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('12308', 'Equipos y maquinaria', 'deudora', 'activo', false, null, 'BOB'),
  ('1230801', 'Equipos', 'deudora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('1230804', 'Maquinaria', 'deudora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('124', 'Depreciación y deterioro', 'acreedora', 'activo', false, null, 'BOB'),
  ('12401', 'Depreciación acumulada', 'acreedora', 'activo', false, null, 'BOB'),
  ('1240105', 'Dep. acum. equipos', 'acreedora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('1240109', 'Dep. acum. otra', 'acreedora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('1240108', 'Dep. acum. maquinaria', 'acreedora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('12402', 'Deterioro', 'acreedora', 'activo', false, null, 'BOB'),
  ('1240201', 'Deterioro acumulado', 'acreedora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, null, 'BOB'),
  ('21', 'Por pagar', 'acreedora', 'pasivo', true, 'Deudas', 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, null, 'BOB'),
  ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, null, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, null, 'BOB'),
  ('51', 'Depreciación', 'deudora', 'gasto', true, null, 'BOB'),
  ('52', 'Pérdida', 'deudora', 'gasto', true, null, 'BOB'),
  ('6', 'Otros gastos', 'deudora', 'gasto', false, null, 'BOB'),
  ('64', 'Extraordinarios', 'deudora', 'gasto', false, null, 'BOB'),
  ('641', 'Pérdidas', 'deudora', 'gasto', false, null, 'BOB'),
  ('64101', 'Pérdidas de activos', 'deudora', 'gasto', false, null, 'BOB'),
  ('6410105', 'Deterioro de bienes de uso', 'deudora', 'gasto', true, null, 'BOB')) v (codigo, nombre, nat, clase, imp, rubro, moneda);
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.configurar_serie('RC', 'RC', 0);
select public.configurar_serie('EG', 'Egresos', 0);
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_cuenta_bancaria('BNK', 'Banco general', 'Banco Ficticio', '123456', 'BOB', '15', 'general');
select public.guardar_caja('USD', 'Caja dólares', 'ingresos', 'USD', '14');
select public.guardar_concepto('VARIOS', 'Ingresos varios', 'ingreso_libre', 'RC', 'F1', false, true, true, '{CON}');
select public.guardar_regla_simple('VARIOS', '41', false, true, null, '2027-01-01');
insert into app.tipo_cambio (org_id, fecha, valor, evidencia) values ('aaaaaaaa-0000-0000-0000-000000000001', '2027-03-05', 7, 'prueba');

create function pg_temp.categoria(p_codigo text, p_nombre text, p_vida int, p_activo text, p_acumulada text) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_activo_categoria(%L)', jsonb_build_object('codigo', p_codigo, 'nombre', p_nombre, 'deprecia', p_acumulada is not null, 'vida_util_anios', p_vida,
    'cuenta_activo', p_activo, 'cuenta_gasto', case when p_acumulada is not null then '51' end, 'cuenta_acumulada', p_acumulada, 'fondo', 'F1'))) $$;
select is(concat_ws(' ', pg_temp.categoria('EQ', 'Equipos', 4, '1230801', '1240105'), pg_temp.categoria('MAQ', 'Maquinaria', 5, '1230804', '1240108'),
  pg_temp.categoria('TERR', 'Terrenos', null, '1230101', null)), 'ok ok ok', 'categorías ficticias');
update app.org set activo_ganancia = '41', activo_perdida = '52', activo_deterioro = '6410105', activo_deterioro_acumulado = '1240201' where id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- Dinero en la caja y en la caja de dólares.
select is(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"fondo-1","sentido":"entrada","caja":"ING","fecha":"2027-01-02","lineas":[{"concepto":"VARIOS","importe":100000}]}')$$), 'ok', 'hay dinero en la caja');
select is(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"fondo-2","sentido":"entrada","caja":"USD","fecha":"2027-03-05","tc":7,"lineas":[{"concepto":"VARIOS","importe":1000}]}')$$), 'ok', 'y en dólares');

create function pg_temp.datos(p_nombre text, p_cat text, p_fecha date, p_importe numeric, p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('categoria', p_cat, 'nombre', p_nombre, 'fecha_compra', p_fecha, 'costo', p_importe, 'caja', 'ING', 'beneficiario', 'Proveedor Ficticio',
    'glosa', 'Compra ficticia', 'respaldo', 'Factura 1') || p_mas $$;
create function pg_temp.comprar(p_k text, p_cat text, p_fecha date, p_importe numeric, p_mas jsonb default '{}') returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.comprar_activo('clave-' || p_k, pg_temp.datos('Activo ' || p_k, p_cat, p_fecha, p_importe, p_mas), true); -- el aviso de compra repetida se prueba aparte
  insert into ids values (p_k, (v ->> 'id')::uuid), ('op_' || p_k, (v ->> 'operacion_id')::uuid) on conflict (k) do nothing;
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
-- Líneas de un asiento: cuenta, Debe, Haber y número de la subcuenta del activo.
create function pg_temp.lineas(p_asiento uuid) returns table (cuenta text, debe numeric, haber numeric, sub int) language sql as $$
  select c.codigo, l.debe, l.haber, (substring(a.codigo from 4))::int from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
  left join app.activo_fijo a on a.id = l.activo_id where l.asiento_id = p_asiento order by l.n $$;
create function pg_temp.saldo(p_cuenta text, p_activo text default null) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
  where c.codigo = p_cuenta and (p_activo is null or l.activo_id = pg_temp.v(p_activo)) $$;
create function pg_temp.descuadre(p_fecha date) returns text language sql as $$
  select coalesce(string_agg(x ->> 'cuenta' || ': ' || (x ->> 'registro') || ' / ' || (x ->> 'libros'), ', '), '')
  from jsonb_array_elements(public.reporte_activos(p_fecha) -> 'cuadre') x where (x ->> 'registro')::numeric is distinct from (x ->> 'libros')::numeric $$;
create function pg_temp.anular(p_k text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.v('op_' || p_k), 'Compra mal registrada')) $$;
create function pg_temp.depreciar(p_hasta date) returns text language plpgsql as $$
begin
  perform public.registrar_depreciacion(p_hasta, (select sum(importe) from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', p_hasta)));
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;

-- ============================================================ la compra
select is(pg_temp.comprar('a', 'EQ', '2027-03-05', 4800), 'ok', 'compra al contado');
select results_eq($$select * from pg_temp.lineas((select asiento_id from app.activo_fijo where id = pg_temp.v('a')))$$,
  $$values ('1230801', 4800.00, 0.00, 1), ('11', 0.00, 4800.00, null::int)$$, 'Debe la subcuenta del activo, Haber la caja');
select results_eq($$select concepto_codigo, total, beneficiario, respaldo from public.v_egresos where operacion_id = pg_temp.v('op_a')$$,
  $$values ('COMPRA-ACTIVO', 4800.00, 'Proveedor Ficticio', 'Factura 1')$$, 'queda como un egreso más, con su respaldo');
select results_eq($$select compra_comprobante like 'EG-2027-%', compra_anulada, estado, costo from public.activos_fijos() where id = pg_temp.v('a')$$,
  $$values (true, false, 'en_uso', 4800.00)$$, 'la ficha muestra su comprobante');
select is((select a.glosa like 'Por concepto de compra de activo fijo: Compra ficticia%' from app.asiento a join app.activo_fijo f on f.asiento_id = a.id where f.id = pg_temp.v('a')), true, 'con la glosa de un egreso');
-- El dinero sale hoy; la fecha de compra es solo la del activo. El cuadre cuenta el costo desde el pago.
select results_eq($$select o.fecha, s.fecha, f.fecha_compra from app.activo_fijo f join app.operacion o on o.id = f.compra_operacion_id join app.asiento s on s.id = f.asiento_id where f.id = pg_temp.v('a')$$,
  $$values ('2027-06-10'::date, '2027-06-10'::date, '2027-03-05'::date)$$, 'egreso y asiento con la fecha de hoy');
select is(concat(pg_temp.descuadre('2027-03-31'), pg_temp.descuadre('2027-06-10')), '', 'el registro y los libros cuadran, antes y después del pago');

-- Compra repetida: mismo día, moneda y proveedor.
select is(public.comprar_activo('clave-otra', pg_temp.datos('Otra', 'EQ', '2027-03-05', 4800, '{"beneficiario":"  PROVEEDOR   ficticio "}')) #>> '{previo,total}', '4800.00', 'al mismo proveedor hoy: avisa');
select ok(public.comprar_activo('clave-otra', pg_temp.datos('Otra', 'EQ', '2027-03-04', 10)) -> 'previo' ? 'comprobante', 'también con otro importe y otra fecha de compra');
select is((select count(*)::int from app.activo_fijo), 1, 'sin confirmar no se guarda nada');

-- Reintentar no compra dos veces.
select is(pg_temp.comprar('a', 'EQ', '2027-03-05', 4800), 'ok', 'el mismo envío otra vez');
select is((select count(*)::int from app.activo_fijo), 1, 'sigue habiendo un activo');
select is((select count(*)::int from app.operacion where serie = 'EG'), 1, 'y un egreso');
select matches(pg_temp.comprar('a', 'EQ', '2027-03-05', 4900), '^P0001: Esta compra ya se guardó con otros datos', 'la clave con otros datos se rechaza');

-- Banco y dólares.
select is(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"ingreso:banco","sentido":"entrada","caja":"BNK","fecha":"2027-01-02","lineas":[{"concepto":"VARIOS","importe":5000}]}')$$), 'ok', 'hay dinero en el banco');
select is(pg_temp.comprar('cheque', 'EQ', '2027-03-05', 1000, '{"caja":"BNK","respaldo":"Cheque 12"}'), 'ok', 'compra con cheque');
select is(pg_temp.saldo('15'), 4000.00, 'sale del banco');
select is(pg_temp.comprar('b', 'EQ', '2027-03-05', 1000, '{"caja":"BNK","respaldo":"sin número"}'), 'P0001: Escribe en el respaldo el número del cheque o de la transferencia.', 'el banco pide el número');
insert into app.tipo_cambio (org_id, fecha, valor, evidencia) values ('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-10', 8, 'prueba');
select is(pg_temp.comprar('u', 'MAQ', '2027-03-05', 100, '{"caja":"USD"}'), 'ok', 'compra en dólares');
select is((select costo from app.activo_fijo where id = pg_temp.v('u')), 800.00, 'el costo queda en Bs, a la tasa de hoy');
select results_eq($$select l.debe, l.haber, l.importe_me, l.tc from app.asiento_linea l join app.activo_fijo f on f.asiento_id = l.asiento_id where f.id = pg_temp.v('u') order by l.n$$,
  $$values (800.00, 0.00, null::numeric, null::numeric), (0.00, 800.00, 100.00, 8.000000)$$, 'la caja en dólares se mueve en dólares');

-- Saldo y fechas; y nada queda a medias.
select matches(pg_temp.comprar('x', 'EQ', '2027-03-05', 500000), '^P0001: .*[Ss]aldo', 'sin saldo no se compra');
select matches(pg_temp.comprar('x', 'EQ', '2027-06-11', 100), '^P0001: .*futura', 'ni con fecha futura');
select matches(pg_temp.comprar('x', 'EQ', '2026-12-31', 100), '^P0001: La compra es de una gestión anterior: regístrala como deuda por pagar', 'ni de una gestión anterior');
select is((select count(*)::int from app.activo_fijo), 3, 'los rechazos no dejan activos');

-- El concepto es solo para esto.
select matches(pg_temp.err($$select public.registrar_egreso('eg-1', '{"caja":"ING","concepto":"COMPRA-ACTIVO","importe":10,"beneficiario":"X","glosa":"x","respaldo":"1"}')$$),
  '^P0001: La compra de un activo se registra en', 'no se usa desde Egresos');
select is((select ok from public.estado_configuracion() where clave = 'conceptos'), true, 'y no cuenta como concepto sin regla');
select is(pg_temp.err($$select public.guardar_concepto('COMPRA-ACTIVO', 'Compra de activo fijo', 'egreso', 'EG', 'F1', false, true)$$), 'P0001: la compra de activos no va a un fondo: déjalo sin fondo', 'ni desde su ficha');
select is(pg_temp.err($$select public.guardar_distribucion('{COMPRA-ACTIVO}', 'F1', null, '2027-06-10', false)$$), 'P0001: la compra de activos no va a un fondo: quita su concepto', 'ni se le pone un fondo');

-- Permisos.
select pg_temp.como('f');
select matches(pg_temp.comprar('f', 'EQ', '2027-03-05', 100), '^42501', 'el Fiscalizador no compra');
select pg_temp.como('a');
select matches(pg_temp.comprar('adm', 'EQ', '2027-03-05', 100, '{"caja":"BNK"}'), '^P0001: Los egresos por banco los registra Contabilidad', 'Administración no paga por banco');
select pg_temp.como('c');

-- Editar lo comprado no cambia dinero.
create function pg_temp.editar(p_mas jsonb) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_activo(%L, %L)', pg_temp.v('a'),
    jsonb_build_object('categoria', 'EQ', 'nombre', 'Otro nombre', 'fecha_compra', '2027-03-05', 'costo', 4800) || p_mas)) $$;
select matches(pg_temp.editar('{"costo":5000}'), '^P0001: AF-0001 se compró aquí', 'el costo no cambia');
select matches(pg_temp.editar('{"categoria":"MAQ"}'), '^P0001: AF-0001 se compró aquí', 'ni la categoría');
select is(pg_temp.editar('{"fecha_compra":"2027-03-04"}'), 'ok', 'la fecha de compra sí: no mueve dinero');
update reloj set hoy = '2027-06-12';
select matches(pg_temp.editar('{"fecha_compra":"2027-06-11"}'), '^P0001: La fecha de compra de AF-0001 va entre', 'pero no posterior al pago');
select matches(pg_temp.editar('{"fecha_compra":"2026-12-31"}'), '^P0001: La fecha de compra de AF-0001 va entre', 'ni de una gestión anterior a la del pago');
update reloj set hoy = '2027-06-10';
select is(pg_temp.editar('{}'), 'ok', 'el nombre sí');
select isnt((select asiento_id from app.activo_fijo where id = pg_temp.v('a')), null, 'y conserva el asiento de su compra');

-- El asiento de una compra no es la compra de otro activo.
select matches(pg_temp.err(format($$select public.guardar_activo(null, '{"categoria":"EQ","nombre":"Doble","fecha_compra":"2027-03-05","costo":4800,"asiento_numero":"%s","asiento_anio":"2027"}')$$,
    (select s.numero from app.asiento s join app.activo_fijo f on f.asiento_id = s.id where f.id = pg_temp.v('a')))),
  '^P0001: El asiento [0-9]+ es la compra registrada de otro activo', 'no se anota dos veces');

-- Con compras vigentes, la categoría no cambia sus cuentas (el costo está en la subcuenta).
select matches(pg_temp.categoria('EQ', 'Equipos', 4, '1230804', '1240105'), '^P0001: La categoría EQ tiene compras registradas', 'ni la del activo');
select is(concat_ws(' ', pg_temp.categoria('EQ', 'Equipos', 4, '1230801', '1240109'), pg_temp.categoria('EQ', 'Equipos', 4, '1230801', '1240105')), 'ok ok', 'la acumulada sin depreciación sí');
select is(pg_temp.categoria('EQ', 'Equipos y aparatos', 4, '1230801', '1240105'), 'ok', 'el nombre sí');

-- Ayer con el día de ayer precerrado: el dinero sale hoy.
update reloj set hoy = '2027-06-09';
select is(pg_temp.err($$select public.precierre_dia('p-ayer', '2027-06-09')$$), 'ok', 'ayer queda cerrado');
update reloj set hoy = '2027-06-10';
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"fondo-ayer","sentido":"entrada","caja":"ING","fecha":"2027-06-09","lineas":[{"concepto":"VARIOS","importe":1}]}')$$), '^P0001: .*precierre', 'ese día no admite dinero');
select is(pg_temp.comprar('ayer', 'TERR', '2027-06-09', 300), 'ok', 'la compra de ayer se registra igual');

-- Antes del pago no hay costo en los libros: el activo se deprecia igual, pero nada lo mueve con fecha anterior.
select matches(pg_temp.err(format('select public.registrar_deterioro(%L, %L)', pg_temp.v('ayer'), '{"fecha":"2027-06-09","importe":10,"motivo":"Daño","neto":300}')),
  '^P0001: La compra de este activo se pagó el 10/06/2027', 'ni deterioro con fecha anterior al pago');
select is(pg_temp.depreciar('2027-05-31'), 'ok', 'depreciación de meses anteriores al pago');
select is(concat(pg_temp.descuadre('2027-05-31'), pg_temp.descuadre('2027-06-10')), '', 'y todo sigue cuadrando');

-- Una instalación pagada antes que el equipo: la mejora sí lleva fecha anterior al pago y el cuadre la cuenta.
select is(pg_temp.comprar('suelo', 'TERR', '2027-03-05', 700, '{"beneficiario":"Otro proveedor"}'), 'ok', 'se paga hoy');
insert into ids select 'instala', app.crear_asiento('2027-04-03', 'ajuste', 'Pago ficticio de una instalación', '[{"cuenta":"1230101","debe":90},{"cuenta":"21","haber":90}]');
select is(pg_temp.err(format('select public.registrar_mejora(%L, %L)', pg_temp.v('suelo'), jsonb_build_object('importe', 90, 'motivo', 'Instalación', 'neto', 700, 'vida_util_anios', null,
  'asiento_numero', (select numero::text from app.asiento where id = pg_temp.v('instala'))))), 'ok', 'mejora anterior al pago');
select is(concat(pg_temp.descuadre('2027-04-30'), pg_temp.descuadre('2027-06-10')), '', 'cuadra antes y después del pago');

-- «Ya está en los libros»: como antes, sin mover dinero.
select is(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"EQ","nombre":"Viejo","fecha_compra":"2027-01-01","costo":2400,"dep_inicial":100,"dep_inicial_hasta":"2027-02-28"}')$$), 'ok', 'alta sin compra');
select is((select count(*)::int from app.operacion where serie = 'EG'), 5, 'no hay egreso nuevo');

select * from finish();
rollback;
