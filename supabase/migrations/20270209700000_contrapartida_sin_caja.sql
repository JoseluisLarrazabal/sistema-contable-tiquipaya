-- Dos fallas halladas al recorrer un día completo con la configuración real (27-dic):
-- 1. Una cuenta de cajas y bancos sin caja creada (un banco, el efectivo en tránsito) se podía usar de contrapartida de la existencia inicial y de las deudas,
--    marcar como cuenta de deudas, poner de inventario a un artículo o elegir en la regla de un concepto o en las diferencias de arqueo: el dinero en libros dejaba de coincidir con las cajas.
-- 2. REP-01 y REP-02 no suman los cobros de deudas al total (no son ingresos), pero no lo decían.
-- Los cuerpos son los vigentes; cambian solo esas líneas. Con cuentas o artículos ya así, no cambia nada: se comprueba al marcar y al crear.

CREATE OR REPLACE FUNCTION app.obl_contrapartida(p_org uuid, p_cuenta text, p_fondo text, p_fecha date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_c app.cuenta;
begin
  select * into v_c from app.cuenta c where c.org_id = p_org and c.plan_id = app.plan_vigente(p_org, p_fecha) and c.codigo = p_cuenta;
  if not found then
    raise exception 'la cuenta % no existe en el plan de cuentas vigente al %', p_cuenta, p_fecha using errcode = 'P0002';
  end if;
  if not v_c.imputable or not v_c.activa then
    raise exception 'la cuenta % debe ser imputable y estar activa', p_cuenta using errcode = 'P0001';
  end if;
  if v_c.moneda <> 'BOB' then
    raise exception 'la cuenta % es en dólares: la contrapartida va en una cuenta en Bs', p_cuenta using errcode = 'P0001';
  end if;
  if app.es_disponibilidad(p_org, p_cuenta) then
    raise exception 'la cuenta % es de cajas y bancos: el dinero se mueve con un recibo, no con un asiento', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.cuenta_deuda d where d.org_id = p_org and d.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % lleva el saldo por deuda: no sirve de contrapartida', p_cuenta using errcode = 'P0001';
  end if;
  if v_c.requiere_auxiliar then
    raise exception 'la cuenta % exige un auxiliar por persona: no sirve de contrapartida', p_cuenta using errcode = 'P0001';
  end if;
  -- shortcut: no hay una marca de inventario en la cuenta; se reconoce por la regla que la acredita por costo. Cuando exista la marca, usarla.
  if exists (select 1 from app.regla_linea l where l.org_id = p_org and l.importe = 'costo' and l.lado = 'haber' and l.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % es de inventario: el stock se mueve con el kardex', p_cuenta using errcode = 'P0001';
  end if;
  if v_c.clase in ('ingreso', 'gasto') then
    if p_fondo is null then
      raise exception 'la cuenta % es de % y exige fondo: sin él ese importe falta en el informe por fondo', p_cuenta, v_c.clase using errcode = 'P0001';
    end if;
    perform 1 from app.centro_costo f where f.org_id = p_org and f.codigo = p_fondo for share;
    if not found then
      raise exception 'fondo % no encontrado', p_fondo using errcode = 'P0002';
    end if;
    return jsonb_build_object('cuenta', p_cuenta, 'centro_costo', p_fondo);
  end if;
  if p_fondo is not null then
    raise exception 'la cuenta % no es de ingreso ni de gasto: no lleva fondo', p_cuenta using errcode = 'P0001';
  end if;
  return jsonb_build_object('cuenta', p_cuenta);
end $function$;

CREATE OR REPLACE FUNCTION app.ingresos_json(p_org uuid, p_desde date, p_hasta date, p_detalle boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with f as (select * from app.filas_ingresos(p_org, p_desde, p_hasta)),
  c as (
    select f.grupo, f.codigo, f.nombre,
           coalesce(sum(f.cantidad) filter (where not f.anulado), 0) as cantidad,
           coalesce(sum(f.bs) filter (where not f.anulado), 0) as bs,
           coalesce(sum(f.usd) filter (where not f.anulado), 0) as usd,
           jsonb_agg(jsonb_build_object('fecha', f.fecha, 'recibo', f.recibo, 'cliente', f.cliente, 'cantidad', f.cantidad,
                'bs', f.bs, 'usd', f.usd, 'anulado', f.anulado, 'anula', f.anula, 'gestion', f.gestion, 'precio', f.precio) order by f.fecha, f.creado, f.recibo) filter (where p_detalle) as documentos
    from f group by f.grupo, f.codigo, f.nombre),
  g as (
    select c.grupo, sum(c.cantidad) as cantidad, sum(c.bs) as bs, sum(c.usd) as usd,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre, 'cantidad', c.cantidad, 'bs', c.bs, 'usd', c.usd,
                'documentos', c.documentos)) order by c.codigo) as conceptos
    from c group by c.grupo)
  select jsonb_build_object(
    'desde', p_desde, 'hasta', p_hasta,
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.grupo,
        'nombre', case g.grupo when 'servicios' then 'Servicios' when 'materiales' then 'Materiales' when 'deudas' then 'Cobros de deudas y préstamos (no suma al total)' when 'apertura' then 'Saldos de apertura (no suma al total)' else 'Otras entradas' end,
        'cantidad', g.cantidad, 'bs', g.bs, 'usd', g.usd, 'conceptos', g.conceptos)
        order by case g.grupo when 'servicios' then 1 when 'materiales' then 2 when 'otras' then 3 when 'deudas' then 4 else 5 end) from g), '[]'::jsonb),
    -- El grupo 'deudas' sale en su renglón y no suma al total de ingresos.
    'total', jsonb_build_object('cantidad', coalesce((select sum(g.cantidad) from g where g.grupo not in ('deudas', 'apertura')), 0),
                                'bs', coalesce((select sum(g.bs) from g where g.grupo not in ('deudas', 'apertura')), 0),
                                'usd', coalesce((select sum(g.usd) from g where g.grupo not in ('deudas', 'apertura')), 0)));
$function$;

-- El rubro se mira en el plan que rige hoy, como en las pantallas: un borrador o un plan reemplazado no cuentan.
create function app.es_disponibilidad(p_org uuid, p_codigo text) returns boolean
language sql stable set search_path = ''
as $$
  select exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = app.plan_vigente(p_org, app.hoy(p_org))
                   and c.codigo = p_codigo and lower(btrim(c.rubro_eeff)) = 'disponibilidades')
      or exists (select 1 from app.caja k where k.org_id = p_org and k.cuenta_codigo = p_codigo)
$$;
revoke execute on function app.es_disponibilidad(uuid, text) from public, anon, authenticated;

create or replace function app.cuenta_deuda_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if app.es_disponibilidad(new.org_id, new.cuenta_codigo) then
    raise exception 'la cuenta % es de una caja o de un banco: no puede llevar deudas', new.cuenta_codigo using errcode = 'P0001';
  end if;
  return new;
end $$;

create function pg_temp.cambiar_control(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar esta migración («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
select pg_temp.cambiar_control('public.crear_articulo(jsonb)',
  'if exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = v_inv)',
  'if app.es_disponibilidad(v_org, v_inv)');
select pg_temp.cambiar_control('public.guardar_regla_simple(text, text, boolean, boolean, jsonb, date, boolean)',
  'if exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = p_cuenta) then
    raise exception ''la cuenta % es la de una caja: elige',
  'if app.es_disponibilidad(v_org, p_cuenta) then
    raise exception ''la cuenta % es la de una caja o de un banco: elige');
select pg_temp.cambiar_control('public.guardar_cuentas_arqueo(text, text)',
  'or exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = v_codigo)',
  'or app.es_disponibilidad(v_org, v_codigo)');
drop function pg_temp.cambiar_control(regprocedure, text, text);
