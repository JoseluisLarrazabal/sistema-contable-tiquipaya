begin;
select plan(31);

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

-- Fondo de B: id real capturado como dueño.
set local role authenticated;
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select lives_ok($$select public.guardar_centro_costo('FB', 'Fondo B', '2026-01-01')$$, 'B crea su fondo');
reset role;
create temp table b_fondo as select id from app.centro_costo where org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
grant select on b_fondo to authenticated;

set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select lives_ok($$select public.guardar_centro_costo('F01', 'Fondo uno', '2026-01-01')$$, 'CON crea fondo');
select results_eq($$select codigo, nombre, vigente_desde::text, vigente_hasta from public.v_centros_costo$$,
  $$values ('F01', 'Fondo uno', '2026-01-01', null::date)$$, 'solo ve el de su org');
select lives_ok($$select public.guardar_centro_costo('F01', 'Fondo uno renombrado')$$, 'renombra por código');
select lives_ok($$select public.guardar_centro_costo('F01', 'Fondo uno', '2026-01-01')$$, 'idempotente con la misma vigencia');
select throws_ok($$select public.guardar_centro_costo('F01', 'x', '2026-02-01')$$, 'P0001', null, 'el inicio de vigencia no cambia');
select throws_ok($$select public.guardar_centro_costo('F02', 'Nuevo sin fecha')$$, 'P0001', null, 'fondo nuevo exige vigencia');
select throws_ok($$select public.guardar_centro_costo('F 2', 'x', '2026-01-01')$$, 'P0001', null, 'código inválido');
select throws_ok($$select public.guardar_centro_costo('F02', ' ', '2026-01-01')$$, 'P0001', null, 'nombre vacío');

-- Vía SQL directo el código y el inicio tampoco cambian.
reset role;
select throws_ok($$update app.centro_costo set codigo = 'ZZ' where codigo = 'F01' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$, 'P0001', null, 'código inmutable');
select throws_ok($$update app.centro_costo set vigente_hasta = '2025-12-31' where codigo = 'F01' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$, '23514', null, 'vigente_hasta < desde rechazado por constraint');
select throws_ok($$update app.centro_costo set vigente_hasta = 'infinity' where codigo = 'F01' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$, '23514', null, 'vigente_hasta infinito rechazado por constraint');
select throws_ok($$insert into app.centro_costo (org_id, codigo, nombre, vigente_desde) values ('aaaaaaaa-0000-0000-0000-000000000001', 'FI', 'x', '-infinity')$$, '23514', null, 'vigente_desde infinito rechazado por constraint');
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';

select throws_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), '2025-12-31', 'x')$$, 'P0001', null, 'cierre anterior al inicio');
select throws_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), '2026-06-30', '')$$, 'P0001', null, 'cierre sin motivo');
select throws_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), null, 'x')$$, 'P0001', null, 'cierre sin fecha');
select lives_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), '2026-06-30', 'proyecto terminado')$$, 'cierra con motivo');
select lives_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), '2026-03-31', 'acortar')$$, 'sí se acorta un cierre ya puesto');
select throws_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), '2025-12-31', 'acortar de más')$$, 'P0001', null, 'acortar no baja de vigente_desde');
select throws_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), 'infinity', 'x')$$, 'P0001', null, 'cierre infinito rechazado');
select throws_ok($$select public.guardar_centro_costo('F03', 'x', 'infinity')$$, 'P0001', null, 'inicio infinito rechazado');
select throws_ok($$select public.guardar_centro_costo('F03', 'x', '-infinity')$$, 'P0001', null, 'inicio -infinity rechazado');
select lives_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'F01'), '2026-12-31', 'prórroga')$$, 'sí se extiende');
select throws_ok($$select public.cerrar_centro_costo((select id from b_fondo), '2026-06-30', 'x')$$, 'P0002', null, 'fondo de otra org (id real de B)');
select throws_ok($$select public.cerrar_centro_costo('00000000-0000-0000-0000-000000000000', '2026-06-30', 'x')$$, 'P0002', null, 'fondo inexistente');
reset role;
select results_eq($$select motivo, antes ->> 'vigente_hasta', despues ->> 'vigente_hasta' from app.audit_log
  where tabla = 'centro_costo' and accion = 'UPDATE' and motivo = 'proyecto terminado'$$,
  $$values ('proyecto terminado', null::text, '2026-06-30')$$, 'el cierre queda en bitácora con motivo');

-- AUX lee pero no escribe; anon nada.
set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select results_eq($$select count(*)::int from public.v_centros_costo$$, array[1], 'AUX ve los fondos de su org');
select throws_ok($$select public.guardar_centro_costo('F09', 'x', '2026-01-01')$$, '42501', null, 'AUX no crea fondos');
select throws_ok($$select public.cerrar_centro_costo((select id from b_fondo), '2026-06-30', 'x')$$, '42501', null, 'AUX no cierra fondos');
set local role anon;
select throws_ok($$select public.guardar_centro_costo('F09', 'x', '2026-01-01')$$, '42501', null, 'anon no ejecuta RPC');
select throws_ok($$select count(*) from public.v_centros_costo$$, '42501', null, 'anon no lee fondos');

select * from finish();
rollback;
