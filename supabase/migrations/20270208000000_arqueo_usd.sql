-- Arqueo de ING en Bs: además de los billetes en Bs se cuentan billetes en dólares (100, 50, 20, 10, 5, 1 USD) en una segunda tabla, guardados en el mismo conteo.
alter table app.arqueo_conteo
  add column if not exists detalle_usd jsonb not null default '[]'::jsonb,
  add column if not exists contado_usd numeric(18,2) not null default 0;

-- Eliminar la sobrecarga antigua (4 parámetros) para evitar ambigüedad en PostgREST.
drop function if exists public.registrar_conteo(text, uuid, jsonb, text);

-- Recrear registrar_conteo con p_cortes_usd (denominaciones USD fijas). Se mantiene la firma anterior por compatibilidad (param al final con default).
create or replace function public.registrar_conteo(p_clave text, p_caja uuid, p_cortes jsonb, p_motivo text default null, p_cortes_usd jsonb default '{}'::jsonb)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_ultima bigint;
  v_org uuid := app.org_actual();
  v_k app.caja;
  v_validos numeric[];
  v_validos_usd numeric[] := array[100,50,20,10,5,1]::numeric[];
  v_corte numeric;
  v_cant numeric;
  v_ent record;
  v_det jsonb := '[]'::jsonb;
  v_det_usd jsonb := '[]'::jsonb;
  v_vistos numeric[] := array[]::numeric[];
  v_vistos_usd numeric[] := array[]::numeric[];
  v_contado numeric := 0;
  v_contado_usd numeric := 0;
  v_huella text;
  v_prev app.arqueo_conteo;
  v_pre app.precierre;
  v_hoy date;
  v_motivo text := nullif(btrim(p_motivo), '');
  v_esperado numeric;
  v_inicial numeric;
  v_desde bigint;
  v_desde_fecha date;
  v_hasta bigint;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'SEC');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if p_caja is null then
    raise exception 'Elige la caja.' using errcode = 'P0001';
  end if;
  if p_cortes is null or jsonb_typeof(p_cortes) <> 'object' then
    raise exception 'Los cortes deben ser un objeto: {"200": 3, "0.5": 2}.' using errcode = 'P0001';
  end if;
  if p_cortes_usd is null or jsonb_typeof(p_cortes_usd) <> 'object' then
    p_cortes_usd := '{}'::jsonb;
  end if;
  if length(v_motivo) > 300 or v_motivo ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'El motivo admite hasta 300 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;
  select * into v_k from app.caja k where k.org_id = v_org and k.id = p_caja;
  if not found then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  v_validos := app.cortes_arqueo(v_k.moneda);
  for v_ent in select e.key, e.value from jsonb_each(p_cortes) e loop
    if v_ent.key !~ '^[0-9]{1,4}(\.[0-9]{1,2})?$' then
      raise exception 'El corte «%» no es un número.', v_ent.key using errcode = 'P0001';
    end if;
    v_corte := trim_scale(v_ent.key::numeric);
    if not (v_corte = any (v_validos)) then
      raise exception 'En % no existe el corte de %.', v_k.moneda, v_corte using errcode = 'P0001';
    end if;
    if v_corte = any (v_vistos) then
      raise exception 'El corte de % está repetido.', v_corte using errcode = 'P0001';
    end if;
    v_vistos := v_vistos || v_corte;
    if jsonb_typeof(v_ent.value) <> 'number' then
      raise exception 'La cantidad del corte de % debe ser un número.', v_corte using errcode = 'P0001';
    end if;
    v_cant := (v_ent.value #>> '{}')::numeric;
    if v_cant <> trunc(v_cant) or v_cant not between 0 and 1000000 then
      raise exception 'La cantidad del corte de % debe ser un entero de 0 a 1.000.000.', v_corte using errcode = 'P0001';
    end if;
    v_contado := v_contado + v_corte * v_cant;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('corte', x.corte, 'cantidad', x.cantidad) order by x.corte desc), '[]'::jsonb) into v_det
  from (select trim_scale(e.key::numeric) as corte, (e.value #>> '{}')::int as cantidad from jsonb_each(p_cortes) e where (e.value #>> '{}')::numeric > 0) x;
  if v_contado > 9999999999999999.99 then
    raise exception 'El total contado es demasiado grande.' using errcode = 'P0001';
  end if;

  -- Procesar billetes USD (solo si se enviaron).
  for v_ent in select e.key, e.value from jsonb_each(p_cortes_usd) e loop
    if v_ent.key !~ '^[0-9]{1,4}(\.[0-9]{1,2})?$' then
      raise exception 'El corte USD «%» no es un número.', v_ent.key using errcode = 'P0001';
    end if;
    v_corte := trim_scale(v_ent.key::numeric);
    if not (v_corte = any (v_validos_usd)) then
      raise exception 'En USD no existe el corte de %.', v_corte using errcode = 'P0001';
    end if;
    if v_corte = any (v_vistos_usd) then
      raise exception 'El corte USD de % está repetido.', v_corte using errcode = 'P0001';
    end if;
    v_vistos_usd := v_vistos_usd || v_corte;
    if jsonb_typeof(v_ent.value) <> 'number' then
      raise exception 'La cantidad del corte USD de % debe ser un número.', v_corte using errcode = 'P0001';
    end if;
    v_cant := (v_ent.value #>> '{}')::numeric;
    if v_cant <> trunc(v_cant) or v_cant not between 0 and 1000000 then
      raise exception 'La cantidad del corte USD de % debe ser un entero de 0 a 1.000.000.', v_corte using errcode = 'P0001';
    end if;
    v_contado_usd := v_contado_usd + v_corte * v_cant;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('corte', x.corte, 'cantidad', x.cantidad) order by x.corte desc), '[]'::jsonb) into v_det_usd
  from (select trim_scale(e.key::numeric) as corte, (e.value #>> '{}')::int as cantidad from jsonb_each(p_cortes_usd) e where (e.value #>> '{}')::numeric > 0) x;
  if v_contado_usd > 9999999999999999.99 then
    raise exception 'El total contado en USD es demasiado grande.' using errcode = 'P0001';
  end if;

  v_huella := md5(p_caja::text || v_det::text || v_det_usd::text);

  -- 0) Clave: una repetición espera al primer envío y ve su conteo.
  perform pg_advisory_xact_lock(hashtextextended('arqueo_clave:' || v_org::text || ':' || p_clave, 0));
  select * into v_prev from app.arqueo_conteo c where c.org_id = v_org and c.clave = p_clave;
  if found then
    if v_prev.creado_por is distinct from auth.uid() or v_prev.huella <> v_huella then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return app.arqueo_conteo_json(v_org, v_prev.id);
  end if;

  -- 1) cierre y plan (compartidos) 2) periodo 3) la caja: desde aquí nadie registra en ella hasta el COMMIT.
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform 1 from app.periodo p where p.org_id = v_org and v_hoy between p.fecha_inicio and p.fecha_fin for share;
  perform pg_advisory_xact_lock_shared(hashtextextended('caja_usuario:' || v_org::text, 0));
  perform app.exigir_contar(v_org, p_caja);
  perform 1 from app.caja k where k.org_id = v_org and k.id = p_caja for update;
  v_pre := app.precierre_vigente(v_org);
  if v_motivo is null and app.conteo_pide_motivo(v_org, p_caja) then
    raise exception 'Esta caja ya se contó: escribe el motivo del nuevo conteo.' using errcode = 'P0001', hint = 'motivo';
  end if;
  if length(v_motivo) < 3 then
    raise exception 'Escribe el motivo del nuevo conteo (al menos 3 letras).' using errcode = 'P0001';
  end if;
  -- En precierre se compara con lo que hay HASTA ese día (puntos 5 y 26). Sin precierre, el pase de mañana todavía no salió de la caja.
  select coalesce(sum(m.delta), 0) into v_esperado from app.caja_movimiento m where m.org_id = v_org and m.caja_id = p_caja
    and m.fecha <= coalesce(v_pre.fecha, v_hoy);
  select coalesce(max(o.seq) filter (where o.fecha <= coalesce(v_pre.fecha, v_hoy)), 0), coalesce(max(o.seq), 0) into v_hasta, v_ultima
  from app.operacion o where o.org_id = v_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja);
  -- La ventana empieza donde terminó el último arqueo cerrado: un recuento no la acorta.
  -- Solo se cierra el último conteo, así que los cerrados van en orden de n.
  select c.hasta_seq, coalesce(p.fecha, c.fecha) into v_desde, v_desde_fecha from app.arqueo a
  join app.arqueo_conteo c on c.org_id = a.org_id and c.id = a.conteo_id
  left join app.precierre p on p.org_id = c.org_id and p.id = c.precierre_id
  where a.org_id = v_org and a.caja_id = p_caja order by c.n desc limit 1;
  v_desde := coalesce(v_desde, 0);
  select coalesce(sum(m.delta), 0) into v_inicial from app.caja_movimiento m
  join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
  where m.org_id = v_org and m.caja_id = p_caja and o.seq <= v_desde and m.fecha <= least(v_desde_fecha, coalesce(v_pre.fecha, v_hoy));

  insert into app.arqueo_conteo (org_id, caja_id, moneda, clave, huella, detalle, contado, esperado, diferencia, saldo_inicial,
                                 desde_seq, hasta_seq, fecha, precierre_id, motivo, corte, desde_fecha, detalle_usd, contado_usd)
  values (v_org, p_caja, v_k.moneda, p_clave, v_huella, v_det, v_contado, v_esperado, v_contado - v_esperado, v_inicial,
          v_desde, greatest(v_desde, v_hasta), v_hoy, v_pre.id, v_motivo, v_ultima, v_desde_fecha, v_det_usd, v_contado_usd)
  returning id into v_id;
  return app.arqueo_conteo_json(v_org, v_id);
end $function$;

revoke execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb) from public, anon;
grant execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb) to authenticated;

-- Actualizar arqueo_conteo_json para incluir cortes_usd y contado_usd
create or replace function app.arqueo_conteo_json(p_org uuid, p_id uuid)
returns jsonb
language sql
stable security definer
set search_path to ''
as $function$
  select jsonb_build_object(
    'conteo_id', c.id, 'caja_id', k.id, 'caja_codigo', k.codigo, 'caja_nombre', k.nombre, 'moneda', c.moneda,
    'org_nombre', g.nombre, 'fecha', c.fecha, 'hora', to_char(c.created_at at time zone g.zona_horaria, 'HH24:MI'),
    'del_delegado', exists (select 1 from app.caja_usuario a join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id
        where a.org_id = c.org_id and a.caja_id = c.caja_id and r.activo and r.rol = 'VEN'),
    'usuario', (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = c.creado_por),
    'cortes', c.detalle, 'cortes_usd', c.detalle_usd, 'contado', c.contado, 'contado_usd', c.contado_usd, 'esperado', c.esperado, 'diferencia', c.diferencia, 'saldo_inicial', c.saldo_inicial,
    'responsable_nombre', app.nombre_de(c.org_id, c.creado_por),
    'supervisor_nombre', case
      when exists (select 1 from app.caja_usuario x join app.usuario_rol r on r.org_id = x.org_id and r.user_id = x.user_id
                   where x.org_id = c.org_id and x.caja_id = c.caja_id and r.activo and r.rol = 'VEN')
        then (select case when count(*) = 1 then min(r.nombre) end from app.caja_usuario x join app.usuario_rol r on r.org_id = x.org_id and r.user_id = x.user_id
              where x.org_id = c.org_id and x.caja_id = c.caja_id and r.activo and r.rol = 'VEN')
      when a.id is not null then a.supervisor_nombre
      else (select x.delegado_supervisor from app.cierre_config x where x.org_id = c.org_id) end,
    'usuarios', app.arqueo_usuarios(c.org_id, c.id),
    'dia', (select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id),
    'motivo', c.motivo,
    'anulaciones', app.arqueo_anulaciones(c.org_id, c.id),
    'ajuste', (select jsonb_build_object('motivo', j.motivo, 'respaldo', j.respaldo,
        'preparado_por', (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = j.preparado_por),
        'autorizado_por', (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = h.autorizado_por),
        'recibo', (select app.recibo_texto(o.serie, o.numero) from app.operacion o where o.org_id = h.org_id and o.id = h.operacion_id),
        'anulado', exists (select 1 from app.operacion r where r.org_id = h.org_id and r.revierte_a = h.operacion_id))
      from app.arqueo_ajuste j left join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id
      where j.org_id = c.org_id and j.conteo_id = c.id),
    'estado', case when a.id is not null then 'cerrado'
                   when exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n) then 'recontado'
                   else 'pendiente' end,
    'cierre', case when a.id is not null then jsonb_build_object('justificacion', a.justificacion, 'cerrado_por',
        (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = a.cerrado_por),
        'fecha', (a.created_at at time zone g.zona_horaria)::date, 'hora', to_char(a.created_at at time zone g.zona_horaria, 'HH24:MI')) end)
  from app.arqueo_conteo c
  join app.caja k on k.org_id = c.org_id and k.id = c.caja_id
  join app.org g on g.id = c.org_id
  left join app.arqueo a on a.org_id = c.org_id and a.conteo_id = c.id
  where c.org_id = p_org and c.id = p_id
$function$;
revoke execute on function app.arqueo_conteo_json(uuid, uuid) from public, anon, authenticated;
