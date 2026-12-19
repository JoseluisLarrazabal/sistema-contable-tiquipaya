-- CFG-01c (revisión): constancia del cambio de la propia contraseña, lo no resuelto de un plan ANTES de activarlo y una importación que
-- no pisa lo que otra persona acaba de hacer. Solo envuelve funciones existentes (app.sin_resolver, importar_plan_cuentas): no las redefine.

-- Cambio de la propia contraseña (el cambio ocurre en Auth). Cualquier rol con membresía activa. Nunca recibe la contraseña.
-- Tope por hora y persona: la acción llama una vez por intento, esto solo frena a quien la invoque a mano para llenar la bitácora.
create function public.registrar_cambio_clave(p_exito boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_mem uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_org := app.org_actual();
  select ur.id into v_mem from app.usuario_rol ur where ur.user_id = auth.uid() and ur.activo;
  if (select count(*) from app.audit_log a where a.actor = auth.uid() and a.accion like 'CLAVE\_PROPIA\_%'
        and a.created_at > now() - interval '1 hour') >= 30 then
    raise exception 'demasiados cambios de contraseña seguidos: espera una hora' using errcode = 'P0001';
  end if;
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, despues)
  values (v_org, 'usuario_rol', v_mem::text, case when p_exito then 'CLAVE_PROPIA_CAMBIADA' else 'CLAVE_PROPIA_FALLIDA' end,
          auth.uid(), app.rol_actual(), jsonb_build_object('user_id', auth.uid()));
end $$;
revoke execute on function public.registrar_cambio_clave(boolean) from public, anon;
grant execute on function public.registrar_cambio_clave(boolean) to authenticated;

-- Reglas y cajas que no resuelven en un plan (borrador o no), para mostrarlo antes de activarlo. Envuelve app.sin_resolver.
create function public.sin_resolver_plan(p_plan_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if not exists (select 1 from app.plan_cuentas p where p.id = p_plan_id and p.org_id = v_org) then
    raise exception 'plan de cuentas no encontrado' using errcode = 'P0002';
  end if;
  return app.sin_resolver(v_org, p_plan_id);
end $$;
revoke execute on function public.sin_resolver_plan(uuid) from public, anon;
grant execute on function public.sin_resolver_plan(uuid) to authenticated;

-- importar_plan_cuentas con la cantidad de cuentas que la persona vio. Al aplicar, bajo el mismo bloqueo del plan y en la misma transacción,
-- se rechaza si el borrador cambió (otra persona importó mientras tanto: la segunda pisaría a la primera sin aviso).
create function public.importar_plan_cuentas_si(p_plan_id uuid, p_filas jsonb, p_aplicar boolean, p_cuentas_vistas int)
returns table (fila int, codigo text, error text)
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_n int;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan(p_plan_id);
  if p_aplicar then
    select count(*)::int into v_n from app.cuenta c where c.plan_id = p_plan_id and c.org_id = v_org;
    if v_n is distinct from p_cuentas_vistas then
      raise exception 'otra persona cambió este borrador: ahora tiene % cuentas y tú viste %. Recarga la página y revisa de nuevo.', v_n, p_cuentas_vistas
        using errcode = 'P0001';
    end if;
  end if;
  return query select * from public.importar_plan_cuentas(p_plan_id, p_filas, p_aplicar);
end $$;
revoke execute on function public.importar_plan_cuentas_si(uuid, jsonb, boolean, int) from public, anon;
grant execute on function public.importar_plan_cuentas_si(uuid, jsonb, boolean, int) to authenticated;
