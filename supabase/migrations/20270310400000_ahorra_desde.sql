-- Puntos 14 y 15 del 31-dic: desde qué semana ahorra cada titular en cada vehículo. Una sola cuenta para Cobrar, el recibo y las fichas.

-- Las semanas que guardó cada depósito: las que niveló; si no, las hojas de su mismo cobro (o, sin hojas, sus atrasadas). Es la única
-- fuente: semanas_con_ahorro (lo que Cobrar no vuelve a proponer) sale de aquí.
create function app.ahorro_semanas(p_org uuid, p_vehiculo uuid, p_persona uuid) returns table (operacion_id uuid, gestion integer, semana integer)
language sql stable set search_path = ''
as $$
  with ah as (
    select o.id, o.grupo_id, n.semanas
    from app.operacion o
    join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
    left join app.ahorro_nivelado n on n.org_id = o.org_id and n.operacion_id = o.id
    where o.org_id = p_org and o.vehiculo_id = p_vehiculo and o.persona_id = p_persona and o.sentido = 'entrada' and o.revierte_a is null),
  cobro as (select ah.id as ahorro_id, ah.grupo_id, o.id from ah join app.operacion o on o.org_id = p_org and o.grupo_id = ah.grupo_id where ah.semanas is null)
  select ah.id, (s ->> 'gestion')::int, (s ->> 'semana')::int from ah cross join lateral jsonb_array_elements(ah.semanas) s
  union all
  select c.ahorro_id, h.gestion, h.semana from cobro c join app.kardex_hoja h on h.org_id = p_org and h.operacion_id = c.id
  union all
  select c.ahorro_id, k.gestion, k.semana from cobro c join app.kardex_cobro k on k.org_id = p_org and k.operacion_id = c.id and k.tipo = 'nivelacion' and k.semana is not null
  where not exists (select 1 from cobro x join app.kardex_hoja h on h.org_id = p_org and h.operacion_id = x.id where x.grupo_id = c.grupo_id)
$$;
revoke execute on function app.ahorro_semanas(uuid, uuid, uuid) from public, anon, authenticated;

create or replace function app.semanas_con_ahorro(p_org uuid, p_vehiculo uuid, p_persona uuid) returns table (gestion integer, semana integer)
language sql stable set search_path = ''
as $$
  select distinct s.gestion, s.semana from app.ahorro_semanas(p_org, p_vehiculo, p_persona) s
  where not exists (select 1 from app.operacion r where r.org_id = p_org and r.revierte_a = s.operacion_id)
$$;

-- La primera semana de lo que tiene ahorrado: una devolución que deja el saldo en cero empieza la cuenta de nuevo. p_hasta: como estaba al
-- registrar esa operación, para que un recibo reimpreso diga lo mismo que el original. Un depósito sin semanas de cobro (suelto o corregido)
-- cuenta por la semana de su línea, y sin ella por la de su fecha.
create function app.ahorra_desde(p_org uuid, p_vehiculo uuid, p_persona uuid, p_hasta bigint default null) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with m as materialized (
    select o.id, o.fecha, o.sentido, o.moneda, o.seq,
           sum(case o.sentido when 'entrada' then o.total else -o.total end) over (partition by o.moneda order by o.seq) as saldo
    from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
    where o.org_id = p_org and o.vehiculo_id = p_vehiculo and o.persona_id = p_persona and o.revierte_a is null
      and (p_hasta is null or o.seq <= p_hasta)
      and not exists (select 1 from app.operacion r where r.org_id = o.org_id and r.revierte_a = o.id and (p_hasta is null or r.seq <= p_hasta))),
  vivos as (
    select * from m where m.sentido = 'entrada'
      and not exists (select 1 from m c where c.moneda = m.moneda and c.seq > m.seq and c.saldo <= 0)),
  cobradas as materialized (select * from app.ahorro_semanas(p_org, p_vehiculo, p_persona))
  select jsonb_build_object('gestion', s.gestion, 'semana', s.semana)
  from vivos v
  cross join lateral (
    select c.gestion, c.semana from cobradas c where c.operacion_id = v.id
    union all
    select l.gestion, l.semana from app.operacion_linea l
    where l.org_id = p_org and l.operacion_id = v.id and l.semana is not null and not exists (select 1 from cobradas c where c.operacion_id = v.id)
    union all
    select w.gestion, w.semana from app.semana_operativa(p_org, v.fecha) w
    where w.semana is not null and not exists (select 1 from cobradas c where c.operacion_id = v.id)
      and not exists (select 1 from app.operacion_linea l where l.org_id = p_org and l.operacion_id = v.id and l.semana is not null)
  ) s
  order by s.gestion, s.semana
  limit 1
$$;
revoke execute on function app.ahorra_desde(uuid, uuid, uuid, bigint) from public, anon, authenticated;

create function public.ahorro_desde(p_persona uuid default null, p_vehiculo uuid default null)
returns table (persona_id uuid, vehiculo_id uuid, gestion integer, semana integer)
language plpgsql stable security definer set search_path = ''
as $$
#variable_conflict use_column
begin
  perform app.exigir_rol('CON', 'ADM', 'AUX', 'SEC', 'VEN', 'FIS');
  if p_persona is null and p_vehiculo is null then
    raise exception 'Elige al socio o el vehículo.' using errcode = 'P0001';
  end if;
  return query
  select f.persona_id, f.vehiculo_id, (d.j ->> 'gestion')::int, (d.j ->> 'semana')::int
  from (select distinct x.persona_id, x.vehiculo_id from app.ahorro_filas(app.org_actual(), p_persona, p_vehiculo) x where x.vehiculo_id is not null) f
  cross join lateral (select app.ahorra_desde(app.org_actual(), f.vehiculo_id, f.persona_id) as j) d
  where d.j is not null;
end $$;
revoke all on function public.ahorro_desde(uuid, uuid) from public, anon;
grant execute on function public.ahorro_desde(uuid, uuid) to authenticated;

create function pg_temp.parchar_31dic(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de «ahorra desde» («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parchar_31dic('app.cobro_vehiculo_habitual(uuid,uuid,jsonb)', '''persona'', t.persona_id,',
  '''persona'', t.persona_id,
             ''primera'', app.ahorra_desde(p_org, p_vehiculo, t.persona_id),');

select pg_temp.parchar_31dic('public.imprimir_recibos(uuid[])', '''movil'', ve.nro_movil,',
  '''movil'', ve.nro_movil,
      ''ahorra_desde'', case when ca.tipo = ''ahorro'' and o.sentido = ''entrada'' then app.ahorra_desde(v_org, o.vehiculo_id, o.persona_id, o.seq) end,');

drop function pg_temp.parchar_31dic(regprocedure, text, text);
