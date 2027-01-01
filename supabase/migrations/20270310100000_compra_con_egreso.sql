-- Puntos 6 y 7 del 31-dic: la compra de material al contado lleva número de egreso (EG) y su comprobante. Los conceptos de artículo son de la
-- serie de venta (MV) y se comparten entre venta y compra: la serie la decide el sentido. Lo ya registrado no se renumera.

create function pg_temp.parchar_31dic(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de la compra con egreso («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- Salida sin destino y solo de artículos: una compra.
create function app.serie_compra(p_org uuid, p_sentido text, p_con_destino boolean, p_conceptos uuid[], p_serie text) returns text
language sql stable security definer set search_path = ''
as $$
  select case when p_sentido = 'salida' and not p_con_destino
                   and not exists (select 1 from app.concepto k where k.org_id = p_org and k.id = any (p_conceptos) and k.naturaleza <> 'material')
              then 'EG' else p_serie end
$$;
revoke execute on function app.serie_compra(uuid, text, boolean, uuid[], text) from public, anon, authenticated;

select pg_temp.parchar_31dic('app.registrar_operacion(jsonb,boolean)',
  'if exists (select 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) and not k.activo) then',
  'v_serie := app.serie_compra(v_org, v_sentido, v_dest is not null, v_conceptos, v_serie);
  if exists (select 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) and not k.activo) then');

select pg_temp.parchar_31dic('app.operacion_verificar_id(uuid,uuid)',
  'if v_o.revierte_a is null and (v_series <> 1 or v_serie <> v_o.serie) then',
  'v_serie := app.serie_compra(p_org, v_o.sentido, v_o.caja_destino_id is not null,
    (select array_agg(l.concepto_id) from app.operacion_linea l where l.org_id = p_org and l.operacion_id = p_id), v_serie);
  if v_o.revierte_a is null and (v_series <> 1 or v_serie <> v_o.serie) then');

-- El detalle (proveedor y qué se compró) es lo que hace que la compra salga en «Egresos de hoy» y se imprima. Después de contabilizar, para
-- que la glosa del asiento siga igual.
select pg_temp.parchar_31dic('public.comprar_articulos(text,jsonb)',
  'insert into app.inventario_envio (org_id, clave, huella, operacion_id, importe) values',
  'insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
    values (v_org, v_op, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_pers), app.glosa_compra(v_org, v_op), v_resp);
    insert into app.inventario_envio (org_id, clave, huella, operacion_id, importe) values');

create function app.glosa_compra(p_org uuid, p_operacion uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select left('Compra de ' || string_agg(l.cantidad::float8 || ' × ' || k.nombre || coalesce(': ' || l.detalle, ''), ', ' order by l.n), 500)
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = p_org and l.operacion_id = p_operacion
$$;
revoke execute on function app.glosa_compra(uuid, uuid) from public, anon, authenticated;

-- El informe de egresos salta las líneas de ventas y compras sin detalle escrito: la compra con número EG entra, para que no falten números.
select pg_temp.parchar_31dic('public.informe_movimientos'::regproc,
  'd.operacion_id is not null and not app.es_venta(o.org_id, coalesce(o.revierte_a, o.id)) as con_detalle',
  'd.operacion_id is not null and (o.sentido = ''salida'' or not app.es_venta(o.org_id, coalesce(o.revierte_a, o.id))) as con_detalle');

-- Comprobante de egreso para la compra, también para las antiguas (serie MV, sin detalle: hasta hoy no se podían imprimir).
select pg_temp.parchar_31dic('public.imprimir_recibos(uuid[])',
  'or (o.sentido = ''entrada'' and app.es_venta(o.org_id, o.id))',
  'or app.es_venta(o.org_id, o.id)');
select pg_temp.parchar_31dic('public.imprimir_recibos(uuid[])',
  '|| case when o.serie = ''EG'' or (o.serie = ''AH'' and o.sentido = ''salida'') then jsonb_build_object(',
  '|| case when o.serie = ''EG'' or (o.sentido = ''salida'' and (o.serie = ''AH'' or app.es_venta(o.org_id, o.id))) then jsonb_build_object(
           ''egreso'', true,');
select pg_temp.parchar_31dic('public.imprimir_recibos(uuid[])', '''glosa'', d.glosa, ''respaldo'', d.respaldo,',
  '''glosa'', case when o.sentido = ''salida'' and app.es_venta(o.org_id, o.id)
               and (select count(*) from app.operacion_linea x where x.org_id = o.org_id and x.operacion_id = o.id) > 1
             then ''Compra de materiales'' -- con varios artículos, la tabla ya los dice: repetirlos alarga el papel
             else coalesce(d.glosa, app.glosa_compra(o.org_id, o.id)) end,
           ''respaldo'', coalesce(d.respaldo, o.numero_externo),');

-- La compra guarda el costo de la línea, no el precio: el unitario del comprobante sale de dividirlo (antes repetía el total).
select pg_temp.parchar_31dic('public.imprimir_recibos(uuid[])', 'coalesce(l.precio, l.importe)', 'coalesce(l.precio, round(l.importe / l.cantidad, 2))');
select pg_temp.parchar_31dic('public.imprimir_recibos(uuid[])', 'coalesce(x.precio, x.importe)', 'coalesce(x.precio, round(x.importe / x.cantidad, 2))');

drop function pg_temp.parchar_31dic(regprocedure, text, text);
