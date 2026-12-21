-- Pantallas de nivelación y frecuencias: (1) en la semana 52 con 47 hojas la nivelación bloquea la 1 de 2027 pero no la 52, y (2) «Reimprimir» de un
-- cobro (recibos_de_grupo) sirve para hojas con ahorro, nivelación y frecuencias, y no cruza organizaciones. Hoy = 22-dic-2026 (semana 52 de 2026).
begin;
select plan(28);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2026-12-22'::date $$;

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
create function pg_temp.cob(p_k int, p_veh text, p_lunes date[], p_ahorro numeric, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.cobrar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, p_ahorro, p_total); perform pg_temp.flush(); return v; end $$;
create function pg_temp.niv(p_k int, p_veh text, p_g int, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.nivelar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), p_g, p_total); perform pg_temp.flush(); return v; end $$;
create function pg_temp.fr(p_k int, p_veh text, p_lunes date[], p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.cobrar_frecuencias(pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, p_total); perform pg_temp.flush(); return v; end $$;
create function pg_temp.fa(p_k int, p_veh text, p_g int, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb; begin v := public.cobrar_frecuencia_anual(pg_temp.k(p_k), pg_temp.v(p_veh), p_g, p_total); perform pg_temp.flush(); return v; end $$;
-- Series de los recibos de un cobro, en el orden que da recibos_de_grupo.
create function pg_temp.series(p_k int) returns text language sql as $$
  select string_agg(o.serie, ',' order by ord) from unnest(public.recibos_de_grupo(pg_temp.k(p_k))) with ordinality u(id, ord) join app.operacion o on o.id = u.id $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.adm();
select public.abrir_gestion(2025), public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false), ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'NV', 'FR']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRANU', 'Frecuencia anual', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON}');
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_tarifa('NIVEL', '2025-01-01', 90);
select public.guardar_tarifa('FRSEM', '2025-01-01', 50);
select public.guardar_tarifa('FRANU', '2025-01-01', 1200);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIVEL', 'FRSEM', 'FRANU']) c;
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
select public.fijar_uso_concepto('frecuencia_anual', 'FRANU');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'juan'), date '2026-12-01');
insert into ids select 'v2', public.registrar_vehiculo('V2', 'hoja_ruta', null, '1002ABC', (select v from ids where k = 'juan'), date '2026-12-01');
insert into ids select 'vr', public.registrar_vehiculo('VR', 'radio_movil', null, '4001RAD', (select v from ids where k = 'juan'), date '2026-12-01');
insert into ids select 'vv', public.registrar_vehiculo('VV', 'volqueta', null, '5001VOL', (select v from ids where k = 'juan'), date '2026-12-01');
update app.vehiculo set created_at = '2025-06-01' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('v1'), 2025, 0, true, 'fixture');
select public.guardar_hojas_previas(pg_temp.v('v1'), 2026, 47, false, null);
select public.guardar_hojas_previas(pg_temp.v('v2'), 2025, 0, true, 'fixture');
select public.guardar_hojas_previas(pg_temp.v('v2'), 2026, 40, false, null);
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
select pg_temp.aux();

-- ============================================================ semana 52 con 47 hojas
select is((select (public.cobro_vehiculo(pg_temp.v('v1')) -> 'nivelacion' ->> 'bloquea')::boolean), true, 'v1 con 47 hojas: cobro_vehiculo dice que la nivelación bloquea');
select is((select public.cobro_vehiculo(pg_temp.v('v1')) -> 'nivelacion' ->> 'gestion'), '2026', 'y se refiere a la gestión 2026: lo bloqueado es la primera hoja de 2027');
select is((select count(*)::int from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('v1')) -> 'semanas') s where s ->> 'gestion' = '2026' and s ->> 'recibo' is null and (s ->> 'actual')::boolean), 1, 'la 52 de 2026 llega como semana actual libre');
select matches(pg_temp.err($$select pg_temp.cob(1, 'v1', array['2026-12-28']::date[], null, 90)$$), '^P0001: al vehículo 1001ABC le faltan 1 hojas de la gestión 2026',
  'la 1 de 2027 sola se rechaza');
select lives_ok($$select pg_temp.cob(1, 'v1', array['2026-12-21']::date[], null, 90)$$, 'la 52 sola se vende sin nivelar');
select is((select count(*)::int from app.operacion o where o.grupo_id = pg_temp.k(1) and o.revierte_a is null), 1, 'y registró un solo recibo');
select is((select (public.cobro_vehiculo(pg_temp.v('v1')) -> 'nivelacion' ->> 'estado')), 'al_dia', 'v1 queda al día: 47 + la 52 = 48');
select is((select (public.cobro_vehiculo(pg_temp.v('v2')) -> 'nivelacion' ->> 'bloquea')::boolean), true, 'v2 con 40 hojas: bloquea');
select is((select public.cobro_vehiculo(pg_temp.v('v2')) -> 'nivelacion' ->> 'faltante'), '8', 'y le faltan 8');
select lives_ok($$select pg_temp.cob(2, 'v2', array['2026-12-21']::date[], null, 90)$$, 'v2: la 52 sola se vende sin nivelar (40 + 1 = 41: sigue faltando, pero la 52 es de 2026)');
select matches(pg_temp.err($$select pg_temp.cob(3, 'v2', array['2026-12-28']::date[], null, 90)$$), '^P0001: al vehículo 1002ABC le faltan 7 hojas de la gestión 2026', 'v2: la 1 de 2027 sigue bloqueada');

-- ============================================================ reimprimir: recibos_de_grupo
-- Hoja con ahorro (grupo 10), nivelación (11), frecuencia semanal (12), anual (13).
select lives_ok($$select pg_temp.cob(10, 'v1', array['2026-12-14']::date[], 10, 100)$$, 'una hoja de 2026 con ahorro de 10');
select lives_ok($$select pg_temp.niv(11, 'v2', 2026, 630)$$, 'v2 nivela 7 hojas');
select lives_ok($$select pg_temp.fr(12, 'vr', array['2026-12-21']::date[], 50)$$, 'una frecuencia semanal');
select pg_temp.con(); -- la frecuencia anual la cobran ADM y CON
select lives_ok($$select pg_temp.fa(13, 'vv', 2026, 1200)$$, 'una frecuencia anual');
select pg_temp.aux();
select is(pg_temp.series(10), 'HR,AH', 'hoja con ahorro: la hoja primero y el ahorro después');
select is(pg_temp.series(11), 'NV', 'nivelación: su recibo');
select is(pg_temp.series(12), 'FR', 'frecuencia semanal: su recibo');
select is(pg_temp.series(13), 'FR', 'frecuencia anual: su recibo');
select is((select jsonb_array_length(public.imprimir_recibos(public.recibos_de_grupo(pg_temp.k(11))))), 1, 'la nivelación se imprime de punta a punta');
select is((select jsonb_array_length(public.imprimir_recibos(public.recibos_de_grupo(pg_temp.k(13))))), 1, 'y la frecuencia anual');
-- Anular no agrega la anulación a la reimpresión.
select pg_temp.adm();
select app.anular_operacion((select o.id from app.operacion o where o.grupo_id = pg_temp.k(12) and o.revierte_a is null), '2026-12-22', 'prueba');
select is(pg_temp.series(12), 'FR', 'el cobro anulado se reimprime sin su anulación');
-- El uso del concepto cambia después de la venta: manda la fila del kardex.
select public.fijar_uso_concepto('nivelacion', null);
select is(pg_temp.series(11), 'NV', 'sin el uso «nivelacion», el cobro ya hecho sigue teniendo su recibo');
select is((select jsonb_array_length(public.imprimir_recibos(public.recibos_de_grupo(pg_temp.k(11))))), 1, 'y se imprime');
select matches(pg_temp.err($$select public.recibos_de_grupo('c0000000-0000-0000-0000-0000000000ff')$$), '^P0002: cobro no encontrado', 'grupo desconocido');
select pg_temp.admb();
select matches(pg_temp.err(format($$select public.recibos_de_grupo(%L)$$, pg_temp.k(11))), '^P0002: cobro no encontrado', 'otra organización no ve el grupo');
select pg_temp.sinrol();
select matches(pg_temp.err(format($$select public.recibos_de_grupo(%L)$$, pg_temp.k(11))), '^42501: ', 'sin membresía: 42501');
select ok(has_function_privilege('authenticated', 'public.recibos_de_grupo(uuid)', 'execute') and not has_function_privilege('anon', 'public.recibos_de_grupo(uuid)', 'execute'), 'solo authenticated ejecuta recibos_de_grupo');

select * from finish();
rollback;
