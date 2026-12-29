-- Socios y vehículos: correcciones del QA del 29-dic (docs/plan-correcciones-qa-29-dic.md, entrega A).
--  1. La baja de un vehículo pide motivo.
--  2. La baja con fecha de hoy se deshace el mismo día (vehículo y socio): la misma placa, titular, autorización y afiliación.
--  3. Aviso de nombre repetido al registrar o editar una persona.
--  4. Lista de socios y vehículos, filtrada y paginada.

-- La única fila cerrada que se toca: la que se cerró hoy vuelve a quedar abierta, sin cambiar nada más.
create or replace function app.historia_vigencia() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'la historia no se borra' using errcode = 'P0001';
  elsif old.vigente_hasta = app.hoy(old.org_id) and new.vigente_hasta is null and to_jsonb(new) - 'vigente_hasta' = to_jsonb(old) - 'vigente_hasta' then
    return new; -- deshacer la baja del día
  elsif old.vigente_hasta is not null
        or new.id is distinct from old.id or new.org_id is distinct from old.org_id
        or new.vehiculo_id is distinct from old.vehiculo_id or new.created_at is distinct from old.created_at then
    raise exception 'la historia no se reescribe: solo se corrige la vigencia abierta' using errcode = 'P0001';
  end if;
  return new;
end $$;

-- Igual que antes, con el motivo obligatorio.
create or replace function public.dar_baja_vehiculo(p_vehiculo_id uuid, p_fecha date default null, p_motivo text default null) returns void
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
  if coalesce(btrim(p_motivo), '') = '' then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  update app.vehiculo_placa set vigente_hasta = v_fecha where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  update app.titularidad set vigente_hasta = v_fecha where vehiculo_id = v.id and org_id = v_org and vigente_hasta is null;
  update app.vehiculo set baja_fecha = v_fecha where id = v.id;
end $$;

create function public.deshacer_baja_vehiculo(p_vehiculo uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v app.vehiculo;
  v_placas int;
  v_titulares int;
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, false);
  if v_motivo is null then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  select * into v from app.vehiculo where id = p_vehiculo and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  if v.baja_fecha is null then raise exception 'el vehículo no está dado de baja' using errcode = 'P0001'; end if;
  if v.baja_fecha <> app.hoy() then
    raise exception 'la baja del % solo se podía deshacer ese mismo día: usa «Reactivar»', to_char(v.baja_fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.vehiculo set baja_fecha = null where id = v.id;
  update app.vehiculo_placa set vigente_hasta = null where org_id = v_org and vehiculo_id = v.id and vigente_hasta = v.baja_fecha;
  get diagnostics v_placas = row_count;
  update app.titularidad set vigente_hasta = null where org_id = v_org and vehiculo_id = v.id and vigente_hasta = v.baja_fecha;
  get diagnostics v_titulares = row_count;
  if v_placas <> 1 or v_titulares <> 1 then
    raise exception 'no hay placa y titular que reabrir: usa «Reactivar»' using errcode = 'P0001';
  end if;
  -- La autorización para seguir comprando que anuló esta baja (su misma transacción, por la bitácora) vuelve a regir.
  insert into app.autorizacion_hojas (org_id, vehiculo_id, persona_id, motivo)
  select a.org_id, a.vehiculo_id, a.persona_id, a.motivo from app.autorizacion_hojas a
  where a.org_id = v_org and a.vehiculo_id = v.id and a.anulado_at = (
    select l.created_at from app.audit_log l
    where l.org_id = v_org and l.tabla = 'vehiculo' and l.registro_id = v.id::text and l.antes ->> 'baja_fecha' is null and l.despues ->> 'baja_fecha' is not null
    order by l.id desc limit 1)
  limit 1; -- solo puede haber una vigente
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

-- Lo que se dio de baja hoy de una persona: sus vehículos (fue su último titular) y sus afiliaciones. Todo o nada.
create function public.deshacer_baja_socio(p_persona uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_id uuid;
  v_vehiculos int := 0;
  v_afiliaciones int;
  v_c text;
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, false);
  if v_motivo is null then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  perform 1 from app.persona where id = p_persona and org_id = v_org;
  if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  for v_id in select v.id from app.vehiculo v
      where v.org_id = v_org and v.baja_fecha = v_hoy
        and p_persona = (select t.persona_id from app.titularidad t where t.org_id = v_org and t.vehiculo_id = v.id order by t.vigente_desde desc limit 1)
      order by v.id for update loop
    perform public.deshacer_baja_vehiculo(v_id, v_motivo);
    v_vehiculos := v_vehiculos + 1;
  end loop;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.afiliacion set vigente_hasta = null where org_id = v_org and persona_id = p_persona and vigente_hasta = v_hoy;
  get diagnostics v_afiliaciones = row_count;
  if v_vehiculos + v_afiliaciones = 0 then
    raise exception 'no hay nada dado de baja hoy que deshacer' using errcode = 'P0001';
  end if;
exception
  when unique_violation or exclusion_violation then
    get stacked diagnostics v_c = constraint_name;
    raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

-- Para comparar nombres y buscar: sin mayúsculas, tildes ni espacios repetidos.
create function app.norm_nombre(p_texto text) returns text
language sql stable set search_path = ''
as $$ select lower(extensions.unaccent(btrim(regexp_replace(normalize(coalesce(p_texto, ''), nfc), '\s+', ' ', 'g')))) $$;
revoke execute on function app.norm_nombre(text) from public, anon, authenticated;

-- El código de otra persona con ese nombre, o null. Solo el código: la pantalla pregunta antes de guardar.
create function public.persona_con_nombre(p_nombre text, p_excluir uuid default null) returns text
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return (select p.codigo from app.persona p
          where p.org_id = v_org and p.id is distinct from p_excluir and app.norm_nombre(p.nombre) = app.norm_nombre(p_nombre)
          order by p.codigo limit 1);
end $$;

-- Una fila por vehículo con su titular vigente (de baja: el último) y una por cada persona sin vehículo. p_pagina null: todo lo filtrado.
-- Devuelve jsonb y no filas: PostgREST corta las filas en 1000 sin avisar.
create function public.lista_socios(
  p_texto text default null, p_estado text default null, p_modalidad text default null, p_sin_carnet boolean default false, p_pagina integer default 1
) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_placa text := app.norm_id(p_texto);
  v_doc text := app.norm_documento(p_texto);
  v_pats text[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  -- una palabra por patrón, con \ % _ escapados para que se busquen como texto
  select coalesce(array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'), '{}') into v_pats
  from unnest(string_to_array(app.norm_nombre(left(p_texto, 60)), ' ')) w where w <> '';
  with veh as materialized (
    select ti.persona_id, v.id, v.codigo, v.modalidad, v.nro_movil, v.linea_id, v.baja_fecha is not null as baja,
           app.bloqueo_de(v_org, v.id) is not null as bloqueado
    from app.vehiculo v
    cross join lateral (select t.persona_id from app.titularidad t where t.org_id = v_org and t.vehiculo_id = v.id order by t.vigente_desde desc limit 1) ti
    where v.org_id = v_org),
  filas as (
    select p.id as persona_id, v.id as vehiculo_id, p.nombre, p.codigo, p.documento, v.codigo as veh_codigo,
           (select x.placa from app.vehiculo_placa x where x.org_id = v_org and x.vehiculo_id = v.id order by x.vigente_desde desc limit 1) as placa,
           v.modalidad, l.nombre as categoria, v.nro_movil as movil, v.baja, v.bloqueado
    from veh v
    join app.persona p on p.org_id = v_org and p.id = v.persona_id
    left join app.linea l on l.org_id = v_org and l.id = v.linea_id
    union all
    -- sin vehículo: de baja es quien tuvo afiliación y ya no tiene ninguna abierta
    select p.id, null, p.nombre, p.codigo, p.documento, null, null, null, null, null,
           exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = p.id)
             and not exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = p.id and a.vigente_hasta is null),
           exists (select 1 from app.bloqueo b where b.org_id = v_org and b.persona_id = p.id and b.vehiculo_id is null and b.anulado_at is null and b.desde <= v_hoy)
    from app.persona p
    where p.org_id = v_org and not exists (select 1 from veh v where v.persona_id = p.id)),
  elegidas as materialized (
    select f.* from filas f
    where (p_modalidad is null or f.modalidad = p_modalidad)
      and (not coalesce(p_sin_carnet, false) or f.documento is null)
      and (p_estado is null or (p_estado = 'activos' and not f.baja) or (p_estado = 'baja' and f.baja)
           or (p_estado = 'bloqueados' and f.bloqueado and not f.baja))
      and (cardinality(v_pats) = 0 or app.norm_nombre(concat_ws(' ', f.nombre, f.codigo, f.veh_codigo)) like all (v_pats)
           or f.documento = v_doc or (length(v_placa) >= 3 and f.placa like '%' || v_placa || '%')))
  select jsonb_build_object('total', (select count(*) from elegidas), 'filas', coalesce((
    select jsonb_agg(to_jsonb(x)) from (
      select e.persona_id, e.vehiculo_id, e.nombre, e.codigo, e.documento is not null as carnet, e.placa, e.modalidad, e.categoria, e.movil,
             case when e.baja then 'baja' when e.bloqueado then 'bloqueado' else 'activo' end as estado
      from elegidas e
      order by e.nombre, e.codigo, e.placa, e.vehiculo_id
      limit case when p_pagina is not null then 50 end
      offset (greatest(coalesce(p_pagina, 1), 1) - 1)::bigint * 50) x), '[]'::jsonb))
  into v_res;
  return v_res;
end $$;

revoke all on function public.deshacer_baja_vehiculo(uuid, text), public.deshacer_baja_socio(uuid, text), public.persona_con_nombre(text, uuid),
  public.lista_socios(text, text, text, boolean, integer) from public, anon;
grant execute on function public.deshacer_baja_vehiculo(uuid, text), public.deshacer_baja_socio(uuid, text), public.persona_con_nombre(text, uuid),
  public.lista_socios(text, text, text, boolean, integer) to authenticated;
