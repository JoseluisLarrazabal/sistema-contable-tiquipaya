begin;
select plan(13);

-- SEG-02: las descargas quedan en la bitácora, y la bitácora no la borra ni el administrador.
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;
grant select on quien to authenticated;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.probar(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.filas() returns jsonb language sql as $$
  select coalesce(jsonb_agg(f - array['id', 'fecha', 'hora']), '[]') from jsonb_array_elements(public.bitacora() -> 'filas') f where f ->> 'objeto' = 'archivo de Excel' $$;

grant execute on all functions in schema pg_temp to authenticated;

set local role authenticated;
select pg_temp.como('FIS');
select lives_ok($$select public.registrar_descarga('kardex-vehiculo_1_2027.xlsx', 'Persona Ficticia')$$, 'quien solo mira también deja registro al descargar');
select pg_temp.como('AUX');
select matches(pg_temp.probar($$select public.registrar_descarga('x.xlsx')$$), '^42501', 'quien no descarga no registra');
select pg_temp.como('ADM');
select is(pg_temp.filas(), '[{"rol": "FIS", "accion": "Descargó", "modulo": "Sindicato y usuarios", "motivo": null, "objeto": "archivo de Excel", "usuario": "fis@test.local", "registro": "kardex-vehiculo_1_2027.xlsx", "cambios": [{"campo": "Archivo", "antes": null, "despues": "kardex-vehiculo_1_2027.xlsx"}, {"campo": "Detalle", "antes": null, "despues": "Persona Ficticia"}], "autorizado_por": null}]'::jsonb,
  'la bitácora dice quién, qué archivo y de quién');
select matches(pg_temp.probar($$select public.registrar_descarga('  ')$$), '^P0001', 'sin nombre de archivo no se registra');
select matches(pg_temp.probar(format('select public.registrar_descarga(%L)', repeat('x', 151))), '^P0001', 'ni con uno desmedido');

-- El administrador, con su sesión: ni borrar ni cambiar ni vaciar, ni la bitácora ni las descargas.
select matches(pg_temp.probar('delete from app.audit_log'), '^42501', 'ADM no borra la bitácora');
select matches(pg_temp.probar($$update app.audit_log set motivo = 'x'$$), '^42501', 'ni la cambia');
select matches(pg_temp.probar('truncate app.audit_log'), '^42501', 'ni la vacía');
select matches(pg_temp.probar('delete from app.descarga'), '^42501', 'ADM no borra las descargas');
select pg_temp.como('ADM-B');
select is(pg_temp.filas(), '[]'::jsonb, 'otra organización no las ve');

reset role;
select isnt(pg_temp.probar('delete from app.descarga'), 'ok', 'ni el dueño de la base borra una descarga');
select matches(pg_temp.probar('truncate app.descarga'), '^42501', 'ni las vacía');
select is((select count(*)::int from app.descarga), 1, 'sigue ahí');

select * from finish();
rollback;
