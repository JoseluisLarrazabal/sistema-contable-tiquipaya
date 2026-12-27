begin;
select no_plan();

-- INV-04: corregir cuánto valen las unidades cuando la cantidad está bien. Todo ficticio.
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
create temp table r (k text primary key, j jsonb);
grant all on r to authenticated;
create function pg_temp.rpc(p_k text, p_f text, p_datos jsonb) returns text language plpgsql as $$
declare v jsonb;
begin
  execute format('select public.%I($1, $2)', p_f) into v using p_k, p_datos;
  set constraints all immediate; set constraints all deferred;
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.asi(p_k text) returns uuid language sql as $$ select (j ->> 'asiento_id')::uuid from r where k = $1 $$;
create function pg_temp.asiento(p_a uuid) returns text language sql security definer as $$
  select a.tipo || ': ' || string_agg(c.codigo || ' ' || l.debe || '/' || l.haber || coalesce(' ' || f.codigo, ''), ', ' order by l.n)
  from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id
  left join app.centro_costo f on f.id = l.centro_costo_id where a.id = $1 group by a.id, a.tipo $$;
create function pg_temp.glosa(p uuid) returns text language sql security definer as $$ select glosa from app.asiento where id = $1 $$;
create function pg_temp.mov(p uuid) returns text language sql security definer as $$
  select concat_ws(' ', clase, cantidad, valor, saldo_cantidad, saldo_valor) from app.inventario_movimiento where asiento_id = $1 $$;
create function pg_temp.mayor(p_c text) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
  where c.codigo = $1 and c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.stock() returns text language sql as $$ select cantidad || ' / ' || valor from public.materiales() where codigo = 'PANTER' $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo'), ('11', 'Caja', 'deudora', 'activo'), ('2', 'Pasivo', 'acreedora', 'pasivo'), ('21', 'Proveedores', 'acreedora', 'pasivo'), ('13', 'Inventario', 'deudora', 'activo'), ('3', 'Patrimonio', 'acreedora', 'patrimonio'), ('31', 'Saldos', 'acreedora', 'patrimonio'),
  ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Ventas', 'acreedora', 'ingreso'), ('43', 'Sobrantes', 'acreedora', 'ingreso'),
  ('6', 'Gastos', 'deudora', 'gasto'), ('61', 'Costo', 'deudora', 'gasto'), ('64', 'Mermas', 'deudora', 'gasto')) v (codigo, nombre, nat, clase)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('BC', 'Bolsa Común', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC', 'MV', 'AH']) s;
-- Caja con saldo, para vender y comprar al contado; y a quién comprar al crédito.
select public.guardar_caja('CAJ', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.guardar_concepto('SALDO', 'Saldo inicial de caja', 'aporte_patrimonial', 'MV', null, false, true);
select public.guardar_regla('SALDO', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"31","importe":"total"}]');
select public.registrar_ingreso('saldo', '{"concepto":"SALDO","importe":5000,"pagador":"Apertura","glosa":"saldo inicial","fondo":null}');
insert into r values ('prov', to_jsonb(public.guardar_persona(null, 'P-001', 'Proveedora Ficticia', '1234567', 'natural')));
grant execute on all functions in schema pg_temp to authenticated;

set local role authenticated;
select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panters","precio":35,"cuenta_inventario":"13","cuenta_venta":"41","cuenta_costo":"61","fondo":"BC"}');

-- valen: lo que se veía; valor: el total correcto. Baja contra gasto, sube contra ingreso.
create function pg_temp.valorar(p_k text, p_valen numeric, p_valor numeric, p_mas jsonb default '{}', p_q int default 3) returns text language sql as $$
  select pg_temp.rpc($1, 'ajustar_existencia', jsonb_strip_nulls(jsonb_build_object('articulo', 'PANTER', 'contadas', $5, 'quedan', $5, 'valen', $2, 'valor', $3,
    'cuenta', case when $3 < $2 then '64' else '43' end, 'fondo', 'BC', 'motivo', 'Costo mal cargado', 'respaldo', 'Informe 2')) || $4) $$;
create function pg_temp.contar(p_k text, p_contadas int, p_quedan int) returns text language sql as $$
  select pg_temp.rpc($1, 'ajustar_existencia', jsonb_build_object('articulo', 'PANTER', 'contadas', $2, 'quedan', $3, 'motivo', 'Conteo', 'respaldo', 'Acta 4',
    'cuenta', '64', 'fondo', 'BC')) $$;
grant execute on all functions in schema pg_temp to authenticated;

select is(pg_temp.valorar('v0', 1, 90, p_q => 0), 'P0001: no queda ninguna unidad de Panters: no hay nada que valorar', 'sin unidades no hay qué valorar');
select is(pg_temp.rpc('ini', 'cargar_existencia_inicial', '{"articulo":"PANTER","cantidad":3,"valor":100,"cuenta":"31"}'), 'ok', 'tres por Bs 100');

select is(pg_temp.valorar('v1', 100, 75.5), 'ok', 'baja el valor');
select is(pg_temp.stock(), '3 / 75.50', 'mismas unidades, otro valor');
select is(pg_temp.asiento(pg_temp.asi('v1')), 'ajuste: 64 24.50/0.00 BC, 13 0.00/24.50', 'Debe gasto, Haber inventario');
select is(pg_temp.mov(pg_temp.asi('v1')), 'valoracion 0 -24.50 3 75.50', 'deja su fila en el movimiento');
select is(pg_temp.glosa(pg_temp.asi('v1')), 'Ajuste de inventario, baja el valor de 3 de Panters: Costo mal cargado, respaldo Informe 2', 'la glosa lo dice');
select is((select (j ->> 'importe')::numeric from r where k = 'v1'), 24.50, 'el importe es la diferencia');
select is(pg_temp.valorar('v1', 100, 75.5), 'ok', 'repetir el envío no ajusta dos veces');
select is(pg_temp.stock(), '3 / 75.50', 'sigue igual');
select is(pg_temp.valorar('v1', 100, 80), 'P0001: la clave v1 ya se usó con otros datos', 'la misma clave con otro valor se rechaza');

select is(pg_temp.valorar('x', 100, 90), 'P0001: mientras revisabas cambió el valor de Panters: ahora valen Bs 75.50. Revisa el valor', 'valor viejo en pantalla');
select is(pg_temp.valorar('x', 75.5, 90, '{"quedan":2,"contadas":2}') like 'P0001: mientras contabas cambió la existencia%', true, 'unidades viejas en pantalla');
select is(pg_temp.valorar('x', 75.5, 90, '{"contadas":2}'), 'P0001: al corregir el valor las unidades no cambian', 'las unidades no se tocan');
select is(pg_temp.valorar('x', 75.5, 75.5), 'P0001: ese es el valor que ya tienen: no hay nada que ajustar', 'el mismo valor');
select is(pg_temp.valorar('x', 75.5, 0), 'P0001: el valor debe ser mayor que cero', 'mayor que cero');
select is(pg_temp.valorar('x', 75.5, 1.005) like 'P0001: valor admite como máximo 2 decimales', true, 'dos decimales');
select is(pg_temp.valorar('x', 75.5, null), 'P0001: escribe cuánto valen en total', 'hay que escribirlo');
select is(pg_temp.valorar('x', 75.5, 90, '{"motivo":" "}') like 'P0001: %motivo%', true, 'con motivo');
select is(pg_temp.valorar('x', 75.5, 90, '{"respaldo":""}') like 'P0001: %respaldo%', true, 'y respaldo');
select is(pg_temp.stock(), '3 / 75.50', 'ningún rechazo mueve nada');

select is(pg_temp.valorar('v2', 75.5, 90), 'ok', 'sube el valor');
select is(pg_temp.stock(), '3 / 90.00', 'queda en 90');
select is(pg_temp.asiento(pg_temp.asi('v2')), 'ajuste: 13 14.50/0.00, 43 0.00/14.50 BC', 'Debe inventario, Haber ingreso');
select is(pg_temp.mayor('13'), 90.00, 'el libro dice lo mismo que Materiales');
select is((select count(*)::int from jsonb_array_elements(public.conciliacion('2027-06-16') -> 'grupos' -> 'materiales') c where not (c ->> 'coincide')::boolean), 0, 'la conciliación coincide');
select is((select string_agg(clase || ' ' || coalesce(anulable_como, '-'), ', ' order by saldo_valor desc, clase) from public.inventario_movimientos('PANTER')),
  'inicial -, valoracion inicial, valoracion -', 'solo el último se ofrece para anular');
select is(pg_temp.err(format('select public.anular_existencia_inicial(%L, %L)', pg_temp.asi('v1'), 'estaba mal')),
  'P0001: hay movimientos posteriores del artículo: anúlalos antes, o vuelve a contar', 'una valoración vieja no se anula');
select is(pg_temp.err(format('select public.anular_existencia_inicial(%L, %L)', pg_temp.asi('ini'), 'estaba mal')),
  'P0001: hay movimientos posteriores del artículo: anúlalos antes, o vuelve a contar', 'ni la carga anterior a ella');
select is(pg_temp.err(format('select public.anular_existencia_inicial(%L, %L)', pg_temp.asi('v2'), 'estaba mal')), 'ok', 'la última sí');
select is(pg_temp.stock(), '3 / 75.50', 'vuelve el valor');
select is(pg_temp.mayor('13'), 75.50, 'también en el libro');
select is((select clase || ' ' || cantidad || ' ' || valor from public.inventario_movimientos('PANTER') limit 1), 'anulacion 0 -14.50', 'su anulación mueve solo valor');
select is((select (public.inventario_consultar('ajuste', 'v2') ->> 'anulado')::boolean), true, 'y el envío figura anulado');
select is(pg_temp.err(format('select public.anular_existencia_inicial(%L, %L)', pg_temp.asi('v2'), 'estaba mal')), 'P0001: ese asiento ya está anulado', 'una sola vez');

-- Desde ahora vale el costo nuevo: lo que falta sale al promedio corregido. Un envío con el formato de antes sigue igual.
select is(pg_temp.contar('c1', 2, 3), 'ok', 'conteo con el formato de siempre');
select is(pg_temp.asiento(pg_temp.asi('c1')), 'ajuste: 64 25.17/0.00 BC, 13 0.00/25.17', 'al costo nuevo');
select is(pg_temp.contar('c1', 2, 3), 'ok', 'y su reenvío');
select is(pg_temp.stock(), '2 / 50.33', 'no ajusta dos veces');

select pg_temp.como('AUX');
select is(pg_temp.valorar('z', 50.33, 60, p_q => 2), '42501: rol insuficiente', 'la auxiliar no corrige valores');
select pg_temp.como('ADM');
select is(pg_temp.valorar('a1', 50.33, 60, p_q => 2), 'ok', 'Administración sí');

-- ============================================================ compras y ventas alrededor de un cambio de valor
create function pg_temp.comprar(p_k text, p_n int, p_i numeric, p_mas jsonb default '{"forma":"contado"}') returns text language sql as $$
  select pg_temp.rpc($1, 'comprar_articulos', $4 || jsonb_build_object('lineas', jsonb_build_array(jsonb_build_object('articulo', 'PANTER', 'cantidad', $2, 'importe', $3)))) $$;
create function pg_temp.vender(p_k text, p_n int) returns text language sql as $$
  select pg_temp.rpc($1, 'vender', jsonb_build_object('lineas', jsonb_build_array(jsonb_build_object('articulo', 'PANTER', 'cantidad', $2)), 'total', 35 * $2)) $$;
create function pg_temp.anular_recibo(p_k text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', (select j ->> 'operacion_id' from r where k = $1), 'error de registro')) $$;
create function pg_temp.anular_deuda(p_k text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', pg_temp.asi($1), 'error de registro')) $$;
grant execute on all functions in schema pg_temp to authenticated;
create temp table bloqueo as select 'P0001: no se puede anular: el valor de Panters se corrigió después de esta compra. Anula antes ese ajuste de valor o, si ya hubo movimientos después, corrige con un conteo'::text as m;

select is(pg_temp.comprar('cc', 5, 500), 'ok', 'compra al contado');
select is(pg_temp.valorar('a2', 560, 400, p_q => 7), 'ok', 'y después se corrige el valor');
select is(pg_temp.anular_recibo('cc'), (select m from bloqueo), 'la compra al contado anterior al cambio no se anula');
select is(pg_temp.stock(), '7 / 400.00', 'sin tocar la existencia');

select is(pg_temp.vender('s1', 2), 'ok', 'una venta');
select is(pg_temp.valorar('a3', 285.71, 300, p_q => 5), 'ok', 'otro cambio de valor después');
select is(pg_temp.anular_recibo('s1'), 'ok', 'la venta sí se anula');
select is(pg_temp.stock(), '7 / 414.29', 'las unidades vuelven con el costo con que salieron');
select is(pg_temp.mayor('13'), 414.29, 'y el libro dice lo mismo');

select is(pg_temp.comprar('cr', 5, 500, jsonb_build_object('forma', 'credito', 'cuenta', '21', 'persona_id', (select j from r where k = 'prov'))), 'ok', 'compra al crédito, posterior a esos cambios');
select is(pg_temp.valorar('a4', 914.29, 800, p_q => 12), 'ok', 'y otro cambio');
select is(pg_temp.anular_deuda('cr'), (select m from bloqueo), 'la compra al crédito tampoco se anula');
select is(pg_temp.stock(), '12 / 800.00', 'nada cambia');
select is(pg_temp.err(format('select public.anular_existencia_inicial(%L, %L)', pg_temp.asi('a4'), 'estaba mal')), 'ok', 'anulado el ajuste de valor');
select is(pg_temp.anular_deuda('cr'), 'ok', 'la compra ya se anula: un cambio de valor anterior a ella no la traba');
select is(pg_temp.stock(), '7 / 414.29', 'y queda como antes');
select is(pg_temp.mayor('13'), 414.29, 'también en el libro');

select * from finish();
rollback;
