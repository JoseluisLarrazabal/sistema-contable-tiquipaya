begin;
select plan(17);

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

set local role authenticated;
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select lives_ok($$select public.configurar_serie('HR', 'Hoja de ruta', 18705)$$, 'ADM configura HR con número inicial');
select lives_ok($$select public.configurar_serie(c, c, 0) from unnest(array['AH','MV','EG','IN','TR']) c$$, 'ADM configura el resto de series');
select results_eq($$select count(*)::int from public.v_series$$, array[6], 'seis series');
select lives_ok($$select public.configurar_serie('HR', 'Hoja de ruta', 18700)$$, 'sin números emitidos se puede corregir el inicial');
select lives_ok($$select public.configurar_serie('HR', 'Hoja de ruta', 18705)$$, 'se restablece 18705');

-- siguiente_numero no es ejecutable por authenticated.
select throws_ok($$select app.siguiente_numero('HR', '2000-01-01')$$, '42501', null, 'authenticated no ejecuta siguiente_numero');

-- Secuencial sin saltos (como dueño, con el JWT de A).
reset role;
select results_eq($$select app.siguiente_numero('HR', app.hoy()) from generate_series(1, 20)$$,
  $$select generate_series(18706, 18725)::bigint$$, 'HR continúa 18706..18725 sin saltos');
select results_eq($$select app.siguiente_numero('AH', app.hoy())$$, array[1::bigint], 'AH empieza en 1');
select throws_ok($$select app.siguiente_numero('ZZ', app.hoy())$$, 'P0002', null, 'serie desconocida');

-- Un rollback del llamador devuelve el número.
-- (subtransacción dentro de un DO: un savepoint de nivel superior borraría el estado de pgTAP)
select lives_ok($$do $t$
declare a bigint; b bigint;
begin
  begin
    a := app.siguiente_numero('AH', app.hoy());
    raise exception 'deshacer' using errcode = 'P0099';
  exception when sqlstate 'P0099' then null;
  end;
  b := app.siguiente_numero('AH', app.hoy());
  if a is distinct from b then raise exception 'número no devuelto: % vs %', a, b; end if;
end $t$ $$, 'tras rollback el siguiente número se repite (sin hueco)');

-- Org B no ve la serie de A (serie HR solo existe en A).
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select throws_ok($$select app.siguiente_numero('HR', app.hoy())$$, 'P0002', null, 'org B no obtiene números de una serie de A');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

set local role authenticated;
select throws_ok($$select public.configurar_serie('HR', 'Hoja de ruta', 100)$$, 'P0001', null, 'no se baja el último con números emitidos');
select throws_ok($$select public.configurar_serie('HR', 'Hoja de ruta', 30000)$$, 'P0001', 'serie en uso: el correlativo no se modifica', 'tampoco se sube con números emitidos');

-- Otros roles y orgs.
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select throws_ok($$select public.configurar_serie('HR', 'x', 40000)$$, 'P0001', 'serie en uso: el correlativo no se modifica', 'CON configura series (ROL-04): pasa el permiso');
set local request.jwt.claims = '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select throws_ok($$select public.configurar_serie('HR', 'x', 40000)$$, '42501', null, 'AUX no configura series');
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is_empty($$select 1 from public.v_series$$, 'ADM B no ve series de A');
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok($$select * from public.v_series$$, '42501', null, 'anon no lee v_series');

select * from finish();
rollback;
