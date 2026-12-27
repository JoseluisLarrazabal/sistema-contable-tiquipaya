-- Pagar una deuda (sueldo, proveedor, garantía) desde el banco general, con cheque o transferencia, como ya se hace en Egresos (CEO: egresos desde el banco).
-- Hallado al recorrer el banco y las planillas (27-dic): con el pase diario las cajas amanecen en cero y había que traer el dinero del banco a la caja para pagar.
-- Cobrar una deuda sigue entrando por una caja: el depósito es un traspaso. Los cuerpos son los vigentes; cambian solo estas líneas.
create function pg_temp.cambiar_pago_deuda(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar esta migración («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
select pg_temp.cambiar_pago_deuda('public.cobrar_pagar_obligacion(text, jsonb)',
  '''retencion'', ''nueva_fecha''], ''el movimiento'');',
  '''retencion'', ''nueva_fecha'', ''respaldo''], ''el movimiento'');');
select pg_temp.cambiar_pago_deuda('public.cobrar_pagar_obligacion(text, jsonb)',
  '  v_ret numeric := 0;
',
  '  v_ret numeric := 0;
  v_resp text;
');
select pg_temp.cambiar_pago_deuda('public.cobrar_pagar_obligacion(text, jsonb)',
  '''la glosa'', 500, false);
',
  '''la glosa'', 500, false);
  v_resp := app.obl_texto(p_datos -> ''respaldo'', ''el respaldo'', 200, false);
');
select pg_temp.cambiar_pago_deuda('public.cobrar_pagar_obligacion(text, jsonb)',
  'if v_caja.tipo <> ''ingresos'' then
    raise exception ''las deudas se mueven con una caja general'' using errcode = ''P0001'';',
  'if v_caja.tipo = ''banco'' and v_d.tipo = ''pagar'' then
    if v_caja.uso is distinct from ''general'' then
      raise exception ''El banco de ahorros guarda dinero de los socios: no paga deudas.'' using errcode = ''P0001'';
    end if;
    if coalesce(v_resp, '''') !~ ''[0-9]'' then
      raise exception ''Escribe el número del cheque o de la transferencia.'' using errcode = ''P0001'';
    end if;
  elsif v_caja.tipo <> ''ingresos'' then
    raise exception ''las deudas se cobran con una caja general y se pagan con una caja general o el banco general'' using errcode = ''P0001'';');
select pg_temp.cambiar_pago_deuda('public.cobrar_pagar_obligacion(text, jsonb)',
  '|| v_d.codigo), null);',
  '|| v_d.codigo), v_resp);');
select pg_temp.cambiar_pago_deuda('app.operacion_tesoreria()',
  'and coalesce(new.idempotency_key, '''') !~ ''^(egreso|banco):'' then',
  'and coalesce(new.idempotency_key, '''') !~ ''^(egreso|banco):''
       and not (new.sentido = ''salida'' and coalesce(new.idempotency_key, '''') like ''pago:%'') then');
select pg_temp.cambiar_pago_deuda('app.obligacion_movimiento_validar()',
  'and k.id = v_o.caja_id and k.tipo = ''ingresos'') then
      raise exception ''las deudas se mueven con una caja general'' using errcode = ''P0001'';',
  'and k.id = v_o.caja_id
                     and (k.tipo = ''ingresos'' or k.tipo = ''banco'' and k.uso = ''general'' and new.clase = ''aplicacion'' and v_d.tipo = ''pagar'')) then
      raise exception ''las deudas se cobran con una caja general y se pagan con una caja general o el banco general'' using errcode = ''P0001'';');
-- El respaldo de estos pagos es el número del cheque o de la transferencia: la conciliación lo compara con el del extracto.
select pg_temp.cambiar_pago_deuda(f, 'o.idempotency_key like ''banco:%''', 'o.idempotency_key ~ ''^(banco|pago):''')
from unnest(array['app.banco_estado(uuid, uuid, date)', 'public.relacionar_banco_auto(uuid, date)']::regprocedure[]) f;
drop function pg_temp.cambiar_pago_deuda(regprocedure, text, text);
