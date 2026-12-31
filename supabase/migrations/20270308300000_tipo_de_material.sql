-- CEO, 31-dic: cada artículo lleva su tipo de material (letrero grande, panter pequeño, libreta…) para ver e imprimir el stock de uno solo.
-- Es texto: un tipo nuevo se agrega escribiéndolo. Las funciones que la web publicada usa conservan sus parámetros y ganan una columna.
alter table app.existencia add column tipo text check (length(tipo) between 1 and 40 and tipo = btrim(tipo));

-- Los artículos que ya existen, por su nombre; lo que no calza queda sin tipo y se elige en su ficha.
create function app.tipo_de_material_por_nombre(p_nombre text) returns text language sql immutable set search_path = '' as $$
  select case
    when x.n like 'letrero grande%' then 'Letrero grande'
    when x.n like 'letrero pequeno%' then 'Letrero pequeño'
    when x.n like 'letrero%' then 'Otros letreros'
    when x.n like 'panter grande%' then 'Panter grande'
    when x.n like 'panter pequeno%' then 'Panter pequeño'
    when x.n like 'libreta%' then 'Libreta'
    when x.n like 'logo%' then 'Logo'
  end
  from (select translate(lower(btrim(p_nombre)), 'áéíóúÁÉÍÓÚñÑ', 'aeiouaeiounn') as n) x
$$;
revoke all on function app.tipo_de_material_por_nombre(text) from public, anon, authenticated;
update app.existencia e set tipo = app.tipo_de_material_por_nombre(k.nombre)
from app.concepto k
where k.org_id = e.org_id and k.id = e.concepto_id and app.tipo_de_material_por_nombre(k.nombre) is not null;

drop function public.guardar_minimo(text, integer, text);
create function public.guardar_minimo(p_articulo text, p_minimo integer, p_unidad text default null, p_tipo text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_tipo text := nullif(btrim(regexp_replace(p_tipo, '\s+', ' ', 'g')), '');
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_minimo not between 1 and 1000000 then
    raise exception 'El mínimo va de 1 a 1.000.000. Déjalo vacío para no avisar.' using errcode = 'P0001';
  end if;
  if length(v_tipo) > 40 then
    raise exception 'El tipo de material admite hasta 40 caracteres.' using errcode = 'P0001';
  end if;
  -- Escrito con otras mayúsculas sigue siendo el mismo tipo: se guarda como ya está.
  v_tipo := coalesce((select e.tipo from app.existencia e where e.org_id = v_org and lower(e.tipo) = lower(v_tipo) limit 1), v_tipo);
  -- Sin «p_tipo» no se toca; vacío lo quita.
  update app.existencia e set minimo = p_minimo, unidad = coalesce(p_unidad, e.unidad), tipo = case when p_tipo is null then e.tipo else v_tipo end
  from app.concepto k
  where e.org_id = v_org and k.org_id = e.org_id and k.id = e.concepto_id and k.codigo = p_articulo;
  if not found then
    raise exception 'Artículo no encontrado.' using errcode = 'P0002';
  end if;
exception when check_violation then
  raise exception 'Elige la unidad de la lista.' using errcode = 'P0001';
end $$;

do $do$
declare
  v text := pg_get_functiondef('public.crear_articulo(jsonb)'::regprocedure);
  r record;
begin
  for r in select * from (values
    ('''unidad'', ''minimo''], ''el artículo'')', '''unidad'', ''minimo'', ''tipo''], ''el artículo'')'),
    ('app.obl_texto(p_datos -> ''unidad'', ''la unidad'', 20, false));', 'app.obl_texto(p_datos -> ''unidad'', ''la unidad'', 20, false),
    app.obl_texto(p_datos -> ''tipo'', ''el tipo de material'', 40, false));')
  ) as t(antes, despues) loop
    if position(r.antes in v) = 0 then
      raise exception 'crear_articulo cambió: revisar «%»', r.antes;
    end if;
    v := replace(v, r.antes, r.despues);
  end loop;
  execute v;
end $do$;

drop function public.materiales();
create function public.materiales()
returns table(codigo text, nombre text, activo boolean, precio numeric, cantidad integer, valor numeric, cuenta text, minimo integer, unidad text, tipo text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
  select k.codigo, k.nombre, k.activo, t.precio, e.cantidad, e.valor, e.cuenta_codigo, e.minimo, e.unidad, e.tipo
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  left join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= app.hoy(v_org)
                     order by x.vigente_desde desc limit 1) t on true
  where e.org_id = v_org
  order by k.nombre;
end $$;

drop function public.articulos_en_venta();
create function public.articulos_en_venta()
returns table(codigo text, nombre text, precio numeric, cantidad integer, unidad text, tipo text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  return query
  select k.codigo, k.nombre, t.precio, e.cantidad, e.unidad, e.tipo
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  cross join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= app.hoy(v_org)
                      order by x.vigente_desde desc limit 1) t
  where e.org_id = v_org and k.activo and v_rol = any (k.roles_habilitados)
  order by k.nombre;
end $$;

revoke all on function public.guardar_minimo(text, integer, text, text) from public, anon;
revoke all on function public.materiales() from public, anon;
revoke all on function public.articulos_en_venta() from public, anon;
grant execute on function public.guardar_minimo(text, integer, text, text) to authenticated;
grant execute on function public.materiales() to authenticated;
grant execute on function public.articulos_en_venta() to authenticated;
