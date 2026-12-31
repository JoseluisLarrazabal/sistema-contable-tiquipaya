-- AUD-01: consulta de la bitácora (public.bitacora y public.bitacora_opciones). La función salta la RLS (security definer): aquí se comprueba que ve exactamente lo mismo que
-- la política de app.audit_log (v_bitacora) para cada rol, que traduce lo que muestra y que pagina sin repetir ni perder filas.
begin;
select plan(84);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'sinrol-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000f', 'nuevo-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$ select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.sinrol() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
-- Una fila de la respuesta por su id, y la lista de ids que devuelve una consulta.
create function pg_temp.ids_de(j jsonb) returns bigint[] language sql as $$ select coalesce(array_agg((f ->> 'id')::bigint order by (f ->> 'id')::bigint desc), array[]::bigint[]) from jsonb_array_elements(j -> 'filas') f $$;
create function pg_temp.fila(j jsonb, p_id bigint) returns jsonb language sql as $$ select f from jsonb_array_elements(j -> 'filas') f where (f ->> 'id')::bigint = p_id $$;
grant execute on all functions in schema pg_temp to authenticated;

-- ============================================================ cambios reales hechos por las RPC de siempre
select pg_temp.adm();
select set_config('app.motivo', '', true);
select public.abrir_gestion(2026);
insert into ids select 'linea', public.guardar_linea('L1', 'Línea uno');
insert into ids select 'persona', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'veh', public.registrar_vehiculo('V1', 'hoja_ruta', (select v from ids where k = 'linea'), '1001AAA', (select v from ids where k = 'persona'), date '2026-01-05');
select public.guardar_linea('L1', 'Línea uno (renombrada)');
select public.asignar_rol('a0000000-0000-0000-0000-00000000000f', 'CON');
select pg_temp.admb();
insert into ids select 'lineab', public.guardar_linea('LB', 'Línea de la otra organización');
select pg_temp.con();
insert into ids select 'linea2', public.guardar_linea('L2', 'Línea dos');
-- Acciones especiales (restablecer la clave) y un cambio hecho a las 23:30 de Bolivia (03:30 UTC del día siguiente), como lo registra la base.
select pg_temp.adm();
select public.registrar_clave_usuario('a0000000-0000-0000-0000-00000000000f', true);
select public.registrar_clave_usuario('a0000000-0000-0000-0000-00000000000f', false);
reset role;
insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, antes, despues, created_at)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'linea', 'nocturna', 'UPDATE', 'a0000000-0000-0000-0000-00000000000c', 'CON',
        '{"nombre": "Antes de la noche"}', '{"nombre": "Después de la noche"}', '2027-03-10 03:30:00+00');
select id as noche from app.audit_log where registro_id = 'nocturna' \gset
-- 130 cambios más para paginar.
insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, antes, despues, created_at)
select 'aaaaaaaa-0000-0000-0000-000000000001', 'linea', 'relleno-' || g, 'UPDATE', 'a0000000-0000-0000-0000-00000000000a', 'ADM',
       jsonb_build_object('nombre', 'Nombre ' || g), jsonb_build_object('nombre', 'Nombre ' || (g + 1)), '2027-04-01 15:00:00+00'::timestamptz + g * interval '1 minute'
from generate_series(1, 130) g;
select pg_temp.adm();

-- ============================================================ el catálogo de tablas: toda tabla auditada tiene módulo y nombre
select is_empty($$select t.tgrelid::regclass::text from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
  where t.tgname = 'auditar_ins_del' and n.nspname = 'app' and not exists (select 1 from app.bitacora_catalogo() k where k.tabla = c.relname)$$,
  'toda tabla con el disparador de auditoría tiene módulo y nombre en el catálogo (una tabla nueva sin comentario hace fallar esta prueba)');
select is_empty($$select k.tabla from app.bitacora_catalogo() k where not exists (select 1 from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
  where t.tgname = 'auditar_ins_del' and n.nspname = 'app' and c.relname = k.tabla)$$, 'y el catálogo no nombra tablas que no se auditen');
select is_empty($$select tabla from app.bitacora_catalogo() where modulo is null or nombre is null or cardinality(registro) = 0 or modulo = '' or nombre = ''$$, 'cada entrada con módulo, nombre y cómo identificar el registro');
select is_empty($$select k.tabla, r from app.bitacora_catalogo() k cross join unnest(k.registro) r
  where not exists (select 1 from information_schema.columns c where c.table_schema = 'app' and c.table_name = k.tabla and c.column_name = r)$$, 'las columnas que identifican el registro existen');
select is((select count(distinct modulo)::int from app.bitacora_catalogo()), 11, 'once módulos');
select ok((select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')) from unnest(array['public.bitacora(text, uuid, date, date, bigint, int)', 'public.bitacora_opciones()']) f),
  'las dos consultas: solo authenticated');
select is_empty($$select f from unnest(array['app.bitacora_catalogo()', 'app.bitacora_campo(text)', 'app.bitacora_texto(text)', 'app.bitacora_nombre(uuid, text, text)',
    'app.bitacora_valor(uuid, text, text, jsonb)', 'app.bitacora_fila(uuid, text, jsonb, app.audit_log)']) f where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')$$,
  'las ayudas internas no las ejecuta authenticated ni anon');

select ok(has_function_privilege('authenticated', 'app.bitacora_ocultas(app.rol)', 'execute') and not has_function_privilege('anon', 'app.bitacora_ocultas(app.rol)', 'execute'),
  'la lista de tablas ocultas la ejecuta authenticated (la usa la política); anon no');

-- ============================================================ acceso
select pg_temp.aux();
select matches(pg_temp.err($$select public.bitacora()$$), '^42501: ', 'AUX no consulta la bitácora');
select matches(pg_temp.err($$select public.bitacora_opciones()$$), '^42501: ', 'ni sus opciones');
select pg_temp.sinrol();
select matches(pg_temp.err($$select public.bitacora()$$), '^42501: ', 'sin rol, tampoco');
select pg_temp.admb();
select is((select count(*)::int from jsonb_array_elements(public.bitacora(null, null, null, null, null, 200) -> 'filas') f where f ->> 'objeto' = 'Categoría de transporte'), 1, 'el ADM de la otra organización ve su única línea');
select is_empty($$select 1 from jsonb_array_elements(public.bitacora(null, null, null, null, null, 200) -> 'filas') f where f ->> 'usuario' like '%-a@test.local'$$, 'y nada de la organización A');
select pg_temp.adm();

-- ============================================================ lo que ve cada rol es lo que deja ver la política de app.audit_log
-- La lectura directa va como authenticated: como dueño de las tablas no se aplicaría la política y la comparación no probaría nada.
set local role authenticated;
select pg_temp.adm();
create temp table directo_adm as select coalesce(array_agg(id order by id desc), array[]::bigint[]) ids from public.v_bitacora;
create temp table directo_adm_mod as select coalesce(array_agg(id order by id desc), array[]::bigint[]) ids from public.v_bitacora where tabla in ('org', 'usuario_rol');
select pg_temp.con();
create temp table directo_con as select coalesce(array_agg(id order by id desc), array[]::bigint[]) ids from public.v_bitacora;
create temp table directo_con_mod as select coalesce(array_agg(id order by id desc), array[]::bigint[]) ids from public.v_bitacora where tabla in ('org', 'usuario_rol');
reset role;
grant select on directo_adm, directo_con, directo_adm_mod, directo_con_mod to authenticated;
select pg_temp.adm();
select ok((select cardinality(ids) from directo_adm) between 150 and 199, 'el ADM tiene entre 150 y 199 cambios (cabe en una consulta de 200)');
select ok((select cardinality(ids) from directo_con) < (select cardinality(ids) from directo_adm), 'el CON ve menos que el ADM');
select is(pg_temp.ids_de(public.bitacora(null, null, null, null, null, 200)), (select ids from directo_adm), 'ADM: la consulta ve exactamente lo mismo que la política (v_bitacora)');
select pg_temp.con();
select is(pg_temp.ids_de(public.bitacora(null, null, null, null, null, 200)), (select ids from directo_con), 'CON: la consulta ve exactamente lo mismo que la política (v_bitacora)');
select is_empty($$select 1 from jsonb_array_elements(public.bitacora(null, null, null, null, null, 200) -> 'filas') f where f ->> 'objeto' = 'Rol de usuario'$$, 'CON no ve cambios de roles (los de personas sí: ROL-04)');
select is_empty($$select 1 from jsonb_array_elements(public.bitacora(null, null, null, null, null, 200) -> 'filas') f where f ->> 'accion' like '%contraseña%'$$, 'ni los restablecimientos de contraseña (son de usuario_rol)');
select pg_temp.adm();
select ok(exists (select 1 from jsonb_array_elements(public.bitacora(null, null, null, null, null, 200) -> 'filas') f where f ->> 'objeto' = 'Rol de usuario'), 'el ADM sí ve los roles');
select ok(exists (select 1 from jsonb_array_elements(public.bitacora(null, null, null, null, null, 200) -> 'filas') f where f ->> 'objeto' = 'Persona'), 'y las personas');
select is_empty($$select 1 from jsonb_array_elements(public.bitacora(null, null, null, null, null, 200) -> 'filas') f where f ->> 'registro' = 'Línea de la otra organización'
  or f ->> 'usuario' = 'adm-b@test.local'$$, 'el ADM de A no ve nada de la organización B');
select pg_temp.con();
select is(pg_temp.ids_de(public.bitacora('Sindicato y usuarios', null, null, null, null, 200)),
  (select ids from directo_con_mod), 'CON con el filtro de módulo «Sindicato y usuarios»: sin los roles que la política le oculta');
select pg_temp.adm();
select is(pg_temp.ids_de(public.bitacora('Sindicato y usuarios', null, null, null, null, 200)),
  (select ids from directo_adm_mod), 'y el ADM con el mismo filtro ve los roles también');

-- ============================================================ opciones de los filtros
select is(public.bitacora_opciones() -> 'modulos', '["Activos", "Bancos", "Cajas y recibos", "Conceptos y tarifas", "Contabilidad", "Cuentas por cobrar y por pagar", "Gestiones y calendario", "Inventario", "Plan de cuentas y fondos", "Sindicato y usuarios", "Socios y vehículos"]'::jsonb,
  'ADM: los módulos, ordenados');
select pg_temp.con();
select is(jsonb_array_length(public.bitacora_opciones() -> 'modulos'), 11, 'CON: los mismos módulos (en todos queda algo que ver)');
select ok(not exists (select 1 from jsonb_array_elements(public.bitacora_opciones() -> 'usuarios') u where u ->> 'nombre' = 'nuevo-a@test.local'), 'CON: usuarios con cambios que puede ver (el nuevo solo aparece en roles)');
select pg_temp.adm();
select ok(exists (select 1 from jsonb_array_elements(public.bitacora_opciones() -> 'usuarios') u where u ->> 'nombre' = 'adm-a@test.local'), 'ADM: aparece en los usuarios');
select ok(not exists (select 1 from jsonb_array_elements(public.bitacora_opciones() -> 'usuarios') u where u ->> 'nombre' = 'adm-b@test.local'), 'y no los de otra organización');
select is((select count(*)::int from jsonb_array_elements(public.bitacora_opciones() -> 'usuarios')), 2, 'los dos usuarios que hicieron cambios (el ADM y el CON)');

-- ============================================================ errores
select matches(pg_temp.err($$select public.bitacora(null, null, null, null, null, 0)$$), '^P0001: pide entre 1 y 200 filas por página', 'límite 0');
select matches(pg_temp.err($$select public.bitacora(null, null, null, null, null, 201)$$), '^P0001: pide entre 1 y 200 filas por página', 'límite 201');
select matches(pg_temp.err($$select public.bitacora(null, null, null, null, null, null)$$), '^P0001: pide entre 1 y 200 filas por página', 'límite nulo');
select matches(pg_temp.err($$select public.bitacora(null, null, '2027-04-02', '2027-04-01')$$), '^P0001: la fecha inicial 02/04/2027 es posterior a la final 01/04/2027', 'rango al revés');
select matches(pg_temp.err($$select public.bitacora('Inventado')$$), '^P0001: módulo desconocido: Inventado', 'módulo inexistente');
select matches(pg_temp.err($$select public.bitacora(null, null, 'infinity')$$), '^P0001: fecha inválida', 'fecha infinita');

-- ============================================================ el día en hora de Bolivia
select ok(pg_temp.fila(public.bitacora(null, null, '2027-03-09', '2027-03-09'), :noche) is not null, 'el cambio de las 23:30 del 9-mar (03:30 UTC del 10) cae en el 9 de marzo');
select ok(pg_temp.fila(public.bitacora(null, null, '2027-03-10', '2027-03-10'), :noche) is null, 'y no en el 10');
select is(pg_temp.fila(public.bitacora(null, null, '2027-03-09', '2027-03-10'), :noche) ->> 'fecha', '2027-03-09', 'su fecha en la respuesta es la de Bolivia');
select is(pg_temp.fila(public.bitacora(null, null, '2027-03-09', '2027-03-10'), :noche) ->> 'hora', '23:30:00', 'su hora, también');
select is(pg_temp.ids_de(public.bitacora(null, null, '2027-03-09', null, null, 200)) @> array[:noche::bigint], true, 'solo desde: incluye el día');
select is(pg_temp.ids_de(public.bitacora(null, null, null, '2027-03-08', null, 200)) @> array[:noche::bigint], false, 'solo hasta el 8: no lo incluye');
select is(pg_temp.ids_de(public.bitacora(null, null, '2027-04-01', '2027-04-01', null, 200)), (select array_agg(id order by id desc) from app.audit_log where registro_id like 'relleno-%'
  and (created_at at time zone 'America/La_Paz')::date = '2027-04-01'), 'un solo día: lo registrado ese día en Bolivia');

-- ============================================================ filtros
select is((select count(*)::int from jsonb_array_elements(public.bitacora('Socios y vehículos', null, null, null, null, 200) -> 'filas') f where f ->> 'modulo' <> 'Socios y vehículos'), 0, 'filtro por módulo: solo ese módulo');
select ok((select count(*)::int from jsonb_array_elements(public.bitacora('Socios y vehículos', null, null, null, null, 200) -> 'filas')) between 5 and 150, 'y tiene filas');
select is((select count(*)::int from jsonb_array_elements(public.bitacora('Gestiones y calendario', null, null, null, null, 200) -> 'filas') f where f ->> 'objeto' not in ('Gestión', 'Periodo', 'Parámetros de la gestión', 'Calendario de hojas')), 0, 'módulo de gestiones: solo gestiones, periodos y parámetros');
select is((select count(*)::int from jsonb_array_elements(public.bitacora(null, 'a0000000-0000-0000-0000-00000000000c', null, null, null, 200) -> 'filas') f where f ->> 'usuario' <> 'con-a@test.local'), 0, 'filtro por usuario: solo sus cambios');
select ok((select count(*)::int from jsonb_array_elements(public.bitacora(null, 'a0000000-0000-0000-0000-00000000000c', null, null, null, 200) -> 'filas')) between 2 and 5, 'el CON hizo la línea 2 y el cambio nocturno');
select is((select count(*)::int from jsonb_array_elements(public.bitacora('Socios y vehículos', 'a0000000-0000-0000-0000-00000000000c', null, null, null, 200) -> 'filas')), 2, 'módulo y usuario juntos: la línea 2 y el cambio nocturno');
select is(public.bitacora(null, gen_random_uuid()) -> 'filas', '[]'::jsonb, 'un usuario sin cambios: lista vacía');
select is(public.bitacora(null, gen_random_uuid()) ->> 'hay_mas', 'false', 'sin más páginas');
select is(public.bitacora(null, gen_random_uuid()) ->> 'siguiente', null, 'ni siguiente');

-- ============================================================ paginación por id
create temp table paginas (n int, j jsonb);
do $$
declare
  v_j jsonb;
  v_n int := 0;
  v_antes bigint := null;
begin
  loop
    v_n := v_n + 1;
    v_j := public.bitacora(null, null, null, null, v_antes, 50);
    insert into paginas values (v_n, v_j);
    exit when not (v_j ->> 'hay_mas')::boolean or v_n > 20;
    v_antes := (v_j ->> 'siguiente')::bigint;
  end loop;
end $$;
select is((select count(*)::int from paginas), 4, 'ADM: 150 y pico cambios, en páginas de 50: cuatro páginas');
select is((select jsonb_array_length(j -> 'filas') from paginas where n = 1), 50, 'la primera trae 50');
select is((select j ->> 'hay_mas' from paginas where n = 1), 'true', 'dice que hay más');
select is((select j ->> 'siguiente' from paginas where n = 1)::bigint, (select min((f ->> 'id')::bigint) from paginas p, jsonb_array_elements(p.j -> 'filas') f where p.n = 1), 'siguiente es el último id recibido');
select is((select j ->> 'hay_mas' from paginas where n = 4), 'false', 'la última dice que no hay más');
select is((select j ->> 'siguiente' from paginas where n = 4), null, 'y no trae siguiente');
select is((select array_agg((f ->> 'id')::bigint order by p.n, ordinality) from paginas p, jsonb_array_elements(p.j -> 'filas') with ordinality f (f, ordinality)), (select ids from directo_adm),
  'las páginas juntas, en orden, son todo lo que ve el ADM: sin repetir ni perder ninguna');
select is((select count(distinct (f ->> 'id'))::int from paginas p, jsonb_array_elements(p.j -> 'filas') f), (select cardinality(ids) from directo_adm), 'sin ids repetidos');
select is(public.bitacora(null, null, null, null, 1, 50) -> 'filas', '[]'::jsonb, 'antes del primer id: vacío');

-- ============================================================ lo que se muestra, en palabras
select pg_temp.adm();
create temp table fx as select pg_temp.ids_de(public.bitacora(null, null, null, null, null, 200)) ids, public.bitacora(null, null, null, null, null, 200) j;
select is((select f ->> 'accion' from jsonb_array_elements((select j -> 'filas' from fx)) f where f ->> 'objeto' = 'Categoría de transporte' and f ->> 'accion' = 'Creó' and f ->> 'registro' = 'L1 · Línea uno'), 'Creó', 'una línea creada: acción en palabras y el registro por su código y nombre');
select is((select string_agg(c ->> 'campo' || ': ' || coalesce(c ->> 'antes', '—') || ' → ' || coalesce(c ->> 'despues', '—'), '; ' order by c ->> 'campo')
  from jsonb_array_elements((select f -> 'cambios' from jsonb_array_elements((select j -> 'filas' from fx)) f where f ->> 'objeto' = 'Categoría de transporte' and f ->> 'accion' = 'Modificó' and f ->> 'registro' like 'L1%' limit 1)) c),
  'Nombre: Línea uno → Línea uno (renombrada)', 'una modificación lista solo el campo que cambió, con antes y después');
select is_empty($$select 1 from fx, jsonb_array_elements(fx.j -> 'filas') f, jsonb_array_elements(f -> 'cambios') c
  where c ->> 'campo' in ('Id', 'Org', 'Created at', 'Updated at', 'Creado por', 'Actualizado por', 'Activado por', 'Org id')
     or c ->> 'campo' ~ '_id$' or c ->> 'campo' ~ '^[a-z]+_[a-z]+$'$$, 'no se listan campos técnicos ni nombres de columna');
select is_empty($$select 1 from fx, jsonb_array_elements(fx.j -> 'filas') f, jsonb_array_elements(f -> 'cambios') c
  where coalesce(c ->> 'antes', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-' or coalesce(c ->> 'despues', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-'$$, 'ningún identificador interno sale como valor: se traducen a su nombre');
select is((select string_agg(c ->> 'despues', ',' order by c ->> 'campo') from jsonb_array_elements((select f -> 'cambios' from jsonb_array_elements((select j -> 'filas' from fx)) f
  where f ->> 'objeto' = 'Titular del vehículo' limit 1)) c where c ->> 'campo' in ('Persona', 'Vehículo')), 'Juan Pérez,1001 AAA', 'el titular del vehículo: persona y vehículo por su nombre y su placa');
select is((select string_agg(c ->> 'despues', ',' order by c ->> 'campo') from jsonb_array_elements((select f -> 'cambios' from jsonb_array_elements((select j -> 'filas' from fx)) f
  where f ->> 'objeto' = 'Rol de usuario' and f ->> 'registro' = 'nuevo-a@test.local' and f ->> 'accion' = 'Creó' limit 1)) c where c ->> 'campo' in ('Rol', 'Usuario')), 'Contabilidad,nuevo-a@test.local', 'el rol asignado: el usuario por su correo y el rol en palabras');
select is((select f ->> 'accion' from jsonb_array_elements((select j -> 'filas' from fx)) f where f ->> 'objeto' = 'Rol de usuario' and f ->> 'accion' like 'Restableció%' limit 1), 'Restableció la contraseña de', 'el restablecimiento de contraseña, en palabras');
select is((select f -> 'cambios' from jsonb_array_elements((select j -> 'filas' from fx)) f where f ->> 'accion' like 'Restableció%' limit 1), '[]'::jsonb, 'sin lista de cambios (no hay datos que mostrar)');
select ok(exists (select 1 from fx, jsonb_array_elements(fx.j -> 'filas') f where f ->> 'accion' like 'Intentó restablecer la contraseña%'), 'el intento fallido se distingue');
select is((select f ->> 'usuario' from jsonb_array_elements((select j -> 'filas' from fx)) f where (f ->> 'id')::bigint = :noche), 'con-a@test.local', 'el usuario sale con su correo');
select is((select f ->> 'rol' from jsonb_array_elements((select j -> 'filas' from fx)) f where (f ->> 'id')::bigint = :noche), 'CON', 'y su rol');
select is((select f ->> 'objeto' || '|' || (f ->> 'modulo') from jsonb_array_elements((select j -> 'filas' from fx)) f where (f ->> 'id')::bigint = :noche), 'Categoría de transporte|Socios y vehículos', 'el objeto y su módulo');
select is((select f -> 'cambios' -> 0 from jsonb_array_elements((select j -> 'filas' from fx)) f where (f ->> 'id')::bigint = :noche), '{"campo": "Nombre", "antes": "Antes de la noche", "despues": "Después de la noche"}'::jsonb, 'el cambio nocturno, en palabras');
select is((select string_agg(distinct f ->> 'accion', ',' order by f ->> 'accion') from jsonb_array_elements((select j -> 'filas' from fx)) f where f ->> 'objeto' = 'Categoría de transporte'), 'Creó,Modificó', 'las acciones de una línea');
select ok((select bool_and(f ->> 'modulo' <> 'Otros') from jsonb_array_elements((select j -> 'filas' from fx)) f), 'toda fila tiene su módulo');

-- ============================================================ solo lectura
select pg_temp.adm();
create temp table antes as select count(*) n, max(id) m from app.audit_log;
select public.bitacora(null, null, null, null, null, 200), public.bitacora_opciones();
select is((select (count(*), max(id)) from app.audit_log), (select (n, m) from antes), 'consultar la bitácora no escribe en la bitácora');
select is_empty($$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname in ('bitacora', 'bitacora_opciones') and p.provolatile <> 's'$$,
  'las dos funciones son STABLE');

-- ============================================================ un texto que solo parece fecha no rompe la consulta (la bitácora no se puede borrar)
select pg_temp.con();
select public.guardar_linea('L8', '2027-01-01Tarde de domingo'), public.guardar_linea('L9', '2027-02-30');
select lives_ok($$select public.bitacora()$$, 'la consulta sigue funcionando');
select is((select count(*)::int from jsonb_array_elements(public.bitacora() -> 'filas') f
           where f ->> 'registro' in ('L8 · 2027-01-01Tarde de domingo', 'L9 · 2027-02-30')), 2, 'y los muestra tal como se escribieron');

-- ============================================================ la política usa la lista de app.bitacora_ocultas y deja ver lo mismo que antes
-- Lo esperado se arma como dueño con la lista escrita a mano: la de la política anterior.
create temp table esperado as select
  (select array_agg(id order by id desc) from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001') adm,
  (select array_agg(id order by id desc) from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and tabla <> 'usuario_rol') con;
set local role authenticated;
select pg_temp.adm();
create temp table pol_adm as select array_agg(id order by id desc) ids from public.v_bitacora;
select pg_temp.con();
create temp table pol_con as select array_agg(id order by id desc) ids from public.v_bitacora;
select pg_temp.aux();
create temp table pol_aux as select count(*)::int n from public.v_bitacora;
reset role;
select is((select ids from pol_adm), (select adm from esperado), 'ADM: todo lo de su organización, como antes');
select is((select ids from pol_con), (select con from esperado), 'CON: sin roles (ROL-04: las personas ya las ve)');
select is((select n from pol_aux), 0, 'AUX: nada, como antes');
create or replace function app.bitacora_ocultas(p_rol app.rol) returns text[] language sql immutable set search_path = ''
as $$ select case when p_rol = 'CON' then array['usuario_rol', 'persona', 'linea'] else array[]::text[] end $$;
set local role authenticated;
select pg_temp.con();
create temp table pol_lista as select count(*)::int n from public.v_bitacora where tabla = 'linea';
reset role;
select is((select n from pol_lista), 0, 'una tabla que se agrega a la lista también la oculta la política: hay una sola lista');

select * from finish();
rollback;
