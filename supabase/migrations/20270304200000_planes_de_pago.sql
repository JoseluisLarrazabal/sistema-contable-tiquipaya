-- CTO, 30-dic: en «CxC y CxP», un botón con solo los planes de pago. La base no guarda con qué caso nació una deuda (el asiento de un «plan de
-- pagos» es igual al de una «deuda reconocida»): se toman las deudas por cobrar en más de una cuota. La lista suma cuántas cuotas van pagadas.
-- La web publicada hoy no manda el filtro nuevo y no mira los campos nuevos.

create or replace function pg_temp.parche(p_def text, p_antes text, p_despues text, p_veces int default 1) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception 'la función cambió: revisar la migración de los planes de pago («%»)', p_antes;
  end if;
  return replace(p_def, p_antes, p_despues);
end $$;

do $do$
declare
  d text := pg_get_functiondef('public.lista_obligaciones(jsonb)'::regprocedure);
begin
  d := pg_temp.parche(d, $a$'cuenta', 'desde', 'hasta'], 'los filtros')$a$, $d$'cuenta', 'desde', 'hasta', 'planes'], 'los filtros')$d$);
  d := pg_temp.parche(d, $a$      and (p_filtros ->> 'hasta' is null or d.fecha <= (p_filtros ->> 'hasta')::date)$a$,
    $d$      and (p_filtros ->> 'hasta' is null or d.fecha <= (p_filtros ->> 'hasta')::date)
      and (not coalesce((p_filtros ->> 'planes')::boolean, false)
           or (d.tipo = 'cobrar' and (select count(*) from app.obligacion_cuota q where q.org_id = v_org and q.obligacion_id = d.id) > 1))$d$);
  d := pg_temp.parche(d, $a$'estado', r.estado, 'vence', r.vence)$a$,
    $d$'estado', r.estado, 'vence', r.vence,
           'cuotas', (select count(*) from app.obligacion_cuota q where q.org_id = v_org and q.obligacion_id = d.id),
           -- Las cuotas se cubren en orden: van pagadas las que caben enteras en lo ya aplicado.
           'cuotas_pagadas', (select count(*) from (select sum(q.importe) over (order by q.n) as acumulado from app.obligacion_cuota q
                                                     where q.org_id = v_org and q.obligacion_id = d.id) z where z.acumulado <= r.aplicado))$d$);
  execute d;
end $do$;
