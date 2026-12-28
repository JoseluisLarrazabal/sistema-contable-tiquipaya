-- En «Ver» (movimientos de caja) se muestra el nombre del usuario que registró, no su correo.

create function pg_temp.parche(p_fn regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception 'parche sin aplicar en %: %', p_fn, left(p_antes, 80);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parche('public.movimientos_caja(uuid, date)'::regprocedure,
  $a$(select u.email::text from auth.users u where u.id = o.creado_por),$a$,
  $d$coalesce(app.nombre_de(v_org, o.creado_por), (select u.email::text from auth.users u where u.id = o.creado_por)),$d$);

drop function pg_temp.parche(regprocedure, text, text);
