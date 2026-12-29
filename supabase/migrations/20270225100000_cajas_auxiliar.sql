-- La auxiliar entra a «Cajas y arqueo» y ve solo las cajas que ella cuenta (CTO, 29-dic): sus saldos y sus movimientos. Solo lectura.
-- Se cambia sobre la definición vigente para no repetir las dos funciones enteras.
do $$
declare
  v_x record;
  v_def text;
begin
  for v_x in select * from (values
    ('public.caja_diaria(date, date)', 'where k.org_id = v_org' || chr(10) || '  order by',
     'where k.org_id = v_org and (app.rol_actual() <> ''AUX'' or k.id in (select app.cajas_a_la_vista(v_org)))' || chr(10) || '  order by'),
    ('public.movimientos_caja(uuid, date, date)', 'perform app.exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'', ''AUX'');',
     'perform app.exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'', ''AUX'');' || chr(10) || '  perform app.exigir_contar(v_org, p_caja); -- la de otra persona, no')
  ) t(fn, viejo, nuevo) loop
    v_def := replace(pg_get_functiondef(v_x.fn::regprocedure), 'exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'')', 'exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'', ''AUX'')');
    if position('''AUX''' in v_def) = 0 or position(v_x.viejo in v_def) = 0 then
      raise exception '% cambió: revisar la migración de las cajas de la auxiliar', v_x.fn;
    end if;
    execute replace(v_def, v_x.viejo, v_x.nuevo);
  end loop;
end $$;
