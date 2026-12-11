-- ROL-01: roles ADM/CON/AUX con cuentas personales y permisos en servidor (DEC-03, DEC-10).
--
-- Bootstrap del primer ADM (no hay endpoint): lo hace DEV una sola vez con service role / SQL directo:
--   1) crear el usuario en Supabase Auth (cuenta personal);
--   2) insert into app.org (nombre) values ('...') returning id;
--   3) insert into app.usuario_rol (org_id, user_id, rol) values ('<org>', '<auth.users.id>', 'ADM');
-- Desde ahí el ADM asigna roles con public.asignar_rol. Los demás usuarios se crean en Auth (SEG-01).

-- Catálogo global de permisos (no por org). Cada historia nueva agrega sus filas en su propia migración.
create table app.permiso_rol (
  rol app.rol not null,
  accion text not null,
  primary key (rol, accion)
);
alter table app.permiso_rol enable row level security;
grant select on app.permiso_rol to authenticated;
create policy permiso_rol_select on app.permiso_rol for select to authenticated using (true);

-- AUX (DEC-03): solo hoja, frecuencias, reposición, panters, letreros, emitir y reimprimir.
insert into app.permiso_rol (rol, accion)
select r, a
from unnest(array['venta_hoja', 'cobro_frecuencia', 'cobro_reposicion', 'venta_panter',
                  'venta_letrero', 'emitir_recibo', 'reimprimir_recibo']) a
cross join unnest(array['ADM', 'CON', 'AUX']::app.rol[]) r;

-- CON y ADM: además, lo que cubrirán las historias posteriores (AUX nunca).
insert into app.permiso_rol (rol, accion)
select r, a
from unnest(array['registrar_egreso', 'registrar_ahorro', 'registrar_compra',
                  'anular_recibo', 'registrar_ajuste']) a
cross join unnest(array['ADM', 'CON']::app.rol[]) r;

create function app.exigir_permiso(p_accion text) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare v_rol app.rol := app.rol_actual();
begin
  if v_rol is null or not exists (
    select 1 from app.permiso_rol p where p.rol = v_rol and p.accion = p_accion
  ) then
    raise exception 'permiso insuficiente' using errcode = '42501';
  end if;
end $$;
revoke execute on function app.exigir_permiso(text) from public, anon;
grant execute on function app.exigir_permiso(text) to authenticated;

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

  if not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception 'usuario inexistente' using errcode = 'P0002';
  end if;

  -- Bloquea los ADM activos de la org: evita que dos llamadas concurrentes dejen la org sin ADM.
  perform 1 from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo for update;

  select * into v_actual from app.usuario_rol ur where ur.user_id = p_user_id and ur.activo;
  if found then
    if v_actual.org_id <> v_org then
      raise exception 'el usuario pertenece a otra organización' using errcode = 'P0001';
    end if;
    if v_actual.rol = p_rol then
      return;
    end if;
    if v_actual.rol = 'ADM' and (
      select count(*) from app.usuario_rol ur where ur.org_id = v_org and ur.rol = 'ADM' and ur.activo
    ) = 1 then
      raise exception 'no se puede quitar el último ADM de la organización' using errcode = 'P0001';
    end if;
    update app.usuario_rol set activo = false where id = v_actual.id;
  end if;

  insert into app.usuario_rol (org_id, user_id, rol) values (v_org, p_user_id, p_rol);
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

  update app.usuario_rol set activo = false where id = v_actual.id;
end $$;
revoke execute on function public.desactivar_usuario(uuid) from public, anon;
grant execute on function public.desactivar_usuario(uuid) to authenticated;
