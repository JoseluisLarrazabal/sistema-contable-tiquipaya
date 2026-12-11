-- CC-01: fondos/proyectos como dimensión analítica (DEC-13 opción B): sin caja ni balance propio.
-- No hay bandera "activo": se desactiva fijando vigente_hasta y la historia nunca se reclasifica.

create table app.centro_costo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Za-z0-9_-]{1,20}$'),
  nombre text not null check (btrim(nombre) <> ''),
  vigente_desde date not null check (isfinite(vigente_desde)),
  vigente_hasta date check (isfinite(vigente_hasta)),
  created_at timestamptz not null default now(),
  check (vigente_hasta is null or vigente_hasta >= vigente_desde),
  unique (org_id, codigo),
  unique (org_id, id)
);

create function app.centro_costo_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.codigo <> old.codigo or new.vigente_desde <> old.vigente_desde then
    raise exception 'el código y el inicio de vigencia de un fondo no cambian' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.centro_costo_validar() from public, anon, authenticated;
create trigger centro_costo_validar before update on app.centro_costo
  for each row execute function app.centro_costo_validar();

select app.auditar_tabla('app.centro_costo');

-- Lo leen todos los miembros: los recibos muestran el fondo.
alter table app.centro_costo enable row level security;
grant select on app.centro_costo to authenticated;
create policy centro_costo_select on app.centro_costo for select to authenticated
  using (org_id = (select app.org_actual()));

-- Crea el fondo, o lo renombra si el código ya existe (código e inicio de vigencia no cambian).
create function public.guardar_centro_costo(p_codigo text, p_nombre text, p_vigente_desde date default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.centro_costo;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_codigo is null or p_codigo !~ '^[A-Za-z0-9_-]{1,20}$' or coalesce(btrim(p_nombre), '') = '' then
    raise exception 'fondo inválido: código alfanumérico (máx. 20) y nombre requeridos' using errcode = 'P0001';
  end if;
  if p_vigente_desde is not null and not isfinite(p_vigente_desde) then
    raise exception 'la fecha de inicio debe ser finita' using errcode = 'P0001';
  end if;
  select * into v_c from app.centro_costo c where c.org_id = v_org and c.codigo = p_codigo for update;
  if found then
    if p_vigente_desde is not null and p_vigente_desde <> v_c.vigente_desde then
      raise exception 'el inicio de vigencia no cambia' using errcode = 'P0001';
    end if;
    update app.centro_costo set nombre = btrim(p_nombre) where id = v_c.id;
    return v_c.id;
  end if;
  if p_vigente_desde is null then
    raise exception 'un fondo nuevo requiere inicio de vigencia' using errcode = 'P0001';
  end if;
  insert into app.centro_costo (org_id, codigo, nombre, vigente_desde)
  values (v_org, p_codigo, btrim(p_nombre), p_vigente_desde) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'ya existe un fondo con código %', p_codigo using errcode = 'P0001';
end $$;

-- Cierra la vigencia, o mueve un cierre ya puesto (más tarde o más temprano); no se reabre a null.
-- CTB-02 agrega el rechazo si el cambio deja líneas de asiento fuera de vigencia.
create function public.cerrar_centro_costo(p_id uuid, p_vigente_hasta date, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.centro_costo;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_vigente_hasta is null or not isfinite(p_vigente_hasta) or coalesce(btrim(p_motivo), '') = '' then
    raise exception 'cerrar un fondo requiere fecha y motivo' using errcode = 'P0001';
  end if;
  select * into v_c from app.centro_costo c where c.id = p_id and c.org_id = v_org for update;
  if not found then
    raise exception 'fondo no encontrado' using errcode = 'P0002';
  end if;
  if p_vigente_hasta < v_c.vigente_desde then
    raise exception 'la fecha de cierre es anterior al inicio de vigencia' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(btrim(p_motivo));
  update app.centro_costo set vigente_hasta = p_vigente_hasta where id = v_c.id;
end $$;

create view public.v_centros_costo with (security_invoker = true) as
  select id, codigo, nombre, vigente_desde, vigente_hasta from app.centro_costo;
revoke all on public.v_centros_costo from public, anon, authenticated;
grant select on public.v_centros_costo to authenticated;

revoke execute on function public.guardar_centro_costo(text, text, date), public.cerrar_centro_costo(uuid, date, text) from public, anon;
grant execute on function public.guardar_centro_costo(text, text, date), public.cerrar_centro_costo(uuid, date, text) to authenticated;
