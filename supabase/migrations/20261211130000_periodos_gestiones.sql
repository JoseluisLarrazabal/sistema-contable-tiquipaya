-- PER-01: gestiones y periodos con estado abierto / en_revision / cerrado (VAL-11, T03).
create extension if not exists btree_gist with schema extensions;
create type app.estado_periodo as enum ('abierto', 'en_revision', 'cerrado');

create table app.gestion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  anio int not null check (anio between 2000 and 2200),
  fecha_inicio date not null,
  fecha_fin date not null,
  estado app.estado_periodo not null default 'abierto',
  created_at timestamptz not null default now(),
  check (fecha_fin > fecha_inicio),
  unique (org_id, anio),
  unique (org_id, id),
  -- sin gestiones superpuestas, tampoco bajo concurrencia
  exclude using gist (org_id extensions.gist_uuid_ops with =, daterange(fecha_inicio, fecha_fin, '[]') with &&)
);

create table app.periodo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  gestion_id uuid not null,
  mes int not null check (mes between 1 and 12), -- n-ésimo mes de la gestión; los periodos son meses calendario
  fecha_inicio date not null,
  fecha_fin date not null,
  estado app.estado_periodo not null default 'abierto',
  check (fecha_fin >= fecha_inicio),
  foreign key (org_id, gestion_id) references app.gestion (org_id, id),
  unique (org_id, gestion_id, mes),
  unique (org_id, id)
);
create index periodo_fechas on app.periodo (org_id, fecha_inicio, fecha_fin);

-- DEC-04/05/22.
create table app.parametro_gestion (
  gestion_id uuid primary key,
  org_id uuid not null references app.org (id),
  minimo_hojas int not null default 48 check (minimo_hojas > 0),
  fecha_limite_regularizacion date,
  foreign key (org_id, gestion_id) references app.gestion (org_id, id)
);

alter table app.gestion enable row level security;
alter table app.periodo enable row level security;
alter table app.parametro_gestion enable row level security;
grant select on app.gestion, app.periodo, app.parametro_gestion to authenticated;

create policy gestion_select on app.gestion for select to authenticated
  using (org_id = (select app.org_actual()));
create policy periodo_select on app.periodo for select to authenticated
  using (org_id = (select app.org_actual()));
create policy parametro_gestion_select on app.parametro_gestion for select to authenticated
  using (org_id = (select app.org_actual()));

-- Hoy en la zona horaria de la org. Las RPC usan app.hoy(), nunca current_date (que es la hora del servidor, UTC).
create function app.hoy() returns date
language sql stable security definer set search_path = ''
as $$
  select (now() at time zone o.zona_horaria)::date from app.org o where o.id = app.org_actual();
$$;
revoke execute on function app.hoy() from public, anon, authenticated;

-- Guardia para futuras RPC de escritura: la fecha contable debe caer en un periodo abierto de la org.
-- FOR SHARE: cambiar_estado_periodo (FOR UPDATE) espera a los registros en curso.
create function app.exigir_periodo_abierto(p_fecha date) returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_estado app.estado_periodo;
begin
  if p_fecha is null then
    raise exception 'fecha contable requerida' using errcode = 'P0001';
  end if;
  begin
    select p.estado into strict v_estado from app.periodo p
    where p.org_id = v_org and p_fecha between p.fecha_inicio and p.fecha_fin for share;
  exception when no_data_found then
    raise exception 'no existe periodo para la fecha %', p_fecha using errcode = 'P0001';
  end;
  if v_estado <> 'abierto' then
    raise exception 'el periodo de la fecha % está %', p_fecha, v_estado using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.exigir_periodo_abierto(date) from public, anon, authenticated;

-- Crea gestión + 12 periodos = meses calendario consecutivos + parámetros. Por defecto año calendario (DEC-05).
-- Un año no calendario de kardex/hojas (p. ej. 15-ene) va en parametro_gestion, no en los periodos contables.
create function public.abrir_gestion(p_anio int, p_fecha_inicio date default null, p_fecha_fin date default null)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ini date := coalesce(p_fecha_inicio, make_date(p_anio, 1, 1));
  v_fin date := (v_ini + interval '12 months' - interval '1 day')::date;
  v_ultima date;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if extract(day from v_ini) <> 1 then
    raise exception 'la gestión debe iniciar el día 1 de un mes (%)', v_ini using errcode = 'P0001';
  end if;
  if p_fecha_fin is not null and p_fecha_fin <> v_fin then
    raise exception 'la gestión debe durar exactamente 12 meses (% a %)', v_ini, p_fecha_fin using errcode = 'P0001';
  end if;
  if p_anio is distinct from extract(year from v_ini)::int then
    raise exception 'el año % no coincide con la fecha de inicio %', p_anio, v_ini using errcode = 'P0001';
  end if;
  select max(g.fecha_fin) into v_ultima from app.gestion g where g.org_id = v_org;
  if v_ultima is not null and v_ini <> v_ultima + 1 then
    raise exception 'la gestión debe iniciar el % (continúa a la última)', v_ultima + 1 using errcode = 'P0001';
  end if;
  insert into app.gestion (org_id, anio, fecha_inicio, fecha_fin)
  values (v_org, p_anio, v_ini, v_fin) returning id into v_id;
  insert into app.periodo (org_id, gestion_id, mes, fecha_inicio, fecha_fin)
  select v_org, v_id, m,
         (v_ini + make_interval(months => m - 1))::date,
         (v_ini + make_interval(months => m) - interval '1 day')::date
  from generate_series(1, 12) m;
  insert into app.parametro_gestion (org_id, gestion_id) values (v_org, v_id);
  return v_id;
end $$;

-- CON: abierto -> en_revision -> cerrado; en_revision -> abierto (devuelto a corrección).
-- Solo ADM reabre un cerrado, con motivo (lo lee el trigger de auditoría vía app.motivo).
create function public.cambiar_estado_periodo(p_periodo_id uuid, p_estado text, p_motivo text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_actual app.estado_periodo;
  v_nuevo app.estado_periodo;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_estado is null or p_estado not in ('abierto', 'en_revision', 'cerrado') then
    raise exception 'estado inválido: %', p_estado using errcode = 'P0001';
  end if;
  v_nuevo := p_estado::app.estado_periodo;
  select p.estado into v_actual from app.periodo p
  where p.id = p_periodo_id and p.org_id = v_org for update;
  if not found then
    raise exception 'periodo no encontrado' using errcode = 'P0002';
  end if;
  if (v_actual, v_nuevo) in (('abierto', 'en_revision'), ('en_revision', 'cerrado'), ('en_revision', 'abierto')) then
    null;
  elsif (v_actual, v_nuevo) = ('cerrado', 'abierto') then
    perform app.exigir_rol('ADM');
    if coalesce(trim(p_motivo), '') = '' then
      raise exception 'reabrir un periodo requiere motivo' using errcode = 'P0001';
    end if;
    perform set_config('app.motivo', p_motivo, true);
  else
    raise exception 'transición no permitida: % -> %', v_actual, v_nuevo using errcode = 'P0001';
  end if;
  update app.periodo set estado = v_nuevo where id = p_periodo_id and org_id = v_org;
end $$;

create view public.v_periodos with (security_invoker = true) as
  select p.id, p.gestion_id, g.anio, p.mes, p.fecha_inicio, p.fecha_fin, p.estado
  from app.periodo p join app.gestion g on g.org_id = p.org_id and g.id = p.gestion_id;
revoke all on public.v_periodos from public, anon, authenticated;
grant select on public.v_periodos to authenticated;

revoke execute on function public.abrir_gestion(int, date, date), public.cambiar_estado_periodo(uuid, text, text) from public, anon;
grant execute on function public.abrir_gestion(int, date, date), public.cambiar_estado_periodo(uuid, text, text) to authenticated;
