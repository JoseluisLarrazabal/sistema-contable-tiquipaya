-- BAN-06 y OPE-05: el banco general paga egresos (cheque o transferencia), y las dos cuentas de banco registran su comisión y su interés.
-- Antes una cuenta de banco solo se movía con traspasos: una comisión de Bs 15 no tenía cómo registrarse.

create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de movimientos del banco («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- dos usos nuevos de concepto
alter table app.concepto drop constraint concepto_uso_valor, drop constraint concepto_uso_naturaleza;
alter table app.concepto
  add constraint concepto_uso_valor check (uso in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta', 'deuda_entrada', 'deuda_salida', 'banco_comision', 'banco_interes')),
  add constraint concepto_uso_naturaleza check (uso is null
    or (uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre)
    or (uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta') and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not importe_libre)
    or (uso = 'deuda_entrada' and naturaleza = 'cobro_cxc' and importe_libre and serie not in ('HR', 'AH', 'EG'))
    or (uso = 'deuda_salida' and naturaleza = 'egreso' and importe_libre and serie = 'EG')
    or (uso = 'banco_comision' and naturaleza = 'egreso' and importe_libre and serie = 'EG')
    or (uso = 'banco_interes' and naturaleza = 'ingreso_libre' and importe_libre and serie not in ('HR', 'AH', 'EG')));

select pg_temp.parchar('app.concepto_uso_validar()', 'or (new.uso = ''deuda_salida'' and new.naturaleza = ''egreso'' and new.importe_libre and new.serie = ''EG'')',
  'or (new.uso in (''deuda_salida'', ''banco_comision'') and new.naturaleza = ''egreso'' and new.importe_libre and new.serie = ''EG'')
       or (new.uso = ''banco_interes'' and new.naturaleza = ''ingreso_libre'' and new.importe_libre and new.serie not in (''HR'', ''AH'', ''EG''))');
select pg_temp.parchar('app.concepto_uso_validar()', '''deuda_salida, naturaleza egreso con importe libre y serie EG. ',
  '''deuda_salida y banco_comision, naturaleza egreso con importe libre y serie EG; banco_interes, naturaleza ingreso_libre con importe libre y una serie que no sea HR, AH ni EG. ');
select pg_temp.parchar('public.fijar_uso_concepto(text,text)', '''deuda_entrada'', ''deuda_salida'')', '''deuda_entrada'', ''deuda_salida'', ''banco_comision'', ''banco_interes'')');
select pg_temp.parchar('public.fijar_uso_concepto(text,text)', 'deuda_entrada o deuda_salida''', 'deuda_entrada, deuda_salida, banco_comision o banco_interes''');

-- ---------------------------------------------------------------- qué puede mover un banco sin otra caja enfrente
-- La clave la pone siempre la función que registra (prefijo fijo): la pantalla no puede elegirla. Anular una operación que ya existe siempre se puede.
select pg_temp.parchar('app.operacion_tesoreria()', 'if new.caja_destino_id is null and new.origen is distinct from ''apertura''
       and not exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = ''apertura'') then
      raise exception ''Una cuenta de banco solo se mueve con traspasos: los cobros y los pagos son en efectivo.''',
  'if new.caja_destino_id is null and new.origen is distinct from ''apertura'' and new.revierte_a is null
       and coalesce(new.idempotency_key, '''') !~ ''^(egreso|banco):'' then
      raise exception ''Una cuenta de banco se mueve con traspasos, con egresos por cheque o transferencia y con sus propias comisiones e intereses.''');

-- El cierre del día protege el efectivo contado. Lo que el banco cargó o abonó se conoce después, con el extracto: entra con su fecha
-- mientras el periodo siga abierto, igual que un asiento manual. No toca ninguna caja. Su anulación, igual.
select pg_temp.parchar('app.operacion_cierre()', '  v_msg := app.rechazo_cierre(new.org_id, new.fecha);',
  '  if new.caja_destino_id is null and (new.idempotency_key like ''banco:%''
       or exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.idempotency_key like ''banco:%''))
     and exists (select 1 from app.caja k where k.org_id = new.org_id and k.id = new.caja_id and k.tipo = ''banco'') then
    return new;
  end if;
  v_msg := app.rechazo_cierre(new.org_id, new.fecha);');

-- El error se corrige en la fecha del movimiento mientras su periodo siga abierto; con el periodo cerrado, con fecha de hoy.
-- El periodo se bloquea aquí, antes que las operaciones y las cajas, como en el resto de la función.
select pg_temp.parchar('public.anular_recibos(uuid[],text)', '  perform app.exigir_periodo_abierto(v_org, v_hoy);
', '  perform app.exigir_periodo_abierto(v_org, v_hoy);
  perform 1 from app.periodo p where p.org_id = v_org and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
    and o.idempotency_key like ''banco:%'' and o.fecha between p.fecha_inicio and p.fecha_fin) order by p.fecha_inicio for share;
');
select pg_temp.parchar('public.anular_recibos(uuid[],text)', 'v_new := app.anular_operacion(v_id, v_hoy, v_motivo, false);',
  'v_new := app.anular_operacion(v_id, coalesce((select o.fecha from app.operacion o join app.periodo p on p.org_id = o.org_id and o.fecha between p.fecha_inicio and p.fecha_fin
      where o.org_id = v_org and o.id = v_id and o.idempotency_key like ''banco:%'' and p.estado = ''abierto''), v_hoy), v_motivo, false);');

-- La ventana «Anular» dice lo mismo que la base: el día cerrado no frena un movimiento del banco.
select pg_temp.parchar('public.recibos_anulables(uuid,uuid)', 'and v_rechazo is null and', 'and (v_rechazo is null or x.del_banco) and');
select pg_temp.parchar('public.recibos_anulables(uuid,uuid)', 'when v_rechazo is not null then v_rechazo', 'when v_rechazo is not null and not x.del_banco then v_rechazo');
select pg_temp.parchar('public.recibos_anulables(uuid,uuid)', 'and s.operacion_id = o.id)) as sin_asiento) x',
  'and s.operacion_id = o.id)) as sin_asiento,
                             coalesce(o.idempotency_key like ''banco:%'', false) as del_banco) x');

-- Anular un movimiento del banco en su fecha puede dejar en negativo un día intermedio: el mensaje dice cómo seguir.
select pg_temp.parchar('app.operacion_saldo()', '      raise exception ''saldo insuficiente',
  '      if new.revierte_a is not null and new.fecha < app.hoy(new.org_id) and exists (select 1 from app.caja k where k.org_id = new.org_id and k.id = v_caja and k.tipo = ''banco'') then
        raise exception ''Sin este movimiento, la cuenta queda en negativo el %. Registra primero el movimiento correcto o el que falta, y después anula este.'',
          to_char(v_dia, ''DD/MM/YYYY'') using errcode = ''P0001'';
      end if;
      raise exception ''saldo insuficiente');

-- El día que se cierra es el de las cajas: lo que movió un banco sin una caja enfrente no abre un día por cerrar.
select pg_temp.parchar('app.fechas_precierre(uuid)', 'where o.org_id = p_org and o.origen is distinct from ''cierre_pase'') as ultima',
  'join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
        where o.org_id = p_org and o.origen is distinct from ''cierre_pase'' and (k.tipo <> ''banco'' or o.caja_destino_id is not null)) as ultima');
select pg_temp.parchar('public.cierre_estado()', 'select min(o.fecha) into v_desde from app.operacion o
  where o.org_id = v_org and', 'select min(o.fecha) into v_desde from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  where o.org_id = v_org and (k.tipo <> ''banco'' or o.caja_destino_id is not null) and');

-- Los reportes de ingresos suman también lo que entró directo al banco (el saldo de apertura de un banco no es un ingreso).
select pg_temp.parchar('app.filas_ingresos(uuid,date,date)', 'and ca.tipo = ''ingresos'' and', 'and (ca.tipo = ''ingresos'' or ca.tipo = ''banco'' and o.serie <> ''AP'') and');

-- ---------------------------------------------------------------- egresos: también desde el banco general
select pg_temp.parchar('public.registrar_egreso(text,jsonb,boolean)', '  if v_tipo <> ''ingresos'' then
    raise exception ''los egresos salen de una caja de ingresos; la devolución de ahorros tiene su propio registro'' using errcode = ''P0001'';
  end if;',
  '  if v_tipo = ''banco'' then
    if exists (select 1 from app.caja k where k.org_id = v_org and k.id = v_caja and k.uso = ''ahorro'') then
      raise exception ''El banco de ahorros guarda dinero de los socios: no paga egresos. Su comisión se registra en Movimientos del banco.'' using errcode = ''P0001'';
    end if;
    if v_rol <> ''CON'' then
      raise exception ''Los egresos por banco los registra Contabilidad.'' using errcode = ''P0001'';
    end if;
    if v_resp !~ ''[0-9]'' then
      raise exception ''Escribe en el respaldo el número del cheque o de la transferencia.'' using errcode = ''P0001'';
    end if;
  elsif v_tipo <> ''ingresos'' then
    raise exception ''los egresos salen de una caja de ingresos o del banco general; la devolución de ahorros tiene su propio registro'' using errcode = ''P0001'';
  end if;');
select pg_temp.parchar('public.registrar_egreso(text,jsonb,boolean)', '  -- También sin el uso: su regla pide una deuda y el egreso quedaría pendiente para siempre.',
  '  if v_conc.uso = ''banco_comision'' then
    raise exception ''el concepto % es la comisión del banco: se registra en Movimientos del banco'', v_conc.codigo using errcode = ''P0001'', hint = ''recargar'';
  end if;
  -- También sin el uso: su regla pide una deuda y el egreso quedaría pendiente para siempre.');
-- El Mayor del banco tiene que decir lo mismo que el extracto: sin asiento no se registra.
select pg_temp.parchar('public.registrar_egreso(text,jsonb,boolean)', '  perform app.contabilizar_operacion(v_id);', '  if app.contabilizar_operacion(v_id) is null and v_tipo = ''banco'' then
    raise exception ''No se pudo contabilizar: %'', coalesce((select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_id), ''el concepto no tiene cuenta'')
      using errcode = ''P0001'';
  end if;');
select pg_temp.parchar('public.imprimir_recibos(uuid[])', '(k.uso in (''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'')',
  '(k.uso in (''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'', ''banco_interes'')');

-- ---------------------------------------------------------------- lo que el banco cobra o abona por su cuenta
-- p_datos: banco, concepto, importe, fecha (la del extracto; hoy si falta), referencia, detalle, depositante y fondo (si falta, el del concepto).
-- La comisión y el interés valen en las dos cuentas; un abono de otro concepto, solo en el banco general y con quién lo depositó.
create function public.registrar_movimiento_banco(p_clave text, p_datos jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_key text := 'banco:' || p_clave;
  v_importe numeric;
  v_fecha date;
  v_ref text;
  v_det text;
  v_dep text;
  v_fondo text;
  v_apertura date;
  v_caja app.caja;
  v_c app.concepto;
  v_propio boolean;
  v_sentido text;
  v_op jsonb;
  v_o app.operacion;
  v_otro text;
  v_id uuid;
begin
  perform app.exigir_rol('CON');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  perform app.obl_claves(p_datos, array['banco', 'concepto', 'importe', 'fecha', 'referencia', 'detalle', 'depositante', 'fondo'], 'el movimiento del banco');
  if jsonb_typeof(p_datos -> 'banco') is distinct from 'string' then
    raise exception 'Elige la cuenta del banco.' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_datos -> 'concepto') is distinct from 'string' then
    raise exception 'Elige el concepto.' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 or v_importe > 999999.99 then
    raise exception 'El importe va de 0,01 a 999.999,99.' using errcode = 'P0001';
  end if;
  v_fecha := coalesce(app.obl_fecha(p_datos -> 'fecha', 'fecha'), app.hoy(v_org));
  v_ref := app.obl_texto(p_datos -> 'referencia', 'la referencia', 200, true);
  v_det := app.obl_texto(p_datos -> 'detalle', 'el detalle', 500, false);
  v_dep := app.obl_texto(p_datos -> 'depositante', 'quién depositó', 200, false);
  v_fondo := app.obl_texto(p_datos -> 'fondo', 'el fondo', 20, false);

  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    if v_o.creado_por is distinct from auth.uid() or v_o.total <> v_importe or v_o.fecha <> v_fecha
       or v_ref is distinct from (select d.respaldo from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = v_o.id)
       or p_datos ->> 'banco' is distinct from (select k.codigo from app.caja k where k.id = v_o.caja_id)
       or p_datos ->> 'concepto' is distinct from (select k.codigo from app.operacion_linea l join app.concepto k on k.id = l.concepto_id where l.org_id = v_org and l.operacion_id = v_o.id) then
      raise exception 'La clave ya se usó con otros datos: recarga la página.' using errcode = 'P0001';
    end if;
    return jsonb_build_object('operacion_id', v_o.id, 'comprobante', app.comprobante(v_o.serie, v_o.numero, v_o.fecha), 'total', v_o.total);
  end if;

  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, v_fecha);
  select * into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'banco' for update;
  if not found then
    raise exception 'Esa cuenta de banco no existe.' using errcode = 'P0002';
  end if;
  if v_caja.tipo <> 'banco' then
    raise exception 'Aquí solo se registra lo que mueve una cuenta de banco: % es una caja.', v_caja.nombre using errcode = 'P0001';
  end if;
  if v_caja.moneda <> 'BOB' then
    raise exception 'Las comisiones e intereses se registran en cuentas de banco en bolivianos.' using errcode = 'P0001';
  end if;
  select * into v_c from app.concepto k where k.org_id = v_org and k.codigo = p_datos ->> 'concepto' for share;
  if not found then
    raise exception 'Ese concepto no existe.' using errcode = 'P0002';
  end if;
  v_propio := v_c.uso in ('banco_comision', 'banco_interes') is true;
  if not v_c.activo or not ('CON' = any (v_c.roles_habilitados)) then
    raise exception 'El concepto % está inactivo o no está habilitado para Contabilidad.', v_c.nombre using errcode = 'P0001';
  end if;
  if not v_propio and v_c.naturaleza = 'egreso' then
    raise exception 'Un pago por cheque o transferencia se registra en Egresos, con el banco como origen.' using errcode = 'P0001';
  end if;
  if not v_propio and (v_c.uso is not null or v_c.requisito is not null or v_c.exige_persona or not v_c.importe_libre
                       or v_c.naturaleza not in ('ingreso_libre', 'pasivo_tercero') or v_c.serie in ('HR', 'AH', 'EG')) then
    raise exception 'El concepto % se cobra en ventanilla: su recibo mueve al socio y a su kardex.', v_c.nombre using errcode = 'P0001';
  end if;
  if not v_propio and v_caja.uso = 'ahorro' then
    raise exception 'El banco de ahorros guarda dinero de los socios: solo admite su comisión, su interés y traspasos de ahorro.' using errcode = 'P0001';
  end if;
  if not v_propio and v_dep is null then
    raise exception 'Escribe quién hizo el depósito.' using errcode = 'P0001';
  end if;

  if v_fondo is null and v_c.centro_costo_id is null then
    raise exception 'Elige el fondo: el concepto % no tiene uno propio.', v_c.nombre using errcode = 'P0001';
  end if;
  -- El saldo de apertura se copió del extracto: ya incluye lo anterior a su fecha.
  select max(o.fecha) into v_apertura from app.operacion o
  where o.org_id = v_org and o.caja_id = v_caja.id and o.origen = 'apertura' and o.revierte_a is null
    and not exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = o.id);
  if v_fecha < v_apertura then
    raise exception 'Ese movimiento es anterior al saldo de apertura de % (%), que ya lo incluye: no se registra.', v_caja.nombre, to_char(v_apertura, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;

  -- El mismo cargo del extracto, registrado dos veces (dos pestañas, dos personas). Con la cuenta bloqueada, ve lo confirmado.
  select app.comprobante(o.serie, o.numero, o.fecha) into v_otro
  from app.operacion o
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.concepto_id = v_c.id
  join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id and lower(d.respaldo) = lower(v_ref)
  where o.org_id = v_org and o.caja_id = v_caja.id and o.fecha = v_fecha and o.total = v_importe and o.revierte_a is null
    and not exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = o.id)
  limit 1;
  if v_otro is not null then
    raise exception 'Ese movimiento ya está registrado con el comprobante %. Si es otro, cambia la referencia.', v_otro using errcode = 'P0001';
  end if;

  v_sentido := case v_c.naturaleza when 'egreso' then 'salida' else 'entrada' end;
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', v_sentido, 'caja', v_caja.codigo, 'fecha', v_fecha,
    'lineas', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('concepto', v_c.codigo, 'cantidad', 1, 'importe', v_importe, 'fondo', v_fondo))));
  v_id := app.registrar_operacion(v_op, false);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_id, coalesce(v_dep, v_caja.banco), coalesce(v_det, v_c.nombre), v_ref);
  if app.contabilizar_operacion(v_id) is null then
    raise exception 'No se pudo contabilizar: %', coalesce((select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_id), 'el concepto no tiene cuenta')
      using errcode = 'P0001';
  end if;
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_o.id, 'comprobante', app.comprobante(v_o.serie, v_o.numero, v_o.fecha), 'total', v_o.total);
end $$;

-- Lo que movió una cuenta de banco sin pasar por una caja: egresos, comisiones, intereses y abonos. Los traspasos tienen su propia lista.
create view public.v_banco_movimientos with (security_invoker = true) as
select o.id as operacion_id, o.fecha, o.serie, o.numero, k.codigo as banco_codigo, k.nombre as banco,
       c.nombre as concepto, d.beneficiario, d.glosa as detalle, d.respaldo as referencia, o.sentido, o.total, o.moneda,
       exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado, o.created_at
from app.operacion o
join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'banco'
join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
where o.caja_destino_id is null and o.revierte_a is null
  and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS');

revoke execute on function public.registrar_movimiento_banco(text, jsonb) from public, anon;
grant execute on function public.registrar_movimiento_banco(text, jsonb) to authenticated;
revoke all on public.v_banco_movimientos from public, anon;
grant select on public.v_banco_movimientos to authenticated;

drop function pg_temp.parchar(regprocedure, text, text, int);
