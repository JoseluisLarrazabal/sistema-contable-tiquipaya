-- Historial anterior: lo cobrado y pagado en el sistema viejo (2022-2026), solo de consulta (docs/plan-continuidad.md, decisión 7).
-- No toca libros, cajas, numeración, reportes ni estados financieros: son tablas aparte que nada más lee.
-- La carga la hace un programa con conexión directa; por la API nadie escribe. Sin disparador de inmutabilidad: la carga tiene que poder repetirse.
-- Sin app.auditar a propósito: son ~245.000 filas que entran una vez y no cambian; auditarlas duplicaría la tabla en audit_log.

-- ---------------------------------------------------------------- tablas
-- Una fila por línea de recibo. «base» dice de cuál de las tres bases viejas vino: origen_id se repite entre bases y entre tipos.
create table app.anterior_movimiento (
  org_id uuid not null references app.org (id),
  base smallint not null check (base in (1, 2, 3)),
  tipo text not null check (tipo in ('cobro', 'egreso', 'devolucion_ahorro')),
  origen_id int not null,
  linea smallint not null,
  fecha date not null,
  gestion int,
  serie text,
  numero text,
  anulado boolean not null default false,
  nombre text,
  placa text,
  codigo text,
  concepto text not null,
  detalle text,
  cantidad numeric,
  importe numeric(18, 2) not null check (importe >= 0), -- 0: venta a crédito; el sentido lo da el tipo
  medio text,
  persona_id uuid,
  vehiculo_id uuid,
  primary key (org_id, base, tipo, origen_id, linea),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id)
);
-- Los tres índices son diminutos (muchas filas repiten la clave). Sin índices trigram para el texto: recorrer las 245.000 filas tarda menos de un
-- segundo y costarían ~16 MB del plan.
create index anterior_movimiento_fecha on app.anterior_movimiento (org_id, fecha);
create index anterior_movimiento_vehiculo on app.anterior_movimiento (org_id, vehiculo_id) where vehiculo_id is not null;
create index anterior_movimiento_persona on app.anterior_movimiento (org_id, persona_id) where persona_id is not null;

create table app.anterior_asiento (
  org_id uuid not null references app.org (id),
  base smallint not null check (base in (1, 2, 3)),
  origen_id int not null,
  fecha date not null,
  tipo text,
  numero text,
  glosa text,
  debe numeric(18, 2) not null,
  haber numeric(18, 2) not null,
  lineas jsonb not null check (jsonb_typeof(lineas) = 'array'), -- [{cuenta, nombre, glosa, debe, haber}]
  primary key (org_id, base, origen_id)
);
create index anterior_asiento_fecha on app.anterior_asiento (org_id, fecha);

do $$
declare
  t text;
begin
  foreach t in array array['anterior_movimiento', 'anterior_asiento'] loop
    execute format('alter table app.%I enable row level security', t);
    execute format('revoke all on app.%I from public, anon, authenticated', t);
    execute format('grant select on app.%I to authenticated', t);
    execute format('create policy %I on app.%I for select to authenticated using (org_id = (select app.org_actual())
      and (select app.rol_actual()) = any (array[''ADM'', ''CON'', ''VEN'', ''FIS'']::app.rol[]))', t || '_select', t);
  end loop;
end $$;

-- ---------------------------------------------------------------- búsqueda
-- Cada palabra del texto, en minúsculas y sin tildes, como patrón de LIKE. «translate» con solo las letras del castellano y no unaccent: se aplica a
-- 245.000 filas y cada letra de la lista se paga. La misma lista está abajo, del lado de las filas.
create function app.anterior_patrones(p_texto text) returns text[]
language sql immutable parallel safe set search_path = ''
as $$
  select array_agg('%' || replace(replace(replace(p, '\', '\\'), '%', '\%'), '_', '\_') || '%')
  from regexp_split_to_table(translate(lower(btrim(p_texto)), 'áéíóúüñ', 'aeiouun'), '\s+') p
$$;

-- El único sitio con las condiciones de los movimientos: lo usan la lista y el resumen. Con cuerpo SQL estándar y sin «set search_path» para que
-- el planificador la abra dentro de quien la llama (los nombres quedan resueltos al crearla).
create function app.anterior_filtrado(p_org uuid, p_desde date, p_hasta date, p_tipo text, p_concepto text, p_texto text, p_vehiculo uuid, p_persona uuid)
returns setof app.anterior_movimiento
language sql stable parallel safe
begin atomic
  select * from app.anterior_movimiento m
  where m.org_id = p_org
    and (p_desde is null or m.fecha >= p_desde) and (p_hasta is null or m.fecha <= p_hasta)
    and (p_tipo is null or m.tipo = p_tipo) and (p_concepto is null or m.concepto = p_concepto)
    and (p_vehiculo is null or m.vehiculo_id = p_vehiculo) and (p_persona is null or m.persona_id = p_persona)
    -- Según lo escrito se mira el nombre (si tiene letras), la placa (si tiene algún número) o el recibo (si son solo números): mirar siempre
    -- las tres cosas en 245.000 filas tarda el doble.
    and (p_texto is null
      or (p_texto !~ '^[0-9 .-]+$' and translate(lower(m.nombre), 'áéíóúüñ', 'aeiouun') like all (app.anterior_patrones(p_texto)))
      -- La placa, desde 3 caracteres: con «12» saldrían medio millar de placas al buscar un recibo.
      or (p_texto ~ '[0-9]' and length(regexp_replace(p_texto, '[^A-Za-z0-9]', '', 'g')) >= 3
          and upper(translate(m.placa, ' -.', '') collate "C") like '%' || upper(regexp_replace(p_texto, '[^A-Za-z0-9]', '', 'g')) || '%')
      or (p_texto ~ '^[0-9]+$' and ltrim(m.numero, '0') = ltrim(p_texto, '0'))
      -- El recibo como lo muestran las pantallas: «HR-4521» o «HR 4521».
      or (p_texto ~ '^[A-Za-z]{1,3}[ -]*[0-9]+$' and m.serie = upper(substring(p_texto, '^[A-Za-z]+')) and ltrim(m.numero, '0') = ltrim(substring(p_texto, '[0-9]+$'), '0')));
end;

create function app.anterior_validar(p_desde date, p_hasta date, p_texto text) returns void
language plpgsql stable set search_path = ''
as $$
begin
  if not isfinite(coalesce(p_desde, 'epoch')) or not isfinite(coalesce(p_hasta, 'epoch')) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  if p_desde > p_hasta then
    raise exception 'la fecha inicial % es posterior a la final %', to_char(p_desde, 'DD/MM/YYYY'), to_char(p_hasta, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if length(p_texto) > 80 then
    raise exception 'para buscar escribe hasta 80 letras o números' using errcode = 'P0001';
  end if;
end $$;

revoke execute on function app.anterior_patrones(text), app.anterior_filtrado(uuid, date, date, text, text, text, uuid, uuid),
  app.anterior_validar(date, date, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- lo que llama la pantalla
-- {conceptos [...], primera, ultima}: las opciones del filtro y si ya se cargó algo (primera es null si no).
create function public.anterior_opciones() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  return jsonb_build_object(
    'conceptos', (select coalesce(jsonb_agg(c.concepto order by c.concepto), '[]'::jsonb)
                  from (select m.concepto from app.anterior_movimiento m where m.org_id = v_org group by m.concepto) c),
    'primera', least((select min(m.fecha) from app.anterior_movimiento m where m.org_id = v_org),
                     (select min(a.fecha) from app.anterior_asiento a where a.org_id = v_org)),
    'ultima', greatest((select max(m.fecha) from app.anterior_movimiento m where m.org_id = v_org),
                       (select max(a.fecha) from app.anterior_asiento a where a.org_id = v_org)));
end $$;

-- {filas [...], total, anulados, ingresos, egresos, devoluciones}: de lo más nuevo a lo más viejo. «total» cuenta las filas de la lista;
-- los importes nunca suman lo anulado. La devolución de ahorro va aparte: el sistema viejo no la anotaba en su caja.
create function public.anterior_consultar(p_desde date default null, p_hasta date default null, p_tipo text default null, p_concepto text default null,
    p_texto text default null, p_anulados boolean default false, p_vehiculo uuid default null, p_persona uuid default null,
    p_pagina int default 1, p_limite int default 100) returns jsonb
language plpgsql stable security definer set search_path = '' set plan_cache_mode = force_custom_plan -- cada combinación de filtros pide su plan
as $$
declare
  v_org uuid;
  v_texto text := nullif(btrim(coalesce(p_texto, '')), '');
  v_anulados boolean := coalesce(p_anulados, false);
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  perform app.anterior_validar(p_desde, p_hasta, v_texto);
  if p_tipo not in ('cobro', 'egreso', 'devolucion_ahorro') then
    raise exception 'tipo de movimiento desconocido' using errcode = 'P0001';
  end if;
  if p_limite is null or p_limite not between 1 and 5000 or p_pagina is null or p_pagina not between 1 and 1000000 then
    raise exception 'pide una página de 1 a 5000 filas' using errcode = 'P0001';
  end if;

  select jsonb_build_object(
           'total', count(*) filter (where v_anulados or not m.anulado),
           'anulados', count(*) filter (where m.anulado),
           'ingresos', coalesce(sum(m.importe) filter (where m.tipo = 'cobro' and not m.anulado), 0),
           'egresos', coalesce(sum(m.importe) filter (where m.tipo = 'egreso' and not m.anulado), 0),
           'devoluciones', coalesce(sum(m.importe) filter (where m.tipo = 'devolucion_ahorro' and not m.anulado), 0))
    into v_res
  from app.anterior_filtrado(v_org, p_desde, p_hasta, p_tipo, p_concepto, v_texto, p_vehiculo, p_persona) m;

  return v_res || jsonb_build_object('filas', (
    select coalesce(jsonb_agg(to_jsonb(x) - 'org_id' order by x.fecha desc, x.base, x.tipo, x.origen_id desc, x.linea), '[]'::jsonb)
    from (select m.* from app.anterior_filtrado(v_org, p_desde, p_hasta, p_tipo, p_concepto, v_texto, p_vehiculo, p_persona) m
          where v_anulados or not m.anulado
          order by m.fecha desc, m.base, m.tipo, m.origen_id desc, m.linea
          limit p_limite offset (p_pagina - 1)::bigint * p_limite) x));
end $$;

-- [{anio, tipo, concepto, lineas, importe}] con los mismos filtros, sin lo anulado. El año es el de la fecha en que se cobró o pagó.
create function public.anterior_resumen(p_desde date default null, p_hasta date default null, p_tipo text default null, p_concepto text default null,
    p_texto text default null, p_vehiculo uuid default null, p_persona uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' set plan_cache_mode = force_custom_plan
as $$
declare
  v_org uuid;
  v_texto text := nullif(btrim(coalesce(p_texto, '')), '');
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  perform app.anterior_validar(p_desde, p_hasta, v_texto);
  return (
    select coalesce(jsonb_agg(to_jsonb(r) order by r.anio desc, r.tipo, r.concepto), '[]'::jsonb)
    from (select extract(year from m.fecha)::int as anio, m.tipo, m.concepto, count(*) as lineas, sum(m.importe) as importe
          from app.anterior_filtrado(v_org, p_desde, p_hasta, p_tipo, p_concepto, v_texto, p_vehiculo, p_persona) m
          where not m.anulado
          group by 1, 2, 3) r);
end $$;

-- {filas [{base, origen_id, fecha, tipo, numero, glosa, debe, haber, lineas}], total, debe, haber}. El texto busca en el número, la glosa y las líneas.
create function public.anterior_asientos(p_desde date default null, p_hasta date default null, p_texto text default null,
    p_pagina int default 1, p_limite int default 50) returns jsonb
language plpgsql stable security definer set search_path = '' set plan_cache_mode = force_custom_plan
as $$
declare
  v_org uuid;
  v_texto text := nullif(btrim(coalesce(p_texto, '')), '');
  v_pat text[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_org := app.org_actual();
  perform app.anterior_validar(p_desde, p_hasta, v_texto);
  if p_limite is null or p_limite not between 1 and 5000 or p_pagina is null or p_pagina not between 1 and 1000000 then
    raise exception 'pide una página de 1 a 5000 filas' using errcode = 'P0001';
  end if;
  v_pat := app.anterior_patrones(v_texto);

  -- Primero solo las claves (livianas): las líneas se leen para la página que se devuelve.
  with f as materialized (
    select a.base, a.origen_id, a.fecha, a.debe, a.haber
    from app.anterior_asiento a
    where a.org_id = v_org and (p_desde is null or a.fecha >= p_desde) and (p_hasta is null or a.fecha <= p_hasta)
      and (v_texto is null or ltrim(a.numero, '0') = ltrim(v_texto, '0')
        or translate(lower(concat_ws(' ', a.glosa, a.lineas::text)), 'áéíóúüñ', 'aeiouun') like all (v_pat)))
  select jsonb_build_object(
    'total', (select count(*) from f),
    'debe', (select coalesce(sum(f.debe), 0) from f),
    'haber', (select coalesce(sum(f.haber), 0) from f),
    'filas', (select coalesce(jsonb_agg(to_jsonb(a) - 'org_id' order by p.fecha desc, p.base, p.origen_id desc), '[]'::jsonb)
              from (select * from f order by f.fecha desc, f.base, f.origen_id desc limit p_limite offset (p_pagina - 1)::bigint * p_limite) p
              join app.anterior_asiento a on a.org_id = v_org and a.base = p.base and a.origen_id = p.origen_id))
    into v_res;
  return v_res;
end $$;

revoke all on function public.anterior_opciones(), public.anterior_consultar(date, date, text, text, text, boolean, uuid, uuid, int, int),
  public.anterior_resumen(date, date, text, text, text, uuid, uuid), public.anterior_asientos(date, date, text, int, int) from public, anon;
grant execute on function public.anterior_opciones(), public.anterior_consultar(date, date, text, text, text, boolean, uuid, uuid, int, int),
  public.anterior_resumen(date, date, text, text, text, uuid, uuid), public.anterior_asientos(date, date, text, int, int) to authenticated;
