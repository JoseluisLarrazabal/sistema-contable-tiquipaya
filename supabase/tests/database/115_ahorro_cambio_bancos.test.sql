begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(214);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- AHO-01, FX-01 y BAN-01: ahorro sin hoja, tipo de cambio y cuentas de banco con traspasos.
-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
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
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create temp table h as select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') as d;
grant select on h to authenticated;
create function pg_temp.hoy() returns date language sql as $$ select d from h $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.hint(p text) returns text language plpgsql as $$
declare h text;
begin execute p; return 'ok'; exception when others then get stacked diagnostics h = pg_exception_hint; return h; end $$;
grant execute on function pg_temp.err(text), pg_temp.hint(text), pg_temp.hoy(), pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.admb() to authenticated;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Bancos', 'deudora', 'activo', false, false, 'BOB'),
  ('131', 'Banco Uno Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('132', 'Banco Dos Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('133', 'Banco Uno USD', 'deudora', 'activo', true, false, 'USD'),
  ('14', 'Caja USD', 'deudora', 'activo', true, false, 'USD'),
  ('16', 'Caja libre', 'deudora', 'activo', true, false, 'BOB'),
  ('17', 'Activo con auxiliar', 'deudora', 'activo', true, true, 'BOB'),
  ('15', 'Caja ahorro USD', 'deudora', 'activo', true, false, 'USD'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados Bs', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('22', 'Ahorro de afiliados USD', 'acreedora', 'pasivo', true, true, 'USD'),
  ('23', 'Pasivo con socios sin uso', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('42', 'Ingreso sin uso', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('52', 'Diferencia de cambio', 'deudora', 'gasto', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'TR', 'EG']) s;
select public.guardar_caja('CAJ', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'maria', public.guardar_persona(null, 'S-002', 'María Gómez', '7654321', 'natural');
insert into ids select 'ajena', public.guardar_persona(null, 'S-003', 'Pedro Ajeno', '1111111', 'natural');
select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'lin'), date '2025-01-01');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'maria'), date '2025-06-01');
insert into ids select 'v2', public.registrar_vehiculo('V2', 'hoja_ruta', null, '1002ABC', (select v from ids where k = 'juan'), date '2025-06-01');
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on function pg_temp.v(text) to authenticated;

create temp table res (k text primary key, r jsonb);
grant all on res to authenticated;
create function pg_temp.r(p text) returns jsonb language sql as $$ select r from res where k = p $$;
grant execute on function pg_temp.r(text) to authenticated;
create function pg_temp.tr(p_k text, p_datos jsonb, p_conf boolean default false) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_traspaso(p_k, p_datos, p_conf);
  insert into res values (p_k, v) on conflict (k) do update set r = excluded.r;
  return v;
end $$;
create function pg_temp.ah(p_k text, p_datos jsonb) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_ahorro(p_k, p_datos);
  insert into res values (p_k, v) on conflict (k) do update set r = excluded.r;
  return v;
end $$;
grant execute on function pg_temp.tr(text, jsonb, boolean), pg_temp.ah(text, jsonb) to authenticated;
-- Datos de un traspaso.
create function pg_temp.d(p_o text, p_d text, p_imp numeric, p_rec numeric default null, p_ref text default 'Boleta 100', p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('origen', p_o, 'destino', p_d, 'importe', p_imp, 'recibido', p_rec, 'referencia', p_ref, 'glosa', 'Traspaso de prueba')) || p_extra $$;
grant execute on function pg_temp.d(text, text, numeric, numeric, text, jsonb) to authenticated;
-- Líneas del asiento de una operación: «cuenta D importe | …», en el orden del asiento.
create function pg_temp.lin(p_id uuid) returns text language sql security definer as $$
  select string_agg(c.codigo || case when l.debe > 0 then ' D ' || l.debe else ' H ' || l.haber end, ' | ' order by l.n)
  from app.asiento a join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where a.operacion_id = p_id $$;
create function pg_temp.saldo(p_caja text) returns numeric language sql security definer as $$
  select app.caja_saldo(org_id, id) from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p_caja $$;
create function pg_temp.n_ops() returns int language sql security definer as $$
  select count(*)::int from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.caja(p text) returns uuid language sql security definer as $$
  select id from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
create function pg_temp.tc_op(p uuid) returns text language sql security definer as $$
  select o.tc || '/' || coalesce(o.tc_real::text, '-') from app.operacion o where o.id = p $$;
create function pg_temp.n_audit() returns int language sql security definer as $$
  select count(*)::int from app.audit_log where tabla = 'tipo_cambio' and accion = 'UPDATE' and motivo = 'Se tecleó mal' $$;
-- Toda caja cuadra con su cuenta del mayor (en su moneda): el banco también.
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum((case when o.caja_id = k.id then (case o.sentido when 'entrada' then o.total else -o.total end) else o.importe_destino end)
                         * (case when o.revierte_a is null then 1 else -1 end)), 0)
     from app.operacion o where o.org_id = k.org_id and (o.caja_id = k.id or o.caja_destino_id = k.id)
       and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(case when k.moneda = 'USD' then coalesce(l.importe_me, 0) * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0)
     from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where s.ops <> s.mayor $$;
grant execute on function pg_temp.saldo(text), pg_temp.n_ops(), pg_temp.caja(text), pg_temp.tc_op(uuid), pg_temp.lin(uuid), pg_temp.cuadre(), pg_temp.n_audit() to authenticated;

-- Fondeo de la caja CAJ: 1000.
select app.registrar_operacion('{"idempotency_key":"fondeo","sentido":"entrada","caja":"CAJ","lineas":[{"concepto":"LIBRE","importe":1000}]}');

set local role authenticated;
select pg_temp.con();

-- ============================================================ configuración que falta
select matches(pg_temp.err($$select pg_temp.tr('t0', pg_temp.d('CAJ', 'AHO', 10))$$), '^P0001: El ahorro es dinero de los socios', 'sin concepto de traspaso: primero lo de la caja de ahorro');
select matches(pg_temp.err($$select pg_temp.ah('a0', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 10, 'moneda', 'BOB'))$$),
  '^P0001: Falta configurar el concepto de ahorro', 'sin concepto de ahorro: rechaza con un mensaje que dice qué falta');

select pg_temp.adm();
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.ah('a0', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 10, 'moneda', 'USD'))$$),
  '^P0001: Falta configurar la caja de ahorro en dólares', 'sin caja de ahorro en dólares: lo dice');

-- ============================================================ cuentas de banco
select is(public.guardar_cuenta_bancaria('BN1', 'Banco Uno Bs', 'Banco Uno', '100-200-300', 'BOB', '131') is not null, true, 'CON da de alta una cuenta de banco');
select is((select tipo || '/' || banco || '/' || numero_cuenta from public.v_cajas_catalogo where codigo = 'BN1'), 'banco/Banco Uno/100-200-300', 'la cuenta queda como caja de tipo banco con su banco y su número');
select is(public.guardar_cuenta_bancaria('BN2', 'Banco Dos Bs', 'Banco Dos', '555', 'BOB', '132') is not null, true, 'puede haber varias cuentas de banco en la misma moneda');
select is(public.guardar_cuenta_bancaria('BU1', 'Banco Uno USD', 'Banco Uno', '100-900', 'USD', '133') is not null, true, 'y una en dólares');
select lives_ok($$select public.guardar_cuenta_bancaria('BN1', 'Banco Uno (renombrada)', 'Banco Uno', '100-200-300', 'BOB', '131')$$, 'con el mismo código se guarda de nuevo');
select is((select nombre from public.v_cajas_catalogo where codigo = 'BN1'), 'Banco Uno (renombrada)', 'y se cambia el nombre');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('CAJ', 'x', 'x', 'x', 'BOB', '131')$$), '^P0001: El código CAJ es de una caja de efectivo', 'un código de efectivo no se vuelve banco');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN1', 'x', 'x', 'x', 'USD', '131')$$), '^P0001: La moneda de una cuenta no cambia', 'la moneda no cambia');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN9', 'x', 'Banco', '', 'BOB', '131')$$), '^P0001: Cuenta de banco inválida', 'sin número de cuenta: rechaza');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN9', 'x', 'Banco', '9', 'BOB', '132')$$), '^P0001: Ya existe una caja', 'dos cuentas de banco sobre la misma cuenta contable: rechaza');
select matches(pg_temp.err($$select public.guardar_caja('BN8', 'x', 'banco', 'BOB', '131')$$), '^P0001: caja inválida', 'guardar_caja no crea bancos');
select matches(pg_temp.err($$select public.guardar_caja('CAJ2', 'Otra caja Bs', 'ingresos', 'BOB', '12')$$), '^P0001: ya existe una caja', 'dos cajas no comparten cuenta contable');
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN9', 'x', 'x', 'x', 'BOB', '131')$$), '^42501: ', 'AUX no da de alta bancos');
select pg_temp.con();

-- ============================================================ sin tasa del día: rechazo
select pg_temp.adm();
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'TR', null, false, true);
select public.guardar_regla('TRASP', 'salida', null, '2025-01-01',
  '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"52","importe":"diferencia_cambio"}]');
select pg_temp.con();
reset role;
select app.registrar_operacion('{"idempotency_key":"fondeo-usd","sentido":"entrada","caja":"CAJ","lineas":[{"concepto":"LIBRE","importe":10}]}');
select public.guardar_caja('CJU', 'Caja USD', 'ingresos', 'USD', '14');
select public.guardar_caja('AHU', 'Caja ahorro USD', 'ahorro', 'USD', '15');
select app.registrar_operacion('{"idempotency_key":"fondeo-usd2","sentido":"entrada","caja":"CJU","tc":6.96,"lineas":[{"concepto":"LIBRE","importe":1000}]}');
set local role authenticated;
select pg_temp.con();
select is(pg_temp.hint($$select pg_temp.tr('s1', pg_temp.d('CJU', 'CAJ', 100, 700))$$), 'sin_tasa', 'un cambio de dólares sin tasa del día se rechaza (hint sin_tasa)');
select matches(pg_temp.err($$select pg_temp.tr('s1', pg_temp.d('CJU', 'CAJ', 100, 700))$$), '^P0001: Falta el tipo de cambio del \d\d/\d\d/\d{4}\. Regístralo en Configuración', 'y el mensaje dice dónde registrarla');
select is(pg_temp.hint($$select pg_temp.ah('s2', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 10, 'moneda', 'USD'))$$), 'sin_tasa', 'un ahorro en dólares sin tasa también se rechaza');
select is((select count(*)::int from public.v_traspasos), 0, 'nada quedó registrado');

-- ============================================================ registrar el tipo de cambio
select is(public.tipo_cambio_del_dia() -> 'valor', 'null'::jsonb, 'tipo_cambio_del_dia: sin tasa hoy');
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy() + 1, 6.96, 'BCB', 'x')$$), '^P0001: No se registra el tipo de cambio de un día que todavía no llegó', 'no se registra una tasa futura');
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy(), 0, 'BCB', 'x')$$), '^P0001: El tipo de cambio debe ser mayor que cero', 'tasa cero: rechaza');
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy(), 6.96, 'BCB', '  ')$$), '^P0001: Escribe la evidencia', 'sin evidencia: rechaza');
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy(), 6.96, 'otra', 'x')$$), '^P0001: La fuente', 'fuente inválida: rechaza');
-- Una operación con tasa pero sin tasa registrada ese día (anterior a la tabla): la tasa nueva no puede contradecirla. El fondeo de CJU usó 6,96.
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy(), 7.00, 'BCB', 'Comunicado 1')$$), '^P0001: Ya hay operaciones o asientos en dólares del', 'una tasa distinta de la ya usada ese día se rechaza');
select is(public.guardar_tipo_cambio(pg_temp.hoy(), 6.96, 'BCB', 'Comunicado BCB 21/12') ->> 'corregida', 'false', 'CON registra la tasa de hoy (la que ya usó el fondeo)');
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy(), 6.96, 'BCB', 'x')$$), '^42501: ', 'AUX no registra tasas');
select matches(pg_temp.err($$select public.tipos_cambio()$$), '^42501: ', 'AUX no ve el historial');
select is((select count(*)::int from app.tipo_cambio), 0, 'AUX no lee la tabla (RLS)');
select pg_temp.con();
select is(public.guardar_tipo_cambio(pg_temp.hoy(), 6.96, 'BCB', 'Comunicado BCB 21/12') ->> 'corregida', 'false', 'repetir lo mismo no cambia nada');
select is((public.tipo_cambio_del_dia() ->> 'valor')::numeric, 6.96, 'tipo_cambio_del_dia da la tasa de hoy');
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 40, 6.90, 'manual', 'Cotización del banco') ->> 'valor', '6.90', 'se puede registrar un día pasado');
select is((public.tipo_cambio_del_dia() -> 'ultima' ->> 'valor')::numeric, 6.90, 'la «última» es la de un día anterior, con su fecha');
select is((select count(*)::int from public.tipos_cambio()), 2, 'el historial lista las dos');
select is((select usada from public.tipos_cambio() where fecha = pg_temp.hoy()), true, 'la de hoy ya está usada (el fondeo en dólares)');
select is((select usada from public.tipos_cambio() where fecha = pg_temp.hoy() - 40), false, 'la antigua no');
-- Corrección de una tasa sin uso: exige motivo y queda en la bitácora.
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy() - 40, 6.91, 'manual', 'Cotización del banco')$$), '^P0001: Escribe el motivo de la corrección', 'corregir exige motivo');
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 40, 6.91, 'manual', 'Cotización del banco', 'Se tecleó mal') ->> 'corregida', 'true', 'se corrige una tasa que nada usó');
select is(pg_temp.n_audit(), 1, 'la corrección queda en la bitácora con su motivo');
-- Corregir una tasa usada: rechazo.
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy(), 7.01, 'BCB', 'Comunicado BCB 21/12', 'Error')$$), '^P0001: La tasa del \d\d/\d\d/\d{4} ya se usó', 'corregir una tasa ya usada se rechaza');
-- Una operación con otra tasa que la de la tabla: rechazo (el candado de la tasa).
reset role;
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"mala","sentido":"entrada","caja":"CJU","tc":7.5,"lineas":[{"concepto":"LIBRE","importe":5}]}')$$),
  '^P0001: El tipo de cambio de la operación \(7\.500000\) no es el registrado', 'una operación con una tasa distinta de la tabla se rechaza');
select lives_ok($$select app.registrar_operacion('{"idempotency_key":"buena","sentido":"entrada","caja":"CJU","tc":6.96,"lineas":[{"concepto":"LIBRE","importe":5}]}')$$, 'con la tasa de la tabla pasa');
set local role authenticated;
select pg_temp.con();

-- ============================================================ depósito, retiro y bancos
select is((pg_temp.tr('t1', pg_temp.d('CAJ', 'BN1', 500, p_ref => 'Boleta 5551')) ->> 'numero')::int, 1, 'depósito de 500 a un banco: TR 1');
select is(pg_temp.lin((pg_temp.r('t1') ->> 'operacion_id')::uuid), '131 D 500.00 | 11 H 500.00', 'Debe el banco, Haber la caja (asientos_guia: 1110301 contra 1110101)');
select is(pg_temp.saldo('CAJ') || '/' || pg_temp.saldo('BN1'), '510.00/500.00', 'la caja baja y el banco sube');
select is((select referencia || '/' || glosa from public.v_traspasos where numero = 1), 'Boleta 5551/Traspaso de prueba', 'v_traspasos guarda la referencia y la glosa');
select is((pg_temp.tr('t2', pg_temp.d('BN1', 'CAJ', 200, p_ref => 'Retiro 77')) ->> 'numero')::int, 2, 'retiro de 200: TR 2');
select is(pg_temp.lin((pg_temp.r('t2') ->> 'operacion_id')::uuid), '11 D 200.00 | 131 H 200.00', 'el retiro va al revés');
select is(pg_temp.saldo('CAJ') || '/' || pg_temp.saldo('BN1'), '710.00/300.00', 'saldos después del retiro');
select is((pg_temp.tr('t3', pg_temp.d('BN1', 'BN2', 100, p_ref => 'Transferencia 9')) ->> 'numero')::int, 3, 'de banco a banco');
select is(pg_temp.lin((pg_temp.r('t3') ->> 'operacion_id')::uuid), '132 D 100.00 | 131 H 100.00', 'asiento de banco a banco');
-- El resultado no cambia y el dinero total tampoco: ninguna línea toca ingresos ni gastos, y la suma de las cajas en Bs es la misma.
select is((select count(*)::int from app.asiento a join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id
           join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
           where a.operacion_id in ((pg_temp.r('t1') ->> 'operacion_id')::uuid, (pg_temp.r('t2') ->> 'operacion_id')::uuid, (pg_temp.r('t3') ->> 'operacion_id')::uuid)
             and c.clase in ('ingreso', 'gasto')), 0, 'los traspasos no tocan ingresos ni gastos');
select is(pg_temp.saldo('CAJ') + pg_temp.saldo('BN1') + pg_temp.saldo('BN2'), 1010::numeric, 'el dinero total en Bs no cambió (1010 con el fondeo de 10)');
select is(pg_temp.cuadre(), '', 'cada caja, banco incluido, cuadra con su cuenta del mayor');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('CAJ', 'BN1', 10, p_ref => null))$$), '^P0001: Escribe la referencia del banco', 'con un banco, la referencia es obligatoria');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('CAJ', 'BN1', 10, p_extra => '{"glosa":" "}'))$$), '^P0001: Escribe la glosa', 'la glosa es obligatoria');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('BN1', 'CAJ', 100000))$$), '^P0001: saldo insuficiente en la caja BN1', 'un banco no queda en negativo');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('CAJ', 'CAJ', 10))$$), '^P0001: El origen y el destino son la misma caja', 'origen y destino distintos');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('CAJ', 'BN1', 10, 12))$$), '^P0001: Entre cajas de la misma moneda', 'misma moneda: lo recibido es lo que sale');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('CAJ', 'NOEXISTE', 10))$$), '^P0002: Caja NOEXISTE no encontrada', 'caja inexistente');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('CAJ', 'BN1', 10, p_extra => '{"x":1}'))$$), '^P0001: El formulario envió un dato que no se reconoce \(x\)', 'clave desconocida en los datos, en castellano llano');
-- La caja de ahorro no se traspasa, en ningún sentido ni con un banco.
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('CAJ', 'AHO', 10))$$), '^P0001: El ahorro es dinero de los socios', 'efectivo hacia la caja de ahorro: rechaza');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('AHO', 'CAJ', 10))$$), '^P0001: El ahorro es dinero de los socios', 'caja de ahorro hacia efectivo: rechaza');
select matches(pg_temp.err($$select pg_temp.tr('t4', pg_temp.d('AHU', 'BU1', 10, 10))$$), '^P0001: El ahorro es dinero de los socios', 'los dólares en custodia no van al banco');
select is(pg_temp.n_ops(), 7, 'los rechazos no registraron nada (fondeos 4 + 3 traspasos)');
-- Idempotencia.
select is((pg_temp.tr('t1', pg_temp.d('CAJ', 'BN1', 500, p_ref => 'Boleta 5551')) ->> 'numero')::int, 1, 'la misma clave con los mismos datos devuelve el mismo traspaso');
select is(pg_temp.n_ops(), 7, 'y no registra otro');
select matches(pg_temp.err($$select pg_temp.tr('t1', pg_temp.d('CAJ', 'BN1', 501, p_ref => 'Boleta 5551'))$$), '^P0001: La clave t1 ya se usó con otros datos', 'la misma clave con otro importe: rechaza');
select matches(pg_temp.err($$select pg_temp.tr('t1', pg_temp.d('CAJ', 'BN1', 500, p_ref => 'Otra boleta'))$$), '^P0001: La clave t1 ya se usó con otros datos', 'o con otra referencia');
select is(public.traspaso_por_clave('t1') ->> 'numero', '1', 'traspaso_por_clave encuentra el envío');
select is(public.traspaso_por_clave('no-existe'), null, 'y devuelve null si no hay');

-- ============================================================ banco fuera de cobros, arqueo y reportes
reset role;
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"cobro-banco","sentido":"entrada","caja":"BN1","lineas":[{"concepto":"LIBRE","importe":5}]}')$$),
  '^P0001: Una cuenta de banco se mueve con traspasos, con egresos', 'un cobro directo a un banco se rechaza en el motor');
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"pago-banco","sentido":"salida","caja":"BN1","lineas":[{"concepto":"LIBRE","importe":5}]}')$$),
  '^P0001: Una cuenta de banco se mueve con traspasos, con egresos', 'ni un pago directo desde el banco');
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"banco-aho","sentido":"salida","caja":"BN1","caja_destino":"AHO","importe_destino":5,"lineas":[{"concepto":"LIBRE","importe":5}]}')$$),
  '^P0001: El ahorro es dinero de los socios', 'ni un traspaso banco-ahorro por el motor');
set local role authenticated;
select pg_temp.con();
select matches(pg_temp.err(format($$select public.registrar_conteo('arq-banco', %L, '{"100": 1}')$$, pg_temp.caja('BN1'))), '^P0001: Una cuenta de banco no se arquea', 'un banco no se arquea');
select lives_ok(format($$select public.registrar_conteo('arq-caja', %L, '{"100": 1}')$$, pg_temp.caja('CAJ')), 'la caja de efectivo sí');
select is((select tipo from public.caja_diaria() where codigo = 'BN1'), 'banco', '/caja recibe el banco con su tipo, para mostrarlo aparte');
select is((select count(*)::int from jsonb_array_elements(public.reporte_caja('ingresos') -> 'cajas') c where c ->> 'codigo' like 'BN%'), 0, 'el banco no es una caja del reporte de ingresos');
select is((select count(*)::int from jsonb_array_elements(public.reporte_caja('ahorro') -> 'cajas') c where c ->> 'codigo' like 'BN%'), 0, 'ni del de ahorro');
select is((public.resumen_ingresos(pg_temp.hoy(), pg_temp.hoy()) -> 'total' ->> 'bs')::numeric, 1010::numeric, 'los traspasos no son ingreso: el total de ingresos es el fondeo (10 + 1000)');
select matches(pg_temp.err($$select public.registrar_egreso('eg-banco', '{"caja":"BN1","concepto":"LIBRE","importe":5,"beneficiario":"x","glosa":"x","respaldo":"x","fondo":null}')$$),
  '^P0001: Escribe en el respaldo el número del cheque', 'un egreso por banco pide el número del cheque o de la transferencia');

-- ============================================================ cambio de moneda
reset role;
select app.registrar_operacion('{"idempotency_key":"fondeo-cju","sentido":"entrada","caja":"CJU","tc":6.96,"lineas":[{"concepto":"LIBRE","importe":500}]}');
set local role authenticated;
select pg_temp.con();
-- Saldo CJU = 1000 + 5 + 500. Tasa contable 6,96.
select is(pg_temp.tr('c1', pg_temp.d('CJU', 'CAJ', 100, 700, null)) ->> 'tc_real', '7.000000', 'cambio de USD 100 a Bs 700: la tasa real es 7,00');
select is(pg_temp.lin((pg_temp.r('c1') ->> 'operacion_id')::uuid), '11 D 700.00 | 14 H 696.00 | 52 H 4.00', 'tasa real sobre la contable: la ganancia va a la cuenta de diferencia y el asiento cuadra');
select is(pg_temp.tc_op((pg_temp.r('c1') ->> 'operacion_id')::uuid), '6.960000/7.000000', 'la tasa contable queda en tc y la real, aparte en tc_real');
select is(pg_temp.tr('c2', pg_temp.d('CJU', 'CAJ', 100, 690, null)) ->> 'tc_real', '6.900000', 'cambio de USD 100 a Bs 690');
select is(pg_temp.lin((pg_temp.r('c2') ->> 'operacion_id')::uuid), '11 D 690.00 | 14 H 696.00 | 52 D 6.00', 'tasa real bajo la contable: la pérdida va al Debe y el asiento cuadra');
select is(pg_temp.tr('c3', pg_temp.d('CAJ', 'CJU', 700, 100, null)) ->> 'tc_real', '7.000000', 'compra de dólares: Bs 700 por USD 100');
select is(pg_temp.lin((pg_temp.r('c3') ->> 'operacion_id')::uuid), '14 D 696.00 | 11 H 700.00 | 52 D 4.00', 'el asiento de la compra cuadra');
select is(pg_temp.tr('c4', pg_temp.d('CJU', 'BU1', 50, null, 'Depósito USD 1')) ->> 'tc', '6.960000', 'de caja en dólares a banco en dólares: lleva la tasa contable');
select is(pg_temp.lin((pg_temp.r('c4') ->> 'operacion_id')::uuid), '133 D 348.00 | 14 H 348.00', 'sin diferencia de cambio entre dos cuentas en dólares');
select is(pg_temp.saldo('BU1'), 50::numeric, 'el banco en dólares tiene USD 50');
select matches(pg_temp.err($$select pg_temp.tr('c5', pg_temp.d('CJU', 'CAJ', 100, null, null))$$), '^P0001: Escribe cuánto se recibe', 'distinta moneda: falta lo recibido');
select is(pg_temp.n_ops(), 12, 'hasta aquí 12 operaciones (fondeos 5 + 7 traspasos)');
-- Más de 5 % de la contable: se pide confirmar y no se registra.
select is(pg_temp.tr('c6', pg_temp.d('CJU', 'CAJ', 100, 800, null)) ->> 'requiere_confirmar', 'true', 'tasa real a más de 5 % de la contable: pide confirmar');
select is(pg_temp.r('c6') ->> 'tc_real', '8.000000', 'dice cuál es la tasa real');
select is(pg_temp.n_ops(), 12, 'y no registró nada');
select is(pg_temp.tr('c6', pg_temp.d('CJU', 'CAJ', 100, 800, null), true) ->> 'requiere_confirmar', 'false', 'confirmada, se registra');
select is(pg_temp.lin((pg_temp.r('c6') ->> 'operacion_id')::uuid), '11 D 800.00 | 14 H 696.00 | 52 H 104.00', 'con la diferencia a su cuenta');
select is(pg_temp.cuadre(), '', 'las cajas en dólares y en Bs siguen cuadrando con el mayor');
-- Una tasa corregida después de usarse: rechazo (ya probado); y la tabla no cambió.
select is((select valor from app.tipo_cambio where fecha = pg_temp.hoy()), 6.96::numeric, 'la tasa de hoy sigue igual');

-- ============================================================ anulación de un traspaso
select is((public.anular_recibos(array[(pg_temp.r('c1') ->> 'operacion_id')::uuid], 'Error de importe') -> 0 ->> 'anulacion_recibo') is not null, true, 'CON anula un traspaso del mismo día');
select is(pg_temp.saldo('CJU'), 1355::numeric, 'anular devuelve la caja en dólares');
select is(pg_temp.cuadre(), '', 'la anulación también cuadra');
select is((select anulado from public.v_traspasos where numero = (pg_temp.r('c1') ->> 'numero')::int and serie = 'TR'), true, 'v_traspasos lo marca anulado');
select is((pg_temp.tr('c1', pg_temp.d('CJU', 'CAJ', 100, 700, null)) ->> 'anulado')::boolean, true, 'reintentar un traspaso anulado devuelve anulado: true');
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy(), 6.95, 'BCB', 'Comunicado BCB 21/12', 'Error')$$), '^P0001: La tasa del \d\d/\d\d/\d{4} ya se usó', 'con otras operaciones vivas ese día, anular una no libera la tasa');

-- ============================================================ permisos y aislamiento de los traspasos
select pg_temp.aux();
select matches(pg_temp.err($$select public.registrar_traspaso('aux1', pg_temp.d('CAJ', 'BN1', 1), false)$$), '^42501: ', 'AUX no registra traspasos');
select is((select count(*)::int from public.v_traspasos), 0, 'AUX no ve los traspasos');
select matches(pg_temp.err($$select public.traspaso_por_clave('t1')$$), '^42501: ', 'ni los consulta por clave');
select pg_temp.admb();
select is((select count(*)::int from public.v_traspasos), 0, 'otra organización no ve nada');
select matches(pg_temp.err($$select public.registrar_traspaso('b1', pg_temp.d('CAJ', 'BN1', 1), false)$$), '^P0002: Caja CAJ no encontrada', 'ni usa cajas de otra');
select is(public.traspaso_por_clave('t1'), null, 'ni encuentra claves ajenas');
select is((select count(*)::int from public.tipos_cambio()), 0, 'otra organización no ve las tasas');
select pg_temp.con();

-- ============================================================ ahorro sin hoja
select is((pg_temp.ah('h1', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 10, 'moneda', 'BOB')) ->> 'serie'), 'AH', 'ahorro de Bs 10 sin hoja: recibo AH');
select is(pg_temp.lin((pg_temp.r('h1') ->> 'operacion_id')::uuid), '12 D 10.00 | 21 H 10.00', 'Debe la caja de ahorro, Haber el pasivo del afiliado (asientos_guia: 1110105 contra 2140101)');
select is((select persona_id from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
           join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
           where a.operacion_id = (pg_temp.r('h1') ->> 'operacion_id')::uuid and c.codigo = '21'), pg_temp.v('juan'), 'el pasivo lleva al afiliado como auxiliar');
select is(pg_temp.saldo('AHO'), 10::numeric, 'la caja de ahorro sube');
select is((public.resumen_ingresos(pg_temp.hoy(), pg_temp.hoy()) -> 'total' ->> 'bs')::numeric, 1010::numeric, 'no figura en ingresos');
select is((select count(*)::int from jsonb_array_elements(public.reporte_caja('ingresos') -> 'cajas') c where c ->> 'codigo' = 'AHO'), 0, 'ni en el reporte de la caja general');
select is((select total from public.v_ahorros where numero = (pg_temp.r('h1') ->> 'numero')::int), 10::numeric, 'v_ahorros lo lista');
select is((pg_temp.ah('h2', jsonb_build_object('persona_id', pg_temp.v('maria'), 'vehiculo_id', pg_temp.v('v1'), 'importe', 25.5, 'moneda', 'BOB')) ->> 'numero')::int, 2, 'con vehículo (la titular es María): AH 2');
select is((select placa from public.v_ahorros where numero = 2), '1001ABC', 'v_ahorros muestra la placa del vehículo');
select matches(pg_temp.err($$select pg_temp.ah('h3', jsonb_build_object('persona_id', pg_temp.v('juan'), 'vehiculo_id', pg_temp.v('v1'), 'importe', 5, 'moneda', 'BOB'))$$), '^P0001: Ese vehículo no es de ese socio', 'el vehículo debe ser del socio');
select matches(pg_temp.err($$select pg_temp.ah('h3', jsonb_build_object('persona_id', pg_temp.v('ajena'), 'importe', 5, 'moneda', 'BOB'))$$), '^P0001: Esa persona no es socia', 'una persona sin afiliación ni vehículo no ahorra');
select matches(pg_temp.err($$select pg_temp.ah('h3', jsonb_build_object('importe', 5, 'moneda', 'BOB'))$$), '^P0001: Elige al socio', 'sin socio: rechaza');
select matches(pg_temp.err($$select pg_temp.ah('h3', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 0.05, 'moneda', 'BOB'))$$), '^P0001: El importe del ahorro va de 0,10', 'importe bajo 0,10: rechaza');
select matches(pg_temp.err($$select pg_temp.ah('h3', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 5, 'moneda', 'EUR'))$$), '^P0001: Elige la moneda', 'moneda inválida');
select matches(pg_temp.err($$select pg_temp.ah('h3', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 5.123, 'moneda', 'BOB'))$$), '^P0001: importe admite como máximo 2 decimales', 'tres decimales: rechaza');
select matches(pg_temp.err($$select pg_temp.ah('h3', jsonb_build_object('persona_id', gen_random_uuid(), 'importe', 5, 'moneda', 'BOB'))$$), '^P0002: Socio no encontrado', 'socio inexistente');
-- Dólares con la tasa del día: la regla en dólares la configura ADM (cuentas en USD).
select pg_temp.adm();
select public.guardar_regla('AHORRO', 'entrada', 'USD', '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select pg_temp.con();
select is(pg_temp.ah('h4', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 10, 'moneda', 'USD')) ->> 'moneda', 'USD', 'ahorro de USD 10 con la tasa de hoy');
select is(pg_temp.lin((pg_temp.r('h4') ->> 'operacion_id')::uuid), '15 D 69.60 | 22 H 69.60', 'asiento en dólares: Bs 69,60 a la tasa contable');
select is(pg_temp.tc_op((pg_temp.r('h4') ->> 'operacion_id')::uuid), '6.960000/-', 'la operación guarda la tasa contable');
select is(pg_temp.saldo('AHU'), 10::numeric, 'la caja de ahorro en dólares sube');
select is((select count(*)::int from public.ahorro_de_persona(pg_temp.v('juan'))), 2, 'ahorro_de_persona da una fila por moneda');
select is((select string_agg(moneda || ' ' || saldo, ' | ' order by moneda) from public.ahorro_de_persona(pg_temp.v('juan'))), 'BOB 10.00 | USD 10.00', 'sin sumar Bs con dólares');
select is((select count(*)::int from public.ahorro_de_persona(pg_temp.v('ajena'))), 0, 'quien no ahorró no tiene filas');
-- Idempotencia.
select is((pg_temp.ah('h1', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 10, 'moneda', 'BOB')) ->> 'numero')::int, 1, 'la misma clave con los mismos datos devuelve el mismo ahorro');
select is((select count(*)::int from public.v_ahorros where moneda = 'BOB'), 2, 'y no registra otro');
select matches(pg_temp.err($$select pg_temp.ah('h1', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 11, 'moneda', 'BOB'))$$), '^P0001: La clave h1 ya se usó con otros datos', 'la misma clave con otro importe: rechaza');
select matches(pg_temp.err($$select pg_temp.ah('h1', jsonb_build_object('persona_id', pg_temp.v('maria'), 'importe', 10, 'moneda', 'BOB'))$$), '^P0001: La clave h1 ya se usó con otros datos', 'o con otra persona');
select is(public.ahorro_por_clave('h1') ->> 'numero', '1', 'ahorro_por_clave encuentra el envío');
select is(public.ahorro_por_clave('nada'), null, 'y devuelve null si no hay');
-- Recibo AH impreso: original y copia.
select is((public.imprimir_recibos(array[(pg_temp.r('h1') ->> 'operacion_id')::uuid]) -> 0 ->> 'copia')::boolean, false, 'el recibo AH sale como original');
select is((public.imprimir_recibos(array[(pg_temp.r('h1') ->> 'operacion_id')::uuid]) -> 0 ->> 'copia')::boolean, true, 'y la segunda vez, como copia');
select is(public.imprimir_recibos(array[(pg_temp.r('h1') ->> 'operacion_id')::uuid]) -> 0 ->> 'titular', 'Juan Pérez', 'con el nombre del socio');
-- Anulación.
select is((public.anular_recibos(array[(pg_temp.r('h1') ->> 'operacion_id')::uuid], 'Se registró dos veces') -> 0 ->> 'anulacion_recibo') is not null, true, 'CON anula un ahorro del mismo día');
select is((select string_agg(moneda || ' ' || saldo, ' | ' order by moneda) from public.ahorro_de_persona(pg_temp.v('juan'))), 'BOB 0.00 | USD 10.00', 'anulado, lo ahorrado baja');
select is(pg_temp.saldo('AHO'), 25.5::numeric, 'y la caja de ahorro también');
select is((select anulado from public.v_ahorros where numero = 1), true, 'v_ahorros lo marca anulado');
select is(pg_temp.cuadre(), '', 'todas las cajas cuadran con el mayor');
-- Un ahorro del mismo cobro de una hoja no entra a v_ahorros ni a la lista de sin hoja (grupo_id).
reset role;
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'con-hoja', 'sentido', 'entrada', 'caja', 'AHO', 'persona_id', pg_temp.v('juan'),
  'grupo_id', gen_random_uuid(), 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'importe', 3))));
set local role authenticated;
select pg_temp.con();
select is((select count(*)::int from public.v_ahorros where moneda = 'BOB'), 2, 'un ahorro pagado junto con una hoja no se lista como «sin hoja»');
select is((select saldo from public.ahorro_de_persona(pg_temp.v('juan')) where moneda = 'BOB'), 3::numeric, 'pero sí suma a lo ahorrado por el socio');

-- ============================================================ permisos y aislamiento del ahorro
select pg_temp.aux();
select matches(pg_temp.err($$select public.registrar_ahorro('x1', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 0, 'moneda', 'BOB'))$$), '^P0001: ', 'AUX registra ahorros (ROL-05): pasa el permiso y solo lo frena el importe');
select lives_ok($$select * from public.ahorro_de_persona(pg_temp.v('juan'))$$, 'y consulta lo ahorrado');
select is(public.ahorro_por_clave('h1'), null, 'pero por clave no ve lo que registró otro');
select is((select count(*)::int from public.v_ahorros), 0, 'v_ahorros: AUX no ve nada');
select pg_temp.admb();
select is((select count(*)::int from public.v_ahorros), 0, 'otra organización no ve los ahorros');
select matches(pg_temp.err($$select public.ahorro_de_persona(pg_temp.v('juan'))$$), '^P0002: Socio no encontrado', 'ni el ahorro de un socio ajeno');
select matches(pg_temp.err($$select public.registrar_ahorro('b1', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 5, 'moneda', 'BOB'))$$), '^P0001: Falta configurar la caja de ahorro', 'ni registra con las cajas de otra');
select is(public.ahorro_por_clave('h1'), null, 'ni encuentra claves ajenas');

-- ============================================================ revisión: anular libera la tasa (B1, B2)
reset role;
select pg_temp.con();
create function pg_temp.usd(p_k text, p_dia int, p_tc numeric) returns uuid language sql as $$
  select app.registrar_operacion(jsonb_build_object('idempotency_key', p_k, 'sentido', 'entrada', 'caja', 'CJU', 'fecha', pg_temp.hoy() - p_dia, 'tc', p_tc,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 5)))) $$;
insert into ids select 'usd20', pg_temp.usd('usd20', 20, 6.90);
-- La anulación queda fechada en otro día y conserva la tasa del original (6,90).
select app.anular_operacion(pg_temp.v('usd20'), pg_temp.hoy() - 19, 'Se cobró en el día equivocado');
set local role authenticated;
select pg_temp.con();
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 19, 6.96, 'BCB', 'Comunicado') ->> 'corregida', 'false', 'B1: la tasa de una anulación no fija la tasa del día en que se anula');
reset role;
insert into ids select 'usd18', pg_temp.usd('usd18', 18, 6.90);
set local role authenticated;
select pg_temp.con();
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 18, 6.90, 'BCB', 'Comunicado') ->> 'corregida', 'false', 'se registra la tasa que usó la operación');
select matches(pg_temp.err($$select public.guardar_tipo_cambio(pg_temp.hoy() - 18, 6.91, 'BCB', 'Comunicado', 'Mal puesta')$$), '^P0001: La tasa del .* ya se usó', 'viva la operación, no se corrige');
reset role;
select app.anular_operacion(pg_temp.v('usd18'), pg_temp.hoy() - 18, 'Tasa mal puesta');
set local role authenticated;
select pg_temp.con();
select is((select usada from public.tipos_cambio() where fecha = pg_temp.hoy() - 18), false, 'B2: anulada, la tasa ya no figura como usada');
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 18, 6.91, 'BCB', 'Comunicado', 'Mal puesta') ->> 'corregida', 'true', 'B2: y se puede corregir');
-- Un salto de más de 5 % frente a la última tasa pide confirmación (la última antes de hoy-10 es la de hoy-18: 6,91).
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 10, 69.6, 'BCB', 'Comunicado') ->> 'requiere_confirmar', 'true', 'B2: una tasa 10 veces mayor pide confirmación');
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 10, 69.6, 'BCB', 'Comunicado') -> 'ultima' ->> 'valor', '6.910000', 'y dice cuál fue la última');
select is((select count(*)::int from public.tipos_cambio() where fecha = pg_temp.hoy() - 10), 0, 'sin confirmar no se escribe nada');
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 10, 7.50, 'BCB', 'Comunicado', p_confirmar => true) ->> 'requiere_confirmar', 'false', 'confirmada, se guarda');
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 10, 6.00, 'BCB', 'Comunicado', 'Error') ->> 'requiere_confirmar', 'true', 'la corrección también pide confirmación');
select is((select valor from public.tipos_cambio() where fecha = pg_temp.hoy() - 10), 7.50::numeric, 'y sin confirmar no corrige');

-- ============================================================ revisión: la cuenta de una caja o de un banco (I1), datos con historial (M5)
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BNX', 'x', 'x', '1', 'BOB', '42')$$), '^P0001: La cuenta 42 del plan vigente debe', 'I1: un banco no va en una cuenta de ingreso');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BNX', 'x', 'x', '1', 'BOB', '23')$$), '^P0001: La cuenta 23 del plan vigente debe', 'I1: ni en un pasivo con socios');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BNX', 'x', 'x', '1', 'BOB', '17')$$), '^P0001: La cuenta 17 del plan vigente debe', 'I1: ni en un activo que exige persona');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BNX', 'x', 'x', '1', 'BOB', '999')$$), '^P0001: La cuenta 999 del plan vigente debe', 'I1: ni en una que no está en el plan');
select matches(pg_temp.err($$select public.guardar_caja('CJX', 'x', 'ingresos', 'BOB', '42')$$), '^P0001: la cuenta 42 del plan vigente debe', 'I1: una caja de efectivo, igual');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Otro banco', '100-200-300', 'BOB', '131')$$), '^P0001: La cuenta BN1 ya tiene movimientos', 'M5: con movimientos el banco no cambia');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '999', 'BOB', '131')$$), '^P0001: La cuenta BN1 ya tiene movimientos', 'M5: ni el número');
select lives_ok($$select public.guardar_cuenta_bancaria('BN1', 'Banco Uno Bs', 'Banco Uno', '100-200-300', 'BOB', '131')$$, 'M5: el nombre sí');

-- ============================================================ revisión: estado de la configuración (M4, I2)
select is((select detalle from public.estado_configuracion() where clave = 'cajas'),
  (select count(*) || ' caja(s) configuradas.' from public.v_cajas_catalogo where tipo <> 'banco'), 'M4: un banco no se cuenta como caja');
select is((select aviso::text || ' ' || ruta from public.estado_configuracion() where clave = 'traspasos'), 'false /configuracion/traspasos', 'I2: traspasos configurados, sin aviso');
select is((select aviso::text from public.estado_configuracion() where clave = 'ahorro_usd'), 'false', 'I2: ahorro en dólares configurado, sin aviso');
select pg_temp.adm();
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'TR', null, false, false);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, false);
select pg_temp.con();
select is((select ok::text || ' ' || aviso::text from public.estado_configuracion() where clave = 'traspasos'), 'true true', 'I2: sin concepto de traspaso, avisa sin frenar los cobros');
select is((select aviso::text from public.estado_configuracion() where clave = 'ahorro_usd'), 'true', 'I2: sin cuenta del ahorro en dólares, avisa');
select pg_temp.adm();
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'TR', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select pg_temp.admb();
select is((select count(*)::int from public.estado_configuracion() where clave in ('traspasos', 'ahorro_usd')), 0, 'I2: sin bancos ni cajas en dólares, las filas no aparecen');
select pg_temp.con();

-- ============================================================ revisión: mensajes (I2, M1, M7)
select matches(pg_temp.err($$select public.registrar_traspaso('m1', pg_temp.d('CJU', 'CAJ', 999999.99, 0.10), true)$$), '^P0001: Con esos importes la tasa real sería cero', 'M1: tasa real cero, con mensaje claro');
select matches(pg_temp.err($$select public.registrar_traspaso('m7', pg_temp.d('CAJ', 'BN1', 1), null)$$), '^P0001: No se pudo leer la confirmación', 'M7: sin nombres internos');
select matches(pg_temp.err($$select public.registrar_ahorro('m7', '{"x":1}')$$), '^P0001: El formulario envió un dato que no se reconoce', 'M7: también en el ahorro');
select pg_temp.adm();
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'TR', null, false, false);
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.tr('i2', pg_temp.d('CAJ', 'BN1', 1))$$), 'Configuración, Traspasos y ahorro en dólares', 'I2: el error manda a la pantalla');

-- ============================================================ deudas y tasa del día (CXC + FX-01)
reset role;
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, v.mon
from app.plan_cuentas p cross join (values
  ('18', 'Cuentas por cobrar USD', 'deudora', 'activo', true, 'USD'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB'),
  ('31', 'Capital', 'acreedora', 'patrimonio', true, 'BOB')) v (codigo, nombre, nat, clase, imp, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
-- La caja en dólares necesita saldo ya el día del préstamo.
select pg_temp.con();
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'fondeo-d4', 'sentido', 'entrada', 'caja', 'CJU', 'fecha', pg_temp.hoy() - 4, 'tc', 6.96,
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 200))));
-- El día contable de la organización, n días atrás (0 a 6): un huso corrido hace que app.hoy() dé ese día. La Paz es UTC-4.
create function pg_temp.dia(n int) returns void language sql security definer as $$
  update app.org set zona_horaria = case when n = 0 then 'America/La_Paz' else '<d>+' || (4 + 24 * n) end where id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.tasa(n int, p numeric) returns jsonb language sql as $$
  select public.guardar_tipo_cambio(pg_temp.hoy() - n, p, 'BCB', 'Comunicado', p_confirmar => true) $$;
create function pg_temp.usada(n int) returns boolean language sql as $$ select usada from public.tipos_cambio() where fecha = pg_temp.hoy() - n $$;
create function pg_temp.o(p_k text, p_rpc text, p_datos jsonb) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  execute format('select public.%I($1, $2)', p_rpc) into v using p_k, p_datos;
  set constraints all immediate; set constraints all deferred;
  insert into res values (p_k, v) on conflict (k) do update set r = excluded.r;
  return v;
end $$;
create function pg_temp.deuda(p jsonb) returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.v('juan'), 'cuenta', '18', 'descripcion', 'Préstamo en dólares') || p $$;
create function pg_temp.cobro(p_de text, p jsonb) returns jsonb language sql as $$
  select jsonb_build_object('obligacion_id', pg_temp.r(p_de) ->> 'obligacion_id') || p $$;
create function pg_temp.saldo_d(p_de text) returns text language sql security definer as $$
  select s.me || '/' || s.bs from app.obligacion_saldo('aaaaaaaa-0000-0000-0000-000000000001', (select (r ->> 'obligacion_id')::uuid from res where k = p_de)) s $$;
create function pg_temp.asi_d(p_k text) returns text language sql security definer as $$
  select string_agg(c.codigo || ' ' || l.debe || '/' || l.haber || coalesce(' @' || trim_scale(l.tc), ''), ' | ' order by c.codigo)
  from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.asiento_id = (select (r ->> 'asiento_id')::uuid from res where k = p_k) $$;
grant execute on function pg_temp.dia(int), pg_temp.tasa(int, numeric), pg_temp.usada(int), pg_temp.o(text, text, jsonb), pg_temp.deuda(jsonb),
  pg_temp.cobro(text, jsonb), pg_temp.saldo_d(text), pg_temp.asi_d(text) to authenticated;
set local role authenticated;
select pg_temp.adm();
select public.configurar_serie('RC', 'Cobros de deudas', 0);
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Préstamo entregado', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},
  {"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"52","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2025-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},
  {"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"52","importe":"diferencia_cambio"}]');
select public.marcar_cuenta_deuda('18', 'cobrar');
select pg_temp.con();

-- Préstamo de USD 100 con efectivo el día -4 (6,96), cobro en dólares el -3 (7,20) y en bolivianos el -2 (tasa usada 7,10).
select pg_temp.tasa(4, 6.96);
select pg_temp.dia(4);
select matches(pg_temp.err($$select pg_temp.o('p0', 'crear_obligacion_efectivo', pg_temp.deuda('{"caja":"CJU","importe":100,"tc":7,"tasa_pactada":6.96}'))$$),
  '^P0001: El tipo de cambio registrado del .* es 6.96 y la orden trae 7', 'una deuda no se crea con otra tasa que la del día');
select lives_ok($$select pg_temp.o('p1', 'crear_obligacion_efectivo', pg_temp.deuda('{"caja":"CJU","importe":100,"tasa_pactada":6.96}'))$$, 'sin tc: la toma del día');
select is(pg_temp.tc_op((pg_temp.r('p1') ->> 'operacion_id')::uuid), '6.960000/-', 'la operación lleva la tasa registrada');
select pg_temp.dia(3);
-- Se ensaya y se deshace, para que después todavía se pueda registrar la tasa de ese día.
create function pg_temp.ensayo(p text, q text) returns text language plpgsql as $$
declare v text;
begin execute p; execute q into v; raise exception '%', v; exception when others then return sqlerrm; end $$;
select is(pg_temp.ensayo($$select pg_temp.o('c1', 'cobrar_pagar_obligacion', pg_temp.cobro('p1', '{"caja":"CJU","importe":40}'))$$, $$select pg_temp.asi_d('c1')$$),
  '14 278.40/0.00 @6.96 | 18 0.00/278.40 @6.96', 'otro día sin tasa: cobrar en dólares usa la última registrada antes');
select pg_temp.dia(0);
select pg_temp.tasa(3, 7.20);
select pg_temp.dia(3);
select lives_ok($$select pg_temp.o('c1', 'cobrar_pagar_obligacion', pg_temp.cobro('p1', '{"caja":"CJU","importe":40}'))$$, 'se cobran USD 40 a la tasa de ese día');
select is(pg_temp.asi_d('c1'), '14 288.00/0.00 @7.2 | 18 0.00/278.40 @6.96 | 42 0.00/9.60', 'ganancia de Bs 9,60 contra el valor en libros');
select pg_temp.dia(2);
select lives_ok($$select pg_temp.o('c2', 'cobrar_pagar_obligacion', pg_temp.cobro('p1', '{"caja":"CAJ","importe":426,"tc_real":7.1}'))$$,
  'el resto en bolivianos, un día sin tasa registrada: vale la usada');
select is(pg_temp.asi_d('c2'), '11 426.00/0.00 | 18 0.00/417.60 @6.96 | 42 0.00/8.40', 'ganancia de Bs 8,40');
select is(pg_temp.saldo_d('p1'), '0.00/0.00', 'la deuda queda en cero dólares y cero bolivianos');
select is(pg_temp.cuadre(), '', 'caja = mayor');
select pg_temp.dia(0);
select is(pg_temp.usada(3), true, 'el cobro en dólares usó la tasa de su día');
select is(pg_temp.tasa(2, 7.05) ->> 'corregida', 'false', 'la tasa en libros del cobro en Bs no es la del día: no impide registrar otra');
select is(pg_temp.usada(2), false, 'ni la marca como usada');

-- Deuda en dólares sin efectivo: el asiento va a SU tasa, así que no marca como usada la del día.
select pg_temp.tasa(6, 6.80);
select lives_ok($$select pg_temp.o('s1', 'crear_obligacion_sin_efectivo', pg_temp.deuda(jsonb_build_object('moneda', 'USD', 'importe', 50, 'tasa_pactada', 6.80,
  'fecha', pg_temp.hoy() - 6, 'contrapartida', jsonb_build_object('cuenta', '31'))))$$, 'deuda en dólares sin efectivo, a su tasa');
select is(pg_temp.usada(6), false, 'la deuda con su tasa no usa la del día');
select is(public.guardar_tipo_cambio(pg_temp.hoy() - 6, 7.00, 'BCB', 'Comunicado', 'Se publicó otra', true) ->> 'corregida', 'true', 'y esa fecha todavía se puede corregir');
-- Una deuda anterior al 28-dic (tasa_en_libros = false) se asentó a la tasa de su fecha: esa sí la marca como usada.
reset role;
alter table app.obligacion alter column tasa_en_libros set default false;
set local role authenticated;
select lives_ok($$select pg_temp.o('s0', 'crear_obligacion_sin_efectivo', pg_temp.deuda(jsonb_build_object('moneda', 'USD', 'importe', 30, 'tasa_pactada', 6.70,
  'fecha', pg_temp.hoy() - 8, 'contrapartida', jsonb_build_object('cuenta', '31'))))$$, 'deuda anterior sin efectivo');
reset role;
alter table app.obligacion alter column tasa_en_libros set default true;
set local role authenticated;
select matches(pg_temp.err($$select pg_temp.tasa(8, 7.00)$$), '^P0001: Ya hay operaciones o asientos en dólares del', 'la deuda anterior cuenta: no se registra otra tasa');
select is(pg_temp.tasa(8, 6.70) ->> 'corregida', 'false', 'la que usó sí');
select is(pg_temp.usada(8), true, 'y figura como usada');
-- Rendirla otro día arrastra la tasa en libros (6,80), que no es la de ese día.
-- (Esta deuda no salió de caja: desde el 28-dic no se rinde; aquí se prueba qué tasa lleva la rendición.)
reset role;
create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as 'select true';
set local role authenticated;
select pg_temp.dia(5);
select lives_ok($$select pg_temp.o('rn', 'rendir_condonar_obligacion', pg_temp.cobro('s1',
  '{"clase":"rendicion","lineas":[{"cuenta":"31","importe":20,"comprobante":"Factura 1"}]}'))$$, 'se rinden USD 20 un día sin tasa');
select pg_temp.dia(0);
select is(pg_temp.tasa(5, 6.99) ->> 'corregida', 'false', 'la rendición no impide registrar la tasa de su día');
select is(pg_temp.usada(5), false, 'ni la marca como usada');

-- ============================================================ CTB-12: la glosa del asiento
reset role;
select ok(exists (select 1 from app.asiento where glosa ~ '^Por concepto de traspaso de Caja Bs a Banco Uno.*: Traspaso de prueba, según comprobante TR-[0-9]{4}-[0-9]{6}, respaldo Boleta 5551\.$'),
  'un traspaso dice de dónde a dónde, por qué y con qué boleta');

select * from finish();
rollback;
