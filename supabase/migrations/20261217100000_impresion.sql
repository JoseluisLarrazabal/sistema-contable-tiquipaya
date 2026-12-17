-- AUX-06 / COM-01: impresión y reimpresión de recibos HR y AH. Solo base de datos: devuelve los datos de cada recibo y deja el rastro.
-- Sin auditoría (app.auditar_tabla): la tabla es un registro inmutable que ya guarda autor y fecha (excepción en 30_bitacora).
create table app.impresion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  operacion_id uuid not null,
  impreso_por uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
create index impresion_operacion on app.impresion (org_id, operacion_id);
alter table app.impresion enable row level security; -- sin políticas ni grants: solo las RPC definer escriben y leen

create function app.impresion_inmutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  raise exception 'el registro de impresiones es append-only' using errcode = '42501';
end $$;
revoke execute on function app.impresion_inmutable() from public, anon, authenticated;
create trigger impresion_inmutable before update or delete on app.impresion for each row execute function app.impresion_inmutable();
create trigger impresion_truncar before truncate on app.impresion for each statement execute function app.impresion_inmutable();
alter table app.impresion enable always trigger impresion_inmutable;
alter table app.impresion enable always trigger impresion_truncar;

-- Datos para imprimir 1 a 60 recibos (un cobro: hasta 54 semanas + ahorro) de la org (HR y AH). Cada llamada deja una fila por recibo; «copia» es true si ya se había impreso
-- antes de esta llamada. AUX imprime y reimprime cualquier recibo de la org (DEC-03). Cualquier id ajeno o inexistente: un solo error.
create function public.imprimir_recibos(p_operaciones uuid[]) returns jsonb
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
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and (o.serie not in ('HR', 'AH') or o.revierte_a is not null)) then
    raise exception 'este recibo aún no tiene formato' using errcode = 'P0001';
  end if;
  -- El monto en letras del recibo AH solo cubre 0,10 a 999.999,99: fuera de eso no se imprime ni se registra.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie = 'AH' and (o.total < 0.10 or o.total > 999999.99)) then
    raise exception 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)' using errcode = 'P0001';
  end if;
  -- El formato imprime una sola línea por recibo: los de cobro tienen exactamente una; si no, no se imprime a medias.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (select count(*) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id) <> 1) then
    raise exception 'este recibo no tiene el formato de una sola línea' using errcode = 'P0001';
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
      'semana', coalesce(h.semana, l.semana, extract(week from o.fecha)::int), 'gestion', coalesce(h.gestion, l.gestion, extract(isoyear from o.fecha)::int),
      'concepto_codigo', k.codigo, 'concepto_nombre', k.nombre,
      'cantidad', l.cantidad, 'precio', coalesce(l.precio, l.importe), 'importe', l.importe, 'total', o.total) as j
    from unnest(p_operaciones) with ordinality p (id, ord)
    join app.operacion o on o.org_id = v_org and o.id = p.id
    join app.org g on g.id = o.org_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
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

-- Ids de operación del cobro (grupo) para reimprimir: hojas por número y el ahorro al final, sin las anulaciones.
create function public.recibos_de_grupo(p_grupo uuid) returns uuid[]
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  select array_agg(o.id order by o.serie <> 'HR', o.numero) into v_ids
  from app.operacion o where o.org_id = v_org and o.grupo_id = p_grupo and o.revierte_a is null and o.serie in ('HR', 'AH');
  if v_ids is null then
    raise exception 'cobro no encontrado' using errcode = 'P0002';
  end if;
  return v_ids;
end $$;

revoke execute on function public.imprimir_recibos(uuid[]), public.recibos_de_grupo(uuid) from public, anon;
grant execute on function public.imprimir_recibos(uuid[]), public.recibos_de_grupo(uuid) to authenticated;
