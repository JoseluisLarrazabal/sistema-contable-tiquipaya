begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(51);

-- Se rinde solo lo que salió de caja o viene de la apertura (226); aquí se prueba el resto de la rendición con deudas sin efectivo.
create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as 'select true';

-- CTB-07 (docs/plan-cambio-plan.md): los saldos pasan de un plan ficticio a otro y todo coincide antes y después. El «hoy» lo mueve cada paso.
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
-- Ayudante: con un plan activo, cambiarlo pide el permiso que da el servidor (lo prueba 206).
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol in ('ADM', 'CON');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', null, null);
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
  ('43', 'Ingresos varios (código nuevo)', 'acreedora', 'ingreso', false, 'BOB'), ('54', 'Gastos varios (código nuevo)', 'deudora', 'gasto', false, 'BOB'),
  ('52', 'Costo de materiales', 'deudora', 'gasto', false, 'BOB'), ('53', 'Pérdida de cambio', 'deudora', 'gasto', false, 'BOB'),
  ('55', 'Pérdida de cambio (código nuevo)', 'deudora', 'gasto', false, 'BOB');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, m.moneda
from app.plan_cuentas p cross join modelo m
where m.codigo <> all (case p.codigo when 'v0' then array['43', '54', '55'] else array['41', '51', '53'] end) order by length(m.codigo), m.codigo;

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


-- ============================================================ ayudas
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.plan(p text) returns uuid language sql as $$ select id from app.plan_cuentas where codigo = p and org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
-- Saldo por cuenta, socio, fondo y deuda, en bolivianos y en dólares: lo que ve un auxiliar. Los códigos que cambian se leen con el nuevo.
create function pg_temp.auxiliares(p_plan text default null) returns jsonb language sql as $$
  select jsonb_object_agg(x.k, x.v) from (
    select concat_ws('|', case c.codigo when '41' then '43' when '51' then '54' when '53' then '55' else c.codigo end, l.persona_id, l.centro_costo_id, l.obligacion_id) as k,
           sum(l.debe - l.haber) || '/' || sum(case when l.debe > 0 then coalesce(l.importe_me, 0) else -coalesce(l.importe_me, 0) end) as v
    from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.plan_cuentas p on p.id = c.plan_id
    where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and (p_plan is null or p.codigo = p_plan)
    group by 1 having sum(l.debe - l.haber) <> 0) x $$;

-- ============================================================ antes de cambiar
select public.registrar_egreso('eg1', '{"concepto":"EGR","importe":40,"beneficiario":"X","glosa":"útiles","caja":"ING","respaldo":"F-9"}');
select pg_temp.flush();
select is(public.cambio_plan(), null, 'con un solo plan activo no hay nada que pasar');
savepoint reuso;
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, moneda) select org_id, id, '41', 'Comisiones pagadas', 'deudora', 'gasto', true, 'BOB' from app.plan_cuentas where codigo = 'v1';
select matches(pg_temp.err($$select public.activar_plan(pg_temp.plan('v1'), '2027-07-01')$$), '^P0001: Estos códigos ya se usaron para otra cosa en un plan anterior: 41', 'un código usado no cambia de clase en el plan nuevo');
rollback to reuso;
select public.activar_plan(pg_temp.plan('v1'), '2027-07-01');
select is((select concat_ws(' ', j ->> 'codigo', j ->> 'rige', j ->> 'faltan', (select string_agg(x ->> 'codigo', ',') from jsonb_array_elements(j -> 'cambian') x)) from public.cambio_plan() j),
  'v1 false 3 41,51,53', 'avisa antes: tres cuentas no están en el plan nuevo');
select matches(pg_temp.err($$select public.traspasar_saldos_plan(pg_temp.plan('v1'))$$), '^P0001: El plan v1 rige desde el 01/07/2027', 'los saldos no pasan antes de tiempo');
select matches(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v0'), '{"41":"43"}')$$), '^P0001: Las equivalencias son del último plan', 'solo del plan nuevo');
select matches(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"41":"54"}')$$), '^P0001: La cuenta 41 no puede pasar a la 54', 'un ingreso no pasa a un gasto');
select matches(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"41":"4"}')$$), '^P0001: La cuenta 41 no puede pasar a la 4', 'ni a un grupo');
select matches(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"11":"12"}')$$), '^P0001: La cuenta 11 no necesita', 'la que conserva su código no lleva equivalencia');
select is(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"41":"43"}')$$), 'ok', 'equivalencia guardada');
select is(public.cambio_plan() ->> 'faltan', '2', 'quedan dos');

-- La cuenta de una caja conserva su código
savepoint fijas;
update app.cuenta set activa = false where codigo = '11' and plan_id = pg_temp.plan('v1');
select matches(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"11":"17"}')$$), '^P0001: La cuenta 11 es de cajas y bancos', 'una caja no cambia de código');
rollback to fijas;
select is(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"51":"52","53":"55"}')$$), 'ok', 'otra cuenta de gasto sí se acepta como destino');

-- ============================================================ el día del cambio
select pg_temp.dia('2027-07-01');
select public.guardar_tipo_cambio('2027-07-01', 7, 'BCB', 'comunicado de prueba');
select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"51":null}');
select matches(pg_temp.err($$select public.traspasar_saldos_plan(pg_temp.plan('v1'))$$), '^P0001: Faltan equivalencias en el plan nuevo: 51', 'no pasa a medias');
select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"51":"54"}');
-- Antes de pasar los saldos ya se trabajó: un depósito sin diferencia de cambio no usa la cuenta que cambia de código.
select public.registrar_traspaso('t3', '{"origen":"ING","destino":"BN1","importe":20,"referencia":"boleta 2","glosa":"depósito"}', false);
select pg_temp.flush();
select is((select count(*)::int from app.operacion_pendiente), 0, 'el depósito del día del cambio tiene su asiento');

-- Una equivalencia que dejó de servir no se usa
create function pg_temp.pasar() returns text language sql as $$ select pg_temp.err($q$select public.traspasar_saldos_plan(pg_temp.plan('v1')); select pg_temp.flush()$q$) $$;
create function pg_temp.dolares(p_gasta numeric, p_tc numeric) returns void language plpgsql as $$
begin
  perform app.crear_asiento('2027-07-01', 'traspaso_plan', 'x', jsonb_build_array(
    jsonb_build_object('plan', 'v0', 'cuenta', '13', 'haber', round(p_gasta * p_tc, 2), 'importe_me', p_gasta, 'tc', p_tc), jsonb_build_object('plan', 'v0', 'cuenta', '14', 'debe', round(p_gasta * p_tc, 2))));
  perform pg_temp.flush();
end $$;
create function pg_temp.usd13(p_plan text) returns text language sql as $$
  select sum(l.debe - l.haber) || ' / ' || sum(case when l.debe > 0 then l.importe_me else -l.importe_me end) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
  where c.codigo = '13' and c.plan_id = pg_temp.plan(p_plan) $$;
savepoint casos;
update app.cuenta set activa = false where codigo = '43' and plan_id = pg_temp.plan('v1');
select matches(pg_temp.pasar(), '^P0001: Faltan equivalencias en el plan nuevo: 41', 'el destino se apagó: falta elegir otro');
rollback to casos;
insert into app.cierre_config (org_id, cuenta_faltante) values ('aaaaaaaa-0000-0000-0000-000000000001', '51') on conflict (org_id) do update set cuenta_faltante = '51';
select is((select x ->> 'fijo' from public.cambio_plan() j, jsonb_array_elements(j -> 'cambian') x where x ->> 'codigo' = '51'), 'arqueo de caja', 'la cuenta pasó a ser la del arqueo');
select matches(pg_temp.pasar(), '^P0001: Faltan equivalencias en el plan nuevo: 51', 'y ya no cambia de código');
rollback to casos;
-- La 51 se agrega al plan nuevo después de elegirle equivalencia: saldo y movimientos van a la misma cuenta.
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, moneda) select org_id, id, '51', 'Gastos varios', 'deudora', 'gasto', true, 'BOB' from app.plan_cuentas where codigo = 'v1';
select is(pg_temp.pasar(), 'ok', 'pasa con la 51 agregada');
select public.registrar_egreso('eg9', '{"concepto":"EGR","importe":15,"beneficiario":"Y","glosa":"útiles","caja":"ING","respaldo":"F-19"}');
select pg_temp.flush();
select is((select string_agg(c.codigo || ' ' || t.s, ',') from (select cuenta_id, sum(debe - haber) as s from app.asiento_linea group by 1) t join app.cuenta c on c.id = t.cuenta_id
           where c.plan_id = pg_temp.plan('v1') and c.codigo in ('51', '54')), '51 55.00', 'el saldo y el gasto nuevo quedan en la 51');
select is((select count(*)::int from app.plan_equivalencia where origen = '51'), 0, 'la equivalencia que sobra se quita');
rollback to casos;
-- El plan nuevo exige socio y el saldo no lo tiene
alter table app.cuenta disable trigger user;
update app.cuenta set requiere_auxiliar = true where codigo = '31' and plan_id = pg_temp.plan('v1');
alter table app.cuenta enable trigger user;
select matches(pg_temp.pasar(), '^P0001: Faltan equivalencias en el plan nuevo: 31', 'una cuenta que exige socio no recibe un saldo sin socio');
rollback to casos;
-- Dólares que quedan con bolivianos de signo contrario, o casi sin dólares
select pg_temp.dolares(100, 9);
select is(pg_temp.usd13('v0'), '-130.00 / 10.00', 'caja en dólares con bolivianos al revés');
select is(pg_temp.pasar(), 'ok', 'pasa igual');
select is(pg_temp.usd13('v0') || ' y ' || pg_temp.usd13('v1'), '0.00 / 0.00 y -130.00 / 10.00', 'con los mismos dólares y bolivianos');
rollback to casos;
select pg_temp.dolares(109.99, 6);
select is(pg_temp.usd13('v0'), '110.06 / 0.01', 'un centavo de dólar con 110 bolivianos');
select is(pg_temp.pasar(), 'ok', 'también pasa');
select is(pg_temp.usd13('v0') || ' y ' || pg_temp.usd13('v1'), '0.00 / 0.00 y 110.06 / 0.01', 'sin perder nada');
rollback to casos;

select pg_temp.con();
select is(pg_temp.mal(), '', 'antes: cajas, deudas, ahorro y materiales coinciden');
create temp table antes as select pg_temp.auxiliares() as aux, (select j from r) as con, public.estados_financieros() as ef;
create temp table viejos as select a.id, to_jsonb(a) as cabeza, (select jsonb_agg(to_jsonb(l) order by l.n) from app.asiento_linea l where l.asiento_id = a.id) as detalle from app.asiento a;
select is((select concat_ws(' ', j ->> 'fecha', j ->> 'asientos', j ->> 'reglas') from public.traspasar_saldos_plan(pg_temp.plan('v1')) j), '2027-07-01 1 6', 'un asiento con fecha 1 de julio y seis reglas al día');
select is(pg_temp.err('select pg_temp.flush()'), 'ok', 'el asiento balancea y el inventario y las deudas cuadran');
select is(pg_temp.auxiliares('v0'), null, 'el plan viejo queda sin saldos');
select is(pg_temp.auxiliares('v1'), (select aux from antes), 'cada cuenta, socio y deuda tiene el mismo saldo en el plan nuevo, en Bs y en dólares');
select is((select count(*)::int from viejos v join app.asiento s on s.id = v.id and to_jsonb(s) = v.cabeza and (select jsonb_agg(to_jsonb(l) order by l.n) from app.asiento_linea l where l.asiento_id = s.id) = v.detalle),
  (select count(*)::int from viejos), 'los asientos anteriores quedan intactos');
select pg_temp.con();
select is(pg_temp.mal(), '', 'después: todo sigue coincidiendo');
select is((select jsonb_agg(c - 'cuenta_id' order by c ->> 'codigo') from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c),
  (select jsonb_agg(c - 'cuenta_id' order by c ->> 'codigo') from antes, jsonb_array_elements(antes.con -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c), 'con los mismos saldos');
select is(public.estados_financieros() - array['corte', 'avisos', 'activo', 'pasivo', 'patrimonio', 'ingresos', 'costos', 'gastos'],
  (select ef - array['corte', 'avisos', 'activo', 'pasivo', 'patrimonio', 'ingresos', 'costos', 'gastos'] from antes), 'el excedente no cambia');
select is((select concat_ws(' ', e #>> '{activo,total}', e #>> '{pasivo,total}', e #>> '{patrimonio,total}', e #>> '{ingresos,total}', e #>> '{gastos,total}') from public.estados_financieros() e),
  (select concat_ws(' ', ef #>> '{activo,total}', ef #>> '{pasivo,total}', ef #>> '{patrimonio,total}', ef #>> '{ingresos,total}', ef #>> '{gastos,total}') from antes), 'ni los totales del balance');
select is((select j ->> 'con_saldo' || (j ->> 'cambian') from public.cambio_plan() j), '0[]', 'y no queda nada pendiente');
select matches(pg_temp.err($$select public.traspasar_saldos_plan(pg_temp.plan('v1'))$$), '^P0001: No queda ningún saldo', 'un segundo envío no pasa nada');
select matches(pg_temp.err($$select public.guardar_equivalencias_plan(pg_temp.plan('v1'), '{"41":"42"}')$$), '^P0001: La cuenta 41 no necesita', 'la equivalencia usada no se cambia');

-- ============================================================ se sigue trabajando
select public.registrar_ingreso('ing2', '{"concepto":"LIBRE","importe":70,"pagador":"Y","glosa":"venta","fondo":null}');
select public.registrar_egreso('eg2', '{"concepto":"EGR","importe":15,"beneficiario":"Y","glosa":"útiles","caja":"ING","respaldo":"F-10"}');
select public.vender('v2', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":35}');
select public.cobrar_pagar_obligacion('c3', jsonb_build_object('obligacion_id', pg_temp.id('d1'), 'caja', 'ING', 'importe', 20));
select pg_temp.ahorro('a3', 'juan', 25);
select pg_temp.flush();
select is((select count(*)::int from app.operacion_pendiente), 0, 'nada queda sin asiento');
select is((select string_agg(distinct c.codigo, ' ' order by c.codigo) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
           where a.tipo in ('ingreso', 'egreso') and a.fecha = '2027-07-01' and c.clase in ('ingreso', 'gasto')), '43 52 54', 'los cobros y gastos van a los códigos nuevos');
-- Anular un recibo de junio devuelve saldo al plan viejo: se pasa otra vez.
select public.anular_recibos(array[pg_temp.id('a1')], 'error de registro');
select pg_temp.flush();
select is((public.cambio_plan() ->> 'con_saldo')::int, 2, 'la anulación deja dos cuentas con saldo en el plan viejo');
select is((select concat_ws(' ', j ->> 'fecha', j ->> 'asientos', j ->> 'saldos', j ->> 'reglas') from public.traspasar_saldos_plan(pg_temp.plan('v1')) j), '2027-07-01 1 2 0', 'y pasan aparte');
select pg_temp.flush();
select is(pg_temp.auxiliares('v0'), null, 'el plan viejo vuelve a quedar en cero');
select pg_temp.con();
select is(pg_temp.mal(), '', 'todo coincide');
select matches(pg_temp.err($$select public.desactivar_plan(pg_temp.plan('v1'), 'x')$$), '^P0001: el plan tiene asientos', 'con saldos pasados, el plan no vuelve a borrador');

-- ============================================================ permisos
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.cambio_plan()$$), '^42501', 'AUX no lo ve');
select matches(pg_temp.err($$select public.traspasar_saldos_plan(pg_temp.plan('v1'))$$), '^42501', 'ni pasa saldos');
select pg_temp.como('ADM-B');
select is(public.cambio_plan(), null, 'otra organización no lo ve');
select matches(pg_temp.err($$select public.traspasar_saldos_plan(pg_temp.plan('v1'))$$), '^P0002', 'ni lo toca');
select * from finish();
rollback;
