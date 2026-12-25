-- La existencia inicial de materiales es un saldo de apertura, como los demás: su asiento lleva ese tipo.
-- Con «ajuste», el estado de cambios en el patrimonio la mostraba como un movimiento del año y no como patrimonio inicial.
-- Sigue siendo un ajuste contra un ingreso o un gasto (la contrapartida lleva fondo) y cuando ya hay una gestión cerrada: el patrimonio inicial debe ser el que se emitió.
do $$
declare
  v_def text := pg_get_functiondef('public.cargar_existencia_inicial(text, jsonb)'::regprocedure);
  v_viejo text := 'v_asi := app.crear_asiento(v_hoy, ''ajuste'',';
begin
  if position(v_viejo in v_def) = 0 then
    raise exception 'cambió public.cargar_existencia_inicial: revisar esta migración';
  end if;
  execute replace(v_def, v_viejo, 'v_asi := app.crear_asiento(v_hoy, case when v_contra ? ''centro_costo'' or exists (select 1 from app.gestion g where g.org_id = v_org and g.etapa = ''cerrada'')
    then ''ajuste''::app.tipo_asiento else ''apertura'' end,');
end $$;
