-- Materiales (CTO, 28-dic): cada artículo dice en qué se cuenta (pieza, par, caja…) y el stock mínimo se puede poner al crearlo.
-- La unidad solo describe: el stock sigue siendo un número entero y ningún cálculo la usa.
alter table app.existencia add column unidad text not null default 'Unidad'
  check (unidad in ('Unidad', 'Pieza', 'Par', 'Juego', 'Docena', 'Paquete', 'Caja', 'Rollo', 'Metro', 'Litro', 'Kilo'));

create function pg_temp.parchar_unidad(p_f regprocedure, p_de text, p_a text) returns void language plpgsql as $$
declare v_def text := pg_get_functiondef(p_f);
begin
  if (length(v_def) - length(replace(v_def, p_de, ''))) <> length(p_de) then raise exception '% cambió: revisar la migración de unidades (%)', p_f, p_de; end if;
  execute replace(v_def, p_de, p_a);
end $$;
select pg_temp.parchar_unidad('public.crear_articulo(jsonb)', '''cuenta_costo''], ''el artículo''', '''cuenta_costo'', ''unidad'', ''minimo''], ''el artículo''');
select pg_temp.parchar_unidad('public.crear_articulo(jsonb)', '  insert into app.existencia (org_id, concepto_id, cuenta_codigo) values (v_org, v_concepto, v_inv);
  return v_cod;', '  insert into app.existencia (org_id, concepto_id, cuenta_codigo) values (v_org, v_concepto, v_inv);
  perform public.guardar_minimo(v_cod, app.num_json(p_datos -> ''minimo'', ''stock mínimo'', 0)::int, app.obl_texto(p_datos -> ''unidad'', ''la unidad'', 20, false));
  return v_cod;');

drop function public.guardar_minimo(text, int);
-- p_minimo null: no avisa. p_unidad null: queda la que tenía.
create function public.guardar_minimo(p_articulo text, p_minimo int, p_unidad text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_minimo not between 1 and 1000000 then
    raise exception 'El mínimo va de 1 a 1.000.000. Déjalo vacío para no avisar.' using errcode = 'P0001';
  end if;
  update app.existencia e set minimo = p_minimo, unidad = coalesce(p_unidad, e.unidad) from app.concepto k
  where e.org_id = v_org and k.org_id = e.org_id and k.id = e.concepto_id and k.codigo = p_articulo;
  if not found then
    raise exception 'Artículo no encontrado.' using errcode = 'P0002';
  end if;
exception when check_violation then
  raise exception 'Elige la unidad de la lista.' using errcode = 'P0001';
end $$;
revoke all on function public.guardar_minimo(text, int, text) from public, anon;
grant execute on function public.guardar_minimo(text, int, text) to authenticated;

drop function public.materiales();
create function public.materiales() returns table (codigo text, nombre text, activo boolean, precio numeric, cantidad int, valor numeric, cuenta text, minimo int, unidad text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
  select k.codigo, k.nombre, k.activo, t.precio, e.cantidad, e.valor, e.cuenta_codigo, e.minimo, e.unidad
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  left join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= app.hoy(v_org)
                     order by x.vigente_desde desc limit 1) t on true
  where e.org_id = v_org
  order by k.nombre;
end $$;
revoke all on function public.materiales() from public, anon;
grant execute on function public.materiales() to authenticated;

-- Quien vende ve en qué se cuenta: el precio es por esa unidad.
drop function public.articulos_en_venta();
create function public.articulos_en_venta() returns table (codigo text, nombre text, precio numeric, cantidad int, unidad text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  return query
  select k.codigo, k.nombre, t.precio, e.cantidad, e.unidad
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  cross join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= app.hoy(v_org)
                      order by x.vigente_desde desc limit 1) t
  where e.org_id = v_org and k.activo and v_rol = any (k.roles_habilitados)
  order by k.nombre;
end $$;
revoke all on function public.articulos_en_venta() from public, anon;
grant execute on function public.articulos_en_venta() to authenticated;
