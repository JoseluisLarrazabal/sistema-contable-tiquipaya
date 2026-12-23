begin;
select plan(62);

-- EF-01, EF-02, EF-10 (docs/plan-estados-financieros.md). Todo ficticio. El «hoy» se fija: miércoles 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

-- ============================================================ fixture
-- Org A: la de las pruebas. Org B: un plan sin grupos y un asiento. Org C: sin plan ni asientos.
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('SEC', 'a0000000-0000-0000-0000-0000000000e1', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001'),
  ('CON-B', 'b0000000-0000-0000-0000-00000000000c', 'bbbbbbbb-0000-0000-0000-000000000001'),
  ('ADM-C', 'c0000000-0000-0000-0000-00000000000c', 'cccccccc-0000-0000-0000-000000000001'),
  ('nadie', 'a0000000-0000-0000-0000-0000000000ff', null);
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B'),
  ('cccccccc-0000-0000-0000-000000000001', 'Org C');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien where org is not null;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM-B');
select public.abrir_gestion(2027);
select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan viejo', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan nuevo', '2027-04-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'vb', 'Plan B', '2026-01-01', 'b0000000-0000-0000-0000-00000000000b');
-- Las dos versiones de A con las mismas cuentas. rubro nulo en 61102.
create temp table modelo (codigo text, nombre text, nat text, clase text, imp boolean, rubro text);
insert into modelo values
  ('1', 'ACTIVO', 'deudora', 'activo', false, null), ('11', 'Activo corriente', 'deudora', 'activo', false, null),
  ('111', 'Disponible', 'deudora', 'activo', false, null), ('11101', 'Caja moneda nacional', 'deudora', 'activo', true, 'Disponibilidades'),
  ('11102', 'Banco ficticio', 'deudora', 'activo', true, 'Disponibilidades'),
  ('11103', 'Caja de ventanilla', 'deudora', 'activo', true, 'Disponibilidades'),
  ('112', 'Cobros', 'deudora', 'activo', false, null), ('11201', 'Socios por cobrar', 'deudora', 'activo', true, 'Derechos de cobro'),
  ('11202', 'Previsión por incobrables', 'acreedora', 'activo', true, 'Derechos de cobro'),
  ('113', 'Almacén', 'deudora', 'activo', false, null), ('11301', 'Materiales', 'deudora', 'activo', true, 'Inventarios'),
  ('12', 'Activo no corriente', 'deudora', 'activo', false, null), ('123', 'Bienes', 'deudora', 'activo', false, null),
  ('12301', 'Muebles', 'deudora', 'activo', true, 'Bienes de uso'), ('12302', 'Depreciación muebles', 'acreedora', 'activo', true, 'Depreciación acumulada'),
  ('2', 'PASIVO', 'acreedora', 'pasivo', false, null), ('21', 'Pasivo corriente', 'acreedora', 'pasivo', false, null),
  ('211', 'Por pagar', 'acreedora', 'pasivo', false, null), ('21101', 'Proveedores varios', 'acreedora', 'pasivo', true, 'Proveedores'),
  ('22', 'Pasivo no corriente', 'acreedora', 'pasivo', false, null), ('221', 'Largo plazo', 'acreedora', 'pasivo', false, null),
  ('22101', 'Préstamo del banco', 'acreedora', 'pasivo', true, 'Préstamos'),
  ('3', 'PATRIMONIO', 'acreedora', 'patrimonio', false, null), ('31', 'Patrimonio institucional', 'acreedora', 'patrimonio', false, null),
  ('311', 'Capital', 'acreedora', 'patrimonio', false, null), ('31101', 'Capital del sindicato', 'acreedora', 'patrimonio', true, 'Capital'),
  ('32', 'Resultados acumulados', 'acreedora', 'patrimonio', false, null), ('321', 'Acumulados', 'acreedora', 'patrimonio', false, null),
  ('32101', 'Excedentes acumulados', 'acreedora', 'patrimonio', true, 'Acumulados'),
  ('4', 'INGRESOS', 'acreedora', 'ingreso', false, null), ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false, null),
  ('411', 'Transporte', 'acreedora', 'ingreso', false, null), ('41101', 'Hojas de ruta', 'acreedora', 'ingreso', true, 'Transporte'),
  ('41102', 'Devoluciones de hojas', 'deudora', 'ingreso', true, 'Contraingresos'),
  ('5', 'COSTOS', 'deudora', 'gasto', false, null), ('51', 'Costos', 'deudora', 'gasto', false, null),
  ('511', 'Costo de ventas', 'deudora', 'gasto', false, null), ('51101', 'Costo de materiales', 'deudora', 'gasto', true, 'Costo de ventas'),
  ('6', 'GASTOS', 'deudora', 'gasto', false, null), ('61', 'Gastos operativos', 'deudora', 'gasto', false, null),
  ('611', 'Administración', 'deudora', 'gasto', false, null), ('61101', 'Gastos de oficina', 'deudora', 'gasto', true, 'Gastos de administración'),
  ('61102', 'Gastos varios', 'deudora', 'gasto', true, null);
create function pg_temp.cuentas(p_org uuid, p_plan text) returns void language sql as $$
  insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, rubro_eeff)
  select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, m.imp, m.rubro
  from app.plan_cuentas p cross join modelo m where p.org_id = p_org and p.codigo = p_plan order by length(m.codigo), m.codigo $$;
select pg_temp.cuentas('aaaaaaaa-0000-0000-0000-000000000001', 'v0');
select pg_temp.cuentas('aaaaaaaa-0000-0000-0000-000000000001', 'v1');
-- B: cuentas imputables de nivel 2, sin grupo encima.
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp
from app.plan_cuentas p cross join (values ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja de la otra organización', 'deudora', 'activo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false), ('31', 'Capital de la otra', 'acreedora', 'patrimonio', true)) v (codigo, nombre, nat, clase, imp)
where p.codigo = 'vb';

-- Asiento de dos líneas; el plan solo en traspaso_plan.
create temp table ase (k text primary key, id uuid);
create function pg_temp.asi(p_k text, p_fecha date, p_tipo app.tipo_asiento, p_debe text, p_haber text, p_importe numeric) returns void language plpgsql as $$
begin
  insert into ase values (p_k, app.crear_asiento(p_fecha, p_tipo, p_k, jsonb_build_array(
    jsonb_build_object('cuenta', p_debe, 'debe', p_importe), jsonb_build_object('cuenta', p_haber, 'haber', p_importe))));
  perform pg_temp.flush();
end $$;
create function pg_temp.rev(p_k text, p_orig text, p_fecha date) returns void language plpgsql as $$
begin insert into ase values (p_k, app.revertir_asiento((select id from ase where k = p_orig), p_fecha, p_k)); perform pg_temp.flush(); end $$;

-- 2026 (sin cerrar): excedente 500.
select pg_temp.asi('ape', '2026-01-01', 'apertura', '11101', '31101', 1000);
select pg_temp.asi('ape2', '2026-01-01', 'apertura', '12301', '22101', 2000);
select pg_temp.asi('ape3', '2026-01-01', 'apertura', '12301', '31101', 3000);
select is(public.estados_financieros() ->> 'inicio_libro', '2026-01-01', 'con solo apertura, el libro empieza en ella');
select pg_temp.asi('i26', '2026-06-15', 'ingreso', '11101', '41101', 800);
select pg_temp.asi('g26', '2026-07-01', 'egreso', '61101', '11101', 300);
-- 2027 con el plan viejo.
select pg_temp.asi('i1', '2027-01-10', 'ingreso', '11101', '41101', 1000);
select pg_temp.asi('inv', '2027-02-01', 'ajuste', '11301', '21101', 500);
select pg_temp.asi('cos', '2027-02-02', 'ajuste', '51101', '11301', 200);
select pg_temp.asi('g1', '2027-02-03', 'egreso', '61101', '11101', 100);
select pg_temp.asi('g2', '2027-02-04', 'egreso', '61102', '11101', 50);
select pg_temp.asi('dev', '2027-02-05', 'egreso', '41102', '11101', 30);
select pg_temp.asi('dep', '2027-02-06', 'ajuste', '61101', '12302', 400);
select pg_temp.asi('pre', '2027-02-07', 'ajuste', '61101', '11202', 20);
select pg_temp.asi('cxc', '2027-03-01', 'ajuste', '11201', '41101', 300);
select pg_temp.asi('mal', '2027-03-05', 'egreso', '61101', '11101', 70);
select pg_temp.rev('mal-rev', 'mal', '2027-03-20');
select pg_temp.como('ADM-B');
select pg_temp.asi('b', '2027-03-01', 'ajuste', '11', '31', 777);

-- ============================================================ lectura
create function pg_temp.ef(p_corte date default null) returns jsonb language sql as $$ select public.estados_financieros(p_corte) $$;
-- Totales en una línea: activo, pasivo, patrimonio registrado, resultado de la gestión, anteriores, patrimonio, ingresos, costos, gastos, excedente.
create function pg_temp.t(r jsonb) returns text language sql as $$
  select concat_ws(' ', r #>> '{activo,total}', r #>> '{pasivo,total}', r #>> '{patrimonio,registrado}', r #>> '{patrimonio,resultado_gestion}',
    r #>> '{patrimonio,resultado_anterior}', r #>> '{patrimonio,total}', r #>> '{ingresos,total}', r #>> '{costos,total}', r #>> '{gastos,total}', r ->> 'excedente') $$;
create function pg_temp.grupo(r jsonb, p_sec text, p_nombre text) returns jsonb language sql as $$
  select g from jsonb_array_elements(r -> p_sec -> 'grupos') g where g ->> 'nombre' = p_nombre $$;
create function pg_temp.rubro(r jsonb, p_sec text, p_rubro text) returns jsonb language sql as $$
  select b from jsonb_array_elements(r -> p_sec -> 'grupos') g, jsonb_array_elements(g -> 'rubros') b where b ->> 'nombre' = p_rubro $$;
-- Saldo Debe - Haber de un código en Sumas y Saldos al mismo corte, juntando las dos versiones del plan.
create function pg_temp.sumas(p_corte date, p_codigo text) returns numeric language sql as $$
  select coalesce(sum((c ->> 'fin_deudor')::numeric - (c ->> 'fin_acreedor')::numeric), 0)
  from jsonb_array_elements(public.sumas_y_saldos((p_corte - 365), p_corte, null, 2) -> 'cuentas') c where c ->> 'codigo' = p_codigo $$;
create function pg_temp.igual_sumas(p_corte date) returns boolean language sql as $$
  select (r #>> '{activo,total}')::numeric = pg_temp.sumas(p_corte, '1')
     and (pg_temp.grupo(r, 'activo', 'Activo corriente') ->> 'total')::numeric = pg_temp.sumas(p_corte, '11')
     and (pg_temp.grupo(r, 'activo', 'Activo no corriente') ->> 'total')::numeric = pg_temp.sumas(p_corte, '12')
     and (r #>> '{pasivo,total}')::numeric = -pg_temp.sumas(p_corte, '2')
     and (r #>> '{patrimonio,registrado}')::numeric = -pg_temp.sumas(p_corte, '3')
     and (r #>> '{patrimonio,resultado_gestion}')::numeric + (r #>> '{patrimonio,resultado_anterior}')::numeric
         = -(pg_temp.sumas(p_corte, '4') + pg_temp.sumas(p_corte, '5') + pg_temp.sumas(p_corte, '6'))
  from pg_temp.ef(p_corte) r $$;

-- ============================================================ cuadre, signos y gestión anterior sin cerrar
select pg_temp.como('CON');
select is(pg_temp.t(pg_temp.ef('2027-03-31')), '7500.00 2500.00 4000.00 500.00 500.00 5000.00 1270.00 200.00 570.00 500.00',
  'gestión anterior sin cerrar: ingresos (con contraingreso), costos, gastos (con depreciación y previsión) y los dos renglones de resultado');
select is(pg_temp.ef('2027-03-31') ->> 'cuadra', 'true', 'activo = pasivo + patrimonio');
select is(pg_temp.ef('2027-03-31') ->> 'pasivo_patrimonio', '7500.00', 'pasivo + patrimonio');
select is((pg_temp.grupo(pg_temp.ef('2027-03-31'), 'activo', 'Activo corriente') ->> 'total') || ' '
       || (pg_temp.grupo(pg_temp.ef('2027-03-31'), 'activo', 'Activo no corriente') ->> 'total'), '2900.00 4600.00', 'CON: corriente y no corriente');
select ok(pg_temp.igual_sumas('2027-03-31'), 'los totales del balance son los de Sumas y Saldos al mismo corte');
select is((select string_agg((case when k in ('4') then -1 else 1 end * (
    select coalesce(sum((c ->> 'debe')::numeric - (c ->> 'haber')::numeric), 0) from jsonb_array_elements(public.sumas_y_saldos('2027-01-01', '2027-03-31', null, 1) -> 'cuentas') c
    where c ->> 'codigo' = k))::text, ' ' order by k) from unnest(array['4', '5', '6']) k), '1270.00 200.00 570.00', 'y los de resultados, el movimiento del año en Sumas y Saldos');
select is(pg_temp.t(pg_temp.ef('2026-12-31')), '6500.00 2000.00 4000.00 500.00 0.00 4500.00 800.00 0 300.00 500.00', 'corte del año pasado: solo su gestión');

-- ============================================================ anulación antes y después del corte
select is(pg_temp.t(pg_temp.ef('2027-03-10')), '7430.00 2500.00 4000.00 430.00 500.00 4930.00 1270.00 200.00 640.00 430.00', 'anulado después del corte: a esa fecha todavía cuenta');
select is(pg_temp.t(pg_temp.ef('2027-03-20')), '7500.00 2500.00 4000.00 500.00 500.00 5000.00 1270.00 200.00 570.00 500.00', 'con la reversión dentro del corte ya no');

-- ============================================================ detalle de ADM
select pg_temp.como('ADM');
create temp table a1 as select pg_temp.ef('2027-03-31') r;
select is((select pg_temp.rubro(r, 'activo', 'Derechos de cobro') ->> 'total' from a1), '280.00', 'la previsión resta dentro de su rubro');
select is((select c ->> 'total' from a1, jsonb_array_elements(pg_temp.rubro(r, 'activo', 'Derechos de cobro') -> 'cuentas') c where c ->> 'codigo' = '11202'), '-20.00', 'y sale en negativo');
select is((select pg_temp.rubro(r, 'activo', 'Depreciación acumulada') ->> 'total' from a1), '-400.00', 'la depreciación acumulada, igual');
select is((select pg_temp.rubro(r, 'ingresos', 'Contraingresos') ->> 'total' from a1), '-30.00', 'y el contraingreso');
select is((select pg_temp.rubro(r, 'gastos', 'Sin rubro') -> 'cuentas' -> 0 ->> 'codigo' from a1), '61102', 'cuenta sin rubro: sale en «Sin rubro»');
select is((select (r #>> '{avisos,sin_rubro}') || ' ' || (r #>> '{avisos,contrarios}') || ' ' || (r #>> '{avisos,rubros_en_dos_grupos}') from a1), '1 0 0',
  'avisos: una sin rubro; las cuentas que restan no son saldos contrarios');

-- ============================================================ con y sin asiento de cierre de la gestión anterior
select pg_temp.como('ADM');
select pg_temp.asi('c26a', '2026-12-31', 'cierre', '41101', '32101', 800);
select pg_temp.asi('c26b', '2026-12-31', 'cierre', '32101', '61101', 300);
select is(pg_temp.t(pg_temp.ef('2027-03-31')), '7500.00 2500.00 4500.00 500.00 0.00 5000.00 1270.00 200.00 570.00 500.00',
  'con la gestión anterior cerrada, su resultado pasa a las cuentas de patrimonio y los resultados del año no cambian');
select is(pg_temp.t(pg_temp.ef('2026-12-31')), '6500.00 2000.00 4500.00 0.00 0.00 4500.00 800.00 0 300.00 500.00',
  'al 31-dic cerrado el estado de resultados no da cero: no cuenta el cierre; el balance sí');
select is(pg_temp.ef('2026-12-31') ->> 'cuadra', 'true', 'y cuadra');
select pg_temp.rev('c26a-rev', 'c26a', '2026-12-31');
select pg_temp.rev('c26b-rev', 'c26b', '2026-12-31');
select is(pg_temp.t(pg_temp.ef('2027-03-31')), '7500.00 2500.00 4000.00 500.00 500.00 5000.00 1270.00 200.00 570.00 500.00', 'la reversión del cierre tampoco es resultado');

select is(pg_temp.ef('2027-03-31') ->> 'inicio_libro', '2026-06-15', 'y con movimientos, en el primero que no es de apertura');

-- ============================================================ cierre revertido en otro año: cuenta en la gestión del original
select pg_temp.asi('c26c', '2026-12-31', 'cierre', '41101', '32101', 800);
select pg_temp.asi('c26d', '2026-12-31', 'cierre', '32101', '61101', 300);
select pg_temp.rev('c26c-rev', 'c26c', '2027-02-10');
select pg_temp.rev('c26d-rev', 'c26d', '2027-02-10');
select is(pg_temp.t(pg_temp.ef('2027-03-31')), '7500.00 2500.00 4000.00 500.00 500.00 5000.00 1270.00 200.00 570.00 500.00',
  'cierre de 2026 revertido en 2027: los 500 vuelven a gestiones anteriores, no se suman a la gestión 2027');
select is((select (r ->> 'cerrada') || ' ' || (r #>> '{patrimonio,resultado_gestion}') from pg_temp.ef('2026-12-31') r), 'true 0.00',
  'al 31-dic-2026 la reversión aún no existía: la gestión figura cerrada');
select is((select (r ->> 'cerrada') || ' ' || (r #>> '{avisos,reversiones_anteriores}') from pg_temp.ef('2027-03-31') r), 'false 0',
  '2027 no tiene cierre, y revertir un cierre no es una anulación que avisar');

-- ============================================================ cambio de plan a mitad de año
select pg_temp.como('CON');
create temp table antes as select pg_temp.ef('2027-03-31') - 'corte' r;
select pg_temp.como('ADM');
-- Todo el saldo de cada cuenta del plan viejo pasa a la misma cuenta del nuevo.
select app.crear_asiento('2027-04-01', 'traspaso_plan', 'Traspaso al plan nuevo', (
  select jsonb_agg(jsonb_build_object('cuenta', t.codigo, 'plan', d.plan) || case when d.plan = 'v0' then jsonb_build_object(case when t.saldo > 0 then 'haber' else 'debe' end, abs(t.saldo))
                                                                                 else jsonb_build_object(case when t.saldo > 0 then 'debe' else 'haber' end, abs(t.saldo)) end)
  from (select c.codigo, sum(l.debe - l.haber) as saldo from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
        where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' group by c.codigo having sum(l.debe - l.haber) <> 0) t
  cross join (values ('v0'), ('v1')) d (plan)));
select pg_temp.flush();
select pg_temp.como('CON');
select is((select pg_temp.ef('2027-04-01') - 'corte'), (select r from antes), 'traspaso de plan: nada se duplica ni se pierde (y no es resultado)');
select pg_temp.como('ADM');
select pg_temp.asi('i2', '2027-05-05', 'ingreso', '11101', '41101', 200);
select pg_temp.asi('g3', '2027-05-06', 'egreso', '61101', '11101', 40);
select is(pg_temp.t(pg_temp.ef()), '7660.00 2500.00 4000.00 660.00 500.00 5160.00 1470.00 200.00 610.00 660.00', 'sin fecha, el corte es hoy, con movimientos de los dos planes');
select ok(pg_temp.igual_sumas('2027-06-16'), 'sigue igual a Sumas y Saldos');
create temp table a2 as select pg_temp.ef() r;
select is((select jsonb_array_length(r -> 'activo' -> 'grupos') from a2), 2, 'los grupos de las dos versiones se juntan');
select is((select (pg_temp.rubro(r, 'ingresos', 'Transporte') ->> 'total') || ' ' || jsonb_array_length(pg_temp.rubro(r, 'ingresos', 'Transporte') -> 'cuentas') from a2),
  '1500.00 2', 'ADM: el mismo rubro suma la cuenta vieja y la nueva');
select is((select string_agg(c ->> 'plan', ' ' order by o) from a2, jsonb_array_elements(pg_temp.rubro(r, 'activo', 'Disponibilidades') -> 'cuentas') with ordinality t (c, o)),
  'v1', 'en el balance la cuenta vieja quedó en cero y no sale');

-- ============================================================ con asiento de cierre de la gestión en curso
select pg_temp.asi('c1', '2027-06-16', 'cierre', '41101', '32101', 1500);
select pg_temp.asi('c2', '2027-06-16', 'cierre', '32101', '41102', 30);
select pg_temp.asi('c3', '2027-06-16', 'cierre', '32101', '51101', 200);
select pg_temp.asi('c4', '2027-06-16', 'cierre', '32101', '61101', 560);
select pg_temp.asi('c5', '2027-06-16', 'cierre', '32101', '61102', 50);
select is(pg_temp.t(pg_temp.ef()), '7660.00 2500.00 4660.00 0.00 500.00 5160.00 1470.00 200.00 610.00 660.00',
  'con cierre: los resultados no cambian, el resultado pasa a patrimonio y el balance cuadra');
select is(pg_temp.ef() ->> 'cerrada', 'true', 'la gestión en curso figura cerrada');

-- ============================================================ avisos: saldo contrario, rubro en dos grupos y operaciones sin asiento
select pg_temp.asi('neg', '2027-06-16', 'egreso', '61101', '11102', 10);
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, rubro_eeff)
select p.org_id, p.id, '12303', 'Fondo restringido', 'deudora', 'activo', true, 'Disponibilidades' from app.plan_cuentas p where p.codigo = 'v1';
select pg_temp.asi('res', '2027-06-16', 'ajuste', '12303', '31101', 100);
select public.configurar_serie('NV', 'Varios', 0);
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '11103');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'NV', null, false, true);
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'sin-regla', 'sentido', 'entrada', 'caja', 'ING',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 90))), true);
select pg_temp.flush();
create temp table a3 as select pg_temp.ef() r;
select is((select (r #>> '{avisos,sin_rubro}') || ' ' || (r #>> '{avisos,contrarios}') || ' ' || (r #>> '{avisos,rubros_en_dos_grupos}') || ' ' || (r #>> '{avisos,pendientes,cantidad}') from a3),
  '1 1 1 1', 'cuántas sin rubro, con saldo contrario, rubros en dos grupos y operaciones sin asiento');
select is((select r #>> '{avisos,rubros_repetidos}' from a3), '["Disponibilidades"]', 'ADM sabe qué rubro está repetido');
select is((select c ->> 'contrario' from a3, jsonb_array_elements(pg_temp.rubro(r, 'activo', 'Disponibilidades') -> 'cuentas') c where c ->> 'codigo' = '11102'), 'true',
  'y qué cuenta está al revés');

-- ============================================================ CON no recibe detalle
select pg_temp.como('CON');
create temp table k as select pg_temp.ef() r;
select is((select r #>> '{avisos,contrarios}' from k), '1', 'CON recibe los avisos, solo cuántos');
select ok((select r::text !~ '"(rubros|cuentas|codigo|rubros_repetidos|motivos)"' from k), 'CON: sin claves de rubros, cuentas, códigos ni motivos, en ningún nivel');
select ok((select not exists (select 1 from modelo m where m.imp and (r::text like '%"' || m.nombre || '"%' or r::text like '%' || m.codigo || '%'))
             and r::text !~ '(Disponibilidades|Sin rubro|Fondo restringido)' from k), 'ni el nombre ni el código de una cuenta, ni un rubro');
select is((select string_agg(key, ' ' order by key) from k, jsonb_each(r) where value ? 'grupos'), 'activo pasivo', 'CON: grupos solo en activo y pasivo (corriente y no corriente)');
select is((select r - 'activo' - 'pasivo' - 'patrimonio' - 'ingresos' - 'costos' - 'gastos' - 'avisos' from k),
          (select r - 'activo' - 'pasivo' - 'patrimonio' - 'ingresos' - 'costos' - 'gastos' - 'avisos' from a3), 'CON y ADM reciben las mismas cifras');

-- ============================================================ avisos de lo que la función no puede corregir
-- Antes de provocarlos: ni el cierre, ni el traspaso de plan completo, ni las anulaciones del mismo año avisan.
create temp table v0 as select pg_temp.ef() r;
select is((select concat_ws(' ', r #>> '{avisos,mezclan}', r #>> '{avisos,cambio_plan}', r #>> '{avisos,reversiones_anteriores}') from v0), '0 false 0',
  'cierre, traspaso completo y anulaciones del año: sin aviso');
select pg_temp.como('ADM');
-- Un cierre hecho a mano (vigente) y otro ya anulado.
select pg_temp.asi('mano', '2027-06-16', 'ajuste', '41101', '32101', 25);
select pg_temp.asi('mano2', '2027-06-16', 'ajuste', '41101', '32101', 15);
select pg_temp.rev('mano2-rev', 'mano2', '2027-06-16');
-- Un traspaso que lleva un resultado al balance.
select app.crear_asiento('2027-04-01', 'traspaso_plan', 'Cambio de clase', jsonb_build_array(
  jsonb_build_object('cuenta', '41101', 'plan', 'v0', 'debe', 10), jsonb_build_object('cuenta', '31101', 'plan', 'v1', 'haber', 10)));
select pg_temp.flush();
-- Anulación hoy de un gasto de 2026.
select pg_temp.rev('g26-rev', 'g26', '2027-06-16');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
select p.org_id, p.id, v.codigo, v.codigo, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, false
from app.plan_cuentas p cross join (values ('42', 'acreedora', 'ingreso'), ('421', 'acreedora', 'ingreso'), ('63', 'deudora', 'gasto'), ('631', 'deudora', 'gasto')) v (codigo, nat, clase)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v1' order by length(v.codigo);
-- Un rubro con el mismo nombre en un ingreso y un gasto, una cuenta de patrimonio al revés, y un ingreso con devolución este año pero saldo acumulado normal.
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, rubro_eeff)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, true, v.rubro
from app.plan_cuentas p join (values ('v1', '42101', 'Cambio ganado', 'acreedora', 'ingreso', 'Diferencias de cambio'),
  ('v1', '63101', 'Cambio perdido', 'deudora', 'gasto', 'Diferencias de cambio'), ('v1', '31102', 'Aportes ficticios', 'acreedora', 'patrimonio', 'Capital'),
  ('v0', '41103', 'Alquileres', 'acreedora', 'ingreso', 'Transporte')) v (plan, codigo, nombre, nat, clase, rubro) on v.plan = p.codigo
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.asi('dg', '2027-06-16', 'ingreso', '11101', '42101', 8);
select pg_temp.asi('dp', '2027-06-16', 'egreso', '63101', '11101', 3);
select pg_temp.asi('ap', '2027-06-16', 'ajuste', '31102', '11101', 5);
select pg_temp.asi('al26', '2026-08-01', 'ingreso', '11101', '41103', 100);
select pg_temp.asi('al27', '2027-03-02', 'egreso', '41103', '11101', 30);
create temp table v1 as select pg_temp.ef() r;
select is((select r #>> '{avisos,mezclan}' from v1), '1', 'asientos vigentes que pasan importes entre resultados y patrimonio: el anulado y su reversión no cuentan');
select is((select r #>> '{avisos,cambio_plan}' from v1), 'true', 'el traspaso movió importes entre resultados y balance');
select is((select r #>> '{avisos,reversiones_anteriores}' from v1), '1', 'una anulación de este año sobre un asiento del año anterior');
select is((select r #>> '{avisos,rubros_repetidos}' from v1), '["Disponibilidades"]', 'el mismo rubro en ingresos y en gastos no es un rubro repetido');
-- Al revés: 11102 en negativo, más las dos del plan viejo que dejan el cambio de clase (41101) y la anulación de 2026 (61101). Las mismas que marca
-- Sumas y Saldos, menos la de patrimonio (31102); la devolución del año sobre un ingreso con saldo normal (41103) no cuenta.
create temp table sy as select c ->> 'codigo' as codigo from jsonb_array_elements(public.sumas_y_saldos('2027-01-01', '2027-06-16', null, 5) -> 'cuentas') c
  where (c ->> 'imputable')::boolean and (c ->> 'contrario')::boolean;
select is((select string_agg(codigo, ' ' order by codigo) from sy), '11102 31102 41101 61101', 'Sumas y Saldos marca estas cuentas al revés');
select is((select r #>> '{avisos,contrarios}' from v1), '3', 'y el aviso cuenta las mismas, sin la de patrimonio');
select is((select r ->> 'cuadra' from v1), 'true', 'y sigue cuadrando');
select pg_temp.como('CON');
create temp table k1 as select pg_temp.ef() r;
select is((select r -> 'avisos' from k1), (select (r -> 'avisos') - 'rubros_repetidos' from v1), 'CON recibe los mismos avisos, sin nombres');
select ok((select r::text !~ '"(rubros|cuentas|codigo|rubros_repetidos|motivos)"'
             and r::text !~ '(Disponibilidades|Diferencias de cambio|Cambio ganado|Aportes ficticios|Alquileres|Hojas de ruta|41101|32101|31102|41103)' from k1),
  'CON: con todos los avisos, sigue sin rubros, cuentas ni códigos');

-- ============================================================ quién puede
select is((select string_agg(pg_temp.err('select public.estados_financieros()'), ' ') from (select pg_temp.como(x) from unnest(array['AUX']) x) s), '42501', 'AUX no entra');
select pg_temp.como('SEC');
select is(pg_temp.err('select public.estados_financieros()'), '42501', 'SEC no entra');
select pg_temp.como('VEN');
select is(pg_temp.err('select public.estados_financieros()'), '42501', 'VEN no entra');
select pg_temp.como('FIS');
select is(pg_temp.err('select public.estados_financieros()'), '42501', 'FIS no entra');
select pg_temp.como('nadie');
select is(pg_temp.err('select public.estados_financieros()'), '42501', 'alguien sin acceso no entra');
select ok(not has_function_privilege('anon', 'public.estados_financieros(date)', 'execute'), 'anon no la ejecuta');
select pg_temp.como('CON');
select is(pg_temp.err('select public.estados_financieros(''2027-06-17'')'), 'P0001', 'corte futuro rechazado');
select is(pg_temp.err('select public.estados_financieros(''-infinity'')'), 'P0001', 'corte infinito rechazado');

-- ============================================================ otra organización, déficit y base vacía
select pg_temp.como('ADM-B');
select is(pg_temp.t(pg_temp.ef()), '777.00 0 777.00 0 0 777.00 0 0 0 0', 'otra organización: solo lo suyo');
select pg_temp.como('CON-B');
select ok(pg_temp.ef()::text !~ '(Caja de la otra|Activo corriente|Capital de la otra)' and jsonb_array_length(pg_temp.ef() -> 'activo' -> 'grupos') = 1,
  'una cuenta imputable sin grupo encima no le da su nombre a CON, y nada de A');
select pg_temp.como('ADM-B');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
select p.org_id, p.id, v.codigo, v.codigo, 'deudora', 'gasto', v.imp from app.plan_cuentas p cross join (values ('5', false), ('51', true)) v (codigo, imp) where p.codigo = 'vb';
select pg_temp.asi('bg', '2027-03-02', 'egreso', '51', '11', 100);
select is((select concat_ws(' ', r ->> 'excedente', r #>> '{patrimonio,resultado_gestion}', r #>> '{patrimonio,total}', r ->> 'cuadra') from pg_temp.ef() r),
  '-100.00 -100.00 677.00 true', 'déficit: en negativo, resta del patrimonio y cuadra');
select pg_temp.como('ADM-C');
select is((select concat_ws(' ', r ->> 'vacio', r ->> 'cuadra', r ->> 'excedente', r #>> '{activo,grupos}', coalesce(r ->> 'inicio_libro', 'sin inicio'), r ->> 'cerrada') from pg_temp.ef() r),
  'true true 0 [] sin inicio false',
  'sin plan de cuentas ni asientos no falla');

select * from finish();
rollback;
