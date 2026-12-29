begin;
select plan(188);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nadie@test.local');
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
grant execute on function pg_temp.hint(text) to authenticated;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
grant execute on function pg_temp.err(text), pg_temp.hoy(), pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.admb(), pg_temp.flush() to authenticated;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;
select public.configurar_serie('EG', 'EG', 0);
select public.guardar_concepto('EGRESO', 'Egreso de B', 'egreso', 'EG', null, false, true);
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false),
  ('11', 'Caja Bs', 'deudora', 'activo', true, false),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
  ('22', 'Retenciones por pagar', 'acreedora', 'pasivo', true, false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false),
  ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false),
  ('5', 'Gastos', 'deudora', 'gasto', false, false),
  ('51', 'Gastos generales', 'deudora', 'gasto', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG']) s;
select public.guardar_caja('CAJ', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_centro_costo('F1', 'Fondo uno', '2025-01-01');
select public.guardar_centro_costo('F2', 'Fondo dos', '2025-01-01');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('MATER', 'Material de escritorio', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('LIMP', 'Servicio de limpieza', 'egreso', 'EG', 'F1', false, true);
select public.guardar_concepto('SOLOADM', 'Solo administrador', 'egreso', 'EG', null, false, true, null, '{ADM}');
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla(c, 'salida', null, '2025-01-01',
  '[{"lado":"debe","cuenta":"51","importe":"total","fondo":true},{"lado":"haber","caja":"origen","importe":"total"}]')
from unnest(array['MATER', 'LIMP', 'SOLOADM']) c;

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'maria', public.guardar_persona(null, 'S-002', 'María Gómez', '7654321', 'natural');
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on function pg_temp.v(text) to authenticated;

-- Fondeo de la caja CAJ: 1000 (entrada libre, sin pasar por egresos).
select app.registrar_operacion('{"idempotency_key":"fondeo","sentido":"entrada","caja":"CAJ","lineas":[{"concepto":"LIBRE","importe":1000}]}');

create temp table res (k text primary key, r jsonb);
grant all on res to authenticated;
create function pg_temp.r(p text) returns jsonb language sql as $$ select r from res where k = p $$;
grant execute on function pg_temp.r(text) to authenticated;
-- Registra un egreso con una clave y guarda el resultado bajo ella.
create function pg_temp.eg(p_k text, p_datos jsonb, p_acep boolean default false) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_egreso(p_k, p_datos, p_acep);
  insert into res values (p_k, v) on conflict (k) do update set r = excluded.r;
  return v;
end $$;
grant execute on function pg_temp.eg(text, jsonb, boolean) to authenticated;
create function pg_temp.d(p_caja text, p_conc text, p_imp numeric, p_ben text default 'Tiqueo Ortiz', p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('caja', p_caja, 'concepto', p_conc, 'importe', p_imp, 'beneficiario', p_ben, 'glosa', 'Pago de prueba', 'respaldo', 'Factura 123',
    'fondo', case when p_conc = 'LIMP' then 'F1' end) || p_extra $$; -- la pantalla siempre envía «fondo» (null = sin fondo)
grant execute on function pg_temp.d(text, text, numeric, text, jsonb) to authenticated;
create function pg_temp.saldo(p_caja text) returns numeric language sql security definer as $$
  select app.caja_saldo(org_id, id) from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p_caja $$;
create function pg_temp.ultimo(p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001') returns bigint language sql security definer as $$
  select ultimo from app.serie where org_id = p_org and codigo = 'EG' $$;
create function pg_temp.n_eg() returns int language sql security definer as $$
  select count(*)::int from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and serie = 'EG' and revierte_a is null $$;
create function pg_temp.ult(p text) returns bigint language sql security definer as $$
  select ultimo from app.serie where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
grant execute on function pg_temp.ult(text) to authenticated;
create function pg_temp.nimp(p uuid) returns int language sql security definer as $$ select count(*)::int from app.impresion where operacion_id = p $$;
grant execute on function pg_temp.nimp(uuid) to authenticated;
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum((case when o.caja_id = k.id then (case o.sentido when 'entrada' then o.total else -o.total end) else o.importe_destino end)
                         * (case when o.revierte_a is null then 1 else -1 end)), 0)
     from app.operacion o where o.org_id = k.org_id and (o.caja_id = k.id or o.caja_destino_id = k.id)
       and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(l.debe - l.haber), 0)
     from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where s.ops <> s.mayor $$;
grant execute on function pg_temp.saldo(text), pg_temp.ultimo(uuid), pg_temp.n_eg(), pg_temp.cuadre() to authenticated;

-- ============================================================ registra y numera
set local role authenticated;
select pg_temp.con();
select is(pg_temp.saldo('CAJ'), 1000::numeric, 'la caja arranca con 1000');
select is((pg_temp.eg('e1', pg_temp.d('CAJ', 'MATER', 100, 'Tiqueo Ortiz')) ->> 'numero')::int, 1, 'CON registra el primer egreso: EG 1');
select is(pg_temp.r('e1') ->> 'serie', 'EG', 'serie EG');
select is((pg_temp.r('e1') ->> 'total')::numeric, 100::numeric, 'total del egreso');
select is((pg_temp.r('e1') ->> 'duplicado')::boolean, false, 'no es duplicado');
select is(pg_temp.saldo('CAJ'), 900::numeric, 'la caja baja 100');
select results_eq($$select o.fecha, o.sentido, o.persona_id is null, d.beneficiario, d.glosa, d.respaldo from app.operacion o join app.operacion_detalle d on d.operacion_id = o.id
                     where o.id = (pg_temp.r('e1') ->> 'operacion_id')::uuid$$,
  $$values (pg_temp.hoy(), 'salida'::text, true, 'Tiqueo Ortiz'::text, 'Pago de prueba'::text, 'Factura 123'::text)$$, 'fecha de hoy, salida y detalle guardado');
select is((select count(*)::int from app.asiento where operacion_id = (pg_temp.r('e1') ->> 'operacion_id')::uuid), 1, 'con asiento');
select is((select o.creado_por from app.operacion o where o.id = (pg_temp.r('e1') ->> 'operacion_id')::uuid), 'a0000000-0000-0000-0000-00000000000c'::uuid, 'quién lo registró');
select is((pg_temp.eg('e2', pg_temp.d('CAJ', 'MATER', 50, 'Otro Proveedor')) ->> 'numero')::int, 2, 'el segundo es EG 2: correlativo');
select is(pg_temp.ultimo(), 2::bigint, 'la serie avanzó dos veces');
select is((pg_temp.eg('e3', pg_temp.d('CAJ', 'MATER', 10, null, jsonb_build_object('persona_id', pg_temp.v('juan')))) ->> 'numero')::int, 3, 'con persona registrada como beneficiario');
select is((select persona_id from app.operacion where id = (pg_temp.r('e3') ->> 'operacion_id')::uuid), pg_temp.v('juan'), 'queda la persona en la operación');
select is((select d.beneficiario from app.operacion_detalle d where d.operacion_id = (pg_temp.r('e3') ->> 'operacion_id')::uuid), null, '... y sin texto libre');
select is(pg_temp.saldo('CAJ'), 840::numeric, 'saldo tras tres egresos');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- ============================================================ saldo insuficiente y validaciones
select matches(pg_temp.err($$select pg_temp.eg('s1', pg_temp.d('CAJ', 'MATER', 5000, 'Saldo uno'))$$), '^P0001: saldo insuficiente en la caja CAJ', 'saldo insuficiente');
select is(pg_temp.ultimo(), 3::bigint, '... y no gasta número');
select matches(pg_temp.err($$select pg_temp.eg('s2', pg_temp.d('CAJ', 'MATER', 840.01, 'Saldo dos'))$$), '^P0001: saldo insuficiente', 'un centavo más que el saldo también');
select is(pg_temp.eg('s3', pg_temp.d('CAJ', 'MATER', 840, 'Saldo tres')) ->> 'numero', '4', 'justo el saldo se puede');
select is(pg_temp.saldo('CAJ'), 0::numeric, '... y deja la caja en cero, no en negativo');
reset role;
select pg_temp.adm();
select app.registrar_operacion('{"idempotency_key":"fondeo2","sentido":"entrada","caja":"CAJ","lineas":[{"concepto":"LIBRE","importe":2000}]}');
select app.registrar_operacion('{"idempotency_key":"fondeo-aho","sentido":"entrada","caja":"AHO","lineas":[{"concepto":"LIBRE","importe":100}]}');
set local role authenticated;
select pg_temp.con();

select matches(pg_temp.err($$select pg_temp.eg('b1', jsonb_build_object('caja', 'CAJ', 'concepto', 'MATER', 'importe', 10, 'glosa', 'g', 'respaldo', 'r'))$$),
  '^P0001: indica el beneficiario', 'sin beneficiario: rechazado');
select matches(pg_temp.err(format($$select pg_temp.eg('b2', pg_temp.d('CAJ', 'MATER', 10, 'Alguien', jsonb_build_object('persona_id', %L)))$$, pg_temp.v('juan'))),
  '^P0001: indica el beneficiario', 'persona y texto a la vez: rechazado');
select matches(pg_temp.err($$select pg_temp.eg('b3', pg_temp.d('CAJ', 'MATER', 10, '   '))$$), '^P0001: indica el beneficiario', 'beneficiario en blanco cuenta como ninguno');
select matches(pg_temp.err($$select pg_temp.eg('b4', pg_temp.d('CAJ', 'MATER', 10, 'X', '{"glosa":"  "}'))$$), '^P0001: la glosa es obligatoria', 'glosa en blanco');
select matches(pg_temp.err($$select pg_temp.eg('b5', pg_temp.d('CAJ', 'MATER', 10, 'X') - 'glosa')$$), '^P0001: la glosa es obligatoria', 'sin glosa');
select matches(pg_temp.err($$select pg_temp.eg('b6', pg_temp.d('CAJ', 'MATER', 10, 'X', '{"respaldo":" "}'))$$), '^P0001: el respaldo es obligatorio', 'respaldo en blanco');
select matches(pg_temp.err($$select pg_temp.eg('b7', pg_temp.d('CAJ', 'MATER', 10, 'X') - 'respaldo')$$), '^P0001: el respaldo es obligatorio', 'sin respaldo');
select is(pg_temp.eg('b8', pg_temp.d('CAJ', 'MATER', 1, 'X', '{"respaldo":"sin respaldo"}')) ->> 'duplicado', 'false', '«sin respaldo» escrito a propósito sí vale');
select matches(pg_temp.err($$select pg_temp.eg('b9', pg_temp.d('CAJ', 'MATER', 0))$$), '^P0001: el importe debe ser mayor que cero', 'importe cero');
select matches(pg_temp.err($$select pg_temp.eg('b10', pg_temp.d('CAJ', 'MATER', 1.234))$$), '^P0001: importe admite como máximo 2 decimales', 'tres decimales');
select matches(pg_temp.err($$select pg_temp.eg('b11', pg_temp.d('CAJ', 'MATER', 1) - 'importe')$$), '^P0001: el importe debe ser mayor que cero', 'sin importe');
select matches(pg_temp.err($$select pg_temp.eg('b12', pg_temp.d('CAJ', 'MATER', 1, 'X', '{"fecha":"2025-01-01"}'))$$), '^P0001: clave desconocida fecha', 'la fecha no se elige');
select matches(pg_temp.err($$select pg_temp.eg('   ', pg_temp.d('CAJ', 'MATER', 1))$$), '^P0001: la clave es obligatoria', 'clave en blanco');
select matches(pg_temp.err($$select public.registrar_egreso('b13', '[]')$$), '^P0001: los datos del egreso deben ser un objeto', 'datos que no son objeto');
select matches(pg_temp.err($$select pg_temp.eg('b14', pg_temp.d('CAJ', 'MATER', 1, 'X', '{"persona_id":"no-es-uuid","beneficiario":null}'))$$), '^P0001: persona_id inválido', 'persona_id inválido');
select matches(pg_temp.err(format($$select pg_temp.eg('b15', pg_temp.d('CAJ', 'MATER', 1, null, jsonb_build_object('persona_id', %L)))$$, gen_random_uuid())), '^P0002: persona no encontrada', 'persona inexistente (o de otra org)');
select matches(pg_temp.err($$select pg_temp.eg('c1', pg_temp.d('CAJ', 'LIBRE', 10))$$), '^P0001: el concepto LIBRE no es de egreso', 'concepto que no es egreso');
select matches(pg_temp.err($$select pg_temp.eg('c2', pg_temp.d('CAJ', 'NOEXISTE', 10))$$), '^P0002: concepto NOEXISTE no encontrado', 'concepto inexistente');
select matches(pg_temp.err($$select pg_temp.eg('c3', pg_temp.d('NOEXISTE', 'MATER', 10))$$), '^P0002: caja NOEXISTE no encontrada', 'caja inexistente');
select matches(pg_temp.err($$select pg_temp.eg('c4', pg_temp.d('CAJ', 'SOLOADM', 10))$$), '^42501: tu rol no está habilitado para el concepto SOLOADM', 'CON no puede con un concepto solo de ADM');
select pg_temp.adm();
select is(pg_temp.eg('c5', pg_temp.d('CAJ', 'SOLOADM', 10)) ->> 'duplicado', 'false', 'ADM sí');
select is(pg_temp.r('c5') ->> 'serie', 'EG', '... y es un EG');
select pg_temp.con();
-- Un concepto de egreso con otra serie no gasta números de esa serie.
select pg_temp.adm();
select public.guardar_concepto('EGHR', 'Egreso en serie HR', 'egreso', 'HR', null, false, true);
select pg_temp.con();
create temp table hr0 as select pg_temp.ult('HR') v;
grant select on hr0 to authenticated;
select matches(pg_temp.err($$select pg_temp.eg('c6', pg_temp.d('CAJ', 'EGHR', 10))$$), '^P0001: el concepto EGHR no es de la serie EG', 'concepto de egreso con serie HR: rechazado');
select is(pg_temp.ult('HR'), (select v from hr0), '... y no gasta número de HR');
-- Caracteres de control y de dirección de texto.
select matches(pg_temp.err($$select pg_temp.eg('k1', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || chr(7) || 'x'))$$), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con carácter de control');
select matches(pg_temp.err($$select pg_temp.eg('k2', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || chr(8238) || 'x'))$$), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con carácter bidi (U+202E)');
select matches(pg_temp.err($$select pg_temp.eg('k3', pg_temp.d('CAJ', 'MATER', 10, 'X', jsonb_build_object('glosa', 'g' || chr(7))))$$), '^P0001: la glosa contiene caracteres no permitidos', 'glosa con carácter de control');
select matches(pg_temp.err($$select pg_temp.eg('k4', pg_temp.d('CAJ', 'MATER', 10, 'X', jsonb_build_object('respaldo', 'r' || chr(8207))))$$), '^P0001: el respaldo contiene caracteres no permitidos', 'respaldo con carácter bidi (U+200F)');
-- Invisibles (ancho cero, U+061C, U+2060, U+FEFF): esquivarían el aviso de duplicado.
select matches(pg_temp.err(format($$select pg_temp.eg('k5', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || %L || 'x'))$$, chr(8203))), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con U+200B');
select matches(pg_temp.err(format($$select pg_temp.eg('k6', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || %L || 'x'))$$, chr(65279))), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con U+FEFF');
select matches(pg_temp.err(format($$select pg_temp.eg('k7', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || %L || 'x'))$$, chr(1564))), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con U+061C');
select matches(pg_temp.err(format($$select pg_temp.eg('k8', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || %L || 'x'))$$, chr(8288))), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con U+2060');
select matches(pg_temp.err(format($$select pg_temp.eg('k9', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || %L || 'x'))$$, chr(8205))), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con U+200D');
select matches(pg_temp.err(format($$select pg_temp.eg('k10', pg_temp.d('CAJ', 'MATER', 10, 'Ana' || %L || 'x'))$$, chr(8204))), '^P0001: el beneficiario contiene caracteres no permitidos', 'beneficiario con U+200C');
select matches(pg_temp.err(format($$select pg_temp.eg('k11', pg_temp.d('CAJ', 'MATER', 10, 'X', jsonb_build_object('glosa', 'g' || %L)))$$, chr(8203))), '^P0001: la glosa contiene caracteres no permitidos', 'glosa con U+200B');
select matches(pg_temp.err(format($$select pg_temp.eg('k12', pg_temp.d('CAJ', 'MATER', 10, 'X', jsonb_build_object('respaldo', 'r' || %L)))$$, chr(65279))), '^P0001: el respaldo contiene caracteres no permitidos', 'respaldo con U+FEFF');
select is(pg_temp.n_eg(), 6, 'solo se registraron los egresos buenos (3 + saldo justo + sin respaldo + ADM)');

-- ============================================================ roles
select pg_temp.aux();
select throws_ok($$select public.registrar_egreso('r1', '{"caja":"CAJ","concepto":"MATER","importe":1,"beneficiario":"X","glosa":"g","respaldo":"r"}')$$, '42501', 'rol insuficiente', 'AUX no registra egresos');
select pg_temp.como('c0000000-0000-0000-0000-00000000000e');
select throws_ok($$select public.registrar_egreso('r2', '{}')$$, '42501', null, 'sin membresía: 42501');
select throws_ok($$select * from public.v_egresos$$, '42501', null, 'sin membresía: la vista da 42501');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select public.registrar_egreso('r3', '{}')$$, '42501', null, 'anon no registra');
reset role;
set local role authenticated;
select pg_temp.con();

-- ============================================================ posible duplicado
select pg_temp.eg('p1', pg_temp.d('CAJ', 'LIMP', 30, 'Servicio Tiqueo'));
select is(pg_temp.n_eg(), 7, 'el primero se registra');
select pg_temp.eg('p2', pg_temp.d('CAJ', 'LIMP', 30, '  servicio TIQUEO '));
select is((pg_temp.r('p2') ->> 'duplicado')::boolean, true, 'mismo día, caja, concepto y beneficiario (sin importar mayúsculas ni espacios): avisa');
select is(pg_temp.n_eg(), 7, '... y no registra');
select is(pg_temp.ultimo(), 7::bigint, '... ni gasta número');
select results_eq($$select p ->> 'serie', (p ->> 'numero')::int, (p ->> 'total')::numeric, p ->> 'creado_por_email' from (select pg_temp.r('p2') -> 'previo' p) x$$,
  $$values ('EG'::text, 7, 30::numeric, 'con-a@test.local'::text)$$, 'el aviso trae serie, número, total y quién lo registró (correo de auth.users)');
select is(pg_temp.r('p2') ? 'operacion_id', false, 'el aviso no devuelve operación');
select pg_temp.eg('p3', pg_temp.d('CAJ', 'LIMP', 30, 'Servicio Tiqueo'), true);
select is((pg_temp.r('p3') ->> 'duplicado')::boolean, false, 'con aceptar_duplicado sí registra');
select is((pg_temp.r('p3') ->> 'numero')::int, 8, '... con el número siguiente');
select is((pg_temp.eg('p4', pg_temp.d('CAJ', 'LIMP', 31, 'Servicio Tiqueo'), true) ->> 'duplicado')::boolean, false, 'el importe no entra en la comparación: se acepta otro más');
select is((pg_temp.eg('p5', pg_temp.d('CAJ', 'MATER', 30, 'Servicio Tiqueo')) ->> 'duplicado')::boolean, false, 'otro concepto: no es duplicado');
select matches(pg_temp.err($$select pg_temp.eg('p6', pg_temp.d('AHO', 'LIMP', 30, 'Servicio Tiqueo'))$$), '^P0001: los egresos salen de una caja general o del banco general; la devolución de ahorros tiene su propio registro', 'la caja de ahorro no admite egresos');
select is((pg_temp.eg('p7', pg_temp.d('CAJ', 'LIMP', 30, 'Servicio Tiqueo 2')) ->> 'duplicado')::boolean, false, 'otro beneficiario: no es duplicado');
-- Con persona registrada: se compara por persona.
select pg_temp.eg('q1', pg_temp.d('CAJ', 'LIMP', 5, null, jsonb_build_object('persona_id', pg_temp.v('maria'))));
select is((pg_temp.eg('q2', pg_temp.d('CAJ', 'LIMP', 5, null, jsonb_build_object('persona_id', pg_temp.v('maria')))) ->> 'duplicado')::boolean, true, 'misma persona: avisa');
select is((pg_temp.eg('q3', pg_temp.d('CAJ', 'LIMP', 5, null, jsonb_build_object('persona_id', pg_temp.v('juan')))) ->> 'duplicado')::boolean, false, 'otra persona: no avisa');
select is((pg_temp.eg('q4', pg_temp.d('CAJ', 'LIMP', 5, 'María Gómez')) ->> 'duplicado')::boolean, false, 'el texto «María Gómez» no se compara con la persona registrada');
-- Un egreso anulado no cuenta.
select pg_temp.adm();
reset role;
select app.anular_operacion((pg_temp.r('q1') ->> 'operacion_id')::uuid, pg_temp.hoy(), 'prueba');
set local role authenticated;
select pg_temp.con();
select is((pg_temp.eg('q5', pg_temp.d('CAJ', 'LIMP', 5, null, jsonb_build_object('persona_id', pg_temp.v('maria')))) ->> 'duplicado')::boolean, false, 'el egreso anulado no cuenta como duplicado');

-- ============================================================ idempotencia
select pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 12, 'Idempotente'));
-- El id del primer envío se guarda ANTES del reintento (pg_temp.eg sobrescribe res con cada resultado).
create temp table i1op as select pg_temp.r('i1') ->> 'operacion_id' as id, pg_temp.r('i1') ->> 'numero' as numero;
select is(pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 12, 'Idempotente')) ->> 'operacion_id', (select id from i1op), 'la misma clave con los mismos datos devuelve el mismo egreso');
select is(pg_temp.r('i1') ->> 'numero', (select numero from i1op), '... con el mismo número');
select is((pg_temp.r('i1') ->> 'anulado')::boolean, false, '... y sin marca de anulado');
select is(pg_temp.n_eg(), (select count(*)::int from app.operacion_detalle d join app.operacion o on o.id = d.operacion_id where o.serie = 'EG' and o.revierte_a is null), 'sin duplicar la operación (cada egreso, un detalle)');
select is((select count(*)::int from app.operacion where idempotency_key = 'egreso:i1'), 1, 'una sola operación con esa clave');
select is((select count(*)::int from app.operacion_detalle where operacion_id = (pg_temp.r('i1') ->> 'operacion_id')::uuid), 1, 'y un solo detalle');
select matches(pg_temp.err($$select pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 12, 'Idempotente', '{"glosa":"Otra glosa"}'))$$), '^P0001: la clave i1 ya se usó con otros datos', 'misma clave, otra glosa: rechazado');
select matches(pg_temp.err($$select pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 12, 'Idempotente', '{"respaldo":"Otro"}'))$$), '^P0001: la clave i1 ya se usó con otros datos', 'misma clave, otro respaldo: rechazado');
select matches(pg_temp.err($$select pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 12, 'Otro nombre'))$$), '^P0001: la clave i1 ya se usó con otros datos', 'misma clave, otro beneficiario: rechazado');
select matches(pg_temp.err($$select pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 13, 'Idempotente'))$$), '^P0001: la clave de idempotencia egreso:i1 ya se usó con otros datos', 'misma clave, otro importe: rechazado');
select is((select ultimo from app.serie where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'EG'), (select max(numero) from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and serie = 'EG'), 'los rechazos no gastaron números');
-- Un reintento después de un aviso de duplicado con la misma clave no es el egreso previo.
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 12, 'Idempotente'))$$), '^P0001: la clave i1 ya se usó con otros datos', 'otro usuario con la misma clave: rechazado');
select pg_temp.con();
select is((pg_temp.eg('i1', pg_temp.d('CAJ', 'MATER', 12, 'Idempotente', '{"beneficiario":"  Idempotente  "}')) ->> 'operacion_id'), (select id from i1op), 'espacios sobrantes no cambian los datos');
-- Reintento de un egreso ya anulado: devuelve el mismo egreso, marcado como anulado.
select is((pg_temp.eg('q1', pg_temp.d('CAJ', 'LIMP', 5, null, jsonb_build_object('persona_id', pg_temp.v('maria')))) ->> 'anulado')::boolean, true, 'el reintento de un egreso anulado vuelve marcado como anulado');
-- Espacios internos del beneficiario libre: se colapsan al guardar y al comparar.
select pg_temp.eg('n1', pg_temp.d('CAJ', 'MATER', 2, 'Doble    espacio  Ortiz'));
select is((select d.beneficiario from app.operacion_detalle d where d.operacion_id = (pg_temp.r('n1') ->> 'operacion_id')::uuid), 'Doble espacio Ortiz', 'los espacios internos se colapsan al guardar');
select is((pg_temp.eg('n2', pg_temp.d('CAJ', 'MATER', 2, 'doble espacio   ORTIZ')) ->> 'duplicado')::boolean, true, 'con espacios dobles y otras mayúsculas: sigue siendo duplicado');
select is((pg_temp.eg('n3', pg_temp.d('CAJ', 'MATER', 2, 'Nota', '{"glosa":"línea uno\nlínea dos"}')) ->> 'duplicado')::boolean, false, 'la glosa admite saltos de línea');

-- ============================================================ el importe es lo que sale de la caja (sin retenciones)
create temp table s0 as select pg_temp.saldo('CAJ') v;
grant select on s0 to authenticated;
select pg_temp.eg('t1', pg_temp.d('CAJ', 'MATER', 200, 'Contratista'));
select is((pg_temp.r('t1') ->> 'total')::numeric, 200::numeric, 'el total del egreso es el importe');
select is(pg_temp.saldo('CAJ'), (select v from s0) - 200, 'la caja baja el importe');
select results_eq($$select sum(l.debe), sum(l.haber) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.operacion_id = (pg_temp.r('t1') ->> 'operacion_id')::uuid$$,
  $$values (200::numeric, 200::numeric)$$, 'el asiento cuadra: debe 200 = haber 200');
select is(pg_temp.cuadre(), '', 'caja = mayor');
select matches(pg_temp.err($$select pg_temp.eg('t2', pg_temp.d('CAJ', 'MATER', 100, 'Contratista 2', '{"retenciones":[{"cuenta":"22","importe":10,"respaldo":"x"}]}'))$$), '^P0001: clave desconocida retenciones', 'el sindicato no hace retenciones: la clave se rechaza');
select is((select count(*)::int from app.operacion_retencion), 0, '... y no queda ninguna retención');

-- ============================================================ importe mínimo: el monto en letras empieza en 0,10
select matches(pg_temp.err($$select pg_temp.eg('m1', pg_temp.d('CAJ', 'MATER', 0.05, 'Mínimo uno'))$$), '^P0001: el importe mínimo es 0,10', '0,05: no se registra (no se podría imprimir)');
select matches(pg_temp.err($$select pg_temp.eg('m2', pg_temp.d('CAJ', 'MATER', 0.09, 'Mínimo dos'))$$), '^P0001: el importe mínimo es 0,10', '0,09 tampoco');
select is((select (r ->> 'duplicado')::boolean from (select pg_temp.eg('m3', pg_temp.d('CAJ', 'MATER', 0.10, 'Mínimo tres')) r) x), false, '0,10 sí se registra');
select lives_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, pg_temp.r('m3') ->> 'operacion_id'), '... y se imprime');

-- ============================================================ fondo
select pg_temp.eg('f1', pg_temp.d('CAJ', 'LIMP', 3, 'Fondo del concepto'));
select pg_temp.eg('f3', pg_temp.d('CAJ', 'MATER', 3, 'Sin fondo'));
select is((select v.fondo from public.v_egresos v where v.operacion_id = (pg_temp.r('f1') ->> 'operacion_id')::uuid), 'F1', 'el fondo del concepto, enviado por la pantalla');
select matches(pg_temp.err($$select pg_temp.eg('f2', pg_temp.d('CAJ', 'LIMP', 3, 'Otro fondo', '{"fondo":"F2"}'))$$), '^P0001: el fondo del concepto LIMP cambió', 'otro fondo que el del concepto: se rechaza');
select is((select v.fondo from public.v_egresos v where v.operacion_id = (pg_temp.r('f3') ->> 'operacion_id')::uuid), null, 'concepto sin fondo y sin elegir: sin fondo');
select matches(pg_temp.err($$select pg_temp.eg('f4', pg_temp.d('CAJ', 'MATER', 3, 'Con fondo', '{"fondo":"F2"}'))$$), '^P0001: el fondo del concepto MATER cambió', 'un concepto sin fondo no admite que se le ponga uno');
-- El concepto cambia de fondo entre el envío y su reintento: se devuelve el egreso ya registrado.
select public.guardar_distribucion('{LIMP}', 'F2', null, pg_temp.hoy());
select is(pg_temp.eg('f1', pg_temp.d('CAJ', 'LIMP', 3, 'Fondo del concepto')) ->> 'numero', pg_temp.r('f1') ->> 'numero', 'reintento tras cambiar el fondo del concepto: el mismo egreso');
select matches(pg_temp.err($$select pg_temp.eg('f1', pg_temp.d('CAJ', 'LIMP', 3, 'Fondo del concepto', '{"fondo":"F2"}'))$$), 'ya se usó con otros datos', '... con otro fondo ya no es el mismo envío');
select public.guardar_distribucion('{LIMP}', 'F1', null, pg_temp.hoy());
-- Concepto con fondo: la pantalla que no lo conocía envía null; se rechaza para recargar, no se registra con un fondo que nadie vio.
select matches(pg_temp.err($$select pg_temp.eg('f5', pg_temp.d('CAJ', 'LIMP', 3, 'Fondo nulo', '{"fondo":null}'))$$), '^P0001: el fondo del concepto LIMP cambió: recarga los datos', 'fondo null con un concepto que tiene fondo: se rechaza');
select pg_temp.eg('f6', pg_temp.d('CAJ', 'LIMP', 3, 'Sin clave fondo') - 'fondo');
select is((select v.fondo from public.v_egresos v where v.operacion_id = (pg_temp.r('f6') ->> 'operacion_id')::uuid), 'F1', 'sin la clave fondo: el del concepto');
select is((select count(*)::int from res where k in ('f2', 'f4', 'f5')), 0, '... y no registra nada');
select lives_ok($$select pg_temp.eg('f7', pg_temp.d('CAJ', 'MATER', 3, 'Sin clave fondo') - 'fondo')$$, 'un concepto sin fondo acepta que falte la clave (clientes anteriores)');
select throws_ok($$select public.registrar_egreso('f8', '{"caja":"CAJ","concepto":"LIMP","importe":3,"beneficiario":"X","glosa":"g","respaldo":"r","fondo":null}')$$, 'P0001', null, 'el rechazo es P0001');
select is((select (e.detail) from (select pg_temp.hint($$select public.registrar_egreso('f9', '{"caja":"CAJ","concepto":"LIMP","importe":3,"beneficiario":"X","glosa":"g","respaldo":"r","fondo":null}')$$) as detail) e), 'recargar', '... con la pista «recargar» para que la pantalla relea los catálogos');

-- ============================================================ duplicado: sin tildes, NFC, mayúsculas
select pg_temp.eg('zn1', pg_temp.d('CAJ', 'MATER', 4, 'José Muñoz'));
select is((pg_temp.eg('zn2', pg_temp.d('CAJ', 'MATER', 4, 'JOSE MUNOZ')) ->> 'duplicado')::boolean, true, 'sin tildes ni mayúsculas es el mismo beneficiario');
select is((pg_temp.eg('zn3', pg_temp.d('CAJ', 'MATER', 4, 'Jose' || chr(769) || ' Mun' || chr(771) || 'oz')) ->> 'duplicado')::boolean, true, 'descompuesto (NFD) también');
select is((pg_temp.eg('zn4', pg_temp.d('CAJ', 'MATER', 4, 'Jose  Munoz  ')) ->> 'duplicado')::boolean, true, 'con espacios de más también');
select is((pg_temp.eg('zn5', pg_temp.d('CAJ', 'MATER', 4, 'José Muñoz Pérez')) ->> 'duplicado')::boolean, false, 'otro nombre no es duplicado');
select is((select beneficiario from public.v_egresos where operacion_id = (pg_temp.r('zn1') ->> 'operacion_id')::uuid), 'José Muñoz', 'se guarda tal cual lo escribió (en NFC)');
select pg_temp.eg('zn6', pg_temp.d('CAJ', 'MATER', 4, 'Mun' || chr(771) || 'oz Ana'));
select is((select beneficiario from public.v_egresos where operacion_id = (pg_temp.r('zn6') ->> 'operacion_id')::uuid), 'Muñoz Ana', 'un nombre descompuesto se guarda compuesto (NFC)');

-- ============================================================ invisibles que rellenan o parten palabras
select matches(pg_temp.err(format($$select pg_temp.eg('zi1', pg_temp.d('CAJ', 'MATER', 4, %L))$$, 'Ana' || chr(173) || 'Paz')), '^P0001: el beneficiario contiene caracteres no permitidos', 'U+00AD en el beneficiario');
select matches(pg_temp.err(format($$select pg_temp.eg('zi2', pg_temp.d('CAJ', 'MATER', 4, %L))$$, 'Ana' || chr(4447) || 'Paz')), '^P0001: el beneficiario contiene', 'U+115F');
select matches(pg_temp.err(format($$select pg_temp.eg('zi3', pg_temp.d('CAJ', 'MATER', 4, %L))$$, 'Ana' || chr(4448) || 'Paz')), '^P0001: el beneficiario contiene', 'U+1160');
select matches(pg_temp.err(format($$select pg_temp.eg('zi4', pg_temp.d('CAJ', 'MATER', 4, %L))$$, 'Ana' || chr(12644) || 'Paz')), '^P0001: el beneficiario contiene', 'U+3164');
select matches(pg_temp.err(format($$select pg_temp.eg('zi5', pg_temp.d('CAJ', 'MATER', 4, %L))$$, 'Ana' || chr(65440) || 'Paz')), '^P0001: el beneficiario contiene', 'U+FFA0');
select matches(pg_temp.err(format($$select pg_temp.eg('zi6', pg_temp.d('CAJ', 'MATER', 4, 'Ana', jsonb_build_object('glosa', %L)))$$, 'x' || chr(12644))), '^P0001: la glosa contiene', 'U+3164 en la glosa');
select matches(pg_temp.err(format($$select pg_temp.eg('zi7', pg_temp.d('CAJ', 'MATER', 4, 'Ana', jsonb_build_object('respaldo', %L)))$$, 'x' || chr(173))), '^P0001: el respaldo contiene', 'U+00AD en el respaldo');

-- ============================================================ periodo cerrado
reset role;
update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.eg('pc1', pg_temp.d('CAJ', 'MATER', 4, 'Periodo cerrado'))$$), '^P0001: el periodo de la fecha .* está cerrado', 'con el periodo cerrado no se registra');
select is((select count(*)::int from res where k = 'pc1'), 0, '... y no deja nada');
reset role;
update app.periodo set estado = 'abierto' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
set local role authenticated;
select pg_temp.con();

-- ============================================================ egreso_por_clave
select is((public.egreso_por_clave('t1') ->> 'numero')::bigint, (pg_temp.r('t1') ->> 'numero')::bigint, 'CON encuentra su egreso por la clave');
select is(public.egreso_por_clave('t1') ->> 'total', '200.00', '... con su total');
select is(public.egreso_por_clave('t1') ->> 'fecha', pg_temp.hoy()::text, '... su fecha');
select is((public.egreso_por_clave('t1') ->> 'anulado')::boolean, false, '... y no anulado');
select is((public.egreso_por_clave('q1') ->> 'anulado')::boolean, true, 'un egreso anulado sale marcado');
select is(public.egreso_por_clave('no-existe'), null, 'una clave inexistente da null');
select throws_ok($$select public.egreso_por_clave('  ')$$, 'P0001', 'la clave es obligatoria (texto de hasta 80 caracteres)', 'clave vacía');
select pg_temp.adm();
select is(public.egreso_por_clave('t1'), null, 'ADM no ve la clave de otro usuario (CON)');
select pg_temp.eg('adm1', pg_temp.d('CAJ', 'MATER', 4, 'Del administrador'));
select is((public.egreso_por_clave('adm1') ->> 'serie'), 'EG', 'ADM encuentra la suya');
select pg_temp.con();
select is(public.egreso_por_clave('adm1'), null, 'CON no ve la clave de ADM');
select pg_temp.aux();
select throws_ok($$select public.egreso_por_clave('t1')$$, '42501', null, 'AUX no consulta');
select pg_temp.admb();
select is(public.egreso_por_clave('t1'), null, 'otra org no ve nada (ni con la misma clave)');
select pg_temp.con();

-- ============================================================ vista v_egresos
select results_eq($$select dia, serie, numero::int, caja, beneficiario, concepto, total, glosa, respaldo, anulado from public.v_egresos where numero = 1$$,
  $$values (pg_temp.hoy(), 'EG'::text, 1, 'CAJ'::text, 'Tiqueo Ortiz'::text, 'Material de escritorio'::text, 100::numeric, 'Pago de prueba'::text, 'Factura 123'::text, false)$$,
  'la vista muestra el egreso con su detalle');
select is((select beneficiario from public.v_egresos where numero = 3), 'Juan Pérez', 'con persona registrada, la vista muestra su nombre');
select is((select anulado from public.v_egresos where operacion_id = (pg_temp.r('q1') ->> 'operacion_id')::uuid), true, 'el anulado sale marcado');
select is((select count(*)::int from public.v_egresos), pg_temp.n_eg(), 'una fila por egreso (las anulaciones no salen)');
select pg_temp.aux();
select is((select count(*)::int from public.v_egresos), 0, 'AUX no ve egresos');
select is((select count(*)::int from app.operacion_detalle), 0, '... ni el detalle');
select pg_temp.admb();
select is((select count(*)::int from public.v_egresos), 0, 'otra org no ve nada');
select is((select count(*)::int from app.operacion_detalle), 0, '... ni el detalle');
select matches(pg_temp.err($$select pg_temp.eg('o1', pg_temp.d('CAJ', 'MATER', 10))$$), '^P0002: caja CAJ no encontrada', 'otra org no usa la caja de A');
select matches(pg_temp.err($$select pg_temp.eg('o2', pg_temp.d('CAJ', 'MATER', 10))$$), '^P0002', 'ni su concepto');
select pg_temp.con();

-- ============================================================ impresión de EG
create temp table pr as select public.imprimir_recibos(array[(pg_temp.r('t1') ->> 'operacion_id')::uuid]) r;
grant select on pr to authenticated;
select results_eq($$select r -> 0 ->> 'serie', r -> 0 ->> 'numero_texto', (r -> 0 ->> 'copia')::boolean, (r -> 0 ->> 'anulado')::boolean from pr$$,
  $$values ('EG'::text, lpad((pg_temp.r('t1') ->> 'numero'), 6, '0'), false, false)$$, 'CON imprime el EG: original, no anulado');
select results_eq($$select r -> 0 ->> 'beneficiario', r -> 0 ->> 'glosa', r -> 0 ->> 'respaldo', r -> 0 ->> 'caja_codigo', r -> 0 ->> 'concepto_nombre' from pr$$,
  $$values ('Contratista'::text, 'Pago de prueba'::text, 'Factura 123'::text, 'CAJ'::text, 'Material de escritorio'::text)$$, 'trae beneficiario, glosa, respaldo, caja y concepto');
select is((select (r -> 0 ->> 'total')::numeric from pr), 200::numeric, 'el importe del comprobante');
select is((select r -> 0 ? 'retenciones' or r -> 0 ? 'bruto' from pr), false, 'el comprobante ya no trae retenciones ni bruto');
create temp table pr2 as select public.imprimir_recibos(array[(pg_temp.r('t1') ->> 'operacion_id')::uuid]) r;
grant select on pr2 to authenticated;
select is((select (r -> 0 ->> 'copia')::boolean from pr2), true, 'la segunda impresión es COPIA');
select is(pg_temp.nimp((pg_temp.r('t1') ->> 'operacion_id')::uuid), 2, 'ambas quedan registradas');
select is((select r -> 0 ->> 'fondo_codigo' from (select public.imprimir_recibos(array[(pg_temp.r('f1') ->> 'operacion_id')::uuid]) r) x), 'F1', 'el fondo sale en el comprobante');
select is((select r -> 0 ->> 'beneficiario' from (select public.imprimir_recibos(array[(pg_temp.r('e3') ->> 'operacion_id')::uuid]) r) x), 'Juan Pérez', 'con persona registrada, imprime su nombre');
select pg_temp.aux();
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, pg_temp.r('t1') ->> 'operacion_id'), '42501', 'tu rol no imprime comprobantes de egreso', 'AUX no imprime EG');
select is(pg_temp.nimp((pg_temp.r('t1') ->> 'operacion_id')::uuid), 2, '... y no deja rastro');
select pg_temp.adm();
select is(jsonb_array_length(public.imprimir_recibos(array[(pg_temp.r('t1') ->> 'operacion_id')::uuid])), 1, 'ADM también imprime');
select is((select (public.imprimir_recibos(array[(pg_temp.r('q1') ->> 'operacion_id')::uuid])) -> 0 ->> 'anulado')::boolean, true, 'un EG anulado se reimprime marcado como anulado');
-- Montos fuera del rango del monto en letras.
reset role;
select pg_temp.adm();
select app.registrar_operacion('{"idempotency_key":"fondeo3","sentido":"entrada","caja":"CAJ","lineas":[{"concepto":"LIBRE","importe":3000000}]}');
create temp table grande as select pg_temp.eg('g1', pg_temp.d('CAJ', 'MATER', 1000000, 'Monto grande')) r;
create temp table chico as select app.registrar_operacion(jsonb_build_object('idempotency_key', 'chico1', 'sentido', 'salida', 'caja', 'CAJ',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'MATER', 'importe', 0.05))), false) as id; -- por SQL directo: la RPC ya no lo admite
grant select on grande, chico to authenticated;
set local role authenticated;
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select r ->> 'operacion_id' from grande)), 'P0001',
  'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)', 'EG de un millón: no se imprime');
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select id from chico)), 'P0001',
  'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)', 'EG de 0,05 (por SQL directo): no se imprime');
select is(pg_temp.nimp((select (r ->> 'operacion_id')::uuid from grande)) + pg_temp.nimp((select id from chico)), 0, '... y no quedan impresos');
-- EG sin detalle (SQL directo) y EG con dos líneas.
reset role;
select pg_temp.adm();
create temp table sin as select app.registrar_operacion(jsonb_build_object('idempotency_key', 'sin1', 'sentido', 'salida', 'caja', 'CAJ',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'MATER', 'importe', 5))), false) as id;
create temp table dos as select app.registrar_operacion(jsonb_build_object('idempotency_key', 'dos1', 'sentido', 'salida', 'caja', 'CAJ',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'MATER', 'importe', 5), jsonb_build_object('concepto', 'MATER', 'importe', 6))), false) as id;
grant select on sin, dos to authenticated;
set local role authenticated;
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select id from sin)), 'P0001', 'este egreso no tiene detalle: no se puede imprimir', 'EG sin detalle: no se imprime');
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, (select id from dos)), 'P0001', 'este recibo no tiene el formato de una sola línea', 'EG de dos líneas: no se imprime');
select pg_temp.admb();
select throws_ok(format($$select public.imprimir_recibos(array[%L::uuid])$$, pg_temp.r('t1') ->> 'operacion_id'), 'P0002', 'recibo no encontrado', 'otra org no imprime los EG de A');

-- ============================================================ detalle inmutable, auditado y sin escritura directa
select pg_temp.adm();
select throws_ok(format($$insert into app.operacion_detalle (org_id, operacion_id, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', %L, 'x')$$, (select id from sin)), '42501', null, 'authenticated no inserta en el detalle');
reset role;
select throws_ok($$update app.operacion_detalle set glosa = 'cambiada'$$, 'P0001', 'el libro contable es inmutable: se corrige con un asiento de reversión', 'el detalle no se actualiza');
select throws_ok($$delete from app.operacion_detalle$$, 'P0001', 'el libro contable es inmutable: se corrige con un asiento de reversión', 'ni se borra');
select throws_ok($$truncate app.operacion_detalle$$, '42501', null, 'ni se vacía');
select throws_ok(format($$insert into app.operacion_detalle (org_id, operacion_id, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', %L, '   ')$$, (select id from sin)), '23514', null, 'glosa en blanco: check');
select throws_ok(format($$insert into app.operacion_detalle (org_id, operacion_id, glosa, beneficiario) values ('aaaaaaaa-0000-0000-0000-000000000001', %L, 'x', ' ')$$, (select id from sin)), '23514', null, 'beneficiario en blanco: check');
select throws_ok(format($$insert into app.operacion_detalle (org_id, operacion_id, glosa, beneficiario) values ('aaaaaaaa-0000-0000-0000-000000000001', %L, 'x', 'Ana' || chr(8238))$$, (select id from sin)), '23514', null, 'beneficiario con bidi: check');
select throws_ok(format($$insert into app.operacion_detalle (org_id, operacion_id, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', %L, 'x' || chr(7))$$, (select id from sin)), '23514', null, 'glosa con carácter de control: check');
select throws_ok(format($$insert into app.operacion_detalle (org_id, operacion_id, glosa, respaldo) values ('aaaaaaaa-0000-0000-0000-000000000001', %L, 'x', 'r' || chr(8294))$$, (select id from sin)), '23514', null, 'respaldo con bidi: check');
select ok((select count(*) = 3 from pg_trigger where tgrelid = 'app.operacion_detalle'::regclass and tgname in ('auditar_ins_del', 'auditar_upd', 'auditar_no_truncar') and tgenabled = 'A'), 'auditada con triggers ENABLE ALWAYS');
select ok((select count(*) = 3 from pg_trigger where tgrelid = 'app.operacion_detalle'::regclass and tgname in ('operacion_detalle_validar', 'inmutable', 'inmutable_truncar')), 'validación de transacción e inmutabilidad');
select lives_ok($$select pg_temp.flush()$$, 'las verificaciones diferidas de todas las operaciones pasan');

-- ============================================================ CTB-12: la glosa del asiento
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id join app.operacion_detalle d on d.operacion_id = o.id
  where o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and o.serie = 'EG' and o.revierte_a is null
    and not (a.glosa like 'Por concepto de %' || regexp_replace(d.glosa, '\s+', ' ', 'g') || ', %' and a.glosa like '%, según comprobante ' || app.comprobante(o.serie, o.numero, o.fecha) || replace(', respaldo ' || btrim(d.respaldo, ' .'), ', respaldo sin respaldo', ', sin respaldo') || '.')), 0,
  'todo egreso lleva en su asiento lo que escribió la contadora, su comprobante y su respaldo');
select ok((select count(*) from app.asiento where glosa like '%: Pago de prueba, según comprobante EG-%, respaldo Factura 123.') > 0, '... y hay egresos que lo prueban');
select ok((select count(*) from app.asiento where glosa like '%, según comprobante EG-%, sin respaldo.') > 0, '«sin respaldo» no se dice dos veces');
select pg_temp.con();
select is((select public.asiento_ficha(a.id) ->> 'respaldo' from app.asiento a where a.glosa like '%: Pago de prueba, según comprobante EG-%, respaldo Factura 123.' limit 1), 'Factura 123', 'la ficha del asiento dice el respaldo');

select * from finish();
rollback;
