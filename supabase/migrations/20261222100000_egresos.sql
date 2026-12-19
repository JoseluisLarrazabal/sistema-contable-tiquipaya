-- OPE-02: egresos de caja con beneficiario, glosa y respaldo. Solo base de datos.
-- Orden de bloqueos (igual que registrar_operacion): clave -> plan (compartido) -> periodo -> caja -> concepto -> persona/fondo -> serie.
-- El aviso de duplicado se evalúa con la caja ya bloqueada: dos envíos simultáneos con claves distintas se serializan y el segundo ve al primero.

-- ---------------------------------------------------------------- detalle de la operación
-- Datos de texto que no caben en la operación (inmutable y compartida por todos los documentos). Genérica: OPE-01 la reutiliza.
create table app.operacion_detalle (
  org_id uuid not null references app.org (id),
  operacion_id uuid primary key,
  -- Sin caracteres de control, de dirección de texto (bidi) ni invisibles (ancho cero, U+00AD, U+061C, U+115F, U+1160, U+2060, U+3164, U+FEFF, U+FFA0): se imprimen en un comprobante firmado. La glosa admite saltos de línea.
  beneficiario text check (beneficiario is null or (btrim(beneficiario) <> '' and length(beneficiario) <= 200
    and beneficiario !~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]')),
  glosa text not null check (btrim(glosa) <> '' and length(glosa) <= 500
    and glosa !~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]'),
  respaldo text check (respaldo is null or (btrim(respaldo) <> '' and length(respaldo) <= 200
    and respaldo !~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]')),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);

-- Solo en la transacción que crea la operación (como líneas y retenciones).
create function app.operacion_detalle_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_o app.operacion;
begin
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  if not found or v_o.txid <> pg_current_xact_id() or v_o.created_at <> now() then
    raise exception 'el detalle solo se agrega en la transacción que crea la operación' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.operacion_detalle_validar() from public, anon, authenticated;
create trigger operacion_detalle_validar before insert on app.operacion_detalle for each row execute function app.operacion_detalle_validar();

create trigger inmutable before update or delete on app.operacion_detalle for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.operacion_detalle for each statement execute function app.libro_inmutable();
alter table app.operacion_detalle enable always trigger inmutable;
alter table app.operacion_detalle enable always trigger inmutable_truncar;
select app.auditar_tabla('app.operacion_detalle');

-- Solo ADM y CON (el beneficiario y la glosa son de tesorería); AUX no lee egresos.
alter table app.operacion_detalle enable row level security;
grant select on app.operacion_detalle to authenticated;
create policy operacion_detalle_select on app.operacion_detalle for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- ---------------------------------------------------------------- vista de egresos
-- Una fila por egreso (no por anulación). Vista invoker: la RLS de operacion y del detalle aplican al lector. Sin funciones con SET por fila.
create view public.v_egresos with (security_invoker = true) as
  select o.id as operacion_id, o.fecha as dia, o.serie, o.numero, k.codigo as caja, o.moneda,
         coalesce(d.beneficiario, p.nombre) as beneficiario, o.persona_id,
         c.codigo as concepto_codigo, c.nombre as concepto, f.codigo as fondo, d.glosa, d.respaldo, o.total,
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado, o.created_at
  from app.operacion_detalle d
  join app.operacion o on o.org_id = d.org_id and o.id = d.operacion_id
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
  join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
  left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  where o.serie = 'EG' and o.revierte_a is null and (select app.rol_actual()) in ('ADM', 'CON');

-- ---------------------------------------------------------------- registrar_egreso
-- p_datos: {caja, concepto, importe, fondo?, persona_id? | beneficiario?, glosa, respaldo}.
-- Fecha = hoy (app.hoy). El importe es lo que sale de la caja (el sindicato no hace retenciones). Devuelve {operacion_id, serie, numero, total, duplicado: false}, o
-- {duplicado: true, previo: {...}} sin registrar nada si hay un egreso igual hoy y no se aceptó (p_aceptar_duplicado).
create function public.registrar_egreso(p_clave text, p_datos jsonb, p_aceptar_duplicado boolean default false) returns jsonb
language plpgsql security definer set search_path = ''
as $$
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
  v_linea := jsonb_build_object('concepto', p_datos ->> 'concepto', 'cantidad', 1, 'importe', v_importe);
  if p_datos ? 'fondo' and jsonb_typeof(p_datos -> 'fondo') = 'string' then
    v_linea := v_linea || jsonb_build_object('fondo', p_datos ->> 'fondo');
  end if;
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

  -- El concepto ganó fondo después de que la pantalla cargó sus datos: sin esto se registraría con un fondo que la persona no vio.
  -- La pantalla siempre envía la clave «fondo» (null = sin fondo). El hint le dice que recargue.
  if v_conc.centro_costo_id is not null and jsonb_typeof(p_datos -> 'fondo') is distinct from 'string' then
    raise exception 'el concepto % ahora tiene fondo: recarga los datos y elige el fondo', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;

  -- Posible duplicado: egreso vivo de hoy, misma caja, mismo concepto y mismo beneficiario. Con la caja bloqueada, ve lo confirmado.
  if not p_aceptar_duplicado then
    select o.serie, o.numero, o.total, (select u.email from auth.users u where u.id = o.creado_por)::text as email into v_prev
    from app.operacion o
    join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    where o.org_id = v_org and o.serie = 'EG' and o.revierte_a is null and o.fecha = v_hoy and o.caja_id = v_caja and l.concepto_id = v_conc.id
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
end $$;

-- ---------------------------------------------------------------- consulta por clave
-- Para la pantalla que perdió la respuesta de un envío: ¿quedó registrado el egreso con esta clave? Solo claves del propio usuario.
-- Toma el mismo candado que registrar_egreso: si el envío sigue en curso, espera a que termine y lo ve.
create function public.egreso_por_clave(p_clave text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_key text;
begin
  perform app.exigir_rol('CON', 'ADM');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  v_key := 'egreso:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key and o.serie = 'EG' and o.creado_por = auth.uid();
  if not found then
    return null;
  end if;
  return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'fecha', v_o.fecha,
    'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_o.id));
end $$;

-- ---------------------------------------------------------------- impresión de comprobantes de egreso
-- Parte del cuerpo de calendario_hojas (semana y gestión solo de lo guardado) y suma EG: una línea, detalle presente y montos en letras (de 0,10 a 999.999,99). Solo ADM y CON imprimen EG.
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
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and (o.serie not in ('HR', 'AH', 'EG') or o.revierte_a is not null)) then
    raise exception 'este recibo aún no tiene formato' using errcode = 'P0001';
  end if;
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (o.serie = 'EG' or exists (select 1 from app.operacion_detalle d where d.org_id = o.org_id and d.operacion_id = o.id))) then
    raise exception 'tu rol no imprime comprobantes de egreso' using errcode = '42501';
  end if;
  -- El monto en letras (AH y EG) solo cubre 0,10 a 999.999,99: fuera de eso no se imprime. El egreso no lo registra por debajo de 0,10.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie in ('AH', 'EG') and (o.total < 0.10 or o.total > 999999.99)) then
    raise exception 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)' using errcode = 'P0001';
  end if;
  -- El formato imprime una sola línea por recibo: los de cobro y egreso tienen exactamente una; si no, no se imprime a medias.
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
         else '{}'::jsonb end as j
    from unnest(p_operaciones) with ordinality p (id, ord)
    join app.operacion o on o.org_id = v_org and o.id = p.id
    join app.org g on g.id = o.org_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id
    left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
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
revoke all on public.v_egresos from public, anon;
grant select on public.v_egresos to authenticated;
revoke execute on function public.registrar_egreso(text, jsonb, boolean) from public, anon;
grant execute on function public.registrar_egreso(text, jsonb, boolean) to authenticated;
revoke execute on function public.egreso_por_clave(text) from public, anon;
grant execute on function public.egreso_por_clave(text) to authenticated;
