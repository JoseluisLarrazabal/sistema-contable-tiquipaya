-- KAR-03 y AUX-02: nivelación, hojas previas y frecuencias. El reloj se simula con app.hoy(uuid) (test.hoy), como en la 101.
-- Calendario por defecto: la gestión 2026 va del 29-dic-2025 al 27-dic-2026; la 2027 empieza el lunes 28-dic-2026.
begin;
select plan(231);
-- Estas pruebas arman semanas ya cumplidas con la carga del sistema anterior en gestiones 2027+: aquí se abre su tope (233 lo prueba).
create or replace function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as $$ select 2200 $$;

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$ ;
select set_config('test.hoy', '2026-12-28', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'sinrol-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.sinrol() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
-- Las semanas ya transcurridas que la ventanilla vio en lo que envía (van sin hoja); la base rechaza si no coincide.
create function pg_temp.atr(p_lunes date[]) returns int language sql security definer as $$
  select count(*)::int from unnest(p_lunes) l, (select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') as d) h where l < h.d - (extract(isodow from h.d)::int - 1) $$;
grant execute on function pg_temp.atr(date[]) to authenticated;
create function pg_temp.cob(p_k int, p_veh text, p_lunes date[], p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.cobrar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, null, p_total, pg_temp.atr(p_lunes)); perform pg_temp.flush(); return v; end $$;
create function pg_temp.niv(p_k int, p_veh text, p_g int, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.nivelar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), p_g, p_total); perform pg_temp.flush(); return v; end $$;
create function pg_temp.fr(p_k int, p_veh text, p_lunes date[], p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.cobrar_frecuencias(pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, p_total); perform pg_temp.flush(); return v; end $$;
-- Estado de un vehículo en una gestión: «estado:faltante:base:nivelado».
create function pg_temp.f(p_veh text, p_g int) returns text language sql as $$
  select estado || ':' || faltante || ':' || base || ':' || nivelado from app.faltante_hojas('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v(p_veh), p_g) $$;
-- Operación del kardex de un cobro (grupo p_k, orden n) y su anulación.
create function pg_temp.anular(p_k int, p_n int default 1) returns void language plpgsql as $$
begin
  perform app.anular_operacion((select o.id from app.operacion o where o.grupo_id = pg_temp.k(p_k) and o.revierte_a is null and o.idempotency_key = 'cobro:' || pg_temp.k(p_k) || ':' || p_n),
                               '2026-12-28', 'prueba');
  perform pg_temp.flush();
end $$;
-- Asientos de un cobro y operaciones pendientes de contabilizar.
create function pg_temp.asientos(p_k int) returns int language sql as $$
  select count(*)::int from app.asiento a join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id where o.grupo_id = pg_temp.k(p_k) and o.revierte_a is null $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.adm();
select public.abrir_gestion(2025), public.abrir_gestion(2026), public.abrir_gestion(2027), public.abrir_gestion(2028), public.abrir_gestion(2029);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie('HR', 'HR', 0), public.configurar_serie('NV', 'NV', 0), public.configurar_serie('FR', 'FR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRVOL', 'Frecuencia de camionetas', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'HR', null, true, true);
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_tarifa('NIVEL', '2025-01-01', 90);
select public.guardar_tarifa('FRVOL', '2025-01-01', 60);
select public.guardar_tarifa('FRSEM', '2025-01-01', 50);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIVEL', 'FRSEM', 'FRVOL']) c;
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
select public.fijar_uso_concepto('frecuencia_camioneta', 'FRVOL');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
-- Hojas de ruta: v1 (47 hojas previas), v2 (48), v3 (52), v4 (0), v5 (exento), v6 (sin previas), v7 y v8 (más casos), vn (creado después de 2026).
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), date '2026-12-01')
from generate_series(1, 12) n;
select set_config('test.hoy', '2027-01-10', true);
insert into ids select 'vn', public.registrar_vehiculo('VN', 'hoja_ruta', null, '2000NEW', (select v from ids where k = 'juan'), date '2027-01-10');
select set_config('test.hoy', '2026-12-28', true);
insert into ids select 'vc', public.registrar_vehiculo('VC', 'hoja_ruta', null, '3000CAM', (select v from ids where k = 'juan'), date '2026-12-01');
insert into ids select 'vr', public.registrar_vehiculo('VR', 'radio_movil', null, '4001RAD', (select v from ids where k = 'juan'), date '2026-12-01');
insert into ids select 'vr2', public.registrar_vehiculo('VR2', 'radio_movil', null, '4002RAD', (select v from ids where k = 'juan'), date '2026-12-01');
insert into ids select 'vr3', public.registrar_vehiculo('VR3', 'radio_movil', null, '4003RAD', (select v from ids where k = 'juan'), date '2026-12-01');
insert into ids select 'vv', public.registrar_vehiculo('VV', 'camioneta', null, '5001VOL', (select v from ids where k = 'juan'), date '2026-12-01');
select public.dar_baja_vehiculo((select v from ids where k = 'vr3'), null, 'prueba');
-- Los vehículos ya existían en 2026 (registrados después de terminar 2025: de 2025 no deben nada); vn se creó en 2027, cuando 2026 ya había terminado.
update app.vehiculo set created_at = '2026-01-15' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo <> 'VN';
update app.vehiculo set created_at = '2027-01-10' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'VN';
-- Org B con su vehículo.
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
insert into ids select 'pb', public.guardar_persona(null, 'B-001', 'Pedro de B', '9999999', 'natural');
insert into ids select 'vb', public.registrar_vehiculo('VB1', 'hoja_ruta', null, '9000BBB', (select v from ids where k = 'pb'), date '2026-12-01');
select pg_temp.adm();

-- ============================================================ estructura
select ok((select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')) from unnest(array[
  'public.nivelar_hojas(uuid, uuid, integer, numeric, numeric, text)', 'public.cobrar_frecuencias(uuid, uuid, date[], numeric, numeric, text)',
  'public.guardar_hojas_previas(uuid, int, int, boolean, text)', 'public.cobro_vehiculo(uuid)', 'public.frecuencias_pendientes()']) f), 'las RPC nuevas: solo authenticated');
select ok(has_function_privilege('authenticated', 'public.cobrar_frecuencia_anual(uuid, uuid, integer, numeric, numeric, text)', 'execute')
  and not has_function_privilege('anon', 'public.cobrar_frecuencia_anual(uuid, uuid, integer, numeric, numeric, text)', 'execute'), 'volvió el pago anual (volqueta): solo authenticated');
select is_empty($$select f from unnest(array['app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer, numeric, text, text, numeric)', 'app.faltante_hojas(uuid, uuid, int, int)',
    'app.cobra_modalidad(text)', 'app.cobro_items(uuid, text, date[], int)']) f where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')$$,
  'las funciones internas no las ejecuta authenticated ni anon');
select ok(not has_table_privilege('authenticated', 'app.kardex_cobro', 'insert') and not has_table_privilege('authenticated', 'app.hoja_previa', 'insert')
  and not has_table_privilege('authenticated', 'app.hoja_previa', 'update') and not has_table_privilege('anon', 'app.kardex_cobro', 'select')
  and (select relrowsecurity from pg_class where oid = 'app.kardex_cobro'::regclass) and (select relrowsecurity from pg_class where oid = 'app.hoja_previa'::regclass),
  'kardex_cobro y hoja_previa: con RLS y sin escritura directa');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.kardex_cobro'::regclass, 'app.hoja_previa'::regclass) and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A'), 2,
  'hoja_previa se audita (ENABLE ALWAYS) y kardex_cobro no: deriva de operaciones inmutables');

-- ============================================================ hojas previas: quién y qué
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 47, false, null)$$, pg_temp.v('v1'))), '^42501: ', 'AUX no carga hojas previas');
select pg_temp.adm();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 47, false, null)$$, pg_temp.v('v1'))), '^42501: ', 'ADM tampoco: es de CON');
select pg_temp.sinrol();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 47, false, null)$$, pg_temp.v('v1'))), '^42501: ', 'sin membresía: 42501');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 53, false, null)$$, pg_temp.v('v1'))), '^P0001: las hojas previas van de 0 a 52', '53 hojas: se rechaza');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, -1, false, null)$$, pg_temp.v('v1'))), '^P0001: las hojas previas van de 0 a 52', 'hojas negativas');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, null, false, null)$$, pg_temp.v('v1'))), '^P0001: las hojas previas van de 0 a 52', 'hojas nulas sin exención');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 0, true, '  ')$$, pg_temp.v('v1'))), '^P0001: una exención lleva 0 hojas y el motivo', 'exención sin motivo');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 5, true, 'nuevo')$$, pg_temp.v('v1'))), '^P0001: una exención lleva 0 hojas y el motivo', 'exención con hojas');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 1999, 5, false, null)$$, pg_temp.v('v1'))), '^P0001: indica el vehículo y la gestión', 'gestión fuera de rango');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 5, false, null)$$, pg_temp.v('vb'))), '^P0002: vehículo no encontrado', 'el vehículo de otra org no existe');
select pg_temp.admb();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 5, false, null)$$, pg_temp.v('v1'))), '^42501: ', 'el ADM de B no carga (no es CON)');
select pg_temp.con();
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 47, false, null)$$, pg_temp.v('v1')), 'CON carga 47 hojas de 2026 para v1');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 48, false, 'Contabilidad Visual')$$, pg_temp.v('v2')), 'v2: 48');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 52, false, null)$$, pg_temp.v('v3')), 'v3: 52');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 0, false, null)$$, pg_temp.v('v4')), 'v4: 0 hojas compradas');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 0, true, 'vehículo nuevo')$$, pg_temp.v('v5')), 'v5: exento con motivo');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 44, false, null)$$, pg_temp.v('v7')), 'v7: 44');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 48, false, null)$$, pg_temp.v('v8')), 'v8: 48');
select is((select count(*)::int from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and tabla = 'hoja_previa' and accion = 'INSERT'), 7, 'cada carga queda en la bitácora');
select is((select motivo from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and tabla = 'hoja_previa' and despues ->> 'vehiculo_id' = pg_temp.v('v2')::text), 'Contabilidad Visual', 'con su motivo');

-- ============================================================ el faltante: 47, 48, 52, 0, exento, sin datos
select is(pg_temp.f('v1', 2026), 'falta:1:47:0', '47 hojas: falta 1 (mínimo 48)');
select is(pg_temp.f('v2', 2026), 'al_dia:0:48:0', '48 hojas: al día');
select is(pg_temp.f('v3', 2026), 'al_dia:0:52:0', '52 hojas: al día');
select is(pg_temp.f('v4', 2026), 'falta:52:0:0', '0 hojas: exige las 52');
select is(pg_temp.f('v5', 2026), 'al_dia:0:0:0', 'exento: al día');
select is(pg_temp.f('v6', 2026), 'falta:52:0:0', 'sin nada cargado pero con el sistema cubriendo toda la gestión: es un 0 y exige 52');
select is(pg_temp.f('vn', 2026), 'al_dia:0:0:0', 'vehículo creado después de que terminó la gestión: exento sin cargar nada');
select is(pg_temp.f('v7', 2026), 'falta:4:44:0', '44 hojas: faltan 4');
-- Los mínimos salen de parametro_gestion.
update app.parametro_gestion set minimo_hojas = 40 where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2026);
select is(pg_temp.f('v7', 2026), 'al_dia:0:44:0', 'con mínimo 40 en la gestión 2026, 44 hojas están al día');
update app.parametro_gestion set minimo_hojas = 48, minimo_hojas_cero = 50 where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2026);
select is(pg_temp.f('v4', 2026), 'falta:50:0:0', 'y con mínimo 50 para quien no compró nada, falta 50');
update app.parametro_gestion set minimo_hojas_cero = 52 where org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
delete from app.parametro_gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2026);
select is(pg_temp.f('v4', 2026) || ' ' || pg_temp.f('v1', 2026), 'falta:52:0:0 falta:1:47:0', 'una gestión sin fila de parámetros usa 48 y 52');
insert into app.parametro_gestion (org_id, gestion_id, margen_hojas, minimo_hojas_nuevo) select org_id, id, 12, null from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2026;
-- El sistema empieza de cero: una gestión que empezó antes de crear la org no pide datos.
update app.org set created_at = '2026-12-01' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.f('v6', 2026), 'al_dia:0:0:0', 'sin previas y la org creada en dic-2026: no debe nada de 2026');
select is(pg_temp.f('vn', 2026), 'al_dia:0:0:0', 'el vehículo nuevo tampoco');
select is(pg_temp.f('v1', 2026), 'falta:1:47:0', 'con previas cargadas sí hay datos aunque la org sea nueva');
select is(pg_temp.f('v5', 2026), 'al_dia:0:0:0', 'y la exención también');

-- ============================================================ bloqueo en cobrar_hojas (hoy = 28-dic-2026: la semana 1 de 2027)
select pg_temp.aux();
select matches(pg_temp.err(format($$select pg_temp.cob(1, 'v1', array['2026-12-28']::date[], 90)$$)), '^P0001: al vehículo 1001ABC le faltan 1 hojas de la gestión 2026: primero hay que nivelar',
  'v1 con 47 hojas: la primera hoja de 2027 se bloquea y dice cuántas faltan');
-- Se vende y se deshace: v6 se usa más abajo sin nada comprado.
select is(pg_temp.err($$do $x$ begin perform pg_temp.cob(1, 'v6', array['2026-12-28']::date[], 90); raise exception 'vendida'; end $x$ $$), 'P0001: vendida',
  'v6 sin nada cargado de 2026: compra la primera hoja de 2027');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(1)), 0, 'los bloqueos no crean operaciones ni cuenta por cobrar');
select is((select count(*)::int from app.operacion_pendiente), 0, 'ni asientos pendientes');
select lives_ok($$select pg_temp.cob(2, 'v2', array['2026-12-28']::date[], 90)$$, 'v2 (48 hojas): cobra la primera hoja de 2027 el 28-dic-2026');
select lives_ok($$select pg_temp.cob(3, 'v3', array['2026-12-28']::date[], 90)$$, 'v3 (52): cobra');
select lives_ok($$select pg_temp.cob(4, 'v5', array['2026-12-28']::date[], 90)$$, 'v5 (exento): cobra');
update app.org set created_at = '2020-01-01' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select lives_ok($$select pg_temp.cob(5, 'vn', array['2026-12-28']::date[], 90)$$, 'vn (creado después de 2026, con el sistema cubriendo toda la gestión): cobra sin cargar nada');
select matches(pg_temp.err(format($$select pg_temp.cob(6, 'v4', array['2026-12-28']::date[], 90)$$)), '^P0001: al vehículo 1004ABC le faltan 52 hojas de la gestión 2026',
  'v4 con 0 hojas: le faltan las 52');
select matches(pg_temp.err(format($$select pg_temp.cob(6, 'v6', array['2026-12-28']::date[], 90)$$)), '^P0001: al vehículo 1006ABC le faltan 52 hojas de la gestión 2026',
  'v6 sin nada cargado y con el sistema cubriendo 2026: también 52');
select lives_ok($$select pg_temp.cob(7, 'v2', array['2027-01-04']::date[], 90)$$, 'la segunda hoja de 2027 no se bloquea (v2)');
select is((select string_agg(h.gestion || '/' || h.semana, ',' order by h.semana) from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('v2')), '2027/1,2027/2', 'queda en el kardex');
select is((select count(*)::int from app.operacion_pendiente), 0, 'todo contabilizado');
select is(pg_temp.asientos(2) + pg_temp.asientos(3) + pg_temp.asientos(4) + pg_temp.asientos(5) + pg_temp.asientos(7), 5, 'cada hoja tiene su asiento');
-- Anular la primera hoja y volver a cobrar: v8 (48) la compra, la anula y la recompra.
select lives_ok($$select pg_temp.cob(8, 'v8', array['2026-12-28']::date[], 90)$$, 'v8 compra la primera hoja de 2027');
select pg_temp.adm();
select lives_ok($$select pg_temp.anular(8)$$, 'se anula');
select pg_temp.aux();
select lives_ok($$select pg_temp.cob(9, 'v8', array['2026-12-28']::date[], 90)$$, 'y se vuelve a cobrar la misma semana (v8 está al día)');

-- ============================================================ nivelación
select matches(pg_temp.err($$select pg_temp.niv(10, 'v1', 2025, 90)$$), '^P0001: al vehículo 1001ABC no le falta ninguna hoja de la gestión 2025', 'una gestión anterior sin deuda: nada que nivelar');
select matches(pg_temp.err($$select pg_temp.niv(10, 'v1', 2027, 90)$$), '^P0001: solo se pueden nivelar gestiones anteriores a la 2027, no la 2027', 'la que se cobra ahora no se nivela');
select matches(pg_temp.err($$select pg_temp.niv(10, 'v2', 2026, 90)$$), '^P0001: al vehículo 1002ABC no le falta ninguna hoja de la gestión 2026', 'v2 al día: nada que nivelar');
select matches(pg_temp.err($$select pg_temp.niv(10, 'v5', 2026, 90)$$), '^P0001: al vehículo 1005ABC no le falta ninguna hoja', 'v5 exento: nada que nivelar');
update app.org set created_at = '2026-12-01' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select matches(pg_temp.err($$select pg_temp.niv(10, 'v6', 2026, 90)$$), '^P0001: al vehículo 1006ABC no le falta ninguna hoja de la gestión 2026', 'anterior al sistema: nada que nivelar');
update app.org set created_at = '2020-01-01' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select matches(pg_temp.err($$select pg_temp.niv(10, 'v1', 2026, 85)$$), '^P0001: el total cambió: ahora es Bs 90.00 y esperabas Bs 85', 'total distinto: se rechaza con el total actual');
select matches(pg_temp.err($$select pg_temp.niv(10, 'v1', 2026, 0)$$), '^P0001: indica el total que viste en pantalla', 'total en cero');
select matches(pg_temp.err($$select pg_temp.niv(10, 'v1', null, 90)$$), '^P0001: indica la gestión', 'gestión nula');
-- precio cambiado entre ver y cobrar: la tarifa sube a Bs 100 hoy, el cajero vio Bs 90.
select pg_temp.con();
-- 2026 se nivela al precio de su último día (27-dic), no al de hoy (plan-reglas-hojas.md, B).
select lives_ok($$select public.guardar_tarifa('NIVEL', '2026-12-27', 100)$$, 'CON sube la nivelación a Bs 100 (sin ventas aún)');
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.niv(10, 'v1', 2026, 90)$$), '^P0001: el total cambió: ahora es Bs 100.00 y esperabas Bs 90', 'el cajero vio 90: no se cobra 100');
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('NIVEL', '2026-12-27', 90)$$, 'y vuelve a Bs 90');
select pg_temp.aux();
select is((select (public.cobro_vehiculo(pg_temp.v('v1')) -> 'nivelacion' ->> 'total')::numeric), 90.00, 'cobro_vehiculo muestra el total que cobra la nivelación');
select lives_ok($$select pg_temp.niv(10, 'v1', 2026, 90)$$, 'v1 nivela 1 hoja de 2026 (Bs 90)');
select is((select r ->> 'uso' || ' ' || (r ->> 'cantidad') || ' ' || (r ->> 'importe') || ' ' || (r ->> 'gestion') || ' ' || (r ->> 'serie')
           from jsonb_array_elements(pg_temp.niv(10, 'v1', 2026, 90) -> 'recibos') r), 'nivelacion 1 90.00 2026 NV', 'repetir con la misma clave devuelve el mismo recibo: nivelación, cantidad 1, serie NV');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(10) and revierte_a is null), 1, 'y no crea otro');
select is(pg_temp.asientos(10), 1, 'la nivelación tiene su asiento');
select is(pg_temp.f('v1', 2026), 'al_dia:0:47:1', 'v1 queda al día: 47 + 1 nivelada');
select matches(pg_temp.err($$select pg_temp.niv(10, 'v1', 2026, 180)$$), '^P0001: la clave .* ya se usó con otros datos', 'la misma clave con otro total: se rechaza');
select matches(pg_temp.err($$select pg_temp.cob(10, 'v1', array['2026-12-28']::date[], 90)$$), '^P0001: la clave .* ya se usó con otros datos', 'la misma clave para una hoja: se rechaza');
select matches(pg_temp.err($$select pg_temp.niv(11, 'v1', 2026, 90)$$), '^P0001: al vehículo 1001ABC no le falta ninguna hoja', 'una segunda nivelación con otra clave: ya no falta nada');
select lives_ok($$select pg_temp.cob(12, 'v1', array['2026-12-28']::date[], 90)$$, 'v1 ya puede comprar la primera hoja de 2027');
-- Anular la nivelación vuelve a bloquear: v7 (44) nivela 4, la anula y no vende.
select lives_ok($$select pg_temp.niv(13, 'v7', 2026, 360)$$, 'v7 (44 hojas) nivela 4 hojas: Bs 360');
select is((select c.cantidad from app.kardex_cobro c join app.operacion o on o.id = c.operacion_id where o.grupo_id = pg_temp.k(13)), 4, 'una operación con cantidad 4');
select is((select count(*)::int from jsonb_array_elements(pg_temp.niv(13, 'v7', 2026, 360) -> 'recibos')), 1, 'un solo recibo');
select pg_temp.adm();
select lives_ok($$select pg_temp.anular(13)$$, 'se anula la nivelación');
select is(pg_temp.f('v7', 2026), 'falta:4:44:0', 'vuelve a faltar');
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.cob(14, 'v7', array['2026-12-28']::date[], 90)$$), '^P0001: al vehículo 1007ABC le faltan 4 hojas de la gestión 2026', 'y vuelve a bloquear la primera hoja');
select lives_ok($$select pg_temp.niv(15, 'v7', 2026, 360)$$, 'se nivela de nuevo con otra clave');
select lives_ok($$select pg_temp.cob(16, 'v7', array['2026-12-28']::date[], 90)$$, 'y ahora sí vende');
-- 0 hojas: se nivelan las 52 (Bs 4.680) y el mínimo sigue siendo 52.
select lives_ok($$select pg_temp.niv(17, 'v4', 2026, 4680)$$, 'v4 (0 hojas) nivela las 52: Bs 4.680');
select is(pg_temp.f('v4', 2026), 'al_dia:0:0:52', 'queda al día con 52 niveladas (base 0: mínimo 52)');
select is(pg_temp.asientos(17), 1, 'una sola operación y un asiento');
select is((select o.total from app.operacion o where o.grupo_id = pg_temp.k(17)), 4680.00, 'por Bs 4.680');
-- Dos hojas de 2026/52 y 2027/1 en un mismo cobro (hoy = 22-dic-2026): la 52 de 2026 cuenta para 2026.
select set_config('test.hoy', '2026-12-22', true);
select pg_temp.con();
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2025, 0, true, 'fixture')$$, pg_temp.v('v9')), 'v9: 2025 exento');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 47, false, null)$$, pg_temp.v('v9')), 'v9: 47 hojas de 2026');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2025, 0, true, 'fixture')$$, pg_temp.v('v10')), 'v10: 2025 exento');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 46, false, null)$$, pg_temp.v('v10')), 'v10: 46 hojas de 2026');
select pg_temp.aux();
select lives_ok($$select pg_temp.cob(18, 'v9', array['2026-12-21', '2026-12-28']::date[], 180)$$, 'v9: la semana 52 de 2026 y la 1 de 2027 juntas: 47 + la 52 = 48, al día');
-- Anular la hoja de 2026 (la semana 52) dejaría a 2026 en falta con una hoja viva de 2027: se rechaza.
select pg_temp.adm();
select matches(pg_temp.err($$select app.anular_operacion((select o.id from app.operacion o where o.grupo_id = pg_temp.k(18) and o.revierte_a is null and o.idempotency_key = 'cobro:' || pg_temp.k(18) || ':1'), '2026-12-22', 'prueba')$$), '^P0001: no se puede anular: a la gestión 2026 del vehículo le faltarían 1 hojas y ya compró hojas de la gestión 2027; anula primero esas hojas de 2027', 'anular una hoja de 2026 con hojas vivas de 2027 y faltante: se rechaza');
select is(pg_temp.f('v9', 2026), 'al_dia:0:48:0', 'y 2026 sigue al día');
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.cob(19, 'v10', array['2026-12-21', '2026-12-28']::date[], 180)$$), '^P0001: al vehículo 10010ABC le faltan 1 hojas de la gestión 2026',
  'v10: 46 + la 52 = 47: falta 1');
select matches(pg_temp.err($$select pg_temp.cob(19, 'v3', array['2026-12-21']::date[], 90)$$), '^P0001: las hojas previas, las niveladas y las vendidas de la gestión 2026 pasarían de 52', 'v3 con 52 previas no puede vender otra hoja de 2026');
select set_config('test.hoy', '2026-12-28', true);

-- ============================================================ corregir hojas previas
select pg_temp.con();
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 40, false, null)$$, pg_temp.v('v2'))), '^P0001: el vehículo 1002ABC ya compró hojas de la gestión 2027: las hojas previas de 2026 ya no se corrigen',
  'con una hoja viva de 2027 ya no se corrigen');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 40, false, null)$$, pg_temp.v('v1'))), '^P0001: el vehículo 1001ABC ya compró hojas de la gestión 2027', 'v1 también compró (clave 12)');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2027, 52, false, null)$$, pg_temp.v('v2'))), '^P0001: las hojas previas más las vendidas en el sistema pasarían de 52 en la gestión 2027', 'previas más kardex no pasan de 52');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2027, 50, false, null)$$, pg_temp.v('v2')), '50 + 2 vendidas = 52: se acepta');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 30, false, 'corrección')$$, pg_temp.v('v11')), 'v11: carga 30');
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 48, false, 'corrección de la carga')$$, pg_temp.v('v11')), 'y la corrige a 48 mientras no compre');
select is(pg_temp.f('v11', 2026), 'al_dia:0:48:0', 'la corrección cambia el estado');
select is((select count(*)::int from app.hoja_previa where vehiculo_id = pg_temp.v('v11')), 1, 'una fila por vehículo y gestión');
select is((select count(*)::int from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and tabla = 'hoja_previa' and accion = 'UPDATE' and motivo = 'corrección de la carga'), 1, 'la corrección queda en la bitácora con su motivo');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 47, false, null)$$, pg_temp.v('v4'))), '^P0001: el vehículo 1004ABC tiene una nivelación vigente de la gestión 2026', 'con una nivelación viva tampoco');

-- ============================================================ modalidades
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.cob(20, 'vr', array['2026-12-28']::date[], 90)$$), '^P0001: el vehículo 4001RAD es radio movil: corresponde cobrar la frecuencia semanal', 'hoja a un radiomóvil: dice que corresponde la frecuencia semanal');
select matches(pg_temp.err($$select pg_temp.cob(20, 'vv', array['2026-12-28']::date[], 90)$$), '^P0001: el vehículo 5001VOL es camioneta: corresponde cobrar la frecuencia de camionetas', 'hoja a una volqueta: su frecuencia');
-- Radiomóviles y volqueta siguen la misma regla que las hojas: sin las semanas de 2026 no se les vende 2027.
select matches(pg_temp.err($$select pg_temp.fr(20, 'vr', array['2026-12-28']::date[], 50)$$), '^P0001: el vehículo 4001RAD debe la semana 49 de 2026: la frecuencia se paga en orden', 'radiomóvil sin semanas de 2026: primero la más antigua desde su alta');
select matches(pg_temp.err($$select pg_temp.fr(20, 'vv', array['2026-12-28']::date[], 60)$$), '^P0001: el vehículo 5001VOL debe la semana 49 de 2026', 'volqueta también');
select pg_temp.con();
-- 52: radiomóvil y camioneta no tienen el mínimo de 48 (plan-reglas-hojas.md).
select public.guardar_hojas_previas(pg_temp.v(k), 2026, 52, false, null) from unnest(array['vr', 'vr2', 'vv']) k;
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.niv(20, 'vr', 2026, 50)$$), '^P0001: la frecuencia no se nivela', 'el radiomóvil no se nivela');
select matches(pg_temp.err($$select pg_temp.fr(20, 'v2', array['2026-12-28']::date[], 54)$$), '^P0001: el vehículo 1002ABC es hoja ruta: corresponde cobrar hojas de ruta y su nivelación', 'frecuencia semanal a una hoja de ruta');
select matches(pg_temp.err($$select pg_temp.fr(20, 'vv', array['2026-12-28']::date[], 54)$$), '^P0001: el total cambió: ahora es Bs 60.00 y esperabas Bs 54', 'la volqueta se cobra con su tarifa, no con la del radiomóvil');
select pg_temp.con();
select lives_ok(format($$select public.guardar_hojas_previas(%L, 2026, 50, false, null)$$, pg_temp.v('vc')), 'vc (camioneta): 50 hojas previas');
select pg_temp.aux();
select lives_ok($$select pg_temp.cob(21, 'vc', array['2026-12-28']::date[], 90)$$, 'una camioneta cobra hojas');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array['2026-12-28']::date[], null, 90)$$, pg_temp.k(22), pg_temp.v('vb'))), '^P0002: vehículo no encontrado', 'el vehículo de otra org no existe para A');

-- ============================================================ frecuencia semanal (radiomóvil)
select pg_temp.con();
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.fr(30, 'vr', array['2026-12-28']::date[], 54)$$), '^P0001: el total cambió: ahora es Bs 50.00 y esperabas Bs 54', 'precio distinto entre ver y cobrar');
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('FRSEM', '2026-12-28', 54)$$, 'CON sube a Bs 54 desde hoy');
select pg_temp.aux();
select lives_ok($$select pg_temp.fr(30, 'vr', array['2026-12-28']::date[], 54)$$, 'AUX cobra la frecuencia de la semana 1 de 2027 (Bs 54) con 2026 al día');
select is((select r ->> 'uso' || ' ' || (r ->> 'serie') || ' ' || (r ->> 'gestion') || '/' || (r ->> 'semana') from jsonb_array_elements(pg_temp.fr(30, 'vr', array['2026-12-28']::date[], 54) -> 'recibos') r),
  'frecuencia_semanal FR 2027/1', 'repetida con la misma clave: el mismo recibo');
select is(pg_temp.asientos(30), 1, 'con su asiento');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr', array['2026-12-28']::date[], 54)$$), '^P0001: la frecuencia de la semana 1 de 2027 ya está pagada \(FR 000001\)', 'la misma semana otra vez: ya está pagada, con el recibo');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr', array['2027-01-04', '2026-12-28']::date[], 108)$$), '^P0001: la frecuencia de la semana 1 de 2027 ya está pagada', 'con una semana libre y otra pagada: se rechaza todo');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('vr')), 1, 'sin dejar nada a medias');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr', array['2026-12-28']::date[], 90)$$), '^P0001: el total cambió: ahora es Bs 54.00 y esperabas Bs 90', 'total distinto');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr', array['2027-01-11']::date[], 54)$$), '^P0001: el vehículo 4001RAD debe la semana 2 de 2027: la frecuencia se paga en orden', 'por adelantado, pero sin saltarse una');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr', array['2026-12-21']::date[], 54)$$), '^P0001: la semana del 2026-12-21 no se debe', 'de la gestión anterior, pagada entera, no se vende nada');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr', array['2027-01-05']::date[], 54)$$), '^P0001: cada semana se indica por su lunes', 'un martes no es una semana');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr', array['2027-01-04', '2027-01-04']::date[], 108)$$), '^P0001: hay semanas repetidas', 'semanas repetidas');
select matches(pg_temp.err($$select pg_temp.fr(31, 'vr3', array['2027-01-04']::date[], 54)$$), '^P0001: el vehículo está dado de baja', 'vehículo de baja');
select lives_ok($$select pg_temp.fr(32, 'vr', array['2027-01-04']::date[], 54)$$, 'la semana 2 se cobra');
-- anulada y recobrada
select pg_temp.adm();
select lives_ok($$select pg_temp.anular(30)$$, 'se anula la semana 1');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('vr') and anulada_por is null), 1, 'anular libera la semana');
select pg_temp.aux();
select lives_ok($$select pg_temp.fr(33, 'vr', array['2026-12-28']::date[], 54)$$, 'y se vuelve a cobrar');
select is((select count(*)::int from app.kardex_cobro where vehiculo_id = pg_temp.v('vr') and anulada_por is null and tipo = 'frecuencia_semanal'), 2, 'dos semanas vivas (1 y 2)');
select is((select count(*)::int from app.operacion_pendiente), 0, 'sin pendientes de contabilizar');
-- Dos semanas de una vez, a nombre del titular.
select lives_ok($$select pg_temp.fr(34, 'vr2', array['2026-12-28', '2027-01-04']::date[], 108)$$, 'vr2 paga las dos semanas de una vez (Bs 108)');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(34) and revierte_a is null), 1, 'un solo recibo por las dos semanas');
select is((select count(distinct persona_id)::int from app.operacion where grupo_id = pg_temp.k(34)), 1, 'del titular');
select is(pg_temp.asientos(34), 1, 'con un asiento');

-- ============================================================ frecuencia de camionetas (semanal)
select lives_ok($$select pg_temp.fr(40, 'vv', array['2026-12-28']::date[], 60)$$, 'AUX cobra la semana 1 de 2027 de la volqueta (Bs 60)');
select is(pg_temp.asientos(40), 1, 'con su asiento');
select is((select r ->> 'uso' || ' ' || (r ->> 'unidad') || ' ' || (r ->> 'gestion') || '/' || (r ->> 'semana') from jsonb_array_elements(pg_temp.fr(40, 'vv', array['2026-12-28']::date[], 60) -> 'recibos') r),
  'frecuencia_semanal semanas 2027/1', 'repetida con la misma clave: el mismo recibo');
select matches(pg_temp.err($$select pg_temp.fr(41, 'vv', array['2026-12-28']::date[], 60)$$), '^P0001: la frecuencia de la semana 1 de 2027 ya está pagada \(FR 0000', 'la misma semana otra vez');
select matches(pg_temp.err($$select pg_temp.fr(40, 'vv', array['2027-01-04']::date[], 60)$$), '^P0001: la clave .* ya se usó con otros datos', 'la misma clave con otra semana');
select is((select tipo from app.kardex_cobro where vehiculo_id = pg_temp.v('vv')), 'frecuencia_camioneta', 'el kardex guarda el tipo de la volqueta');

-- ============================================================ lecturas
select is((select string_agg(k, ',' order by k) from jsonb_object_keys(public.cobro_vehiculo(pg_temp.v('v1'))) k), 'anterior,atrasadas,cobra,concepto,cuenta,habitual,motivo,nivelacion,precio,semanas,suyos,vehiculo', 'claves de una hoja de ruta');
select is((select string_agg(k, ',' order by k) from jsonb_object_keys(public.cobro_vehiculo(pg_temp.v('vr'))) k), 'anterior,cobra,concepto,motivo,precio,semanas,suyos,vehiculo', 'claves de un radiomóvil: sin aviso de nivelación');
select is((public.cobro_vehiculo(pg_temp.v('vr')) ->> 'cobra') || ' ' || (public.cobro_vehiculo(pg_temp.v('vr')) ->> 'precio') || ' ' || (public.cobro_vehiculo(pg_temp.v('vr')) -> 'concepto' ->> 'codigo'), 'frecuencia_semanal 54.00 FRSEM', 'radiomóvil: frecuencia semanal a Bs 54');
select is((select jsonb_array_length(public.cobro_vehiculo(pg_temp.v('vr')) -> 'semanas')), 52, 'semanas: las 52 de 2027, por adelantado');
select is((select (s ->> 'recibo') from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('vr')) -> 'semanas') s where (s ->> 'semana')::int = 2), 'FR 000002', 'con el recibo que pagó cada semana');
select is((select (s ->> 'actual')::boolean from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('vr')) -> 'semanas') s where (s ->> 'semana')::int = 1), true, 'y la actual');
select is((select (s ->> 'recibo') from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('vr2')) -> 'semanas') s where (s ->> 'semana')::int = 1) is not null, true, 'vr2 pagó la 1');
select is((public.cobro_vehiculo(pg_temp.v('vv')) ->> 'cobra') || ' ' || (public.cobro_vehiculo(pg_temp.v('vv')) ->> 'precio'), 'frecuencia_camioneta 60.00', 'volqueta: por semana, a Bs 60');
select is((select string_agg((s ->> 'semana') || '=' || coalesce(s ->> 'recibo', '-'), ',' order by (s ->> 'semana')::int) from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('vv')) -> 'semanas') s where (s ->> 'semana')::int <= 2),
  '1=FR 000006,2=-', 'sus semanas, con el recibo que las pagó');
select is((public.cobro_vehiculo(pg_temp.v('v2')) -> 'nivelacion' ->> 'estado') || ' ' || (public.cobro_vehiculo(pg_temp.v('v2')) -> 'nivelacion' ->> 'bloquea'), 'al_dia false', 'hoja al día: no bloquea');
select is((public.cobro_vehiculo(pg_temp.v('v11')) -> 'nivelacion' ->> 'gestion'), '2026', 'la nivelación mira la gestión anterior a la que se cobra');
select is((public.cobro_vehiculo(pg_temp.v('v12')) -> 'nivelacion' ->> 'estado') || ' ' || (public.cobro_vehiculo(pg_temp.v('v12')) -> 'nivelacion' ->> 'faltante') || ' '
          || (public.cobro_vehiculo(pg_temp.v('v12')) -> 'nivelacion' ->> 'total') || ' ' || (public.cobro_vehiculo(pg_temp.v('v12')) -> 'nivelacion' ->> 'bloquea'),
  'falta 52 4680.00 true', 'v12 sin hojas: falta 52, Bs 4.680, y bloquea');
select is((public.cobro_vehiculo(pg_temp.v('v6')) -> 'nivelacion' ->> 'estado'), 'falta', 'v6: falta (el sistema cubre 2026)');
select is((public.cobro_vehiculo(pg_temp.v('v1')) -> 'nivelacion' ->> 'bloquea'), 'false', 'v1 nivelada y con hoja de 2027: no bloquea');
select is((select jsonb_array_length(public.cobro_vehiculo(pg_temp.v('v2')) -> 'semanas')), 2, 'las semanas de una hoja de ruta');
update app.concepto set activo = false where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'FRSEM';
select is((public.cobro_vehiculo(pg_temp.v('vr')) ->> 'motivo'), 'el concepto FRSEM está inactivo', 'sin precio o concepto: dice el motivo');
update app.concepto set activo = true where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'FRSEM';
select is((public.cobro_vehiculo(pg_temp.v('vr3')) ->> 'motivo'), 'el vehículo está dado de baja', 'vehículo de baja: motivo');
select matches(pg_temp.err(format($$select public.cobro_vehiculo(%L)$$, pg_temp.v('vb'))), '^P0002: vehículo no encontrado', 'el vehículo de otra org no existe');
select pg_temp.sinrol();
select matches(pg_temp.err(format($$select public.cobro_vehiculo(%L)$$, pg_temp.v('v1'))), '^42501: ', 'sin membresía: 42501');
select matches(pg_temp.err($$select * from public.frecuencias_pendientes()$$), '^42501: ', 'frecuencias_pendientes: sin membresía, 42501');
select pg_temp.aux();
-- Pendientes (hoy = 28-dic-2026, semana 1 de 2027): vr y vr2 pagaron; vr3 está de baja.
select is((select count(*)::int from public.frecuencias_pendientes()), 0, 'hoy nadie debe: vr y vr2 pagaron, vr3 está de baja');
select set_config('test.hoy', '2027-02-01', true);
select is((select string_agg(placa || ' ' || titular || ' ' || gestion || '/' || semana || ' debe ' || debe, ';' order by placa) from public.frecuencias_pendientes()),
  '4001RAD Juan Pérez 2027/6 debe 4;4002RAD Juan Pérez 2027/6 debe 4;5001VOL Juan Pérez 2027/6 debe 5', 'el 1-feb-2027 (semana 6): los radiomóviles pagaron 2 de 6 y la volqueta 1');
select is((select count(*)::int from app.kardex_cobro where tipo = 'frecuencia_semanal' and vehiculo_id in (pg_temp.v('vr'), pg_temp.v('vr2')) and anulada_por is null), 4, 'las pagadas');
-- Quien pagó la semana actual pero debe anteriores sigue en la lista, y primero va quien más debe.
select lives_ok($$select pg_temp.fr(300, 'vr', array['2027-01-11']::date[], 54)$$, 'vr paga la más antigua que debe (3)');
select is((select string_agg(placa || ' debe ' || debe, ';' order by ordinality) from public.frecuencias_pendientes() with ordinality), '5001VOL debe 5;4002RAD debe 4;4001RAD debe 3', 'vr sigue pendiente con 3; va primero quien más debe');
select set_config('test.hoy', '2028-12-27', true);
select is((select string_agg(placa || ' ' || gestion || '/' || semana || ' debe ' || debe, ';' order by placa) from public.frecuencias_pendientes()),
  '4001RAD 2028/52 debe 101;4002RAD 2028/52 debe 102;5001VOL 2028/52 debe 103', 'el 27-dic-2028 no tiene semana: quien debe atrasadas sigue en la lista');
select is((select concat_ws(' ', count(*) filter (where s ? 'debe'), count(*) filter (where s ? 'orden'), min(s ->> 'lunes'), max(s ->> 'lunes'))
  from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('vr')) -> 'semanas') s), '101 1 2027-01-18 2029-01-01', 'y la ventanilla ofrece las mismas, más la siguiente');
select is((select count(*)::int from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('vr')) -> 'semanas') s where (s ->> 'actual')::boolean), 0, 'ni semana actual en la pantalla');
select matches(pg_temp.err($$select pg_temp.fr(50, 'vr', array['2028-12-25']::date[], 54)$$), '^P0001: la semana del 2028-12-25 aún no se puede cobrar', 'el lunes sin gestión no se cobra');
select matches(pg_temp.err($$select pg_temp.niv(50, 'v2', 2029, 90)$$), '^P0001: solo se pueden nivelar gestiones anteriores a la 2029, no la 2029', 'se nivela cualquier gestión anterior a la que se cobra');
select matches(pg_temp.err($$select pg_temp.fr(50, 'vr', array['2029-01-01']::date[], 54)$$), '^P0001: el vehículo 4001RAD debe la semana 4 de 2027', 'la semana 1 de 2029 no sale sin las atrasadas, la más antigua primero');
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('vr'), 2027, 49, false, null); -- radiomóvil: hasta 52
select public.guardar_hojas_previas(pg_temp.v('vr'), 2028, 52, false, null);
select pg_temp.aux();
select lives_ok($$select pg_temp.fr(50, 'vr', array['2029-01-01']::date[], 54)$$, 'con 2027 y 2028 al día, la semana 1 de 2029 (lunes 1-ene) sí');
select set_config('test.hoy', '2026-12-28', true);
-- ultimos_cobros incluye lo nuevo (los hizo el AUX).
select is((select count(*)::int from public.ultimos_cobros(50) where grupo in (pg_temp.k(30), pg_temp.k(10), pg_temp.k(34))), 3, 'ultimos_cobros muestra nivelaciones y frecuencias');
select is((select recibos from public.ultimos_cobros(50) where grupo = pg_temp.k(10)), array['NV 000001'], 'con su serie');

-- ============================================================ aislamiento, inmutabilidad y auditoría
select pg_temp.admb();
set local role authenticated;
select is((select count(*)::int from app.kardex_cobro), 0, 'B no ve el kardex de cobros de A');
select is((select count(*)::int from app.hoja_previa), 0, 'ni sus hojas previas');
reset role;
select pg_temp.aux();
set local role authenticated;
select is((select count(*)::int from app.hoja_previa), 0, 'AUX no lee las hojas previas (solo CON y ADM)');
select ok((select count(*)::int from app.kardex_cobro) > 0, 'AUX ve el kardex de sus propios recibos');
reset role;
select pg_temp.con();
set local role authenticated;
select ok((select count(*)::int from app.hoja_previa) > 0, 'CON lee las hojas previas');
reset role;
select matches(pg_temp.err($$update app.kardex_cobro set cantidad = 9$$), '^P0001: el kardex de cobros lo escribe el sistema', 'no se edita ni por SQL directo');
select matches(pg_temp.err($$update app.kardex_cobro set anulada_por = operacion_id where anulada_por is null$$), '^(P0001|23514): ', 'ni se anula a mano');
select matches(pg_temp.err($$delete from app.kardex_cobro$$), '^P0001: el kardex de cobros lo escribe el sistema', 'no se borra');
select matches(pg_temp.err($$truncate app.kardex_cobro$$), '^(P0001|42501): ', 'ni se trunca');
select matches(pg_temp.err(format($$insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, cantidad)
  select org_id, id, vehiculo_id, 'nivelacion', 2026, 1 from app.operacion limit 1$$)), '^P0001: el kardex de cobros lo escribe el sistema', 'ni se inserta a mano');
select is((select count(*)::int from app.audit_log where tabla = 'kardex_cobro'), 0, 'y no deja filas en la bitácora');

-- ============================================================ usos de concepto
select pg_temp.adm();
select matches(pg_temp.err($$select public.fijar_uso_concepto('nivelacion', 'LIBRE')$$), '^P0001: el uso hoja exige un concepto de ingreso', 'la nivelación en un concepto de importe libre: mensaje claro');
select matches(pg_temp.err($$select public.fijar_uso_concepto('frecuencia_semanal', 'FRVOL')$$), '^P0001: el concepto FRVOL ya tiene el uso frecuencia_camioneta: quítalo primero', 'un concepto con otro uso no se pisa en silencio');
select is((select uso from app.concepto where codigo = 'FRVOL'), 'frecuencia_camioneta', 'y conserva el suyo');
select lives_ok($$select public.fijar_uso_concepto('frecuencia_camioneta', null)$$, 'quitado el uso anterior');
select lives_ok($$select public.fijar_uso_concepto('frecuencia_semanal', 'FRVOL')$$, 'se puede mover un uso a otro concepto');
select is((select uso from app.concepto where codigo = 'FRSEM'), null, 'el anterior lo pierde');
select lives_ok($$select public.fijar_uso_concepto('frecuencia_semanal', null)$$, 'se quita');
select lives_ok($$select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM')$$, 'y se devuelve');
select lives_ok($$select public.fijar_uso_concepto('frecuencia_camioneta', 'FRVOL')$$, 'junto con el de volquetas');
select matches(pg_temp.err($$select public.fijar_uso_concepto('frecuencia_volqueta', 'FRVOL')$$), '^P0001: uso inválido', 'el uso semanal de volquetas ya no existe');
select matches(pg_temp.err($$select public.fijar_uso_concepto('otro', 'HOJA')$$), '^P0001: uso inválido', 'uso inválido');

-- ============================================================ revisión: anular, 52, placa repetida, calendario
select pg_temp.adm();
insert into ids select 'w' || n, public.registrar_vehiculo('W' || n, 'hoja_ruta', null, '700' || n || 'ABC', (select v from ids where k = 'juan'), date '2026-12-01') from generate_series(1, 9) n;
insert into ids select 'w10', public.registrar_vehiculo('W10', 'hoja_ruta', null, '7010ABC', (select v from ids where k = 'juan'), date '2026-12-01');
update app.vehiculo set created_at = '2026-01-15' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo ~ '^W';
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v(k), 2026, h, false, null) from (values ('w1', 40), ('w3', 40), ('w9', 52), ('w8', 52)) t (k, h);
select public.guardar_hojas_previas(pg_temp.v('w7'), 2026, 0, true, 'fixture');
select public.guardar_hojas_previas(pg_temp.v('w7'), 2027, 51, false, null);
-- Anular una nivelación con hojas vivas de la gestión siguiente deja saltado el bloqueo: se rechaza.
select pg_temp.aux();
select lives_ok($$select pg_temp.niv(200, 'w1', 2026, 720)$$, 'w1 nivela 2026 (8 hojas)');
select lives_ok($$select pg_temp.cob(201, 'w1', array['2026-12-28']::date[], 90)$$, 'y compra la primera de 2027');
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.anular(200)$$), '^P0001: no se puede anular: a la gestión 2026 del vehículo le faltarían 8 hojas y ya compró hojas de la gestión 2027; anula primero esas hojas de 2027',
  'no se anula la nivelación mientras haya hojas vivas de 2027');
select is(pg_temp.f('w1', 2026), 'al_dia:0:40:8', 'y la nivelación sigue viva');
select lives_ok($$select pg_temp.anular(201)$$, 'anulando antes la hoja de 2027');
select lives_ok($$select pg_temp.anular(200)$$, 'ya se anula la nivelación');
select is(pg_temp.f('w1', 2026), 'falta:8:40:0', 'y la gestión vuelve a faltar');
-- Recobrar una semana ya pagada con 51 previas: ya está pagada, no «pasarían de 52».
select pg_temp.aux();
select lives_ok($$select pg_temp.cob(210, 'w7', array['2026-12-28']::date[], 90)$$, 'w7: 51 previas + la semana 1 = 52');
select matches(pg_temp.err($$select pg_temp.cob(211, 'w7', array['2026-12-28']::date[], 90)$$), '^P0001: la semana 1 de 2027 ya está pagada \(HR ', 'recobrar la misma semana: ya está pagada');
-- Baja y alta con la misma placa no es un vehículo nuevo.
select pg_temp.adm();
select public.dar_baja_vehiculo(pg_temp.v('w10'), null, 'prueba');
select set_config('test.hoy', '2027-01-10', true);
insert into ids select 'w11', public.registrar_vehiculo('W11', 'hoja_ruta', null, '7010ABC', (select v from ids where k = 'juan'), date '2027-01-10');
select set_config('test.hoy', '2026-12-28', true);
update app.vehiculo set created_at = '2027-01-10' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'W11';
select is(pg_temp.f('w11', 2026), 'sin_datos:0:0:0', 'misma placa que un vehículo de la gestión: sin datos, no exento');
select is(pg_temp.f('vn', 2026), 'al_dia:0:0:0', 'un vehículo con placa nueva sigue exento');
-- Cargado tarde: su placa y su titular rigen desde antes del fin de 2026, aunque el registro sea de 2027.
select pg_temp.adm();
insert into ids select 'vt', public.registrar_vehiculo('VT', 'hoja_ruta', null, '7777TAR', (select v from ids where k = 'juan'), date '2026-12-01');
update app.vehiculo set created_at = '2027-01-10' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'VT';
select is(pg_temp.f('vt', 2026), 'sin_datos:0:0:0', 'un vehículo cargado tarde con placa vigente desde antes: sin datos, no exento');

-- Semana 52 (hoy = 22-dic-2027): cobrables 2027/52 y 2028/1.
select set_config('test.hoy', '2027-12-22', true);
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.cob(220, 'w3', array['2027-12-20']::date[], 90)$$), '^P0001: al vehículo 7003ABC le faltan 8 hojas de la gestión 2026: primero hay que nivelar', 'w3: hay que nivelar 2026');
select is(public.cobro_vehiculo(pg_temp.v('w3')) -> 'nivelacion' ->> 'gestion', '2026', 'cobro_vehiculo informa 2026, la que bloquea');
select lives_ok($$select pg_temp.niv(221, 'w3', 2026, 720)$$, 'y nivelar_hojas acepta 2026 aunque la última semana cobrable sea de 2028');
select lives_ok($$select pg_temp.cob(222, 'w3', array['2027-12-20']::date[], 90)$$, 'con 2026 al día se vende la semana 52 de 2027');
-- w9: 2026 al día y 2027 con 40: bloquea la venta de 2028, no la de 2027.
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('w9'), 2027, 40, false, null);
select pg_temp.aux();
select is((public.cobro_vehiculo(pg_temp.v('w9')) -> 'nivelacion' ->> 'gestion') || ' ' || (public.cobro_vehiculo(pg_temp.v('w9')) -> 'nivelacion' ->> 'bloquea'), '2027 true', 'w9: bloquea 2027 (la 2026 está al día)');
select matches(pg_temp.err($$select pg_temp.niv(223, 'w9', 2027, 720)$$), '^P0001: primero vende la hoja de la semana 52 de 2027', 'w9: con la semana 52 por vender no se nivela la gestión en curso');
select lives_ok($$select pg_temp.cob(2270, 'w9', array['2027-12-20']::date[], 90)$$, 'w9 compra la 52');
select lives_ok($$select pg_temp.niv(223, 'w9', 2027, 630)$$, 'w9 nivela las 7 que quedan de 2027');
select matches(pg_temp.err($$select pg_temp.niv(224, 'w9', 2028, 90)$$), '^P0001: solo se pueden nivelar gestiones anteriores a la 2028, no la 2028', 'con dos gestiones cobrables, hasta la anterior a la más nueva');
-- El tope de 52 cuenta las niveladas: w8 (52 previas de 2026) nivela 2027 con 0 previas y vende otra.
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('w8'), 2027, 0, false, null);
select pg_temp.aux();
select lives_ok($$select pg_temp.cob(2280, 'w8', array['2027-12-20']::date[], 90)$$, 'w8 compra la 52');
select lives_ok($$select pg_temp.niv(225, 'w8', 2027, 4590)$$, 'w8 nivela las 51 que quedan de 2027');
select matches(pg_temp.err($$select pg_temp.cob(226, 'w8', array['2027-12-13']::date[], 90)$$), '^P0001: las hojas previas, las niveladas y las vendidas de la gestión 2027 pasarían de 52', 'ya niveladas: otra hoja de 2027 pasaría de 52');
-- Una frecuencia semanal pagada impide mover el calendario de su gestión.
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('vr2'), 2027, 50, false, null);
select pg_temp.aux();
select lives_ok($$select pg_temp.fr(227, 'vr2', array['2027-12-27']::date[], 54)$$, 'vr2 (50 previas + 2 pagadas de 2027) paga la semana 1 de 2028');
select pg_temp.adm();
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2028, '2027-12-27')$$), '^P0001: ya hay frecuencias semanales vendidas en la gestión 2028', 'el calendario de 2028 ya no se mueve');
select set_config('test.hoy', '2026-12-28', true);

select * from finish();
rollback;
