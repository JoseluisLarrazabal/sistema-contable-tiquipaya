-- CTO, 30-dic (lo pide la contadora): Fiscalización deja de ver la Bitácora. Conserva Reportes, Contabilidad y lo demás; ADM, CON y VEN no cambian.
-- Sin datos que tocar. La web publicada hoy le sigue mostrando el menú hasta el despliegue: al abrirlo, la base le dice que no.

create or replace function pg_temp.parche(p_def text, p_antes text, p_despues text, p_veces int default 1) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception 'la función cambió: revisar la migración de la bitácora de Fiscalización («%»)', p_antes;
  end if;
  return replace(p_def, p_antes, p_despues);
end $$;

do $do$
declare
  f regprocedure;
begin
  foreach f in array array[
    'public.actividad(date,date,uuid,text,text,text,int)', 'public.actividad_resumen(date,date,uuid,text,text)', 'public.actividad_opciones()',
    'public.bitacora(text,uuid,date,date,bigint,int)', 'public.bitacora_opciones()']::regprocedure[] loop
    execute pg_temp.parche(pg_get_functiondef(f), $a$app.exigir_rol('ADM', 'CON', 'VEN', 'FIS')$a$, $d$app.exigir_rol('ADM', 'CON', 'VEN')$d$);
  end loop;
  execute pg_temp.parche(pg_get_functiondef('app.actividad_ve_impresiones(app.rol)'::regprocedure), $a$('ADM', 'CON', 'FIS')$a$, $d$('ADM', 'CON')$d$);
end $do$;

-- v_bitacora corre con los permisos de quien consulta: con la política le alcanza.
alter policy audit_log_select on app.audit_log
  using (
    org_id = (select app.org_actual())
    and (select app.rol_actual()) in ('ADM', 'CON', 'VEN')
    and tabla <> all ((select app.bitacora_ocultas((select app.rol_actual())))::text[])
  );
