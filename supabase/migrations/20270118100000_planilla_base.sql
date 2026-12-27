-- PLA-01: Trabajadores, conceptos salariales y parámetros normativos por vigencia.
-- Base: define trabajadores (sobre persona ya registrada), conceptos de planilla y parámetros normativos (SMN, tasas, topes, UFV) con vigencia.
-- No calcula sueldos, no paga, no crea asientos. El SMN es un aviso: no reemplaza el haber básico contractual.
-- Solo contadora (CON) y administrador (ADM) ven y registran; control en la base (RPCs con exigir_rol).

-- ============================================================ trabajador
create table app.trabajador (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  persona_id uuid not null,
  cargo text,
  fecha_ingreso date not null,
  fecha_retiro date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  unique (org_id, id),
  unique (org_id, persona_id),
  check (fecha_retiro is null or fecha_retiro >= fecha_ingreso)
);

-- Historial del haber básico: un aumento no cambia los meses anteriores.
create table app.trabajador_haber (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  trabajador_id uuid not null,
  vigente_desde date not null,
  haber_basico numeric(18, 2) not null check (haber_basico >= 0),
  created_at timestamptz not null default now(),
  foreign key (org_id, trabajador_id) references app.trabajador (org_id, id),
  unique (org_id, trabajador_id, vigente_desde)
);

alter table app.trabajador enable row level security;
alter table app.trabajador_haber enable row level security;

comment on table app.trabajador is 'bitacora:{"modulo":"Planillas","nombre":"Trabajador","registro":["org_id"]}';
comment on table app.trabajador_haber is 'bitacora:{"modulo":"Planillas","nombre":"Haber básico del trabajador","registro":["org_id"]}';

select app.auditar_tabla('app.trabajador');
select app.auditar_tabla('app.trabajador_haber');

-- ============================================================ concepto de planilla
create table app.concepto_planilla (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  nombre text not null,
  tipo text not null check (tipo in ('suma', 'descuento')),
  modo text not null check (modo in ('fijo', 'porcentaje')),
  valor numeric(18, 6) not null default 0 check (valor >= 0),
  activo boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (org_id, id),
  unique (org_id, nombre)
);

alter table app.concepto_planilla enable row level security;

comment on table app.concepto_planilla is 'bitacora:{"modulo":"Planillas","nombre":"Concepto de planilla","registro":["org_id"]}';

select app.auditar_tabla('app.concepto_planilla');

-- ============================================================ parámetro normativo con vigencia
create table app.parametro_planilla (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  clave text not null,
  valor numeric(18, 6) not null,
  vigente_desde date not null,
  vigente_hasta date,
  moneda text not null default 'BOB',
  created_at timestamptz not null default now(),
  unique (org_id, id),
  unique (org_id, clave, vigente_desde),
  check (vigente_hasta is null or vigente_hasta >= vigente_desde)
);

alter table app.parametro_planilla enable row level security;

comment on table app.parametro_planilla is 'bitacora:{"modulo":"Planillas","nombre":"Parámetro normativo","registro":["org_id"]}';

select app.auditar_tabla('app.parametro_planilla');

-- ============================================================ RPCs: trabajador
create function public.guardar_trabajador(
  p_persona_id uuid,
  p_cargo text,
  p_fecha_ingreso date,
  p_fecha_retiro date default null,
  p_haber_basico numeric default null,
  p_vigente_desde date default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_cargo text;
  v_vigente date;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_persona_id is null then
    raise exception 'la persona es obligatoria' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.persona where org_id = v_org and id = p_persona_id) then
    raise exception 'persona no encontrada' using errcode = 'P0002';
  end if;
  v_cargo := app.obl_texto(to_jsonb(p_cargo), 'el cargo', 80, false);
  if p_fecha_ingreso is null then
    raise exception 'la fecha de ingreso es obligatoria' using errcode = 'P0001';
  end if;
  if p_fecha_retiro is not null and p_fecha_retiro < p_fecha_ingreso then
    raise exception 'la fecha de retiro no puede ser anterior al ingreso' using errcode = 'P0001';
  end if;
  insert into app.trabajador (org_id, persona_id, cargo, fecha_ingreso, fecha_retiro)
  values (v_org, p_persona_id, v_cargo, p_fecha_ingreso, p_fecha_retiro)
  on conflict (org_id, persona_id) do update
    set cargo = excluded.cargo,
        fecha_ingreso = excluded.fecha_ingreso,
        fecha_retiro = excluded.fecha_retiro,
        updated_at = now()
  returning id into v_id;
  if p_haber_basico is not null then
    v_vigente := coalesce(p_vigente_desde, p_fecha_ingreso);
    insert into app.trabajador_haber (org_id, trabajador_id, vigente_desde, haber_basico)
    values (v_org, v_id, v_vigente, p_haber_basico)
    on conflict (org_id, trabajador_id, vigente_desde) do update
      set haber_basico = excluded.haber_basico;
  end if;
  return v_id;
end $$;

revoke execute on function public.guardar_trabajador(uuid, text, date, date, numeric, date) from public, anon;
grant execute on function public.guardar_trabajador(uuid, text, date, date, numeric, date) to authenticated;

create function public.listar_trabajadores()
returns table (id uuid, persona_id uuid, persona text, cargo text, fecha_ingreso date, fecha_retiro date, haber_basico numeric)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return query
    select t.id, t.persona_id, p.nombre, t.cargo, t.fecha_ingreso, t.fecha_retiro,
           (select h.haber_basico from app.trabajador_haber h
             where h.org_id = v_org and h.trabajador_id = t.id
               and h.vigente_desde <= app.hoy(v_org)
             order by h.vigente_desde desc limit 1) as haber_basico
    from app.trabajador t
    join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
    where t.org_id = v_org
    order by p.nombre;
end $$;

revoke execute on function public.listar_trabajadores() from public, anon;
grant execute on function public.listar_trabajadores() to authenticated;

create function public.haber_vigente_trabajador(p_trabajador_id uuid, p_fecha date default null)
returns numeric
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_fecha date := coalesce(p_fecha, app.hoy(v_org));
  v_valor numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  select h.haber_basico into v_valor
  from app.trabajador_haber h
  where h.org_id = v_org and h.trabajador_id = p_trabajador_id
    and h.vigente_desde <= v_fecha
  order by h.vigente_desde desc
  limit 1;
  return v_valor;
end $$;

revoke execute on function public.haber_vigente_trabajador(uuid, date) from public, anon;
grant execute on function public.haber_vigente_trabajador(uuid, date) to authenticated;

-- ============================================================ RPCs: concepto de planilla
create function public.guardar_concepto_planilla(
  p_nombre text,
  p_tipo text,
  p_modo text,
  p_valor numeric default 0,
  p_activo boolean default true
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_nombre text;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_nombre := app.obl_texto(to_jsonb(p_nombre), 'el nombre', 80, true);
  if p_tipo not in ('suma', 'descuento') then
    raise exception 'tipo inválido: %', p_tipo using errcode = 'P0001';
  end if;
  if p_modo not in ('fijo', 'porcentaje') then
    raise exception 'modo inválido: %', p_modo using errcode = 'P0001';
  end if;
  if p_valor is null or p_valor < 0 then
    raise exception 'el valor no puede ser negativo' using errcode = 'P0001';
  end if;
  insert into app.concepto_planilla (org_id, nombre, tipo, modo, valor, activo)
  values (v_org, v_nombre, p_tipo, p_modo, coalesce(p_valor, 0), coalesce(p_activo, true))
  on conflict (org_id, nombre) do update
    set tipo = excluded.tipo,
        modo = excluded.modo,
        valor = excluded.valor,
        activo = excluded.activo,
        updated_at = now()
  returning id into v_id;
  return v_id;
end $$;

revoke execute on function public.guardar_concepto_planilla(text, text, text, numeric, boolean) from public, anon;
grant execute on function public.guardar_concepto_planilla(text, text, text, numeric, boolean) to authenticated;

create function public.listar_conceptos_planilla()
returns table (id uuid, nombre text, tipo text, modo text, valor numeric, activo boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return query
    select c.id, c.nombre, c.tipo, c.modo, c.valor, c.activo
    from app.concepto_planilla c
    where c.org_id = v_org
    order by c.nombre;
end $$;

revoke execute on function public.listar_conceptos_planilla() from public, anon;
grant execute on function public.listar_conceptos_planilla() to authenticated;

-- ============================================================ RPCs: parámetro normativo
create function public.guardar_parametro_planilla(
  p_clave text,
  p_valor numeric,
  p_vigente_desde date,
  p_vigente_hasta date default null,
  p_moneda text default 'BOB'
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_clave text;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_clave := app.obl_texto(to_jsonb(p_clave), 'la clave', 40, true);
  if p_valor is null then
    raise exception 'el valor es obligatorio' using errcode = 'P0001';
  end if;
  if p_vigente_desde is null then
    raise exception 'la fecha de vigencia es obligatoria' using errcode = 'P0001';
  end if;
  if p_vigente_hasta is not null and p_vigente_hasta < p_vigente_desde then
    raise exception 'la fecha de fin no puede ser anterior al inicio' using errcode = 'P0001';
  end if;
  insert into app.parametro_planilla (org_id, clave, valor, vigente_desde, vigente_hasta, moneda)
  values (v_org, v_clave, p_valor, p_vigente_desde, p_vigente_hasta, coalesce(nullif(btrim(p_moneda), ''), 'BOB'))
  on conflict (org_id, clave, vigente_desde) do update
    set valor = excluded.valor,
        vigente_hasta = excluded.vigente_hasta,
        moneda = excluded.moneda
  returning id into v_id;
  return v_id;
end $$;

revoke execute on function public.guardar_parametro_planilla(text, numeric, date, date, text) from public, anon;
grant execute on function public.guardar_parametro_planilla(text, numeric, date, date, text) to authenticated;

create function public.listar_parametros_planilla()
returns table (id uuid, clave text, valor numeric, vigente_desde date, vigente_hasta date, moneda text)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return query
    select p.id, p.clave, p.valor, p.vigente_desde, p.vigente_hasta, p.moneda
    from app.parametro_planilla p
    where p.org_id = v_org
    order by p.clave, p.vigente_desde;
end $$;

revoke execute on function public.listar_parametros_planilla() from public, anon;
grant execute on function public.listar_parametros_planilla() to authenticated;

create function public.parametro_planilla_vigente(p_clave text, p_fecha date default null)
returns numeric
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_fecha date := coalesce(p_fecha, app.hoy(v_org));
  v_valor numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  select p.valor into v_valor
  from app.parametro_planilla p
  where p.org_id = v_org and p.clave = p_clave
    and p.vigente_desde <= v_fecha
    and (p.vigente_hasta is null or p.vigente_hasta >= v_fecha)
  order by p.vigente_desde desc
  limit 1;
  return v_valor;
end $$;

revoke execute on function public.parametro_planilla_vigente(text, date) from public, anon;
grant execute on function public.parametro_planilla_vigente(text, date) to authenticated;