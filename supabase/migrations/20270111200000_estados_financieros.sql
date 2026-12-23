-- EF-01, EF-02 y la parte de EF-10 (docs/plan-estados-financieros.md): Balance General y Estado de Resultados preliminares. Solo lectura sobre el
-- libro; sin tablas nuevas. Una sola función devuelve los dos estados a una fecha de corte; el de resultados va del 1 de enero del año del corte a esa fecha.
-- Quién ve qué se decide aquí, no en la pantalla: CON recibe solo totales (activo y pasivo con sus grupos de nivel 2, que son el corriente y el no corriente),
-- sin rubros, cuentas ni códigos, y en los avisos solo cuántos; ADM recibe además el detalle por grupo, rubro y cuenta.
-- Los saldos salen de las mismas líneas que Sumas y Saldos. Cada importe lleva el signo de su clase (activo y gasto, Debe - Haber; el resto, Haber - Debe),
-- así una cuenta que resta (previsión, depreciación acumulada, contraingreso) sale en negativo. Costos: cuentas de gasto de código 5; gastos: las demás.
-- El grupo es la cuenta de nivel 2 (no imputable) sobre cada cuenta, en su mismo plan. Grupos y rubros de dos versiones del plan se juntan por su nombre.
-- Mientras no haya cierre anual, el saldo de ingresos y gastos se muestra en el patrimonio en dos renglones calculados (gestión del corte y anteriores).
-- El Estado de Resultados no cuenta los asientos de cierre ni de traspaso de plan; el balance los cuenta todos. La reversión de un cierre cuenta en
-- la gestión del cierre que revierte, sea cual sea su fecha (el cierre se fecha dentro de la gestión que cierra: condición para CTB-05).
-- El saldo al revés es el acumulado, como en Sumas y Saldos, y no se mira en patrimonio. Un rubro está repetido si cae en dos grupos de la misma clase.
-- Lo que la función no puede corregir lo avisa: libro que empieza a mitad de gestión, asientos que pasan importes entre resultados y patrimonio,
-- traspaso de plan que movió resultados al balance y anulaciones de asientos de años anteriores.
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
  v_tras boolean;  -- el traspaso de plan del año movió importes entre resultados y balance
  v_inicio date;   -- primer asiento del libro (la apertura solo si no hay otro)
  v_cerrada boolean;
  v_mezclan int;
  v_revant int;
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
           coalesce(sum(l.debe - l.haber) filter (where a.fecha >= v_ini and a.tipo = 'traspaso_plan'), 0) as tras,
           coalesce(sum(l.debe - l.haber) filter (where a.fecha >= v_ini and a.tipo not in ('cierre', 'traspaso_plan')), 0) as ejer
    from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
    where l.org_id = v_org and a.fecha <= v_corte
    group by l.cuenta_id),
  -- Reversiones de un cierre de una gestión anterior fechadas en la del corte: cuentan en la gestión del original, no en la suya.
  k as (
    select l.cuenta_id, sum(l.debe - l.haber) as v
    from app.asiento a
    join app.asiento o on o.org_id = a.org_id and o.id = a.revierte_a
    join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id
    where a.org_id = v_org and a.tipo = 'cierre' and a.fecha between v_ini and v_corte and o.fecha < v_ini
    group by l.cuenta_id),
  x as (
    select case c.clase when 'gasto' then case when c.codigo like '5%' then 'costos' else 'gastos' end
                        when 'ingreso' then 'ingresos' else c.clase::text end as sec,
           c.clase in ('ingreso', 'gasto') as de_resultado, g.nombre as grupo, coalesce(lower(btrim(g.nombre)), '') as gk, left(c.codigo, 2) as cod2,
           coalesce(btrim(c.rubro_eeff), 'Sin rubro') as rubro, c.rubro_eeff is null as sin_rubro, p.codigo as plan, p.vigente_desde,
           c.codigo, c.nombre, c.naturaleza, c.clase, s.fin, s.anio - coalesce(k.v, 0) as anio, s.tras,
           c.clase <> 'patrimonio' and ((c.naturaleza = 'deudora' and s.fin < 0) or (c.naturaleza = 'acreedora' and s.fin > 0)) as contrario,
           case when c.clase in ('ingreso', 'gasto') then s.ejer else s.fin end as saldo, -- Debe - Haber de lo que sale en su estado
           case when c.clase in ('activo', 'gasto') then 1 else -1 end as signo
    from s
    join app.cuenta c on c.org_id = v_org and c.id = s.cuenta_id
    left join k on k.cuenta_id = s.cuenta_id
    join app.plan_cuentas p on p.org_id = v_org and p.id = c.plan_id
    left join app.cuenta g on g.org_id = v_org and g.plan_id = c.plan_id and g.codigo = left(c.codigo, 2) and not g.imputable),
  r as (select x.*, x.saldo * x.signo as importe from x where x.saldo <> 0),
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
    select r.rubro from r where not r.sin_rubro group by r.clase, r.rubro having count(distinct (r.sec, r.gk)) > 1)
  select (select jsonb_object_agg(sec.sec, jsonb_build_object('total', sec.total)
                 || case when v_det or sec.sec in ('activo', 'pasivo') then jsonb_build_object('grupos', sec.grupos) else '{}'::jsonb end) from sec),
         not exists (select 1 from s),
         (select -coalesce(sum(x.anio), 0) from x where x.de_resultado),
         (select -coalesce(sum(x.fin - x.anio), 0) from x where x.de_resultado),
         (select count(*) from r where r.sin_rubro),
         (select count(*) from x where x.contrario),
         (select coalesce(jsonb_agg(distinct rep.rubro order by rep.rubro), '[]'::jsonb) from rep),
         (select coalesce(sum(x.tras), 0) <> 0 from x where x.de_resultado)
    into v_sec, v_vacio, v_res, v_ant, v_sin, v_contr, v_rep, v_tras;

  v_inicio := coalesce(
    (select a.fecha from app.asiento a where a.org_id = v_org and a.tipo <> 'apertura' order by a.fecha limit 1),
    (select min(a.fecha) from app.asiento a where a.org_id = v_org));
  v_cerrada := exists (
    select 1 from app.asiento a
    where a.org_id = v_org and a.tipo = 'cierre' and a.revierte_a is null and a.fecha between v_ini and v_corte
      and not exists (select 1 from app.asiento z where z.org_id = v_org and z.revierte_a = a.id and z.fecha <= v_corte));
  -- Asientos vigentes del año con líneas de resultado y de patrimonio a la vez (un cierre hecho a mano).
  select count(*) into v_mezclan from app.asiento a
  where a.org_id = v_org and a.fecha between v_ini and v_corte and a.tipo not in ('cierre', 'traspaso_plan') and a.revierte_a is null
    and a.id in (select l.asiento_id from app.cuenta c join app.asiento_linea l on l.org_id = c.org_id and l.cuenta_id = c.id
                 where c.org_id = v_org and c.clase = 'patrimonio')
    and exists (select 1 from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
                where l.org_id = v_org and l.asiento_id = a.id and c.clase in ('ingreso', 'gasto'))
    and not exists (select 1 from app.asiento z where z.org_id = v_org and z.revierte_a = a.id and z.fecha <= v_corte);
  select count(*) into v_revant from app.asiento a join app.asiento o on o.org_id = a.org_id and o.id = a.revierte_a
  where a.org_id = v_org and a.fecha between v_ini and v_corte and a.tipo not in ('cierre', 'traspaso_plan') and o.fecha < v_ini;

  -- De las pendientes solo cuántas: los motivos pueden nombrar cuentas.
  v_pend := app.libro_pendientes(v_org, v_ini, v_corte);
  v_act := (v_sec #>> '{activo,total}')::numeric;
  v_pas := (v_sec #>> '{pasivo,total}')::numeric;
  v_pat := (v_sec #>> '{patrimonio,total}')::numeric + v_res + v_ant;

  return v_sec || jsonb_build_object(
    'corte', v_corte, 'desde', v_ini, 'vacio', v_vacio, 'inicio_libro', v_inicio, 'cerrada', v_cerrada,
    'patrimonio', (v_sec -> 'patrimonio') || jsonb_build_object(
      'registrado', v_sec #> '{patrimonio,total}', 'resultado_gestion', v_res, 'resultado_anterior', v_ant, 'total', v_pat),
    'excedente', (v_sec #>> '{ingresos,total}')::numeric - (v_sec #>> '{costos,total}')::numeric - (v_sec #>> '{gastos,total}')::numeric,
    'pasivo_patrimonio', v_pas + v_pat,
    'cuadra', v_act = v_pas + v_pat,
    'avisos', jsonb_build_object('sin_rubro', v_sin, 'contrarios', v_contr, 'rubros_en_dos_grupos', jsonb_array_length(v_rep),
        'mezclan', v_mezclan, 'cambio_plan', v_tras, 'reversiones_anteriores', v_revant,
        'pendientes', jsonb_build_object('cantidad', v_pend -> 'cantidad', 'atascadas', v_pend -> 'atascadas'))
      || case when v_det then jsonb_build_object('rubros_repetidos', v_rep) else '{}'::jsonb end);
end $$;

revoke execute on function public.estados_financieros(date) from public, anon;
grant execute on function public.estados_financieros(date) to authenticated;
