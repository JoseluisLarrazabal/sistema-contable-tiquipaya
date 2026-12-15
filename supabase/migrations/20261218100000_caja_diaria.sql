-- Caja diaria: saldo inicial, entradas, salidas y saldo final de cada caja por fecha contable, y el detalle de sus movimientos.
-- Una sola fórmula de saldo (app.caja_delta) para caja_saldo, caja_dia_negativo y la caja diaria. Solo lectura sobre app.operacion.

-- Efecto de una operación sobre una caja, sin el signo de la anulación: entrada +total, salida -total, traspaso recibido +importe_destino.
-- Solo vale para una caja de la operación (la de origen o la de destino).
create function app.caja_base(o app.operacion, p_caja uuid) returns numeric
language sql immutable set search_path = ''
as $$
  select case when o.caja_id = p_caja then (case o.sentido when 'entrada' then o.total else -o.total end) else o.importe_destino end;
$$;

-- Efecto neto: la anulación (revierte_a) tiene el signo opuesto.
create function app.caja_delta(o app.operacion, p_caja uuid) returns numeric
language sql immutable set search_path = ''
as $$
  select app.caja_base(o, p_caja) * (case when o.revierte_a is null then 1 else -1 end);
$$;
revoke execute on function app.caja_base(app.operacion, uuid), app.caja_delta(app.operacion, uuid) from public, anon;
grant execute on function app.caja_base(app.operacion, uuid), app.caja_delta(app.operacion, uuid) to authenticated; -- caja_saldo es invoker

-- Mismas firmas y seguridad que antes; solo cambia la expresión del delta.
create or replace function app.caja_saldo(p_org uuid, p_caja uuid) returns numeric
language sql stable set search_path = ''
as $$
  select coalesce(sum(app.caja_delta(o, p_caja)), 0)
  from app.operacion o
  where o.org_id = p_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja);
$$;

create or replace function app.caja_dia_negativo(p_org uuid, p_caja uuid, p_desde date) returns date
language sql stable security definer set search_path = ''
as $$
  select min(t.fecha) from (
    select d.fecha, sum(sum(d.delta)) over (order by d.fecha) as saldo
    from (select o.fecha, app.caja_delta(o, p_caja) as delta
          from app.operacion o where o.org_id = p_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja)) d
    group by d.fecha) t
  where t.fecha >= p_desde and t.saldo < 0;
$$;

-- Cajas de la org con su día. Entradas = lo que suma a la caja (entrada o traspaso recibido) menos sus anulaciones; salidas, lo que resta
-- menos sus anulaciones; así saldo_final = saldo_inicial + entradas - salidas. Todo en la moneda de la caja: no hay total entre cajas.
-- p_fecha nula = hoy; una fecha futura no tiene saldo que mostrar.
create function public.caja_diaria(p_fecha date default null)
returns table (caja_id uuid, codigo text, nombre text, tipo text, moneda text,
               saldo_inicial numeric, entradas numeric, salidas numeric, saldo_final numeric, n_operaciones int)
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
         x.inicial::numeric(18, 2), x.entradas::numeric(18, 2), x.salidas::numeric(18, 2), (x.inicial + x.entradas - x.salidas)::numeric(18, 2), x.n
  from app.caja k
  cross join lateral (
    select coalesce(sum(m.d) filter (where m.fecha < v_fecha), 0) as inicial,
           coalesce(sum(m.d) filter (where m.fecha = v_fecha and m.b > 0), 0) as entradas,
           -coalesce(sum(m.d) filter (where m.fecha = v_fecha and m.b < 0), 0) as salidas,
           (count(*) filter (where m.fecha = v_fecha))::int as n
    from (select o.fecha, app.caja_base(o, k.id) as b, app.caja_delta(o, k.id) as d
          from app.operacion o
          where o.org_id = k.org_id and (o.caja_id = k.id or o.caja_destino_id = k.id) and o.fecha <= v_fecha) m) x
  where k.org_id = v_org
  order by (k.tipo <> 'ingresos'), k.moneda, k.codigo;
end $$;

-- Movimientos de una caja en una fecha, del más antiguo al más nuevo. Una operación anulada el mismo día sale marcada (anulada) y su
-- anulación no se lista aparte; la anulación de una operación de un día anterior sí, con importes de signo opuesto (es_anulacion).
-- Sin contar las filas anuladas, entrada y salida suman lo mismo que caja_diaria.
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
         case when b.v > 0 then b.v * s.sg end, case when b.v < 0 then -b.v * s.sg end,
         (select coalesce(u.raw_user_meta_data ->> 'nombre', u.email::text) from auth.users u where u.id = o.creado_por),
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id and a.fecha = o.fecha),
         o.revierte_a is not null,
         (select app.recibo_texto(r.serie, r.numero) from app.operacion r where r.org_id = o.org_id and r.id = o.revierte_a)
  from app.operacion o
  cross join lateral (select app.caja_base(o, p_caja) as v) b
  cross join lateral (select case when o.revierte_a is null then 1 else -1 end as sg) s
  where o.org_id = v_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja) and o.fecha = v_fecha
    and (o.revierte_a is null or exists (select 1 from app.operacion r where r.org_id = o.org_id and r.id = o.revierte_a and r.fecha < o.fecha))
  order by o.created_at, o.id;
end $$;

revoke execute on function public.caja_diaria(date), public.movimientos_caja(uuid, date) from public, anon;
grant execute on function public.caja_diaria(date), public.movimientos_caja(uuid, date) to authenticated;
