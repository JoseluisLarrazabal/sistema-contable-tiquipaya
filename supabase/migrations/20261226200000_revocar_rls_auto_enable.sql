-- Supabase crea en proyectos nuevos public.rls_auto_enable(), la función de un event trigger que activa RLS
-- en las tablas nuevas de public. Viene ejecutable por anon y authenticated (avisos 0028 y 0029 del asesor).
-- No hace falta que nadie la llame: el event trigger corre igual. El stack local no la tiene, de ahí el if.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end
$$;
