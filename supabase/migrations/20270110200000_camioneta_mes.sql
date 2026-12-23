-- Camionetas: el mes por adelantado (contadora, 22-dic; docs/plan-reglas-hojas.md, punto 6). Se pueden cobrar las semanas hasta la última
-- cuyo lunes cae en el mes calendario siguiente al de hoy. Las demás modalidades no cambian.
-- app.semanas_cobrables NO cambia: con su max(gestion) se decide qué se nivela, cuándo se vende la 52 y qué avisos salen. El tope ampliado
-- solo lo usan la validación del cobro y la lista de semanas de la pantalla.

-- Las de app.semanas_cobrables más, para la camioneta, las del adelanto. adelantada: camioneta, semana que todavía no empezó.
-- bloqueo: por qué aún no se cobra una gestión que solo aparece por el adelanto (la misma regla que aplica app.cobrar al cobrarla).
create function app.semanas_vendibles(p_org uuid, p_vehiculo uuid, p_cobra text, p_hoy date)
returns table (lunes date, gestion int, semana int, actual boolean, adelantada boolean, bloqueo text)
language sql stable set search_path = ''
as $$
  with c as materialized (select * from app.semanas_cobrables(p_org, p_hoy)),
  x as (
    select c.lunes, c.gestion, c.semana, c.actual from c
    union all
    select l.lunes, g.g, n.n, false
    from (select min(c.gestion) as g, max(c.lunes) as ultimo from c) t
    cross join generate_series(t.g, t.g + 1) g (g)
    cross join generate_series(1, 52) n (n)
    cross join lateral (select app.lunes_de(p_org, g.g, n.n) as lunes) l
    where p_cobra = 'frecuencia_camioneta' and l.lunes > t.ultimo and l.lunes < date_trunc('month', p_hoy::timestamp) + interval '2 months'),
  b as materialized (
    select g.g, case d.estado
             when 'falta' then format('Las semanas de %s se cobran cuando complete la gestión %s: le faltan %s', g.g, d.gestion, d.faltante)
             when 'revisar' then format('Las semanas de %s se cobran cuando Contabilidad revise la gestión %s', g.g, d.gestion)
             else format('Las semanas de %s se cobran cuando la contadora cargue las semanas pagadas en %s', g.g, d.gestion) end as motivo
    from (select distinct x.gestion as g from x where x.gestion > (select max(c.gestion) from c)) g
    cross join lateral (select * from app.hojas_debidas(p_org, p_vehiculo, g.g) h order by h.gestion limit 1) d
    where not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = g.g))
  select x.lunes, x.gestion, x.semana, x.actual,
         coalesce(p_cobra = 'frecuencia_camioneta' and x.lunes > p_hoy - (extract(isodow from p_hoy)::int - 1), false),
         b.motivo
  from x left join b on b.g = x.gestion
$$;
revoke execute on function app.semanas_vendibles(uuid, uuid, text, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- cambios puntuales en funciones vigentes (ver 20270109100000_inventario)
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de camionetas («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- La modalidad se lee antes de validar las semanas (el tope depende de ella); se sigue confirmando con el vehículo bloqueado.
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'select app.cobra_modalidad(v.modalidad) into v_mod from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;',
  '');
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'v_hoy := app.hoy(v_org);',
  'v_hoy := app.hoy(v_org);
  select app.cobra_modalidad(v.modalidad) into v_mod from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;');
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'where l not in (select s.lunes from app.semanas_cobrables(v_org, v_hoy) s)',
  'where l not in (select s.lunes from app.semanas_vendibles(v_org, p_vehiculo, v_mod, v_hoy) s)');
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'solo hasta la semana siguiente'', v_l using',
  'solo hasta %'', v_l, case when v_mod = ''frecuencia_camioneta'' then ''el final del mes siguiente'' else ''la semana siguiente'' end using');
-- La gestión en curso todavía no se nivela: si lo que falta es de ella, se paga.
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'primero hay que nivelar'', v_placa, v_f.faltante, v_pal, v_f.gestion using',
  'primero hay que %'', v_placa, v_f.faltante, v_pal, v_f.gestion,
            case when v_f.gestion < (select max(s.gestion) from app.semanas_cobrables(v_org, v_hoy) s) then ''nivelar'' else ''pagarlas'' end using');

select pg_temp.parchar('public.cobro_vehiculo(uuid)',
  'from app.semanas_cobrables(v_org, v_hoy) s
      left join app.semana_pagada h',
  'from app.semanas_vendibles(v_org, v_veh.id, v_cobra, v_hoy) s
      left join app.semana_pagada h');
select pg_temp.parchar('public.cobro_vehiculo(uuid)',
  '''pagada_el'', o.created_at) order by s.lunes)',
  '''pagada_el'', o.created_at)
               || case when s.adelantada then ''{"adelantada": true}''::jsonb else ''{}''::jsonb end
               || case when s.bloqueo is not null then jsonb_build_object(''bloqueo'', s.bloqueo) else ''{}''::jsonb end order by s.lunes)');

drop function pg_temp.parchar(regprocedure, text, text);
