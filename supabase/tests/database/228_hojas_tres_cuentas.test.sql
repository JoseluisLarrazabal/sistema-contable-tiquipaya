-- Regla de nivelación de hojas del CEO (28-dic-2026, sección 9): 4110101 venta de la semana, 4110102 nivelación de la gestión
-- actual y 4110104 la de gestiones pasadas, según el calendario operativo. La frecuencia no se nivela: se paga en orden.
-- Gestión 2025: del 30-dic-2024. Gestión 2026: del 29-dic-2025 al 27-dic-2026. La 2027 empieza el lunes 28-dic-2026.
-- El caso 12 (CxC histórica) está en 142_deuda_hojas y el Canastón de la frecuencia tardía en 121.
begin;
select plan(66);
-- Estas pruebas arman semanas ya cumplidas con la carga del sistema anterior en gestiones 2027+: aquí se abre su tope (233 lo prueba).
create or replace function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as $$ select 2200 $$;

-- Como la real: en una contingencia manda la fecha del papel.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, current_setting('test.hoy')::date) $$;
select set_config('test.hoy', '2026-12-22', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('c') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.lun(n int, g int default 2027) returns date language sql as $$ select app.lunes_de(pg_temp.org(), g, n) $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2024-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Disponible y exigible', 'deudora', 'activo', false), ('111', 'Disponible', 'deudora', 'activo', false),
  ('11101', 'Cajas', 'deudora', 'activo', false), ('1110101', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('11102', 'Bancos', 'deudora', 'activo', false), ('1110201', 'Banco Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false), ('411', 'Ingresos del sindicato', 'acreedora', 'ingreso', false),
  ('41101', 'Hojas', 'acreedora', 'ingreso', false), ('41102', 'Frecuencias', 'acreedora', 'ingreso', false), ('4110101', 'Venta semanal', 'acreedora', 'ingreso', true),
  ('4110102', 'Nivelación actual', 'acreedora', 'ingreso', true), ('4110103', 'Derecho de trabajo', 'acreedora', 'ingreso', true),
  ('4110104', 'Nivelación pasadas', 'acreedora', 'ingreso', true), ('4110201', 'Frecuencia radiomóvil', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo(c, c, '2024-01-01') from unnest(array['ADM', 'FAS']) c;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR', 'OI']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '1110101');
insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta, uso) values
  (pg_temp.org(), 'BCO', 'Banco Bs', 'banco', 'BOB', '1110201', 'Banco ficticio', '0001', 'general');
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV'), ('FRSEM', 'FR')) c (c, s);
select public.guardar_concepto('DERECHO', 'Derecho de trabajo', 'ingreso_libre', 'OI', null, false, true, true);
select pg_temp.con();
select public.guardar_tarifa(c, f::date, p) from (values ('HOJA', '2024-01-01', 90), ('NIVEL', '2024-01-01', 90),
  ('FRSEM', '2025-01-01', 40), ('FRSEM', '2026-12-28', 50)) t (c, f, p);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2024-01-01', format(
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":30}]}]', a)::jsonb)
from (values ('HOJA', '4110101'), ('NIVEL', '4110102')) x (c, a);
select public.guardar_regla(c, 'entrada', null, '2024-01-01',
  format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total"}]', a)::jsonb)
from (values ('FRSEM', '4110201'), ('DERECHO', '4110103')) x (c, a);
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL'), ('frecuencia_semanal', 'FRSEM')) x (u, c);

insert into ids select 'socio', public.guardar_persona(null, 'S-001', 'Persona Ficticia', '1234567', 'natural');
create function pg_temp.veh(p_k text, p_modalidad text, p_placa text, p_2025 int, p_2026 int) returns void language plpgsql as $$
begin
  perform pg_temp.adm();
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('socio'), date '2020-01-01');
  update app.vehiculo set created_at = '2025-01-15' where id = pg_temp.v(p_k);
  perform pg_temp.con();
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2025, p_2025, false, null);
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2026, p_2026, false, null);
end $$;
-- Hoja de ruta: con menos de 40 compradas se completan las 52; con 40 o más, las que faltan para 48.
select pg_temp.veh('a', 'hoja_ruta', '1001AAA', 52, 38), pg_temp.veh('b', 'hoja_ruta', '1002AAA', 52, 40),
  pg_temp.veh('c', 'hoja_ruta', '1003AAA', 36, 41), pg_temp.veh('d', 'hoja_ruta', '1004AAA', 52, 36),
  pg_temp.veh('f', 'hoja_ruta', '1006AAA', 52, 52), pg_temp.veh('r', 'radio_movil', '2001RAD', 52, 50);

-- «cuenta D|H importe» de los asientos de un cobro, sumados por cuenta.
create function pg_temp.asientos(p_k int) returns text language sql as $$
  select string_agg(x.codigo || case when x.n > 0 then ' D ' || x.n else ' H ' || -x.n end, ' | ' order by x.codigo)
  from (select c.codigo, sum(l.debe - l.haber) as n from app.operacion o join app.asiento s on s.operacion_id = o.id
        join app.asiento_linea l on l.asiento_id = s.id join app.cuenta c on c.id = l.cuenta_id
        where o.grupo_id = pg_temp.k(p_k) group by c.codigo having sum(l.debe - l.haber) <> 0) x $$;
create function pg_temp.haber(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.falta(p_k text, p_g int) returns text language sql as $$
  select estado || ' ' || faltante from app.faltante_hojas(pg_temp.org(), pg_temp.v(p_k), p_g) $$;
create function pg_temp.ops() returns int language sql as $$ select count(*)::int from app.operacion $$;

-- Las semanas debidas son internas, no contables (CTO, 28-dic-2026): cargar quién debe no escribe nada en contabilidad.
select is((select count(*) from app.asiento) || ' ' || (select count(*) from app.obligacion) || ' ' || pg_temp.ops(), '0 0 0',
  'cargar lo que se debe no crea asiento, cuenta por cobrar ni movimiento');

-- A propósito (contadora, 17-dic-2026, y CTO, 28-dic): en las hojas de ruta de la gestión en curso se puede comprar la actual y nivelar
-- las saltadas después; las gestiones pasadas sí bloquean. El orden estricto es solo de las frecuencias.

-- ============================================================ cambio de gestión operativa en diciembre (caso 5)
select pg_temp.adm();
select public.cobrar_hojas(pg_temp.k(1), pg_temp.v('b'), array[pg_temp.lun(51, 2026)], null, 90, 1), pg_temp.flush();
select is(pg_temp.asientos(1), '1110101 D 90.00 | 4110102 H 90.00', 'el 22-dic la 2026 es la gestión actual: nivelación actual');
select set_config('test.hoy', '2026-12-29', true); -- la 2027 ya empezó, aunque el año calendario no
select public.nivelar_hojas(pg_temp.k(2), pg_temp.v('b'), 2026, 630), pg_temp.flush();
select is(pg_temp.asientos(2), '1110101 D 630.00 | 4110104 H 630.00', 'el 29-dic la 2026 ya es pasada, sin esperar al 1 de enero');

select set_config('test.hoy', '2027-06-10', true); -- semana 24 de 2027

-- ============================================================ lo pendiente no genera nada (caso 4)
create temp table antes as select (select count(*) from app.asiento) as asientos, (select count(*) from app.obligacion) as cxc, pg_temp.ops() as ops;
select is(public.cobro_vehiculo(pg_temp.v('a')) -> 'nivelacion' ->> 'faltante', '14', 'debe 14 hojas de 2026');
select ok((select count(*) > 0 from app.frecuencias_atrasadas(pg_temp.org(), pg_temp.v('r'), '2027-06-10')), 'la frecuencia también debe semanas');
-- Verlas en ventanilla y en el kardex tampoco las lleva a contabilidad.
create temp table vistas as select public.cobro_vehiculo(pg_temp.v('r')) as c, public.kardex_vehiculo(pg_temp.v('r'), 2027) as k, public.kardex_vehiculo(pg_temp.v('a'), 2027) as ka;
select is((select count(*) from app.asiento) - asientos || ' ' || (select count(*) from app.obligacion) - cxc || ' ' || pg_temp.ops() - ops, '0 0 0',
  'sin asiento, sin cuenta por cobrar y sin movimiento de caja') from antes;
select pg_temp.con();
select matches(pg_temp.err($$select public.reconocer_deuda_hojas('x', pg_temp.v('a'), 2026, '2027-06-10', 1260)$$), '^P0001: las deudas de hojas ya no se registran',
  'la base rechaza reconocer la deuda');
select pg_temp.adm();

-- ============================================================ cada cuenta (casos 1, 2, 3 y 7)
select public.nivelar_hojas(pg_temp.k(3), pg_temp.v('a'), 2026, 1260), pg_temp.flush();
select is(pg_temp.asientos(3), '1110101 D 1260.00 | 4110104 H 1260.00', '14 hojas de una gestión pasada: a 4110104');
select public.cobrar_hojas(pg_temp.k(4), pg_temp.v('a'), array(select pg_temp.lun(n) from generate_series(21, 24) n), null, 360, 3), pg_temp.flush();
select is(pg_temp.asientos(4), '1110101 D 360.00 | 4110101 H 90.00 | 4110102 H 270.00', 'semana en curso a 4110101 y 3 anteriores a 4110102, Debe = Haber');
select is((select string_agg(o.serie || ' ' || o.total, ', ' order by o.serie) from app.operacion o where o.grupo_id = pg_temp.k(4)), 'HR 90.00, NV 270.00', 'un cobro, dos recibos');
select is((select string_agg(distinct cc.codigo, ',' order by cc.codigo) from app.operacion o join app.asiento s on s.operacion_id = o.id
  join app.asiento_linea l on l.asiento_id = s.id join app.centro_costo cc on cc.id = l.centro_costo_id where o.grupo_id = pg_temp.k(3) and l.haber > 0), 'ADM,FAS',
  'la nivelación pasada reparte entre los mismos fondos');

-- ============================================================ dos gestiones pasadas (caso 6)
select public.nivelar_hojas(pg_temp.k(5), pg_temp.v('c'), 2025, 1440), pg_temp.flush();
select public.nivelar_hojas(pg_temp.k(6), pg_temp.v('c'), 2026, 630), pg_temp.flush();
select is(pg_temp.asientos(5) || ' / ' || pg_temp.asientos(6), '1110101 D 1440.00 | 4110104 H 1440.00 / 1110101 D 630.00 | 4110104 H 630.00', 'las dos a la misma cuenta');
select is((select string_agg(x.gestion || ':' || x.n, ' ' order by x.gestion) from (select k.gestion, sum(l.cantidad)::int as n from app.kardex_cobro k
  join app.operacion_linea l on l.operacion_id = k.operacion_id where k.vehiculo_id = pg_temp.v('c') group by k.gestion) x), '2025:16 2026:7', 'con el detalle de cada gestión');

-- ============================================================ banco, reintento y anulación (casos 8, 9 y 10)
-- Cobro por banco: la ventanilla no lo tiene habilitado, solo cobra en caja.
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(7), pg_temp.v('d'), 2026, 1440, null, 'BCO')$$), '^P0001: La caja BCO no es una caja general',
  'el banco no es un medio habilitado en la ventanilla');
select public.nivelar_hojas(pg_temp.k(7), pg_temp.v('d'), 2026, 1440), pg_temp.flush();
create temp table n1 as select pg_temp.ops() as ops;
select lives_ok($$select public.nivelar_hojas(pg_temp.k(7), pg_temp.v('d'), 2026, 1440)$$, 'repetir el envío devuelve lo mismo');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(8), pg_temp.v('d'), 2026, 1440)$$), '^P0001: al vehículo 1004AAA no le falta ninguna', 'ya pagado: se rechaza');
select is(pg_temp.ops() - ops, 0, 'sin duplicar') from n1;
select public.anular_recibos(array(select id from app.operacion where grupo_id = pg_temp.k(7)), 'cobrado por error'), pg_temp.flush();
select is((select sum(l.debe) from app.operacion o join app.asiento s on s.operacion_id = o.id
  join app.asiento_linea l on l.asiento_id = s.id join app.cuenta c on c.id = l.cuenta_id
  where c.codigo = '4110104' and o.revierte_a in (select id from app.operacion where grupo_id = pg_temp.k(7))), 1440.00, 'la reversión debita la misma cuenta');
select is(pg_temp.falta('d', 2026), 'falta 16', 'y el kardex vuelve a deber');

-- ============================================================ otras cuentas quedan como estaban (casos 11 y 13)
select public.registrar_ingreso('derecho-1', jsonb_build_object('concepto', 'DERECHO', 'importe', 60, 'vehiculo_id', pg_temp.v('a')), false), pg_temp.flush();
select is(pg_temp.haber('4110103'), 60.00, 'el derecho de trabajo sigue en 4110103');
select public.cobrar_hojas(pg_temp.k(9), pg_temp.v('f'), array[pg_temp.lun(25)], null, 90), pg_temp.flush();
select is(pg_temp.asientos(9), '1110101 D 90.00 | 4110101 H 90.00', 'la semana siguiente se vende como antes');

-- ============================================================ frecuencia: en orden, sin nivelar, cada gestión a su precio
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(10), pg_temp.v('r'), 2026, 80)$$), '^P0001: la frecuencia no se nivela', 'no se nivela');
select matches(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(10), pg_temp.v('r'), array[pg_temp.lun(24)], 50)$$),
  '^P0001: el vehículo 2001RAD debe la semana 51 de 2026', 'la semana en curso no sale dejando atrás una anterior');
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('r'), 2027, 20, false, null);
select pg_temp.adm();
create temp table fr as select public.cobrar_frecuencias(pg_temp.k(11), pg_temp.v('r'),
  array[pg_temp.lun(51, 2026), pg_temp.lun(52, 2026)] || array(select pg_temp.lun(n) from generate_series(21, 24) n), 280) as r;
select pg_temp.flush();
select is(pg_temp.asientos(11), '1110101 D 280.00 | 4110201 H 280.00', 'todo a la cuenta de su frecuencia: 2 a Bs 40 y 4 a Bs 50');
select is((select string_agg(o.serie || ' ' || o.total, ', ' order by o.numero) from app.operacion o where o.grupo_id = pg_temp.k(11)), 'FR 80.00, FR 200.00',
  'un recibo por la gestión atrasada y otro por la actual');

-- ============================================================ kardex y reportes (caso 14)
select is((select concat_ws(' ', x ->> 'compradas', x ->> 'regularizadas') from (select public.kardex_vehiculo(pg_temp.v('a'), 2027) -> 'resumen' as x) y), '1 3',
  'kardex: 1 comprada y 3 niveladas');
create temp table rep as select public.reporte_ingresos('2027-06-10', '2027-06-10') as ing, public.reporte_nivelaciones('2027-06-10', '2027-06-10') as niv;
select is((select string_agg((c ->> 'nombre') || ' ' || (c ->> 'bs'), ' | ' order by c ->> 'codigo', c ->> 'nombre') from rep, jsonb_array_elements(ing -> 'grupos') g,
  jsonb_array_elements(g -> 'conceptos') c where c ->> 'codigo' in ('HOJA', 'NIVEL')),
  'HOJA 180.00 | NIVEL, gestión 2025 1440.00 | NIVEL, gestión 2026 1890.00 | NIVEL, gestión actual 270.00', 'venta, actual y cada gestión pasada, en renglones separados');
select is((select string_agg(coalesce(x ->> 'gestion', 'actual') || ':' || (x ->> 'bs'), ' ' order by x ->> 'gestion' nulls first) from rep, jsonb_array_elements(niv -> 'resumen') x),
  'actual:270.00 2025:1440.00 2026:1890.00', 'el reporte de nivelaciones suma igual');
select ok((select count(*) > 0 from app.cuentas_usos(pg_temp.org(), '4110104')), '4110104 está en uso: no se puede apagar');

-- ============================================================ una contingencia con fecha de la gestión anterior
-- Manda la fecha del papel (23-dic-2026): ese día la 2026 era la gestión actual, aunque hoy (10-jun-2027) ya sea pasada.
select pg_temp.veh('g', 'hoja_ruta', '1007AAA', 36, 50), pg_temp.veh('s', 'radio_movil', '2002RAD', 52, 51);
select pg_temp.con();
create function pg_temp.papel(p_numero text, p_funcion text, p_args jsonb) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_contingencia(''2026-12-23'', %L, %L, %L, %L)', 'a0000000-0000-0000-0000-00000000000c', p_numero, p_funcion, p_args)) $$;
select is(pg_temp.papel('2', 'nivelar_hojas', jsonb_build_object('p_clave', pg_temp.k(21), 'p_vehiculo', pg_temp.v('g'), 'p_gestion', 2025, 'p_total_esperado', 1440)),
  'ok', 'nivelación de la 2025 con el talonario de diciembre');
select is(pg_temp.papel('1', 'cobrar_hojas', jsonb_build_object('p_clave', pg_temp.k(20), 'p_vehiculo', pg_temp.v('g'),
  'p_lunes', array[pg_temp.lun(51, 2026), pg_temp.lun(52, 2026)], 'p_total_esperado', 180, 'p_atrasadas', 1)), 'ok', 'y la hoja con una atrasada');
select is(pg_temp.papel('3', 'cobrar_frecuencias', jsonb_build_object('p_clave', pg_temp.k(22), 'p_vehiculo', pg_temp.v('s'),
  'p_lunes', array[pg_temp.lun(52, 2026)], 'p_total_esperado', 40)), 'ok', 'y una frecuencia, al precio de entonces');
select pg_temp.flush();
select is(pg_temp.asientos(20) || ' / ' || pg_temp.asientos(21) || ' / ' || pg_temp.asientos(22),
  '1110101 D 180.00 | 4110101 H 90.00 | 4110102 H 90.00 / 1110101 D 1440.00 | 4110104 H 1440.00 / 1110101 D 40.00 | 4110201 H 40.00',
  'clasificadas como el día del papel: la 2026 es actual y la 2025 pasada');

-- ============================================================ autorizado con frecuencias atrasadas
select pg_temp.veh('q', 'radio_movil', '2003RAD', 52, 40);
select pg_temp.adm();
create function pg_temp.frec(p_k int, p_veh text, p_total numeric, variadic p_lunes date[]) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_frecuencias(%L, %L, %L, %s)', pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, p_total)) $$;
create function pg_temp.pend(p_veh text) returns text language sql as $$
  select gestion || '/' || semana || ' debe ' || debe from public.frecuencias_pendientes() where vehiculo_id = pg_temp.v(p_veh) $$;
create temp table anio as select array(select pg_temp.lun(n) from generate_series(1, 24) n) as l;
select matches(pg_temp.frec(30, 'q', 1200, variadic (select l from anio)), 'debe la semana 41 de 2026', 'sin autorización no salta la gestión pasada');
select pg_temp.con();
select public.autorizar_compra_hojas(pg_temp.v('q'), 'acuerdo de pago en asamblea');
select matches(pg_temp.frec(31, 'q', 50, pg_temp.lun(24)), 'debe la semana 1 de 2027', 'autorizado, la gestión en curso sigue en orden');
select is(pg_temp.frec(32, 'q', 1200, variadic (select l from anio)), 'ok', 'autorizado paga la gestión en curso sin las pasadas');
select pg_temp.flush();
select is(pg_temp.pend('q'), '2027/24 debe 12', 'y las 12 de 2026 siguen debiéndose');

-- ============================================================ alta a mitad de año
select pg_temp.adm();
insert into ids select 'm', public.registrar_vehiculo('M', 'radio_movil', null, '2004RAD', pg_temp.v('socio'), pg_temp.lun(20));
update app.vehiculo set created_at = pg_temp.lun(20) where id = pg_temp.v('m');
select is(pg_temp.pend('m'), '2027/24 debe 5', 'entró en la semana 20: de la 20 a la actual');

-- lo que la ventanilla ofrece y cobra es solo lo que se debe (las semanas de 2027 sin recibo)
create function pg_temp.ofrece(p_veh text) returns int[] language sql as $$
  select array_agg((x ->> 'semana')::int order by (x ->> 'semana')::int) from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'semanas') x
  where (x ->> 'gestion')::int = 2027 and x ->> 'recibo' is null $$;
create function pg_temp.debe27(p_veh text) returns int[] language sql as $$
  select array_agg(a.semana order by a.semana) from app.frecuencias_atrasadas(pg_temp.org(), pg_temp.v(p_veh), current_setting('test.hoy')::date) a
  where a.gestion = 2027 $$;
select is(pg_temp.ofrece('m'), array(select generate_series(20, 52)), 'alta en la semana 20: se ofrece desde la 20, y por adelantado toda la gestión');
select matches(pg_temp.frec(60, 'm', 1200, variadic array(select pg_temp.lun(n) from generate_series(1, 24) n)), 'semana del 2026-12-28 no se debe',
  'y no se cobran las anteriores a su alta');

select pg_temp.veh('e', 'radio_movil', '2008RAD', 52, 52), pg_temp.veh('h', 'radio_movil', '2009RAD', 52, 52),
  pg_temp.veh('i', 'radio_movil', '2010RAD', 52, 0), pg_temp.veh('j', 'radio_movil', '2011RAD', 52, 52), pg_temp.veh('l', 'radio_movil', '2012RAD', 52, 52);
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('e'), 2027, 0, true, 'vehículo nuevo');
select public.guardar_hojas_previas(pg_temp.v(x), 2027, n, false, null) from (values ('h', 20), ('j', 4)) t (x, n);
select pg_temp.adm();
select is(pg_temp.ofrece('e'), array(select generate_series(24, 52)), 'exento: desde la actual');
select matches(pg_temp.frec(61, 'e', 50, pg_temp.lun(1)), 'no se debe', 'al exento no se le cobra la 1');
select is(pg_temp.frec(62, 'e', 50, pg_temp.lun(24)), 'ok', 'la actual sí se puede pagar');
select is(pg_temp.ofrece('h'), array(select generate_series(21, 52)), 'con 20 del sistema anterior no se ofrecen las cubiertas');
select matches(pg_temp.frec(63, 'h', 50, pg_temp.lun(20)), 'no se debe', 'ni se cobran');

-- baja en febrero: después no suma semanas, tampoco las que exigiría una vuelta
select public.dar_baja_vehiculo(pg_temp.v(x), pg_temp.lun(6), 'deja el servicio') from unnest(array['i', 'j', 'l']) x;
select is((select max(semana) from app.frecuencia_semanas(pg_temp.org(), pg_temp.v('i'), 2027, '2027-06-10')), 6, 'de baja en febrero, visto en junio');
select is((select x -> 'semanas' from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v('i')::text),
  to_jsonb(array(select generate_series(1, 6))), 'la lista no le acumula las de baja');
select set_config('test.hoy', '2028-01-10', true);
select is((select max(semana) from app.frecuencia_semanas(pg_temp.org(), pg_temp.v('i'), 2027, '2028-01-10')) || ' '
  || (select count(*) from app.frecuencia_semanas(pg_temp.org(), pg_temp.v('i'), 2028, '2028-01-10')), '6 0', 'ni al año siguiente');
select set_config('test.hoy', '2027-06-10', true);

-- reactivado en la semana 22: el tiempo de baja no se debe
select public.reactivar_vehiculo(pg_temp.v(x), p, pg_temp.v('socio'), pg_temp.lun(22), 'vuelve') from (values ('j', '2011RAD'), ('l', '2012RAD')) t (x, p);
select is(pg_temp.debe27('j'), '{5,6,22,23}', 'con 4 del sistema anterior: debe lo que estuvo en servicio');
select is(pg_temp.debe27('l'), '{1,2,3,4,5,6,22,23}', 'sin ellas: también solo lo que estuvo en servicio');
select pg_temp.veh('n', 'radio_movil', '2005RAD', 52, 52);
select set_config('test.hoy', '2027-12-21', true); -- semana 52 de 2027
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('n'), 2027, 51, false, null);
select pg_temp.adm();
-- ============================================================ fin de año: la gestión en curso no pasa a «pasada» antes de tiempo
-- Compró una hoja en 2027 y pasó a radiomóvil: en curso se cobra; como gestión pasada quedaría «por revisar» y no se marcaría.
select pg_temp.veh('t', 'hoja_ruta', '2006RAD', 52, 52);
select set_config('test.hoy', '2027-12-07', true); -- semana 50 de 2027
select pg_temp.con();
select public.cobrar_hojas(pg_temp.k(39), pg_temp.v('t'), array[pg_temp.lun(50)], null, 90);
select pg_temp.adm();
select public.guardar_vehiculo(pg_temp.v('t'), null, null, 'radio_movil');
create function pg_temp.marcas(p_veh text) returns bigint language sql as $$
  select count(*) from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'semanas') x
  where (x ->> 'gestion')::int = 2027 and (x ->> 'debe')::boolean $$;
select set_config('test.hoy', '2027-12-14', true); -- semana 51
select ok(pg_temp.marcas('t') >= 48 and pg_temp.pend('t') like '2027/%', 'semana 51: la ventanilla marca lo que debe de 2027');
select set_config('test.hoy', '2027-12-21', true); -- semana 52
select ok(pg_temp.marcas('t') >= 49 and pg_temp.pend('t') like '2027/%', 'semana 52: lo sigue marcando y sigue en pendientes');

-- ============================================================ de la semana 52 a la 1
select matches(pg_temp.frec(40, 'n', 50, pg_temp.lun(1, 2028)), 'debe la semana 52 de 2027', 'la 1 no sale sin la 52, que es la semana en curso');
select is(pg_temp.frec(41, 'n', 100, pg_temp.lun(52), pg_temp.lun(1, 2028)), 'ok', 'las dos juntas');
select pg_temp.flush();
select is(pg_temp.asientos(41), '1110101 D 100.00 | 4110201 H 100.00', 'a la cuenta de su frecuencia');

select set_config('test.hoy', '2028-01-10', true); -- semana 3 de 2028
select is(pg_temp.pend('m'), '2028/3 debe 36', 'al año siguiente: 33 de 2027 desde su alta y 3 de 2028, ninguna anterior');
select is((select gestion || '/' || semana from app.frecuencias_atrasadas(pg_temp.org(), pg_temp.v('m'), '2028-01-10') order by gestion, semana limit 1),
  '2027/20', 'la más antigua es la de su alta');
select is(pg_temp.frec(42, 'm', 1800, variadic array(select pg_temp.lun(n) from generate_series(20, 52) n)
  || array(select pg_temp.lun(n, 2028) from generate_series(1, 3) n)), 'ok', 'paga hasta la actual: las semanas previas al alta no lo bloquean');
select pg_temp.flush();
select is(pg_temp.pend('m'), null, 'y sale de la lista');
select is((select (k -> 'nivelacion' ->> 'estado') || ' ' || (k -> 'nivelacion' ->> 'faltante') || ' ' || (k -> 'resumen' ->> 'sin_comprar')
  from public.kardex_vehiculo(pg_temp.v('m'), 2027) k), 'al_dia 0 0', 'kardex: quien entró en la semana 20 y pagó todo no «debe 19»');

-- alta posterior a la gestión, con dato del sistema anterior: el kardex y la lista la cuentan como la ventanilla
select pg_temp.adm();
insert into ids select 'p', public.registrar_vehiculo('P', 'radio_movil', null, '2007RAD', pg_temp.v('socio'), date '2028-01-03');
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('p'), 2027, 40, false, null);
select is((select (k -> 'resumen' ->> 'fuera') || ' ' || (k -> 'resumen' ->> 'cubiertas') || ' ' || (k -> 'resumen' ->> 'sin_comprar') || ' ' || (k -> 'nivelacion' ->> 'faltante')
  from public.kardex_vehiculo(pg_temp.v('p'), 2027) k), '0 40 12 12', 'kardex: las 40 del sistema anterior cubren las primeras y faltan 12');
select is((select x -> 'semanas' from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v('p')::text),
  to_jsonb(array(select generate_series(41, 52))), 'y la lista, las mismas');

-- ============================================================ los días sin gestión (25 al 31-dic-2028)
select set_config('test.hoy', '2028-12-27', true);
select is(pg_temp.pend('n'), '2028/52 debe 51', 'sin semana en curso, lo atrasado sigue en la lista');
select matches(pg_temp.frec(50, 'n', 50, pg_temp.lun(1, 2029)), 'debe la semana 2 de 2028', 'la 1 de 2029 no salta las atrasadas');
select is(pg_temp.frec(51, 'n', 2550, variadic array(select pg_temp.lun(n, 2028) from generate_series(2, 52) n)), 'ok', 'las atrasadas se cobran en esos días');
select pg_temp.flush();
select is(pg_temp.pend('n'), null, 'y queda al día');

select * from finish();
rollback;
