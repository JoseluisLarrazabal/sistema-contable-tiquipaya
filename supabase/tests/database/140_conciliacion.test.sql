begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(65);

-- Se rinde solo lo que salió de caja o viene de la apertura (226); aquí se prueba el resto de la rendición con deudas sin efectivo.
create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as 'select true';

-- CONC-01 (docs/plan-conciliacion.md): auxiliares contra el libro. Todo ficticio. El «hoy» lo mueve cada paso (test.hoy), así los movimientos
-- quedan en días distintos usando las vías reales. Las diferencias salen de funciones internas del sistema (operar sin contabilizar, asiento
-- directo) y, donde ninguna vía las permite, alterando datos como dueño dentro de esta transacción (marcado «ALTERADO»).
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-06-01')::date $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('SEC', 'a0000000-0000-0000-0000-0000000000e1', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001'),
  ('nadie', 'a0000000-0000-0000-0000-0000000000ff', null);
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien where org is not null;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2027-07-01', 'a0000000-0000-0000-0000-00000000000a');
create temp table modelo (codigo text, nombre text, nat text, clase text, aux boolean, moneda text);
insert into modelo values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'), ('10', 'Caja de ahorro USD', 'deudora', 'activo', false, 'USD'),
  ('11', 'Caja Bs', 'deudora', 'activo', false, 'BOB'), ('12', 'Caja de ahorro Bs', 'deudora', 'activo', false, 'BOB'),
  ('13', 'Caja USD', 'deudora', 'activo', false, 'USD'), ('14', 'Banco Uno', 'deudora', 'activo', false, 'BOB'),
  ('15', 'Por cobrar Bs', 'deudora', 'activo', true, 'BOB'), ('16', 'Por cobrar USD', 'deudora', 'activo', true, 'USD'),
  ('17', 'Inventario panters', 'deudora', 'activo', false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB'), ('21', 'Por pagar', 'acreedora', 'pasivo', true, 'BOB'),
  ('22', 'Ahorro de socios', 'acreedora', 'pasivo', false, 'BOB'), ('23', 'Ahorro de socios USD', 'acreedora', 'pasivo', true, 'USD'),
  ('25', 'Ahorro de socios (plan nuevo)', 'acreedora', 'pasivo', false, 'BOB'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB'), ('31', 'Saldos de apertura', 'acreedora', 'patrimonio', false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'), ('41', 'Ingresos varios', 'acreedora', 'ingreso', false, 'BOB'),
  ('42', 'Ganancia de cambio', 'acreedora', 'ingreso', false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, 'BOB'), ('51', 'Gastos varios', 'deudora', 'gasto', false, 'BOB'),
  ('52', 'Costo de materiales', 'deudora', 'gasto', false, 'BOB'), ('53', 'Pérdida de cambio', 'deudora', 'gasto', false, 'BOB');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, m.moneda
from app.plan_cuentas p cross join modelo m order by length(m.codigo), m.codigo;

select public.guardar_tipo_cambio(d, 7, 'BCB', 'comunicado de prueba') from unnest(array['2027-06-01']::date[]) d;
select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'RC', 'TR']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_caja('AUS', 'Caja de ahorro USD', 'ahorro', 'USD', '10');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.marcar_cuenta_deuda('15', 'cobrar');
select public.marcar_cuenta_deuda('16', 'cobrar');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select public.guardar_regla('AHORRO', 'entrada', 'USD', '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"23","importe":"total","persona":true}]');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_concepto('EGR', 'Gasto', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('EGR', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('TRAS', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('TRAS', 'salida', null, '2027-01-01',
  '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01',
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');

create temp table ids (k text primary key, v uuid);
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Quispe', '7654321', 'natural');
create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(pg_temp.id(p), pg_temp.id('lin'), date '2027-01-01') from unnest(array['juan', 'ana']) p;
select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":35,"cuenta_inventario":"17","cuenta_venta":"41","cuenta_costo":"52"}');

-- ============================================================ lectura
create temp table r (j jsonb);
-- Conciliar a una fecha (nula = hoy) y guardar el resultado.
create function pg_temp.con(p_corte date default null) returns void language sql as $$
  delete from r; insert into r select public.conciliacion(p_corte) $$;
create function pg_temp.cta(p_codigo text) returns jsonb language sql as $$
  select c from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c where c ->> 'codigo' = p_codigo $$;
-- libro / detalle / diferencia
create function pg_temp.s(p_codigo text) returns text language sql as $$
  select concat_ws(' / ', c ->> 'libro', c ->> 'detalle', c ->> 'diferencia') from pg_temp.cta(p_codigo) c $$;
create function pg_temp.usd(p_codigo text) returns text language sql as $$
  select concat_ws(' / ', c ->> 'libro_me', c ->> 'detalle_me', c ->> 'diferencia_me') from pg_temp.cta(p_codigo) c $$;
-- causa:importe[:persona|deuda] de cada movimiento listado.
create function pg_temp.m(p_codigo text) returns text language sql as $$
  select coalesce(string_agg(concat_ws(':', m ->> 'causa', m ->> 'importe', split_part(m ->> 'persona', ' ', 1)), ', '
                             order by m ->> 'causa', (m ->> 'importe')::numeric), '')
  from jsonb_array_elements(pg_temp.cta(p_codigo) -> 'movimientos') m $$;
create function pg_temp.mal() returns text language sql as $$
  select coalesce(string_agg(c ->> 'codigo', ' ' order by c ->> 'codigo'), '')
  from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c where not (c ->> 'coincide')::boolean $$;
-- El invariante del plan, en cada cuenta: diferencia = libro - detalle = explicado + sin explicar, y explicado = listados + los que faltan.
create function pg_temp.suma_bien() returns boolean language sql as $$
  select coalesce(bool_and(
       (c ->> 'diferencia')::numeric = (c ->> 'libro')::numeric - (c ->> 'detalle')::numeric
   and (c ->> 'diferencia')::numeric = (c ->> 'explicado')::numeric + (c ->> 'sin_explicar')::numeric
   and (c ->> 'explicado')::numeric = (c ->> 'faltan_importe')::numeric
         + (select coalesce(sum((m ->> 'importe')::numeric), 0) from jsonb_array_elements(c -> 'movimientos') m)
   and coalesce((c ->> 'diferencia_me')::numeric, 0) = coalesce((c ->> 'explicado_me')::numeric, 0) + coalesce((c ->> 'sin_explicar_me')::numeric, 0)), true)
  from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c $$;

-- ============================================================ sin movimientos, apertura y operaciones normales
select pg_temp.con();
select is((select j ->> 'cuentas' || '/' || (j ->> 'diferencias') from r), '0/0', 'sin movimientos no hay nada que comparar');

create temp table carga (k text primary key, j jsonb);
create function pg_temp.apertura(p_k text, p_filas jsonb) returns void language plpgsql as $$
declare
  v jsonb := jsonb_build_object('fecha', app.hoy('aaaaaaaa-0000-0000-0000-000000000001'), 'puente', '31',
    'filas', (select jsonb_agg(x.value || jsonb_build_object('fila', x.ordinality + 1) order by x.ordinality) from jsonb_array_elements(p_filas) with ordinality x));
begin
  insert into carga values (p_k, public.registrar_apertura(p_k, v, public.revisar_apertura(v) ->> 'revision'));
  perform pg_temp.flush();
end $$;
select pg_temp.apertura('ap1', '[
  {"tipo":"caja","codigo":"ING","debe":"1000"}, {"tipo":"caja","codigo":"IUS","dolares":"100"},
  {"tipo":"ahorro","persona":"S-001","haber":"300"}, {"tipo":"ahorro","persona":"S-002","dolares":"10"},
  {"tipo":"deuda","codigo":"15","persona":"S-001","debe":"200"}, {"tipo":"deuda","codigo":"16","persona":"S-001","dolares":"50"},
  {"tipo":"deuda","codigo":"21","persona":"S-002","haber":"150"}]');
select pg_temp.con();
select is(pg_temp.mal(), '', 'la apertura coincide');
select is(pg_temp.s('11') || ' | ' || pg_temp.s('22') || ' | ' || pg_temp.usd('23') || ' | ' || pg_temp.s('15') || ' | ' || pg_temp.usd('16') || ' | ' || pg_temp.s('21'),
  '1000.00 / 1000.00 / 0.00 | 300.00 / 300.00 / 0.00 | 10.00 / 10.00 / 0.00 | 200.00 / 200.00 / 0.00 | 50.00 / 50.00 / 0.00 | 150.00 / 150.00 / 0.00',
  'saldos de la apertura: caja, ahorro (Bs y USD) y deudas');

-- 02-jun: un día normal de operaciones por las RPC del sistema.
select pg_temp.dia('2027-06-02');
select public.guardar_tipo_cambio('2027-06-02', 7, 'BCB', 'comunicado de prueba');
create function pg_temp.ahorro(p_k text, p_quien text, p_importe numeric, p_moneda text default 'BOB') returns void language plpgsql as $$
begin
  insert into ids values (p_k, (public.registrar_ahorro(p_k, jsonb_build_object('persona_id', pg_temp.id(p_quien), 'importe', p_importe, 'moneda', p_moneda)) ->> 'operacion_id')::uuid);
  perform pg_temp.flush();
end $$;
select pg_temp.ahorro('a1', 'juan', 50);
select pg_temp.ahorro('a2', 'ana', 5, 'USD');
select public.registrar_ingreso('ing1', '{"concepto":"LIBRE","importe":500,"pagador":"X","glosa":"venta","fondo":null}');
select public.registrar_traspaso('t1', '{"origen":"ING","destino":"BN1","importe":100,"referencia":"boleta 1","glosa":"depósito"}', false);
select public.registrar_traspaso('t2', '{"origen":"ING","destino":"IUS","importe":69.6,"recibido":10,"glosa":"cambio"}', false);
-- Deudas: préstamo nuevo, cobro parcial, cobro en bolivianos de una deuda en dólares, deuda sin efectivo y rendición.
insert into ids select 'd1', (public.crear_obligacion_efectivo('d1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '15', 'caja', 'ING', 'importe', 80,
  'persona_id', pg_temp.id('ana'), 'descripcion', 'préstamo')) ->> 'obligacion_id')::uuid;
select public.cobrar_pagar_obligacion('c1', jsonb_build_object('obligacion_id', pg_temp.id('d1'), 'caja', 'ING', 'importe', 30));
select public.cobrar_pagar_obligacion('c2', jsonb_build_object('obligacion_id', (select id from app.obligacion where cuenta_codigo = '16'), 'caja', 'ING', 'importe', 140, 'tc_real', 7));
insert into ids select 'd2', (public.crear_obligacion_sin_efectivo('d2', jsonb_build_object('tipo', 'cobrar', 'cuenta', '15', 'moneda', 'BOB', 'importe', 60,
  'persona_id', pg_temp.id('juan'), 'descripcion', 'multa', 'contrapartida', jsonb_build_object('cuenta', '31'))) ->> 'obligacion_id')::uuid;
select public.rendir_condonar_obligacion('r1', jsonb_build_object('obligacion_id', pg_temp.id('d2'), 'clase', 'rendicion', 'glosa', 'rebaja acordada',
  'lineas', '[{"cuenta":"31","importe":10,"comprobante":"acta 1"}]'::jsonb));
-- Materiales: compra al contado, compra al crédito y venta.
select public.comprar_articulos('co1', '{"forma":"contado","respaldo":"F-1","lineas":[{"articulo":"PANTER","cantidad":10,"importe":200}]}');
select public.comprar_articulos('co2', jsonb_build_object('forma', 'credito', 'persona_id', pg_temp.id('ana'), 'cuenta', '21',
  'lineas', '[{"articulo":"PANTER","cantidad":5,"importe":100}]'::jsonb));
insert into ids select 'v1', (public.vender('v1', '{"lineas":[{"articulo":"PANTER","cantidad":3}],"total":105}') ->> 'operacion_id')::uuid;
select pg_temp.flush();

select pg_temp.con();
select is(pg_temp.mal(), '', 'un día normal: todo coincide');
select is(pg_temp.s('22') || ' | ' || pg_temp.s('23') || ' | ' || pg_temp.usd('23'), '350.00 / 350.00 / 0.00 | 105.00 / 105.00 / 0.00 | 15.00 / 15.00 / 0.00', 'ahorro por moneda');
select is(pg_temp.s('16') || ' | ' || pg_temp.usd('16'), '210.00 / 210.00 / 0.00 | 30.00 / 30.00 / 0.00', 'deuda en dólares cobrada en bolivianos');
select is(pg_temp.usd('13') || ' | ' || pg_temp.usd('10'), '110.00 / 110.00 / 0.00 | 15.00 / 15.00 / 0.00', 'cajas en dólares');
select is(pg_temp.s('17'), '240.00 / 240.00 / 0.00', 'materiales: dos compras y una venta');
select is((pg_temp.cta('11') ->> 'detalle')::numeric, (select app.caja_saldo(k.org_id, k.id) from app.caja k where k.codigo = 'ING'),
  'la caja sale de app.caja_saldo');
select is((pg_temp.cta('15') ->> 'detalle')::numeric, (select sum(s.bs) from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s where d.cuenta_codigo = '15'),
  'por cobrar = suma de los saldos de sus deudas');
select is((pg_temp.cta('22') ->> 'detalle')::numeric, (select sum(s.saldo) from unnest(array[pg_temp.id('juan'), pg_temp.id('ana')]) p
  cross join lateral public.ahorro_de_persona(p) s where s.moneda = 'BOB'), 'ahorro = suma de lo que dice la pantalla de cada socio');
select is((select sum((c ->> 'libro')::numeric) from unnest(array['11','12','13','14','10','15','16','17']) k, pg_temp.cta(k) c),
  (select sum((c ->> 'fin_deudor')::numeric - (c ->> 'fin_acreedor')::numeric)
   from jsonb_array_elements(public.sumas_y_saldos('2027-01-01', '2027-06-02') -> 'cuentas') c where c ->> 'codigo' in ('10','11','12','13','14','15','16','17')),
  'el lado del libro es el de Sumas y Saldos');
select is((select string_agg(g ->> 'grupo', ' ' order by n) from r, jsonb_array_elements(r.j -> 'grupos') with ordinality x (g, n)),
  'ahorro deudas materiales cajas', 'grupos en el orden del plan');
select pg_temp.con('2027-05-31');
select is((select j ->> 'cuentas' || '/' || (j ->> 'diferencias') from r), '0/0', 'corte anterior a todo: nada');
select pg_temp.con('2027-06-01');
select is(pg_temp.s('22') || pg_temp.mal(), '300.00 / 300.00 / 0.00', 'corte del primer día: sin lo del segundo, y coincide');

-- ============================================================ anulaciones completas, en otra fecha
select pg_temp.dia('2027-06-03');
select public.anular_recibos(array[pg_temp.id('a1'), pg_temp.id('v1')], 'error de registro');
select public.anular_asiento_obligacion((select asiento_id from app.obligacion_movimiento where obligacion_id = pg_temp.id('d2') and clase = 'aplicacion'), 'error de registro');
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.mal() || pg_temp.s('22') || ' | ' || pg_temp.s('17'), '300.00 / 300.00 / 0.00 | 300.00 / 300.00 / 0.00', 'anuladas en los dos lados: coincide');
select pg_temp.con('2027-06-02');
select is(pg_temp.mal() || pg_temp.s('22') || ' | ' || pg_temp.s('17'), '350.00 / 350.00 / 0.00 | 240.00 / 240.00 / 0.00', 'y el corte anterior a la anulación también');

-- Una carga de apertura anulada no deja rastro.
select pg_temp.apertura('ap2', '[{"tipo":"ahorro","persona":"S-002","haber":"40"}, {"tipo":"deuda","codigo":"15","persona":"S-002","debe":"25"}]');
select public.anular_apertura((select (j ->> 'id')::uuid from carga where k = 'ap2'), 'error de carga');
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.mal(), '', 'apertura anulada: coincide');

-- ============================================================ pendiente de contabilizar (app.registrar_operacion sin contabilizar)
create function pg_temp.pendiente(p_k text, p_importe numeric, p_moneda text default 'BOB') returns void language sql as $$
  insert into ids values (p_k, app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object('idempotency_key', p_k, 'sentido', 'entrada',
    'caja', case p_moneda when 'BOB' then 'AHO' else 'AUS' end, 'persona_id', pg_temp.id('juan'), 'tc', case p_moneda when 'USD' then 7 end,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'importe', p_importe)))), false)) $$;
select pg_temp.dia('2027-06-04');
select public.guardar_tipo_cambio('2027-06-04', 7, 'BCB', 'comunicado de prueba');
select pg_temp.pendiente('p1', 30);
select pg_temp.pendiente('p2', 2, 'USD');
select pg_temp.con();
select is(pg_temp.mal(), '10 12 22 23', 'pendiente: difieren la caja de ahorro y la cuenta de ahorro');
select is(pg_temp.s('22') || ' · ' || pg_temp.m('22') || ' · ' || pg_temp.m('12'), '300.00 / 330.00 / -30.00 · sin_asiento:-30.00:Juan · sin_asiento:-30.00:Juan',
  'es una diferencia explicada, con socio e importe');
select is(pg_temp.s('23') || ' · ' || pg_temp.usd('23') || ' · ' || pg_temp.usd('10'), '105.00 / 119.00 / -14.00 · 15.00 / 17.00 / -2.00 · 15.00 / 17.00 / -2.00',
  'en dólares, la diferencia sale en dólares y en bolivianos');
select ok((select m ->> 'recibo' like 'AH %' and m ->> 'fecha' = '2027-06-04' and m ->> 'operacion_id' = pg_temp.id('p1')::text and not m ? 'asiento'
  from jsonb_array_elements(pg_temp.cta('22') -> 'movimientos') m), 'nombra el recibo y la fecha');
select ok(pg_temp.suma_bien(), 'las diferencias explicadas suman el total');
select pg_temp.con('2027-06-03');
select is(pg_temp.mal(), '', 'corte anterior al pendiente: coincide');
select public.contabilizar_pendientes();
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.mal(), '', 'contabilizado, coincide');

-- Anulado antes de contabilizarse: ninguno de los dos está en el libro y juntos suman cero.
select pg_temp.pendiente('p3', 12);
select app.anular_operacion(pg_temp.id('p3'), '2027-06-04', 'error de registro', false);
select pg_temp.con();
select is(pg_temp.mal() || pg_temp.s('22'), '330.00 / 330.00 / 0.00', 'anulado sin contabilizar: no es una diferencia');

-- ============================================================ anulación registrada en un solo lado
select pg_temp.ahorro('a3', 'ana', 40);
select pg_temp.dia('2027-06-05');
select app.anular_operacion(pg_temp.id('a3'), '2027-06-05', 'error de registro', false);
select pg_temp.con();
select is(pg_temp.s('22') || ' · ' || pg_temp.m('22') || ' · ' || pg_temp.m('12'), '370.00 / 330.00 / 40.00 · anulacion:40.00:Ana · anulacion:40.00:Ana',
  'anulación sin asiento');
select pg_temp.con('2027-06-04');
select is(pg_temp.mal(), '', 'antes de la anulación, coincide');
select public.contabilizar_pendientes();
select pg_temp.flush();
-- Lo mismo con una venta: el material ya volvió y el libro no.
insert into ids select 'v2', (public.vender('v2', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":35}') ->> 'operacion_id')::uuid;
select app.anular_operacion(pg_temp.id('v2'), '2027-06-05', 'error de registro', false);
select pg_temp.con();
select is(pg_temp.s('17') || ' · ' || pg_temp.m('17') || ' · ' || pg_temp.mal(), '280.00 / 300.00 / -20.00 · anulacion:-20.00 · 11 17', 'en materiales y en la caja');
select ok((select m ->> 'articulo' = 'PANTER' and m ->> 'articulos' = 'Panter' from jsonb_array_elements(pg_temp.cta('17') -> 'movimientos') m), 'nombra el artículo');
select public.contabilizar_pendientes();
select pg_temp.flush();

-- ============================================================ línea del libro sin socio (asiento directo) y su reversión
select pg_temp.dia('2027-06-06');
insert into ids select 'ss', app.crear_asiento('2027-06-06', 'ajuste', 'sin socio', '[{"cuenta":"51","debe":15},{"cuenta":"22","haber":15}]');
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.s('22') || ' · ' || pg_temp.m('22'), '345.00 / 330.00 / 15.00 · sin_socio:15.00', 'línea sin socio');
select ok((select m ->> 'asiento' is not null and m ->> 'cuenta_id' is not null and not m ? 'recibo' from jsonb_array_elements(pg_temp.cta('22') -> 'movimientos') m),
  'nombra el asiento');
select app.revertir_asiento(pg_temp.id('ss'), '2027-06-06', 'reversión');
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.mal(), '', 'asiento y reversión solo en el libro: se cancelan');

-- Sale plata de la caja de ahorro a nombre del socio sin tocar su cuenta de ahorro (regla de gasto): la pantalla del socio baja y el libro no.
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'g1', 'sentido', 'salida', 'caja', 'AHO', 'persona_id', pg_temp.id('juan'),
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGR', 'importe', 8))));
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.s('22') || ' · ' || pg_temp.m('22') || ' · ' || pg_temp.mal(), '330.00 / 322.00 / 8.00 · sin_linea:8.00:Juan · 22', 'falta en el libro');
select app.anular_operacion((select id from app.operacion where idempotency_key = 'g1'), '2027-06-06', 'error de registro');
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.mal(), '', 'anulado en los dos lados, vuelve a coincidir');

-- ============================================================ tope de movimientos
select pg_temp.pendiente('t' || n, n) from generate_series(1, 25) n;
select pg_temp.con();
select is((select (c ->> 'causas') || '/' || jsonb_array_length(c -> 'movimientos') || '/' || (c ->> 'faltan') || '/' || (c ->> 'diferencia')
  from pg_temp.cta('22') c), '25/20/5/-325.00', 'lista 20 y dice cuántos faltan');
select ok(pg_temp.suma_bien(), 'con tope, listados + faltantes = total');
select public.contabilizar_pendientes();
select pg_temp.flush();

-- ============================================================ traspaso de plan: el ahorro cambia de cuenta
-- Antes: un ahorro anulado sin contabilizar cuando la regla ya apunta a otra cuenta. La anulación va a la cuenta del original.
select pg_temp.dia('2027-06-29');
select pg_temp.pendiente('pc', 9);
select pg_temp.dia('2027-06-30');
-- Hoy la cuenta no se cambia con ahorro por devolver (AHO-03); la conciliación tiene que leer igual una regla que ya cambió.
create or replace function app.ahorro_cuenta_fija(p_concepto uuid, p_moneda text, p_desde date, p_lineas jsonb) returns void language sql as $$ select $$;
select public.guardar_regla('AHORRO', 'entrada', null, '2027-06-30',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"25","importe":"total","persona":true}]');
select app.anular_operacion(pg_temp.id('pc'), '2027-06-30', 'error de registro', false);
select pg_temp.con();
select is(pg_temp.mal(), '', 'anulado sin contabilizar con cambio de regla entre medio: no es una diferencia');
select pg_temp.dia('2027-07-01');
select public.guardar_tipo_cambio('2027-07-01', 7, 'BCB', 'comunicado de prueba');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-07-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"25","importe":"total","persona":true}]');
create temp table saldos as
  select l.persona_id, sum(l.haber - l.debe) as s from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
  where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = '22' group by l.persona_id having sum(l.haber - l.debe) <> 0;
select app.crear_asiento('2027-07-01', 'traspaso_plan', 'cambio de plan', (
  select jsonb_agg(x) from saldos s cross join lateral (values
    (jsonb_build_object('plan', 'v0', 'cuenta', '22', 'debe', s.s, 'persona_id', s.persona_id)),
    (jsonb_build_object('plan', 'v1', 'cuenta', '25', 'haber', s.s, 'persona_id', s.persona_id))) v (x)));
select pg_temp.ahorro('a4', 'juan', 20);
select pg_temp.con();
select is(pg_temp.mal() || pg_temp.s('22') || ' | ' || pg_temp.s('25'), '0.00 / 0.00 / 0.00 | 675.00 / 675.00 / 0.00',
  'el saldo pasa de una cuenta de ahorro a la otra en los dos lados');
-- Un traspaso que saca el saldo del grupo sí es una diferencia.
insert into ids select 'tp', app.crear_asiento('2027-07-01', 'traspaso_plan', 'mal traspaso',
  '[{"plan":"v1","cuenta":"25","debe":50},{"plan":"v1","cuenta":"41","haber":50}]');
select pg_temp.flush();
select pg_temp.con();
select is(pg_temp.s('25') || ' · ' || pg_temp.m('25'), '625.00 / 675.00 / -50.00 · sin_socio:-50.00', 'traspaso que saca saldo de ahorro');
select app.revertir_asiento(pg_temp.id('tp'), '2027-07-01', 'reversión');
select pg_temp.flush();

-- Un traspaso que no saca saldo del grupo pero pierde el socio, lo cambia o pierde los dólares tampoco coincide.
create function pg_temp.traspaso(p_lineas jsonb) returns void language plpgsql as $$
begin
  insert into ids values ('tx', app.crear_asiento('2027-07-01', 'traspaso_plan', 'mal traspaso', p_lineas))
  on conflict (k) do update set v = excluded.v;
  perform pg_temp.flush();
  perform pg_temp.con();
end $$;
create unique index on ids (k);
create function pg_temp.lin(p_cuenta text, p_lado text, p_quien text, p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('plan', 'v1', 'cuenta', p_cuenta, p_lado, 14, 'persona_id', pg_temp.id(p_quien))) || p_mas $$;
create function pg_temp.deshacer() returns void language plpgsql as $$
begin perform app.revertir_asiento(pg_temp.id('tx'), '2027-07-01', 'reversión'); perform pg_temp.flush(); end $$;
select pg_temp.traspaso(jsonb_build_array(pg_temp.lin('25', 'debe', 'juan'), pg_temp.lin('25', 'haber', null)));
select is(pg_temp.mal() || ' · ' || pg_temp.m('25'), '25 · sin_socio:14.00, solo_libro:-14.00:Juan', 'traspaso que pierde el socio');
select pg_temp.deshacer();
select pg_temp.traspaso(jsonb_build_array(pg_temp.lin('25', 'debe', 'juan'), pg_temp.lin('25', 'haber', 'ana')));
select is(pg_temp.mal() || ' · ' || pg_temp.m('25'), '25 · solo_libro:-14.00:Juan, solo_libro:14.00:Ana', 'traspaso que cambia de socio');
select pg_temp.deshacer();
select pg_temp.traspaso(jsonb_build_array(pg_temp.lin('23', 'debe', 'ana', '{"importe_me":2,"tc":7}'), pg_temp.lin('25', 'haber', 'ana')));
select is(pg_temp.mal() || ' · ' || pg_temp.m('23') || ' · ' || pg_temp.m('25'), '23 25 · solo_libro:-14.00:Ana · solo_libro:14.00:Ana', 'traspaso que pierde los dólares');
select pg_temp.deshacer();
select pg_temp.con();
select is(pg_temp.mal(), '', 'revertidos, vuelve a coincidir');

-- ============================================================ lo que ninguna vía permite (ALTERADO como dueño, solo en esta prueba)
alter table app.asiento_linea disable trigger inmutable;
alter table app.inventario_movimiento disable trigger inmutable;
-- Importe distinto entre la operación y su asiento.
update app.asiento_linea l set haber = l.haber + 5 from app.asiento a
  where a.id = l.asiento_id and a.operacion_id = pg_temp.id('a4') and l.haber > 0;
select pg_temp.con();
select is(pg_temp.s('25') || ' · ' || pg_temp.m('25'), '680.00 / 675.00 / 5.00 · importe:5.00:Juan', 'ALTERADO: importe distinto');
-- La línea pasa a otro socio.
update app.asiento_linea l set haber = l.haber - 5, persona_id = pg_temp.id('ana') from app.asiento a
  where a.id = l.asiento_id and a.operacion_id = pg_temp.id('a4') and l.haber > 0;
select pg_temp.con();
select is(pg_temp.s('25') || ' · ' || pg_temp.m('25'), '675.00 / 675.00 / 0.00 · sin_linea:-20.00:Juan, solo_libro:20.00:Ana', 'ALTERADO: anotado a otro socio');
select is(pg_temp.mal(), '25', 'aunque el total cuadre, la cuenta no coincide');
update app.asiento_linea l set persona_id = pg_temp.id('juan') from app.asiento a
  where a.id = l.asiento_id and a.operacion_id = pg_temp.id('a4') and l.haber > 0;
-- Línea de una deuda sin su deuda.
update app.asiento_linea l set obligacion_id = null from app.asiento a
  where a.id = l.asiento_id and l.obligacion_id = pg_temp.id('d1') and a.operacion_id is not null and l.haber > 0;
select pg_temp.con();
select is(pg_temp.m('15'), 'sin_deuda:-30.00, sin_linea:30.00:Ana', 'ALTERADO: línea sin deuda');
select ok((select bool_and(m ->> 'deuda' like 'CXC-%' and m ->> 'obligacion_id' = pg_temp.id('d1')::text) from jsonb_array_elements(pg_temp.cta('15') -> 'movimientos') m
  where m ->> 'causa' = 'sin_linea'), 'nombra la deuda');
-- El valor guardado de un artículo no es la suma de sus movimientos: nada lo explica y se ve.
update app.existencia set valor = valor + 7;
select pg_temp.con();
select is((select concat_ws(' ', c ->> 'diferencia', c ->> 'explicado', c ->> 'sin_explicar', c ->> 'causas') from pg_temp.cta('17') c),
  '-7.00 0 -7.00 0', 'ALTERADO: sin explicar, nunca se esconde');
select pg_temp.con('2027-07-01');
select ok(pg_temp.suma_bien(), 'explicadas + sin explicar = total, también con varias a la vez');
-- Un movimiento de inventario con otro valor: eso sí tiene nombre.
update app.existencia set valor = valor - 7;
update app.inventario_movimiento set valor = valor + 3 where clase = 'compra' and operacion_id is not null;
select pg_temp.con();
select is((select concat_ws(' ', c ->> 'diferencia', pg_temp.m('17'), c ->> 'sin_explicar') from pg_temp.cta('17') c),
  '0.00 importe:-3.00 3.00', 'ALTERADO: el movimiento se nombra y lo que el saldo guardado no refleja queda sin explicar');
select ok(pg_temp.suma_bien(), 'y sigue sumando');

-- La regla del ahorro apunta a una cuenta que no está en el plan: lo pendiente va ahí y tiene que verse.
select pg_temp.dia('2027-07-02');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-07-02',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"25","importe":"total","persona":true}]');
alter table app.regla_linea disable trigger user;
update app.regla_linea l set cuenta_codigo = '29' from app.regla_contable r
  where r.id = l.regla_id and r.vigente_desde = '2027-07-02' and l.lado = 'haber';
create temp table antes as select (public.conciliacion() ->> 'diferencias')::int as n;
select pg_temp.pendiente('px', 6);
select pg_temp.con();
select is(concat_ws(' · ', pg_temp.s('29'), pg_temp.m('29'), (select (j ->> 'diferencias')::int - a.n from r, antes a)),
  '0 / 6.00 / -6.00 · sin_asiento:-6.00:Juan · 2', 'ALTERADO: cuenta fuera del plan, se ve y se cuenta (con la de la caja)');

-- ============================================================ fecha y permisos
select throws_ok($$select public.conciliacion('2027-07-03')$$, 'P0001', 'la fecha de corte no puede ser posterior a hoy', 'corte futuro');
select throws_ok($$select public.conciliacion('infinity')$$, 'P0001', 'la fecha de corte no es válida', 'corte infinito');
select ok(not has_function_privilege('anon', 'public.conciliacion(date)', 'execute') and has_function_privilege('authenticated', 'public.conciliacion(date)', 'execute'),
  'anon no la ejecuta');
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
grant execute on function pg_temp.como(text), pg_temp.err(text) to authenticated;
create function pg_temp.rol(p text) returns text language plpgsql as $$
begin perform pg_temp.como(p); return pg_temp.err('select public.conciliacion()'); end $$;
grant execute on function pg_temp.rol(text) to authenticated;
set local role authenticated;
select is(pg_temp.rol(rol), case when rol in ('ADM', 'CON') then 'ok' else '42501' end, 'rol ' || rol)
from quien where rol <> 'ADM-B' order by rol;
select pg_temp.como('ADM-B');
select is((select j ->> 'cuentas' from public.conciliacion() j), '0', 'otra organización no ve nada de la primera');
reset role;

select * from finish();
rollback;
