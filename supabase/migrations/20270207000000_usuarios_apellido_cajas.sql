-- Extensión de usuarios: nombre + apellido + celular + CI. Las cajas muestran el responsable (nombre + apellido).

alter table app.usuario_rol add column if not exists primer_apellido text check (primer_apellido is null or length(primer_apellido) between 1 and 80);
alter table app.usuario_rol add column if not exists segundo_apellido text check (segundo_apellido is null or length(segundo_apellido) between 1 and 80);
alter table app.usuario_rol add column if not exists celular text check (celular is null or length(celular) between 1 and 30);
alter table app.usuario_rol add column if not exists ci text check (ci is null or length(ci) between 1 and 30);

create or replace function app.nombre_de(p_org uuid, p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select case
           when r.primer_apellido is null or btrim(r.primer_apellido) = '' then r.nombre
           else r.nombre || ' ' || r.primer_apellido
         end
  from app.usuario_rol r
  where r.org_id = p_org and r.user_id = p_user
  order by r.activo desc, r.created_at desc, r.id
  limit 1
$$;

create or replace function public.guardar_datos_usuario(
  p_user_id uuid,
  p_nombre text,
  p_primer_apellido text default null,
  p_segundo_apellido text default null,
  p_celular text default null,
  p_ci text default null
) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_nombre text;
  v_pa text;
  v_sa text;
  v_cel text;
  v_ci text;
begin
  perform app.exigir_rol('ADM');
  v_nombre := app.obl_texto(to_jsonb(p_nombre), 'El nombre', 80, false);
  v_pa := app.obl_texto(to_jsonb(p_primer_apellido), 'El primer apellido', 80, false);
  v_sa := app.obl_texto(to_jsonb(p_segundo_apellido), 'El segundo apellido', 80, false);
  v_cel := app.obl_texto(to_jsonb(p_celular), 'El celular', 30, false);
  v_ci := app.obl_texto(to_jsonb(p_ci), 'El C.I.', 30, false);
  select r.id into v_id from app.usuario_rol r
  where r.org_id = v_org and r.user_id = p_user_id
  order by r.activo desc, r.created_at desc, r.id limit 1;
  if v_id is null then
    raise exception 'Ese usuario no es de esta organización.' using errcode = 'P0002';
  end if;
  update app.usuario_rol
     set nombre = v_nombre,
         primer_apellido = v_pa,
         segundo_apellido = v_sa,
         celular = v_cel,
         ci = v_ci
   where id = v_id;
end $$;
revoke execute on function public.guardar_datos_usuario(uuid, text, text, text, text, text) from public, anon;
grant execute on function public.guardar_datos_usuario(uuid, text, text, text, text, text) to authenticated;

drop function public.listar_usuarios();
create function public.listar_usuarios()
returns table (user_id uuid, correo text, rol app.rol, activo boolean, alta timestamptz, desactivado_at timestamptz, nombre text,
               primer_apellido text, segundo_apellido text, celular text, ci text)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid;
begin
  perform app.exigir_rol('ADM');
  v_org := app.org_actual();
  return query
    select t.user_id, t.correo, t.rol, t.activo, t.alta, t.desactivado_at, t.nombre,
           t.primer_apellido, t.segundo_apellido, t.celular, t.ci
    from (
      select distinct on (ur.user_id) ur.user_id, u.email::text as correo, ur.rol, ur.activo, ur.desactivado_at, ur.nombre,
             ur.primer_apellido, ur.segundo_apellido, ur.celular, ur.ci,
             (select min(x.created_at) from app.usuario_rol x where x.org_id = v_org and x.user_id = ur.user_id) as alta
      from app.usuario_rol ur
      join auth.users u on u.id = ur.user_id
      where ur.org_id = v_org
      order by ur.user_id, ur.created_at desc, ur.id
    ) t
    order by t.activo desc, t.correo;
end $$;
revoke execute on function public.listar_usuarios() from public, anon;
grant execute on function public.listar_usuarios() to authenticated;

drop function public.caja_diaria(date);
create or replace function public.caja_diaria(p_fecha date default null::date)
returns table(caja_id uuid, codigo text, nombre text, tipo text, moneda text, responsable text,
              saldo_inicial numeric, entradas numeric, salidas numeric, anulaciones_previas numeric, saldo_final numeric)
language plpgsql stable security definer set search_path = ''
as $function$
declare
  v_org uuid := app.org_actual();
  v_fecha date;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_fecha := coalesce(p_fecha, app.hoy(v_org));
  if v_fecha > app.hoy(v_org) then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  return query
  select k.id, k.codigo, k.nombre, k.tipo, k.moneda,
         (select app.nombre_de(k.org_id, cu.user_id)
            from app.caja_usuario cu
            where cu.org_id = k.org_id and cu.caja_id = k.id
            order by cu.created_at
            limit 1) as responsable,
         x.inicial::numeric(18, 2), x.entradas::numeric(18, 2), x.salidas::numeric(18, 2), x.previas::numeric(18, 2),
         (x.inicial + x.entradas - x.salidas + x.previas)::numeric(18, 2)
  from app.caja k
  cross join lateral (
    select coalesce(sum(m.delta) filter (where m.fecha < v_fecha), 0) as inicial,
           coalesce(sum(m.delta) filter (where m.fecha = v_fecha and not m.previa and m.base > 0), 0) as entradas,
           -coalesce(sum(m.delta) filter (where m.fecha = v_fecha and not m.previa and m.base < 0), 0) as salidas,
           coalesce(sum(m.delta) filter (where m.fecha = v_fecha and m.previa), 0) as previas
    from (select c.fecha, c.base, c.delta, (r.id is not null and r.fecha < c.fecha) as previa
          from app.caja_movimiento c
          left join app.operacion r on r.org_id = c.org_id and r.id = c.revierte_a
          where c.org_id = k.org_id and c.caja_id = k.id and c.fecha <= v_fecha) m) x
  where k.org_id = v_org
  order by (k.tipo <> 'ingresos'), k.moneda, k.codigo;
end $function$;
