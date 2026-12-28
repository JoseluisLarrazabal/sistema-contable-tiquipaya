-- Campos nuevos en persona y vehículo: fecha de nacimiento, es_doble (titular vs doble) y nro de móvil.
-- Las funciones se recrean con los parámetros nuevos al final (default null conserva el valor actual).

alter table app.persona add column if not exists fecha_nacimiento date;
alter table app.vehiculo add column if not exists es_doble boolean not null default false;
alter table app.vehiculo add column if not exists nro_movil text;

drop view if exists public.v_personas;
create view public.v_personas with (security_invoker = true) as
  select p.id, p.codigo, p.nombre, p.documento, p.tipo, p.telefono, p.es_proveedor, p.es_trabajador, p.es_cliente,
    p.fecha_nacimiento,
    exists (select 1 from app.afiliacion a where a.org_id = p.org_id and a.persona_id = p.id and a.vigente_hasta is null) as es_socio
  from app.persona p;

drop view if exists public.v_vehiculos;
create view public.v_vehiculos with (security_invoker = true) as
  select v.id, v.codigo, v.modalidad, v.linea_id, l.nombre as linea_nombre, v.baja_fecha, v.es_doble, v.nro_movil,
    vp.placa as placa_actual, t.persona_id as titular_id, p.codigo as titular_codigo, p.nombre as titular_nombre
  from app.vehiculo v
  left join app.linea l on l.org_id = v.org_id and l.id = v.linea_id
  left join app.vehiculo_placa vp on vp.org_id = v.org_id and vp.vehiculo_id = v.id and vp.vigente_hasta is null
  left join app.titularidad t on t.org_id = v.org_id and t.vehiculo_id = v.id and t.vigente_hasta is null
  left join app.persona p on p.org_id = t.org_id and p.id = t.persona_id;

revoke all on public.v_personas, public.v_vehiculos from public, anon, authenticated;
grant select on public.v_personas, public.v_vehiculos to authenticated;

-- guardar_persona: agrega p_fecha_nacimiento al final.
drop function if exists public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean);
create function public.guardar_persona(
  p_id uuid, p_codigo text, p_nombre text, p_documento text, p_tipo text, p_telefono text default null,
  p_es_proveedor boolean default null, p_es_trabajador boolean default null, p_es_cliente boolean default null,
  p_fecha_nacimiento date default null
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
    insert into app.persona (org_id, codigo, nombre, documento, tipo, telefono, es_proveedor, es_trabajador, es_cliente, fecha_nacimiento)
    values (v_org, coalesce(v_codigo, app.codigo_siguiente('PER')), v_nombre, v_doc, p_tipo, nullif(trim(p_telefono), ''),
            coalesce(p_es_proveedor, false), coalesce(p_es_trabajador, false), coalesce(p_es_cliente, false), p_fecha_nacimiento)
    returning id into v_id;
  else
    update app.persona set codigo = coalesce(v_codigo, codigo), nombre = coalesce(v_nombre, nombre), tipo = coalesce(p_tipo, tipo),
      documento = case when p_documento is null then documento else v_doc end,
      telefono = case when p_telefono is null then telefono else nullif(trim(p_telefono), '') end,
      es_proveedor = coalesce(p_es_proveedor, es_proveedor), es_trabajador = coalesce(p_es_trabajador, es_trabajador),
      es_cliente = coalesce(p_es_cliente, es_cliente),
      fecha_nacimiento = coalesce(p_fecha_nacimiento, fecha_nacimiento)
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

-- registrar_vehiculo: agrega p_es_doble y p_nro_movil al final.
drop function if exists public.registrar_vehiculo(text, text, uuid, text, uuid, date);
create function public.registrar_vehiculo(
  p_codigo text, p_modalidad text, p_linea_id uuid, p_placa text, p_titular_id uuid, p_desde date default null,
  p_es_doble boolean default null, p_nro_movil text default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_desde date;
  v_placa text := app.norm_id(p_placa);
  v_id uuid;
  v_c text;
  v_nro text := nullif(trim(p_nro_movil), '');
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
  insert into app.vehiculo (org_id, codigo, linea_id, modalidad, es_doble, nro_movil)
  values (v_org, coalesce(nullif(upper(trim(p_codigo)), ''), app.codigo_siguiente('VEH')), p_linea_id, p_modalidad,
          coalesce(p_es_doble, false), v_nro)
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

-- guardar_vehiculo: agrega p_es_doble y p_nro_movil al final.
drop function if exists public.guardar_vehiculo(uuid, text, uuid, text);
create function public.guardar_vehiculo(p_id uuid, p_codigo text, p_linea_id uuid, p_modalidad text,
  p_es_doble boolean default null, p_nro_movil text default null)
returns void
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
  update app.vehiculo set
    codigo = coalesce(v_codigo, codigo),
    linea_id = coalesce(p_linea_id, linea_id),
    modalidad = coalesce(p_modalidad, modalidad),
    es_doble = coalesce(p_es_doble, es_doble),
    nro_movil = case when p_nro_movil is null then nro_movil else nullif(trim(p_nro_movil), '') end
  where id = p_id and org_id = v_org;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
exception when unique_violation then
  get stacked diagnostics v_c = constraint_name;
  raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

-- Permisos.
revoke execute on function
  public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, date),
  public.registrar_vehiculo(text, text, uuid, text, uuid, date, boolean, text),
  public.guardar_vehiculo(uuid, text, uuid, text, boolean, text)
  from public, anon;
grant execute on function
  public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, date),
  public.registrar_vehiculo(text, text, uuid, text, uuid, date, boolean, text),
  public.guardar_vehiculo(uuid, text, uuid, text, boolean, text)
  to authenticated;
