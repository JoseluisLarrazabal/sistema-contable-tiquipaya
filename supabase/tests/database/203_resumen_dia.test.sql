begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- «El día del sindicato»: el ejemplo de la página 19 del capítulo 3 y los casos que la página no cuenta.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-05-31')::date $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, false, m.moneda
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', 'BOB'), ('11', 'Caja general', 'deudora', 'activo', 'BOB'), ('12', 'Caja de ahorro', 'deudora', 'activo', 'BOB'),
  ('13', 'Caja USD', 'deudora', 'activo', 'USD'), ('14', 'Banco Uno', 'deudora', 'activo', 'BOB'), ('15', 'Caja dos', 'deudora', 'activo', 'BOB'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', 'BOB'), ('31', 'Capital', 'acreedora', 'patrimonio', 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', 'BOB'), ('22', 'Ahorro de socios', 'acreedora', 'pasivo', 'BOB'), ('24', 'Provisiones', 'acreedora', 'pasivo', 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', 'BOB'), ('41', 'Ingresos varios', 'acreedora', 'ingreso', 'BOB'), ('42', 'Venta de hojas', 'acreedora', 'ingreso', 'BOB'),
  ('5', 'Costos', 'deudora', 'gasto', 'BOB'), ('51', 'Bonos', 'deudora', 'gasto', 'BOB'),
  ('6', 'Gastos', 'deudora', 'gasto', 'BOB'), ('61', 'Papelería', 'deudora', 'gasto', 'BOB')) m (codigo, nombre, nat, clase, moneda)
order by length(m.codigo), m.codigo;

select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'TR']) s;
select public.guardar_caja('ING', 'Caja general', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select public.guardar_concepto(c, n, 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}') from (values ('LIBRE', 'Ingreso libre'), ('HOJAS', 'Venta de hojas')) v (c, n);
select public.guardar_regla(c, 'entrada', null, '2027-01-01',
  format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total"}]', q)::jsonb) from (values ('LIBRE', '41'), ('HOJAS', '42')) v (c, q);
select public.guardar_concepto(c, n, 'egreso', 'EG', null, false, true, true, '{ADM,CON}') from (values ('BONO', 'Bono'), ('PAPEL', 'Papelería')) v (c, n);
select public.guardar_regla(c, 'salida', null, '2027-01-01',
  format('[{"lado":"debe","cuenta":"%s","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]', q)::jsonb) from (values ('BONO', '51'), ('PAPEL', '61')) v (c, q);
select public.guardar_concepto('TRAS', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('TRAS', 'salida', null, '2027-01-01',
  '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"}]');

create temp table ids (k text primary key, v uuid);
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'lin'), date '2027-01-01');

select pg_temp.como('CON');
create function pg_temp.cobra(p_clave text, p_concepto text, p_importe numeric, p_mas jsonb default '{}') returns uuid language sql as $$
  select (public.registrar_ingreso(p_clave, jsonb_build_object('concepto', p_concepto, 'importe', p_importe, 'fondo', null, 'pagador', 'Socios') || p_mas, true) ->> 'operacion_id')::uuid $$;
create function pg_temp.paga(p_clave text, p_concepto text, p_importe numeric) returns uuid language sql as $$
  select (public.registrar_egreso(p_clave, jsonb_build_object('caja', 'ING', 'concepto', p_concepto, 'importe', p_importe, 'fondo', null,
    'beneficiario', 'Proveedor ' || p_clave, 'glosa', 'Pago', 'respaldo', 'Recibo ' || p_clave)) ->> 'operacion_id')::uuid $$;
create function pg_temp.r(p date default null) returns jsonb language sql as $$ select public.resumen_dia(p) $$;
create function pg_temp.m(p date, p_moneda text default 'BOB') returns jsonb language sql as $$
  select x from jsonb_array_elements(public.resumen_dia(p) -> 'monedas') x where x ->> 'moneda' = p_moneda $$;
create function pg_temp.filas(p date, p_moneda text default 'BOB') returns text language sql as $$
  select string_agg(format('%s %s=%s/%s/%s', f ->> 'grupo', f ->> 'texto', (f ->> 'general')::numeric(18, 2), (f ->> 'ahorro')::numeric(18, 2), (f ->> 'total')::numeric(18, 2)), '; ' order by n)
  from jsonb_array_elements(pg_temp.m(p, p_moneda) -> 'filas') with ordinality t (f, n) $$;
-- La tabla llega sola a la caja final y las dos puntas son las de la caja diaria.
create function pg_temp.cuadra(p date) returns boolean language sql as $$
  select bool_and((x -> 'inicial' ->> 'total')::numeric
      + coalesce((select sum((f ->> 'total')::numeric) from jsonb_array_elements(x -> 'filas') f), 0) = (x -> 'final' ->> 'total')::numeric
    and (x -> 'inicial' ->> 'total')::numeric = (select coalesce(sum(c.saldo_inicial), 0) from public.caja_diaria(p) c where c.tipo <> 'banco' and c.moneda = x ->> 'moneda')
    and (x -> 'final' ->> 'total')::numeric = (select coalesce(sum(c.saldo_final), 0) from public.caja_diaria(p) c where c.tipo <> 'banco' and c.moneda = x ->> 'moneda'))
  from jsonb_array_elements(public.resumen_dia(p) -> 'monedas') x $$;

-- ============================================================ la víspera: la caja queda con 1.000
select pg_temp.cobra('v1', 'LIBRE', 1000);
select pg_temp.flush();

-- ============================================================ el ejemplo del CEO
select pg_temp.dia('2027-06-01');
insert into ids select 'hojas', pg_temp.cobra('h1', 'HOJAS', 900);
select public.registrar_ahorro('a1', jsonb_build_object('persona_id', (select v from ids where k = 'juan'), 'importe', 100, 'moneda', 'BOB'));
select pg_temp.paga('e1', 'BONO', 200);
select pg_temp.paga('e2', 'PAPEL', 50);
select public.registrar_traspaso('t1', '{"origen":"ING","destino":"BN1","importe":500,"referencia":"Boleta 1","glosa":"Depósito"}', false);
select pg_temp.flush();

select is((pg_temp.m('2027-06-01') -> 'inicial' ->> 'total')::numeric, 1000.00, 'caja inicial 1.000');
select is((pg_temp.m('2027-06-01') -> 'final' ->> 'total')::numeric, 1250.00, 'caja final 1.250');
select is((pg_temp.m('2027-06-01') ->> 'bancos')::numeric, 500.00, 'bancos +500');
select is((pg_temp.m('2027-06-01') ->> 'ahorro')::numeric, 100.00, 'ahorro +100');
select is((pg_temp.r() -> 'libros' ->> 'ingresos')::numeric, 900.00, 'ingresos 900');
select is((pg_temp.r() -> 'libros' ->> 'costos')::numeric + (pg_temp.r() -> 'libros' ->> 'gastos')::numeric, 250.00, 'gastos 250, con costos');
select is((pg_temp.r() -> 'libros' ->> 'costos')::numeric, 200.00, 'de los que 200 son costos');
select is((pg_temp.r() -> 'libros' ->> 'excedente')::numeric, 650.00, 'excedente 650');
select is((pg_temp.r() -> 'libros' ->> 'excedente_mes')::numeric, 650.00, 'en junio van 650: lo de mayo no cuenta');
select is(pg_temp.filas('2027-06-01'),
  'cobros Venta de hojas=900.00/0.00/900.00; cobros Bono=-200.00/0.00/-200.00; cobros Papelería=-50.00/0.00/-50.00; ahorro Ahorros recibidos=0.00/100.00/100.00; mueve Depósito al banco=-500.00/0.00/-500.00',
  'la tabla, con signo y en orden, con la caja general y la de ahorro aparte');
select ok(pg_temp.cuadra('2027-06-01'), 'la tabla llega a la caja final y es la de la caja diaria');
select is(pg_temp.r() -> 'descuadres', '[]'::jsonb, 'las cajas coinciden con los libros');
select is(pg_temp.r() ->> 'cerrado', 'false', 'el día sigue abierto');
select is((pg_temp.r() ->> 'sin_asiento')::int, 0, 'nada sin asiento');

-- ============================================================ anulaciones, dólares, traspaso entre cajas y gasto sin caja
select pg_temp.dia('2027-06-02');
select pg_temp.como('ADM');
select public.guardar_tipo_cambio('2027-06-02', 6.96, 'BCB', 'prueba');
select pg_temp.como('CON');
insert into ids select 'mal', pg_temp.cobra('h2', 'HOJAS', 80);
select pg_temp.flush();
select public.anular_recibos(array[(select v from ids where k = 'mal')], 'mal cobrado');
select public.anular_recibos(array[(select v from ids where k = 'hojas')], 'cheque sin fondos');
select pg_temp.cobra('h3', 'HOJAS', 30);
select pg_temp.cobra('u1', 'LIBRE', 10, '{"moneda":"USD"}');
select pg_temp.como('ADM');
select public.guardar_caja('IN2', 'Caja dos', 'ingresos', 'BOB', '15');
select public.asignar_caja((select id from quien where rol = 'CON'), 'ingresos', 'BOB', 'ING');
select public.registrar_traspaso('t2', '{"origen":"ING","destino":"IN2","importe":100,"glosa":"Cambio para ventanilla"}', false);
select pg_temp.como('CON');
select public.registrar_asiento_manual('m1', '{"fecha":"2027-06-02","glosa":"Material usado","respaldo":"Vale 1","lineas":[{"cuenta":"61","debe":40,"fondo":"F1"},{"cuenta":"24","haber":40}]}');
select pg_temp.flush();

select is(pg_temp.filas('2027-06-02'),
  'cobros Venta de hojas=30.00/0.00/30.00; mueve Traspaso entre cajas=0.00/0.00/0.00; anulacion Anulaciones de días anteriores=-900.00/0.00/-900.00',
  'lo anulado el mismo día no sale, lo de ayer resta aparte y el traspaso entre cajas propias no entra ni sale');
select is((pg_temp.r() ->> 'anuladas')::int, 1, 'un recibo anulado en el día');
select is((pg_temp.m('2027-06-02') -> 'final' ->> 'total')::numeric, 380.00, 'caja final en bolivianos, sin los dólares');
select is((pg_temp.m('2027-06-02', 'USD') -> 'final' ->> 'total')::numeric, 10.00, 'los dólares van aparte');
select is(pg_temp.filas('2027-06-02', 'USD'), 'cobros Ingreso libre=10.00/0.00/10.00', 'con su propia tabla');
select ok(pg_temp.cuadra('2027-06-02'), 'también con anulaciones y dólares');
select is((pg_temp.r() -> 'libros' ->> 'ingresos')::numeric, -800.40, 'ingresos: 30 + 69,60 de los dólares - 900 anulados');
select is((pg_temp.r() -> 'libros' ->> 'gastos')::numeric, 40.00, 'el material usado es gasto');
select is((pg_temp.r() -> 'libros' ->> 'gastos_sin_caja')::numeric, 40.00, 'y no salió de la caja');
select is((pg_temp.r() -> 'libros' ->> 'ingresos_sin_caja')::numeric, 0.00, 'los ingresos pasaron por caja');
select is(pg_temp.r() -> 'descuadres', '[]'::jsonb, 'cajas y libros coinciden en las dos monedas');

-- ============================================================ día sin movimiento, días pasados y el mes
select pg_temp.dia('2027-06-03');
select is(pg_temp.r() ->> 'movimiento', 'false', 'un día sin movimiento no es un error');
select is((pg_temp.m('2027-06-03') -> 'inicial' ->> 'total')::numeric, 380.00, 'muestra la caja');
select is(pg_temp.filas('2027-06-03'), null, 'sin renglones');
select is((pg_temp.r() -> 'libros' ->> 'excedente')::numeric, 0.00, 'y ceros');
select is(pg_temp.m('2027-06-01') -> 'final' ->> 'total', '1250.00', 'un día pasado conserva lo suyo');
select is((select sum((pg_temp.r(d::date) -> 'libros' ->> 'excedente')::numeric) from generate_series('2027-06-01'::date, '2027-06-03', '1 day') d),
  (public.estados_financieros('2027-06-03') ->> 'excedente')::numeric - (public.estados_financieros('2027-05-31') ->> 'excedente')::numeric,
  'la suma de los días es lo de estados financieros del mismo periodo');
select is((pg_temp.r() -> 'libros' ->> 'excedente_mes')::numeric,
  (public.estados_financieros('2027-06-03') ->> 'excedente')::numeric - (public.estados_financieros('2027-05-31') ->> 'excedente')::numeric, 'y el acumulado del mes');
select throws_ok($$select public.resumen_dia('2027-06-04')$$, 'P0001', null, 'no hay resumen de un día futuro');

-- ============================================================ la caja no coincide con los libros
-- El libro no deja tocar una caja sin operación: para provocar la diferencia se apagan sus triggers, solo aquí.
set local session_replication_role = replica;
insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber)
select l.org_id, l.asiento_id, 99, l.cuenta_id, 5, 0 from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = '11' and l.debe > 0 limit 1;
set local session_replication_role = origin;
select pg_temp.flush();
select is(pg_temp.r() -> 'descuadres' -> 0 ->> 'nombre', 'Caja general', 'avisa qué caja no coincide');

-- ============================================================ diferencia de arqueo
select pg_temp.dia('2027-06-04');
select pg_temp.como('ADM');
select public.guardar_cuentas_arqueo('61', '41');
-- Faltan 5 bolivianos en la caja general.
insert into ids select 'conteo', (public.registrar_conteo('c1', k.id, jsonb_build_object('1', trunc(app.caja_saldo(k.org_id, k.id))::int - 5), 'Falta un billete') ->> 'conteo_id')::uuid
  from app.caja k where k.codigo = 'ING';
select public.registrar_ajuste('aj1', (select v from ids where k = 'conteo'), 'Billete faltante', 'Acta 1');
select pg_temp.flush();
select is(pg_temp.filas('2027-06-04'), 'cobros Diferencias de arqueo=-5.00/0.00/-5.00', 'el faltante del arqueo tiene su renglón');
select ok(pg_temp.cuadra('2027-06-04'), 'y la tabla sigue llegando a la caja final');

-- ============================================================ venta y compra del mismo artículo
select pg_temp.dia('2027-06-05');
select pg_temp.como('ADM');
select public.guardar_concepto('LETV', 'Letrero de línea', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LETV', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_concepto('LETC', 'Letrero de línea', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LETC', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"61","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select pg_temp.como('CON');
select pg_temp.cobra('l1', 'LETV', 250);
select pg_temp.paga('l2', 'LETC', 250);
select pg_temp.flush();
select is(pg_temp.filas('2027-06-05'), 'cobros Letrero de línea=250.00/0.00/250.00; cobros Letrero de línea=-250.00/0.00/-250.00',
  'lo cobrado y lo pagado de un mismo concepto no se anulan en un renglón de 0');
select is(pg_temp.m('2027-06-05') -> 'filas' -> 0 ->> 'concepto', 'true', 'el renglón dice que es un concepto');
select ok(pg_temp.cuadra('2027-06-05'), 'y la tabla sigue llegando a la caja final');

-- ============================================================ qué días hay que cerrar (como en cierre_estado)
select is(pg_temp.r('2027-06-05') ->> 'cierra', 'true', 'un día con cobros se cierra');
select pg_temp.dia('2027-12-31');
set local session_replication_role = replica;
insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, serie, numero, origen, txid)
select o.org_id, '2027-06-06', 'salida', o.id, b.id, 'BOB', 1, 1, 'TR', 900, 'cierre_pase', pg_current_xact_id()
from app.caja o join app.caja b on b.org_id = o.org_id and b.codigo = 'BN1' where o.codigo = 'ING';
insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, txid)
select org_id, '2027-06-07', 'entrada', id, 'BOB', 1, 'MV', 901, pg_current_xact_id() from app.caja where codigo = 'BN1';
set local session_replication_role = origin;
select is(pg_temp.r('2027-06-06') ->> 'cierra', 'false', 'solo el pase automático al banco: no se cierra');
select is(pg_temp.r('2027-06-07') ->> 'cierra', 'false', 'solo un movimiento del banco: tampoco');

-- ============================================================ las cifras son las de estados financieros
create function pg_temp.asiento(p_fecha date, p_tipo app.tipo_asiento, p_debe text, p_haber text, p_importe numeric, p_revierte uuid default null) returns uuid language sql as $$
  select app.insertar_asiento(p_fecha, p_tipo, 'prueba', p_revierte, jsonb_build_array(
    jsonb_build_object('n', 1, 'cuenta_id', (select id from app.cuenta where codigo = p_debe), 'debe', p_importe, 'haber', 0,
      'centro_costo_id', (select id from app.centro_costo where codigo = 'F1')),
    jsonb_build_object('n', 2, 'cuenta_id', (select id from app.cuenta where codigo = p_haber), 'debe', 0, 'haber', p_importe,
      'centro_costo_id', (select id from app.centro_costo where codigo = 'F1'))), null) $$;
select pg_temp.asiento(f, 'ajuste', d, h, m) from (values
  ('2027-01-01'::date, '61', '24', 7), ('2027-01-01', '51', '24', 3), ('2027-01-01', '24', '41', 11),
  ('2027-12-31', '61', '24', 13), ('2027-12-31', '51', '24', 17), ('2027-12-31', '24', '42', 19)) v (f, d, h, m);
select pg_temp.asiento('2027-12-31', 'traspaso_plan', '41', '42', 9);
insert into ids select 'cierre', pg_temp.asiento('2027-12-31', 'cierre', '41', '31', 100);
select app.revertir_asiento((select v from ids where k = 'cierre'), '2027-12-31', 'reversión del cierre', null);
select pg_temp.asiento('2027-12-31', 'cierre', '42', '31', 50);
select pg_temp.flush();
select pg_temp.como('CON');
-- Lo de estados financieros entre dos fechas; dentro del mismo año, porque empieza de cero en enero.
create function pg_temp.ef(p date, p_antes date, p_que text) returns numeric language sql as $$
  select coalesce((public.estados_financieros(p) #>> string_to_array(p_que, '.'))::numeric, 0)
    - case when date_trunc('year', p_antes) = date_trunc('year', p) then (public.estados_financieros(p_antes) #>> string_to_array(p_que, '.'))::numeric else 0 end $$;
select is(array(select (pg_temp.r(d) -> 'libros' ->> k)::numeric from unnest(array['ingresos', 'costos', 'gastos', 'excedente']) with ordinality c (k, n) order by n),
    array[pg_temp.ef(d, d - 1, 'ingresos.total'), pg_temp.ef(d, d - 1, 'costos.total'), pg_temp.ef(d, d - 1, 'gastos.total'), pg_temp.ef(d, d - 1, 'excedente')],
    format('%s: ingresos, costos, gastos y excedente del día como en estados financieros', d))
from unnest(array['2027-01-01', '2027-06-01', '2027-06-02', '2027-12-31']::date[]) d;
select is((pg_temp.r(d) -> 'libros' ->> 'excedente_mes')::numeric, pg_temp.ef(d, date_trunc('month', d)::date - 1, 'excedente'), format('%s: y el del mes', d))
from unnest(array['2027-01-01', '2027-06-30', '2027-12-31']::date[]) d;
select is(pg_temp.r('2027-01-01') ->> 'cierra', 'false', 'solo asientos manuales: no se cierra');
select is(pg_temp.r('2027-12-31') -> 'libros' ->> 'ingresos', '19.00', 'el cierre, su reversión y el traspaso de plan no cuentan');

-- ============================================================ quién puede
grant execute on all functions in schema pg_temp to authenticated;
grant select on quien to authenticated;
set local role authenticated;
select pg_temp.como('ADM');
select lives_ok($$select public.resumen_dia()$$, 'Administración lo ve');
select pg_temp.como('AUX');
select throws_ok('select public.resumen_dia()', '42501', null, 'AUX no lo ve');
select pg_temp.como('SEC');
select throws_ok('select public.resumen_dia()', '42501', null, 'SEC no lo ve');
select pg_temp.como('VEN');
select throws_ok('select public.resumen_dia()', '42501', null, 'VEN no lo ve');
select pg_temp.como('FIS');
select throws_ok('select public.resumen_dia()', '42501', null, 'FIS no lo ve');
reset role;
select ok(not has_function_privilege('anon', 'public.resumen_dia(date, date)', 'execute'), 'sin sesión tampoco');

select * from finish();
rollback;
