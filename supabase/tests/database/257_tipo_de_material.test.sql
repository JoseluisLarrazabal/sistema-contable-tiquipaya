-- Tipo de material por artículo (punto 4).
begin;
select plan(15);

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

-- CEO, 31-dic: tipo de material por artículo. La migración lo puso por el nombre a los que ya existían.
select results_eq($$select n, app.tipo_de_material_por_nombre(n) from unnest(array['Letrero grande 120', 'LETRERO PEQUEÑO L-16', 'Letrero Barrio Flores',
    'Letrero complementario Z12', 'Panter grande', 'Panter Pequeño azul', 'Libreta de control', 'Logo adhesivo', 'Sticker']) with ordinality t(n, i) order by i$$,
  $$values ('Letrero grande 120', 'Letrero grande'), ('LETRERO PEQUEÑO L-16', 'Letrero pequeño'), ('Letrero Barrio Flores', 'Otros letreros'),
    ('Letrero complementario Z12', 'Otros letreros'), ('Panter grande', 'Panter grande'), ('Panter Pequeño azul', 'Panter pequeño'),
    ('Libreta de control', 'Libreta'), ('Logo adhesivo', 'Logo'), ('Sticker', null)$$, 'el tipo sale del nombre; lo que no calza queda sin tipo');

set local role authenticated;
select pg_temp.con();
select public.crear_articulo('{"codigo":"LET","nombre":"Letrero de prueba","precio":7,"cuenta_inventario":"13","cuenta_venta":"42","cuenta_costo":"52","tipo":"  Letrero   grande "}');
select is((select tipo from public.materiales() where codigo = 'LET'), 'Letrero grande', 'se elige al crear el artículo, sin espacios sobrantes');
select is(pg_temp.art('PANTER', 30, '12', '41', '51'), 'PANTER', 'sin tipo también se crea');
select is((select tipo from public.materiales() where codigo = 'PANTER'), null, 'y queda sin tipo');
select pg_temp.adm();
select public.guardar_minimo('PANTER', null, 'Unidad', 'letrero GRANDE');
select is((select tipo from public.materiales() where codigo = 'PANTER'), 'Letrero grande', 'con otras mayúsculas es el mismo tipo');
select public.guardar_minimo('PANTER', 3, 'Unidad', 'Gorras');
select is((select concat_ws('|', tipo, minimo::text) from public.materiales() where codigo = 'PANTER'), 'Gorras|3', 'un tipo nuevo se agrega escribiéndolo');
select public.guardar_minimo('PANTER', 4, 'Par');
select is((select concat_ws('|', tipo, minimo::text, unidad) from public.materiales() where codigo = 'PANTER'), 'Gorras|4|Par', 'la llamada anterior, sin tipo, no lo borra');
select public.guardar_minimo('PANTER', 4, 'Par', '  ');
select is((select tipo from public.materiales() where codigo = 'PANTER'), null, 'vacío lo quita');
select throws_like($$select public.guardar_minimo('PANTER', 4, 'Par', repeat('x', 41))$$, '%hasta 40 caracteres%', 'no más de 40');
select throws_like($$select public.guardar_minimo('PANTER', 4, 'Saco', 'Logo')$$, '%unidad de la lista%', 'la unidad se sigue comprobando');
select pg_temp.aux();
select throws_ok($$select public.guardar_minimo('PANTER', 4, 'Par', 'Logo')$$, '42501', null, 'AUX no cambia el tipo');
select is((select tipo from public.articulos_en_venta() where codigo = 'LET'), 'Letrero grande', 'Vender material recibe el tipo');
select pg_temp.como('a0000000-0000-0000-0000-0000000000f1');
select throws_ok($$select public.guardar_minimo('PANTER', 4, 'Par', 'Logo')$$, '42501', null, 'Fiscalización tampoco');
select is((select tipo from public.materiales() where codigo = 'LET'), 'Letrero grande', 'pero lo ve');
reset role;
select is((select count(*)::int from app.existencia where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 0, 'nada en la otra organización');

select * from finish();
rollback;
