-- Caja diaria: saldo inicial, entradas, salidas y saldo final de cada caja por fecha contable, y el detalle de sus movimientos.
-- Una sola fórmula de saldo (vista app.caja_movimiento) para caja_saldo, caja_dia_negativo y la caja diaria. Solo lectura sobre app.operacion.

-- Movimiento de una operación sobre una caja: una fila por caja afectada (origen y, si es traspaso, destino). Fuente única del saldo.
-- base = efecto sin el signo de la anulación (entrada +total, salida -total, traspaso recibido +importe_destino); delta = efecto neto
-- (la anulación, revierte_a, tiene el signo opuesto). Vista y no función: con search_path fijo Postgres no expande una función SQL
-- dentro de la consulta y la evalúa fila a fila (30 mil filas: de ~8 ms a ~800 ms bajo el bloqueo de la caja).
create view app.caja_movimiento with (security_invoker = true) as
select m.org_id, m.caja_id, m.fecha, m.base, m.base * (case when m.revierte_a is null then 1 else -1 end) as delta, m.operacion_id, m.revierte_a
from (
  select o.org_id, o.caja_id, o.fecha, case o.sentido when 'entrada' then o.total else -o.total end as base, o.id as operacion_id, o.revierte_a
  from app.operacion o
  union all
  select o.org_id, o.caja_destino_id, o.fecha, o.importe_destino, o.id, o.revierte_a
  from app.operacion o where o.caja_destino_id is not null
) m;
revoke all on app.caja_movimiento from public, anon, authenticated;
grant select on app.caja_movimiento to authenticated; -- caja_saldo es invoker: la RLS de operacion decide qué suma

-- Mismas firmas y seguridad que antes; solo cambia la fuente del delta.
create or replace function app.caja_saldo(p_org uuid, p_caja uuid) returns numeric
language sql stable set search_path = ''
as $$
  select coalesce(sum(m.delta), 0) from app.caja_movimiento m where m.org_id = p_org and m.caja_id = p_caja;
$$;

create or replace function app.caja_dia_negativo(p_org uuid, p_caja uuid, p_desde date) returns date
language sql stable security definer set search_path = ''
as $$
  select min(t.fecha) from (
    select m.fecha, sum(sum(m.delta)) over (order by m.fecha) as saldo
    from app.caja_movimiento m where m.org_id = p_org and m.caja_id = p_caja
    group by m.fecha) t
  where t.fecha >= p_desde and t.saldo < 0;
$$;

-- Cajas de la org con su día. entradas/salidas: solo operaciones del día, netas de sus anulaciones del mismo día (entrada = lo que suma a
-- la caja, incluido el traspaso recibido). anulaciones_previas: efecto en la caja de anular hoy operaciones de días anteriores (con signo).
-- saldo_final = saldo_inicial + entradas - salidas + anulaciones_previas. Todo en la moneda de la caja: no hay total entre cajas.
-- p_fecha nula = hoy; una fecha futura no tiene saldo que mostrar.
create function public.caja_diaria(p_fecha date default null)
returns table (caja_id uuid, codigo text, nombre text, tipo text, moneda text,
               saldo_inicial numeric, entradas numeric, salidas numeric, anulaciones_previas numeric, saldo_final numeric)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_fecha date;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_fecha := coalesce(p_fecha, app.hoy(v_org));
  if v_fecha > app.hoy(v_org) then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  return query
  select k.id, k.codigo, k.nombre, k.tipo, k.moneda,
         x.inicial::numeric(18, 2), x.entradas::numeric(18, 2), x.salidas::numeric(18, 2), x.previas::numeric(18, 2),
         (x.inicial + x.entradas - x.salidas + x.previas)::numeric(18, 2)
  from app.caja k
  cross join lateral (
    select coalesce(sum(m.delta) filter (where m.fecha < v_fecha), 0) as inicial,
           coalesce(sum(m.delta) filter (where m.fecha = v_fecha and not m.previa and m.base > 0), 0) as entradas,
           -coalesce(sum(m.delta) filter (where m.fecha = v_fecha and not m.previa and m.base < 0), 0) as salidas,
           coalesce(sum(m.delta) filter (where m.fecha = v_fecha and m.previa), 0) as previas
    from (select c.fecha, c.base, c.delta, (r.id is not null and r.fecha < c.fecha) as previa
          from app.caja_movimiento c
          left join app.operacion r on r.org_id = c.org_id and r.id = c.revierte_a
          where c.org_id = k.org_id and c.caja_id = k.id and c.fecha <= v_fecha) m) x
  where k.org_id = v_org
  order by (k.tipo <> 'ingresos'), k.moneda, k.codigo;
end $$;

-- Movimientos de una caja en una fecha, del más antiguo al más nuevo. Una operación anulada el mismo día sale marcada (anulada) y su
-- anulación no se lista aparte; la anulación de una operación de un día anterior sí, con importes de signo opuesto (es_anulacion).
-- Sin las filas anuladas ni las es_anulacion, entrada y salida suman lo de caja_diaria (entradas, salidas); las es_anulacion suman anulaciones_previas.
create function public.movimientos_caja(p_caja uuid, p_fecha date default null)
returns table (operacion_id uuid, hora text, recibo text, concepto text, placa text, titular text, contraparte text,
               entrada numeric, salida numeric, usuario text, anulada boolean, es_anulacion boolean, anula text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_fecha date;
  v_zona text;
begin
  perform app.exigir_rol('ADM', 'CON');
  select o.zona_horaria into v_zona from app.org o where o.id = v_org;
  v_fecha := coalesce(p_fecha, app.hoy(v_org));
  if v_fecha > app.hoy(v_org) then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.caja k where k.org_id = v_org and k.id = p_caja) then
    raise exception 'caja no encontrada' using errcode = 'P0002';
  end if;
  return query
  select o.id, to_char(o.created_at at time zone v_zona, 'HH24:MI'), app.recibo_texto(o.serie, o.numero),
         (select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end
          from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
          where l.org_id = o.org_id and l.operacion_id = o.id),
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
            and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha)
            order by vp.vigente_desde desc limit 1),
         (select p.nombre from app.persona p where p.org_id = o.org_id and p.id = o.persona_id),
         (select k2.codigo from app.caja k2 where k2.org_id = o.org_id and k2.id = (case when o.caja_id = p_caja then o.caja_destino_id else o.caja_id end)),
         case when m.base > 0 then m.delta end, case when m.base < 0 then -m.delta end,
         (select u.email::text from auth.users u where u.id = o.creado_por),
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id and a.fecha = o.fecha),
         o.revierte_a is not null,
         (select app.recibo_texto(r.serie, r.numero) from app.operacion r where r.org_id = o.org_id and r.id = o.revierte_a)
  from app.operacion o
  join app.caja_movimiento m on m.org_id = o.org_id and m.operacion_id = o.id and m.caja_id = p_caja
  where o.org_id = v_org and o.fecha = v_fecha
    and (o.revierte_a is null or exists (select 1 from app.operacion r where r.org_id = o.org_id and r.id = o.revierte_a and r.fecha < o.fecha))
  order by o.created_at, o.serie, o.numero; -- las HR de un mismo cobro comparten created_at
end $$;

revoke execute on function public.caja_diaria(date), public.movimientos_caja(uuid, date) from public, anon;
grant execute on function public.caja_diaria(date), public.movimientos_caja(uuid, date) to authenticated;
