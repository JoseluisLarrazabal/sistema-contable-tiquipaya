-- SIS-67 (AHO-02): consulta de saldo de ahorro, movimientos y cobertura. Solo base de datos.
-- Pantalla de solo consulta para contadora (CON) y administrador (ADM). No registra ni cambia dinero.

-- ---------------------------------------------------------------- ahorro_general: todos los socios con ahorro, saldo por moneda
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
  having coalesce(sum(m.delta), 0) <> 0
  order by p.nombre, k.moneda;
end $$;

-- ---------------------------------------------------------------- ahorro_cobertura: dinero del ahorro (cajas de ahorro + banco de ahorros) por moneda
-- contra lo que se debe a los socios (pasivo). Bs y USD separados. Incluye monedas con dinero aunque no tengan deuda.
create function public.ahorro_cobertura()
returns table (moneda text, dinero_ahorro numeric, deuda_socios numeric, cobertura numeric, banco_configurado boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('CON', 'ADM');
  return query
  with cajas as (
    select k.moneda, coalesce(sum(m.delta), 0)::numeric(18, 2) as saldo
    from app.caja k
    left join app.caja_movimiento m on m.org_id = k.org_id and m.caja_id = k.id
    where k.org_id = v_org and k.tipo = 'ahorro'
    group by k.moneda
  ),
  bancos as (
    select k.moneda, coalesce(sum(m.delta), 0)::numeric(18, 2) as saldo
    from app.caja k
    left join app.caja_movimiento m on m.org_id = k.org_id and m.caja_id = k.id
    where k.org_id = v_org and k.tipo = 'banco' and k.cuenta_codigo = '1110303'
    group by k.moneda
  ),
  dinero as (
    select c.moneda, (coalesce(c.saldo, 0) + coalesce(b.saldo, 0))::numeric(18, 2) as dinero
    from cajas c left join bancos b on b.moneda = c.moneda
    union
    select b.moneda, coalesce(b.saldo, 0)::numeric(18, 2) as dinero
    from bancos b left join cajas c on c.moneda = b.moneda
    where c.moneda is null
  ),
  deuda as (
    select k.moneda, coalesce(sum(m.delta), 0)::numeric(18, 2) as deuda
    from app.caja k
    join app.caja_movimiento m on m.org_id = k.org_id and m.caja_id = k.id
    join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id and o.persona_id is not null
    where k.org_id = v_org and k.tipo = 'ahorro'
    group by k.moneda
  ),
  monedas as (
    select di.moneda from dinero di
    union
    select de.moneda from deuda de
  )
  select m.moneda,
         coalesce(di.dinero, 0)::numeric(18, 2) as dinero_ahorro,
         coalesce(d.deuda, 0)::numeric(18, 2) as deuda_socios,
         case when coalesce(d.deuda, 0) = 0 then null else (coalesce(di.dinero, 0) / d.deuda)::numeric(18, 4) end as cobertura,
         exists (select 1 from app.caja k where k.org_id = v_org and k.tipo = 'banco' and k.cuenta_codigo = '1110303') as banco_configurado
  from monedas m
  left join dinero di on di.moneda = m.moneda
  left join deuda d on d.moneda = m.moneda
  order by m.moneda;
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function public.ahorro_general(), public.ahorro_cobertura() from public, anon;
grant execute on function public.ahorro_general(), public.ahorro_cobertura() to authenticated;