-- CXC-07: Mayor contable de cada deudor. Filtro opcional por persona en el Libro Mayor.
-- No crea cuentas: filtra las líneas de la cuenta por app.asiento_linea.persona_id.
-- Los saldos salen de las líneas del libro, no de la suma de las deudas.

create or replace view public.v_cuentas_deuda with (security_invoker = true) as
  select d.cuenta_codigo, d.tipo, c.nombre, c.moneda, d.created_at, c.id as cuenta_id
  from app.cuenta_deuda d
  join app.org o on o.id = d.org_id
  left join app.cuenta c on c.org_id = d.org_id and c.codigo = d.cuenta_codigo
    and c.plan_id = (select p.id from app.plan_cuentas p where p.org_id = d.org_id and p.vigente_desde <= (now() at time zone o.zona_horaria)::date
                     order by p.vigente_desde desc limit 1);
revoke all on public.v_cuentas_deuda from public, anon, authenticated;
grant select on public.v_cuentas_deuda to authenticated;

create function app.libro_mayor_movs_p(p_org uuid, p_cuenta uuid, p_desde date, p_hasta date, p_fondo uuid, p_persona uuid)
returns table (asiento_id uuid, numero bigint, fecha date, tipo app.tipo_asiento, glosa_asiento text, operacion_id uuid, revierte_a uuid, n int, es_debe boolean,
               persona_id uuid, tc numeric, glosa text, debe numeric, haber numeric, importe_me numeric, fid uuid, nf bigint, sin_f boolean)
language sql stable set search_path = ''
as $$
  select a.id, a.numero, a.fecha, a.tipo, a.glosa, a.operacion_id, a.revierte_a, min(l.n), l.debe > 0, l.persona_id, l.tc, l.glosa,
         sum(l.debe), sum(l.haber), sum(l.importe_me), min(l.centro_costo_id::text)::uuid, count(distinct l.centro_costo_id), bool_or(l.centro_costo_id is null)
  from app.asiento_linea l
  join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  where l.org_id = p_org and l.cuenta_id = p_cuenta and a.fecha between p_desde and p_hasta
    and (p_fondo is null or l.centro_costo_id = p_fondo)
    and (p_persona is null or l.persona_id = p_persona)
  group by a.id, l.debe > 0, l.persona_id, l.tc, l.glosa
$$;
revoke execute on function app.libro_mayor_movs_p(uuid, uuid, date, date, uuid, uuid) from public, anon, authenticated;

drop function if exists public.libro_mayor(uuid, date, date, uuid, int);

create function public.libro_mayor(p_cuenta uuid, p_desde date default null, p_hasta date default null, p_fondo uuid default null, p_tope int default null, p_persona uuid default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_c app.cuenta;
  v_plan text;
  v_sg int;
  v_ant numeric;
  v_fondo jsonb;
  v_n bigint;
  v_debe numeric;
  v_haber numeric;
  v_per text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_cuenta is null then
    raise exception 'elige la cuenta del libro mayor' using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c where c.org_id = v_org and c.id = p_cuenta;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if not v_c.imputable then
    raise exception 'la cuenta % no es imputable: no recibe movimientos, mira sus subtotales en Sumas y Saldos', v_c.codigo using errcode = 'P0001';
  end if;
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  if p_tope is not null and p_tope < 1 then
    raise exception 'el tope es de 1 en adelante' using errcode = 'P0001';
  end if;
  v_fondo := app.libro_fondo(v_org, p_fondo);
  if p_persona is not null then
    select p.nombre into v_per from app.persona p where p.org_id = v_org and p.id = p_persona;
    if not found then
      raise exception 'persona no encontrada' using errcode = 'P0002';
    end if;
  end if;
  select p.codigo into v_plan from app.plan_cuentas p where p.org_id = v_org and p.id = v_c.plan_id;
  v_sg := case v_c.naturaleza when 'deudora' then 1 else -1 end;
  select coalesce(sum(l.debe - l.haber), 0) into v_ant
  from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  where l.org_id = v_org and l.cuenta_id = p_cuenta and a.fecha < v_p[1]
    and (p_fondo is null or l.centro_costo_id = p_fondo)
    and (p_persona is null or l.persona_id = p_persona);
  if p_tope is not null then
    select count(*), coalesce(sum(m.debe), 0), coalesce(sum(m.haber), 0) into v_n, v_debe, v_haber
    from app.libro_mayor_movs_p(v_org, p_cuenta, v_p[1], v_p[2], p_fondo, p_persona) m;
    if v_n > p_tope then
      return jsonb_strip_nulls(jsonb_build_object(
        'desde', v_p[1], 'hasta', v_p[2],
        'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza, 'moneda', v_c.moneda, 'plan', v_plan),
        'fondo', v_fondo, 'persona', case when p_persona is not null then jsonb_build_object('id', p_persona, 'nombre', v_per) end,
        'saldo_anterior', v_ant * v_sg, 'excede', true, 'filas', v_n, 'movimientos', '[]'::jsonb,
        'total', jsonb_build_object('movimientos', v_n, 'debe', v_debe, 'haber', v_haber), 'saldo_final', (v_ant + v_debe - v_haber) * v_sg,
        'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])));
    end if;
  end if;
  return (
    with m as (
      select g.*, (v_ant + sum(g.debe - g.haber) over (order by g.fecha, g.numero, g.n rows unbounded preceding)) * v_sg as saldo
      from app.libro_mayor_movs_p(v_org, p_cuenta, v_p[1], v_p[2], p_fondo, p_persona) g),
    t as (select count(*) as n, coalesce(sum(m.debe), 0) as debe, coalesce(sum(m.haber), 0) as haber from m)
    select jsonb_strip_nulls(jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2],
      'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza, 'moneda', v_c.moneda, 'plan', v_plan),
      'fondo', v_fondo, 'persona', case when p_persona is not null then jsonb_build_object('id', p_persona, 'nombre', v_per) end,
      'saldo_anterior', v_ant * v_sg,
      'movimientos', coalesce((
        select jsonb_agg(jsonb_build_object(
          'fecha', m.fecha, 'numero', m.numero, 'asiento_id', m.asiento_id, 'tipo', m.tipo, 'glosa', coalesce(m.glosa, m.glosa_asiento),
          'recibo', case when o.id is not null then app.recibo_texto(o.serie, o.numero) end,
          'revierte', case when extract(year from r.fecha) <> extract(year from m.fecha) then to_jsonb(r.numero || ' de ' || extract(year from r.fecha)) else to_jsonb(r.numero) end,
          'revertido_por', case when extract(year from rv.fecha) <> extract(year from m.fecha) then to_jsonb(rv.numero || ' de ' || extract(year from rv.fecha)) else to_jsonb(rv.numero) end, 'fondo', app.libro_fondo_texto(f.codigo, m.nf, m.sin_f), 'persona', pe.nombre,
          'importe_me', m.importe_me, 'tc', m.tc, 'debe', m.debe, 'haber', m.haber, 'saldo', m.saldo) order by m.fecha, m.numero, m.n)
        from m
        left join app.centro_costo f on f.org_id = v_org and f.id = m.fid
        left join app.persona pe on pe.org_id = v_org and pe.id = m.persona_id
        left join app.operacion o on o.org_id = v_org and o.id = m.operacion_id
        left join app.asiento r on r.org_id = v_org and r.id = m.revierte_a
        left join app.asiento rv on rv.org_id = v_org and rv.revierte_a = m.asiento_id), '[]'::jsonb),
      'total', (select jsonb_build_object('movimientos', t.n, 'debe', t.debe, 'haber', t.haber) from t),
      'saldo_final', (select (v_ant + t.debe - t.haber) * v_sg from t),
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])))
  );
end $$;

revoke execute on function public.libro_mayor(uuid, date, date, uuid, int, uuid) from public, anon;
grant execute on function public.libro_mayor(uuid, date, date, uuid, int, uuid) to authenticated;
