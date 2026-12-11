-- DEV-02: esquema núcleo multi-organización.
-- `app` guarda las tablas y NO se expone en la Data API; `public` solo tiene vistas y RPC.

-- Funciones futuras: nadie las ejecuta salvo que se conceda explícitamente.
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon;
-- Tablas/vistas/secuencias futuras en public: sin acceso para anon ni authenticated
-- (Supabase les da todos los privilegios por defecto). service_role queda intacto: es el rol del backend y ya salta RLS.
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

create schema app;
revoke all on schema app from public;
grant usage on schema app to authenticated;

create type app.rol as enum ('ADM', 'CON', 'AUX');

create table app.org (
  id uuid primary key default gen_random_uuid(),
  nombre text not null,
  nit text,
  moneda_base text not null default 'BOB',
  zona_horaria text not null default 'America/La_Paz',
  created_at timestamptz not null default now()
);

create table app.usuario_rol (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  user_id uuid not null references auth.users (id),
  rol app.rol not null,
  activo boolean not null default true,
  created_at timestamptz not null default now(),
  unique (org_id, id) -- destino de claves foráneas compuestas (org_id, id)
);
-- Una membresía activa por usuario.
create unique index usuario_rol_un_activo on app.usuario_rol (user_id) where activo;

-- Helpers: la org y el rol salen siempre de auth.uid(), nunca de un parámetro.
create function app.org_actual() returns uuid
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid;
begin
  select ur.org_id into v_org
  from app.usuario_rol ur
  where ur.user_id = auth.uid() and ur.activo;
  if v_org is null then
    raise exception 'sin organización activa' using errcode = '42501';
  end if;
  return v_org;
end $$;

create function app.rol_actual() returns app.rol
language sql stable security definer set search_path = ''
as $$
  select ur.rol from app.usuario_rol ur
  where ur.user_id = auth.uid() and ur.activo;
$$;

create function app.exigir_rol(variadic p_roles app.rol[]) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare v_rol app.rol := app.rol_actual();
begin
  if v_rol is null or not (v_rol = any (p_roles)) then
    raise exception 'rol insuficiente' using errcode = '42501';
  end if;
end $$;

-- RLS: sin grants de escritura; solo SELECT para lo que necesitan las vistas invoker.
alter table app.org enable row level security;
alter table app.usuario_rol enable row level security;

grant select on app.org, app.usuario_rol to authenticated;

create policy org_select on app.org for select to authenticated
  using (id = (select app.org_actual()));

create policy usuario_rol_select on app.usuario_rol for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) = 'ADM');

-- Las policies se evalúan con el rol invocador: necesita EXECUTE en estos dos helpers.
revoke execute on function app.org_actual(), app.rol_actual(), app.exigir_rol(app.rol[]) from public, anon;
grant execute on function app.org_actual(), app.rol_actual() to authenticated;

-- API pública.
create function public.mi_contexto()
returns table (org_id uuid, org_nombre text, rol app.rol)
language sql stable security definer set search_path = ''
as $$
  select o.id, o.nombre, app.rol_actual()
  from app.org o
  where o.id = app.org_actual();
$$;
revoke execute on function public.mi_contexto() from public, anon;
grant execute on function public.mi_contexto() to authenticated;

create view public.v_usuarios_org with (security_invoker = true) as
  select id, user_id, rol, activo, created_at from app.usuario_rol;
revoke all on public.v_usuarios_org from public, anon, authenticated;
grant select on public.v_usuarios_org to authenticated;
