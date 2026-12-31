begin;
select plan(25);

-- Alta de un trabajador que todavía no está en el sistema: persona y periodo juntos, sin volverlo socio. Nombres e importes inventados.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-03-15'::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'),
  ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
-- Devuelve lo que responde el alta, o el error.
create function pg_temp.alta(p_nombre text, p_doc text, p_haber numeric default 3000, p_ingreso date default '2027-03-01', p_otro boolean default false)
returns text language plpgsql as $$
begin
  return public.registrar_trabajador_nuevo(p_nombre, p_doc, ' 70000000 ', p_ingreso, 'Portería', p_haber, p_otro)::text;
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.cuantos() returns text language sql as $$
  select (select count(*) from app.persona) || '/' || (select count(*) from app.trabajador) || '/' || (select count(*) from app.trabajador_contrato) $$;

-- ============================================================ quién
create function pg_temp.entra(p_rol text) returns text language plpgsql as $$
begin
  perform pg_temp.como(p_rol);
  return left(pg_temp.alta('Persona Prohibida', '999'), 5);
end $$;
select is(pg_temp.entra(rol), '42501', rol || ' no registra trabajadores') from quien where rol in ('AUX', 'SEC', 'VEN', 'FIS') order by rol;
select ok(not has_function_privilege('anon', 'public.registrar_trabajador_nuevo(text, text, text, date, text, numeric, boolean)', 'execute'), 'anon no la ejecuta');

-- ============================================================ alta completa
select pg_temp.como('CON');
select matches(pg_temp.alta('  Rosa   Ficticia ', '1.234.567 CB'), '"id"', 'alta completa');
select results_eq($$select nombre, documento, tipo, telefono, es_trabajador, es_cliente, es_proveedor from app.persona$$,
  $$values ('Rosa Ficticia', '1234567', 'natural', '70000000', true, false, false)$$, 'la persona: natural y marcada como trabajadora');
select results_eq($$select t.fecha_ingreso, c.desde, c.cargo, c.haber_basico from app.trabajador t join app.trabajador_contrato c on c.trabajador_id = t.id$$,
  $$values ('2027-03-01'::date, '2027-03-01'::date, 'Portería', 3000.00)$$, 'su periodo y su primer contrato');
select is((select count(*)::int from app.afiliacion) + (select count(*)::int from app.titularidad), 0, 'sin afiliación ni vehículo');
select is(public.trabajadores() -> 0 ->> 'telefono', '70000000', 'la ficha trae el teléfono');

-- ============================================================ no se duplica
select is(pg_temp.alta('Rosa Ficticia', '1234567'), format('{"existe": {"id": "%s", "nombre": "Rosa Ficticia"}}', (select id from app.persona)),
  'el segundo envío no crea otra: dice de quién es el C.I.');
select matches(pg_temp.alta('Otro Nombre', '1234567 LP', 100, '2027-03-01', true), '"existe"', 'el C.I. repetido manda aunque se confirme el nombre');
select matches(pg_temp.alta('rosa  ficticia', '7654321'), '"homonimo": "PER-0001"', 'mismo nombre y otro C.I.: avisa');
select is(pg_temp.cuantos(), '1/1/1', 'y ninguna de esas escribió nada');
select matches(pg_temp.alta('rosa ficticia', '7654321', 3000, '2027-03-01', true), '"id"', 'confirmado, sigue');
select is(pg_temp.cuantos(), '2/2/2', 'quedan las dos');

-- ============================================================ fallo a mitad: ni persona ni trabajador
select matches(pg_temp.alta('Luis Inventado', '555', -1), 'haber básico', 'haber inválido');
select matches(pg_temp.alta('Luis Inventado', '555', 3000, '1900-01-01'), 'fecha de ingreso', 'ingreso inválido');
select is(pg_temp.cuantos(), '2/2/2', 'sin persona huérfana');
select matches(pg_temp.alta('Luis Inventado', ' . '), 'C\.I\.', 'sin C.I. no hay alta');

-- ============================================================ no es socio
insert into app.linea (org_id, codigo, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'L1', 'Línea de prueba');
create temp table socio as select public.guardar_persona(null, 'S-001', 'Socio Ficticio', '888', 'natural') as id;
select public.afiliar((select id from socio), (select id from app.linea), '2027-01-01');
select is((select jsonb_agg(f ->> 'nombre') from jsonb_array_elements(public.lista_socios() -> 'filas') f), '["Socio Ficticio"]'::jsonb, 'no sale en la lista de socios');
select is((select jsonb_agg(f ->> 'nombre') from jsonb_array_elements(public.socios_sin_requisito('cuota_sindical') -> 'socios') f), '["Socio Ficticio"]'::jsonb,
  'ni entre los que deben la cuota');
select is((select es_socio from public.buscar_socios('1234567')), false, 'en la búsqueda sale como no socio');

-- Un socio que además trabaja: se le registra con la función de siempre, sin persona nueva.
select matches(pg_temp.alta('Socio Ficticio', '888'), '"existe"', 'su C.I. lo ofrece');
select lives_ok($$select public.registrar_trabajador((select id from socio), '2027-03-01', 'Portería', 3000)$$, 'y se registra como trabajador');

select * from finish();
rollback;
