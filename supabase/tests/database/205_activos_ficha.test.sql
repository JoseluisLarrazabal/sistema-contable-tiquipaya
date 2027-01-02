begin;
select no_plan();

-- Reglas del CEO para activos fijos, etapa 2 (docs/plan-activos-reglas-ceo.md): disponibilidad, valor residual y vida útil propia.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2028-02-10'::date $$;

-- ============================================================ fixture
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true) is not null;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
select public.abrir_gestion(y) from generate_series(2027, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000c');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('12', 'Equipos', 'deudora', 'activo', true), ('13', 'Dep. acumulada', 'acreedora', 'activo', true), ('14', 'Terrenos', 'deudora', 'activo', true), ('15', 'Obras', 'deudora', 'activo', true), ('16', 'Dep. acumulada de lo sin vida', 'acreedora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ganancia', 'acreedora', 'ingreso', true),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Depreciación', 'deudora', 'gasto', true), ('52', 'Pérdida', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp);
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.guardar_cuentas_activos('41', '52');
select public.guardar_activo_categoria('{"codigo":"EQ","nombre":"Equipos","deprecia":true,"vida_util_anios":4,"cuenta_activo":"12","cuenta_gasto":"51","cuenta_acumulada":"13","fondo":"F1"}');
select public.guardar_activo_categoria('{"codigo":"SV","nombre":"Sin vida","deprecia":true}');
select public.guardar_activo_categoria('{"codigo":"TERRENO","nombre":"Terrenos","deprecia":false,"cuenta_activo":"14"}');

create function pg_temp.datos(p_cat text, p_compra date, p_costo numeric, p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('categoria', p_cat, 'nombre', 'Activo ficticio', 'fecha_compra', p_compra, 'costo', p_costo) || p_mas $$;
create function pg_temp.guardar(p_id uuid, p jsonb) returns text language sql as $$ select pg_temp.err(format('select public.guardar_activo(%L, %L)', p_id, p)) $$;
create function pg_temp.calculo(p_k text, p_hasta date) returns numeric language sql as $$
  select coalesce(sum(importe), 0) from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', p_hasta) where activo_id = pg_temp.v(p_k) $$;
create function pg_temp.en_reporte(p_fecha date, p_codigo text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.reporte_activos(p_fecha) -> 'activos') x where x ->> 'codigo' = p_codigo $$;

-- ============================================================ lo que se admite en la ficha
select matches(pg_temp.guardar(null, pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-01-19"}')), '^P0001: la fecha en que quedó disponible', 'nunca antes de la compra');
savepoint futuro;
select is(pg_temp.guardar(null, pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2028-03-01"}')), 'ok', 'puede ser futura: comprado y todavía sin usar');
select is((select count(*)::int from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', '2028-01-31')), 0, 'y mientras tanto no se deprecia');
rollback to futuro;
select matches(pg_temp.guardar(null, pg_temp.datos('EQ', '2027-01-20', 5800, '{"valor_residual":5800.01}')), '^P0001: el valor residual va entre 0 y el costo', 'el residual no pasa del costo');
select matches(pg_temp.guardar(null, pg_temp.datos('EQ', '2027-01-20', 5800, '{"valor_residual":1000,"dep_inicial":4801,"dep_inicial_hasta":"2027-12-31"}')),
  '^P0001: lo ya depreciado no puede ser más que el costo menos el valor residual', 'lo depreciado antes tampoco pasa de costo − residual');
select matches(pg_temp.guardar(null, pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-03-15","dep_inicial":1,"dep_inicial_hasta":"2027-02-28"}')),
  '^P0001: indica hasta qué mes', 'ni hay depreciación de antes de estar disponible');
select matches(pg_temp.guardar(null, pg_temp.datos('TERRENO', '2027-01-20', 100, '{"valor_residual":1}')), '^P0001: la categoría TERRENO no se deprecia', 'un terreno no lleva residual');
select matches(pg_temp.guardar(null, pg_temp.datos('TERRENO', '2027-01-20', 100, '{"vida_util_anios":5}')), '^P0001: la categoría TERRENO no se deprecia', 'ni vida útil');
select matches(pg_temp.guardar(null, pg_temp.datos('EQ', '2027-01-20', 100, '{"vida_util_anios":101}')), '^P0001: la vida útil debe estar entre 1 y 100', 'la vida propia, de 1 a 100');

-- ============================================================ desde que está disponible y hasta costo − residual
insert into ids select 'a', public.guardar_activo(null, pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-03-15","valor_residual":1000}'));
insert into ids select 'b', public.guardar_activo(null, pg_temp.datos('EQ', '2027-01-01', 2400, '{"vida_util_anios":2}'));
insert into ids select 'c', public.guardar_activo(null, pg_temp.datos('SV', '2027-01-01', 600, '{"vida_util_anios":5}'));
insert into ids select 'd', public.guardar_activo(null, pg_temp.datos('SV', '2027-01-01', 600));
select results_eq($$select en_uso_desde, valor_residual, vida_propia, vida_util_anios from public.activos_fijos() where id = pg_temp.v('b')$$,
  $$values ('2027-01-01'::date, 0.00, 2, 2)$$, 'sin escribirla, la disponibilidad es la compra y el residual cero');
select is(pg_temp.calculo('a', '2027-02-28'), 0.00, 'antes de estar disponible no se deprecia');
select is(pg_temp.calculo('a', '2027-03-31'), 100.00, 'el mes en que quedó disponible cuenta entero: 4.800 en 48 meses');
select is(pg_temp.calculo('a', '2040-12-31'), 4800.00, 'y nunca baja del residual');
select is(pg_temp.calculo('b', '2027-12-31'), 1200.00, 'la vida propia manda sobre la de la categoría');
select is(pg_temp.calculo('c', '2027-12-31'), 120.00, 'con vida propia calcula aunque su categoría no la tenga');
select is((select falta from public.depreciacion_previa('2027-12-31') where activo_id = pg_temp.v('d')), 'vida', 'sin ninguna de las dos, se avisa');
create function pg_temp.faltas(p_anio int) returns text language sql as $$
  select coalesce(string_agg(f, ' | '), '') from unnest(app.gestion_faltas('aaaaaaaa-0000-0000-0000-000000000001', p_anio)) f where f ~* 'depreciaci|vida útil' $$;
select pg_temp.guardar(pg_temp.v('c'), pg_temp.datos('SV', '2027-01-01', 600)) is not null;
select pg_temp.guardar(pg_temp.v('d'), pg_temp.datos('SV', '2027-01-01', 600, '{"dep_inicial":600,"dep_inicial_hasta":"2027-12-31"}')) is not null;

-- ============================================================ el año no se cierra con depreciación pendiente
select matches(pg_temp.faltas(2027), '^Falta registrar la depreciación al 31/12/2027 de 2 activos, en Activos fijos, Depreciación', 'lo calculable sin registrar es una falta');
select matches(pg_temp.faltas(2027), '1 activo no tiene vida útil', 'y lo que no se puede calcular, otra');

-- ============================================================ con depreciación registrada
select is(public.registrar_depreciacion('2027-12-31', 2200) ->> 'total', '2200.00', 'se registra 2027: 1.000 y 1.200');
select is(pg_temp.faltas(2027), '1 activo no tiene vida útil y su depreciación no se calcula: complétala en Configuración, Activos fijos.', 'registrada, queda solo el que no tiene vida útil');
savepoint solo_control;
select public.guardar_activo_categoria('{"codigo":"CONTROL","nombre":"Solo control","deprecia":false}');
select is(pg_temp.guardar(pg_temp.v('c'), pg_temp.datos('CONTROL', '2027-01-01', 600)), 'ok', 'lo que solo se controla pasa a una categoría que no se deprecia');
select is(pg_temp.faltas(2027), '', 'y ya no frena el cierre');
rollback to solo_control;
select matches(pg_temp.guardar(pg_temp.v('a'), pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-04-01","valor_residual":1000}')),
  '^P0001: AF-0001 ya tiene depreciación registrada', 'la disponibilidad queda fija');
select matches(pg_temp.guardar(pg_temp.v('a'), pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-03-15","valor_residual":1000,"vida_util_anios":6}')),
  '^P0001: escribe el motivo del cambio', 'cambiar la vida útil pide motivo');
select matches(pg_temp.guardar(pg_temp.v('a'), pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-03-15","valor_residual":400}')),
  '^P0001: escribe el motivo del cambio', 'y el residual también');
select matches(pg_temp.guardar(pg_temp.v('a'), pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-03-15","valor_residual":4900,"motivo":"Peritaje"}')),
  '^P0001: el valor residual es demasiado alto', 'el residual no puede dejar lo depreciado por encima del tope');
select is(pg_temp.guardar(pg_temp.v('a'), pg_temp.datos('EQ', '2027-01-20', 5800, '{"en_uso_desde":"2027-03-15","valor_residual":400,"vida_util_anios":6,"motivo":"Peritaje ficticio"}')),
  'ok', 'con motivo, cambian');
select is(pg_temp.calculo('a', '2028-01-31'), 70.97, 'valen hacia adelante: 4.400 en los 62 meses que quedan');
select is((select acumulada from public.activos_fijos() where id = pg_temp.v('a')), 1000.00, 'lo registrado no se toca');
select results_eq($$select x ->> 'motivo', (select string_agg(k ->> 'campo', ',' order by k ->> 'campo') from jsonb_array_elements(x -> 'campos') k)
  from jsonb_array_elements(public.activo_historial(pg_temp.v('a')) -> 'cambios') x limit 1$$,
  $$values ('Peritaje ficticio', 'valor_residual,vida_util_anios')$$, 'quedan en el historial con su motivo');

-- ============================================================ el año nuevo espera a la gestión anterior sin cerrar
create function pg_temp.registrar(p_hasta date, p_total numeric) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_depreciacion(%L, %s)', p_hasta, p_total)) $$;
create function pg_temp.mes(p_estado text) returns text language sql as $$
  select pg_temp.err(format('select public.cambiar_estado_periodo(%L, %L, %L)', p.id, p_estado, 'Prueba'))
  from app.periodo p join app.gestion g on g.id = p.gestion_id where g.anio = 2027 and p.mes = 12 $$;
select matches(pg_temp.registrar('2028-01-31', 170.97), '^P0001: Registra primero la depreciación al 31/12/2027.*vida útil', 'lo que no tiene vida útil también frena el año nuevo');
savepoint cerrada;
update app.gestion set etapa = 'cerrada' where anio = 2027;
select is(pg_temp.registrar('2028-01-31', 170.97), 'ok', 'con la gestión anterior cerrada, no frena');
rollback to cerrada;
-- La salida: lo que solo se controla pasa a una categoría que no se deprecia.
select public.guardar_activo_categoria('{"codigo":"CONTROL","nombre":"Solo control","deprecia":false}');
select pg_temp.guardar(pg_temp.v('c'), pg_temp.datos('CONTROL', '2027-01-01', 600)) is not null;
savepoint pendiente;
select public.anular_depreciacion((select id from app.depreciacion where hasta = '2027-12-31'), 'Prueba');
select is(pg_temp.mes('en_revision') || pg_temp.mes('cerrado'), 'okok', 'diciembre cerrado como mes, con la gestión abierta');
select matches(pg_temp.registrar('2028-01-31', 0), '^P0001: Registra primero la depreciación al 31/12/2027.*reábrelo', 'aun así, primero lo de la gestión anterior');
select is(pg_temp.mes('abierto'), 'ok', 'la salida: reabrir el mes');
select is(pg_temp.calculo('a', '2027-12-31') + pg_temp.calculo('b', '2027-12-31') > 0 and pg_temp.registrar('2027-12-31',
  (select sum(importe) from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', '2027-12-31'))) = 'ok', true, 'y registrar lo pendiente');
rollback to pendiente;

-- ============================================================ reporte (criterios 7 y 8)
select is(public.registrar_depreciacion('2028-01-31', 170.97) ->> 'total', '170.97', 'enero de 2028');
select is(pg_temp.en_reporte('2028-01-31', 'AF-0001') - 'nombre' - 'categoria' - 'fecha_compra' - 'ubicacion' - 'responsable' - 'codigo' - 'mejoras' - 'deterioro',
  '{"vida":6,"deprecia":true,"costo":5800.00,"residual":400.00,"periodo":70.97,"acumulada":1070.97}'::jsonb, 'bruto, del año, acumulada, residual y vida que aplica');
select is(pg_temp.en_reporte('2027-12-31', 'AF-0001') ->> 'periodo', '1000.00', 'el del año anterior, a su fecha');
select is((select (x ->> 'registro')::numeric from jsonb_array_elements(public.reporte_activos('2028-01-31') -> 'cuadre') x where x ->> 'cuenta' = '13'), -2370.97, 'la acumulada del registro, por cuenta');

-- ============================================================ la baja saca todo el costo
select is(pg_temp.err($$select app.crear_asiento('2027-01-20', 'ajuste', 'Compra ficticia', '[{"cuenta":"12","debe":5800},{"cuenta":"14","haber":5800}]')$$), 'ok', 'su compra está en los libros');
update app.activo_fijo set asiento_id = (select id from app.asiento where glosa = 'Compra ficticia') where id = pg_temp.v('a'); -- sin el asiento de su compra no sale de su cuenta
select is(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('a'), '{"fecha":"2028-02-10","motivo":"Se quemó"}')$$), 'ok', 'baja con residual');
select results_eq($$select c.codigo, l.debe, l.haber from app.activo_fijo f join app.asiento_linea l on l.asiento_id = f.baja_asiento_id join app.cuenta c on c.id = l.cuenta_id
  where f.id = pg_temp.v('a') order by l.n$$, $$values ('13', 1070.97, 0.00), ('52', 4729.03, 0.00), ('12', 0.00, 5800.00)$$, 'el valor neto es costo − acumulada: el residual también se da de baja');

-- ============================================================ reporte: el total del año es el gasto del Mayor
create function pg_temp.gasto(p_desde date, p_hasta date) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
  where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = '51' and a.fecha between p_desde and p_hasta $$;
create temp table rep as select public.reporte_activos('2028-02-10') as r;
select is((select (r ->> 'periodo_bajas')::numeric from rep), 70.97, 'el dado de baja ya no está en la lista, pero su gasto del año sí');
select is((select (r ->> 'periodo_bajas')::numeric + (select sum((x ->> 'periodo')::numeric) from jsonb_array_elements(r -> 'activos') x) from rep),
  pg_temp.gasto('2028-01-01', '2028-02-10'), 'total del año = Mayor');
select results_eq($$select (x ->> 'registro')::numeric, x ->> 'libros' from rep, jsonb_array_elements(r -> 'cuadre') x where x ->> 'cuenta' is null$$,
  $$values (600.00, null::text)$$, 'lo de categorías sin cuenta sale aparte y sin libros: 1.200 de costo menos 600 depreciados');

-- ============================================================ vida útil de la categoría
insert into ids select 'e', public.guardar_activo(null, pg_temp.datos('EQ', '2028-01-05', 4800));
create function pg_temp.vida(p_anios int, p_motivo text) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_activo_categoria(%L)', jsonb_build_object('codigo', 'EQ', 'nombre', 'Equipos', 'deprecia', true, 'vida_util_anios', p_anios,
    'cuenta_activo', '12', 'cuenta_gasto', '51', 'cuenta_acumulada', '13', 'fondo', 'F1', 'motivo', p_motivo))) $$;
create function pg_temp.cambios_vida(p_k text) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', k ->> 'antes', k ->> 'despues', x ->> 'motivo'), ', '), '')
  from jsonb_array_elements(public.activo_historial(pg_temp.v(p_k)) -> 'cambios') x, jsonb_array_elements(x -> 'campos') k where k ->> 'campo' = 'vida_categoria' $$;
select matches(pg_temp.vida(5, null), '^P0001: Escribe el motivo del cambio de la vida útil', 'con depreciación registrada pide motivo');
select is(pg_temp.vida(5, 'Criterio de la contadora'), 'ok', 'con motivo, cambia');
select is((select count(*)::int from app.audit_log where tabla = 'activo_categoria' and accion = 'UPDATE' and motivo = 'Criterio de la contadora'), 1, 'queda en la bitácora');
select is(pg_temp.cambios_vida('e'), '4 5 Criterio de la contadora', 'y en el historial del activo que usa la de la categoría');
select is(pg_temp.cambios_vida('b'), '', 'no en el que tiene vida propia');
insert into ids select 'f', public.guardar_activo(null, pg_temp.datos('EQ', '2028-01-05', 4800));
select is(pg_temp.cambios_vida('f'), '', 'ni en el que se registró después');

-- ============================================================ con activos, «se deprecia» no cambia
create function pg_temp.categoria(p_codigo text, p_deprecia boolean, p_cuenta text default null) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_activo_categoria(%L)', jsonb_build_object('codigo', p_codigo, 'nombre', p_codigo, 'deprecia', p_deprecia, 'cuenta_activo', p_cuenta))) $$;
insert into ids select 'lote', public.guardar_activo(null, pg_temp.datos('TERRENO', '2027-02-01', 100));
select matches(pg_temp.categoria('CONTROL', true), '^P0001: La categoría CONTROL tiene activos: no puede pasar', 'de «no» a «sí», no');
select matches(pg_temp.categoria('SV', false), '^P0001: La categoría SV tiene activos: no puede pasar', 'de «sí» a «no», tampoco');
select matches(pg_temp.categoria('TERRENO', false, '15'), '^P0001: La categoría TERRENO no se deprecia y ya tiene activos', 'un terreno con activos no cambia de cuenta');
select is(pg_temp.categoria('TERRENO', false, '14'), 'ok', 'lo demás se sigue corrigiendo');
select is(pg_temp.categoria('NUEVA', true) || pg_temp.categoria('NUEVA', false) || pg_temp.categoria('NUEVA', true), 'okokok', 'sin activos, libre');

-- ============================================================ sacar un activo de una categoría que no se deprecia
select app.crear_asiento('2028-02-01', 'ajuste', 'Compra de computadora', '[{"cuenta":"12","debe":50},{"cuenta":"41","haber":50,"centro_costo":"F1"}]') is not null;
select app.crear_asiento('2028-02-02', 'ajuste', 'Compra de terreno', '[{"cuenta":"14","debe":60},{"cuenta":"41","haber":60,"centro_costo":"F1"}]') is not null;
create function pg_temp.compra(p_fecha date) returns jsonb language sql as $$
  select jsonb_build_object('asiento_numero', (select max(numero)::text from app.asiento where fecha = p_fecha), 'asiento_anio', '2028') $$;
insert into ids select 'pc', public.guardar_activo(null, pg_temp.datos('TERRENO', '2027-02-01', 50, pg_temp.compra('2028-02-01')));
insert into ids select 'suelo', public.guardar_activo(null, pg_temp.datos('TERRENO', '2027-02-01', 60, pg_temp.compra('2028-02-02')));
select is(pg_temp.guardar(pg_temp.v('pc'), pg_temp.datos('EQ', '2027-02-01', 50, pg_temp.compra('2028-02-01'))), 'ok', 'computadora mal puesta en terrenos: se corrige');
select matches(pg_temp.guardar(pg_temp.v('suelo'), pg_temp.datos('EQ', '2027-02-01', 60, pg_temp.compra('2028-02-02'))),
  '^P0001: AF-\d+ se compró contra la cuenta de su categoría.*reclasificación', 'un terreno comprado como terreno no sale de ahí');
select matches(pg_temp.guardar(pg_temp.v('suelo'), pg_temp.datos('EQ', '2027-02-01', 60)), '^P0001: AF-\d+ se compró', 'ni quitando el asiento en el mismo cambio');
select is(pg_temp.guardar(pg_temp.v('lote'), pg_temp.datos('EQ', '2027-02-01', 100)), 'ok', 'sin asiento de compra se corrige, aunque la cuenta tenga saldo');

-- ============================================================ vida útil y residual de lo ya depreciado
select public.guardar_activo_categoria('{"codigo":"SV","nombre":"Sin vida","deprecia":true,"cuenta_activo":"15","cuenta_gasto":"51","cuenta_acumulada":"16","fondo":"F1"}');
insert into ids select 'g', public.guardar_activo(null, pg_temp.datos('SV', '2028-01-05', 600, '{"vida_util_anios":5}'));
insert into ids select 'h', public.guardar_activo(null, pg_temp.datos('EQ', '2027-01-01', 1200, '{"vida_util_anios":1,"valor_residual":200}'));
insert into ids select 'i', public.guardar_activo(null, pg_temp.datos('EQ', '2022-01-01', 4800));
-- Lo corregido arriba entra en 2027 como cualquier otro: primero se registra ese año y después enero.
create function pg_temp.registrar_todo(p_hasta date) returns text language plpgsql as $$
begin
  return pg_temp.registrar(p_hasta, (select sum(importe) from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', p_hasta)));
end $$;
select is(pg_temp.registrar_todo('2027-12-31'), 'ok', 'se registra 2027');
select is(pg_temp.registrar_todo('2028-01-31'), 'ok', 'y enero');
select matches(pg_temp.guardar(pg_temp.v('g'), pg_temp.datos('SV', '2028-01-05', 600, '{"motivo":"Error"}')),
  '^P0001: AF-\d+ ya tiene depreciación registrada y su categoría no tiene vida útil', 'no queda sin ninguna vida útil');
select matches(pg_temp.guardar(pg_temp.v('h'), pg_temp.datos('EQ', '2027-01-01', 1200, '{"vida_util_anios":1,"motivo":"Peritaje"}')),
  '^P0001: AF-\d+ ya terminó de depreciarse', 'terminado, el residual no se baja');
select matches(pg_temp.guardar(pg_temp.v('h'), pg_temp.datos('EQ', '2027-01-01', 1200, '{"vida_util_anios":2,"valor_residual":200,"motivo":"Peritaje"}')),
  '^P0001: AF-\d+ ya terminó de depreciarse', 'ni cambia su vida útil');
select is(pg_temp.guardar(pg_temp.v('h'), pg_temp.datos('EQ', '2027-01-01', 1200, '{"vida_util_anios":1,"valor_residual":200,"ubicacion":"Depósito"}')), 'ok', 'lo demás sí');
create function pg_temp.pendiente_i() returns int language sql as $$
  select count(*)::int from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', '2028-02-29') where activo_id = pg_temp.v('i') $$;
select is(pg_temp.vida(10, 'Más años'), 'ok', 'la categoría alarga la vida');
select is(pg_temp.pendiente_i(), 0, 'y lo terminado no vuelve a calcular');
select is(pg_temp.vida(2, 'Menos años'), 'ok', 'o la acorta');
select is(pg_temp.pendiente_i(), 0, 'y tampoco');

select * from finish();
rollback;
