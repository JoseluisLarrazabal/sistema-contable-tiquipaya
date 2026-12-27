alter table app.persona add column if not exists tipo_ingreso text;

drop view if exists public.v_personas;
create view public.v_personas with (security_invoker = true) as
  select p.id, p.codigo, p.nombre, p.documento, p.tipo, p.telefono, p.es_proveedor, p.es_trabajador, p.es_cliente,
    p.fecha_nacimiento, p.tipo_ingreso, p.ahorro_habitual,
    exists (select 1 from app.afiliacion a where a.org_id = p.org_id and a.persona_id = p.id and a.vigente_hasta is null) as es_socio
  from app.persona p;

revoke all on public.v_personas from public, anon, authenticated;
grant select on public.v_personas to authenticated;

-- Recrear guardar_persona con p_tipo_ingreso al final.
drop function if exists public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, date);
create function public.guardar_persona(
  p_id uuid, p_codigo text, p_nombre text, p_documento text, p_tipo text, p_telefono text default null,
  p_es_proveedor boolean default null, p_es_trabajador boolean default null, p_es_cliente boolean default null,
  p_fecha_nacimiento date default null, p_tipo_ingreso text default null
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
    insert into app.persona (org_id, codigo, nombre, documento, tipo, telefono, es_proveedor, es_trabajador, es_cliente, fecha_nacimiento, tipo_ingreso)
    values (v_org, coalesce(v_codigo, app.codigo_siguiente('PER')), v_nombre, v_doc, p_tipo, nullif(trim(p_telefono), ''),
            coalesce(p_es_proveedor, false), coalesce(p_es_trabajador, false), coalesce(p_es_cliente, false),
            p_fecha_nacimiento, nullif(trim(p_tipo_ingreso), ''))
    returning id into v_id;
  else
    update app.persona set codigo = coalesce(v_codigo, codigo), nombre = coalesce(v_nombre, nombre), tipo = coalesce(p_tipo, tipo),
      documento = case when p_documento is null then documento else v_doc end,
      telefono = case when p_telefono is null then telefono else nullif(trim(p_telefono), '') end,
      es_proveedor = coalesce(p_es_proveedor, es_proveedor), es_trabajador = coalesce(p_es_trabajador, es_trabajador),
      es_cliente = coalesce(p_es_cliente, es_cliente),
      fecha_nacimiento = coalesce(p_fecha_nacimiento, fecha_nacimiento),
      tipo_ingreso = case when p_tipo_ingreso is null then tipo_ingreso else nullif(trim(p_tipo_ingreso), '') end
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

revoke execute on function public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, date, text) from public, anon;
grant execute on function public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, date, text) to authenticated;
