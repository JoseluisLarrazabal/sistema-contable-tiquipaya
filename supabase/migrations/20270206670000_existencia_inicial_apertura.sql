-- La existencia inicial de materiales es un saldo de apertura, como los demás: su asiento lleva ese tipo.
-- Con «ajuste», el estado de cambios en el patrimonio la mostraba como un movimiento del año y no como patrimonio inicial.
-- Contra un ingreso o un gasto (corrige el resultado) sigue siendo un ajuste.
do $$
declare
  v_def text := pg_get_functiondef('public.cargar_existencia_inicial(text, jsonb)'::regprocedure);
  v_viejo text := 'v_asi := app.crear_asiento(v_hoy, ''ajuste'',';
begin
  if position(v_viejo in v_def) = 0 then
    raise exception 'cambió public.cargar_existencia_inicial: revisar esta migración';
  end if;
  execute replace(v_def, v_viejo, 'v_asi := app.crear_asiento(v_hoy, case when exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, v_hoy)
    and c.codigo = v_contra ->> ''cuenta'' and c.clase in (''ingreso'', ''gasto'')) then ''ajuste''::app.tipo_asiento else ''apertura'' end,');
end $$;
