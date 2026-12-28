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

-- Amortización: es el mismo cálculo, con sus cuentas encendidas y una categoría por cuenta. La tabla no trae su vida útil: la da la contadora.
-- De paso, las cuentas de la venta, la baja y el deterioro que siguen sin elegir (docs/plan-activos.md). Se puede repetir y no pisa nada.
create function app.activos_intangibles() returns void language plpgsql set search_path = '' as $$
declare
  v_org uuid;
  v_plan uuid;
  v_id uuid;
begin
  perform app.fijar_contexto_auditoria('Amortización de intangibles activada, 28-dic-2026');
  for v_org in select o.id from app.org o loop
    v_plan := coalesce(
      (select p.id from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= app.hoy(v_org) order by p.vigente_desde desc limit 1),
      (select p.id from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde > app.hoy(v_org) order by p.vigente_desde limit 1));
    -- Solo el plan modelo: las cinco cuentas con su significado.
    continue when (select count(*) from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.imputable and (c.codigo, c.clase::text, c.naturaleza::text) in (
      ('1250101', 'activo', 'deudora'), ('1250102', 'activo', 'deudora'), ('1250201', 'activo', 'acreedora'), ('1250202', 'activo', 'acreedora'), ('6210107', 'gasto', 'deudora'))) <> 5;
    -- Primero el grupo de arriba.
    for v_id in
      select c.id from app.cuenta c
      where c.org_id = v_org and c.plan_id = v_plan and not c.activa
        and exists (select 1 from unnest(array['1250101', '1250102', '1250201', '1250202', '1250203', '6210107']) e where starts_with(e, c.codigo))
      order by length(c.codigo)
    loop
      update app.cuenta set activa = true where id = v_id;
    end loop;
    insert into app.activo_categoria (org_id, codigo, nombre, deprecia, cuenta_activo, cuenta_gasto, cuenta_acumulada)
    select v_org, v.activo, c.nombre, true, v.activo, '6210107', v.acumulada
    from (values ('1250101', '1250201'), ('1250102', '1250202')) v (activo, acumulada)
    join app.cuenta c on c.org_id = v_org and c.plan_id = v_plan and c.codigo = v.activo
    where not exists (select 1 from app.activo_categoria k where k.org_id = v_org and (k.codigo = v.activo or k.cuenta_activo = v.activo or k.cuenta_acumulada = v.acumulada));
    if (select count(*) from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.imputable and c.activa and c.codigo in ('4310102', '6410106', '6410105', '1240201')) = 4 then
      update app.org set activo_ganancia = '4310102', activo_perdida = '6410106', activo_deterioro = '6410105', activo_deterioro_acumulado = '1240201'
      where id = v_org and num_nonnulls(activo_ganancia, activo_perdida, activo_deterioro, activo_deterioro_acumulado) = 0;
    end if;
  end loop;
end $$;
revoke all on function app.activos_intangibles() from public, anon, authenticated;

select app.activos_intangibles();
