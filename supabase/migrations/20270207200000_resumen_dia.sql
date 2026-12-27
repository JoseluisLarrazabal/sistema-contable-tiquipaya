-- «El día del sindicato» (docs/plan-dia-sindicato.md): la caja de una fecha explicada renglón por renglón y las cifras de ese día. Solo lectura.
-- Saldos: caja_diaria. Ingresos, costos y gastos: la regla de estados_financieros (sin cierre ni traspaso de plan; costos = gasto de código 5) sumada solo
-- sobre el mes: llamarla recorría todo el libro dos o tres veces. La prueba 203 exige que coincidan.
create function public.resumen_dia(p_fecha date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_fecha date;
  v_monedas jsonb;
  v_libros jsonb;
  v_cajas jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  v_fecha := coalesce(p_fecha, v_hoy);
  if not isfinite(v_fecha) or v_fecha > v_hoy then
    raise exception 'la fecha % no es válida o es futura', v_fecha using errcode = 'P0001';
  end if;

  with mov as (
    -- Movimientos de las cajas de efectivo en el día. Lo anulado el mismo día no sale: con su anulación suma cero.
    select o.id, m.caja_id, k.tipo, k.moneda, m.delta,
           case when r.fecha < o.fecha then 'anulacion'
                when coalesce(r.origen, o.origen) = 'apertura' then 'apertura'
                when coalesce(r.origen, o.origen) = 'arqueo_ajuste' then 'arqueo'
                when k2.id is not null then 'traspaso'
                when k.tipo = 'ahorro' and o.persona_id is not null then 'ahorro'
                else 'concepto' end as clase,
           k2.tipo as otra_tipo, k2.moneda as otra_moneda
    from app.caja_movimiento m
    join app.caja k on k.org_id = m.org_id and k.id = m.caja_id and k.tipo <> 'banco'
    join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
    left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
    left join app.caja k2 on k2.org_id = o.org_id and k2.id = case when o.caja_id = m.caja_id then o.caja_destino_id else o.caja_id end
    where m.org_id = v_org and m.fecha = v_fecha
      and r.fecha is distinct from o.fecha
      and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id and x.fecha = o.fecha)),
  linea as (
    select x.id, x.caja_id, x.tipo, x.moneda, x.delta, c.nombre, sign(x.delta) * l.importe as importe
    from mov x
    join app.operacion_linea l on l.org_id = v_org and l.operacion_id = x.id
    join app.concepto c on c.org_id = v_org and c.id = l.concepto_id
    where x.clase = 'concepto'),
  parte as (
    select x.id, x.caja_id, x.tipo, x.moneda,
           case x.clase when 'anulacion' then 'anulacion' when 'ahorro' then 'ahorro' when 'arqueo' then 'cobros' else 'mueve' end as grupo,
           case x.clase
             when 'anulacion' then 'Anulaciones de días anteriores'
             when 'apertura' then 'Saldos de apertura'
             when 'arqueo' then 'Diferencias de arqueo'
             when 'ahorro' then case when x.delta > 0 then 'Ahorros recibidos' else 'Ahorros devueltos' end
             else case when x.otra_tipo = 'banco' then case when x.delta < 0 then 'Depósito al banco' else 'Retiro del banco' end
                       when x.otra_moneda <> x.moneda then 'Cambio de moneda'
                       else 'Traspaso entre cajas' end
           end as texto,
           x.delta as importe, false as concepto
    from mov x where x.clase <> 'concepto'
    union all
    select y.id, y.caja_id, y.tipo, y.moneda, 'cobros', y.nombre, y.importe, true from linea y
    union all
    -- Lo que la caja no movió de las líneas son las retenciones.
    select y.id, y.caja_id, y.tipo, y.moneda, 'cobros', 'Retenciones', y.delta - sum(y.importe), false
    from linea y group by y.id, y.caja_id, y.tipo, y.moneda, y.delta having y.delta <> sum(y.importe)),
  fila as (
    select p.moneda, p.grupo, p.texto, bool_or(p.concepto) as concepto,
           coalesce(sum(p.importe) filter (where p.tipo = 'ingresos'), 0) as general,
           coalesce(sum(p.importe) filter (where p.tipo = 'ahorro'), 0) as ahorro,
           sum(p.importe) as total,
           case when count(distinct p.id) = 1 then min(p.id::text) end as operacion_id,
           case when count(distinct p.caja_id) = 1 then min(p.caja_id::text) end as caja_id
    -- En cobros y pagos, lo que entró y lo que salió de un mismo concepto (venta y compra) van en renglones aparte.
    from parte p group by p.moneda, p.grupo, p.texto, case when p.grupo = 'cobros' then sign(p.importe) end),
  saldo as (
    select c.moneda,
           coalesce(sum(c.saldo_inicial) filter (where c.tipo = 'ingresos'), 0) as ig, coalesce(sum(c.saldo_inicial) filter (where c.tipo = 'ahorro'), 0) as ia,
           coalesce(sum(c.saldo_final) filter (where c.tipo = 'ingresos'), 0) as fg, coalesce(sum(c.saldo_final) filter (where c.tipo = 'ahorro'), 0) as fa
    from public.caja_diaria(v_fecha) c where c.tipo <> 'banco' group by c.moneda),
  -- Lo que subió en bancos y lo que se debe de más a los socios. La carga de saldos iniciales no es un aumento del día.
  sube as (
    select k.moneda, count(*) as n,
           coalesce(sum(m.delta) filter (where k.tipo = 'banco'), 0) as bancos,
           coalesce(sum(m.delta) filter (where k.tipo = 'ahorro' and o.persona_id is not null), 0) as ahorro
    from app.caja_movimiento m
    join app.caja k on k.org_id = m.org_id and k.id = m.caja_id
    join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
    left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
    where m.org_id = v_org and m.fecha = v_fecha and coalesce(r.origen, o.origen) is distinct from 'apertura'
    group by k.moneda),
  mon as (
    select n.moneda from (values ('BOB'), ('USD')) n (moneda)
    where n.moneda = 'BOB'
       or exists (select 1 from saldo s where s.moneda = n.moneda and (s.ig <> 0 or s.ia <> 0 or s.fg <> 0 or s.fa <> 0))
       or exists (select 1 from sube u where u.moneda = n.moneda)
       or exists (select 1 from fila f where f.moneda = n.moneda))
  select jsonb_agg(jsonb_build_object(
           'moneda', n.moneda,
           'inicial', jsonb_build_object('general', coalesce(s.ig, 0), 'ahorro', coalesce(s.ia, 0), 'total', coalesce(s.ig + s.ia, 0)),
           'final', jsonb_build_object('general', coalesce(s.fg, 0), 'ahorro', coalesce(s.fa, 0), 'total', coalesce(s.fg + s.fa, 0)),
           'bancos', coalesce(u.bancos, 0), 'ahorro', coalesce(u.ahorro, 0),
           'filas', coalesce((select jsonb_agg(jsonb_strip_nulls(to_jsonb(f) - 'moneda')
                        order by array_position(array['cobros', 'ahorro', 'mueve', 'anulacion'], f.grupo), f.total < 0, f.texto)
                      from fila f where f.moneda = n.moneda), '[]'::jsonb))
         order by n.moneda)
    into v_monedas
  from mon n left join saldo s on s.moneda = n.moneda left join sube u on u.moneda = n.moneda;

  -- Una sola suma del mes hasta la fecha. Sin caja: lo ganado o gastado ese día que no pasó por ella (banco, crédito, material usado, depreciación).
  select jsonb_build_object(
      'ingresos', coalesce(sum(x.haber) filter (where x.dia and x.clase = 'ingreso'), 0),
      'costos', coalesce(sum(-x.haber) filter (where x.dia and x.clase = 'gasto' and x.codigo like '5%'), 0),
      'gastos', coalesce(sum(-x.haber) filter (where x.dia and x.clase = 'gasto' and x.codigo not like '5%'), 0),
      'excedente', coalesce(sum(x.haber) filter (where x.dia), 0),
      'excedente_mes', coalesce(sum(x.haber), 0),
      'ingresos_sin_caja', coalesce(sum(x.haber) filter (where x.dia and x.clase = 'ingreso' and not x.entro), 0),
      'gastos_sin_caja', coalesce(sum(-x.haber) filter (where x.dia and x.clase = 'gasto' and not x.salio), 0))
    into v_libros
  from (
    select a.fecha = v_fecha as dia, c.clase, c.codigo, l.haber - l.debe as haber,
           coalesce((o.sentido = 'entrada' or o.caja_destino_id is not null)
             and exists (select 1 from app.caja k where k.org_id = v_org and k.id in (o.caja_id, o.caja_destino_id) and k.tipo <> 'banco'), false) as entro,
           coalesce(o.sentido = 'salida' and exists (select 1 from app.caja k where k.org_id = v_org and k.id = o.caja_id and k.tipo <> 'banco'), false) as salio
    from app.asiento a
    join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id
    join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id and c.clase in ('ingreso', 'gasto')
    left join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id
    where a.org_id = v_org and a.fecha between date_trunc('month', v_fecha)::date and v_fecha and a.tipo not in ('cierre', 'traspaso_plan')) x;

  -- Cajas y bancos cuyo saldo al día no es el de su cuenta (varias cajas pueden compartirla).
  with c as (
    select k.cuenta_codigo, k.moneda, string_agg(k.nombre, ', ' order by k.codigo) as nombre,
           coalesce(sum((select sum(m.delta) from app.caja_movimiento m where m.org_id = v_org and m.caja_id = k.id and m.fecha <= v_fecha)), 0) as saldo
    from app.caja k where k.org_id = v_org group by k.cuenta_codigo, k.moneda)
  select coalesce(jsonb_agg(jsonb_build_object('nombre', c.nombre, 'moneda', c.moneda, 'saldo', c.saldo, 'libros', b.libros) order by c.nombre), '[]'::jsonb)
    into v_cajas
  from c
  cross join lateral (
    select coalesce(sum(case when c.moneda = 'BOB' then l.debe - l.haber when l.debe > 0 then l.importe_me else -l.importe_me end), 0) as libros
    from app.cuenta q
    join app.asiento_linea l on l.org_id = q.org_id and l.cuenta_id = q.id
    join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
    where q.org_id = v_org and q.codigo = c.cuenta_codigo and a.fecha <= v_fecha) b
  where b.libros <> c.saldo;

  return jsonb_build_object(
    'fecha', v_fecha, 'hoy', v_hoy,
    'cerrado', exists (select 1 from app.precierre p
                       join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
                       where p.org_id = v_org and p.fecha >= v_fecha),
    -- Lo que obliga a cerrar el día, como en cierre_estado: ni el pase automático al banco ni lo que entra o sale solo del banco.
    'cierra', exists (select 1 from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
                      where o.org_id = v_org and o.fecha = v_fecha and o.origen is distinct from 'cierre_pase'
                        and (k.tipo <> 'banco' or o.caja_destino_id is not null)),
    'movimiento', exists (select 1 from app.operacion o where o.org_id = v_org and o.fecha = v_fecha)
      or exists (select 1 from app.asiento a where a.org_id = v_org and a.fecha = v_fecha),
    'monedas', v_monedas,
    'libros', v_libros,
    'sin_asiento', (select count(*) from app.operacion_pendiente p where p.org_id = v_org and p.fecha = v_fecha),
    'anuladas', (select count(*) from app.operacion x join app.operacion o on o.org_id = x.org_id and o.id = x.revierte_a
                 where x.org_id = v_org and x.fecha = v_fecha and o.fecha = v_fecha),
    'descuadres', v_cajas);
end $$;

revoke execute on function public.resumen_dia(date) from public, anon;
grant execute on function public.resumen_dia(date) to authenticated;
