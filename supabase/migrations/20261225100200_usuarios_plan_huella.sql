-- CFG-01c (code review del PR): huella del contenido del plan en vez de contar cuentas, y tope de intentos de contraseña que se
-- reserva ANTES de comprobar la actual (en una sola transacción por persona), para que adivinar no quede sin rastro ni sin límite.

-- Huella del borrador: hash de todas las cuentas (todas las columnas, con el código del padre) en orden de código.
create function app.huella_plan(p_org uuid, p_plan uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select md5(coalesce(string_agg(concat_ws('|', c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar,
                                           c.moneda, c.rubro_eeff, c.nivel, c.activa, pa.codigo), E'\n' order by c.codigo), ''))
  from app.cuenta c left join app.cuenta pa on pa.id = c.padre_id
  where c.org_id = p_org and c.plan_id = p_plan
$$;
revoke execute on function app.huella_plan(uuid, uuid) from public, anon, authenticated;

create function public.huellas_planes() returns table (plan_id uuid, huella text)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return query select p.id, app.huella_plan(v_org, p.id) from app.plan_cuentas p where p.org_id = v_org;
end $$;
revoke execute on function public.huellas_planes() from public, anon;
grant execute on function public.huellas_planes() to authenticated;

drop function public.importar_plan_cuentas_si(uuid, jsonb, boolean, int);
create function public.importar_plan_cuentas_si(p_plan_id uuid, p_filas jsonb, p_aplicar boolean, p_huella text)
returns table (fila int, codigo text, error text)
language plpgsql security definer set search_path = ''
as $$
declare v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan(p_plan_id);
  -- Bajo el bloqueo del plan: si el contenido ya no es el que la persona vio (aunque tenga las mismas filas), se rechaza.
  if p_aplicar and app.huella_plan(v_org, p_plan_id) is distinct from p_huella then
    raise exception 'otra persona cambió este borrador mientras lo revisabas. Recarga la página y revisa de nuevo.' using errcode = 'P0001';
  end if;
  return query select * from public.importar_plan_cuentas(p_plan_id, p_filas, p_aplicar);
end $$;
revoke execute on function public.importar_plan_cuentas_si(uuid, jsonb, boolean, text) from public, anon;
grant execute on function public.importar_plan_cuentas_si(uuid, jsonb, boolean, text) to authenticated;

-- El registro de resultado ya no pone tope: el tope está en reservar_intento_clave.
create or replace function public.registrar_cambio_clave(p_exito boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_mem uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_org := app.org_actual();
  select ur.id into v_mem from app.usuario_rol ur where ur.user_id = auth.uid() and ur.activo;
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, despues)
  values (v_org, 'usuario_rol', v_mem::text, case when p_exito then 'CLAVE_PROPIA_CAMBIADA' else 'CLAVE_PROPIA_FALLIDA' end,
          auth.uid(), app.rol_actual(), jsonb_build_object('user_id', auth.uid()));
end $$;

-- Cada intento de cambiar la contraseña se registra ANTES de comprobar la actual; pasadas 30 en una hora se rechaza sin comprobar nada.
-- El candado por persona hace atómico el contar y registrar: peticiones simultáneas no pasan el tope todas a la vez.
create function public.reservar_intento_clave() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_mem uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_org := app.org_actual();
  perform pg_advisory_xact_lock(hashtextextended('clave_propia:' || auth.uid()::text, 0));
  if (select count(*) from app.audit_log a where a.actor = auth.uid() and a.accion = 'CLAVE_PROPIA_INTENTO'
        and a.created_at > now() - interval '1 hour') >= 30 then
    raise exception 'demasiados intentos de cambiar la contraseña: espera una hora' using errcode = 'P0001';
  end if;
  select ur.id into v_mem from app.usuario_rol ur where ur.user_id = auth.uid() and ur.activo;
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, despues)
  values (v_org, 'usuario_rol', v_mem::text, 'CLAVE_PROPIA_INTENTO', auth.uid(), app.rol_actual(), jsonb_build_object('user_id', auth.uid()));
end $$;
revoke execute on function public.reservar_intento_clave() from public, anon;
grant execute on function public.reservar_intento_clave() to authenticated;
