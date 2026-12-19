begin;
select plan(15);

-- Base sin organizaciones ni ADM (producción no trae la org del seed; aquí se vacía dentro de la transacción): el arranque crea la org y al primer ADM.
delete from app.usuario_rol;
delete from app.org;
insert into auth.users (id, email) values
  ('e0000000-0000-0000-0000-00000000000a', 'inicial@test.local'),
  ('e0000000-0000-0000-0000-00000000000b', 'segundo@test.local'),
  ('e0000000-0000-0000-0000-00000000000c', 'tercero@test.local');

select ok(not has_function_privilege('anon', 'public.crear_adm_inicial(text, uuid)', 'execute'), 'anon no ejecuta el arranque');
select ok(not has_function_privilege('authenticated', 'public.crear_adm_inicial(text, uuid)', 'execute'), 'authenticated tampoco');
select ok(has_function_privilege('service_role', 'public.crear_adm_inicial(text, uuid)', 'execute'), 'service_role sí');

select is((select count(*)::int from app.org), 0, 'punto de partida: sin organizaciones');
select throws_ok($$select public.crear_adm_inicial('  ', 'e0000000-0000-0000-0000-00000000000a')$$, 'P0001', 'falta el nombre de la organización', 'sin organización hace falta el nombre');
select throws_ok($$select public.crear_adm_inicial('Org', '99999999-0000-0000-0000-000000000000')$$, 'P0002', 'el usuario no existe en Auth', 'el usuario debe existir');

select lives_ok($$select public.crear_adm_inicial(' Org inicial ', 'e0000000-0000-0000-0000-00000000000a')$$, 'arranque sobre base vacía');
select is((select nombre from app.org), 'Org inicial', 'crea la organización');
select is((select rol::text from app.usuario_rol where user_id = 'e0000000-0000-0000-0000-00000000000a' and activo), 'ADM', 'primer ADM');
select throws_ok($$select public.crear_adm_inicial('Otra', 'e0000000-0000-0000-0000-00000000000b')$$, 'P0001', 'ya hay un administrador: el arranque solo sirve en una base vacía', 'se niega si ya hay un ADM');
select is((select count(*)::int from app.org), 1, 'no creó otra organización');

-- Una org sin ADM (creada a mano): el ADM entra a ella, no se crea otra.
delete from app.usuario_rol;
select lives_ok($$select public.crear_adm_inicial(null, 'e0000000-0000-0000-0000-00000000000b')$$, 'con una org existente no pide nombre');
select is((select count(*)::int from app.org), 1, 'y usa la que había');

-- Dos orgs sin ADM: ambiguo, se niega.
delete from app.usuario_rol;
insert into app.org (nombre) values ('Segunda');
select throws_ok($$select public.crear_adm_inicial(null, 'e0000000-0000-0000-0000-00000000000c')$$, 'P0001', null, 'con dos organizaciones no adivina');

-- Un usuario con sesión no lo ejecuta, aunque tuviera el permiso.
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select throws_ok($$select public.crear_adm_inicial(null, 'e0000000-0000-0000-0000-00000000000c')$$, '42501', 'solo el arranque con la clave de servicio', 'con auth.uid() no corre');

select * from finish();
rollback;
