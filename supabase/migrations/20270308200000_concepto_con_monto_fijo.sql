-- CEO, 31-dic: al crear un concepto se puede poner un monto fijo. Con monto nace con ese precio, vigente desde hoy; vacío, de importe libre.
-- El precio lo pone quien puede ponerlo (guardar_tarifa: solo Contabilidad) y todo va en la misma transacción. Un egreso no lleva precio fijo.

-- Se recrea (no se puede agregar un parámetro en su sitio): con «p_precio» por omisión, la web anterior la sigue llamando igual.
drop function public.crear_concepto_rapido(text, text, text, text);
create function public.crear_concepto_rapido(p_naturaleza text, p_nombre text, p_cuenta text, p_fondo text, p_precio numeric default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_egreso boolean := p_naturaleza = 'egreso';
  v_cta app.cuenta;
  v_cod text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_naturaleza is null or p_naturaleza not in ('ingreso_libre', 'egreso') then
    raise exception 'aquí solo se crean conceptos de ingreso o de egreso: el resto, en Configuración' using errcode = 'P0001';
  end if;
  if v_egreso and p_precio is not null then
    raise exception 'un egreso no lleva monto fijo: el importe se escribe al registrarlo' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_nombre), '') = '' or length(btrim(p_nombre)) > 80 then
    raise exception 'escribe el nombre del concepto (hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  if coalesce(p_fondo, '') = '' then
    raise exception 'elige el fondo del concepto' using errcode = 'P0001';
  end if;
  -- Que sea de detalle y esté encendida lo comprueba la regla; aquí, que sea del tipo que corresponde.
  select c.* into v_cta from app.cuenta c
  where c.org_id = v_org and c.codigo = p_cuenta and c.plan_id = (select p.id from app.plan_cuentas p
    where p.org_id = v_org and p.vigente_desde <= app.hoy(v_org) order by p.vigente_desde desc limit 1);
  if not found or v_cta.clase::text <> (case when v_egreso then 'gasto' else 'ingreso' end) or v_cta.moneda <> 'BOB' then
    raise exception 'elige una cuenta de % en bolivianos del plan vigente', case when v_egreso then 'gasto' else 'ingreso' end using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_org::text || ':concepto_otro', 0));
  -- Un reintento tras perder la respuesta, o quien no vio que ya existía, no crea un gemelo.
  if exists (select 1 from app.concepto k where k.org_id = v_org and k.activo and k.naturaleza::text = p_naturaleza and lower(k.nombre) = lower(btrim(p_nombre))) then
    raise exception 'ya hay un concepto con ese nombre: elígelo en la lista' using errcode = 'P0001';
  end if;
  -- El código no distingue mayúsculas (ot-0001 ya es OT-0001) y lpad recorta: pasado 9999 crece el ancho.
  select 'OT-' || lpad(n::text, greatest(4, length(n::text)), '0') into v_cod
  from (select coalesce(max(substr(k.codigo, 4)::int), 0) + 1 as n
        from app.concepto k where k.org_id = v_org and k.codigo ~* '^OT-[0-9]{1,9}$') x;
  perform public.guardar_concepto(v_cod, btrim(p_nombre), p_naturaleza, case when v_egreso then 'EG' else 'IN' end, p_fondo,
    v_cta.requiere_auxiliar, true, p_precio is null, '{ADM,CON}', false, true);
  perform public.guardar_regla_simple(v_cod, p_cuenta, v_cta.requiere_auxiliar, true, null, app.hoy(v_org), false);
  if p_precio is not null then
    perform public.guardar_tarifa(v_cod, app.hoy(v_org), p_precio); -- exige Contabilidad
  end if;
  return v_cod;
end $$;

-- El alta de Configuración, Conceptos, con monto fijo: concepto y precio, o nada.
create function public.crear_concepto_con_precio(p_codigo text, p_nombre text, p_naturaleza text, p_serie text, p_fondo text, p_exige_persona boolean,
  p_activo boolean, p_roles text[], p_precio_estable boolean, p_precio numeric)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('CON');
  if p_precio is null then
    raise exception 'escribe el monto fijo' using errcode = 'P0001';
  end if;
  perform public.guardar_concepto(p_codigo, p_nombre, p_naturaleza, p_serie, p_fondo, p_exige_persona, p_activo, false, p_roles, p_precio_estable, true);
  perform public.guardar_tarifa(p_codigo, app.hoy(app.org_actual()), p_precio);
end $$;

revoke all on function public.crear_concepto_rapido(text, text, text, text, numeric) from public, anon;
revoke all on function public.crear_concepto_con_precio(text, text, text, text, text, boolean, boolean, text[], boolean, numeric) from public, anon;
grant execute on function public.crear_concepto_rapido(text, text, text, text, numeric) to authenticated;
grant execute on function public.crear_concepto_con_precio(text, text, text, text, text, boolean, boolean, text[], boolean, numeric) to authenticated;
