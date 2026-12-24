begin;
select plan(15);
-- DEV-03: el servidor anota los fallos técnicos y solo ADM los lee.
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'adm@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');

select ok(not has_function_privilege('anon', 'public.registrar_error(text, text)', 'execute'), 'anon no anota errores');
select ok(not has_function_privilege('authenticated', 'public.registrar_error(text, text)', 'execute'), 'un usuario tampoco');
select ok(not has_table_privilege('authenticated', 'app.error_sistema', 'select'), 'ni lee la tabla');
select ok(not has_function_privilege('anon', 'public.errores_sistema()', 'execute'), 'anon no los consulta');

set local role service_role;
select lives_ok($$select public.registrar_error('/cobrar', 'cobro: 57014 pid 1500123')$$, 'el servidor anota un error');
select lives_ok($$select public.registrar_error('/cobrar', 'cobro: 57014 pid 1730456')$$, 'y otra vez el mismo');
select public.registrar_error('/socios/[id]', 'navegador: error #310'), public.registrar_error('/socios/[id]', 'navegador: error #441');
select public.registrar_error('/caja', 'cobro: 57014 pid 1500123');
select public.registrar_error(null, repeat('x', 5000)), public.registrar_error('/caja', '  '), public.registrar_error('/caja', null);
reset role;
select is((select count(*)::int from app.error_sistema), 5, 'una fila por error distinto; lo vacío no se anota');
select is((select max(length(mensaje)) from app.error_sistema), 1000, 'el texto largo se corta');

set local role service_role;
select count(public.registrar_error('/x', 'inventado ' || translate(n::text, '0123456789', 'abcdefghij'))) from generate_series(1, 1010) n;
reset role;
select is((select count(*)::int from app.error_sistema), 1000, 'con tope: salen los más viejos');
delete from app.error_sistema where ruta = '/x';
set local role service_role;
select public.registrar_error('/cobrar', 'cobro: 57014 pid 1500123'), public.registrar_error('/cobrar', 'cobro: 57014 pid 1730456');
select public.registrar_error('/socios/[id]', 'navegador: error #310'), public.registrar_error('/socios/[id]', 'navegador: error #441'), public.registrar_error('/caja', 'cobro: 57014');
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select is((select veces from public.errores_sistema() where ruta = '/cobrar'), 2, 'ADM ve cuántas veces pasó');
select is((select mensaje from public.errores_sistema() where ruta = '/cobrar'), 'cobro: 57014 pid 1730456', 'con el último texto');
select is((select count(*)::int from public.errores_sistema() where ruta = '/socios/[id]'), 2, 'un código corto distinto es otro error');
select is((select veces from public.errores_sistema() where ruta = '/caja'), 1, 'en otra pantalla es otro error');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select throws_ok('select * from public.errores_sistema()', '42501', null, 'la contadora no los ve');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-0000000000ff","role":"authenticated"}';
select throws_ok('select * from public.errores_sistema()', '42501', null, 'ni quien no tiene rol');
select * from finish();
rollback;
