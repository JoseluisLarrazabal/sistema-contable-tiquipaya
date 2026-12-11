-- ID-01 / ID-02: personas, socios (afiliación), líneas, vehículos, placas y titularidad con vigencia.
-- Solo base de datos. Socio NO es bandera: sale de una afiliación abierta. La placa vive solo en vehiculo_placa.
-- "Actual" = fila abierta (vigente_hasta is null): los cambios no se programan a futuro (ver RPC).

create extension if not exists unaccent with schema extensions;

-- Placas y documentos: mayúsculas y solo alfanumérico. Null si no queda nada.
create function app.norm_id(p_texto text) returns text
language sql immutable set search_path = ''
as $$ select nullif(upper(regexp_replace(coalesce(p_texto, ''), '[^A-Za-z0-9]', '', 'g')), '') $$;
revoke execute on function app.norm_id(text) from public, anon, authenticated;

-- Documento: norm_id y, si es un CI (dígitos con complemento opcional dígito+letra), sin la sigla del
-- departamento final: '1234567 CB', '1234567-CB' y '1234567' son lo mismo. NIT y extranjeros quedan intactos.
create function app.norm_documento(p_texto text) returns text
language sql immutable set search_path = ''
as $$
  select case when n ~ '^[0-9]+([0-9][A-Z])?(LP|CB|SC|OR|PT|CH|TJ|BE|BN|PD|PA)$' then left(n, length(n) - 2) else n end
  from (select app.norm_id(p_texto) as n) s
$$;
revoke execute on function app.norm_documento(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- tablas
create table app.linea (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo <> '' and codigo = upper(trim(codigo))),
  nombre text not null check (trim(nombre) <> ''),
  created_at timestamptz not null default now(),
  constraint linea_codigo_unico unique (org_id, codigo),
  unique (org_id, id)
);

create table app.persona (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo <> '' and codigo = upper(trim(codigo))), -- visible; lo da el llamador (código del sistema actual) o se genera PER-0001
  nombre text not null check (trim(nombre) <> ''),
  documento text check (documento is null or documento is not distinct from app.norm_documento(documento)), -- CI/NIT normalizado; opcional (el legado puede no traerlo)
  tipo text not null check (tipo in ('natural', 'juridica')),
  telefono text,
  es_proveedor boolean not null default false,
  es_trabajador boolean not null default false,
  es_cliente boolean not null default false,
  created_at timestamptz not null default now(),
  constraint persona_codigo_unico unique (org_id, codigo),
  unique (org_id, id)
);
-- Homónimos permitidos; el documento (ya normalizado) no se repite en la org.
create unique index persona_documento_unico on app.persona (org_id, documento) where documento is not null;

create table app.afiliacion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  persona_id uuid not null,
  linea_id uuid not null,
  vigente_desde date not null,
  vigente_hasta date, -- null = abierta; inclusive
  created_at timestamptz not null default now(),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  foreign key (org_id, linea_id) references app.linea (org_id, id),
  check (isfinite(vigente_desde) and (vigente_hasta is null or (isfinite(vigente_hasta) and vigente_hasta >= vigente_desde))),
  unique (org_id, id),
  -- reingreso = fila nueva; sin solape para la misma persona y línea, tampoco bajo concurrencia
  constraint afiliacion_sin_solape exclude using gist (
    org_id extensions.gist_uuid_ops with =, persona_id extensions.gist_uuid_ops with =,
    linea_id extensions.gist_uuid_ops with =, daterange(vigente_desde, vigente_hasta, '[]') with &&)
);

create table app.vehiculo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo <> '' and codigo = upper(trim(codigo))), -- visible; lo da el llamador o se genera VEH-0001
  linea_id uuid,
  modalidad text not null check (modalidad in ('hoja_ruta', 'camioneta', 'radio_movil', 'volqueta')),
  baja_fecha date check (baja_fecha is null or isfinite(baja_fecha)),
  created_at timestamptz not null default now(),
  foreign key (org_id, linea_id) references app.linea (org_id, id),
  constraint vehiculo_codigo_unico unique (org_id, codigo),
  unique (org_id, id)
);

create table app.vehiculo_placa (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  placa text not null check (placa = app.norm_id(placa)),
  vigente_desde date not null,
  vigente_hasta date,
  created_at timestamptz not null default now(),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  check (isfinite(vigente_desde) and (vigente_hasta is null or (isfinite(vigente_hasta) and vigente_hasta >= vigente_desde))),
  unique (org_id, id),
  constraint placa_vehiculo_sin_solape exclude using gist (
    org_id extensions.gist_uuid_ops with =, vehiculo_id extensions.gist_uuid_ops with =,
    daterange(vigente_desde, vigente_hasta, '[]') with &&),
  constraint placa_org_sin_solape exclude using gist (
    org_id extensions.gist_uuid_ops with =, placa with =,
    daterange(vigente_desde, vigente_hasta, '[]') with &&)
);

create table app.titularidad (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  persona_id uuid not null,
  vehiculo_id uuid not null,
  vigente_desde date not null,
  vigente_hasta date,
  created_at timestamptz not null default now(),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  check (isfinite(vigente_desde) and (vigente_hasta is null or (isfinite(vigente_hasta) and vigente_hasta >= vigente_desde))),
  unique (org_id, id),
  -- un solo titular a la vez por vehículo; una persona puede tener varios vehículos
  constraint titular_sin_solape exclude using gist (
    org_id extensions.gist_uuid_ops with =, vehiculo_id extensions.gist_uuid_ops with =,
    daterange(vigente_desde, vigente_hasta, '[]') with &&)
);
create index titularidad_persona on app.titularidad (org_id, persona_id);
create index afiliacion_persona on app.afiliacion (org_id, persona_id);

-- ---------------------------------------------------------------- triggers de historia
-- Una vigencia cerrada no se reescribe ni se borra, tampoco con SQL directo. La abierta puede cerrarse y
-- corregirse (placa, persona, vigente_desde: errores de tipeo); id, org, vehículo y created_at nunca cambian.
-- No hay regla de orden al insertar: las exclusiones gist impiden solapes y permiten cargar historia anterior
-- al alta. Solo estas dos tablas se protegen por trigger: afiliacion y baja_fecha dependen de las RPC.
create function app.historia_vigencia() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'la historia no se borra' using errcode = 'P0001';
  elsif old.vigente_hasta is not null
        or new.id is distinct from old.id or new.org_id is distinct from old.org_id
        or new.vehiculo_id is distinct from old.vehiculo_id or new.created_at is distinct from old.created_at then
    raise exception 'la historia no se reescribe: solo se corrige la vigencia abierta' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.historia_vigencia() from public, anon, authenticated;

create function app.no_borrar() returns trigger
language plpgsql set search_path = ''
as $$ begin raise exception 'no se borran registros de %', tg_table_name using errcode = 'P0001'; end $$;
revoke execute on function app.no_borrar() from public, anon, authenticated;

create trigger historia before update or delete on app.vehiculo_placa
  for each row execute function app.historia_vigencia();
create trigger historia before update or delete on app.titularidad
  for each row execute function app.historia_vigencia();
alter table app.vehiculo_placa enable always trigger historia;
alter table app.titularidad enable always trigger historia;
create trigger no_borrar before delete on app.persona for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.vehiculo for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.afiliacion for each row execute function app.no_borrar();
alter table app.persona enable always trigger no_borrar;
alter table app.vehiculo enable always trigger no_borrar;
alter table app.afiliacion enable always trigger no_borrar;

-- ---------------------------------------------------------------- auditoría y RLS
select app.auditar_tabla('app.linea');
select app.auditar_tabla('app.persona');
select app.auditar_tabla('app.afiliacion');
select app.auditar_tabla('app.vehiculo');
select app.auditar_tabla('app.vehiculo_placa');
select app.auditar_tabla('app.titularidad');

-- persona guarda datos personales: CON no la ve en la bitácora (arquitectura.md §5).
alter policy audit_log_select on app.audit_log
  using (
    org_id = (select app.org_actual())
    and (
      (select app.rol_actual()) = 'ADM'
      or ((select app.rol_actual()) = 'CON' and tabla not in ('usuario_rol', 'persona'))
    )
  );

alter table app.linea enable row level security;
alter table app.persona enable row level security;
alter table app.afiliacion enable row level security;
alter table app.vehiculo enable row level security;
alter table app.vehiculo_placa enable row level security;
alter table app.titularidad enable row level security;
grant select on app.linea, app.persona, app.afiliacion, app.vehiculo, app.vehiculo_placa, app.titularidad to authenticated;

-- ADM y CON leen; AUX solo por public.buscar_socios.
create policy linea_select on app.linea for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy persona_select on app.persona for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy afiliacion_select on app.afiliacion for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy vehiculo_select on app.vehiculo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy vehiculo_placa_select on app.vehiculo_placa for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy titularidad_select on app.titularidad for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- ---------------------------------------------------------------- helpers internos
-- Código visible consecutivo (PER-0001, VEH-0001). El lock de transacción serializa a los que generan;
-- considera también los códigos que trajo el llamador con el mismo formato.
create function app.codigo_siguiente(p_prefijo text) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_n bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended(v_org::text || ':' || p_prefijo, 0));
  if p_prefijo = 'PER' then
    select coalesce(max(substr(codigo, 5)::bigint), 0) + 1 into v_n
    from app.persona where org_id = v_org and codigo ~ '^PER-[0-9]{1,15}$';
  elsif p_prefijo = 'VEH' then
    select coalesce(max(substr(codigo, 5)::bigint), 0) + 1 into v_n
    from app.vehiculo where org_id = v_org and codigo ~ '^VEH-[0-9]{1,15}$';
  else
    raise exception 'prefijo desconocido: %', p_prefijo using errcode = 'P0002';
  end if;
  return p_prefijo || '-' || lpad(v_n::text, greatest(4, length(v_n::text)), '0'); -- sin truncar: 12345 -> PER-12346
end $$;
revoke execute on function app.codigo_siguiente(text) from public, anon, authenticated;

-- Traduce una restricción violada a un mensaje legible.
create function app.mensaje_restriccion(p_restriccion text) returns text
language sql immutable set search_path = ''
as $$
  select case p_restriccion
    when 'linea_codigo_unico' then 'ya existe una línea con ese código'
    when 'persona_codigo_unico' then 'ya existe una persona con ese código'
    when 'persona_documento_unico' then 'ya existe una persona con ese documento'
    when 'vehiculo_codigo_unico' then 'ya existe un vehículo con ese código'
    when 'afiliacion_sin_solape' then 'la persona ya está afiliada a esa línea en ese periodo'
    when 'placa_vehiculo_sin_solape' then 'el vehículo ya tiene una placa en ese periodo'
    when 'placa_org_sin_solape' then 'esa placa ya pertenece a otro vehículo en ese periodo'
    when 'titular_sin_solape' then 'el vehículo ya tiene titular en ese periodo'
    else 'datos duplicados o incompatibles (' || coalesce(p_restriccion, '?') || ')'
  end
$$;
revoke execute on function app.mensaje_restriccion(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- RPC de escritura (ADM, CON)
-- Crea (p_codigo) o actualiza (mismo código) una línea.
create function public.guardar_linea(p_codigo text, p_nombre text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_id uuid;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if coalesce(trim(p_codigo), '') = '' or coalesce(trim(p_nombre), '') = '' then
    raise exception 'código y nombre de la línea son obligatorios' using errcode = 'P0001';
  end if;
  insert into app.linea (org_id, codigo, nombre) values (v_org, upper(trim(p_codigo)), trim(p_nombre))
  on conflict on constraint linea_codigo_unico do update set nombre = excluded.nombre
  returning id into v_id;
  return v_id;
exception when unique_violation then
  get stacked diagnostics v_c = constraint_name;
  raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

-- p_id null crea (nombre y tipo obligatorios; banderas en false). Con id actualiza: null conserva el valor
-- actual; en documento y teléfono, '' lo borra.
create function public.guardar_persona(
  p_id uuid, p_codigo text, p_nombre text, p_documento text, p_tipo text, p_telefono text default null,
  p_es_proveedor boolean default null, p_es_trabajador boolean default null, p_es_cliente boolean default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_id uuid;
  v_codigo text := nullif(upper(trim(p_codigo)), '');
  v_nombre text := nullif(trim(p_nombre), '');
  v_doc text := app.norm_documento(trim(p_documento));
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if v_nombre is null and (p_nombre is not null or p_id is null) then
    raise exception 'el nombre es obligatorio' using errcode = 'P0001';
  end if;
  if (p_tipo is null and p_id is null) or (p_tipo is not null and p_tipo not in ('natural', 'juridica')) then
    raise exception 'tipo inválido: %', p_tipo using errcode = 'P0001';
  end if;
  if nullif(trim(p_documento), '') is not null and v_doc is null then
    raise exception 'documento inválido' using errcode = 'P0001';
  end if;
  if p_id is null then
    insert into app.persona (org_id, codigo, nombre, documento, tipo, telefono, es_proveedor, es_trabajador, es_cliente)
    values (v_org, coalesce(v_codigo, app.codigo_siguiente('PER')), v_nombre, v_doc, p_tipo, nullif(trim(p_telefono), ''),
            coalesce(p_es_proveedor, false), coalesce(p_es_trabajador, false), coalesce(p_es_cliente, false))
    returning id into v_id;
  else
    update app.persona set codigo = coalesce(v_codigo, codigo), nombre = coalesce(v_nombre, nombre), tipo = coalesce(p_tipo, tipo),
      documento = case when p_documento is null then documento else v_doc end,
      telefono = case when p_telefono is null then telefono else nullif(trim(p_telefono), '') end,
      es_proveedor = coalesce(p_es_proveedor, es_proveedor), es_trabajador = coalesce(p_es_trabajador, es_trabajador),
      es_cliente = coalesce(p_es_cliente, es_cliente)
    where id = p_id and org_id = v_org returning id into v_id;
    if v_id is null then
      raise exception 'persona no encontrada' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
exception when unique_violation then
  get stacked diagnostics v_c = constraint_name;
  raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

create function public.afiliar(p_persona_id uuid, p_linea_id uuid, p_desde date default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_desde date;
  v_id uuid;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_desde := coalesce(p_desde, app.hoy());
  if not isfinite(v_desde) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  if v_desde > app.hoy() then
    raise exception 'la fecha no puede ser futura' using errcode = 'P0001';
  end if;
  perform 1 from app.persona where id = p_persona_id and org_id = v_org for share;
  if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  perform 1 from app.linea where id = p_linea_id and org_id = v_org;
  if not found then raise exception 'línea no encontrada' using errcode = 'P0002'; end if;
  insert into app.afiliacion (org_id, persona_id, linea_id, vigente_desde)
  values (v_org, p_persona_id, p_linea_id, v_desde) returning id into v_id;
  return v_id;
exception when exclusion_violation then
  get stacked diagnostics v_c = constraint_name;
  raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

create function public.dar_baja_afiliacion(p_afiliacion_id uuid, p_hasta date default null, p_motivo text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_hasta date;
  a app.afiliacion;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_hasta := coalesce(p_hasta, app.hoy());
  if not isfinite(v_hasta) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  select * into a from app.afiliacion where id = p_afiliacion_id and org_id = v_org for update;
  if not found then raise exception 'afiliación no encontrada' using errcode = 'P0002'; end if;
  if a.vigente_hasta is not null then
    raise exception 'la afiliación ya tiene baja' using errcode = 'P0001';
  end if;
  if v_hasta < a.vigente_desde or v_hasta > app.hoy() then
    raise exception 'fecha de baja inválida' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.afiliacion set vigente_hasta = v_hasta where id = a.id;
end $$;

-- Vehículo + placa inicial + titular inicial en una transacción.
create function public.registrar_vehiculo(
  p_codigo text, p_modalidad text, p_linea_id uuid, p_placa text, p_titular_id uuid, p_desde date default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_desde date;
  v_placa text := app.norm_id(p_placa);
  v_id uuid;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_desde := coalesce(p_desde, app.hoy());
  if not isfinite(v_desde) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  if v_desde > app.hoy() then
    raise exception 'la fecha no puede ser futura' using errcode = 'P0001';
  end if;
  if p_modalidad is null or p_modalidad not in ('hoja_ruta', 'camioneta', 'radio_movil', 'volqueta') then
    raise exception 'modalidad inválida: %', p_modalidad using errcode = 'P0001';
  end if;
  if v_placa is null then
    raise exception 'placa inválida' using errcode = 'P0001';
  end if;
  perform 1 from app.persona where id = p_titular_id and org_id = v_org for share;
  if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  if p_linea_id is not null then
    perform 1 from app.linea where id = p_linea_id and org_id = v_org;
    if not found then raise exception 'línea no encontrada' using errcode = 'P0002'; end if;
  end if;
  insert into app.vehiculo (org_id, codigo, linea_id, modalidad)
  values (v_org, coalesce(nullif(upper(trim(p_codigo)), ''), app.codigo_siguiente('VEH')), p_linea_id, p_modalidad)
  returning id into v_id;
  insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values (v_org, v_id, v_placa, v_desde);
  insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values (v_org, v_id, p_titular_id, v_desde);
  return v_id;
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
  when deadlock_detected then
    raise exception 'otro usuario está registrando los mismos datos; reintente' using errcode = 'P0001';
end $$;

-- Cierra la placa vigente el día previo a p_desde y abre la nueva. Conserva el id del vehículo y la historia.
create function public.cambiar_placa(p_vehiculo_id uuid, p_placa text, p_desde date default null, p_motivo text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_desde date;
  v_placa text := app.norm_id(p_placa);
  v app.vehiculo;
  p app.vehiculo_placa;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_desde := coalesce(p_desde, app.hoy());
  if not isfinite(v_desde) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  if v_placa is null then raise exception 'placa inválida' using errcode = 'P0001'; end if;
  select * into v from app.vehiculo where id = p_vehiculo_id and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  if v.baja_fecha is not null then raise exception 'el vehículo está dado de baja' using errcode = 'P0001'; end if;
  if v_desde > app.hoy() then raise exception 'la fecha no puede ser futura' using errcode = 'P0001'; end if;
  select * into p from app.vehiculo_placa where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  if p.placa = v_placa then raise exception 'la placa no cambia' using errcode = 'P0001'; end if;
  if v_desde <= p.vigente_desde then
    raise exception 'la fecha debe ser posterior al inicio de la placa vigente (%)', p.vigente_desde using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.vehiculo_placa set vigente_hasta = v_desde - 1 where id = p.id;
  insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values (v_org, v.id, v_placa, v_desde);
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
  when deadlock_detected then
    raise exception 'otro usuario está registrando los mismos datos; reintente' using errcode = 'P0001';
end $$;

-- Cierra la titularidad vigente el día previo a p_desde y abre la del nuevo titular. Las deudas históricas no se tocan.
create function public.transferir_vehiculo(p_vehiculo_id uuid, p_persona_id uuid, p_desde date default null, p_motivo text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_desde date;
  v app.vehiculo;
  t app.titularidad;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_desde := coalesce(p_desde, app.hoy());
  if not isfinite(v_desde) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  select * into v from app.vehiculo where id = p_vehiculo_id and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  perform 1 from app.persona where id = p_persona_id and org_id = v_org for share;
  if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  if v.baja_fecha is not null then raise exception 'el vehículo está dado de baja' using errcode = 'P0001'; end if;
  if v_desde > app.hoy() then raise exception 'la fecha no puede ser futura' using errcode = 'P0001'; end if;
  select * into t from app.titularidad where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  if t.persona_id = p_persona_id then raise exception 'la persona ya es el titular' using errcode = 'P0001'; end if;
  if v_desde <= t.vigente_desde then
    raise exception 'la fecha debe ser posterior al inicio de la titularidad vigente (%)', t.vigente_desde using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.titularidad set vigente_hasta = v_desde - 1 where id = t.id;
  insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values (v_org, v.id, p_persona_id, v_desde);
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
  when deadlock_detected then
    raise exception 'otro usuario está registrando los mismos datos; reintente' using errcode = 'P0001';
end $$;

-- Baja con fecha: cierra placa y titularidad vigentes en esa fecha (inclusive).
create function public.dar_baja_vehiculo(p_vehiculo_id uuid, p_fecha date default null, p_motivo text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_fecha date;
  v app.vehiculo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_fecha := coalesce(p_fecha, app.hoy());
  if not isfinite(v_fecha) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  select * into v from app.vehiculo where id = p_vehiculo_id and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  if v.baja_fecha is not null then raise exception 'el vehículo ya está dado de baja' using errcode = 'P0001'; end if;
  if v_fecha > app.hoy()
     or v_fecha < (select max(vigente_desde) from app.vehiculo_placa where vehiculo_id = v.id and org_id = v_org)
     or v_fecha < (select max(vigente_desde) from app.titularidad where vehiculo_id = v.id and org_id = v_org) then
    raise exception 'fecha de baja inválida' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.vehiculo_placa set vigente_hasta = v_fecha where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  update app.titularidad set vigente_hasta = v_fecha where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  update app.vehiculo set baja_fecha = v_fecha where id = v.id;
end $$;

-- Datos del vehículo: null conserva. Quitar la línea no está soportado.
create function public.guardar_vehiculo(p_id uuid, p_codigo text, p_linea_id uuid, p_modalidad text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_codigo text := nullif(upper(trim(p_codigo)), '');
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if p_modalidad is not null and p_modalidad not in ('hoja_ruta', 'camioneta', 'radio_movil', 'volqueta') then
    raise exception 'modalidad inválida: %', p_modalidad using errcode = 'P0001';
  end if;
  if p_linea_id is not null then
    perform 1 from app.linea where id = p_linea_id and org_id = v_org;
    if not found then raise exception 'línea no encontrada' using errcode = 'P0002'; end if;
  end if;
  perform app.fijar_contexto_auditoria(null);
  update app.vehiculo set codigo = coalesce(v_codigo, codigo), linea_id = coalesce(p_linea_id, linea_id),
    modalidad = coalesce(p_modalidad, modalidad)
  where id = p_id and org_id = v_org;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
exception when unique_violation then
  get stacked diagnostics v_c = constraint_name;
  raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

-- Reactiva un vehículo de baja con el mismo id: limpia baja_fecha y abre placa y titularidad nuevas.
create function public.reactivar_vehiculo(p_id uuid, p_placa text, p_titular_id uuid, p_desde date, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_desde date;
  v_placa text := app.norm_id(p_placa);
  v app.vehiculo;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_desde := coalesce(p_desde, app.hoy());
  if coalesce(trim(p_motivo), '') = '' then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  if not isfinite(v_desde) then raise exception 'fecha inválida' using errcode = 'P0001'; end if;
  if v_desde > app.hoy() then raise exception 'la fecha no puede ser futura' using errcode = 'P0001'; end if;
  if v_placa is null then raise exception 'placa inválida' using errcode = 'P0001'; end if;
  select * into v from app.vehiculo where id = p_id and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  perform 1 from app.persona where id = p_titular_id and org_id = v_org for share;
  if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  if v.baja_fecha is null then raise exception 'el vehículo no está dado de baja' using errcode = 'P0001'; end if;
  if v_desde <= v.baja_fecha then
    raise exception 'la fecha debe ser posterior a la baja (%)', v.baja_fecha using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.vehiculo set baja_fecha = null where id = v.id;
  insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values (v_org, v.id, v_placa, v_desde);
  insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values (v_org, v.id, p_titular_id, v_desde);
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
  when deadlock_detected then
    raise exception 'otro usuario está registrando los mismos datos; reintente' using errcode = 'P0001';
end $$;

-- CON corrige solo lo que creó el mismo día (en la zona de la org); ADM, siempre.
create function app.exigir_correccion(p_creada timestamptz) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_dia date;
begin
  if app.rol_actual() = 'CON' then
    select (p_creada at time zone o.zona_horaria)::date into v_dia from app.org o where o.id = v_org;
    if v_dia <> app.hoy() then
      raise exception 'solo un administrador corrige un dato de otro día' using errcode = 'P0001';
    end if;
  end if;
end $$;
revoke execute on function app.exigir_correccion(timestamptz) from public, anon, authenticated;

-- Corrige un error de tipeo en la placa vigente (placa y/o desde; null conserva). No crea historia.
create function public.corregir_placa(p_vehiculo_id uuid, p_placa text, p_desde date, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_placa text := app.norm_id(p_placa);
  v_desde date;
  v app.vehiculo;
  p app.vehiculo_placa;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if coalesce(trim(p_motivo), '') = '' then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  if p_placa is not null and v_placa is null then raise exception 'placa inválida' using errcode = 'P0001'; end if;
  select * into v from app.vehiculo where id = p_vehiculo_id and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  if v.baja_fecha is not null then raise exception 'el vehículo está dado de baja' using errcode = 'P0001'; end if;
  select * into p from app.vehiculo_placa where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  if not found then raise exception 'el vehículo no tiene placa vigente' using errcode = 'P0001'; end if;
  v_desde := coalesce(p_desde, p.vigente_desde);
  if not isfinite(v_desde) then raise exception 'fecha inválida' using errcode = 'P0001'; end if;
  if v_desde > app.hoy() then raise exception 'la fecha no puede ser futura' using errcode = 'P0001'; end if;
  perform app.exigir_correccion(p.created_at);
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.vehiculo_placa set placa = coalesce(v_placa, placa), vigente_desde = v_desde where id = p.id;
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
  when deadlock_detected then
    raise exception 'otro usuario está registrando los mismos datos; reintente' using errcode = 'P0001';
end $$;

-- Corrige un error de tipeo en el titular vigente (persona y/o desde; null conserva). No crea historia.
create function public.corregir_titular(p_vehiculo_id uuid, p_persona_id uuid, p_desde date, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_desde date;
  v app.vehiculo;
  t app.titularidad;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if coalesce(trim(p_motivo), '') = '' then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  select * into v from app.vehiculo where id = p_vehiculo_id and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  if p_persona_id is not null then
    perform 1 from app.persona where id = p_persona_id and org_id = v_org for share;
    if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  end if;
  if v.baja_fecha is not null then raise exception 'el vehículo está dado de baja' using errcode = 'P0001'; end if;
  select * into t from app.titularidad where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  if not found then raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001'; end if;
  v_desde := coalesce(p_desde, t.vigente_desde);
  if not isfinite(v_desde) then raise exception 'fecha inválida' using errcode = 'P0001'; end if;
  if v_desde > app.hoy() then raise exception 'la fecha no puede ser futura' using errcode = 'P0001'; end if;
  perform app.exigir_correccion(t.created_at);
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.titularidad set persona_id = coalesce(p_persona_id, persona_id), vigente_desde = v_desde where id = t.id;
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
  when deadlock_detected then
    raise exception 'otro usuario está registrando los mismos datos; reintente' using errcode = 'P0001';
end $$;

-- ---------------------------------------------------------------- búsqueda (ADM, CON, AUX)
-- Una fila por persona-vehículo. Coincidencia exacta de código, placa (actual o histórica) o documento: va
-- primero y sin mínimo de caracteres. Parcial (3 caracteres, contados tras quitar símbolos si es placa o
-- documento): nombre (todas las palabras, cualquier orden, sin acentos ni mayúsculas), código, placa y, solo
-- ADM y CON, documento. Con menos de 3 y sin coincidencia exacta es un error.
-- Devuelve hasta 31 filas: 31 significa «hay más» (la pantalla muestra 30 y pide afinar).
-- AUX no recibe el documento y solo ve personas con afiliación o titularidad (vigente o pasada) o es_cliente:
-- un proveedor o trabajador puro no aparece.
create function public.buscar_socios(p_texto text)
returns table (
  persona_id uuid, persona_codigo text, nombre text, documento_enmascarado text, es_socio boolean,
  vehiculo_id uuid, vehiculo_codigo text, linea text, modalidad text, baja_fecha date, placa_actual text,
  placa_coincidente text, placa_historica boolean, coincidencia text
)
language plpgsql stable security definer set search_path = ''
as $$
#variable_conflict use_column
declare
  v_org uuid;
  v_rol app.rol;
  v_t text := btrim(regexp_replace(coalesce(p_texto, ''), '\s+', ' ', 'g'));
  v_cod text := upper(btrim(regexp_replace(coalesce(p_texto, ''), '\s+', ' ', 'g')));
  v_id text := app.norm_id(p_texto);
  v_doc text := app.norm_documento(p_texto);
  v_pats text[];
  v_cod_like text;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_org := app.org_actual();
  v_rol := app.rol_actual();
  -- una palabra por patrón, con \ % _ escapados para que se busquen como texto literal
  select coalesce(array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'), '{}')
    into v_pats from unnest(string_to_array(lower(extensions.unaccent(v_t)), ' ')) w;
  v_cod_like := '%' || replace(replace(replace(v_cod, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  return query
  with por_placa as (
    select distinct on (vp.vehiculo_id) vp.vehiculo_id, vp.placa, vp.vigente_hasta is not null as historica, vp.placa = v_id as exacta
    from app.vehiculo_placa vp
    where v_id is not null and vp.org_id = v_org
      and (vp.placa = v_id or (length(v_id) >= 3 and vp.placa like '%' || v_id || '%'))
    order by vp.vehiculo_id, (vp.placa = v_id) desc, (vp.vigente_hasta is not null), vp.vigente_desde desc
  ),
  cand as (
    -- por placa: titular vigente (o el último si el vehículo está de baja)
    select ti.persona_id, pp.vehiculo_id, pp.placa, pp.historica, 'placa'::text as coincidencia,
      case when pp.exacta then 0 else 1 end as prio
    from por_placa pp
    cross join lateral (
      select t.persona_id from app.titularidad t
      where t.org_id = v_org and t.vehiculo_id = pp.vehiculo_id order by t.vigente_desde desc limit 1
    ) ti
    union all
    -- por persona: sus vehículos vigentes (o una fila sin vehículo)
    select pe.id, ti.vehiculo_id, null, null,
      case when pe.codigo = v_cod then 'codigo' when pe.documento = v_doc then 'documento'
           when lower(extensions.unaccent(pe.nombre)) like all (v_pats) then 'nombre'
           when pe.codigo like v_cod_like then 'codigo' else 'documento' end,
      case when pe.codigo = v_cod or pe.documento = v_doc then 0 else 2 end
    from app.persona pe
    left join app.titularidad ti on ti.org_id = pe.org_id and ti.persona_id = pe.id and ti.vigente_hasta is null
    where pe.org_id = v_org
      and (v_rol <> 'AUX' or pe.es_cliente
           or exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = pe.id)
           or exists (select 1 from app.titularidad t where t.org_id = v_org and t.persona_id = pe.id))
      and (pe.codigo = v_cod or pe.documento = v_doc
           or (length(v_t) >= 3 and (
                lower(extensions.unaccent(pe.nombre)) like all (v_pats)
                or pe.codigo like v_cod_like
                or (v_rol <> 'AUX' and length(v_doc) >= 3 and pe.documento like '%' || v_doc || '%'))))
  ),
  uno as (
    select distinct on (c.persona_id, c.vehiculo_id) c.* from cand c order by c.persona_id, c.vehiculo_id, c.prio
  )
  select pe.id, pe.codigo, pe.nombre,
    case when v_rol = 'AUX' or pe.documento is null then null
         when length(pe.documento) > 3 then repeat('*', length(pe.documento) - 3) || right(pe.documento, 3)
         else repeat('*', length(pe.documento)) end,
    exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = pe.id and a.vigente_hasta is null),
    ve.id, ve.codigo, li.nombre, ve.modalidad, ve.baja_fecha,
    (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = ve.id and vp.vigente_hasta is null),
    u.placa, u.historica, u.coincidencia
  from uno u
  join app.persona pe on pe.org_id = v_org and pe.id = u.persona_id
  left join app.vehiculo ve on ve.org_id = v_org and ve.id = u.vehiculo_id
  left join app.linea li on li.org_id = v_org and li.id = ve.linea_id
  order by u.prio, u.historica nulls first, pe.nombre, ve.codigo
  limit 31;
  if not found and length(v_t) < 3 then
    raise exception 'escriba al menos 3 caracteres' using errcode = 'P0001';
  end if;
end $$;

-- ---------------------------------------------------------------- vistas (ADM, CON; AUX recibe vacío por RLS)
create view public.v_lineas with (security_invoker = true) as
  select id, codigo, nombre from app.linea;

create view public.v_personas with (security_invoker = true) as
  select p.id, p.codigo, p.nombre, p.documento, p.tipo, p.telefono, p.es_proveedor, p.es_trabajador, p.es_cliente,
    exists (select 1 from app.afiliacion a where a.org_id = p.org_id and a.persona_id = p.id and a.vigente_hasta is null) as es_socio
  from app.persona p;

create view public.v_afiliaciones with (security_invoker = true) as
  select a.id, a.persona_id, p.codigo as persona_codigo, p.nombre as persona_nombre,
    a.linea_id, l.codigo as linea_codigo, l.nombre as linea_nombre, a.vigente_desde, a.vigente_hasta
  from app.afiliacion a
  join app.persona p on p.org_id = a.org_id and p.id = a.persona_id
  join app.linea l on l.org_id = a.org_id and l.id = a.linea_id;

create view public.v_vehiculos with (security_invoker = true) as
  select v.id, v.codigo, v.modalidad, v.linea_id, l.nombre as linea_nombre, v.baja_fecha,
    vp.placa as placa_actual, t.persona_id as titular_id, p.codigo as titular_codigo, p.nombre as titular_nombre
  from app.vehiculo v
  left join app.linea l on l.org_id = v.org_id and l.id = v.linea_id
  left join app.vehiculo_placa vp on vp.org_id = v.org_id and vp.vehiculo_id = v.id and vp.vigente_hasta is null
  left join app.titularidad t on t.org_id = v.org_id and t.vehiculo_id = v.id and t.vigente_hasta is null
  left join app.persona p on p.org_id = t.org_id and p.id = t.persona_id;

-- Placas y titulares de cada vehículo con su vigencia; filtrar por fecha da el estado de entonces.
create view public.v_historial_vehiculo with (security_invoker = true) as
  select vehiculo_id, 'placa'::text as tipo, placa as valor, null::uuid as persona_id, vigente_desde, vigente_hasta
  from app.vehiculo_placa
  union all
  select t.vehiculo_id, 'titular', p.nombre, t.persona_id, t.vigente_desde, t.vigente_hasta
  from app.titularidad t join app.persona p on p.org_id = t.org_id and p.id = t.persona_id;

revoke all on public.v_lineas, public.v_personas, public.v_afiliaciones, public.v_vehiculos, public.v_historial_vehiculo
  from public, anon, authenticated;
grant select on public.v_lineas, public.v_personas, public.v_afiliaciones, public.v_vehiculos, public.v_historial_vehiculo to authenticated;

-- ---------------------------------------------------------------- permisos de ejecución
revoke execute on function
  public.guardar_linea(text, text),
  public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean),
  public.afiliar(uuid, uuid, date),
  public.dar_baja_afiliacion(uuid, date, text),
  public.registrar_vehiculo(text, text, uuid, text, uuid, date),
  public.cambiar_placa(uuid, text, date, text),
  public.transferir_vehiculo(uuid, uuid, date, text),
  public.dar_baja_vehiculo(uuid, date, text),
  public.guardar_vehiculo(uuid, text, uuid, text),
  public.reactivar_vehiculo(uuid, text, uuid, date, text),
  public.corregir_placa(uuid, text, date, text),
  public.corregir_titular(uuid, uuid, date, text),
  public.buscar_socios(text)
  from public, anon;
grant execute on function
  public.guardar_linea(text, text),
  public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean),
  public.afiliar(uuid, uuid, date),
  public.dar_baja_afiliacion(uuid, date, text),
  public.registrar_vehiculo(text, text, uuid, text, uuid, date),
  public.cambiar_placa(uuid, text, date, text),
  public.transferir_vehiculo(uuid, uuid, date, text),
  public.dar_baja_vehiculo(uuid, date, text),
  public.guardar_vehiculo(uuid, text, uuid, text),
  public.reactivar_vehiculo(uuid, text, uuid, date, text),
  public.corregir_placa(uuid, text, date, text),
  public.corregir_titular(uuid, uuid, date, text),
  public.buscar_socios(text)
  to authenticated;
