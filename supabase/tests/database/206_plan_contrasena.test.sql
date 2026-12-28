begin;
select plan(53);

-- «Plan de cuentas», parte 2: con un plan activo, toda función que cambia el plan exige el permiso de quien la llama, que solo da el servidor:
-- en su sesión y hasta salir, o de 10 minutos para el programa de carga. Copia y alta a mano de un plan, sin tocar los libros del anterior. El «hoy» se fija: miércoles 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

create temp table quien (k text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('OTRO', 'a0000000-0000-0000-0000-00000000000e'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('B', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(k) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select case when k = 'B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid,
  id, case k when 'B' then 'ADM' when 'OTRO' then 'CON' else k end::app.rol from quien;
grant select on quien to authenticated;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;

create function pg_temp.como(p text, p_sesion text default null) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object('sub', (select id from quien where k = p), 'role', 'authenticated', 'session_id', p_sesion))::text, true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
declare v_hint text;
begin
  execute p;
  return 'ok';
exception when others then
  get stacked diagnostics v_hint = pg_exception_hint;
  return sqlstate || coalesce(' ' || nullif(v_hint, ''), '') || ': ' || sqlerrm;
end $$;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.cta(p_plan text, p_codigo text) returns uuid language sql as $$
  select c.id from app.cuenta c where c.plan_id = pg_temp.v(p_plan) and c.codigo = p_codigo $$;
create function pg_temp.permiso(p text) returns void language sql as $$
  select public.otorgar_permiso_plan(id) from quien where k = p $$;
create function pg_temp.vencer() returns void language sql as $$
  update app.permiso_plan set vence_en = clock_timestamp() - interval '1 second' where cerrado_en is null $$;
grant execute on all functions in schema pg_temp to authenticated;

-- ============================================================ sin plan activo no se exige: la carga inicial
select pg_temp.como('CON');
set local role authenticated;
select lives_ok($$
  insert into ids values ('v0', public.crear_plan('v0', 'Plan 0'));
  select public.importar_plan_cuentas(pg_temp.v('v0'), '[
    {"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false},
    {"codigo":"11","nombre":"Caja","naturaleza":"deudora","clase":"activo","imputable":true,"rubro_eeff":"Disponibilidades"},
    {"codigo":"12","nombre":"Caja $us","naturaleza":"deudora","clase":"activo","imputable":true,"moneda":"USD"},
    {"codigo":"2","nombre":"Pasivo","naturaleza":"acreedora","clase":"pasivo","imputable":false},
    {"codigo":"21","nombre":"Ahorro","naturaleza":"acreedora","clase":"pasivo","imputable":true,"requiere_auxiliar":true},
    {"codigo":"22","nombre":"Cuenta apagada","naturaleza":"acreedora","clase":"pasivo","imputable":true,"activa":false},
    {"codigo":"4","nombre":"Ingresos","naturaleza":"acreedora","clase":"ingreso","imputable":false},
    {"codigo":"41","nombre":"Hojas","naturaleza":"acreedora","clase":"ingreso","imputable":true}
  ]'::jsonb, true);
  select public.activar_plan(pg_temp.v('v0'), '2027-01-01')$$, 'sin plan activo: crear, importar y activar no piden contraseña');
select is(public.permiso_plan() ->> 'exige', 'true', 'con un plan activo, se exige');
select is(public.permiso_plan() ->> 'permiso', null, 'y los cambios están cerrados');

-- ============================================================ nadie se da el permiso desde la API
select throws_ok($$select public.otorgar_permiso_plan(auth.uid())$$, '42501', null, 'authenticated no ejecuta la función que otorga');
select throws_ok($$insert into app.permiso_plan (org_id, user_id, vence_en) values ('aaaaaaaa-0000-0000-0000-000000000001', auth.uid(), now() + interval '1 day')$$,
  '42501', null, 'ni escribe la tabla');
select throws_ok($$update app.permiso_plan set vence_en = now() + interval '1 day'$$, '42501', null, 'ni la alarga');
reset role;
select ok(not has_function_privilege('anon', 'public.otorgar_permiso_plan(uuid, uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.otorgar_permiso_plan(uuid, uuid)', 'execute')
  and has_function_privilege('service_role', 'public.otorgar_permiso_plan(uuid, uuid)', 'execute'), 'solo el servidor la ejecuta');
select throws_ok($$select pg_temp.permiso('AUX')$$, '42501', null, 'no se le da a la auxiliar');
select throws_ok($$select public.otorgar_permiso_plan('a0000000-0000-0000-0000-0000000000ff')$$, '42501', null, 'ni a quien no existe');

-- ============================================================ preparación: un borrador y un cambio de plan, con permiso
set local role service_role;
select lives_ok($$select public.otorgar_permiso_plan('a0000000-0000-0000-0000-00000000000a')$$, 'el servidor lo da');
reset role;
select pg_temp.como('ADM');
set local role authenticated;
select isnt(public.permiso_plan() ->> 'permiso', null, 'y quedan abiertos');
insert into ids values ('copia', public.copiar_plan('copia', 'Copia del actual'));
insert into ids values ('v1', public.copiar_plan('v1', 'Plan 1'));
select public.activar_plan(pg_temp.v('v1'), '2027-06-01');
insert into ids values ('b', public.copiar_plan('borr', 'Borrador'));
select public.cerrar_permiso_plan();
reset role;

-- ============================================================ la copia es igual al original
select is(app.huella_plan('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('copia')),
          app.huella_plan('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('v0')),
  'código, nombre, naturaleza, clase, de detalle, auxiliar, moneda, rubro, encendida y madre: todo igual');
select is((select count(*)::int from app.cuenta where plan_id = pg_temp.v('copia')), 8, 'con todas sus cuentas');

-- ============================================================ sin permiso, vencido, de otra persona o de otro rol: cada función
create temp table llamadas (fn text primary key, q text);
insert into llamadas values
  ('crear_plan', $$select public.crear_plan('x', 'X')$$),
  ('copiar_plan', $$select public.copiar_plan('x', 'X')$$),
  ('importar_plan_cuentas', $$select public.importar_plan_cuentas(pg_temp.v('b'), '[{"codigo":"1","nombre":"A","naturaleza":"deudora","clase":"activo","imputable":false}]', true)$$),
  ('importar_plan_cuentas_si', $$select public.importar_plan_cuentas_si(pg_temp.v('b'), '[{"codigo":"1","nombre":"A","naturaleza":"deudora","clase":"activo","imputable":false}]', true, repeat('0', 32))$$),
  ('guardar_cuenta', $$select public.guardar_cuenta(pg_temp.v('v1'), '42', 'Otra', 'acreedora', 'ingreso', true, false, 'BOB', null)$$),
  ('agregar_cuenta', $$select public.agregar_cuenta(pg_temp.v('b'), '42', 'Otra', 'acreedora', 'ingreso', true, false, 'BOB', null)$$),
  ('renombrar_cuenta', $$select public.renombrar_cuenta(pg_temp.cta('v1', '41'), 'Otro nombre', null)$$),
  ('cambiar_estado_cuenta', $$select public.cambiar_estado_cuenta(pg_temp.cta('v1', '41'), false, 'prueba')$$),
  ('quitar_cuenta', $$select public.quitar_cuenta(pg_temp.cta('b', '41'))$$),
  ('activar_plan', $$select public.activar_plan(pg_temp.v('b'), '2027-07-01')$$),
  ('desactivar_plan', $$select public.desactivar_plan(pg_temp.v('v1'), 'prueba')$$),
  ('guardar_equivalencias_plan', $$select public.guardar_equivalencias_plan(pg_temp.v('v1'), '{}')$$),
  ('traspasar_saldos_plan', $$select public.traspasar_saldos_plan(pg_temp.v('v1'))$$);
grant select on llamadas to authenticated;
-- Las que no contestaron «los cambios están cerrados».
create function pg_temp.pasan() returns text language sql as $$
  select coalesce(string_agg(fn || ' → ' || r, '; ' order by fn), '') from (select fn, pg_temp.err(q) as r from llamadas) x where r not like 'P0001 clave_plan:%' $$;
grant execute on function pg_temp.pasan() to authenticated;

select pg_temp.como('CON');
set local role authenticated;
select is(pg_temp.pasan(), '', 'sin permiso, la base rechaza cada función');
reset role;
select pg_temp.permiso('CON');
select pg_temp.vencer();
select pg_temp.como('CON');
set local role authenticated;
select is(pg_temp.pasan(), '', 'con el permiso vencido');
select is(public.permiso_plan() ->> 'permiso', null, 'y la pantalla lo ve cerrado');
reset role;
-- Con sesión: sin límite de tiempo, y solo en ella.
insert into auth.sessions (id, user_id) select ('c0000000-0000-0000-0000-00000000000' || n)::uuid, id from quien, generate_series(1, 2) n where k = 'CON';
select public.otorgar_permiso_plan(id, 'c0000000-0000-0000-0000-000000000001') from quien where k = 'CON';
update app.permiso_plan set created_at = now() - interval '30 days' where sesion is not null;
select is((select vence_en from app.permiso_plan where sesion is not null), null, 'el permiso de una sesión no vence');
select pg_temp.como('CON', 'c0000000-0000-0000-0000-000000000001');
set local role authenticated;
select isnt(public.permiso_plan() ->> 'permiso', null, 'un mes después, en la misma sesión, sigue abierto');
select lives_ok($$select public.renombrar_cuenta(pg_temp.cta('v1', '41'), 'Hojas', null)$$, 'y deja cambiar el plan');
reset role;
select pg_temp.como('CON', 'c0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.pasan(), '', 'en otra sesión de la misma persona, no');
reset role;
select pg_temp.como('OTRO', 'c0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.pasan(), '', 'ni a otra persona con ese número de sesión');
reset role;
select pg_temp.como('CON', 'c0000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.cerrar_permiso_plan();
select is(pg_temp.pasan(), '', 'y «Cerrar ahora» lo cierra');
reset role;
select public.otorgar_permiso_plan(id, 'c0000000-0000-0000-0000-000000000001') from quien where k = 'CON';
select pg_temp.como('CON');
set local role authenticated;
select is(pg_temp.pasan(), '', 'un token sin número de sesión, tampoco');
reset role;
-- Salir borra la sesión; el token ya emitido no alcanza.
select pg_temp.como('CON', 'c0000000-0000-0000-0000-000000000001');
select isnt(app.permiso_plan_vigente(), null, 'antes de salir, vale');
delete from auth.sessions where id = 'c0000000-0000-0000-0000-000000000001';
select is(app.permiso_plan_vigente(), null, 'al salir deja de valer, aunque el token siga vigente');
-- Perder el rol lo cierra: no revive al recuperarlo.
insert into auth.sessions (id, user_id) select 'c0000000-0000-0000-0000-000000000001', id from quien where k = 'CON';
update app.usuario_rol set rol = 'AUX' where user_id = 'a0000000-0000-0000-0000-00000000000c';
update app.usuario_rol set rol = 'CON' where user_id = 'a0000000-0000-0000-0000-00000000000c';
select is(app.permiso_plan_vigente(), null, 'ni al perder el rol y recuperarlo');
select pg_temp.como('CON', 'c0000000-0000-0000-0000-000000000001');
set local role authenticated;
reset role;
select pg_temp.permiso('OTRO');
select pg_temp.permiso('ADM');
select pg_temp.como('CON');
set local role authenticated;
select is(pg_temp.pasan(), '', 'con el permiso de otra persona');
reset role;
select pg_temp.como('AUX');
set local role authenticated;
select is((select count(*)::int from llamadas where pg_temp.err(q) not like '42501%'), 0, 'otro rol: la auxiliar no llega ni con permiso ajeno');
reset role;
-- Quien tenía permiso y deja de ser Contabilidad.
update app.usuario_rol set rol = 'AUX' where user_id = 'a0000000-0000-0000-0000-00000000000e';
select pg_temp.como('OTRO');
set local role authenticated;
select is((select count(*)::int from llamadas where pg_temp.err(q) not like '42501%'), 0, 'un permiso abierto no sirve al cambiar de rol');
reset role;
select is((select count(*)::int from app.plan_cuentas where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 4, 'nada se creó');
select is(app.huella_plan('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('b')),
          app.huella_plan('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('v0')), 'ni cambió el borrador');

-- Ninguna función pública que escriba un plan queda fuera (las de partes siguientes tienen que pasar por aquí).
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute')
  and p.prosrc ~* '(insert into|update|delete from) +app\.(plan_cuentas|cuenta|plan_equivalencia)\M'
  and p.prosrc !~ 'app\.(bloquear_plan|exigir_permiso_plan)\('$$, 'toda función que escribe el plan exige el permiso');

-- ============================================================ cerrar antes, y la bitácora
select pg_temp.como('ADM');
set local role authenticated;
select lives_ok($$select public.renombrar_cuenta(pg_temp.cta('v1', '41'), 'Hojas de ruta', null)$$, 'con su permiso, sí');
select public.cerrar_permiso_plan();
select is(pg_temp.err($$select public.renombrar_cuenta(pg_temp.cta('v1', '41'), 'Otro', null)$$) like 'P0001 clave_plan:%', true, 'cerrado antes de tiempo, ya no');
reset role;
select pg_temp.permiso('CON');
select pg_temp.vencer();
select pg_temp.como('CON');
set local role authenticated;
select public.cerrar_permiso_plan();
reset role;
select is((select string_agg(distinct cierre, ',' order by cierre) from app.permiso_plan), 'cerrado,vencido', 'queda cómo terminó cada uno');
select is((select count(*)::int from app.audit_log where tabla = 'permiso_plan' and accion = 'INSERT' and actor = 'a0000000-0000-0000-0000-00000000000c' and rol = 'CON'), 4,
  'otorgar queda a nombre de la persona');
select ok((select count(*) from app.audit_log where tabla = 'permiso_plan' and accion = 'UPDATE' and despues ->> 'cierre' = 'cerrado') >= 1
  and (select count(*) from app.audit_log where tabla = 'permiso_plan' and accion = 'UPDATE' and despues ->> 'cierre' = 'vencido') >= 1,
  'cerrar y vencer, también');
select throws_ok($$delete from app.permiso_plan$$, 'P0001', null, 'y no se borra');

-- ============================================================ borrador: quitar cuentas
select pg_temp.permiso('ADM');
select pg_temp.como('ADM');
set local role authenticated;
select throws_like($$select public.quitar_cuenta(pg_temp.cta('b', '4'))$$, '%tiene cuentas dentro%', 'un grupo con cuentas no se quita');
select lives_ok($$select public.quitar_cuenta(pg_temp.cta('b', '41'))$$, 'una de detalle, sí');
select lives_ok($$select public.quitar_cuenta(pg_temp.cta('b', '4'))$$, 'y después su grupo');
select throws_like($$select public.quitar_cuenta(pg_temp.cta('v1', '41'))$$, '%se apaga%', 'en un plan activo no se quita');
select public.cerrar_permiso_plan();
reset role;

-- ============================================================ un plan a mano se activa sin cambiar los libros del anterior
select pg_temp.como('ADM');
select public.abrir_gestion(2027);
select app.crear_asiento('2027-06-10', 'ingreso', 'cobro', '[{"cuenta":"11","debe":100},{"cuenta":"41","haber":100}]');
create temp table antes as select a.id, a.fecha, a.glosa, l.n, l.cuenta_id, l.debe, l.haber from app.asiento a join app.asiento_linea l on l.asiento_id = a.id;
insert into ids values ('huella', md5(app.huella_plan('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('v1')))::uuid);
select pg_temp.permiso('CON');
select pg_temp.como('CON');
set local role authenticated;
insert into ids values ('mano', public.crear_plan('mano', 'A mano'));
select lives_ok($$
  select public.agregar_cuenta(pg_temp.v('mano'), '1', 'Activo', 'deudora', 'activo', false, false, 'BOB', null);
  select public.agregar_cuenta(pg_temp.v('mano'), '11', 'Caja', 'deudora', 'activo', true, false, 'BOB', 'Disponibilidades');
  select public.agregar_cuenta(pg_temp.v('mano'), '4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB', null);
  select public.agregar_cuenta(pg_temp.v('mano'), '41', 'Hojas', 'acreedora', 'ingreso', true, false, 'BOB', null)$$, 'se llena a mano desde las clases');
select lives_ok($$select public.activar_plan(pg_temp.v('mano'), '2027-07-01')$$, 'y se activa el primer día de un mes');
reset role;
select is_empty($$(select * from antes except select a.id, a.fecha, a.glosa, l.n, l.cuenta_id, l.debe, l.haber from app.asiento a join app.asiento_linea l on l.asiento_id = a.id)
  union all (select a.id, a.fecha, a.glosa, l.n, l.cuenta_id, l.debe, l.haber from app.asiento a join app.asiento_linea l on l.asiento_id = a.id except select * from antes)$$,
  'los asientos anteriores no cambian');
select is(md5(app.huella_plan('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('v1')))::uuid, pg_temp.v('huella'), 'ni las cuentas del plan anterior');

-- ============================================================ otra organización
select pg_temp.como('B');
set local role authenticated;
select throws_like($$select public.copiar_plan('x', 'X')$$, '%empieza uno vacío%', 'sin plan activo no hay qué copiar, y no se ve el ajeno');
select lives_ok($$select public.crear_plan('x', 'X')$$, 'su carga inicial no pide contraseña aunque otra organización tenga plan');
reset role;

-- ============================================================ activar un plan incompleto se avisa, no solo por reglas, cajas y deudas
select pg_temp.como('B');
set local role authenticated;
insert into ids values ('bv', public.crear_plan('bv', 'Plan B'));
select public.importar_plan_cuentas(pg_temp.v('bv'), '[
  {"codigo":"1","nombre":"Activo","naturaleza":"deudora","clase":"activo","imputable":false},
  {"codigo":"13","nombre":"Equipos","naturaleza":"deudora","clase":"activo","imputable":true},
  {"codigo":"14","nombre":"Depreciación acumulada","naturaleza":"acreedora","clase":"activo","imputable":true},
  {"codigo":"4","nombre":"Ingresos","naturaleza":"acreedora","clase":"ingreso","imputable":false},
  {"codigo":"41","nombre":"Sobrantes de caja","naturaleza":"acreedora","clase":"ingreso","imputable":true},
  {"codigo":"6","nombre":"Gastos","naturaleza":"deudora","clase":"gasto","imputable":false},
  {"codigo":"61","nombre":"Depreciación","naturaleza":"deudora","clase":"gasto","imputable":true},
  {"codigo":"62","nombre":"Faltantes de caja","naturaleza":"deudora","clase":"gasto","imputable":true}
]'::jsonb, true);
select public.activar_plan(pg_temp.v('bv'), '2027-01-01');
reset role;
insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios, cuenta_activo, cuenta_gasto, cuenta_acumulada)
  values ('bbbbbbbb-0000-0000-0000-000000000001', 'EQ', 'Equipos', true, 5, '13', '61', '14');
insert into app.cierre_config (org_id, cuenta_faltante, cuenta_sobrante) values ('bbbbbbbb-0000-0000-0000-000000000001', '62', '41');
select pg_temp.permiso('B');
select pg_temp.como('B');
set local role authenticated;
insert into ids values ('bc', public.copiar_plan('bc', 'Copia B'));
select is(public.sin_resolver_plan(pg_temp.v('bc')) -> 'otras', '[]'::jsonb, 'la copia completa no deja nada sin cuenta');
select public.quitar_cuenta(pg_temp.cta('bc', '14'));
select public.quitar_cuenta(pg_temp.cta('bc', '62'));
create temp table otras as select x ->> 'cuenta' as cuenta, x ->> 'usos' as usos from jsonb_array_elements(public.sin_resolver_plan(pg_temp.v('bc')) -> 'otras') x;
select is((select string_agg(cuenta, ',' order by cuenta) from otras), '14,62', 'faltan la de depreciación acumulada y la de faltantes');
select ok((select usos like '%activos fijos de «Equipos»%' from otras where cuenta = '14'), 'y dice que la usan los activos fijos');
select ok((select usos like '%arqueo de caja%' from otras where cuenta = '62'), 'y que la otra la usa el arqueo');
select is(jsonb_array_length(public.activar_plan(pg_temp.v('bc'), '2027-07-01') -> 'otras'), 2, 'activar también lo devuelve');
reset role;

select * from finish();
rollback;
