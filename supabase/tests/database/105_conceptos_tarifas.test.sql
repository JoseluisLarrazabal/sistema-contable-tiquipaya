begin;
select plan(131);

-- CFG-01b: conceptos, tarifas y reglas desde la pantalla. Fecha fija (app.hoy = 2027-06-16): no depende del día en que corre.

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.conb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
-- Las líneas de la versión viva de una regla, como texto comparable: lado cuenta/caja importe persona fondo [reparto].
create function pg_temp.lineas(p_concepto text, p_desde date default null) returns text language sql as $$
  select string_agg(l.lado || ' ' || coalesce(l.cuenta_codigo, l.caja_ref) || ' ' || l.importe || ' p=' || l.con_persona || ' f=' || l.con_fondo
         || coalesce(' ' || (select string_agg(c.codigo || '=' || f.importe, ',' order by c.codigo) from app.regla_linea_fondo f
                              join app.centro_costo c on c.id = f.centro_costo_id where f.regla_linea_id = l.id), ''), ' | ' order by l.n)
  from app.regla_contable r join app.concepto k on k.id = r.concepto_id join app.regla_linea l on l.regla_id = r.id
  where k.codigo = p_concepto and r.reemplazada_en is null
    and r.vigente_desde = coalesce(p_desde, (select max(q.vigente_desde) from app.regla_contable q where q.concepto_id = k.id and q.reemplazada_en is null)) $$;
create function pg_temp.versiones(p_concepto text) returns int language sql as $$
  select count(*)::int from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = p_concepto and r.reemplazada_en is null $$;
create function pg_temp.tarifas(p_concepto text) returns text language sql as $$
  select coalesce(string_agg(t.vigente_desde || '=' || t.precio, ' ' order by t.vigente_desde), '-')
  from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.codigo = p_concepto $$;

select pg_temp.adm();
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB', v.activa
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, true),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false, true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, true),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, true),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false, true),
  ('42', 'Ingreso otros', 'acreedora', 'ingreso', true, false, true),
  ('43', 'Ingreso desactivado', 'acreedora', 'ingreso', true, false, false),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, true),
  ('51', 'Gasto', 'deudora', 'gasto', true, false, true)) v (codigo, nombre, nat, clase, imp, aux, activa)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, '44', 'Ingreso en dólares', 'acreedora', 'ingreso', true, false, 'USD', true
from app.plan_cuentas p where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.codigo = 'v0';

select public.guardar_centro_costo(c, n, '2025-01-01')
from (values ('F1', 'Fondo 1'), ('F2', 'Fondo 2'), ('F3', 'Fondo 3'), ('F4', 'Fondo 4'), ('F5', 'Fondo 5')) f (c, n);
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG', 'AH', 'CB']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');

grant execute on function pg_temp.err(text), pg_temp.lineas(text, date), pg_temp.versiones(text), pg_temp.tarifas(text),
  pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.conb() to authenticated;

-- ============================================================ estructura
select has_column('app', 'concepto', 'precio_estable', 'concepto.precio_estable');
select col_default_is('app', 'concepto', 'precio_estable', 'false', 'por defecto, no es estable');
select has_function('public', 'guardar_tarifa', array['text', 'date', 'numeric', 'boolean', 'jsonb'], 'guardar_tarifa con confirmación y reparto');
select hasnt_function('public', 'guardar_tarifa', array['text', 'date', 'numeric'], 'sin la sobrecarga de tres parámetros');
select has_function('public', 'guardar_concepto', array['text', 'text', 'text', 'text', 'text', 'boolean', 'boolean', 'boolean', 'text[]', 'boolean', 'boolean'], 'guardar_concepto con precio estable');
select hasnt_function('public', 'guardar_concepto', array['text', 'text', 'text', 'text', 'text', 'boolean', 'boolean', 'boolean', 'text[]'], 'sin la sobrecarga anterior de guardar_concepto');
select has_function('public', 'guardar_regla_simple', array['text', 'text', 'boolean', 'boolean', 'jsonb', 'date', 'boolean'], 'guardar_regla_simple');
select ok(not has_function_privilege('anon', 'public.guardar_regla_simple(text, text, boolean, boolean, jsonb, date, boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.guardar_regla_simple(text, text, boolean, boolean, jsonb, date, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.guardar_tarifa(text, date, numeric, boolean, jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean)', 'execute'),
  'las tres funciones: solo authenticated');
select is((select count(*)::int from information_schema.columns where table_schema = 'public' and table_name = 'v_conceptos' and column_name = 'precio_estable'), 1,
  'v_conceptos expone precio_estable');

-- ============================================================ guardar_concepto: precio estable
select pg_temp.con();
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('EST', 'Con precio estable', 'ingreso_libre', 'HR', null, false, true, false, null, true);
select public.guardar_concepto('NOEST', 'Sin precio estable', 'ingreso_libre', 'HR', null, false, true, false);
select is((select precio_estable from app.concepto where codigo = 'HOJA'), false, 'al crear sin indicarlo, no es estable');
select is((select precio_estable from app.concepto where codigo = 'EST'), true, 'al crear con true, es estable');
select public.guardar_concepto('EST', 'Con precio estable (editado)', 'ingreso_libre', 'HR', null, false, true, null, null, null);
select is((select precio_estable from app.concepto where codigo = 'EST'), true, 'editar con null conserva lo que tenía');
select is((select importe_libre from app.concepto where codigo = 'EST'), false, 'y los demás null también conservan');
select public.guardar_concepto('EST', 'Con precio estable', 'ingreso_libre', 'HR', null, false, true, null, null, false);
select is((select precio_estable from app.concepto where codigo = 'EST'), false, 'editar con false lo quita');
select public.guardar_concepto('EST', 'Con precio estable', 'ingreso_libre', 'HR', null, false, true, null, null, true);
select is((select precio_estable from public.v_conceptos where codigo = 'EST'), true, 'v_conceptos lo muestra');
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_concepto('X1', 'x', 'ingreso_libre', 'HR', null, false, true, true, null, true)$$), '^42501', 'AUX no guarda conceptos');
select pg_temp.adm();
select lives_ok($$select public.guardar_concepto('ADMOK', 'ADM guarda conceptos', 'ingreso_libre', 'HR', null, false, true, true)$$, 'ADM sí guarda conceptos (con la firma corta)');

-- ============================================================ guardar_tarifa: solo CON
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_tarifa('NOEST', '2025-01-01', 10)$$), '^42501: ', 'ADM no guarda tarifas');
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_tarifa('NOEST', '2025-01-01', 10)$$), '^42501: ', 'AUX tampoco');
select pg_temp.conb();
select matches(pg_temp.err($$select public.guardar_tarifa('NOEST', '2025-01-01', 10)$$), '^P0002: concepto NOEST', 'CON de otra org no ve el concepto');
select pg_temp.con();
select is(pg_temp.tarifas('NOEST'), '-', 'ninguno dejó una tarifa');
select lives_ok($$select public.guardar_tarifa('NOEST', '2025-01-01', 10)$$, 'CON guarda la tarifa');
select pg_temp.adm();
select is((select precio_vigente from public.v_conceptos where codigo = 'NOEST'), 10.00::numeric, 'ADM la ve en v_conceptos');
select is((select count(*)::int from public.v_tarifas where concepto = 'NOEST'), 1, 'y en v_tarifas');

-- ============================================================ precio estable: confirmación
select pg_temp.con();
select lives_ok($$select public.guardar_tarifa('EST', '2025-01-01', 50)$$, 'el primer precio de un concepto estable no pide confirmación');
select matches(pg_temp.err($$select public.guardar_tarifa('EST', '2026-01-01', 55)$$), '^P0001: el concepto EST es de precio estable: confirma', 'cambiarlo sin confirmar se rechaza');
select matches(pg_temp.err($$select public.guardar_tarifa('EST', '2026-01-01', 55, false)$$), '^P0001: el concepto EST es de precio estable', 'con p_confirmar = false también');
select matches(pg_temp.err($$select public.guardar_tarifa('EST', '2026-01-01', 55, null)$$), '^P0001: el concepto EST es de precio estable', 'y con null');
select is(pg_temp.tarifas('EST'), '2025-01-01=50.00', 'el rechazo no dejó nada');
select lives_ok($$select public.guardar_tarifa('EST', '2026-01-01', 55, true)$$, 'confirmado, se guarda');
select is(pg_temp.tarifas('EST'), '2025-01-01=50.00 2026-01-01=55.00', 'las dos versiones');
select lives_ok($$select public.guardar_tarifa('NOEST', '2026-01-01', 12)$$, 'un concepto que no es estable cambia de precio sin confirmar');
select matches(pg_temp.err($$select public.guardar_tarifa('EST', '2026-01-01', 55, true, '[{"fondo":"F1","importe":55}]')$$), '^P0001: el concepto EST no reparte por fondo',
  'un reparto sin regla que reparta se rechaza');
select is(pg_temp.tarifas('EST'), '2025-01-01=50.00 2026-01-01=55.00', 'y no toca el precio');

-- ============================================================ guardar_tarifa con reparto: atómico
-- HOJA: precio 90 desde 2025 y una regla que reparte entre cinco fondos (18 cada uno).
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.adm();
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","persona":false,"fondos":[{"fondo":"F1","importe":18},{"fondo":"F2","importe":18},{"fondo":"F3","importe":18},{"fondo":"F4","importe":18},{"fondo":"F5","importe":18}]}]');
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2026-01-01', 100)$$), '^P0001: la regla de HOJA reparte por fondo', 'sin reparto, la tarifa nueva se rechaza');
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2026-01-01', 100, false, null)$$), '^P0001: la regla de HOJA reparte por fondo', 'con p_fondos null también');
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2026-01-01', 100, false, '{"fondo":"F1"}')$$), '^P0001: la regla de HOJA reparte por fondo', 'un reparto que no es lista');
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2026-01-01', 100, false, '[{"fondo":"F1","importe":"100"}]')$$), '^P0001: la regla de HOJA reparte por fondo', 'importes que no son números');
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2026-01-01', 100, false,
  '[{"fondo":"F1","importe":20},{"fondo":"F2","importe":20},{"fondo":"F3","importe":20},{"fondo":"F4","importe":20},{"fondo":"F5","importe":19}]')$$),
  '^P0001: el reparto suma Bs 99.00 y el precio es Bs 100.00: falta Bs 1.00', 'un reparto que no suma dice cuánto falta');
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2026-01-01', 100, false,
  '[{"fondo":"F1","importe":20},{"fondo":"F2","importe":20},{"fondo":"F3","importe":20},{"fondo":"F4","importe":20},{"fondo":"F5","importe":20.50}]')$$),
  '^P0001: el reparto suma Bs 100.50 y el precio es Bs 100.00: sobra Bs 0.50', 'y cuánto sobra');
-- La suma cuadra pero un fondo no existe: falla dentro de guardar_regla, después de escribir la tarifa. Todo se deshace.
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2026-01-01', 100, false,
  '[{"fondo":"F1","importe":20},{"fondo":"F2","importe":20},{"fondo":"F3","importe":20},{"fondo":"F4","importe":20},{"fondo":"NOEXISTE","importe":20}]')$$),
  '^P0002: línea 2: fondo NOEXISTE no encontrado', 'un fondo inexistente se rechaza');
select is(pg_temp.tarifas('HOJA'), '2025-01-01=90.00', 'los rechazos no dejaron tarifa');
select is(pg_temp.versiones('HOJA'), 1, 'ni una versión de la regla');
select lives_ok($$select public.guardar_tarifa('HOJA', '2026-01-01', 100, false,
  '[{"fondo":"F1","importe":20},{"fondo":"F2","importe":20},{"fondo":"F3","importe":20},{"fondo":"F4","importe":20},{"fondo":"F5","importe":20}]')$$,
  'con el reparto que suma, se guardan el precio y la regla');
select is(pg_temp.tarifas('HOJA'), '2025-01-01=90.00 2026-01-01=100.00', 'la tarifa nueva');
select is(pg_temp.versiones('HOJA'), 2, 'y una versión nueva de la regla');
select is(pg_temp.lineas('HOJA', '2027-06-16'), 'debe origen total p=false f=false | haber 41 total p=false f=true F1=20.00,F2=20.00,F3=20.00,F4=20.00,F5=20.00',
  'con las mismas líneas y el reparto nuevo, con fecha de hoy: nunca una regla con fecha pasada');
select is(pg_temp.lineas('HOJA', '2025-01-01'), 'debe origen total p=false f=false | haber 41 total p=false f=true F1=18.00,F2=18.00,F3=18.00,F4=18.00,F5=18.00',
  'la versión anterior queda intacta');
-- Misma fecha, versión sin usar: se reemplaza, no se duplica.
select lives_ok($$select public.guardar_tarifa('HOJA', '2026-01-01', 95, false,
  '[{"fondo":"F1","importe":50},{"fondo":"F2","importe":45}]')$$, 'misma fecha otra vez: precio y reparto nuevos');
select is(pg_temp.versiones('HOJA'), 2, 'sigue habiendo dos versiones vivas, no tres');
select is(pg_temp.lineas('HOJA', '2027-06-16'), 'debe origen total p=false f=false | haber 41 total p=false f=true F1=50.00,F2=45.00',
  'con el reparto último');
select is(pg_temp.tarifas('HOJA'), '2025-01-01=90.00 2026-01-01=95.00', 'y el precio último');
-- La regla de una fecha posterior sigue rigiendo desde su fecha; una tarifa anterior a ella usa la regla que rige a su fecha.
select lives_ok($$select public.guardar_tarifa('HOJA', '2025-06-01', 92, false, '[{"fondo":"F1","importe":52},{"fondo":"F2","importe":40}]')$$, 'un precio pasado que ya tiene sucesor se guarda con su reparto');
select is(pg_temp.versiones('HOJA') || ' ' || coalesce(pg_temp.lineas('HOJA', '2025-06-01'), 'sin regla'), '2 sin regla', 'y no crea ninguna regla');
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_tarifa('HOJA', '2027-01-01', 100, false, '[{"fondo":"F1","importe":100}]')$$), '^42501', 'ADM no cambia precios aunque mande el reparto');
select pg_temp.con();
-- Una regla que no reparte no pide reparto.
select public.guardar_regla('NOEST', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total"}]');
select lives_ok($$select public.guardar_tarifa('NOEST', '2027-01-01', 13)$$, 'sin reparto en la regla, la tarifa se guarda sola');
select is(pg_temp.versiones('NOEST'), 1, 'y no crea otra versión de la regla');

-- ============================================================ guardar_regla_simple: permisos y validaciones
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '41', false, false, null, '2025-01-01')$$), '^42501', 'AUX no guarda reglas');
select pg_temp.conb();
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '41', false, false, null, '2025-01-01')$$), '^P0002: concepto ADMOK', 'CON de otra org no ve el concepto');
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_regla_simple('NOEXISTE', '41', false, false, null, '2025-01-01')$$), '^P0002: concepto NOEXISTE', 'concepto inexistente');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '4x', false, false, null, '2025-01-01')$$), '^P0001: regla inválida', 'cuenta mal escrita');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '41', false, false, null, null)$$), '^P0001: regla inválida', 'sin fecha');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '99', false, false, null, '2025-01-01')$$), '^P0001: la cuenta 99 no existe en el plan', 'cuenta que no existe');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '4', false, false, null, '2025-01-01')$$), '^P0001: la cuenta 4 no es imputable', 'cuenta que no es imputable');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '43', false, false, null, '2025-01-01')$$), '^P0001: la cuenta 43 no es imputable o está desactivada', 'cuenta desactivada');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '11', false, false, null, '2025-01-01')$$), '^P0001: la cuenta 11 es la de una caja', 'la cuenta de una caja');
update app.cuenta set rubro_eeff = 'Disponibilidades' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '41';
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '41', false, false, null, '2025-01-01')$$), '^P0001: la cuenta 41 es la de una caja o de un banco', 'ni la de un banco que todavía no se dio de alta');
update app.cuenta set rubro_eeff = null where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '41';
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '41', false, false, null, '2024-01-01')$$), '^P0001: no hay un plan de cuentas activo al 2024-01-01', 'antes de que exista un plan');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '41', false, true, '[{"fondo":"F1","importe":1},{"fondo":"F2","importe":2}]', '2025-01-01')$$), '^P0001: elige una cosa',
  'fondo de la operación y reparto a la vez');
select matches(pg_temp.err($$select public.guardar_regla_simple('ADMOK', '41', false, false, '{"fondo":"F1"}', '2025-01-01')$$), '^P0001: el reparto es una lista', 'reparto que no es lista');
select is(pg_temp.versiones('ADMOK'), 0, 'ningún rechazo dejó una regla');

-- ============================================================ guardar_regla_simple: el mismo resultado que a mano
select public.guardar_concepto(c, c, n, case n when 'egreso' then 'EG' when 'ahorro' then 'AH' else 'HR' end, null, false, true, true)
from (values ('S1', 'ingreso_libre'), ('M1', 'ingreso_libre'), ('S2', 'ahorro'), ('M2', 'ahorro'), ('S3', 'egreso'), ('M3', 'egreso'),
             ('S4', 'ingreso_libre'), ('M4', 'ingreso_libre')) v (c, n);
select public.guardar_regla_simple('S1', '41', false, false, null, '2025-01-01');
select public.guardar_regla('M1', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select is(pg_temp.lineas('S1'), pg_temp.lineas('M1'), 'ingreso: Debe caja de origen y Haber cuenta, igual que a mano');
select is(pg_temp.lineas('S1'), 'debe origen total p=false f=false | haber 41 total p=false f=false', 'y con esta forma');
select public.guardar_concepto('S2', 'S2', 'ahorro', 'AH', null, true, true, true); -- la cuenta 21 exige persona
select public.guardar_regla_simple('S2', '21', true, false, null, '2025-01-01');
select public.guardar_regla('M2', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('M2', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"21","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]');
select is(pg_temp.lineas('S2'), pg_temp.lineas('M2'), 'ahorro con persona: igual que a mano');
select is((select string_agg(r.sentido, ' ' order by r.sentido) from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'S2'), 'entrada salida', 'el ahorro entra y se devuelve con la misma cuenta');
select public.guardar_regla_simple('S3', '51', false, true, null, '2025-01-01');
select public.guardar_regla('M3', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total","fondo":true},{"lado":"haber","caja":"origen","importe":"total"}]');
select is(pg_temp.lineas('S3'), pg_temp.lineas('M3'), 'egreso con el fondo de cada operación: igual que a mano');
select is((select r.sentido from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'S3'), 'salida', 'el egreso es una salida');
select is(pg_temp.lineas('S3'), 'debe 51 total p=false f=true | haber origen total p=false f=false', 'con el Debe en la cuenta y el Haber en la caja');
-- Reparto fijo entre fondos en un concepto con tarifa.
select public.guardar_concepto('S5', 'S5', 'ingreso_restringido', 'HR', null, false, true, false);
select public.guardar_concepto('M5', 'M5', 'ingreso_restringido', 'HR', null, false, true, false);
select pg_temp.con();
select public.guardar_tarifa('S5', '2025-01-01', 30);
select public.guardar_tarifa('M5', '2025-01-01', 30);
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_regla_simple('S5', '41', false, false, '[{"fondo":"F1","importe":10},{"fondo":"F2","importe":19}]', '2025-01-01')$$),
  '^P0001: el reparto suma Bs 29.00 y el precio es Bs 30.00: falta Bs 1.00', 'el reparto tiene que sumar la tarifa de esa fecha');
select matches(pg_temp.err($$select public.guardar_regla_simple('S5', '41', false, false, '[{"fondo":"F1","importe":10},{"fondo":"F2","importe":21}]', '2025-01-01')$$),
  '^P0001: el reparto suma Bs 31.00 y el precio es Bs 30.00: sobra Bs 1.00', 'y dice si sobra');
select public.guardar_regla_simple('S5', '41', false, false, '[{"fondo":"F1","importe":10},{"fondo":"F2","importe":20}]', '2025-01-01');
select public.guardar_regla('M5', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"F1","importe":10},{"fondo":"F2","importe":20}]}]');
select is(pg_temp.lineas('S5'), pg_temp.lineas('M5'), 'reparto entre fondos: igual que a mano');
-- Un concepto de importe libre no reparte (lo dice guardar_regla); un egreso tampoco.
select matches(pg_temp.err($$select public.guardar_regla_simple('S1', '41', false, false, '[{"fondo":"F1","importe":10},{"fondo":"F2","importe":20}]', '2025-02-01')$$),
  '^P0001: línea 2: el concepto S1 es de importe libre', 'importe libre no reparte');
select matches(pg_temp.err($$select public.guardar_regla_simple('S3', '51', false, false, '[{"fondo":"F1","importe":10},{"fondo":"F2","importe":20}]', '2025-02-01')$$),
  '^P0001: el reparto por fondo solo vale en los cobros', 'un egreso no reparte');
-- Material y traspaso llevan más líneas.
select public.guardar_concepto('MAT', 'MAT', 'material', 'HR', null, false, true, true);
select public.guardar_concepto('TRA', 'TRA', 'traspaso', 'CB', null, false, true, true);
select matches(pg_temp.err($$select public.guardar_regla_simple('MAT', '41', false, false, null, '2025-01-01')$$), '^P0001: el concepto MAT es de material', 'material: no se arma aquí');
select matches(pg_temp.err($$select public.guardar_regla_simple('TRA', '41', false, false, null, '2025-01-01')$$), '^P0001: el concepto TRA es de traspaso', 'traspaso: tampoco');
-- Una regla con más de dos líneas no se toca.
select public.guardar_regla('S4', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"neto"},{"lado":"haber","importe":"retencion"}]');
select matches(pg_temp.err($$select public.guardar_regla_simple('S4', '41', false, false, null, '2025-03-01')$$), '^P0001: la regla vigente de S4 tiene más de dos líneas', 'la regla de tres líneas se rechaza');
select is(pg_temp.versiones('S4'), 1, 'y queda como estaba');
-- Nueva versión con otra fecha: la anterior sigue; con la misma fecha: se reemplaza.
select public.guardar_regla_simple('S1', '42', false, false, null, '2026-01-01');
select is(pg_temp.versiones('S1'), 2, 'otra fecha: dos versiones');
select public.guardar_regla_simple('S1', '41', true, false, null, '2026-01-01');
select is(pg_temp.versiones('S1'), 2, 'misma fecha: se reemplaza, no se suma');
select is(pg_temp.lineas('S1', '2026-01-01'), 'debe origen total p=false f=false | haber 41 total p=true f=false', 'con la cuenta nueva y la persona en la línea de la cuenta');
-- La moneda de la regla vigente se conserva, para que la nueva no quede tapada por la de moneda propia.
select public.guardar_concepto('MON', 'MON', 'ingreso_libre', 'HR', null, false, true, true);
select public.guardar_regla('MON', 'entrada', 'BOB', '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla_simple('MON', '42', false, false, null, '2026-01-01');
select is((select string_agg(coalesce(r.moneda, 'null'), ',' order by r.vigente_desde) from app.regla_contable r join app.concepto k on k.id = r.concepto_id where k.codigo = 'MON'), 'BOB,BOB',
  'una regla en Bs se sigue en Bs');

-- ============================================================ reparto = precio en las fechas ya programadas
-- Caso a: precio 90 con reparto 90, cambio de cuenta programado al 2028-01-01 con reparto 90; subir a 100 desde hoy dejaría 100 y 90 en 2028.
select public.guardar_concepto('CA', 'Caso a', 'ingreso_restringido', 'HR', null, false, true, false);
select pg_temp.con();
select public.guardar_tarifa('CA', '2027-01-01', 90);
select pg_temp.adm();
select public.guardar_regla_simple('CA', '41', false, false, '[{"fondo":"F1","importe":60},{"fondo":"F2","importe":30}]', '2027-01-01');
select public.guardar_regla_simple('CA', '42', false, false, '[{"fondo":"F1","importe":60},{"fondo":"F2","importe":30}]', '2028-01-01');
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_tarifa('CA', '2027-06-16', 100, false, '[{"fondo":"F1","importe":70},{"fondo":"F2","importe":30}]')$$),
  '^P0001: desde el 2028-01-01 el reparto suma Bs 90.00 y el precio es Bs 100.00', 'caso a: subir el precio con un cambio de cuenta ya programado con el reparto viejo se rechaza');
select is(pg_temp.tarifas('CA'), '2027-01-01=90.00', 'caso a: el rechazo no deja la tarifa');
select is(pg_temp.versiones('CA'), 2, 'caso a: ni una versión de regla');
-- La salida: primero la fecha más tardía (precio con su reparto), después la de hoy.
select lives_ok($$select public.guardar_tarifa('CA', '2028-01-01', 100, false, '[{"fondo":"F1","importe":70},{"fondo":"F2","importe":30}]')$$, 'caso a: la salida, paso 1: el precio y el reparto de la fecha programada');
select lives_ok($$select public.guardar_tarifa('CA', '2027-06-16', 100, false, '[{"fondo":"F1","importe":70},{"fondo":"F2","importe":30}]')$$, 'caso a: paso 2: ahora el cambio de hoy pasa');
select is(pg_temp.tarifas('CA'), '2027-01-01=90.00 2027-06-16=100.00 2028-01-01=100.00', 'caso a: precios 90, 100 y 100');

-- Caso b: precio 100 programado sin reparto (la regla de esa fecha no reparte); una cuenta con reparto 90 desde hoy dejaría 90 contra 100.
select pg_temp.adm();
select public.guardar_concepto('CAB', 'Caso b', 'ingreso_restringido', 'HR', null, false, true, false);
select pg_temp.con();
select public.guardar_tarifa('CAB', '2027-01-01', 90);
select public.guardar_tarifa('CAB', '2028-01-01', 100);
select pg_temp.adm();
select public.guardar_regla_simple('CAB', '41', false, false, null, '2027-01-01');
select pg_temp.con();
select matches(pg_temp.err($$select public.guardar_regla_simple('CAB', '41', false, false, '[{"fondo":"F1","importe":60},{"fondo":"F2","importe":30}]', '2027-06-16')$$),
  '^P0001: desde el 2028-01-01 el reparto suma Bs 90.00 y el precio es Bs 100.00', 'caso b: reparto 90 desde hoy con el precio 100 programado se rechaza');
select is(pg_temp.versiones('CAB'), 1, 'caso b: sin versión nueva');
select lives_ok($$select public.guardar_regla_simple('CAB', '41', false, false, '[{"fondo":"F1","importe":70},{"fondo":"F2","importe":30}]', '2028-01-01')$$, 'caso b: la salida, paso 1: la cuenta con reparto 100 en la fecha del precio');
select lives_ok($$select public.guardar_regla_simple('CAB', '41', false, false, '[{"fondo":"F1","importe":60},{"fondo":"F2","importe":30}]', '2027-06-16')$$, 'caso b: paso 2: el reparto de hoy pasa');
select is(pg_temp.versiones('CAB'), 3, 'caso b: tres versiones de regla');
select pg_temp.adm();

-- ============================================================ el alta no sobrescribe, sin distinguir mayúsculas
select matches(pg_temp.err($$select public.guardar_concepto('s1', 'Otro', 'ingreso_libre', 'HR', null, false, true, true, null, null, true)$$),
  '^P0001: ya existe un concepto con el código s1', 'el alta rechaza un código existente aunque cambien las mayúsculas');
select public.guardar_concepto('s1', 'S1 renombrado', 'ingreso_libre', 'HR', null, false, true, true);
select is((select count(*)::int || ' ' || min(codigo) || ' ' || min(nombre) from app.concepto where lower(codigo) = 's1'), '1 S1 S1 renombrado', 'la edición con otras mayúsculas edita el mismo y no cambia su código');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie) values ('aaaaaaaa-0000-0000-0000-000000000001', 's1', 'x', 'ingreso_libre', 'HR')$$),
  '^23505', 'y la base misma lo impide: dos altas simultáneas no se cuelan');

-- ============================================================ ADM no elude la regla «solo CON cambia precios»
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_concepto('S5', 'S5', 'ingreso_restringido', 'HR', null, false, true, true)$$),
  '^P0001: el concepto S5 ya tiene precio', 'ADM no pasa a importe libre un concepto con tarifa');
select pg_temp.con();
select public.guardar_concepto('S5', 'S5', 'ingreso_restringido', 'HR', null, false, true, false, null, true);
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_concepto('S5', 'S5', 'ingreso_restringido', 'HR', null, false, true, false, null, false)$$),
  '^P0001: el concepto S5 ya tiene precio', 'ADM no quita el precio estable de un concepto con tarifa');
select lives_ok($$select public.guardar_concepto('S5', 'S5 con otro nombre', 'ingreso_restringido', 'HR', null, false, true, false, null, true)$$, 'ADM sí edita lo demás, con las mismas marcas');
select pg_temp.con();
select lives_ok($$select public.guardar_concepto('S5', 'S5', 'ingreso_restringido', 'HR', null, false, true, false, null, false)$$, 'CON sí quita el precio estable');

-- ============================================================ revisión: la cuenta que exige persona
select pg_temp.con();
select public.guardar_concepto('AUXA', 'AUXA', 'ingreso_libre', 'HR', null, false, true, true);
select public.guardar_concepto('AUXB', 'AUXB', 'ingreso_libre', 'HR', null, true, true, true);
select matches(pg_temp.err($$select public.guardar_regla_simple('AUXA', '21', true, false, null, '2027-01-01')$$), '^P0001: la cuenta 21 exige persona en cada asiento',
  'cuenta con auxiliar y concepto que no pide persona: se rechaza');
select matches(pg_temp.err($$select public.guardar_regla_simple('AUXB', '21', false, false, null, '2027-01-01')$$), '^P0001: la cuenta 21 exige persona en cada asiento',
  'cuenta con auxiliar sin persona en la línea: se rechaza');
select lives_ok($$select public.guardar_regla_simple('AUXB', '21', true, false, null, '2027-01-01')$$, 'con las dos cosas pasa');
select matches(pg_temp.err($$select public.guardar_concepto('AUXB', 'AUXB', 'ingreso_libre', 'HR', null, false, true, true)$$), '^P0001: la cuenta 21 de este concepto exige persona',
  'y no se quita «pedir persona» mientras la regla use esa cuenta');
select public.guardar_concepto('AUXC', 'AUXC', 'ingreso_libre', 'HR', null, true, true, true);
select public.guardar_regla_simple('AUXC', '41', false, false, null, '2027-01-01');
select public.guardar_regla('AUXC', 'entrada', null, '2028-06-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select matches(pg_temp.err($$select public.guardar_concepto('AUXC', 'AUXC', 'ingreso_libre', 'HR', null, false, true, true)$$), '^P0001: la cuenta 21 de este concepto exige persona',
  'una regla programada con esa cuenta también lo impide');
select public.guardar_regla_simple('AUXB', '41', false, false, null, '2027-06-16');
select lives_ok($$select public.guardar_concepto('AUXB', 'AUXB', 'ingreso_libre', 'HR', null, false, true, true)$$, 'una versión ya reemplazada no lo impide');

-- ============================================================ revisión: cuenta en dólares y concepto con tarifa
select public.guardar_concepto('TARI', 'TARI', 'ingreso_restringido', 'HR', null, false, true, false);
select public.guardar_concepto('LIBU', 'LIBU', 'ingreso_libre', 'HR', null, false, true, true);
select matches(pg_temp.err($$select public.guardar_regla_simple('TARI', '44', false, false, null, '2027-01-01')$$), '^P0001: la cuenta 44 es en dólares y el concepto TARI cobra un precio en Bs',
  'cuenta en USD para un concepto con tarifa: se rechaza');
select lives_ok($$select public.guardar_regla_simple('LIBU', '44', false, false, null, '2027-01-01')$$, 'con importe libre la cuenta en USD vale');
select matches(pg_temp.err($$select public.guardar_concepto('LIBU', 'LIBU', 'ingreso_libre', 'HR', null, false, true, false)$$), '^P0001: la cuenta 44 de este concepto es en dólares',
  'y el concepto no pasa a tarifa mientras la use');
select public.guardar_regla_simple('LIBU', '42', false, false, null, '2027-06-16');
select lives_ok($$select public.guardar_concepto('LIBU', 'LIBU', 'ingreso_libre', 'HR', null, false, true, false)$$, 'con una cuenta en Bs sí pasa a tarifa');

-- ============================================================ revisión: cambiar la cuenta con una versión programada que la deshace
select public.guardar_concepto('CONF', 'CONF', 'ingreso_libre', 'HR', null, false, true, true);
select public.guardar_regla_simple('CONF', '41', false, false, null, '2027-01-01');
select public.guardar_regla_simple('CONF', '42', false, false, null, '2028-06-01');
select matches(pg_temp.err($$select public.guardar_regla_simple('CONF', '41', false, false, null, '2027-06-16')$$), '^P0001: desde el 2028-06-01 ya hay programada la cuenta 42',
  'una versión posterior con otra cuenta pide confirmar');
select is(pg_temp.versiones('CONF'), 2, 'y sin confirmar no se guardó nada');
select lives_ok($$select public.guardar_regla_simple('CONF', '41', false, false, null, '2027-06-16', true)$$, 'confirmado, se guarda');
select is(pg_temp.lineas('CONF', '2028-06-01'), 'debe origen total p=false f=false | haber 42 total p=false f=false', 'y la versión programada queda como estaba (no se propaga)');
select lives_ok($$select public.guardar_regla_simple('CONF', '42', false, false, null, '2027-07-01')$$, 'con la misma cuenta que la programada no hace falta confirmar');

-- ============================================================ revisión: el reparto se compara línea por línea
select public.guardar_concepto(c, c, 'ingreso_restringido', 'HR', null, false, true, false) from unnest(array['PL', 'PL2', 'PL3']) c;
select public.guardar_tarifa(c, '2027-01-01', 60) from unnest(array['PL', 'PL2', 'PL3']) c;
select public.guardar_regla('PL', 'entrada', null, '2027-01-01', '[
  {"lado":"debe","cuenta":"51","importe":"total","fondos":[{"fondo":"F1","importe":40},{"fondo":"F2","importe":20}]},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"F1","importe":40},{"fondo":"F2","importe":20}]}]');
select lives_ok($$select public.guardar_tarifa('PL', '2028-01-01', 60, false, '[{"fondo":"F1","importe":40},{"fondo":"F2","importe":20}]')$$,
  'dos líneas que reparten lo mismo: cada una suma el precio, no entre las dos');
select is(pg_temp.tarifas('PL'), '2027-01-01=60.00 2028-01-01=60.00', 'y la tarifa quedó');
select public.guardar_regla('PL2', 'entrada', null, '2028-01-01', '[
  {"lado":"debe","cuenta":"51","importe":"total","fondos":[{"fondo":"F1","importe":10},{"fondo":"F2","importe":10}]},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"F1","importe":25},{"fondo":"F2","importe":15}]}]');
select matches(pg_temp.err($$select public.guardar_regla_simple('PL2', '41', false, false, null, '2027-07-01', true)$$),
  '^P0001: desde el 2028-01-01 el reparto suma Bs 20.00 y el precio es Bs 60.00', 'una línea de la regla futura que no suma el precio se detecta aunque las dos juntas sí');
select public.guardar_regla('PL3', 'entrada', null, '2027-01-01', '[
  {"lado":"debe","cuenta":"51","importe":"total","fondos":[{"fondo":"F1","importe":40},{"fondo":"F2","importe":20}]},
  {"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"F1","importe":30},{"fondo":"F2","importe":30}]}]');
select matches(pg_temp.err($$select public.guardar_tarifa('PL3', '2027-09-01', 70, false, '[{"fondo":"F1","importe":50},{"fondo":"F2","importe":20}]')$$),
  '^P0001: la regla de PL3 reparte distinto en cada línea', 'repartos distintos entre líneas: no se igualan en silencio');
select is(pg_temp.tarifas('PL3'), '2027-01-01=60.00', 'y la tarifa no cambió');

-- ============================================================ la cuenta debe estar en el plan ya programado
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2028-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB', true
from app.plan_cuentas p cross join (values
  ('4', 'Ingresos', 'acreedora', 'ingreso', false),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.codigo = 'v1';
select pg_temp.adm();
select public.guardar_concepto('FUT', 'FUT', 'ingreso_libre', 'HR', null, false, true, true);
select matches(pg_temp.err($$select public.guardar_regla_simple('FUT', '42', false, false, null, '2027-06-16')$$),
  '^P0001: la cuenta 42 no está activa en el plan que rige desde el 2028-01-01', 'una cuenta que falta en el plan programado se rechaza');
select lives_ok($$select public.guardar_regla_simple('FUT', '41', false, false, null, '2027-06-16')$$, 'una que está en los dos planes pasa');

select * from finish();
