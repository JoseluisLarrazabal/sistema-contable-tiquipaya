-- CC-02: informe económico a las bases, por lo cobrado y lo pagado (docs/plan-informe-bases.md). Solo lectura.
create function public.informe_bases(p_desde date default null, p_hasta date default null, p_detalle boolean default false, p_tope int default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  return (
    with cta as materialized (
      select c.id, k.codigo as caja
      from app.caja k join app.cuenta c on c.org_id = v_org and c.codigo = k.cuenta_codigo
      where k.org_id = v_org),
    -- Líneas de caja hasta el final del periodo. Una apertura es saldo anterior aunque su fecha caiga dentro.
    caj as materialized (
      select l.asiento_id, l.n, cta.caja, a.fecha, a.tipo, a.revierte_a, l.debe - l.haber as bs,
             case when l.debe > 0 then coalesce(l.importe_me, 0) else -coalesce(l.importe_me, 0) end as me,
             a.fecha < v_p[1] or coalesce(r.tipo, a.tipo) = 'apertura' or coalesce(ro.origen, o.origen, '') = 'apertura' as antes
      from cta
      join app.asiento_linea l on l.org_id = v_org and l.cuenta_id = cta.id
      join app.asiento a on a.org_id = v_org and a.id = l.asiento_id
      left join app.asiento r on r.org_id = v_org and r.id = a.revierte_a
      left join app.operacion o on o.org_id = v_org and o.id = a.operacion_id
      left join app.operacion ro on ro.org_id = v_org and ro.id = o.revierte_a
      where a.fecha <= v_p[2]),
    -- De dónde nació cada deuda: en caja (dinero entregado o recibido) o por un asiento (compra a crédito, multa, hojas atrasadas).
    ori as materialized (
      select distinct on (m.obligacion_id) m.obligacion_id, m.operacion_id is not null as en_caja,
             case when a.tipo <> 'apertura' then m.asiento_id end as asiento_id
      from app.obligacion_movimiento m left join app.asiento a on a.org_id = v_org and a.id = m.asiento_id
      where m.org_id = v_org and m.clase = 'origen'
      order by m.obligacion_id, m.created_at),
    asi as materialized (
      select a.id, a.numero, a.fecha, a.glosa, a.operacion_id
      from app.asiento a
      left join app.asiento r on r.org_id = v_org and r.id = a.revierte_a
      where a.org_id = v_org and a.fecha between v_p[1] and v_p[2] and coalesce(r.tipo, a.tipo) not in ('apertura', 'cierre', 'traspaso_plan')
        -- Un movimiento y su anulación dentro del periodo no se cuentan ni se listan.
        and not (a.revierte_a is not null and r.fecha >= v_p[1])
        and not exists (select 1 from app.asiento x where x.org_id = v_org and x.revierte_a = a.id and x.fecha <= v_p[2])
        and not exists (select 1 from caj where caj.asiento_id = a.id and caj.antes)
        and (exists (select 1 from caj where caj.asiento_id = a.id)
             -- Rendir dinero, o condonar el que salió de caja: no la mueve, pero dice en qué se gastó. Condonar una deuda que no salió de caja
             -- no es dinero. La glosa la escribe rendir_condonar_obligacion y el libro no se edita.
             or exists (select 1 from app.asiento_linea l join ori on ori.obligacion_id = l.obligacion_id and ori.en_caja
                        where l.org_id = v_org and l.asiento_id = a.id)
             or coalesce(r.glosa, a.glosa) like 'Rendición de %'
                and exists (select 1 from app.asiento_linea l where l.org_id = v_org and l.asiento_id = a.id and l.obligacion_id is not null))),
    lin as materialized (
      select asi.id as asiento_id, l.n, l.cuenta_id, l.centro_costo_id, l.persona_id, l.obligacion_id, l.haber - l.debe as bs
      from asi join app.asiento_linea l on l.org_id = v_org and l.asiento_id = asi.id
      left join app.regla_linea rl on rl.org_id = v_org and rl.id = l.regla_linea_id
      -- En lista y no con not exists: con pocas cuentas, Postgres estimaba una sola línea y cruzaba todo contra todo (minutos con 60.000 asientos).
      where l.cuenta_id <> all (array(select cta.id from cta))
        and rl.importe is distinct from 'costo'), -- el costo de lo vendido no es dinero
    -- Lo que originó cada deuda nacida por asiento, para llevar el cobro o el pago a su cuenta y su fondo.
    raiz as materialized (
      select d.obligacion_id, x.n, x.cuenta_id, x.centro_costo_id,
             sum(x.haber - x.debe) over (partition by d.obligacion_id order by x.n) as hasta,
             sum(x.haber - x.debe) over (partition by d.obligacion_id order by x.n) - (x.haber - x.debe) as desde,
             sum(x.haber - x.debe) over (partition by d.obligacion_id) as total
      from (select distinct lin.obligacion_id from lin where lin.obligacion_id is not null) d
      join ori on ori.obligacion_id = d.obligacion_id and ori.asiento_id is not null
      join app.asiento_linea x on x.org_id = v_org and x.asiento_id = ori.asiento_id and x.obligacion_id is null
      -- Contra patrimonio es una deuda anterior al sistema: su cobro no es ingreso y se queda en la cuenta de la deuda.
      join app.cuenta xc on xc.org_id = v_org and xc.id = x.cuenta_id and xc.clase <> 'patrimonio'),
    mov as materialized (
      select lin.asiento_id, lin.cuenta_id, lin.centro_costo_id, lin.persona_id, lin.bs
      from lin where not exists (select 1 from raiz where raiz.obligacion_id = lin.obligacion_id and raiz.total <> 0)
      union all
      -- Redondeo acumulado: las partes suman siempre lo cobrado.
      select lin.asiento_id, raiz.cuenta_id, raiz.centro_costo_id, lin.persona_id,
             round(lin.bs * raiz.hasta / raiz.total, 2) - round(lin.bs * raiz.desde / raiz.total, 2)
      from lin join raiz on raiz.obligacion_id = lin.obligacion_id and raiz.total <> 0),
    -- Nombre y rubro de cada código: los de la última versión del plan vigente en el periodo. El rubro es el grupo de nivel 4 («Frecuencias»), que se entiende sin saber
    -- contabilidad; el de los estados financieros junta hojas, frecuencias y trámites. Sin ese grupo, la propia cuenta.
    cod as (
      select distinct on (c.codigo) c.codigo, c.nombre, coalesce(g.nombre, c.nombre) as rubro,
             case c.clase when 'ingreso' then 'ingresos' when 'gasto' then 'egresos' else 'otros' end as seccion
      from app.cuenta c join app.plan_cuentas p on p.org_id = v_org and p.id = c.plan_id
      left join app.cuenta g on g.org_id = v_org and g.plan_id = c.plan_id and length(c.codigo) = 7 and g.codigo = left(c.codigo, 5) and not g.imputable
      where c.org_id = v_org and p.vigente_desde <= v_p[2] -- un plan posterior no cambia un informe ya presentado
      order by c.codigo, p.vigente_desde desc),
    m as materialized (
      select cod.seccion, cod.rubro, cod.codigo, cod.nombre, mov.asiento_id, mov.centro_costo_id, mov.persona_id,
             case cod.seccion when 'egresos' then -mov.bs else mov.bs end as bs
      from mov join app.cuenta c on c.org_id = v_org and c.id = mov.cuenta_id join cod on cod.codigo = c.codigo
      where mov.bs <> 0),
    cue as (
      select m.seccion, m.rubro, m.codigo, m.nombre, sum(m.bs) as bs,
             coalesce(sum(m.bs) filter (where m.bs > 0), 0) as entra, coalesce(-sum(m.bs) filter (where m.bs < 0), 0) as sale
      from m group by m.seccion, m.rubro, m.codigo, m.nombre),
    doc as (
      select m.codigo, m.asiento_id, sum(m.bs) as bs,
             case when count(distinct m.centro_costo_id) = 1 then min(m.centro_costo_id::text)::uuid end as fondo_id,
             count(distinct m.centro_costo_id) > 1 as repartido, min(m.persona_id::text)::uuid as persona_id
      from m where p_detalle group by m.codigo, m.asiento_id having sum(m.bs) <> 0),
    filas as (select count(*) as n from doc),
    -- Pasivos pagados o cobrados aquí cuyo gasto o ingreso se registró aparte con un asiento sin caja y sin deuda (sueldos por pagar): el informe
    -- no puede llevarlos a su gasto, y lo avisa.
    aju as materialized (
      select l.asiento_id, c.codigo, c.clase
      from app.asiento a
      join app.asiento_linea l on l.org_id = v_org and l.asiento_id = a.id and l.obligacion_id is null
      join app.cuenta c on c.org_id = v_org and c.id = l.cuenta_id and c.clase in ('pasivo', 'ingreso', 'gasto')
      where a.org_id = v_org and a.tipo = 'ajuste' and a.operacion_id is null and a.fecha <= v_p[2]),
    dev as (
      select cue.codigo, cue.nombre from cue
      where cue.seccion = 'otros' and cue.codigo in (
        select p.codigo from aju p where p.clase = 'pasivo' and p.asiento_id in (select g.asiento_id from aju g where g.clase <> 'pasivo'))),
    det as (
      select doc.codigo, jsonb_agg(jsonb_build_object(
               'fecha', asi.fecha, 'asiento', asi.numero, 'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy),
               'persona', coalesce(od.beneficiario, oo.beneficiario, p.nombre), 'glosa', concat_ws(' · ', coalesce(od.glosa, asi.glosa), ren.comprobante), 'fondo', case when doc.repartido then 'Varios' else f.codigo end, 'bs', doc.bs)
               order by asi.fecha, asi.numero) as docs
      from doc
      join asi on asi.id = doc.asiento_id
      left join app.operacion o on o.org_id = v_org and o.id = asi.operacion_id
      left join app.operacion_detalle od on od.org_id = v_org and od.operacion_id = o.id
      left join app.operacion_detalle oo on oo.org_id = v_org and oo.operacion_id = o.revierte_a -- una anulación, el de lo que anula
      -- Una rendición no tiene operación: quién rindió está en la línea de la deuda, y el comprobante en la del gasto.
      left join lateral (
        select min(l.persona_id::text)::uuid as persona_id, string_agg(l.glosa, ', ' order by l.n) filter (where c.codigo = doc.codigo and l.obligacion_id is null) as comprobante
        from app.asiento_linea l join app.cuenta c on c.org_id = v_org and c.id = l.cuenta_id
        where asi.operacion_id is null and l.org_id = v_org and l.asiento_id = asi.id) ren on true
      left join app.persona p on p.org_id = v_org and p.id = coalesce(o.persona_id, doc.persona_id, ren.persona_id)
      left join app.centro_costo f on f.org_id = v_org and f.id = doc.fondo_id
      where (select n from filas) <= coalesce(p_tope, 2147483647)
      group by doc.codigo),
    fon as (
      select f.codigo, coalesce(f.nombre, 'Sin fondo') as nombre,
             coalesce(sum(m.bs) filter (where m.seccion = 'ingresos'), 0) as ingresos, coalesce(sum(m.bs) filter (where m.seccion = 'egresos'), 0) as egresos
      from m left join app.centro_costo f on f.org_id = v_org and f.id = m.centro_costo_id
      where m.seccion <> 'otros' group by f.codigo, f.nombre),
    sal as (
      select k.codigo, k.nombre, k.tipo, k.moneda, k.tipo = 'ahorro' or coalesce(k.uso, '') = 'ahorro' as ahorro,
             coalesce(sum(caj.bs) filter (where caj.antes), 0) as antes, coalesce(sum(caj.bs), 0) as final,
             coalesce(sum(caj.me) filter (where caj.antes), 0) as antes_me, coalesce(sum(caj.me), 0) as final_me
      from app.caja k left join caj on caj.caja = k.codigo
      where k.org_id = v_org group by k.id),
    -- De una caja a otra o al banco: no cambia el total.
    tra as (
      select h.caja as de, d.caja as a, count(*) as cantidad, sum(least(d.bs, -h.bs)) as bs
      from asi join caj d on d.asiento_id = asi.id and d.bs > 0 join caj h on h.asiento_id = asi.id and h.bs < 0
      group by h.caja, d.caja),
    tot as (
      select (select coalesce(sum(sal.antes), 0) from sal) as antes, (select coalesce(sum(sal.final), 0) from sal) as final,
             coalesce(sum(cue.bs) filter (where cue.seccion = 'ingresos'), 0) as ingresos,
             coalesce(sum(cue.bs) filter (where cue.seccion = 'egresos'), 0) as egresos,
             coalesce(sum(cue.bs) filter (where cue.seccion = 'otros'), 0) as otros
      from cue)
    select jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2],
      'total', jsonb_build_object('antes', t.antes, 'ingresos', t.ingresos, 'egresos', t.egresos, 'otros', t.otros, 'final', t.final,
                                  'diferencia', t.final - (t.antes + t.ingresos - t.egresos + t.otros)),
      'cuentas', coalesce((select jsonb_agg(jsonb_build_object('seccion', c.seccion, 'rubro', c.rubro, 'codigo', c.codigo, 'nombre', c.nombre,
                             'bs', c.bs, 'entra', c.entra, 'sale', c.sale, 'docs', det.docs)
                             order by c.codigo collate "C")
                           from cue c left join det on det.codigo = c.codigo), '[]'::jsonb),
      'fondos', coalesce((select jsonb_agg(jsonb_build_object('codigo', f.codigo, 'nombre', f.nombre, 'ingresos', f.ingresos, 'egresos', f.egresos,
                            'resultado', f.ingresos - f.egresos) order by f.codigo collate "C" nulls last) from fon f), '[]'::jsonb),
      'cajas', coalesce((select jsonb_agg(jsonb_build_object('nombre', s.nombre, 'moneda', s.moneda, 'ahorro', s.ahorro, 'antes', s.antes, 'final', s.final,
                           'antes_me', s.antes_me, 'final_me', s.final_me) order by s.ahorro, s.tipo = 'banco', s.codigo collate "C")
                         from sal s where s.antes <> 0 or s.final <> 0 or s.antes_me <> 0 or s.final_me <> 0), '[]'::jsonb),
      'traspasos', coalesce((select jsonb_agg(jsonb_build_object('de', kd.nombre, 'a', ka.nombre, 'cantidad', x.cantidad, 'bs', x.bs) order by kd.codigo collate "C", ka.codigo collate "C")
                             from tra x join app.caja kd on kd.org_id = v_org and kd.codigo = x.de join app.caja ka on ka.org_id = v_org and ka.codigo = x.a), '[]'::jsonb),
      'filas', (select n from filas), 'excede', (select n from filas) > coalesce(p_tope, 2147483647),
      'devengadas', coalesce((select jsonb_agg(dev.nombre order by dev.codigo collate "C") from dev), '[]'::jsonb),
      -- El saldo a esta fecha todavía incluye la apertura equivocada, igual que el libro.
      'apertura_corregida', exists (select 1 from app.asiento a join app.asiento x on x.org_id = v_org and x.revierte_a = a.id and x.fecha > v_p[2]
                                    join caj on caj.asiento_id = a.id where a.org_id = v_org and a.tipo = 'apertura'),
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2]))
    from tot t);
end $$;

revoke all on function public.informe_bases(date, date, boolean, int) from public, anon;
grant execute on function public.informe_bases(date, date, boolean, int) to authenticated;
