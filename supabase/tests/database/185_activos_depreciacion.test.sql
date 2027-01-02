begin;
select no_plan();

-- ACT-02 y ACT-03: depreciación por periodo, venta y baja de activos fijos.
create temp table dia (d date);
insert into dia values ('2028-02-10');
grant select on dia to authenticated;
create function app.hoy_prueba() returns date language sql stable security definer set search_path = '' as $$ select d from pg_temp.dia $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select app.hoy_prueba() $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('CON-B', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(y) from generate_series(2027, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB', v.rubro
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, null), ('11', 'Caja', 'deudora', 'activo', true, 'Disponibilidades'), ('12', 'Equipos', 'deudora', 'activo', true, 'Bienes de uso'),
  ('13', 'Dep. acumulada equipos', 'acreedora', 'activo', true, 'Bienes de uso'), ('14', 'Terrenos', 'deudora', 'activo', true, 'Bienes de uso'), ('15', 'Dep. acumulada otra', 'acreedora', 'activo', true, 'Bienes de uso'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, null), ('31', 'Capital', 'acreedora', 'patrimonio', true, null),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, null), ('41', 'Ganancia por venta de activos', 'acreedora', 'ingreso', true, null),
  ('5', 'Gastos', 'deudora', 'gasto', false, null), ('51', 'Depreciación equipos', 'deudora', 'gasto', true, null), ('52', 'Pérdida por baja de activos', 'deudora', 'gasto', true, null)) v (codigo, nombre, nat, clase, imp, rubro)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.configurar_serie('RC', 'RC', 0);
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_concepto('VACT', 'Venta de activo', 'ingreso_libre', 'RC', 'F1', false, true, true, '{CON}');
select public.guardar_regla_simple('VACT', '41', false, true, null, '2027-01-01');

create function pg_temp.activo(p_k text, p_cat text, p_compra date, p_costo numeric, p_mas jsonb default '{}') returns text language plpgsql as $$
begin
  insert into ids values (p_k, public.guardar_activo(null, jsonb_build_object('categoria', p_cat, 'nombre', 'Activo ' || p_k, 'fecha_compra', p_compra, 'costo', p_costo) || p_mas));
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.previa(p_hasta date) returns numeric language sql as $$ select coalesce(sum(importe), 0) from public.depreciacion_previa(p_hasta) $$;
-- Registra lo que se ve y guarda su id; devuelve el total.
create function pg_temp.dep(p_hasta date) returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_depreciacion(p_hasta, pg_temp.previa(p_hasta));
  insert into ids values ('dep' || p_hasta, (v ->> 'id')::uuid) on conflict (k) do update set v = excluded.v;
  return v ->> 'total';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.a(p_k text) returns table (acumulada numeric, neto numeric, hasta date, estado text) language sql as $$
  select acumulada, costo - acumulada, depreciado_hasta, estado from public.activos_fijos() where id = pg_temp.v(p_k) $$;
create function pg_temp.cuadre(p_fecha date default app.hoy_prueba()) returns table (cuenta text, registro numeric, libros numeric) language sql as $$
  select x ->> 'cuenta', (x ->> 'registro')::numeric, (x ->> 'libros')::numeric from jsonb_array_elements(public.reporte_activos(p_fecha) -> 'cuadre') x $$;
create function pg_temp.saldo(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.asiento_de(p uuid) returns table (cuenta text, debe numeric, haber numeric, fondo text) language sql as $$
  select c.codigo, l.debe, l.haber, f.codigo from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id left join app.centro_costo f on f.id = l.centro_costo_id where l.asiento_id = p order by l.n $$;

select pg_temp.como('CON');
-- ============================================================ categorías: cuentas y fondo
select lives_ok($$select public.guardar_activo_categoria('{"codigo":"TERRENO","nombre":"Terrenos","deprecia":false,"cuenta_activo":"14","fondo":"F1"}')$$, 'un terreno lleva solo la cuenta del costo');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"TERRENO","nombre":"Terrenos","deprecia":false,"cuenta_gasto":"51","cuenta_acumulada":"13"}')$$), '^P0001: una categoría que no se deprecia', 'y no cuentas de depreciación');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4,"cuenta_gasto":"51"}')$$), '^P0001: elige las dos cuentas', 'gasto y acumulada van juntas');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4,"cuenta_gasto":"51","cuenta_acumulada":"12"}')$$), '^P0001: la cuenta 12 no sirve', 'la acumulada resta al activo');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4,"cuenta_activo":"11"}')$$), '^P0001: la cuenta 11 no sirve', 'ni una cuenta de caja');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4,"fondo":"NO"}')$$), '^P0002: el fondo NO no existe', 'el fondo existe');
select lives_ok($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4}')$$, 'se puede crear sin cuentas');

-- ============================================================ ACT-02: 8.000 a 4 años son 2.000 al año
select is(pg_temp.activo('a', 'EQ', '2027-01-20', 8000), 'ok', 'un equipo de 8.000 comprado en enero');
select is(pg_temp.activo('t', 'TERRENO', '2027-01-20', 50000), 'ok', 'y un terreno');
select results_eq($$select importe, falta from public.depreciacion_previa('2027-12-31')$$, $$values (2000.00, 'cuentas')$$, 'propone 2.000 y avisa que faltan cuentas; el terreno no aparece');
select matches(pg_temp.dep('2027-12-31'), '^P0001: Faltan las cuentas o el fondo de: Equipos', 'sin cuentas no se registra');
select lives_ok($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4,"cuenta_activo":"12","cuenta_gasto":"51","cuenta_acumulada":"13","fondo":"F1"}')$$, 'se completan');
select matches(pg_temp.err($$select public.registrar_depreciacion('2027-12-15', 1)$$), '^P0001: La depreciación se registra al último día de un mes', 'siempre a fin de mes');
select matches(pg_temp.err($$select public.registrar_depreciacion('2028-02-29', 1)$$), '^P0001: La depreciación se registra al último día de un mes ya terminado', 'y de un mes terminado');
select matches(pg_temp.err($$select public.registrar_depreciacion('2027-01-31', 1)$$), '^P0001: El cálculo cambió', 'solo el importe que se vio');
select is(pg_temp.dep('2027-01-31'), '166.67', 'enero entero, aunque se compró el 20');
select matches(pg_temp.dep('2027-01-31'), '^P0001: No queda nada por depreciar', 'el mismo mes no se deprecia dos veces');
select is(pg_temp.dep('2027-12-31'), '1833.33', 'de febrero a diciembre, de una vez');
select results_eq($$select acumulada, neto, hasta from pg_temp.a('a')$$, $$values (2000.00, 6000.00, '2027-12-31'::date)$$, 'en el año, 2.000; valor neto 6.000');
select results_eq($$select x.* from app.depreciacion d, pg_temp.asiento_de(d.asiento_id) x where d.id = pg_temp.v('dep2027-12-31')$$,
  $$values ('51', 1833.33, 0.00, 'F1'), ('13', 0.00, 1833.33, null)$$, 'gasto con su fondo contra la acumulada');
select is((select count(*)::int from app.ajuste_cierre j join app.depreciacion d on d.asiento_id = j.asiento_id where j.tipo = 'depreciacion'), 1, 'la del 31 de diciembre queda marcada como ajuste de cierre');
select matches(pg_temp.dep('2027-06-30'), '^P0001: No queda nada por depreciar', 'un mes anterior ya está incluido');
-- Todo lo demás se deprecia hasta el costo y ni un centavo más.
select is((select importe from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', '2030-12-31') where activo_id = pg_temp.v('a')), 6000.00, 'a los cuatro años, lo que falta');
select is((select importe from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', '2040-12-31') where activo_id = pg_temp.v('a')), 6000.00, 'y después, lo mismo');

-- ============================================================ con depreciación registrada
select matches(pg_temp.err($$select public.guardar_activo(pg_temp.v('a'), '{"categoria":"EQ","nombre":"Activo a","fecha_compra":"2027-01-20","costo":9000}')$$), '^P0001: AF-0001 ya tiene depreciación registrada', 'el costo no se cambia');
select is(pg_temp.err($$select public.guardar_activo(pg_temp.v('a'), '{"categoria":"EQ","nombre":"Activo a","fecha_compra":"2027-01-20","costo":8000,"ubicacion":"Oficina","responsable":"Persona Ficticia"}')$$), 'ok', 'el lugar y el responsable sí');
select is(public.activo_historial(pg_temp.v('a')) -> 'cambios' -> 0 -> 'campos' -> 0 ->> 'despues', 'Oficina', 'y el traslado queda en su historial');
select is(jsonb_array_length(public.activo_historial(pg_temp.v('a')) -> 'depreciaciones'), 2, 'junto con sus depreciaciones');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4,"cuenta_activo":"12","cuenta_gasto":"51","cuenta_acumulada":"15","fondo":"F1"}')$$),
  '^P0001: La categoría EQ ya tiene depreciación o bajas', 'la cuenta acumulada tampoco se cambia');
-- La vida útil sí, y vale hacia adelante: quedan 6.000 y pasa de 4 a 6 años (60 meses por delante).
savepoint vida;
select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":6,"cuenta_activo":"12","cuenta_gasto":"51","cuenta_acumulada":"13","fondo":"F1","motivo":"Revisión de la vida útil"}') is not null;
select is(pg_temp.previa('2028-01-31'), 100.00, 'con la vida útil cambiada, 6.000 en 60 meses');
rollback to vida;

select ok(app.cuenta_usos('aaaaaaaa-0000-0000-0000-000000000001', '51') like '%activos fijos%' and app.cuenta_usos('aaaaaaaa-0000-0000-0000-000000000001', '13') like '%activos fijos%', 'esas cuentas no se apagan por descuido');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":false}')$$), '^P0001: La categoría EQ', 'ni deja de depreciarse');

-- ============================================================ lo depreciado antes de usar el sistema
select matches(pg_temp.activo('x', 'EQ', '2025-01-10', 4800, '{"dep_inicial":2400}'), '^P0001: indica hasta qué mes', 'dice hasta qué mes');
select matches(pg_temp.activo('x', 'EQ', '2025-01-10', 4800, '{"dep_inicial":4801,"dep_inicial_hasta":"2026-12-31"}'), '^P0001: lo ya depreciado no puede ser más', 'y no pasa del costo');
select matches(pg_temp.activo('x', 'TERRENO', '2025-01-10', 4800, '{"dep_inicial":10,"dep_inicial_hasta":"2026-12-31"}'), '^P0001: la categoría TERRENO no se deprecia', 'un terreno no trae depreciación');
select is(pg_temp.activo('b', 'EQ', '2025-01-10', 4800, '{"dep_inicial":2400,"dep_inicial_hasta":"2026-12-01"}'), 'ok', 'comprado en 2025, a mitad de su vida');
select is((select importe from public.depreciacion_previa('2027-12-31') where activo_id = pg_temp.v('b')), 1200.00, 'sigue desde enero de 2027: 100 al mes');
select is(pg_temp.dep('2027-12-31'), '1200.00', 'el mismo fin de mes se puede completar con lo que faltaba');

-- Lo del año que termina no se junta con el siguiente mientras siga abierto
savepoint corte;
select is(pg_temp.activo('z', 'EQ', '2027-11-05', 480), 'ok', 'otro comprado en noviembre');
select matches(pg_temp.dep('2028-01-31'), '^P0001: Registra primero la depreciación al 31/12/2027', 'noviembre y diciembre van en 2027');
select is(pg_temp.dep('2027-12-31'), '20.00', 'se registran ahí');
select is(pg_temp.dep('2028-01-31'), '276.67', 'y después enero');
rollback to corte;

-- ============================================================ anular una depreciación
select matches(pg_temp.err($$select public.anular_depreciacion((select id from app.depreciacion where hasta = '2027-01-31'), 'Error')$$), '^P0001: Anula primero la depreciación al 31/12/2027', 'primero la posterior');
select is(pg_temp.dep('2028-01-31'), '266.67', 'enero de 2028: 166,67 y 100');
select is(pg_temp.err($$select public.anular_depreciacion(pg_temp.v('dep2028-01-31'), 'Me equivoqué de mes')$$), 'ok', 'se anula con motivo');
select matches(pg_temp.err($$select public.anular_depreciacion(pg_temp.v('dep2028-01-31'), 'Otra vez')$$), '^P0001: Esta depreciación ya está anulada', 'una vez');
select is((select a.fecha from app.asiento a join app.depreciacion d on d.anulacion_id = a.id), '2028-01-31'::date, 'con la fecha del mes anulado');
select is((select sum(saldo) from (select pg_temp.saldo('51') + pg_temp.saldo('13') as saldo) z), 0.00, 'gasto y acumulada siguen iguales');
select is(pg_temp.dep('2028-01-31'), '266.67', 'y se vuelve a registrar');
select matches(pg_temp.err($$select public.anular_asiento_manual((select asiento_id from app.depreciacion where id = pg_temp.v('dep2028-01-31')), 'Por otro lado')$$), '^P0002: asiento manual no encontrado', 'su asiento no se anula por otra pantalla');

-- ============================================================ el registro contra los libros
select public.registrar_asiento_manual('compra', '{"fecha":"2027-01-20","glosa":"Compra","respaldo":"Factura","lineas":[{"cuenta":"12","debe":8000},{"cuenta":"14","debe":50000},{"cuenta":"31","haber":58000}]}') is not null;
select results_eq($$select cuenta, registro, libros from pg_temp.cuadre()$$,
  $$values ('12', 12800.00, 8000.00), ('13', -5866.67, -3466.67), ('14', 50000.00, 50000.00)$$, 'el equipo de 2025 falta en los libros: se ve la diferencia');
select public.registrar_asiento_manual('viejo', '{"fecha":"2027-01-01","glosa":"Saldo del equipo","respaldo":"Inventario","lineas":[{"cuenta":"12","debe":4800},{"cuenta":"13","haber":2400},{"cuenta":"31","haber":2400}]}') is not null;
select is((select count(*)::int from pg_temp.cuadre() where registro <> libros), 0, 'con su saldo inicial, cuadra');

-- ============================================================ ACT-03: venta con ganancia
select matches(pg_temp.err($$select public.guardar_cuentas_activos('41', '41')$$), '^P0001: la cuenta 41 no sirve para la pérdida', 'la pérdida es un gasto');
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('b'), '{"fecha":"2028-02-05","motivo":"Robo"}')$$), '^P0001: Falta elegir la cuenta de pérdida', 'sin cuenta de pérdida no hay baja con valor');
select is(pg_temp.err($$select public.guardar_cuentas_activos('41', '52')$$), 'ok', 'se eligen');
insert into ids select 'venta', (public.registrar_ingreso('v1', '{"concepto":"VACT","importe":7000,"fondo":"F1","pagador":"Compradora"}') ->> 'operacion_id')::uuid;
set constraints all immediate; set constraints all deferred;
select is(jsonb_array_length(public.activos_configuracion() -> 'recibos'), 1, 'el recibo de la venta aparece para elegir');
-- a: costo 8.000, depreciado 2.166,67, vale 5.833,33; se cobraron 7.000
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('a'), '{"fecha":"2027-11-05","motivo":"Venta"}')$$), '^P0001: AF-0001 ya está depreciado hasta el 31/01/2028', 'no se vende en un mes ya pasado de su depreciación');
savepoint anio; -- el recibo de un año y la baja de otro repartirían la ganancia
select matches(pg_temp.err(format($$select public.dar_baja_activo(pg_temp.v('t'), '{"fecha":"2027-12-20","motivo":"Se vendió","recibo":"%s"}')$$, pg_temp.v('venta'))), '^P0001: El recibo de la venta es del 10/02/2028 y la baja del 20/12/2027', 'la venta y la baja son del mismo año');
rollback to anio;
update app.activo_fijo set asiento_id = (select id from app.asiento where glosa = 'Compra') where id in (pg_temp.v('a'), pg_temp.v('t')); -- sin el asiento de su compra no sale de su cuenta
select is(pg_temp.err(format($$select public.dar_baja_activo(pg_temp.v('a'), '{"fecha":"2028-02-10","motivo":"Se vendió","recibo":"%s"}')$$, pg_temp.v('venta'))), 'ok', 'se vende');
select results_eq($$select x.* from app.activo_fijo f, pg_temp.asiento_de(f.baja_asiento_id) x where f.id = pg_temp.v('a')$$,
  $$values ('13', 2166.67, 0.00, null), ('41', 5833.33, 0.00, 'F1'), ('12', 0.00, 8000.00, null)$$, 'salen el costo y lo acumulado; lo que valía se descuenta de lo cobrado');
select is(pg_temp.saldo('41'), -1166.67, 'la ganancia es 7.000 - 5.833,33');
select is((select estado from pg_temp.a('a')), 'baja', 'queda de baja');
select is(jsonb_array_length(public.activos_configuracion() -> 'recibos'), 0, 'el recibo ya no se ofrece');
select is((select count(*)::int from pg_temp.cuadre() where registro <> libros), 0, 'y sigue cuadrando');
select matches(pg_temp.err($$select public.anular_recibos(array[pg_temp.v('venta')], 'Devolución')$$), '^P0001: Este recibo es la venta del activo AF-0001', 'el recibo no se anula suelto');
select matches(pg_temp.err($$select public.anular_depreciacion(pg_temp.v('dep2028-01-31'), 'Error')$$), '^P0001: AF-0001 se dio de baja con esta depreciación', 'ni la depreciación que usó');
select is(public.asiento_ficha((select baja_asiento_id from app.activo_fijo where id = pg_temp.v('a'))) ->> 'origen', 'Activos fijos', 'el libro dice de dónde sale');

select is(public.flujo_efectivo() #>> '{inversion,entradas}', '7000.00', 'en el flujo, lo cobrado es de inversión');
select is((select baja_importe from public.activos_fijos() where id = pg_temp.v('a')), 7000.00, 'la ficha muestra lo cobrado según el libro');

-- Anular la baja
select is(pg_temp.err($$select public.anular_baja_activo(pg_temp.v('a'), 'No se concretó')$$), 'ok', 'la baja se anula');
select results_eq($$select acumulada, estado from pg_temp.a('a')$$, $$values (2166.67, 'en_uso')$$, 'y el activo vuelve como estaba');
select is(pg_temp.saldo('41'), -7000.00, 'el recibo queda libre, con todo su importe');
select matches(pg_temp.err($$select public.anular_baja_activo(pg_temp.v('a'), 'Otra vez')$$), '^P0001: Este activo no está dado de baja', 'una vez');

-- Venta con pérdida: se cobraron 7.000 por el terreno de 50.000
select is(pg_temp.err(format($$select public.dar_baja_activo(pg_temp.v('t'), '{"fecha":"2028-02-10","motivo":"Se vendió","recibo":"%s"}')$$, pg_temp.v('venta'))), 'ok', 'se vende el terreno por menos');
select results_eq($$select x.* from app.activo_fijo f, pg_temp.asiento_de(f.baja_asiento_id) x where f.id = pg_temp.v('t')$$,
  $$values ('41', 7000.00, 0.00, 'F1'), ('52', 43000.00, 0.00, 'F1'), ('14', 0.00, 50000.00, null)$$, 'no hay ganancia: la diferencia es pérdida');
select matches(pg_temp.err(format($$select public.dar_baja_activo(pg_temp.v('b'), '{"fecha":"2028-02-10","motivo":"Se vendió","recibo":"%s"}')$$, pg_temp.v('venta'))), '^P0002: Ese recibo no es de la venta', 'un recibo vende un solo activo');

select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"TERRENO","nombre":"Terrenos","deprecia":false,"cuenta_activo":"12","fondo":"F1"}')$$), '^P0001: La categoría TERRENO ya tiene depreciación o bajas', 'con una baja en los libros, la cuenta del activo no se cambia');

-- Baja sin venta, con meses por depreciar y con la fecha al día
update dia set d = '2028-03-20';
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('b'), '{"fecha":"2028-03-15","motivo":"Se quemó"}')$$), '^P0001: Registra primero la depreciación al 29/02/2028', 'antes se deprecia hasta el mes anterior');
select is(pg_temp.dep('2028-02-29'), '266.67', 'febrero');
update app.activo_fijo set asiento_id = (select id from app.asiento where glosa = 'Saldo del equipo') where id = pg_temp.v('b');
select is(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('b'), '{"fecha":"2028-03-15","motivo":"Se quemó"}')$$), 'ok', 'y se da de baja');
select results_eq($$select x.* from app.activo_fijo f, pg_temp.asiento_de(f.baja_asiento_id) x where f.id = pg_temp.v('b')$$,
  $$values ('13', 1400.00, 0.00, null), ('13', 2400.00, 0.00, null), ('52', 1000.00, 0.00, 'F1'), ('12', 0.00, 4800.00, null)$$, 'lo que valía es pérdida (la acumulada: lo de su subcuenta y lo anterior)');
select is((select count(*)::int from pg_temp.cuadre() where registro <> libros), 0, 'el registro y los libros cuadran al final');
select is(pg_temp.previa('2028-03-31'), 166.67, 'lo dado de baja ya no se deprecia');

-- El reporte a una fecha pasada: tal como estaba ese día
select is((select count(*)::int from pg_temp.cuadre('2027-12-31') where registro <> libros), 0, 'al 31 de diciembre también cuadra');
select is(jsonb_array_length(public.reporte_activos('2027-12-31') -> 'activos'), 3, 'con los tres activos que había');
select is(public.reporte_activos('2027-12-31') -> 'activos' -> 0 ->> 'acumulada', '2000.00', 'y lo depreciado hasta entonces');
select matches(pg_temp.err($$select public.reporte_activos('2028-12-31')$$), '^P0001: La fecha del reporte no puede ser futura', 'no se adelanta');

-- Un activo que nunca estuvo en los libros
select is(pg_temp.activo('c', 'EQ', '2028-03-01', 100), 'ok', 'uno que solo se controla');
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('a'), '{"fecha":"2028-03-15","motivo":"x","sin_asiento":true}')$$), '^P0001: Este activo está en los libros', 'el que está en los libros lleva asiento');
select is(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('c'), '{"fecha":"2028-03-15","motivo":"Se perdió","sin_asiento":true}')$$), 'ok', 'el otro no');
select is((select baja_asiento_id from app.activo_fijo where id = pg_temp.v('c')), null, 'y no genera asiento');

-- Mes cerrado: no se deprecia ni se anula
update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_fin = '2028-02-29';
select matches(pg_temp.err($$select public.anular_depreciacion((select id from app.depreciacion where hasta = '2028-02-29'), 'Error')$$), 'se dio de baja con esta depreciación|está cerrado', 'un mes cerrado no se toca');

-- ============================================================ quién
select pg_temp.como('CON-B');
select is((select count(*)::int from public.depreciaciones()), 0, 'otra organización no ve las depreciaciones');
select matches(pg_temp.err($$select public.activo_historial(pg_temp.v('a'))$$), '^P0002', 'ni el historial');
select matches(pg_temp.err($$select public.anular_depreciacion(pg_temp.v('dep2027-12-31'), 'x')$$), '^P0002', 'ni anula');
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('a'), '{"fecha":"2028-03-15","motivo":"x"}')$$), '^P0002', 'ni da de baja');
select pg_temp.como('FIS');
select ok((select count(*) from public.depreciaciones()) > 0, 'quien fiscaliza consulta');
select matches(pg_temp.err($$select public.registrar_depreciacion('2028-01-31', 1)$$), '^42501', 'y no registra');
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.reporte_activos('2028-01-31')$$), '^42501', 'la auxiliar no entra');
grant execute on function pg_temp.err(text) to authenticated;
set local role authenticated;
select matches(pg_temp.err($$select * from app.depreciacion$$), '^42501', 'las tablas no se leen directamente');
reset role;

select * from finish();
rollback;
