-- El sistema empieza de cero (CTO, 25-dic-2026): una gestión que empezó antes de usarlo no pide datos ni se debe.
-- Antes salía «sin datos» y no dejaba vender hasta que la contadora cargara las hojas de ese año. Si ella carga las previas de un
-- vehículo, esa gestión se sigue contando como siempre. Un vehículo registrado tarde, con el sistema ya en uso, también sigue pidiendo sus datos.
do $$
declare
  v_def text := pg_get_functiondef('app.faltante_hojas_a(uuid, uuid, int, int, date, date)'::regprocedure);
  v_viejo text := $q$> v_ini then
      return query select 'sin_datos', 0, 0, 0, 0, false, 0, 0, null::text;$q$;
begin
  if (length(v_def) - length(replace(v_def, v_viejo, ''))) <> length(v_viejo) then
    raise exception 'faltante_hojas_a cambió: revisar esta migración';
  end if;
  execute replace(v_def, v_viejo, $q$> v_ini then
      return query select 'al_dia', 0, 0, 0, 0, true, 0, 0, 'Anterior al inicio del sistema'::text;$q$);
end $$;
