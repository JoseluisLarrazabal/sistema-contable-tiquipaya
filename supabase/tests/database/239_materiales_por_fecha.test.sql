begin;
select plan(17);

-- QA del 28-dic, parte E: stock de materiales de fecha a fecha, movimientos por rango y reporte de varias cajas. Hoy: miércoles 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);

select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000c');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo'), ('11', 'Caja Bs', 'deudora', 'activo'), ('12', 'Inventario', 'deudora', 'activo'),
  ('13', 'Caja dos', 'deudora', 'activo'), ('14', 'Caja tres', 'deudora', 'activo'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio'), ('31', 'Saldos iniciales', 'acreedora', 'patrimonio'),
  ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Ventas', 'acreedora', 'ingreso'),
  ('5', 'Gastos', 'deudora', 'gasto'), ('51', 'Costo', 'deudora', 'gasto')) v (codigo, nombre, nat, clase)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG', 'MV']) s;
select public.guardar_caja(v.c, v.c, 'ingresos', 'BOB', v.cta) from (values ('CAJ', '11'), ('DOS', '13'), ('TRE', '14')) v (c, cta);
select public.asignar_caja('a0000000-0000-0000-0000-00000000000c', 'ingresos', 'BOB', 'CAJ');
select public.guardar_concepto('SALDO', 'Saldo inicial de caja', 'aporte_patrimonial', 'MV', null, false, true);
select public.guardar_regla('SALDO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"31","importe":"total"}]');
select public.registrar_ingreso('saldo', '{"concepto":"SALDO","importe":5000,"pagador":"Apertura","glosa":"saldo inicial","fondo":null}');
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-10'::date $$;
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":30,"cuenta_inventario":"12","cuenta_venta":"41","cuenta_costo":"51"}');
create temp table res (k text primary key, j jsonb);

-- El «hoy» avanza: 10-jun existencia inicial de 10 (Bs 100), 12-jun venta de 3, 14-jun compra de 5 y venta de 1, 16-jun se anulan la venta del 12
-- (anterior al rango 14-16) y la del 14 (registrada y anulada dentro).
select public.cargar_existencia_inicial('i', '{"articulo":"PANTER","cantidad":10,"valor":100,"cuenta":"31"}');
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-12'::date $$;
insert into res values ('v1', public.vender('v1', '{"lineas":[{"articulo":"PANTER","cantidad":3}],"total":90}'));
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-14'::date $$;
select public.comprar_articulos('c1', '{"lineas":[{"articulo":"PANTER","cantidad":5,"importe":60}],"forma":"contado"}');
insert into res values ('v2', public.vender('v2', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":30}'));
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
select public.anular_recibos(array[(j ->> 'operacion_id')::uuid], 'error de registro') from res order by k;

create function pg_temp.st(p_desde date, p_hasta date) returns text language sql as $$
  select concat_ws(' ', inicial, entro, salio, final) from public.materiales_periodo(p_desde, p_hasta) where codigo = 'PANTER' $$;
select is(pg_temp.st('2027-06-14', '2027-06-16'), '7 8 0 15', 'inicial 7; entran la compra (5) y la venta anterior anulada (3); la venta registrada y anulada dentro no cuenta');
select is(pg_temp.st('2027-06-01', '2027-06-16'), '0 15 0 15', 'todo dentro del rango: las dos ventas anuladas no suman');
select is(pg_temp.st('2027-06-12', '2027-06-12'), '10 0 3 7', 'una anulada después del rango cuenta normal');
select is(pg_temp.st('2027-06-16', '2027-06-16'), '11 4 0 15', 'anular el 16 lo del 12 y del 14: entradas de ese día');
select is(pg_temp.st(null, null), pg_temp.st('2027-06-16', '2027-06-16'), 'sin fechas, hoy');
select is((select count(*)::int from generate_series('2027-06-09'::date, '2027-06-16', '1 day') d (a),
             generate_series('2027-06-09'::date, '2027-06-16', '1 day') h (b), public.materiales_periodo(a::date, b::date) x
           where a <= b and (x.inicial + x.entro - x.salio <> x.final or x.inicial_valor + x.entro_valor - x.salio_valor <> x.final_valor)), 0,
  'inicial + entró - salió = final, en unidades y en valor, para todo rango');
select is((select concat_ws(' ', final, final_valor) from public.materiales_periodo() where codigo = 'PANTER'),
  (select concat_ws(' ', cantidad, valor) from public.materiales() where codigo = 'PANTER'), 'al terminar hoy es el stock de hoy');
select throws_ok($$select * from public.materiales_periodo('2027-06-15', '2027-06-14')$$, 'P0001', null, 'fechas al revés');
select throws_ok($$select * from public.materiales_periodo('2027-06-17', '2027-06-17')$$, 'P0001', null, 'fecha futura');
select is((select count(*)::int from public.inventario_movimientos('PANTER')), 6, 'sin fechas, todos los movimientos');
select is((select string_agg(clase, ' ' order by clase) from public.inventario_movimientos('PANTER', '2027-06-14', '2027-06-14')), 'compra venta', 'por rango');

-- Varias cajas: CAJ entrega 100 a DOS y 40 a TRE.
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'MV', null, false, true);
select public.guardar_regla('TRASP', 'salida', null, '2027-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select public.registrar_traspaso('t1', jsonb_build_object('origen', 'CAJ', 'destino', 'DOS', 'importe', 100, 'glosa', 'prueba', 'referencia', 'boleta ficticia'));
select public.registrar_traspaso('t2', jsonb_build_object('origen', 'CAJ', 'destino', 'TRE', 'importe', 40, 'glosa', 'prueba', 'referencia', 'boleta ficticia'));
create temp table rc as select public.reporte_caja('ingresos') -> 'cajas' as j;
select is((select c -> 'entregas' from rc, jsonb_array_elements(rc.j) c where c ->> 'codigo' = 'CAJ'),
  '[{"caja":"DOS","hechas":100.00,"recibidas":0},{"caja":"TRE","hechas":40.00,"recibidas":0}]'::jsonb, 'cada caja dice con quién fueron sus entregas');
select is((select c -> 'entregas' from rc, jsonb_array_elements(rc.j) c where c ->> 'codigo' = 'DOS'),
  '[{"caja":"CAJ","hechas":0,"recibidas":100.00}]'::jsonb, 'y el que recibe, de quién');
select is((select sum((c ->> 'entregas_hechas')::numeric) from rc, jsonb_array_elements(rc.j) c), 140.00, 'el total de entregas no cambia');

-- REP-01/02 de varias cajas: la venta de hoy en la caja general.
insert into res values ('v3', public.vender('v3', '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":30}'));
select is(public.reporte_ingresos(null, null, 'DOS,TRE') -> 'total' ->> 'bs', '0', 'cajas sin ventas');
select is((public.resumen_ingresos(null, null, 'DOS,CAJ') -> 'grupos'), (public.resumen_ingresos(null, null, 'CAJ') -> 'grupos'), 'con la general entre las elegidas, sale lo suyo');
select is(public.reporte_ingresos(null, null, 'CAJ') -> 'total', public.reporte_ingresos(null, null, 'CAJ,TRE') -> 'total', 'un solo código sigue igual');

select * from finish();
rollback;
