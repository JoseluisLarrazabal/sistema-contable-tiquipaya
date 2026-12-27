-- Caja: en los movimientos y en los responsables se ve el nombre de la persona (usuario_rol.nombre) y no su correo, que queda
-- solo para quien no tiene nombre.

create or replace function pg_temp.parche_nombres(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de nombres en caja («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parche_nombres('public.movimientos_caja(uuid, date)',
  $a$(select u.email::text from auth.users u where u.id = o.creado_por),$a$,
  $d$coalesce(app.nombre_de(v_org, o.creado_por), (select u.email::text from auth.users u where u.id = o.creado_por)),$d$);

drop function pg_temp.parche_nombres(regprocedure, text, text);

-- Cambiar las columnas de una función obliga a borrarla. La nueva va al final: la web publicada lee por nombre.
drop function public.usuarios_de_caja();
create function public.usuarios_de_caja() returns table (id uuid, email text, rol text, nombre text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  -- VEN y FIS no ven usuarios ni roles (docs/plan-roles.md): solo el nombre y el correo de quien lleva una caja.
  return query
  select r.user_id, u.email::text, case when app.rol_actual() in ('ADM', 'CON') then r.rol::text end, r.nombre
  from app.usuario_rol r join auth.users u on u.id = r.user_id
  where r.org_id = v_org and r.activo and r.rol <> 'FIS'
    and (app.rol_actual() in ('ADM', 'CON') or exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = r.user_id))
  order by u.email;
end $$;
revoke execute on function public.usuarios_de_caja() from public, anon;
grant execute on function public.usuarios_de_caja() to authenticated;
