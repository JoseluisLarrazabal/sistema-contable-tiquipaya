-- Caja y arqueo: en los movimientos, los responsables y los arqueos se ve el nombre de la persona (usuario_rol.nombre) y no su correo, que queda
-- solo para quien no tiene nombre.

create or replace function pg_temp.parche_nombres(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) = 0 then
    return;
  end if;
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de nombres en caja («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parche_nombres('public.movimientos_caja(uuid, date)',
  $a$(select u.email::text from auth.users u where u.id = o.creado_por),$a$,
  $d$coalesce(app.nombre_de(v_org, o.creado_por), (select u.email::text from auth.users u where u.id = o.creado_por)),$d$);

-- El arqueo también: quién contó, quién preparó y registró el ajuste, quién cerró, quién anuló, quién movió y el historial.
do $$
declare
  v_par text[];
begin
  foreach v_par slice 1 in array array[
    array['app.arqueo_conteo_json(uuid,uuid)', 'c.org_id', 'c.creado_por'],
    array['app.arqueo_conteo_json(uuid,uuid)', 'c.org_id', 'j.preparado_por'],
    array['app.arqueo_conteo_json(uuid,uuid)', 'c.org_id', 'h.autorizado_por'],
    array['app.arqueo_conteo_json(uuid,uuid)', 'c.org_id', 'a.cerrado_por'],
    array['app.arqueo_anulaciones(uuid,uuid)', 'c.org_id', 'r.creado_por'],
    array['public.arqueos_anteriores(uuid,integer)', 'v_org', 'c.creado_por']]
  loop
    perform pg_temp.parche_nombres(v_par[1]::regprocedure,
      format('(select u.email::text from auth.users u where u.id = %s)', v_par[3]),
      format('coalesce(app.nombre_de(%s, %s), (select u.email::text from auth.users u where u.id = %s))', v_par[2], v_par[3], v_par[3]));
  end loop;
end $$;

drop function pg_temp.parche_nombres(regprocedure, text, text);

-- «Movido por cada usuario» sigue sumando por persona, no por nombre: dos homónimos son dos filas.
create or replace function app.arqueo_usuarios(p_org uuid, p_conteo uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('usuario', t.usuario, 'entradas', t.entradas, 'salidas', t.salidas, 'neto', t.neto,
                                               'operaciones', t.n, 'anulaciones', t.anulaciones) order by t.usuario, t.persona), '[]'::jsonb)
  from (
    select coalesce(o.cobrado_por, o.creado_por) as persona,
           coalesce(app.nombre_de(p_org, coalesce(o.cobrado_por, o.creado_por)), min(u.email::text), '(sin usuario)') as usuario,
           coalesce(sum(m.delta) filter (where m.delta > 0), 0)::numeric(18, 2) as entradas,
           (-coalesce(sum(m.delta) filter (where m.delta < 0), 0))::numeric(18, 2) as salidas,
           sum(m.delta)::numeric(18, 2) as neto, count(*) as n, count(*) filter (where m.revierte_a is not null) as anulaciones
    from app.arqueo_conteo c
    join app.caja_movimiento m on m.org_id = c.org_id and m.caja_id = c.caja_id
      and m.fecha <= coalesce((select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id), c.fecha)
    join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id and o.seq <= c.hasta_seq
      and not (o.seq <= c.desde_seq and m.fecha <= coalesce(c.desde_fecha, 'infinity'))
    left join auth.users u on u.id = coalesce(o.cobrado_por, o.creado_por)
    where c.org_id = p_org and c.id = p_conteo
    group by coalesce(o.cobrado_por, o.creado_por)) t
$$;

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
