begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(311);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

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
select lives_ok($$select public.fijar_destino_cierre('ING', 'BN1')$$, 'CON fija el banco de la caja general');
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
update app.cuenta set rubro_eeff = 'Disponibilidades' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '51';
select matches(pg_temp.err($$select public.guardar_cuentas_arqueo('51', '41')$$), '^P0001: La cuenta 51 no sirve', 'ni la de un banco que todavía no se dio de alta');
update app.cuenta set rubro_eeff = null where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '51';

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
select matches(pg_temp.err($$select public.fijar_destino_cierre('AHO', 'BN1')$$), '^P0001: El ahorro es dinero de los socios', 'el ahorro no pasa al banco general (AHO-07)');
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
select matches(pg_temp.err($$select public.preparar_ajuste('x', pg_temp.cid('control'), 'motivo', 'acta')$$), '^P0001: Primero termina el día', 'el conteo de control es de hoy: con un día en precierre, no se ajusta');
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
select is(pg_temp.n_ops(), (select n + 1 from antes), 'un solo pase: el de la caja general');
select is(pg_temp.lin((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).id), '11 H 9980.00 | 15 D 9980.00', 'Debe banco 9.980, Haber caja 9.980');
select is((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).fecha, pg_temp.d(1, 1), 'con fecha del día siguiente: 1 de enero');
select is((pg_temp.pase(pg_temp.d(12, 31, 1), 'ING')).numero, 1::bigint, 'y la numeración del año nuevo empieza en 1');
select is((pg_temp.pase(pg_temp.d(12, 31, 1), 'AHO')).id, null, 'el ahorro sin banco de destino se queda en su caja');
select is(pg_temp.saldo('ING'), 0.00, 'la caja queda en 0,00');
select is(pg_temp.saldo('ING', pg_temp.d(12, 31, 1)), 9980.00, 'el 31 muestra en caja lo que se contó (punto 16)');
select is(pg_temp.resultado(), (select r from antes), 'el pase no cambia el resultado del mes');
select is(pg_temp.cuadre(), '', 'caja = mayor tras el cierre');
select pg_temp.aux();
select matches(pg_temp.err($$select public.reabrir_dia('r-31', (select pre from antes), 'me equivoqué')$$), '^P0002', 'AUX no reabre un cierre que no es de sus cajas');
select pg_temp.adm();
select matches(pg_temp.err($$select public.reabrir_dia('r-31', (select pre from antes), 'me equivoqué')$$), '^P0001: El día ya está cerrado: no se reabre', 'el cierre no se reabre (punto 12)');
select throws_ok($$update app.precierre_fin set tipo = 'reapertura', motivo = 'x'$$, 'P0001', 'el precierre, el cierre y los ajustes no se modifican', 'inmutable');
select matches(pg_temp.err($$select public.registrar_traspaso('t-aho', '{"origen":"AHO","destino":"BNA","importe":1,"referencia":"b","glosa":"g"}', false)$$),
  '^P0001: El ahorro es dinero de los socios', 'el ahorro no va al banco general');
select throws_ok($$insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, origen)
  values (pg_temp.org(), pg_temp.hoy() + 1, 'entrada', pg_temp.caja('ING'), 'BOB', 1, 'HR', 999999, 'cierre_pase')$$,
  'P0001', 'el pase a banco solo nace del cierre del día', 'nadie se hace pasar por un cierre');
select matches(pg_temp.err($$select pg_temp.ing(1, pg_temp.d(12, 30, 1))$$), '^P0001: El día .* ya está cerrado \(lo cerró con-a@test.local el \d\d/\d\d a las \d\d:\d\d\)',
  'nada entra con fecha anterior al cierre, y dice quién y cuándo (puntos 2 y 24)');

-- ============================================================ sobrante, el 1 de enero; el pase es lo primero del día
select lives_ok($$select pg_temp.ing(500, pg_temp.d(1, 1))$$, 'ventas del 1');
select ok((select min(seq) from app.operacion where fecha = pg_temp.d(1, 1) and origen = 'cierre_pase')
  < (select min(seq) from app.operacion where fecha = pg_temp.d(1, 1) and origen is null), 'el pase es el primer asiento del día siguiente');
select lives_ok($$select public.precierre_dia('p-01', pg_temp.d(1, 1))$$, 'precierre');
select pg_temp.con();
select pg_temp.conteo('sob', 'ING', 520, null);
select pg_temp.adm();
select lives_ok($$select public.preparar_ajuste('aj-sob', pg_temp.cid('sob'), 'Billete de más', 'Acta ficticia 2')$$, 'esta vez lo prepara Administración');
select is(pg_temp.saldo('ING'), 500.00, 'preparado sin autorizar no registra nada');
select lives_ok($$select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid('sob'))), pg_temp.flush()$$, 'quien lo preparó también lo autoriza (22-dic: una sola persona)');
select is(pg_temp.saldo('ING'), 520.00, 'y queda registrado');
select pg_temp.con();
select is((select pg_temp.lin(id) from app.operacion where origen = 'arqueo_ajuste' and fecha = pg_temp.d(1, 1)), '11 D 20.00 | 4310103 H 20.00', 'Debe caja, Haber sobrantes');
select pg_temp.arquear('sob');
select lives_ok($$select pg_temp.cerrar('c-01')$$, 'cierre (el ahorro, sin saldo ni movimiento, no exige conteo)');
select is((pg_temp.pase(pg_temp.d(1, 1), 'ING')).total, 520.00, 'pasa lo contado');
select is(pg_temp.saldo('ING'), 0.00, 'caja en 0,00');
select is(pg_temp.cuadre(), '', 'caja = mayor con sobrante');

-- ============================================================ el tope del pase es lo que hay HASTA el día (punto 26)
select lives_ok($$select pg_temp.ing(100, pg_temp.d(1, 2))$$, 'ventas del 2');
select lives_ok($$select public.precierre_dia('p-02', pg_temp.d(1, 2))$$, 'precierre del 2');
select lives_ok($$select pg_temp.ing(70, pg_temp.d(1, 3))$$, 'entra una venta del día siguiente durante el precierre');
select pg_temp.con();
select pg_temp.conteo('tope', 'ING', 120, null);
select is((pg_temp.r('tope') ->> 'esperado')::numeric, 100.00, 'el esperado no incluye lo del día siguiente');
select pg_temp.arquear('tope');
select lives_ok($$select pg_temp.cerrar('c-02')$$, 'cierre del 2');
select is((pg_temp.pase(pg_temp.d(1, 2), 'ING')).total, 100.00, 'pasa a lo sumo lo del día según libros, aunque se contó más');
select is(pg_temp.saldo('ING'), 70.00, 'lo vendido al día siguiente queda en la caja');
select is(pg_temp.cuadre(), '', 'caja = mayor con el tope');

-- ============================================================ sin regularizar (punto 11), y con dólares
select lives_ok($$select pg_temp.ing(230, pg_temp.d(1, 3))$$, 'más ventas del 3');
select lives_ok($$select public.guardar_tipo_cambio(pg_temp.d(1, 3), 6.96, 'BCB', 'Comunicado ficticio')$$, 'tasa del 3');
select lives_ok($$select pg_temp.ing(100, pg_temp.d(1, 3), 'IUS', 6.96)$$, 'dólares del 3');
select pg_temp.adm();
select lives_ok($$select public.fijar_destino_cierre('IUS', 'BU1')$$, 'destino en dólares');
select lives_ok($$select public.precierre_dia('p-03', pg_temp.d(1, 3))$$, 'precierre');
select pg_temp.con();
select pg_temp.conteo('sin', 'ING', 290, null);
select pg_temp.conteo('usd', 'IUS', 90, null);
select lives_ok($$select pg_temp.ajustar('usd')$$, 'ajuste en dólares');
select is((select pg_temp.lin(id) from app.operacion where origen = 'arqueo_ajuste' and moneda = 'USD'), '6410101 D 69.60 | 13 H 69.60', 'en bolivianos a la tasa del día');
select pg_temp.arquear('sin');
select pg_temp.arquear('usd');
select lives_ok($$select pg_temp.cerrar('c-03')$$, 'se cierra con la diferencia justificada y sin ajuste');
select is((pg_temp.pase(pg_temp.d(1, 3), 'ING')).total, 290.00, 'pasa lo contado, no lo que dice el libro');
select is((pg_temp.pase(pg_temp.d(1, 3), 'IUS')).total, 90.00, 'y los dólares a su banco');
select is(pg_temp.saldo('ING'), 10.00, 'el faltante queda a la vista como saldo de caja');
select is((select count(*)::int from jsonb_array_elements(public.cierre_estado() -> 'diferencias') x where x ->> 'caja_nombre' = 'Caja ingresos Bs'), 1, 'y en la lista por regularizar');
select is(pg_temp.cuadre(), '', 'caja = mayor con faltante sin regularizar');
-- La tasa del día del pase se puede registrar después: el pase no la «usa».
select lives_ok($$select public.guardar_tipo_cambio(pg_temp.d(1, 4), 7.10, 'BCB', 'Comunicado ficticio')$$, 'el pase no bloquea la tasa de su día');

-- Las otras cajas efectivas con saldo o movimiento.
create function pg_temp.contar_resto() returns void language plpgsql as $$
declare v record;
begin
  for v in select * from app.cierre_cajas(pg_temp.org(), pg_temp.pre_fecha(), pg_temp.pre()) x where x.requerida and not (x.sirve and x.cerrado) loop
    perform public.registrar_conteo('resto-' || nextval('sq'), v.caja_id, pg_temp.cortes(v.saldo, v.moneda), 'Recuento de prueba');
    perform public.cerrar_arqueo((select id from app.arqueo_conteo where caja_id = v.caja_id order by n desc limit 1), null);
  end loop;
end $$;
grant execute on function pg_temp.contar_resto() to authenticated;

-- ============================================================ revisión adversarial: cada caso corre sobre «ayer» u «hoy» y se deshace
-- La función lanza al final para revertir la subtransacción; lo observado sobrevive en la variable y se comprueba fuera.
create function pg_temp.ayer() returns date language sql as $$ select pg_temp.hoy() - 1 $$;
create function pg_temp.pase_hoy(p_caja text) returns uuid language sql security definer as $$
  select id from app.operacion where org_id = pg_temp.org() and origen = 'cierre_pase' and fecha = pg_temp.hoy() and caja_id = pg_temp.caja(p_caja) $$;
create function pg_temp.dif(p_caja text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.cierre_estado() -> 'diferencias') x where x ->> 'caja_id' = pg_temp.caja(p_caja)::text $$;
create function pg_temp.anula(p_ids uuid[]) returns text language plpgsql as $$
declare v text;
begin v := pg_temp.err(format('select public.anular_recibos(%L::uuid[], ''Motivo de prueba''), pg_temp.flush()', p_ids)); return v; end $$;
create function pg_temp.cierres() returns text language sql security definer as $$
  select string_agg(caja_id || ':' || coalesce(destino_id::text, '-') || ':' || importe, ',' order by fin_id, caja_id) from app.cierre_caja where org_id = pg_temp.org() $$;

-- Pases anulados por CON el día de su fecha, dos cajas (ingresos y ahorro) al mismo banco, y otra cuenta después.
create function pg_temp.caso_pases() returns jsonb language plpgsql as $$
declare v jsonb; v_ing numeric; v_aho numeric; v_bn numeric; v_antes text; v_ids uuid[];
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.ayer());
    perform pg_temp.op(jsonb_build_object('sentido', 'entrada', 'caja', 'AHO', 'fecha', pg_temp.ayer()::text, 'persona_id', pg_temp.id('juan'),
      'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'importe', 100))));
    perform pg_temp.con(); perform public.precierre_dia('x-pases', pg_temp.ayer()); perform pg_temp.contar_resto();
    v_ing := pg_temp.saldo('ING'); v_aho := pg_temp.saldo('AHO'); v_bn := pg_temp.saldo('BN1');
    perform pg_temp.cerrar('x-cierre');
    v_ids := array[pg_temp.pase_hoy('ING')];
    v := jsonb_build_object(
      'mismo_banco', (select count(*) from jsonb_array_elements(public.cierre_estado() -> 'ultimo_cierre' -> 'pases') x where x ->> 'banco' = 'Banco Uno Bs' and x ->> 'caja' like any (array['Caja ingresos Bs', 'Caja ahorro Bs'])),
      'banco_suma', pg_temp.saldo('BN1') - v_bn = v_ing - pg_temp.saldo('ING'),
      'ahorro_salio', v_aho - pg_temp.saldo('AHO'));
    v_antes := pg_temp.cierres();
    v := v || jsonb_build_object('anulables', (select count(*) from unnest(v_ids) i cross join lateral public.recibos_anulables(i) r where r.anulable),
      'con_anula', pg_temp.anula(v_ids),
      'vuelve', pg_temp.saldo('ING') = v_ing and pg_temp.saldo('AHO') = v_aho and pg_temp.saldo('BN1') = v_bn,
      'cuadre', pg_temp.cuadre());
    perform public.guardar_cuenta_bancaria('BN9', 'Banco Nueve', 'Banco Nueve', '900-9', 'BOB', '18');
    perform public.fijar_destino_cierre('ING', 'BN9');
    v := v || jsonb_build_object('cerrado_igual', pg_temp.cierres() = v_antes,
      'banco_de_antes', (select count(*) from jsonb_array_elements(public.cierre_estado() -> 'ultimo_cierre' -> 'pases') x where x ->> 'banco' = 'Banco Nueve'),
      'destino_nuevo', (select x ->> 'destino' from jsonb_array_elements(public.cierre_configuracion() -> 'cajas') x where x ->> 'codigo' = 'ING'));
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Punto 1: el ajuste solo lo anula quien autoriza; anulado, su diferencia vuelve y se rehace con un conteo nuevo.
create function pg_temp.caso_ajuste_anulado() returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric; v_op uuid; v_d jsonb; v_r record;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.hoy());
    v_s := pg_temp.saldo('ING');
    perform pg_temp.con(); perform pg_temp.conteo('x-a1', 'ING', v_s + 20);
    perform pg_temp.ajustar('x-a1');
    select o.id into v_op from app.operacion o where o.org_id = pg_temp.org() and o.origen = 'arqueo_ajuste' order by o.seq desc limit 1;
    perform pg_temp.con();
    select * into v_r from public.recibos_anulables(v_op);
    perform pg_temp.aux();
    v := jsonb_build_object('anulable', v_r.anulable, 'motivo_no', v_r.motivo_no, 'con_anula', pg_temp.anula(array[v_op]),
      'con_anula_directo', pg_temp.err(format('select app.anular_operacion(%L, pg_temp.hoy(), ''sin pasar por la pantalla'', false)', v_op)));
    perform pg_temp.con();
    v := v || jsonb_build_object('sigue', pg_temp.saldo('ING') - v_s);
    -- Un conteo posterior que cuadra no esconde la anulación que viene después.
    perform pg_temp.conteo('x-a2', 'ING', v_s + 20);
    perform pg_temp.con();
    v := v || jsonb_build_object('adm_anula', pg_temp.anula(array[v_op]));
    perform pg_temp.con();
    v_d := pg_temp.dif('ING');
    v := v || jsonb_build_object('vuelve', v_d ->> 'diferencia', 'es_el_ajustado', v_d ->> 'conteo_id' = pg_temp.cid('x-a1')::text,
      'ajustable', v_d -> 'ajustable', 'razon', v_d ->> 'razon', 'ajuste', v_d -> 'ajuste',
      'anulado', pg_temp.r('x-a1') is not null and (app.arqueo_conteo_json(pg_temp.org(), pg_temp.cid('x-a1')) -> 'ajuste' ->> 'anulado')::boolean,
      'repreparar', pg_temp.err($q$select public.preparar_ajuste('x-re', pg_temp.cid('x-a1'), 'motivo', 'acta')$q$));
    perform pg_temp.conteo('x-a3', 'ING', v_s + 20);
    v := v || jsonb_build_object('nuevo_ajustable', pg_temp.dif('ING') -> 'ajustable');
    perform pg_temp.ajustar('x-a3');
    perform pg_temp.con();
    v := v || jsonb_build_object('regularizado', pg_temp.dif('ING') is null, 'saldo', pg_temp.saldo('ING') - v_s, 'cuadre', pg_temp.cuadre());
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Punto 2: anulado algo que el conteo incluía, no se ajusta sin contar de nuevo.
create function pg_temp.caso_superado() returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric; v_dup uuid; v_d jsonb;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.hoy());
    v_dup := pg_temp.ing(200, pg_temp.hoy()); -- recibo repetido: ese dinero nunca entró
    v_s := pg_temp.saldo('ING');
    perform pg_temp.con(); perform pg_temp.conteo('x-y1', 'ING', v_s - 200);
    perform public.preparar_ajuste('x-aj-y1', pg_temp.cid('x-y1'), 'Faltante', 'Acta ficticia');
    v := jsonb_build_object('antes', pg_temp.dif('ING') -> 'ajustable', 'con_anula', pg_temp.anula(array[v_dup]));
    v_d := pg_temp.dif('ING');
    v := v || jsonb_build_object('ajustable', v_d -> 'ajustable', 'razon', v_d ->> 'razon');
    perform pg_temp.adm();
    v := v || jsonb_build_object('autorizar', pg_temp.err($q$select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid('x-y1')))$q$),
      'saldo', pg_temp.saldo('ING') - (v_s - 200));
    v_dup := pg_temp.ing(30, pg_temp.hoy());
    perform pg_temp.con(); perform pg_temp.conteo('x-y2', 'ING', v_s - 200);
    perform pg_temp.anula(array[v_dup]);
    v := v || jsonb_build_object('preparar', pg_temp.err($q$select public.preparar_ajuste('x-aj-y2', pg_temp.cid('x-y2'), 'Faltante', 'Acta ficticia')$q$));
    -- Anular algo registrado después del conteo no lo invalida.
    perform pg_temp.conteo('x-y3', 'ING', v_s - 210);
    perform pg_temp.adm(); v_dup := pg_temp.ing(40, pg_temp.hoy());
    perform pg_temp.con(); perform pg_temp.anula(array[v_dup]);
    v := v || jsonb_build_object('posterior_no_estorba', pg_temp.dif('ING') -> 'ajustable');
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Puntos 2, 3, 5, 6 y 7 en un precierre de ayer.
create function pg_temp.caso_ayer() returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric; v_dup uuid; v_eg uuid; v_p jsonb; v_ing text := pg_temp.caja('ING')::text;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.ayer());
    v_dup := pg_temp.ing(200, pg_temp.ayer());
    v_s := pg_temp.saldo('ING');
    perform pg_temp.con(); perform public.precierre_dia('x-ayer', pg_temp.ayer());
    v := jsonb_build_object('rechazo', pg_temp.err($q$select pg_temp.ing(1, pg_temp.ayer())$q$));
    perform pg_temp.adm(); perform pg_temp.ing(500, pg_temp.hoy());
    perform pg_temp.con();
    v := v || jsonb_build_object(
      'posterior', (select (x ->> 'posterior')::numeric from jsonb_array_elements(public.cierre_estado() -> 'cajas') x where x ->> 'codigo' = 'ING'),
      'posterior_arqueo', (public.arqueo_datos(pg_temp.caja('ING')) ->> 'posterior')::numeric);
    perform pg_temp.conteo('x-w1', 'ING', v_s - 200);
    perform pg_temp.adm(); perform pg_temp.anula(array[v_dup]); -- anulado hoy, después del día que se cierra
    perform pg_temp.con();
    perform pg_temp.conteo('x-w2', 'ING', v_s - 200);
    v := v || jsonb_build_object('recontado', pg_temp.dif('ING') -> 'ajustable',
      'preparar', pg_temp.err($q$select public.preparar_ajuste('x-aj-w2', pg_temp.cid('x-w2'), 'Faltante', 'Acta ficticia')$q$));
    perform pg_temp.arquear('x-w2');
    perform pg_temp.contar_resto();
    v_p := pg_temp.pases();
    v := v || jsonb_build_object(
      'nulo', pg_temp.err(format('select public.cerrar_dia(''x-n'', pg_temp.pre(), %L)', jsonb_build_object(v_ing, null))),
      'nulo_dentro', pg_temp.err(format('select public.cerrar_dia(''x-n'', pg_temp.pre(), %L)', jsonb_set(v_p, array[v_ing], 'null'))),
      'otra_fecha', pg_temp.err(format('select public.cerrar_dia(''x-f'', pg_temp.pre(), %L)', jsonb_set(v_p, array[v_ing, 'fecha'], '"2000-01-01"'))));
    perform public.fijar_destino_cierre('ING', 'BNA');
    v := v || jsonb_build_object('otro_banco', pg_temp.err(format('select public.cerrar_dia(''x-d'', pg_temp.pre(), %L)', v_p)));
    perform public.fijar_destino_cierre('ING', 'BN1');
    -- Hoy se gasta casi todo, también lo de ayer.
    v_eg := (public.registrar_egreso('x-eg', jsonb_build_object('caja', 'ING', 'concepto', 'EGR', 'importe', pg_temp.saldo('ING') - 10,
      'beneficiario', 'X', 'glosa', 'g', 'respaldo', 'r')) ->> 'operacion_id')::uuid;
    v := v || jsonb_build_object('gastado', pg_temp.err($q$select pg_temp.cerrar('x-g')$q$));
    perform pg_temp.anula(array[v_eg]);
    v := v || jsonb_build_object('salida', pg_temp.err($q$select pg_temp.cerrar('x-g2')$q$));
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

create temp table caso as select pg_temp.caso_pases() as j;
select is((select j ->> 'mismo_banco' from caso), '1', 'solo la caja general pasa a ese banco');
select is((select j -> 'banco_suma' from caso), 'true'::jsonb, 'y el banco recibe la suma');
select is((select (j ->> 'ahorro_salio')::numeric from caso), 0.00, 'el ahorro se queda en su caja al cerrar');
select is((select j ->> 'anulables' from caso), '1', 'el día de su fecha, CON puede anular el pase');
select is((select j ->> 'con_anula' from caso), 'ok', 'y lo anula (feriado o depósito que no se hizo)');
select is((select j -> 'vuelve' from caso), 'true'::jsonb, 'el dinero vuelve completo a la caja y sale del banco');
select is((select j ->> 'cuadre' from caso), '', 'caja = mayor tras anular los pases');
select is((select j -> 'cerrado_igual' from caso), 'true'::jsonb, 'cambiar el destino a otra cuenta no toca lo ya cerrado');
select is((select j ->> 'banco_de_antes' from caso), '0', 'el último cierre sigue diciendo el banco al que fue');
select is((select j ->> 'destino_nuevo' from caso), 'BN9', 'la cuenta nueva queda como destino');

create temp table c1 as select pg_temp.caso_ajuste_anulado() as j;
select is((select j -> 'anulable' from c1), 'true'::jsonb, 'la contadora puede anular un ajuste autorizado');
select is((select j ->> 'motivo_no' from c1), null, 'y la ventana no le pone trabas');
select matches((select j ->> 'con_anula' from c1), '^42501', 'la auxiliar no lo anula');
select matches((select j ->> 'con_anula_directo' from c1), '^P0001: Un ajuste de arqueo solo lo anula', 'por cualquier camino que anule');
select is((select j ->> 'sigue' from c1)::numeric, 20.00, 'el sobrante sigue en libros');
select is((select j ->> 'adm_anula' from c1), 'ok', 'quien autoriza (la contadora) sí lo anula');
select is((select j ->> 'vuelve' from c1)::numeric, 20.00, 'la diferencia vuelve a estar sin regularizar');
select is((select j -> 'es_el_ajustado' from c1), 'true'::jsonb, 'aunque hubo un conteo posterior que cuadraba');
select is((select j -> 'ajustable' from c1), 'false'::jsonb, 'no se rehace sobre el conteo viejo');
select matches((select j ->> 'razon' from c1), '^El ajuste AJ .+ se anuló: cuenta de nuevo', 'dice qué hacer');
select is((select j -> 'ajuste' from c1), 'null'::jsonb, 'sin ofrecer autorizar el anulado');
select is((select j -> 'anulado' from c1), 'true'::jsonb, 'el arqueo dice que el ajuste está anulado');
select matches((select j ->> 'repreparar' from c1), '^P0001: El ajuste de ese conteo se anuló', 'tampoco por la base');
select is((select j -> 'nuevo_ajustable' from c1), 'true'::jsonb, 'con un conteo nuevo se ofrece otra vez');
select is((select j -> 'regularizado' from c1), 'true'::jsonb, 'y se rehace');
select is((select j ->> 'saldo' from c1)::numeric, 20.00, 'el libro queda como lo contado');
select is((select j ->> 'cuadre' from c1), '', 'caja = mayor tras rehacer');

create temp table c2 as select pg_temp.caso_superado() as j;
select is((select j -> 'antes' from c2), 'true'::jsonb, 'antes de la anulación el ajuste se ofrece');
select is((select j ->> 'con_anula' from c2), 'ok', 'se anula el recibo repetido');
select is((select j -> 'ajustable' from c2), 'false'::jsonb, 'ya no se ofrece el ajuste');
select matches((select j ->> 'razon' from c2), '^Después de este conteo se anuló', 'y dice por qué');
select matches((select j ->> 'autorizar' from c2), '^P0001: Después de este conteo se anuló', 'anulado entre preparar y autorizar: no se autoriza');
select is((select j ->> 'saldo' from c2)::numeric, 0.00, 'no se corrigió dos veces');
select matches((select j ->> 'preparar' from c2), '^P0001: Después de este conteo se anuló', 'ni se prepara');
select is((select j -> 'posterior_no_estorba' from c2), 'true'::jsonb, 'anular algo posterior al conteo no lo invalida');

create temp table c3 as select pg_temp.caso_ayer() as j;
select matches((select j ->> 'rechazo' from c3), 'Contabilidad puede reabrirlo\.$', 'la ventanilla lee que lo reabre Contabilidad');
select is((select j ->> 'posterior' from c3)::numeric, 500.00, 'el cierre dice cuánto de la caja es de operaciones posteriores');
select is((select j ->> 'posterior_arqueo' from c3)::numeric, 500.00, 'y la pantalla de contar también');
select is((select j -> 'recontado' from c3), 'false'::jsonb, 'anulado después del día: contar otra vez en ese precierre tampoco habilita el ajuste');
select matches((select j ->> 'preparar' from c3), '^P0001: Con fecha posterior al .* se anuló', 'y lo dice');
select matches((select j ->> 'nulo' from c3), '^P0001: Lo que pasa a banco cambió', '{caja: null} no salta la comprobación');
select matches((select j ->> 'nulo_dentro' from c3), '^P0001: Lo que pasa a banco cambió', 'ni un null entre los demás');
select matches((select j ->> 'otra_fecha' from c3), '^P0001: Lo que pasa a banco cambió', 'si cambió la fecha del pase, no se cierra');
select matches((select j ->> 'otro_banco' from c3), '^P0001: Lo que pasa a banco cambió', 'si cambió el banco, no se cierra');
select matches((select j ->> 'gastado' from c3), '^P0001: No se puede pasar Caja ingresos Bs a banco: después del .* salió dinero .* anular esa salida .* reabrir', 'gastado lo de ayer: dice la causa y las salidas');
select is((select j ->> 'salida' from c3), 'ok', 'anulada la salida, se cierra');

-- ============================================================ segunda crítica: lo anulado después de contar, aunque no sea del día que se cierra
-- En un precierre de ayer: en la caja hay lo de ayer y 500 de hoy; en libros hay además un recibo de hoy de 200 que nunca entró.
create function pg_temp.abre_ayer() returns numeric language plpgsql as $$
declare v numeric;
begin
  perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.ayer());
  v := pg_temp.saldo('ING');
  perform pg_temp.con(); perform public.precierre_dia('x-abre', pg_temp.ayer());
  perform pg_temp.adm(); perform pg_temp.ing(500, pg_temp.hoy());
  return v;
end $$;
create function pg_temp.autoriza(p_k text) returns text language plpgsql as $$
begin perform pg_temp.adm(); return pg_temp.err(format('select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = %L))', pg_temp.cid(p_k))); end $$;

create function pg_temp.caso_repetido(p_cerrar_antes boolean) returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric; v_dup uuid; v_d jsonb;
begin
  begin
    v_s := pg_temp.abre_ayer(); v_dup := pg_temp.ing(200, pg_temp.hoy());
    perform pg_temp.con(); perform pg_temp.conteo('x-r', 'ING', v_s - 200); -- apartados los 700 que dice la pantalla
    perform public.preparar_ajuste('x-aj-r', pg_temp.cid('x-r'), 'Faltante', 'Acta ficticia');
    if p_cerrar_antes then perform pg_temp.arquear('x-r'); perform pg_temp.contar_resto(); perform pg_temp.cerrar('x-c'); end if;
    perform pg_temp.con();
    v := jsonb_build_object('con_anula', pg_temp.anula(array[v_dup]));
    v_d := pg_temp.dif('ING');
    v := v || jsonb_build_object('ajustable', v_d -> 'ajustable', 'razon', v_d ->> 'razon', 'autorizar', pg_temp.autoriza('x-r'),
      'gastos', (select count(*) from app.operacion where org_id = pg_temp.org() and idempotency_key like 'ajuste:%' and caja_id = pg_temp.caja('ING') and fecha >= pg_temp.ayer()));
    if not p_cerrar_antes then
      perform pg_temp.con(); perform pg_temp.conteo('x-r2', 'ING', v_s);
      v := v || jsonb_build_object('recuento_cuadra', pg_temp.dif('ING') is null);
    end if;
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Anulado ANTES de contar no estorba; y «ese conteo ya no sirve».
create function pg_temp.caso_antes() returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric; v_dup uuid;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.ayer()); v_s := pg_temp.saldo('ING');
    perform pg_temp.con(); perform pg_temp.conteo('x-v', 'ING', v_s - 30);
    perform public.precierre_dia('x-antes', pg_temp.ayer());
    v := jsonb_build_object('viejo', pg_temp.dif('ING') ->> 'razon');
    perform pg_temp.adm(); v_dup := pg_temp.ing(200, pg_temp.hoy());
    perform pg_temp.con(); perform pg_temp.anula(array[v_dup]);
    perform pg_temp.conteo('x-n', 'ING', v_s - 50);
    v := v || jsonb_build_object('ajustable', pg_temp.dif('ING') -> 'ajustable');
    perform pg_temp.adm(); v_dup := pg_temp.ing(70, pg_temp.hoy()); -- cobrado y anulado después de contar
    perform pg_temp.con(); perform pg_temp.anula(array[v_dup]);
    v := v || jsonb_build_object('despues', pg_temp.dif('ING') -> 'ajustable');
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Un traspaso hacia la caja también cuenta.
create function pg_temp.caso_traspaso() returns jsonb language plpgsql as $$
declare v jsonb; v_t uuid;
begin
  begin
    perform pg_temp.con();
    v_t := (public.registrar_traspaso('x-tr', '{"origen":"BN1","destino":"ING","importe":100,"referencia":"b","glosa":"g"}', true) ->> 'operacion_id')::uuid;
    perform pg_temp.conteo('x-t', 'ING', pg_temp.saldo('ING') - 100);
    v := jsonb_build_object('anula', pg_temp.anula(array[v_t]));
    v := v || jsonb_build_object('razon', pg_temp.dif('ING') ->> 'razon');
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Las dos causas a la vez: manda la que contar de nuevo no resuelve; cerrado el día, ya basta contar.
create function pg_temp.caso_prioridad() returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric; v_de_ayer uuid; v_de_hoy uuid;
begin
  begin
    perform pg_temp.adm(); v_de_ayer := pg_temp.ing(30, pg_temp.ayer());
    v_s := pg_temp.abre_ayer(); v_de_hoy := pg_temp.ing(40, pg_temp.hoy());
    perform pg_temp.con(); perform pg_temp.conteo('x-p', 'ING', v_s - 60); perform pg_temp.arquear('x-p'); perform pg_temp.contar_resto();
    perform pg_temp.anula(array[v_de_hoy]); -- primero en el tiempo: la causa que un recuento sí resuelve
    perform pg_temp.adm(); perform pg_temp.anula(array[v_de_ayer]);
    v := jsonb_build_object('abierto', pg_temp.dif('ING') ->> 'razon');
    perform pg_temp.con(); perform pg_temp.cerrar('x-cp');
    v := v || jsonb_build_object('cerrado', pg_temp.dif('ING') ->> 'razon');
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Ajuste de ayer anulado hoy con el precierre de ayer abierto: manda el último conteo y hay que cerrar o reabrir.
create function pg_temp.caso_ajuste_ayer() returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric; v_op uuid; v_d jsonb;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.ayer()); v_s := pg_temp.saldo('ING');
    perform pg_temp.con(); perform public.precierre_dia('x-aa', pg_temp.ayer());
    perform pg_temp.conteo('x-j', 'ING', v_s + 20); perform pg_temp.ajustar('x-j');
    select o.id into v_op from app.operacion o where o.org_id = pg_temp.org() and o.origen = 'arqueo_ajuste' order by o.seq desc limit 1;
    perform pg_temp.adm(); perform pg_temp.anula(array[v_op]);
    perform pg_temp.con(); v_d := pg_temp.dif('ING');
    v := jsonb_build_object('dif', v_d ->> 'diferencia', 'razon', v_d ->> 'razon', 'ajuste', v_d -> 'ajuste');
    perform pg_temp.conteo('x-j2', 'ING', v_s + 20); v_d := pg_temp.dif('ING');
    v := v || jsonb_build_object('cuadra_dif', v_d ->> 'diferencia', 'cuadra_ultimo', v_d ->> 'conteo_id' = pg_temp.cid('x-j2')::text,
      'cuadra_razon', v_d ->> 'razon', 'cuadra_ajustable', v_d -> 'ajustable');
    perform pg_temp.conteo('x-j3', 'ING', v_s + 25); v_d := pg_temp.dif('ING');
    v := v || jsonb_build_object('otro_dif', v_d ->> 'diferencia', 'otro_ajustable', v_d -> 'ajustable');
    perform public.reabrir_dia('x-ra', pg_temp.pre(), 'para contar hoy');
    v_d := pg_temp.dif('ING');
    v := v || jsonb_build_object('sin_contar_razon', v_d ->> 'razon', 'sin_contar_dif', v_d ->> 'diferencia');
    perform pg_temp.conteo('x-j4', 'ING', pg_temp.saldo('ING') + 20); v_d := pg_temp.dif('ING');
    v := v || jsonb_build_object('reabierto_dif', v_d ->> 'diferencia', 'reabierto_ajustable', v_d -> 'ajustable');
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- El cuadro «movido por cada usuario», sobre todos los conteos de la organización. Vacío si: en cada conteo saldo inicial +
-- movido = esperado; cada arqueo cerrado parte del esperado del anterior; y entre los cerrados no se pierde ni repite un movimiento.
create function pg_temp.cuadro() returns text language sql security definer as $$
  with c as (
    select x.caja_id, x.n, x.esperado, x.saldo_inicial, x.hasta_seq, a.id is not null as cerrado,
      coalesce((select p.fecha from app.precierre p where p.org_id = x.org_id and p.id = x.precierre_id), x.fecha) as dia,
      (app.arqueo_conteo_json(x.org_id, x.id) -> 'usuarios') || coalesce((select jsonb_build_array(e || jsonb_build_object('neto', (e ->> 'entradas')::numeric - (e ->> 'salidas')::numeric))
        from app.arqueo_anteriores(x.org_id, x.id) e where e is not null), '[]'::jsonb) as u
    from app.arqueo_conteo x left join app.arqueo a on a.org_id = x.org_id and a.conteo_id = x.id where x.org_id = pg_temp.org()
  ), s as (
    select c.*, coalesce((select sum((e ->> 'neto')::numeric) from jsonb_array_elements(c.u) e), 0) as movido,
      coalesce((select sum((e ->> 'operaciones')::int) from jsonb_array_elements(c.u) e), 0) as ops
    from c
  ), k as (
    select s.*, coalesce(lag(esperado) over w, 0) as esperado_antes, sum(ops) over w as vistas from s where cerrado
    window w as (partition by caja_id order by n)
  )
  select concat_ws(' ',
    (select 'suma:' || string_agg(format('n%s %s+%s<>%s', n, saldo_inicial, movido, esperado), ',') from s where saldo_inicial + movido <> esperado),
    (select 'saldo:' || string_agg(format('n%s %s<>%s', n, saldo_inicial, esperado_antes), ',') from k where saldo_inicial <> esperado_antes),
    (select 'ops:' || string_agg(format('n%s %s<>%s', k.n, k.vistas, m.n), ',') from k
       cross join lateral (select count(*) as n from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
         where m.org_id = pg_temp.org() and m.caja_id = k.caja_id and o.seq <= k.hasta_seq and m.fecha <= k.dia) m
     where k.vistas <> m.n))
$$;

-- Precierre de ayer: hoy entran 500, se autoriza el ajuste de ayer y se recuenta. Los 500 no son de ayer: salen en el arqueo siguiente.
create function pg_temp.caso_cuadro() returns jsonb language plpgsql as $$
declare v jsonb; v_s numeric;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(1000, pg_temp.ayer()); v_s := pg_temp.saldo('ING');
    perform pg_temp.con(); perform public.precierre_dia('x-cq', pg_temp.ayer());
    perform pg_temp.adm(); perform pg_temp.ing(500, pg_temp.hoy());
    perform pg_temp.con(); perform pg_temp.conteo('x-q1', 'ING', v_s + 20); perform pg_temp.ajustar('x-q1');
    perform pg_temp.con(); perform pg_temp.conteo('x-q2', 'ING', v_s + 20); perform pg_temp.arquear('x-q2');
    v := jsonb_build_object('ayer', pg_temp.cuadro(), 'libros_ayer', v_s + 20);
    perform pg_temp.contar_resto(); perform pg_temp.cerrar('x-cqc');
    perform pg_temp.con(); perform pg_temp.conteo('x-q3', 'ING', pg_temp.saldo('ING', pg_temp.hoy())); perform pg_temp.arquear('x-q3');
    v := v || jsonb_build_object('hoy', pg_temp.cuadro(), 'saldo_q3', pg_temp.r('x-q3') -> 'saldo_inicial',
      'entradas_q3', (select sum((e ->> 'entradas')::numeric) from jsonb_array_elements(pg_temp.r('x-q3') -> 'usuarios') e));
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- Repetir la clave de un precierre que ya se reabrió.
create function pg_temp.caso_clave_reabierta() returns jsonb language plpgsql as $$
declare v jsonb;
begin
  begin
    perform pg_temp.adm(); perform pg_temp.ing(10, pg_temp.ayer());
    perform pg_temp.con(); perform public.precierre_dia('x-kr', pg_temp.ayer());
    v := jsonb_build_object('repetido', pg_temp.err(format('select public.precierre_dia(%L, %L)', 'x-kr', pg_temp.ayer())));
    perform public.reabrir_dia('x-krr', pg_temp.pre(), 'para probar');
    v := v || jsonb_build_object('reabierto', pg_temp.err(format('select public.precierre_dia(%L, %L)', 'x-kr', pg_temp.ayer())));
    perform public.precierre_dia('x-kr2', pg_temp.ayer());
    v := v || jsonb_build_object('nuevo', pg_temp.pre() is not null);
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;

-- El mensaje de saldo que no alcanza, en la moneda de la caja.
create function pg_temp.caso_dolares() returns jsonb language plpgsql as $$
declare v jsonb;
begin
  begin
    perform pg_temp.con();
    perform public.guardar_tipo_cambio(pg_temp.ayer(), 6.96, 'BCB', 'Comunicado ficticio');
    perform public.guardar_tipo_cambio(pg_temp.hoy(), 6.96, 'BCB', 'Comunicado ficticio');
    perform pg_temp.adm(); perform pg_temp.ing(50, pg_temp.ayer(), 'IUS', 6.96);
    perform pg_temp.con(); perform public.precierre_dia('x-usd', pg_temp.ayer()); perform pg_temp.contar_resto();
    perform pg_temp.adm();
    perform pg_temp.op(jsonb_build_object('sentido', 'salida', 'caja', 'IUS', 'fecha', pg_temp.hoy()::text, 'tc', 6.96,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGR', 'importe', pg_temp.saldo('IUS') - 1))));
    perform pg_temp.con();
    v := jsonb_build_object('cierre', pg_temp.err($q$select pg_temp.cerrar('x-cu')$q$));
    raise exception using errcode = 'XX999';
  exception when sqlstate 'XX999' then null;
  end;
  return v;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

create temp table r1 as select pg_temp.caso_repetido(false) as j;
select is((select j ->> 'con_anula' from r1), 'ok', 'CON anula el repetido de hoy con el día de ayer en precierre');
select is((select j -> 'ajustable' from r1), 'false'::jsonb, 'el faltante de ayer ya no se ofrece para ajustar');
select matches((select j ->> 'razon' from r1), '^Después de este conteo se anuló .*: cuenta de nuevo la caja\.$', 'porque se anuló algo que ya estaba al contar');
select matches((select j ->> 'autorizar' from r1), '^P0001: Después de este conteo se anuló', 'ni se autoriza antes de cerrar');
select is((select j ->> 'gastos' from r1), '0', 'no se registra un gasto que no existió');
select is((select j -> 'recuento_cuadra' from r1), 'true'::jsonb, 'contando otra vez, cuadra');
create temp table r2 as select pg_temp.caso_repetido(true) as j;
select matches((select j ->> 'razon' from r2), '^Después de este conteo se anuló', 'con el día ya cerrado, tampoco se ofrece');
select matches((select j ->> 'autorizar' from r2), '^P0001: Después de este conteo se anuló', 'ni se autoriza después de cerrar');
select is((select j ->> 'gastos' from r2), '0', 'sin gasto');

create temp table r3 as select pg_temp.caso_antes() as j;
select matches((select j ->> 'viejo' from r3), '^Primero termina el día [0-9/]+, que sigue en precierre\.$', 'un conteo anterior al precierre se lista, y dice que no sirve');
select is((select j -> 'ajustable' from r3), 'true'::jsonb, 'un repetido de hoy anulado antes de contar no estorba');

select is((select j -> 'despues' from r3), 'true'::jsonb, 'ni uno cobrado y anulado después de contar');

create temp table r4 as select pg_temp.caso_traspaso() as j;
select matches((select j ->> 'razon' from r4), '^Después de este conteo se anuló', 'anular un traspaso hacia la caja también supera el conteo');

create temp table r5 as select pg_temp.caso_prioridad() as j;
select matches((select j ->> 'abierto' from r5), '^Con fecha posterior al .* Cierra o reabre el día y cuenta la caja de nuevo\.$', 'con las dos causas manda la que un recuento no resuelve');
select matches((select j ->> 'cerrado' from r5), '^Con fecha posterior al .*corregida\. Cuenta de nuevo la caja\.$', 'con el día cerrado basta contar de nuevo');

create temp table r6 as select pg_temp.caso_ajuste_ayer() as j;
select is((select j ->> 'dif' from r6)::numeric, 20.00, 'ajuste de ayer anulado hoy: la diferencia vuelve');
select matches((select j ->> 'razon' from r6), '^El ajuste AJ .+ se anuló con fecha posterior al .+: cierra o reabre el día', 'y pide cerrar o reabrir');
select is((select j -> 'ajuste' from r6), 'null'::jsonb, 'sin ofrecer autorizar el anulado');
select is((select j ->> 'cuadra_dif' from r6)::numeric, 0.00, 'al contar otra vez se muestra lo del último conteo, no la diferencia vieja');
select is((select j -> 'cuadra_ultimo' from r6), 'true'::jsonb, 'el último conteo');
select matches((select j ->> 'cuadra_razon' from r6), 'cierra o reabre el día', 'que sigue diciendo que hay que cerrar o reabrir');
select is((select j -> 'cuadra_ajustable' from r6), 'false'::jsonb, 'sin ajuste');
select is((select j ->> 'otro_dif' from r6)::numeric, 5.00, 'otro recuento: otra diferencia');
select is((select j -> 'otro_ajustable' from r6), 'false'::jsonb, 'tampoco se ajusta');
select matches((select j ->> 'sin_contar_razon' from r6), 'se anuló: cuenta de nuevo la caja\.$', 'reabierto, sigue en la lista hasta contar un día que vea la anulación');
select is((select j ->> 'sin_contar_dif' from r6)::numeric, 20.00, 'y vuelve a mostrar la diferencia que se ajustó');
select is((select j ->> 'reabierto_dif' from r6)::numeric, 20.00, 'reabierto y contado hoy, se ve el sobrante real');
select is((select j -> 'reabierto_ajustable' from r6), 'true'::jsonb, 'y ya se puede ajustar');

create temp table r9 as select pg_temp.caso_cuadro() as j;
select is((select j ->> 'ayer' from r9), '', 'en precierre: saldo inicial + movido = esperado, sin lo cobrado hoy');
select is((select j ->> 'hoy' from r9), '', 'el arqueo siguiente parte del esperado anterior: nada se pierde ni se repite');
select is((select (j ->> 'entradas_q3')::numeric from r9), 500.00, 'y lo cobrado hoy sale a nombre de quien lo cobró');
select is((select (j ->> 'saldo_q3')::numeric from r9), (select (j ->> 'libros_ayer')::numeric from r9), 'con el saldo del día cerrado como punto de partida');
create temp table r10 as select pg_temp.caso_clave_reabierta() as j;
select is((select j ->> 'repetido' from r10), 'ok', 'repetir el precierre vigente no hace nada más');
select is((select j ->> 'reabierto' from r10), 'P0001: Ese precierre ya se reabrió: haz el precierre de nuevo.', 'repetir uno ya reabierto no dice «hecho»');
select is((select j -> 'nuevo' from r10), 'true'::jsonb, 'con clave nueva se precierra otra vez');

create temp table r7 as select pg_temp.caso_dolares() as j;
select matches((select j ->> 'cierre' from r7), '^P0001: No se puede pasar Caja ingresos USD a banco: .* ya no alcanza para los USD [0-9.]+,[0-9]{2} de ese día', 'el saldo que no alcanza, en la moneda de la caja');

-- Se regulariza otro día, con la fecha de ese día.
select pg_temp.con();
select lives_ok($$select pg_temp.ajustar('sin')$$, 'ajuste posterior al cierre');
select is((select fecha from app.operacion where origen = 'arqueo_ajuste' order by seq desc limit 1), pg_temp.hoy(), 'con la fecha de hoy');
select is(pg_temp.saldo('ING'), 0.00, 'y la caja queda en 0,00');
select is(pg_temp.cuadre(), '', 'caja = mayor tras regularizar');

-- ============================================================ anular un pase (punto 20)
select pg_temp.con();
create temp table arq as select count(*)::int as n, sum(contado) as contado from app.arqueo_conteo;
create temp table dep as select (public.registrar_traspaso('dep-aho', '{"origen":"AHO","destino":"BAH","importe":100,"referencia":"boleta","glosa":"depósito del ahorro"}', false) ->> 'operacion_id')::uuid as id;
select pg_temp.flush();
grant select on dep to authenticated;
select is(pg_temp.saldo('AHO'), 0.00, 'el ahorro estaba en el banco');
select lives_ok($$select public.anular_recibos(array[(select id from dep)], 'depósito no hecho'), pg_temp.flush()$$, 'CON anula el depósito del ahorro');
select is(pg_temp.saldo('AHO'), 100.00, 'el dinero vuelve a la caja');
select is((select count(*)::int from app.arqueo_conteo), (select n from arq), 'el arqueo no se modifica');
select is(pg_temp.cuadre(), '', 'caja = mayor tras anular el pase');

-- ============================================================ días sin cerrar (punto 22): se avisa desde cuándo
select pg_temp.adm();
select lives_ok($$select pg_temp.ing(10, pg_temp.d(2, 1))$$, 'un día posterior al último cierre queda sin cerrar');
select lives_ok($$select pg_temp.op(jsonb_build_object('sentido', 'salida', 'caja', 'ING', 'fecha', pg_temp.d(2, 1)::text,
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGR', 'importe', 10))))$$, 'y su salida, para no cambiar los saldos');
select is((public.cierre_estado() ->> 'sin_cerrar_desde')::date, pg_temp.d(2, 1), 'el cierre avisa desde qué día hay plata sin cerrar');

-- ============================================================ hoy: precierre, cada tipo de operación, anulaciones (punto 2)
select pg_temp.aux();
select lives_ok($$select public.cobrar_hojas('c0000000-0000-0000-0000-000000000001', pg_temp.id('v1'), array[pg_temp.sem(0)]::date[], null, 90), pg_temp.flush()$$, 'AUX cobra antes del precierre');
select pg_temp.adm();
select lives_ok($$select pg_temp.ing(1000, pg_temp.hoy())$$, 'ingreso de hoy');
select lives_ok($$select pg_temp.ing(200, pg_temp.hoy())$$, 'otro, que se va a anular');
create temp table o as select id, total from app.operacion where fecha = pg_temp.hoy() and total in (200, 1000) and origen is null and revierte_a is null;
grant select on o to authenticated;
select pg_temp.con();
select pg_temp.conteo('antes-anular', 'ING', 1270);
select lives_ok($$select public.anular_recibos(array[(select id from o where total = 200)], 'cobro repetido'), pg_temp.flush()$$, 'CON anula antes del precierre');
insert into ids select 'deuda', (public.crear_obligacion_efectivo('k-ob', jsonb_build_object('tipo', 'pagar', 'cuenta', '22', 'caja', 'ING', 'importe', 80,
  'persona_id', pg_temp.id('juan'), 'descripcion', 'Préstamo ficticio')) ->> 'obligacion_id')::uuid;
select lives_ok($$select public.precierre_dia('p-hoy', pg_temp.hoy())$$, 'precierre de hoy');
select is((select saldo from app.precierre_saldo where precierre_id = pg_temp.pre() and caja_id = pg_temp.caja('ING')), 1170.00, 'saldo congelado de hoy');
select matches(pg_temp.err($$select public.precierre_dia('p-hoy2', pg_temp.hoy())$$), '^P0001: Ya hay un precierre', 'solo un precierre vigente');

create function pg_temp.probar(p_estado text) returns setof text language plpgsql as $$
begin
  perform pg_temp.aux();
  return next ok(pg_temp.barrado($q$select public.cobrar_hojas('c0000000-0000-0000-0000-000000000002', pg_temp.id('v2'), array[pg_temp.sem(0)]::date[], null, 90)$q$), p_estado || ': cobro');
  perform pg_temp.con();
  return next ok(pg_temp.barrado($q$select public.registrar_ingreso('i-' || nextval('sq'), '{"concepto":"VARIOS","importe":5,"pagador":"Ficticio","glosa":"g","respaldo":"r"}')$q$), p_estado || ': otros ingresos');
  return next ok(pg_temp.barrado($q$select public.registrar_egreso('e-' || nextval('sq'), '{"caja":"ING","concepto":"EGR","importe":1,"beneficiario":"X","glosa":"g","respaldo":"r"}')$q$), p_estado || ': egreso');
  return next ok(pg_temp.barrado($q$select public.registrar_ahorro('a-' || nextval('sq'), jsonb_build_object('persona_id', pg_temp.id('juan'), 'importe', 5, 'moneda', 'BOB'))$q$), p_estado || ': ahorro');
  return next ok(pg_temp.barrado($q$select public.registrar_traspaso('t-' || nextval('sq'), '{"origen":"ING","destino":"BN1","importe":1,"referencia":"b","glosa":"g"}', true)$q$), p_estado || ': traspaso');
  return next ok(pg_temp.barrado($q$select public.crear_obligacion_efectivo('o-' || nextval('sq'), jsonb_build_object('tipo', 'pagar', 'cuenta', '22', 'caja', 'ING', 'importe', 1,
    'persona_id', pg_temp.id('juan'), 'descripcion', 'Ficticia'))$q$), p_estado || ': deuda con efectivo');
  return next ok(pg_temp.barrado($q$select public.cobrar_pagar_obligacion('g-' || nextval('sq'), jsonb_build_object('obligacion_id', pg_temp.id('deuda'), 'caja', 'ING', 'importe', 1))$q$), p_estado || ': pago de deuda');
  return next ok(pg_temp.barrado($q$select public.anular_recibos(array[(select id from o where total = 1000)], 'no debe poder')$q$), p_estado || ': CON no anula');
  perform pg_temp.adm();
  return next ok(pg_temp.barrado($q$select public.anular_recibos(array[(select id from o where total = 1000)], 'no debe poder')$q$), p_estado || ': ADM tampoco');
  return next ok(pg_temp.barrado($q$select pg_temp.ing(1, pg_temp.hoy())$q$), p_estado || ': operación directa de hoy');
  return next ok(pg_temp.barrado($q$select pg_temp.ing(1, pg_temp.hoy() - 1)$q$), p_estado || ': con fecha anterior (punto 24)');
end $$;
grant execute on function pg_temp.probar(text) to authenticated;
select pg_temp.probar('en precierre');
select pg_temp.con();
select ok(not (select anulable from public.recibos_anulables((select id from o where total = 1000))), 'la ventana de anulación lo dice de antemano');
select matches((select motivo_no from public.recibos_anulables((select id from o where total = 1000))), 'está en precierre \(lo hizo con-a@test.local', 'con quién y cuándo');
-- Punto 28: un cobro ya registrado antes del precierre se puede repetir y devuelve su recibo.
select pg_temp.aux();
select lives_ok($$select public.cobrar_hojas('c0000000-0000-0000-0000-000000000001', pg_temp.id('v1'), array[pg_temp.sem(0)]::date[], null, 90)$$, 'reintento de un cobro anterior');
select is(public.cierre_estado() ->> 'alcance', 'parcial', 'AUX solo ve el cierre de sus cajas');
select matches(pg_temp.err($$select public.precierre_dia('z', pg_temp.hoy())$$), '^P0001: No tienes una caja asignada', 'y sin cajas no precierra nada');
-- Otra organización no queda barrada.
select pg_temp.admb();
select is((public.cierre_estado() ->> 'precierre'), null, 'la otra organización sigue abierta');

-- ============================================================ arqueo: anulaciones del periodo (punto 7)
select pg_temp.con();
select pg_temp.conteo('hoy-ing', 'ING', 1170, null);
select is(jsonb_array_length(pg_temp.r('hoy-ing') -> 'anulaciones'), 1, 'el arqueo muestra la anulación del día');
select is((select x ->> 'motivo' from jsonb_array_elements(pg_temp.r('hoy-ing') -> 'anulaciones') x), 'cobro repetido', 'con su motivo');
select is((select x ->> 'usuario' from jsonb_array_elements(pg_temp.r('hoy-ing') -> 'anulaciones') x), 'con-a@test.local', 'y quién');
select is((select (x ->> 'importe')::numeric from jsonb_array_elements(pg_temp.r('hoy-ing') -> 'anulaciones') x), 200.00, 'e importe');
select pg_temp.arquear('hoy-ing');

-- ============================================================ reapertura (punto 4)
select pg_temp.aux();
select matches(pg_temp.err($$select public.reabrir_dia('r-hoy', pg_temp.pre(), 'abrir')$$), '^P0002', 'AUX no reabre un cierre que no es de sus cajas');
select pg_temp.con();
select matches(pg_temp.err($$select public.reabrir_dia('r-hoy', pg_temp.pre(), ' ')$$), '^P0001: Escribe el motivo', 'reabrir exige motivo');
create temp table p1 as select pg_temp.pre() as id;
grant select on p1 to authenticated;
select lives_ok($$select public.reabrir_dia('r-hoy', (select id from p1), 'Faltó cobrar una hoja')$$, 'CON reabre');
select lives_ok($$select public.reabrir_dia('r-hoy', (select id from p1), 'Faltó cobrar una hoja')$$, 'idempotente');
select lives_ok($$select pg_temp.ing(30, pg_temp.hoy())$$, 'reabierto, vuelve a entrar');
select pg_temp.con();
select matches(pg_temp.err($$select public.preparar_ajuste('x', pg_temp.cid('hoy-ing'), 'motivo', 'acta')$$), '^P0001: ', 'el conteo de un precierre reabierto no se ajusta');
select matches(pg_temp.err($$select public.cerrar_dia('c-r', (select id from p1), '{}')$$), '^P0001: Ese precierre se reabrió', 'ni se cierra con él');
select lives_ok($$select public.precierre_dia('p-hoy3', pg_temp.hoy())$$, 'se vuelve a hacer el precierre');
select matches(pg_temp.err($$select pg_temp.cerrar('c-hoy')$$), '^P0001: Falta contar', 'el conteo viejo no sirve');

-- ============================================================ cero, sin destino, sin configuración, todo o nada
select lives_ok($$select pg_temp.conteo('hoy-ing2', 'ING', 1200, null)$$, 'se cuenta de nuevo (sin motivo: es el primero del precierre nuevo)');
select pg_temp.arquear('hoy-ing2');
select pg_temp.contar_resto();
select pg_temp.adm();
update app.concepto set activo = false where org_id = pg_temp.org() and codigo = 'TRASP';
select matches(pg_temp.err($$select pg_temp.cerrar('c-hoy')$$), '^P0001: Para pasar el efectivo a banco, Contabilidad tiene que configurar los traspasos', 'sin traspasos configurados no cierra');
update app.concepto set activo = true where org_id = pg_temp.org() and codigo = 'TRASP';
update app.cuenta set activa = false where org_id = pg_temp.org() and codigo = '15';
create temp table antes2 as select pg_temp.n_ops() as n;
grant select on antes2 to authenticated;
select matches(pg_temp.err($$select pg_temp.cerrar('c-hoy')$$), '^P0001: No se puede cerrar: el pase de Caja ingresos Bs no se puede contabilizar', 'si un pase no se contabiliza, lo dice');
select is(pg_temp.n_ops(), (select n from antes2), 'y no queda ninguno: todo o nada (punto 14)');
update app.cuenta set activa = true where org_id = pg_temp.org() and codigo = '15';
select lives_ok($$select public.fijar_destino_cierre('AHO', null)$$, 'el ahorro, sin destino');
select lives_ok($$select pg_temp.cerrar('c-hoy')$$, 'cierre de hoy');

-- ============================================================ el pase con fecha de mañana
select is((pg_temp.pase(pg_temp.hoy(), 'ING')).fecha, pg_temp.hoy() + 1, 'el pase lleva la fecha de mañana');
select is((select fecha from app.asiento where operacion_id = (pg_temp.pase(pg_temp.hoy(), 'ING')).id), pg_temp.hoy() + 1, 'y su asiento');
select is((pg_temp.pase(pg_temp.hoy(), 'ING')).total, 1200.00, 'por lo contado');
select is((pg_temp.pase(pg_temp.hoy(), 'AHO')).id, null, 'sin destino no hay pase');
select matches(pg_temp.err($$select pg_temp.ing(1, pg_temp.hoy() + 1)$$), '^P0001: la fecha .* es futura', 'una operación común con fecha futura se sigue rechazando');
select matches(pg_temp.err($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values (pg_temp.org(), 999999, pg_temp.hoy() + 1, 'ajuste', 'x')$$), '^P0001: la fecha .* es futura', 'y un asiento suelto con fecha futura');
select is(pg_temp.saldo('ING', pg_temp.hoy()), 1200.00, 'el saldo final de hoy es el contado');
select is(pg_temp.saldo('ING'), 0.00, 'mañana empieza en 0,00');
select pg_temp.probar('cerrado');
reset role;
select lives_ok($$select app.crear_asiento(pg_temp.hoy(), 'ajuste', 'Depreciación ficticia', '[{"cuenta":"62","debe":5},{"cuenta":"42","haber":5}]'), pg_temp.flush()$$,
  'un asiento sin caja ni banco sí lleva la fecha de un día cerrado (punto 21)');
select pg_temp.con();
select matches(pg_temp.err($$select public.precierre_dia('p-mas', pg_temp.hoy())$$), '^P0001: Ese día no se puede precerrar', 'un día cerrado no se vuelve a precerrar');
select ok(not (select anulable from public.recibos_anulables((pg_temp.pase(pg_temp.hoy(), 'ING')).id)), 'el pase de mañana aún no se anula');
select is(pg_temp.cuadre(), '', 'caja = mayor tras el cierre de hoy');
select is(pg_temp.cuadro(), '', 'el cuadro por usuario cuadra en todos los arqueos de la prueba');

-- ============================================================ calendario del fin de semana: otra organización, fechas fijas y «hoy» simulado
reset role;
insert into auth.users (id, email) values ('c0000000-0000-0000-0000-00000000000a', 'adm-c@test.local'), ('c0000000-0000-0000-0000-00000000000c', 'con-c@test.local');
insert into app.org (id, nombre) values ('cccccccc-0000-0000-0000-000000000001', 'Org C');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('cccccccc-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('cccccccc-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000c', 'CON');
create or replace function pg_temp.org() returns uuid language sql as $$ select 'cccccccc-0000-0000-0000-000000000001'::uuid $$;
create or replace function pg_temp.adm() returns void language sql as $$ select pg_temp.como('c0000000-0000-0000-0000-00000000000a') $$;
create or replace function pg_temp.con() returns void language sql as $$ select pg_temp.como('c0000000-0000-0000-0000-00000000000c') $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
create function pg_temp.en(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;
select pg_temp.en('2027-03-01');
select pg_temp.adm();
select public.abrir_gestion(y) from unnest(array[2027, 2028]) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2027-01-01', 'c0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true), ('15', 'Banco Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingreso', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.configurar_serie(x, x, 0) from unnest(array['HR', 'CB']) x;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_cuenta_bancaria('BN1', 'Banco Bs', 'Banco Ficticio', '100-200', 'BOB', '15');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);
select public.guardar_regla('TRASP', 'salida', null, '2027-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select pg_temp.con();
select public.fijar_destino_cierre('ING', 'BN1');

create temp table recaudado (importe numeric);
grant all on recaudado to authenticated;
create function pg_temp.vender(p_dia date, p_imp numeric) returns void language sql as $$
  select pg_temp.en(p_dia); select pg_temp.ing(p_imp, p_dia); insert into recaudado values (p_imp) $$;
create function pg_temp.pase_fecha() returns date language sql security definer as $$
  select max(fecha) from app.operacion where org_id = pg_temp.org() and origen = 'cierre_pase' $$;
-- Precierre, conteo exacto y cierre del día; devuelve la fecha del pase, lo que queda en caja y lo que le falta al banco.
create function pg_temp.dia(p_dia date) returns text language plpgsql as $$
begin
  perform pg_temp.en(p_dia);
  perform pg_temp.adm(); perform public.precierre_dia('pre-' || p_dia, p_dia);
  perform pg_temp.con(); perform pg_temp.conteo('c-' || p_dia, 'ING', pg_temp.saldo('ING', p_dia), null); perform pg_temp.arquear('c-' || p_dia);
  perform pg_temp.cerrar('x-' || p_dia);
  perform pg_temp.adm();
  return concat_ws(' ', pg_temp.pase_fecha(), pg_temp.saldo('ING'), (select sum(importe) from recaudado) - pg_temp.saldo('BN1'));
end $$;
-- Cierra el viernes y vende cada día hasta p_fin; devuelve la fecha del pase del viernes y los días ofrecidos para cerrar antes de ella.
create function pg_temp.finde(p_vie date, p_fin date) returns text language plpgsql as $$
declare d date; v_ofrecidos text := '';
begin
  perform pg_temp.adm(); perform pg_temp.vender(p_vie, 100); perform pg_temp.dia(p_vie);
  for d in select g::date from generate_series(p_vie + 1, p_fin, '1 day') g loop
    perform pg_temp.vender(d, 10);
    if d < p_fin then v_ofrecidos := v_ofrecidos || (public.cierre_estado() ->> 'fechas'); end if;
  end loop;
  return concat_ws(' ', pg_temp.pase_fecha(), v_ofrecidos);
end $$;
select is(pg_temp.finde('2027-03-05', '2027-03-08'), '2027-03-08 [][]', 'viernes: pasa el lunes, y sábado y domingo no ofrecen otro día');
select is(pg_temp.dia('2027-03-08'), '2027-03-09 0.00 0.00', 'el cierre del lunes lleva todo, pasa el martes, caja en 0 y banco igual a lo recaudado');
-- Lunes feriado: el pase del viernes es del martes y ese cierre lleva sábado, domingo y lunes.
select pg_temp.con();
select public.guardar_feriados('[{"fecha":"2027-04-12","nombre":"Feriado ficticio"}]');
select is(pg_temp.finde('2027-04-09', '2027-04-13'), '2027-04-13 [][][]', 'lunes feriado: tampoco el lunes se cierra');
select is(pg_temp.dia('2027-04-13'), '2027-04-14 0.00 0.00', 'el martes sale todo');
-- Fin de mes: viernes 30 de julio y ventas el sábado 31. El mes se cierra sin cerrar ese sábado.
select is(pg_temp.finde('2027-07-30', '2027-08-02'), '2027-08-02 [][]', 'fin de mes: el sábado 31 no se cierra aparte');
create function pg_temp.cerrar_mes(p_desde date) returns void language sql as $$
  select public.cambiar_estado_periodo(id, 'en_revision') from app.periodo where org_id = pg_temp.org() and fecha_inicio = p_desde;
  select public.cambiar_estado_periodo(id, 'cerrado') from app.periodo where org_id = pg_temp.org() and fecha_inicio = p_desde
  $$;
select lives_ok($$select pg_temp.cerrar_mes('2027-07-01')$$, 'julio se cierra con el efectivo del 31 todavía en caja');
select is(pg_temp.dia('2027-08-02'), '2027-08-03 0.00 0.00', 'y el cierre del lunes 2 de agosto lo pasa');
-- Fin de año: viernes 31-dic-2027, pase el lunes 3-ene-2028.
select is(pg_temp.finde('2027-12-31', '2028-01-03'), '2028-01-03 [][]', 'fin de año: el pase del viernes 31 es del lunes 3');
select lives_ok($$select pg_temp.cerrar_mes('2027-12-01')$$, 'diciembre se cierra');
select is(pg_temp.dia('2028-01-03'), '2028-01-04 0.00 0.00', 'y el lunes 3 sale todo');

-- ============================================================ CTB-12: la glosa del asiento
select ok(exists (select 1 from app.asiento a join app.operacion o on o.id = a.operacion_id where o.origen = 'arqueo_ajuste'
  and a.glosa like 'Por concepto de faltante de arqueo en %: Billete faltante, según comprobante AJ-____-______.'), 'el ajuste de arqueo dice qué, dónde y por qué');
select ok(exists (select 1 from app.asiento a join app.operacion o on o.id = a.operacion_id where o.origen = 'cierre_pase' and a.glosa like 'Por concepto de traspaso de % a %, según comprobante %'), 'el pase a banco dice de qué caja a qué banco');

select * from finish();
rollback;
