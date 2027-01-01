-- Punto 16 del 31-dic: en «Falta pagar», lo pagado se filtra por la fecha del cobro (pedir solo hoy trae los cobros de hoy, sea cual sea la
-- semana que cubren). Lo que se debe sigue filtrándose por el lunes de la semana. La web anterior sigue funcionando con la misma firma.
do $$
declare
  v_funcion regprocedure;
  v_def text;
  v_cambio text[];
begin
  foreach v_funcion in array array['public.hojas_reporte(date,date)', 'public.frecuencias_reporte(date,date)']::regprocedure[] loop
    v_def := pg_get_functiondef(v_funcion);
    foreach v_cambio slice 1 in array array[
      ['pago_en as (select * from pago p where p.desde <= v_hasta and (p_desde is null or p.hasta >= p_desde)),',
       'pago_en as (select p.*, o.fecha from pago p join app.operacion o on o.org_id = v_org and o.id = p.operacion_id
             where o.fecha <= v_hasta and (p_desde is null or o.fecha >= p_desde)),'],
      ['select min(desde) from pago_en', 'select min(fecha) from pago_en']] loop
      if (length(v_def) - length(replace(v_def, v_cambio[1], ''))) / length(v_cambio[1]) <> 1 then
        raise exception '% cambió: revisar la migración de «Falta pagar» («%»)', v_funcion, v_cambio[1];
      end if;
      v_def := replace(v_def, v_cambio[1], v_cambio[2]);
    end loop;
    execute v_def;
  end loop;
end $$;
