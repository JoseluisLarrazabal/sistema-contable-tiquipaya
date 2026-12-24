-- OPE-04 (SIS-196): en egresos el fondo sale del concepto; la pantalla ya no lo elige.
-- Si un cliente anterior manda un fondo distinto del concepto, se rechaza con la pista «recargar».
CREATE OR REPLACE FUNCTION public.registrar_egreso(p_clave text, p_datos jsonb, p_aceptar_duplicado boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_perm text[] := array['caja', 'concepto', 'importe', 'fondo', 'persona_id', 'beneficiario', 'glosa', 'respaldo'];
  v_k text;
  v_mal constant text := '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_mal_glosa constant text := '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_key text;
  v_importe numeric;
  v_pers uuid;
  v_ben text;
  v_glosa text;
  v_resp text;
  v_linea jsonb;
  v_op jsonb;
  v_hoy date;
  v_caja uuid;
  v_tipo text;
  v_conc app.concepto;
  v_fondo_c text;
  v_prev record;
  v_id uuid;
  v_o app.operacion;
  v_d app.operacion_detalle;
begin
  perform app.exigir_rol('CON', 'ADM');
  v_rol := app.rol_actual();
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  if p_aceptar_duplicado is null then
    raise exception 'p_aceptar_duplicado no puede ser nulo' using errcode = 'P0001';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'los datos del egreso deben ser un objeto' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'clave desconocida %', v_k using errcode = 'P0001';
  end loop;
  if jsonb_typeof(p_datos -> 'caja') is distinct from 'string' then
    raise exception 'la caja es obligatoria (código)' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_datos -> 'concepto') is distinct from 'string' then
    raise exception 'el concepto es obligatorio (código)' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'el importe debe ser mayor que cero' using errcode = 'P0001';
  end if;
  if v_importe < 0.10 then
    raise exception 'el importe mínimo es 0,10: el comprobante no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  foreach v_k in array array['fondo', 'beneficiario', 'respaldo', 'glosa'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) not in ('string', 'null') then
      raise exception '% debe ser texto', v_k using errcode = 'P0001';
    end if;
  end loop;
  if p_datos ? 'persona_id' and jsonb_typeof(p_datos -> 'persona_id') <> 'null'
     and (jsonb_typeof(p_datos -> 'persona_id') <> 'string' or not pg_input_is_valid(p_datos ->> 'persona_id', 'uuid')) then
    raise exception 'persona_id inválido' using errcode = 'P0001';
  end if;
  v_pers := (p_datos ->> 'persona_id')::uuid;
  v_ben := nullif(btrim(regexp_replace(normalize(p_datos ->> 'beneficiario', nfc), '\s+', ' ', 'g')), ''); -- NFC y espacios internos colapsados
  if (v_pers is null) = (v_ben is null) then
    raise exception 'indica el beneficiario: una persona registrada o un nombre, no ambos ni ninguno' using errcode = 'P0001';
  end if;
  if length(v_ben) > 200 then
    raise exception 'el beneficiario admite hasta 200 caracteres' using errcode = 'P0001';
  end if;
  if v_ben ~ v_mal then
    raise exception 'el beneficiario contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;
  v_glosa := nullif(btrim(p_datos ->> 'glosa'), '');
  if v_glosa is null then
    raise exception 'la glosa es obligatoria' using errcode = 'P0001';
  end if;
  if length(v_glosa) > 500 then
    raise exception 'la glosa admite hasta 500 caracteres' using errcode = 'P0001';
  end if;
  v_resp := nullif(btrim(p_datos ->> 'respaldo'), '');
  if v_resp is null then
    raise exception 'el respaldo es obligatorio (número de factura o recibo, o «sin respaldo»)' using errcode = 'P0001';
  end if;
  if length(v_resp) > 200 then
    raise exception 'el respaldo admite hasta 200 caracteres' using errcode = 'P0001';
  end if;
  if v_glosa ~ v_mal_glosa then
    raise exception 'la glosa contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;
  if v_resp ~ v_mal then
    raise exception 'el respaldo contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;

  v_key := 'egreso:' || p_clave;
  -- El fondo del egreso sale del concepto. Se lee aquí para la huella y luego, con el concepto bloqueado, se vuelve a leer.
  select f.codigo into v_fondo_c from app.concepto k
  left join app.centro_costo f on f.org_id = k.org_id and f.id = k.centro_costo_id
  where k.org_id = v_org and k.codigo = p_datos ->> 'concepto';
  v_linea := jsonb_build_object('concepto', p_datos ->> 'concepto', 'cantidad', 1, 'importe', v_importe)
    || case when v_fondo_c is not null then jsonb_build_object('fondo', v_fondo_c) else '{}'::jsonb end;
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', 'salida', 'caja', p_datos ->> 'caja', 'lineas', jsonb_build_array(v_linea));
  if v_pers is not null then
    v_op := v_op || jsonb_build_object('persona_id', v_pers);
  end if;

  -- 0) Clave (el mismo candado que registrar_operacion): una repetición espera al primer envío y ve su egreso.
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    select * into v_d from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = v_o.id;
    if not found or v_o.creado_por is distinct from auth.uid()
       or (v_d.beneficiario is distinct from v_ben) or v_d.glosa <> v_glosa or v_d.respaldo is distinct from v_resp
       or v_o.persona_id is distinct from v_pers then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    perform app.registrar_operacion(v_op); -- compara la huella del resto (caja, concepto, importe, fondo)
    return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'duplicado', false,
      'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_o.id));
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja 4) concepto
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select k.id, k.tipo into v_caja, v_tipo from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if v_tipo <> 'ingresos' then
    raise exception 'los egresos salen de una caja de ingresos; la devolución de ahorros tiene su propio registro' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_caja for update;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.codigo = p_datos ->> 'concepto' for share;
  if not found then
    raise exception 'concepto % no encontrado', p_datos ->> 'concepto' using errcode = 'P0002';
  end if;
  -- También sin el uso: su regla pide una deuda y el egreso quedaría pendiente para siempre.
  if v_conc.uso is not null or exists (select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
       where r.org_id = v_org and r.concepto_id = v_conc.id and r.reemplazada_en is null and l.importe = 'obligacion') then
    raise exception 'el concepto % es de deudas: se paga desde Cuentas por pagar', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_conc.naturaleza <> 'egreso' then
    raise exception 'el concepto % no es de egreso', v_conc.codigo using errcode = 'P0001';
  end if;
  if v_conc.serie <> 'EG' then
    raise exception 'el concepto % no es de la serie EG', v_conc.codigo using errcode = 'P0001';
  end if;
  if not v_conc.activo then
    raise exception 'el concepto % está inactivo', v_conc.codigo using errcode = 'P0001';
  end if;
  if not (v_rol = any (v_conc.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para el concepto %', v_conc.codigo using errcode = '42501';
  end if;

  -- OPE-04: el fondo del egreso sale del concepto. Un cliente anterior que mande otro fondo se rechaza para que recargue.
  select f.codigo into v_fondo_c from app.centro_costo f where f.org_id = v_org and f.id = v_conc.centro_costo_id;
  if nullif(btrim(p_datos ->> 'fondo'), '') is not null and nullif(btrim(p_datos ->> 'fondo'), '') is distinct from v_fondo_c then
    raise exception 'el egreso toma el fondo del concepto %: recarga los datos y vuelve a registrar', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;
  v_linea := jsonb_build_object('concepto', v_conc.codigo, 'cantidad', 1, 'importe', v_importe)
    || case when v_fondo_c is not null then jsonb_build_object('fondo', v_fondo_c) else '{}'::jsonb end;
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', 'salida', 'caja', p_datos ->> 'caja', 'lineas', jsonb_build_array(v_linea));
  if v_pers is not null then
    v_op := v_op || jsonb_build_object('persona_id', v_pers);
  end if;

  -- Posible duplicado: egreso vivo de hoy, misma caja, mismo concepto y mismo beneficiario. Con la caja bloqueada, ve lo confirmado.
  perform pg_advisory_xact_lock(hashtextextended('duplicado:' || v_org::text || ':' || v_conc.id::text, 0));
  if not p_aceptar_duplicado then
    select o.serie, o.numero, o.total, (select u.email from auth.users u where u.id = o.creado_por)::text as email into v_prev
    from app.operacion o
    join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    where o.org_id = v_org and o.serie = 'EG' and o.revierte_a is null and o.fecha = v_hoy and o.moneda = (select z.moneda from app.caja z where z.id = v_caja) and l.concepto_id = v_conc.id
      and (case when v_pers is not null then o.persona_id = v_pers else o.persona_id is null and lower(extensions.unaccent(normalize(d.beneficiario, nfc))) = lower(extensions.unaccent(v_ben)) end)
      and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)
    order by o.numero desc limit 1;
    if found then
      return jsonb_build_object('duplicado', true, 'previo', jsonb_build_object(
        'serie', v_prev.serie, 'numero', v_prev.numero, 'total', v_prev.total, 'creado_por_email', v_prev.email));
    end if;
  end if;

  v_id := app.registrar_operacion(v_op);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, v_ben, v_glosa, v_resp);
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'duplicado', false, 'anulado', false);
end $function$


