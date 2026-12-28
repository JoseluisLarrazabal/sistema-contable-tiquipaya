-- «Cambiar el plan» sin límite de tiempo (CTO, 28-dic). La contraseña sigue (CEO, 26-dic): se pide una vez por inicio de sesión y vale en esa
-- sesión hasta salir o hasta «Cerrar ahora». En otro equipo, o al volver a entrar, se pide de nuevo.
-- Sin sesión (el programa de carga), el permiso sigue venciendo a los 10 minutos.
alter table app.permiso_plan alter column vence_en drop not null, add column sesion uuid,
  add constraint permiso_plan_acotado check (num_nonnulls(vence_en, sesion) = 1);

-- El permiso de quien llama que vale ahora. El session_id viene en el token firmado: no se puede elegir desde el navegador. La sesión tiene que
-- seguir viva: un token ya emitido dura hasta una hora más después de «Salir» o de cambiar la contraseña.
create function app.permiso_plan_vigente() returns uuid
language sql volatile set search_path = ''
as $$
  select x.id from app.permiso_plan x
  where x.org_id = app.org_actual() and x.user_id = auth.uid() and x.cerrado_en is null
    and (x.vence_en > clock_timestamp()
      or (x.sesion::text = auth.jwt() ->> 'session_id' and exists (select 1 from auth.sessions s where s.id = x.sesion and s.user_id = x.user_id)))
  order by x.created_at desc, x.id limit 1 $$;
revoke execute on function app.permiso_plan_vigente() from public, anon, authenticated;

create or replace function app.exigir_permiso_plan() returns void
language plpgsql set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  if exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null)
     and app.permiso_plan_vigente() is null then
    raise exception 'Los cambios del plan de cuentas están cerrados: escribe tu contraseña en «Cambiar el plan» y vuelve a guardar. No se guardó nada.'
      using errcode = 'P0001', hint = 'clave_plan';
  end if;
end $$;

-- La llama el servidor con la clave de servicio, después de comprobar la contraseña de p_user_id en su sesión p_sesion.
drop function public.otorgar_permiso_plan(uuid);
create function public.otorgar_permiso_plan(p_user_id uuid, p_sesion uuid default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_antes text := current_setting('request.jwt.claims', true);
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual(); -- ya con la sesión de p_user_id
  update app.permiso_plan set cerrado_en = vence_en, cierre = 'vencido'
  where org_id = v_org and user_id = p_user_id and cerrado_en is null and vence_en <= clock_timestamp();
  insert into app.permiso_plan (org_id, user_id, sesion, vence_en)
  values (v_org, p_user_id, p_sesion, case when p_sesion is null then clock_timestamp() + interval '10 minutes' end);
  perform set_config('request.jwt.claims', coalesce(v_antes, ''), true);
end $$;
revoke execute on function public.otorgar_permiso_plan(uuid, uuid) from public, anon, authenticated;
grant execute on function public.otorgar_permiso_plan(uuid, uuid) to service_role;

-- A quien se le cambia el rol o se le da de baja, se le cierran: si no, revivirían sin contraseña al devolverle el rol.
create function app.cerrar_permisos_plan() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  update app.permiso_plan set cerrado_en = least(clock_timestamp(), vence_en),
    cierre = case when vence_en <= clock_timestamp() then 'vencido' else 'cerrado' end
  where org_id = old.org_id and user_id = old.user_id and cerrado_en is null;
  return null;
end $$;
revoke execute on function app.cerrar_permisos_plan() from public, anon, authenticated;
create trigger cerrar_permisos_plan after update on app.usuario_rol for each row
  when (old.rol is distinct from new.rol or old.activo is distinct from new.activo) execute function app.cerrar_permisos_plan();

-- El número de sesión no le dice nada a quien lee la bitácora.
do $$
declare
  v_def text := pg_get_functiondef('app.bitacora_fila(uuid, text, jsonb, app.audit_log)'::regprocedure);
begin
  if (length(v_def) - length(replace(v_def, 'array[''id'', ''org_id'',', ''))) / length('array[''id'', ''org_id'',') <> 1 then
    raise exception 'bitacora_fila cambió: revisar esta migración';
  end if;
  execute replace(v_def, 'array[''id'', ''org_id'',', 'array[''id'', ''sesion'', ''org_id'',');
end $$;

-- {exige, permiso}: permiso, nulo si los cambios están cerrados. Volátil: usa la hora real, como el control.
create or replace function public.permiso_plan() returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  return jsonb_build_object(
    'exige', exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null),
    'permiso', app.permiso_plan_vigente());
end $$;
