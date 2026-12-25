-- AHO-06: el ahorro habitual de cada socio, en bolivianos por semana (contadora, 23-dic-2026). Solo propone el monto en Cobrar: no cobra ni
-- cambia nada por sí solo, y lo que se escriba en la ventanilla vale solo para ese cobro.
create table app.ahorro_habitual (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  persona_id uuid not null,
  importe numeric(18, 2) check (importe > 0), -- nulo: se quitó (las filas no se borran)
  created_at timestamptz not null default now(),
  unique (org_id, persona_id),
  foreign key (org_id, persona_id) references app.persona (org_id, id)
);
alter table app.ahorro_habitual enable row level security;
revoke all on app.ahorro_habitual from public, anon, authenticated; -- se lee y se escribe solo con las funciones de abajo
create trigger no_borrar before delete on app.ahorro_habitual for each row execute function app.no_borrar();
select app.auditar_tabla('app.ahorro_habitual');
comment on table app.ahorro_habitual is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Ahorro habitual","registro":["persona_id"]}';

-- Pone, cambia o quita (importe nulo) el habitual de un socio. Lo hacen los mismos que registran ahorro. Devuelve el que tenía antes.
create function public.guardar_ahorro_habitual(p_persona uuid, p_importe numeric) returns numeric
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_antes numeric;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN');
  if p_persona is null then
    raise exception 'Elige al socio.' using errcode = 'P0001';
  end if;
  if app.rol_actual() = 'VEN' and not app.delegado_cobra('ahorro') then
    raise exception 'El delegado solo mira: no registra ahorro. Administración puede habilitarlo en Configuración, Cajas.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.persona p where p.org_id = v_org and p.id = p_persona) then
    raise exception 'Socio no encontrado.' using errcode = 'P0002';
  end if;
  if p_importe is not null then
    -- Los límites del recibo de ahorro. NaN e infinito quedan fuera del rango.
    if not (p_importe between 0.10 and 999999.99) or p_importe <> round(p_importe, 2) then
      raise exception 'El ahorro habitual va de 0,10 a 999.999,99, con dos decimales como máximo.' using errcode = 'P0001';
    end if;
  end if;
  select h.importe into v_antes from app.ahorro_habitual h where h.org_id = v_org and h.persona_id = p_persona for update;
  if p_importe is null then
    update app.ahorro_habitual set importe = null where org_id = v_org and persona_id = p_persona;
  else
    insert into app.ahorro_habitual (org_id, persona_id, importe) values (v_org, p_persona, p_importe)
    on conflict (org_id, persona_id) do update set importe = excluded.importe;
  end if;
  return v_antes;
end $$;
revoke all on function public.guardar_ahorro_habitual(uuid, numeric) from public, anon;
grant execute on function public.guardar_ahorro_habitual(uuid, numeric) to authenticated;

-- Los socios que tienen habitual, de 50 en 50 (total: cuántos hay en toda la búsqueda). Busca por nombre, código o placa vigente.
create function public.ahorro_habitual_lista(p_texto text default null, p_pagina int default 1, p_persona uuid default null)
returns table (persona_id uuid, codigo text, nombre text, placas text, importe numeric, total bigint)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
  v_placa text := app.norm_id(p_texto);
  v_pats text[];
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  -- una palabra por patrón, con \ % _ escapados para que se busquen como texto; sin texto no hay patrones y entran todos
  select coalesce(array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'), '{}') into v_pats
  from unnest(regexp_split_to_array(lower(extensions.unaccent(left(coalesce(p_texto, ''), 60))), '\s+')) w where w <> '';
  return query
  select p.id, p.codigo, p.nombre, v.placas, h.importe, count(*) over ()
  from app.ahorro_habitual h
  join app.persona p on p.org_id = h.org_id and p.id = h.persona_id
  left join lateral (
    select string_agg(vp.placa, ' ' order by vp.placa) as placas
    from app.titularidad t join app.vehiculo_placa vp on vp.org_id = t.org_id and vp.vehiculo_id = t.vehiculo_id and vp.vigente_hasta is null
    where t.org_id = v_org and t.persona_id = p.id and t.vigente_hasta is null) v on true
  where h.org_id = v_org and h.importe is not null and (p_persona is null or h.persona_id = p_persona)
    and (lower(extensions.unaccent(p.nombre)) like all (v_pats) or lower(p.codigo) like all (v_pats)
         or (length(v_placa) >= 3 and v.placas like '%' || v_placa || '%'))
  order by p.nombre, p.id
  limit 50 offset (greatest(coalesce(p_pagina, 1), 1) - 1)::bigint * 50;
end $$;
revoke all on function public.ahorro_habitual_lista(text, int, uuid) from public, anon;
grant execute on function public.ahorro_habitual_lista(text, int, uuid) to authenticated;

-- Quién recibe el ahorro y en qué cajas en bolivianos cobra: la asignada o, sin asignación, la única de ese tipo (como app.caja_propia).
-- No abre correos que el rol no vea: AUX y SEC solo el suyo; VEN y FIS solo el de quien lleva una caja y sin rol (como usuarios_de_caja).
create function public.ahorro_responsables()
returns table (email text, rol text, propio boolean, caja_ingresos text, caja_ahorro text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  v_rol := app.rol_actual();
  return query
  select u.email::text, case when v_rol not in ('VEN', 'FIS') then r.rol::text end, r.user_id = auth.uid(), c.ingresos, c.ahorro
  from app.usuario_rol r
  join auth.users u on u.id = r.user_id
  cross join lateral (
    select max(k.nombre) filter (where k.tipo = 'ingresos') as ingresos, max(k.nombre) filter (where k.tipo = 'ahorro') as ahorro
    from app.caja k
    where k.org_id = v_org and k.moneda = 'BOB' and k.tipo in ('ingresos', 'ahorro')
      and k.id = coalesce(
        (select a.caja_id from app.caja_usuario a where a.org_id = v_org and a.user_id = r.user_id and a.tipo = k.tipo and a.moneda = 'BOB'),
        (select (array_agg(x.id))[1] from app.caja x where x.org_id = v_org and x.tipo = k.tipo and x.moneda = 'BOB' having count(*) = 1))) c
  where r.org_id = v_org and r.activo
    and case when v_rol in ('ADM', 'CON') then r.rol in ('CON', 'AUX', 'SEC')
             when v_rol in ('VEN', 'FIS') then r.rol in ('CON', 'AUX') and exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = r.user_id)
             else r.user_id = auth.uid() end
  order by r.rol <> 'CON', u.email;
end $$;
revoke all on function public.ahorro_responsables() from public, anon;
grant execute on function public.ahorro_responsables() to authenticated;

-- Alta de una persona con su habitual, en una sola transacción: si el ahorro no vale, tampoco se crea la persona.
create function public.registrar_persona_con_ahorro(p_codigo text, p_nombre text, p_documento text, p_tipo text, p_telefono text, p_direccion text, p_ahorro numeric)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_id := public.guardar_persona(null, p_codigo, p_nombre, p_documento, p_tipo, p_telefono => p_telefono, p_direccion => p_direccion);
  if p_ahorro is not null then
    perform public.guardar_ahorro_habitual(v_id, p_ahorro);
  end if;
  return v_id;
end $$;
revoke all on function public.registrar_persona_con_ahorro(text, text, text, text, text, text, numeric) from public, anon;
grant execute on function public.registrar_persona_con_ahorro(text, text, text, text, text, text, numeric) to authenticated;

-- Desde qué día se propone el monto en Cobrar: el primer lunes de enero de la gestión (contadora, 25-dic: «a partir del 4 de enero»), nunca antes
-- de que la gestión empiece. El plazo del ahorro rige desde 2027 (AHO-05). Antes de esa fecha no se bloquea nada: solo no se propone.
create function app.inicio_ahorro(p_org uuid, p_fecha date) returns date language sql stable set search_path = '' as $$
  select greatest(app.inicio_gestion(p_org, x.g), make_date(x.g, 1, 1) + (8 - extract(isodow from make_date(x.g, 1, 1))::int) % 7)
  from (select greatest(coalesce((select so.gestion from app.semana_operativa(p_org, p_fecha) so), extract(year from p_fecha)::int), 2027) as g) x
$$;
revoke all on function app.inicio_ahorro(uuid, date) from public, anon, authenticated;

-- La ventanilla recibe, con la hoja de ruta, el habitual del titular: la misma persona a cuyo nombre app.cobrar registra el ahorro.
--   inicio: desde qué lunes cuentan las semanas para proponer; desde: el mismo día, solo si todavía no llegó.
--   puede: quien cobra puede registrar el ahorro (la caja y los permisos que mira app.cobrar); si no, no se le propone nada.
--   otro: el titular tiene otro vehículo que paga hoja de ruta.
-- Con el talonario no se propone nada: vale lo que dice el papel.
create function app.cobro_vehiculo_habitual(p_org uuid, p_vehiculo uuid, p_res jsonb) returns jsonb language sql stable set search_path = '' as $$
  select p_res || coalesce((
    select jsonb_build_object('habitual', jsonb_build_object(
             'persona', t.persona_id, 'importe', h.importe, 'inicio', i.dia, 'desde', case when x.hoy < i.dia then i.dia end,
             'puede', app.caja_propia(p_org, 'ahorro', 'BOB') is not null and (app.rol_actual() <> 'VEN' or app.delegado_cobra('ahorro'))
                      and exists (select 1 from app.concepto k where k.org_id = p_org and k.uso = 'ahorro' and k.activo
                                    and (app.rol_actual() in ('AUX', 'VEN') or app.rol_actual() = any (k.roles_habilitados))),
             'otro', exists (select 1 from app.titularidad o join app.vehiculo v on v.org_id = o.org_id and v.id = o.vehiculo_id
                             where o.org_id = p_org and o.persona_id = t.persona_id and o.vehiculo_id <> p_vehiculo
                               and app.vigente_al_cobrar(o.vigente_desde, o.vigente_hasta) and app.cobra_modalidad(v.modalidad) = 'hoja'
                               and not app.baja_al_cobrar(v.baja_fecha))))
    from app.titularidad t
    cross join (select app.hoy(p_org) as hoy) x
    cross join lateral (select app.inicio_ahorro(p_org, x.hoy) as dia) i
    left join app.ahorro_habitual h on h.org_id = t.org_id and h.persona_id = t.persona_id
    where p_res ->> 'cobra' = 'hoja' and app.contingencia() is null
      and t.org_id = p_org and t.vehiculo_id = p_vehiculo and app.vigente_al_cobrar(t.vigente_desde, t.vigente_hasta)), '{}'::jsonb)
$$;
revoke all on function app.cobro_vehiculo_habitual(uuid, uuid, jsonb) from public, anon, authenticated;

create function pg_temp.parchar_habitual(p_fn regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del ahorro habitual', p_fn;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
select pg_temp.parchar_habitual('public.cobro_vehiculo(uuid)',
  'return app.cobro_vehiculo_plazos(v_org, v_veh.id, app.cobro_vehiculo_deudas(v_org, v_veh.id, v_res));',
  'return app.cobro_vehiculo_habitual(v_org, v_veh.id, app.cobro_vehiculo_plazos(v_org, v_veh.id, app.cobro_vehiculo_deudas(v_org, v_veh.id, v_res)));');
drop function pg_temp.parchar_habitual(regprocedure, text, text);
