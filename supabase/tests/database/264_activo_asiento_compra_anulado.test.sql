begin;
select no_plan();

-- Un activo enlazado al asiento de su compra por el número: ese asiento no se anula por debajo del activo. Todo es ficticio.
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
select public.guardar_concepto('VARIOS', 'Ingresos varios', 'ingreso_libre', 'RC', 'F1', false, true, true, '{CON}');
select public.guardar_regla_simple('VARIOS', '41', false, true, null, '2027-01-01');

create function pg_temp.categoria(p_codigo text, p_nombre text, p_vida int, p_activo text, p_acumulada text) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_activo_categoria(%L)', jsonb_build_object('codigo', p_codigo, 'nombre', p_nombre, 'deprecia', p_acumulada is not null, 'vida_util_anios', p_vida,
    'cuenta_activo', p_activo, 'cuenta_gasto', case when p_acumulada is not null then '51' end, 'cuenta_acumulada', p_acumulada, 'fondo', 'F1'))) $$;
select is(concat_ws(' ', pg_temp.categoria('EQ', 'Equipos', 4, '1230801', '1240105'), pg_temp.categoria('MAQ', 'Maquinaria', 5, '1230804', '1240108'),
  pg_temp.categoria('TERR', 'Terrenos', null, '1230101', null)), 'ok ok ok', 'categorías ficticias');
update app.org set activo_ganancia = '41', activo_perdida = '52', activo_deterioro = '6410105', activo_deterioro_acumulado = '1240201' where id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- Dinero en la caja.
select is(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"fondo-1","sentido":"entrada","caja":"ING","fecha":"2027-01-02","lineas":[{"concepto":"VARIOS","importe":100000}]}')$$), 'ok', 'hay dinero en la caja');

create function pg_temp.saldo(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.depreciar(p_hasta date) returns text language plpgsql as $$
begin
  perform public.registrar_depreciacion(p_hasta, (select sum(importe) from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', p_hasta)));
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;

create function pg_temp.asentar(p_k text, p_importe numeric) returns text language plpgsql as $$
begin
  insert into ids values (p_k, (public.registrar_asiento_manual('clave-' || p_k, jsonb_build_object('fecha', '2027-03-05', 'glosa', 'Compra ficticia', 'respaldo', 'Factura 1',
    'lineas', jsonb_build_array(jsonb_build_object('cuenta', '1230801', 'debe', p_importe), jsonb_build_object('cuenta', '21', 'haber', p_importe)))) ->> 'asiento_id')::uuid);
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.num(p_k text) returns text language sql as $$ select numero::text from app.asiento where id = pg_temp.v(p_k) $$;
create function pg_temp.activo(p_k text, p_numero text) returns text language plpgsql as $$
declare v uuid;
begin
  v := public.guardar_activo((select i.v from ids i where i.k = p_k), jsonb_build_object('categoria', 'EQ', 'nombre', 'Activo ' || p_k, 'fecha_compra', '2027-03-05', 'costo', 4800, 'asiento_numero', p_numero, 'asiento_anio', '2027'));
  insert into ids values (p_k, v) on conflict (k) do nothing;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.anular(p_k text) returns text language sql as $$ select pg_temp.err(format('select public.anular_asiento_manual(%L, %L)', pg_temp.v(p_k), 'mal registrado')) $$;
create function pg_temp.baja(p_k text, p_mas jsonb default '{}') returns text language sql as $$
  select pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v(p_k), '{"fecha":"2027-04-20","motivo":"Se rompió"}'::jsonb || p_mas)) $$;

create function pg_temp.mover(p_k text, p_que text, p_datos jsonb) returns text language sql as $$ select pg_temp.err(format('select public.%I(%L, %L)', p_que, pg_temp.v(p_k), p_datos)) $$;

-- ============================================================ anulado antes de depreciar: ni se deprecia ni sale de una cuenta en la que no está
select is(concat_ws(' ', pg_temp.asentar('c1', 4800), pg_temp.activo('a', pg_temp.num('c1'))), 'ok ok', 'un activo con el asiento de su compra');
select is(pg_temp.anular('c1'), 'ok', 'sin movimientos, el asiento se anula');
select matches(pg_temp.depreciar('2027-03-31'), '^P0001: El asiento de la compra está anulado en: AF-0001', 'no se deprecia');
select matches(pg_temp.baja('a'), '^P0001: El asiento de la compra está anulado en: AF-0001', 'ni se da de baja con asiento');
select matches(pg_temp.mover('a', 'registrar_deterioro', '{"fecha":"2027-03-20","importe":100,"motivo":"Daño","neto":4800}'), 'anulado en: AF-0001', 'ni se deteriora');
select matches(pg_temp.mover('a', 'reclasificar_activo', '{"fecha":"2027-03-20","categoria":"MAQ","motivo":"Era maquinaria"}'), 'anulado en: AF-0001', 'ni se reclasifica');
select is(pg_temp.saldo('1230801'), 0.00, 'la cuenta queda en cero, no en negativo');
savepoint suelto;
select is(concat_ws(' ', pg_temp.activo('a', null), pg_temp.baja('a', '{"sin_asiento":true}')), 'ok ok', 'si nunca estuvo en los libros: sin número, y la baja sin asiento');
select is(pg_temp.saldo('1230801'), 0.00, 'sin tocar la cuenta');
rollback to suelto;
select is(pg_temp.activo('a', null), 'ok', 'sin número en la ficha');
select is(pg_temp.asentar('otro', 4800), 'ok', 'la cuenta tiene el costo de otro activo');
select matches(pg_temp.baja('a', '{"fecha":"2027-03-20"}'), '^P0001: Anota en la ficha de AF-0001 el número del asiento de su compra', 'y este no sale con él');
select matches(pg_temp.mover('a', 'reclasificar_activo', '{"fecha":"2027-03-20","categoria":"MAQ","motivo":"Era maquinaria"}'), '^P0001: Anota en la ficha de AF-0001', 'ni se reclasifica');
rollback to suelto;

-- el asiento anotado es de menos que el costo de la ficha
select is(concat_ws(' ', pg_temp.asentar('corto', 4000), pg_temp.activo('a', pg_temp.num('corto'))), 'ok ok', 'asiento por menos que el costo');
select matches(pg_temp.baja('a', '{"fecha":"2027-03-20"}'), '^P0001: En la cuenta 1230801 hay Bs 4000,00 y el activo costó Bs 4800,00: no alcanza', 'la cuenta no queda en negativo');
rollback to suelto;

-- ============================================================ con depreciación: primero el asiento corregido
select is(concat_ws(' ', pg_temp.asentar('c2', 4800), pg_temp.activo('a', pg_temp.num('c2')), pg_temp.depreciar('2027-03-31')), 'ok ok ok', 'con el asiento bueno se deprecia');
select matches(pg_temp.anular('c2'), '^P0001: Este asiento es la compra del activo AF-0001, que ya tiene depreciación', 'el asiento ya no se anula por debajo');
select matches(pg_temp.activo('a', null), '^P0001: AF-0001 ya tiene depreciación u otros movimientos: el asiento de su compra se cambia por otro', 'ni quitando antes el número');
savepoint deterioro;
select is(pg_temp.err(format('select public.anular_depreciacion(%L, %L)', (select id from app.depreciacion), 'prueba')), 'ok', 'sin depreciación');
select is(pg_temp.mover('a', 'registrar_deterioro', '{"fecha":"2027-03-20","importe":100,"motivo":"Daño","neto":4800}'), 'ok', 'con un deterioro');
select matches(pg_temp.anular('c2'), 'AF-0001, que ya tiene depreciación u otros movimientos', 'tampoco se anula');
rollback to deterioro;
select is(concat_ws(' ', pg_temp.asentar('c3', 4800), pg_temp.activo('a', pg_temp.num('c3')), pg_temp.anular('c2')), 'ok ok ok', 'registrado y anotado el corregido, el anterior se anula');
select is(pg_temp.saldo('1230801'), 4800.00, 'queda una sola compra');

-- ============================================================ con la baja dada
select is(pg_temp.baja('a'), 'ok', 'baja');
select matches(pg_temp.anular('c3'), '^P0001: Este asiento es la compra del activo AF-0001, que está dado de baja', 'primero se anula la baja');
select is(pg_temp.saldo('1230801'), 0.00, 'la cuenta queda en cero');

-- ============================================================ enlazado al asiento de un egreso: el recibo tampoco se anula a medias
select is(pg_temp.err($$select public.guardar_concepto('EQUIPO', 'Compra de equipo', 'egreso', 'EG', 'F1', false, true, true, '{CON}')$$), 'ok', 'concepto de egreso');
select is(pg_temp.err($$select public.guardar_regla_simple('EQUIPO', '1230801', false, false, null, '2027-01-01')$$), 'ok', 'contra la cuenta del activo');
select is(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"egreso-1","sentido":"salida","caja":"ING","fecha":"2027-03-05","lineas":[{"concepto":"EQUIPO","importe":4800}]}')$$), 'ok', 'egreso');
insert into ids select 'eg', id from app.operacion where idempotency_key = 'egreso-1';
insert into ids select 'eg_as', id from app.asiento where operacion_id = pg_temp.v('eg');
select is(concat_ws(' ', pg_temp.activo('b', pg_temp.num('eg_as')), pg_temp.depreciar('2027-03-31')), 'ok ok', 'activo enlazado y depreciado');
select matches(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', pg_temp.v('eg'), 'mal registrado')), '^P0001: Este asiento es la compra del activo AF-0002', 'el egreso no se anula');
select is((select count(*)::int from app.operacion where revierte_a = pg_temp.v('eg')), 0, 'y no queda un recibo anulado con su asiento pendiente');

-- Se llaman una vez por vehículo: en lenguaje sql se planificarían cada vez y «Falta pagar» volvería a pasar de 8 s.
select is((select count(*)::int from pg_proc p join pg_language l on l.oid = p.prolang join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'app' and l.lanname = 'plpgsql'
  and p.proname in ('bloqueos_de', 'semanas_retorno', 'semanas_en_servicio', 'frecuencia_semanas', 'primera_gestion', 'placa_anterior', 'hojas_debidas', 'frecuencias_atrasadas')), 8, 'guardan su plan');

select * from finish();
rollback;
