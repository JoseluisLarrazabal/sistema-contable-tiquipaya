begin;
select no_plan();

-- Subcuenta por activo en los movimientos y en los libros. Todo es ficticio.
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

-- ============================================================ la subcuenta en cada movimiento
update reloj set hoy = '2027-01-05'; -- pagadas el mismo día de la compra
select is(pg_temp.comprar('a', 'EQ', '2027-01-05', 4800), 'ok', 'compra a');
select is(pg_temp.comprar('b', 'EQ', '2027-01-05', 2400), 'ok', 'compra b');
update reloj set hoy = '2027-06-10';
-- v ya estaba en los libros: su costo y lo depreciado no tienen subcuenta.
select is(pg_temp.err($$select app.crear_asiento('2027-01-05', 'ajuste', 'Saldos anteriores ficticios', '[{"cuenta":"1230801","debe":1200},{"cuenta":"1240105","haber":200},{"cuenta":"21","haber":1000}]')$$), 'ok', 'lo anterior, sin subcuenta');
insert into ids select 'v', public.guardar_activo(null, '{"categoria":"EQ","nombre":"Activo v","fecha_compra":"2027-01-05","costo":1200,"dep_inicial":200,"dep_inicial_hasta":"2027-01-31"}');
select is(pg_temp.depreciar('2027-03-31'), 'ok', 'depreciación de enero a marzo');
select is((select count(*)::int from pg_temp.lineas((select asiento_id from app.depreciacion)) where cuenta = '51' and sub is null), 1, 'el gasto sigue agrupado');
select results_eq($$select sub from pg_temp.lineas((select asiento_id from app.depreciacion)) where cuenta = '1240105' order by sub$$, $$values (1), (2), (3)$$, 'la acumulada, una línea por activo');

-- Los libros.
create function pg_temp.cuenta(p text) returns uuid language sql as $$ select id from app.cuenta where codigo = p $$;
select is((select string_agg((x ->> 'subcuenta') || ' ' || (x ->> 'nombre'), ', ' order by x ->> 'subcuenta')
  from jsonb_array_elements(public.libro_subcuentas(pg_temp.cuenta('1230801'), '2027-01-01', '2027-06-10') -> 'personas') x where x ? 'subcuenta'),
  '1230801-0001 Activo a, 1230801-0002 Activo b', 'Subcuentas: cada activo con su número y su nombre');
select results_eq($$select distinct x ->> 'subcuenta' from jsonb_array_elements(public.libro_subcuentas(pg_temp.cuenta('1240105'), '2027-01-01', '2027-06-10') -> 'personas') x where x ? 'subcuenta' order by 1$$,
  $$values ('1240105-0001'), ('1240105-0002'), ('1240105-0003')$$, 'el mismo número en la acumulada');
select is(public.libro_subcuentas(pg_temp.cuenta('1230801'), '2027-01-01', '2027-06-10') #>> '{total,saldo_final}', '8400.00', 'el total es el de la cuenta, con lo que no tiene subcuenta');
select results_eq($$select x ->> 'subcuenta', x ->> 'persona', (x ->> 'debe')::numeric
  from jsonb_array_elements(public.libro_mayor(pg_temp.cuenta('1230801'), '2027-01-01', '2027-06-10', p_persona => pg_temp.v('a')) -> 'movimientos') x$$,
  $$values ('1230801-0001', 'Activo a', 4800.00)$$, 'el Mayor de una subcuenta');
select ok(public.libro_diario('2027-01-01', '2027-06-10', p_buscar => 'activo b') #>> '{asientos,0,lineas,0,subcuenta}' like '1230801-0002', 'el Diario la muestra y se busca por el nombre del activo');
select ok((select bool_and((c ->> 'auxiliar')::boolean = (c ->> 'codigo' in ('1230801', '1240105'))) from jsonb_array_elements(public.libro_opciones() #> '{planes,0,cuentas}') c), 'solo las cuentas con activos llevan subcuenta');

-- Un asiento manual en la misma cuenta sigue sin pedir activo, y no puede indicar uno.
select is(pg_temp.err($$select public.registrar_asiento_manual('m-1', '{"fecha":"2027-04-01","glosa":"Manual ficticio","respaldo":"x","lineas":[{"cuenta":"1230801","debe":10},{"cuenta":"21","haber":10}]}')$$), 'ok', 'lo manual no exige activo');
select matches(pg_temp.err(format($$select public.registrar_asiento_manual('m-2', '{"fecha":"2027-04-01","glosa":"Manual","respaldo":"x","lineas":[{"cuenta":"1230801","debe":10,"activo_id":"%s"},{"cuenta":"21","haber":10}]}')$$, pg_temp.v('a'))), '^P0001', 'ni puede indicarlo');
select matches(pg_temp.err(format($$select app.crear_asiento('2027-04-01', 'ajuste', 'x', '[{"cuenta":"1230801","debe":10,"activo_id":"%s","persona_id":"%s"},{"cuenta":"21","haber":10}]')$$, pg_temp.v('a'), gen_random_uuid())), '^(23514|P0002)', 'una línea no lleva activo y persona');

-- Reclasificación: conserva el número en las cuentas nuevas.
select is(pg_temp.err(format('select public.reclasificar_activo(%L, %L)', pg_temp.v('a'), '{"fecha":"2027-04-02","categoria":"MAQ","motivo":"Es maquinaria"}')), 'ok', 'reclasificación');
select is(pg_temp.saldo('1230801', 'a'), 0.00, 'la subcuenta vieja queda en cero');
select is(pg_temp.saldo('1230804', 'a'), 4800.00, 'y el costo está en la nueva, con su número');
select is(pg_temp.saldo('1240108', 'a'), -300.00, 'también la acumulada');

-- Deterioro, con su cuenta.
select is(pg_temp.err(format('select public.registrar_deterioro(%L, %L)', pg_temp.v('b'), '{"fecha":"2027-04-02","importe":100,"motivo":"Daño","neto":2250}')), 'ok', 'deterioro');
select is(pg_temp.saldo('1240201', 'b'), -100.00, 'va a la subcuenta del activo');

-- Mejora: se enlaza al asiento que la pagó y pasa a la subcuenta.
insert into ids select 'pago', app.crear_asiento('2027-04-03', 'ajuste', 'Pago ficticio de una mejora', '[{"cuenta":"1230801","debe":600},{"cuenta":"21","haber":600}]');
select is(pg_temp.err(format('select public.registrar_mejora(%L, %L)', pg_temp.v('b'), jsonb_build_object('importe', 600, 'motivo', 'Mejora', 'neto', 2150, 'vida_util_anios', null,
  'asiento_numero', (select numero::text from app.asiento where id = pg_temp.v('pago'))))), 'ok', 'mejora');
select is(pg_temp.saldo('1230801', 'b'), 3000.00, 'en la subcuenta del activo');
select is(pg_temp.saldo('1230801'), 4210.00, 'sin mover el saldo de la cuenta: b 2.400 y 600 pagados, v 1.200 sin subcuenta y 10 manual (el traspaso a la subcuenta suma cero)');

-- Baja de lo que venía de antes: sale de la cuenta lo que no tiene subcuenta, y las subcuentas quedan en cero.
select is(pg_temp.depreciar('2027-05-31'), 'ok', 'depreciación de abril y mayo');
update app.activo_fijo set asiento_id = (select id from app.asiento where glosa = 'Saldos anteriores ficticios') where id = pg_temp.v('v'); -- sin el asiento de su compra no sale de su cuenta
select is(pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v('v'), '{"fecha":"2027-06-02","motivo":"Se quemó"}')), 'ok', 'baja de v');
select is(pg_temp.saldo('1240105', 'v'), 0.00, 'su subcuenta en cero');
select is(pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v('b'), '{"fecha":"2027-06-02","motivo":"Se quemó"}')), 'ok', 'baja de b');
select is(concat_ws(' ', pg_temp.saldo('1230801', 'b'), pg_temp.saldo('1240105', 'b'), pg_temp.saldo('1240201', 'b')), '0.00 0.00 0.00', 'b no deja nada en sus subcuentas');
select is(pg_temp.err(format('select public.anular_baja_activo(%L, %L)', pg_temp.v('b'), 'No era')), 'ok', 'anular la baja');
select is(pg_temp.saldo('1230801', 'b'), 3000.00, 'devuelve la subcuenta');
select is(pg_temp.err(format('select public.anular_movimiento_activo(%L, %L)', (select id from app.activo_movimiento where activo_id = pg_temp.v('b') and tipo = 'mejora'), 'x')),
  'P0001: Anula primero la depreciación al 31/05/2027: se calculó contando este movimiento.', 'con depreciación posterior, no');
select is(pg_temp.err(format('select public.anular_baja_activo(%L, %L)', pg_temp.v('v'), 'No era')), 'ok', 'anular la baja de v, que salió con la misma depreciación');
select is(pg_temp.err(format('select public.anular_depreciacion(%L, %L)', (select id from app.depreciacion where hasta = '2027-05-31' and anulacion_id is null), 'x')), 'ok', 'anulada');
select is(pg_temp.err(format('select public.anular_movimiento_activo(%L, %L)', (select id from app.activo_movimiento where activo_id = pg_temp.v('b') and tipo = 'mejora'), 'x')), 'ok', 'anulada la mejora');
select is(pg_temp.saldo('1230801', 'b'), 2400.00, 'la subcuenta vuelve a la compra');

-- Cambio de plan: cada subcuenta pasa a la cuenta del plan nuevo con su activo.
create temp table antes as select pg_temp.saldo('1230804', 'a') as costo;
grant select on antes to authenticated;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2027-06-01', 'a0000000-0000-0000-0000-00000000000c');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select c.org_id, (select id from app.plan_cuentas where codigo = 'v1'), c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar, c.moneda, c.rubro_eeff
from app.cuenta c where c.plan_id = (select id from app.plan_cuentas where codigo = 'v0') order by length(c.codigo), c.codigo;
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol = 'CON';
select is(pg_temp.err(format('select public.traspasar_saldos_plan(%L)', (select id from app.plan_cuentas where codigo = 'v1'))), 'ok', 'los saldos pasan al plan nuevo');
select results_eq($$select p.codigo, sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.plan_cuentas p on p.id = c.plan_id
  where c.codigo = '1230804' and l.activo_id = pg_temp.v('a') group by p.codigo order by p.codigo$$,
  $$select x.plan, x.saldo from (values ('v0', 0::numeric), ('v1', (select costo from antes))) x (plan, saldo)$$, 'con el activo en cada línea');

select * from finish();
rollback;
