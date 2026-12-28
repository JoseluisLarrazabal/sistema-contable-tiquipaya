begin;
select plan(161);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'aux2-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000f1', 'fis-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local'),
  ('b0000000-0000-0000-0000-00000000000a', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000f1', 'FIS'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000a', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.aux2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.conb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
-- Invariante 13, como superusuario: se cumplen los diferidos; cada cuenta de inventario = sus existencias = sus movimientos.
create function pg_temp.cuadra() returns text language plpgsql security definer as $$
declare v text;
begin
  set constraints all immediate; set constraints all deferred;
  select string_agg(format('%s: existencias %s, libro %s', t.cuenta_codigo, t.ex, t.libro), '; ') into v from (
    select e.org_id, e.cuenta_codigo, sum(e.valor) as ex,
           (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
            where l.org_id = e.org_id and c.codigo = e.cuenta_codigo) as libro
    from app.existencia e group by e.org_id, e.cuenta_codigo) t where t.ex <> t.libro;
  if v is not null then return v; end if;
  if exists (select 1 from app.existencia e left join app.inventario_movimiento m on m.existencia_id = e.id
             group by e.id having e.cantidad <> coalesce(sum(m.cantidad), 0) or e.valor <> coalesce(sum(m.valor), 0)) then
    return 'una existencia no es la suma de sus movimientos';
  end if;
  return 'cuadra';
end $$;
create function pg_temp.hoy() returns date language sql security definer as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
create temp table ids (k text primary key, v uuid);
create temp table res (k text primary key, j jsonb);
create function pg_temp.st(p text) returns text language sql security definer as $$
  select e.cantidad || ' / ' || e.valor from app.existencia e join app.concepto k on k.id = e.concepto_id
  where k.codigo = p and e.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.vender(p_clave text, p_lineas jsonb, p_total numeric) returns jsonb language sql as $$
  insert into res values (p_clave, public.vender(p_clave, jsonb_build_object('lineas', p_lineas, 'total', p_total))) returning j $$;
create function pg_temp.op(p text) returns uuid language sql security definer as $$ select (j ->> 'operacion_id')::uuid from res where k = p $$;
create function pg_temp.anular(p text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.op(p), 'error de registro')) $$;
create function pg_temp.lin(p_art text, p_cant int) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('articulo', p_art, 'cantidad', p_cant)) $$;
-- Líneas del asiento de una orden: cuenta:debe:haber.
create function pg_temp.asiento(p text) returns text language sql security definer as $$
  select string_agg(format('%s:%s:%s', c.codigo, l.debe, l.haber), ' ' order by l.n)
  from res r join app.asiento a on a.id = (r.j ->> 'asiento_id')::uuid or a.operacion_id = (r.j ->> 'operacion_id')::uuid
  join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id where r.k = p $$;
create function pg_temp.deuda(p text) returns uuid language sql security definer as $$
  select m.obligacion_id from res r join app.obligacion_movimiento m on m.asiento_id = (r.j ->> 'asiento_id')::uuid where r.k = p $$;
grant all on ids, res to authenticated;

select pg_temp.como('b0000000-0000-0000-0000-00000000000a');
select public.abrir_gestion(extract(year from app.hoy('bbbbbbbb-0000-0000-0000-000000000001'))::int);
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo'), ('11', 'Caja Bs', 'deudora', 'activo'), ('12', 'Inventario panters', 'deudora', 'activo'),
  ('13', 'Inventario letreros', 'deudora', 'activo'), ('14', 'Cuenta usada', 'deudora', 'activo'),
  ('15', 'Cuenta usada en cero', 'deudora', 'activo'), ('16', 'Por cobrar', 'deudora', 'activo'), ('17', 'Inventario gorras', 'deudora', 'activo'), ('18', 'Inventario sin usar', 'deudora', 'activo'), ('19', 'Cuenta con pasado', 'deudora', 'activo'),
  ('2', 'Pasivo', 'acreedora', 'pasivo'), ('21', 'Proveedores', 'acreedora', 'pasivo'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio'), ('31', 'Saldos iniciales', 'acreedora', 'patrimonio'),
  ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Venta de panters', 'acreedora', 'ingreso'), ('42', 'Venta de letreros', 'acreedora', 'ingreso'),
  ('5', 'Gastos', 'deudora', 'gasto'), ('51', 'Costo panters', 'deudora', 'gasto'), ('52', 'Costo letreros', 'deudora', 'gasto')) v (codigo, nombre, nat, clase)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, '10', 'Más activos', 'deudora', 'activo', false, false, 'BOB' from app.plan_cuentas p where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, 'deudora', 'activo', true, v.aux, v.moneda
from app.plan_cuentas p cross join (values ('101', 'Pendiente de regla', false, 'BOB'),
  ('103', 'Con auxiliar', true, 'BOB'), ('104', 'En dólares', false, 'USD'), ('105', 'Inventario gotas', false, 'BOB')) v (codigo, nombre, aux, moneda)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG', 'MV']) s;
select public.guardar_caja('CAJ', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_centro_costo('F1', 'Fondo uno', '2025-01-01');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.marcar_cuenta_deuda('16', 'cobrar');
insert into ids select 'prov', public.guardar_persona(null, 'P-001', 'Proveedora Ficticia', '1234567', 'natural');
-- Efectivo en la caja: sin saldo no se compra al contado.
select public.guardar_concepto('SALDO', 'Saldo inicial de caja', 'aporte_patrimonial', 'MV', null, false, true);
select public.guardar_regla('SALDO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"31","importe":"total"}]');
select public.registrar_ingreso('saldo', '{"concepto":"SALDO","importe":5000,"pagador":"Apertura","glosa":"saldo inicial","fondo":null}');
-- Un movimiento previo en la cuenta 14: no sirve de cuenta de inventario.
select app.crear_asiento(pg_temp.hoy(), 'ajuste', 'previo',
  '[{"cuenta":"14","debe":1},{"cuenta":"31","haber":1}]');
-- La 15 tiene líneas pero quedó en cero: tampoco sirve.
select app.crear_asiento(pg_temp.hoy(), 'ajuste', 'entra', '[{"cuenta":"15","debe":1},{"cuenta":"31","haber":1}]');
select app.crear_asiento(pg_temp.hoy(), 'ajuste', 'sale', '[{"cuenta":"31","debe":1},{"cuenta":"15","haber":1}]');

create function pg_temp.art(p_cod text, p_precio numeric, p_inv text, p_venta text, p_costo text, p_fondo text default null) returns text language sql as $$
  select public.crear_articulo(jsonb_strip_nulls(jsonb_build_object('codigo', p_cod, 'nombre', initcap(p_cod), 'fondo', p_fondo, 'precio', p_precio,
    'cuenta_inventario', p_inv, 'cuenta_venta', p_venta, 'cuenta_costo', p_costo))) $$;
grant execute on function pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.aux2(), pg_temp.conb(), pg_temp.err(text), pg_temp.cuadra(),
  pg_temp.st(text), pg_temp.vender(text, jsonb, numeric), pg_temp.op(text), pg_temp.anular(text), pg_temp.lin(text, int), pg_temp.asiento(text),
  pg_temp.art(text, numeric, text, text, text, text), pg_temp.hoy(), pg_temp.deuda(text) to authenticated;

-- ============================================================ alta
set local role authenticated;
select pg_temp.aux();
select throws_ok($$select pg_temp.art('PANTER', 30, '12', '41', '51')$$, '42501', null, 'AUX no crea artículos');
select pg_temp.adm();
select throws_ok($$select pg_temp.art('PANTER', 30, '12', '41', '51')$$, '42501', null, 'ADM tampoco: el alta pone un precio y eso es de Contabilidad');
select pg_temp.con();
select throws_like($$select pg_temp.art('PANTER', 30, '41', '41', '51')$$, '%no sirve como cuenta de inventario%', 'el inventario va en una cuenta de activo');
select throws_like($$select pg_temp.art('PANTER', 30, '14', '41', '51')$$, '%ya tiene movimientos en el libro%', 'ni en una cuenta con saldo');
select throws_like($$select pg_temp.art('PANTER', 30, '15', '41', '51')$$, '%ya tiene movimientos en el libro%', 'ni en una usada que quedó en cero');
select throws_like($$select pg_temp.art('PANTER', 30, '16', '41', '51')$$, '%de una caja o de deudas%', 'ni en la de deudas');
select throws_like($$select pg_temp.art('PANTER', 30, '103', '41', '51')$$, '%no sirve como cuenta de inventario%', 'ni en una con auxiliar');
select throws_like($$select pg_temp.art('PANTER', 30, '104', '41', '51')$$, '%no sirve como cuenta de inventario%', 'ni en dólares');
select throws_like($$select pg_temp.art('PANTER', 30, '11', '41', '51')$$, '%de una caja o de deudas%', 'ni en la de una caja');
reset role;
update app.cuenta set rubro_eeff = 'Disponibilidades' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '12';
select throws_like($$select pg_temp.art('PANTER', 30, '12', '41', '51')$$, '%de una caja o de deudas%', 'ni en una de dinero que todavía no tiene caja');
update app.cuenta set rubro_eeff = null where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '12';
set local role authenticated;
select is(pg_temp.art('PANTER', 30, '12', '41', '51'), 'PANTER', 'CON crea el artículo');
select is(pg_temp.art('LETRERO', 7, '13', '42', '52', 'F1'), 'LETRERO', 'con fondo');
select throws_like($$select pg_temp.art('PANTER', 30, '12', '41', '51')$$, '%ya existe%', 'código repetido');
select pg_temp.aux();
select results_eq($$select codigo, precio, cantidad from public.articulos_en_venta()$$,
  $$values ('LETRERO'::text, 7.00::numeric, 0), ('PANTER', 30.00, 0)$$, 'AUX ve precio y cantidad');
select throws_like($$select pg_temp.vender('v0', pg_temp.lin('PANTER', 1), 30)$$, '%no quedan suficientes unidades de Panter: quedan 0%', 'sin existencia no se vende');

-- ============================================================ compra al contado y promedio móvil
select throws_ok($$select public.comprar_articulos('c0', '{"forma":"contado","lineas":[{"articulo":"PANTER","cantidad":1,"importe":20}]}')$$, '42501', null, 'AUX no compra');
select pg_temp.con();
select lives_ok($$insert into res values ('c1', public.comprar_articulos('c1', '{"forma":"contado","respaldo":"F-1","lineas":[{"articulo":"PANTER","cantidad":10,"importe":200}]}'))$$, 'compra al contado');
select is(pg_temp.asiento('c1'), '12:200.00:0.00 11:0.00:200.00', 'Debe inventario, Haber caja');
select pg_temp.adm();
select lives_ok($$insert into res values ('c2', public.comprar_articulos('c2', '{"forma":"contado","lineas":[{"articulo":"PANTER","cantidad":10,"importe":260}]}'))$$, 'ADM también compra');
select is(pg_temp.st('PANTER'), '20 / 460.00', '10 a 20 y 10 a 26');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13');
select pg_temp.aux();
select throws_ok($$select pg_temp.vender('vx', pg_temp.lin('PANTER', 1), 25)$$, 'P0001', 'el precio cambió: ahora el total es Bs 30.00. Recarga los datos y vuelve a cobrar', 'el total que vio la pantalla debe coincidir');
select lives_ok($$select pg_temp.vender('v1', pg_temp.lin('PANTER', 1), 30)$$, 'AUX vende');
select is(pg_temp.st('PANTER'), '19 / 437.00', 'sale al promedio: 23');
select is(pg_temp.asiento('v1'), '11:30.00:0.00 41:0.00:30.00 51:23.00:0.00 12:0.00:23.00', 'venta y costo en el mismo asiento');
select is((select (public.vender('v1', jsonb_build_object('lineas', pg_temp.lin('PANTER', 1), 'total', 30)) ->> 'operacion_id')::uuid), pg_temp.op('v1'), 'repetir la clave devuelve el mismo recibo');
select is(pg_temp.st('PANTER'), '19 / 437.00', 'y no vende otra vez');
select throws_like($$select public.vender('v1', jsonb_build_object('lineas', pg_temp.lin('PANTER', 2), 'total', 60))$$, '%ya se usó con otros datos%', 'misma clave, otros datos');
select is(public.inventario_consultar('venta', 'v1') ->> 'operacion_id', pg_temp.op('v1')::text, 'se consulta por clave');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras la venta');

-- Lo que no llega a AUX.
select is((select string_agg(k, ',' order by k) from jsonb_object_keys(public.vender('v1', jsonb_build_object('lineas', pg_temp.lin('PANTER', 1), 'total', 30))) k),
  'anulado,asiento_id,importe,operacion_id,referencia', 'la respuesta de la venta no trae costos');
insert into res values ('rec', public.imprimir_recibos(array[pg_temp.op('v1')]) -> 0);
select is((select string_agg(x, ',') from res r cross join jsonb_object_keys(r.j) x where r.k = 'rec' and x ~ 'cost|valor|saldo'), null, 'el recibo tampoco');
select pg_temp.aux2();
select throws_ok($$select public.imprimir_recibos(array[pg_temp.op('v1')])$$, '42501', 'solo puedes imprimir los ingresos que registraste tú', 'otra auxiliar no reimprime la venta');
select pg_temp.aux();
select lives_ok($$select public.imprimir_recibos(array[pg_temp.op('v1')])$$, 'la que vendió sí la reimprime');
select is((select j -> 'lineas' from res where k = 'rec'), '[{"precio": 30.00, "importe": 30.00, "cantidad": 1.0000, "concepto_codigo": "PANTER", "concepto_nombre": "Panter"}]'::jsonb, 'el recibo lista lo vendido');
select throws_ok($$select * from public.materiales()$$, '42501', null, 'AUX no ve valores');
select throws_ok($$select * from public.inventario_movimientos('PANTER')$$, '42501', null, 'ni movimientos');
select throws_ok($$select valor from app.existencia$$, '42501', null, 'ni la tabla');
select throws_ok($$select costo from app.operacion_linea$$, '42501', null, 'ni el costo de su propia venta');
select throws_ok($$select costo_unitario from app.operacion_linea$$, '42501', null, 'ni el unitario');
select throws_ok(format($$select public.anular_recibos(array[%L]::uuid[], 'no quiero')$$, pg_temp.op('v1')), '42501', null, 'AUX no anula');
select throws_ok($$select public.cargar_existencia_inicial('i0', '{"articulo":"PANTER","cantidad":1,"valor":1,"cuenta":"31"}')$$, '42501', null, 'AUX no carga existencias');
select results_eq($$select operacion_id, total, anulado from public.ventas_de_hoy()$$, format($$values (%L::uuid, 30.00::numeric, false)$$, pg_temp.op('v1')), 'AUX ve su venta de hoy');
select pg_temp.con();
select is((select count(*)::int from public.ventas_de_hoy()), 1, 'las compras no son ventas');
select pg_temp.aux();

-- ============================================================ existencia inicial y centavos
select pg_temp.con();
select throws_like($$select public.cargar_existencia_inicial('i1', '{"articulo":"PANTER","cantidad":1,"valor":1,"cuenta":"31"}')$$, '%una sola vez y antes%', 'no si ya hay movimientos');
select throws_like($$select public.cargar_existencia_inicial('i1', '{"articulo":"LETRERO","cantidad":3,"valor":10,"cuenta":"12"}')$$, '%es de inventario%', 'la contrapartida no puede ser inventario');
select lives_ok($$insert into res values ('i1', public.cargar_existencia_inicial('i1', '{"articulo":"LETRERO","cantidad":3,"valor":10,"cuenta":"31"}'))$$, 'existencia inicial');
select is(pg_temp.asiento('i1'), '13:10.00:0.00 31:0.00:10.00', 'contra la cuenta elegida');
create function pg_temp.tipo(p text) returns text language sql security definer as $$ select a.tipo::text from res r join app.asiento a on a.id = (r.j ->> 'asiento_id')::uuid where r.k = p $$;
select is(pg_temp.tipo('i1'), 'apertura', 'es un saldo de apertura');
create temp table pat as select (public.cambios_patrimonio() ->> 'inicial')::numeric as inicial, (public.cambios_patrimonio() ->> 'otros')::numeric as otros;
select pg_temp.art('TAZA', 7, '13', '42', '52'), pg_temp.art('VASO', 7, '13', '42', '52'), pg_temp.art('PLATO', 7, '13', '42', '52');
select public.cargar_existencia_inicial('vaso', '{"articulo":"VASO","cantidad":1,"valor":5,"cuenta":"31"}');
select is((select ((public.cambios_patrimonio() ->> 'inicial')::numeric - inicial) || ' ' || ((public.cambios_patrimonio() ->> 'otros')::numeric - otros) from pat), '5.00 0.00', 'y cuenta como patrimonio inicial, no como movimiento del año');
insert into res values ('taza', public.cargar_existencia_inicial('taza', '{"articulo":"TAZA","cantidad":1,"valor":5,"cuenta":"42","fondo":"F1"}'));
select is(pg_temp.tipo('taza'), 'ajuste', 'contra un ingreso sí es del año');
reset role;
set local session_replication_role = replica;
create temp table etapas as select id, etapa from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2025;
update app.gestion set etapa = 'cerrada' where id in (select id from etapas);
set local session_replication_role = origin;
insert into res values ('plato', public.cargar_existencia_inicial('plato', '{"articulo":"PLATO","cantidad":1,"valor":5,"cuenta":"31"}'));
set local session_replication_role = replica;
update app.gestion g set etapa = e.etapa from etapas e where e.id = g.id;
set local session_replication_role = origin;
select is(pg_temp.tipo('plato'), 'ajuste', 'con una gestión cerrada, también: el patrimonio inicial es el que se emitió');
set local role authenticated;
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras la carga');
select pg_temp.aux();
select pg_temp.vender('l1', pg_temp.lin('LETRERO', 1), 7);
select pg_temp.vender('l2', pg_temp.lin('LETRERO', 1), 7);
select pg_temp.vender('l3', pg_temp.lin('LETRERO', 1), 7);
select is(pg_temp.st('LETRERO'), '0 / 0.00', 'la última unidad se lleva todo el valor');
select is(pg_temp.asiento('l1') || ' | ' || pg_temp.asiento('l2') || ' | ' || pg_temp.asiento('l3'),
  '11:7.00:0.00 42:0.00:7.00 52:3.33:0.00 13:0.00:3.33 | 11:7.00:0.00 42:0.00:7.00 52:3.34:0.00 13:0.00:3.34 | 11:7.00:0.00 42:0.00:7.00 52:3.33:0.00 13:0.00:3.33',
  'los centavos se reparten sin residuo');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 al agotar');

-- Varias unidades: se redondea el total, no el unitario (3 a Bs 10: dos cuestan 6,67, no 6,66).
select pg_temp.con();
select pg_temp.art('GORRA', 7, '13', '42', '52');
select public.cargar_existencia_inicial('i2', '{"articulo":"GORRA","cantidad":3,"valor":10,"cuenta":"31"}');
select pg_temp.aux();
select pg_temp.vender('g20', pg_temp.lin('GORRA', 2), 14);
select is(pg_temp.st('GORRA'), '1 / 3.33', 'el costo de varias unidades se redondea una sola vez');
-- Con la regla rota el motivo del asiento trae cifras de costo: AUX no lo recibe.
select pg_temp.con();
select pg_temp.art('ROTO', 7, '13', '42', '52');
reset role;
insert into app.regla_contable (org_id, concepto_id, sentido, moneda, vigente_desde)
  select org_id, id, 'entrada', 'BOB', '2025-01-01' from app.concepto where codigo = 'ROTO';
insert into app.regla_linea (org_id, regla_id, n, lado, cuenta_codigo, caja_ref, importe)
  select r.org_id, r.id, x.n, x.lado, x.cuenta, x.caja, x.importe from app.regla_contable r join app.concepto k on k.id = r.concepto_id
  cross join (values (1, 'debe', null, 'origen', 'total'), (2, 'haber', '42', null, 'total'), (3, 'debe', '52', null, 'costo')) x (n, lado, cuenta, caja, importe)
  where k.codigo = 'ROTO' and r.moneda = 'BOB';
set local role authenticated;
select pg_temp.con();
select public.cargar_existencia_inicial('i3', '{"articulo":"ROTO","cantidad":2,"valor":8.66,"cuenta":"31"}');
select matches(pg_temp.err($$select pg_temp.vender('r1', pg_temp.lin('ROTO', 1), 7)$$), 'no balancea.*4\.33', 'CON ve por qué no se pudo');
select pg_temp.aux();
select is(pg_temp.err($$select pg_temp.vender('r2', pg_temp.lin('ROTO', 1), 7)$$), 'P0001: no se pudo registrar la venta: Contabilidad debe revisar la configuración del artículo',
  'AUX recibe un motivo sin cifras');
select is(pg_temp.st('ROTO'), '2 / 8.66', 'y no se vendió nada');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 con varias unidades y regla rota');

-- ============================================================ anulaciones
select pg_temp.con();
select is(pg_temp.anular('l2'), 'ok', 'se anula la del medio');
select is(pg_temp.st('LETRERO'), '1 / 3.34', 'vuelve lo que salió');
select is(pg_temp.anular('l1'), 'ok', 'y la primera');
select is(pg_temp.st('LETRERO'), '2 / 6.67', 'cantidad y valor exactos');
select is(pg_temp.anular('l3'), 'ok', 'y la última');
select is(pg_temp.st('LETRERO'), '3 / 10.00', 'como al principio');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras anular ventas');

-- PANTER: 19 / 437. Compras de 1 unidad a 1000 y a 1, para probar las dos formas de no poder anular.
select pg_temp.con();
insert into res values ('g1', public.comprar_articulos('g1', '{"forma":"contado","lineas":[{"articulo":"PANTER","cantidad":1,"importe":1000}]}'));
select pg_temp.aux();
select pg_temp.vender('g2', pg_temp.lin('PANTER', 19), 570);
select pg_temp.con();
select is(pg_temp.st('PANTER'), '1 / 71.85', 'queda una unidad con el promedio');
select matches(pg_temp.anular('g1'), 'ya salió', 'no se anula una compra cuyo valor ya salió (quedan unidades, no valor)');
select matches(pg_temp.anular('c1'), 'ya salió', 'ni una cuyas unidades ya salieron');
select is(pg_temp.st('PANTER'), '1 / 71.85', 'el rechazo no cambia nada');
select is(pg_temp.anular('g2'), 'ok', 'anulada la venta');
select is(pg_temp.anular('g1'), 'ok', 'ahora sí la compra');
select is(pg_temp.st('PANTER'), '19 / 437.00', 'como antes de la compra');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras anular compras');

-- ============================================================ compra al crédito
select pg_temp.con();
select throws_like($$select public.comprar_articulos('cr0', '{"forma":"credito","cuenta":"21","lineas":[{"articulo":"PANTER","cantidad":1,"importe":20}]}')$$, '%proveedor%', 'al crédito se indica el proveedor');
select lives_ok(format($$insert into res values ('cr1', public.comprar_articulos('cr1', '{"forma":"credito","cuenta":"21","persona_id":"%s","lineas":[{"articulo":"PANTER","cantidad":2,"importe":50},{"articulo":"LETRERO","cantidad":1,"importe":4}]}'))$$,
  (select v from ids where k = 'prov')), 'compra al crédito de dos artículos');
select matches(pg_temp.asiento('cr1'), '^12:50.00:0.00 13:4.00:0.00 21:0.00:54.00$', 'Debe inventarios, Haber la deuda');
select matches((select j ->> 'referencia' from res where k = 'cr1'), '^CXP', 'nace una deuda por pagar');
select is(pg_temp.st('PANTER') || ' ' || pg_temp.st('LETRERO'), '21 / 487.00 4 / 14.00', 'y entra el stock');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras comprar al crédito');
select is(pg_temp.err(format($$select public.anular_asiento_obligacion(%L, 'factura equivocada')$$, (select j ->> 'asiento_id' from res where k = 'cr1'))), 'ok', 'se anula desde la deuda');
select is(pg_temp.st('PANTER') || ' ' || pg_temp.st('LETRERO'), '19 / 437.00 3 / 10.00', 'y sale lo que entró');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras anular el crédito');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAS', 'salida', null, pg_temp.hoy(),
  '[{"lado":"debe","importe":"obligacion"},{"lado":"haber","caja":"origen","importe":"total"}]');
insert into res values ('cr2', public.comprar_articulos('cr2', format('{"forma":"credito","cuenta":"21","persona_id":"%s","lineas":[{"articulo":"PANTER","cantidad":1,"importe":25}]}',
  (select v from ids where k = 'prov'))::jsonb));
select lives_ok($$select public.cobrar_pagar_obligacion('pago1', jsonb_build_object('obligacion_id', pg_temp.deuda('cr2'), 'caja', 'CAJ', 'importe', 25))$$, 'se paga la deuda');
select matches(pg_temp.err(format($$select public.anular_asiento_obligacion(%L, 'factura equivocada')$$, (select j ->> 'asiento_id' from res where k = 'cr2'))),
  'tiene pagos', 'pagada, no se anula el origen: el stock queda');
select is(pg_temp.st('PANTER'), '20 / 462.00', 'con sus unidades');
insert into res values ('cr3', public.comprar_articulos('cr3', format('{"forma":"credito","cuenta":"21","persona_id":"%s","lineas":[{"articulo":"LETRERO","cantidad":1,"importe":100}]}',
  (select v from ids where k = 'prov'))::jsonb));
select pg_temp.aux();
select pg_temp.vender('l4', pg_temp.lin('LETRERO', 4), 28);
select pg_temp.con();
select matches(pg_temp.err(format($$select public.anular_asiento_obligacion(%L, 'factura equivocada')$$, (select j ->> 'asiento_id' from res where k = 'cr3'))),
  'ya salió', 'ni una compra al crédito cuyas unidades ya se vendieron');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras pagar y rechazar');

-- ============================================================ la cuenta de inventario no se usa a mano; el artículo no cambia de tipo
select matches(pg_temp.err($$select public.guardar_concepto('PANTER', 'Panter', 'material', 'EG', null, false, true)$$), 'es un artículo con inventario', 'su serie no cambia');
select is(pg_temp.art('NUEVO', 5, '12', '41', '51'), 'NUEVO', 'otro artículo en la misma cuenta, sin operaciones');
select matches(pg_temp.err($$select public.guardar_concepto('NUEVO', 'Nuevo', 'ingreso_libre', 'MV', null, false, true)$$), 'es un artículo con inventario', 'ni deja de ser material');
select public.guardar_concepto('GASTOX', 'Gasto con cuenta equivocada', 'egreso', 'EG', null, false, true);
select public.guardar_regla('GASTOX', 'salida', null, pg_temp.hoy(),
  '[{"lado":"debe","cuenta":"12","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('BUENO', 'Gasto sin regla todavía', 'egreso', 'EG', null, false, true);
select public.registrar_egreso('bueno', '{"concepto":"BUENO","caja":"CAJ","importe":4,"beneficiario":"X","glosa":"prueba","respaldo":"sin respaldo"}');
select is(pg_temp.err($$select public.registrar_egreso('eg1', '{"concepto":"GASTOX","caja":"CAJ","importe":5,"beneficiario":"X","glosa":"prueba","respaldo":"sin respaldo"}')$$),
  'ok', 'un egreso con la cuenta de inventario se registra pero no se contabiliza');
select public.guardar_regla('BUENO', 'salida', null, pg_temp.hoy(),
  '[{"lado":"debe","cuenta":"31","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select is(pg_temp.err($$select public.contabilizar_pendientes(50)$$), 'ok', 'el lote no se cae entero');
reset role;
select is((select string_agg(k.codigo || ':' || (a.id is not null) || ':' || coalesce(m.motivo ~ 'es de inventario', false), ' ' order by k.codigo)
  from app.operacion o join app.operacion_linea l on l.operacion_id = o.id join app.concepto k on k.id = l.concepto_id
  left join app.asiento a on a.operacion_id = o.id left join app.operacion_motivo m on m.operacion_id = o.id and a.id is null
  where k.codigo in ('BUENO', 'GASTOX')), 'BUENO:true:false GASTOX:false:true', 'la buena se contabiliza y la mala queda pendiente con su motivo');
set local role authenticated;
select pg_temp.con();
-- La pendiente se anula: con ella el mes no se podría cerrar al final.
reset role;
insert into ids select 'mala', l.operacion_id from app.operacion_linea l join app.concepto k on k.id = l.concepto_id where k.codigo = 'GASTOX';
set local role authenticated;
select pg_temp.con();
select is(pg_temp.err(format($$select public.anular_recibos(array[%L]::uuid[], 'regla equivocada')$$, (select v from ids where k = 'mala'))), 'ok', 'la pendiente se puede anular');
select matches(pg_temp.err($$select app.crear_asiento(pg_temp.hoy(), 'ajuste', 'a mano', '[{"cuenta":"12","debe":5},{"cuenta":"31","haber":5}]')$$),
  '42501|es de inventario', 'ni un asiento');
reset role;
select matches(pg_temp.err($$select app.crear_asiento(pg_temp.hoy(), 'ajuste', 'a mano', '[{"cuenta":"12","debe":5},{"cuenta":"31","haber":5}]')$$),
  'es de inventario', 'ni como superusuario');
select throws_ok($$update app.inventario_movimiento set valor = 0$$, 'P0001', null, 'los movimientos no se editan');

-- ============================================================ otra organización y sin plan
set local role authenticated;
select pg_temp.conb();
select is_empty($$select * from public.materiales()$$, 'la org B no ve artículos de A');
select is_empty($$select * from public.inventario_movimientos('PANTER')$$, 'ni sus movimientos');
select throws_ok($$select pg_temp.vender('b1', pg_temp.lin('PANTER', 1), 30)$$, 'P0002', 'artículo PANTER no encontrado', 'ni los vende');
select throws_like($$select pg_temp.art('OTRO', 5, '12', '41', '51')$$, '%no hay plan de cuentas vigente%', 'sin plan no hay artículos');
reset role;
insert into app.serie (org_id, codigo, nombre) values ('bbbbbbbb-0000-0000-0000-000000000001', 'MV', 'MV') on conflict do nothing;
insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, importe_libre, roles_habilitados)
  select 'bbbbbbbb-0000-0000-0000-000000000001', 'SINPLAN', 'Sin plan', 'material', 'MV', false, '{ADM,CON}';
insert into app.existencia (org_id, concepto_id, cuenta_codigo) select org_id, id, '12' from app.concepto where codigo = 'SINPLAN';
set local role authenticated;
select throws_like($$select pg_temp.vender('b2', pg_temp.lin('SINPLAN', 1), 30)$$, '%no hay plan de cuentas vigente%', 'sin plan no se vende');
select throws_like($$select public.comprar_articulos('b3', '{"forma":"contado","lineas":[{"articulo":"SINPLAN","cantidad":1,"importe":1}]}')$$, '%no hay plan de cuentas vigente%', 'ni se compra');

-- ============================================================ centavos grandes, precio del día y respaldo
select pg_temp.con();
select is(pg_temp.art('GOTA', 1, '105', '41', '51'), 'GOTA', 'artículo sin fondo');
select public.guardar_concepto('GOTA', 'Gota', 'material', 'MV', 'F1', false, true);
select public.cargar_existencia_inicial('g300', '{"articulo":"GOTA","cantidad":300,"valor":100,"cuenta":"31"}');
select pg_temp.aux();
select pg_temp.vender('gota', pg_temp.lin('GOTA', 299), 299);
select is(pg_temp.asiento('gota'), '11:299.00:0.00 41:0.00:299.00 51:99.67:0.00 105:0.00:99.67', '299 de 300 que valen 100: el costo se redondea una vez');
reset role;
select is((select string_agg(c.codigo || ':' || coalesce(f.codigo, '-'), ' ' order by c.codigo) from app.asiento a
  join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id where a.operacion_id = pg_temp.op('gota') and c.codigo in ('41', '51')),
  '41:F1 51:F1', 'el fondo puesto después en el concepto vale en la venta y en el costo');
set local role authenticated;
select is(pg_temp.st('GOTA'), '1 / 0.33', 'y queda el resto');
select pg_temp.con();
select is(pg_temp.art('HOY', 8, '17', '42', '52'), 'HOY', 'artículo para el precio del día');
select public.comprar_articulos('h1', '{"forma":"contado","respaldo":"F-77","lineas":[{"articulo":"HOY","cantidad":5,"importe":20}]}');
select is(pg_temp.err($$select public.guardar_tarifa('HOY', pg_temp.hoy(), 9, true)$$), 'ok', 'comprar hoy no impide cambiar hoy el precio de venta');
select pg_temp.aux();
select pg_temp.vender('h2', pg_temp.lin('HOY', 1), 9);
select pg_temp.con();
select throws_like($$select public.guardar_tarifa('HOY', pg_temp.hoy(), 10, true)$$, '%no reescribe la historia%', 'con una venta de hoy, no');
select is((select string_agg(clase || ':' || coalesce(respaldo, '-'), ' ' order by clase) from public.inventario_movimientos('HOY')), 'compra:F-77 venta:-',
  'el respaldo de la compra al contado se ve');
select public.comprar_articulos('h3', format('{"forma":"credito","cuenta":"21","persona_id":"%s","respaldo":"F-78","lineas":[{"articulo":"HOY","cantidad":1,"importe":4}]}',
  (select v from ids where k = 'prov'))::jsonb);
select is((select respaldo from public.inventario_movimientos('HOY') limit 1), 'F-78', 'y el de la compra al crédito');

-- ============================================================ quién repite, consulta y ve
select pg_temp.adm();
select throws_like($$select public.vender('v1', jsonb_build_object('lineas', pg_temp.lin('PANTER', 1), 'total', 30))$$, '%ya se usó con otros datos%',
  'la clave de otra persona no devuelve su recibo');
select is(public.inventario_consultar('venta', 'v1'), null, 'ni se consulta');
select pg_temp.aux2();
select is((select count(*)::int from public.ventas_de_hoy()), 0, 'el otro AUX no ve las ventas del primero');
select pg_temp.vender('otra', pg_temp.lin('PANTER', 1), 30);
select is((select array_agg(operacion_id) from public.ventas_de_hoy()), array[pg_temp.op('otra')], 've solo la suya');
select pg_temp.aux();
select is((select count(*)::int from public.ventas_de_hoy() where operacion_id = pg_temp.op('otra')), 0, 'y el primero no ve la del segundo');
select pg_temp.con();
select public.guardar_concepto('HOY', 'Hoy', 'material', 'MV', null, false, true, false, '{ADM,CON}', false, false);
select pg_temp.aux();
select is((select count(*)::int from public.articulos_en_venta() where codigo = 'HOY'), 0, 'un artículo sin AUX en sus roles no se le ofrece');
select throws_ok($$select pg_temp.vender('rol', pg_temp.lin('HOY', 1), 9)$$, '42501', null, 'ni puede venderlo');

-- ============================================================ inactivo, cuentas y compradores
select pg_temp.con();
select public.guardar_concepto('HOY', 'Hoy', 'material', 'MV', null, false, false, false, '{ADM,CON,AUX}', false, false);
select throws_like(format($$select public.comprar_articulos('in1', '{"forma":"credito","cuenta":"21","persona_id":"%s","lineas":[{"articulo":"HOY","cantidad":1,"importe":4}]}')$$,
  (select v from ids where k = 'prov')), '%está inactivo%', 'un inactivo no se compra al crédito');
select throws_like($$select public.comprar_articulos('in2', '{"forma":"contado","lineas":[{"articulo":"HOY","cantidad":1,"importe":4}]}')$$, '%está inactivo%', 'ni al contado');
select throws_like(format($$select public.comprar_articulos('cx1', '{"forma":"credito","cuenta":"31","persona_id":"%s","lineas":[{"articulo":"PANTER","cantidad":1,"importe":4}]}')$$,
  (select v from ids where k = 'prov')), '%no es de deudas por pagar%', 'la compra al crédito va contra una deuda por pagar');
select throws_like(format($$select public.comprar_articulos('cx2', '{"forma":"credito","cuenta":"16","persona_id":"%s","lineas":[{"articulo":"PANTER","cantidad":1,"importe":4}]}')$$,
  (select v from ids where k = 'prov')), '%no es de deudas por pagar%', 'una por cobrar tampoco');
select is(pg_temp.art('LIMPIO', 3, '18', '42', '52'), 'LIMPIO', 'artículo en una cuenta sin líneas');
select pg_temp.adm();
select throws_like($$select public.guardar_caja('AHO', 'Otra caja', 'ahorro', 'BOB', '18')$$, '%es de inventario%', 'la cuenta de un artículo no es de una caja');
select throws_like($$select public.guardar_cuenta_bancaria('BCO', 'Banco', 'Banco ficticio', '000-1', 'BOB', '18')$$, '%es de inventario%', 'ni de un banco');
insert into ids select 'veh', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'prov'), pg_temp.hoy() - 10);
insert into ids select 'vbaja', public.registrar_vehiculo('V2', 'hoja_ruta', null, '1002ABC', (select v from ids where k = 'prov'), pg_temp.hoy() - 10);
reset role;
update app.vehiculo set baja_fecha = pg_temp.hoy() where codigo = 'V2';
insert into app.vehiculo (org_id, codigo, modalidad) values ('aaaaaaaa-0000-0000-0000-000000000001', 'V3', 'hoja_ruta');
insert into ids select 'vsin', id from app.vehiculo where codigo = 'V3';
set local role authenticated;
select pg_temp.aux();
insert into res values ('veh', public.vender('veh', jsonb_build_object('lineas', pg_temp.lin('PANTER', 1), 'total', 30, 'vehiculo_id', (select v from ids where k = 'veh'))));
select throws_like(format($$select public.vender('veh2', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":30,"vehiculo_id":"%s"}')$$, (select v from ids where k = 'vbaja')),
  '%dado de baja%', 'no se vende a un vehículo de baja');
select throws_like(format($$select public.vender('veh3', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":30,"vehiculo_id":"%s"}')$$, (select v from ids where k = 'vsin')),
  '%no tiene titular%', 'ni a uno sin titular');
reset role;
select is((select o.persona_id from app.operacion o where o.id = pg_temp.op('veh')), (select v from ids where k = 'prov'), 'compra el titular vigente');
set local role authenticated;

-- ============================================================ anular la existencia inicial
select pg_temp.con();
select public.guardar_concepto('HOY', 'Hoy', 'material', 'MV', null, false, true, false, '{ADM,CON,AUX}', false, false);
select is(pg_temp.art('TALON', 2, '13', '42', '52'), 'TALON', 'artículo con la carga mal hecha');
insert into res values ('t1', public.cargar_existencia_inicial('t1', '{"articulo":"TALON","cantidad":10,"valor":50,"cuenta":"31"}'));
select pg_temp.aux();
select pg_temp.vender('t2', pg_temp.lin('TALON', 1), 2);
select throws_ok(format($$select public.anular_existencia_inicial(%L, 'cantidad equivocada')$$, (select j ->> 'asiento_id' from res where k = 't1')), '42501', null, 'AUX no anula la inicial');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.anular_existencia_inicial(%L, 'cantidad equivocada')$$, (select j ->> 'asiento_id' from res where k = 't1'))),
  'posteriores', 'con una venta viva no se anula');
select is((select string_agg(clase || ':' || coalesce(anulable_como, '-'), ' ' order by clase) from public.inventario_movimientos('TALON')), 'inicial:- venta:recibo', 'ni se ofrece');
select is(pg_temp.anular('t2'), 'ok', 'se anula la venta');
-- Con una compra posterior la reversión cabría en la existencia: la rechaza la orden, no la falta de unidades.
insert into res values ('t4', public.comprar_articulos('t4', '{"forma":"contado","lineas":[{"articulo":"TALON","cantidad":20,"importe":40}]}'));
select throws_like(format($$select public.anular_existencia_inicial(%L, 'cantidad equivocada')$$, (select j ->> 'asiento_id' from res where k = 't1')),
  '%movimientos posteriores del artículo: anúlalos antes%', 'con una compra viva tampoco');
select is(pg_temp.anular('t4'), 'ok', 'se anula la compra');
select is((select anulable_como from public.inventario_movimientos('TALON') where clase = 'inicial'), 'inicial', 'ahora sí se ofrece');
select throws_like(format($$select public.anular_existencia_inicial(%L, 'x')$$, (select j ->> 'asiento_id' from res where k = 't1')), '%5 caracteres%', 'con motivo');
select throws_ok(format($$select public.anular_existencia_inicial(%L, 'cantidad equivocada')$$, (select j ->> 'asiento_id' from res where k = 'c2' union all select gen_random_uuid()::text limit 1)),
  'P0002', null, 'solo un asiento de existencia inicial');
select is(pg_temp.err(format($$select public.anular_existencia_inicial(%L, 'cantidad equivocada')$$, (select j ->> 'asiento_id' from res where k = 't1'))), 'ok', 'se anula la inicial');
select pg_temp.con();
select is(pg_temp.st('TALON'), '0 / 0.00', 'sale lo cargado');
select throws_like(format($$select public.anular_existencia_inicial(%L, 'otra vez')$$, (select j ->> 'asiento_id' from res where k = 't1')), '%ya está anulad%', 'no dos veces');
select is(pg_temp.err($$select public.cargar_existencia_inicial('t3', '{"articulo":"TALON","cantidad":4,"valor":8,"cuenta":"31"}')$$), 'ok', 'y se vuelve a cargar bien');
select is(pg_temp.st('TALON'), '4 / 8.00', 'con la cantidad correcta');
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 tras anular la inicial');

-- ============================================================ quien solo mira, y el asiento manual
select pg_temp.como('a0000000-0000-0000-0000-0000000000f1');
select is((select cantidad || ' / ' || valor from public.materiales() where codigo = 'TALON'), '4 / 8.00', 'FIS ve las existencias con su valor');
select is((select count(*)::int from public.inventario_movimientos('TALON') where valor <> 0), 7, 'y los movimientos');
select pg_temp.con();
-- Asientos extraordinarios (28-dic-2026): se ofrecen marcadas y se aceptan (prueba 223). Se prueba y se deshace: la invariante 13 de abajo
-- es la de las operaciones.
select is((select string_agg(concat_ws(':', c ->> 'codigo', c ->> 'reservada'), ',' order by c ->> 'codigo') from jsonb_array_elements(public.asiento_manual_opciones() -> 'cuentas') c where c ->> 'codigo' in ('12', '13', '105', '17', '18', '31')),
  '105:inventario,12:inventario,13:inventario,17:inventario,18:inventario,31', 'el asiento manual ofrece las cuentas de inventario, marcadas');
create function pg_temp.extraordinario() returns void language plpgsql as $$
begin
  perform public.registrar_asiento_manual('am1', jsonb_build_object('fecha', pg_temp.hoy(), 'glosa', 'a mano', 'respaldo', 'acta ficticia',
    'lineas', '[{"cuenta":"18","debe":5},{"cuenta":"31","haber":5}]'::jsonb));
  set constraints all immediate;
  raise exception using errcode = 'ZZ999';
exception when sqlstate 'ZZ999' then null;
end $$;
select lives_ok($$select pg_temp.extraordinario()$$, 'y las acepta, también con el cuadre del inventario forzado');

-- ============================================================ una cuenta usada antes del alta no sirve, aunque quede en cero
select pg_temp.con();
select public.guardar_concepto('GAS19', 'Gasto antiguo', 'egreso', 'EG', null, false, true);
select public.guardar_regla('GAS19', 'salida', null, pg_temp.hoy(), '[{"lado":"debe","cuenta":"19","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.registrar_egreso('g19', '{"concepto":"GAS19","caja":"CAJ","importe":6,"beneficiario":"X","glosa":"prueba","respaldo":"sin respaldo"}');
reset role;
select app.crear_asiento(pg_temp.hoy(), 'ajuste', 'la deja en cero', '[{"cuenta":"31","debe":6},{"cuenta":"19","haber":6}]');
set local role authenticated;
select pg_temp.con();
select throws_like($$select pg_temp.art('VIEJO', 3, '19', '42', '52')$$, '%la cuenta 19 ya tiene movimientos%', 'egreso y asiento manual que la deja en cero: alta rechazada');

-- Sin líneas todavía, pero con un egreso pendiente cuya regla va a ella.
select public.guardar_concepto('PEND1', 'Gasto sin regla', 'egreso', 'EG', null, false, true);
select public.registrar_egreso('p1', '{"concepto":"PEND1","caja":"CAJ","importe":2,"beneficiario":"X","glosa":"prueba","respaldo":"sin respaldo"}');
select public.guardar_regla('PEND1', 'salida', null, pg_temp.hoy(), '[{"lado":"debe","cuenta":"101","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select throws_like($$select pg_temp.art('VIEJO', 3, '101', '42', '52')$$, '%la cuenta 101 tiene operaciones pendientes%', 'con un pendiente cuya regla la usa, tampoco');
reset role;
insert into ids select k.codigo, l.operacion_id from app.operacion_linea l join app.concepto k on k.id = l.concepto_id where k.codigo = 'PEND1';
set local role authenticated;
select pg_temp.con();
select public.anular_recibos(array[(select v from ids where k = 'PEND1')], 'prueba terminada');

-- ============================================================ día en precierre y periodo cerrado
select pg_temp.con();
select lives_ok($$select public.precierre_dia('pre1', pg_temp.hoy())$$, 'precierre de hoy');
select pg_temp.aux();
select throws_like($$select pg_temp.vender('p1', pg_temp.lin('PANTER', 1), 30)$$, '%cierr%', 'en precierre no se vende');
reset role;
insert into ids select 'pre', (app.precierre_vigente('aaaaaaaa-0000-0000-0000-000000000001')).id;
set local role authenticated;
select pg_temp.con();
select public.reabrir_dia('re1', (select v from ids where k = 'pre'), 'para cerrar el mes');
reset role;
update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
set local role authenticated;
select pg_temp.aux();
select throws_like($$select pg_temp.vender('p2', pg_temp.lin('PANTER', 1), 30)$$, '%periodo%', 'con el periodo cerrado no se vende');
select pg_temp.con();
select throws_like($$select public.comprar_articulos('p3', '{"forma":"contado","lineas":[{"articulo":"PANTER","cantidad":1,"importe":1}]}')$$, '%periodo%', 'ni se compra');
select throws_like($$select public.cargar_existencia_inicial('p4', '{"articulo":"NUEVO","cantidad":1,"valor":1,"cuenta":"31"}')$$, '%periodo%', 'ni se carga existencia');
reset role;
select is(pg_temp.cuadra(), 'cuadra', 'invariante 13 al final');

select matches((select glosa from app.asiento where operacion_id = (select operacion_id from app.inventario_movimiento where clase = 'compra' and operacion_id is not null order by created_at limit 1)),
  'respaldo F-1\.$', 'la compra al contado cita su factura');

select * from finish();
rollback;
