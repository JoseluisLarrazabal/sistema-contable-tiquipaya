-- «Reposición de material» (concepto 10016): importe variable y la cobra también la auxiliar (CEO y contadora, 22-dic).
-- Es el único concepto de importe libre que admite a la ventanilla: exige escribir qué se repuso y sale en el recibo y en el asiento.
alter table app.concepto drop constraint concepto_aux_solo_venta;
alter table app.concepto add constraint concepto_aux_solo_venta check (array_position(roles_habilitados, 'AUX'::app.rol) is null
  or (naturaleza in ('ingreso_libre', 'ingreso_restringido', 'material') and not importe_libre)
  or (codigo = '10016' and naturaleza in ('ingreso_libre', 'ingreso_restringido') and importe_libre));

-- En «Otros ingresos» el detalle no es obligatorio: ahí la auxiliar sigue sin escribir importes.
create function pg_temp.cambiar_ingreso(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar esta migración («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
select pg_temp.cambiar_ingreso(p.oid, '    raise exception ''tu rol no está habilitado para el concepto %'', v_conc.codigo using errcode = ''42501'';
  end if;
', '    raise exception ''tu rol no está habilitado para el concepto %'', v_conc.codigo using errcode = ''42501'';
  end if;
  if v_rol = ''AUX'' and v_conc.importe_libre then
    raise exception ''% se cobra en «Vender material», con su detalle'', v_conc.nombre using errcode = ''P0001'';
  end if;
') from pg_proc p where p.oid = 'public.registrar_ingreso'::regproc;
drop function pg_temp.cambiar_ingreso(regprocedure, text, text);

-- Los tres roles son la opción «También ventanilla» de la pantalla: incluye a Administración.
update app.concepto set roles_habilitados = '{ADM,CON,AUX}'
where codigo = '10016' and importe_libre and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not 'AUX' = any (roles_habilitados);
