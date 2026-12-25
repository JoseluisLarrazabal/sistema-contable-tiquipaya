begin;
select plan(28);

-- REP-10 a REP-12: el ejemplo completo de la V3 del CEO (apertura 5.000 antes del periodo y cinco asientos del 4 al 6 de enero de 2027).
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-01-04', true);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'), ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'), ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$ select set_config('request.jwt.claims', format('{"sub":"%s-0000-0000-0000-%s","role":"authenticated"}', case p when 'b' then 'b0000000' else 'a0000000' end, '00000000000' || p), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$ begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
create function pg_temp.flush() returns void language plpgsql as $$ begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('b');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
select public.guardar_centro_costo('AJENO', 'Ajeno', '2026-01-01');
select pg_temp.como('a');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) = 7, v.codigo = '2140103', 'BOB', v.codigo <> '1110102'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo'), ('11', 'Activo corriente', 'deudora', 'activo'), ('111', 'Disponibilidades', 'deudora', 'activo'), ('11101', 'Caja', 'deudora', 'activo'),
  ('1110101', 'Caja sin uso', 'deudora', 'activo'), ('1110102', 'Caja cerrada', 'deudora', 'activo'), ('1110109', 'Caja de la auxiliar', 'deudora', 'activo'),
  ('112', 'Cuentas por cobrar', 'deudora', 'activo'), ('11201', 'Socios', 'deudora', 'activo'), ('1120101', 'Deuda uno', 'deudora', 'activo'), ('1120102', 'Deuda dos', 'deudora', 'activo'),
  ('2', 'Pasivo', 'acreedora', 'pasivo'), ('21', 'Pasivo corriente', 'acreedora', 'pasivo'), ('214', 'Otras cuentas por pagar', 'acreedora', 'pasivo'), ('21401', 'Garantías', 'acreedora', 'pasivo'),
  ('2140103', 'Garantías recibidas', 'acreedora', 'pasivo'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio'), ('31', 'Capital', 'acreedora', 'patrimonio'), ('311', 'Capital social', 'acreedora', 'patrimonio'), ('31101', 'Capital', 'acreedora', 'patrimonio'),
  ('3110101', 'Capital', 'acreedora', 'patrimonio'),
  ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Ingresos operativos', 'acreedora', 'ingreso'), ('411', 'Venta de hojas', 'acreedora', 'ingreso'), ('41101', 'Venta de hojas', 'acreedora', 'ingreso'),
  ('4110101', 'Venta de hojas', 'acreedora', 'ingreso'), ('412', 'Cuotas', 'acreedora', 'ingreso'), ('41201', 'Cuotas', 'acreedora', 'ingreso'), ('4120101', 'Cuota sindical', 'acreedora', 'ingreso'),
  ('5', 'Gastos', 'deudora', 'gasto'), ('51', 'Gastos', 'deudora', 'gasto'), ('511', 'Administración', 'deudora', 'gasto'), ('51101', 'Oficina', 'deudora', 'gasto'),
  ('5110101', 'Material de oficina', 'deudora', 'gasto')) v (codigo, nombre, nat, clase)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo(c, n, '2026-01-01') from (values ('ADM', 'Administración'), ('BCO', 'Bolsa Común'), ('PCA', 'Pro-Canastón'), ('PDE', 'Pro-Deporte'), ('PFE', 'Pro-Festividad'), ('FAS', 'FAS')) f (c, n);
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
insert into ids select 'luis', public.guardar_persona(null, 'S-002', 'Luis Rojas Ficticio', '7654321', 'natural');
create function pg_temp.l(p_cuenta text, p_debe numeric, p_haber numeric, p_fondo text default null, p_persona text default null) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('cuenta', p_cuenta, 'debe', p_debe, 'haber', p_haber, 'centro_costo', p_fondo, 'persona_id', pg_temp.v(p_persona))) $$;
-- Los asientos van directos, sin caja configurada: aquí importan los libros, no el cobro.
create function pg_temp.asi(p_fecha date, p_tipo app.tipo_asiento, p_glosa text, p_lineas jsonb[]) returns void language plpgsql as $$
begin perform app.crear_asiento(p_fecha, p_tipo, p_glosa, to_jsonb(p_lineas)); perform pg_temp.flush(); end $$;

select set_config('test.hoy', '2027-01-06', true);
select pg_temp.asi('2026-12-31', 'apertura', 'Apertura', array[pg_temp.l('1110109', 5000, 0), pg_temp.l('3110101', 0, 5000)]);
select pg_temp.asi('2027-01-04', 'ingreso', 'Venta de hoja de ruta', array[pg_temp.l('1110109', 90, 0), pg_temp.l('4110101', 0, 57, 'ADM'), pg_temp.l('4110101', 0, 18, 'PCA'),
  pg_temp.l('4110101', 0, 3, 'PDE'), pg_temp.l('4110101', 0, 6, 'PFE'), pg_temp.l('4110101', 0, 6, 'FAS')]);
select pg_temp.asi('2027-01-04', 'ingreso', 'Cuota sindical', array[pg_temp.l('1110109', 60, 0), pg_temp.l('4120101', 0, 60, 'ADM')]);
select pg_temp.asi('2027-01-04', 'ingreso', 'Garantía de alquiler', array[pg_temp.l('1110109', 1000, 0), pg_temp.l('2140103', 0, 1000, null, 'luis')]);
select pg_temp.asi('2027-01-05', 'egreso', 'Pago de material de oficina', array[pg_temp.l('5110101', 250, 0, 'ADM'), pg_temp.l('1110109', 0, 250)]);
select pg_temp.asi('2027-01-06', 'egreso', 'Devolución de garantía', array[pg_temp.l('2140103', 1000, 0, null, 'luis'), pg_temp.l('1110109', 0, 1000)]);

create function pg_temp.cta(p text) returns uuid language sql as $$ select id from app.cuenta where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
create function pg_temp.fon(p text) returns uuid language sql as $$ select id from app.centro_costo where codigo = p $$;
create function pg_temp.s(p_nivel int default 5, p_fondo uuid default null, p_todas boolean default false, p_desde date default '2027-01-04') returns jsonb language sql as $$
  select public.sumas_y_saldos(p_desde, '2027-01-06', p_fondo, p_nivel, p_todas) $$;
-- Las seis columnas de un código, o del total, en el orden del CEO.
create function pg_temp.seis(p jsonb) returns text language sql as $$
  select concat_ws(' ', (p ->> 'ant_deudor')::numeric(18, 2), (p ->> 'ant_acreedor')::numeric(18, 2), (p ->> 'debe')::numeric(18, 2), (p ->> 'haber')::numeric(18, 2), (p ->> 'fin_deudor')::numeric(18, 2), (p ->> 'fin_acreedor')::numeric(18, 2)) $$;
create function pg_temp.fila(p jsonb, p_codigo text) returns jsonb language sql as $$ select c from jsonb_array_elements(p -> 'cuentas') c where c ->> 'codigo' = p_codigo $$;
create function pg_temp.cods(p jsonb) returns text language sql as $$
  select coalesce((select string_agg(c ->> 'codigo', ',' order by o) from jsonb_array_elements(p -> 'cuentas') with ordinality t (c, o)), '') $$;
-- La suma de las filas de cada nivel, columna por columna.
create function pg_temp.por_nivel(p jsonb) returns setof text language sql as $$
  select pg_temp.seis(jsonb_build_object('ant_deudor', sum((c ->> 'ant_deudor')::numeric), 'ant_acreedor', sum((c ->> 'ant_acreedor')::numeric), 'debe', sum((c ->> 'debe')::numeric),
    'haber', sum((c ->> 'haber')::numeric), 'fin_deudor', sum((c ->> 'fin_deudor')::numeric), 'fin_acreedor', sum((c ->> 'fin_acreedor')::numeric)))
  from jsonb_array_elements(p -> 'cuentas') c group by (c ->> 'nivel') order by (c ->> 'nivel') $$;

select pg_temp.como('c');

-- ============================================================ Mayor
create temp table mc as select public.libro_mayor(pg_temp.cta('1110109'), '2027-01-04', '2027-01-06') r;
select is((select concat_ws(' ', r ->> 'saldo_anterior', r #>> '{total,debe}', r #>> '{total,haber}', r ->> 'saldo_final') from mc), '5000.00 1150.00 1250.00 4900.00',
  'Mayor de caja: 5.000 D de antes, 1.150 en el Debe, 1.250 en el Haber y 4.900 D');
select is((select string_agg(m ->> 'saldo', ' ' order by o) from mc, jsonb_array_elements(r -> 'movimientos') with ordinality t (m, o)), '5090.00 5150.00 6150.00 5900.00 4900.00', 'saldos corridos, sin la apertura entre los movimientos');
create temp table mg as select public.libro_mayor(pg_temp.cta('2140103'), '2027-01-04', '2027-01-06') r;
select is((select concat_ws(' ', r #>> '{total,debe}', r #>> '{total,haber}', r ->> 'saldo_final') from mg), '1000.00 1000.00 0.00', 'Garantías: 1.000 y 1.000, saldo cero');
select is((select count(*)::int from mg, jsonb_array_elements(r -> 'movimientos') m where m ->> 'fondo' is not null), 0, 'y sin fondo');

-- ============================================================ Sumas y Saldos
select is(pg_temp.seis(pg_temp.s(n) -> 'total'), '5000.00 5000.00 2400.00 2400.00 5150.00 5150.00', 'totales hasta el nivel ' || n) from generate_series(1, 5) n;
select is((select string_agg(distinct x, ' / ') from pg_temp.por_nivel(pg_temp.s()) x), '5000.00 5000.00 2400.00 2400.00 5150.00 5150.00', 'a cualquier nivel, las filas de ese nivel suman el total');
select is(pg_temp.seis(pg_temp.fila(pg_temp.s(), '1')), '5000.00 0.00 1150.00 1250.00 4900.00 0.00', 'Activo');
select is(pg_temp.cods(pg_temp.s()), '1,11,111,11101,1110109,2,21,214,21401,2140103,3,31,311,31101,3110101,4,41,411,41101,4110101,412,41201,4120101,5,51,511,51101,5110101',
  'solo lo que tiene saldo o movimiento, cada cuenta bajo su agrupador');

-- p_todas
select is(pg_temp.cods(pg_temp.s(5, null, true)), '1,11,111,11101,1110101,1110109,112,11201,1120101,1120102,2,21,214,21401,2140103,3,31,311,31101,3110101,4,41,411,41101,4110101,412,41201,4120101,5,51,511,51101,5110101',
  'con p_todas entran las activas sin movimiento; la inactiva no');
select is(pg_temp.cods(pg_temp.s(3, null, true)), '1,11,111,112,2,21,214,3,31,311,4,41,411,412,5,51,511', 'hasta el nivel pedido');
select is(pg_temp.seis(pg_temp.s(5, null, true) -> 'total'), '5000.00 5000.00 2400.00 2400.00 5150.00 5150.00', 'y los totales no cambian');

-- sin fondo: NULL no es Bolsa Común
create temp table sf as select pg_temp.s(5, '00000000-0000-0000-0000-000000000000') r;
select is((select pg_temp.seis(r -> 'total') from sf), '5000.00 5000.00 2150.00 2250.00 4900.00 5000.00', 'Sumas sin fondo: solo las líneas sin fondo, también en el saldo anterior');
select is((select r #>> '{fondo,nombre}' from sf), 'Sin fondo', 'y lo dice');
select is(jsonb_array_length(pg_temp.s(5, pg_temp.fon('BCO')) -> 'cuentas'), 0, 'Bolsa Común no tiene nada');
select is((select concat_ws(' ', r ->> 'saldo_anterior', r #>> '{total,debe}', r ->> 'saldo_final', r #>> '{fondo,nombre}') from (select public.libro_mayor(pg_temp.cta('1110109'), '2027-01-04', '2027-01-06', '00000000-0000-0000-0000-000000000000') r) x),
  '5000.00 1150.00 4900.00 Sin fondo', 'Mayor sin fondo de la caja: todo');
select is((select concat_ws(' ', r #>> '{total,debe}', r #>> '{total,haber}', jsonb_array_length(r -> 'movimientos')) from (select public.libro_mayor(pg_temp.cta('4120101'), '2027-01-04', '2027-01-06', '00000000-0000-0000-0000-000000000000', 100) r) x),
  '0 0 0', 'la cuota lleva fondo: sin fondo no hay nada');
select is((select concat_ws(' ', r #>> '{total,debe}', r #>> '{total,haber}', r #>> '{total,saldo_final}') from (select public.libro_subcuentas(pg_temp.cta('2140103'), '2027-01-04', '2027-01-06', '00000000-0000-0000-0000-000000000000') r) x),
  '1000.00 1000.00 0.00', 'Subcuentas sin fondo');
select is(pg_temp.err(format($$select pg_temp.s(5, '%s')$$, (select id from app.centro_costo where codigo = 'AJENO'))), 'P0002', 'un fondo de otra organización sigue sin existir');

-- apertura dentro y fuera del rango
select is(pg_temp.seis(pg_temp.s(5, null, false, '2026-12-31') -> 'total'), '0.00 0.00 7400.00 7400.00 5150.00 5150.00', 'con la apertura dentro del rango va una sola vez, como movimiento');
select is((select concat_ws(' ', r ->> 'saldo_anterior', r #>> '{total,debe}', r ->> 'saldo_final') from (select public.libro_mayor(pg_temp.cta('1110109'), '2026-12-31', '2027-01-06') r) x), '0 6150.00 4900.00', 'y en el Mayor igual');

-- ============================================================ Diario
create temp table di as select public.libro_diario('2027-01-04', '2027-01-06') r;
select is((select concat_ws(' ', r #>> '{total,asientos}', r #>> '{total,debe}', r #>> '{total,haber}', (select string_agg(a ->> 'numero', ',' order by o) from jsonb_array_elements(r -> 'asientos') with ordinality t (a, o))) from di),
  '5 2400.00 2400.00 1,2,3,4,5', 'Diario: cinco asientos, 2.400 y 2.400');
select is((select concat_ws(' ', r #>> '{total,asientos}', jsonb_array_length(r #> '{asientos,0,lineas}'), r #>> '{total,debe}') from (select public.libro_diario('2027-01-04', '2027-01-06', null, pg_temp.fon('PCA')) r) x),
  '1 6 90.00', 'por Pro-Canastón sale el asiento entero de la hoja');

-- ============================================================ 100 deudor y 40 acreedor no se compensan
select pg_temp.como('a');
select set_config('test.hoy', '2027-01-07', true);
select pg_temp.asi('2027-01-07', 'ajuste', 'Dos saldos', array[pg_temp.l('1120101', 100, 0), pg_temp.l('1120102', 0, 40), pg_temp.l('4120101', 0, 60)]);
select pg_temp.como('c');
create temp table mx as select public.sumas_y_saldos('2027-01-07', '2027-01-07') r;
select is((select pg_temp.seis(pg_temp.fila(r, '112')) from mx), '0.00 0.00 100.00 40.00 100.00 40.00', 'el agrupador muestra 100 deudor y 40 acreedor, no 60');
select is((select concat_ws(' ', pg_temp.fila(r, '112') ->> 'contrario', pg_temp.fila(r, '1120102') ->> 'contrario', r ->> 'descuadre') from mx), 'false true false', '«contrario» solo en la cuenta de movimiento');

select * from finish();
rollback;
