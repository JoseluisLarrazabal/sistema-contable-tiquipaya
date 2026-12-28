-- Corrige la firma de guardar_vehiculo: la migración 20270206100000 intentó parchar la firma antigua
-- (sin p_es_doble ni p_nro_movil) y no se aplicó. Esta migración redefine la función con todos los
-- parámetros que la pantalla envía (código, línea, modalidad, doble herramienta, n.º de móvil, año y nota).
drop function if exists public.guardar_vehiculo(uuid, text, uuid, text, boolean, text);

create or replace function public.guardar_vehiculo(
  p_id uuid,
  p_codigo text,
  p_linea_id uuid,
  p_modalidad text,
  p_es_doble boolean default null,
  p_nro_movil text default null,
  p_anio integer default null,
  p_nota text default null
) returns void
language plpgsql
security definer
set search_path = ''
as $function$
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
  if p_anio is not null and p_anio <> 0 and (p_anio < 1950 or p_anio > extract(year from app.hoy())::int + 1) then
    raise exception 'el año del vehículo no es válido' using errcode = 'P0001';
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
    nro_movil = case when p_nro_movil is null then nro_movil else nullif(trim(p_nro_movil), '') end,
    anio = case when p_anio is null then anio when p_anio = 0 then null else p_anio end,
    nota = case when p_nota is null then nota else nullif(btrim(p_nota), '') end
  where id = p_id and org_id = v_org;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
exception when unique_violation then
  get stacked diagnostics v_c = constraint_name;
  raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $function$;

revoke all on function public.guardar_vehiculo(uuid, text, uuid, text, boolean, text, integer, text) from public, anon;
grant execute on function public.guardar_vehiculo(uuid, text, uuid, text, boolean, text, integer, text) to authenticated;

notify pgrst, 'reload schema';
