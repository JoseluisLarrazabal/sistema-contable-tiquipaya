-- Fichas (PR #140, Anett): fecha de nacimiento y tipo de ingreso de la persona; doble herramienta y número de móvil del vehículo (ID-05);
-- apellidos, celular y C.I. del usuario. El ahorro habitual del alta sigue en app.ahorro_habitual (AHO-06): no hay columna nueva.
-- Las funciones se parchan sobre su definición vigente y los parámetros nuevos van al final con valor por omisión: quien llama como antes no cambia.

-- Cambia el texto exacto (cada par debe aparecer una vez) y vuelve a crear la función. Con parámetros nuevos hay que borrar la firma anterior:
-- eso lo pide p_recrear, y los permisos se repiten después.
create function pg_temp.parchar_ficha(p_f regprocedure, p_recrear boolean, variadic p text[]) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
begin
  for i in 1 .. array_length(p, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p[i], ''))) <> length(p[i]) then
      raise exception '% cambió: revisar la migración de fichas (%)', p_f, p[i];
    end if;
    v_def := replace(v_def, p[i], p[i + 1]);
  end loop;
  if p_recrear then execute 'drop function ' || p_f; end if;
  execute v_def;
end $$;

-- ---------------------------------------------------------------- columnas
alter table app.persona
  add column if not exists fecha_nacimiento date check (fecha_nacimiento >= date '1900-01-01'),
  add column if not exists tipo_ingreso text check (btrim(tipo_ingreso) <> '' and length(tipo_ingreso) <= 60);
alter table app.vehiculo
  add column if not exists es_doble boolean not null default false,
  add column if not exists nro_movil text check (nro_movil ~ '^[1-9][0-9]{0,5}$'); -- solo dígitos, sin ceros delante: 777, 0777 y «Móvil 777» no conviven
do $$ begin alter table app.vehiculo add constraint vehiculo_movil_solo_radio check (nro_movil is null or modalidad = 'radio_movil'); exception when duplicate_object then null; end $$;
-- ID-05: el número no se repite entre los vehículos activos.
create unique index if not exists vehiculo_movil_unico on app.vehiculo (org_id, nro_movil) where baja_fecha is null;

-- El mensaje para quien lo escribe; la restricción de la columna es el respaldo.
create function app.nro_movil(p text) returns text language plpgsql immutable set search_path = '' as $$
declare
  v text := nullif(btrim(p), '');
begin
  if v !~ '^[1-9][0-9]{0,5}$' then
    raise exception 'el número de móvil va solo en números, sin ceros a la izquierda' using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke execute on function app.nro_movil(text) from public, anon, authenticated;

select pg_temp.parchar_ficha('app.mensaje_restriccion(text)', false,
  'when ''titular_sin_solape''', 'when ''vehiculo_movil_unico'' then ''ese número de móvil ya está en otro vehículo activo''
    when ''titular_sin_solape''');

-- ---------------------------------------------------------------- quién ve la fecha de nacimiento
-- Los que hoy ven el documento completo en pantalla: Administración y Contabilidad. Delegado y fiscalización no, tampoco por la vista o la API.
create function app.ve_nacimiento(p_rol app.rol) returns boolean language sql immutable set search_path = '' as
$$ select p_rol in ('ADM', 'CON') $$;
revoke execute on function app.ve_nacimiento(app.rol) from public, anon;
grant execute on function app.ve_nacimiento(app.rol) to authenticated; -- la usan las vistas, que corren como quien consulta

drop view if exists public.v_personas;
create view public.v_personas with (security_invoker = true) as
select p.id, p.codigo, p.nombre, p.documento, p.tipo, p.telefono, p.es_proveedor, p.es_trabajador, p.es_cliente,
       exists (select 1 from app.afiliacion a where a.org_id = p.org_id and a.persona_id = p.id and a.vigente_hasta is null) as es_socio, p.subcuenta, p.direccion,
       p.tipo_ingreso,
       case when app.ve_nacimiento((select app.rol_actual())) then p.fecha_nacimiento end as fecha_nacimiento
from app.persona p;

create or replace view public.v_vehiculos with (security_invoker = true) as
select v.id, v.codigo, v.modalidad, v.linea_id, l.nombre as linea_nombre, v.baja_fecha, vp.placa as placa_actual,
       t.persona_id as titular_id, p.codigo as titular_codigo, p.nombre as titular_nombre, v.anio, v.nota, v.es_doble, v.nro_movil
from app.vehiculo v
left join app.linea l on l.org_id = v.org_id and l.id = v.linea_id
left join app.vehiculo_placa vp on vp.org_id = v.org_id and vp.vehiculo_id = v.id and vp.vigente_hasta is null
left join app.titularidad t on t.org_id = v.org_id and t.vehiculo_id = v.id and t.vigente_hasta is null
left join app.persona p on p.org_id = t.org_id and p.id = t.persona_id;

-- La bitácora de personas la ven también el delegado y fiscalización: sin la fecha de nacimiento, ni por la vista ni por la consulta.
create or replace view public.v_bitacora with (security_invoker = true) as
select id, org_id, tabla, registro_id, accion, actor, rol,
       case when app.ve_nacimiento((select app.rol_actual())) then antes else antes - 'fecha_nacimiento' end as antes,
       case when app.ve_nacimiento((select app.rol_actual())) then despues else despues - 'fecha_nacimiento' end as despues,
       motivo, autorizado_por, created_at
from app.audit_log;

select pg_temp.parchar_ficha('app.bitacora_fila(uuid, text, jsonb, app.audit_log)', false,
  'where not (k.k = any (c_ocultos))',
  'where not (k.k = any (c_ocultos)) and (k.k <> ''fecha_nacimiento'' or coalesce(app.ve_nacimiento(app.rol_actual()), false))');

select pg_temp.parchar_ficha('app.bitacora_campo(text)', false,
  '(''zona_horaria'', ''Zona horaria''),',
  '(''zona_horaria'', ''Zona horaria''), (''fecha_nacimiento'', ''Fecha de nacimiento''), (''tipo_ingreso'', ''Tipo de ingreso''), (''es_doble'', ''Doble herramienta''), (''nro_movil'', ''Número de móvil''), (''primer_apellido'', ''Primer apellido''), (''segundo_apellido'', ''Segundo apellido''), (''celular'', ''Celular''), (''ci'', ''C.I.''),');

-- La ventanilla también busca por número de móvil («777» o «móvil 777»), entre los vehículos activos; usa vehiculo_movil_unico.
select pg_temp.parchar_ficha('public.buscar_socios(text)', false,
  '  v_cod_like text;', '  v_cod_like text;
  v_movil text := substring(lower(btrim(p_texto)) from ''^(?:m[oó]vil\s*)?([1-9][0-9]{0,5})$'');',
  '  uno as (', '  por_movil as (
    select ti.persona_id, v.id, null::text, null::boolean, ''movil''::text, 0
    from app.vehiculo v
    cross join lateral (select t.persona_id from app.titularidad t where t.org_id = v_org and t.vehiculo_id = v.id order by t.vigente_desde desc limit 1) ti
    where v_movil is not null and v.org_id = v_org and v.nro_movil = v_movil and v.baja_fecha is null
  ),
  uno as (',
  'from cand c order by', 'from (select * from cand union all select * from por_movil) c order by',
  'length(v_t) < 3 then', 'length(v_t) < 3 and v_movil is null then');

-- ---------------------------------------------------------------- persona
-- En fecha y tipo de ingreso: null deja el dato como está; '' lo borra (por eso la fecha entra como texto AAAA-MM-DD).
select pg_temp.parchar_ficha('public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, text)', true,
  'p_direccion text DEFAULT NULL::text)', 'p_direccion text DEFAULT NULL::text, p_fecha_nacimiento text DEFAULT NULL::text, p_tipo_ingreso text DEFAULT NULL::text)',
  '  v_c text;' || chr(10), '  v_c text;' || chr(10)
    || '  v_ing text := app.obl_texto(to_jsonb(p_tipo_ingreso), ''el tipo de ingreso'', 60, false);' || chr(10)
    || '  v_nac date;' || chr(10),
  '  if p_id is null then', '  if nullif(btrim(p_fecha_nacimiento), '''') is not null then
    if p_fecha_nacimiento !~ ''^\d{4}-\d{2}-\d{2}$'' or not pg_input_is_valid(p_fecha_nacimiento, ''date'') then
      raise exception ''la fecha de nacimiento no es válida'' using errcode = ''P0001'';
    end if;
    v_nac := p_fecha_nacimiento::date;
    if v_nac < date ''1900-01-01'' or v_nac > app.hoy() then
      raise exception ''la fecha de nacimiento no es válida'' using errcode = ''P0001'';
    end if;
  end if;
  if p_id is null then',
  'es_cliente, direccion)', 'es_cliente, direccion, fecha_nacimiento, tipo_ingreso)',
  'coalesce(p_es_cliente, false), v_dir)', 'coalesce(p_es_cliente, false), v_dir, v_nac, v_ing)',
  'direccion = case when p_direccion is null then direccion else v_dir end',
  'direccion = case when p_direccion is null then direccion else v_dir end,
      fecha_nacimiento = case when p_fecha_nacimiento is null then fecha_nacimiento else v_nac end,
      tipo_ingreso = case when p_tipo_ingreso is null then tipo_ingreso else v_ing end');
revoke all on function public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, text, text, text) from public, anon;
grant execute on function public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, text, text, text) to authenticated;

select pg_temp.parchar_ficha('public.registrar_persona_con_ahorro(text, text, text, text, text, text, numeric)', true,
  'p_ahorro numeric)', 'p_ahorro numeric, p_fecha_nacimiento text DEFAULT NULL::text, p_tipo_ingreso text DEFAULT NULL::text)',
  'p_direccion => p_direccion);', 'p_direccion => p_direccion, p_fecha_nacimiento => p_fecha_nacimiento, p_tipo_ingreso => p_tipo_ingreso);');
revoke all on function public.registrar_persona_con_ahorro(text, text, text, text, text, text, numeric, text, text) from public, anon;
grant execute on function public.registrar_persona_con_ahorro(text, text, text, text, text, text, numeric, text, text) to authenticated;

-- ---------------------------------------------------------------- vehículo
select pg_temp.parchar_ficha('public.registrar_vehiculo(text, text, uuid, text, uuid, date, integer, text)', true,
  'p_nota text DEFAULT NULL::text)', 'p_nota text DEFAULT NULL::text, p_es_doble boolean DEFAULT NULL::boolean, p_nro_movil text DEFAULT NULL::text)',
  '  if v_placa is null then', '  if nullif(btrim(p_nro_movil), '''') is not null and p_modalidad <> ''radio_movil'' then
    raise exception ''el número de móvil es solo para radio móvil'' using errcode = ''P0001'';
  end if;
  if v_placa is null then',
  'modalidad, anio, nota)', 'modalidad, anio, nota, es_doble, nro_movil)',
  '''la nota'', 500, false))', '''la nota'', 500, false), coalesce(p_es_doble, false), app.nro_movil(p_nro_movil))');
revoke all on function public.registrar_vehiculo(text, text, uuid, text, uuid, date, integer, text, boolean, text) from public, anon;
grant execute on function public.registrar_vehiculo(text, text, uuid, text, uuid, date, integer, text, boolean, text) to authenticated;

-- Al dejar de ser radio móvil el número se quita solo.
select pg_temp.parchar_ficha('public.guardar_vehiculo(uuid, text, uuid, text, integer, text)', true,
  'p_nota text DEFAULT NULL::text)', 'p_nota text DEFAULT NULL::text, p_es_doble boolean DEFAULT NULL::boolean, p_nro_movil text DEFAULT NULL::text)',
  'perform app.fijar_contexto_auditoria(null);', 'if nullif(btrim(p_nro_movil), '''') is not null
     and coalesce(p_modalidad, (select x.modalidad from app.vehiculo x where x.id = p_id and x.org_id = v_org)) <> ''radio_movil'' then
    raise exception ''el número de móvil es solo para radio móvil'' using errcode = ''P0001'';
  end if;
  perform app.fijar_contexto_auditoria(null);',
  'anio = nullif(coalesce(p_anio, anio), 0),', 'anio = nullif(coalesce(p_anio, anio), 0), es_doble = coalesce(p_es_doble, es_doble),
    nro_movil = case when coalesce(p_modalidad, modalidad) <> ''radio_movil'' then null when p_nro_movil is null then nro_movil
                     else app.nro_movil(p_nro_movil) end,');
revoke all on function public.guardar_vehiculo(uuid, text, uuid, text, integer, text, boolean, text) from public, anon;
grant execute on function public.guardar_vehiculo(uuid, text, uuid, text, integer, text, boolean, text) to authenticated;

-- ---------------------------------------------------------------- usuario
alter table app.usuario_rol
  add column primer_apellido text check (length(primer_apellido) between 1 and 80),
  add column segundo_apellido text check (length(segundo_apellido) between 1 and 80),
  add column celular text check (length(celular) between 1 and 30),
  add column ci text check (length(ci) between 1 and 30);

-- El nombre que se imprime: «Nombre para firmar» y el primer apellido, salvo que ya lo traiga (sin mirar mayúsculas, tildes ni signos).
create or replace function app.nombre_de(p_org uuid, p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select case
    when r.nombre is null or r.primer_apellido is null then r.nombre
    when position(' ' || regexp_replace(lower(extensions.unaccent(r.primer_apellido)), '[^a-z0-9]+', ' ', 'g') || ' '
               in ' ' || regexp_replace(lower(extensions.unaccent(r.nombre)), '[^a-z0-9]+', ' ', 'g') || ' ') > 0 then r.nombre
    else r.nombre || ' ' || r.primer_apellido end
  from app.usuario_rol r where r.org_id = p_org and r.user_id = p_user
  order by r.activo desc, r.created_at desc, r.id limit 1
$$;

-- Un cambio de rol o una reactivación crea otra membresía: los datos la siguen tal cual están guardados (no el nombre ya compuesto).
create or replace function app.usuario_rol_hereda_nombre() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v app.usuario_rol%rowtype;
begin
  select r.* into v from app.usuario_rol r where r.org_id = new.org_id and r.user_id = new.user_id
  order by r.activo desc, r.created_at desc, r.id limit 1;
  new.nombre := coalesce(new.nombre, v.nombre);
  new.primer_apellido := coalesce(new.primer_apellido, v.primer_apellido);
  new.segundo_apellido := coalesce(new.segundo_apellido, v.segundo_apellido);
  new.celular := coalesce(new.celular, v.celular);
  new.ci := coalesce(new.ci, v.ci);
  return new;
end $$;

-- La firma del delegado en su propia caja sale igual que las demás.
select pg_temp.parchar_ficha('app.arqueo_conteo_json(uuid, uuid)', false,
  'then min(r.nombre) end', 'then min(app.nombre_de(r.org_id, r.user_id)) end');

-- Quién lleva cada caja (Configuración › Cajas): el mismo nombre completo que se imprime.
select pg_temp.parchar_ficha('public.usuarios_de_caja()', false,
  'r.rol::text end, r.nombre', 'r.rol::text end, app.nombre_de(v_org, r.user_id)');

-- Nombre: null o '' lo quitan, como antes. Los demás: null los deja como están; '' los quita.
drop function public.guardar_nombre_usuario(uuid, text);
create function public.guardar_nombre_usuario(p_user_id uuid, p_nombre text, p_primer_apellido text default null,
  p_segundo_apellido text default null, p_celular text default null, p_ci text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_nombre text;
  v_pa text;
  v_sa text;
  v_cel text;
  v_ci text;
begin
  perform app.exigir_rol('ADM');
  v_nombre := app.obl_texto(to_jsonb(p_nombre), 'El nombre', 80, false);
  v_pa := app.obl_texto(to_jsonb(p_primer_apellido), 'El primer apellido', 80, false);
  v_sa := app.obl_texto(to_jsonb(p_segundo_apellido), 'El segundo apellido', 80, false);
  v_cel := app.obl_texto(to_jsonb(p_celular), 'El celular', 30, false);
  v_ci := app.obl_texto(to_jsonb(p_ci), 'El C.I.', 30, false);
  select r.id into v_id from app.usuario_rol r where r.org_id = v_org and r.user_id = p_user_id
  order by r.activo desc, r.created_at desc, r.id limit 1;
  if v_id is null then
    raise exception 'Ese usuario no es de esta organización.' using errcode = 'P0002';
  end if;
  update app.usuario_rol set nombre = v_nombre,
    primer_apellido = case when p_primer_apellido is null then primer_apellido else v_pa end,
    segundo_apellido = case when p_segundo_apellido is null then segundo_apellido else v_sa end,
    celular = case when p_celular is null then celular else v_cel end,
    ci = case when p_ci is null then ci else v_ci end
  where id = v_id;
end $$;
revoke execute on function public.guardar_nombre_usuario(uuid, text, text, text, text, text) from public, anon;
grant execute on function public.guardar_nombre_usuario(uuid, text, text, text, text, text) to authenticated;

-- La lista de usuarios (solo ADM): cambia lo que devuelve, así que se crea de nuevo. firma = lo que sale impreso.
drop function public.listar_usuarios();
create function public.listar_usuarios()
returns table (user_id uuid, correo text, rol app.rol, activo boolean, alta timestamptz, desactivado_at timestamptz, nombre text,
               primer_apellido text, segundo_apellido text, celular text, ci text, firma text)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid;
begin
  perform app.exigir_rol('ADM');
  v_org := app.org_actual();
  return query
    select t.user_id, t.correo, t.rol, t.activo, t.alta, t.desactivado_at, t.nombre,
           t.primer_apellido, t.segundo_apellido, t.celular, t.ci, app.nombre_de(v_org, t.user_id)
    from (
      select distinct on (ur.user_id) ur.user_id, u.email::text as correo, ur.rol, ur.activo, ur.desactivado_at, ur.nombre,
             ur.primer_apellido, ur.segundo_apellido, ur.celular, ur.ci,
             (select min(x.created_at) from app.usuario_rol x where x.org_id = v_org and x.user_id = ur.user_id) as alta
      from app.usuario_rol ur
      join auth.users u on u.id = ur.user_id
      where ur.org_id = v_org
      order by ur.user_id, ur.created_at desc, ur.id
    ) t
    order by t.activo desc, t.correo;
end $$;
revoke execute on function public.listar_usuarios() from public, anon;
grant execute on function public.listar_usuarios() to authenticated;

drop function pg_temp.parchar_ficha(regprocedure, boolean, text[]);
notify pgrst, 'reload schema';
