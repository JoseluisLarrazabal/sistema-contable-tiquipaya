-- CEO, 31-dic: lo que agrupa a los vehículos se llama «Categoría» (la «Línea 120» es una categoría). Cambian solo los textos que se ven;
-- tablas, columnas, funciones y códigos quedan igual.
do $do$
declare
  r record;
  v text;
begin
  for r in select * from (values
    ('app.mensaje_restriccion', 'ya existe una línea con ese código', 'ya existe una categoría con ese código'),
    ('public.guardar_linea', 'código y nombre de la línea son obligatorios', 'código y nombre de la categoría son obligatorios'),
    ('public.estado_configuracion', '''Líneas''', '''Categorías'''),
    ('public.estado_configuracion', ' línea(s).', ' categoría(s).'),
    ('public.estado_configuracion', 'No hay líneas registradas.', 'No hay categorías registradas.'),
    ('app.bitacora_campo', '''Línea''', '''Categoría'''),
    ('public.semanas_sin_comprar', 'línea no encontrada', 'categoría no encontrada'),
    ('public.elegibilidad_canaston', 'línea no encontrada', 'categoría no encontrada')
  ) as t(fn, antes, despues) loop
    select pg_get_functiondef(p.oid) into strict v from pg_proc p where p.oid = r.fn::regproc;
    if position(r.antes in v) = 0 then
      raise exception 'la función % cambió: revisar el texto «%»', r.fn, r.antes;
    end if;
    execute replace(v, r.antes, r.despues);
  end loop;
end $do$;

comment on table app.linea is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Categoría de transporte","registro":["codigo","nombre"]}';
