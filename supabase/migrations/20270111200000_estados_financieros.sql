-- EF-01, EF-02 y la parte de EF-10 (docs/plan-estados-financieros.md): Balance General y Estado de Resultados preliminares. Solo lectura sobre el
-- libro; sin tablas nuevas. Una sola función devuelve los dos estados a una fecha de corte; el de resultados va del 1 de enero del año del corte a esa fecha.
-- Quién ve qué se decide aquí, no en la pantalla: CON recibe solo totales (activo y pasivo con sus grupos de nivel 2, que son el corriente y el no corriente),
-- sin rubros, cuentas ni códigos, y en los avisos solo cuántos; ADM recibe además el detalle por grupo, rubro y cuenta.
-- Los saldos salen de las mismas líneas que Sumas y Saldos. Cada importe lleva el signo de su clase (activo y gasto, Debe - Haber; el resto, Haber - Debe),
-- así una cuenta que resta (previsión, depreciación acumulada, contraingreso) sale en negativo. Costos: cuentas de gasto de código 5; gastos: las demás.
-- El grupo es la cuenta de nivel 2 (no imputable) sobre cada cuenta, en su mismo plan. Grupos y rubros de dos versiones del plan se juntan por su nombre.
-- Mientras no haya cierre anual, el saldo de ingresos y gastos se muestra en el patrimonio en dos renglones calculados (gestión del corte y anteriores).
-- El Estado de Resultados no cuenta los asientos de cierre ni de traspaso de plan; el balance los cuenta todos.
create function public.estados_financieros(p_corte date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_corte date;
  v_ini date;
  v_det boolean;
  v_sec jsonb;
  v_vacio boolean;
  v_res numeric;   -- resultado del corte que todavía está en ingresos y gastos (entra al patrimonio)
  v_ant numeric;   -- lo mismo, de gestiones anteriores
  v_sin int;
  v_contr int;
  v_rep jsonb;
  v_pend jsonb;
  v_act numeric;
  v_pas numeric;
  v_pat numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_det := app.rol_actual() = 'ADM';
  v_hoy := app.hoy(v_org);
  v_corte := coalesce(p_corte, v_hoy);
  if not isfinite(v_corte) then
    raise exception 'la fecha de corte no es válida' using errcode = 'P0001';
  end if;
  if v_corte > v_hoy then
    raise exception 'la fecha de corte no puede ser posterior a hoy' using errcode = 'P0001';
  end if;
  v_ini := date_trunc('year', v_corte)::date;

  with s as (
    -- Debe - Haber por cuenta: al corte, del año, y del año sin cierre ni traspaso de plan.
    select l.cuenta_id, sum(l.debe - l.haber) as fin,
           coalesce(sum(l.debe - l.haber) filter (where a.fecha >= v_ini), 0) as anio,
           coalesce(sum(l.debe - l.haber) filter (where a.fecha >= v_ini and a.tipo not in ('cierre', 'traspaso_plan')), 0) as ejer
    from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
    where l.org_id = v_org and a.fecha <= v_corte
    group by l.cuenta_id),
  x as (
    select case c.clase when 'gasto' then case when c.codigo like '5%' then 'costos' else 'gastos' end
                        when 'ingreso' then 'ingresos' else c.clase::text end as sec,
           c.clase in ('ingreso', 'gasto') as de_resultado, g.nombre as grupo, coalesce(lower(btrim(g.nombre)), '') as gk, left(c.codigo, 2) as cod2,
           coalesce(btrim(c.rubro_eeff), 'Sin rubro') as rubro, c.rubro_eeff is null as sin_rubro, p.codigo as plan, p.vigente_desde,
           c.codigo, c.nombre, c.naturaleza, s.fin, s.anio,
           case when c.clase in ('ingreso', 'gasto') then s.ejer else s.fin end as saldo, -- Debe - Haber de lo que sale en su estado
           case when c.clase in ('activo', 'gasto') then 1 else -1 end as signo
    from s
    join app.cuenta c on c.org_id = v_org and c.id = s.cuenta_id
    join app.plan_cuentas p on p.org_id = v_org and p.id = c.plan_id
    left join app.cuenta g on g.org_id = v_org and g.plan_id = c.plan_id and g.codigo = left(c.codigo, 2) and not g.imputable),
  r as (select x.*, x.saldo * x.signo as importe,
               (x.naturaleza = 'deudora' and x.saldo < 0) or (x.naturaleza = 'acreedora' and x.saldo > 0) as contrario
        from x where x.saldo <> 0),
  rub as (
    select r.sec, r.gk, r.rubro, sum(r.importe) as total, min(r.codigo collate "C") as orden,
           jsonb_agg(jsonb_build_object('codigo', r.codigo, 'nombre', r.nombre, 'plan', r.plan, 'total', r.importe, 'contrario', r.contrario)
                     order by r.vigente_desde, r.codigo collate "C") as cuentas
    from r group by r.sec, r.gk, r.rubro),
  gru as (
    select r.sec, r.gk, (array_agg(r.grupo order by r.vigente_desde desc))[1] as nombre, min(r.cod2 collate "C") as orden, sum(r.importe) as total
    from r group by r.sec, r.gk),
  sec as (
    select k.sec, coalesce(sum(g.total), 0) as total,
           coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('nombre', g.nombre, 'total', g.total, 'rubros', case when v_det then (
               select jsonb_agg(jsonb_build_object('nombre', b.rubro, 'total', b.total, 'cuentas', b.cuentas) order by b.orden)
               from rub b where b.sec = g.sec and b.gk = g.gk) end)) order by g.nombre is null, g.orden) filter (where g.sec is not null), '[]'::jsonb) as grupos
    from unnest(array['activo', 'pasivo', 'patrimonio', 'ingresos', 'costos', 'gastos']) k (sec)
    left join gru g on g.sec = k.sec
    group by k.sec),
  rep as (
    select r.rubro from r where not r.sin_rubro group by r.rubro having count(distinct (r.sec, r.gk)) > 1)
  select (select jsonb_object_agg(sec.sec, jsonb_build_object('total', sec.total)
                 || case when v_det or sec.sec in ('activo', 'pasivo') then jsonb_build_object('grupos', sec.grupos) else '{}'::jsonb end) from sec),
         not exists (select 1 from s),
         (select -coalesce(sum(x.anio), 0) from x where x.de_resultado),
         (select -coalesce(sum(x.fin - x.anio), 0) from x where x.de_resultado),
         (select count(*) from r where r.sin_rubro),
         (select count(*) from r where r.contrario),
         (select coalesce(jsonb_agg(rep.rubro order by rep.rubro), '[]'::jsonb) from rep)
    into v_sec, v_vacio, v_res, v_ant, v_sin, v_contr, v_rep;

  -- De las pendientes solo cuántas: los motivos pueden nombrar cuentas.
  v_pend := app.libro_pendientes(v_org, v_ini, v_corte);
  v_act := (v_sec #>> '{activo,total}')::numeric;
  v_pas := (v_sec #>> '{pasivo,total}')::numeric;
  v_pat := (v_sec #>> '{patrimonio,total}')::numeric + v_res + v_ant;

  return v_sec || jsonb_build_object(
    'corte', v_corte, 'desde', v_ini, 'vacio', v_vacio,
    'patrimonio', (v_sec -> 'patrimonio') || jsonb_build_object(
      'registrado', v_sec #> '{patrimonio,total}', 'resultado_gestion', v_res, 'resultado_anterior', v_ant, 'total', v_pat),
    'excedente', (v_sec #>> '{ingresos,total}')::numeric - (v_sec #>> '{costos,total}')::numeric - (v_sec #>> '{gastos,total}')::numeric,
    'pasivo_patrimonio', v_pas + v_pat,
    'cuadra', v_act = v_pas + v_pat,
    'avisos', jsonb_build_object('sin_rubro', v_sin, 'contrarios', v_contr, 'rubros_en_dos_grupos', jsonb_array_length(v_rep),
        'pendientes', jsonb_build_object('cantidad', v_pend -> 'cantidad', 'atascadas', v_pend -> 'atascadas'))
      || case when v_det then jsonb_build_object('rubros_repetidos', v_rep) else '{}'::jsonb end);
end $$;

revoke execute on function public.estados_financieros(date) from public, anon;
grant execute on function public.estados_financieros(date) to authenticated;
