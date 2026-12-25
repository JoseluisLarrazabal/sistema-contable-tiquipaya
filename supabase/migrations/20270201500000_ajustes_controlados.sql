-- CTB-13 e INV-03 (CEO, 23-dic): «No debemos limitar la capacidad de la contadora; debemos limitar la posibilidad de generar inconsistencias contables».
-- Las cuentas con detalle por persona o artículo siguen sin asiento manual libre; aquí están los ajustes que mueven a la vez el libro y ese detalle.

create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de ajustes («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- inventario: conteo físico y mínimo
alter table app.existencia add column minimo int check (minimo between 1 and 1000000); -- nulo: sin aviso
alter table app.inventario_movimiento drop constraint inventario_movimiento_clase_check;
alter table app.inventario_movimiento add constraint inventario_movimiento_clase_check check (clase in ('inicial', 'compra', 'venta', 'ajuste', 'anulacion'));

-- {articulo, contadas, quedan, valor?, cuenta, fondo?, motivo, respaldo}. «quedan» es lo que mostraba la pantalla: si cambió, se vuelve a contar.
create function public.ajustar_existencia(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_huella text := md5(p_datos::text);
  v_res jsonb;
  v_contadas numeric;
  v_quedan numeric;
  v_valor numeric;
  v_motivo text;
  v_respaldo text;
  v_nombre text;
  v_e app.existencia;
  v_dif int;
  v_contra jsonb;
  v_asi uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['articulo', 'contadas', 'quedan', 'valor', 'cuenta', 'fondo', 'motivo', 'respaldo'], 'el ajuste');
  v_contadas := app.num_json(p_datos -> 'contadas', 'unidades contadas', 0);
  v_quedan := app.num_json(p_datos -> 'quedan', 'quedan', 0);
  if v_contadas is null or v_contadas not between 0 and 1000000 or v_quedan is null then
    raise exception 'escribe cuántas unidades contaste' using errcode = 'P0001';
  end if;
  v_valor := app.num_json(p_datos -> 'valor', 'valor', 2);
  if v_valor <= 0 or v_valor > 999999999.99 then
    raise exception 'el valor debe ser mayor que cero' using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo', 200, true);
  v_respaldo := app.obl_texto(p_datos -> 'respaldo', 'el respaldo', 200, true);
  v_res := app.inventario_repetida(v_org, 'ajuste', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select k.nombre into v_nombre from app.existencia e join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  where e.org_id = v_org and k.codigo = p_datos ->> 'articulo';
  if not found then
    raise exception 'artículo % no encontrado', p_datos ->> 'articulo' using errcode = 'P0002';
  end if;
  select e.* into v_e from app.existencia e join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  where e.org_id = v_org and k.codigo = p_datos ->> 'articulo' for update of e;
  if v_e.cantidad <> v_quedan then
    raise exception 'mientras contabas cambió la existencia de %: ahora quedan %. Revisa el conteo', v_nombre, v_e.cantidad using errcode = 'P0001', hint = 'recargar';
  end if;
  v_dif := v_contadas::int - v_e.cantidad;
  if v_dif = 0 then
    raise exception 'el conteo coincide con el sistema: no hay nada que ajustar' using errcode = 'P0001';
  end if;
  -- Lo que falta sale a su costo promedio, como una venta. Lo que sobra entra al mismo promedio; si no quedaba ninguna, hay que decir cuánto vale.
  if v_dif < 0 or v_e.valor > 0 then
    if v_valor is not null then
      raise exception 'el valor lo calcula el sistema con el costo promedio' using errcode = 'P0001';
    end if;
    v_valor := round(v_e.valor * abs(v_dif) / v_e.cantidad, 2);
    if v_valor = 0 then
      raise exception 'el costo de esas unidades es menor que un centavo: no hay importe que asentar' using errcode = 'P0001';
    end if;
  elsif v_valor is null then
    raise exception 'no quedaba ninguna unidad con valor: escribe cuánto valen las que encontraste' using errcode = 'P0001';
  end if;
  v_contra := app.obl_contrapartida(v_org, app.obl_texto(p_datos -> 'cuenta', 'la cuenta', 20, true),
                                    app.obl_texto(p_datos -> 'fondo', 'el fondo', 50, false), v_hoy);
  v_asi := app.crear_asiento(v_hoy, 'ajuste',
    left('Ajuste de inventario, ' || case when v_dif < 0 then 'faltan ' else 'sobran ' end || abs(v_dif) || ' de ' || v_nombre || ': ' || v_motivo || ', respaldo ' || v_respaldo, 500),
    case when v_dif < 0 then jsonb_build_array(v_contra || jsonb_build_object('debe', v_valor), jsonb_build_object('cuenta', v_e.cuenta_codigo, 'haber', v_valor))
         else jsonb_build_array(jsonb_build_object('cuenta', v_e.cuenta_codigo, 'debe', v_valor), v_contra || jsonb_build_object('haber', v_valor)) end);
  perform app.inventario_mover(v_e, 'ajuste', v_dif, case when v_dif < 0 then -v_valor else v_valor end, null, null, v_asi);
  insert into app.inventario_envio (org_id, clave, huella, asiento_id, importe) values (v_org, 'ajuste:' || p_clave, v_huella, v_asi, v_valor);
  return app.inventario_respuesta(v_org, 'ajuste:' || p_clave);
end $$;
revoke all on function public.ajustar_existencia(text, jsonb) from public, anon;
grant execute on function public.ajustar_existencia(text, jsonb) to authenticated;

-- El ajuste se anula como la existencia inicial: solo si es lo último que movió el artículo; si no, se vuelve a contar.
select pg_temp.parchar('public.anular_existencia_inicial(uuid,text)', 'm.clase = ''inicial''', 'm.clase in (''inicial'', ''ajuste'')');
select pg_temp.parchar('public.anular_existencia_inicial(uuid,text)', 'no es una existencia inicial''', 'no es una existencia inicial ni un ajuste''');
select pg_temp.parchar('public.anular_existencia_inicial(uuid,text)', 'la existencia inicial ya está anulada', 'ese asiento ya está anulado');
select pg_temp.parchar('public.anular_existencia_inicial(uuid,text)', 'hay compras o ventas posteriores: anúlalas antes que la existencia inicial', 'hay movimientos posteriores del artículo: anúlalos antes, o vuelve a contar');
-- La cuenta de inventario ahora también se mueve con un ajuste.
select pg_temp.parchar('app.inventario_cuadra()', 'solo se mueve al comprar, vender o anular artículos', 'solo se mueve al comprar, vender, ajustar o anular artículos');

create function public.guardar_minimo(p_articulo text, p_minimo int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_minimo not between 1 and 1000000 then
    raise exception 'El mínimo va de 1 a 1.000.000. Déjalo vacío para no avisar.' using errcode = 'P0001';
  end if;
  update app.existencia e set minimo = p_minimo from app.concepto k
  where e.org_id = v_org and k.org_id = e.org_id and k.id = e.concepto_id and k.codigo = p_articulo;
  if not found then
    raise exception 'Artículo no encontrado.' using errcode = 'P0002';
  end if;
end $$;
revoke all on function public.guardar_minimo(text, int) from public, anon;
grant execute on function public.guardar_minimo(text, int) to authenticated;

drop function public.materiales();
create function public.materiales() returns table (codigo text, nombre text, activo boolean, precio numeric, cantidad int, valor numeric, cuenta text, minimo int)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
  select k.codigo, k.nombre, k.activo, t.precio, e.cantidad, e.valor, e.cuenta_codigo, e.minimo
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  left join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= app.hoy(v_org)
                     order by x.vigente_desde desc limit 1) t on true
  where e.org_id = v_org
  order by k.nombre;
end $$;
revoke all on function public.materiales() from public, anon;
grant execute on function public.materiales() to authenticated;

-- ---------------------------------------------------------------- deudas: pasar el saldo a otra cuenta o a otra persona
-- {obligacion_id, cuenta?, persona_id?, motivo, respaldo}. Lo ya pagado se queda en la deuda vieja; el saldo nace como deuda nueva, en el mismo asiento.
-- Se anula mientras la deuda nueva no tenga movimientos, y la vieja recupera su saldo: así su origen (una compra, la apertura) también se puede anular.
create function public.reclasificar_obligacion(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_idd uuid;
  v_pers uuid;
  v_cuenta text;
  v_motivo text;
  v_respaldo text;
  v_huella text;
  v_res jsonb;
  v_hoy date;
  v_d app.obligacion;
  v_s record;
  v_saldo numeric;
  v_serie text;
  v_id uuid;
  v_cod text;
  v_me jsonb;
  v_vieja jsonb;
  v_nueva jsonb;
  v_asi uuid;
  v_mov uuid;
begin
  perform app.exigir_rol('CON');
  perform app.obl_claves(p_datos, array['obligacion_id', 'cuenta', 'persona_id', 'motivo', 'respaldo'], 'la reclasificación');
  v_idd := app.obl_uuid(p_datos -> 'obligacion_id', 'obligacion_id', true);
  v_pers := app.obl_uuid(p_datos -> 'persona_id', 'persona_id', false);
  v_cuenta := app.obl_texto(p_datos -> 'cuenta', 'la cuenta', 20, false);
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo', 200, true);
  v_respaldo := app.obl_texto(p_datos -> 'respaldo', 'el respaldo', 200, true);
  v_huella := md5('reclasificar_obligacion:' || p_datos::text);
  v_res := app.obl_clave(v_org, 'reclas', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;

  -- 1) plan (compartido) 2) periodo 3) vehículo, deuda, persona 4) serie 5) AS
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  perform 1 from app.vehiculo v where v.org_id = v_org
    and v.id = (select d.vehiculo_id from app.obligacion d where d.org_id = v_org and d.id = v_idd) for share;
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;
  if not found then
    raise exception 'deuda no encontrada' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.deuda_hojas h where h.org_id = v_org and h.obligacion_id = v_idd) then
    raise exception 'la deuda % sale de las semanas sin comprar de un vehículo: se corrige anulándola y reconociéndola de nuevo', v_d.codigo using errcode = 'P0001';
  end if;
  v_cuenta := coalesce(v_cuenta, v_d.cuenta_codigo);
  v_pers := coalesce(v_pers, v_d.persona_id);
  if v_cuenta = v_d.cuenta_codigo and v_pers = v_d.persona_id then
    raise exception 'elige otra cuenta u otra persona: así queda igual' using errcode = 'P0001';
  end if;
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_pers for share;
  if not found then
    raise exception 'persona no encontrada' using errcode = 'P0002';
  end if;
  select * into v_s from app.obligacion_saldo(v_org, v_idd);
  v_saldo := case v_d.moneda when 'USD' then v_s.me else v_s.bs end;
  if v_saldo <= 0 or v_s.bs <= 0 then
    raise exception 'la deuda % no tiene saldo que pasar', v_d.codigo using errcode = 'P0001';
  end if;

  v_serie := app.obl_serie(v_org, v_d.tipo);
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, vehiculo_id, cuenta_codigo, moneda, importe, tasa_pactada, fecha, descripcion, respaldo)
  values (v_org, v_d.tipo, v_serie, app.siguiente_numero(v_serie), v_pers, case when v_pers = v_d.persona_id then v_d.vehiculo_id end, v_cuenta, v_d.moneda, v_saldo,
          v_d.tasa_pactada, v_hoy, left(v_d.descripcion, 440) || ' (viene de ' || v_d.codigo || ', del ' || to_char(v_d.fecha, 'DD/MM/YYYY') || ')', v_respaldo)
  returning id, codigo into v_id, v_cod;
  -- Las cuotas que faltan, con sus vencimientos: lo pagado cubre las primeras.
  insert into app.obligacion_cuota (org_id, obligacion_id, n, vencimiento, importe)
  select v_org, v_id, row_number() over (order by x.n), x.vencimiento, x.queda
  from (select c.n, c.vencimiento, least(c.importe, sum(c.importe) over (order by c.n) - (v_d.importe - v_saldo)) as queda
        from app.obligacion_cuota c where c.org_id = v_org and c.obligacion_id = v_idd) x where x.queda > 0;

  v_me := case when v_d.moneda = 'USD' then jsonb_build_object('importe_me', v_saldo, 'tc', round(v_s.bs / v_saldo, 6)) else '{}'::jsonb end;
  v_vieja := jsonb_build_object('cuenta', v_d.cuenta_codigo, 'persona_id', v_d.persona_id, 'obligacion_id', v_idd, 'glosa', v_d.codigo) || v_me;
  v_nueva := jsonb_build_object('cuenta', v_cuenta, 'persona_id', v_pers, 'obligacion_id', v_id, 'glosa', v_cod) || v_me;
  v_asi := app.crear_asiento(v_hoy, 'ajuste', left('Reclasificación de ' || v_d.codigo || ' a ' || v_cod || ': ' || v_motivo || ', respaldo ' || v_respaldo, 500),
    case v_d.tipo when 'cobrar' then jsonb_build_array(v_nueva || jsonb_build_object('debe', v_s.bs), v_vieja || jsonb_build_object('haber', v_s.bs))
                  else jsonb_build_array(v_vieja || jsonb_build_object('debe', v_s.bs), v_nueva || jsonb_build_object('haber', v_s.bs)) end);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  values (v_org, v_idd, 'aplicacion', v_asi, v_saldo, 'reclas-ant:' || p_clave, v_huella);
  -- La clave responde con la deuda nueva: es a donde sigue la contadora.
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  values (v_org, v_id, 'origen', v_asi, v_saldo, 'reclas:' || p_clave, v_huella) returning id into v_mov;
  return app.obl_respuesta(v_org, v_mov);
end $$;
revoke all on function public.reclasificar_obligacion(text, jsonb) from public, anon;
grant execute on function public.reclasificar_obligacion(text, jsonb) to authenticated;
select pg_temp.parchar('public.obligacion_por_clave(text,text)', '(''deuda'', ''deuda-sin'', ''pago'', ''rend'')', '(''deuda'', ''deuda-sin'', ''pago'', ''rend'', ''reclas'')');
-- El traslado es un solo asiento con dos deudas: la nueva (origen) manda y la vieja se bloquea con ella.
select pg_temp.parchar('public.anular_asiento_obligacion(uuid,text)', 'v_a.tipo <> ''ajuste'' or v_n <> 1', 'v_a.tipo <> ''ajuste''');
select pg_temp.parchar('public.anular_asiento_obligacion(uuid,text)', 'el asiento de apertura o de varias deudas no se anula: corrígelo con un movimiento en la deuda',
  'el asiento de apertura no se anula por deuda: corrígela con «Pasar a otra cuenta o persona» o con otro movimiento');
select pg_temp.parchar('public.anular_asiento_obligacion(uuid,text)', 'from app.obligacion_movimiento m where m.org_id = v_org and m.asiento_id = p_asiento_id;
  perform 1 from app.vehiculo v where v.org_id = v_org
    and v.id = (select d.vehiculo_id from app.obligacion d where d.org_id = v_org and d.id = v_m.obligacion_id) for share;
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_m.obligacion_id for update;',
  'from app.obligacion_movimiento m where m.org_id = v_org and m.asiento_id = p_asiento_id order by m.clase desc limit 1;
  perform 1 from app.vehiculo v where v.org_id = v_org and v.id in (select d.vehiculo_id from app.obligacion d join app.obligacion_movimiento m
    on m.org_id = d.org_id and m.obligacion_id = d.id where d.org_id = v_org and m.asiento_id = p_asiento_id) order by v.id for share;
  perform 1 from app.obligacion d where d.org_id = v_org and d.id in (select m.obligacion_id from app.obligacion_movimiento m
    where m.org_id = v_org and m.asiento_id = p_asiento_id) order by d.id for update;
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_m.obligacion_id;');
select pg_temp.parchar('public.anular_apertura(uuid,text)', 'ya hay pagos de %. Anula primero esos pagos.', 'ya hay pagos de %, o se pasó a otra cuenta o persona. Anula primero esos movimientos.');

-- Una multa sigue siendo multa aunque su deuda cambie de cuenta o de persona: el Canastón mira el origen de la primera deuda de la cadena.
select pg_temp.parchar('app.multas_pendientes(uuid,uuid)', 'exists (
      select 1 from', 'exists (
      with recursive cadena (id) as (
        select d.id
        union
        select v.obligacion_id from cadena c0 join app.obligacion_movimiento n on n.org_id = d.org_id and n.obligacion_id = c0.id and n.clase = ''origen''
        join app.obligacion_movimiento v on v.org_id = n.org_id and v.asiento_id = n.asiento_id and v.clase = ''aplicacion'')
      select 1 from');
select pg_temp.parchar('app.multas_pendientes(uuid,uuid)', 'm.obligacion_id = d.id and', 'm.obligacion_id in (select c1.id from cadena c1) and');

-- ---------------------------------------------------------------- ahorro: pasar a otro socio un depósito mal cargado
-- El saldo de cada socio sale de sus recibos. Por eso se hace el recibo del socio correcto y se anula el otro, en la misma caja y a la vez: el efectivo no cambia.
create function public.corregir_ahorro(p_operacion uuid, p_persona uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_o app.operacion;
  v_n app.operacion;
  v_motivo text;
  v_id uuid;
  v_anula uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if length(v_motivo) < 3 then
    raise exception 'Escribe el motivo de la corrección.' using errcode = 'P0001';
  end if;
  if p_persona is null then
    raise exception 'Elige al socio correcto.' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select o.* into v_o from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
  where o.org_id = v_org and o.id = p_operacion and o.sentido = 'entrada' and o.caja_destino_id is null and o.revierte_a is null and o.persona_id is not null
  for update of o;
  if not found then
    raise exception 'Depósito de ahorro no encontrado.' using errcode = 'P0002';
  end if;
  -- Un depósito se corrige una sola vez: repetir el envío responde lo mismo.
  select * into v_n from app.operacion o where o.org_id = v_org and o.idempotency_key = 'ahorro-corrige:' || v_o.id;
  if found then
    if v_n.persona_id <> p_persona then
      raise exception 'Ese depósito ya se pasó a otro socio con el recibo %. Recarga la página.', app.recibo_texto(v_n.serie, v_n.numero) using errcode = 'P0001';
    end if;
    if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_n.id) then
      raise exception 'Esa corrección ya se anuló con el recibo %. Recarga la página.', app.recibo_texto(v_n.serie, v_n.numero) using errcode = 'P0001';
    end if;
    return jsonb_build_object('operacion_id', v_n.id, 'recibo', app.recibo_texto(v_n.serie, v_n.numero));
  end if;
  if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_o.id) then
    raise exception 'Ese recibo está anulado.' using errcode = 'P0001';
  end if;
  if v_o.serie = 'AP' then
    raise exception 'Es un saldo de apertura: se corrige anulando la carga completa.' using errcode = 'P0001';
  end if;
  if p_persona = v_o.persona_id then
    raise exception 'El depósito ya es de ese socio.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.persona p where p.org_id = v_org and p.id = p_persona) then
    raise exception 'Socio no encontrado.' using errcode = 'P0002';
  end if;
  if not exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = p_persona and a.vigente_desde <= v_hoy and (a.vigente_hasta is null or a.vigente_hasta >= v_hoy))
     and not exists (select 1 from app.titularidad t where t.org_id = v_org and t.persona_id = p_persona and t.vigente_desde <= v_hoy and (t.vigente_hasta is null or t.vigente_hasta >= v_hoy)) then
    raise exception 'Esa persona no es socia: no tiene afiliación ni vehículo vigente.' using errcode = 'P0001';
  end if;

  -- Primero entra el nuevo: con la caja ya vacía después del cierre, anular antes la dejaría en negativo.
  v_id := app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object('idempotency_key', 'ahorro-corrige:' || v_o.id, 'sentido', 'entrada',
    'caja', (select k.codigo from app.caja k where k.id = v_o.caja_id), 'persona_id', p_persona, 'tc', v_o.tc,
    'lineas', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('concepto', c.codigo, 'cantidad', 1, 'importe', l.importe, 'semana', l.semana, 'gestion', l.gestion)) order by l.n)
               from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id where l.org_id = v_org and l.operacion_id = v_o.id))), false);
  insert into app.operacion_detalle (org_id, operacion_id, glosa)
  values (v_org, v_id, 'corrige el recibo ' || app.comprobante(v_o.serie, v_o.numero, v_o.fecha) || ', cargado a otro socio');
  v_anula := app.anular_operacion(v_o.id, v_hoy, v_motivo, false);
  insert into app.correccion (org_id, operacion_id, correcta_id) values (v_org, v_o.id, v_id);
  if app.contabilizar_operacion(v_id) is null or app.contabilizar_operacion(v_anula) is null then
    raise exception 'No se puede corregir: el recibo no se puede contabilizar (%).',
      (select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id in (v_anula, v_id) limit 1) using errcode = 'P0001';
  end if;
  select * into v_n from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_n.id, 'recibo', app.recibo_texto(v_n.serie, v_n.numero));
end $$;
revoke all on function public.corregir_ahorro(uuid, uuid, text) from public, anon;
grant execute on function public.corregir_ahorro(uuid, uuid, text) to authenticated;
-- El recibo nuevo lleva la tasa del depósito que corrige, no la de hoy: si no, la corrección dejaría una diferencia en bolivianos.
select pg_temp.parchar('app.operacion_tesoreria()', 'if new.tc is not null and new.revierte_a is null then', 'if new.tc is not null and new.revierte_a is null and coalesce(new.idempotency_key, '''') not like ''ahorro-corrige:%'' then');
-- Por eso tampoco usa la tasa de hoy, salvo que el depósito del que viene (el primero, si se corrigió varias veces) también sea de hoy.
create function app.tasa_heredada(p_org uuid, p_operacion uuid) returns boolean
language sql stable set search_path = '' as $$
  with recursive r as (
    select o.idempotency_key as clave, o.fecha from app.operacion o where o.org_id = p_org and o.id = p_operacion
    union all
    select x.idempotency_key, x.fecha from r join app.operacion x on x.org_id = p_org
      and x.id = case when r.clave like 'ahorro-corrige:%' then substr(r.clave, 16)::uuid end)
  select min(r.fecha) <> max(r.fecha) from r
$$;
revoke all on function app.tasa_heredada(uuid, uuid) from public, anon, authenticated;
select pg_temp.parchar('app.tasas_vivas(uuid,date)', 'and o.origen is distinct from ''cierre_pase''', 'and o.origen is distinct from ''cierre_pase'' and not app.tasa_heredada(o.org_id, o.id)');

-- ---------------------------------------------------------------- el asiento manual dice por dónde se ajusta cada cuenta
select pg_temp.parchar('public.registrar_asiento_manual(text,jsonb)', 'lleva el saldo por deuda: se mueve desde Cuentas por cobrar o por pagar',
  'lleva el saldo por deuda: se ajusta en Cuentas, desde la ficha de la deuda');
select pg_temp.parchar('public.registrar_asiento_manual(text,jsonb)', 'es de inventario: se mueve al comprar, vender o anular artículos',
  'es de inventario: se ajusta en Materiales, «Contar y ajustar»');
select pg_temp.parchar('public.registrar_asiento_manual(text,jsonb)', 'es del ahorro de los afiliados: se mueve con depósito o devolución',
  'es del ahorro de los afiliados: se corrige en Consulta de ahorros, desde el depósito');

drop function pg_temp.parchar(regprocedure, text, text, int);
