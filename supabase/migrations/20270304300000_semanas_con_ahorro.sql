-- CTO, 30-dic: Cobrar propone el ahorro habitual por cada semana, y no puede proponerlo dos veces (una nivelación anulada y repetida deja
-- vivo su ahorro). cobro_vehiculo dice qué semanas del vehículo ya tienen ahorro del titular:
--   · las que dice un ahorro nivelado;
--   · las hojas del cobro con el que entró un ahorro sin marca (también anuladas: son las que se vuelven a cobrar), y sus atrasadas solo si
--     ese cobro no tuvo hojas.
-- De un ahorro suelto, del pasado a otro vehículo y de las atrasadas de un cobro anterior que juntó hoja y atrasadas en un solo ahorro la base
-- no guarda la semana: no se adivina. La web publicada hoy ignora el campo nuevo.

create function app.semanas_con_ahorro(p_org uuid, p_vehiculo uuid, p_persona uuid) returns table (gestion int, semana int)
language sql stable set search_path = '' as $$
  with ah as (
    select o.grupo_id, n.semanas
    from app.operacion o
    join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
    left join app.ahorro_nivelado n on n.org_id = o.org_id and n.operacion_id = o.id
    where o.org_id = p_org and o.vehiculo_id = p_vehiculo and o.persona_id = p_persona and o.sentido = 'entrada' and o.revierte_a is null
      and not exists (select 1 from app.operacion r where r.org_id = o.org_id and r.revierte_a = o.id)),
  cobro as (select ah.grupo_id, o.id from ah join app.operacion o on o.org_id = p_org and o.grupo_id = ah.grupo_id where ah.semanas is null)
  select (s ->> 'gestion')::int, (s ->> 'semana')::int from ah cross join lateral jsonb_array_elements(ah.semanas) s
  union
  select h.gestion, h.semana from cobro c join app.kardex_hoja h on h.org_id = p_org and h.operacion_id = c.id
  union
  select k.gestion, k.semana from cobro c join app.kardex_cobro k on k.org_id = p_org and k.operacion_id = c.id and k.tipo = 'atrasadas' and k.semana is not null
  where not exists (select 1 from cobro x join app.kardex_hoja h on h.org_id = p_org and h.operacion_id = x.id where x.grupo_id = c.grupo_id)
$$;
revoke execute on function app.semanas_con_ahorro(uuid, uuid, uuid) from public, anon, authenticated;

create or replace function pg_temp.parche(p_def text, p_antes text, p_despues text, p_veces int default 1) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception 'la función cambió: revisar la migración de las semanas con ahorro («%»)', p_antes;
  end if;
  return replace(p_def, p_antes, p_despues);
end $$;

do $do$
begin
  execute pg_temp.parche(pg_get_functiondef('app.cobro_vehiculo_habitual(uuid,uuid,jsonb)'::regprocedure), $a$'persona', t.persona_id, $a$,
    $d$'persona', t.persona_id,
             'con_ahorro', (select coalesce(jsonb_agg(jsonb_build_object('gestion', z.gestion, 'semana', z.semana)), '[]'::jsonb)
                            from app.semanas_con_ahorro(p_org, p_vehiculo, t.persona_id) z), $d$);
end $do$;
