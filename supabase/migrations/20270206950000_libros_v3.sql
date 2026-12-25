-- REP-10 a REP-12: libros según la V3 del CEO. En Sumas y Saldos cada columna de un agrupador suma la de sus cuentas de movimiento, sin compensar
-- deudores con acreedores, y se puede pedir el plan entero (p_todas). «Sin fondo» en Sumas, Mayor y Subcuentas son las líneas sin fondo: se pide con
-- el id cero, el mismo que ya vale para «sin vehículo».

create or replace function app.libro_fondo(p_org uuid, p_id uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  v_f app.centro_costo;
begin
  if p_id is null then
    return null;
  end if;
  if p_id = '00000000-0000-0000-0000-000000000000' then
    return jsonb_build_object('id', p_id, 'nombre', 'Sin fondo');
  end if;
  select * into v_f from app.centro_costo f where f.org_id = p_org and f.id = p_id;
  if not found then
    raise exception 'fondo no encontrado' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', v_f.id, 'codigo', v_f.codigo, 'nombre', v_f.nombre);
end $$;

create function pg_temp.parche_libros(p_def text, p_antes text, p_despues text) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception 'la función cambió: revisar la migración de los libros (%)', left(p_antes, 80);
  end if;
  return replace(p_def, p_antes, p_despues);
end $$;

do $mig$
begin
  -- Subcuentas lee las mismas líneas, así que «sin fondo» le llega también.
  execute pg_temp.parche_libros(pg_get_functiondef('app.mayor_lineas(uuid, uuid, uuid, uuid, uuid)'::regprocedure),
    '(p_fondo is null or l.centro_costo_id = p_fondo)', $a$(p_fondo is null or coalesce(l.centro_costo_id, '00000000-0000-0000-0000-000000000000') = p_fondo)$a$);
  execute pg_temp.parche_libros(pg_get_functiondef('public.libro_mayor(uuid, date, date, uuid, int, uuid, uuid)'::regprocedure),
    '(p_fondo is null or m.fondo_id = p_fondo)', $a$(p_fondo is null or coalesce(m.fondo_id, '00000000-0000-0000-0000-000000000000') = p_fondo)$a$);
end $mig$;

drop function pg_temp.parche_libros(text, text, text);

drop function public.sumas_y_saldos(date, date, uuid, int);

create function public.sumas_y_saldos(p_desde date default null, p_hasta date default null, p_fondo uuid default null, p_nivel int default 5, p_todas boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  if p_nivel is null or p_nivel not between 1 and 5 then
    raise exception 'el nivel va de 1 a 5' using errcode = 'P0001';
  end if;
  return (
    with b as (
      select x.cuenta_id, x.ant, x.debe, x.haber
      from (select l.cuenta_id,
                   coalesce(sum(l.debe - l.haber) filter (where a.fecha < v_p[1]), 0) as ant,
                   coalesce(sum(l.debe) filter (where a.fecha >= v_p[1]), 0) as debe,
                   coalesce(sum(l.haber) filter (where a.fecha >= v_p[1]), 0) as haber
            from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
            where l.org_id = v_org and a.fecha <= v_p[2]
              and (p_fondo is null or l.centro_costo_id = p_fondo or l.centro_costo_id is null and p_fondo = '00000000-0000-0000-0000-000000000000')
            group by l.cuenta_id) x
      where x.ant <> 0 or x.debe > 0 or x.haber > 0),
    -- Con p_todas entran además, en cero, las cuentas activas de los planes que rigen en algún día del periodo.
    s as (
      select b.cuenta_id, b.ant, b.debe, b.haber from b
      union all
      select c.id, 0, 0, 0
      from app.cuenta c join app.plan_cuentas p on p.org_id = c.org_id and p.id = c.plan_id
      where p_todas and c.org_id = v_org and c.activa and p.vigente_desde <= v_p[2]
        and not exists (select 1 from app.plan_cuentas q where q.org_id = v_org and q.vigente_desde > p.vigente_desde and q.vigente_desde <= v_p[1])),
    -- Cada cuenta suma a sus ancestros por el prefijo del código (niveles de 1, 2, 3, 5 y 7 dígitos), en su mismo plan y columna por columna.
    r as (
      select anc.id, anc.plan_id, anc.codigo, anc.nombre, anc.nivel, anc.naturaleza, anc.imputable,
             sum(greatest(s.ant, 0)) as ant_deudor, sum(greatest(-s.ant, 0)) as ant_acreedor, sum(s.debe) as debe, sum(s.haber) as haber,
             sum(greatest(s.ant + s.debe - s.haber, 0)) as fin_deudor, sum(greatest(-(s.ant + s.debe - s.haber), 0)) as fin_acreedor
      from s
      join app.cuenta c on c.org_id = v_org and c.id = s.cuenta_id
      cross join lateral unnest(array[1, 2, 3, 5, 7]) with ordinality as t (largo, nivel)
      join app.cuenta anc on anc.org_id = v_org and anc.plan_id = c.plan_id and anc.codigo = left(c.codigo, t.largo)
      where t.nivel <= c.nivel and t.nivel <= p_nivel
      group by anc.id),
    f as (
      select r.*, p.codigo as plan, p.vigente_desde
      from r join app.plan_cuentas p on p.org_id = v_org and p.id = r.plan_id),
    tot as (
      select coalesce(sum(b.debe), 0) as debe, coalesce(sum(b.haber), 0) as haber,
             coalesce(sum(greatest(b.ant, 0)), 0) as ant_deudor, coalesce(sum(greatest(-b.ant, 0)), 0) as ant_acreedor,
             coalesce(sum(greatest(b.ant + b.debe - b.haber, 0)), 0) as fin_deudor, coalesce(sum(greatest(-(b.ant + b.debe - b.haber), 0)), 0) as fin_acreedor
      from b)
    select jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2], 'nivel', p_nivel,
      'fondo', app.libro_fondo(v_org, p_fondo),
      'cuentas', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', f.id, 'plan', f.plan, 'codigo', f.codigo, 'nombre', f.nombre, 'nivel', f.nivel, 'naturaleza', f.naturaleza, 'imputable', f.imputable,
          'ant_deudor', f.ant_deudor, 'ant_acreedor', f.ant_acreedor, 'debe', f.debe, 'haber', f.haber,
          'fin_deudor', f.fin_deudor, 'fin_acreedor', f.fin_acreedor,
          -- Un agrupador puede tener los dos lados: «contrario» solo tiene sentido en la cuenta de movimiento.
          'contrario_ant', f.imputable and case f.naturaleza when 'deudora' then f.ant_acreedor > 0 else f.ant_deudor > 0 end,
          'contrario', f.imputable and case f.naturaleza when 'deudora' then f.fin_acreedor > 0 else f.fin_deudor > 0 end)
          order by f.vigente_desde, f.codigo collate "C")
        from f), '[]'::jsonb),
      'total', (select jsonb_build_object('ant_deudor', t.ant_deudor, 'ant_acreedor', t.ant_acreedor, 'debe', t.debe, 'haber', t.haber,
                                          'fin_deudor', t.fin_deudor, 'fin_acreedor', t.fin_acreedor) from tot t),
      'descuadre', (select t.debe <> t.haber or t.ant_deudor <> t.ant_acreedor or t.fin_deudor <> t.fin_acreedor from tot t),
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2]))
  );
end $$;

revoke all on function public.sumas_y_saldos(date, date, uuid, int, boolean) from public, anon;
grant execute on function public.sumas_y_saldos(date, date, uuid, int, boolean) to authenticated;
