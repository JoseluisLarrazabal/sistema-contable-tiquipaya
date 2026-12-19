-- CFG-01c: lecturas y auditoría para las pantallas de usuarios y de plan de cuentas. No cambia reglas de negocio:
-- el rol, la última ADM y la anticaptura siguen en asignar_rol y desactivar_usuario.

-- Usuarios de la organización con su correo (auth.users no se expone a la Data API). Solo ADM, y solo la propia org.
-- Una fila por persona: su última membresía (activa, o la última si está desactivada) y la fecha de su primer alta aquí.
create function public.listar_usuarios()
returns table (user_id uuid, correo text, rol app.rol, activo boolean, alta timestamptz, desactivado_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid;
begin
  perform app.exigir_rol('ADM');
  v_org := app.org_actual();
  return query
    select t.user_id, t.correo, t.rol, t.activo, t.alta, t.desactivado_at
    from (
      select distinct on (ur.user_id) ur.user_id, u.email::text as correo, ur.rol, ur.activo, ur.desactivado_at,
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

-- Deja constancia de un restablecimiento de contraseña (el cambio ocurre en Auth, fuera de la base). Nunca recibe la contraseña.
-- p_exito = false registra el intento que falló. Solo sobre personas con membresía activa en la org del ADM.
-- Va con tabla 'usuario_rol', así CON no la ve en la bitácora (la policy oculta esa tabla).
create function public.registrar_clave_usuario(p_user_id uuid, p_exito boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_mem uuid;
begin
  perform app.exigir_rol('ADM');
  v_org := app.org_actual();
  select ur.id into v_mem from app.usuario_rol ur where ur.org_id = v_org and ur.user_id = p_user_id and ur.activo;
  if v_mem is null then
    raise exception 'sin membresía activa en la organización' using errcode = 'P0002';
  end if;
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, despues)
  values (v_org, 'usuario_rol', v_mem::text,
          case when p_exito then 'CLAVE_RESTABLECIDA' else 'CLAVE_RESTABLECER_FALLIDO' end,
          auth.uid(), app.rol_actual(), jsonb_build_object('user_id', p_user_id));
end $$;
revoke execute on function public.registrar_clave_usuario(uuid, boolean) from public, anon;
grant execute on function public.registrar_clave_usuario(uuid, boolean) to authenticated;

-- Cuántas cuentas tiene cada plan, para la lista de planes (v_cuentas pasaría del tope de filas de la API con un plan completo).
create view public.v_planes_cuentas with (security_invoker = true) as
  select plan_id, count(*)::int as cuentas, (count(*) filter (where imputable))::int as imputables
  from app.cuenta group by plan_id;
revoke all on public.v_planes_cuentas from public, anon, authenticated;
grant select on public.v_planes_cuentas to authenticated;

-- Arranque de una base vacía (scripts/crear-adm-inicial.mjs): crea la organización, si no hay ninguna, y deja al primer ADM.
-- La ejecuta solo la clave de servicio: ni anon ni un usuario con sesión (ni siquiera un ADM). Se niega si ya hay un ADM activo,
-- así que con la clave filtrada no sirve para agregar administradores a un sistema en marcha. Va en public porque app no se expone en la API.
create function public.crear_adm_inicial(p_nombre text, p_user_id uuid) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_n int;
begin
  if auth.uid() is not null then
    raise exception 'solo el arranque con la clave de servicio' using errcode = '42501';
  end if;
  -- Dos arranques a la vez no pueden dejar dos ADM iniciales.
  perform pg_advisory_xact_lock(hashtextextended('adm_inicial', 0));
  if exists (select 1 from app.usuario_rol ur where ur.rol = 'ADM' and ur.activo) then
    raise exception 'ya hay un administrador: el arranque solo sirve en una base vacía' using errcode = 'P0001';
  end if;
  if not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception 'el usuario no existe en Auth' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.usuario_rol ur where ur.user_id = p_user_id) then
    raise exception 'ese usuario ya tiene historial en una organización' using errcode = 'P0001';
  end if;
  select count(*) into v_n from app.org;
  if v_n > 1 then
    raise exception 'hay más de una organización sin administrador: el arranque no sabe a cuál asignarlo' using errcode = 'P0001';
  elsif v_n = 1 then
    select o.id into v_org from app.org o;
  else
    if coalesce(btrim(p_nombre), '') = '' then
      raise exception 'falta el nombre de la organización' using errcode = 'P0001';
    end if;
    insert into app.org (nombre) values (btrim(p_nombre)) returning id into v_org;
  end if;
  insert into app.usuario_rol (org_id, user_id, rol, creado_por) values (v_org, p_user_id, 'ADM', p_user_id);
  return v_org;
end $$;
revoke execute on function public.crear_adm_inicial(text, uuid) from public, anon, authenticated;
grant execute on function public.crear_adm_inicial(text, uuid) to service_role;
