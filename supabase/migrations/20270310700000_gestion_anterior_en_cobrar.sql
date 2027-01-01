-- Punto 16 del 31-dic: Cobrar dice siempre si el vehículo debe algo del año pasado, hojas o frecuencias, y también cuando no debe.
create function app.gestion_anterior(p_org uuid, p_vehiculo uuid, p_hoy date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  -- hojas_debidas solo trae las gestiones con algo pendiente. Sin fila no siempre es «no debe»: de una gestión exenta no hay deuda cargada y no
  -- se sabe. Las semanas de derecho al trabajo van aparte, como en la cuenta.
  select jsonb_build_object('gestion', x.g - 1, 'estado', coalesce(d.estado, case when t.n > 0 then 'falta' when f.exento then 'exento' else 'al_dia' end),
      'faltante', coalesce(d.faltante, 0))
    || case when t.n > 0 then jsonb_build_object('derecho', t.n) else '{}'::jsonb end
  from (select app.gestion_en_curso(p_org, p_hoy) as g) x
  left join lateral (select h.estado, h.faltante from app.hojas_debidas(p_org, p_vehiculo, x.g) h where h.gestion = x.g - 1) d on true
  cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, x.g - 1) f
  cross join lateral (select count(*)::int as n from app.derecho_atrasadas(p_org, p_vehiculo, p_hoy) a where a.gestion = x.g - 1) t
$$;
revoke execute on function app.gestion_anterior(uuid, uuid, date) from public, anon, authenticated;

do $$
declare
  v_def text := pg_get_functiondef('public.cobro_vehiculo(uuid)'::regprocedure);
  v_antes text := '''semanas'', ''[]''::jsonb);';
begin
  if (length(v_def) - length(replace(v_def, v_antes, ''))) / length(v_antes) <> 1 then
    raise exception 'cobro_vehiculo cambió: revisar la migración de la gestión anterior en Cobrar';
  end if;
  execute replace(v_def, v_antes,
    '''semanas'', ''[]''::jsonb, ''anterior'', case when v_cobra is not null then app.gestion_anterior(v_org, v_veh.id, v_hoy) end);');
end $$;
