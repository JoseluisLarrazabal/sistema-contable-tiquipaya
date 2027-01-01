begin;
select plan(170);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- ROL-02 y ARQ-01 a 05: anulación de recibos y arqueo de caja. No dependen del día en que corren: las fechas salen de app.hoy()
-- y las semanas de app.semanas_cobrables(org, hoy).

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'sec-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'SEC'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.sec() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;

-- Un año de más: con otra zona horaria la fecha de «hoy» puede caer en el año siguiente.
select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Caja ingresos USD', 'deudora', 'activo', true, false, 'USD'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('51', 'Gasto', 'deudora', 'gasto', true, false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.guardar_centro_costo('ADM', 'Administración', '2025-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'FR', 'CB']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('RET', 'Retiro de ahorro', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);
select public.guardar_concepto('SINREG', 'Ingreso sin regla', 'ingreso_libre', 'HR', null, false, true); -- sin regla contable: queda sin asiento
select pg_temp.con(); -- guardar_tarifa es solo de CON
select public.guardar_tarifa('FRSEM', '2025-01-01', 50);
select pg_temp.adm();
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
select public.guardar_regla('FRSEM', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, '2025-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select pg_temp.con(); -- guardar_tarifa es solo de CON
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('EGR', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('RET', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10)
from generate_series(1, 4) n;
insert into ids select 'vr', public.registrar_vehiculo('VR', 'radio_movil', null, '4001RAD', (select v from ids where k = 'juan'), pg_temp.hoy() - 10);
-- KAR-03 rechaza vender la primera hoja sin hojas previas: los vehículos de prueba arrancan exentos.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2030) g;

-- Org B: lo mínimo para tener un recibo y una caja ajenos.
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
select public.guardar_caja('BING', 'Caja B', 'ingresos', 'BOB', '11');
select pg_temp.adm();

create temp table sem as select s.lunes, s.gestion, s.semana, s.actual from app.semanas_cobrables('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy()) s;
grant select on sem to authenticated;
-- Entre dos gestiones no hay semana actual: se usan las últimas ofrecidas (siempre hay al menos cuatro).
create function pg_temp.sem(n int) returns date language sql as $$ select lunes from sem order by lunes desc offset n limit 1 $$;
grant execute on function pg_temp.sem(int), pg_temp.k(int), pg_temp.hoy(), pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.sec(), pg_temp.admb() to authenticated;

create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp sequence sq start 90000;
create temp table op (k text primary key, id uuid);
create function pg_temp.ro(p_k text, p jsonb) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(p || jsonb_build_object('idempotency_key', 'k-' || nextval('sq')), true);
  perform pg_temp.flush();
  insert into op values (p_k, v);
  return v;
end $$;
-- Ingreso de LIBRE en la caja ING (o la que se indique), con fecha de hoy menos p_dias.
create function pg_temp.rl(p_k text, p_imp numeric, p_dias int default 0, p_caja text default 'ING') returns uuid language sql as $$
  select pg_temp.ro(p_k, jsonb_build_object('sentido', 'entrada', 'caja', p_caja, 'fecha', (pg_temp.hoy() - p_dias)::text,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', p_imp)))) $$;
create function pg_temp.id(p text) returns uuid language sql as $$ select id from op where k = p $$;
create function pg_temp.cobro(p_clave uuid, p_veh uuid, p_lunes date[], p_ahorro numeric, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_hojas(p_clave, p_veh, p_lunes, p_ahorro, p_total);
  perform pg_temp.flush();
  return v;
end $$;
create function pg_temp.anular(p_ids uuid[], p_motivo text default 'error de cobro') returns jsonb language plpgsql as $$
declare v jsonb;
begin v := public.anular_recibos(p_ids, p_motivo); perform pg_temp.flush(); return v; end $$;
-- Ids de un cobro: hojas por número y el ahorro al final.
create function pg_temp.grupo(p_clave uuid) returns uuid[] language sql as $$
  select array_agg(id order by serie <> 'HR', numero) from app.operacion where grupo_id = p_clave and revierte_a is null $$;
create function pg_temp.anul_de(p_id uuid) returns uuid language sql as $$ select id from app.operacion where revierte_a = p_id $$;
create function pg_temp.saldo(p_caja text) returns numeric language sql as $$
  select app.caja_saldo(k.org_id, k.id) from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = p_caja $$;
create function pg_temp.caja(p_caja text, p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001') returns uuid language sql as $$
  select id from app.caja where org_id = p_org and codigo = p_caja $$;
-- Control: cada caja = lo contabilizado según operacion = el saldo de su cuenta en el mayor.
create function pg_temp.cuadre() returns text language sql as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum((case when o.caja_id = k.id then (case o.sentido when 'entrada' then o.total else -o.total end) else o.importe_destino end)
                         * (case when o.revierte_a is null then 1 else -1 end)), 0)
     from app.operacion o where o.org_id = k.org_id and (o.caja_id = k.id or o.caja_destino_id = k.id)
       and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(case when k.moneda = 'USD' then l.importe_me * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0)
     from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and s.ops <> s.mayor $$;
-- Los cortes que suman p_monto con los menos billetes y monedas (para contar «a mano»).
create function pg_temp.cortes(p_monto numeric, p_moneda text default 'BOB') returns jsonb language plpgsql as $$
declare
  v_c numeric; v_r numeric := p_monto; v_n int; v_j jsonb := '{}'::jsonb;
begin
  foreach v_c in array app.cortes_arqueo(p_moneda) loop
    v_n := floor(v_r / v_c);
    if v_n > 0 then v_j := v_j || jsonb_build_object(trim_scale(v_c)::text, v_n); v_r := v_r - v_n * v_c; end if;
  end loop;
  return v_j;
end $$;
create function pg_temp.conteo(p_clave text, p_caja text, p_monto numeric) returns jsonb language sql as $$
  select public.registrar_conteo(p_clave, pg_temp.caja(p_caja), pg_temp.cortes(p_monto), 'Recuento de prueba') $$;
grant execute on function pg_temp.err(text), pg_temp.flush(), pg_temp.ro(text, jsonb), pg_temp.rl(text, numeric, int, text), pg_temp.id(text),
  pg_temp.cobro(uuid, uuid, date[], numeric, numeric), pg_temp.anular(uuid[], text), pg_temp.grupo(uuid), pg_temp.anul_de(uuid), pg_temp.saldo(text),
  pg_temp.caja(text, uuid), pg_temp.cuadre(), pg_temp.cortes(numeric, text), pg_temp.conteo(text, text, numeric) to authenticated;
grant all on op to authenticated;

-- ============================================================ estructura
select is((select count(*)::int from pg_class c where c.oid in ('app.arqueo'::regclass, 'app.arqueo_conteo'::regclass) and c.relrowsecurity), 2, 'arqueo y arqueo_conteo con RLS');
select ok(has_table_privilege('authenticated', 'app.arqueo_conteo', 'select') and has_table_privilege('authenticated', 'app.arqueo', 'select')
  and not has_table_privilege('authenticated', 'app.arqueo_conteo', 'insert') and not has_table_privilege('authenticated', 'app.arqueo', 'insert')
  and not has_table_privilege('authenticated', 'app.arqueo_conteo', 'update') and not has_table_privilege('authenticated', 'app.arqueo', 'delete')
  and not has_table_privilege('anon', 'app.arqueo_conteo', 'select') and not has_table_privilege('anon', 'app.arqueo', 'select'),
  'authenticated solo lee, anon nada');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.arqueo'::regclass, 'app.arqueo_conteo'::regclass)
  and t.tgname in ('inmutable', 'inmutable_truncar') and t.tgenabled = 'A'), 4, 'inmutables ante UPDATE, DELETE y TRUNCATE (ENABLE ALWAYS)');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.arqueo'::regclass, 'app.arqueo_conteo'::regclass)
  and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A'), 4, 'auditadas con app.auditar_tabla');

-- ============================================================ cobros de partida
-- Hoy: un cobro de dos hojas y ahorro (AUX), otro de una hoja (AUX), y un ingreso de otro día con ahorro de Bs 100.
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro(%L, %L, array[%L, %L]::date[], 50, 230)$$, pg_temp.k(1), (select v from ids where k = 'v1'), pg_temp.sem(1), pg_temp.sem(0)),
  'AUX cobra dos hojas y ahorro');
select lives_ok(format($$select pg_temp.cobro(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(2), (select v from ids where k = 'v2'), pg_temp.sem(0)), 'AUX cobra una hoja');
select pg_temp.adm();
select pg_temp.rl('viejo', 500, 3);
select pg_temp.ro('aho', jsonb_build_object('sentido', 'entrada', 'caja', 'AHO', 'persona_id', (select v from ids where k = 'juan'),
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'importe', 100))));
select is(pg_temp.cuadre(), '', 'caja = mayor antes de anular');

-- ============================================================ anular_recibos: permisos y validaciones
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.anular_recibos(%L::uuid[], 'x error')$$, pg_temp.grupo(pg_temp.k(2)))), '^42501: Tu rol no puede anular recibos',
  'AUX nunca anula');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.anular_recibos(%L::uuid[], '')$$, pg_temp.grupo(pg_temp.k(2)))), '^P0001: Escribe el motivo', 'el motivo es obligatorio');
select matches(pg_temp.err(format($$select public.anular_recibos(%L::uuid[], '  ab ')$$, pg_temp.grupo(pg_temp.k(2)))), '^P0001: Escribe el motivo', 'y no vale de dos letras');
select matches(pg_temp.err(format($$select public.anular_recibos(%L::uuid[], %L)$$, pg_temp.grupo(pg_temp.k(2)), 'error' || chr(8238) || 'x')),
  '^P0001: El motivo contiene caracteres no permitidos', 'sin caracteres de dirección de texto');
select matches(pg_temp.err(format($$select public.anular_recibos(%L::uuid[], %L)$$, pg_temp.grupo(pg_temp.k(2)), repeat('a', 301))),
  '^P0001: El motivo admite hasta 300', 'hasta 300 caracteres');
select matches(pg_temp.err($$select public.anular_recibos(null, 'error de cobro')$$), '^P0001: Indica de 1 a 60 recibos', 'lista nula');
select matches(pg_temp.err($$select public.anular_recibos('{}', 'error de cobro')$$), '^P0001: Indica de 1 a 60 recibos', 'lista vacía');
select matches(pg_temp.err(format($$select public.anular_recibos(array[%L, %L]::uuid[], 'error de cobro')$$, pg_temp.id('viejo'), pg_temp.id('viejo'))),
  '^P0001: Hay recibos repetidos', 'recibos repetidos');
select matches(pg_temp.err($$select public.anular_recibos(array[gen_random_uuid()], 'error de cobro')$$), '^P0002: Recibo no encontrado', 'recibo inexistente');
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.anular_recibos(%L::uuid[], 'error de cobro')$$, array[pg_temp.id('viejo')])),
  '^42501: Tu rol no puede anular recibos', 'AUX tampoco anula un recibo de otro día');
select pg_temp.con();
select is((select count(*)::int from app.operacion where revierte_a is not null), 0, 'ninguna anulación quedó registrada');

-- ============================================================ anular_recibos: un recibo de un cobro
select pg_temp.con();
select lives_ok(format($$select pg_temp.anular(array[%L]::uuid[], 'cobré la semana equivocada')$$, (pg_temp.grupo(pg_temp.k(1)))[1]), 'CON anula una hoja de un cobro de AUX');
select is((select count(*)::int from app.operacion where revierte_a = (pg_temp.grupo(pg_temp.k(1)))[1]), 1, 'queda una operación inversa');
select is((select o.fecha = pg_temp.hoy() and o.motivo = 'cobré la semana equivocada' and o.creado_por = 'a0000000-0000-0000-0000-00000000000c'
  and o.grupo_id = pg_temp.k(1) and o.serie = 'HR' and o.numero > (select numero from app.operacion where id = (pg_temp.grupo(pg_temp.k(1)))[1])
  from app.operacion o where o.revierte_a = (pg_temp.grupo(pg_temp.k(1)))[1]), true, 'con fecha de hoy, motivo, quien anuló, el mismo cobro y el número siguiente');
select is((select creado_por from app.operacion where id = (pg_temp.grupo(pg_temp.k(1)))[1]), 'a0000000-0000-0000-0000-00000000000d'::uuid,
  'el original conserva a quien lo creó (el auxiliar)');
select is((select count(*)::int from app.operacion where grupo_id = pg_temp.k(1) and revierte_a is null), 3, 'y sigue ahí: hojas y ahorro');
select is((select count(*)::int from app.kardex_hoja where anulada_por = pg_temp.anul_de((pg_temp.grupo(pg_temp.k(1)))[1])), 1, 'la semana del kardex quedó libre');
select is(pg_temp.cuadre(), '', 'el asiento inverso deja la caja igual al mayor');
select is((select count(*)::int from app.asiento where operacion_id = pg_temp.anul_de((pg_temp.grupo(pg_temp.k(1)))[1])), 1, 'la anulación tiene su asiento');
select matches(pg_temp.err(format($$select public.anular_recibos(array[%L]::uuid[], 'otra vez')$$, (pg_temp.grupo(pg_temp.k(1)))[1])),
  '^P0001: El recibo HR \d{6}( \(\d{4}\))? ya está anulado\.$', 'anular dos veces se rechaza con un mensaje claro');
select matches(pg_temp.err(format($$select public.anular_recibos(array[%L]::uuid[], 'otra vez')$$, pg_temp.anul_de((pg_temp.grupo(pg_temp.k(1)))[1]))),
  '^P0001: El recibo HR \d{6}( \(\d{4}\))? es una anulación', 'una anulación no se anula');
select is(public.imprimir_recibos(array[(pg_temp.grupo(pg_temp.k(1)))[1]]) -> 0 ->> 'anulado', 'true', 'la reimpresión del recibo anulado sale marcada «anulado»');
-- La semana liberada se puede volver a cobrar.
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(3), (select v from ids where k = 'v1'), pg_temp.sem(1)),
  'la semana anulada se cobra de nuevo');

-- ============================================================ todo o nada y orden del lote
select pg_temp.con();
select matches(pg_temp.err(format($$select public.anular_recibos(%L::uuid[], 'prueba de lote')$$,
  array[(pg_temp.grupo(pg_temp.k(2)))[1], (pg_temp.grupo(pg_temp.k(1)))[1]])), '^P0001: El recibo HR \d{6}( \(\d{4}\))? ya está anulado', 'un lote con un recibo ya anulado se rechaza entero');
select is((select count(*)::int from app.operacion where revierte_a = (pg_temp.grupo(pg_temp.k(2)))[1]), 0, 'y el recibo válido del lote no se anuló');
select matches(pg_temp.err(format($$select public.anular_recibos(array[%L, gen_random_uuid()]::uuid[], 'prueba de lote')$$, (pg_temp.grupo(pg_temp.k(2)))[1])),
  '^P0002: Recibo no encontrado', 'un id inexistente en el lote lo rechaza entero');
-- Dos cobros de una hoja en una sola llamada: todas las anulaciones salen con el orden «la más nueva primero».
-- (La última hoja de un cobro con ahorro no se anula dejando el ahorro: eso lo prueba la 234.)
create temp table res (j jsonb);
grant all on res to authenticated;
select lives_ok(format($$insert into res select pg_temp.anular(%L::uuid[] || %L::uuid[], 'cliente se arrepintió')$$,
  pg_temp.grupo(pg_temp.k(3)),
  array[(pg_temp.grupo(pg_temp.k(2)))[1]]), 'lote de varios recibos de cobros distintos');
select is((select count(*)::int from app.operacion o where o.revierte_a is not null), 3, 'tres anulaciones en total');
select is((select jsonb_array_length(j) from res), 2, 'el resultado trae un renglón por recibo');
select ok((select (j -> 0 ->> 'anulacion_recibo') <> (j -> 1 ->> 'anulacion_recibo') and (j -> 0 ->> 'recibo') <> (j -> 1 ->> 'recibo') from res),
  'cada recibo con su número de anulación');
select is((select o.numero > p.numero from app.operacion p join app.operacion o on o.revierte_a = p.id
  where p.id = (pg_temp.grupo(pg_temp.k(2)))[1]), true, 'el número de la anulación es posterior');
select is(pg_temp.cuadre(), '', 'caja = mayor tras el lote');
-- Anular el ahorro de un cobro con el ahorro ya sin saldo: el mensaje del saldo pasa tal cual.
select pg_temp.adm();
select pg_temp.ro('retiro', jsonb_build_object('sentido', 'salida', 'caja', 'AHO', 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'RET', 'importe', 120))));
select matches(pg_temp.err(format($$select public.anular_recibos(array[%L]::uuid[], 'ahorro mal cargado')$$, pg_temp.id('aho'))), '^P0001: saldo insuficiente en la caja AHO',
  'ahorro ya retirado: no se anula y se dice por qué');
select is((select count(*)::int from app.operacion where revierte_a = pg_temp.id('aho')), 0, 'sin anulación a medias');

-- ============================================================ otro día, día de La Paz
select pg_temp.adm();
select lives_ok(format($$select pg_temp.anular(array[%L]::uuid[], 'ingreso mal cargado de hace días')$$, pg_temp.id('viejo')), 'ADM anula un recibo de otro día');
select is((select o.fecha from app.operacion o where o.revierte_a = pg_temp.id('viejo')), pg_temp.hoy(), 'la anulación lleva la fecha de hoy, no la del original');
-- «Hoy» es el de la zona de la organización. Pago_Pago (UTC-11) y Kiritimati (UTC+14) difieren siempre en 1 o 2 días.
update app.org set zona_horaria = 'Pacific/Pago_Pago' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.rl('rezago', 10, 0);
update app.org set zona_horaria = 'Pacific/Kiritimati' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.con();
-- Sin anularlo: la anulación quedaría con la fecha de Kiritimati, que en La Paz puede ser mañana, y el arqueo de abajo dependería de la hora.
select is((select anulable from public.recibos_anulables(pg_temp.id('rezago'), null)), true, 'CON puede anular un recibo de otro día (ROL-04)');
select pg_temp.rl('adelante', 10, 0);
select lives_ok(format($$select pg_temp.anular(array[%L]::uuid[], 'error de cobro')$$, pg_temp.id('adelante')), 'y lo de hoy en esa zona sí se anula');
update app.org set zona_horaria = 'America/La_Paz' where id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- ============================================================ recibos_anulables
select pg_temp.adm();
select pg_temp.rl('viejo2', 10, 5);
select pg_temp.con();
select is((select count(*)::int from public.recibos_anulables(null, pg_temp.k(1))), 3, 'recibos_anulables por cobro: sus tres recibos');
select is((select string_agg(serie || ':' || anulado::text, ',' order by serie <> 'HR', recibo) from public.recibos_anulables(null, pg_temp.k(1))), 'HR:true,HR:false,AH:false',
  'una hoja anulada y la otra no, con el ahorro: orden hojas y ahorro');
select is((select count(*)::int from public.recibos_anulables(pg_temp.id('viejo2'), null)), 1, 'por recibo suelto (sin grupo): uno');
select is((select anulable from public.recibos_anulables(pg_temp.id('viejo2'), null)), true, 'un recibo de otro día también es anulable por CON (ROL-04)');
select is((select motivo_no from public.recibos_anulables(pg_temp.id('viejo2'), null)), null, 'sin motivo de rechazo');
select pg_temp.adm();
select is((select anulable from public.recibos_anulables(pg_temp.id('viejo2'), null)), true, 'ADM sí');
select matches(pg_temp.err($$select * from public.recibos_anulables(null, null)$$), '^P0001: Indica el recibo o el cobro', 'sin recibo ni cobro');
select matches(pg_temp.err($$select * from public.recibos_anulables(gen_random_uuid(), null)$$), '^P0002: Recibo no encontrado', 'recibo inexistente');
select pg_temp.aux();
select matches(pg_temp.err($$select * from public.recibos_anulables(null, gen_random_uuid())$$), '^42501: rol insuficiente', 'AUX no usa recibos_anulables');

-- Semana y gestión salen de las líneas de la operación: también las de una frecuencia semanal.
select pg_temp.aux();
select lives_ok(format($$select public.cobrar_frecuencias(%L, %L, array[%L]::date[], 50)$$, pg_temp.k(10), (select v from ids where k = 'vr'), pg_temp.sem(0)),
  'AUX cobra una frecuencia semanal');
select pg_temp.adm();
select is((select semana is not null and gestion is not null and serie = 'FR' from public.recibos_anulables(null, pg_temp.k(10))), true,
  'recibos_anulables: la frecuencia trae su semana y su gestión');
select is((select r.semana || '/' || r.gestion from public.recibos_anulables(null, pg_temp.k(10)) r),
  (select l.semana || '/' || l.gestion from app.operacion_linea l join app.operacion o on o.id = l.operacion_id and o.org_id = l.org_id
   where o.grupo_id = pg_temp.k(10) and o.revierte_a is null), 'y son los de la línea');
-- Un recibo de un mes anterior que nunca tuvo asiento no se anula: primero hay que contabilizarlo.
select pg_temp.ro('mesant_sin', jsonb_build_object('sentido', 'entrada', 'caja', 'ING', 'fecha', (pg_temp.hoy() - 40)::text,
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'SINREG', 'importe', 15))));
select is((select count(*)::int from app.asiento where operacion_id = pg_temp.id('mesant_sin')), 0, 'el recibo de hace 40 días no tiene asiento (concepto sin regla)');
select is((select anulable from public.recibos_anulables(pg_temp.id('mesant_sin'), null)), false, 'ni ADM lo anula todavía');
select matches((select motivo_no from public.recibos_anulables(pg_temp.id('mesant_sin'), null)), 'primero hay que contabilizarlo', 'y dice que primero hay que contabilizarlo');
select matches(pg_temp.err(format($$select public.anular_recibos(array[%L]::uuid[], 'error de cobro')$$, pg_temp.id('mesant_sin'))),
  '^P0001: El recibo HR \d{6}( \(\d{4}\))? es de un mes anterior y todavía no tiene asiento', 'anular_recibos lo rechaza igual');
select pg_temp.rl('mesant_con', 15, 40);
select is((select anulable from public.recibos_anulables(pg_temp.id('mesant_con'), null)), true, 'con asiento, uno de hace 40 días sí se anula (ADM)');

-- ============================================================ aislamiento entre organizaciones
select pg_temp.admb();
select matches(pg_temp.err(format($$select public.anular_recibos(array[%L]::uuid[], 'intento ajeno')$$, pg_temp.id('aho'))), '^P0002: Recibo no encontrado', 'otra org no anula recibos ajenos');
select matches(pg_temp.err(format($$select * from public.recibos_anulables(%L, null)$$, pg_temp.id('aho'))), '^P0002: Recibo no encontrado', 'ni los ve');

-- ============================================================ arqueo: permisos y datos
-- SEC solo cuenta cajas de ahorro (CAJ-01); AUX cuenta la suya.
select pg_temp.sec();
select matches(pg_temp.err(format($$select public.arqueo_datos(%L)$$, pg_temp.caja('ING'))), '^42501: Esa caja no está a tu cargo', 'SEC no cuenta ingresos: arqueo_datos');
select matches(pg_temp.err(format($$select public.registrar_conteo('x', %L, '{"10": 1}')$$, pg_temp.caja('ING'))), '^42501: Esa caja no está a tu cargo', 'SEC no cuenta ingresos: registrar_conteo');
select matches(pg_temp.err($$select public.cerrar_arqueo(gen_random_uuid(), 'x')$$), '^P0002: Conteo no encontrado', 'SEC: un conteo que no existe');
select matches(pg_temp.err(format($$select * from public.arqueos_anteriores(%L)$$, pg_temp.caja('ING'))), '^42501: Esa caja no está a tu cargo', 'SEC no ve el historial de ingresos');
select pg_temp.con();
select is((select jsonb_array_length(public.arqueo_datos(pg_temp.caja('ING')) -> 'cortes')), 11, 'Bs: once cortes');
select is(public.arqueo_datos(pg_temp.caja('ING')) -> 'cortes', '[200, 100, 50, 20, 10, 5, 2, 1, 0.5, 0.2, 0.1]'::jsonb, 'de 200 a 0,10');
select is(public.arqueo_datos(pg_temp.caja('IUS')) -> 'cortes', '[100, 50, 20, 10, 5, 2, 1]'::jsonb, 'USD: de 100 a 1');
select is(public.arqueo_datos(pg_temp.caja('ING')) -> 'caja' ->> 'moneda', 'BOB', 'trae la moneda de la caja');
-- ARQ-08: antes se contaba a ciegas. La contadora pidió (23-dic) ver el esperado al contar y el CTO lo aprobó (27-dic).
select is((public.arqueo_datos(pg_temp.caja('ING')) ->> 'esperado')::numeric,
  (select coalesce(sum(m.delta), 0) from app.caja_movimiento m where m.caja_id = pg_temp.caja('ING') and m.fecha <= pg_temp.hoy()), 'adelanta el esperado: el saldo de la caja');
select is(public.arqueo_datos(pg_temp.caja('ING')) -> 'pendiente', 'null'::jsonb, 'sin conteos: nada pendiente');
select matches(pg_temp.err(format($$select public.arqueo_datos(%L)$$, pg_temp.caja('BING', 'bbbbbbbb-0000-0000-0000-000000000001'))), '^P0002: Caja no encontrada',
  'la caja de otra org no existe');

-- ============================================================ registrar_conteo: validaciones
select matches(pg_temp.err(format($$select public.registrar_conteo('', %L, '{"10": 1}')$$, pg_temp.caja('ING'))), '^P0001: La clave es obligatoria', 'clave vacía');
select matches(pg_temp.err(format($$select public.registrar_conteo('v1', %L, '[]')$$, pg_temp.caja('ING'))), '^P0001: Los cortes deben ser un objeto', 'cortes que no es objeto');
select matches(pg_temp.err(format($$select public.registrar_conteo('v2', %L, '{"25": 1}')$$, pg_temp.caja('ING'))), '^P0001: En BOB no existe el corte de 25\.', 'corte que no existe');
select matches(pg_temp.err(format($$select public.registrar_conteo('v3', %L, '{"200": 1}')$$, pg_temp.caja('IUS'))), '^P0001: En USD no existe el corte de 200\.', 'el 200 no existe en USD');
select matches(pg_temp.err(format($$select public.registrar_conteo('v4', %L, '{"0.5": 1}')$$, pg_temp.caja('IUS'))), '^P0001: En USD no existe el corte de 0\.5\.', 'ni las monedas de centavos');
select matches(pg_temp.err(format($$select public.registrar_conteo('v5', %L, '{"abc": 1}')$$, pg_temp.caja('ING'))), '^P0001: El corte «abc» no es un número', 'clave que no es número');
select matches(pg_temp.err(format($$select public.registrar_conteo('v6', %L, '{"0.5": 1, "0.50": 2}')$$, pg_temp.caja('ING'))), '^P0001: El corte de 0\.5 está repetido', 'corte repetido con otra escritura');
select matches(pg_temp.err(format($$select public.registrar_conteo('v7', %L, '{"10": -1}')$$, pg_temp.caja('ING'))), '^P0001: La cantidad del corte de 10 debe ser un entero', 'cantidad negativa');
select matches(pg_temp.err(format($$select public.registrar_conteo('v8', %L, '{"10": 1.5}')$$, pg_temp.caja('ING'))), '^P0001: La cantidad del corte de 10 debe ser un entero', 'cantidad con decimales');
select matches(pg_temp.err(format($$select public.registrar_conteo('v9', %L, '{"10": "2"}')$$, pg_temp.caja('ING'))), '^P0001: La cantidad del corte de 10 debe ser un número', 'cantidad como texto');
select matches(pg_temp.err($$select public.registrar_conteo('v10', gen_random_uuid(), '{"10": 1}')$$), '^P0002: Caja no encontrada', 'caja inexistente');
select is((select count(*)::int from app.arqueo_conteo), 0, 'ninguna validación fallida dejó un conteo');

-- ============================================================ registrar_conteo: faltante, recuento, cierre
create temp table e (k text primary key, j jsonb);
grant all on e to authenticated;
create function pg_temp.esp() returns numeric language sql as $$ select pg_temp.saldo('ING') $$;
grant execute on function pg_temp.esp() to authenticated;
select pg_temp.adm();
select pg_temp.rl('base', 400);
select pg_temp.con();
select ok(pg_temp.esp() > 100, 'la caja ING tiene saldo para contar');
insert into e select 'c1', pg_temp.conteo('cnt-1', 'ING', pg_temp.esp() - 20);
select is((select j ->> 'esperado' from e where k = 'c1')::numeric, pg_temp.esp(), 'el esperado es el saldo de la caja');
select is((select j ->> 'diferencia' from e where k = 'c1')::numeric, -20.00, 'faltan Bs 20: la diferencia es -20');
select is((select j ->> 'contado' from e where k = 'c1')::numeric, pg_temp.esp() - 20, 'contado = suma de los cortes');
select is((select j ->> 'estado' from e where k = 'c1'), 'pendiente', 'queda pendiente');
select is((select j ->> 'usuario' from e where k = 'c1'), 'con-a@test.local', 'con quien contó');
select is((select j ->> 'moneda' from e where k = 'c1'), 'BOB', 'en la moneda de la caja');
-- Idempotencia
select is(pg_temp.conteo('cnt-1', 'ING', pg_temp.esp() - 20) ->> 'conteo_id', (select j ->> 'conteo_id' from e where k = 'c1'), 'repetir la clave con los mismos datos devuelve el mismo conteo');
select is((select count(*)::int from app.arqueo_conteo), 1, 'y no crea otro');
select matches(pg_temp.err(format($$select public.registrar_conteo('cnt-1', %L, '{"10": 1}')$$, pg_temp.caja('ING'))), '^P0001: La clave cnt-1 ya se usó con otros datos',
  'la misma clave con otros datos se rechaza');
select pg_temp.adm();
select matches(pg_temp.err(format($$select public.registrar_conteo('cnt-1', %L, %L)$$, pg_temp.caja('ING'), pg_temp.cortes(pg_temp.esp() - 20))),
  '^P0001: La clave cnt-1 ya se usó con otros datos', 'ni otro usuario reutiliza la clave');
select pg_temp.con();
-- Cerrar con diferencia pide justificación
select matches(pg_temp.err(format($$select public.cerrar_arqueo(%L, null)$$, (select j ->> 'conteo_id' from e where k = 'c1'))), '^P0001: La caja no cuadra', 'con diferencia hace falta justificar');
select matches(pg_temp.err(format($$select public.cerrar_arqueo(%L, '   ')$$, (select j ->> 'conteo_id' from e where k = 'c1'))), '^P0001: La caja no cuadra', 'una justificación en blanco no vale');
-- Recontar: el conteo anterior queda
insert into e select 'c2', pg_temp.conteo('cnt-2', 'ING', pg_temp.esp() - 10);
select is((select count(*)::int from app.arqueo_conteo where caja_id = pg_temp.caja('ING')), 2, 'recontar guarda un conteo más: el anterior queda');
select is((select estado from public.arqueos_anteriores(pg_temp.caja('ING')) where conteo_id = (select (j ->> 'conteo_id')::uuid from e where k = 'c1')), 'recontado',
  'el primero figura como recontado');
select is((select j ->> 'estado' from e where k = 'c2'), 'pendiente', 'el segundo, como pendiente');
select is(public.arqueo_datos(pg_temp.caja('ING')) -> 'pendiente' ->> 'conteo_id', (select j ->> 'conteo_id' from e where k = 'c2'), 'arqueo_datos devuelve el pendiente para retomar');
select matches(pg_temp.err(format($$select public.cerrar_arqueo(%L, 'ya lo conté de nuevo')$$, (select j ->> 'conteo_id' from e where k = 'c1'))),
  '^P0001: Hay un conteo más reciente en esta caja', 'no se cierra un conteo que ya se recontó');
-- Inmutables
select matches(pg_temp.err(format($$update app.arqueo_conteo set contado = 0 where id = %L$$, (select j ->> 'conteo_id' from e where k = 'c1'))),
  '^P0001: los arqueos no se modifican', 'un conteo no se modifica (ni por SQL directo)');
select matches(pg_temp.err($$delete from app.arqueo_conteo$$), '^P0001: los arqueos no se modifican', 'ni se borra');
select matches(pg_temp.err($$truncate app.arqueo_conteo cascade$$), '^42501: la bitácora es append-only', 'ni se vacía (lo impide la auditoría)');
-- Cierre con justificación
select lives_ok(format($$select public.cerrar_arqueo(%L, 'billete de Bs 10 dañado, se cambia el lunes')$$, (select j ->> 'conteo_id' from e where k = 'c2')), 'cerrar con diferencia y justificación');
select is(public.arqueo_detalle((select (j ->> 'conteo_id')::uuid from e where k = 'c2')) ->> 'estado', 'cerrado', 'queda cerrado');
select is(public.arqueo_detalle((select (j ->> 'conteo_id')::uuid from e where k = 'c2')) -> 'cierre' ->> 'justificacion', 'billete de Bs 10 dañado, se cambia el lunes', 'con su justificación');
select is(public.arqueo_detalle((select (j ->> 'conteo_id')::uuid from e where k = 'c2')) ->> 'diferencia', '-10.00', 'la diferencia no se ajusta sola');
select is(pg_temp.saldo('ING'), (select (j ->> 'esperado')::numeric from e where k = 'c2'), 'el sistema no hizo ningún ajuste: el saldo sigue igual');
select is(public.cerrar_arqueo((select (j ->> 'conteo_id')::uuid from e where k = 'c2'), 'billete de Bs 10 dañado, se cambia el lunes') ->> 'estado', 'cerrado',
  'repetir el cierre idéntico devuelve lo ya cerrado');
select matches(pg_temp.err(format($$select public.cerrar_arqueo(%L, 'otra justificación')$$, (select j ->> 'conteo_id' from e where k = 'c2'))), '^P0001: Este arqueo ya está cerrado',
  'con otra justificación se rechaza');
select matches(pg_temp.err(format($$insert into app.arqueo (org_id, caja_id, conteo_id, justificacion) select org_id, caja_id, id, 'x' from app.arqueo_conteo where id = %L$$,
  (select j ->> 'conteo_id' from e where k = 'c1'))), '^P0001: hay un conteo más reciente', 'por SQL directo tampoco se cierra uno que ya no es el último');
select matches(pg_temp.err($$select public.cerrar_arqueo(gen_random_uuid(), 'x')$$), '^P0002: Conteo no encontrado', 'cierre de un conteo inexistente');

-- ============================================================ movimiento por usuario y cortes sin huecos ni solapes
-- Movimiento nuevo de dos usuarios y un egreso, y un segundo conteo que cuadra.
select pg_temp.aux();
select lives_ok(format($$select pg_temp.cobro(%L, %L, array[%L]::date[], null, 90)$$, pg_temp.k(4), (select v from ids where k = 'v3'), pg_temp.sem(0)), 'AUX cobra una hoja después del corte');
select pg_temp.con();
select lives_ok($$select pg_temp.rl('post', 45)$$, 'CON registra otro ingreso');
select lives_ok($$select pg_temp.anular(array[(select id from op where k = 'post')]::uuid[], 'ingreso duplicado')$$, 'y lo anula (resta a su nombre)');
insert into e select 'c3', pg_temp.conteo('cnt-3', 'ING', pg_temp.esp());
select is((select j ->> 'diferencia' from e where k = 'c3')::numeric, 0.00, 'cuadra: diferencia cero');
select is((select j ->> 'saldo_inicial' from e where k = 'c3')::numeric, (select (j ->> 'esperado')::numeric from e where k = 'c2'), 'el saldo inicial es el esperado del arqueo cerrado anterior');
select is((select string_agg(u ->> 'usuario' || ' +' || (u ->> 'entradas') || ' -' || (u ->> 'salidas'), ' | ' order by u ->> 'usuario')
  from jsonb_array_elements((select j -> 'usuarios' from e where k = 'c3')) u), 'aux-a@test.local +90.00 -0.00 | con-a@test.local +45.00 -45.00',
  'lo movido por cada usuario desde el corte anterior (la anulación resta a quien anuló)');
select is((select (j ->> 'saldo_inicial')::numeric + (select sum((u ->> 'neto')::numeric) from jsonb_array_elements(j -> 'usuarios') u) from e where k = 'c3'),
  (select (j ->> 'esperado')::numeric from e where k = 'c3'), 'saldo inicial + lo movido = esperado');
select lives_ok(format($$select public.cerrar_arqueo(%L, null)$$, (select j ->> 'conteo_id' from e where k = 'c3')), 'cerrar sin diferencia no pide justificación');
-- Una operación registrada entre un conteo y el siguiente entra en uno solo; el segundo ya no la repite.
select pg_temp.rl('despues', 30);
insert into e select 'c4', pg_temp.conteo('cnt-4', 'ING', pg_temp.esp());
select is((select jsonb_array_length(j -> 'usuarios') from e where k = 'c4'), 1, 'el corte siguiente solo trae al usuario nuevo');
select is((select (j -> 'usuarios' -> 0 ->> 'neto')::numeric from e where k = 'c4'), 30.00, 'y lo de después del cierre');
select lives_ok(format($$select public.cerrar_arqueo(%L, null)$$, (select j ->> 'conteo_id' from e where k = 'c4')), 'cierre del cuarto');
select is((select sum(m.delta) from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id join app.arqueo_conteo c on c.caja_id = m.caja_id
  where c.id = (select (j ->> 'conteo_id')::uuid from e where k = 'c4') and o.seq > c.desde_seq and o.seq <= c.hasta_seq), 30.00, 'la ventana (desde, hasta] del conteo tiene solo esa operación');
select is((select count(*)::int from app.operacion o join app.caja k on k.id = o.caja_id where k.codigo = 'ING' and o.seq > (select max(hasta_seq) from app.arqueo_conteo where caja_id = k.id)), 0,
  'ninguna operación de la caja quedó fuera de los cortes');
select is((select count(*)::int from app.arqueo_conteo c1 join app.arqueo_conteo c2 on c2.caja_id = c1.caja_id and c2.n > c1.n and c2.desde_seq < c1.hasta_seq
  join app.arqueo a1 on a1.conteo_id = c1.id join app.arqueo a2 on a2.conteo_id = c2.id), 0, 'las ventanas de los arqueos cerrados no se solapan');
select is((select count(*)::int from app.arqueo_conteo c1 join app.arqueo a on a.conteo_id = c1.id
  join app.arqueo_conteo c2 on c2.caja_id = c1.caja_id and c2.n > c1.n and c2.id in (select conteo_id from app.arqueo) and c2.desde_seq <> c1.hasta_seq
  where not exists (select 1 from app.arqueo_conteo x join app.arqueo ax on ax.conteo_id = x.id where x.caja_id = c1.caja_id and x.n > c1.n and x.n < c2.n)), 0,
  'ni dejan huecos: cada arqueo cerrado empieza donde terminó el anterior');

-- ============================================================ USD, otra caja y el historial
select pg_temp.adm();
select pg_temp.ro('usd', jsonb_build_object('sentido', 'entrada', 'caja', 'IUS', 'tc', 6.96, 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 250))));
select pg_temp.con();
insert into e select 'u1', public.registrar_conteo('cnt-usd', pg_temp.caja('IUS'), '{"100": 2, "50": 1}');
select is((select j ->> 'contado' from e where k = 'u1')::numeric, 250.00, 'USD: 2 de 100 y 1 de 50');
select is((select j ->> 'diferencia' from e where k = 'u1')::numeric, 0.00, 'cuadra en dólares, sin mezclar con los bolivianos');
select is((select j ->> 'moneda' from e where k = 'u1'), 'USD', 'moneda USD');
select is((select count(*)::int from public.arqueos_anteriores(pg_temp.caja('IUS'))), 1, 'el historial es por caja: IUS tiene uno');
select is((select count(*)::int from public.arqueos_anteriores(pg_temp.caja('ING'))), 4, 'cuatro conteos en ING (uno recontado)');
select is((select string_agg(estado, ',' order by fecha, hora, conteo_id) from (select * from public.arqueos_anteriores(pg_temp.caja('ING'))) x where estado = 'recontado'), 'recontado', 'solo uno recontado');
select matches(pg_temp.err(format($$select * from public.arqueos_anteriores(%L, 0)$$, pg_temp.caja('ING'))), '^P0001: El límite es de 1 a 100', 'límite inválido');
select is((select conteo_id from public.arqueos_anteriores(pg_temp.caja('ING'), 1)), (select (j ->> 'conteo_id')::uuid from e where k = 'c4'), 'del más nuevo al más viejo');

-- ============================================================ lectura y aislamiento
set local role authenticated;
select pg_temp.aux();
select is((select count(*)::int from app.arqueo_conteo), 0, 'AUX no lee los conteos (RLS)');
select is((select count(*)::int from app.arqueo), 0, 'ni los cierres');
select pg_temp.con();
select is((select count(*)::int from app.arqueo_conteo), 5, 'CON lee los de su org');
select pg_temp.admb();
select is((select count(*)::int from app.arqueo_conteo), 0, 'otra org no lee nada');
reset role;
select pg_temp.admb();
select matches(pg_temp.err(format($$select public.arqueo_detalle(%L)$$, (select j ->> 'conteo_id' from e where k = 'c4'))), '^P0002: Conteo no encontrado', 'otra org no ve el detalle');
select matches(pg_temp.err(format($$select public.cerrar_arqueo(%L, 'x')$$, (select j ->> 'conteo_id' from e where k = 'c4'))), '^P0002: Conteo no encontrado', 'ni cierra');
select matches(pg_temp.err(format($$select public.registrar_conteo('b1', %L, '{"10": 1}')$$, pg_temp.caja('ING'))), '^P0002: Caja no encontrada', 'ni cuenta una caja ajena');

-- ============================================================ auditoría y cuadre final
select ok((select count(*) from app.audit_log where tabla = 'arqueo_conteo' and accion = 'INSERT' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') >= 5,
  'los conteos quedan en la bitácora');
select ok((select count(*) from app.audit_log where tabla = 'arqueo' and accion = 'INSERT' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001') >= 3, 'y los cierres');
select pg_temp.adm();
select is(pg_temp.cuadre(), '', 'control general: cada caja = su cuenta en el mayor');

-- ============================================================ reglas del arqueo y de la anulación (cada una falla si se rompe)
-- Un lote con un ingreso y el egreso que dependía de él: se anula el egreso primero (orden de la más nueva a la más vieja).
select pg_temp.adm();
select pg_temp.rl('dep_ing', 50, 0, 'AHO');
select pg_temp.ro('dep_egr', jsonb_build_object('sentido', 'salida', 'caja', 'AHO', 'lineas',
  jsonb_build_array(jsonb_build_object('concepto', 'RET', 'importe', pg_temp.saldo('AHO')))));
select is(pg_temp.saldo('AHO'), 0.00, 'el egreso vació la caja AHO: depende del ingreso anterior');
select lives_ok(format($$select pg_temp.anular(array[%L, %L]::uuid[], 'ingreso y egreso mal cargados')$$, pg_temp.id('dep_ing'), pg_temp.id('dep_egr')),
  'el lote con el ingreso primero en la lista se anula: el egreso va antes');
select is((select o.seq from app.operacion o where o.revierte_a = pg_temp.id('dep_egr')) < (select o.seq from app.operacion o where o.revierte_a = pg_temp.id('dep_ing')), true,
  'primero la anulación del egreso, después la del ingreso');
select is(pg_temp.cuadre(), '', 'caja = mayor tras el lote dependiente');

-- Un segundo conteo sin cerrar el primero conserva el desde del último arqueo cerrado.
select pg_temp.con();
insert into e select 'a0', pg_temp.conteo('cnt-a0', 'AHO', pg_temp.saldo('AHO'));
select lives_ok(format($$select public.cerrar_arqueo(%L, null)$$, (select j ->> 'conteo_id' from e where k = 'a0')), 'arqueo cerrado de AHO');
select pg_temp.adm();
select pg_temp.rl('a_mov1', 70, 0, 'AHO');
select pg_temp.con();
insert into e select 'a1', pg_temp.conteo('cnt-a1', 'AHO', pg_temp.saldo('AHO') - 5);
select pg_temp.adm();
select pg_temp.rl('a_mov2', 30, 0, 'AHO');
select pg_temp.con();
insert into e select 'a2', pg_temp.conteo('cnt-a2', 'AHO', pg_temp.saldo('AHO'));
select is((select c2.desde_seq from app.arqueo_conteo c2 where c2.id = (select (j ->> 'conteo_id')::uuid from e where k = 'a2')),
  (select c0.hasta_seq from app.arqueo_conteo c0 where c0.id = (select (j ->> 'conteo_id')::uuid from e where k = 'a0')),
  'el segundo conteo sin cierre previo empieza donde terminó el arqueo cerrado');
select is((select c2.desde_seq from app.arqueo_conteo c2 where c2.id = (select (j ->> 'conteo_id')::uuid from e where k = 'a2')),
  (select c1.desde_seq from app.arqueo_conteo c1 where c1.id = (select (j ->> 'conteo_id')::uuid from e where k = 'a1')), 'igual que el primero: un recuento no acorta la ventana');
select is((select (j ->> 'saldo_inicial')::numeric + (select sum((u ->> 'neto')::numeric) from jsonb_array_elements(j -> 'usuarios') u) from e where k = 'a2'),
  (select (j ->> 'esperado')::numeric from e where k = 'a2'), 'esperado = saldo inicial + lo movido, también en el recuento');
select is((select (j ->> 'saldo_inicial')::numeric from e where k = 'a2'), (select (j ->> 'esperado')::numeric from e where k = 'a0'), 'con el saldo inicial del arqueo cerrado');

-- Cierres por SQL directo: con diferencia sin justificar y con un conteo de otra caja.
insert into e select 'a3', pg_temp.conteo('cnt-a3', 'AHO', pg_temp.saldo('AHO') - 10);
select matches(pg_temp.err(format($$insert into app.arqueo (org_id, caja_id, conteo_id) select org_id, caja_id, id from app.arqueo_conteo where id = %L$$,
  (select j ->> 'conteo_id' from e where k = 'a3'))), '^P0001: un arqueo con diferencia se cierra con una justificación', 'por SQL directo, con diferencia y sin justificación: rechazado');
select matches(pg_temp.err(format($$insert into app.arqueo (org_id, caja_id, conteo_id, justificacion) select org_id, %L, id, 'x' from app.arqueo_conteo where id = %L$$,
  pg_temp.caja('IUS'), (select j ->> 'conteo_id' from e where k = 'a3'))), '^P0001: el conteo no es de esta caja', 'por SQL directo, con un conteo de otra caja: rechazado');
-- Justificación con caracteres prohibidos
select matches(pg_temp.err(format($$select public.cerrar_arqueo(%L, %L)$$, (select j ->> 'conteo_id' from e where k = 'a3'), 'billete' || chr(8238) || 'dañado')),
  '^P0001: La justificación contiene caracteres no permitidos', 'cerrar_arqueo rechaza caracteres de dirección de texto');
select matches(pg_temp.err(format($$insert into app.arqueo (org_id, caja_id, conteo_id, justificacion) select org_id, caja_id, id, %L from app.arqueo_conteo where id = %L$$,
  'billete' || chr(8238) || 'dañado', (select j ->> 'conteo_id' from e where k = 'a3'))), '^23514: ', 'y la tabla también');
-- Otro usuario repite un cierre ajeno
select lives_ok(format($$select public.cerrar_arqueo(%L, 'faltan Bs 10 de cambio')$$, (select j ->> 'conteo_id' from e where k = 'a3')), 'CON cierra el conteo con diferencia');
select pg_temp.adm();
select matches(pg_temp.err(format($$select public.cerrar_arqueo(%L, 'faltan Bs 10 de cambio')$$, (select j ->> 'conteo_id' from e where k = 'a3'))),
  '^P0001: Este arqueo ya está cerrado', 'otro usuario no repite el cierre de CON ni con la misma justificación');
-- AUX en arqueo_detalle
select pg_temp.sec();
select matches(pg_temp.err(format($$select public.arqueo_detalle(%L)$$, (select j ->> 'conteo_id' from e where k = 'c3'))), '^42501: Esa caja no está a tu cargo', 'SEC no ve el detalle de un conteo de ingresos');

-- Conteo de la caja destino justo después de un traspaso: el corte incluye lo recibido.
select pg_temp.adm();
select pg_temp.rl('t_base', 200, 0, 'ING');
select pg_temp.ro('traspaso', jsonb_build_object('sentido', 'salida', 'caja', 'ING', 'caja_destino', 'IUS', 'importe_destino', 25, 'tc', 6.96,
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'TRASP', 'importe', 174))));
select pg_temp.con();
insert into e select 't1', public.registrar_conteo('cnt-t1', pg_temp.caja('IUS'), '{"100": 2, "50": 1, "20": 1, "5": 1}', 'Tras el traspaso');
select is((select hasta_seq from app.arqueo_conteo where id = (select (j ->> 'conteo_id')::uuid from e where k = 't1')), (select seq from app.operacion where id = pg_temp.id('traspaso')),
  'el conteo de la caja destino llega hasta el traspaso recibido');
select is((select (j ->> 'diferencia')::numeric from e where k = 't1'), 0.00, 'y cuadra: lo recibido en el traspaso está en el esperado (275 USD)');
select is((select (u ->> 'entradas')::numeric from jsonb_array_elements((select j -> 'usuarios' from e where k = 't1')) u where u ->> 'usuario' = 'adm-a@test.local'), 275.00,
  'el traspaso aparece como entrada de quien lo registró en la caja destino');

-- Con session_replication_role = replica (restaurar solo datos) el seq dado se conserva: no se renumera.
reset role;
set local session_replication_role = replica;
insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, seq, txid)
select org_id, fecha, sentido, caja_id, moneda, 1, serie, 99999999, 777000777, txid from app.operacion where id = pg_temp.id('viejo');
reset session_replication_role;
select is((select seq from app.operacion where numero = 99999999 and serie = 'HR'), 777000777::bigint, 'en modo replica el seq que trae el dato se conserva (no se renumera)');

select * from finish();
rollback;
