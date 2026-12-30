-- Bitácora para quien audita (AUD-02): quién hizo qué, cuándo y con qué importe, en una sola lista.
-- Junta operaciones, anulaciones, asientos sin operación, impresiones de recibos y los cambios de datos (app.audit_log).
-- Solo lectura: no cambia audit_log, sus disparadores ni las políticas. public.bitacora y bitacora_opciones se quedan hasta que la web publicada deje de usarlas.
-- Cada fuente se ordena y se corta por su cuenta y después se unen: la paginación es por clave (instante, fuente, id), sin OFFSET.
-- Solo se indexan las dos fuentes que crecen (con 100.000 cambios y 30.000 operaciones, los índices de asiento e impresión no cambiaban los tiempos).

create index operacion_actividad on app.operacion (org_id, created_at, id);
create index audit_log_actividad on app.audit_log (org_id, created_at, id);

-- ================================================================ campos que la bitácora no muestra
-- Única lista: la usan la traducción (app.bitacora_fila) y la búsqueda, que no puede comparar contra lo que no se muestra.
create function app.bitacora_campos_ocultos(p_rol app.rol) returns text[]
language sql immutable set search_path = ''
as $$
  select array['id', 'sesion', 'org_id', 'created_at', 'updated_at', 'creado_por', 'actualizado_por', 'activado_por', 'cerrado_por', 'desactivado_por',
               'huella', 'clave', 'n', 'desde_seq', 'hasta_seq']
      || case when coalesce(app.ve_nacimiento(p_rol), false) then array[]::text[] else array['fecha_nacimiento'] end
$$;
revoke execute on function app.bitacora_campos_ocultos(app.rol) from public, anon, authenticated;

-- app.bitacora_fila pasa a leer esa lista. Se reescribe solo ese texto sobre la definición vigente (como en 20270108100100_roles).
do $$
declare
  v_antes text := pg_get_functiondef('app.bitacora_fila(uuid, text, jsonb, app.audit_log)'::regprocedure);
  v_nueva text;
begin
  v_nueva := regexp_replace(v_antes, 'c_ocultos constant text\[\] := array\[[^]]*\];', 'c_ocultos constant text[] := app.bitacora_campos_ocultos(app.rol_actual());');
  v_nueva := replace(v_nueva, ' and (k.k <> ''fecha_nacimiento'' or coalesce(app.ve_nacimiento(app.rol_actual()), false))', '');
  if position('app.bitacora_campos_ocultos' in v_nueva) = 0 or position('fecha_nacimiento' in v_nueva) > 0 then
    raise exception 'app.bitacora_fila cambió: revisa la lista de campos ocultos';
  end if;
  execute v_nueva;
end $$;

-- ================================================================ ayudas
-- Como en «Cajas y arqueo»: el nombre para firmar y, si no hay, el correo.
create function app.actividad_persona(p_org uuid, p_user uuid) returns text
language sql stable set search_path = ''
as $$
  select case when p_user is null then 'El sistema'
    else coalesce(app.nombre_de(p_org, p_user), (select u.email::text from auth.users u where u.id = p_user), 'Usuario eliminado') end
$$;
revoke execute on function app.actividad_persona(uuid, uuid) from public, anon, authenticated;

-- Lo que entra en la bitácora con esos filtros, para quien pregunta. Es el ÚNICO sitio con las condiciones: la lista y el resumen la llaman.
-- fuente: 1 anulación de una operación, 2 anulación de un asiento, 3 dinero, 4 asiento sin operación, 5 impresión, 6 cambio de datos (su id va en n).
-- (p_t, p_f, p_k): la última fila ya entregada; solo salen las que van después en el orden (creado desc, fuente, id desc). p_limite null: todas.
create function app.actividad_claves(p_desde date, p_hasta date, p_usuario uuid, p_tipo text, p_texto text, p_t timestamptz, p_f int, p_k text, p_limite int)
returns table (fuente int, id uuid, n bigint, creado timestamptz)
language plpgsql stable set search_path = '' set plan_cache_mode = force_custom_plan -- cada combinación de filtros pide su plan
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol := app.rol_actual();
  v_ocultas text[] := app.bitacora_ocultas(v_rol);
  v_campos text[] := app.bitacora_campos_ocultos(v_rol);
  v_tz text;
  v_ini timestamptz;
  v_fin timestamptz;
  v_t timestamptz := coalesce(p_t, 'infinity');
  v_f int := coalesce(p_f, 0);
  v_k uuid := case when p_f between 1 and 5 then p_k::uuid end;
  v_n bigint := case when p_f = 6 then p_k::bigint end;
  v_tablas text[];
  v_texto text := nullif(btrim(coalesce(p_texto, '')), '');
  v_pat text;        -- para códigos, documentos y valores
  v_pat_nombre text; -- sin tildes, para nombres
  v_pat_json text;   -- como se ve el texto dentro de un jsonb, para descartar rápido
  v_placa text;
  v_recibo text[];
  v_per uuid[] := '{}';
  v_veh uuid[] := '{}';
  v_ops uuid[] := '{}';
  v_ids text[] := '{}';
begin
  if (p_desde is not null and not isfinite(p_desde)) or (p_hasta is not null and not isfinite(p_hasta)) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  if p_desde > p_hasta then
    raise exception 'la fecha inicial % es posterior a la final %', to_char(p_desde, 'DD/MM/YYYY'), to_char(p_hasta, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if p_tipo like 'm:%' then
    select array_agg(c.tabla) into v_tablas from app.bitacora_catalogo() c where c.modulo = substr(p_tipo, 3);
  end if;
  if p_tipo is not null and v_tablas is null and p_tipo not in ('dinero', 'anulaciones', 'asientos', 'impresiones', 'eliminados') then
    raise exception 'tipo de actividad desconocido' using errcode = 'P0001';
  end if;
  -- El día es el de la organización: de la medianoche local del primero a la del siguiente al último.
  select o.zona_horaria into v_tz from app.org o where o.id = v_org;
  v_ini := coalesce((p_desde::timestamp) at time zone v_tz, '-infinity');
  v_fin := coalesce(((p_hasta + 1)::timestamp) at time zone v_tz, 'infinity');

  if v_texto is not null then
    if length(v_texto) not between 3 and 80 then
      raise exception 'escribe de 3 a 80 letras o números para buscar' using errcode = 'P0001';
    end if;
    v_pat := '%' || replace(replace(replace(v_texto, '\', '\\'), '%', '\%'), '_', '\_') || '%';
    v_pat_nombre := '%' || replace(replace(replace(lower(extensions.unaccent(v_texto)), '\', '\\'), '%', '\%'), '_', '\_') || '%';
    v_pat_json := to_jsonb(v_texto)::text;
    v_pat_json := '%' || replace(replace(replace(substr(v_pat_json, 2, length(v_pat_json) - 2), '\', '\\'), '%', '\%'), '_', '\_') || '%';
    v_placa := app.norm_id(v_texto);
    -- Los mismos formatos de public.asiento_de_recibo; sin año, los de todos los años.
    v_recibo := regexp_match(upper(v_texto), '^([A-Z]{2,6})[ -]*(?:(2[0-9]{3})-)?([0-9]{1,12})$');

    select coalesce(array_agg(x.id), '{}') into v_per from app.persona x
    where x.org_id = v_org and (lower(extensions.unaccent(x.nombre)) like v_pat_nombre or x.codigo ilike v_pat
      or (app.ve_datos_personales(v_rol) and x.documento ilike v_pat));
    select coalesce(array_agg(v.id), '{}') into v_veh from app.vehiculo v
    where v.org_id = v_org and (v.codigo ilike v_pat or (length(v_placa) >= 3 and exists (
      select 1 from app.vehiculo_placa p where p.org_id = v_org and p.vehiculo_id = v.id and p.placa like '%' || v_placa || '%')));
    select coalesce(array_agg(x.id), '{}') into v_ops from (
      select o.id from app.operacion o
      where o.org_id = v_org and v_texto ~* '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' and o.id::text = lower(v_texto)
      union
      select o.id from app.operacion o
      where o.org_id = v_org and o.serie = v_recibo[1] and o.numero = v_recibo[3]::bigint and (v_recibo[2] is null or extract(year from o.fecha) = v_recibo[2]::int)
      union
      select d.operacion_id from app.operacion_detalle d where d.org_id = v_org and lower(extensions.unaccent(d.beneficiario)) like v_pat_nombre) x;
    v_ids := (v_per || v_veh || v_ops)::text[];
  end if;

  return query
  (select 1, o.id, null::bigint, o.created_at from app.operacion o
   where (p_tipo is null or p_tipo = 'anulaciones') and o.org_id = v_org and o.revierte_a is not null
     and o.created_at >= v_ini and o.created_at < v_fin and o.created_at <= v_t and (o.created_at < v_t or 1 > v_f or (v_f = 1 and o.id < v_k))
     and (p_usuario is null or o.creado_por = p_usuario or o.cobrado_por = p_usuario)
     and (v_texto is null or o.id = any (v_ops) or o.revierte_a = any (v_ops) or o.persona_id = any (v_per) or o.vehiculo_id = any (v_veh))
   order by o.created_at desc, o.id desc limit p_limite)
  union all
  (select 2, a.id, null::bigint, a.created_at from app.asiento a
   where (p_tipo is null or p_tipo = 'anulaciones') and a.org_id = v_org and a.operacion_id is null and a.revierte_a is not null
     and a.created_at >= v_ini and a.created_at < v_fin and a.created_at <= v_t and (a.created_at < v_t or 2 > v_f or (v_f = 2 and a.id < v_k))
     and (p_usuario is null or a.creado_por = p_usuario)
     and (v_texto is null or exists (select 1 from app.asiento_linea l left join app.obligacion d on d.org_id = l.org_id and d.id = l.obligacion_id
                                     where l.org_id = v_org and l.asiento_id = a.id and (l.persona_id = any (v_per) or d.vehiculo_id = any (v_veh))))
   order by a.created_at desc, a.id desc limit p_limite)
  union all
  (select 3, o.id, null::bigint, o.created_at from app.operacion o
   where (p_tipo is null or p_tipo = 'dinero') and o.org_id = v_org and o.revierte_a is null
     and o.created_at >= v_ini and o.created_at < v_fin and o.created_at <= v_t and (o.created_at < v_t or 3 > v_f or (v_f = 3 and o.id < v_k))
     and (p_usuario is null or o.creado_por = p_usuario or o.cobrado_por = p_usuario)
     and (v_texto is null or o.id = any (v_ops) or o.persona_id = any (v_per) or o.vehiculo_id = any (v_veh))
   order by o.created_at desc, o.id desc limit p_limite)
  union all
  (select 4, a.id, null::bigint, a.created_at from app.asiento a
   where (p_tipo is null or p_tipo = 'asientos') and a.org_id = v_org and a.operacion_id is null and a.revierte_a is null
     and a.created_at >= v_ini and a.created_at < v_fin and a.created_at <= v_t and (a.created_at < v_t or 4 > v_f or (v_f = 4 and a.id < v_k))
     and (p_usuario is null or a.creado_por = p_usuario)
     and (v_texto is null or exists (select 1 from app.asiento_linea l left join app.obligacion d on d.org_id = l.org_id and d.id = l.obligacion_id
                                     where l.org_id = v_org and l.asiento_id = a.id and (l.persona_id = any (v_per) or d.vehiculo_id = any (v_veh))))
   order by a.created_at desc, a.id desc limit p_limite)
  union all
  (select 5, i.id, null::bigint, i.created_at from app.impresion i
   where (p_tipo is null or p_tipo = 'impresiones') and i.org_id = v_org
     and i.created_at >= v_ini and i.created_at < v_fin and i.created_at <= v_t and (i.created_at < v_t or 5 > v_f or (v_f = 5 and i.id < v_k))
     and (p_usuario is null or i.impreso_por = p_usuario)
     and (v_texto is null or i.operacion_id = any (v_ops) or exists (select 1 from app.operacion o where o.org_id = v_org and o.id = i.operacion_id
                                                                     and (o.persona_id = any (v_per) or o.vehiculo_id = any (v_veh))))
   order by i.created_at desc, i.id desc limit p_limite)
  union all
  (select 6, null::uuid, a.id, a.created_at from app.audit_log a
   where (p_tipo is null or p_tipo = 'eliminados' or v_tablas is not null) and a.org_id = v_org and not (a.tabla = any (v_ocultas))
     and (v_tablas is null or a.tabla = any (v_tablas)) and (p_tipo is distinct from 'eliminados' or a.accion = 'DELETE')
     and a.created_at >= v_ini and a.created_at < v_fin and a.created_at <= v_t and (a.created_at < v_t or 6 > v_f or (v_f = 6 and a.id < v_n))
     and (p_usuario is null or a.actor = p_usuario)
     and (v_texto is null
       or a.registro_id = any (v_ids)
       or a.despues ->> 'persona_id' = any (v_ids) or a.antes ->> 'persona_id' = any (v_ids)
       or a.despues ->> 'vehiculo_id' = any (v_ids) or a.antes ->> 'vehiculo_id' = any (v_ids)
       or a.despues ->> 'operacion_id' = any (v_ids) or a.despues ->> 'correcta_id' = any (v_ids)
       -- Por los VALORES de antes y después, solo los que se muestran. La primera condición descarta barato; la segunda es la que decide.
       -- shortcut: recorre los cambios del período (con 100.000, cerca de 1 s en «Todo»); si el registro crece mucho, índice trigram sobre antes y después.
       or (a.accion in ('INSERT', 'UPDATE', 'DELETE') and (a.despues::text ilike v_pat_json or a.antes::text ilike v_pat_json)
           and exists (select 1 from (values (a.antes), (a.despues)) j (d)
                       cross join lateral jsonb_each(case when jsonb_typeof(j.d) = 'object' then j.d end) e
                       where not (e.key = any (v_campos))
                         and case jsonb_typeof(e.value)
                               when 'string' then e.value #>> '{}' ilike v_pat
                               when 'number' then e.value #>> '{}' ilike v_pat
                               when 'array' then not (e.value @> '[{}]') and e.value::text ilike v_pat_json
                               else false end)))
   order by a.created_at desc, a.id desc limit p_limite);
end $$;
revoke execute on function app.actividad_claves(date, date, uuid, text, text, timestamptz, int, text, int) from public, anon, authenticated;

-- Una fila lista para leer. La identidad de la fuente y el id vienen de app.actividad_claves, que ya filtró organización y rol.
create function app.actividad_fila(p_org uuid, p_tz text, p_cat jsonb, p_fuente int, p_id uuid, p_n bigint) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_o app.operacion; -- la fila: la operación, o la que anula
  v_x app.operacion; -- la operación de la que se habla: ella misma, o la anulada
  v_a app.asiento;
  v_r app.asiento;
  v_i app.impresion;
  v_l app.audit_log;
  v_hoja boolean;
  v_quien uuid;
  v_cuando timestamptz;
  v_res jsonb;
  v_uuid constant text := '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$';
begin
  if p_fuente = 6 then
    select * into v_l from app.audit_log l where l.org_id = p_org and l.id = p_n;
    v_res := app.bitacora_fila(p_org, p_tz, p_cat, v_l);
    return v_res || jsonb_build_object(
      'clave', '6:' || p_n, 'tipo', 'cambio', 'usuario', app.actividad_persona(p_org, v_l.actor),
      'autorizado_por', case when v_l.autorizado_por is not null then app.actividad_persona(p_org, v_l.autorizado_por) end,
      -- Para enlazar la ficha (una persona o un vehículo eliminados no la tienen).
      'vehiculo_id', substring(case when v_l.tabla = 'vehiculo' then case when v_l.accion <> 'DELETE' then v_l.registro_id end
                                    else coalesce(v_l.despues ->> 'vehiculo_id', v_l.antes ->> 'vehiculo_id') end from v_uuid),
      'persona_id', substring(case when v_l.tabla = 'persona' then case when v_l.accion <> 'DELETE' then v_l.registro_id end
                                   else coalesce(v_l.despues ->> 'persona_id', v_l.antes ->> 'persona_id') end from v_uuid));
  end if;

  if p_fuente in (1, 3) then
    select * into v_o from app.operacion o where o.org_id = p_org and o.id = p_id;
    v_x := v_o;
    if p_fuente = 1 then
      select * into v_x from app.operacion o where o.org_id = p_org and o.id = v_o.revierte_a;
    end if;
    v_quien := v_o.creado_por;
    v_cuando := v_o.created_at;
    v_res := jsonb_build_object(
      'tipo', case p_fuente when 1 then 'anulacion' else 'dinero' end,
      'que', case when v_x.caja_destino_id is not null then 'traspaso' when v_x.origen = 'apertura' then 'apertura'
                  when v_x.sentido = 'entrada' then 'cobro' else 'egreso' end,
      'recibo', app.comprobante(v_x.serie, v_x.numero, v_x.fecha),
      'concepto', (select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end
                   from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
                   where l.org_id = p_org and l.operacion_id = v_x.id),
      'persona', coalesce((select p.nombre from app.persona p where p.org_id = p_org and p.id = v_x.persona_id),
                          (select d.beneficiario from app.operacion_detalle d where d.org_id = p_org and d.operacion_id = v_x.id)),
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = p_org and vp.vehiculo_id = v_x.vehiculo_id
                  and vp.vigente_desde <= v_x.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= v_x.fecha)
                order by vp.vigente_desde desc limit 1),
      'caja', (select k.nombre from app.caja k where k.org_id = p_org and k.id = v_x.caja_id)
              || coalesce((select ' → ' || k.nombre from app.caja k where k.org_id = p_org and k.id = v_x.caja_destino_id), ''),
      'importe', v_x.total, 'moneda', v_x.moneda,
      'asiento_id', coalesce((select a.id from app.asiento a where a.org_id = p_org and a.operacion_id = v_o.id),
                             (select a.id from app.asiento a where a.org_id = p_org and a.operacion_id = v_x.id)),
      'talonario', v_o.contingencia,
      'cobrado_por', case when v_o.cobrado_por is distinct from v_o.creado_por and v_o.cobrado_por is not null then app.actividad_persona(p_org, v_o.cobrado_por) end,
      'anulado', p_fuente = 3 and exists (select 1 from app.operacion r where r.org_id = p_org and r.revierte_a = v_o.id),
      'motivo', v_o.motivo,
      'fecha_contable', nullif(v_o.fecha, (v_o.created_at at time zone p_tz)::date));
  elsif p_fuente in (2, 4) then
    select * into v_a from app.asiento a where a.org_id = p_org and a.id = p_id;
    v_r := v_a;
    if p_fuente = 2 then
      select * into v_r from app.asiento a where a.org_id = p_org and a.id = v_a.revierte_a;
    end if;
    v_quien := v_a.creado_por;
    v_cuando := v_a.created_at;
    v_res := jsonb_build_object(
      'tipo', case p_fuente when 2 then 'anulacion' else 'asiento' end,
      'que', case p_fuente when 2 then 'asiento' else v_a.tipo::text end,
      'numero', v_r.numero, 'fecha_asiento', v_r.fecha, 'concepto', v_a.glosa,
      'importe', (select sum(l.debe) from app.asiento_linea l where l.org_id = p_org and l.asiento_id = v_a.id), 'moneda', 'BOB',
      'asiento_id', v_a.id,
      'fecha_contable', nullif(v_a.fecha, (v_a.created_at at time zone p_tz)::date));
  else
    select * into v_i from app.impresion i where i.org_id = p_org and i.id = p_id;
    select * into v_o from app.operacion o where o.org_id = p_org and o.id = v_i.operacion_id;
    -- Las impresiones anteriores a la columna «hoja» de una venta de hoja de ruta fueron de la hoja (como lo decide imprimir_recibos).
    v_hoja := coalesce(v_i.hoja, v_o.serie = 'HR' and exists (select 1 from app.kardex_hoja h where h.org_id = p_org and h.operacion_id = v_o.id));
    v_quien := v_i.impreso_por;
    v_cuando := v_i.created_at;
    v_res := jsonb_build_object(
      'tipo', 'impresion',
      'que', case when v_hoja then 'hoja' else 'recibo' end,
      'copia', exists (select 1 from app.impresion y where y.org_id = p_org and y.operacion_id = v_o.id
                         and coalesce(y.hoja, v_o.serie = 'HR' and exists (select 1 from app.kardex_hoja h where h.org_id = p_org and h.operacion_id = v_o.id)) = v_hoja
                         and (y.created_at, y.id) < (v_i.created_at, v_i.id)),
      'recibo', app.comprobante(v_o.serie, v_o.numero, v_o.fecha),
      'persona', coalesce((select p.nombre from app.persona p where p.org_id = p_org and p.id = v_o.persona_id),
                          (select d.beneficiario from app.operacion_detalle d where d.org_id = p_org and d.operacion_id = v_o.id)),
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = p_org and vp.vehiculo_id = v_o.vehiculo_id
                  and vp.vigente_desde <= v_o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= v_o.fecha)
                order by vp.vigente_desde desc limit 1),
      'asiento_id', (select a.id from app.asiento a where a.org_id = p_org and a.operacion_id = v_o.id));
  end if;

  return v_res || jsonb_build_object(
    'clave', p_fuente || ':' || p_id,
    'fecha', (v_cuando at time zone p_tz)::date,
    'hora', to_char(v_cuando at time zone p_tz, 'HH24:MI:SS'),
    'usuario', app.actividad_persona(p_org, v_quien));
end $$;
revoke execute on function app.actividad_fila(uuid, text, jsonb, int, uuid, bigint) from public, anon, authenticated;

-- ================================================================ lo que llama la pantalla
-- {filas [...], hay_mas, siguiente}: de lo más nuevo a lo más viejo. «siguiente» es opaco: se pasa tal cual en p_cursor.
create function public.actividad(p_desde date default null, p_hasta date default null, p_usuario uuid default null, p_tipo text default null,
                                 p_texto text default null, p_cursor text default null, p_limite int default 100) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_tz text;
  v_cat jsonb;
  v_c text[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  if p_limite is null or p_limite not between 1 and 1000 then
    raise exception 'pide entre 1 y 1000 filas por página' using errcode = 'P0001';
  end if;
  if p_cursor is not null then
    -- microsegundos.fuente.id
    v_c := regexp_match(p_cursor, '^([0-9]{1,17})\.(?:([1-5])\.([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})|(6)\.([0-9]{1,18}))$');
    if v_c is null then
      raise exception 'El enlace para ver más antiguos no es válido: vuelve al comienzo.' using errcode = 'P0001';
    end if;
  end if;
  select o.zona_horaria into v_tz from app.org o where o.id = v_org;
  select coalesce(jsonb_object_agg(c.tabla, jsonb_build_object('modulo', c.modulo, 'nombre', c.nombre, 'registro', to_jsonb(c.registro))), '{}'::jsonb)
    into v_cat from app.bitacora_catalogo() c;

  with vista as (
    select c.*, row_number() over (order by c.creado desc, c.fuente, c.id desc, c.n desc) as rn
    from app.actividad_claves(p_desde, p_hasta, p_usuario, p_tipo, p_texto,
           'epoch'::timestamptz + v_c[1]::bigint * interval '1 microsecond', coalesce(v_c[2], v_c[4])::int, coalesce(v_c[3], v_c[5]), p_limite + 1) c)
  select jsonb_build_object(
           'filas', coalesce(jsonb_agg(app.actividad_fila(v_org, v_tz, v_cat, v.fuente, v.id, v.n) order by v.rn) filter (where v.rn <= p_limite), '[]'::jsonb),
           'hay_mas', count(*) > p_limite,
           'siguiente', case when count(*) > p_limite
             then max((extract(epoch from v.creado) * 1000000)::bigint || '.' || v.fuente || '.' || coalesce(v.id::text, v.n::text)) filter (where v.rn = p_limite) end)
    into v_res
  from vista v
  where v.rn <= p_limite + 1;
  return v_res;
end $$;

-- Totales con los mismos filtros. {monedas [{moneda, entro, salio, anulado, traspasado}], tipos {dinero, anulaciones, asientos, impresiones, cambios}, total, otra_fecha}
-- Los importes salen de app.caja_movimiento (la fuente de «Cajas y arqueo»): lo anulado dentro del período no cuenta como entrada ni salida y va en «anulado»;
-- un traspaso entre cajas no es ni entrada ni salida del sindicato.
create function public.actividad_resumen(p_desde date default null, p_hasta date default null, p_usuario uuid default null, p_tipo text default null,
                                         p_texto text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_tz text;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  select o.zona_horaria into v_tz from app.org o where o.id = v_org;

  with c as materialized (select * from app.actividad_claves(p_desde, p_hasta, p_usuario, p_tipo, p_texto, null, null, null, null)),
  ops as materialized (
    select c.fuente, o.id, o.moneda, o.caja_destino_id, o.fecha <> (o.created_at at time zone v_tz)::date as otra,
           c.fuente = 3 and not exists (select 1 from app.operacion r where r.org_id = v_org and r.revierte_a = o.id
                                          and (p_hasta is null or r.fecha <= p_hasta)) as vigente
    from c join app.operacion o on o.org_id = v_org and o.id = c.id
    where c.fuente in (1, 3)),
  monedas as (
    select o.moneda,
           coalesce(sum(m.base) filter (where o.vigente and o.caja_destino_id is null and m.base > 0), 0) as entro,
           coalesce(-sum(m.base) filter (where o.vigente and o.caja_destino_id is null and m.base < 0), 0) as salio,
           coalesce(sum(abs(m.base)) filter (where o.fuente = 1 and o.caja_destino_id is null), 0) as anulado,
           coalesce(-sum(m.base) filter (where o.vigente and o.caja_destino_id is not null and m.base < 0), 0) as traspasado
    from ops o join app.caja_movimiento m on m.org_id = v_org and m.operacion_id = o.id
    group by o.moneda)
  select jsonb_build_object(
           'monedas', (select coalesce(jsonb_agg(to_jsonb(m) order by m.moneda), '[]'::jsonb) from monedas m),
           'tipos', (select jsonb_build_object(
                       'dinero', count(*) filter (where c.fuente = 3), 'anulaciones', count(*) filter (where c.fuente in (1, 2)),
                       'asientos', count(*) filter (where c.fuente = 4), 'impresiones', count(*) filter (where c.fuente = 5),
                       'cambios', count(*) filter (where c.fuente = 6)) from c),
           'total', (select count(*) from c),
           'otra_fecha', (select count(*) from ops o where o.otra))
    into v_res;
  return v_res;
end $$;

-- Opciones de los filtros y lo que se le oculta a quien pregunta.
-- {modulos [texto], personas [{id, correo, rol}], primera (fecha o null), oculto [texto]}
create function public.actividad_opciones() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_rol app.rol;
  v_ocultas text[];
  v_tz text;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  v_rol := app.rol_actual();
  v_ocultas := app.bitacora_ocultas(v_rol);
  select o.zona_horaria into v_tz from app.org o where o.id = v_org;
  return jsonb_build_object(
    'modulos', (select coalesce(jsonb_agg(x.modulo order by x.modulo), '[]'::jsonb) from (
                  select distinct c.modulo from app.bitacora_catalogo() c
                  where not (c.tabla = any (v_ocultas)) and exists (select 1 from app.audit_log a where a.org_id = v_org and a.tabla = c.tabla)) x),
    -- Quien hizo algo que este rol ve. Solo actúan usuarios de la organización, así que se prueba con ellos.
    'personas', (select coalesce(jsonb_agg(jsonb_build_object('id', u.user_id, 'correo', coalesce(e.email::text, 'Usuario eliminado'), 'rol', u.rol) order by e.email), '[]'::jsonb)
                 from (select distinct on (ur.user_id) ur.user_id, ur.rol from app.usuario_rol ur where ur.org_id = v_org
                       order by ur.user_id, ur.activo desc, ur.created_at desc) u
                 left join auth.users e on e.id = u.user_id
                 where exists (select 1 from app.operacion o where o.org_id = v_org and o.creado_por = u.user_id)
                    or exists (select 1 from app.operacion o where o.org_id = v_org and o.cobrado_por = u.user_id)
                    or exists (select 1 from app.asiento a where a.org_id = v_org and a.operacion_id is null and a.creado_por = u.user_id)
                    or exists (select 1 from app.impresion i where i.org_id = v_org and i.impreso_por = u.user_id)
                    or exists (select 1 from app.audit_log a where a.org_id = v_org and a.actor = u.user_id and not (a.tabla = any (v_ocultas)))),
    'primera', (select (min(x.t) at time zone v_tz)::date from (
                  select min(o.created_at) as t from app.operacion o where o.org_id = v_org
                  union all select min(a.created_at) from app.asiento a where a.org_id = v_org and a.operacion_id is null
                  union all (select a.created_at from app.audit_log a where a.org_id = v_org and not (a.tabla = any (v_ocultas)) order by a.created_at limit 1)) x),
    'oculto', to_jsonb(array_remove(array[
                case when 'usuario_rol' = any (v_ocultas) then 'usuarios y roles' end,
                case when 'planilla' = any (v_ocultas) then 'trabajadores y planillas' end,
                case when 'persona' = any (v_ocultas) then 'socios' end,
                case when 'fecha_nacimiento' = any (app.bitacora_campos_ocultos(v_rol)) then 'fechas de nacimiento' end], null)));
end $$;

revoke execute on function
  public.actividad(date, date, uuid, text, text, text, int),
  public.actividad_resumen(date, date, uuid, text, text),
  public.actividad_opciones()
from public, anon;
grant execute on function
  public.actividad(date, date, uuid, text, text, text, int),
  public.actividad_resumen(date, date, uuid, text, text),
  public.actividad_opciones()
to authenticated;
