-- La auxiliar entra a «Cajas y arqueo» y ve solo las cajas que tiene asignadas (CTO, 29-dic): sus saldos y sus movimientos. Solo lectura.
-- La del delegado la sigue contando en el arqueo, pero no sale aquí.
-- Se cambia sobre la definición vigente para no repetir las dos funciones enteras.
do $$
declare
  v_x record;
  v_def text;
begin
  for v_x in select * from (values
    ('public.caja_diaria(date, date)', 'where k.org_id = v_org' || chr(10) || '  order by',
     'where k.org_id = v_org and (app.rol_actual() <> ''AUX'' or exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = auth.uid() and a.caja_id = k.id))' || chr(10) || '  order by'),
    ('public.movimientos_caja(uuid, date, date)', 'perform app.exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'', ''AUX'');',
     'perform app.exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'', ''AUX'');' || chr(10) || '  if app.rol_actual() = ''AUX'' and p_caja is not null and not exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = auth.uid() and a.caja_id = p_caja) then' || chr(10) ||
     '    raise exception ''Esa caja no está a tu cargo.'' using errcode = ''42501'';' || chr(10) || '  end if;')
  ) t(fn, viejo, nuevo) loop
    v_def := replace(pg_get_functiondef(v_x.fn::regprocedure), 'exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'')', 'exigir_rol(''ADM'', ''CON'', ''VEN'', ''FIS'', ''AUX'')');
    if position('''AUX''' in v_def) = 0 or position(v_x.viejo in v_def) = 0 then
      raise exception '% cambió: revisar la migración de las cajas de la auxiliar', v_x.fn;
    end if;
    execute replace(v_def, v_x.viejo, v_x.nuevo);
  end loop;
end $$;
