-- Módulo «Plan de cuentas», parte 1 (solo lectura, docs/plan-modulo-plan-cuentas.md): el árbol con saldos, las personas de una cuenta y los códigos de un socio.

-- Las cuentas donde salen todos los socios, aunque estén en cero. Las del ahorro se deducen de sus reglas. La de cuentas por cobrar a socios no se puede:
-- está marcada igual que las de terceros, anticipos y préstamos, así que su código vive aquí y en ningún otro lugar.
create function app.cuentas_de_socios(p_org uuid) returns setof text language sql stable set search_path = '' as $$
  select l.cuenta_codigo
  from app.concepto k
  join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.reemplazada_en is null
  join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.con_persona and l.cuenta_codigo is not null
  where k.org_id = p_org and k.naturaleza = 'ahorro'
  union
  select '1120101'
$$;
revoke all on function app.cuentas_de_socios(uuid) from public, anon, authenticated;

-- La misma regla que libro_opciones: exige persona o lleva deudas.
create function app.lleva_persona(c app.cuenta) returns boolean language sql stable set search_path = '' as $$
  select c.imputable and (c.requiere_auxiliar or exists (select 1 from app.cuenta_deuda d where d.org_id = c.org_id and d.cuenta_codigo = c.codigo))
$$;
revoke all on function app.lleva_persona(app.cuenta) from public, anon, authenticated;

-- El plan que rige hoy. El saldo se junta por código entre versiones del plan (como al apagar una cuenta) y cada rama suma por el prefijo,
-- en el sentido de su naturaleza: una cuenta que resta, como una depreciación acumulada, resta dentro de su rama.
create function public.plan_arbol() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid;
  v_hoy date;
  v_plan app.plan_cuentas;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  v_hoy := app.hoy(v_org);
  select * into v_plan from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1;
  return jsonb_build_object(
    'hoy', v_hoy,
    'plan', case when v_plan.id is not null then jsonb_build_object('id', v_plan.id, 'codigo', v_plan.codigo, 'nombre', v_plan.nombre, 'vigente_desde', v_plan.vigente_desde) end,
    'proximo', (select min(p.vigente_desde) from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde > v_hoy),
    'cuentas', coalesce((
      with s as (
        select left(c.codigo, t.largo) as pref, sum(x.v) as v
        from (select l.cuenta_id, sum(l.debe - l.haber) as v
              from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
              where l.org_id = v_org and a.fecha <= v_hoy group by l.cuenta_id) x
        join app.cuenta c on c.org_id = v_org and c.id = x.cuenta_id
        cross join unnest(array[1, 2, 3, 5, 7]) as t (largo)
        where t.largo <= length(c.codigo)
        group by 1),
      todos as (select app.cuentas_de_socios(v_org) as codigo)
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'codigo', c.codigo, 'nombre', c.nombre, 'nivel', c.nivel, 'naturaleza', c.naturaleza, 'clase', c.clase, 'imputable', c.imputable,
        'requiere_auxiliar', c.requiere_auxiliar, 'moneda', c.moneda, 'rubro_eeff', c.rubro_eeff, 'activa', c.activa,
        'saldo', coalesce(s.v, 0) * case c.naturaleza when 'deudora' then 1 else -1 end,
        'usos', case when c.imputable then app.cuenta_usos(v_org, c.codigo) end,
        'personas', case when app.lleva_persona(c) then case when c.codigo in (select t.codigo from todos t) then 'todos' else 'movimiento' end end)
        order by c.codigo collate "C")
      from app.cuenta c left join s on s.pref = c.codigo
      where c.org_id = v_org and c.plan_id = v_plan.id), '[]'::jsonb));
end $$;

-- Las personas de una cuenta, de a 50. En las cuentas de socios salen todos los socios; en las demás, quien tenga movimiento.
-- Se busca por código (2140101-0007, con o sin puntos), número o nombre.
create function public.plan_personas(p_cuenta uuid, p_buscar text default null, p_pagina int default 1) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c_tam constant int := 50;
  v_org uuid;
  v_hoy date;
  v_c app.cuenta;
  v_todos boolean;
  v_sg int;
  v_pagina int := greatest(coalesce(p_pagina, 1), 1);
  v_q text := left(btrim(coalesce(p_buscar, '')), 80);
  v_m text[];
  v_num int;
  v_pats text[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  if p_cuenta is null then
    raise exception 'elige la cuenta' using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c where c.org_id = v_org and c.id = p_cuenta;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if not app.lleva_persona(v_c) then
    raise exception 'la cuenta % no lleva personas', v_c.codigo using errcode = 'P0001';
  end if;
  v_hoy := app.hoy(v_org);
  v_todos := v_c.codigo in (select app.cuentas_de_socios(v_org));
  v_sg := case v_c.naturaleza when 'deudora' then 1 else -1 end;
  v_m := regexp_match(v_q, '^(?:([0-9.]+)-)?([0-9]{1,9})(?:-[0-9]{1,9})?$');
  if v_m is not null then
    -- Un código de otra cuenta no encuentra a nadie (el número 0 no existe).
    v_num := case when replace(coalesce(v_m[1], v_c.codigo), '.', '') = v_c.codigo then v_m[2]::int else 0 end;
  elsif v_q <> '' then
    select array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%')
      into v_pats from unnest(regexp_split_to_array(lower(extensions.unaccent(v_q)), '\s+')) w;
  end if;
  return (
    with mov as materialized (
      select m.persona_id, sum(m.debe - m.haber) * v_sg as saldo
      from app.cuenta x cross join lateral app.mayor_lineas(v_org, x.id, null, null, null) m
      where x.org_id = v_org and x.codigo = v_c.codigo and m.fecha <= v_hoy
      group by m.persona_id),
    quienes as (
      select mov.persona_id as id from mov where mov.persona_id is not null
      union
      select a.persona_id from app.afiliacion a where v_todos and a.org_id = v_org and a.vigente_hasta is null),
    f as materialized (
      select p.id, p.subcuenta, p.nombre, coalesce(mov.saldo, 0) as saldo
      from quienes q join app.persona p on p.org_id = v_org and p.id = q.id left join mov on mov.persona_id = p.id
      where (v_num is null or p.subcuenta = v_num) and (v_pats is null or lower(extensions.unaccent(p.nombre)) like all (v_pats))),
    pag as (select * from f order by f.subcuenta limit c_tam offset (v_pagina - 1)::bigint * c_tam)
    select jsonb_build_object(
      'todos', v_todos, 'pagina', v_pagina, 'por_pagina', c_tam, 'total', (select count(*) from f),
      -- Lo que la cuenta tiene sin persona: sin esto la lista no sumaría el saldo de la cuenta.
      'sin_persona', coalesce((select mov.saldo from mov where mov.persona_id is null), 0),
      'filas', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'subcuenta', app.subcuenta(v_c.codigo, g.subcuenta), 'nombre', g.nombre, 'saldo', g.saldo) order by g.subcuenta) from pag g), '[]'::jsonb)));
end $$;

-- Para la ficha: el código de una persona en las cuentas de socios del plan que rige hoy.
create function public.codigos_persona(p_persona uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  return coalesce((
    select jsonb_agg(jsonb_build_object('cuenta_id', c.id, 'subcuenta', app.subcuenta(c.codigo, p.subcuenta), 'cuenta', c.nombre) order by c.codigo collate "C")
    from app.persona p
    join app.cuenta c on c.org_id = p.org_id and c.activa
      and c.plan_id = (select q.id from app.plan_cuentas q where q.org_id = v_org and q.vigente_desde <= app.hoy(v_org) order by q.vigente_desde desc limit 1)
    where p.org_id = v_org and p.id = p_persona and app.lleva_persona(c) and c.codigo in (select app.cuentas_de_socios(v_org))), '[]'::jsonb);
end $$;

revoke all on function public.plan_arbol(), public.plan_personas(uuid, text, int), public.codigos_persona(uuid) from public, anon;
grant execute on function public.plan_arbol(), public.plan_personas(uuid, text, int), public.codigos_persona(uuid) to authenticated;
