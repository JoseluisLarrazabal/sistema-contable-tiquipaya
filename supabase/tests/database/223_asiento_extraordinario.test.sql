begin;
select plan(50);

-- Asientos extraordinarios (CTO, 28-dic-2026; docs/plan-asiento-manual.md, última sección). Todo ficticio.
-- El asiento manual usa las cuentas reservadas: mueve el libro y nunca el detalle.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-06-01')::date $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.plan_cuentas (org_id, codigo, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, m.moneda
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'), ('11', 'Caja Bs', 'deudora', 'activo', false, 'BOB'),
  ('12', 'Caja de ahorro', 'deudora', 'activo', false, 'BOB'), ('13', 'Caja USD', 'deudora', 'activo', false, 'USD'),
  ('14', 'Banco Uno', 'deudora', 'activo', false, 'BOB'), ('15', 'Por cobrar Bs', 'deudora', 'activo', true, 'BOB'),
  ('16', 'Por cobrar USD', 'deudora', 'activo', true, 'USD'), ('17', 'Inventario panters', 'deudora', 'activo', false, 'BOB'),
  ('18', 'Caja sin dar de alta', 'deudora', 'activo', false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB'), ('21', 'Por pagar', 'acreedora', 'pasivo', true, 'BOB'),
  ('22', 'Ahorro de socios', 'acreedora', 'pasivo', true, 'BOB'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB'), ('31', 'Saldos de apertura', 'acreedora', 'patrimonio', false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'), ('41', 'Ingresos varios', 'acreedora', 'ingreso', false, 'BOB'),
  ('42', 'Ganancia de cambio', 'acreedora', 'ingreso', false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, 'BOB'), ('52', 'Costo de materiales', 'deudora', 'gasto', false, 'BOB'),
  ('53', 'Pérdida de cambio', 'deudora', 'gasto', false, 'BOB'), ('54', 'Gasto para el traspaso', 'deudora', 'gasto', false, 'BOB'))
  m (codigo, nombre, nat, clase, aux, moneda)
order by length(m.codigo), m.codigo;
update app.cuenta set rubro_eeff = 'Disponibilidades' where codigo = '18';

select public.guardar_tipo_cambio('2027-06-01', 7, 'BCB', 'comunicado de prueba');
select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'RC', 'TR', 'HR']) s;
select public.guardar_centro_costo('F1', 'Fondo uno', '2027-01-01');
select public.guardar_centro_costo('F2', 'Fondo dos', '2027-01-01');
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.marcar_cuenta_deuda('15', 'cobrar');
select public.marcar_cuenta_deuda('16', 'cobrar');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select public.guardar_regla('AHORRO', 'salida', null, '2027-01-01',
  '[{"lado":"debe","cuenta":"22","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.guardar_regla('DEUDAE', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01',
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');

create temp table ids (k text primary key, v uuid);
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(pg_temp.id('juan'), pg_temp.id('lin'), date '2027-01-01');
select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":35,"cuenta_inventario":"17","cuenta_venta":"41","cuenta_costo":"52"}');

-- ============================================================ detalle de partida
select public.registrar_ingreso('ing1', '{"concepto":"LIBRE","importe":500,"pagador":"X","glosa":"venta","fondo":null}');
select public.comprar_articulos('co1', '{"forma":"contado","respaldo":"F-1","lineas":[{"articulo":"PANTER","cantidad":10,"importe":200}]}');
select public.registrar_ahorro('dep1', jsonb_build_object('persona_id', pg_temp.id('juan'), 'importe', 100, 'moneda', 'BOB'));
insert into ids select 'd1', (public.crear_obligacion_efectivo('d1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '15', 'caja', 'ING', 'importe', 80,
  'persona_id', pg_temp.id('juan'), 'descripcion', 'préstamo', 'respaldo', 'vale')) ->> 'obligacion_id')::uuid;
select pg_temp.flush();
create function pg_temp.detalle() returns text language sql security definer as $$
  select concat_ws(' | ',
    (select count(*) || ':' || coalesce(sum(delta), 0) from app.caja_movimiento),
    (select count(*) || ':' || coalesce(sum(importe), 0) from app.obligacion_movimiento),
    (select count(*) || ':' || coalesce(sum(valor), 0) from app.inventario_movimiento),
    (select sum(cantidad) || ':' || sum(valor) from app.existencia)) $$;
create temp table antes as select pg_temp.detalle() as d;
create temp table r (j jsonb);
create function pg_temp.concilia() returns void language sql as $$ delete from r; insert into r select public.conciliacion() $$;
create function pg_temp.cta(p text) returns jsonb language sql as $$
  select c from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c where c ->> 'codigo' = p $$;
create function pg_temp.estados() returns text language sql as $$
  select coalesce(string_agg(format('%s:%s', c ->> 'codigo', c ->> 'estado'), ' ' order by c ->> 'codigo') filter (where c ->> 'estado' <> 'coincide'), '')
  from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c $$;
create function pg_temp.totales() returns text language sql as $$ select (j ->> 'diferencias') || '/' || (j ->> 'extraordinarias') from r $$;
create function pg_temp.falta_saldos() returns boolean language sql as $$
  select exists (select 1 from unnest(app.gestion_faltas('aaaaaaaa-0000-0000-0000-000000000001', 2027)) f where f like '%no coincide%') $$;
select pg_temp.concilia();
select is(pg_temp.totales(), '0/0', 'de partida todo coincide');

-- ============================================================ un asiento por grupo
create temp table am (k text primary key, id uuid);
grant all on am to authenticated;
create function pg_temp.l(p_cuenta text, p_debe numeric, p_haber numeric, p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('cuenta', p_cuenta, 'debe', p_debe, 'haber', p_haber)) || p_mas $$;
create function pg_temp.datos(p_glosa text, p_lineas jsonb) returns jsonb language sql as $$
  select jsonb_build_object('fecha', app.hoy('aaaaaaaa-0000-0000-0000-000000000001'), 'glosa', p_glosa, 'respaldo', 'Acta 7', 'lineas', p_lineas) $$;
create function pg_temp.reg(p_k text, p_lineas jsonb) returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_asiento_manual(p_k, pg_temp.datos('Extraordinario ' || p_k, p_lineas));
  set constraints all immediate; set constraints all deferred;
  insert into am values (p_k, (v ->> 'asiento_id')::uuid);
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.juan() returns jsonb language sql as $$ select jsonb_build_object('persona_id', pg_temp.id('juan')) $$;

select is(pg_temp.reg('caja', jsonb_build_array(pg_temp.l('11', 10, null), pg_temp.l('31', null, 10))), 'ok', 'caja');
select is(pg_temp.reg('banco', jsonb_build_array(pg_temp.l('14', 20, null), pg_temp.l('31', null, 20))), 'ok', 'banco');
select is(pg_temp.reg('cobrar', jsonb_build_array(pg_temp.l('15', 30, null, pg_temp.juan()), pg_temp.l('31', null, 30))), 'ok', 'deuda por cobrar, sin deuda');
select is(pg_temp.reg('pagar', jsonb_build_array(pg_temp.l('31', 40, null), pg_temp.l('21', null, 40, pg_temp.juan()))), 'ok', 'deuda por pagar, sin deuda');
select is(pg_temp.reg('inventario', jsonb_build_array(pg_temp.l('17', 50, null), pg_temp.l('31', null, 50))), 'ok', 'inventario');
select is(pg_temp.reg('ahorro', jsonb_build_array(pg_temp.l('22', 60, null, pg_temp.juan()), pg_temp.l('31', null, 60))), 'ok', 'ahorro');
select matches(pg_temp.reg('sinpersona', jsonb_build_array(pg_temp.l('15', 1, null), pg_temp.l('31', null, 1))), 'exige persona', 'la persona sigue siendo obligatoria');
select is(pg_temp.detalle(), (select d from antes), 'ni caja, ni deudas, ni existencias se movieron');
select matches(pg_temp.err($$select app.crear_asiento('2027-06-01', 'ajuste', 'sin manual', '[{"cuenta":"11","debe":1},{"cuenta":"31","haber":1}]')$$),
  'solo recibe líneas de una operación', 'un asiento que no es manual sigue sin tocar la caja');
select matches(pg_temp.err(format($$select app.crear_asiento('2027-06-01', 'ajuste', 'sin manual', '[{"cuenta":"15","debe":1,"persona_id":"%s"},{"cuenta":"31","haber":1}]')$$, pg_temp.id('juan'))),
  'indica la deuda', 'ni la de deudas sin deuda');
select matches(pg_temp.err($$select app.crear_asiento('2027-06-01', 'ajuste', 'sin manual', '[{"cuenta":"17","debe":1},{"cuenta":"31","haber":1}]')$$),
  'es de inventario', 'y el inventario sigue cuadrando contra las existencias');

-- ============================================================ lo que ofrece y cómo se marca
select is((select string_agg(x ->> 'codigo' || '=' || coalesce(x ->> 'reservada', '-'), ' ' order by x ->> 'codigo')
           from jsonb_array_elements(public.asiento_manual_opciones() -> 'cuentas') x where x ->> 'codigo' in ('11', '14', '15', '17', '18', '22', '31')),
  '11=caja 14=banco 15=deuda 17=inventario 18=caja 22=ahorro 31=-', 'ofrece todas y dice de qué grupo es cada reservada');
select ok((select bool_and((x ->> 'extraordinario')::boolean) from jsonb_array_elements(public.asientos_manuales('2027-06-01')) x), 'la lista los marca');
select is(public.asiento_ficha((select id from am where k = 'caja')) ->> 'extraordinario', 'true', 'y la ficha');

-- ============================================================ conciliación y cierre anual
select pg_temp.concilia();
select is(pg_temp.estados(), '11:extraordinario 14:extraordinario 15:extraordinario 17:extraordinario 21:extraordinario 22:extraordinario', 'cada diferencia se explica');
select is(pg_temp.totales(), '0/6', 'y no cuenta como cuenta que no coincide');
select is((select concat_ws(' / ', c ->> 'coincide', c ->> 'diferencia', c -> 'movimientos' -> 0 ->> 'causa', c -> 'movimientos' -> 0 ->> 'glosa', c -> 'movimientos' -> 0 ->> 'respaldo') from pg_temp.cta('17') c),
  'false / 50.00 / extraordinario / Extraordinario inventario / Acta 7', 'la fila sigue mostrando la diferencia real, con glosa y respaldo');
select pg_temp.dia('2027-12-31');
select ok(not pg_temp.falta_saldos(), 'el cierre anual no lo cuenta');
select pg_temp.dia('2027-06-01');
select is((select string_agg(concat_ws(':', d ->> 'nombre', d ->> 'extraordinario'), ', ' order by d ->> 'nombre')
           from jsonb_array_elements(public.resumen_dia() -> 'descuadres') d), 'Banco Uno:true, Caja Bs:true', 'el resumen dice de dónde viene');

-- Otra diferencia en la misma cuenta, que además compensa la extraordinaria: sigue contando.
reset role;
insert into am select 'otro', app.crear_asiento('2027-06-01', 'ajuste', 'sin detalle', format('[{"cuenta":"31","debe":60},{"cuenta":"22","haber":60,"persona_id":"%s"}]', pg_temp.id('juan'))::jsonb);
select pg_temp.flush();
select pg_temp.concilia();
select is((select concat_ws(' / ', c ->> 'diferencia', c ->> 'estado') from pg_temp.cta('22') c), '0.00 / no_coincide', 'dos diferencias que se compensan no se esconden');
select is(pg_temp.totales(), '1/5', 'la cuenta vuelve a contar');
select pg_temp.dia('2027-12-31');
select ok(pg_temp.falta_saldos(), 'y frena el cierre anual');
select pg_temp.dia('2027-06-01');
select app.revertir_asiento((select id from am where k = 'otro'), '2027-06-01', 'corrección');
select pg_temp.flush();

-- ============================================================ todo sigue operando
select pg_temp.como('CON');
select is(pg_temp.err($$select public.vender('v1', '{"lineas":[{"articulo":"PANTER","cantidad":2}],"total":70}')$$), 'ok', 'se vende material');
select is(pg_temp.err($$select public.comprar_articulos('co2', '{"forma":"contado","respaldo":"F-2","lineas":[{"articulo":"PANTER","cantidad":1,"importe":25}]}')$$), 'ok', 'y se compra');
select is(pg_temp.err(format($$select public.cobrar_pagar_obligacion('c1', '{"obligacion_id":"%s","caja":"ING","importe":30}')$$, pg_temp.id('d1'))), 'ok', 'se cobra la deuda');
select is(pg_temp.err(format($$select public.registrar_devolucion_ahorro('dev', '{"persona_id":"%s","importe":100,"moneda":"BOB","tipo":"anticipada","motivo":"venta_linea","carta":"Carta 1"}')$$, pg_temp.id('juan'))),
  'ok', 'se devuelve el ahorro completo: lo escrito a mano no es del socio');
select is(pg_temp.err($$select public.guardar_regla('AHORRO', 'entrada', null, '2027-06-02',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]')$$), 'ok', 'otra versión de la regla del ahorro se guarda');
select is(pg_temp.err($$select public.guardar_caja('NUE', 'Caja nueva', 'ingresos', 'BOB', '18')$$), 'ok', 'sin dar de alta todavía');
select is(pg_temp.reg('tarde', jsonb_build_array(pg_temp.l('18', 5, null), pg_temp.l('31', null, 5))), 'ok', 'ya dada de alta, un extraordinario');
select matches(pg_temp.err($$select public.guardar_caja('NUE', 'Caja nueva', 'ingresos', 'BOB', '11')$$), 'la cuenta 11 ya tiene líneas',
  'el extraordinario de su cuenta no la ata: lo que frena es la cuenta nueva, con operaciones');

-- Dólares: el saldo sin deuda no frena el ajuste por tipo de cambio.
select is(pg_temp.reg('usd', jsonb_build_array(pg_temp.l('16', 70, null, pg_temp.juan() || '{"importe_me":10,"tc":7}'), pg_temp.l('31', null, 70))), 'ok', 'deuda en dólares');
select pg_temp.como('ADM');
select public.guardar_cuentas_cambio('42', '53', 'F1');
select pg_temp.dia('2027-12-31');
select public.guardar_tipo_cambio('2027-12-31', 8, 'BCB', 'comunicado de prueba');
select is((select count(*)::int from app.cambio_calculo('aaaaaaaa-0000-0000-0000-000000000001', '2027-12-31', 8) where codigo = '16'), 0, 'el ajuste por tipo de cambio no lo toma');
select pg_temp.dia('2027-06-01');

-- ============================================================ lo que sigue sin aceptar esas cuentas
select public.guardar_cuenta_traspaso_fondo('54');
select public.marcar_cuenta_deuda('54', 'cobrar');
select matches(pg_temp.err($$select public.registrar_traspaso_fondo('t1', '{"desde":"F1","hacia":"F2","importe":5,"fecha":"2027-06-01","motivo":"prueba"}')$$),
  'no sirve para un traspaso entre fondos', 'el traspaso entre fondos conserva su bloqueo');
select matches(pg_temp.err($$select public.guardar_cuenta_traspaso_fondo('15')$$), '^P0001', 'ni se elige como su cuenta');
select matches(pg_temp.err($$select public.guardar_regla_simple('LIBRE', '11', false, false, null, '2027-06-01', false)$$), 'de una caja o de un banco', 'ni en la regla de un concepto: caja');
select matches(pg_temp.err($$select public.guardar_regla_simple('LIBRE', '15', false, false, null, '2027-06-01', false)$$), 'P0001', 'ni deuda');
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.registrar_asiento_manual('aux', pg_temp.datos('x', jsonb_build_array(pg_temp.l('11', 1, null), pg_temp.l('31', null, 1))))$$),
  '^42501', 'AUX sigue fuera');

-- ============================================================ cambio de plan
select pg_temp.como('ADM');
select public.otorgar_permiso_plan(id) from quien where rol = 'ADM';
select public.activar_plan((select id from app.plan_cuentas where codigo = 'v1'), '2027-07-01');
select pg_temp.dia('2027-07-02');
select is(pg_temp.err($$select public.traspasar_saldos_plan((select id from app.plan_cuentas where codigo = 'v1'))$$), 'ok', 'los saldos pasan al plan nuevo');
select pg_temp.concilia();
select is(pg_temp.totales(), '0/8', 'y siguen explicados, sin contar');

-- ============================================================ anular no deja diferencia
select is(pg_temp.err(format('select public.anular_asiento_manual(%L, %L)', id, 'cargado por error')), 'ok', 'anular ' || k)
from am where k <> 'otro';
select pg_temp.concilia();
select is(pg_temp.totales() || ' ' || pg_temp.estados(), '0/0 ', 'sin diferencias');
select is(public.resumen_dia() -> 'descuadres', '[]'::jsonb, 'ni descuadres en el resumen');

select * from finish();
rollback;
