begin;
select no_plan();

-- Anular la compra de un activo. Todo es ficticio.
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
  ('1230102', 'Obras', 'deudora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('1230103', 'Otras obras', 'deudora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('12308', 'Equipos y maquinaria', 'deudora', 'activo', false, null, 'BOB'),
  ('1230801', 'Equipos', 'deudora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('1230804', 'Maquinaria', 'deudora', 'activo', true, 'Bienes de uso', 'BOB'),
  ('124', 'Depreciación y deterioro', 'acreedora', 'activo', false, null, 'BOB'),
  ('12401', 'Depreciación acumulada', 'acreedora', 'activo', false, null, 'BOB'),
  ('1240105', 'Dep. acum. equipos', 'acreedora', 'activo', true, 'Bienes de uso', 'BOB'),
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

-- ============================================================ anular la compra
update reloj set hoy = '2027-03-05'; -- pagado el mismo día de la compra
select is(pg_temp.comprar('a', 'EQ', '2027-03-05', 4800), 'ok', 'compra');
update reloj set hoy = '2027-06-10';
select is(pg_temp.depreciar('2027-03-31'), 'ok', 'y un mes de depreciación');
select matches(pg_temp.anular('a'), '^P0001: Este comprobante es la compra del activo AF-0001, que ya tiene depreciación', 'primero se anula la depreciación');
select is(pg_temp.err(format('select public.anular_depreciacion(%L, %L)', (select id from app.depreciacion), 'prueba')), 'ok', 'anulada');

select is(pg_temp.err(format('select public.registrar_deterioro(%L, %L)', pg_temp.v('a'), '{"fecha":"2027-04-01","importe":100,"motivo":"Daño","neto":4800}')), 'P0001: Registra primero la depreciación al 31/03/2027: a AF-0001 le faltan meses.', 'con meses por depreciar no hay movimientos');
update reloj set hoy = '2027-03-05';
select is(pg_temp.comprar('t', 'TERR', '2027-03-05', 1000), 'ok', 'un terreno comprado');
update reloj set hoy = '2027-06-10';
select is(pg_temp.err(format('select public.registrar_deterioro(%L, %L)', pg_temp.v('t'), '{"fecha":"2027-04-01","importe":100,"motivo":"Daño","neto":1000}')), 'ok', 'con un deterioro');
select matches(pg_temp.anular('t'), 'anula primero sus mejoras, reclasificaciones o deterioro', 'primero se anula el deterioro');

select is(pg_temp.anular('a'), 'ok', 'la compra se anula como cualquier egreso');
select results_eq($$select estado, compra_anulada, baja_motivo, baja_fecha from public.activos_fijos() where id = pg_temp.v('a')$$,
  $$values ('baja', true, 'Compra anulada: Compra mal registrada', '2027-06-10'::date)$$, 'el activo deja de estar vigente');
select is(pg_temp.saldo('1230801', 'a'), 0.00, 'su subcuenta queda en cero');
select is(pg_temp.saldo('11'), 99000.00, 'el dinero vuelve a la caja (queda el terreno)');
select is(pg_temp.descuadre('2027-05-31'), '', 'antes de la anulación el reporte sigue cuadrando');
select is(pg_temp.descuadre('2027-06-10'), '', 'y después');
select is((select count(*)::int from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', '2027-05-31') where activo_id = pg_temp.v('a')), 0, 'ya no se deprecia');
select matches(pg_temp.err(format('select public.anular_baja_activo(%L, %L)', pg_temp.v('a'), 'revivir')), '^P0001: La compra de este activo se anuló', 'no se revive');
select is(pg_temp.comprar('a', 'EQ', '2027-03-05', 4800), 'ok', 'reenviar la misma clave no compra de nuevo');
select is((select count(*)::int from app.activo_fijo), 2, 'sigue habiendo dos');

-- Una compra con la baja dada: primero se anula la baja.
select is(pg_temp.comprar('b', 'TERR', '2027-03-05', 500), 'ok', 'otra compra');
select matches(pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v('b'), '{"fecha":"2027-06-01","motivo":"Se perdió"}')), '^P0001: La compra de este activo se pagó el 10/06/2027', 'la baja no es anterior al pago');
select is(pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v('b'), '{"fecha":"2027-06-10","motivo":"Se perdió"}')), 'ok', 'dado de baja');
select matches(pg_temp.anular('b'), 'que está dado de baja: anula primero la baja', 'primero la baja');

-- Las cuentas de una categoría que no se deprecia: fijas mientras la compra viva; anulada, se dejan.
select is(pg_temp.categoria('OBRA', 'Obras en curso', null, '1230102', null), 'ok', 'categoría sin depreciación');
select is(pg_temp.comprar('o', 'OBRA', '2027-06-10', 800), 'ok', 'compra');
select matches(pg_temp.categoria('OBRA', 'Obras en curso', null, '1230103', null), '^P0001: La categoría OBRA tiene compras registradas', 'la cuenta no cambia');
select is(public.comprar_activo('clave-o2', pg_temp.datos('Otra obra', 'OBRA', '2027-06-10', 800)) -> 'previo' ->> 'total', '800.00', 'la compra viva avisa');
select is(pg_temp.anular('o'), 'ok', 'se anula la compra');
select is(pg_temp.categoria('OBRA', 'Obras en curso', null, '1230103', null), 'ok', 'y la cuenta se deja cambiar');

-- Antes del pago, una compra anulada no sale en el reporte.
select is(pg_temp.comprar('p', 'TERR', '2027-06-01', 200), 'ok', 'compra con fecha anterior al pago');
create function pg_temp.listado(p_fecha date) returns int language sql as $$
  select count(*)::int from jsonb_array_elements(public.reporte_activos(p_fecha) -> 'activos') x where x ->> 'codigo' = (select codigo from app.activo_fijo where id = pg_temp.v('p')) $$;
select is(pg_temp.listado('2027-06-05'), 1, 'vigente, sale desde su fecha de compra');
select is(pg_temp.anular('p'), 'ok', 'se anula');
select is(pg_temp.listado('2027-06-05'), 0, 'anulada, no sale antes del pago');
select is(pg_temp.descuadre('2027-06-05'), '', 'y cuadra');

select * from finish();
rollback;
