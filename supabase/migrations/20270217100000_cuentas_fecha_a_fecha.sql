-- Contadora, punto 15: las cuentas por cobrar y por pagar, de fecha a fecha. «desde» y «hasta» son opcionales y filtran por la fecha en
-- que nació la deuda: la web publicada, que no los envía, sigue igual. Va dentro de la función para que los totales salgan de lo filtrado.

-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create function pg_temp.parche_cxc_fechas(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  v_n int := (length(v_def) - length(replace(v_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche de % esperaba 1 coincidencia y halló %: %', p_f, v_n, p_viejo;
  end if;
  execute replace(v_def, p_viejo, p_nuevo);
end $$;

select pg_temp.parche_cxc_fechas('public.lista_obligaciones(jsonb)', $v$array['tipo', 'persona_id', 'vehiculo_id', 'estado', 'cuenta']$v$,
  $n$array['tipo', 'persona_id', 'vehiculo_id', 'estado', 'cuenta', 'desde', 'hasta']$n$);

select pg_temp.parche_cxc_fechas('public.lista_obligaciones(jsonb)', $v$and (p_filtros ->> 'cuenta' is null or d.cuenta_codigo = p_filtros ->> 'cuenta')$v$,
  $n$and (p_filtros ->> 'cuenta' is null or d.cuenta_codigo = p_filtros ->> 'cuenta')
      and (p_filtros ->> 'desde' is null or d.fecha >= (p_filtros ->> 'desde')::date)
      and (p_filtros ->> 'hasta' is null or d.fecha <= (p_filtros ->> 'hasta')::date)$n$);
