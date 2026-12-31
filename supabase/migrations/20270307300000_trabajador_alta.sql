-- Un trabajador no es un socio (CTO y CEO, 31-dic): su alta crea la persona y su periodo de trabajo en la misma transacción, sin afiliarla
-- ni darle vehículo. registrar_trabajador sigue igual para quien ya está en el sistema (y para la web publicada).

-- No escribe nada cuando hay que preguntar antes: {existe} = ese C.I. ya es de alguien; {homonimo} = código de otra persona con ese nombre.
-- p_usar_persona es a quien se mostró y se confirmó: solo se le registra si el C.I. sigue siendo suyo.
create function public.registrar_trabajador_nuevo(p_nombre text, p_documento text, p_telefono text, p_ingreso date, p_cargo text, p_haber numeric,
  p_otro_homonimo boolean default false, p_usar_persona uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_nombre text;
  v_doc text;
  v_tel text;
  v_persona app.persona;
  v_otro text;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_nombre := app.obl_texto(to_jsonb(p_nombre), 'el nombre completo', 120, true);
  v_tel := app.obl_texto(to_jsonb(p_telefono), 'el teléfono', 30, false);
  v_doc := app.norm_documento(app.obl_texto(to_jsonb(p_documento), 'el C.I.', 30, true));
  if v_doc is null or v_doc !~ '[0-9]' then
    raise exception 'Escribe el número de C.I.' using errcode = 'P0001';
  end if;
  -- El mismo candado de siempre para trabajadores: dos envíos seguidos entran de a uno y el segundo ya ve a la persona.
  perform app.planilla_candado(v_org);
  select * into v_persona from app.persona p where p.org_id = v_org and p.documento = v_doc;
  if found then
    -- Lo que registrar_trabajador rechazaría se dice de entrada, sin ofrecer usar a esa persona.
    if v_persona.tipo <> 'natural' then
      raise exception 'Ese C.I. está registrado a nombre de %, que es una empresa. Revisa el número.', v_persona.nombre using errcode = 'P0001';
    end if;
    if exists (select 1 from app.trabajador t where t.org_id = v_org and t.persona_id = v_persona.id and (t.fecha_retiro is null or t.fecha_retiro >= p_ingreso)) then
      raise exception '% ya está en Trabajadores en esas fechas. Para volver a contratar a esta persona, pon antes su fecha de retiro: el nuevo ingreso va después.', v_persona.nombre using errcode = 'P0001';
    end if;
    if p_usar_persona = v_persona.id then
      return jsonb_build_object('id', public.registrar_trabajador(v_persona.id, p_ingreso, p_cargo, p_haber));
    end if;
    return jsonb_build_object('existe', jsonb_build_object('id', v_persona.id, 'nombre', v_persona.nombre));
  end if;
  if p_usar_persona is not null then
    raise exception 'Ese C.I. ya no es de la persona que confirmaste. Revisa y vuelve a enviar.' using errcode = 'P0001';
  end if;
  if p_otro_homonimo is not true then
    v_otro := public.persona_con_nombre(v_nombre);
    if v_otro is not null then
      return jsonb_build_object('homonimo', v_otro);
    end if;
  end if;
  v_id := public.guardar_persona(null, null, v_nombre, v_doc, 'natural', v_tel, false, true, false);
  -- Si el alta rechaza la fecha, el cargo o el haber, la persona tampoco queda.
  return jsonb_build_object('id', public.registrar_trabajador(v_id, p_ingreso, p_cargo, p_haber));
end $$;
revoke all on function public.registrar_trabajador_nuevo(text, text, text, date, text, numeric, boolean, uuid) from public, anon;
grant execute on function public.registrar_trabajador_nuevo(text, text, text, date, text, numeric, boolean, uuid) to authenticated;

-- La ficha del trabajador muestra también su teléfono. Lo demás, igual que en 20270209100000.
create or replace function public.trabajadores() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date := app.hoy(v_org);
begin
  perform app.exigir_rol('ADM', 'CON');
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', t.id, 'nombre', p.nombre, 'documento', p.documento, 'telefono', p.telefono, 'ingreso', t.fecha_ingreso, 'retiro', t.fecha_retiro, 'cargo', k.cargo, 'haber', k.haber_basico,
             'contratos', (select coalesce(jsonb_agg(jsonb_build_object('desde', c.desde, 'cargo', c.cargo, 'haber', c.haber_basico) order by c.desde desc), '[]')
                           from app.trabajador_contrato c where c.org_id = v_org and c.trabajador_id = t.id))
           order by t.fecha_retiro is not null, p.nombre, t.fecha_ingreso)
    from app.trabajador t join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
    -- El contrato de hoy; si todavía no entró, el de su ingreso, y si ya se retiró, el de su retiro.
    left join lateral app.trabajador_contrato_al(v_org, t.id, greatest(t.fecha_ingreso, least(v_hoy, t.fecha_retiro))) k on true
    where t.org_id = v_org), '[]');
end $$;
