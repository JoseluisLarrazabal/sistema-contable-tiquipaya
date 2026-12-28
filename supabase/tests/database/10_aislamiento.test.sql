begin;
select plan(27);

-- Datos: dos orgs; en A un ADM, un CON y un AUX; en B un ADM; un usuario sin membresía.
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('c0000000-0000-0000-0000-00000000000e', 'nadie@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (id, org_id, user_id, rol) values
  ('11111111-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('11111111-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('11111111-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('22222222-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

-- Guardas genéricas (como superusuario): protegen también las migraciones futuras.
select is_empty(
  $$select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'app' and c.relkind in ('r', 'p') and not c.relrowsecurity$$,
  'toda tabla de app tiene RLS');
select is_empty(
  $$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('app', 'public') and p.prosecdef
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
      and not coalesce(p.proconfig, '{}') @> array['search_path=""']$$,
  'toda función SECURITY DEFINER fija search_path vacío');
select is_empty(
  $$select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'v'
      and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
      and not exists (select 1 from unnest(coalesce(c.reloptions, '{}')) o
                      where o like 'security\_invoker=%'
                        and lower(split_part(o, '=', 2)) in ('true', 'on', '1', 'yes'))$$,
  'toda vista de public es security_invoker');
select is_empty(
  $$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('app', 'public')
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
      and (has_function_privilege('anon', p.oid, 'execute')
           or has_function_privilege('public', p.oid, 'execute'))$$,
  'ninguna función de app/public es ejecutable por anon ni public');
select is_empty(
  $$select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname in ('app', 'public') and c.relkind in ('r', 'p', 'v', 'm', 'S')
      and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
      and (case when c.relkind = 'S'
             then has_sequence_privilege('anon', c.oid, 'select,usage,update')
             else has_table_privilege('anon', c.oid, 'select,insert,update,delete,truncate,references,trigger') end)$$,
  'anon no tiene ningún privilegio sobre tablas, vistas ni secuencias de app/public');
select is_empty(
  $$select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind in ('r', 'p', 'm')
      and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')$$,
  'public no contiene tablas ni vistas materializadas (las tablas viven en app)');
select is_empty(
  $$select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname in ('app', 'public') and c.relkind in ('r', 'p', 'v', 'm')
      and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
      and has_table_privilege('authenticated', c.oid, 'insert,update,delete,truncate,references,trigger')$$,
  'authenticated no escribe en tablas ni vistas (solo vía RPC SECURITY DEFINER)');
select is_empty(
  $$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
      -- La tasa del BCB la registra el servidor sin usuario: la org llega de la sesión que él comprobó. Excepción solo mientras nadie más la ejecute (227).
      and not (p.proname = 'registrar_tasa_bcb' and not has_function_privilege('authenticated', p.oid, 'execute'))
      and exists (select 1 from unnest(p.proargnames) with ordinality a(nombre, i)
                  where a.nombre ilike '%org%'
                    and coalesce(p.proargmodes[a.i], 'i') in ('i', 'b', 'v'))$$,
  'ninguna función de public recibe la org como argumento (sale de auth.uid())');

-- Usuario A (ADM de la org A).
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select results_eq($$select org_id, org_nombre, rol::text from public.mi_contexto()$$,
  $$values ('aaaaaaaa-0000-0000-0000-000000000001'::uuid, 'Org A', 'ADM')$$,
  'ADM A: mi_contexto devuelve solo su org y rol');
select results_eq($$select count(*)::int from public.v_usuarios_org$$, array[3],
  'ADM A: v_usuarios_org lista solo las 3 membresías de su org');
select is_empty($$select 1 from public.v_usuarios_org where id = '22222222-0000-0000-0000-000000000001'$$,
  'ADM A: el id de una membresía de B no devuelve nada en la vista');
select is_empty($$select 1 from app.usuario_rol where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'$$,
  'ADM A: no ve usuario_rol de B');
select is_empty($$select 1 from app.org where id = 'bbbbbbbb-0000-0000-0000-000000000001'$$,
  'ADM A: no ve la org B');
select throws_ok($$insert into app.org (nombre) values ('x')$$, '42501', null, 'authenticated no inserta en app.org');
select throws_ok($$update app.org set nombre = 'x'$$, '42501', null, 'authenticated no actualiza app.org');
select throws_ok($$delete from app.org$$, '42501', null, 'authenticated no borra de app.org');
select throws_ok($$insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000e', 'ADM')$$,
  '42501', null, 'authenticated no inserta en app.usuario_rol');
select throws_ok($$update app.usuario_rol set rol = 'ADM'$$, '42501', null, 'authenticated no actualiza app.usuario_rol');
select throws_ok($$delete from app.usuario_rol$$, '42501', null, 'authenticated no borra de app.usuario_rol');

-- Usuario B.
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select results_eq($$select org_nombre from public.mi_contexto()$$, array['Org B'], 'ADM B: ve solo Org B');
select results_eq($$select count(*)::int from public.v_usuarios_org$$, array[1], 'ADM B: la vista lista solo su membresía');

-- CON y AUX de A: contexto sí, vista no.
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select is_empty($$select 1 from public.v_usuarios_org$$, 'CON A: v_usuarios_org vacía');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select is_empty($$select 1 from public.v_usuarios_org$$, 'AUX A: v_usuarios_org vacía');
select results_eq($$select rol::text from public.mi_contexto()$$, array['AUX'], 'AUX A: mi_contexto devuelve su rol');

-- Sin membresía.
set local request.jwt.claims = '{"sub":"c0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select throws_ok($$select * from public.mi_contexto()$$, '42501', null, 'sin membresía: mi_contexto falla');

-- anon.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.mi_contexto()$$, '42501', null, 'anon no ejecuta mi_contexto');
select throws_ok($$select * from public.v_usuarios_org$$, '42501', null, 'anon no lee v_usuarios_org');

select * from finish();
rollback;
