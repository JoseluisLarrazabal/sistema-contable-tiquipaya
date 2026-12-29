-- Socios bloqueados (CTO, 28-dic) y dos huecos de la revisión del Kardex (docs/plan-correcciones-contadora.md, parte 11).
--  1. Un socio activo pero bloqueado no compra ninguna semana desde la actual en adelante; lo atrasado y sus deudas sí se cobran.
--  2. No se condona si al vehículo se le cambió la modalidad desde que empezó la gestión.
--  3. Baja y alta con la misma placa: lo que la placa ya pagó de una gestión posterior a 2026 no se vuelve a deber.
-- La web publicada sigue funcionando: solo se agregan campos; el rechazo de una semana bloqueada llega como mensaje.

create or replace function pg_temp.cambiar(p_def text, p_viejo text, p_nuevo text) returns text language plpgsql as $$
declare
  v_n int := (length(p_def) - length(replace(p_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche esperaba 1 coincidencia y halló %: %', v_n, p_viejo;
  end if;
  return replace(p_def, p_viejo, p_nuevo);
end $$;
-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create or replace function pg_temp.parche(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
begin
  execute pg_temp.cambiar(pg_get_functiondef(p_f), p_viejo, p_nuevo);
end $$;

-- ---------------------------------------------------------------- el bloqueo
create table app.bloqueo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  persona_id uuid not null,
  vehiculo_id uuid, -- null: la persona, para los vehículos que registre desde ahora
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 300),
  desde date not null,
  origen uuid, -- la copia que heredó un registro por la placa: se levanta junto con el bloqueo del que salió
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  -- levantado: la fila queda, con quién, cuándo y por qué (los nombres de columna son los de app.solo_anular)
  anulado_por uuid references auth.users (id),
  anulado_at timestamptz,
  anulado_motivo text check (btrim(anulado_motivo) <> '' and length(anulado_motivo) <= 300),
  check ((anulado_at is null) = (anulado_motivo is null)),
  unique (org_id, id),
  foreign key (org_id, origen) references app.bloqueo (org_id, id),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id)
);
create unique index bloqueo_vigente on app.bloqueo (org_id, persona_id, vehiculo_id) nulls not distinct where anulado_at is null;
create index bloqueo_por_vehiculo on app.bloqueo (org_id, vehiculo_id);

alter table app.bloqueo enable row level security;
revoke all on app.bloqueo from public, anon, authenticated;
grant select on app.bloqueo to authenticated;
create policy bloqueo_select on app.bloqueo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
create trigger no_borrar before delete on app.bloqueo for each row execute function app.no_borrar();
create trigger inmutable before update or delete on app.bloqueo for each row execute function app.solo_anular();
create trigger inmutable_truncar before truncate on app.bloqueo for each statement execute function app.solo_anular();
alter table app.bloqueo enable always trigger no_borrar;
alter table app.bloqueo enable always trigger inmutable;
alter table app.bloqueo enable always trigger inmutable_truncar;
select app.auditar_tabla('app.bloqueo');
comment on table app.bloqueo is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Bloqueo de un socio","registro":["persona_id","vehiculo_id"]}';

-- Los bloqueos que hoy alcanzan a un vehículo:
--  · el puesto a ese vehículo, sea quien sea su titular;
--  · el puesto a un vehículo con su misma placa (la que aquel lleva o con la que se dio de baja): registrarla otra vez, a nombre de quien sea,
--    no lo levanta;
--  · el de su titular sin vehículo, si el vehículo no era ya suyo cuando se bloqueó.
create function app.bloqueos_de(p_org uuid, p_vehiculo uuid) returns setof app.bloqueo
language sql stable set search_path = '' as $$
  select b.* from app.bloqueo b
  where b.org_id = p_org and b.anulado_at is null and (
    b.vehiculo_id = p_vehiculo
    or exists (select 1 from app.vehiculo_placa a
               join app.vehiculo bv on bv.org_id = a.org_id and bv.id = a.vehiculo_id
               join app.vehiculo_placa n on n.org_id = a.org_id and n.placa = a.placa
               where a.org_id = p_org and a.vehiculo_id = b.vehiculo_id and (a.vigente_hasta is null or a.vigente_hasta = bv.baja_fecha)
                 and n.vehiculo_id = p_vehiculo and n.vigente_hasta is null)
    -- el que ya se le copió a este al registrarlo no cuenta dos veces, y levantado aquí no vuelve por la placa
      and not exists (select 1 from app.bloqueo c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.origen = coalesce(b.origen, b.id))
    or (b.vehiculo_id is null
        and exists (select 1 from app.titularidad t where t.org_id = p_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null and t.persona_id = b.persona_id)
        and not exists (select 1 from app.titularidad t0 where t0.org_id = p_org and t0.persona_id = b.persona_id and t0.vehiculo_id = p_vehiculo
                        and t0.created_at <= b.created_at and (t0.vigente_hasta is null or t0.vigente_hasta >= b.desde))))
$$;
-- La pregunta de todo cobro (también la del derecho al trabajo): los motivos vigentes, o null si no está bloqueado. En una contingencia
-- app.hoy es la fecha del papel: lo vendido antes del bloqueo se registra (el dinero ya entró); desde ese día, no.
create function app.bloqueo_de(p_org uuid, p_vehiculo uuid) returns text language sql stable set search_path = '' as $$
  select string_agg(b.motivo, ' · ' order by b.created_at) from app.bloqueos_de(p_org, p_vehiculo) b where b.desde <= app.hoy(p_org)
$$;
revoke all on function app.bloqueos_de(uuid, uuid), app.bloqueo_de(uuid, uuid) from public, anon, authenticated;

-- Todo cobro de semanas (ventanilla, contingencia o asiento de caja) escribe el kardex: aquí se ataja, dentro de su candado del vehículo.
-- En contingencia «la semana actual» es la de la fecha del papel.
create function app.bloqueado_no_compra() returns trigger language plpgsql set search_path = '' as $$
declare
  v_hoy date := app.hoy(new.org_id);
  v_motivo text;
begin
  if (case when new.semana is not null then app.lunes_de(new.org_id, new.gestion, new.semana) >= v_hoy - (extract(isodow from v_hoy)::int - 1)
          when to_jsonb(new) ->> 'tipo' = 'frecuencia_anual' then new.gestion >= app.gestion_en_curso(new.org_id, v_hoy)
          else false end) then -- una nivelación es de lo que se debe
    v_motivo := app.bloqueo_de(new.org_id, new.vehiculo_id);
    if v_motivo is not null then
      raise exception 'vehículo bloqueado (%): solo se cobra lo atrasado. Contabilidad lo desbloquea en Socios', v_motivo using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke all on function app.bloqueado_no_compra() from public, anon, authenticated;
create trigger bloqueado_no_compra before insert on app.kardex_hoja for each row execute function app.bloqueado_no_compra();
create trigger bloqueado_no_compra before insert on app.kardex_cobro for each row execute function app.bloqueado_no_compra();
alter table app.kardex_hoja enable always trigger bloqueado_no_compra;
alter table app.kardex_cobro enable always trigger bloqueado_no_compra;

create function public.bloquear_socio(p_persona uuid, p_vehiculo uuid, p_motivo text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_id uuid;
begin
  perform app.exigir_rol('CON');
  if p_persona is null then
    raise exception 'indica la persona' using errcode = 'P0001';
  end if;
  if v_motivo = '' or length(v_motivo) > 300 then
    raise exception 'escribe el motivo (hasta 300 letras)' using errcode = 'P0001';
  end if;
  -- Los candados del cobro, en su orden (vehículo y persona): un cobro en curso termina antes y el siguiente ya ve el bloqueo.
  if p_vehiculo is not null then
    perform 1 from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for no key update;
    if not found then
      raise exception 'vehículo no encontrado' using errcode = 'P0002';
    end if;
  end if;
  perform 1 from app.persona p where p.org_id = v_org and p.id = p_persona for no key update;
  if not found then
    raise exception 'persona no encontrada' using errcode = 'P0002';
  end if;
  if p_vehiculo is not null and not exists (select 1 from app.titularidad t
      where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.persona_id = p_persona and t.vigente_hasta is null) then
    raise exception 'ese vehículo no es de esta persona' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.bloqueo b where b.org_id = v_org and b.persona_id = p_persona and b.vehiculo_id is not distinct from p_vehiculo and b.anulado_at is null) then
    raise exception 'ya está bloqueado: para cambiar el motivo, desbloquéalo y vuelve a bloquearlo' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  insert into app.bloqueo (org_id, persona_id, vehiculo_id, motivo, desde) values (v_org, p_persona, p_vehiculo, v_motivo, app.hoy(v_org))
  returning id into v_id;
  return v_id;
end $$;

create function public.desbloquear_socio(p_bloqueo uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text := btrim(coalesce(p_motivo, ''));
begin
  perform app.exigir_rol('CON');
  if v_motivo = '' or length(v_motivo) > 300 then
    raise exception 'escribe el motivo (hasta 300 letras)' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.bloqueo set anulado_at = now(), anulado_por = auth.uid(), anulado_motivo = v_motivo
  where org_id = v_org and (id = p_bloqueo or origen = p_bloqueo) and anulado_at is null;
  if not found then
    raise exception 'ese bloqueo no existe o ya se levantó' using errcode = 'P0001';
  end if;
end $$;

-- El historial de las fichas: de una persona, todos los suyos; de un vehículo, los puestos a él y los que hoy lo alcanzan.
create function public.bloqueos(p_persona uuid default null, p_vehiculo uuid default null)
returns table (id uuid, persona_id uuid, persona text, vehiculo_id uuid, placa text, motivo text, desde date, usuario text,
               levantado_el timestamptz, levantado_por text, levantado_motivo text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
  select b.id, b.persona_id, p.nombre, b.vehiculo_id,
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = b.vehiculo_id
          order by vp.vigente_hasta is not null, vp.vigente_desde desc limit 1),
         b.motivo, b.desde, app.nombre_de(v_org, b.creado_por), b.anulado_at, app.nombre_de(v_org, b.anulado_por), b.anulado_motivo
  from app.bloqueo b join app.persona p on p.org_id = b.org_id and p.id = b.persona_id
  where b.org_id = v_org
    and (b.persona_id = p_persona or b.vehiculo_id = p_vehiculo or b.id in (select x.id from app.bloqueos_de(v_org, p_vehiculo) x))
  order by b.anulado_at is not null, b.created_at desc;
end $$;

revoke all on function public.bloquear_socio(uuid, uuid, text), public.desbloquear_socio(uuid, text), public.bloqueos(uuid, uuid) from public, anon;
grant execute on function public.bloquear_socio(uuid, uuid, text), public.desbloquear_socio(uuid, text), public.bloqueos(uuid, uuid) to authenticated;

-- La ventanilla solo refleja: el motivo, las semanas desde la actual marcadas y la frecuencia anual en curso con su porqué.
create function app.cobro_vehiculo_bloqueo(p_org uuid, p_vehiculo uuid, p_hoy date, p_res jsonb) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  v_motivo text := app.bloqueo_de(p_org, p_vehiculo);
  v_lunes date := p_hoy - (extract(isodow from p_hoy)::int - 1);
  v_res jsonb;
begin
  if v_motivo is null then
    return p_res;
  end if;
  v_res := p_res || jsonb_build_object('bloqueo', v_motivo, 'semanas', (
    select coalesce(jsonb_agg(case when (s ->> 'lunes')::date >= v_lunes then s || '{"bloqueada": true}'::jsonb else s end order by n), '[]'::jsonb)
    from jsonb_array_elements(p_res -> 'semanas') with ordinality t (s, n)));
  if v_res ? 'anual' then
    v_res := jsonb_set(v_res, '{anual,debidas}', (
      select coalesce(jsonb_agg(case when (d ->> 'gestion')::int >= app.gestion_en_curso(p_org, p_hoy)
                                     then d || '{"motivo": "vehículo bloqueado; Contabilidad lo desbloquea en Socios"}'::jsonb else d end order by n), '[]'::jsonb)
      from jsonb_array_elements(v_res -> 'anual' -> 'debidas') with ordinality t (d, n)));
  end if;
  return v_res;
end $$;
revoke all on function app.cobro_vehiculo_bloqueo(uuid, uuid, date, jsonb) from public, anon, authenticated;

do $$
declare
  v_def text := pg_get_functiondef('public.cobro_vehiculo(uuid)'::regprocedure);
begin
  v_def := pg_temp.cambiar(v_def, 'return app.cobro_vehiculo_habitual(', 'return app.cobro_vehiculo_bloqueo(v_org, v_veh.id, v_hoy, app.cobro_vehiculo_habitual(');
  v_def := pg_temp.cambiar(v_def, 'else ''{}''::jsonb end)));', 'else ''{}''::jsonb end))));');
  execute v_def;
end $$;

-- En la semana 52 no se nivela sin venderla, y a un bloqueado no se le vende: el mensaje no puede pedir que se la venda.
select pg_temp.parche('app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text)',
  'app.semana_52_por_vender(v_org, p_vehiculo, p_gestion, v_hoy) then',
  'app.semana_52_por_vender(v_org, p_vehiculo, p_gestion, v_hoy) then
      if app.bloqueo_de(v_org, p_vehiculo) is not null then
        raise exception ''el vehículo % está bloqueado: la semana 52 de % no se vende y sin ella no se nivela, hasta que Contabilidad lo desbloquee'',
          v_placa, p_gestion using errcode = ''P0001'';
      end if;');
select pg_temp.parche('public.cobro_vehiculo(uuid)', 'when v_52 then format(''primero',
  'when v_52 and app.bloqueo_de(v_org, v_veh.id) is not null
                              then format(''está bloqueado: la semana 52 de %s no se vende y sin ella no se nivela, hasta que Contabilidad lo desbloquee'', v_ref)
                            when v_52 then format(''primero');

-- Corregir el titular no cambia cuándo empezó el periodo, así que el bloqueo sin vehículo de la persona nueva no lo alcanzaría: se le pone.
select pg_temp.parche('public.corregir_titular(uuid,uuid,date,text)',
  'update app.titularidad set persona_id = coalesce(p_persona_id, persona_id), vigente_desde = v_desde where id = t.id;',
  'update app.titularidad set persona_id = coalesce(p_persona_id, persona_id), vigente_desde = v_desde where id = t.id;
  if p_persona_id <> t.persona_id then
    insert into app.bloqueo (org_id, persona_id, vehiculo_id, motivo, desde, origen)
    select b.org_id, b.persona_id, v.id, b.motivo, b.desde, b.id from app.bloqueo b
    where b.org_id = v_org and b.persona_id = p_persona_id and b.vehiculo_id is null and b.anulado_at is null
    on conflict do nothing;
  end if;');

-- Registrar (o reactivar) con la placa de un bloqueado le deja el bloqueo en su propio vehículo: un cambio de placa posterior no lo suelta.
create function app.heredar_bloqueo(p_org uuid, p_vehiculo uuid, p_persona uuid) returns void language sql set search_path = '' as $$
  insert into app.bloqueo (org_id, persona_id, vehiculo_id, motivo, desde, origen)
  select p_org, p_persona, p_vehiculo, b.motivo, b.desde, coalesce(b.origen, b.id) from app.bloqueos_de(p_org, p_vehiculo) b where b.vehiculo_id <> p_vehiculo
  on conflict do nothing
$$;
revoke all on function app.heredar_bloqueo(uuid, uuid, uuid) from public, anon, authenticated;
do $$
declare
  v_f regprocedure;
  v_def text;
begin
  for v_f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('registrar_vehiculo', 'reactivar_vehiculo') loop
    v_def := pg_get_functiondef(v_f);
    v_def := pg_temp.cambiar(v_def, 'p_titular_id, v_desde);', 'p_titular_id, v_desde);
  perform app.heredar_bloqueo(v_org, ' || case when v_f::text like 'reactivar%' then 'v.id' else 'v_id' end || ', p_titular_id);');
    execute v_def;
  end loop;
end $$;

-- La búsqueda marca a quien está bloqueado. Cambia lo que devuelve: hay que volver a crearla.
do $$
declare
  v_def text := pg_get_functiondef('public.buscar_socios(text)'::regprocedure);
begin
  v_def := pg_temp.cambiar(v_def, 'nro_movil text)', 'nro_movil text, bloqueado boolean)');
  v_def := pg_temp.cambiar(v_def, 'u.coincidencia, ve.nro_movil' || chr(10), 'u.coincidencia, ve.nro_movil,
    case when ve.id is not null then app.bloqueo_de(v_org, ve.id) is not null
         else exists (select 1 from app.bloqueo b where b.org_id = v_org and b.persona_id = pe.id and b.vehiculo_id is null and b.anulado_at is null) end' || chr(10));
  drop function public.buscar_socios(text);
  execute v_def;
end $$;
revoke all on function public.buscar_socios(text) from public, anon;
grant execute on function public.buscar_socios(text) to authenticated;

-- ---------------------------------------------------------------- condonar, sin cambios de modalidad en medio
-- Con un cambio desde el inicio de la gestión no se sabe qué semanas eran de hoja de ruta: condonarlas podría perdonar frecuencias.
select pg_temp.parche('public.condonar_hoja(uuid,integer,integer,boolean,text)', '  v_hoy := app.hoy(v_org);
', '  v_hoy := app.hoy(v_org);
  if exists (select 1 from app.audit_log a join app.org o on o.id = a.org_id
             where a.tabla = ''vehiculo'' and a.registro_id = p_vehiculo::text and a.org_id = v_org
               and a.antes ->> ''modalidad'' <> a.despues ->> ''modalidad''
               and a.created_at >= app.inicio_gestion(v_org, p_gestion)::timestamp at time zone o.zona_horaria) then
    raise exception ''a este vehículo se le cambió la modalidad desde que empezó la gestión %: sus semanas de esa gestión no se condonan'', p_gestion
      using errcode = ''P0001'';
  end if;
');

-- ---------------------------------------------------------------- baja y alta con la misma placa (regla 10 de nivelación)
-- Los vehículos que circularon en la gestión y se dieron de baja con la placa con la que este se registró después: una baja y un alta del mismo.
-- No lo es el que cambió de placa y siguió circulando, ni el deudor al que después se le pone la placa de otro.
create function app.placa_anterior(p_org uuid, p_vehiculo uuid, p_gestion integer) returns setof uuid
language sql stable set search_path = '' as $$
  select distinct a.vehiculo_id from app.vehiculo_placa mp
  join app.vehiculo_placa a on a.org_id = mp.org_id and a.placa = mp.placa and a.vehiculo_id <> mp.vehiculo_id
  join app.vehiculo anterior on anterior.org_id = a.org_id and anterior.id = a.vehiculo_id and anterior.baja_fecha is not null
  join app.vehiculo este on este.org_id = mp.org_id and este.id = mp.vehiculo_id and anterior.created_at < este.created_at
  where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo
    and a.vigente_hasta = anterior.baja_fecha and mp.vigente_desde > anterior.baja_fecha -- la base no deja una placa en dos el mismo día
    and not exists (select 1 from app.vehiculo_placa p0 where p0.org_id = mp.org_id and p0.vehiculo_id = mp.vehiculo_id and p0.vigente_desde < mp.vigente_desde)
    and a.vigente_desde <= app.inicio_gestion(p_org, p_gestion) + 363
    and a.vigente_hasta >= app.inicio_gestion(p_org, p_gestion)
$$;
revoke all on function app.placa_anterior(uuid, uuid, integer) from public, anon, authenticated;

-- De una gestión posterior a los datos del sistema anterior, lo que la placa pagó con el vehículo dado de baja no se vuelve a deber:
-- falta como mucho lo que le faltaba a aquel, menos lo comprado con este.
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'v_estado := case when v_falta > 0 then ''falta'' else ''al_dia'' end;',
  'if v_falta > 0 and v_prev.vehiculo_id is null and p_gestion > app.ultima_gestion_previa() then
    v_falta := least(v_falta, coalesce((
      -- f.faltante ya resta el derecho al trabajo de aquel: se le devuelve lo que no pagó y se resta el de este
      select min(greatest(0, f.faltante + case when p_limite is null then app.semanas_derecho(p_org, x.id, p_gestion)
          - (select count(*)::int from app.kardex_cobro c where c.org_id = p_org and c.vehiculo_id = x.id and c.gestion = p_gestion
               and c.tipo = ''derecho_trabajo'' and c.anulada_por is null) - v_dt else 0 end - v_base - v_hecho - case when p_limite is null then app.hojas_condonadas(p_org, p_vehiculo, p_gestion) else 0 end))
      from app.placa_anterior(p_org, p_vehiculo, p_gestion) x(id)
      join app.vehiculo av on av.org_id = p_org and av.id = x.id
      cross join lateral app.faltante_hojas_a(p_org, x.id, p_gestion, 0, p_corte, p_limite) f
      -- un pago anual sin hacer no dice nada de las semanas que faltan: no se mezclan
      where f.estado = ''al_dia'' or (f.estado = ''falta'' and (v_minimo = 1 or app.cobra_modalidad(av.modalidad) <> ''frecuencia_anual''))), v_falta));
  end if;
  v_estado := case when v_falta > 0 then ''falta'' else ''al_dia'' end;');

-- Y si la placa compró en la gestión anterior, el alta nueva no es alguien que vuelve: no paga las semanas transcurridas.
select pg_temp.parche('app.semanas_retorno(uuid,uuid,integer,date)', '  order by s.n', '    and not exists (select 1 from app.placa_anterior(p_org, p_vehiculo, p_gestion - 1) x(id)
                    join app.semana_pagada h on h.org_id = p_org and h.vehiculo_id = x.id and h.gestion = p_gestion - 1)
  order by s.n');
