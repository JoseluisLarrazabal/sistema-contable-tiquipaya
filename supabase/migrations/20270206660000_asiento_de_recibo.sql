-- COM-02: del recibo al asiento, con el número impreso o desde una lista (el id de la operación). La ficha del asiento ya muestra la operación y su anulación.
create function public.asiento_de_recibo(p_recibo text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_texto text := btrim(p_recibo);
  v_partes text[] := regexp_match(upper(v_texto), '^([A-Z]{2,6})[ -]*(?:(2[0-9]{3})-)?([0-9]{1,12})$');
  v_o app.operacion;
  v_asiento uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if v_texto ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
    select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_texto::uuid;
    if not found then raise exception 'Recibo no encontrado.' using errcode = 'P0002'; end if;
  elsif v_partes is null then
    raise exception 'Escribe el recibo con sus letras y su número, como sale impreso: HR-2027-000123.' using errcode = 'P0001';
  else
    -- La numeración empieza de nuevo cada año: sin el año vale el más reciente con ese número.
    select * into v_o from app.operacion o where o.org_id = v_org and o.serie = v_partes[1] and o.numero = v_partes[3]::bigint
      and (v_partes[2] is null or extract(year from o.fecha) = v_partes[2]::int) order by o.fecha desc limit 1;
    if not found then
      raise exception 'No hay un recibo %.', concat_ws('-', v_partes[1], v_partes[2], lpad(v_partes[3], greatest(6, length(v_partes[3])), '0')) using errcode = 'P0002';
    end if;
  end if;
  select a.id into v_asiento from app.asiento a where a.org_id = v_org and a.operacion_id = v_o.id;
  if not found and not exists (select 1 from app.operacion_pendiente p where p.org_id = v_org and p.id = v_o.id) then
    raise exception 'El recibo % se anuló antes de contabilizarse: no tiene asiento.', app.comprobante(v_o.serie, v_o.numero, v_o.fecha) using errcode = 'P0001';
  elsif v_asiento is null then
    raise exception 'El recibo % todavía no tiene asiento: se crea al contabilizar lo pendiente, en «Contabilidad».', app.comprobante(v_o.serie, v_o.numero, v_o.fecha) using errcode = 'P0001';
  end if;
  return v_asiento;
end $$;
revoke all on function public.asiento_de_recibo(text) from public, anon;
grant execute on function public.asiento_de_recibo(text) to authenticated;
