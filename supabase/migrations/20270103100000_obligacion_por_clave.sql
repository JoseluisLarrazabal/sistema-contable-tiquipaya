-- CXC/CXP, pantallas (PR 2): espejo de public.traspaso_por_clave para las deudas. Tras un corte, la pantalla pregunta si la clave quedó registrada
-- antes de ofrecer «Descartar». Plan: docs/plan-obligaciones.md, «Diseño de las pantallas».

-- p_clase es el prefijo con el que cada RPC guarda la clave (app.obl_clave): deuda, deuda-sin, pago o rend. Toma el mismo candado que el envío
-- (si sigue en curso, espera) y solo devuelve lo que registró quien pregunta. null = no se registró.
create function public.obligacion_por_clave(p_clase text, p_clave text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_key text;
  v_mov uuid;
begin
  perform app.exigir_rol('CON', 'ADM');
  if p_clase is null or p_clase not in ('deuda', 'deuda-sin', 'pago', 'rend') then
    raise exception 'Clase inválida: deuda, deuda-sin, pago o rend.' using errcode = 'P0001';
  end if;
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  v_key := p_clase || ':' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select m.id into v_mov from app.obligacion_movimiento m where m.org_id = v_org and m.clave = v_key and m.creado_por = auth.uid();
  if not found then
    return null;
  end if;
  return app.obl_respuesta(v_org, v_mov);
end $$;

revoke execute on function public.obligacion_por_clave(text, text) from public, anon;
grant execute on function public.obligacion_por_clave(text, text) to authenticated;

-- Los cobros y préstamos en dólares de /cuentas entran en «los de hoy» de /ingresos: la lista tiene que decir la moneda de cada fila.
-- Cambia el tipo de retorno, así que se borra y se crea; el cuerpo es el de 20261228100000 más la columna.
drop function public.ingresos_de_hoy();
create function public.ingresos_de_hoy()
returns table (operacion_id uuid, serie text, numero bigint, pagador text, placa text, concepto text, total numeric, anulado boolean, created_at timestamptz, moneda text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  return query
  select o.id, o.serie, o.numero, d.beneficiario,
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
            and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
         k.nombre, o.total,
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id), o.created_at, o.moneda
  from app.operacion o
  join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where o.org_id = v_org and o.sentido = 'entrada' and o.serie not in ('HR', 'AH', 'EG') and o.revierte_a is null
    and o.fecha = app.hoy(v_org) and (v_rol in ('ADM', 'CON') or o.creado_por = auth.uid())
  order by o.created_at desc, o.numero desc
  limit 50;
end $$;

revoke execute on function public.ingresos_de_hoy() from public, anon;
grant execute on function public.ingresos_de_hoy() to authenticated;
