-- Punto 12 del 31-dic: la hoja de ruta marca «(DH)» junto al titular del vehículo que es doble herramienta.
do $$
declare
  v_def text := pg_get_functiondef('public.imprimir_recibos(uuid[])'::regprocedure);
  v_antes text := '''movil'', ve.nro_movil,';
begin
  if (length(v_def) - length(replace(v_def, v_antes, ''))) / length(v_antes) <> 1 then
    raise exception 'imprimir_recibos cambió: revisar la migración de la marca DH';
  end if;
  execute replace(v_def, v_antes, v_antes || ' ''dh'', ve.es_doble,');
end $$;
