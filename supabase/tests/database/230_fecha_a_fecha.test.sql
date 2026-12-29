begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- «De fecha a fecha» en caja_diaria, movimientos_caja y resumen_dia. El rango de la prueba cruza de mes y de año.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-12-30')::date $$;
-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, false, m.moneda
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', 'BOB'), ('11', 'Caja general', 'deudora', 'activo', 'BOB'), ('12', 'Caja de ahorro', 'deudora', 'activo', 'BOB'),
  ('13', 'Caja USD', 'deudora', 'activo', 'USD'), ('14', 'Banco Uno', 'deudora', 'activo', 'BOB'), ('15', 'Caja dos', 'deudora', 'activo', 'BOB'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', 'BOB'), ('31', 'Capital', 'acreedora', 'patrimonio', 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', 'BOB'), ('22', 'Ahorro de socios', 'acreedora', 'pasivo', 'BOB'), ('24', 'Provisiones', 'acreedora', 'pasivo', 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', 'BOB'), ('41', 'Ingresos varios', 'acreedora', 'ingreso', 'BOB'), ('42', 'Venta de hojas', 'acreedora', 'ingreso', 'BOB'),
  ('5', 'Costos', 'deudora', 'gasto', 'BOB'), ('51', 'Bonos', 'deudora', 'gasto', 'BOB'),
  ('6', 'Gastos', 'deudora', 'gasto', 'BOB'), ('61', 'Papelería', 'deudora', 'gasto', 'BOB')) m (codigo, nombre, nat, clase, moneda)
order by length(m.codigo), m.codigo;

select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'TR']) s;
select public.guardar_caja('ING', 'Caja general', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select public.guardar_concepto(c, n, 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}') from (values ('LIBRE', 'Ingreso libre'), ('HOJAS', 'Venta de hojas')) v (c, n);
select public.guardar_regla(c, 'entrada', null, '2027-01-01',
  format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total"}]', q)::jsonb) from (values ('LIBRE', '41'), ('HOJAS', '42')) v (c, q);
select public.guardar_concepto(c, n, 'egreso', 'EG', null, false, true, true, '{ADM,CON}') from (values ('BONO', 'Bono'), ('PAPEL', 'Papelería')) v (c, n);
select public.guardar_regla(c, 'salida', null, '2027-01-01',
  format('[{"lado":"debe","cuenta":"%s","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]', q)::jsonb) from (values ('BONO', '51'), ('PAPEL', '61')) v (c, q);
select public.guardar_concepto('TRAS', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('TRAS', 'salida', null, '2027-01-01',
  '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"}]');

create temp table ids (k text primary key, v uuid);
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'lin'), date '2027-01-01');

select pg_temp.como('CON');
create function pg_temp.cobra(p_clave text, p_concepto text, p_importe numeric, p_mas jsonb default '{}') returns uuid language sql as $$
  select (public.registrar_ingreso(p_clave, jsonb_build_object('concepto', p_concepto, 'importe', p_importe, 'fondo', null, 'pagador', 'Socios') || p_mas, true) ->> 'operacion_id')::uuid $$;
create function pg_temp.paga(p_clave text, p_concepto text, p_importe numeric) returns uuid language sql as $$
  select (public.registrar_egreso(p_clave, jsonb_build_object('caja', 'ING', 'concepto', p_concepto, 'importe', p_importe, 'fondo', null,
    'beneficiario', 'Proveedor ' || p_clave, 'glosa', 'Pago', 'respaldo', 'Recibo ' || p_clave)) ->> 'operacion_id')::uuid $$;
select pg_temp.como('ADM');
select public.abrir_gestion(2028);
select pg_temp.como('CON');
create function pg_temp.r(p_desde date, p_hasta date) returns jsonb language sql as $$ select public.resumen_dia(p_hasta, p_desde) $$;
create function pg_temp.filas(p_desde date, p_hasta date) returns text language sql as $$
  select string_agg(format('%s %s=%s', f ->> 'grupo', f ->> 'texto', (f ->> 'total')::numeric(18, 2)), '; ' order by n)
  from jsonb_array_elements(pg_temp.r(p_desde, p_hasta) -> 'monedas' -> 0 -> 'filas') with ordinality t (f, n) $$;
create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where codigo = p $$;
-- inicial|entradas|salidas|anulaciones_previas|final
create function pg_temp.c(p_desde date, p_hasta date, p_caja text default 'ING') returns text language sql as $$
  select concat_ws('|', saldo_inicial, entradas, salidas, anulaciones_previas, saldo_final) from public.caja_diaria(p_hasta, p_desde) where codigo = p_caja $$;
create function pg_temp.movs(p_desde date, p_hasta date) returns text language sql as $$
  select string_agg(format('%s %s%s', to_char(fecha, 'DD/MM'), coalesce(entrada, -salida),
           case when anulada then ' anulada' when es_anulacion then ' anula' else '' end), '; ' order by n)
  from public.movimientos_caja(pg_temp.caja('ING'), p_hasta, p_desde) with ordinality t (operacion_id, hora, recibo, concepto, placa, titular,
    contraparte, entrada, salida, usuario, anulada, es_anulacion, anula, fecha, n) $$;

-- ============================================================ movimientos
select pg_temp.cobra('v1', 'LIBRE', 1000);
select pg_temp.flush();

select pg_temp.dia('2027-12-31');
insert into ids select 'a', pg_temp.cobra('h1', 'HOJAS', 900);
insert into ids select 'b', pg_temp.cobra('h2', 'HOJAS', 80);
select public.registrar_ahorro('a1', jsonb_build_object('persona_id', (select v from ids where k = 'juan'), 'importe', 100, 'moneda', 'BOB'));
select pg_temp.paga('e1', 'BONO', 200);
select public.registrar_traspaso('t1', '{"origen":"ING","destino":"BN1","importe":500,"referencia":"Boleta 1","glosa":"Depósito"}', false);
select pg_temp.flush();

select pg_temp.dia('2028-01-02');
select public.anular_recibos(array[(select v from ids where k = 'a')], 'cheque sin fondos');
select pg_temp.cobra('h3', 'HOJAS', 30);
select pg_temp.flush();

select pg_temp.dia('2028-01-04');
select public.anular_recibos(array[(select v from ids where k = 'b')], 'mal cobrado');
select pg_temp.flush();

-- ============================================================ caja_diaria: límites del rango
select is(pg_temp.c('2027-12-30', '2028-01-03'), '0.00|1110.00|700.00|0.00|410.00', 'cobrado y anulado dentro del rango suma cero en entradas');
select is(pg_temp.c('2028-01-01', '2028-01-03'), '1280.00|30.00|0.00|-900.00|410.00', 'anular en el rango algo anterior va aparte');
select is(pg_temp.c('2027-12-31', '2027-12-31'), '1000.00|980.00|700.00|0.00|1280.00', 'una anulación posterior a «hasta» no cuenta');
select is(pg_temp.c('2027-12-31', '2028-01-04'), '1000.00|30.00|700.00|0.00|330.00', 'la que entra en el rango sí');

-- ============================================================ movimientos_caja
select is(pg_temp.movs('2027-12-30', '2028-01-03'), '30/12 1000.00; 31/12 -200.00; 31/12 900.00 anulada; 31/12 80.00; 31/12 -500.00; 02/01 30.00',
  'en orden de fecha (dentro del día, el de siempre); lo anulado en el rango sale marcado y su anulación no se repite; lo anulado después de «hasta» no sale marcado');
select is(pg_temp.movs('2028-01-01', '2028-01-03'), '02/01 -900.00 anula; 02/01 30.00', 'la anulación de algo anterior al rango se lista');
select is(pg_temp.movs('2027-12-31', '2028-01-04'), '31/12 -200.00; 31/12 900.00 anulada; 31/12 80.00 anulada; 31/12 -500.00; 02/01 30.00', 'rango que alcanza las dos anulaciones');

-- ============================================================ resumen_dia
select is(pg_temp.r('2027-12-31', '2028-01-03') ->> 'desde', '2027-12-31', 'dice desde cuándo');
select is(pg_temp.filas('2027-12-31', '2028-01-03'), 'cobros Venta de hojas=110.00; cobros Bono=-200.00; ahorro Ahorros recibidos=100.00; mueve Depósito al banco=-500.00',
  'lo anulado dentro del rango no sale');
select is(pg_temp.filas('2028-01-01', '2028-01-03'), 'cobros Venta de hojas=30.00; anulacion Anulaciones de días anteriores=-900.00', 'lo anterior anulado en el rango, aparte');
select is((pg_temp.r(d, h) ->> 'anuladas')::int, n, format('anuladas dentro de %s a %s', d, h))
from (values ('2027-12-31'::date, '2028-01-03'::date, 1), ('2028-01-01', '2028-01-03', 0), ('2027-12-31', '2028-01-04', 2), ('2027-12-31', '2027-12-31', 0)) v (d, h, n);
select is((pg_temp.r('2027-12-31', '2028-01-02') -> 'libros' ->> 'excedente_mes')::numeric, -870.00, 'el del mes empieza el 1 del mes de «hasta»');
select is((pg_temp.r('2027-12-31', '2028-01-02') -> 'libros' ->> 'excedente')::numeric, -90.00, 'el del rango, en «desde»: 980 - 200 + 30 - 900');
select is((pg_temp.r('2028-01-03', '2028-01-03') ->> 'movimiento') || (pg_temp.r('2028-01-03', '2028-01-03') ->> 'cierra'), 'falsefalse', 'un día vacío');
select is((pg_temp.r('2028-01-01', '2028-01-03') ->> 'movimiento') || (pg_temp.r('2028-01-01', '2028-01-03') ->> 'cierra'), 'truetrue', 'con un día con cobros dentro');

-- ============================================================ para todo rango, las tres cuadran entre sí y con la suma de sus días
create temp table dias as select d::date as d from unnest(array['2027-12-29', '2027-12-30', '2027-12-31', '2028-01-01', '2028-01-02', '2028-01-03', '2028-01-04']) d;
create temp table rangos as select a.d as desde, b.d as hasta from dias a join dias b on a.d <= b.d;

select is_empty($$
  select r.desde, r.hasta, c.codigo from rangos r
  cross join lateral public.caja_diaria(r.hasta, r.desde) c
  cross join lateral (select coalesce(sum(m.entrada) filter (where not m.anulada and not m.es_anulacion), 0) as e,
                             coalesce(sum(m.salida) filter (where not m.anulada and not m.es_anulacion), 0) as s,
                             coalesce(sum(coalesce(m.entrada, 0) - coalesce(m.salida, 0)) filter (where m.es_anulacion), 0) as p
                      from public.movimientos_caja(c.caja_id, r.hasta, r.desde) m) m
  where (c.entradas, c.salidas, c.anulaciones_previas) is distinct from (m.e, m.s, m.p)
    or c.saldo_final <> c.saldo_inicial + c.entradas - c.salidas + c.anulaciones_previas
    or c.saldo_inicial <> (select x.saldo_final from public.caja_diaria(r.desde - 1) x where x.caja_id = c.caja_id)
    or c.saldo_final <> (select x.saldo_final from public.caja_diaria(r.hasta) x where x.caja_id = c.caja_id)$$,
  'movimientos y caja diaria suman lo mismo; las puntas son las de los días');

select is_empty($$
  select r.desde, r.hasta from rangos r cross join lateral jsonb_array_elements(pg_temp.r(r.desde, r.hasta) -> 'monedas') x
  where (x -> 'inicial' ->> 'total')::numeric + coalesce((select sum((f ->> 'total')::numeric) from jsonb_array_elements(x -> 'filas') f), 0) <> (x -> 'final' ->> 'total')::numeric
    or (x -> 'final' ->> 'total')::numeric <> (select coalesce(sum(c.saldo_final), 0) from public.caja_diaria(r.hasta) c where c.tipo <> 'banco' and c.moneda = x ->> 'moneda')$$,
  'la tabla llega de la caja inicial a la final');

select is_empty($$
  select r.desde, r.hasta, k from rangos r
  cross join unnest(array['ingresos', 'costos', 'gastos', 'excedente', 'ingresos_sin_caja', 'gastos_sin_caja']) k
  where (pg_temp.r(r.desde, r.hasta) -> 'libros' ->> k)::numeric
    <> (select sum((pg_temp.r(d.d, d.d) -> 'libros' ->> k)::numeric) from dias d where d.d between r.desde and r.hasta)$$,
  'los libros del rango son la suma de sus días');

select is_empty($$
  select r.desde, r.hasta, k from rangos r cross join unnest(array['bancos', 'ahorro']) k
  where (pg_temp.r(r.desde, r.hasta) -> 'monedas' -> 0 ->> k)::numeric
    <> (select sum((pg_temp.r(d.d, d.d) -> 'monedas' -> 0 ->> k)::numeric) from dias d where d.d between r.desde and r.hasta)$$,
  'bancos y ahorro, igual');

-- ============================================================ un solo día, con o sin «desde», es lo mismo (y sin fecha es hoy)
select is_empty($$
  select d from dias where public.resumen_dia(d) <> public.resumen_dia(d, d)
    or exists (select * from public.caja_diaria(p_fecha => d) except select * from public.caja_diaria(d, d))
    or exists (select * from public.movimientos_caja(pg_temp.caja('ING'), d) except select * from public.movimientos_caja(pg_temp.caja('ING'), d, d))$$,
  'un día es el rango de ese día');
select is(public.resumen_dia(), public.resumen_dia('2028-01-04', '2028-01-04'), 'sin nada: hoy');
select is(public.resumen_dia(p_desde => '2028-01-02') ->> 'fecha', '2028-01-04', 'solo «desde»: hasta hoy');

-- ============================================================ operaciones sin asiento, por rango
set local session_replication_role = replica;
insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, txid)
select org_id, '2028-01-01', 'entrada', id, 'BOB', 1, 'MV', 901, pg_current_xact_id() from app.caja where codigo = 'ING';
set local session_replication_role = origin;
select is((pg_temp.r('2027-12-31', '2028-01-03') ->> 'sin_asiento')::int, 1, 'la del medio se cuenta');
select is((pg_temp.r('2028-01-02', '2028-01-03') ->> 'sin_asiento')::int, 0, 'la anterior al rango no');

-- ============================================================ con días ya cerrados dentro del rango
-- Cierre hasta el 02/01/2028; el 03/01 no tiene movimiento y el 04/01 sí.
set local session_replication_role = replica;
insert into app.precierre (id, org_id, fecha, clave, creado_por)
select '99999999-0000-0000-0000-000000000001', org_id, '2028-01-02', 'p230', (select id from quien where rol = 'CON') from app.caja where codigo = 'ING';
insert into app.precierre_fin (org_id, precierre_id, tipo, clave, creado_por)
select org_id, id, 'cierre', 'c230', creado_por from app.precierre where id = '99999999-0000-0000-0000-000000000001';
set local session_replication_role = origin;
select is((pg_temp.r('2028-01-01', '2028-01-03') ->> 'cerrado') || (pg_temp.r('2028-01-01', '2028-01-03') ->> 'cierra'), 'falsefalse',
  'todo lo que tenía movimiento está cerrado: no hay nada sin cerrar');
select is(pg_temp.r('2028-01-02', '2028-01-02') ->> 'cierra', 'true', 'un solo día: como siempre, aunque esté cerrado');
select is(pg_temp.r('2028-01-01', '2028-01-04') ->> 'cierra', 'false', 'después del cierre solo hay movimiento de hoy: todavía no toca cerrarlo');
select pg_temp.dia('2028-01-05');
select is((pg_temp.r('2028-01-01', '2028-01-05') ->> 'cerrado') || (pg_temp.r('2028-01-01', '2028-01-05') ->> 'cierra'), 'falsetrue', 'con un día abierto con movimiento');

-- Último cierre el 26, cobros el 27 y el 28, y hoy es 29: el rango que termina hoy tiene que avisar.
set local session_replication_role = replica;
insert into app.precierre (id, org_id, fecha, clave, creado_por)
select '99999999-0000-0000-0000-000000000002', org_id, '2028-01-26', 'p231', (select id from quien where rol = 'CON') from app.caja where codigo = 'ING';
insert into app.precierre_fin (org_id, precierre_id, tipo, clave, creado_por)
select org_id, id, 'cierre', 'c231', creado_por from app.precierre where id = '99999999-0000-0000-0000-000000000002';
set local session_replication_role = origin;
select pg_temp.dia('2028-01-27');
select pg_temp.cobra('x27', 'LIBRE', 10);
select pg_temp.dia('2028-01-28');
select pg_temp.cobra('x28', 'LIBRE', 10);
select pg_temp.flush();
select pg_temp.dia('2028-01-29');
select is((pg_temp.r('2028-01-25', '2028-01-29') ->> 'cerrado') || (pg_temp.r('2028-01-25', '2028-01-29') ->> 'cierra'), 'falsetrue', 'termina hoy y quedan días sin cerrar');
select is(pg_temp.r('2028-01-29', '2028-01-29') ->> 'cierra', 'false', 'hoy solo, sin movimiento');
select pg_temp.dia('2028-01-04');

-- ============================================================ fechas que no valen
select throws_ok(format('select %s', f), 'P0001', null, f)
from unnest(array[
  $$* from public.caja_diaria('2028-01-02', '2028-01-03')$$, $$* from public.caja_diaria('2028-01-02', '-infinity')$$,
  $$* from public.caja_diaria('2028-01-05', '2028-01-01')$$, $$* from public.caja_diaria(p_desde => '2028-01-05')$$,
  $$* from public.movimientos_caja(pg_temp.caja('ING'), '2028-01-02', '2028-01-03')$$, $$* from public.movimientos_caja(pg_temp.caja('ING'), '2028-01-02', 'infinity')$$,
  $$public.resumen_dia('2028-01-02', '2028-01-03')$$, $$public.resumen_dia('2028-01-02', '-infinity')$$, $$public.resumen_dia('2028-01-05', '2028-01-01')$$]) f;

-- ============================================================ quién puede
select is_empty($$select f from unnest(array['public.caja_diaria(date)', 'public.movimientos_caja(uuid, date)', 'public.resumen_dia(date)']) f
  where to_regprocedure(f) is not null$$, 'las firmas viejas ya no existen: no hay dos candidatas');
select is_empty($$select f from unnest(array['public.caja_diaria(date, date)', 'public.movimientos_caja(uuid, date, date)', 'public.resumen_dia(date, date)']) f
  where has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute')
    or not (select p.prosecdef and p.proconfig = '{"search_path=\"\""}' from pg_proc p where p.oid = f::regprocedure)$$,
  'sin sesión no; con sesión sí; security definer y search_path vacío');

grant execute on all functions in schema pg_temp to authenticated;
grant select on quien to authenticated;
set local role authenticated;
select pg_temp.como('VEN');
select lives_ok($$select * from public.movimientos_caja(pg_temp.caja('ING'), '2028-01-02', '2027-12-31')$$, 'Ventas mira las cajas en un rango');
select throws_ok($$select public.resumen_dia('2028-01-02', '2027-12-31')$$, '42501', null, 'pero no el resumen');
select pg_temp.como('AUX');
select throws_ok($$select * from public.movimientos_caja(pg_temp.caja('ING'), '2028-01-02', '2027-12-31')$$, '42501', null, 'AUX no ve la caja de otra persona');

select * from finish();
rollback;
