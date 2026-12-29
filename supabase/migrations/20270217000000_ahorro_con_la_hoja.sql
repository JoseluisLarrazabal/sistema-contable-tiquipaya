-- Contadora, puntos 2 y 3 (docs/plan-correcciones-contadora.md, parte 7): no hay ahorro por separado. El ahorro solo entra con la
-- venta de una hoja de ruta (app.cobrar), en su recibo aparte. Lo ya registrado se sigue viendo, anulando, pasando a otro socio y
-- devolviendo igual. No se toca ningún recibo ni se borra historia.

-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create function pg_temp.parche_ahorro(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  v_n int := (length(v_def) - length(replace(v_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche de % esperaba 1 coincidencia y halló %: %', p_f, v_n, p_viejo;
  end if;
  execute replace(v_def, p_viejo, p_nuevo);
end $$;

-- Siempre false. Solo las pruebas la reemplazan, dentro de su transacción, para crear los ahorros sueltos anteriores a esta regla.
create function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select false $$;
revoke execute on function app.admite_ahorro_suelto() from public;

-- registrar_ahorro es la única vía que creaba un ahorro sin hoja: registrar_ingreso, el banco, los egresos y las demás ya rechazan su
-- concepto, y el talonario de contingencia pasa por aquí. Va después de la clave: el reintento de uno ya registrado devuelve su recibo.
select pg_temp.parche_ahorro('public.registrar_ahorro(text,jsonb)', '  -- 1) plan (compartido) 2) periodo 3) caja (la bloquea registrar_operacion)', $p$  if not app.admite_ahorro_suelto() then
    raise exception 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.' using errcode = 'P0001';
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja (la bloquea registrar_operacion)$p$);

select pg_temp.parche_ahorro('app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text)',
  'cobra la hoja sin ahorro. Si corresponde, Contabilidad lo registra en Ahorros con un motivo.', 'cobra la hoja sin ahorro.');
