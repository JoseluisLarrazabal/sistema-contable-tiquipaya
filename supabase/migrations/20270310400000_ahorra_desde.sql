-- Puntos 14 y 15 del 31-dic: desde qué semana ahorra cada titular en cada vehículo. Una sola cuenta para Cobrar, el recibo y las fichas.

-- La primera semana de lo que hoy tiene: una devolución que deja el saldo en cero empieza la cuenta de nuevo. La semana de cada ahorro es la
-- que niveló; si no, la de las hojas de su mismo cobro; si no (ahorro sin hoja), la de su fecha.
create function app.ahorra_desde(p_org uuid, p_vehiculo uuid, p_persona uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with m as materialized (
    select o.id, o.grupo_id, o.fecha, o.sentido, o.moneda, o.seq,
           sum(case o.sentido when 'entrada' then o.total else -o.total end) over (partition by o.moneda order by o.seq) as saldo
    from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
    where o.org_id = p_org and o.vehiculo_id = p_vehiculo and o.persona_id = p_persona and o.revierte_a is null
      and not exists (select 1 from app.operacion r where r.org_id = o.org_id and r.revierte_a = o.id)),
  vivos as (
    select * from m where m.sentido = 'entrada'
      and not exists (select 1 from m c where c.moneda = m.moneda and c.seq > m.seq and c.saldo <= 0))
  select jsonb_build_object('gestion', s.gestion, 'semana', s.semana)
  from vivos v
  left join app.ahorro_nivelado n on n.org_id = p_org and n.operacion_id = v.id
  left join lateral (
    select jsonb_agg(jsonb_build_object('gestion', h.gestion, 'semana', h.semana)) as semanas
    from app.operacion c join app.kardex_hoja h on h.org_id = c.org_id and h.operacion_id = c.id and h.anulada_por is null
    where c.org_id = p_org and c.grupo_id = v.grupo_id and h.vehiculo_id = p_vehiculo) hj on true
  cross join lateral (
    select (x ->> 'gestion')::int as gestion, (x ->> 'semana')::int as semana from jsonb_array_elements(coalesce(n.semanas, hj.semanas)) x
    union all
    select w.gestion, w.semana from app.semana_operativa(p_org, v.fecha) w where coalesce(n.semanas, hj.semanas) is null and w.semana is not null
  ) s
  order by 1 -- jsonb compara por clave: gestion y después semana
  limit 1
$$;
revoke execute on function app.ahorra_desde(uuid, uuid, uuid) from public, anon, authenticated;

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
      ''ahorra_desde'', case when ca.tipo = ''ahorro'' and o.sentido = ''entrada'' then app.ahorra_desde(v_org, o.vehiculo_id, o.persona_id) end,');

drop function pg_temp.parchar_31dic(regprocedure, text, text);
