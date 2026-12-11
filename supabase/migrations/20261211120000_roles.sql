-- ROL-01: roles ADM/CON/AUX con cuentas personales y permisos en servidor (DEC-03, DEC-10).
--
-- Bootstrap del primer ADM (no hay endpoint): lo hace DEV una sola vez con service role / SQL directo:
--   1) crear el usuario en Supabase Auth (cuenta personal);
--   2) insert into app.org (nombre) values ('...') returning id;
--   3) insert into app.usuario_rol (org_id, user_id, rol) values ('<org>', '<auth.users.id>', 'ADM');
-- Desde ahí el ADM asigna roles con public.asignar_rol. Los demás usuarios se crean en Auth (SEG-01).

-- Habilitación de roles por concepto vivirá en CAT-01 (concepto.roles_habilitados, con constraint que limita AUX a ciertas naturalezas);
-- el control grueso queda como app.exigir_rol(...) en cada RPC.

-- Trazabilidad: quién creó/desactivó cada fila (sin on delete: el historial no se pierde).
alter table app.usuario_rol
  add column creado_por uuid references auth.users (id),
  add column desactivado_at timestamptz,
  add column desactivado_por uuid references auth.users (id),
  add constraint usuario_rol_desactivado_coherente check (activo = (desactivado_at is null));

-- Asigna o cambia el rol de un usuario en la org del ADM. Historial: se desactiva la fila previa, nunca se borra.
create function public.asignar_rol(p_user_id uuid, p_rol app.rol) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_actual app.usuario_rol;
begin
  perform app.exigir_rol('ADM');
  v_org := app.org_actual();

  -- Bloquea los ADM activos de la org: evita que dos llamadas concurrentes dejen la org sin ADM.
  perform 1 from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo for update;
  -- El llamador pudo ser degradado mientras esperaba el lock.
  perform app.exigir_rol('ADM');

  -- Anti-captura: solo usuarios sin historial, o cuya última membresía fue de esta org. Un único error para no filtrar existencia.
  if not exists (select 1 from auth.users u where u.id = p_user_id)
     or (
       exists (select 1 from app.usuario_rol ur where ur.user_id = p_user_id)
       and (select ur.org_id from app.usuario_rol ur where ur.user_id = p_user_id
            order by ur.created_at desc limit 1) <> v_org
     ) then
    raise exception 'usuario no disponible' using errcode = 'P0002';
  end if;

  select * into v_actual from app.usuario_rol ur where ur.user_id = p_user_id and ur.activo;
  if found then
    if v_actual.rol = p_rol then
      return;
    end if;
    if v_actual.rol = 'ADM' and (
      select count(*) from app.usuario_rol ur where ur.org_id = v_org and ur.rol = 'ADM' and ur.activo
    ) = 1 then
      raise exception 'no se puede quitar el último ADM de la organización' using errcode = 'P0001';
    end if;
    update app.usuario_rol set activo = false, desactivado_at = now(), desactivado_por = auth.uid()
    where id = v_actual.id;
  end if;

  -- clock_timestamp: orden estable del historial aunque haya varias filas en la misma transacción.
  insert into app.usuario_rol (org_id, user_id, rol, creado_por, created_at)
  values (v_org, p_user_id, p_rol, auth.uid(), clock_timestamp());
end $$;
revoke execute on function public.asignar_rol(uuid, app.rol) from public, anon;
grant execute on function public.asignar_rol(uuid, app.rol) to authenticated;

-- Desactiva la membresía activa de un usuario de la org del ADM (la fila queda como historial).
create function public.desactivar_usuario(p_user_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_actual app.usuario_rol;
begin
  perform app.exigir_rol('ADM');
  v_org := app.org_actual();

  perform 1 from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo for update;
  -- El llamador pudo ser degradado mientras esperaba el lock.
  perform app.exigir_rol('ADM');

  select * into v_actual from app.usuario_rol ur
  where ur.user_id = p_user_id and ur.org_id = v_org and ur.activo;
  if not found then
    raise exception 'sin membresía activa en la organización' using errcode = 'P0002';
  end if;

  if v_actual.rol = 'ADM' and (
    select count(*) from app.usuario_rol ur where ur.org_id = v_org and ur.rol = 'ADM' and ur.activo
  ) = 1 then
    raise exception 'no se puede desactivar al último ADM de la organización' using errcode = 'P0001';
  end if;

  update app.usuario_rol set activo = false, desactivado_at = now(), desactivado_por = auth.uid()
  where id = v_actual.id;
end $$;
revoke execute on function public.desactivar_usuario(uuid) from public, anon;
grant execute on function public.desactivar_usuario(uuid) to authenticated;
