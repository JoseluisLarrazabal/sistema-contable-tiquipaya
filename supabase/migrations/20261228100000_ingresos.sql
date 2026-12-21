-- OPE-01 / AUX-03: otros ingresos (afiliaciones, alquileres, garantías, reposiciones, saldo inicial) con recibo de ingreso. Solo base de datos.
-- Orden de bloqueos (el de registrar_operacion y app.cobrar): clave -> plan (compartido) -> periodo -> caja -> concepto -> vehículo (compartido) -> persona -> fondo -> serie.
-- El aviso de duplicado se evalúa con la caja ya bloqueada: dos envíos simultáneos con claves distintas se serializan y el segundo ve al primero.
-- Reutiliza app.operacion_detalle (beneficiario = el pagador, copiado al registrar: el recibo no cambia si después se renombra la persona).
-- AUX no lee operacion_detalle: su lista del día sale de ingresos_de_hoy (definer), solo con lo que registró.

-- ---------------------------------------------------------------- registrar_ingreso
-- p_datos: {concepto, cantidad?, importe, fondo?, vehiculo_id? | persona_id? | pagador?, glosa?, respaldo?}. La caja es la única de ingresos en Bs (unique por tipo y moneda).
-- importe = el total que vio la persona: el que escribió (concepto de importe libre) o cantidad × tarifa (concepto con tarifa). Si la tarifa cambió se rechaza con hint «recargar».
-- Con vehículo paga su titular vigente: se resuelve dentro de la transacción, con el vehículo ya bloqueado.
-- Fondo: solo el concepto de importe libre lo deja elegir; con tarifa se aplica el del concepto. El recibo imprime el fondo que usó el asiento (la regla manda).
-- Devuelve {operacion_id, serie, numero, total, duplicado: false, anulado}, o {duplicado: true, previo: {...}} sin registrar nada.
-- En el aviso de duplicado, creado_por_email va en null si quien cobra es AUX.
create function public.registrar_ingreso(p_clave text, p_datos jsonb, p_aceptar_duplicado boolean default false) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_perm text[] := array['concepto', 'cantidad', 'importe', 'fondo', 'vehiculo_id', 'persona_id', 'pagador', 'glosa', 'respaldo'];
  v_k text;
  v_mal constant text := '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_mal_glosa constant text := '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_key text;
  v_cant numeric;
  v_importe numeric;
  v_total numeric;
  v_prec numeric;
  v_veh uuid;
  v_pers uuid;
  v_pag text;
  v_glosa text;
  v_resp text;
  v_nombre text;
  v_nom text;
  v_fondo_c text;
  v_fondo_in text;
  v_hoy date;
  v_caja uuid;
  v_caja_cod text;
  v_conc app.concepto;
  v_ve app.vehiculo;
  v_prev record;
  v_linea jsonb;
  v_op jsonb;
  v_id uuid;
  v_o app.operacion;
  v_d app.operacion_detalle;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  if p_aceptar_duplicado is null then
    raise exception 'p_aceptar_duplicado no puede ser nulo' using errcode = 'P0001';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'los datos del ingreso deben ser un objeto' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'clave desconocida %', v_k using errcode = 'P0001';
  end loop;
  if jsonb_typeof(p_datos -> 'concepto') is distinct from 'string' then
    raise exception 'el concepto es obligatorio (código)' using errcode = 'P0001';
  end if;
  v_cant := coalesce(app.num_json(p_datos -> 'cantidad', 'cantidad', 0), 1);
  if v_cant < 1 or v_cant > 999 then
    raise exception 'la cantidad debe ser un entero de 1 a 999' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'el importe debe ser mayor que cero' using errcode = 'P0001';
  end if;
  if v_importe < 0.10 then
    raise exception 'el importe mínimo es 0,10: el recibo no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  if v_importe > 999999.99 then
    raise exception 'el importe máximo es 999.999,99: el recibo no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  foreach v_k in array array['fondo', 'pagador', 'glosa', 'respaldo'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) not in ('string', 'null') then
      raise exception '% debe ser texto', v_k using errcode = 'P0001';
    end if;
  end loop;
  foreach v_k in array array['vehiculo_id', 'persona_id'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) <> 'null'
       and (jsonb_typeof(p_datos -> v_k) <> 'string' or not pg_input_is_valid(p_datos ->> v_k, 'uuid')) then
      raise exception '% inválido', v_k using errcode = 'P0001';
    end if;
  end loop;
  v_veh := (p_datos ->> 'vehiculo_id')::uuid;
  v_pers := (p_datos ->> 'persona_id')::uuid;
  v_pag := nullif(btrim(regexp_replace(normalize(p_datos ->> 'pagador', nfc), '\s+', ' ', 'g')), ''); -- NFC y espacios internos colapsados
  if (v_veh is not null)::int + (v_pers is not null)::int + (v_pag is not null)::int <> 1 then
    raise exception 'indica quién paga: un vehículo, una persona registrada o un nombre, una sola de las tres' using errcode = 'P0001';
  end if;
  if length(v_pag) > 200 then
    raise exception 'el pagador admite hasta 200 caracteres' using errcode = 'P0001';
  end if;
  if v_pag ~ v_mal then
    raise exception 'el pagador contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;
  v_glosa := nullif(btrim(p_datos ->> 'glosa'), '');
  if length(v_glosa) > 500 then
    raise exception 'la glosa admite hasta 500 caracteres' using errcode = 'P0001';
  end if;
  if v_glosa ~ v_mal_glosa then
    raise exception 'la glosa contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;
  v_resp := nullif(btrim(p_datos ->> 'respaldo'), '');
  if length(v_resp) > 200 then
    raise exception 'el respaldo admite hasta 200 caracteres' using errcode = 'P0001';
  end if;
  if v_resp ~ v_mal then
    raise exception 'el respaldo contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;
  v_fondo_in := nullif(btrim(p_datos ->> 'fondo'), '');

  -- 0) Clave (el mismo candado que registrar_operacion): una repetición espera al primer envío y ve su ingreso.
  -- Se compara lo que la persona pidió, no lo que se resolvió (el titular pudo cambiar después): el reintento de una respuesta perdida devuelve el mismo recibo.
  v_key := 'ingreso:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    select * into v_d from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = v_o.id;
    if not found or v_o.creado_por is distinct from auth.uid() or v_o.serie in ('HR', 'AH', 'EG')
       or not exists (select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
                      where l.org_id = v_org and l.operacion_id = v_o.id and l.n = 1 and k.codigo = p_datos ->> 'concepto'
                        and l.cantidad = v_cant and l.importe = v_importe
                        and (v_fondo_in is null or l.centro_costo_id = (select f.id from app.centro_costo f where f.org_id = v_org and f.codigo = v_fondo_in)))
       or (v_veh is not null and v_o.vehiculo_id is distinct from v_veh)
       or (v_pers is not null and (v_o.persona_id is distinct from v_pers or v_o.vehiculo_id is not null))
       or (v_pag is not null and (v_d.beneficiario is distinct from v_pag or v_o.persona_id is not null or v_o.vehiculo_id is not null))
       or (v_glosa is not null and v_d.glosa <> v_glosa) or v_d.respaldo is distinct from v_resp then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'duplicado', false,
      'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_o.id));
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja 4) concepto
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select k.id, k.codigo into v_caja, v_caja_cod from app.caja k where k.org_id = v_org and k.tipo = 'ingresos' and k.moneda = 'BOB';
  if not found then
    raise exception 'no hay una caja de ingresos en bolivianos configurada' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_caja for update;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.codigo = p_datos ->> 'concepto' for share;
  if not found then
    raise exception 'concepto % no encontrado', p_datos ->> 'concepto' using errcode = 'P0002';
  end if;
  -- Lo que la pantalla ofreció pudo cambiar mientras se escribía: el hint «recargar» le dice que vuelva a leer el catálogo.
  if not v_conc.activo then
    raise exception 'el concepto % está inactivo: recarga los datos y elige otro', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_conc.naturaleza not in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia', 'aporte_patrimonial')
     or v_conc.uso is not null or v_conc.serie in ('HR', 'AH', 'EG', 'AS') then
    raise exception 'el concepto % no se cobra aquí: recarga los datos y elige otro', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;
  if not (v_rol = any (v_conc.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para el concepto %', v_conc.codigo using errcode = '42501';
  end if;
  select f.codigo into v_fondo_c from app.centro_costo f where f.org_id = v_org and f.id = v_conc.centro_costo_id;
  -- La pantalla siempre envía la clave «fondo» (null = sin fondo). Solo el concepto de importe libre deja elegir fondo: con tarifa
  -- (y para AUX siempre) se envía el del concepto, el que vio la persona, o se recarga.
  if (v_conc.centro_costo_id is not null and jsonb_typeof(p_datos -> 'fondo') is distinct from 'string')
     or ((v_rol = 'AUX' or not v_conc.importe_libre) and v_fondo_in is distinct from v_fondo_c) then
    raise exception 'el fondo del concepto % cambió: recarga los datos y vuelve a registrar', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;

  -- Precio: libre (lo escribió la persona, cantidad 1) o tarifa vigente hoy, con el concepto ya bloqueado.
  if v_conc.importe_libre then
    if v_cant <> 1 then
      raise exception 'el concepto % es de importe libre: la cantidad es 1', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
    end if;
    v_total := v_importe;
  else
    select t.precio into v_prec from app.tarifa t where t.org_id = v_org and t.concepto_id = v_conc.id and t.vigente_desde <= v_hoy
    order by t.vigente_desde desc limit 1;
    if not found then
      raise exception 'el concepto % no tiene tarifa vigente', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
    end if;
    v_total := round(v_cant * v_prec, 2);
    if v_total <> v_importe then
      raise exception 'la tarifa de % cambió: ahora son Bs % por unidad (total Bs %). Recarga los datos y vuelve a registrar', v_conc.nombre, v_prec, v_total
        using errcode = 'P0001', hint = 'recargar';
    end if;
    if v_total < 0.10 or v_total > 999999.99 then
      raise exception 'el total debe estar entre 0,10 y 999.999,99: el recibo no podría escribirlo en letras' using errcode = 'P0001';
    end if;
  end if;

  -- 5) vehículo (compartido: una transferencia o una baja esperan a este cobro y viceversa) y persona. El titular se lee con el vehículo ya bloqueado.
  if v_veh is not null then
    select * into v_ve from app.vehiculo v where v.org_id = v_org and v.id = v_veh for share;
    if not found then
      raise exception 'vehículo no encontrado' using errcode = 'P0002';
    end if;
    if v_ve.baja_fecha is not null then
      raise exception 'el vehículo % está dado de baja', coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = v_veh and vp.vigente_hasta is null limit 1), v_ve.codigo)
        using errcode = 'P0001';
    end if;
    select t.persona_id into v_pers from app.titularidad t where t.org_id = v_org and t.vehiculo_id = v_veh and t.vigente_hasta is null;
    if not found then
      raise exception 'el vehículo % no tiene titular vigente', coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = v_veh and vp.vigente_hasta is null limit 1), v_ve.codigo)
        using errcode = 'P0001';
    end if;
  end if;
  if v_pers is not null then
    select p.nombre into v_nombre from app.persona p where p.org_id = v_org and p.id = v_pers for share;
    if not found then
      raise exception 'persona no encontrada' using errcode = 'P0002';
    end if;
    -- Copia del nombre para el recibo; sin caracteres invisibles ni de control, que el recibo no debe imprimir.
    v_pag := left(btrim(regexp_replace(regexp_replace(normalize(v_nombre, nfc), v_mal, '', 'g'), '\s+', ' ', 'g')), 200);
  elsif v_conc.exige_persona then
    raise exception 'el concepto % exige una persona registrada: elige un socio o un vehículo', v_conc.codigo using errcode = 'P0001';
  end if;

  -- Glosa de reserva: el nombre del concepto, limpio y recortado como el del pagador (el CHECK del detalle rechazaría un nombre con invisibles o muy largo).
  v_nom := coalesce(nullif(left(btrim(regexp_replace(regexp_replace(normalize(v_conc.nombre, nfc), v_mal, '', 'g'), '\s+', ' ', 'g')), 500), ''), 'Ingreso');

  -- Posible duplicado: ingreso vivo de hoy, misma caja, mismo concepto y mismo pagador (vehículo o persona resuelta; o el nombre escrito). Con la caja bloqueada, ve lo confirmado.
  if not p_aceptar_duplicado then
    select o.serie, o.numero, o.total,
           case when v_rol <> 'AUX' then (select u.email from auth.users u where u.id = o.creado_por)::text end as email into v_prev -- AUX no ve el correo de un compañero
    from app.operacion o
    join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    where o.org_id = v_org and o.sentido = 'entrada' and o.serie not in ('HR', 'AH', 'EG') and o.revierte_a is null and o.fecha = v_hoy
      and o.caja_id = v_caja and l.concepto_id = v_conc.id
      and (case when v_veh is not null or v_pers is not null then o.vehiculo_id = v_veh or o.persona_id = v_pers -- el mismo vehículo o la misma persona (por otro de sus vehículos o directo)
                else o.persona_id is null and o.vehiculo_id is null
                     and lower(extensions.unaccent(normalize(d.beneficiario, nfc))) = lower(extensions.unaccent(v_pag)) end)
      and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)
    order by o.numero desc limit 1;
    if found then
      return jsonb_build_object('duplicado', true, 'previo', jsonb_build_object(
        'serie', v_prev.serie, 'numero', v_prev.numero, 'total', v_prev.total, 'creado_por_email', v_prev.email));
    end if;
  end if;

  -- Siempre el importe que vio la persona: registrar_operacion rechaza uno distinto de cantidad × tarifa.
  v_linea := jsonb_build_object('concepto', v_conc.codigo, 'cantidad', v_cant, 'importe', v_importe);
  if v_fondo_in is not null then
    v_linea := v_linea || jsonb_build_object('fondo', v_fondo_in);
  end if;
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', 'entrada', 'caja', v_caja_cod, 'lineas', jsonb_build_array(v_linea));
  if v_pers is not null then
    v_op := v_op || jsonb_build_object('persona_id', v_pers);
  end if;
  if v_veh is not null then
    v_op := v_op || jsonb_build_object('vehiculo_id', v_veh);
  end if;
  v_id := app.registrar_operacion(v_op);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_id, v_pag, coalesce(v_glosa, v_nom), v_resp);
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'duplicado', false, 'anulado', false);
end $$;

-- ---------------------------------------------------------------- consulta por clave
-- Para la pantalla que perdió la respuesta de un envío: ¿quedó registrado el ingreso con esta clave? Solo claves del propio usuario.
-- Toma el mismo candado que registrar_ingreso: si el envío sigue en curso, espera a que termine y lo ve.
create function public.ingreso_por_clave(p_clave text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_key text;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  v_key := 'ingreso:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key and o.creado_por = auth.uid();
  if not found then
    return null;
  end if;
  return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'fecha', v_o.fecha,
    'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_o.id));
end $$;

-- ---------------------------------------------------------------- lista del día
-- Los ingresos de hoy (los que pasaron por registrar_ingreso, es decir, con detalle). ADM y CON ven todos; AUX solo los que registró.
-- Definer y no una vista: AUX no lee ni el detalle ni las placas, y aquí solo recibe sus propias filas.
create function public.ingresos_de_hoy()
returns table (operacion_id uuid, serie text, numero bigint, pagador text, placa text, concepto text, total numeric, anulado boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  return query
  select o.id, o.serie, o.numero, d.beneficiario,
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
            and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
         k.nombre, o.total,
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id), o.created_at
  from app.operacion o
  join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where o.org_id = v_org and o.sentido = 'entrada' and o.serie not in ('HR', 'AH', 'EG') and o.revierte_a is null
    and o.fecha = app.hoy(v_org) and (v_rol in ('ADM', 'CON') or o.creado_por = auth.uid())
  order by o.created_at desc, o.numero desc
  limit 50;
end $$;

-- ---------------------------------------------------------------- impresión de recibos
-- Parte del cuerpo de egresos (20261222100000) y suma el recibo de ingreso: las entradas de una línea de un concepto de ingreso, nivelación o frecuencias (sin detalle). Material, cobros a cuenta y demás siguen sin formato.
-- AUX imprime entradas, nunca salidas. El monto en letras (0,10 a 999.999,99) se exige a todo lo que no es HR.
create or replace function public.imprimir_recibos(p_operaciones uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  if p_operaciones is null or array_ndims(p_operaciones) is distinct from 1 or cardinality(p_operaciones) not between 1 and 60 then
    raise exception 'indica de 1 a 60 recibos' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(p_operaciones) x where x is null) then
    raise exception 'los recibos no pueden ser nulos' using errcode = 'P0001';
  end if;
  select array_agg(distinct x order by x) into v_ids from unnest(p_operaciones) x;
  if cardinality(v_ids) <> cardinality(p_operaciones) then
    raise exception 'hay recibos repetidos' using errcode = 'P0001';
  end if;
  if (select count(*) from app.operacion o where o.org_id = v_org and o.id = any (v_ids)) <> cardinality(v_ids) then
    raise exception 'recibo no encontrado' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (o.revierte_a is not null or not (o.serie in ('HR', 'AH', 'EG')
                  -- Las series son libres (las fija cada concepto): lo que da formato es el concepto. Cobros de ingreso (los mismos que registrar_ingreso admite) y nivelación o frecuencias.
                  or (o.sentido = 'entrada' and o.caja_destino_id is null and exists (
                        select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
                        where l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
                          and (k.uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_anual')
                               or (k.uso is null and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia', 'aporte_patrimonial')))))))) then
    raise exception 'este recibo aún no tiene formato' using errcode = 'P0001';
  end if;
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.sentido = 'salida') then
    raise exception 'tu rol no imprime comprobantes de egreso' using errcode = '42501';
  end if;
  -- AUX imprime solo lo que registró cuando hay detalle (pagador, glosa): sin él (hojas, ahorros, nivelaciones, frecuencias) no hay nada ajeno que leer.
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
                                          where o.org_id = v_org and o.id = any (v_ids) and o.creado_por is distinct from auth.uid()) then
    raise exception 'solo puedes imprimir los ingresos que registraste tú' using errcode = '42501';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie <> 'HR' and (o.total < 0.10 or o.total > 999999.99)) then
    raise exception 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)' using errcode = 'P0001';
  end if;
  -- El formato imprime una sola línea por recibo: si no, no se imprime a medias.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (select count(*) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id) <> 1) then
    raise exception 'este recibo no tiene el formato de una sola línea' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie = 'EG'
             and not exists (select 1 from app.operacion_detalle d where d.org_id = o.org_id and d.operacion_id = o.id)) then
    raise exception 'este egreso no tiene detalle: no se puede imprimir' using errcode = 'P0001';
  end if;
  -- Dos impresiones simultáneas del mismo recibo se serializan: solo una es el original.
  perform pg_advisory_xact_lock(hashtextextended('impresion:' || v_org::text || ':' || x::text, 0)) from unnest(v_ids) x;

  select coalesce(jsonb_agg(r.j order by r.ord), '[]'::jsonb) into v_res
  from (
    select p.ord, jsonb_build_object(
      'operacion_id', o.id, 'serie', o.serie, 'numero', o.numero, 'numero_texto', lpad(o.numero::text, 6, '0'),
      'copia', exists (select 1 from app.impresion i where i.org_id = o.org_id and i.operacion_id = o.id),
      'anulado', exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id),
      'fecha', o.fecha, 'hora', to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
      'titular', pe.nombre,
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
                  and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
      'linea', li.codigo,
      'semana', coalesce(h.semana, l.semana), 'gestion', coalesce(h.gestion, l.gestion), -- solo lo guardado: nunca se recalcula con el calendario de hoy
      'concepto_codigo', k.codigo, 'concepto_nombre', k.nombre,
      'cantidad', l.cantidad, 'precio', coalesce(l.precio, l.importe), 'importe', l.importe, 'total', o.total)
      || case when o.serie = 'EG' then jsonb_build_object(
           'caja_codigo', ca.codigo, 'caja_nombre', ca.nombre, 'moneda', o.moneda,
           'beneficiario', coalesce(d.beneficiario, pe.nombre), 'glosa', d.glosa, 'respaldo', d.respaldo,
           'fondo_codigo', f.codigo, 'fondo_nombre', f.nombre)
         when o.serie not in ('HR', 'AH') then jsonb_build_object(
           'caja_nombre', ca.nombre, 'pagador', coalesce(d.beneficiario, pe.nombre), 'glosa', coalesce(d.glosa, k.nombre), 'respaldo', d.respaldo,
           'fondo_codigo', fa.codigo, 'fondo_nombre', fa.nombre)
         else '{}'::jsonb end as j
    from unnest(p_operaciones) with ordinality p (id, ord)
    join app.operacion o on o.org_id = v_org and o.id = p.id
    join app.org g on g.id = o.org_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id
    left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
    -- Fondo del recibo de ingreso: el que el asiento usó (un solo fondo). Si la regla reparte entre varios o no lleva fondo, no se imprime ninguno.
    left join lateral (select max(c.codigo) as codigo, max(c.nombre) as nombre from app.asiento a
                       join app.asiento_linea al on al.org_id = a.org_id and al.asiento_id = a.id and al.centro_costo_id is not null
                       join app.centro_costo c on c.org_id = al.org_id and c.id = al.centro_costo_id
                       where a.org_id = o.org_id and a.operacion_id = o.id having count(distinct al.centro_costo_id) = 1) fa on true
    left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
    left join app.persona pe on pe.org_id = o.org_id and pe.id = o.persona_id
    left join app.vehiculo ve on ve.org_id = o.org_id and ve.id = o.vehiculo_id
    left join app.linea li on li.org_id = ve.org_id and li.id = ve.linea_id
  ) r;
  if jsonb_array_length(v_res) <> cardinality(v_ids) then
    raise exception 'no se pudieron preparar todos los recibos' using errcode = 'P0001';
  end if;
  insert into app.impresion (org_id, operacion_id) select v_org, x from unnest(v_ids) x;
  return v_res;
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function public.registrar_ingreso(text, jsonb, boolean) from public, anon;
grant execute on function public.registrar_ingreso(text, jsonb, boolean) to authenticated;
revoke execute on function public.ingreso_por_clave(text) from public, anon;
grant execute on function public.ingreso_por_clave(text) to authenticated;
revoke execute on function public.ingresos_de_hoy() from public, anon;
grant execute on function public.ingresos_de_hoy() to authenticated;
