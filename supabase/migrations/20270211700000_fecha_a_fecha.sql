-- «De fecha a fecha» (punto 15 de la contadora): Cajas, los movimientos de una caja y «El día del sindicato» admiten un rango. p_fecha sigue siendo el
-- último día; p_desde, el primero. Sin p_desde es ese solo día y da lo mismo que antes: la web publicada sigue llamando sin él.

-- Parte de la definición vigente, exige una coincidencia por cambio y sustituye la función: con un parámetro más es otra firma y la vieja sobra.
create function pg_temp.parchar_rango(p_funcion regprocedure, variadic p_pares text[]) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
  i int;
begin
  for i in 1 .. array_length(p_pares, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p_pares[i], ''))) / length(p_pares[i]) <> 1 then
      raise exception '% cambió: revisar la migración de fecha a fecha («%»)', p_funcion, p_pares[i];
    end if;
    v_def := replace(v_def, p_pares[i], p_pares[i + 1]);
  end loop;
  execute format('drop function %s', p_funcion);
  execute v_def;
end $$;

-- ---------------------------------------------------------------- caja diaria
-- Saldo inicial: antes de «desde». Entradas y salidas: las del rango, netas de lo anulado dentro de él. «Anulaciones previas»: anular en el rango
-- algo anterior a «desde».
select pg_temp.parchar_rango('public.caja_diaria(date)',
  'p_fecha date DEFAULT NULL::date)', 'p_fecha date DEFAULT NULL::date, p_desde date DEFAULT NULL::date)',
  'v_fecha date;', $b$v_fecha date;
  v_desde date;$b$,
  'return query', $b$v_desde := coalesce(p_desde, v_fecha);
  if not isfinite(v_desde) or v_desde > v_fecha then
    raise exception 'el rango de fechas no es válido: del % al %', v_desde, v_fecha using errcode = 'P0001';
  end if;
  return query$b$,
  'm.fecha < v_fecha), 0) as inicial', 'm.fecha < v_desde), 0) as inicial',
  'm.fecha = v_fecha and not m.previa and m.base > 0', 'm.fecha >= v_desde and not m.previa and m.base > 0',
  'm.fecha = v_fecha and not m.previa and m.base < 0', 'm.fecha >= v_desde and not m.previa and m.base < 0',
  'm.fecha = v_fecha and m.previa', 'm.fecha >= v_desde and m.previa',
  'r.fecha < c.fecha', 'r.fecha < v_desde');

-- ---------------------------------------------------------------- movimientos de una caja
select pg_temp.parchar_rango('public.movimientos_caja(uuid, date)',
  'p_fecha date DEFAULT NULL::date)', 'p_fecha date DEFAULT NULL::date, p_desde date DEFAULT NULL::date)',
  'es_anulacion boolean, anula text)', 'es_anulacion boolean, anula text, fecha date)',
  'v_fecha date;', $b$v_fecha date;
  v_desde date;$b$,
  'return query', $b$v_desde := coalesce(p_desde, v_fecha);
  if not isfinite(v_desde) or v_desde > v_fecha then
    raise exception 'el rango de fechas no es válido: del % al %', v_desde, v_fecha using errcode = 'P0001';
  end if;
  return query$b$,
  'a.revierte_a = o.id and a.fecha = o.fecha)', 'a.revierte_a = o.id and a.fecha <= v_fecha)',
  'r.id = o.revierte_a)', $b$r.id = o.revierte_a),
         o.fecha$b$,
  'and o.fecha = v_fecha', 'and o.fecha between v_desde and v_fecha',
  'r.id = o.revierte_a and r.fecha < o.fecha))', 'r.id = o.revierte_a and r.fecha < v_desde))',
  -- limit: el mismo corte de PostgREST (max_rows), dentro de la consulta para que las columnas caras se calculen solo para lo que sale.
  'order by o.created_at, o.serie, o.numero;', 'order by o.fecha, o.created_at, o.serie, o.numero
  limit 1000;');

-- ---------------------------------------------------------------- el día del sindicato
-- Los libros suman el rango; «excedente_mes» sigue siendo lo del mes del último día, hasta ese día. Cerrado y descuadres: al corte del último día.
select pg_temp.parchar_rango('public.resumen_dia(date)',
  'p_fecha date DEFAULT NULL::date)', 'p_fecha date DEFAULT NULL::date, p_desde date DEFAULT NULL::date)',
  'v_fecha date;', $b$v_fecha date;
  v_desde date;$b$,
  'with mov as (', $b$v_desde := coalesce(p_desde, v_fecha);
  if not isfinite(v_desde) or v_desde > v_fecha then
    raise exception 'el rango de fechas no es válido: del % al %', v_desde, v_fecha using errcode = 'P0001';
  end if;

  with mov as ($b$,
  $a$case when r.fecha < o.fecha then 'anulacion'$a$, $b$case when r.fecha < v_desde then 'anulacion'$b$,
  $a$m.fecha = v_fecha
      and r.fecha is distinct from o.fecha$a$, $b$m.fecha between v_desde and v_fecha
      and (r.fecha is null or r.fecha < v_desde)$b$,
  'x.revierte_a = o.id and x.fecha = o.fecha)', 'x.revierte_a = o.id and x.fecha <= v_fecha)',
  'm.fecha = v_fecha and coalesce(r.origen, o.origen)', 'm.fecha between v_desde and v_fecha and coalesce(r.origen, o.origen)',
  'public.caja_diaria(v_fecha) c', 'public.caja_diaria(v_fecha, v_desde) c',
  $a$'excedente_mes', coalesce(sum(x.haber), 0),$a$, $b$'excedente_mes', coalesce(sum(x.haber) filter (where x.mes), 0),$b$,
  'select a.fecha = v_fecha as dia,', $b$select a.fecha >= v_desde as dia, a.fecha >= date_trunc('month', v_fecha)::date as mes,$b$,
  $a$a.fecha between date_trunc('month', v_fecha)::date and v_fecha$a$, $b$a.fecha between least(v_desde, date_trunc('month', v_fecha)::date) and v_fecha$b$,
  $a$'fecha', v_fecha, 'hoy', v_hoy,$a$, $b$'desde', v_desde, 'fecha', v_fecha, 'hoy', v_hoy,$b$,
  -- En un rango, «cierra» dice si falta cerrar algún día: lo movido después del último cierre y antes de hoy (hoy todavía no toca cerrarlo).
  'o.fecha = v_fecha and o.origen is distinct from', $b$o.fecha between v_desde and v_fecha
                        and (v_desde = v_fecha or o.fecha < v_hoy and o.fecha > coalesce((select max(p.fecha) from app.precierre p
                             join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
                             where p.org_id = v_org), '-infinity'))
                        and o.origen is distinct from$b$,
  'app.operacion o where o.org_id = v_org and o.fecha = v_fecha)', 'app.operacion o where o.org_id = v_org and o.fecha between v_desde and v_fecha)',
  'a.org_id = v_org and a.fecha = v_fecha)', 'a.org_id = v_org and a.fecha between v_desde and v_fecha)',
  'p.org_id = v_org and p.fecha = v_fecha)', 'p.org_id = v_org and p.fecha between v_desde and v_fecha)',
  'x.fecha = v_fecha and o.fecha = v_fecha)', 'x.fecha between v_desde and v_fecha and o.fecha between v_desde and v_fecha)');

drop function pg_temp.parchar_rango(regprocedure, text[]);

revoke execute on function public.caja_diaria(date, date), public.movimientos_caja(uuid, date, date), public.resumen_dia(date, date) from public, anon;
grant execute on function public.caja_diaria(date, date), public.movimientos_caja(uuid, date, date), public.resumen_dia(date, date) to authenticated;
