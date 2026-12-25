-- ARQ-09 y COM-04 (contadora, 25-dic): el nombre de quien firma sale impreso en los arqueos y en los pagos.
-- Los nombres son opcionales: sin ellos, los impresos quedan con la línea en blanco.

-- Nombre propio: el CLI aplica todas las migraciones en una sesión y otras dejaron sus propios parches.
create function pg_temp.parche_firmas(p_fn regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception 'parche sin aplicar en %: %', p_fn, left(p_antes, 80);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- el nombre de cada usuario
alter table app.usuario_rol add column nombre text check (length(nombre) between 1 and 80);

create function app.nombre_de(p_org uuid, p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select r.nombre from app.usuario_rol r where r.org_id = p_org and r.user_id = p_user
  order by r.activo desc, r.created_at desc, r.id limit 1
$$;
revoke execute on function app.nombre_de(uuid, uuid) from public, anon, authenticated;

-- Un cambio de rol o una reactivación crea otra membresía: el nombre la sigue.
create function app.usuario_rol_hereda_nombre() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  new.nombre := coalesce(new.nombre, app.nombre_de(new.org_id, new.user_id));
  return new;
end $$;
revoke execute on function app.usuario_rol_hereda_nombre() from public, anon, authenticated;
create trigger hereda_nombre before insert on app.usuario_rol for each row execute function app.usuario_rol_hereda_nombre();

create function public.guardar_nombre_usuario(p_user_id uuid, p_nombre text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_nombre text;
begin
  perform app.exigir_rol('ADM');
  v_nombre := app.obl_texto(to_jsonb(p_nombre), 'El nombre', 80, false); -- vacío lo quita
  select r.id into v_id from app.usuario_rol r where r.org_id = v_org and r.user_id = p_user_id
  order by r.activo desc, r.created_at desc, r.id limit 1;
  if v_id is null then
    raise exception 'Ese usuario no es de esta organización.' using errcode = 'P0002';
  end if;
  update app.usuario_rol set nombre = v_nombre where id = v_id;
end $$;
revoke execute on function public.guardar_nombre_usuario(uuid, text) from public, anon;
grant execute on function public.guardar_nombre_usuario(uuid, text) to authenticated;

-- La lista de usuarios (solo ADM) trae el nombre: cambia lo que devuelve, así que se crea de nuevo.
drop function public.listar_usuarios();
create function public.listar_usuarios()
returns table (user_id uuid, correo text, rol app.rol, activo boolean, alta timestamptz, desactivado_at timestamptz, nombre text)
language plpgsql stable security definer set search_path = ''
as $$
declare v_org uuid;
begin
  perform app.exigir_rol('ADM');
  v_org := app.org_actual();
  return query
    select t.user_id, t.correo, t.rol, t.activo, t.alta, t.desactivado_at, t.nombre
    from (
      select distinct on (ur.user_id) ur.user_id, u.email::text as correo, ur.rol, ur.activo, ur.desactivado_at, ur.nombre,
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

-- ---------------------------------------------------------------- el delegado que supervisa los arqueos
-- Aparte de los usuarios: el delegado puede no tener cuenta.
alter table app.cierre_config add column delegado_supervisor text check (length(delegado_supervisor) between 1 and 80);
comment on table app.cierre_config is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Configuración del cierre del día","registro":["org_id"]}';

create function public.guardar_delegado_supervisor(p_nombre text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_nombre text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_nombre := app.obl_texto(to_jsonb(p_nombre), 'El nombre del delegado', 80, false);
  insert into app.cierre_config (org_id, delegado_supervisor) values (v_org, v_nombre)
  on conflict (org_id) do update set delegado_supervisor = excluded.delegado_supervisor;
end $$;
revoke execute on function public.guardar_delegado_supervisor(text) from public, anon;
grant execute on function public.guardar_delegado_supervisor(text) to authenticated;

select pg_temp.parche_firmas('public.cierre_configuracion()', $a$'salta_domingo', coalesce($a$,
  $d$'delegado_supervisor', (select x.delegado_supervisor from app.cierre_config x where x.org_id = v_org),
    'salta_domingo', coalesce($d$);

-- Al cerrar el arqueo queda quién supervisaba: si después cambia el delegado, el impreso viejo no cambia.
alter table app.arqueo add column supervisor_nombre text;
create function app.arqueo_supervisor() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  new.supervisor_nombre := (select x.delegado_supervisor from app.cierre_config x where x.org_id = new.org_id);
  return new;
end $$;
revoke execute on function app.arqueo_supervisor() from public, anon, authenticated;
create trigger arqueo_supervisor before insert on app.arqueo for each row execute function app.arqueo_supervisor();

-- ---------------------------------------------------------------- lo que sale impreso
-- Arqueo: responsable = quien contó. La segunda firma (supervisor_nombre):
--   en la caja del delegado, donde él entrega, el usuario VEN que la tiene asignada (si son dos, en blanco), nunca el supervisor configurado;
--   en las demás, el guardado al cerrar (si no había, en blanco) y, mientras no se cierra, el de hoy.
select pg_temp.parche_firmas('app.arqueo_conteo_json(uuid, uuid)', $a$'del_delegado', exists$a$,
  $d$'responsable_nombre', app.nombre_de(c.org_id, c.creado_por),
    'supervisor_nombre', case
      when exists (select 1 from app.caja_usuario x join app.usuario_rol r on r.org_id = x.org_id and r.user_id = x.user_id
                   where x.org_id = c.org_id and x.caja_id = c.caja_id and r.activo and r.rol = 'VEN')
        then (select case when count(*) = 1 then min(r.nombre) end from app.caja_usuario x join app.usuario_rol r on r.org_id = x.org_id and r.user_id = x.user_id
              where x.org_id = c.org_id and x.caja_id = c.caja_id and r.activo and r.rol = 'VEN')
      when a.id is not null then a.supervisor_nombre
      else (select x.delegado_supervisor from app.cierre_config x where x.org_id = c.org_id) end,
    'del_delegado', exists$d$);

-- Los arqueos cerrados del último cierre, para imprimirlos juntos, y las cajas que quedaron sin arqueo: con dinero, o contadas sin cerrar.
select pg_temp.parche_firmas('public.cierre_estado()', $a$'usuario', (select u.email::text from auth.users u where u.id = f.creado_por),$a$,
  $d$'usuario', (select u.email::text from auth.users u where u.id = f.creado_por),
        'arqueos', coalesce((select jsonb_agg(cc.conteo_id order by k.codigo) from app.cierre_caja cc
            join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id
            join app.arqueo a on a.org_id = cc.org_id and a.conteo_id = cc.conteo_id
            where cc.org_id = f.org_id and cc.fin_id = f.id), '[]'::jsonb),
        'sin_arqueo', coalesce((select jsonb_agg(k.nombre order by k.codigo) from app.cierre_caja cc
            join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id
            where cc.org_id = f.org_id and cc.fin_id = f.id and (cc.saldo_libros <> 0 or cc.conteo_id is not null)
              and not exists (select 1 from app.arqueo a where a.org_id = cc.org_id and a.conteo_id = cc.conteo_id)), '[]'::jsonb),$d$);

-- Recibos en carta: quién cobró (en lo pasado del talonario, no quien lo pasó) y el C.I. del interesado, solo si el nombre impreso es el de la persona registrada y el rol que
-- imprime ve datos personales (la auxiliar solo ve el C.I. enmascarado: en su recibo queda en blanco y se escribe a mano).
select pg_temp.parche_firmas('public.imprimir_recibos(uuid[])', $a$'beneficiario', coalesce(d.beneficiario, pe.nombre),$a$,
  $d$'beneficiario', coalesce(d.beneficiario, pe.nombre), 'responsable', app.nombre_de(o.org_id, coalesce(o.cobrado_por, o.creado_por)),
           'documento', case when coalesce(d.beneficiario, pe.nombre) = pe.nombre and app.ve_datos_personales(app.rol_actual()) then pe.documento end,$d$);
select pg_temp.parche_firmas('public.imprimir_recibos(uuid[])', $a$'pagador', coalesce(d.beneficiario, pe.nombre),$a$,
  $d$'pagador', coalesce(d.beneficiario, pe.nombre), 'responsable', app.nombre_de(o.org_id, coalesce(o.cobrado_por, o.creado_por)),
           'documento', case when coalesce(d.beneficiario, pe.nombre) = pe.nombre and app.ve_datos_personales(app.rol_actual()) then pe.documento end,$d$);

drop function pg_temp.parche_firmas(regprocedure, text, text);
