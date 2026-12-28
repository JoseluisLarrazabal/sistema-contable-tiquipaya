-- La tasa oficial del BCB se registra sola (CTO, 28-dic): la lee el servidor web y la guarda con la clave de servicio al primer pedido del día
-- (src/lib/tasa.ts). La que registre o corrija una persona siempre gana: esta función nunca toca una tasa que ya existe.

-- Devuelve la tasa vigente de esa fecha, o null si no registró ninguna: algo vivo ya usó otra ese día, o la leída se aleja más de 20 % de la
-- registrada más cercana (la página pudo leerse mal). En esos casos queda el registro manual (public.guardar_tipo_cambio).
create function public.registrar_tasa_bcb(p_org uuid, p_fecha date, p_valor numeric, p_evidencia text) returns numeric
language plpgsql security definer set search_path = ''
as $$
declare
  v_hoy date := app.hoy(p_org);
  v_ev text := nullif(btrim(p_evidencia), '');
  v_valor numeric;
  v_ref numeric;
begin
  if v_hoy is null then
    raise exception 'La organización no existe.' using errcode = 'P0001';
  end if;
  if p_fecha is null or not isfinite(p_fecha) then
    raise exception 'Indica la fecha del tipo de cambio.' using errcode = 'P0001';
  end if;
  if p_fecha > v_hoy then
    raise exception 'No se registra el tipo de cambio de un día que todavía no llegó.' using errcode = 'P0001';
  end if;
  if p_valor is null or p_valor <= 0 or p_valor > 1000 or p_valor <> round(p_valor, 6) then
    raise exception 'El tipo de cambio debe ser mayor que cero, con hasta 6 decimales.' using errcode = 'P0001';
  end if;
  if v_ev is null or length(v_ev) > 500 or v_ev ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'La evidencia va de 1 a 500 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;

  -- El mismo candado exclusivo que guardar_tipo_cambio: dos pedidos a la vez registran una sola vez.
  perform pg_advisory_xact_lock(hashtextextended('tipo_cambio:' || p_org::text || ':' || p_fecha::text, 0));
  select t.valor into v_valor from app.tipo_cambio t where t.org_id = p_org and t.fecha = p_fecha;
  if v_valor is not null then
    return v_valor;
  end if;
  if exists (select 1 from app.tasas_vivas(p_org, p_fecha) t (tc) where t.tc <> p_valor) then
    return null;
  end if;
  select t.valor into v_ref from app.tipo_cambio t where t.org_id = p_org order by abs(t.fecha - p_fecha), t.fecha > p_fecha limit 1;
  if abs(p_valor - v_ref) / v_ref > 0.20 then -- sin ninguna registrada, v_ref es null y no frena
    return null;
  end if;
  insert into app.tipo_cambio (org_id, fecha, valor, fuente, evidencia) values (p_org, p_fecha, p_valor, 'BCB', v_ev);
  return p_valor;
end $$;
revoke execute on function public.registrar_tasa_bcb(uuid, date, numeric, text) from public, anon, authenticated;
grant execute on function public.registrar_tasa_bcb(uuid, date, numeric, text) to service_role;
