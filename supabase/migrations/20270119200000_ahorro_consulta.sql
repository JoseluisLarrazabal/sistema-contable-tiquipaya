-- SIS-67 (AHO-02): consulta de saldo de ahorro, movimientos y cobertura. Solo base de datos.
-- Pantalla de solo consulta para contadora (CON) y administrador (ADM). No registra ni cambia dinero.

-- ---------------------------------------------------------------- ahorro_general: todo socio con movimientos de ahorro, también con saldo cero; por moneda
create function public.ahorro_general()
returns table (persona_id uuid, persona text, persona_codigo text, moneda text, saldo numeric)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('CON', 'ADM');
  return query
  select p.id, p.nombre, p.codigo, k.moneda, coalesce(sum(m.delta), 0)::numeric(18, 2)
  from app.persona p
  join app.operacion o on o.org_id = p.org_id and o.persona_id = p.id
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
  join app.caja_movimiento m on m.org_id = k.org_id and m.caja_id = k.id and m.operacion_id = o.id
  where p.org_id = v_org
  group by p.id, p.nombre, p.codigo, k.moneda
  order by p.nombre, p.id, k.moneda; -- con p.id las páginas de la API no repiten ni saltan filas
end $$;

-- ---------------------------------------------------------------- ahorro_cobertura: dinero del ahorro (cajas de ahorro + banco de ahorros) por moneda
-- contra lo que se debe a los socios (pasivo). Bs y USD separados. Incluye monedas con dinero aunque no tengan deuda.
-- La cobertura se trunca, no se redondea: 99,996 % no es 100 %.
create function public.ahorro_cobertura()
returns table (moneda text, dinero_ahorro numeric, deuda_socios numeric, cobertura numeric, banco_configurado boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('CON', 'ADM');
  return query
  with saldos as (
    select k.moneda, bool_or(k.tipo = 'banco') as con_banco,
           coalesce(sum(m.delta), 0) as dinero,
           coalesce(sum(m.delta) filter (where k.tipo = 'ahorro' and o.persona_id is not null), 0) as deuda
    from app.caja k
    left join app.caja_movimiento m on m.org_id = k.org_id and m.caja_id = k.id
    left join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
    where k.org_id = v_org and (k.tipo = 'ahorro' or (k.tipo = 'banco' and k.uso = 'ahorro'))
    group by k.moneda
  )
  select s.moneda, s.dinero::numeric(18, 2), s.deuda::numeric(18, 2),
         case when s.deuda <> 0 then trunc(s.dinero / s.deuda, 4) end, s.con_banco
  from saldos s
  order by s.moneda;
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function public.ahorro_general(), public.ahorro_cobertura() from public, anon;
grant execute on function public.ahorro_general(), public.ahorro_cobertura() to authenticated;
