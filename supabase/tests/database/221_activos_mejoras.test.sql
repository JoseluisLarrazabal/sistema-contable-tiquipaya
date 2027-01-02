begin;
select no_plan();

-- Etapa 3 de activos fijos (docs/plan-activos-reglas-ceo.md, puntos 9 y 10): mejoras, reclasificación y deterioro.
-- Los importes están calculados a mano (cuota = costo + mejoras − residual − depreciado − deterioro, entre los meses que quedan):
--   m  4.800 a 4 años: 100 al mes. Jun: 600. Mejora 840 en julio: 5.040 en 42 meses = 120.
--   v  2.400 a 4 años: 50. Jun: 300. Mejora 1.860 y vida de 6 años: 3.960 en 66 meses = 60.
--   r  4.320 a 4 años: 90. Jun: 540. A maquinaria (5 años): 3.780 en 54 meses = 70.
--   d  4.800 con residual 480: 90. Jun: 540. Deterioro 1.260: 4.800 − 480 − 540 − 1.260 = 2.520 en 42 meses = 60.
--   f  1.200 a 1 año: 100. Termina en diciembre de 2027.
--   o  obra en curso 30.000 + mejora 6.000, a edificación (10 años) el 15/10/2027: 300 al mes.
--   Junio: 600+300+540+540+600 = 2.580. De julio a diciembre: 720+360+420+360+600+900 = 3.360.
create temp table reloj (hoy date);
insert into reloj values ('2028-02-10');
grant select on reloj to authenticated;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;

-- ============================================================ fixture
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'), ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('c');
select public.abrir_gestion(y) from generate_series(2027, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000c');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB', v.rubro
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, null),
  ('11', 'Caja', 'deudora', 'activo', true, 'Disponibilidades'),
  ('12', 'Activo no corriente', 'deudora', 'activo', false, null),
  ('123', 'Bienes de uso', 'deudora', 'activo', false, null),
  ('12301', 'Terrenos', 'deudora', 'activo', false, null),
  ('1230101', 'Terreno', 'deudora', 'activo', true, 'Bienes de uso'),
  ('12302', 'Edificaciones', 'deudora', 'activo', false, null),
  ('1230201', 'Edificación', 'deudora', 'activo', true, 'Bienes de uso'),
  ('12303', 'Obras', 'deudora', 'activo', false, null),
  ('1230303', 'Obras en curso', 'deudora', 'activo', true, 'Bienes de uso'),
  ('12308', 'Equipos y maquinaria', 'deudora', 'activo', false, null),
  ('1230801', 'Equipos', 'deudora', 'activo', true, 'Bienes de uso'),
  ('1230804', 'Maquinaria', 'deudora', 'activo', true, 'Bienes de uso'),
  ('1230805', 'Herramientas', 'deudora', 'activo', true, 'Bienes de uso'),
  ('124', 'Depreciación y deterioro', 'acreedora', 'activo', false, null),
  ('12401', 'Depreciación acumulada', 'acreedora', 'activo', false, null),
  ('1240101', 'Dep. acum. edificación', 'acreedora', 'activo', true, 'Bienes de uso'),
  ('1240105', 'Dep. acum. equipos', 'acreedora', 'activo', true, 'Bienes de uso'),
  ('1240108', 'Dep. acum. maquinaria', 'acreedora', 'activo', true, 'Bienes de uso'),
  ('1240109', 'Dep. acum. herramientas', 'acreedora', 'activo', true, 'Bienes de uso'),
  ('12402', 'Deterioro', 'acreedora', 'activo', false, null),
  ('1240201', 'Deterioro acumulado', 'acreedora', 'activo', true, 'Bienes de uso'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, null),
  ('21', 'Por pagar', 'acreedora', 'pasivo', true, 'Deudas'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, null),
  ('41', 'Ganancia por venta', 'acreedora', 'ingreso', true, null),
  ('5', 'Gastos', 'deudora', 'gasto', false, null),
  ('51', 'Depreciación', 'deudora', 'gasto', true, null),
  ('52', 'Pérdida', 'deudora', 'gasto', true, null),
  ('6', 'Otros gastos', 'deudora', 'gasto', false, null),
  ('64', 'Extraordinarios', 'deudora', 'gasto', false, null),
  ('641', 'Pérdidas', 'deudora', 'gasto', false, null),
  ('64101', 'Pérdidas de activos', 'deudora', 'gasto', false, null),
  ('6410105', 'Deterioro de bienes de uso', 'deudora', 'gasto', true, null)) v (codigo, nombre, nat, clase, imp, rubro);
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.configurar_serie('RC', 'RC', 0);
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_concepto('VACT', 'Venta de activo', 'ingreso_libre', 'RC', 'F1', false, true, true, '{CON}');
select public.guardar_regla_simple('VACT', '41', false, true, null, '2027-01-01');

create function pg_temp.categoria(p_codigo text, p_nombre text, p_vida int, p_activo text, p_acumulada text, p_fondo text default 'F1') returns text language sql as $$
  select pg_temp.err(format('select public.guardar_activo_categoria(%L)', jsonb_build_object('codigo', p_codigo, 'nombre', p_nombre, 'deprecia', p_acumulada is not null, 'vida_util_anios', p_vida,
    'cuenta_activo', p_activo, 'cuenta_gasto', case when p_acumulada is not null then '51' end, 'cuenta_acumulada', p_acumulada, 'fondo', p_fondo))) $$;
select is(concat_ws(' ', pg_temp.categoria('EQ', 'Equipos', 4, '1230801', '1240105'), pg_temp.categoria('MAQ', 'Maquinaria', 5, '1230804', '1240108'),
   pg_temp.categoria('ED', 'Edificación', 10, '1230201', '1240101'), pg_temp.categoria('OBRA', 'Obras en curso', null, '1230303', null),
   pg_temp.categoria('TERR', 'Terrenos', null, '1230101', null)), 'ok ok ok ok ok', 'las categorías ficticias');
select is(pg_temp.categoria('CORTA', 'Herramientas', 1, '1230805', '1240109'), 'ok', 'y una de un año');

-- El asiento de una compra o un egreso: carga la cuenta contra «por pagar».
create function pg_temp.egreso(p_k text, p_fecha date, p_cuenta text, p_importe numeric) returns void language sql as $$
  insert into ids select p_k, app.crear_asiento(p_fecha, 'ajuste'::app.tipo_asiento, 'Compra ficticia ' || p_k,
    jsonb_build_array(jsonb_build_object('cuenta', p_cuenta, 'debe', p_importe), jsonb_build_object('cuenta', '21', 'haber', p_importe))) $$;
create function pg_temp.num(p_k text) returns jsonb language sql as $$
  select jsonb_build_object('asiento_numero', a.numero::text, 'asiento_anio', extract(year from a.fecha)::text) from app.asiento a where a.id = pg_temp.v(p_k) $$;
create function pg_temp.activo(p_k text, p_cat text, p_compra date, p_costo numeric, p_mas jsonb default '{}') returns void language sql as $$
  insert into ids values (p_k, public.guardar_activo(null, jsonb_build_object('categoria', p_cat, 'nombre', 'Activo ' || p_k, 'fecha_compra', p_compra, 'costo', p_costo) || p_mas)) $$;

select pg_temp.egreso('c_m', '2027-01-01', '1230801', 4800), pg_temp.egreso('c_v', '2027-01-01', '1230801', 2400), pg_temp.egreso('c_r', '2027-01-01', '1230801', 4320),
       pg_temp.egreso('c_d', '2027-01-01', '1230801', 4800), pg_temp.egreso('c_f', '2027-01-01', '1230801', 1200), pg_temp.egreso('c_o', '2027-03-01', '1230303', 30000);
select pg_temp.activo('m', 'EQ', '2027-01-01', 4800, pg_temp.num('c_m')), pg_temp.activo('v', 'EQ', '2027-01-01', 2400, pg_temp.num('c_v')), pg_temp.activo('r', 'EQ', '2027-01-01', 4320, pg_temp.num('c_r')),
       pg_temp.activo('d', 'EQ', '2027-01-01', 4800, '{"valor_residual":480}' || pg_temp.num('c_d')), pg_temp.activo('f', 'EQ', '2027-01-01', 1200, '{"vida_util_anios":1}'),
       pg_temp.activo('o', 'OBRA', '2027-03-01', 30000, pg_temp.num('c_o'));

create function pg_temp.calculo(p_k text, p_hasta date) returns numeric language sql as $$
  select coalesce(sum(importe), 0) from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', p_hasta) where activo_id = pg_temp.v(p_k) $$;
create function pg_temp.registrar(p_hasta date) returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_depreciacion(p_hasta, (select sum(importe) from app.depreciacion_calculo('aaaaaaaa-0000-0000-0000-000000000001', p_hasta)));
  insert into ids values ('dep' || p_hasta, (v ->> 'id')::uuid) on conflict (k) do update set v = excluded.v;
  return v ->> 'total';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.neto(p_k text) returns numeric language sql as $$
  select costo + mejoras - acumulada - deterioro from public.activos_fijos() where id = pg_temp.v(p_k) $$;
create function pg_temp.saldo(p_cuenta text, p_fecha date default '2028-02-10') returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.asiento a on a.id = l.asiento_id where c.codigo = p_cuenta and a.fecha <= p_fecha $$;
create function pg_temp.lineas(p_asiento uuid) returns table (cuenta text, debe numeric, haber numeric, fondo text) language sql as $$
  select c.codigo, l.debe, l.haber, f.codigo from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id left join app.centro_costo f on f.id = l.centro_costo_id where l.asiento_id = p_asiento order by l.n $$;
-- Las cuentas donde el registro y el Mayor no coinciden a una fecha.
create function pg_temp.descuadre(p_fecha date) returns text language sql as $$
  select coalesce(string_agg(x ->> 'cuenta' || ': ' || (x ->> 'registro') || ' / ' || (x ->> 'libros'), ', '), '')
  from jsonb_array_elements(public.reporte_activos(p_fecha) -> 'cuadre') x where (x ->> 'registro')::numeric is distinct from (x ->> 'libros')::numeric $$;
create function pg_temp.total_reporte(p_fecha date, p_campo text) returns numeric language sql as $$
  select sum((x ->> p_campo)::numeric) from jsonb_array_elements(public.reporte_activos(p_fecha) -> 'activos') x $$;
create function pg_temp.fila(p_fecha date, p_k text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.reporte_activos(p_fecha) -> 'activos') x where x ->> 'codigo' = (select codigo from public.activos_fijos() where id = pg_temp.v(p_k)) $$;
create function pg_temp.mejora(p_k text, p_asiento text, p_importe numeric, p_mas jsonb default '{}', p_neto numeric default null) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_mejora(%L, %L)', pg_temp.v(p_k),
    jsonb_build_object('importe', p_importe, 'motivo', 'Obra ficticia', 'neto', coalesce(p_neto, pg_temp.neto(p_k)), 'vida_util_anios', null, 'asiento_anio', null) || pg_temp.num(p_asiento) || p_mas)) $$;
create function pg_temp.reclas(p_k text, p_fecha date, p_cat text, p_disponible date default null) returns text language sql as $$
  select pg_temp.err(format('select public.reclasificar_activo(%L, %L)', pg_temp.v(p_k), jsonb_build_object('fecha', p_fecha, 'categoria', p_cat, 'disponible', p_disponible, 'motivo', 'Obra terminada'))) $$;
create function pg_temp.deterioro(p_k text, p_fecha date, p_importe numeric) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_deterioro(%L, %L)', pg_temp.v(p_k), jsonb_build_object('fecha', p_fecha, 'importe', p_importe, 'motivo', 'Daño ficticio', 'neto', pg_temp.neto(p_k)))) $$;
create function pg_temp.mov(p_k text, p_tipo text) returns uuid language sql as $$
  select id from app.activo_movimiento where activo_id = pg_temp.v(p_k) and tipo = p_tipo and anulada_motivo is null order by n desc limit 1 $$;
create function pg_temp.anular(p_k text, p_tipo text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_movimiento_activo(%L, %L)', pg_temp.mov(p_k, p_tipo), 'Me equivoqué')) $$;
create function pg_temp.anular_dep(p_hasta date) returns text language sql as $$
  select pg_temp.err(format('select public.anular_depreciacion(%L, %L)', pg_temp.v('dep' || p_hasta), 'Prueba')) $$;

-- ============================================================ cuentas del deterioro
select is(pg_temp.err($$select public.guardar_cuentas_activos('41', '52')$$), 'ok', 'venta y baja, sin elegir todavía las del deterioro');
select matches(pg_temp.deterioro('d', '2027-01-15', 10), '^P0001: Falta elegir las cuentas del deterioro', 'sin ellas no se registra');
select matches(pg_temp.err($$select public.guardar_cuentas_activos('41', '52', '6410105')$$), '^P0001: elige las dos cuentas del deterioro', 'van juntas');
select matches(pg_temp.err($$select public.guardar_cuentas_activos('41', '52', '1240201', '1240201')$$), '^P0001: la cuenta 1240201 no sirve', 'el deterioro es un gasto');
select is(pg_temp.err($$select public.guardar_cuentas_activos('41', '52', '6410105', '1240201')$$), 'ok', 'las dos, del documento');
select matches(pg_temp.err($$select public.guardar_cuentas_activos('41', '52')$$), '^P0001: Las cuentas del deterioro se pueden cambiar, pero no vaciar', 'elegidas, no se vacían');
select is(public.activos_configuracion() ->> 'deterioro' || ' ' || (public.activos_configuracion() ->> 'deterioro_acumulado'), '6410105 1240201', 'la pantalla las ve');
select matches(app.cuenta_usos('aaaaaaaa-0000-0000-0000-000000000001', '1240201'), 'deterioro de activos fijos', 'la cuenta del deterioro tiene uso');
select matches(app.cuenta_codigo_fijo('aaaaaaaa-0000-0000-0000-000000000001', '6410105'), 'activos', 'y conserva su código al cambiar de plan');

-- ============================================================ hasta junio
select is(pg_temp.registrar('2027-06-30'), '2580.00', 'enero a junio');

-- ============================================================ mejora a mitad de vida
select pg_temp.egreso('e_m', '2027-07-10', '1230801', 840), pg_temp.egreso('e_v', '2027-07-10', '1230801', 1860), pg_temp.egreso('e_o', '2027-05-05', '1230303', 6000);
create temp table antes as select count(*) as asientos, pg_temp.saldo('1230801') as equipos from app.asiento;

savepoint ajenos;
select pg_temp.egreso('e_maq', '2027-07-10', '1230804', 500), pg_temp.egreso('e_x', '2027-07-12', '1230801', 1000);
select pg_temp.activo('x', 'EQ', '2027-07-12', 1000, pg_temp.num('e_x'));
select matches(pg_temp.mejora('m', 'e_maq', 500), '^P0001: El asiento \d+/2027 no carga la cuenta 1230801', 'el asiento tiene que haber cargado la cuenta del activo');
select matches(pg_temp.mejora('m', 'e_x', 1), '^P0001: Del asiento \d+/2027 quedan Bs 0,00', 'lo anotado en la ficha como compra de otro no se vuelve a sumar');
rollback to ajenos;
select matches(pg_temp.mejora('m', 'e_m', 840.01), '^P0001: Del asiento \d+/2027 quedan Bs 840,00 sin anotar', 'no más de lo que cargó');
select matches(pg_temp.mejora('m', 'c_m', 1), '^P0001: AF-0001 ya está depreciado hasta el 30/06/2027', 'un asiento de antes de lo depreciado no entra');
select matches(pg_temp.mejora('m', 'e_m', 840, '{}', 1), '^P0001: El activo cambió desde que abriste la página', 'con otro valor neto en pantalla no se registra');
select matches(pg_temp.mejora('m', 'e_m', 840, '{"vida_util_anios":4}'), '^P0001: la mejora solo amplía la vida útil: hoy son 4', 'la vida no se acorta ni se repite');
select pg_temp.como('d');
select matches(pg_temp.err(format('select public.registrar_mejora(%L, %L)', pg_temp.v('m'), '{}')), '^42501', 'Auxiliar no registra mejoras');
select matches(pg_temp.err(format('select public.reclasificar_activo(%L, %L)', pg_temp.v('m'), '{}')), '^42501', 'ni reclasifica');
select matches(pg_temp.err(format('select public.registrar_deterioro(%L, %L)', pg_temp.v('m'), '{}')), '^42501', 'ni deteriora');
select pg_temp.como('c');

select is(pg_temp.mejora('m', 'e_m', 840), 'ok', 'mejora de 840 en julio');
select results_eq($$select count(*), pg_temp.saldo('1230801') from app.asiento$$, $$select asientos + 1, equipos from antes$$, 'el costo ya estaba en el libro: solo se pasa a la subcuenta del activo, sin mover el saldo');
select is(pg_temp.calculo('m', '2027-07-31'), 120.00, 'la cuota cambia hacia adelante: 5.040 en 42 meses');
select is((select acumulada from public.activos_fijos() where id = pg_temp.v('m')), 600.00, 'lo depreciado no se toca');
select matches(pg_temp.mejora('m', 'e_m', 840), '^P0001: Del asiento \d+/2027 quedan Bs 0,00', 'el mismo egreso no se suma dos veces');
select matches(pg_temp.err(format('select app.revertir_asiento(%L, %L, %L)', pg_temp.v('e_m'), '2027-07-10', 'Anulación')), '^P0001: Este asiento es una mejora del activo AF-0001', 'el asiento enlazado no se anula suelto');

-- ============================================================ el mismo asiento tampoco se anota dos veces desde la ficha
create function pg_temp.ficha(p_k text, p_datos jsonb) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_activo(%L, %L)', pg_temp.v(p_k), p_datos)) $$;
savepoint doble;
select matches(pg_temp.ficha(null, jsonb_build_object('categoria', 'EQ', 'nombre', 'Otro', 'fecha_compra', '2027-07-10', 'costo', 1) || pg_temp.num('e_m')),
  '^P0001: Ese asiento ya está anotado como mejora: para el costo de este activo quedan Bs 0,00', 'un alta no repite lo que ya es mejora');
select pg_temp.egreso('e_x', '2027-07-12', '1230801', 1000);
select pg_temp.activo('x', 'EQ', '2027-07-12', 600, pg_temp.num('e_x'));
select is(pg_temp.mejora('m', 'e_x', 400), 'ok', 'lo que queda del asiento sí es mejora');
select is(pg_temp.ficha('x', jsonb_build_object('categoria', 'EQ', 'nombre', 'Activo x', 'fecha_compra', '2027-07-12', 'costo', 600, 'ubicacion', 'Galpón') || pg_temp.num('e_x')), 'ok', 'la ficha se sigue corrigiendo');
select matches(pg_temp.ficha('x', jsonb_build_object('categoria', 'EQ', 'nombre', 'Activo x', 'fecha_compra', '2027-07-12', 'costo', 600.01) || pg_temp.num('e_x')),
  '^P0001: Ese asiento ya está anotado como mejora: para el costo de este activo quedan Bs 600,00', 'pero su costo no sube sobre lo que queda');
rollback to doble;

-- ============================================================ anular una mejora no deja el valor bajo el residual
savepoint piso;
-- m: 4.800 + 840 − 600 = 5.040; sin la mejora, 4.200.
select is(pg_temp.ficha('m', jsonb_build_object('categoria', 'EQ', 'nombre', 'Activo m', 'fecha_compra', '2027-01-01', 'costo', 4800, 'valor_residual', 4500, 'motivo', 'Peritaje') || pg_temp.num('c_m')), 'ok', 'residual de 4.500');
select matches(pg_temp.anular('m', 'mejora'), '^P0001: Sin esta mejora, AF-0001 valdría Bs 4200,00, menos que su valor residual \(Bs 4500,00\). Baja antes', 'se rechaza diciendo qué hacer');
select is(pg_temp.ficha('m', jsonb_build_object('categoria', 'EQ', 'nombre', 'Activo m', 'fecha_compra', '2027-01-01', 'costo', 4800, 'valor_residual', 100, 'motivo', 'Peritaje') || pg_temp.num('c_m')), 'ok', 'bajado el residual');
select is(pg_temp.anular('m', 'mejora'), 'ok', 'ya se anula');
rollback to piso;

-- ============================================================ mejora que amplía la vida
select matches(pg_temp.mejora('v', 'e_v', 1860, '{"vida_util_anios":101}'), '^P0001: la vida útil debe estar entre 1 y 100', 'de 1 a 100');
select is(pg_temp.mejora('v', 'e_v', 1860, '{"vida_util_anios":6}'), 'ok', 'mejora con seis años de vida');
select is((select vida_propia from public.activos_fijos() where id = pg_temp.v('v')), 6, 'queda como vida propia');
select is(pg_temp.calculo('v', '2027-07-31'), 60.00, '3.960 en 66 meses');

-- ============================================================ reclasificación con depreciación
select matches(pg_temp.reclas('r', '2027-07-01', 'EQ'), '^P0001: El activo ya está en la categoría Equipos', 'a la misma, no');
select matches(pg_temp.reclas('r', '2027-07-01', 'MAQ', '2027-08-01'), '^P0001: la fecha en que quedó disponible solo se escribe', 'la disponibilidad es para lo que no se depreciaba');
select matches(pg_temp.reclas('r', '2027-07-01', 'TERR'), '^P0001: AF-0003 ya tiene depreciación: no puede pasar', 'con depreciación no pasa a lo que no se deprecia');
select matches(pg_temp.reclas('r', '2027-06-30', 'MAQ'), '^P0001: AF-0003 ya está depreciado hasta el 30/06/2027', 'con junio registrado, desde julio');
select is(pg_temp.reclas('r', '2027-07-01', 'MAQ'), 'ok', 'de equipos a maquinaria');
select results_eq($$select * from pg_temp.lineas((select asiento_id from app.activo_movimiento where id = pg_temp.mov('r', 'reclasificacion')))$$,
  $$values ('1230804', 4320.00, 0.00, null::text), ('1230801', 0.00, 4320.00, null), ('1240105', 540.00, 0.00, null), ('1240108', 0.00, 540.00, null)$$,
  'pasan el costo y la acumulada, cada uno entre sus cuentas');
select is(pg_temp.calculo('r', '2027-07-31'), 70.00, '3.780 en los 54 meses que quedan de 60');

-- ============================================================ deterioro
select matches(pg_temp.deterioro('d', '2027-07-01', 3780.01), '^P0001: El deterioro no puede pasar del valor neto menos el valor residual: como mucho Bs 3780,00', 'ni un centavo de más');
select is(pg_temp.deterioro('d', '2027-07-01', 1260), 'ok', 'deterioro de 1.260');
select results_eq($$select * from pg_temp.lineas((select asiento_id from app.activo_movimiento where id = pg_temp.mov('d', 'deterioro')))$$,
  $$values ('6410105', 1260.00, 0.00, 'F1'), ('1240201', 0.00, 1260.00, null::text)$$, 'gasto con su fondo contra el deterioro acumulado');
select is(pg_temp.neto('d'), 3000.00, 'valor neto: 4.800 − 540 − 1.260');
select is(pg_temp.calculo('d', '2027-07-31'), 60.00, 'y la cuota baja de 90 a 60');
select matches(pg_temp.err($$select public.guardar_cuentas_activos('41', '52', '6410105', '1240101')$$), '^P0001: Ya hay deterioro registrado', 'su cuenta acumulada ya no cambia');

-- ============================================================ obra en curso: mejora y reclasificación a edificación
select is(pg_temp.mejora('o', 'e_o', 6000), 'ok', 'una obra en curso acumula sus pagos como mejoras');
select is(pg_temp.calculo('o', '2027-09-30'), 0.00, 'en curso no se deprecia');
savepoint disponible;
select is(pg_temp.reclas('o', '2027-10-15', 'ED', '2027-12-01'), 'ok', 'reclasificada, disponible desde diciembre');
select is(pg_temp.calculo('o', '2027-11-30'), 0.00, 'no se deprecia antes de estar disponible');
select is(pg_temp.calculo('o', '2027-12-31'), 300.00, 'y en diciembre, un mes');
rollback to disponible;
select matches(pg_temp.reclas('o', '2027-10-15', 'ED', '2027-10-01'), '^P0001: la fecha en que quedó disponible no puede ser anterior', 'nunca antes de la reclasificación');
select is(pg_temp.reclas('o', '2027-10-15', 'ED'), 'ok', 'obra en curso a edificación');
select results_eq($$select * from pg_temp.lineas((select asiento_id from app.activo_movimiento where id = pg_temp.mov('o', 'reclasificacion')))$$,
  $$values ('1230201', 36000.00, 0.00, null::text), ('1230303', 0.00, 6000.00, null), ('1230303', 0.00, 30000.00, null)$$, 'el costo con sus pagos pasa de obra a edificación');
select is(pg_temp.calculo('o', '2027-10-31'), 300.00, 'se deprecia desde el mes en que se reclasifica: 36.000 en 120 meses');
savepoint vuelta;
select is(pg_temp.ficha('o', jsonb_build_object('categoria', 'ED', 'nombre', 'Activo o', 'fecha_compra', '2027-03-01', 'costo', 30000, 'en_uso_desde', '2027-10-15', 'valor_residual', 1000, 'vida_util_anios', 20) || pg_temp.num('c_o')), 'ok', 'ya como edificación, con residual y vida propios');
select is(pg_temp.anular('o', 'reclasificacion'), 'ok', 'se anula la reclasificación');
select results_eq($$select categoria, vida_propia, valor_residual from public.activos_fijos() where id = pg_temp.v('o')$$, $$values ('OBRA', null::int, 0.00)$$, 'vuelve a obra en curso sin vida ni residual');
rollback to vuelta;

-- ============================================================ orden y fechas
select matches(pg_temp.deterioro('m', '2027-07-05', 10), '^P0001: AF-0001 ya tiene un movimiento del 10/07/2027', 'no se registra hacia atrás de otro movimiento');
select matches(pg_temp.deterioro('m', '2027-09-01', 10), '^P0001: Registra primero la depreciación al 31/08/2027', 'ni saltando meses sin depreciar');
select matches(pg_temp.anular_dep('2027-06-30'), '^P0001: Anula primero la mejora, reclasificación o deterioro', 'la depreciación que un movimiento ya contó no se anula antes que él');
savepoint cerrado;
select public.cambiar_estado_periodo(p.id, e, 'Prueba') from app.periodo p join app.gestion g on g.id = p.gestion_id cross join unnest(array['en_revision', 'cerrado']) e where g.anio = 2027 and p.mes = 7;
select matches(pg_temp.anular('d', 'deterioro'), 'periodo de la fecha 2027-07-01 está cerrado', 'ni se anula en un mes cerrado');
select matches(pg_temp.anular('m', 'mejora'), 'periodo de la fecha 2027-07-10 está cerrado', 'la mejora, que no tiene asiento propio, tampoco');
select matches(pg_temp.deterioro('v', '2027-07-20', 10), 'periodo de la fecha 2027-07-20 está cerrado', 'ni se registra');
rollback to cerrado;

-- ============================================================ julio a diciembre: el año entero y mes a mes dan lo mismo
savepoint mensual;
-- m 120, v 60, r 70, d 60 y f 100 son 410 al mes; desde octubre, 300 más de la obra.
select is((select string_agg(pg_temp.registrar(d), ' ' order by n) from unnest(array['2027-07-31', '2027-08-31', '2027-09-30', '2027-10-31', '2027-11-30', '2027-12-31']::date[]) with ordinality u(d, n)),
  '410.00 410.00 410.00 710.00 710.00 710.00', 'mes a mes: 3.360 en seis meses');
create temp table por_mes as select i.k, sum(l.importe) as importe from app.depreciacion_linea l join ids i on i.v = l.activo_id where l.vivo group by i.k;
select results_eq($$select k, importe from por_mes order by k$$,
  $$values ('d', 900.00), ('f', 1200.00), ('m', 1320.00), ('o', 900.00), ('r', 960.00), ('v', 660.00)$$, 'lo depreciado en 2027, activo por activo');
rollback to mensual;
select is(pg_temp.registrar('2027-12-31'), '3360.00', 'de una vez: 720 + 360 + 420 + 360 + 600 + 900');
select results_eq($$select i.k, sum(l.importe) from app.depreciacion_linea l join ids i on i.v = l.activo_id where l.vivo group by i.k order by i.k$$,
  $$values ('d', 900.00), ('f', 1200.00), ('m', 1320.00), ('o', 900.00), ('r', 960.00), ('v', 660.00)$$, 'y el mismo importe por activo');

-- ============================================================ reporte y comparación con los libros
select is(pg_temp.descuadre('2027-04-30'), '', 'antes del primer movimiento cuadra');
select is(pg_temp.descuadre('2027-06-30'), '', 'con la mejora de la obra, cuadra');
select is(pg_temp.descuadre('2027-07-31'), '', 'con mejoras, reclasificación y deterioro, cuadra');
select is(pg_temp.descuadre('2027-12-31'), '', 'y al cierre del año');
select is(pg_temp.total_reporte('2027-04-30', 'costo'), 47520.00, 'en abril, sin mejoras');
select is(pg_temp.total_reporte('2027-06-30', 'costo'), 53520.00, 'en junio, con los 6.000 de la obra');
select is(pg_temp.fila('2027-06-30', 'r') ->> 'categoria', 'Equipos', 'a junio, el reclasificado estaba en equipos');
select is(pg_temp.fila('2027-07-31', 'r') ->> 'categoria', 'Maquinaria', 'en julio, en maquinaria');
select is(pg_temp.fila('2027-06-30', 'v') ->> 'vida', '4', 'y la mejorada tenía cuatro años');
select is(pg_temp.fila('2027-07-31', 'v') ->> 'vida', '6', 'después, seis');
select is(pg_temp.fila('2027-06-30', 'o') ->> 'vida', null, 'la obra no tenía vida útil');
select results_eq($$select pg_temp.total_reporte('2027-12-31', 'costo'), pg_temp.total_reporte('2027-12-31', 'mejoras'), pg_temp.total_reporte('2027-12-31', 'acumulada'), pg_temp.total_reporte('2027-12-31', 'deterioro')$$,
  $$values (56220.00, 8700.00, 5940.00, 1260.00)$$, 'costo, mejoras, acumulada y deterioro: valor neto 49.020');
select is(pg_temp.saldo('1230801') + pg_temp.saldo('1230804') + pg_temp.saldo('1230201') + pg_temp.saldo('1230303') + pg_temp.saldo('1240101') + pg_temp.saldo('1240105') + pg_temp.saldo('1240108') + pg_temp.saldo('1240201'),
  49020.00, 'que es el del Mayor');
select is(pg_temp.saldo('1230303'), 0.00, 'la obra quedó saldada');
select is(jsonb_array_length(public.reporte_activos('2027-12-31') -> 'movimientos'), 6, 'el reporte lista los seis movimientos del año');
select is(jsonb_array_length(public.activo_historial(pg_temp.v('o')) -> 'movimientos'), 2, 'y el historial de la obra, los dos');
select is((select public.asiento_ficha((select asiento_id from app.activo_movimiento where id = pg_temp.mov('d', 'deterioro'))) ->> 'origen'), 'Activos fijos', 'el libro dice de dónde sale');

-- ============================================================ lo que queda fijo
select matches(pg_temp.err(format('select public.guardar_activo(%L, %L)', pg_temp.v('m'), '{"categoria":"EQ","nombre":"Activo m","fecha_compra":"2027-01-01","costo":4801}')),
  '^P0001: AF-0001 tiene mejoras', 'con movimientos, el costo de compra no cambia');
select matches(pg_temp.categoria('MAQ', 'Maquinaria', 5, '1230801', '1240108'), '^P0001: La categoría MAQ (tiene mejoras|ya tiene depreciación)', 'ni las cuentas de su categoría');
select matches(pg_temp.categoria('OBRA', 'Obras en curso', null, '1230101', null), '^P0001: La categoría OBRA tiene mejoras', 'tampoco las de la que dejó');
select matches(pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v('o'), '{"fecha":"2027-10-01","motivo":"x"}')), '^P0001: AF-0006 (ya está depreciado|tiene un movimiento posterior)', 'ni hay baja antes de un movimiento');

-- ============================================================ anulación de cada una
savepoint anulaciones;
select matches(pg_temp.anular('m', 'mejora'), '^P0001: Anula primero la depreciación al 31/12/2027', 'primero la depreciación que la cuenta');
select is(pg_temp.anular_dep('2027-12-31'), 'ok', 'anulada la del año');
select matches(pg_temp.anular_dep('2027-06-30'), '^P0001: Anula primero la mejora', 'la de junio espera a los movimientos');
select is(pg_temp.anular('m', 'mejora'), 'ok', 'anular la mejora');
select is(pg_temp.calculo('m', '2027-12-31'), 600.00, 'vuelve a 100 al mes');
select matches(pg_temp.anular('m', 'mejora'), '^P0002', 'no hay otra que anular');
select is(pg_temp.anular('v', 'mejora'), 'ok', 'anular la que amplió la vida');
select is((select vida_propia from public.activos_fijos() where id = pg_temp.v('v')), null, 'vuelve a la de su categoría');
select is(pg_temp.calculo('v', '2027-12-31'), 300.00, 'y a 50 al mes');
select is(pg_temp.anular('r', 'reclasificacion'), 'ok', 'anular la reclasificación con depreciación');
select results_eq($$select categoria from public.activos_fijos() where id = pg_temp.v('r')$$, $$values ('EQ')$$, 'vuelve a equipos');
select is(pg_temp.calculo('r', '2027-12-31'), 540.00, 'a 90 al mes');
select is(pg_temp.anular('d', 'deterioro'), 'ok', 'anular el deterioro');
select is(pg_temp.calculo('d', '2027-12-31'), 540.00, 'a 90 al mes');
select is(pg_temp.saldo('1240201'), 0.00, 'el deterioro acumulado queda en cero');
select matches(pg_temp.anular('o', 'mejora'), '^P0001: Anula primero la reclasificación del 15/10/2027', 'la obra: primero la reclasificación, que es la última');
select is(pg_temp.anular('o', 'reclasificacion'), 'ok', 'anular la reclasificación de la obra');
select is(pg_temp.saldo('1230303'), 36000.00, 'vuelve a obras en curso');
select is(pg_temp.calculo('o', '2027-12-31'), 0.00, 'y deja de depreciarse');
select is(pg_temp.anular('o', 'mejora'), 'ok', 'y después sus pagos');
select is(pg_temp.err(format('select app.revertir_asiento(%L, %L, %L)', pg_temp.v('e_m'), '2027-07-10', 'Anulación')), 'ok', 'anulada la mejora, su asiento ya se puede anular');
select is(pg_temp.descuadre('2027-06-30') , '1230303: 30000.00 / 36000.00', 'sin la mejora de la obra, la diferencia es la suya');
select matches(pg_temp.anular('o', 'mejora'), '^P0002', 'no se anula dos veces');
rollback to anulaciones;

-- ============================================================ terreno: ni quitando el asiento sale de su categoría
select pg_temp.egreso('c_s', '2027-02-01', '1230101', 60);
select pg_temp.activo('s', 'TERR', '2027-02-01', 60, pg_temp.num('c_s'));
savepoint terreno;
select pg_temp.egreso('c_s2', '2027-02-02', '1230101', 60);
select is(pg_temp.ficha('s', jsonb_build_object('categoria', 'TERR', 'nombre', 'Activo s', 'fecha_compra', '2027-02-01', 'costo', 60, 'ubicacion', 'Otra') || pg_temp.num('c_s')), 'ok', 'con el mismo asiento se corrige la ubicación');
select is(pg_temp.ficha('s', jsonb_build_object('categoria', 'TERR', 'nombre', 'Activo s', 'fecha_compra', '2027-02-01', 'costo', 60) || pg_temp.num('c_s2')), 'ok', 'y se pasa a otro asiento de la misma cuenta');
rollback to terreno;
select matches(pg_temp.err(format('select public.guardar_activo(%L, %L)', pg_temp.v('s'), '{"categoria":"TERR","nombre":"Activo s","fecha_compra":"2027-02-01","costo":60}')),
  '^P0001: AF-\d+ se compró contra la cuenta de su categoría.*reclasificación', 'su asiento de compra no se quita');
select matches(pg_temp.err(format('select public.guardar_activo(%L, %L)', pg_temp.v('s'), jsonb_build_object('categoria', 'TERR', 'nombre', 'Activo s', 'fecha_compra', '2027-02-01', 'costo', 60) || pg_temp.num('c_o'))),
  '^P0001: AF-\d+ se compró', 'ni se cambia por el de otra cuenta');
select is(pg_temp.reclas('s', '2028-02-01', 'ED'), 'ok', 'pasa como reclasificación');
select is(pg_temp.saldo('1230101') || ' ' || pg_temp.calculo('s', '2028-02-29'), '0.00 0.50', 'con su asiento, y empieza a depreciarse: 60 en 120 meses');

-- ============================================================ terminado de depreciar: la mejora no cobra los meses de antes
select is(pg_temp.registrar('2028-01-31'), '610.00', 'enero de 2028: 120 + 60 + 70 + 60 + 300');
select pg_temp.egreso('e_f', '2028-02-05', '1230801', 1100);
select matches(pg_temp.mejora('f', 'e_f', 1100), '^P0001: AF-0005 ya cumplió su vida útil', 'pide la vida nueva');
select is(pg_temp.mejora('f', 'e_f', 1100, '{"vida_util_anios":2}'), 'ok', 'con dos años');
select is(pg_temp.calculo('f', '2028-02-29'), 100.00, '1.100 en los 11 meses que quedan, desde febrero');

-- ============================================================ reclasificar a una vida ya vencida
-- m lleva 13 meses desde enero de 2027: en la categoría de un año no le quedaría ninguno.
savepoint corta;
select matches(pg_temp.reclas('m', '2028-02-01', 'CORTA'), '^P0001: AF-0001 ya cumplió la vida útil que tendría en Herramientas \(1 años\)', 'no se carga todo de golpe sin avisar');
select is(pg_temp.ficha('m', jsonb_build_object('categoria', 'EQ', 'nombre', 'Activo m', 'fecha_compra', '2027-01-01', 'costo', 4800, 'vida_util_anios', 2, 'motivo', 'Revisión') || pg_temp.num('c_m')), 'ok', 'con vida propia de dos años');
select is(pg_temp.reclas('m', '2028-02-01', 'CORTA'), 'ok', 'ya se reclasifica');
rollback to corta;

-- ============================================================ venta y baja con deterioro
-- d: 4.800 de costo, 960 depreciados y 1.260 de deterioro: vale 2.580.
select is(pg_temp.neto('d'), 2580.00, 'valor neto antes de la baja');
savepoint baja;
select is(pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v('d'), '{"fecha":"2028-02-10","motivo":"Rotura"}')), 'ok', 'baja sin venta');
select results_eq($$select * from pg_temp.lineas((select baja_asiento_id from public.activos_fijos() where id = pg_temp.v('d')))$$,
  $$values ('1240105', 960.00, 0.00, null::text), ('1240201', 1260.00, 0.00, null), ('52', 2580.00, 0.00, 'F1'), ('1230801', 0.00, 4800.00, null)$$, 'sale también el deterioro');
select is(pg_temp.saldo('1240201'), 0.00, 'y la cuenta queda en cero');
select is(pg_temp.descuadre('2028-02-10'), '', 'cuadra después de la baja');
select matches(pg_temp.anular('d', 'deterioro'), '^P0001: AF-0004 está dado de baja', 'dado de baja, primero se anula la baja');
select is(pg_temp.err(format('select public.anular_baja_activo(%L, %L)', pg_temp.v('d'), 'Prueba')), 'ok', 'anular la baja');
select is(pg_temp.saldo('1240201'), -1260.00, 'el deterioro vuelve');
select is(pg_temp.descuadre('2028-02-10'), '', 'y cuadra');
rollback to baja;
insert into ids select 'recibo', (public.registrar_ingreso('mej-1', '{"concepto":"VACT","importe":3000,"fondo":"F1","pagador":"Comprador ficticio"}') ->> 'operacion_id')::uuid;
select is(pg_temp.err(format('select public.dar_baja_activo(%L, %L)', pg_temp.v('d'), jsonb_build_object('fecha', '2028-02-10', 'motivo', 'Venta', 'recibo', pg_temp.v('recibo')))), 'ok', 'venta por 3.000');
select results_eq($$select * from pg_temp.lineas((select baja_asiento_id from public.activos_fijos() where id = pg_temp.v('d')))$$,
  $$values ('1240105', 960.00, 0.00, null::text), ('1240201', 1260.00, 0.00, null), ('41', 2580.00, 0.00, 'F1'), ('1230801', 0.00, 4800.00, null)$$, 'ganancia neta de 420 contra el valor con deterioro');
select is(pg_temp.saldo('41'), -420.00, 'queda como ganancia');
select is(pg_temp.descuadre('2028-02-10'), '', 'cuadra después de la venta');

-- ============================================================ las del plan modelo se encienden
insert into app.org (id, nombre) values ('cccccccc-0000-0000-0000-000000000001', 'Org C');
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values ('cccccccc-0000-0000-0000-000000000001', 'V1', 'Modelo', '2026-01-01', 'a0000000-0000-0000-0000-00000000000c');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, 'Cuenta ' || v.codigo, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB', v.activa
from app.plan_cuentas p cross join (values ('1', 'deudora', 'activo', false, true),
  ('12', 'deudora', 'activo', false, true),
  ('124', 'acreedora', 'activo', false, true),
  ('12401', 'acreedora', 'activo', false, true),
  ('12402', 'acreedora', 'activo', false, false),
  ('1240201', 'acreedora', 'activo', true, false),
  ('6', 'deudora', 'gasto', false, true),
  ('64', 'deudora', 'gasto', false, true),
  ('641', 'deudora', 'gasto', false, true),
  ('64101', 'deudora', 'gasto', false, true),
  ('6410105', 'deudora', 'gasto', true, false),
  ('6410103', 'deudora', 'gasto', true, false)) v (codigo, nat, clase, imp, activa)
where p.org_id = 'cccccccc-0000-0000-0000-000000000001';
select app.activos_plan_deterioro(), app.activos_plan_deterioro();
select is((select string_agg(codigo, ' ' order by codigo collate "C") from app.cuenta where org_id = 'cccccccc-0000-0000-0000-000000000001' and activa),
  '1 12 124 12401 12402 1240201 6 64 641 64101 6410105', 'encendidas las del deterioro y su grupo; lo demás sigue apagado');

select * from finish();
rollback;
