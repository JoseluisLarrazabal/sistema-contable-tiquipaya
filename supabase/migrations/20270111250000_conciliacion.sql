-- CONC-01 (docs/plan-conciliacion.md): conciliación de los auxiliares con el libro a una fecha de corte. Solo lectura: no guarda ni corrige nada.
-- Cada lado se arma por (cuenta, movimiento, auxiliar) y se cruza: lo que no coincide es la diferencia, con su causa. Movimiento = la operación o,
-- sin operación, el asiento. Auxiliar = el socio en el ahorro y la deuda en las deudas. Cada saldo va con el signo de su grupo (deudas por pagar y
-- ahorro, Haber - Debe; el resto, Debe - Haber), y diferencia = libro - detalle.
-- El detalle no sale del asiento: cajas = app.caja_movimiento; ahorro = lo mismo en las cajas de ahorro y con socio (la regla de ahorro_de_persona);
-- deudas = obligacion_movimiento; materiales = inventario_movimiento, y su saldo es el que guarda la existencia (lo que se ve en Materiales).
-- Único caso tomado del libro: los bolivianos de una deuda en dólares (van a la tasa histórica), salvo el origen en efectivo.
-- «Sin explicar» = diferencia total menos la suma de los movimientos: solo puede salir en materiales, si la existencia guardada no es la suma de los suyos.
create function public.conciliacion(p_corte date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
-- El plan subestima las filas de app.caja_movimiento y elige bucles anidados: sin ellos tarda ~25 % menos con 100.000 líneas.
set enable_nestloop = off
as $$
declare
  c_tope constant int := 20; -- movimientos listados por cuenta
  v_org uuid := app.org_actual();
  v_hoy date;
  v_corte date;
  v_ahorro text[]; -- cuentas de pasivo del ahorro
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  v_corte := coalesce(p_corte, v_hoy);
  if not isfinite(v_corte) then
    raise exception 'la fecha de corte no es válida' using errcode = 'P0001';
  end if;
  if v_corte > v_hoy then
    raise exception 'la fecha de corte no puede ser posterior a hoy' using errcode = 'P0001';
  end if;
  select coalesce(array_agg(x.codigo order by x.codigo), '{}') into v_ahorro
  from (select distinct c.codigo from app.cuenta c where c.org_id = v_org and c.imputable) x
  where app.cuenta_reservada(v_org, x.codigo) = 'ahorro';

  with cta as materialized (
    select distinct on (t.codigo) t.grupo, t.codigo, t.signo
    from (
      select 1 as orden, 'cajas' as grupo, k.cuenta_codigo as codigo, 1 as signo from app.caja k where k.org_id = v_org
      union all
      select 2, 'deudas', d.cuenta_codigo, case d.tipo when 'cobrar' then 1 else -1 end from app.cuenta_deuda d where d.org_id = v_org
      union all
      select 3, 'materiales', e.cuenta_codigo, 1 from app.existencia e where e.org_id = v_org
      union all
      select 4, 'ahorro', u.codigo, -1 from unnest(v_ahorro) u (codigo)) t
    order by t.codigo, t.orden),
  lib as materialized (
    select t.grupo, t.codigo, t.signo, a.id as asiento_id, coalesce(a.operacion_id, a.id) as clave,
           case t.grupo when 'ahorro' then l.persona_id when 'deudas' then l.obligacion_id end as aux,
           a.tipo = 'traspaso_plan' as traspaso,
           sum(t.signo * (l.debe - l.haber)) as bs,
           sum(t.signo * case when l.importe_me is null then 0 when l.debe > 0 then l.importe_me else -l.importe_me end) as me
    from cta t
    join app.cuenta c on c.org_id = v_org and c.codigo = t.codigo
    join app.asiento_linea l on l.org_id = v_org and l.cuenta_id = c.id
    join app.asiento a on a.org_id = v_org and a.id = l.asiento_id
    where a.fecha <= v_corte
    group by t.grupo, t.codigo, t.signo, a.id, 6),
  -- Efecto de cada operación en cada caja, en la moneda de la caja y en Bs (como lo convierte el asiento: línea por línea, salvo con retención).
  caj as materialized (
    select k.cuenta_codigo as codigo, k.tipo, o.id, o.fecha, o.persona_id, m.delta,
           k.moneda = 'USD' as usd, o.revierte_a,
           case when k.moneda = 'BOB' then m.delta
                else sign(m.delta) * case
                  when o.caja_destino_id is null and not exists (select 1 from app.operacion_retencion z where z.org_id = v_org and z.operacion_id = o.id)
                    then (select sum(round(z.importe * o.tc, 2)) from app.operacion_linea z where z.org_id = v_org and z.operacion_id = o.id)
                  else round(abs(m.delta) * o.tc, 2) end
           end as bs
    from app.caja_movimiento m
    join app.caja k on k.org_id = v_org and k.id = m.caja_id
    join app.operacion o on o.org_id = v_org and o.id = m.operacion_id
    where m.org_id = v_org and m.fecha <= v_corte),
  -- Cuenta del ahorro de cada operación: la que usó su asiento y, si no usó ninguna, la de la regla del concepto de ahorro (como la apertura).
  -- Una anulación sin asiento va donde fue su original (su asiento o la regla a su fecha): si no, con la regla cambiada no se emparejan.
  ahc as (select lib.clave, min(lib.codigo) as codigo from lib where lib.grupo = 'ahorro' group by lib.clave),
  aho as (
    select coalesce(la.codigo, lo.codigo, (
             select z.cuenta_codigo from app.concepto k
             join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.sentido = 'entrada' and r.reemplazada_en is null
               and (r.moneda is null or r.moneda = case when j.usd then 'USD' else 'BOB' end)
             join app.regla_linea z on z.org_id = r.org_id and z.regla_id = r.id and z.lado = 'haber' and z.importe = 'total' and z.cuenta_codigo is not null
             where k.org_id = v_org and k.uso = 'ahorro'
             order by r.vigente_desde <= coalesce((select x.fecha from app.operacion x where x.org_id = v_org and x.id = j.revierte_a), j.fecha) desc, (r.moneda is not null) desc, r.vigente_desde desc, z.n limit 1), v_ahorro[1], '') as codigo,
           j.id as clave, j.persona_id as aux, j.delta, j.bs, j.usd
    from caj j
    left join ahc la on la.clave = j.id
    left join ahc lo on lo.clave = j.revierte_a
    where j.tipo = 'ahorro' and j.persona_id is not null),
  -- Movimientos de cada deuda y, aparte, el contrario de cada uno que se anuló (con la operación o el asiento que lo anula).
  deu_mov as (
    select d.id as obligacion_id, d.cuenta_codigo as codigo, d.moneda, v.clave, v.fecha, v.imp, v.tc, v.origen_caja
    from app.obligacion_movimiento m
    join app.obligacion d on d.org_id = v_org and d.id = m.obligacion_id
    left join app.operacion o on o.org_id = v_org and o.id = m.operacion_id
    left join app.asiento a on a.org_id = v_org and a.id = m.asiento_id
    cross join lateral (select case m.clase when 'origen' then m.importe else -m.importe end as imp) s
    cross join lateral (
      select coalesce(o.id, a.id) as clave, coalesce(o.fecha, a.fecha) as fecha, s.imp, o.tc, m.clase = 'origen' and o.id is not null as origen_caja
      union all
      select r.id, r.fecha, -s.imp, r.tc, m.clase = 'origen' from app.operacion r where r.org_id = v_org and r.revierte_a = m.operacion_id
      union all
      select r.id, r.fecha, -s.imp, null, false from app.asiento r where r.org_id = v_org and r.revierte_a = m.asiento_id) v
    where m.org_id = v_org and v.fecha <= v_corte),
  deu as (
    select e.codigo, e.clave, e.obligacion_id as aux,
           case when e.moneda = 'BOB' then e.imp
                when e.origen_caja then round(e.imp * e.tc, 2)
                else coalesce(
                  (select sum(t.signo * (l.debe - l.haber)) from app.asiento a
                   join app.asiento_linea l on l.org_id = v_org and l.asiento_id = a.id and l.obligacion_id = e.obligacion_id
                   join cta t on t.codigo = e.codigo
                   where a.org_id = v_org and (a.operacion_id = e.clave or a.id = e.clave)),
                  round(e.imp * e.tc, 2), 0) end as bs,
           case when e.moneda = 'USD' then e.imp else 0 end as me
    from deu_mov e),
  inv as materialized (
    select e.cuenta_codigo as codigo, coalesce(m.operacion_id, m.asiento_id) as clave, coalesce(o.fecha, a.fecha) as fecha, m.valor
    from app.inventario_movimiento m
    join app.existencia e on e.org_id = v_org and e.id = m.existencia_id
    left join app.operacion o on o.org_id = v_org and o.id = m.operacion_id
    left join app.asiento a on a.org_id = v_org and a.id = m.asiento_id
    where m.org_id = v_org),
  det as (
    select 'cajas'::text as grupo, j.codigo, j.id as clave, null::uuid as aux, j.bs, case when j.usd then j.delta else 0 end as me from caj j
    union all
    select 'ahorro', h.codigo, h.clave, h.aux, h.bs,
           case when h.usd and exists (select 1 from app.cuenta c where c.org_id = v_org and c.codigo = h.codigo and c.moneda = 'USD') then h.delta else 0 end
    from aho h
    union all
    select 'deudas', d.codigo, d.clave, d.aux, d.bs, d.me from deu d
    union all
    select 'materiales', i.codigo, i.clave, null, i.valor, 0 from inv i where i.fecha <= v_corte),
  todo as (
    select l.grupo, l.codigo, l.clave, l.aux, 'L' as lado, l.bs, l.me from lib l
    union all
    select d.grupo, d.codigo, d.clave, d.aux, 'D', d.bs, d.me from det d
    union all
    -- Un traspaso de plan vale en los dos lados si, para cada socio o deuda, no saca saldo del grupo ni en Bs ni en moneda extranjera.
    select x.grupo, x.codigo, x.clave, x.aux, 'D', x.bs, x.me from (
      select l.*, sum(l.signo * l.bs) over w as neto, sum(l.signo * l.me) over w as neto_me
      from lib l where l.traspaso window w as (partition by l.grupo, l.asiento_id, l.aux)) x
    where x.neto = 0 and x.neto_me = 0),
  par as materialized (
    select t.grupo, t.codigo, t.clave, t.aux,
           coalesce(sum(t.bs) filter (where t.lado = 'L'), 0) as lbs, coalesce(sum(t.bs) filter (where t.lado = 'D'), 0) as dbs,
           coalesce(sum(t.me) filter (where t.lado = 'L'), 0) as lme, coalesce(sum(t.me) filter (where t.lado = 'D'), 0) as dme,
           count(*) filter (where t.lado = 'L') as nl, count(*) filter (where t.lado = 'D') as nd
    from todo t group by t.grupo, t.codigo, t.clave, t.aux),
  -- Saldo del detalle en materiales: el guardado en la existencia, quitando lo posterior al corte.
  exi as (
    select x.codigo, sum(x.valor) as saldo from (
      select e.cuenta_codigo as codigo, e.valor from app.existencia e where e.org_id = v_org
      union all
      select i.codigo, -i.valor from inv i where i.fecha > v_corte) x
    group by x.codigo),
  -- Solo lo que no coincide: en un libro cuadrado esto queda vacío y lo que sigue no cuesta nada.
  des as materialized (select p.* from par p where p.lbs <> p.dbs or p.lme <> p.dme),
  -- Un movimiento y su anulación que juntos no dejan diferencia (anulado en los dos lados, o que en un lado no llegó ni uno ni otro) no se listan.
  anulados as (
    select x.grupo, x.codigo, x.aux, v.clave
    from des x
    left join app.operacion o on o.org_id = v_org and o.id = x.clave
    left join app.asiento r on r.org_id = v_org and r.id = x.clave and r.operacion_id is null
    join des y on y.grupo = x.grupo and y.codigo = x.codigo and y.clave = coalesce(o.revierte_a, r.revierte_a) and y.aux is not distinct from x.aux
    cross join lateral (values (x.clave), (y.clave)) v (clave)
    where x.lbs - x.dbs = y.dbs - y.lbs and x.lme - x.dme = y.dme - y.lme),
  dif as materialized (
    select p.*, o.id as operacion_id, coalesce(ao.id, a.id) as asiento_id, coalesce(ao.numero, a.numero) as asiento, coalesce(o.fecha, a.fecha) as fecha, o.serie, o.numero,
           case
             when o.id is not null and ao.id is null then case when o.revierte_a is null then 'sin_asiento' else 'anulacion' end
             when (p.nl = 0 or p.nd = 0) and coalesce(o.revierte_a, a.revierte_a) is not null then 'anulacion'
             when p.nd = 0 then case when p.grupo = 'ahorro' and p.aux is null then 'sin_socio'
                                     when p.grupo = 'deudas' and p.aux is null then 'sin_deuda' else 'solo_libro' end
             when p.nl = 0 then 'sin_linea'
             else 'importe' end as causa
    from des p
    left join app.operacion o on o.org_id = v_org and o.id = p.clave
    -- Dos cruces y no un OR: así los dos usan índice.
    left join app.asiento ao on ao.org_id = v_org and ao.operacion_id = o.id
    left join app.asiento a on a.org_id = v_org and a.id = p.clave and o.id is null
    where not exists (select 1 from anulados z where z.grupo = p.grupo and z.codigo = p.codigo and z.clave = p.clave
                        and z.aux is not distinct from p.aux)),
  ord as (
    select d.*, row_number() over (partition by d.grupo, d.codigo
             order by d.causa = 'sin_asiento', d.fecha desc, d.numero desc, d.asiento desc, d.clave, d.aux) as pos
    from dif d),
  sal as (
    select p.grupo, p.codigo, sum(p.lbs) as libro, sum(p.dbs) as detalle, sum(p.lme) as libro_me, sum(p.dme) as detalle_me
    from par p group by p.grupo, p.codigo),
  cue as (
    select t.grupo, t.codigo, t.signo, c.id as cuenta_id, coalesce(c.nombre, 'Sin cuenta configurada') as nombre, coalesce(c.moneda, 'BOB') as moneda,
           coalesce(s.libro, 0) as libro,
           case when t.grupo = 'materiales' then coalesce(x.saldo, 0) else coalesce(s.detalle, 0) end as detalle,
           coalesce(s.libro_me, 0) as libro_me, coalesce(s.detalle_me, 0) as detalle_me,
           coalesce(o.causas, 0) as causas, coalesce(o.explicado, 0) as explicado, coalesce(o.explicado_me, 0) as explicado_me
    from (select cta.grupo, cta.codigo, cta.signo from cta
          union all
          -- Lo que cae en una cuenta que no está en el plan o no es imputable (la regla del ahorro apunta mal) también se muestra.
          select sal.grupo, sal.codigo, -1 from sal where not exists (select 1 from cta where cta.grupo = sal.grupo and cta.codigo = sal.codigo)) t
    left join sal s on s.grupo = t.grupo and s.codigo = t.codigo
    left join exi x on t.grupo = 'materiales' and x.codigo = t.codigo
    left join (select d.grupo, d.codigo, count(*) as causas, sum(d.lbs - d.dbs) as explicado, sum(d.lme - d.dme) as explicado_me
               from dif d group by d.grupo, d.codigo) o on o.grupo = t.grupo and o.codigo = t.codigo
    -- El nombre y la moneda, de la versión del plan que regía al corte.
    left join lateral (
      select c.id, c.nombre, c.moneda from app.cuenta c join app.plan_cuentas p on p.org_id = v_org and p.id = c.plan_id
      where c.org_id = v_org and c.codigo = t.codigo and p.vigente_desde is not null
      order by p.vigente_desde <= v_corte desc, p.vigente_desde desc limit 1) c on true
    where s.codigo is not null or coalesce(x.saldo, 0) <> 0),
  fin as (
    select c.*, c.libro - c.detalle as diferencia, c.libro_me - c.detalle_me as diferencia_me,
           c.libro - c.detalle - c.explicado as sin_explicar, c.libro_me - c.detalle_me - c.explicado_me as sin_explicar_me
    from cue c),
  lis as (
    select d.grupo, d.codigo, sum(d.lbs - d.dbs) as importe, sum(d.lme - d.dme) as importe_me,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'causa', d.causa, 'fecha', d.fecha, 'recibo', app.recibo_ref(d.serie, d.numero, d.fecha, v_hoy), 'asiento', d.asiento,
             'operacion_id', d.operacion_id, 'asiento_id', d.asiento_id,
             'cuenta_id', coalesce((select l.cuenta_id from app.asiento_linea l join app.cuenta c on c.org_id = v_org and c.id = l.cuenta_id and c.codigo = d.codigo
                                    where l.org_id = v_org and l.asiento_id = d.asiento_id limit 1), f.cuenta_id),
             'libro', d.lbs, 'detalle', d.dbs, 'importe', d.lbs - d.dbs,
             'libro_me', case when f.moneda = 'USD' then d.lme end, 'detalle_me', case when f.moneda = 'USD' then d.dme end,
             'importe_me', case when f.moneda = 'USD' then d.lme - d.dme end,
             'persona', case d.grupo
               when 'ahorro' then (select p.nombre from app.persona p where p.org_id = v_org and p.id = d.aux)
               when 'deudas' then (select p.nombre from app.obligacion b join app.persona p on p.org_id = v_org and p.id = b.persona_id
                                   where b.org_id = v_org and b.id = d.aux)
               else (select p.nombre from app.operacion o join app.persona p on p.org_id = v_org and p.id = o.persona_id
                     where o.org_id = v_org and o.id = d.operacion_id) end,
             'obligacion_id', case when d.grupo = 'deudas' then d.aux end,
             'deuda', case when d.grupo = 'deudas' then (select b.codigo from app.obligacion b where b.org_id = v_org and b.id = d.aux) end,
             'articulo', art.codigo, 'articulos', art.nombres,
             'caja_id', caja.id, 'caja', caja.nombre)) order by d.pos) as movimientos
    from ord d
    join fin f on f.grupo = d.grupo and f.codigo = d.codigo
    left join lateral (
      select min(k.codigo) as codigo, string_agg(distinct k.nombre, ', ') as nombres
      from app.inventario_movimiento m
      join app.existencia e on e.org_id = v_org and e.id = m.existencia_id and e.cuenta_codigo = d.codigo
      join app.concepto k on k.org_id = v_org and k.id = e.concepto_id
      where d.grupo = 'materiales' and m.org_id = v_org and (m.operacion_id = d.operacion_id or m.asiento_id = d.asiento_id)) art on true
    left join lateral (
      select k.id, k.nombre from app.operacion o join app.caja k on k.org_id = v_org and k.id in (o.caja_id, o.caja_destino_id) and k.cuenta_codigo = d.codigo
      where d.grupo = 'cajas' and o.org_id = v_org and o.id = d.operacion_id limit 1) caja on true
    where d.pos <= c_tope
    group by d.grupo, d.codigo),
  res as (
    select f.grupo, f.codigo,
           f.diferencia = 0 and f.diferencia_me = 0 and f.causas = 0 and f.sin_explicar = 0 and f.sin_explicar_me = 0 as coincide,
           jsonb_strip_nulls(jsonb_build_object(
             'codigo', f.codigo, 'nombre', f.nombre, 'moneda', f.moneda, 'cuenta_id', f.cuenta_id,
             'libro', f.libro, 'detalle', f.detalle, 'diferencia', f.diferencia,
             'libro_me', case when f.moneda = 'USD' then f.libro_me end, 'detalle_me', case when f.moneda = 'USD' then f.detalle_me end,
             'diferencia_me', case when f.moneda = 'USD' then f.diferencia_me end,
             'coincide', f.diferencia = 0 and f.diferencia_me = 0 and f.causas = 0 and f.sin_explicar = 0 and f.sin_explicar_me = 0,
             'explicado', f.explicado, 'sin_explicar', f.sin_explicar,
             'explicado_me', case when f.moneda = 'USD' then f.explicado_me end, 'sin_explicar_me', case when f.moneda = 'USD' then f.sin_explicar_me end,
             'causas', f.causas, 'movimientos', coalesce(l.movimientos, '[]'::jsonb),
             'faltan', greatest(f.causas - c_tope, 0),
             'faltan_importe', f.explicado - coalesce(l.importe, 0),
             'faltan_importe_me', case when f.moneda = 'USD' then f.explicado_me - coalesce(l.importe_me, 0) end)) as j
    from fin f left join lis l on l.grupo = f.grupo and l.codigo = f.codigo)
  select jsonb_build_object(
    'corte', v_corte,
    'cuentas', (select count(*) from res),
    'diferencias', (select count(*) from res where not res.coincide),
    'grupos', (select coalesce(jsonb_agg(jsonb_build_object('grupo', g.grupo, 'cuentas', g.cuentas) order by g.orden), '[]'::jsonb)
               from (select r.grupo, array_position(array['ahorro', 'deudas', 'materiales', 'cajas'], r.grupo) as orden,
                            jsonb_agg(r.j order by r.codigo collate "C") as cuentas
                     from res r group by r.grupo) g))
  into v_res;
  return v_res;
end $$;

revoke execute on function public.conciliacion(date) from public, anon;
grant execute on function public.conciliacion(date) to authenticated;
