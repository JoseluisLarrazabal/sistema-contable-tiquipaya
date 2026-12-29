-- Deuda de hojas reconocida y autorización para seguir comprando (KAR-08, docs/plan-deuda-hojas.md).
-- Gestión 2026: del 29-dic-2025 al 27-dic-2026. Hoy es el 1-jun-2027 (semana 23 de 2027).
begin;
select plan(115);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-06-01', true);

-- Ya no se reconocen deudas de hojas (regla del CEO, 28-dic-2026). Las que queden se siguen conciliando: para probarlo, esta
-- transacción devuelve a la función pública lo que hacía (quedó en app, sin acceso para nadie).
create or replace function public.reconocer_deuda_hojas(p_clave text, p_vehiculo uuid, p_gestion integer, p_fecha date, p_importe_esperado numeric)
returns jsonb language sql security definer set search_path = '' as $$ select app.reconocer_deuda_hojas($1, $2, $3, $4, $5) $$;

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'), ('a0000000-0000-0000-0000-00000000000e', 'ven-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000f', 'fis-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol)
select 'aaaaaaaa-0000-0000-0000-000000000001', ('a0000000-0000-0000-0000-00000000000' || u)::uuid, r::app.rol
from (values ('a', 'ADM'), ('c', 'CON'), ('d', 'AUX'), ('e', 'VEN'), ('f', 'FIS')) x (u, r);
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('d') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2024, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2024-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Disponible y exigible', 'deudora', 'activo', false, false),
  ('111', 'Disponible', 'deudora', 'activo', false, false), ('11101', 'Cajas', 'deudora', 'activo', false, false),
  ('1110101', 'Caja ingresos Bs', 'deudora', 'activo', true, false), ('112', 'Exigible', 'deudora', 'activo', false, false),
  ('11201', 'Derechos de cobro', 'deudora', 'activo', false, false), ('1120103', 'Nivelaciones reconocidas', 'deudora', 'activo', true, true), ('1120104', 'Frecuencias reconocidas', 'deudora', 'activo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Nivelación', 'acreedora', 'ingreso', true, false),
  ('42', 'Frecuencias', 'acreedora', 'ingreso', true, false), ('5', 'Gastos', 'deudora', 'gasto', false, false),
  ('51', 'Condonaciones', 'deudora', 'gasto', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo(c, c, '2024-01-01') from unnest(array['ADM', 'FAS']) c;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR', 'RC']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '1110101');
select public.marcar_cuenta_deuda(c, 'cobrar') from unnest(array['1120103', '1120104']) c;
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON,AUX}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV'), ('FRSEM', 'FR'), ('FRANU', 'FR')) c (c, s);
select public.guardar_concepto('COBRO', 'Cobro de deudas', 'cobro_cxc', 'RC', null, true, true);
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL'), ('frecuencia_semanal', 'FRSEM'),
  ('frecuencia_anual', 'FRANU'), ('deuda_entrada', 'COBRO')) x (u, c);
select pg_temp.con();
select public.guardar_tarifa(c, f::date, p) from (values ('HOJA', '2024-01-01', 90), ('NIVEL', '2025-01-01', 80), ('NIVEL', '2026-12-28', 100),
  ('FRSEM', '2025-01-01', 40), ('FRSEM', '2026-12-28', 50), ('FRANU', '2025-01-01', 600), ('FRANU', '2026-12-28', 800)) t (c, f, p);
select pg_temp.adm();
select public.guardar_regla('HOJA', 'entrada', null, '2024-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla(c, 'entrada', null, '2024-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]')
from unnest(array['FRSEM', 'FRANU']) c;
-- La nivelación reparte por fondo: la deuda de 2026 (Bs 80) usa el reparto que regía en 2026, no el de hoy (Bs 100).
select pg_temp.con(); -- el reparto lo cambia Contabilidad
select public.guardar_regla('NIVEL', 'entrada', null, f::date, format(
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"ADM","importe":%s},{"fondo":"FAS","importe":%s}]}]', a, b)::jsonb)
from (values ('2025-01-01', 50, 30), ('2026-12-28', 70, 30)) r (f, a, b);
select pg_temp.adm();
select public.guardar_regla('COBRO', 'entrada', null, '2024-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');

insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Nora Vargas', '1234567', 'natural');
create function pg_temp.veh(p_k text, p_modalidad text, p_placa text, p_2026 int default null) returns void language plpgsql as $$
begin
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('juan'), date '2020-01-01');
  update app.vehiculo set created_at = '2024-01-15' where id = pg_temp.v(p_k);
  perform public.guardar_hojas_previas(pg_temp.v(p_k), g, 0, true, 'fixture') from generate_series(2024, 2025) g;
  if p_2026 is not null then
    perform public.guardar_hojas_previas(pg_temp.v(p_k), 2026, p_2026, false, null);
  end if;
end $$;
select pg_temp.con();
select pg_temp.veh(v.k, v.m, v.placa, v.p) from (values
  ('v1', 'hoja_ruta', '1001AAA', 30), ('v2', 'hoja_ruta', '1002AAA', 0), ('v3', 'hoja_ruta', '1003AAA', 40),
  ('v4', 'hoja_ruta', '1004AAA', 20), ('v5', 'hoja_ruta', '1005AAA', null), ('v6', 'hoja_ruta', '1006AAA', 52),
  ('v7', 'hoja_ruta', '1007AAA', 0), ('v8', 'hoja_ruta', '1008AAA', 0), ('rad', 'radio_movil', '2001RRR', 10),
  ('vol', 'volqueta', '3001VVV', 0)) v (k, m, placa, p);
-- Cargado después de terminar la gestión y sin previas: todavía no se sabe qué debe.
update app.vehiculo set created_at = '2027-02-01' where id = pg_temp.v('v5');
update app.vehiculo set baja_fecha = '2025-10-01' where id = pg_temp.v('v7');
update app.vehiculo set baja_fecha = '2026-07-01' where id = pg_temp.v('v8');
select pg_temp.flush();

create function pg_temp.falta(p_k text) returns text language sql as $$
  select concat_ws(' ', estado, faltante, nivelado) from app.faltante_hojas(pg_temp.org(), pg_temp.v(p_k), 2026) $$;
create function pg_temp.deuda(p_k text) returns app.obligacion language sql as $$
  select d from app.deuda_hojas h join app.obligacion d on d.id = h.obligacion_id where h.vehiculo_id = pg_temp.v(p_k) and h.anulado_at is null $$;
create function pg_temp.saldo(p_k text) returns numeric language sql as $$
  select s.bs from app.obligacion_saldo(pg_temp.org(), (pg_temp.deuda(p_k)).id) s $$;
-- Las líneas del último asiento creado: cuenta, fondo, debe y haber.
create function pg_temp.asiento(p_id uuid) returns text language sql as $$
  select string_agg(concat_ws(' ', c.codigo, f.codigo, case when l.debe > 0 then 'D ' || l.debe else 'H ' || l.haber end), ' | ' order by l.n)
  from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id left join app.centro_costo f on f.id = l.centro_costo_id where l.asiento_id = p_id $$;
create function pg_temp.asiento_op(p_op uuid) returns text language sql as $$
  select pg_temp.asiento(a.id) from app.asiento a where a.operacion_id = p_op $$;
create function pg_temp.haber(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.haber_anio(p_anio int) returns numeric language sql as $$
  select coalesce(sum(l.haber - l.debe), 0)::numeric(18,2) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.asiento a on a.id = l.asiento_id
  where c.codigo = '41' and extract(year from a.fecha) = p_anio $$;
create function pg_temp.reconocer(p_clave text, p_k text, p_importe numeric, p_fecha date default '2026-12-31') returns jsonb language sql as $$
  select public.reconocer_deuda_hojas(p_clave, pg_temp.v(p_k), 2026, p_fecha, p_importe) $$;
create function pg_temp.pagar(p_clave text, p_k text, p_importe numeric) returns jsonb language sql as $$
  select public.cobrar_pagar_obligacion(p_clave, jsonb_build_object('obligacion_id', (pg_temp.deuda(p_k)).id, 'caja', 'ING', 'importe', p_importe)) $$;
create function pg_temp.fila(p jsonb, p_k text) returns jsonb language sql as $$
  select f from jsonb_array_elements(p -> 'filas') f where f ->> 'vehiculo_id' = pg_temp.v(p_k)::text $$;

-- ============================================================ la lista propuesta
select pg_temp.con();
create temp table lista as select app.deudas_hojas_propuestas() r;
select is((select concat_ws(' ', r ->> 'gestion', r ->> 'fin', r ->> 'fecha_sugerida') from lista), '2026 2026-12-27 2026-12-31', 'la última gestión terminada, con el 31-dic sugerido');
select is((select concat_ws(' ', pg_temp.fila(r, 'v1') ->> 'estado', pg_temp.fila(r, 'v1') ->> 'cantidad', pg_temp.fila(r, 'v1') ->> 'importe') from lista),
  'proponer 22 1760.00', 'lo que falta según el mínimo, al precio de esa gestión');
select is((select concat_ws(' ', pg_temp.fila(r, 'rad') ->> 'importe', pg_temp.fila(r, 'vol') ->> 'importe', pg_temp.fila(r, 'vol') ->> 'cantidad') from lista),
  '1680.00 600.00 1', 'radiomóvil por semanas y volqueta por año');
select is((select concat_ws(' · ', pg_temp.fila(r, 'v5') ->> 'estado', pg_temp.fila(r, 'v5') ->> 'motivo') from lista),
  'no_se_puede · falta cargar cuántas hojas compró en 2026: lo carga la contadora', 'sin datos: se muestra y dice por qué');
select ok((select pg_temp.fila(r, 'v6') is null and pg_temp.fila(r, 'v7') is null and pg_temp.fila(r, 'v8') ->> 'estado' = 'proponer' from lista),
  'al día y dado de baja antes de la gestión no salen; el dado de baja a mitad de gestión sí');
select is((select (r ->> 'total')::numeric from lista), 1760 + 4160 + 640 + 2560 + 4160 + 1680 + 600.00, 'total de lo proponible');
select matches(pg_temp.err('select app.deudas_hojas_propuestas(2027)'), '^P0001: .*todavía no termina', 'gestión no terminada');
-- VAL-09: las semanas sin comprar no crean una deuda. Nace solo cuando Contabilidad la reconoce; si una función nueva crea deudas, tiene que entrar aquí a propósito.
select is((select count(*)::int from app.obligacion), 0, 'VAL-09: con hojas faltantes y la lista consultada, no hay ninguna deuda');
select is((select string_agg(p.proname, ' ' order by p.proname) from pg_proc p where p.pronamespace in ('app'::regnamespace, 'public'::regnamespace) and p.prosrc ~* 'insert\s+into\s+app\.obligacion\s*\('),
  'comprar_articulos crear_obligacion_efectivo crear_obligacion_sin_efectivo planilla_deuda reclasificar_obligacion reconocer_deuda_hojas registrar_apertura', 'VAL-09: solo estas funciones crean deudas, y todas las inicia una persona');
select pg_temp.como('e');
select lives_ok('select app.deudas_hojas_propuestas(2026)', 'VEN consulta la lista');
select matches(pg_temp.err($$select pg_temp.reconocer('x', 'v1', 1760)$$), '^42501', 'VEN no reconoce');
select matches(pg_temp.err($$select public.autorizar_compra_hojas(pg_temp.v('v4'), 'motivo largo')$$), '^42501', 'VEN no autoriza');
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.reconocer('x', 'v1', 1760)$$), '^42501', 'ADM no reconoce');
select matches(pg_temp.err($$select public.retirar_autorizacion_hojas(pg_temp.v('v4'), 'motivo largo')$$), '^42501', 'ADM no retira');
select pg_temp.aux();
select matches(pg_temp.err('select app.deudas_hojas_propuestas(2026)'), '^42501', 'AUX no consulta la lista');

-- ============================================================ fechas alrededor del cierre de la gestión (termina el 27-dic)
savepoint fechas;
select pg_temp.con();
select set_config('test.hoy', '2026-12-27', true);
select matches(pg_temp.err($$select pg_temp.reconocer('f1', 'v1', 1760, '2026-12-27')$$), '^P0001: .*todavía no termina', 'el 27-dic la gestión no terminó');
select set_config('test.hoy', '2026-12-28', true);
select lives_ok($$select pg_temp.reconocer('f1', 'v1', 1760, '2026-12-28')$$, 'el 28-dic ya se reconoce');
select set_config('test.hoy', '2027-01-02', true);
select matches(pg_temp.err($$select pg_temp.reconocer('f2', 'v2', 4160, '2027-01-02')$$), '^P0001: la fecha del asiento', 'el 2-ene no se fecha en el año nuevo');
select lives_ok($$select pg_temp.reconocer('f2', 'v2', 4160, '2026-12-31')$$, 'pero sí al 31-dic');
rollback to savepoint fechas;

-- ============================================================ reconocer
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.reconocer('x', 'v1', 1700)$$), '^P0001: el importe cambió', 'el importe visto tiene que ser el de hoy');
select matches(pg_temp.err($$select pg_temp.reconocer('x', 'v1', 1760, '2026-12-26')$$), '^P0001: la fecha del asiento', 'ni antes de terminar la gestión');
select matches(pg_temp.err($$select pg_temp.reconocer('x', 'v1', 1760, '2027-01-02')$$), '^P0001: la fecha del asiento', 'ni en otra gestión contable');
select matches(pg_temp.err($$select public.reconocer_deuda_hojas('x', pg_temp.v('v1'), 2027, '2027-05-31', 80)$$), '^P0001: .*todavía no termina', 'gestión en curso');
savepoint periodo;
select pg_temp.adm();
select public.cambiar_estado_periodo((select id from app.periodo where org_id = pg_temp.org() and '2026-12-31' between fecha_inicio and fecha_fin), 'en_revision');
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.reconocer('x', 'v1', 1760)$$), '^P0001: el periodo de la fecha', 'periodo cerrado o en revisión');
rollback to savepoint periodo;

select lives_ok($$select pg_temp.reconocer('r-v1', 'v1', 1760)$$, 'CON reconoce la deuda');
select pg_temp.flush();
select is((select concat_ws(' ', (d).cuenta_codigo, (d).importe, (d).fecha, (d).persona_id = pg_temp.v('juan')) from (select pg_temp.deuda('v1') d) x),
  '1120103 1760.00 2026-12-31 t', 'cuenta por cobrar a nombre del titular');
select is((select pg_temp.asiento(m.asiento_id) from app.obligacion_movimiento m where m.obligacion_id = (pg_temp.deuda('v1')).id),
  '1120103 D 1760.00 | 41 ADM H 1100.00 | 41 FAS H 660.00', 'Debe cuenta por cobrar / Haber ingreso repartido como la nivelación de 2026');
select is(pg_temp.falta('v1'), 'falta 22 0', 'reconocer no paga: la gestión sigue debiendo');
select is(pg_temp.reconocer('r-v1', 'v1', 1760) ->> 'codigo', (pg_temp.deuda('v1')).codigo, 'repetir con la misma clave devuelve la misma deuda');
select is((select count(*)::int from app.obligacion), 1, 'sin duplicar');
select matches(pg_temp.err($$select pg_temp.reconocer('r-v1', 'v1', 1761)$$), '^P0001: la clave r-v1 ya se usó', 'la clave con otros datos se rechaza');
select matches(pg_temp.err($$select pg_temp.reconocer('otra', 'v1', 1760)$$), '^P0001: .*ya tiene la deuda CXC', 'una sola deuda vigente por vehículo y gestión');
select matches(pg_temp.err($$select public.guardar_hojas_previas(pg_temp.v('v1'), 2026, 52, false, null)$$), '^P0001: .*ya tiene la deuda reconocida', 'las previas ya no se corrigen por debajo');
select lives_ok($$select pg_temp.reconocer('r-v2', 'v2', 4160), pg_temp.reconocer('r-v3', 'v3', 640), pg_temp.reconocer('r-rad', 'rad', 1680), pg_temp.reconocer('r-vol', 'vol', 600)$$,
  'las demás, incluida la volqueta');
select pg_temp.flush();
select is((select pg_temp.asiento(m.asiento_id) from app.obligacion_movimiento m where m.obligacion_id = (pg_temp.deuda('vol')).id),
  '1120104 D 600.00 | 42 H 600.00', 'la volqueta va a Frecuencias por cobrar');
select is((select pg_temp.fila(app.deudas_hojas_propuestas(2026), 'v1') ->> 'estado'), 'reconocida', 'la lista ya la marca reconocida');

-- ============================================================ con la deuda viva, la ventanilla no cobra esas semanas
select pg_temp.aux();
create temp table ingreso as select pg_temp.haber('41') h41, pg_temp.haber('42') h42;
select matches(public.cobro_vehiculo(pg_temp.v('v1')) -> 'nivelacion' ->> 'motivo', 'tiene la deuda CXC.* registrada \(quedan Bs 1760.00\): no se cobra aquí',
  'la ventanilla avisa antes de cobrar');
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(1), pg_temp.v('v1'), 2026, 1760)$$),
  '^P0001: la gestión 2026 tiene la deuda CXC.*hasta que Contabilidad la concilie', 'y la base lo rechaza');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(1)), 0, 'sin recibo');
select is(concat_ws(' ', pg_temp.saldo('v1'), pg_temp.falta('v1')), '1760.00 falta 22 0', 'la deuda queda como estaba');

-- ============================================================ pagos parciales en Cuentas
select pg_temp.con();
select lives_ok($$select pg_temp.pagar('p1', 'v2', 1000)$$, 'pago parcial en Cuentas');
select pg_temp.flush();
select pg_temp.aux();
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(2), pg_temp.v('v2'), 2026, 4160)$$), '^P0001: la gestión 2026 tiene la deuda CXC', 'la ventanilla no nivela esa gestión');
select matches(public.cobro_vehiculo(pg_temp.v('v2')) -> 'nivelacion' ->> 'motivo', 'quedan Bs 3160.00', 'y lo dice antes de cobrar, con el saldo');
select is((select concat_ws(' · ', n -> 'pendientes' -> 0 ->> 'total', n ->> 'total_pendiente', (n -> 'pendientes' -> 0 ? 'motivo')::text)
  from (select public.cobro_vehiculo(pg_temp.v('v2')) -> 'nivelacion' as n) x), '3160.00 · 3160.00 · true', 'las pendientes muestran el saldo, no la tarifa completa');
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.pagar('p2', 'v2', 3161)$$), '^P0001: el importe supera el saldo', 'no se paga de más');
select lives_ok($$select pg_temp.pagar('p3', 'v2', 3160)$$, 'el saldo');
select pg_temp.flush();
select is(concat_ws(' ', pg_temp.saldo('v2'), pg_temp.falta('v2')), '0.00 al_dia 0 52', 'saldo cero: la gestión cuenta como nivelada');
select is((select concat_ws(' ', e ->> 'estado', e ->> 'faltante') from jsonb_array_elements(public.elegibilidad_canaston(2026) -> 'vehiculos') e where e ->> 'vehiculo_id' = pg_temp.v('v2')::text),
  'no_elegible 52', 'para el Canastón cuenta la fecha del pago, como la nivelación tardía');
select pg_temp.adm();
select public.anular_recibos(array[(select m.operacion_id from app.obligacion_movimiento m where m.clave = 'pago:p3')], 'anulado');
select pg_temp.flush();
select is(pg_temp.falta('v2'), 'falta 52 0', 'anular el pago la vuelve a pendiente');

-- ============================================================ saldada sin dinero (rendición; las condonaciones de antes del 28-dic se leen igual) y anulación
select pg_temp.con();
select matches(pg_temp.err($$select public.rendir_condonar_obligacion('c0', jsonb_build_object('obligacion_id', (pg_temp.deuda('v3')).id, 'clase', 'rendicion',
  'lineas', jsonb_build_array(jsonb_build_object('cuenta', '51', 'fondo', 'ADM', 'importe', 640, 'comprobante', 'Acta 1'))))$$), 'no se rinde', 'una deuda de hojas no se rinde: se cobra');
-- Las rendiciones de hojas de antes de esa regla se siguen leyendo y anulando igual.
reset role;
create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as 'select true';
select pg_temp.con();
select lives_ok($$select public.rendir_condonar_obligacion('c1', jsonb_build_object('obligacion_id', (pg_temp.deuda('v3')).id, 'clase', 'rendicion',
  'lineas', jsonb_build_array(jsonb_build_object('cuenta', '51', 'fondo', 'ADM', 'importe', 640, 'comprobante', 'Acta 1'))))$$, 'rendición');
select pg_temp.flush();
select is(pg_temp.falta('v3'), 'al_dia 0 8', 'saldada sin dinero también cuenta como nivelada');
create temp table anual as select pg_temp.haber_anio(2026) h26, pg_temp.haber_anio(2027) h27;
select lives_ok($$select public.anular_asiento_obligacion((select m.asiento_id from app.obligacion_movimiento m where m.clave = 'rend:c1'), 'rendida por error')$$, 'anular la rendición');
select lives_ok($$select public.anular_asiento_obligacion((select m.asiento_id from app.obligacion_movimiento m where m.clave = 'hojas:r-v3'), 'mal calculada')$$, 'y después el asiento de la deuda');
select pg_temp.flush();
select is(concat_ws(' ', pg_temp.falta('v3'), (select count(*) from app.deuda_hojas where vehiculo_id = pg_temp.v('v3') and anulado_at is not null)),
  'falta 8 0 1', 'la gestión queda libre');
select matches(pg_temp.err($$select pg_temp.reconocer('r-v3x', 'v3', 640, '2026-12-31')$$), '^P0001: .*se anuló el 01/06/2027: la nueva se fecha desde ese día',
  'con la fecha del año anterior el ingreso se contaría dos veces');
select is((select concat_ws(' ', f ->> 'corrige', f ->> 'desde', f ->> 'hasta') from (select pg_temp.fila(app.deudas_hojas_propuestas(2026), 'v3') f) x),
  '2027-06-01 2027-06-01 2027-06-01', 'la lista trae el rango de la corrección');
select lives_ok($$select pg_temp.reconocer('r-v3b', 'v3', 640, '2027-06-01')$$, 'y se puede reconocer otra vez');
select pg_temp.flush();
select is((select concat_ws(' ', pg_temp.haber_anio(2026) - h26, pg_temp.haber_anio(2027) - h27) from anual), '0.00 0.00', 'el ingreso de cada año queda como estaba');
select is((select pg_temp.fila(app.deudas_hojas_propuestas(2026), 'v3') ->> 'corrige'), '2027-06-01', 'registrada de nuevo, sigue marcada como corrección');

-- ============================================================ la frecuencia atrasada con deuda viva tampoco se cobra en ventanilla
select pg_temp.aux();
select matches(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(3), pg_temp.v('rad'), array[app.lunes_de(pg_temp.org(), 2026, 11)], 40)$$),
  '^P0001: .*tiene la deuda CXC', 'el radiomóvil con deuda no paga sus semanas en ventanilla');

-- ============================================================ autorización para seguir comprando
select pg_temp.aux();
create function pg_temp.hoja(p_n int, p_k text) returns text language sql as $$
  select pg_temp.err(format($q$select public.cobrar_hojas(pg_temp.k(%s), pg_temp.v(%L), array['2027-05-31']::date[], null, 90)$q$, p_n, p_k)) $$;
select matches(pg_temp.hoja(4, 'v4'), '^P0001: al vehículo .* le faltan', 'sin autorización no compra');
select pg_temp.con();
select matches(pg_temp.err($$select public.autorizar_compra_hojas(pg_temp.v('v4'), '  ')$$), '^P0001', 'el motivo es obligatorio');
select lives_ok($$select public.autorizar_compra_hojas(pg_temp.v('v4'), 'acuerdo de pago en asamblea')$$, 'CON autoriza');
select matches(pg_temp.err($$select public.autorizar_compra_hojas(pg_temp.v('v4'), 'otra vez, igual')$$), '^P0001: .*ya tiene una autorización', 'una vigente por vehículo');
select pg_temp.aux();
select is((select concat_ws(' · ', r -> 'nivelacion' ->> 'bloquea', r -> 'nivelacion' ->> 'faltante', r -> 'autorizacion' ->> 'motivo') from public.cobro_vehiculo(pg_temp.v('v4')) r),
  'false · 32 · acuerdo de pago en asamblea', 'no bloquea, pero lo que debe sigue igual');
select pg_temp.con();
select public.retirar_autorizacion_hojas(pg_temp.v('v4'), 'no cumplió el acuerdo');
select matches(pg_temp.hoja(5, 'v4'), '^P0001: al vehículo .* le faltan', 'retirada, vuelve a bloquear');
select matches(pg_temp.err($$select public.retirar_autorizacion_hojas(pg_temp.v('v4'), 'otra vez, igual')$$), '^P0001: .*no tiene una autorización', 'no hay qué retirar');
select public.autorizar_compra_hojas(pg_temp.v('v4'), 'nuevo acuerdo'), public.autorizar_compra_hojas(pg_temp.v('vol'), 'nuevo acuerdo');
select pg_temp.aux();
select is(pg_temp.hoja(6, 'v4'), 'ok', 'autorizado compra la hoja');
select is(pg_temp.falta('v4'), 'falta 32 0', 'sin cambiar lo que debe de 2026');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(7), pg_temp.v('vol'), 2027, 800)$$, 'la volqueta autorizada paga el año en curso');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(8), pg_temp.v('vol'), 2026, 600)$$), '^P0001: la gestión 2026 tiene la deuda CXC',
  'la de 2026, que es deuda reconocida, no se cobra en ventanilla ni con autorización');

-- ============================================================ los libros siguen cuadrando
select pg_temp.con();
select is((public.sumas_y_saldos('2026-01-01', '2026-12-31') ->> 'descuadre') || (public.sumas_y_saldos('2027-01-01', '2027-06-01') ->> 'descuadre'),
  'falsefalse', 'Sumas y Saldos cuadra');
select is((public.conciliacion() ->> 'diferencias')::int, 0, 'la conciliación de auxiliares no tiene diferencias');
select is(pg_temp.haber('41') + pg_temp.haber('42'), (select h41 + h42 from ingreso) - 640 + 640 + 90 + 800.00,
  'el ingreso de las deudas se contó una sola vez (solo se suman las ventas nuevas)');

-- ============================================================ cambio de titular: deuda y autorización
select pg_temp.con();
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Flores', '7654321', 'natural');
select pg_temp.veh(x.k, 'hoja_ruta', x.placa, x.p) from (values ('t1', '4001TTT', 30), ('t2', '4002TTT', 30), ('t3', '4003TTT', 30),
  ('t4', '4004TTT', 30), ('t6', '4006TTT', 30), ('t5', '4005TTT', 30), ('t7', '4007TTT', 30), ('t10', '4010TTT', 30), ('t11', '4011TTT', 30), ('t8', '4008TTT', 40), ('t9', '4009TTT', 40)) x (k, placa, p);
select pg_temp.flush();
select pg_temp.reconocer('r-t1', 't1', 1760, '2026-12-31');
select public.autorizar_compra_hojas(pg_temp.v('t2'), 'acuerdo con el titular');
select public.transferir_vehiculo(pg_temp.v(k), pg_temp.v('ana'), null, 'venta') from unnest(array['t1', 't2']) k;
select pg_temp.aux();
select matches(pg_temp.err($$select public.nivelar_hojas(pg_temp.k(20), pg_temp.v('t1'), 2026, 1760)$$), '^P0001: la gestión 2026 tiene la deuda CXC',
  'la deuda del titular anterior tampoco se cobra en ventanilla');
select is((select concat_ws(' · ', r -> 'nivelacion' ->> 'bloquea', (r ? 'autorizacion')::text) from public.cobro_vehiculo(pg_temp.v('t2')) r),
  'true · false', 'la autorización era del titular anterior: ya no cuenta');
select matches(pg_temp.hoja(21, 't2'), '^P0001: al vehículo .* le faltan', 'el nuevo titular no compra con ella');
select pg_temp.con();
select lives_ok($$select public.autorizar_compra_hojas(pg_temp.v('t2'), 'acuerdo con la nueva titular')$$, 'y puede pedir la suya');
select is((select string_agg(concat_ws(' ', persona_id = pg_temp.v('ana'), coalesce(anulado_motivo, 'vigente')), ' | ' order by anulado_at nulls last)
  from app.autorizacion_hojas where vehiculo_id = pg_temp.v('t2')), 'f terminó la titularidad: cambio de titular o baja | t vigente', 'la vieja quedó cerrada con el cambio');
-- No revive si el vehículo vuelve al mismo titular, ni tras una baja, ni al corregir el titular.
select public.autorizar_compra_hojas(pg_temp.v(k), 'acuerdo de pago') from unnest(array['t5', 't7', 't10']) k;
select public.transferir_vehiculo(pg_temp.v('t5'), pg_temp.v('ana'), '2027-05-01', 'venta'), public.transferir_vehiculo(pg_temp.v('t5'), pg_temp.v('juan'), '2027-05-20', 'se deshizo la venta');
select public.dar_baja_vehiculo(pg_temp.v('t7'), '2027-05-01', 'baja');
select public.reactivar_vehiculo(pg_temp.v('t7'), '4007TTT', pg_temp.v('juan'), '2027-05-20', 'vuelve');
select public.corregir_titular(pg_temp.v('t10'), pg_temp.v('ana'), null, 'estaba mal'), public.corregir_titular(pg_temp.v('t10'), pg_temp.v('juan'), null, 'estaba bien');
select is((select count(*)::int from app.autorizacion_hojas where vehiculo_id in (pg_temp.v('t5'), pg_temp.v('t7'), pg_temp.v('t10')) and anulado_at is null), 0,
  'terminada la titularidad, la autorización no revive');
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(28), pg_temp.v('t5'), array['2027-05-31']::date[], null, 90)$$), '^P0001: al vehículo .* le faltan',
  'aunque vuelva al mismo titular, no compra debiendo');

-- ============================================================ retirar después de comprar, y anular
select public.autorizar_compra_hojas(pg_temp.v(k), 'acuerdo de pago') from unnest(array['t3', 't4']) k;
select pg_temp.aux();
select is(concat_ws(' ', pg_temp.hoja(22, 't3'), pg_temp.hoja(23, 't4')), 'ok ok', 'autorizados compran');
select lives_ok($$select public.nivelar_hojas(pg_temp.k(24), pg_temp.v('t4'), 2026, 1760)$$, 'y uno además nivela 2026');
-- t6 nivela y compra sin autorización; la que recibe después no vale para anular lo anterior.
select public.nivelar_hojas(pg_temp.k(25), pg_temp.v('t6'), 2026, 1760);
select is(pg_temp.hoja(26, 't6'), 'ok', 'al día, compra');
select pg_temp.con();
select public.autorizar_compra_hojas(pg_temp.v('t6'), 'dada después de comprar');
-- t11 la tuvo, se la retiraron, y recién entonces niveló y compró.
select public.autorizar_compra_hojas(pg_temp.v('t11'), 'acuerdo de pago');
select public.retirar_autorizacion_hojas(pg_temp.v('t11'), 'no cumplió');
select public.nivelar_hojas(pg_temp.k(32), pg_temp.v('t11'), 2026, 1760);
select is(pg_temp.hoja(33, 't11'), 'ok', 'retirada y al día, compra');
select public.retirar_autorizacion_hojas(pg_temp.v(k), 'no cumplió') from unnest(array['t3', 't4', 't6']) k;
alter table app.autorizacion_hojas disable trigger inmutable;
update app.autorizacion_hojas set created_at = created_at + interval '1 day' where vehiculo_id = pg_temp.v('t6');
update app.autorizacion_hojas set created_at = created_at - interval '2 days', anulado_at = anulado_at - interval '1 day' where vehiculo_id = pg_temp.v('t11');
alter table app.autorizacion_hojas enable always trigger inmutable;
select pg_temp.aux();
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(27), pg_temp.v('t3'), array['2027-06-07']::date[], null, 90)$$),
  '^P0001: al vehículo .* le faltan', 'retirada, bloquea aunque ya haya comprado en la gestión');
select is(public.cobro_vehiculo(pg_temp.v('t3')) -> 'nivelacion' ->> 'bloquea', 'true', 'y la ventanilla lo avisa');
select pg_temp.flush();
select pg_temp.adm();
select lives_ok($$select public.anular_recibos(array[(select o.id from app.operacion o where o.grupo_id = pg_temp.k(24))], 'cobrado por error')$$,
  'se compró con autorización: la nivelación se anula igual');
select matches(pg_temp.err($$select public.anular_recibos(array[(select o.id from app.operacion o where o.grupo_id = pg_temp.k(25))], 'cobrado por error')$$),
  '^P0001: no se puede anular: a la gestión 2026', 'si compró antes de tener autorización, no');
select matches(pg_temp.err($$select public.anular_recibos(array[(select o.id from app.operacion o where o.grupo_id = pg_temp.k(32))], 'cobrado por error')$$),
  '^P0001: no se puede anular: a la gestión 2026', 'ni si compró después de que se la retiraran');

-- ============================================================ autorizar sin saber cuánto compró
select pg_temp.con();
select matches(pg_temp.err($$select public.autorizar_compra_hojas(pg_temp.v('v5'), 'acuerdo de pago')$$),
  '^P0001: antes de autorizar, carga cuántas hojas compró el vehículo en 2026', 'gestión anterior sin datos');
select public.guardar_hojas_previas(pg_temp.v('v5'), 2026, 30, false, null);
select lives_ok($$select public.autorizar_compra_hojas(pg_temp.v('v5'), 'acuerdo de pago')$$, 'cargadas, se autoriza');

-- ============================================================ pagada en Cuentas o saldada sin dinero: semanas sin comprar, modalidad y Canastón
select pg_temp.reconocer('r-t8', 't8', 640, '2026-12-31'), pg_temp.reconocer('r-t9', 't9', 640, '2026-12-31');
select pg_temp.pagar('p-t8', 't8', 640);
select public.rendir_condonar_obligacion('c-t9', jsonb_build_object('obligacion_id', (pg_temp.deuda('t9')).id, 'clase', 'rendicion',
  'lineas', jsonb_build_array(jsonb_build_object('cuenta', '51', 'fondo', 'ADM', 'importe', 640, 'comprobante', 'Acta 2'))));
select pg_temp.flush();
select is((select f ->> 'niveladas' from jsonb_array_elements(public.semanas_sin_comprar(2026) -> 'vehiculos') f where f ->> 'vehiculo_id' = pg_temp.v('t8')::text),
  '8', 'semanas sin comprar cuenta lo pagado en Cuentas como niveladas');
-- Con la fecha límite después de los dos, solo la saldada sin dinero sigue fuera de plazo.
update app.parametro_gestion set fecha_limite_regularizacion = '2027-12-31'
where gestion_id = (select id from app.gestion where org_id = pg_temp.org() and anio = 2026);
create function pg_temp.canaston(p_k text) returns text language sql as $$
  select concat_ws(' ', e ->> 'estado', e ->> 'niveladas', e ->> 'niveladas_tarde') from jsonb_array_elements(public.elegibilidad_canaston(2026) -> 'vehiculos') e
  where e ->> 'vehiculo_id' = pg_temp.v(p_k)::text $$;
select is(pg_temp.canaston('t8'), 'elegible 8 0', 'pagada a tiempo');
select is(pg_temp.canaston('t9'), 'no_elegible 0 8', 'sin dinero: siempre regularizada tarde');
-- Cambia a radiomóvil (mínimo 52): lo pagado como hojas (40 + 8 = 48) se juzga con el mínimo de las hojas.
select pg_temp.adm();
select public.guardar_vehiculo(pg_temp.v('t8'), 'T8', null, 'radio_movil');
select pg_temp.con();
select is(pg_temp.falta('t8') || ' / ' || (select f.faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('t8'), 2026) f), 'al_dia 0 8 / 0',
  'la deuda pagada dice con qué modalidad se pagó');
select is(pg_temp.canaston('t8'), 'revisar 8 0', 'y el Canastón la manda a revisar');

-- ============================================================ volqueta autorizada: las anteriores siguen en orden
insert into ids select 'tv', public.registrar_vehiculo('TV', 'volqueta', null, '4010VVV', pg_temp.v('juan'), date '2020-01-01');
update app.vehiculo set created_at = '2024-01-15' where id = pg_temp.v('tv');
select public.guardar_hojas_previas(pg_temp.v('tv'), 2024, 0, true, 'fixture');
select public.guardar_hojas_previas(pg_temp.v('tv'), g, 0, false, null) from generate_series(2025, 2026) g;
select public.autorizar_compra_hojas(pg_temp.v('tv'), 'acuerdo de pago');
select pg_temp.aux();
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(30), pg_temp.v('tv'), 2026, 600)$$), '^P0001: .*2025', 'no salta 2025 para pagar 2026');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(31), pg_temp.v('tv'), 2027, 800)$$, 'la de la gestión en curso sí');

-- ============================================================ otra organización
insert into auth.users (id, email) values ('b0000000-0000-0000-0000-00000000000a', 'adm-b@test.local'), ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre, created_at) values ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');
select set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select public.abrir_gestion(y) from generate_series(2026, 2027) y;
create temp table otra (antes int);
insert into otra select count(*) from app.autorizacion_hojas where anulado_at is null;
select set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select is(jsonb_array_length(app.deudas_hojas_propuestas(2026) -> 'filas'), 0, 'otra organización: la lista no trae vehículos ajenos');
select matches(pg_temp.err($$select pg_temp.reconocer('b1', 'v6', 80)$$), '^P0002: vehículo no encontrado', 'no reconoce deudas ajenas');
select matches(pg_temp.err($$select public.autorizar_compra_hojas(pg_temp.v('v6'), 'motivo largo')$$), '^P0002: vehículo no encontrado', 'no autoriza vehículos ajenos');
select matches(pg_temp.err($$select public.retirar_autorizacion_hojas(pg_temp.v('v5'), 'motivo largo')$$), '^P000[12]: .*(no encontrado|no tiene una autorización)',
  'no retira autorizaciones ajenas');
select is((select count(*)::int from app.autorizacion_hojas where anulado_at is null), (select antes from otra), 'y no cambió ninguna');

reset role;
select is((select count(*) filter (where a.glosa ~ 'semana') || ' de ' || (count(*) > 0) from app.asiento a join app.kardex_cobro c on c.operacion_id = a.operacion_id
           where c.tipo = 'frecuencia_anual'), '0 de true', 'el pago anual no se escribe como una semana');

-- ============================================================ recibos de ventanilla de antes de la regla (se insertan como dato)
-- Hasta el 28-dic-2026 la ventanilla cobraba la deuda reconocida: recibo, kardex, movimiento de la deuda y abono a la cuenta por cobrar.
select pg_temp.con();
select pg_temp.veh(x.k, x.m, x.placa, x.p) from (values ('h1', 'hoja_ruta', '5001HHH', 30), ('h2', 'hoja_ruta', '5002HHH', 30), ('hv', 'volqueta', '5003HHH', 0)) x (k, m, placa, p);
select pg_temp.flush();
select pg_temp.reconocer('r-h1', 'h1', 1760), pg_temp.reconocer('r-h2', 'h2', 1760), pg_temp.reconocer('r-hv', 'hv', 600);
select public.transferir_vehiculo(pg_temp.v('h2'), pg_temp.v('ana'), null, 'venta');
select pg_temp.flush();
create function pg_temp.historico(p_n int, p_k text, p_concepto text, p_cantidad int, p_total numeric) returns uuid language plpgsql as $$
declare
  v_d app.obligacion := pg_temp.deuda(p_k);
  v_op uuid;
begin
  v_op := app.registrar_operacion(jsonb_build_object('idempotency_key', 'cobro:' || pg_temp.k(p_n) || ':1', 'sentido', 'entrada', 'caja', 'ING',
    'persona_id', v_d.persona_id, 'vehiculo_id', pg_temp.v(p_k), 'grupo_id', pg_temp.k(p_n),
    'lineas', jsonb_build_array(jsonb_build_object('concepto', p_concepto, 'cantidad', p_cantidad, 'gestion', 2026))), false);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, operacion_id, importe, clave, huella)
  values (pg_temp.org(), v_d.id, 'aplicacion', v_op, p_total, 'cobro:' || pg_temp.k(p_n), md5('cobro_deuda_hojas:' || pg_temp.k(p_n)));
  perform app.contabilizar_operacion(v_op);
  return v_op;
end $$;
select pg_temp.aux();
insert into ids select 'oph1', pg_temp.historico(130, 'h1', 'NIVEL', 22, 1760);
insert into ids select 'ophv', pg_temp.historico(131, 'hv', 'FRANU', 1, 600);
select pg_temp.flush();
select is(pg_temp.asiento_op(pg_temp.v('oph1')), '1110101 D 1760.00 | 1120103 H 1760.00', 'recibo histórico: caja contra la cuenta por cobrar');
select is(pg_temp.asiento_op(pg_temp.v('ophv')), '1110101 D 600.00 | 1120104 H 600.00', 'la volqueta abona Frecuencias por cobrar, sin ingreso');
select is(concat_ws(' ', pg_temp.saldo('h1'), pg_temp.falta('h1')), '0.00 al_dia 0 22', 'deuda saldada y la gestión nivelada');
select pg_temp.adm();
select lives_ok($$select public.anular_recibos(array[pg_temp.v('oph1')], 'cobrado por error')$$, 'el recibo que pagó una deuda se anula');
select pg_temp.flush();
select is(concat_ws(' ', pg_temp.saldo('h1'), pg_temp.falta('h1')), '1760.00 falta 22 0', 'vuelve la deuda y la gestión vuelve a faltar');
update app.cuenta set activa = false where codigo = '1120103';
select pg_temp.aux();
insert into ids select 'oph2', pg_temp.historico(132, 'h2', 'NIVEL', 22, 1760);
select pg_temp.flush();
select is((select count(*)::int from app.operacion_motivo m where m.operacion_id = pg_temp.v('oph2')), 1, 'sin la cuenta activa queda pendiente de asiento');
select is((select o.persona_id = pg_temp.v('juan') from app.operacion o where o.id = pg_temp.v('oph2')), true, 'el recibo está a nombre del titular anterior, que debía');
update app.cuenta set activa = true where codigo = '1120103';
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.pagar('pend', 'h2', 1)$$), '^P0001: la deuda CXC.* ya está pagada en parte o del todo: queda Bs 0',
  'el recibo sin asiento todavía cuenta: en Cuentas no se cobra de nuevo');
select public.contabilizar_pendientes(100);
select pg_temp.flush();
select is(pg_temp.asiento_op(pg_temp.v('oph2')), '1110101 D 1760.00 | 1120103 H 1760.00', 'al contabilizarlo abona la cuenta por cobrar');

select * from finish();
rollback;
