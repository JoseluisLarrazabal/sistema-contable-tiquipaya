begin;
select plan(88);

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

-- Org B crea un plan y una cuenta; se capturan los ids REALES como dueño (bajo RLS un subselect daría null).
set local role authenticated;
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select lives_ok($$select public.crear_plan('v0', 'Plan B')$$, 'ADM B crea su plan');
reset role;
create temp table b_ids as
  select p.id as plan_id from app.plan_cuentas p where p.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
alter table b_ids add column cuenta_id uuid;
grant select on b_ids to authenticated;
set local role authenticated;
select lives_ok($$select public.guardar_cuenta((select plan_id from b_ids), '1', 'Activo B', 'deudora', 'activo', false)$$, 'B crea cuenta');
reset role;
update b_ids set cuenta_id = (select id from app.cuenta where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and codigo = '1');

-- Guardas estructurales.
select ok(not has_function_privilege('authenticated', 'app.plan_vigente(date)', 'execute'), 'authenticated no ejecuta app.plan_vigente');
select ok(not has_function_privilege('anon', 'public.activar_plan(uuid, date)', 'execute'), 'anon no ejecuta activar_plan');

-- ADM A.
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select lives_ok($$select public.crear_plan('v0', 'Plan actual')$$, 'ADM crea plan v0 (borrador)');
select throws_ok($$select public.crear_plan('v0', 'Otra vez')$$, 'P0001', null, 'código de plan duplicado');
select throws_ok($$select public.crear_plan('v 0', 'x')$$, 'P0001', null, 'código de plan inválido');
select throws_ok($$select public.crear_plan('v9', '  ')$$, 'P0001', null, 'nombre vacío');
create temp table a_plan as select id from public.v_planes where codigo = 'v0';
grant select on a_plan to authenticated;
select results_eq($$select estado from public.v_planes where codigo = 'v0'$$, array['borrador'], 'nace borrador');

-- Importación: varios errores a la vez y nada escrito.
select results_eq($$select count(*)::int from public.importar_plan_cuentas((select id from a_plan), '[
  {"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"1","nombre":"Dup","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"12","nombre":"","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"13","nombre":"X","naturaleza":"xx","clase":"activo","imputable":"si"},
  {"codigo":"1110102","nombre":"Sin padre","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"14","nombre":"Hoja","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"141","nombre":"Hijo de hoja","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"15","nombre":"Otra clase","naturaleza":"acreedora","clase":"pasivo","imputable":false},
  {"codigo":"1ab","nombre":"Mal","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"16","nombre":"M","naturaleza":"deudora","clase":"activo","imputable":true,"moneda":"EUR"},
  {"codigo":17,"nombre":"Num","naturaleza":"deudora","clase":"activo","imputable":true},
  "texto",
  {"nombre":"sin codigo"}
]'::jsonb)$$, array[15], 'el import devuelve todos los errores a la vez');
select results_eq($$select count(*)::int from public.importar_plan_cuentas((select id from a_plan), '[
  {"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"1","nombre":"Dup","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"14","nombre":"Hoja","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"141","nombre":"Hijo de hoja","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"15","nombre":"Otra clase","naturaleza":"acreedora","clase":"pasivo","imputable":false},
  {"codigo":"152","nombre":"Hijo","naturaleza":"acreedora","clase":"activo","imputable":false}
]'::jsonb, true)$$, array[4], 'con errores, p_aplicar no escribe');
select results_eq($$select count(*)::int from public.v_cuentas$$, array[0], 'nada se escribió');
select results_eq($$select error from public.importar_plan_cuentas((select id from a_plan), '[
  {"codigo":"1","nombre":"A","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"11","nombre":"B","naturaleza":"deudora","clase":"pasivo","imputable":false},
  {"codigo":"3","nombre":"C","naturaleza":"deudora","clase":"activo","imputable":false,"padre":"9"}
]'::jsonb) order by 1$$,
  $$values ('la clase difiere de la del padre 1'), ('padre no coincide con el prefijo del código')$$, 'clase distinta al padre y padre declarado incoherente');
select results_eq($$select fila, codigo, error from public.importar_plan_cuentas((select id from a_plan), '[
  {"codigo":"1","nombre":"A","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"11","nombre":"B","naturaleza":"deudora","clase":"activo","imputable":true}
]'::jsonb)$$, $$values (1, '1', 'imputable con subcuentas (11)')$$, 'imputable con hijos');
select throws_ok($$select * from public.importar_plan_cuentas((select id from a_plan), '{"a":1}'::jsonb)$$, 'P0001', null, 'payload no arreglo');
select throws_ok($$select * from public.importar_plan_cuentas((select id from a_plan), '[]'::jsonb)$$, 'P0001', null, 'payload vacío');
select throws_ok($$select * from public.importar_plan_cuentas((select id from a_plan), null)$$, 'P0001', null, 'payload nulo');
select throws_ok($$select * from public.importar_plan_cuentas('00000000-0000-0000-0000-000000000000', '[{}]'::jsonb)$$, 'P0002', null, 'plan inexistente');
select throws_ok($$select * from public.importar_plan_cuentas((select plan_id from b_ids), '[{}]'::jsonb)$$, 'P0002', null, 'plan de otra org (id real de B)');

-- Importación válida con cuentas ficticias de 7 dígitos.
select results_eq($$select count(*)::int from public.importar_plan_cuentas((select id from a_plan), '[
  {"codigo":"1110102","nombre":"Caja ficticia Bs","naturaleza":"deudora","clase":"activo","imputable":true,"moneda":"BOB","rubro_eeff":"Disponible"},
  {"codigo":"1110103","nombre":"Caja ficticia USD","naturaleza":"deudora","clase":"activo","imputable":true,"moneda":"USD","requiere_auxiliar":false},
  {"codigo":"11101","nombre":"Cajas","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"111","nombre":"Disponible","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"11","nombre":"Activo corriente","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false,"padre":null},
  {"codigo":"2","nombre":"Pasivo","naturaleza":"acreedora","clase":"pasivo","imputable":false},
  {"codigo":"21","nombre":"Pasivo corriente","naturaleza":"acreedora","clase":"pasivo","imputable":false},
  {"codigo":"211","nombre":"Obligaciones","naturaleza":"acreedora","clase":"pasivo","imputable":false},
  {"codigo":"21101","nombre":"Proveedores","naturaleza":"acreedora","clase":"pasivo","imputable":false},
  {"codigo":"2110101","nombre":"Proveedores ficticio","naturaleza":"acreedora","clase":"pasivo","imputable":true,"requiere_auxiliar":true},
  {"codigo":"1110199","nombre":"Depreciación (regularizadora)","naturaleza":"acreedora","clase":"activo","imputable":true}
]'::jsonb, true)$$, array[0], 'import válido sin errores');
select results_eq($$select count(*)::int from public.v_cuentas$$, array[12], 'import aplicado: 12 cuentas');
select results_eq($$select nivel, padre_id is not null from public.v_cuentas where codigo in ('1', '1110102') order by nivel$$,
  $$values (1, false), (5, true)$$, 'nivel generado y padre resuelto por prefijo');
select results_eq($$select p.codigo from public.v_cuentas c join public.v_cuentas p on p.id = c.padre_id where c.codigo = '1110102'$$,
  array['11101'], 'el padre de 1110102 es 11101');
select results_eq($$select naturaleza::text from public.v_cuentas where codigo = '1110199'$$, array['acreedora'], 'regularizadora: activo con naturaleza acreedora');
-- Reimportar reemplaza (borrador).
select results_eq($$select count(*)::int from public.importar_plan_cuentas((select id from a_plan), '[
  {"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"11","nombre":"Corriente","naturaleza":"deudora","clase":"activo","imputable":true}
]'::jsonb, true)$$, array[0], 'reimportar reemplaza el borrador');
select results_eq($$select count(*)::int from public.v_cuentas$$, array[2], 'quedan solo las 2 nuevas');

-- guardar_cuenta en borrador.
select lives_ok($$select public.guardar_cuenta((select id from a_plan), '11', 'Corriente', 'deudora', 'activo', false)$$, 'borrador: cambiar imputable sin hijos');
select lives_ok($$select public.guardar_cuenta((select id from a_plan), '111', 'Disponible', 'deudora', 'activo', false)$$, 'crea 111');
select lives_ok($$select public.guardar_cuenta((select id from a_plan), '11101', 'Cajas', 'deudora', 'activo', false)$$, 'crea 11101');
select lives_ok($$select public.guardar_cuenta((select id from a_plan), '1110102', 'Caja Bs', 'deudora', 'activo', true, false, 'BOB', 'Disponible')$$, 'crea 1110102');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '1110301', 'Sin padre', 'deudora', 'activo', true)$$, 'P0001', null, 'padre inexistente rechazado');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '1110103', 'Otra clase', 'acreedora', 'pasivo', true)$$, 'P0001', null, 'clase distinta a la del padre');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '11101', 'Cajas', 'deudora', 'activo', true)$$, 'P0001', null, 'imputable con hijos rechazado');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '1110104', 'Hijo de hoja', 'deudora', 'activo', true, false, 'EUR')$$, 'P0001', null, 'moneda inválida');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '1110105', 'x', 'neutra', 'activo', true)$$, 'P0001', null, 'naturaleza inválida sin error de cast');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '4444', 'x', 'deudora', 'activo', true)$$, 'P0001', null, 'longitud de código inválida');
select throws_ok($$select public.guardar_cuenta((select plan_id from b_ids), '2', 'x', 'deudora', 'activo', false)$$, 'P0002', null, 'plan de otra org');

-- Las invariantes también valen por SQL directo (dueño).
reset role;
select throws_ok($$insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
  select org_id, id, '9990001', 'x', 'deudora', 'gasto', true from app.plan_cuentas where codigo = 'v0' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  'P0001', null, 'SQL directo: sin padre rechazado');
select throws_ok($$update app.cuenta set imputable = true where codigo = '11101' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  'P0001', null, 'SQL directo: pasar a imputable con hijos');
select throws_ok($$update app.cuenta set clase = 'gasto' where codigo = '11101' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  'P0001', null, 'SQL directo: cambiar clase con hijos');
select throws_ok($$update app.cuenta set codigo = '1110109' where codigo = '1110102' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  'P0001', null, 'el código no cambia');
select throws_ok($$insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
  select 'bbbbbbbb-0000-0000-0000-000000000001', id, '7', 'x', 'deudora', 'gasto', true from app.plan_cuentas where codigo = 'v0' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  '23503', null, 'FK compuesta: cuenta de B en plan de A');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Inactivar / reactivar con motivo.
select throws_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '111'), false, 'x')$$, 'P0001', null, 'inactivar con hijas activas rechazado');
select throws_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '1110102'), false, ' ')$$, 'P0001', null, 'motivo obligatorio');
select lives_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '1110102'), false, 'cuenta mal creada')$$, 'inactiva hoja');
select lives_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '11101'), false, 'sin hijas activas')$$, 'inactiva el padre cuando no quedan hijas activas');
select throws_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '1110102'), true, 'reactivar')$$, 'P0001', null, 'no se reactiva una hija bajo padre inactivo');
select lives_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '11101'), true, 'reactivar padre')$$, 'reactiva el padre');
select lives_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '1110102'), true, 'reactivar hija')$$, 'reactiva la hija');
select throws_ok($$select public.cambiar_estado_cuenta((select cuenta_id from b_ids), false, 'x')$$, 'P0002', null, 'cuenta de otra org (id real de B)');

-- Activación.
select throws_ok($$select public.activar_plan((select id from a_plan), '2026-01-15')$$, 'P0001', null, 'activar: no es día 1');
select throws_ok($$select public.activar_plan((select id from a_plan), null)$$, 'P0001', null, 'activar: fecha nula');
select throws_ok($$select public.activar_plan((select plan_id from b_ids), '2026-01-01')$$, 'P0002', null, 'activar: plan de otra org');
select lives_ok($$select public.guardar_cuenta((select id from a_plan), '112', 'Grupo vacío', 'deudora', 'activo', false)$$, 'crea grupo sin hijos');
select throws_ok($$select public.activar_plan((select id from a_plan), '2026-01-01')$$, 'P0001', null, 'activar: grupo activo sin hijos rechazado');
select lives_ok($$select public.cambiar_estado_cuenta((select id from public.v_cuentas where codigo = '112'), false, 'grupo innecesario')$$, 'inactiva el grupo vacío');
select lives_ok($$select public.activar_plan((select id from a_plan), '2026-01-01')$$, 'activar v0 desde 1-ene-2026');
select throws_ok($$select public.activar_plan((select id from a_plan), '2027-01-01')$$, 'P0001', null, 'ya activo');
select throws_ok($$select * from public.importar_plan_cuentas((select id from a_plan), '[{}]'::jsonb)$$, 'P0001', null, 'importar a plan activo rechazado');

-- Plan activo: agregar subcuentas y editar solo nombre/rubro.
select lives_ok($$select public.guardar_cuenta((select id from a_plan), '1110104', 'Caja nueva', 'deudora', 'activo', true)$$, 'plan activo: agrega subcuenta');
select lives_ok($$select public.guardar_cuenta((select id from a_plan), '1110104', 'Caja renombrada', 'deudora', 'activo', true, false, 'BOB', 'Disponible')$$, 'plan activo: cambia nombre y rubro');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '1110104', 'Caja renombrada', 'deudora', 'activo', true, false, 'USD')$$, 'P0001', null, 'plan activo: no cambia moneda');
select throws_ok($$select public.guardar_cuenta((select id from a_plan), '1110104', 'x', 'acreedora', 'activo', true)$$, 'P0001', null, 'plan activo: no cambia naturaleza');
reset role;
select throws_ok($$delete from app.cuenta where codigo = '1110104' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$, 'P0001', null, 'plan activo: no se elimina una cuenta');
select throws_ok($$update app.plan_cuentas set vigente_desde = '2026-02-01' where codigo = 'v0' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$, 'P0001', null, 'la vigencia no cambia');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- v1: resolución por fecha con dos planes activos.
select lives_ok($$select public.crear_plan('v1', 'Propuesta')$$, 'crea v1');
create temp table a_plan1 as select id from public.v_planes where codigo = 'v1';
grant select on a_plan1 to authenticated;
select lives_ok($$select count(*) from public.importar_plan_cuentas((select id from a_plan1), '[
  {"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"11","nombre":"Cajas","naturaleza":"deudora","clase":"activo","imputable":true}]'::jsonb, true)$$, 'importa v1');
select throws_ok($$select public.activar_plan((select id from a_plan1), '2026-01-01')$$, 'P0001', null, 'v1 no puede regir desde la misma fecha que v0');
select throws_ok($$select public.activar_plan((select id from a_plan1), '2025-12-01')$$, 'P0001', null, 'v1 no puede ser anterior a v0');
select lives_ok($$select public.activar_plan((select id from a_plan1), '2027-01-01')$$, 'activa v1 desde 1-ene-2027');
select lives_ok($$select public.crear_plan('v2', 'Vacío')$$, 'crea v2');
select throws_ok($$select public.activar_plan((select id from public.v_planes where codigo = 'v2'), '2028-01-01')$$, 'P0001', null, 'plan sin cuentas imputables no se activa');
reset role;
select is((select codigo from app.plan_cuentas where id = (
  select p.id from app.plan_cuentas p where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and p.vigente_desde <= '2026-12-31' order by p.vigente_desde desc limit 1)), 'v0', '31-dic-2026 resuelve v0 (consulta equivalente)');
-- plan_vigente real, con sesión de ADM A y como dueño de la función.
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select is((select codigo from app.plan_cuentas where id = app.plan_vigente('2026-12-31')), 'v0', 'plan_vigente(31-dic-2026) = v0');
select is((select codigo from app.plan_cuentas where id = app.plan_vigente('2027-01-01')), 'v1', 'plan_vigente(1-ene-2027) = v1');
select throws_ok($$select app.plan_vigente('2025-12-31')$$, 'P0001', null, 'plan_vigente: sin plan antes de la primera vigencia');

-- Auditoría con motivo.
select results_eq($$select motivo, accion from app.audit_log where tabla = 'cuenta' and motivo = 'cuenta mal creada'$$,
  $$values ('cuenta mal creada', 'UPDATE')$$, 'la inactivación quedó en bitácora con motivo');
select ok(exists (select 1 from app.audit_log where tabla = 'plan_cuentas' and accion = 'UPDATE' and despues ->> 'vigente_desde' = '2026-01-01'), 'la activación quedó en bitácora');

-- CON puede; AUX y anon no.
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select lives_ok($$select public.crear_plan('v3', 'Por CON')$$, 'CON crea plan');
select results_eq($$select count(*)::int from public.v_planes$$, array[4], 'CON ve los planes de su org (4) y no los de B');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select throws_ok($$select public.crear_plan('v4', 'AUX')$$, '42501', null, 'AUX no crea plan');
select throws_ok($$select public.guardar_cuenta((select plan_id from b_ids), '3', 'x', 'deudora', 'activo', false)$$, '42501', null, 'AUX no guarda cuenta');
select throws_ok($$select public.activar_plan('00000000-0000-0000-0000-000000000000', '2030-01-01')$$, '42501', null, 'AUX no activa');
select throws_ok($$select * from public.importar_plan_cuentas('00000000-0000-0000-0000-000000000000', '[{}]'::jsonb)$$, '42501', null, 'AUX no importa');
select results_eq($$select count(*)::int from public.v_planes$$, array[0], 'AUX no ve planes');
select results_eq($$select count(*)::int from public.v_cuentas$$, array[0], 'AUX no ve cuentas');
set local role anon;
select throws_ok($$select public.crear_plan('v5', 'anon')$$, '42501', null, 'anon no ejecuta RPC');
select throws_ok($$select count(*) from public.v_planes$$, '42501', null, 'anon no lee v_planes');

select * from finish();
rollback;
