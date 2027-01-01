begin;
select plan(12);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- Caja: el nombre de la persona (usuario_rol.nombre) en los movimientos, en usuarios_de_caja y en el arqueo; el correo solo si no lo tiene.
insert into auth.users (id, email, raw_user_meta_data) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local', '{}'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local', '{"nombre": "Nombre falsificado"}'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local', '{}'),
  ('a0000000-0000-0000-0000-00000000000f', 'ven-a@test.local', '{}');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM', 'Ada Admin'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON', 'Carla Contadora'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX', null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000f', 'VEN', 'Vito Delegado');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
select pg_temp.como('a');
select public.abrir_gestion(y) from generate_series(2025, extract(year from app.hoy('aaaaaaaa-0000-0000-0000-000000000001'))::int + 1) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingreso', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp);
select public.configurar_serie('HR', 'HR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');

create function pg_temp.ingreso(p_clave text) returns void language sql as $$
  select app.registrar_operacion(jsonb_build_object('sentido', 'entrada', 'caja', 'ING', 'idempotency_key', p_clave,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 10))), true);
$$;
select pg_temp.como('c');
select pg_temp.ingreso('k-con');
select pg_temp.como('d');
select pg_temp.ingreso('k-aux');
select public.asignar_caja('a0000000-0000-0000-0000-00000000000d', 'ingresos', 'BOB', 'ING') from (select pg_temp.como('a')) x;

create temp table k as select id from app.caja where codigo = 'ING';
grant select on k to authenticated;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;
select pg_temp.como('c');
select is((select string_agg(usuario, ',' order by usuario) from public.movimientos_caja((select id from k))), 'aux-a@test.local,Carla Contadora',
  'movimientos: el nombre registrado (nunca el de los metadatos); sin nombre, el correo');
select is((select string_agg(email || '=' || coalesce(nombre, '-'), ',' order by email) from public.usuarios_de_caja()),
  'adm-a@test.local=Ada Admin,aux-a@test.local=-,con-a@test.local=Carla Contadora,ven-a@test.local=Vito Delegado', 'usuarios_de_caja trae el nombre');
select pg_temp.como('f');
select is((select string_agg(email || '=' || coalesce(rol, '-'), ',') from public.usuarios_de_caja()), 'aux-a@test.local=-',
  'el delegado sigue viendo solo a quien lleva una caja, sin roles');
select pg_temp.como('d');
select throws_ok('select * from public.usuarios_de_caja()', '42501', null, 'la auxiliar sigue sin listar usuarios');
select lives_ok(format('select * from public.movimientos_caja(%L)', (select id from k)), 'pero sí ve los movimientos de la caja que tiene asignada');
reset role;
select ok(not has_function_privilege('anon', 'public.usuarios_de_caja()', 'execute'), 'anon no ejecuta usuarios_de_caja');
select ok(has_function_privilege('authenticated', 'public.usuarios_de_caja()', 'execute'), 'authenticated sí');

-- Arqueo con dos homónimas: se ve el nombre, pero lo movido se sigue sumando por persona.
update app.usuario_rol set nombre = 'Carla Contadora' where user_id = 'a0000000-0000-0000-0000-00000000000d';
select pg_temp.como('a');
select public.anular_recibos(array(select id from app.operacion where idempotency_key = 'k-aux'), 'Error ficticio');
create temp table c (j jsonb);
grant all on c to authenticated;
set local role authenticated;
select pg_temp.como('c');
insert into c select public.registrar_conteo('h1', (select id from k), '{}', 'Conteo ficticio');
select is((select string_agg((u ->> 'usuario') || ' +' || (u ->> 'entradas'), ', ' order by u ->> 'usuario', u ->> 'entradas') from c, jsonb_array_elements(c.j -> 'usuarios') u),
  'Ada Admin +0.00, Carla Contadora +10.00, Carla Contadora +10.00', 'dos homónimas son dos filas');
select is((select array[j ->> 'usuario', j -> 'anulaciones' -> 0 ->> 'usuario'] from c), array['Carla Contadora', 'Ada Admin'],
  'quién contó y quién anuló, por su nombre');
select is((select string_agg(usuario, ',') from public.arqueos_anteriores((select id from k))), 'Carla Contadora', 'historial con nombre');
select public.preparar_ajuste('aj-h', (select (j ->> 'conteo_id')::uuid from c), 'Billete faltante', 'Acta ficticia');
select is((select public.arqueo_detalle((j ->> 'conteo_id')::uuid) -> 'ajuste' ->> 'preparado_por' from c), 'Carla Contadora', 'quién preparó el ajuste');
select public.cerrar_arqueo((select (j ->> 'conteo_id')::uuid from c), 'Falta ficticia');
select is((select public.arqueo_detalle((j ->> 'conteo_id')::uuid) -> 'cierre' ->> 'cerrado_por' from c), 'Carla Contadora', 'quién cerró');
reset role;

select * from finish();
rollback;
