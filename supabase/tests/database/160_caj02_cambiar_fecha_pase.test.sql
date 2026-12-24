select plan(97);
begin;

-- BAN-01 / ARQ: cierre del día (docs/plan-cierre-a-banco.md). No depende del día en que corre: los días pasados son del año anterior (a-1 es el anterior a ese)
-- y «hoy» sale de app.hoy(). La historia corre en orden, porque solo se precierra hoy o el último día con operaciones.

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'adm2-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.adm2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy(pg_temp.org()) $$;
create function pg_temp.a() returns int language sql as $$ select extract(year from pg_temp.hoy())::int - 1 $$; -- el año anterior
create function pg_temp.d(p_mes int, p_dia int, p_menos int default 0) returns date language sql as $$ select make_date(pg_temp.a() - p_menos, p_mes, p_dia) $$;

select pg_temp.admb();
select public.abrir_gestion(extract(year from pg_temp.hoy())::int);
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(pg_temp.a() - 1, pg_temp.a() + 2) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
select pg_temp.org(), 'v0', 'Plan 0', pg_temp.d(1, 1, 1), 'a0000000-0000-0000-0000-00000000000a';
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon, v.activa
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB', true),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false, 'BOB', true),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB', true),
  ('13', 'Caja ingresos USD', 'deudora', 'activo', true, false, 'USD', true),
  ('15', 'Banco Uno Bs', 'deudora', 'activo', true, false, 'BOB', true),
  ('16', 'Banco del ahorro', 'deudora', 'activo', true, false, 'BOB', true),
  ('17', 'Banco Uno USD', 'deudora', 'activo', true, false, 'USD', true),
  ('18', 'Banco Nueve', 'deudora', 'activo', true, false, 'BOB', true),
  ('19', 'Banco de ahorros', 'deudora', 'activo', true, false, 'BOB', true),
  ('14', 'Cuentas por cobrar', 'deudora', 'activo', true, false, 'BOB', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('22', 'Cuentas por pagar', 'acreedora', 'pasivo', true, false, 'BOB', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('42', 'Ganancia de cambio', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('43', 'Grupo 43', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('431', 'Grupo 431', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('43101', 'Grupo 43101', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('4310103', 'Sobrantes de arqueo', 'acreedora', 'ingreso', true, false, 'BOB', false),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB', true),
  ('51', 'Gasto', 'deudora', 'gasto', true, false, 'BOB', true),
  ('6', 'Otros gastos', 'deudora', 'gasto', false, false, 'BOB', true),
  ('62', 'Pérdida de cambio', 'deudora', 'gasto', true, false, 'BOB', true),
  ('64', 'Grupo 64', 'deudora', 'gasto', false, false, 'BOB', true),
  ('641', 'Grupo 641', 'deudora', 'gasto', false, false, 'BOB', true),
  ('64101', 'Grupo 64101', 'deudora', 'gasto', false, false, 'BOB', true),
  ('6410101', 'Faltantes de caja', 'deudora', 'gasto', true, false, 'BOB', false)) v (codigo, nombre, nat, clase, imp, aux, mon, activa)
where p.org_id = pg_temp.org();

select public.guardar_centro_costo('ADM', 'Administración', pg_temp.d(1, 1, 1));
select public.marcar_cuenta_deuda('14', 'cobrar');
select public.marcar_cuenta_deuda('22', 'pagar');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'CB', 'OI', 'RC']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno Bs', 'Banco Uno', '100-200', 'BOB', '15');
select public.guardar_cuenta_bancaria('BNA', 'Banco del ahorro', 'Banco Dos', '300-400', 'BOB', '16');
select public.guardar_cuenta_bancaria('BU1', 'Banco Uno USD', 'Banco Uno', '500-600', 'USD', '17');
select public.guardar_cuenta_bancaria('BAH', 'Banco de ahorros Bs', 'Banco Dos', '700-800', 'BOB', '19', 'ahorro');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('VARIOS', 'Ingreso vario', 'ingreso_libre', 'OI', null, false, true);
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON,ADM}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON,ADM}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select pg_temp.con(); -- guardar_tarifa es solo de CON
select public.guardar_tarifa('HOJA', pg_temp.d(1, 1, 1), 90);
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.guardar_regla(c, 'entrada', null, pg_temp.d(1, 1, 1), '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'LIBRE', 'VARIOS']) c;
select public.guardar_regla('EGR', 'salida', null, pg_temp.d(1, 1, 1), '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, pg_temp.d(1, 1, 1), '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select public.guardar_regla('AHORRO', 'entrada', null, pg_temp.d(1, 1, 1),
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('DEUDAE', 'entrada', null, pg_temp.d(1, 1, 1),
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, pg_temp.d(1, 1, 1),
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10)
from generate_series(1, 2) n;
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(pg_temp.a() - 1, pg_temp.a() + 3) g where v.org_id = pg_temp.org();
create temp table sem as select s.lunes from app.semanas_cobrables(pg_temp.org(), pg_temp.hoy()) s;
grant select on sem to authenticated;
create function pg_temp.sem(n int) returns date language sql as $$ select lunes from sem order by lunes desc offset n limit 1 $$;

select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
insert into app.plan_cuentas (org_id, codigo, nombre) values ('bbbbbbbb-0000-0000-0000-000000000001', 'vb', 'Borrador B');
select public.guardar_caja('BING', 'Caja B', 'ingresos', 'BOB', '11');
select pg_temp.adm();

create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
-- El mismo rechazo de la barrera, venga de donde venga.
create function pg_temp.barrado(p text) returns boolean language plpgsql as $$
declare h text; m text;
begin
  execute p; perform pg_temp.flush(); return false;
exception when others then
  get stacked diagnostics h = pg_exception_hint, m = message_text;
  if h = 'precierre' then return true; end if;
  raise notice 'otro error: %', m;
  return false;
end $$;
create temp sequence sq start 70000;
create function pg_temp.op(p jsonb) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(p || jsonb_build_object('idempotency_key', 'k-' || nextval('sq')), true);
  perform pg_temp.flush();
  return v;
end $$;
-- Ingreso en una caja con una fecha.
create function pg_temp.ing(p_imp numeric, p_fecha date, p_caja text default 'ING', p_tc numeric default null) returns uuid language sql as $$
  select pg_temp.op(jsonb_strip_nulls(jsonb_build_object('sentido', 'entrada', 'caja', p_caja, 'fecha', p_fecha::text, 'tc', p_tc,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', p_imp))))) $$;
create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where org_id = pg_temp.org() and codigo = p $$;
create function pg_temp.saldo(p text, p_hasta date default 'infinity') returns numeric language sql security definer as $$
  select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = pg_temp.caja(p) and fecha <= p_hasta $$;
create function pg_temp.cortes(p_monto numeric, p_moneda text) returns jsonb language plpgsql as $$
declare v_c numeric; v_r numeric := p_monto; v_n int; v_j jsonb := '{}'::jsonb;
begin
  foreach v_c in array app.cortes_arqueo(p_moneda) loop
    v_n := floor(v_r / v_c);
    if v_n > 0 then v_j := v_j || jsonb_build_object(trim_scale(v_c)::text, v_n); v_r := v_r - v_n * v_c; end if;
  end loop;
  return v_j;
end $$;
create temp table res (k text primary key, j jsonb);
grant all on res to authenticated;
create function pg_temp.r(p text) returns jsonb language sql as $$ select j from res where k = p $$;
create function pg_temp.guarda(p_k text, p_j jsonb) returns jsonb language sql as $$
  insert into res values (p_k, p_j) on conflict (k) do update set j = excluded.j returning j $$;
create function pg_temp.conteo(p_k text, p_caja text, p_monto numeric, p_motivo text default 'Recuento de prueba') returns jsonb language sql as $$
  select pg_temp.guarda(p_k, public.registrar_conteo(p_k, pg_temp.caja(p_caja), pg_temp.cortes(p_monto, case when p_caja = 'IUS' then 'USD' else 'BOB' end), p_motivo)) $$;
create function pg_temp.cid(p_k text) returns uuid language sql as $$ select (pg_temp.r(p_k) ->> 'conteo_id')::uuid $$;
create function pg_temp.arquear(p_k text) returns jsonb language sql as $$ select public.cerrar_arqueo(pg_temp.cid(p_k), 'Faltante en investigación') $$;
create function pg_temp.pre() returns uuid language sql security definer as $$ select (app.precierre_vigente(pg_temp.org())).id $$;
create function pg_temp.pre_fecha() returns date language sql security definer as $$ select (app.precierre_vigente(pg_temp.org())).fecha $$;
create function pg_temp.pases() returns jsonb language sql security definer as $$
  select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', app.fecha_pase(pg_temp.org(), pg_temp.pre_fecha()))), '{}')
  from app.cierre_cajas(pg_temp.org(), pg_temp.pre_fecha(), pg_temp.pre()) x where x.importe > 0 $$;
create function pg_temp.cerrar(p_k text) returns jsonb language plpgsql as $$
declare v jsonb;
begin v := public.cerrar_dia(p_k, pg_temp.pre(), pg_temp.pases()); perform pg_temp.flush(); return v; end $$;
create function pg_temp.ajustar(p_k text) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.con();
  perform public.preparar_ajuste('aj-' || p_k, pg_temp.cid(p_k), 'Billete faltante', 'Acta ficticia 1');
  perform pg_temp.adm();
  v := public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid(p_k)));
  perform pg_temp.flush();
  return v;
end $$;
-- Las operaciones del pase del cierre del día D, y las líneas de su asiento.
create function pg_temp.pase(p_dia date, p_caja text) returns app.operacion language sql security definer as $$
  select o.* from app.operacion o where o.org_id = pg_temp.org() and o.origen = 'cierre_pase' and o.fecha = p_dia + 1 and o.caja_id = pg_temp.caja(p_caja) $$;
create function pg_temp.lin(p_id uuid) returns text language sql security definer as $$
  select string_agg(c.codigo || case when l.debe > 0 then ' D ' || l.debe else ' H ' || l.haber end, ' | ' order by l.n)
  from app.asiento a join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where a.operacion_id = p_id $$;
create function pg_temp.n_ops() returns int language sql security definer as $$ select count(*)::int from app.operacion where org_id = pg_temp.org() $$;
create function pg_temp.resultado() returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = pg_temp.org() and c.clase in ('ingreso', 'gasto') $$;
-- Control: cada caja según sus operaciones = el saldo de su cuenta en el mayor.
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum(m.delta), 0) from app.caja_movimiento m where m.org_id = k.org_id and m.caja_id = k.id) as ops,
    (select coalesce(sum(case when k.moneda = 'USD' then l.importe_me * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0)
     from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = pg_temp.org() and s.ops <> s.mayor $$;
grant execute on all functions in schema pg_temp to authenticated;

-- ============================================================ estructura
select is((select count(*)::int from pg_class where oid = any (array['app.precierre', 'app.precierre_saldo', 'app.precierre_fin', 'app.cierre_caja',
  'app.arqueo_ajuste', 'app.arqueo_ajuste_hecho', 'app.cierre_config']::regclass[]) and relrowsecurity), 7, 'las tablas nuevas tienen RLS');
select ok(not has_table_privilege('authenticated', 'app.precierre', 'insert') and not has_table_privilege('authenticated', 'app.precierre_fin', 'insert')
  and not has_table_privilege('authenticated', 'app.arqueo_ajuste', 'insert') and not has_table_privilege('anon', 'app.precierre', 'select'),
  'authenticated solo lee, anon nada');
select is((select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('cierre_estado', 'precierre_dia', 'reabrir_dia',
  'preparar_ajuste', 'autorizar_ajuste', 'cerrar_dia', 'fijar_destino_cierre', 'guardar_cuentas_arqueo', 'guardar_fecha_pase', 'cierre_configuracion', 'registrar_conteo')
  and has_function_privilege('anon', p.oid, 'execute')), 0, 'anon no ejecuta ninguna');

-- ============================================================ configuración: destino por caja (punto 13)
select pg_temp.aux();
select matches(pg_temp.err($$select public.fijar_destino_cierre('ING', 'BN1')$$), '^42501', 'AUX no decide a dónde va la plata');
select matches(pg_temp.err($$select public.guardar_cuentas_arqueo('41', '51')$$), '^42501', 'ni las cuentas del ajuste');
select matches(pg_temp.err($$select public.guardar_fecha_pase(true)$$), '^42501', 'ni la fecha del pase');
select pg_temp.con();
select lives_ok($$select public.fijar_destino_cierre('ING', 'BN1')$$, 'CON fija el banco de la caja de ingresos');
select lives_ok($$select public.guardar_cuentas_arqueo('51', '41')$$, 'y las cuentas del ajuste');
reset role;
delete from app.cierre_config where org_id = pg_temp.org(); -- la historia sigue con las cuentas del plan modelo
-- Lo que sigue usa fechas del año pasado: con el fin de semana desactivado no dependen del día en que caigan.
insert into app.cierre_config (org_id, pase_salta_domingo) values (pg_temp.org(), false);
select pg_temp.adm();
select matches(pg_temp.err($$select public.fijar_destino_cierre('ING', 'BU1')$$), '^P0001: El destino de una caja de efectivo es una cuenta de banco de su misma moneda', 'de su misma moneda');
select matches(pg_temp.err($$select public.fijar_destino_cierre('ING', 'AHO')$$), '^P0001: El destino', 'y un banco, no otra caja');
select matches(pg_temp.err($$select public.guardar_cuentas_arqueo('41', '999')$$), '^P0001: La cuenta 999 no sirve', 'cuenta del ajuste inexistente');
select matches(pg_temp.err($$select public.guardar_cuentas_arqueo('11', '41')$$), '^P0001: La cuenta 11 no sirve', 'ni la de una caja');

-- ============================================================ fin de mes: el periodo siguiente cerrado o inexistente (puntos 16 y 30)
select lives_ok($$select pg_temp.ing(1000, pg_temp.d(6, 30, 1))$$, 'sin ningún cierre no hay barrera: se registra con fecha pasada');
select lives_ok($$select pg_temp.ing(1, pg_temp.d(6, 29, 1))$$, 'y con una anterior');
select pg_temp.con();
select matches(pg_temp.err($$select public.precierre_dia('p-x', pg_temp.d(6, 29, 1))$$), '^P0001: Ese día no se puede precerrar', 'con operaciones posteriores, ese día no se precierra (punto 25)');
select lives_ok($$select public.precierre_dia('p-mes', pg_temp.d(6, 30, 1))$$, 'CON hace el precierre del último día con operaciones');
select lives_ok($$select public.precierre_dia('p-mes', pg_temp.d(6, 30, 1))$$, 'repetir la clave no hace otro');
select is((select count(*)::int from app.precierre where org_id = pg_temp.org()), 1, 'un solo precierre');
select is((select saldo from app.precierre_saldo s where s.caja_id = pg_temp.caja('ING')), 1001.00, 'congela el saldo según sistema');
select pg_temp.conteo('mes-ing', 'ING', 1001, null);
select pg_temp.arquear('mes-ing');
-- Forzado sin triggers: con un precierre pendiente la base ya no deja cerrar ese mes (asiento manual); aquí se prueba la defensa de cerrar_dia.
set local session_replication_role = replica;
update app.periodo set estado = 'cerrado' where org_id = pg_temp.org() and pg_temp.d(7, 1, 1) between fecha_inicio and fecha_fin;
set local session_replication_role = origin;
select matches(pg_temp.err($$select pg_temp.cerrar('c-mes')$$), '^P0001: No se puede cerrar: el día siguiente no admite asientos \(el periodo', 'periodo siguiente cerrado: no se cierra');
update app.periodo set estado = 'abierto' where org_id = pg_temp.org() and pg_temp.d(7, 1, 1) between fecha_inicio and fecha_fin;
set local session_replication_role = replica;
update app.periodo set fecha_inicio = fecha_inicio + 1 where org_id = pg_temp.org() and fecha_inicio = pg_temp.d(7, 1, 1);
set local session_replication_role = origin;
select matches(pg_temp.err($$select pg_temp.cerrar('c-mes')$$), '^P0001: No se puede cerrar: el día siguiente no admite asientos \(no existe periodo', 'periodo siguiente inexistente: no se cierra');
set local session_replication_role = replica;
update app.periodo set fecha_inicio = fecha_inicio - 1 where org_id = pg_temp.org() and fecha_inicio = pg_temp.d(7, 1, 1) + 1;
set local session_replication_role = origin;
select is((select count(*)::int from app.precierre_fin where org_id = pg_temp.org()), 0, 'el cierre fallido no dejó nada');
select lives_ok($$select pg_temp.cerrar('c-mes')$$, 'con el periodo abierto, se cierra');
select is((pg_temp.pase(pg_temp.d(6, 30, 1), 'ING')).total, 1001.00, 'el pase lleva la fecha del mes siguiente');

-- ============================================================ sábado con el pase configurado para el lunes («por confirmar»)
create function pg_temp.sab() returns date language sql as $$ select pg_temp.d(7, 1, 1) + ((13 - extract(isodow from pg_temp.d(7, 1, 1))::int) % 7) $$;
create function pg_temp.pase_de(p_fecha date) returns app.operacion language sql security definer as $$
  select o.* from app.operacion o where o.org_id = pg_temp.org() and o.origen = 'cierre_pase' and o.fecha = p_fecha and o.caja_id = pg_temp.caja('ING') $$;
-- El banco atiende de lunes a viernes (SIS-175): sin nada configurado, el fin de semana se salta.
reset role;
delete from app.cierre_config where org_id = pg_temp.org();
select pg_temp.con();
select is(public.cierre_configuracion() ->> 'salta_domingo', 'true', 'sin nada configurado, la pantalla lo muestra activado');
reset role;
select is((select column_default from information_schema.columns where table_schema = 'app' and table_name = 'cierre_config' and column_name = 'pase_salta_domingo'),
  'true', 'y una configuración nueva nace activada');
select is(array[app.fecha_pase(pg_temp.org(), pg_temp.sab() - 1), app.fecha_pase(pg_temp.org(), pg_temp.sab()), app.fecha_pase(pg_temp.org(), pg_temp.sab() + 1)],
  array[pg_temp.sab() + 2, pg_temp.sab() + 2, pg_temp.sab() + 2], 'los pases de viernes, sábado y domingo van el lunes');
select pg_temp.con();
select lives_ok($$select public.guardar_fecha_pase(true)$$, 'CON configura que el pase del sábado vaya el lunes');
select pg_temp.adm();
select lives_ok($$select pg_temp.ing(300, pg_temp.sab())$$, 'ventas del sábado');
select lives_ok($$select public.precierre_dia('p-sab', pg_temp.sab())$$, 'precierre del sábado');
select is((public.cierre_estado() ->> 'manana')::date, pg_temp.sab() + 2, 'el aviso anuncia el lunes');
select lives_ok($$select pg_temp.ing(50, pg_temp.sab() + 1)$$, 'entra una venta del domingo');
select pg_temp.con();
select pg_temp.conteo('sab', 'ING', 300, null);
select pg_temp.arquear('sab');
select lives_ok($$select pg_temp.cerrar('c-sab')$$, 'cierre del sábado');
select is((pg_temp.pase_de(pg_temp.sab() + 2)).total, 300.00, 'el pase lleva la fecha del lunes');
select is(pg_temp.saldo('ING', pg_temp.sab() + 1), 350.00, 'el domingo el dinero sigue en caja');
select matches(pg_temp.err($$select public.precierre_dia('p-dom', pg_temp.sab() + 1)$$), '^P0001: Ese día no se puede precerrar', 'el domingo no se cierra aparte: el pase se duplicaría');
select lives_ok($$select pg_temp.ing(5, pg_temp.sab() + 2)$$, 'ventas del lunes');
select lives_ok($$select public.precierre_dia('p-lun', pg_temp.sab() + 2)$$, 'precierre del lunes, que abarca el domingo');
select pg_temp.conteo('lun', 'ING', 55, null);
select pg_temp.arquear('lun');
select lives_ok($$select pg_temp.cerrar('c-lun')$$, 'cierre del lunes');
select is((pg_temp.pase_de(pg_temp.sab() + 3)).total, 55.00, 'pasa solo lo del domingo y el lunes, una vez');
select is(pg_temp.saldo('ING'), 0.00, 'la caja queda en 0,00');
select is(pg_temp.cuadre(), '', 'caja = mayor con el pase del lunes');
select pg_temp.adm();
select lives_ok($$select public.guardar_fecha_pase(false)$$, 'se vuelve al valor por defecto');

-- ============================================================ feriados: el pase avanza al primer día hábil (22-dic)
create function pg_temp.caso_feriado() returns jsonb language plpgsql as $$
declare v jsonb; v_d date := pg_temp.sab() + 4;
begin
  begin
    perform pg_temp.con();
    perform public.guardar_feriados(jsonb_build_array(jsonb_build_object('fecha', v_d + 1, 'nombre', 'Feriado ficticio'),
      jsonb_build_object('fecha', v_d + 2, 'nombre', 'Puente ficticio')));
    perform pg_temp.adm(); perform pg_temp.ing(70, v_d); perform public.precierre_dia('p-fer', v_d);
    v := jsonb_build_object('anuncia', (public.cierre_estado() ->> 'manana')::date - v_d);
    perform pg_temp.con(); perform pg_temp.conteo('fer', 'ING', 70, null); perform pg_temp.arquear('fer'); perform pg_temp.cerrar('c-fer');
    v := v || jsonb_build_object('pase', (pg_temp.pase_de(v_d + 3)).total, 'en_caja', pg_temp.saldo('ING', v_d + 2), 'cuadre', pg_temp.cuadre());
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;
create temp table fer as select pg_temp.caso_feriado() as j;
select is((select j from fer), '{"anuncia": 3, "pase": 70.00, "en_caja": 70.00, "cuadre": ""}'::jsonb, 'con dos feriados seguidos el cierre se hace y el dinero pasa a banco el primer día hábil');
-- Un feriado que cae sobre un pase ya hecho: se avisa, el pase no se toca.
create function pg_temp.caso_aviso() returns jsonb language plpgsql as $$
declare v jsonb; v_d date := pg_temp.sab() + 4;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(70, v_d); perform public.precierre_dia('p-avi', v_d);
    perform pg_temp.con(); perform pg_temp.conteo('avi', 'ING', 70, null); perform pg_temp.arquear('avi'); perform pg_temp.cerrar('c-avi');
    v := jsonb_build_object(
      'otro_dia', public.guardar_feriados(jsonb_build_array(jsonb_build_object('fecha', v_d + 20, 'nombre', 'Feriado lejano'))),
      'sobre_el_pase', public.guardar_feriados(jsonb_build_array(jsonb_build_object('fecha', v_d + 1, 'nombre', 'Feriado ficticio'))) like 'Ojo: el cierre del % pasó el dinero a banco con fecha %',
      'sigue', (pg_temp.pase_de(v_d + 1)).total);
    -- Quitarlo vuelve a dejar el pase como estaba: sin aviso (se fija «hoy» en el día cerrado para poder borrarlo).
    perform pg_temp.adm();
    execute format('create or replace function app.hoy(p_org uuid) returns date language sql stable as %L', 'select ' || quote_literal(v_d) || '::date');
    perform pg_temp.con();
    v := v || jsonb_build_object('al_quitarlo', public.borrar_feriado(v_d + 1));
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;
select is(pg_temp.caso_aviso(), '{"otro_dia": null, "sobre_el_pase": true, "sigue": 70.00, "al_quitarlo": null}'::jsonb, 'un feriado sobre un pase ya hecho se avisa; otro día o volver atrás, no');
select pg_temp.adm();

-- ============================================================ saldo cero con movimiento: se cuenta y no hay pase (punto 17)
select pg_temp.adm();
select lives_ok($$select pg_temp.ing(40, pg_temp.d(8, 15, 1))$$, 'entra');
select lives_ok($$select pg_temp.op(jsonb_build_object('sentido', 'salida', 'caja', 'ING', 'fecha', pg_temp.d(8, 15, 1)::text,
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGR', 'importe', 40))))$$, 'y sale todo');
select lives_ok($$select public.precierre_dia('p-cero', pg_temp.d(8, 15, 1))$$, 'precierre');
select matches(pg_temp.err($$select pg_temp.cerrar('c-cero')$$), '^P0001: Falta contar Caja ingresos Bs', 'con movimiento hay que contarla aunque quede en cero');
select pg_temp.conteo('cero', 'ING', 0, null);
select pg_temp.arquear('cero');
select lives_ok($$select pg_temp.cerrar('c-cero')$$, 'cierre');
select is((pg_temp.pase(pg_temp.d(8, 15, 1), 'ING')).id, null, 'con importe 0 no se crea el pase');

-- ============================================================ el ejemplo del CEO, el 31 de diciembre (10.000 / 9.980 / 20)
select pg_temp.adm();
select lives_ok($$select pg_temp.ing(10000, pg_temp.d(12, 31, 1))$$, 'ventas del 31 de diciembre');
select lives_ok($$select pg_temp.op(jsonb_build_object('sentido', 'entrada', 'caja', 'AHO', 'fecha', pg_temp.d(12, 31, 1)::text, 'persona_id', pg_temp.id('juan'),
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'importe', 100))))$$, 'y ahorro');
select matches(pg_temp.err($$select public.fijar_destino_cierre('AHO', 'BAH')$$), '^P0001: La caja de ahorro no pasa sola al banco', 'el ahorro no tiene pase (CAJ-01)');
select pg_temp.con();
select pg_temp.conteo('control', 'ING', 9000, null);
select matches(pg_temp.err($$select pg_temp.conteo('control2', 'ING', 10000, null)$$), '^P0001: Esta caja ya se contó: escribe el motivo', 'desde el segundo conteo pide motivo (punto 6)');
select matches(pg_temp.err($$select pg_temp.conteo('control2', 'ING', 10000, 'x')$$), '^P0001: Escribe el motivo del nuevo conteo', 'un motivo de una letra no sirve');
select lives_ok($$select public.precierre_dia('p-31', pg_temp.d(12, 31, 1))$$, 'precierre del 31');
select is((select saldo from app.precierre_saldo where precierre_id = pg_temp.pre() and caja_id = pg_temp.caja('ING')), 10000.00, 'saldo congelado 10.000');
select matches(pg_temp.err($$select pg_temp.cerrar('c-31')$$), '^P0001: Falta contar', 'sin contar después del precierre no se cierra (un conteo anterior no sirve)');
select is(public.arqueo_datos(pg_temp.caja('ING')) -> 'pendiente', 'null'::jsonb, 'el conteo de control no se ofrece para cerrar');
select pg_temp.conteo('ceo', 'ING', 9980, null);
select is((pg_temp.r('ceo') ->> 'diferencia')::numeric, -20.00, 'faltan 20');
select pg_temp.conteo('ceo-aho', 'AHO', 100, null);
select pg_temp.arquear('ceo-aho');
select matches(pg_temp.err($$select pg_temp.cerrar('c-31')$$), '^P0001: Falta cerrar el arqueo de Caja ingresos Bs', 'sin el arqueo cerrado no se cierra');

-- 22-dic: un solo paso. Se prueba aparte y se deshace, para seguir abajo con el ajuste preparado de antes.
create function pg_temp.caso_un_paso() returns jsonb language plpgsql as $$
declare v jsonb; v_1 jsonb; v_2 jsonb;
begin
  begin
    reset role;
    update app.cuenta set activa = true where org_id = pg_temp.org() and codigo in ('6410101', '4310103');
    perform pg_temp.aux();
    v := jsonb_build_object('aux', split_part(pg_temp.err($q$select public.registrar_ajuste('aj-uno', pg_temp.cid('ceo'), 'Billete faltante', 'Acta ficticia 1')$q$), ':', 1));
    perform pg_temp.con();
    v_1 := public.registrar_ajuste('aj-uno', pg_temp.cid('ceo'), 'Billete faltante', 'Acta ficticia 1');
    perform pg_temp.flush();
    v_2 := public.registrar_ajuste('aj-uno', pg_temp.cid('ceo'), 'Billete faltante', 'Acta ficticia 1');
    reset role;
    v := v || jsonb_build_object('igual', v_1 = v_2, 'ajustes', (select count(*) from app.operacion where origen = 'arqueo_ajuste'),
      'importe', (select total from app.operacion where origen = 'arqueo_ajuste'));
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;
create temp table uno as select pg_temp.caso_un_paso() as j;
grant select on uno to authenticated;
select pg_temp.con();
select is((select j from uno), '{"aux": "42501", "igual": true, "ajustes": 1, "importe": 20.00}'::jsonb,
  'registrar_ajuste: la contadora lo registra en un paso, repetirlo no duplica y la auxiliar no puede');

-- Ajuste (puntos 8 a 10)
select matches(pg_temp.err($$select public.preparar_ajuste('x', pg_temp.cid('control'), 'motivo', 'acta')$$), '^P0001: Hay un conteo más reciente', 'no se ajusta un conteo que ya no es el último');
select matches(pg_temp.err($$select public.preparar_ajuste('x', pg_temp.cid('ceo-aho'), 'motivo', 'acta')$$), '^P0001: Ese conteo cuadra', 'sin diferencia no hay ajuste');
select matches(pg_temp.err($$select public.preparar_ajuste('x', pg_temp.cid('ceo'), 'motivo', ' ')$$), '^P0001: Escribe el respaldo', 'exige respaldo');
select lives_ok($$select public.preparar_ajuste('aj-ceo', pg_temp.cid('ceo'), 'Billete faltante', 'Acta ficticia 1')$$, 'CON prepara el ajuste');
select lives_ok($$select public.preparar_ajuste('aj-ceo', pg_temp.cid('ceo'), 'Billete faltante', 'Acta ficticia 1')$$, 'repetir la clave no prepara otro');
select matches(pg_temp.err($$select public.preparar_ajuste('aj-otro', pg_temp.cid('ceo'), 'Billete faltante', 'Acta ficticia 1')$$), '^P0001: Ese conteo ya tiene un ajuste', 'ajuste repetido');
select pg_temp.aux();
select matches(pg_temp.err($$select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid('ceo')))$$), '^42501', 'AUX no autoriza un ajuste');
select pg_temp.con();
select is(pg_temp.saldo('ING'), 10000.00, 'sin autorizar no se registra nada');
create temp table r0 as select pg_temp.resultado() as r;
grant select on r0 to authenticated;
-- 22-dic: la contadora registra y aprueba sola (antes lo autorizaba Administración).
select matches(pg_temp.err($$select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid('ceo')))$$),
  '^P0001: La cuenta 6410101 del faltante no está en el plan o está inactiva', 'plan sin la cuenta activa: lo dice y no registra');
update app.cuenta set activa = true where org_id = pg_temp.org() and codigo in ('6410101', '4310103');
select lives_ok($$select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid('ceo'))), pg_temp.flush()$$, 'la contadora, que lo preparó, lo autoriza durante el precierre');
select lives_ok($$select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid('ceo')))$$, 'repetirlo no registra otro');
select is((select count(*)::int from app.operacion where origen = 'arqueo_ajuste'), 1, 'un solo ajuste');
select is((select pg_temp.lin(id) from app.operacion where origen = 'arqueo_ajuste'), '6410101 D 20.00 | 11 H 20.00', 'Debe faltantes 20, Haber caja 20');
select is((select fecha from app.operacion where origen = 'arqueo_ajuste'), pg_temp.d(12, 31, 1), 'con la fecha del día');
select is((select serie || '-' || numero from app.operacion where origen = 'arqueo_ajuste'), 'AJ-1', 'con su recibo');
select matches(pg_temp.err($$select pg_temp.op(('{"sentido":"entrada","caja":"ING","fecha":"' || pg_temp.d(12, 31, 1) || '","lineas":[{"concepto":"ARQ-FALTANTE","importe":1}]}')::jsonb)$$), '^P0001: ', 'los conceptos del ajuste no se usan a mano');
select is(pg_temp.cuadre(), '', 'caja = mayor tras el ajuste');
select is(pg_temp.resultado(), (select r + 20 from r0), 'el ajuste sí cambia el resultado: 20 de gasto');

select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.cerrar('c-31')$$), '^P0001: Falta cerrar el arqueo', 'el ajuste no cierra el arqueo por sí solo');
select pg_temp.arquear('ceo');
select is((select jsonb_object_agg(x.key, x.value -> 'importe') from jsonb_each(pg_temp.pases()) x),
  jsonb_build_object(pg_temp.caja('ING'), 9980.00), 'avisa lo que va a pasar (punto 18)');
select matches(pg_temp.err($$select public.cerrar_dia('c-31', pg_temp.pre(), jsonb_build_object(pg_temp.caja('ING'), 10000, pg_temp.caja('AHO'), 100))$$),
  '^P0001: Lo que pasa a banco cambió', 'si lo avisado ya no vale, no cierra');
select matches(pg_temp.err($$select public.cerrar_dia('c-31', pg_temp.pre(), '{}')$$), '^P0001: Lo que pasa a banco cambió', 'ni con un aviso vacío');
create temp table antes as select pg_temp.resultado() as r, pg_temp.n_ops() as n, pg_temp.pre() as pre, pg_temp.pases() as pases;
grant select on antes to authenticated;
select lives_ok($$select pg_temp.cerrar('c-31')$$, 'cierre definitivo');
select lives_ok($$select public.cerrar_dia('c-31', (select pre from antes), (select pases from antes))$$, 'repetir la clave devuelve el mismo cierre');
select matches(pg_temp.err($$select public.cerrar_dia('c-31b', (select pre from antes), '{}')$$), '^P0001: Ese día ya está cerrado', 'con otra clave, ya está cerrado');
select is(pg_temp.n_ops(), (select n + 1 from antes), 'un solo pase: el de la caja de ingresos');
select is(pg_temp.lin((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).id), '11 H 9980.00 | 15 D 9980.00', 'Debe banco 9.980, Haber caja 9.980');
select is((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).fecha, pg_temp.d(1, 1), 'con fecha del día siguiente: 1 de enero');
select is((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).numero, 1::bigint, 'y la numeración del año nuevo empieza en 1');
select is((pg_temp.pase(pg_temp.d(12, 31, 1), 'AHO')).id, null, 'el ahorro no pasa solo: se deposita a mano');
select is(pg_temp.saldo('ING'), 0.00, 'la caja queda en 0,00');

-- ============================================================ CAJ-02: cambiar fecha del pase a banco
select pg_temp.adm();
select lives_ok($$select public.cambiar_fecha_pase((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).id, (pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).fecha + 1, 'fuerza mayor')$$, 'CAJ-02: cambia la fecha del pase');

select ok(exists (select 1 from app.operacion x where x.org_id = pg_temp.org() and x.revierte_a = (pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).id), 'CAJ-02: el pase original queda anulado');

select ok((select (r ->> 'repetido')::boolean from (select public.cambiar_fecha_pase((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).id, (pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).fecha + 1, 'fuerza mayor') r) t), 'CAJ-02: repetir no duplica');

rollback;
