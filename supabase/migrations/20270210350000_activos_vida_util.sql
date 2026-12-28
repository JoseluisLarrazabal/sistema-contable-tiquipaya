-- Vida útil de las categorías de activos según la tabla del D.S. 24051 que entregó el CTO el 28-dic-2026
-- (docs/fuentes/vidas-utiles-activos-2026-12-28.md). Es un valor inicial: se cambia en Configuración, Activos fijos.
-- Solo llena lo que está vacío y solo en categorías con la cuenta del plan modelo; el fondo sigue pendiente.
-- Sin valor, porque la tabla no las nombra: obras complementarias (1230301, 1230302) y otros activos fijos (1230806). Ahí la vida va en cada ficha.
create function app.activos_vida_inicial() returns int language plpgsql set search_path = '' as $$
declare
  v_n int;
begin
  perform app.fijar_contexto_auditoria('Tabla de vidas útiles del D.S. 24051, 28-dic-2026');
  update app.activo_categoria c set vida_util_anios = v.anios
  from (values
    ('1230201', 40), ('1230202', 40), ('1230203', 40), -- edificaciones
    ('1230801', 10), -- muebles y enseres de oficina
    ('1230802', 4),  -- equipos de computación
    ('1230803', 8),  -- equipos e instalaciones
    ('1230804', 8),  -- maquinaria en general; una herramienta suelta (4 años) lleva su vida en la ficha
    ('1230805', 5)   -- vehículos automotores
  ) v (cuenta, anios)
  where c.cuenta_activo = v.cuenta and c.deprecia and c.vida_util_anios is null;
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function app.activos_vida_inicial() from public, anon, authenticated;

select app.activos_vida_inicial();
