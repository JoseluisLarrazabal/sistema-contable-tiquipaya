-- Camionetas: el mes por adelantado (contadora, 22-dic; docs/plan-reglas-hojas.md, punto 6). Además de lo de app.semanas_cobrables, se
-- pueden cobrar las semanas de la MISMA gestión que la actual cuyo lunes es anterior al menor de: el fin del mes siguiente y el 1-ene del
-- año siguiente. No cruza de año ni de gestión: una semana de enero cobrada en diciembre sería un anticipo y la contadora no lo resolvió
-- (SIS-175). Las demás modalidades no cambian.
-- app.semanas_cobrables NO cambia: con su max(gestion) se decide qué se nivela, cuándo se vende la 52 y qué avisos salen.

-- Las de app.semanas_cobrables más, para la camioneta, las del adelanto. Entre dos gestiones no hay semana actual y no hay adelanto.
-- Como el adelanto es de la gestión en curso, nunca pasan de 53 (el tope de app.cobrar). adelantada: camioneta, semana que no empezó.
create function app.semanas_vendibles(p_org uuid, p_cobra text, p_hoy date)
returns table (lunes date, gestion int, semana int, actual boolean, adelantada boolean)
language sql stable set search_path = ''
as $$
  with c as materialized (select * from app.semanas_cobrables(p_org, p_hoy))
  select x.lunes, x.gestion, x.semana, x.actual,
         coalesce(p_cobra = 'frecuencia_camioneta' and x.lunes > p_hoy - (extract(isodow from p_hoy)::int - 1), false)
  from (
    select c.lunes, c.gestion, c.semana, c.actual from c
    union all
    select l.lunes, a.gestion, n.n, false
    from c a
    cross join generate_series(1, 52) n (n)
    cross join lateral (select app.lunes_de(p_org, a.gestion, n.n) as lunes) l
    where a.actual and p_cobra = 'frecuencia_camioneta' and l.lunes > (select max(c.lunes) from c)
      and l.lunes < least(date_trunc('month', p_hoy::timestamp) + interval '2 months', date_trunc('year', p_hoy::timestamp) + interval '1 year')) x
$$;
revoke execute on function app.semanas_vendibles(uuid, text, date) from public, anon, authenticated;

-- Con semanas pagadas más allá de la siguiente (solo las deja el adelanto), cambiar la modalidad las dejaría al precio de camioneta y, en
-- una hoja de ruta, sin hoja. El candado es el que app.cobrar comparte al vender: un cobro en curso termina antes de mirar lo pagado.
create function app.exigir_sin_adelanto(p_org uuid, p_vehiculo uuid, p_modalidad text) returns void
language plpgsql set search_path = ''
as $$
declare
  v_hoy date := app.hoy(p_org);
  v record;
begin
  perform 1 from app.vehiculo x where x.org_id = p_org and x.id = p_vehiculo and x.modalidad <> p_modalidad for no key update;
  if not found then
    return;
  end if;
  select h.gestion, h.semana, app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) as recibo into v
  from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  where h.org_id = p_org and h.vehiculo_id = p_vehiculo
    and app.lunes_de(p_org, h.gestion, h.semana) > (select max(s.lunes) from app.semanas_cobrables(p_org, v_hoy) s)
  order by h.gestion desc, h.semana desc limit 1;
  if found then
    raise exception 'el vehículo pagó por adelantado hasta la semana % de % (recibo %): para cambiar la modalidad hay que anular primero ese recibo',
      v.semana, v.gestion, v.recibo using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.exigir_sin_adelanto(uuid, uuid, text) from public, anon, authenticated;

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
  'where l not in (select s.lunes from app.semanas_vendibles(v_org, v_mod, v_hoy) s)');
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'solo hasta la semana siguiente'', v_l using',
  'solo hasta %'', v_l, case when v_mod = ''frecuencia_camioneta'' then ''el final del mes siguiente, sin pasar de año''
            else ''la semana siguiente'' end using');

select pg_temp.parchar('public.cobro_vehiculo(uuid)',
  'from app.semanas_cobrables(v_org, v_hoy) s
      left join app.semana_pagada h',
  'from app.semanas_vendibles(v_org, v_cobra, v_hoy) s
      left join app.semana_pagada h');
select pg_temp.parchar('public.cobro_vehiculo(uuid)',
  '''pagada_el'', o.created_at) order by s.lunes)',
  '''pagada_el'', o.created_at)
               || case when s.adelantada then ''{"adelantada": true}''::jsonb else ''{}''::jsonb end order by s.lunes)');

select pg_temp.parchar('public.guardar_vehiculo(uuid, text, uuid, text)',
  'perform app.fijar_contexto_auditoria(null);',
  'perform app.exigir_sin_adelanto(v_org, p_id, p_modalidad);
  perform app.fijar_contexto_auditoria(null);');

drop function pg_temp.parchar(regprocedure, text, text);
