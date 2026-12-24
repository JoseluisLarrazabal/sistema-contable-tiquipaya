-- DEV-03: errores de la aplicación visibles para el equipo. Vercel (plan gratuito) conserva sus registros muy poco tiempo y no recoge los
-- del navegador. Guarda fallos técnicos, nunca datos de una persona a propósito: sin parámetros de la dirección, sin formulario y sin usuario.
-- Un error repetido suma en la misma fila: la tabla crece con los errores distintos, no con las veces.
create table app.error_sistema (
  huella text primary key,
  ruta text not null,
  mensaje text not null,
  veces int not null default 1,
  primera timestamptz not null default now(),
  ultima timestamptz not null default clock_timestamp()
);
create index error_sistema_ultima on app.error_sistema (ultima desc);
alter table app.error_sistema enable row level security;
comment on table app.error_sistema is 'Fallos técnicos de la aplicación, de toda la instalación (por eso no lleva org_id). Escribe solo el servidor con la clave de servicio; lee ADM.';

create function public.registrar_error(p_ruta text, p_mensaje text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_ruta text := left(coalesce(p_ruta, ''), 200);
  v_mensaje text := left(btrim(coalesce(p_mensaje, '')), 1000);
begin
  if v_mensaje = '' then return; end if;
  -- Un identificador o un número largo no distinguen un error de otro; un código corto (429, 57014) sí.
  insert into app.error_sistema as e (huella, ruta, mensaje)
  values (md5(v_ruta || '|' || regexp_replace(v_mensaje, '[0-9a-f]{8}-[0-9a-f-]{27}|[0-9]{6,}', '#', 'g')), v_ruta, v_mensaje)
  on conflict (huella) do update set veces = e.veces + 1, ultima = clock_timestamp(), mensaje = excluded.mensaje;
  -- Tope: quien repita textos inventados no llena la base.
  delete from app.error_sistema e where e.huella in (select x.huella from app.error_sistema x order by x.ultima desc, x.huella offset 1000);
end $$;
revoke execute on function public.registrar_error(text, text) from public, anon, authenticated;
grant execute on function public.registrar_error(text, text) to service_role;

create function public.errores_sistema() returns table (ruta text, mensaje text, veces int, primera timestamptz, ultima timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform app.exigir_rol('ADM');
  return query select e.ruta, e.mensaje, e.veces, e.primera, e.ultima from app.error_sistema e order by e.ultima desc limit 100;
end $$;
revoke execute on function public.errores_sistema() from public, anon;
grant execute on function public.errores_sistema() to authenticated;
