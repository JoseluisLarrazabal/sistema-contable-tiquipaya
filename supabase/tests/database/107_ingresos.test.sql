begin;
select plan(140);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'aux2-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nadie@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.aux2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.nadie() returns void language sql as $$ select pg_temp.como('c0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.hint(p text) returns text language plpgsql as $$
declare h text;
begin execute p; return 'ok'; exception when others then get stacked diagnostics h = pg_exception_hint; return h; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
grant execute on function pg_temp.err(text), pg_temp.hint(text), pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.aux2(), pg_temp.admb(), pg_temp.nadie(), pg_temp.flush() to authenticated;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from app.hoy('bbbbbbbb-0000-0000-0000-000000000001'))::int) y;
select public.configurar_serie('IN', 'IN', 0);
select public.guardar_concepto('LIBREB', 'Libre de B', 'ingreso_libre', 'IN', null, false, true);
insert into app.persona (org_id, codigo, nombre, tipo) values ('bbbbbbbb-0000-0000-0000-000000000001', 'B-001', 'Pedro de B', 'natural');
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from app.hoy('aaaaaaaa-0000-0000-0000-000000000001'))::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG', 'IN', 'MV', 'NV']) s;
select public.guardar_caja('CAJ', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_centro_costo('F1', 'Fondo uno', '2025-01-01');
select public.guardar_centro_costo('F2', 'Fondo dos', '2025-01-01');
-- Admitidos: AFIL (libre, ADM/CON), ALQ (libre con fondo F1), GARANT (exige persona), SALDO (aporte), PASIVO, REPO (tarifa, AUX), CARNET (tarifa 7,50 para AUX).
select public.guardar_concepto('AFIL', 'Afiliación', 'ingreso_restringido', 'IN', null, false, true);
select public.guardar_concepto('ALQ', 'Alquiler del salón', 'ingreso_libre', 'IN', 'F1', false, true);
select public.guardar_concepto('GARANT', 'Garantía de herramienta', 'garantia', 'IN', null, true, true);
select public.guardar_concepto('SALDO', 'Saldo inicial de caja', 'aporte_patrimonial', 'IN', null, false, true, true, '{ADM,CON}');
select public.guardar_concepto('PASIVO', 'Aporte de un tercero', 'pasivo_tercero', 'IN', null, false, true);
select public.guardar_concepto('REPO', 'Reposición de hoja', 'ingreso_restringido', 'MV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('CARNET', 'Carnet de socio', 'ingreso_restringido', 'MV', 'F1', false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('SOLOCON', 'Solo contabilidad', 'ingreso_restringido', 'MV', null, false, true, false, '{ADM,CON}');
select public.guardar_concepto('MINIMO', 'Cobro de diez centavos', 'ingreso_restringido', 'MV', null, false, true, false, '{ADM,CON,AUX}');
-- Rechazados: ahorro, material, cobro de deuda, egreso, traspaso, uso, serie HR, inactivo.
-- Con tarifa y fondo propio: una regla que reparte entre dos fondos (REPFON) y una que no lleva fondo (SINFON). Y tres de nombre difícil.
select public.guardar_concepto('REPFON', 'Cuota con reparto', 'ingreso_restringido', 'MV', 'F1', false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('SINFON', 'Cuota sin fondo en el libro', 'ingreso_restringido', 'MV', 'F1', false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NOMINV', 'Cuota' || chr(8203) || ' invisible', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_concepto('NOMLARGO', repeat('Largo ', 150), 'ingreso_libre', 'IN', null, false, true);
select public.guardar_concepto('NOMVACIO', chr(8203) || chr(12644), 'ingreso_libre', 'IN', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'IN', null, false, true);
select public.guardar_concepto('MATERIAL', 'Material de venta', 'material', 'MV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('CXC', 'Cobro de deuda', 'cobro_cxc', 'IN', null, false, true);
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'IN', null, false, true);
select public.guardar_concepto('HOJAU', 'Hoja con uso', 'ingreso_restringido', 'MV', null, false, true, false, '{ADM,CON}');
select public.guardar_concepto('LIBRE_HR', 'Libre en serie HR', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('VIEJO', 'Concepto inactivo', 'ingreso_libre', 'IN', null, false, false);
select pg_temp.con(); -- otra rama deja guardar_tarifa solo para CON
select public.guardar_tarifa('REPO', '2025-01-01', 25);
select public.guardar_tarifa('CARNET', '2025-01-01', 7.5);
select public.guardar_tarifa('SOLOCON', '2025-01-01', 40);
select public.guardar_tarifa('MINIMO', '2025-01-01', 0.10);
select public.guardar_tarifa('MATERIAL', '2025-01-01', 5);
select public.guardar_tarifa('HOJAU', '2025-01-01', 90);
select public.guardar_tarifa('REPFON', '2025-01-01', 10);
select public.guardar_tarifa('SINFON', '2025-01-01', 5);
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJAU');
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['AFIL', 'GARANT', 'SALDO', 'PASIVO', 'REPO', 'SOLOCON', 'MINIMO', 'SINFON', 'NOMINV', 'NOMLARGO', 'NOMVACIO']) c;
-- ALQ y CARNET llevan el fondo al libro; REPFON lo reparte entre F1 y F2 (la regla manda sobre el fondo del concepto).
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondo":true}]')
from unnest(array['ALQ', 'CARNET']) c;
select public.guardar_regla('REPFON', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"F1","importe":6},{"fondo":"F2","importe":4}]}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'maria', public.guardar_persona(null, 'S-002', 'María Gómez', '7654321', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'juan'), date '2025-06-01');
insert into ids select 'v2', public.registrar_vehiculo('V2', 'hoja_ruta', null, '1002ABC', (select v from ids where k = 'maria'), date '2025-06-01');
insert into ids select 'vbaja', public.registrar_vehiculo('VBAJA', 'hoja_ruta', null, '1003ABC', (select v from ids where k = 'juan'), date '2025-06-01');
insert into ids select 'v3', public.registrar_vehiculo('V3', 'hoja_ruta', null, '1005ABC', (select v from ids where k = 'maria'), date '2025-06-01');
select public.dar_baja_vehiculo((select v from ids where k = 'vbaja'), null, 'prueba');
select public.registrar_vehiculo('VSIN', 'hoja_ruta', null, '1004ABC', (select v from ids where k = 'juan'), date '2025-06-01');
insert into ids select 'vsin', id from app.vehiculo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'VSIN';
insert into ids select 'pb', id from app.persona where org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on function pg_temp.v(text) to authenticated;

create temp table res (k text primary key, r jsonb);
grant all on res to authenticated;
create function pg_temp.r(p text) returns jsonb language sql as $$ select r from res where k = p $$;
-- Registra un ingreso con una clave y guarda el resultado bajo ella.
create function pg_temp.ing(p_k text, p_datos jsonb, p_acep boolean default false) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_ingreso(p_k, p_datos, p_acep);
  insert into res values (p_k, v) on conflict (k) do update set r = excluded.r;
  return v;
end $$;
-- Datos de la pantalla: «fondo» siempre va (null = sin fondo).
create function pg_temp.d(p_conc text, p_imp numeric, p_pag jsonb default '{"pagador":"Taller Mecánico Uno"}', p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('concepto', p_conc, 'importe', p_imp, 'fondo', case p_conc when 'ALQ' then 'F1' when 'CARNET' then 'F1' when 'REPFON' then 'F1' when 'SINFON' then 'F1' end) || p_pag || p_extra $$;
create function pg_temp.veh(p text) returns jsonb language sql as $$ select jsonb_build_object('vehiculo_id', pg_temp.v(p)) $$;
create function pg_temp.hoy() returns date language sql security definer as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
create function pg_temp.n_in() returns int language sql security definer as $$
  select count(*)::int from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and serie in ('IN', 'MV') and revierte_a is null $$;
create function pg_temp.saldo() returns numeric language sql security definer as $$
  select app.caja_saldo(org_id, id) from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'CAJ' $$;
create function pg_temp.nimp(p uuid) returns int language sql security definer as $$ select count(*)::int from app.impresion where operacion_id = p $$;
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; '), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum((case when o.revierte_a is null then 1 else -1 end) * (case o.sentido when 'entrada' then o.total else -o.total end)), 0) from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id
       and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where s.ops <> s.mayor $$;
create function pg_temp.nfondos(p uuid) returns int language sql security definer as $$
  select count(distinct l.centro_costo_id)::int from app.asiento a join app.asiento_linea l on l.asiento_id = a.id where a.operacion_id = p $$;
create function pg_temp.glosa(p uuid) returns text language sql security definer as $$ select glosa from app.operacion_detalle where operacion_id = p $$;
create function pg_temp.pagador(p uuid) returns text language sql security definer as $$ select beneficiario from app.operacion_detalle where operacion_id = p $$;
grant execute on all functions in schema pg_temp to authenticated;

-- ============================================================ estructura
select ok((select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute') and not has_function_privilege('public', f, 'execute'))
  from unnest(array['public.registrar_ingreso(text, jsonb, boolean)', 'public.ingreso_por_clave(text)', 'public.ingresos_de_hoy()']) f), 'las RPC de ingresos: solo authenticated');

-- ============================================================ registra y numera (CON, concepto de importe libre)
set local role authenticated;
select pg_temp.con();
select throws_ok($$select public.registrar_ingreso('x', pg_temp.d('AFIL', 50), null)$$, 'P0001', 'p_aceptar_duplicado no puede ser nulo', 'p_aceptar_duplicado nulo se rechaza');
select is((pg_temp.ing('i1', pg_temp.d('AFIL', 50)) ->> 'numero')::int, 1, 'CON registra el primer ingreso: IN 1');
select is((pg_temp.r('i1') ->> 'serie') || '/' || (pg_temp.r('i1') ->> 'total') || '/' || (pg_temp.r('i1') ->> 'duplicado'), 'IN/50.00/false', 'serie, total y no duplicado');
select is(pg_temp.saldo(), 50::numeric, 'la caja sube 50 (entrada contabilizada)');
select results_eq($$select d.beneficiario, d.glosa, d.respaldo from app.operacion_detalle d where d.operacion_id = (pg_temp.r('i1') ->> 'operacion_id')::uuid$$,
  $$values ('Taller Mecánico Uno'::text, 'Afiliación'::text, null::text)$$, 'el pagador se guarda; la glosa vacía queda con el nombre del concepto');
select is((select o.fecha from app.operacion o where o.id = (pg_temp.r('i1') ->> 'operacion_id')::uuid), pg_temp.hoy(), 'la fecha es app.hoy()');
select is((pg_temp.ing('i2', pg_temp.d('SALDO', 1000, '{"pagador":"Saldo del sistema anterior"}', '{"glosa":"Saldo inicial\ncon salto","respaldo":"Acta 1"}')) ->> 'numero')::int, 2, 'saldo inicial (aporte patrimonial) de importe libre');
select is((select d.glosa || '/' || d.respaldo from app.operacion_detalle d where d.operacion_id = (pg_temp.r('i2') ->> 'operacion_id')::uuid), E'Saldo inicial\ncon salto/Acta 1', 'glosa con salto de línea y respaldo opcional');
select is((pg_temp.ing('i3', pg_temp.d('ALQ', 120, '{"pagador":"Club Deportivo"}')) ->> 'total')::numeric, 120::numeric, 'concepto con fondo y la pantalla envía el fondo');
select is((select l.centro_costo_id = (select id from app.centro_costo where codigo = 'F1' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') from app.operacion_linea l where l.operacion_id = (pg_temp.r('i3') ->> 'operacion_id')::uuid), true, 'la línea lleva el fondo');
select is((pg_temp.ing('i4', pg_temp.d('PASIVO', 30, '{"pagador":"Tercero Uno"}')) ->> 'serie'), 'IN', 'pasivo de tercero se admite');
select is((pg_temp.ing('i5', pg_temp.d('GARANT', 200, pg_temp.veh('v1'))) ->> 'serie'), 'IN', 'garantía se admite (exige persona: el vehículo la da)');
select is((pg_temp.ing('i6', pg_temp.d('AFIL', 0.10, '{"pagador":"Diez centavos"}')) ->> 'total')::numeric, 0.10::numeric, 'importe mínimo 0,10 se registra');

-- ============================================================ tarifa, vehículo y titular
select pg_temp.aux();
select is((pg_temp.ing('t1', pg_temp.d('REPO', 50, pg_temp.veh('v1'), '{"cantidad":2}')) ->> 'total')::numeric, 50::numeric, 'AUX cobra 2 reposiciones: 2 × 25 = 50');
select results_eq($$select o.vehiculo_id, o.persona_id, o.serie from app.operacion o where o.id = (pg_temp.r('t1') ->> 'operacion_id')::uuid$$,
  $$select pg_temp.v('v1'), pg_temp.v('juan'), 'MV'::text$$, 'con vehículo la operación guarda vehículo y titular (serie MV)');
select is((select l.cantidad || '/' || l.precio || '/' || l.importe from app.operacion_linea l where l.operacion_id = (pg_temp.r('t1') ->> 'operacion_id')::uuid), '2.0000/25.00/50.00', 'cantidad, precio de la tarifa e importe');
select is(pg_temp.pagador((pg_temp.r('t1') ->> 'operacion_id')::uuid), 'Juan Pérez', 'el pagador es el titular del vehículo');
select is((pg_temp.ing('t2', pg_temp.d('CARNET', 7.5, '{"persona_id":"x"}'::jsonb || jsonb_build_object('persona_id', pg_temp.v('maria')), '{"fondo":"F1"}')) ->> 'total')::numeric, 7.5::numeric, 'AUX cobra a una persona registrada, con el fondo del concepto');
select is(pg_temp.err($$select public.registrar_ingreso('t3', pg_temp.d('REPO', 20, pg_temp.veh('v2')))$$), 'P0001: la tarifa de Reposición de hoja cambió: ahora son Bs 25.00 por unidad (total Bs 25.00). Recarga los datos y vuelve a registrar', 'importe distinto de la tarifa: se rechaza');
select is(pg_temp.hint($$select public.registrar_ingreso('t3', pg_temp.d('REPO', 20, pg_temp.veh('v2')))$$), 'recargar', 'con el hint «recargar»');
select is(pg_temp.err($$select public.registrar_ingreso('t4', pg_temp.d('REPO', 25, pg_temp.veh('v2'), '{"cantidad":2}'))$$) like 'P0001: la tarifa%', true, 'cantidad 2 con el total de 1: se rechaza');
select is(pg_temp.err($$select public.registrar_ingreso('t5', pg_temp.d('MINIMO', 0.10, pg_temp.veh('v2')))$$), 'ok', 'tarifa de 0,10: se registra');
select is(pg_temp.err($$select public.registrar_ingreso('t6', pg_temp.d('REPO', 25, pg_temp.veh('vbaja')))$$) like 'P0001: el vehículo % está dado de baja', true, 'vehículo de baja: se rechaza');
reset role;
-- Un vehículo sin titular vigente (se cierra su titularidad a mano, como superusuario).
alter table app.titularidad disable trigger user;
update app.titularidad set vigente_hasta = vigente_desde where vehiculo_id = (select v from ids where k = 'vsin');
alter table app.titularidad enable trigger user;
set local role authenticated;
select pg_temp.aux();
select is(pg_temp.err($$select public.registrar_ingreso('t7', pg_temp.d('REPO', 25, pg_temp.veh('vsin')))$$), 'P0001: el vehículo 1004ABC no tiene titular vigente', 'vehículo sin titular: se rechaza con su placa');
select is(pg_temp.err(format($$select public.registrar_ingreso('t8', pg_temp.d('REPO', 25, jsonb_build_object('vehiculo_id', %L)))$$, gen_random_uuid())), 'P0002: vehículo no encontrado', 'vehículo inexistente');
select is(pg_temp.err(format($$select public.registrar_ingreso('t9', pg_temp.d('REPO', 25, jsonb_build_object('persona_id', %L)))$$, pg_temp.v('pb'))), 'P0002: persona no encontrada', 'persona de otra org: no existe');

-- ============================================================ quién cobra qué (rol y naturaleza)
select is(pg_temp.err($$select public.registrar_ingreso('r1', pg_temp.d('AFIL', 50))$$), '42501: tu rol no está habilitado para el concepto AFIL', 'AUX no cobra un concepto de importe libre');
select is(pg_temp.err($$select public.registrar_ingreso('r2', pg_temp.d('SOLOCON', 40, pg_temp.veh('v1')))$$), '42501: tu rol no está habilitado para el concepto SOLOCON', 'AUX no cobra un concepto que no le habilitaron');
select pg_temp.con();
select is(pg_temp.err($$select public.registrar_ingreso('r3', pg_temp.d('SOLOCON', 40, pg_temp.veh('v1')))$$), 'ok', 'CON sí cobra ese concepto con tarifa');
select is(pg_temp.err($$select public.registrar_ingreso('r4', pg_temp.d('AHORRO', 5))$$) like 'P0001: el concepto AHORRO no se cobra aquí%', true, 'ahorro: tiene su propia caja y recibo');
select is(pg_temp.err($$select public.registrar_ingreso('r5', pg_temp.d('MATERIAL', 5))$$) like 'P0001: el concepto MATERIAL no se cobra aquí%', true, 'material: descuenta existencias');
select is(pg_temp.err($$select public.registrar_ingreso('r6', pg_temp.d('CXC', 5))$$) like 'P0001: el concepto CXC no se cobra aquí%', true, 'cobro de deuda: se aplica a la deuda');
select is(pg_temp.err($$select public.registrar_ingreso('r7', pg_temp.d('EGRESO', 5))$$) like 'P0001: el concepto EGRESO no se cobra aquí%', true, 'egreso: tiene su pantalla');
select is(pg_temp.err($$select public.registrar_ingreso('r8', pg_temp.d('TRASP', 5))$$) like 'P0001: el concepto TRASP no se cobra aquí%', true, 'traspaso: tiene su pantalla');
select is(pg_temp.err($$select public.registrar_ingreso('r9', pg_temp.d('HOJAU', 90))$$) like 'P0001: el concepto HOJAU no se cobra aquí%', true, 'concepto con uso (hoja, nivelación, frecuencia): se cobra en /cobrar');
select is(pg_temp.err($$select public.registrar_ingreso('r10', pg_temp.d('LIBRE_HR', 5))$$) like 'P0001: el concepto LIBRE_HR no se cobra aquí%', true, 'serie HR: no se emite desde aquí');
select is(pg_temp.hint($$select public.registrar_ingreso('r11', pg_temp.d('VIEJO', 5))$$), 'recargar', 'concepto inactivo: hint «recargar»');
select is(pg_temp.err($$select public.registrar_ingreso('r12', pg_temp.d('NOEXISTE', 5))$$), 'P0002: concepto NOEXISTE no encontrado', 'concepto inexistente');
select is(pg_temp.err($$select public.registrar_ingreso('r13', pg_temp.d('AFIL', 5, '{"pagador":"X"}', '{"cantidad":2}'))$$) like 'P0001: el concepto AFIL es de importe libre%', true, 'importe libre: la cantidad es 1');

-- ============================================================ el fondo: lo que la persona vio
select is(pg_temp.hint($$select public.registrar_ingreso('f1', jsonb_build_object('concepto', 'ALQ', 'importe', 10, 'pagador', 'Club'))$$), 'recargar', 'el concepto tiene fondo y no se envió: recargar');
select is(pg_temp.err($$select public.registrar_ingreso('f2', pg_temp.d('ALQ', 10, '{"pagador":"Club"}', '{"fondo":"F2"}'))$$), 'ok', 'CON puede elegir otro fondo');
select is(pg_temp.err($$select public.registrar_ingreso('f3', pg_temp.d('ALQ', 10, '{"pagador":"Club Dos"}', '{"fondo":"ZZ"}'))$$), 'P0002: fondo no encontrado', 'fondo inexistente');
-- Con tarifa nadie elige fondo (ni CON): el del concepto, el que vio la persona.
select is(pg_temp.hint($$select public.registrar_ingreso('fx1', pg_temp.d('CARNET', 7.5, '{"pagador":"Ana Fondo"}', '{"fondo":"F2"}'))$$), 'recargar', 'CON con un fondo distinto en un concepto con tarifa: recargar');
select is(pg_temp.hint($$select public.registrar_ingreso('fx2', pg_temp.d('CARNET', 7.5, '{"pagador":"Ana Fondo"}', '{"fondo":null}'))$$), 'recargar', 'CON sin el fondo del concepto con tarifa: recargar');
select is((pg_temp.ing('fx3', pg_temp.d('CARNET', 7.5, '{"pagador":"Ana Fondo"}')) ->> 'total')::numeric, 7.5::numeric, 'CON con el fondo del concepto con tarifa: se registra');
select is(pg_temp.hint($$select public.registrar_ingreso('fx4', pg_temp.d('SOLOCON', 40, '{"pagador":"Ana Fondo"}', '{"fondo":"F1"}'))$$), 'recargar', 'concepto con tarifa y sin fondo: un fondo inventado también se recarga');
select is((pg_temp.ing('rf1', pg_temp.d('REPFON', 20, '{"pagador":"Cliente Reparto"}', '{"cantidad":2}')) ->> 'total')::numeric, 20::numeric, 'concepto con tarifa, fondo propio y una regla que reparte entre F1 y F2');
select is(pg_temp.nfondos((pg_temp.r('rf1') ->> 'operacion_id')::uuid), 2, 'el asiento reparte entre dos fondos');
select is((pg_temp.ing('rf2', pg_temp.d('SINFON', 5, '{"pagador":"Cliente Sin Fondo"}')) ->> 'total')::numeric, 5::numeric, 'concepto con fondo propio y una regla que no lleva fondo al libro');
select is(pg_temp.nfondos((pg_temp.r('rf2') ->> 'operacion_id')::uuid), 0, 'el asiento no usa ningún fondo');
select pg_temp.aux();
select is(pg_temp.hint($$select public.registrar_ingreso('f4', pg_temp.d('REPO', 25, pg_temp.veh('v2'), '{"fondo":"F2"}'))$$), 'recargar', 'AUX con un fondo que el concepto no tiene: recargar');
select is(pg_temp.hint($$select public.registrar_ingreso('f5', pg_temp.d('CARNET', 7.5, pg_temp.veh('v2'), '{"fondo":null}'))$$), 'recargar', 'AUX sin el fondo del concepto: recargar');

-- ============================================================ el pagador y los textos
select pg_temp.con();
select is(pg_temp.err($$select public.registrar_ingreso('p1', jsonb_build_object('concepto', 'AFIL', 'importe', 5, 'fondo', null))$$), 'P0001: indica quién paga: un vehículo, una persona registrada o un nombre, una sola de las tres', 'sin pagador');
select is(pg_temp.err($$select public.registrar_ingreso('p2', pg_temp.d('AFIL', 5, pg_temp.veh('v1'), '{"pagador":"Ana"}'))$$), 'P0001: indica quién paga: un vehículo, una persona registrada o un nombre, una sola de las tres', 'vehículo y nombre a la vez');
select is(pg_temp.err($$select public.registrar_ingreso('p3', pg_temp.d('GARANT', 5, '{"pagador":"Ana"}'))$$), 'P0001: el concepto GARANT exige una persona registrada: elige un socio o un vehículo', 'el concepto exige persona y el nombre no alcanza');
select is(pg_temp.err($$select public.registrar_ingreso('p4', pg_temp.d('AFIL', 5, jsonb_build_object('pagador', 'Ana' || chr(8238) || 'x')))$$) like 'P0001: el pagador contiene caracteres no permitidos%', true, 'pagador con bidi');
select is(pg_temp.err($$select public.registrar_ingreso('p5', pg_temp.d('AFIL', 5, '{"pagador":"Ana"}', jsonb_build_object('glosa', 'a' || chr(8203) || 'b')))$$) like 'P0001: la glosa contiene caracteres no permitidos%', true, 'glosa con carácter de ancho cero');
select is(pg_temp.err($$select public.registrar_ingreso('p6', pg_temp.d('AFIL', 5, '{"pagador":"Ana"}', jsonb_build_object('respaldo', 'r' || chr(173))))$$) like 'P0001: el respaldo contiene caracteres no permitidos%', true, 'respaldo con guion blando');
select is(pg_temp.err($$select public.registrar_ingreso('p7', pg_temp.d('AFIL', 5, jsonb_build_object('pagador', chr(12644))))$$) like 'P0001: el pagador contiene caracteres no permitidos%', true, 'pagador de relleno hangul (invisible)');
select is(pg_temp.err($$select public.registrar_ingreso('p8', pg_temp.d('AFIL', 5, '{"pagador":"   "}'))$$) like 'P0001: indica quién paga%', true, 'pagador en blanco = sin pagador');

-- ============================================================ importe, cantidad y forma
select is(pg_temp.err($$select public.registrar_ingreso('m1', pg_temp.d('AFIL', 0.09))$$), 'P0001: el importe mínimo es 0,10: el recibo no podría escribirlo en letras', 'por debajo de 0,10 no se registra');
select is(pg_temp.err($$select public.registrar_ingreso('m2', pg_temp.d('AFIL', 1000000))$$) like 'P0001: el importe máximo es 999.999,99%', true, 'por encima de 999.999,99 no se registra');
select is(pg_temp.err($$select public.registrar_ingreso('m3', pg_temp.d('AFIL', 0))$$), 'P0001: el importe debe ser mayor que cero', 'cero');
select is(pg_temp.err($$select public.registrar_ingreso('m4', pg_temp.d('REPO', 25, pg_temp.veh('v2'), '{"cantidad":0}'))$$), 'P0001: la cantidad debe ser un entero de 1 a 999', 'cantidad 0');
select is(pg_temp.err($$select public.registrar_ingreso('m5', pg_temp.d('REPO', 25, pg_temp.veh('v2'), '{"cantidad":1000}'))$$), 'P0001: la cantidad debe ser un entero de 1 a 999', 'cantidad 1000');
select is(pg_temp.err($$select public.registrar_ingreso('m6', pg_temp.d('REPO', 25, pg_temp.veh('v2'), '{"cantidad":1.5}'))$$), 'P0001: cantidad admite como máximo 0 decimales', 'cantidad con decimales');
select is(pg_temp.err($$select public.registrar_ingreso('m7', jsonb_build_object('concepto', 'AFIL', 'pagador', 'Ana', 'fondo', null))$$), 'P0001: el importe debe ser mayor que cero', 'sin importe');
select is(pg_temp.err($$select public.registrar_ingreso('m8', pg_temp.d('AFIL', 5, '{"pagador":"Ana"}', '{"caja":"OTRA"}'))$$), 'P0001: La caja OTRA no es una caja general en bolivianos. Recarga la página y vuelve a intentar.', 'la caja que se envía se comprueba');
select is(pg_temp.err($$select public.registrar_ingreso(' ', pg_temp.d('AFIL', 5))$$), 'P0001: la clave es obligatoria (texto de hasta 80 caracteres)', 'clave en blanco');
select is(pg_temp.err($$select public.registrar_ingreso('m9', '[]'::jsonb)$$), 'P0001: los datos del ingreso deben ser un objeto', 'datos que no son un objeto');

-- ============================================================ idempotencia
select is(pg_temp.ing('i1', pg_temp.d('AFIL', 50)) = pg_temp.r('i1'), true, 'la misma clave y los mismos datos devuelven el mismo recibo');
select is(pg_temp.n_in(), (select count(*)::int from app.operacion where serie in ('IN', 'MV') and revierte_a is null), 'sin duplicar (contado desde dentro)');
select is(pg_temp.err($$select public.registrar_ingreso('i1', pg_temp.d('AFIL', 51))$$), 'P0001: la clave i1 ya se usó con otros datos', 'la misma clave con otro importe se rechaza');
select is(pg_temp.err($$select public.registrar_ingreso('i1', pg_temp.d('AFIL', 50, '{"pagador":"Otro"}'))$$), 'P0001: la clave i1 ya se usó con otros datos', 'la misma clave con otro pagador se rechaza');
select pg_temp.adm();
select is(pg_temp.err($$select public.registrar_ingreso('i1', pg_temp.d('AFIL', 50))$$), 'P0001: la clave i1 ya se usó con otros datos', 'la clave de otro usuario no devuelve su recibo');
select is(public.ingreso_por_clave('i1'), null::jsonb, 'ingreso_por_clave de otro usuario: null');
select pg_temp.con();
select is((public.ingreso_por_clave('i1') ->> 'numero')::int, 1, 'ingreso_por_clave devuelve el recibo propio');
select is(public.ingreso_por_clave('no-existe'), null::jsonb, 'una clave que no se usó: null');
select is(pg_temp.err($$select public.ingreso_por_clave(' ')$$), 'P0001: la clave es obligatoria (texto de hasta 80 caracteres)', 'ingreso_por_clave valida la clave');
select pg_temp.aux();
select is((pg_temp.ing('t1', pg_temp.d('REPO', 50, pg_temp.veh('v1'), '{"cantidad":2}')) ->> 'numero') = (pg_temp.r('t1') ->> 'numero'), true, 'el reintento de AUX devuelve el mismo recibo');

-- ============================================================ posible duplicado
select pg_temp.con();
select is((pg_temp.ing('d1', pg_temp.d('AFIL', 50, '{"pagador":"Taller Mecánico Uno"}')) ->> 'duplicado')::boolean, true, 'mismo día, concepto y pagador (nombre): aviso de duplicado');
select is(pg_temp.r('d1') #>> '{previo,numero}', '1', 'el aviso trae el recibo previo');
select is(pg_temp.r('d1') #>> '{previo,creado_por_email}', 'con-a@test.local', 'y quién lo registró');
select is((select count(*)::int from app.operacion where idempotency_key = 'ingreso:d1'), 0, 'el aviso no registra nada');
select is((pg_temp.ing('d2', pg_temp.d('AFIL', 50, '{"pagador":" TALLER mecanico   uno "}')) ->> 'duplicado')::boolean, true, 'sin mayúsculas, acentos ni espacios de más: también');
select is((pg_temp.ing('d3', pg_temp.d('AFIL', 50, '{"pagador":"Otro Taller"}')) ->> 'duplicado')::boolean, false, 'otro pagador: no es duplicado');
select is((pg_temp.ing('d4', pg_temp.d('AFIL', 50, '{"pagador":"Taller Mecánico Uno"}'), true) ->> 'duplicado')::boolean, false, 'con p_aceptar_duplicado se registra');
select is((pg_temp.ing('d5', pg_temp.d('REPO', 25, pg_temp.veh('v1'))) ->> 'duplicado')::boolean, true, 'mismo vehículo y concepto que el cobro de AUX (t1): aviso');
select is((pg_temp.ing('d6', pg_temp.d('REPO', 25, pg_temp.veh('v2'))) ->> 'duplicado')::boolean, false, 'otro vehículo: no es duplicado');

select is((pg_temp.ing('d8', pg_temp.d('REPO', 25, pg_temp.veh('v3'))) ->> 'duplicado')::boolean, true, 'otro vehículo de la misma persona (v2 y v3 son de María): aviso');
select is((pg_temp.ing('d9', pg_temp.d('REPO', 25, jsonb_build_object('persona_id', pg_temp.v('maria')))) ->> 'duplicado')::boolean, true, 'la misma persona sin vehículo: aviso');
select is((pg_temp.ing('d10', pg_temp.d('CARNET', 7.5, pg_temp.veh('v3'))) ->> 'duplicado')::boolean, true, 'cobrado a la persona (t2) y ahora por un vehículo suyo: aviso');
select is((pg_temp.ing('d11', pg_temp.d('CARNET', 7.5, pg_temp.veh('v1'))) ->> 'duplicado')::boolean, false, 'el vehículo de otra persona: no es duplicado');
select is((pg_temp.ing('d12', pg_temp.d('REPO', 25, jsonb_build_object('persona_id', pg_temp.v('maria'))), true) ->> 'duplicado')::boolean, false, 'sigue siendo un aviso que se acepta');

-- ============================================================ la misma clave con otro fondo
select is(pg_temp.err($$select public.registrar_ingreso('i3', pg_temp.d('ALQ', 120, '{"pagador":"Club Deportivo"}', '{"fondo":"F2"}'))$$), 'P0001: la clave i3 ya se usó con otros datos', 'la misma clave con otro fondo se rechaza');
select is((pg_temp.ing('i3', pg_temp.d('ALQ', 120, '{"pagador":"Club Deportivo"}')) = pg_temp.r('i3')), true, 'con el mismo fondo devuelve el mismo recibo');

-- ============================================================ ingresos anulados
select is((pg_temp.ing('x1', pg_temp.d('AFIL', 33, '{"pagador":"Pagador Anulado"}')) ->> 'duplicado')::boolean, false, 'un ingreso que luego se anula');
reset role;
select app.anular_operacion((pg_temp.r('x1') ->> 'operacion_id')::uuid, pg_temp.hoy(), 'prueba');
set local role authenticated;
select pg_temp.con();
select is((pg_temp.ing('x1', pg_temp.d('AFIL', 33, '{"pagador":"Pagador Anulado"}')) ->> 'anulado')::boolean, true, 'el reintento de un ingreso anulado vuelve marcado como anulado');
select is((public.ingreso_por_clave('x1') ->> 'anulado')::boolean, true, 'ingreso_por_clave lo marca anulado');
select is((select i.anulado from public.ingresos_de_hoy() i where i.operacion_id = (pg_temp.r('x1') ->> 'operacion_id')::uuid), true, 'ingresos_de_hoy lo marca anulado');
select is((pg_temp.r('i1') ->> 'anulado')::boolean, false, 'un ingreso vivo sale sin marca de anulado');
select is((pg_temp.ing('x2', pg_temp.d('AFIL', 33, '{"pagador":"Pagador Anulado"}')) ->> 'duplicado')::boolean, false, 'el ingreso anulado no cuenta como duplicado: el cobro nuevo se registra');

-- ============================================================ el nombre del concepto como glosa de reserva
select is(pg_temp.glosa((pg_temp.ing('n1', pg_temp.d('NOMINV', 5, '{"pagador":"Ana"}')) ->> 'operacion_id')::uuid), 'Cuota invisible', 'un nombre de concepto con carácter invisible: se limpia');
select is(length(pg_temp.glosa((pg_temp.ing('n2', pg_temp.d('NOMLARGO', 5, '{"pagador":"Ana"}')) ->> 'operacion_id')::uuid)), 500, 'un nombre de concepto muy largo: se recorta a 500');
select is(pg_temp.glosa((pg_temp.ing('n3', pg_temp.d('NOMVACIO', 5, '{"pagador":"Ana"}')) ->> 'operacion_id')::uuid), 'Ingreso', 'un nombre que queda vacío: valor de reserva');

-- ============================================================ la lista del día y la lectura del detalle
select is((select count(*)::int from public.ingresos_de_hoy()), (select pg_temp.n_in()), 'CON ve todos los ingresos de hoy');
select pg_temp.aux();
select is((pg_temp.ing('d7', pg_temp.d('REPO', 25, pg_temp.veh('v2'))) ->> 'duplicado')::boolean, true, 'AUX también recibe el aviso de duplicado');
select is(pg_temp.r('d7') #>> '{previo,creado_por_email}', null, 'pero sin el correo de su compañero');
select is((pg_temp.r('d7') #>> '{previo,numero}')::int > 0, true, 'con el número del recibo previo');
select is((select count(*)::int from public.ingresos_de_hoy()), (select count(*)::int from app.operacion where creado_por = 'a0000000-0000-0000-0000-00000000000d' and serie = 'MV'), 'AUX ve solo los que registró');
select results_eq($$select pagador, placa, concepto, total from public.ingresos_de_hoy() where numero = (pg_temp.r('t1') ->> 'numero')::bigint and serie = 'MV'$$,
  $$values ('Juan Pérez'::text, '1001ABC'::text, 'Reposición de hoja'::text, 50.00::numeric)$$, 'la fila trae pagador, placa, concepto y total (AUX no lee persona ni placas)');
select is((select count(*)::int from app.operacion_detalle), 0, 'AUX sigue sin leer operacion_detalle');
select pg_temp.aux2();
select is((select count(*)::int from public.ingresos_de_hoy()), 0, 'otro AUX no ve lo de su compañero');
select pg_temp.admb();
select is((select count(*)::int from public.ingresos_de_hoy()), 0, 'otra org no ve nada');
select is(pg_temp.err($$select public.registrar_ingreso('b1', pg_temp.d('LIBREB', 5))$$), 'P0001: no hay una caja general en bolivianos configurada', 'sin caja general en Bs: mensaje claro');
select is(pg_temp.err($$select public.registrar_ingreso('b2', pg_temp.d('AFIL', 5))$$), 'P0001: no hay una caja general en bolivianos configurada', 'y no usa la caja de otra org');
select pg_temp.nadie();
select is(pg_temp.err($$select public.ingresos_de_hoy()$$), '42501: sin organización activa', 'sin membresía: 42501');

-- ============================================================ recibo de ingreso (imprimir_recibos)
select pg_temp.aux();
select is((public.imprimir_recibos(array[(pg_temp.r('t1') ->> 'operacion_id')::uuid]) -> 0 ->> 'pagador'), 'Juan Pérez', 'AUX imprime su ingreso: «Recibí de» es el pagador guardado');
select results_eq($$select r ->> 'serie', r ->> 'placa', r ->> 'concepto_nombre', (r ->> 'cantidad')::numeric, (r ->> 'total')::numeric, r ->> 'copia', r ->> 'caja_nombre', r ->> 'glosa' from
  (select public.imprimir_recibos(array[(pg_temp.r('t1') ->> 'operacion_id')::uuid]) -> 0 as r) x$$,
  $$values ('MV'::text, '1001ABC'::text, 'Reposición de hoja'::text, 2::numeric, 50::numeric, 'true'::text, 'Caja Bs'::text, 'Reposición de hoja'::text)$$, 'el segundo es COPIA y trae placa, concepto, cantidad, total, caja y glosa');
select is(pg_temp.err(format($$select public.imprimir_recibos(array[%L::uuid])$$, pg_temp.r('i1') ->> 'operacion_id')), '42501: solo puedes imprimir los ingresos que registraste tú', 'AUX no imprime el ingreso de otro por su id');
select pg_temp.aux2();
select is(pg_temp.err(format($$select public.imprimir_recibos(array[%L::uuid])$$, pg_temp.r('t1') ->> 'operacion_id')), '42501: solo puedes imprimir los ingresos que registraste tú', 'ni el de otro AUX');
select pg_temp.con();
select is((select r ->> 'fondo_codigo' from (select public.imprimir_recibos(array[(pg_temp.r('i3') ->> 'operacion_id')::uuid]) -> 0 as r) x), 'F1', 'el recibo trae el fondo cuando el asiento lo usa');
select is((select r ->> 'fondo_codigo' from (select public.imprimir_recibos(array[(pg_temp.r('rf1') ->> 'operacion_id')::uuid]) -> 0 as r) x), null, 'con reparto entre dos fondos el recibo no imprime uno solo');
select is((select r ->> 'fondo_codigo' from (select public.imprimir_recibos(array[(pg_temp.r('rf2') ->> 'operacion_id')::uuid]) -> 0 as r) x), null, 'si el asiento no usa fondo, el recibo tampoco lo imprime');
select is((select r ->> 'fondo_codigo' from (select public.imprimir_recibos(array[(pg_temp.r('fx3') ->> 'operacion_id')::uuid]) -> 0 as r) x), 'F1', 'concepto con tarifa y regla con fondo: el del concepto');
select is((select r ->> 'copia' from (select public.imprimir_recibos(array[(pg_temp.r('i1') ->> 'operacion_id')::uuid]) -> 0 as r) x), 'false', 'CON imprime el original de un ingreso de libre importe');
select is(pg_temp.nimp((pg_temp.r('i1') ->> 'operacion_id')::uuid), 1, 'queda registrada una impresión');
select pg_temp.aux();
reset role;
-- Un egreso real, y una operación de nivelación (NV) sin detalle y otra de 0,05 que el monto en letras no cubre.
select pg_temp.con();
set local role authenticated;
select public.guardar_concepto('EGMAT', 'Material de oficina', 'egreso', 'EG', null, false, true);
reset role;
select pg_temp.adm();
select public.guardar_regla('EGMAT', 'salida', null, '2025-01-01',
  '[{"lado":"debe","cuenta":"41","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('NIVEL', 'Nivelación', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('NIVEL', '2025-01-01', 90);
select pg_temp.adm();
create temp table sinfmt as select
  app.registrar_operacion(jsonb_build_object('idempotency_key', 'nv1', 'sentido', 'entrada', 'caja', 'CAJ', 'persona_id', pg_temp.v('juan'), 'vehiculo_id', pg_temp.v('v1'),
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'NIVEL', 'cantidad', 3, 'gestion', 2026))), false) as nv,
  app.registrar_operacion(jsonb_build_object('idempotency_key', 'eg1', 'sentido', 'salida', 'caja', 'CAJ',
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGMAT', 'cantidad', 1, 'importe', 5))), false) as eg,
  app.registrar_operacion(jsonb_build_object('idempotency_key', 'mini', 'sentido', 'entrada', 'caja', 'CAJ',
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AFIL', 'cantidad', 1, 'importe', 0.05))), false) as mini,
  -- Una entrada interna (venta de material): no es un cobro de ingreso ni tiene formato de recibo.
  app.registrar_operacion(jsonb_build_object('idempotency_key', 'mat1', 'sentido', 'entrada', 'caja', 'CAJ',
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'MATERIAL', 'cantidad', 1, 'costo_unitario', 0))), false) as mat;
grant select on sinfmt to authenticated;
set local role authenticated;
select pg_temp.aux();
select results_eq($$select r ->> 'serie', r ->> 'titular', r ->> 'placa', (r ->> 'gestion')::int, (r ->> 'total')::numeric, r ->> 'pagador' from
  (select public.imprimir_recibos(array[(select nv from sinfmt)]) -> 0 as r) x$$,
  $$values ('NV'::text, 'Juan Pérez'::text, '1001ABC'::text, 2026, 270::numeric, 'Juan Pérez'::text)$$, 'una nivelación (NV, sin detalle) también tiene recibo: el pagador es el titular');
select is(pg_temp.err(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select eg from sinfmt))), '42501: tu rol no imprime comprobantes de egreso', 'AUX nunca imprime una salida');
select is(pg_temp.err(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select mini from sinfmt))), 'P0001: el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)', 'un monto de 0,05 no se imprime');
select pg_temp.con();
select is(pg_temp.err(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select eg from sinfmt))), 'P0001: este egreso no tiene detalle: no se puede imprimir', 'CON: el egreso sin detalle sigue sin imprimirse');
select is(pg_temp.err(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select mat from sinfmt))), 'P0001: este recibo aún no tiene formato', 'una entrada interna (material) no imprime como recibo de ingreso');
select pg_temp.admb();
select is(pg_temp.err(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select nv from sinfmt))), 'P0002: recibo no encontrado', 'otra org no imprime recibos ajenos');

-- ============================================================ contabilidad
reset role;
select is(pg_temp.cuadre(), '', 'la caja cuadra con el mayor');
select lives_ok($$select pg_temp.flush()$$, 'las verificaciones diferidas de todas las operaciones pasan');
select is((select count(*)::int from app.operacion o where o.serie in ('IN', 'MV') and o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
  and o.id not in (select mini from sinfmt union select mat from sinfmt) and o.revierte_a is null and not exists (select 1 from app.operacion_detalle d where d.operacion_id = o.id)), 0, 'cada ingreso tiene su detalle (las anulaciones no)');
select is((select count(*)::int from app.operacion_pendiente where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and id not in (select unnest(array[nv, eg, mini, mat]) from sinfmt)), 0, 'sin operaciones pendientes de asiento (salvo las cuatro creadas a mano sin contabilizar)');

-- ============================================================ CTB-12: la glosa del asiento
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id
  where o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and o.serie = 'IN' and o.revierte_a is null and a.glosa not like 'Por concepto de %, según recibo ' || app.comprobante(o.serie, o.numero, o.fecha) || '%.'), 0,
  'todo ingreso dice su concepto y su recibo');
select is((select count(*)::int from app.asiento a join app.operacion_detalle d on d.operacion_id = a.operacion_id
  where a.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and strpos(a.glosa, d.beneficiario) > 0), 0, 'el nombre de quien paga no queda en la glosa');

select * from finish();
rollback;
