-- PLA-01 (Anett, PR #140) con los nombres acordados en SIS-88: trabajadores, su contrato por fecha, conceptos de planilla y parámetros laborales.
-- El cargo y el haber no se pisan: cada cambio es un contrato con su fecha. Quien se retiró puede volver a entrar.
-- Ningún porcentaje ni monto viene en el código: los carga la contadora. Datos personales y sueldos: solo Administración y Contabilidad.

-- ---------------------------------------------------------------- tablas
create table if not exists app.trabajador (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  persona_id uuid not null,
  fecha_ingreso date not null,
  fecha_retiro date,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, id),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  check (fecha_retiro is null or fecha_retiro >= fecha_ingreso),
  -- Una persona puede tener varios periodos, pero nunca dos a la vez.
  constraint trabajador_sin_solape exclude using gist (
    org_id extensions.gist_uuid_ops with =, persona_id extensions.gist_uuid_ops with =, daterange(fecha_ingreso, fecha_retiro, '[]') with &&)
);
create table if not exists app.trabajador_contrato (
  org_id uuid not null,
  trabajador_id uuid not null,
  desde date not null,
  cargo text check (char_length(btrim(cargo)) between 1 and 80),
  haber_basico numeric(18, 2) not null check (haber_basico >= 0),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  primary key (trabajador_id, desde),
  foreign key (org_id, trabajador_id) references app.trabajador (org_id, id)
);
-- El porcentaje de un concepto se busca en parametro_laboral con su código: por eso no puede llamarse como un parámetro fijo.
create table if not exists app.planilla_concepto (
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Z0-9_]{1,20}$' and codigo not in ('SMN', 'AGUINALDO_DIAS', 'INDEMNIZACION_DIAS', 'DESAHUCIO_MESES')),
  nombre text not null check (char_length(btrim(nombre)) between 1 and 60),
  clase text not null check (clase in ('ingreso', 'descuento')),
  modo text not null check (modo in ('fijo', 'porcentaje')),
  activo boolean not null default true,
  primary key (org_id, codigo),
  unique (org_id, nombre)
);
create table if not exists app.parametro_laboral (
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Z0-9_]{1,20}$'),
  desde date not null,
  valor numeric(18, 6) not null check (valor >= 0),
  primary key (org_id, codigo, desde)
);

alter table app.trabajador enable row level security;
alter table app.trabajador_contrato enable row level security;
alter table app.planilla_concepto enable row level security;
alter table app.parametro_laboral enable row level security;
revoke all on app.trabajador, app.trabajador_contrato, app.planilla_concepto, app.parametro_laboral from public, anon, authenticated;
do $$ begin create trigger no_borrar before delete on app.trabajador for each row execute function app.no_borrar(); exception when duplicate_object then null; end $$;
do $$ begin create trigger no_borrar before delete on app.trabajador_contrato for each row execute function app.no_borrar(); exception when duplicate_object then null; end $$;
do $$ begin create trigger no_borrar before delete on app.planilla_concepto for each row execute function app.no_borrar(); exception when duplicate_object then null; end $$;
do $$ begin create trigger no_borrar before delete on app.parametro_laboral for each row execute function app.no_borrar(); exception when duplicate_object then null; end $$;
select app.auditar_tabla('app.trabajador');
select app.auditar_tabla('app.trabajador_contrato');
select app.auditar_tabla('app.planilla_concepto');
select app.auditar_tabla('app.parametro_laboral');
comment on table app.trabajador is 'bitacora:{"modulo":"Contabilidad","nombre":"trabajador","registro":["persona_id","fecha_ingreso"]}';
comment on table app.trabajador_contrato is 'bitacora:{"modulo":"Contabilidad","nombre":"contrato de trabajador","registro":["trabajador_id","desde"]}';
comment on table app.planilla_concepto is 'bitacora:{"modulo":"Contabilidad","nombre":"concepto de planilla","registro":["codigo","nombre"]}';
comment on table app.parametro_laboral is 'bitacora:{"modulo":"Contabilidad","nombre":"parámetro laboral","registro":["codigo","desde"]}';

-- La bitácora nombra al trabajador de un contrato, una planilla o un finiquito.
do $$
declare
  v_def text := pg_get_functiondef('app.bitacora_nombre(uuid, text, text)'::regprocedure);
  v_antes text := '    when ''user_id'' then';
begin
  if (length(v_def) - length(replace(v_def, v_antes, ''))) <> length(v_antes) then
    raise exception 'bitacora_nombre cambió: revisar esta migración';
  end if;
  execute replace(v_def, v_antes, '    when ''trabajador_id'' then (select x.nombre from app.trabajador t join app.persona x on x.org_id = t.org_id and x.id = t.persona_id where t.org_id = p_org and t.id = v_id)
' || v_antes);
end $$;

-- Los sueldos no se leen por la bitácora: ahí entran también el delegado y los fiscalizadores.
do $do$
begin
  execute format('create or replace function app.bitacora_ocultas(p_rol app.rol) returns text[] language sql immutable set search_path = '''' as %L',
    'select (' || (select rtrim(btrim(f.prosrc, E' \n'), ';') from pg_catalog.pg_proc f where f.oid = 'app.bitacora_ocultas(app.rol)'::regprocedure)
    || ') || case when p_rol in (''ADM'', ''CON'') then array[]::text[] else array[''trabajador'', ''trabajador_contrato''] end');
end $do$;

-- ---------------------------------------------------------------- ayudas
-- Trabajadores, planillas y finiquitos van de a uno. Después del candado del plan y antes del periodo.
create function app.planilla_candado(p_org uuid) returns void language plpgsql set search_path = '' as $$
begin
  perform app.bloquear_plan_compartido(p_org);
  perform pg_advisory_xact_lock(hashtextextended('planilla:' || p_org::text, 0));
end $$;

create function app.trabajador_contrato_al(p_org uuid, p_trabajador uuid, p_fecha date) returns app.trabajador_contrato language sql stable set search_path = '' as $$
  select c from app.trabajador_contrato c where c.org_id = p_org and c.trabajador_id = p_trabajador and c.desde <= p_fecha order by c.desde desc limit 1
$$;

create function app.parametro_laboral_al(p_org uuid, p_codigo text, p_fecha date) returns numeric language sql stable set search_path = '' as $$
  select v.valor from app.parametro_laboral v where v.org_id = p_org and v.codigo = p_codigo and v.desde <= p_fecha order by v.desde desc limit 1
$$;

create function app.trabajador_haber(p_haber numeric) returns numeric language plpgsql immutable set search_path = '' as $$
begin
  if p_haber is null or not (p_haber >= 0 and p_haber <= 1000000 and p_haber = round(p_haber, 2)) then
    raise exception 'Escribe el haber básico del mes, con hasta 2 decimales.' using errcode = 'P0001';
  end if;
  return p_haber;
end $$;
revoke all on function app.planilla_candado(uuid), app.trabajador_contrato_al(uuid, uuid, date), app.parametro_laboral_al(uuid, text, date), app.trabajador_haber(numeric)
  from public, anon, authenticated;

-- ---------------------------------------------------------------- trabajadores
create function public.trabajadores() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date := app.hoy(v_org);
begin
  perform app.exigir_rol('ADM', 'CON');
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', t.id, 'nombre', p.nombre, 'documento', p.documento, 'ingreso', t.fecha_ingreso, 'retiro', t.fecha_retiro, 'cargo', k.cargo, 'haber', k.haber_basico,
             'contratos', (select coalesce(jsonb_agg(jsonb_build_object('desde', c.desde, 'cargo', c.cargo, 'haber', c.haber_basico) order by c.desde desc), '[]')
                           from app.trabajador_contrato c where c.org_id = v_org and c.trabajador_id = t.id))
           order by t.fecha_retiro is not null, p.nombre, t.fecha_ingreso)
    from app.trabajador t join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
    -- El contrato de hoy; si todavía no entró, el de su ingreso, y si ya se retiró, el de su retiro.
    left join lateral app.trabajador_contrato_al(v_org, t.id, greatest(t.fecha_ingreso, least(v_hoy, t.fecha_retiro))) k on true
    where t.org_id = v_org), '[]');
end $$;

-- Alta o nueva contratación de una persona que ya está registrada, con su primer contrato.
create function public.registrar_trabajador(p_persona uuid, p_ingreso date, p_cargo text, p_haber numeric) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_cargo text;
  v_haber numeric;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_cargo := app.obl_texto(to_jsonb(p_cargo), 'el cargo', 80, false);
  v_haber := app.trabajador_haber(p_haber);
  if p_ingreso is null or not isfinite(p_ingreso) or p_ingreso < '1950-01-01' or p_ingreso > app.hoy(v_org) + 366 then
    raise exception 'Revisa la fecha de ingreso.' using errcode = 'P0001';
  end if;
  perform app.planilla_candado(v_org);
  if not exists (select 1 from app.persona p where p.org_id = v_org and p.id = p_persona and p.tipo = 'natural') then
    raise exception 'Elige una persona natural ya registrada.' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.trabajador t where t.org_id = v_org and t.persona_id = p_persona and (t.fecha_retiro is null or t.fecha_retiro >= p_ingreso)) then
    raise exception 'Esta persona ya está registrada como trabajadora en esas fechas. Para volver a contratarla, pon antes su fecha de retiro: el nuevo ingreso va después.' using errcode = 'P0001';
  end if;
  insert into app.trabajador (org_id, persona_id, fecha_ingreso) values (v_org, p_persona, p_ingreso) returning id into v_id;
  insert into app.trabajador_contrato (org_id, trabajador_id, desde, cargo, haber_basico) values (v_org, v_id, p_ingreso, v_cargo, v_haber);
  return v_id;
end $$;

-- Un cambio de cargo o de haber es un contrato nuevo desde su fecha. La misma fecha corrige ese contrato.
create function public.guardar_trabajador_contrato(p_trabajador uuid, p_desde date, p_cargo text, p_haber numeric) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_cargo text;
  v_haber numeric;
  v_t app.trabajador;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_cargo := app.obl_texto(to_jsonb(p_cargo), 'el cargo', 80, false);
  v_haber := app.trabajador_haber(p_haber);
  perform app.planilla_candado(v_org);
  select * into v_t from app.trabajador t where t.org_id = v_org and t.id = p_trabajador;
  if not found then
    raise exception 'el trabajador no existe' using errcode = 'P0002';
  end if;
  if p_desde is null or not isfinite(p_desde) or p_desde < v_t.fecha_ingreso or p_desde > coalesce(v_t.fecha_retiro, app.hoy(v_org) + 366) then
    raise exception 'El cambio va desde su ingreso (%) y no pasa de su retiro ni de un año adelante.', to_char(v_t.fecha_ingreso, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  insert into app.trabajador_contrato (org_id, trabajador_id, desde, cargo, haber_basico) values (v_org, p_trabajador, p_desde, v_cargo, v_haber)
  on conflict (trabajador_id, desde) do update set cargo = excluded.cargo, haber_basico = excluded.haber_basico;
end $$;

-- Retiro y correcciones de fechas. Una fecha vacía no cambia nada: para quitar el retiro hay que pedirlo.
create function public.guardar_trabajador_fechas(p_trabajador uuid, p_ingreso date, p_retiro date, p_quitar_retiro boolean default false) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_t app.trabajador;
  v_ingreso date;
  v_retiro date;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  select * into v_t from app.trabajador t where t.org_id = v_org and t.id = p_trabajador;
  if not found then
    raise exception 'el trabajador no existe' using errcode = 'P0002';
  end if;
  if p_quitar_retiro and p_retiro is not null then
    raise exception 'Escribe la fecha de retiro o quítala, no las dos cosas.' using errcode = 'P0001';
  end if;
  v_ingreso := coalesce(p_ingreso, v_t.fecha_ingreso);
  v_retiro := case when p_quitar_retiro then null else coalesce(p_retiro, v_t.fecha_retiro) end;
  if not isfinite(v_ingreso) or v_ingreso < '1950-01-01' or v_ingreso > app.hoy(v_org) + 366 then
    raise exception 'Revisa la fecha de ingreso.' using errcode = 'P0001';
  end if;
  if not isfinite(p_retiro) or p_retiro < '2027-01-01' or p_retiro > app.hoy(v_org) + 366 then
    raise exception 'La fecha de retiro es de 2027 en adelante (el sistema empieza ese año) y no pasa de un año adelante.' using errcode = 'P0001';
  end if;
  if v_retiro < v_ingreso then
    raise exception 'La fecha de retiro no puede ser anterior al ingreso.' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.trabajador t where t.org_id = v_org and t.persona_id = v_t.persona_id and t.id <> v_t.id
             and daterange(t.fecha_ingreso, t.fecha_retiro, '[]') && daterange(v_ingreso, v_retiro, '[]')) then
    raise exception 'Con esas fechas se cruza con otro periodo de trabajo de la misma persona.' using errcode = 'P0001';
  end if;
  -- Con un finiquito aprobado, las fechas con que se calculó ya no cambian. La tabla nace en la migración del finiquito.
  if (v_ingreso <> v_t.fecha_ingreso or v_retiro is distinct from v_t.fecha_retiro)
     and exists (select 1 from app.finiquito f where f.org_id = v_org and f.trabajador_id = v_t.id and f.estado = 'aprobado') then
    raise exception 'Tiene un finiquito aprobado: anúlalo antes de cambiar sus fechas de ingreso o retiro.' using errcode = 'P0001';
  end if;
  if v_ingreso <> v_t.fecha_ingreso then
    if exists (select 1 from app.trabajador_contrato c where c.org_id = v_org and c.trabajador_id = v_t.id and c.desde > v_t.fecha_ingreso and c.desde <= v_ingreso) then
      raise exception 'Hay un cambio de cargo o haber antes de ese ingreso: corrígelo primero.' using errcode = 'P0001';
    end if;
    -- El primer contrato empieza con el ingreso.
    update app.trabajador_contrato c set desde = v_ingreso where c.org_id = v_org and c.trabajador_id = v_t.id and c.desde = v_t.fecha_ingreso;
  end if;
  update app.trabajador t set fecha_ingreso = v_ingreso, fecha_retiro = v_retiro where t.org_id = v_org and t.id = v_t.id;
end $$;

-- ---------------------------------------------------------------- conceptos y parámetros
create function public.planilla_configuracion() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return jsonb_build_object(
    'conceptos', (select coalesce(jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'clase', k.clase, 'modo', k.modo, 'activo', k.activo) order by k.activo desc, k.clase desc, k.nombre), '[]')
                  from app.planilla_concepto k where k.org_id = v_org),
    'parametros', (select coalesce(jsonb_agg(jsonb_build_object('codigo', v.codigo, 'desde', v.desde, 'valor', v.valor) order by v.codigo, v.desde desc), '[]')
                   from app.parametro_laboral v where v.org_id = v_org));
end $$;

create function public.guardar_planilla_concepto(p_codigo text, p_nombre text, p_clase text, p_modo text, p_activo boolean, p_nuevo boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_codigo text := upper(btrim(p_codigo));
  v_nombre text;
  v_antes app.planilla_concepto;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_nombre := app.obl_texto(to_jsonb(p_nombre), 'el nombre', 60, true);
  if v_codigo is null or v_codigo !~ '^[A-Z0-9_]{1,20}$' or v_codigo in ('SMN', 'AGUINALDO_DIAS', 'INDEMNIZACION_DIAS', 'DESAHUCIO_MESES') then
    raise exception 'El código son hasta 20 letras sin acento, números o guion bajo, y no puede ser el de un parámetro fijo.' using errcode = 'P0001';
  end if;
  if p_clase is null or p_clase not in ('ingreso', 'descuento') or p_modo is null or p_modo not in ('fijo', 'porcentaje') or p_activo is null then
    raise exception 'Elige si suma o descuenta y si es un importe o un porcentaje.' using errcode = 'P0001';
  end if;
  perform app.planilla_candado(v_org);
  select * into v_antes from app.planilla_concepto k where k.org_id = v_org and k.codigo = v_codigo;
  if found and p_nuevo then
    raise exception 'Ya hay un concepto con el código %.', v_codigo using errcode = 'P0001';
  end if;
  if not found and p_nuevo is not true then
    raise exception 'el concepto no existe' using errcode = 'P0002';
  end if;
  if v_antes.clase <> p_clase then
    raise exception 'Un concepto no pasa de sumar a descontar: apaga este y crea otro.' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.planilla_concepto k where k.org_id = v_org and k.codigo <> v_codigo and lower(k.nombre) = lower(v_nombre)) then
    raise exception 'Ya hay un concepto con ese nombre.' using errcode = 'P0001';
  end if;
  insert into app.planilla_concepto (org_id, codigo, nombre, clase, modo, activo) values (v_org, v_codigo, v_nombre, p_clase, p_modo, p_activo)
  on conflict (org_id, codigo) do update set nombre = excluded.nombre, modo = excluded.modo, activo = excluded.activo;
end $$;

-- Un valor rige desde su fecha hasta el siguiente. La misma fecha corrige ese valor.
create function public.guardar_parametro_laboral(p_codigo text, p_desde date, p_valor numeric) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_concepto boolean;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  v_concepto := exists (select 1 from app.planilla_concepto k where k.org_id = v_org and k.codigo = p_codigo and k.modo = 'porcentaje');
  if not v_concepto and (p_codigo is null or p_codigo not in ('SMN', 'AGUINALDO_DIAS', 'INDEMNIZACION_DIAS', 'DESAHUCIO_MESES')) then
    raise exception 'Elige el parámetro de la lista.' using errcode = 'P0001';
  end if;
  if p_desde is null or not isfinite(p_desde) or p_desde < '2027-01-01' or p_desde > app.hoy(v_org) + 366 then
    raise exception 'La fecha desde la que rige es de 2027 en adelante y no pasa de un año adelante.' using errcode = 'P0001';
  end if;
  if p_valor is null or not (p_valor >= 0 and p_valor <= case when v_concepto then 100 else 1000000 end and p_valor = round(p_valor, 6)) then
    raise exception 'Revisa el valor: un porcentaje va de 0 a 100.' using errcode = 'P0001';
  end if;
  insert into app.parametro_laboral (org_id, codigo, desde, valor) values (v_org, p_codigo, p_desde, p_valor)
  on conflict (org_id, codigo, desde) do update set valor = excluded.valor;
end $$;

revoke all on function public.trabajadores(), public.registrar_trabajador(uuid, date, text, numeric), public.guardar_trabajador_contrato(uuid, date, text, numeric),
  public.guardar_trabajador_fechas(uuid, date, date, boolean), public.planilla_configuracion(), public.guardar_planilla_concepto(text, text, text, text, boolean, boolean),
  public.guardar_parametro_laboral(text, date, numeric) from public, anon;
grant execute on function public.trabajadores(), public.registrar_trabajador(uuid, date, text, numeric), public.guardar_trabajador_contrato(uuid, date, text, numeric),
  public.guardar_trabajador_fechas(uuid, date, date, boolean), public.planilla_configuracion(), public.guardar_planilla_concepto(text, text, text, text, boolean, boolean),
  public.guardar_parametro_laboral(text, date, numeric) to authenticated;
