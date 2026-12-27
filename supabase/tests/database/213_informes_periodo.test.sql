begin;
select plan(20);

-- Informes por periodo (otros ingresos, egresos, ventas de materiales): cifras, anulados, monedas, filtros, páginas y roles.
-- El «hoy» se fija: jueves 17-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-17'::date $$;

create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, false, v.moneda
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', 'BOB'), ('11', 'Caja Bs', 'deudora', 'activo', 'BOB'), ('12', 'Inventario panters', 'deudora', 'activo', 'BOB'),
  ('13', 'Caja USD', 'deudora', 'activo', 'USD'), ('3', 'Patrimonio', 'acreedora', 'patrimonio', 'BOB'), ('31', 'Saldos iniciales', 'acreedora', 'patrimonio', 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', 'BOB'), ('41', 'Venta de panters', 'acreedora', 'ingreso', 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', 'BOB'), ('51', 'Costo panters', 'deudora', 'gasto', 'BOB')) v (codigo, nombre, nat, clase, moneda)
order by length(v.codigo), v.codigo;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG', 'MV']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_concepto('LIBRE', 'Alquiler', 'ingreso_libre', 'MV', null, false, true);
select public.guardar_concepto('OTRO', 'Multas', 'ingreso_libre', 'MV', null, false, true);
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);

-- Una operación con su detalle (como la dejan registrar_ingreso y registrar_egreso), sin contabilizar.
create temp table ids (k text primary key, v uuid);
create function pg_temp.op(p_k text, p_sentido text, p_caja text, p_fecha date, p_lineas jsonb, p_quien text) returns void language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object('idempotency_key', p_k, 'sentido', p_sentido, 'caja', p_caja, 'fecha', p_fecha,
    'tc', case when p_caja = 'IUS' then 6.96 end, 'lineas', p_lineas)), false);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', v, p_quien, 'prueba');
  insert into ids values (p_k, v);
end $$;
select pg_temp.op('saldo', 'entrada', 'ING', '2027-01-05', '[{"concepto":"LIBRE","importe":5000}]', 'Apertura');
select pg_temp.op('mayo', 'entrada', 'ING', '2027-05-31', '[{"concepto":"LIBRE","importe":999}]', 'Fuera del periodo');
select pg_temp.op('i1', 'entrada', 'ING', '2027-06-10', '[{"concepto":"LIBRE","importe":100},{"concepto":"OTRO","importe":50}]', 'Pagador Uno');
select pg_temp.op('i2', 'entrada', 'ING', '2027-06-11', '[{"concepto":"LIBRE","importe":70}]', 'Pagador Dos');
select pg_temp.op('i3', 'entrada', 'IUS', '2027-06-12', '[{"concepto":"LIBRE","importe":20}]', 'Pagador Tres');
select pg_temp.op('e1', 'salida', 'ING', '2027-06-12', '[{"concepto":"EGR","importe":40}]', 'Proveedor Uno');
select pg_temp.op('e2', 'salida', 'ING', '2027-06-13', '[{"concepto":"EGR","importe":15}]', 'Proveedor Dos');
select app.anular_operacion((select v from ids where k = 'i2'), '2027-06-17', 'error de registro');
select app.anular_operacion((select v from ids where k = 'e2'), '2027-06-17', 'error de registro');

select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":30,"cuenta_inventario":"12","cuenta_venta":"41","cuenta_costo":"51"}');
select public.cargar_existencia_inicial('i-panter', '{"articulo":"PANTER","cantidad":10,"valor":200,"cuenta":"31"}');
select public.vender('v1', '{"lineas":[{"articulo":"PANTER","cantidad":2}],"total":60}');
insert into ids select 'v2', (public.vender('v2', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":30}') ->> 'operacion_id')::uuid;
select public.anular_recibos(array[(select v from ids where k = 'v2')], 'error de registro');
select pg_temp.flush();

create function pg_temp.ing(p_concepto text default null, p_caja text default null, p_pagina int default 1, p_por int default 1000) returns jsonb language sql as $$
  select public.informe_movimientos('ingresos', '2027-06-01', '2027-06-16', p_concepto, p_caja, p_pagina, p_por) $$;
create function pg_temp.cifras(j jsonb) returns text language sql as $$
  select concat_ws(' ', 'lineas', j ->> 'lineas', 'anuladas', j ->> 'anuladas', 'bs', (j ->> 'bs')::numeric(18, 2), 'usd', (j ->> 'usd')::numeric(18, 2)) $$;
grant execute on all functions in schema pg_temp to authenticated;
grant select on quien to authenticated;
set local role authenticated;

select is(pg_temp.cifras(pg_temp.ing()), 'lineas 4 anuladas 1 bs 150.00 usd 20.00', 'todas las líneas del recibo; lo anulado y lo de otro periodo no suman; monedas aparte');
select is((select string_agg(format('%s %s %s', x ->> 'persona', (x ->> 'importe')::numeric(18, 2), x ->> 'anulado'), '; ') from jsonb_array_elements(pg_temp.ing() -> 'filas') x),
  'Pagador Uno 100.00 false; Pagador Dos 70.00 true; Pagador Tres 20.00 false; Pagador Uno 50.00 false', 'por concepto y fecha, con la fecha de la operación y lo anulado marcado');
select is((select string_agg(format('%s %s %s', x ->> 'nombre', (x ->> 'bs')::numeric(18, 2), (x ->> 'usd')::numeric(18, 2)), '; ') from jsonb_array_elements(pg_temp.ing() -> 'grupos') x),
  'Alquiler 100.00 20.00; Multas 50.00 0.00', 'subtotales por concepto');
select is(pg_temp.cifras(pg_temp.ing('LIBRE')), 'lineas 3 anuladas 1 bs 100.00 usd 20.00', 'filtro por concepto');
select is(pg_temp.cifras(pg_temp.ing(p_caja => 'IUS')), 'lineas 1 anuladas 0 bs 0.00 usd 20.00', 'filtro por medio');
select is(pg_temp.cifras(pg_temp.ing(p_pagina => 2, p_por => 3)) || ' filas ' || jsonb_array_length(pg_temp.ing(p_pagina => 2, p_por => 3) -> 'filas'),
  'lineas 4 anuladas 1 bs 150.00 usd 20.00 filas 1', 'los totales son de todo el periodo aunque se pida una página');
select is(jsonb_array_length(pg_temp.ing('LIBRE') -> 'conceptos') || ' ' || jsonb_array_length(pg_temp.ing('LIBRE') -> 'medios'), '2 2', 'las opciones no se achican al filtrar');
select is(pg_temp.cifras(public.informe_movimientos('egresos', '2027-06-01', '2027-06-16')), 'lineas 2 anuladas 1 bs 40.00 usd 0.00', 'egresos: solo la serie EG');

select is((select concat_ws(' ', j ->> 'lineas', j ->> 'anuladas', (j ->> 'cantidad')::int, (j ->> 'bs')::numeric(18, 2), (j ->> 'costo')::numeric(18, 2), (j ->> 'diferencia')::numeric(18, 2))
  from public.informe_ventas_materiales('2027-06-01', '2027-06-17') j), '2 1 2 60.00 40.00 20.00', 'venta y costo en positivo; la anulada no suma');
select is((select concat_ws(' ', (x ->> 'cantidad')::int, (x ->> 'venta')::numeric(18, 2), (x ->> 'costo')::numeric(18, 2), (x ->> 'diferencia')::numeric(18, 2))
  from public.informe_ventas_materiales('2027-06-01', '2027-06-17') j cross join jsonb_array_elements(j -> 'filas') x where x ->> 'anulado' = 'false'),
  '2 60.00 40.00 20.00', 'la línea: cantidad, precio de venta, costo y diferencia');
select is(public.informe_ventas_materiales('2027-06-01', '2027-06-17', 'NADA') ->> 'lineas', '0', 'filtro por artículo');

select throws_ok($$select public.informe_movimientos('otro', '2027-06-01', '2027-06-16')$$, 'P0001', 'informe no válido', 'tipo desconocido');
select throws_ok($$select public.informe_movimientos('egresos', '2027-06-16', '2027-06-01')$$, 'P0001', null, 'periodo al revés');
select throws_ok($$select public.informe_movimientos('egresos', '2026-01-01', '2027-06-01')$$, 'P0001', null, 'más de 366 días');
select throws_ok($$select public.informe_ventas_materiales('2027-06-01', '2027-06-16', null, 0)$$, 'P0001', null, 'página cero');

select pg_temp.como('VEN');
select is(pg_temp.cifras(pg_temp.ing()), 'lineas 4 anuladas 1 bs 150.00 usd 20.00', 'el delegado ve lo mismo');
select pg_temp.como('FIS');
select lives_ok($$select public.informe_ventas_materiales('2027-06-01', '2027-06-17')$$, 'fiscalización también');
select pg_temp.como('AUX');
select throws_ok($$select public.informe_movimientos('egresos', '2027-06-01', '2027-06-16')$$, '42501', null, 'la auxiliar no ve egresos');
select throws_ok($$select public.informe_ventas_materiales('2027-06-01', '2027-06-16')$$, '42501', null, 'ni costos');
select pg_temp.como('ADM-B');
select is(pg_temp.cifras(pg_temp.ing()), 'lineas 0 anuladas 0 bs 0.00 usd 0.00', 'otra organización no ve nada');

select * from finish();
rollback;
