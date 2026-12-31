-- CTO, 30-dic: kardex de ahorros. Socios y vehículos por periodo y estado, para verlos e imprimirlos. Solo lectura: no toca datos.
-- Sale de los mismos movimientos de la caja de ahorro que «Consulta» y «Devolución» (app.ahorro_saldos), sin contar lo anulado ni su anulación:
-- al día de hoy el saldo es el mismo. Con un «hasta» pasado, lo anulado después todavía cuenta: un periodo ya impreso no cambia.
-- Devuelto: las devoluciones con fecha del periodo que no se anularon hasta el «hasta».
create function public.kardex_ahorros(p_desde date, p_hasta date, p_estado text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'SEC', 'VEN', 'FIS');
  if p_desde is null or p_hasta is null or not isfinite(p_desde) or not isfinite(p_hasta) or p_desde > p_hasta then
    raise exception 'Elige un periodo: la fecha inicial no puede ser posterior a la final.' using errcode = 'P0001';
  end if;
  if p_estado is not null and p_estado not in ('por_devolver', 'devuelto') then
    raise exception 'estado inválido: por_devolver o devuelto' using errcode = 'P0001';
  end if;
  return (
    with mov as (
      select o.id, o.org_id, o.fecha, o.seq, o.serie, o.numero, o.persona_id, o.vehiculo_id, o.sentido, k.moneda, m.delta
      from app.operacion o
      join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
      join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
      where o.org_id = v_org and o.persona_id is not null and o.fecha <= p_hasta and o.revierte_a is null
        and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id and a.fecha <= p_hasta)),
    suma as (
      select persona_id, vehiculo_id, moneda,
             coalesce(sum(delta) filter (where sentido = 'entrada' and fecha >= p_desde), 0)::numeric(18, 2) as ahorrado,
             coalesce(-sum(delta) filter (where sentido = 'salida' and fecha >= p_desde), 0)::numeric(18, 2) as devuelto,
             sum(delta)::numeric(18, 2) as saldo,
             coalesce(jsonb_agg(jsonb_build_object('operacion_id', id, 'serie', serie, 'numero', numero, 'fecha', fecha, 'importe', -delta) order by seq)
                        filter (where sentido = 'salida' and fecha >= p_desde), '[]'::jsonb) as devoluciones
      from mov group by persona_id, vehiculo_id, moneda),
    filas as (
      select s.*, p.codigo, p.nombre, app.placa_de(v_org, s.vehiculo_id) as placa, v.nro_movil::text as movil, li.nombre as linea
      from suma s
      join app.persona p on p.org_id = v_org and p.id = s.persona_id
      left join app.vehiculo v on v.org_id = v_org and v.id = s.vehiculo_id
      left join app.linea li on li.org_id = v_org and li.id = v.linea_id
      where case p_estado when 'por_devolver' then s.saldo > 0 when 'devuelto' then s.devuelto > 0
                          else s.saldo <> 0 or s.ahorrado <> 0 or s.devuelto <> 0 end)
    select jsonb_build_object(
      'filas', coalesce((select jsonb_agg(jsonb_build_object('persona_id', persona_id, 'codigo', codigo, 'persona', nombre, 'vehiculo_id', vehiculo_id, 'placa', placa,
                                            'movil', movil, 'linea', linea, 'moneda', moneda, 'ahorrado', ahorrado, 'devuelto', devuelto, 'devoluciones', devoluciones, 'saldo', saldo)
                                          order by nombre, persona_id, placa nulls last, vehiculo_id, moneda) from filas), '[]'::jsonb),
      'totales', coalesce((select jsonb_agg(to_jsonb(t) order by t.moneda)
                           from (select moneda, count(*) as cantidad, sum(ahorrado) as ahorrado, sum(devuelto) as devuelto, sum(saldo) as saldo from filas group by moneda) t), '[]'::jsonb)));
end $$;
revoke execute on function public.kardex_ahorros(date, date, text) from public, anon;
grant execute on function public.kardex_ahorros(date, date, text) to authenticated;
