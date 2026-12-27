-- Reposición de material en el mismo recibo de la venta (Anett 27-dic). Cada reposición es una línea del concepto 10016 con su
-- detalle y su importe; no mueve inventario. public.vender no cambia de firma: p_datos admite «reposiciones»: [{detalle, importe}],
-- así que las llamadas de la web ya publicada siguen igual.

alter table app.operacion_linea add column detalle text check (length(detalle) <= 200);
create index inventario_envio_operacion on app.inventario_envio (org_id, operacion_id);

-- Una venta de «Vender material», lleve artículos o solo reposiciones (esas no dejan movimiento de inventario).
create function app.es_venta(p_org uuid, p_operacion uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.inventario_movimiento m where m.org_id = p_org and m.operacion_id = p_operacion)
      or exists (select 1 from app.inventario_envio v where v.org_id = p_org and v.operacion_id = p_operacion);
$$;
revoke execute on function app.es_venta(uuid, uuid) from public, anon, authenticated;

-- Las líneas que pide la venta, ya revisadas. Quién puede, el precio y si sigue activo los dice el concepto 10016.
create function app.venta_reposiciones(p_org uuid, p_hoy date, p_lista jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_k app.concepto;
  v_precio numeric;
  v_x jsonb;
  v_det text;
  v_imp numeric;
  v_res jsonb := '[]'::jsonb;
begin
  if coalesce(jsonb_typeof(p_lista), 'null') = 'null' then
    return v_res;
  end if;
  if jsonb_typeof(p_lista) <> 'array' or jsonb_array_length(p_lista) > 10 then
    raise exception 'las reposiciones son una lista de hasta 10' using errcode = 'P0001';
  end if;
  if jsonb_array_length(p_lista) = 0 then
    return v_res;
  end if;
  select * into v_k from app.concepto k where k.org_id = p_org and k.codigo = '10016' for share;
  if not found or not v_k.activo or v_k.naturaleza not in ('ingreso_libre', 'ingreso_restringido') or v_k.uso is not null or v_k.requisito is not null then
    raise exception 'el concepto 10016 (reposición de material) no está disponible: avisa a Contabilidad' using errcode = 'P0001', hint = 'recargar';
  end if;
  if not (app.rol_actual() = any (v_k.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para cobrar %', v_k.nombre using errcode = '42501';
  end if;
  if not v_k.importe_libre then
    select t.precio into v_precio from app.tarifa t where t.org_id = p_org and t.concepto_id = v_k.id and t.vigente_desde <= p_hoy
    order by t.vigente_desde desc limit 1;
    if not found then
      raise exception '% no tiene precio: pide a Contabilidad que lo ponga', v_k.nombre using errcode = 'P0001', hint = 'recargar';
    end if;
  end if;
  for v_x in select value from jsonb_array_elements(p_lista) loop
    perform app.obl_claves(v_x, array['detalle', 'importe'], 'la reposición');
    v_det := app.obl_texto(v_x -> 'detalle', 'detalle de la reposición', 200, true);
    v_imp := app.num_json(v_x -> 'importe', 'importe', 2);
    if v_imp is null or v_imp < 0.10 or v_imp > 999999.99 then
      raise exception 'el importe de cada reposición va de 0,10 a 999.999,99' using errcode = 'P0001';
    end if;
    if not v_k.importe_libre and v_imp <> v_precio then
      raise exception 'el precio de % cambió: ahora son Bs %. Recarga los datos y vuelve a cobrar', v_k.nombre, v_precio using errcode = 'P0001', hint = 'recargar';
    end if;
    v_res := v_res || jsonb_build_object('concepto', v_k.codigo, 'cantidad', 1, 'importe', v_imp, 'detalle', v_det);
  end loop;
  return v_res;
end $$;
revoke execute on function app.venta_reposiciones(uuid, date, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- cambios puntuales en funciones vigentes
-- Nombre propio: desde cero, migraciones anteriores dejan otro pg_temp.parchar con otra firma en la misma sesión.
create function pg_temp.parchar_repo(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de reposición («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- La línea guarda su detalle, y la anulación lo copia.
select pg_temp.parchar_repo('app.registrar_operacion(jsonb, boolean)', $a$'semana', 'gestion', 'tarifa'];$a$, $d$'semana', 'gestion', 'tarifa', 'detalle'];$d$);
select pg_temp.parchar_repo('app.registrar_operacion(jsonb, boolean)', $a$app.num_json(v_l -> 'tarifa', 'tarifa', 2));$a$,
  $d$app.num_json(v_l -> 'tarifa', 'tarifa', 2), 'detalle', v_l ->> 'detalle');$d$);
select pg_temp.parchar_repo('app.registrar_operacion(jsonb, boolean)', 'semana, gestion, precio_tarifa)', 'semana, gestion, precio_tarifa, detalle)');
select pg_temp.parchar_repo('app.registrar_operacion(jsonb, boolean)', 'x.semana, x.gestion, x.precio_tarifa', 'x.semana, x.gestion, x.precio_tarifa, x.detalle');
select pg_temp.parchar_repo('app.registrar_operacion(jsonb, boolean)', 'gestion int, precio_tarifa numeric)', 'gestion int, precio_tarifa numeric, detalle text)');
select pg_temp.parchar_repo('app.anular_operacion(uuid, date, text, boolean)', 'centro_costo_id, semana, gestion)', 'centro_costo_id, semana, gestion, detalle)');
select pg_temp.parchar_repo('app.anular_operacion(uuid, date, text, boolean)', 'select org_id, v_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion',
  'select org_id, v_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion, detalle');

-- La venta: reposiciones opcionales, con o sin artículos, en el mismo recibo y el mismo total.
select pg_temp.parchar_repo('public.vender(text, jsonb)', $a$'vehiculo_id', 'caja']$a$, $d$'vehiculo_id', 'caja', 'reposiciones']$d$);
select pg_temp.parchar_repo('public.vender(text, jsonb)', 'v_visto numeric;', E'v_visto numeric;\n  v_repo jsonb;');
select pg_temp.parchar_repo('public.vender(text, jsonb)', $a$v_lineas := app.inventario_lineas(v_org, p_datos -> 'lineas', false);$a$,
  $d$v_lineas := case when p_datos -> 'lineas' = '[]'::jsonb and jsonb_typeof(p_datos -> 'reposiciones') = 'array' and p_datos -> 'reposiciones' <> '[]'::jsonb
                   then '[]'::jsonb else app.inventario_lineas(v_org, p_datos -> 'lineas', false) end;$d$);
select pg_temp.parchar_repo('public.vender(text, jsonb)', 'from jsonb_array_elements(v_lineas) x) order by k.id for share;',
  $d$from jsonb_array_elements(v_lineas) x union all select '10016' where p_datos ? 'reposiciones') order by k.id for share;$d$);
select pg_temp.parchar_repo('public.vender(text, jsonb)', 'if v_visto is distinct from v_total then',
  $d$v_repo := app.venta_reposiciones(v_org, v_hoy, p_datos -> 'reposiciones');
  v_ops := v_ops || v_repo;
  v_total := v_total + (select coalesce(sum((x ->> 'importe')::numeric), 0) from jsonb_array_elements(v_repo) x);
  if v_visto is distinct from v_total then$d$);

-- El asiento dice qué se repuso.
select pg_temp.parchar_repo('app.glosa_operacion(app.operacion)', $a$then ' (' || trim_scale(l.cantidad) || ')' else '' end, ', ' order by l.n)$a$,
  $d$then ' (' || trim_scale(l.cantidad) || ')' else '' end || coalesce(': ' || l.detalle, ''), ', ' order by l.n)$d$);

-- Ventas de hoy e impresión: la venta de solo reposiciones también es una venta.
select pg_temp.parchar_repo('public.ventas_de_hoy()',
  $a$exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id and m.clase = 'venta')$a$,
  'app.es_venta(o.org_id, o.id)');
select pg_temp.parchar_repo('public.imprimir_recibos(uuid[])',
  $a$(o.sentido = 'entrada' and exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id))$a$,
  $d$(o.sentido = 'entrada' and app.es_venta(o.org_id, o.id))$d$);
select pg_temp.parchar_repo('public.imprimir_recibos(uuid[])',
  'and exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id)) then',
  'and app.es_venta(o.org_id, o.id)) then');
select pg_temp.parchar_repo('public.imprimir_recibos(uuid[])',
  'and not exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id)) then',
  'and not app.es_venta(o.org_id, o.id)) then');
select pg_temp.parchar_repo('public.imprimir_recibos(uuid[])',
  'and exists (select 1 from app.inventario_movimiento m where m.org_id = x.org_id and m.operacion_id = x.operacion_id)',
  'and app.es_venta(x.org_id, x.operacion_id)');
select pg_temp.parchar_repo('public.imprimir_recibos(uuid[])', $a$'concepto_nombre', c.nombre,$a$, $d$'concepto_nombre', c.nombre || coalesce(': ' || x.detalle, ''),$d$);
-- Un concepto de importe libre no guarda precio: en el recibo su precio unitario es el importe, no 0,00.
select pg_temp.parchar_repo('public.imprimir_recibos(uuid[])', $a$'precio', x.precio, 'importe', x.importe)$a$, $d$'precio', coalesce(x.precio, x.importe), 'importe', x.importe)$d$);

-- Informe de otros ingresos (20270208500000): la reposición cobrada en una venta, que no tiene detalle de operación, también sale.
-- De una venta entran solo sus reposiciones: los artículos van en el informe de ventas de materiales.
select pg_temp.parchar_repo('public.informe_movimientos(text,date,date,text,text,integer,integer)',
  'join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = coalesce(o.revierte_a, o.id)',
  'left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = coalesce(o.revierte_a, o.id)');
select pg_temp.parchar_repo('public.informe_movimientos(text,date,date,text,text,integer,integer)',
  'coalesce(d.beneficiario, p.nombre) as persona,', 'coalesce(d.beneficiario, p.nombre) as persona, d.operacion_id is not null as con_detalle,');
select pg_temp.parchar_repo('public.informe_movimientos(text,date,date,text,text,integer,integer)',
  $a$else o.sentido = 'entrada' and o.serie not in ('HR', 'AH', 'EG') end$a$,
  $d$else o.sentido = 'entrada' and o.serie not in ('HR', 'AH', 'EG') end
      and (d.operacion_id is not null or exists (select 1 from app.operacion_linea x where x.org_id = v_org and x.operacion_id = o.id and x.detalle is not null))$d$);
select pg_temp.parchar_repo('public.informe_movimientos(text,date,date,text,text,integer,integer)',
  'join app.caja c on c.org_id = v_org and c.id = o.caja_id',
  E'join app.caja c on c.org_id = v_org and c.id = o.caja_id\n    where o.con_detalle or l.detalle is not null');

drop function pg_temp.parchar_repo(regprocedure, text, text);

notify pgrst, 'reload schema';
