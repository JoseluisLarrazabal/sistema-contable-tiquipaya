-- «Nuevo activo» registra la compra (lista del 31-dic, punto 1): activo, egreso con su comprobante y asiento en una sola transacción.
create function pg_temp.parchar_compra(p_f regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare v text := pg_get_functiondef(p_f); n int := (length(v) - length(replace(v, p_antes, ''))) / length(p_antes);
begin
  if n <> p_veces then raise exception '%: se esperaban % coincidencias de «%» y hay %', p_f, p_veces, p_antes, n; end if;
  execute replace(v, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- el concepto
-- La cuenta la da la categoría del activo, no el concepto: por eso no lleva regla contable.
alter table app.concepto drop constraint concepto_uso_valor, drop constraint concepto_uso_naturaleza;
alter table app.concepto add constraint concepto_uso_valor check (uso = any (array['hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual',
    'frecuencia_camioneta', 'derecho_trabajo', 'deuda_entrada', 'deuda_salida', 'banco_comision', 'banco_interes', 'activo_compra'])),
  add constraint concepto_uso_naturaleza check (uso is null
    or (uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre)
    or (uso = any (array['hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta', 'derecho_trabajo'])
        and naturaleza = any (array['ingreso_libre', 'ingreso_restringido']) and not importe_libre)
    or (uso = 'deuda_entrada' and naturaleza = 'cobro_cxc' and importe_libre and serie <> all (array['HR', 'AH', 'EG']))
    or (uso = any (array['deuda_salida', 'banco_comision', 'activo_compra']) and naturaleza = 'egreso' and importe_libre and serie = 'EG')
    or (uso = 'banco_interes' and naturaleza = 'ingreso_libre' and importe_libre and serie <> all (array['HR', 'AH', 'EG'])));
select pg_temp.parchar_compra('app.concepto_uso_validar()', '(''deuda_salida'', ''banco_comision'')', '(''deuda_salida'', ''banco_comision'', ''activo_compra'')');

create function app.activo_concepto(p_org uuid) returns text language plpgsql security definer set search_path = '' as $$
declare
  v text;
begin
  perform pg_advisory_xact_lock(hashtextextended('concepto_uso:' || p_org::text, 0));
  select k.codigo into v from app.concepto k where k.org_id = p_org and k.uso = 'activo_compra';
  if found then
    return v;
  end if;
  insert into app.serie (org_id, codigo, nombre) values (p_org, 'EG', 'Egresos') on conflict (org_id, codigo) do nothing;
  insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, importe_libre, roles_habilitados, uso)
  values (p_org, 'COMPRA-ACTIVO', 'Compra de activo fijo', 'egreso', 'EG', true, '{ADM,CON}', 'activo_compra')
  returning codigo into v;
  return v;
end $$;
revoke all on function app.activo_concepto(uuid) from public, anon, authenticated;
select app.activo_concepto(c.org_id) from app.activo_categoria c group by c.org_id;

select pg_temp.parchar_compra('public.estado_configuracion()', 'from app.concepto k where k.org_id = v_org and k.activo;',
  'from app.concepto k where k.org_id = v_org and k.activo and k.uso is distinct from ''activo_compra'';');
select pg_temp.parchar_compra('public.registrar_egreso(text,jsonb,boolean)', '  if v_conc.uso = ''banco_comision'' then',
  '  if v_conc.uso = ''activo_compra'' then
    raise exception ''La compra de un activo se registra en Contabilidad, Activos fijos, «Nuevo activo».'' using errcode = ''P0001'', hint = ''recargar'';
  end if;
  if v_conc.uso = ''banco_comision'' then');

-- ---------------------------------------------------------------- la compra
alter table app.activo_fijo add column compra_operacion_id uuid, add column compra_huella text,
  add constraint activo_fijo_compra_fk foreign key (org_id, compra_operacion_id) references app.operacion (org_id, id),
  add constraint activo_fijo_compra_unica unique (compra_operacion_id);

-- Debe: la subcuenta del activo. Haber: la caja o el banco. El importe en Bs es el costo del activo.
create function app.asiento_compra_activo(p_o app.operacion) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_o.org_id;
  v_plan uuid := app.plan_vigente(p_o.org_id, p_o.fecha);
  v_activo uuid;
  v_codigo text;
  v_debe uuid;
  v_haber uuid;
  v_bs numeric := round(p_o.total * coalesce(p_o.tc, 1), 2);
begin
  select a.id, c.cuenta_activo into v_activo, v_codigo from app.activo_fijo a
  join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria
  where a.org_id = v_org and a.compra_operacion_id = p_o.id;
  select c.id into v_debe from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_codigo and c.moneda = 'BOB';
  if not found then
    raise exception 'La cuenta % de la categoría no está en el plan que rige ese día, o no es en bolivianos.', v_codigo using errcode = 'P0001';
  end if;
  select c.id into v_haber from app.caja k join app.cuenta c on c.org_id = k.org_id and c.plan_id = v_plan and c.codigo = k.cuenta_codigo
  where k.org_id = v_org and k.id = p_o.caja_id;
  if not found then
    raise exception 'La cuenta de la caja no está en el plan que rige ese día.' using errcode = 'P0001';
  end if;
  return app.insertar_asiento(p_o.fecha, 'egreso', app.glosa_operacion(p_o), null, jsonb_build_array(
    jsonb_build_object('n', 1, 'cuenta_id', v_debe, 'debe', v_bs, 'haber', 0, 'activo_id', v_activo),
    jsonb_build_object('n', 2, 'cuenta_id', v_haber, 'debe', 0, 'haber', v_bs)
      || case when p_o.moneda = 'USD' then jsonb_build_object('importe_me', p_o.total, 'tc', p_o.tc) else '{}'::jsonb end), p_o.id);
end $$;
revoke all on function app.asiento_compra_activo(app.operacion) from public, anon, authenticated;
select pg_temp.parchar_compra('app.generar_asiento(app.operacion)', '  v_plan := app.plan_vigente(v_org, p_o.fecha);
', '  if exists (select 1 from app.activo_fijo a where a.org_id = v_org and a.compra_operacion_id = p_o.id) then
    return app.asiento_compra_activo(p_o);
  end if;

  v_plan := app.plan_vigente(v_org, p_o.fecha);
');

-- p_datos: los del activo (como guardar_activo, con «costo» en la moneda de la caja) más caja, persona_id o beneficiario, glosa y respaldo.
create function public.comprar_activo(p_clave text, p_datos jsonb, p_aceptar_duplicado boolean default false) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_key text;
  v_huella text;
  v_o app.operacion;
  v_a app.activo_fijo;
  v_k app.caja;
  v_importe numeric;
  v_fecha date;
  v_hoy date;
  v_prev record;
  v_pers uuid;
  v_ben text;
  v_glosa text;
  v_resp text;
  v_tc numeric;
  v_concepto text;
  v_op jsonb;
  v_id uuid;
  v_activo uuid;
  v_asiento uuid;
begin
  perform app.exigir_rol('CON', 'ADM');
  v_rol := app.rol_actual();
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'los datos de la compra deben ser un objeto' using errcode = 'P0001';
  end if;
  perform app.obl_claves(p_datos, array['categoria', 'nombre', 'fecha_compra', 'costo', 'ubicacion', 'responsable', 'estado', 'en_uso_desde', 'valor_residual',
    'vida_util_anios', 'caja', 'persona_id', 'beneficiario', 'glosa', 'respaldo'], 'la compra del activo');

  -- Con «egreso:» delante es un egreso más: así puede salir del banco.
  v_key := 'egreso:activo:' || p_clave;
  v_huella := md5(p_datos::text);
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    select * into v_a from app.activo_fijo a where a.org_id = v_org and a.compra_operacion_id = v_o.id;
    if not found or v_o.creado_por is distinct from auth.uid() or v_a.compra_huella is distinct from v_huella then
      raise exception 'Esta compra ya se guardó con otros datos: revisa la lista de activos antes de registrar otra.' using errcode = 'P0001';
    end if;
    return jsonb_build_object('id', v_a.id, 'codigo', v_a.codigo, 'operacion_id', v_o.id, 'comprobante', app.comprobante(v_o.serie, v_o.numero, v_o.fecha));
  end if;

  v_importe := app.num_json(p_datos -> 'costo', 'el costo', 2);
  if v_importe is null or v_importe < 0.10 then
    raise exception 'el importe mínimo es 0,10: el comprobante no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  v_fecha := app.obl_fecha(p_datos -> 'fecha_compra', 'la fecha de compra');
  if v_fecha is null then
    raise exception 'el campo fecha de compra es obligatorio' using errcode = 'P0001';
  end if;
  v_pers := app.obl_uuid(p_datos -> 'persona_id', 'el proveedor', false);
  v_ben := app.obl_texto(p_datos -> 'beneficiario', 'el proveedor', 200, false); -- ya sale en NFC y con los espacios colapsados
  if (v_pers is null) = (v_ben is null) then
    raise exception 'indica el proveedor: una persona registrada o un nombre, no ambos ni ninguno' using errcode = 'P0001';
  end if;
  v_glosa := app.obl_texto(p_datos -> 'glosa', 'la glosa', 500, true);
  v_resp := app.obl_texto(p_datos -> 'respaldo', 'el respaldo', 200, true);

  -- El dinero sale hoy, como en cualquier egreso; la fecha de compra es solo la del activo (la comprueba guardar_activo).
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  if v_fecha < (select g.fecha_inicio from app.gestion g where g.org_id = v_org and v_hoy between g.fecha_inicio and g.fecha_fin) then
    raise exception 'La compra es de una gestión anterior: regístrala como deuda por pagar y el activo con «Ya está en los libros».' using errcode = 'P0001';
  end if;
  -- Las mismas reglas de caja que un egreso.
  select * into v_k from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'elige la caja o el banco de donde sale el dinero' using errcode = 'P0001';
  end if;
  if v_k.tipo = 'banco' then
    if v_k.uso = 'ahorro' then
      raise exception 'El banco de ahorros guarda dinero de los socios: no paga compras.' using errcode = 'P0001';
    end if;
    if v_rol <> 'CON' then
      raise exception 'Los egresos por banco los registra Contabilidad.' using errcode = 'P0001';
    end if;
    if v_resp !~ '[0-9]' then
      raise exception 'Escribe en el respaldo el número del cheque o de la transferencia.' using errcode = 'P0001';
    end if;
  elsif v_k.tipo <> 'ingresos' then
    raise exception 'las compras salen de una caja general o del banco general' using errcode = 'P0001';
  end if;
  if v_k.moneda = 'USD' then
    v_tc := app.tc_del_dia(v_org, v_hoy);
  end if;

  v_concepto := app.activo_concepto(v_org);
  if not exists (select 1 from app.concepto k where k.org_id = v_org and k.codigo = v_concepto and k.activo and v_rol = any (k.roles_habilitados)) then
    raise exception 'El concepto % está apagado o tu rol no está habilitado: revísalo en Configuración, Conceptos.', v_concepto using errcode = 'P0001';
  end if;
  v_op := jsonb_strip_nulls(jsonb_build_object('idempotency_key', v_key, 'sentido', 'salida', 'caja', v_k.codigo, 'tc', v_tc, 'persona_id', v_pers,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', v_concepto, 'cantidad', 1, 'importe', v_importe))));
  -- Posible repetición, como en registrar_egreso: una compra viva de hoy, en la misma moneda y al mismo proveedor. Con los candados tomados, ve lo confirmado.
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_k.id for update;
  perform pg_advisory_xact_lock(hashtextextended('duplicado:' || v_org::text || ':' || v_concepto, 0));
  if p_aceptar_duplicado is not true then
    select app.comprobante(o.serie, o.numero, o.fecha) as comprobante, o.total, o.moneda, (select u.email from auth.users u where u.id = o.creado_por)::text as email into v_prev
    from app.operacion o
    join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id and c.codigo = v_concepto
    where o.org_id = v_org and o.serie = 'EG' and o.revierte_a is null and o.fecha = v_hoy and o.moneda = v_k.moneda
      and (case when v_pers is not null then o.persona_id = v_pers else o.persona_id is null and lower(extensions.unaccent(normalize(d.beneficiario, nfc))) = lower(extensions.unaccent(v_ben)) end)
      and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)
    order by o.numero desc limit 1;
    if found then
      return jsonb_build_object('previo', jsonb_build_object('comprobante', v_prev.comprobante, 'total', v_prev.total, 'moneda', v_prev.moneda, 'creado_por_email', v_prev.email));
    end if;
  end if;
  -- Primero la operación (toma la caja) y después el activo (toma el candado de activos): el mismo orden que la anulación.
  v_id := app.registrar_operacion(v_op, false);
  v_activo := public.guardar_activo(null, (p_datos - array['caja', 'persona_id', 'beneficiario', 'glosa', 'respaldo'])
    || jsonb_build_object('costo', round(v_importe * coalesce(v_tc, 1), 2)));
  select * into v_a from app.activo_fijo a where a.org_id = v_org and a.id = v_activo;
  if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_a.categoria and c.cuenta_activo is null) then
    raise exception 'Falta la cuenta del activo de su categoría. Se elige en Configuración, Activos fijos.' using errcode = 'P0001';
  end if;
  update app.activo_fijo a set compra_operacion_id = v_id, compra_huella = v_huella where a.org_id = v_org and a.id = v_activo;
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, v_ben, v_glosa, v_resp);
  v_asiento := app.contabilizar_operacion(v_id);
  if v_asiento is null then
    raise exception 'No se pudo contabilizar: %', coalesce((select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_id), 'revisa las cuentas')
      using errcode = 'P0001';
  end if;
  update app.activo_fijo a set asiento_id = v_asiento where a.org_id = v_org and a.id = v_activo;
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('id', v_activo, 'codigo', v_a.codigo, 'operacion_id', v_id, 'comprobante', app.comprobante(v_o.serie, v_o.numero, v_o.fecha));
end $$;
revoke all on function public.comprar_activo(text, jsonb, boolean) from public, anon;
grant execute on function public.comprar_activo(text, jsonb, boolean) to authenticated;

-- ---------------------------------------------------------------- anular la compra
-- Se anula como cualquier egreso. El activo queda dado de baja desde la fecha de la anulación (así el reporte sigue cuadrando con los libros
-- en los días en que la compra estuvo vigente). Con depreciación, mejoras, reclasificaciones, deterioro o baja, primero se anula eso.
create or replace function app.operacion_activo() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_a app.activo_fijo;
  v_cod text;
begin
  select a.codigo into v_cod from app.activo_fijo a where a.org_id = new.org_id and a.baja_operacion_id = new.revierte_a;
  if found then
    raise exception 'Este recibo es la venta del activo %: anula primero la baja, en Contabilidad, Activos fijos.', v_cod using errcode = 'P0001';
  end if;
  if exists (select 1 from app.activo_fijo a where a.org_id = new.org_id and a.compra_operacion_id = new.revierte_a) then
    perform app.activos_candado(new.org_id);
    select * into v_a from app.activo_fijo a where a.org_id = new.org_id and a.compra_operacion_id = new.revierte_a for update;
    if v_a.estado = 'baja' then
      raise exception 'Este comprobante es la compra del activo %, que está dado de baja: anula primero la baja.', v_a.codigo using errcode = 'P0001';
    end if;
    if exists (select 1 from app.depreciacion_linea l where l.org_id = new.org_id and l.activo_id = v_a.id and l.vivo) then
      raise exception 'Este comprobante es la compra del activo %, que ya tiene depreciación: anula primero su depreciación.', v_a.codigo using errcode = 'P0001';
    end if;
    if exists (select 1 from app.activo_movimiento m where m.org_id = new.org_id and m.activo_id = v_a.id and m.anulada_motivo is null) then
      raise exception 'Este comprobante es la compra del activo %: anula primero sus mejoras, reclasificaciones o deterioro, en su ficha.', v_a.codigo using errcode = 'P0001';
    end if;
    perform app.fijar_contexto_auditoria(new.motivo);
    update app.activo_fijo a set estado = 'baja', baja_motivo = left('Compra anulada: ' || new.motivo, 200), baja_fecha = new.fecha where a.id = v_a.id;
  end if;
  return new;
end $$;
select pg_temp.parchar_compra('public.anular_baja_activo(uuid,text)', '  perform app.fijar_contexto_auditoria(v_motivo);',
  '  if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_a.compra_operacion_id) then
    raise exception ''La compra de este activo se anuló: regístralo de nuevo.'' using errcode = ''P0001'';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);');

-- Un activo comprado aquí: el costo, la fecha, la categoría y su asiento no se corrigen (se anula la compra).
select pg_temp.parchar_compra('public.guardar_activo(uuid,jsonb)', '    if v_viejo.categoria <> v_categoria and exists (',
  '    if v_viejo.compra_operacion_id is not null
       and (v_viejo.categoria, v_viejo.costo, v_viejo.dep_inicial, v_viejo.dep_inicial_hasta) is distinct from (v_categoria, v_costo, v_dep, v_dep_hasta) then
      raise exception ''% se compró aquí: el costo y la categoría no se cambian. Si están mal, anula la compra y regístralo de nuevo.'', v_viejo.codigo using errcode = ''P0001'';
    end if;
    if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = v_viejo.compra_operacion_id and (v_fecha > o.fecha
               or v_fecha < (select g.fecha_inicio from app.gestion g where g.org_id = v_org and o.fecha between g.fecha_inicio and g.fecha_fin))) then
      raise exception ''La fecha de compra de % va entre el inicio de la gestión en que se pagó y el día del pago.'', v_viejo.codigo using errcode = ''P0001'';
    end if;
    if v_viejo.categoria <> v_categoria and exists (');
select pg_temp.parchar_compra('public.guardar_activo(uuid,jsonb)', '  if not exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_categoria) then',
  '  if v_viejo.compra_operacion_id is not null then
    v_asiento := v_viejo.asiento_id;
  end if;
  -- El asiento de la compra registrada de un activo no es la compra de ningún otro.
  if exists (select 1 from app.activo_fijo x where x.org_id = v_org and x.asiento_id = v_asiento and x.compra_operacion_id is not null and x.id is distinct from v_id) then
    raise exception ''El asiento % es la compra registrada de otro activo: escribe el de este, o déjalo vacío.'', v_numero using errcode = ''P0001'';
  end if;

  if not exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_categoria) then');

-- ---------------------------------------------------------------- la lista dice con qué comprobante se compró
-- La cuenta del activo de una categoría tampoco cambia con una compra vigente: el costo quedaría en la subcuenta de la cuenta vieja.
select pg_temp.parchar_compra('public.guardar_activo_categoria(jsonb)', '  if v_deprecia and v_vida is null', '  if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_codigo
               and c.cuenta_activo <> coalesce(v_activo, '''')
               and exists (select 1 from app.activo_fijo a where a.org_id = v_org and a.categoria = v_codigo and a.compra_operacion_id is not null and a.estado <> ''baja'')) then
    raise exception ''La categoría % tiene compras registradas: su cuenta del activo no se cambia. Si está mal, anula antes esas compras.'', v_codigo using errcode = ''P0001'';
  end if;
  if v_deprecia and v_vida is null');

-- El asiento de la compra no lleva fondo: a su concepto no se le pone uno.
select pg_temp.parchar_compra('public.guardar_distribucion(text[],text,jsonb,date,boolean)', '  if p_fondo is not null then
    select f.id into v_cc', '  if coalesce(p_fondo, p_fondos::text) is not null
     and exists (select 1 from app.concepto k where k.org_id = v_org and k.codigo = any (p_conceptos) and k.uso = ''activo_compra'') then
    raise exception ''la compra de activos no va a un fondo: quita su concepto'' using errcode = ''P0001'';
  end if;

  if p_fondo is not null then
    select f.id into v_cc');

-- Los libros de una compra empiezan el día en que se pagó: ni reclasificación, ni deterioro ni baja llevan una fecha anterior.
create function app.activo_desde_pago() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_activo uuid;
  v_fecha date;
  v_pago date;
begin
  if tg_table_name = 'activo_movimiento' then
    if new.tipo = 'mejora' then -- la instalación puede pagarse antes que el equipo: tiene su propio asiento
      return new;
    end if;
    v_activo := new.activo_id;
    v_fecha := new.fecha;
  else
    v_activo := new.id;
    v_fecha := new.baja_fecha;
  end if;
  select o.fecha into v_pago from app.activo_fijo a join app.operacion o on o.org_id = a.org_id and o.id = a.compra_operacion_id
  where a.org_id = new.org_id and a.id = v_activo;
  if v_fecha < v_pago then
    raise exception 'La compra de este activo se pagó el %: la fecha no puede ser anterior.', to_char(v_pago, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function app.activo_desde_pago() from public, anon, authenticated;
create trigger desde_pago before insert on app.activo_movimiento for each row execute function app.activo_desde_pago();
create trigger desde_pago before update of baja_fecha on app.activo_fijo for each row execute function app.activo_desde_pago();

-- El cuadre compara con los libros: el costo de una compra cuenta desde el día en que se pagó (una mejora, desde la suya).
select pg_temp.parchar_compra('public.reporte_activos(date)', 'select c.cuenta_activo as cuenta, a.costo as importe from', 'select c.cuenta_activo as cuenta, case when exists (select 1 from app.activo_fijo f join app.operacion o on o.org_id = f.org_id and o.id = f.compra_operacion_id
                 where f.org_id = v_org and f.id = a.id and o.fecha > p_fecha) then a.mejoras else a.costo end as importe from');

-- 5: antes del pago, una compra que después se anuló no existe: ni costo en los libros ni activo en la lista.
select pg_temp.parchar_compra('public.reporte_activos(date)', 'and (a.estado <> ''baja'' or a.baja_fecha > p_fecha)),', 'and (a.estado <> ''baja'' or a.baja_fecha > p_fecha)
        and not exists (select 1 from app.operacion o join app.operacion z on z.org_id = o.org_id and z.revierte_a = o.id
                        where o.org_id = v_org and o.id = a.compra_operacion_id and o.fecha > p_fecha)),');

-- 6: el concepto de la compra no lleva fondo tampoco desde su ficha.
select pg_temp.parchar_compra('public.guardar_concepto(text,text,text,text,text,boolean,boolean,boolean,text[],boolean,boolean)', '  -- Solo CON cambia precios', '  if p_fondo is not null and exists (select 1 from app.concepto c where c.id = v_id and c.uso = ''activo_compra'') then
    raise exception ''la compra de activos no va a un fondo: déjalo sin fondo'' using errcode = ''P0001'';
  end if;
  -- Solo CON cambia precios');

drop function public.activos_fijos();
create function public.activos_fijos()
returns table (id uuid, codigo text, categoria text, categoria_nombre text, deprecia boolean, vida_util_anios integer, nombre text, fecha_compra date, costo numeric,
  ubicacion text, responsable text, estado text, asiento_id uuid, asiento_numero bigint, asiento_fecha date, asiento_anulado boolean, baja_motivo text, dep_inicial numeric,
  dep_inicial_hasta date, acumulada numeric, depreciado_hasta date, con_depreciacion boolean, baja_fecha date, baja_asiento_id uuid, baja_asiento_numero bigint,
  baja_recibo text, baja_importe numeric, en_uso_desde date, valor_residual numeric, vida_propia integer, mejoras numeric, deterioro numeric, con_movimientos boolean,
  compra_operacion_id uuid, compra_comprobante text, compra_anulada boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select a.id, a.codigo, a.categoria, c.nombre, c.deprecia, case when c.deprecia then coalesce(a.vida_util_anios, c.vida_util_anios) end, a.nombre, a.fecha_compra,
           a.costo, a.ubicacion, a.responsable, a.estado, s.id, s.numero, s.fecha,
           exists (select 1 from app.asiento x where x.org_id = a.org_id and x.revierte_a = s.id), a.baja_motivo,
           a.dep_inicial, a.dep_inicial_hasta, d.acumulada, d.hasta, exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = a.id and l.vivo),
           a.baja_fecha, b.id, b.numero, app.comprobante(o.serie, o.numero, o.fecha), a.baja_importe,
           a.en_uso_desde, a.valor_residual, a.vida_util_anios, d.mejoras, d.deterioro, d.movido is not null,
           p.id, app.comprobante(p.serie, p.numero, p.fecha), exists (select 1 from app.operacion x where x.org_id = a.org_id and x.revierte_a = p.id)
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria
    join app.activo_depreciado(v_org) d on d.activo_id = a.id
    left join app.asiento s on s.org_id = a.org_id and s.id = a.asiento_id
    left join app.asiento b on b.org_id = a.org_id and b.id = a.baja_asiento_id
    left join app.operacion o on o.org_id = a.org_id and o.id = a.baja_operacion_id
    left join app.operacion p on p.org_id = a.org_id and p.id = a.compra_operacion_id
    where a.org_id = v_org
    order by length(a.codigo), a.codigo; -- AF-10000 va después de AF-9999
end $$;
revoke all on function public.activos_fijos() from public, anon;
grant execute on function public.activos_fijos() to authenticated;
