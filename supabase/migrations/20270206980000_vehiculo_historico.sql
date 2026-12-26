-- La lista anterior marca con «(0)» a los bloqueados y a quien vendió su herramienta: se guardan como historial (contadora, 26-dic).
-- registrar_vehiculo deja la placa abierta y choca con el comprador que ya la tiene; aquí el vehículo nace dado de baja, con un solo día de vigencia.
create function public.registrar_vehiculo_baja(p_modalidad text, p_linea_id uuid, p_placa text, p_titular_id uuid, p_fecha date, p_anio int, p_nota text, p_motivo text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_placa text := app.norm_id(p_placa);
  v_id uuid;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > app.hoy() then
    raise exception 'fecha de baja inválida' using errcode = 'P0001';
  end if;
  if p_modalidad is null or p_modalidad not in ('hoja_ruta', 'camioneta', 'radio_movil', 'volqueta') then
    raise exception 'modalidad inválida: %', p_modalidad using errcode = 'P0001';
  end if;
  if p_anio is not null and p_anio not between 1950 and extract(year from app.hoy())::int + 1 then
    raise exception 'el año del vehículo no es válido' using errcode = 'P0001';
  end if;
  if v_placa is null then raise exception 'placa inválida' using errcode = 'P0001'; end if;
  if btrim(coalesce(p_motivo, '')) = '' then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  perform 1 from app.persona where id = p_titular_id and org_id = v_org for share;
  if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  if p_linea_id is not null then
    perform 1 from app.linea where id = p_linea_id and org_id = v_org;
    if not found then raise exception 'línea no encontrada' using errcode = 'P0002'; end if;
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  insert into app.vehiculo (org_id, codigo, linea_id, modalidad, anio, nota, baja_fecha)
  values (v_org, app.codigo_siguiente('VEH'), p_linea_id, p_modalidad, p_anio, app.obl_texto(to_jsonb(p_nota), 'la nota', 500, false), p_fecha)
  returning id into v_id;
  insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta) values (v_org, v_id, v_placa, p_fecha, p_fecha);
  insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde, vigente_hasta) values (v_org, v_id, p_titular_id, p_fecha, p_fecha);
  return v_id;
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;
revoke all on function public.registrar_vehiculo_baja(text, uuid, text, uuid, date, int, text, text) from public, anon;
grant execute on function public.registrar_vehiculo_baja(text, uuid, text, uuid, date, int, text, text) to authenticated;
