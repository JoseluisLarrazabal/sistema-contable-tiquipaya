-- CFG-01b: conceptos, tarifas y reglas desde la pantalla.
-- (1) concepto.precio_estable; (2) guardar_tarifa solo para CON, con confirmación y reparto en el mismo paso;
-- (3) guardar_regla_simple: la regla de una cuenta (Debe caja / Haber cuenta, o al revés) sin armar el JSON a mano.
-- No redefine fijar_uso_concepto, cobrar_hojas, registrar_operacion, generar_asiento, imprimir_recibos, anular_operacion,
-- estado_configuracion, importar_plan_cuentas ni activar_plan: otras ramas las tocan.

-- ---------------------------------------------------------------- precio estable
-- Un concepto de precio estable pide una confirmación aparte para cambiar su precio (lo exige guardar_tarifa).
alter table app.concepto add column precio_estable boolean not null default false;
-- El código no se repite aunque cambien las mayúsculas: HOJA y hoja son el mismo concepto. Además de unique (org_id, codigo), así la carrera
-- de dos altas simultáneas la resuelve el índice y no una consulta previa.
create unique index concepto_codigo_ci on app.concepto (org_id, lower(codigo));

-- ---------------------------------------------------------------- guardar_concepto: precio_estable
-- Última versión: 20261223100000_reparto_fondos.sql. Se agrega p_precio_estable (null conserva lo que tenía; al crear, false);
-- el resto no cambia. Se borra la firma anterior para no dejar dos sobrecargas.
drop function public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[]);
create function public.guardar_concepto(
  p_codigo text, p_nombre text, p_naturaleza text, p_serie text, p_fondo text, p_exige_persona boolean, p_activo boolean,
  p_importe_libre boolean default null, p_roles text[] default null, p_precio_estable boolean default null, p_crear boolean default false
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_cc uuid;
  v_id uuid;
  v_nat text;
  v_cons text;
  v_libre boolean;
  v_estable boolean;
  v_cta text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_codigo is null or p_codigo !~ '^[A-Za-z0-9_-]{1,20}$' or coalesce(btrim(p_nombre), '') = ''
     or p_naturaleza is null or p_naturaleza not in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia',
        'aporte_patrimonial', 'cobro_cxc', 'material', 'ahorro', 'egreso', 'traspaso')
     or p_serie is null or p_exige_persona is null or p_activo is null then
    raise exception 'concepto inválido: código, nombre, naturaleza, serie, exige_persona y activo requeridos' using errcode = 'P0001';
  end if;
  if p_serie = 'AS' then
    raise exception 'la serie AS es de los asientos: elige otra serie para el concepto' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.serie s where s.org_id = v_org and s.codigo = p_serie) then
    raise exception 'serie % no encontrada', p_serie using errcode = 'P0002';
  end if;
  if p_fondo is not null then
    select f.id into v_cc from app.centro_costo f where f.org_id = v_org and f.codigo = p_fondo for share;
    if not found then
      raise exception 'fondo % no encontrado', p_fondo using errcode = 'P0002';
    end if;
  end if;
  -- Sin distinguir mayúsculas. p_crear: el alta rechaza un código que ya existe en vez de editarlo.
  select c.id, c.naturaleza, c.importe_libre, c.precio_estable into v_id, v_nat, v_libre, v_estable
  from app.concepto c where c.org_id = v_org and lower(c.codigo) = lower(p_codigo) for update;
  if found and p_crear is true then
    raise exception 'ya existe un concepto con el código %: ábrelo desde la lista para editarlo', p_codigo using errcode = 'P0001';
  end if;
  -- Solo CON cambia precios (guardar_tarifa): con una tarifa ya puesta, ADM tampoco cambia el cobro a importe libre ni quita el precio estable.
  if v_id is not null and app.rol_actual() <> 'CON' and exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = v_id)
     and ((p_importe_libre is not null and p_importe_libre <> v_libre) or (v_estable and p_precio_estable is false)) then
    raise exception 'el concepto % ya tiene precio: solo Contabilidad cambia el cobro a importe libre o quita el precio estable', p_codigo using errcode = 'P0001';
  end if;
  if found and v_nat <> p_naturaleza and exists (
       select 1 from app.operacion_linea l where l.org_id = v_org and l.concepto_id = v_id) then
    raise exception 'el concepto % tiene operaciones: su naturaleza no cambia', p_codigo using errcode = 'P0001';
  end if;
  -- CC-01: un reparto por fondo es de importes fijos: pide una tarifa. Cuenta la versión vigente de cada clave y las futuras.
  if v_id is not null and p_importe_libre is true and exists (
       select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
       join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
       where r.org_id = v_org and r.concepto_id = v_id and r.reemplazada_en is null
         and app.regla_sin_sucesora(r.org_id, r.concepto_id, r.sentido, r.moneda, r.vigente_desde, app.hoy(v_org))) then
    raise exception 'el concepto % tiene reglas que reparten por fondo: un concepto de importe libre no puede repartir', p_codigo using errcode = 'P0001';
  end if;
  -- Una regla viva o programada (sin otra que la reemplace desde hoy) cuenta como «en uso»: es la que algún cobro puede aplicar.
  -- Quitar «pedir persona» deja sin asiento los cobros de una cuenta que exige persona.
  if v_id is not null and p_exige_persona is false then
    select l.cuenta_codigo into v_cta from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
    join app.cuenta c on c.org_id = l.org_id and c.codigo = l.cuenta_codigo and c.requiere_auxiliar
    where r.org_id = v_org and r.concepto_id = v_id and r.reemplazada_en is null
      and app.regla_sin_sucesora(r.org_id, r.concepto_id, r.sentido, r.moneda, r.vigente_desde, app.hoy(v_org))
    order by l.cuenta_codigo limit 1;
    if found then
      raise exception 'la cuenta % de este concepto exige persona: no se puede quitar «pedir el socio o persona» mientras la use; cambia antes la cuenta', v_cta using errcode = 'P0001';
    end if;
  end if;
  -- Pasar a tarifa (Bs) con una cuenta en dólares dejaría los cobros sin asiento.
  if v_id is not null and p_importe_libre is false then
    select l.cuenta_codigo into v_cta from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
    join app.cuenta c on c.org_id = l.org_id and c.codigo = l.cuenta_codigo and c.moneda <> 'BOB'
    where r.org_id = v_org and r.concepto_id = v_id and r.sentido = 'entrada' and r.reemplazada_en is null and (r.moneda is null or r.moneda = 'BOB')
      and app.regla_sin_sucesora(r.org_id, r.concepto_id, r.sentido, r.moneda, r.vigente_desde, app.hoy(v_org))
    order by l.cuenta_codigo limit 1;
    if found then
      raise exception 'la cuenta % de este concepto es en dólares y un concepto con precio cobra en Bs: cambia antes la cuenta por una en bolivianos', v_cta using errcode = 'P0001';
    end if;
  end if;
  begin
    if v_id is not null then
      update app.concepto set nombre = btrim(p_nombre), naturaleza = p_naturaleza, serie = p_serie, centro_costo_id = v_cc,
        exige_persona = p_exige_persona, activo = p_activo, importe_libre = coalesce(p_importe_libre, importe_libre),
        roles_habilitados = coalesce(p_roles::app.rol[], roles_habilitados),
        precio_estable = coalesce(p_precio_estable, precio_estable)
      where id = v_id;
    else
      insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, centro_costo_id, exige_persona, activo, importe_libre, roles_habilitados,
                                precio_estable)
      values (v_org, p_codigo, btrim(p_nombre), p_naturaleza, p_serie, v_cc, p_exige_persona, p_activo, coalesce(p_importe_libre, true),
              coalesce(p_roles::app.rol[], '{ADM,CON}'), coalesce(p_precio_estable, false))
      returning id into v_id;
    end if;
  exception
    when unique_violation then
      raise exception 'ya existe un concepto con el código %: ábrelo desde la lista para editarlo', p_codigo using errcode = 'P0001';
    when invalid_text_representation then
      raise exception 'rol desconocido en p_roles (ADM, CON o AUX)' using errcode = 'P0001';
    when check_violation then
      get stacked diagnostics v_cons = constraint_name;
      if v_cons = 'concepto_roles_validos' then
        raise exception 'p_roles debe ser una lista no vacía, sin nulos ni repetidos' using errcode = 'P0001';
      elsif v_cons = 'concepto_aux_solo_venta' then
        raise exception 'AUX solo se habilita en conceptos ingreso_libre, ingreso_restringido o material con importe_libre = false' using errcode = 'P0001';
      end if;
      raise;
  end;
  return v_id;
end $$;

-- ---------------------------------------------------------------- reparto = precio en cada fecha de cambio
-- Desde p_desde, en cada fecha en que cambia la tarifa o la regla de entrada (Bs) del concepto, si la regla que rige reparte por fondo el
-- reparto debe sumar el precio de esa fecha. Revisa de la fecha más tardía a la más temprana y rechaza la última que no cuadra: así, quien
-- recibe el error arregla primero esa fecha (precio con su reparto, o cuenta con su reparto) y repite, y siempre llega al cambio que quería.
create function app.verificar_reparto_futuro(p_org uuid, p_concepto uuid, p_desde date) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_d date;
  v_precio numeric;
  v_suma numeric;
begin
  for v_d in
    select d from (
      select p_desde as d
      union select t.vigente_desde from app.tarifa t where t.org_id = p_org and t.concepto_id = p_concepto and t.vigente_desde > p_desde
      union select r.vigente_desde from app.regla_contable r where r.org_id = p_org and r.concepto_id = p_concepto and r.sentido = 'entrada'
        and r.reemplazada_en is null and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde > p_desde) x
    order by d desc
  loop
    select t.precio into v_precio from app.tarifa t
    where t.org_id = p_org and t.concepto_id = p_concepto and t.vigente_desde <= v_d order by t.vigente_desde desc limit 1;
    continue when v_precio is null;
    -- Cada línea que reparte se compara sola con el precio (como generar_asiento): no se suman los fondos de todas las líneas juntas.
    select x.s into v_suma from (
      select sum(f.importe) as s from app.regla_linea l join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
      where l.org_id = p_org and l.regla_id = (
        select r.id from app.regla_contable r
        where r.org_id = p_org and r.concepto_id = p_concepto and r.sentido = 'entrada' and r.reemplazada_en is null
          and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde <= v_d
        order by (r.moneda is not null) desc, r.vigente_desde desc limit 1)
      group by l.id) x
    where x.s <> v_precio order by x.s limit 1;
    if found then
      raise exception 'desde el % el reparto suma Bs % y el precio es Bs %: antes de seguir, guarda para esa fecha el precio con su reparto (o la cuenta con su reparto) y repite este cambio',
        v_d, to_char(v_suma, 'FM999999999999990.00'), to_char(v_precio, 'FM999999999999990.00') using errcode = 'P0001';
    end if;
  end loop;
end $$;
revoke execute on function app.verificar_reparto_futuro(uuid, uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- guardar_tarifa: solo CON, confirmación y reparto
-- Última versión: 20261215100000_catalogo_tarifas.sql (ADM y CON, sin confirmación ni reparto).
-- Solo CON cambia precios (contadora, 17-dic): ADM los ve. Cambios respecto de la anterior:
--  - p_confirmar: un concepto de precio estable que ya tiene precio exige p_confirmar = true.
--  - p_fondos [{fondo, importe}]: si la regla de entrada (Bs) que rige en esa fecha reparte por fondo, es obligatorio y debe sumar el precio;
--    se crea, en la misma transacción, la versión de la regla con la misma fecha y las mismas líneas, con este reparto (guardar_regla).
--    Si la regla no reparte, p_fondos se rechaza: no hay a qué aplicarlo.
-- Bloqueos: concepto FOR UPDATE (como antes) y, dentro de guardar_regla, el concepto de nuevo y los fondos FOR SHARE: el mismo orden que registrar.
drop function public.guardar_tarifa(text, date, numeric);
create function public.guardar_tarifa(
  p_concepto text, p_vigente_desde date, p_precio numeric, p_confirmar boolean default false, p_fondos jsonb default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k app.concepto;
  v_sig date;
  v_id uuid;
  v_r app.regla_contable;
  v_reparte boolean;
  v_suma numeric;
  v_lineas jsonb;
begin
  perform app.exigir_rol('CON');
  if p_concepto is null or p_vigente_desde is null or not isfinite(p_vigente_desde) or p_precio is null
     or p_precio <= 0 or p_precio <> round(p_precio, 2) or p_precio > 9999999999999999.99 then
    raise exception 'tarifa inválida: concepto, vigencia y precio mayor que cero con hasta 2 decimales' using errcode = 'P0001';
  end if;
  -- Registrar toma el concepto FOR SHARE: la tarifa espera a las operaciones en curso y las ve al despertar.
  select * into v_k from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;
  if v_k.importe_libre then
    raise exception 'el concepto % tiene importe libre: no lleva tarifa', p_concepto using errcode = 'P0001';
  end if;
  if v_k.precio_estable and p_confirmar is not true
     and exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = v_k.id) then
    raise exception 'el concepto % es de precio estable: confirma que quieres cambiar su precio', p_concepto using errcode = 'P0001';
  end if;
  -- Sin operaciones futuras (el trigger las rechaza), para una fecha futura la búsqueda da falso.
  select min(t.vigente_desde) into v_sig from app.tarifa t
  where t.org_id = v_org and t.concepto_id = v_k.id and t.vigente_desde > p_vigente_desde;
  if exists (select 1 from app.operacion_linea l join app.operacion o on o.org_id = l.org_id and o.id = l.operacion_id
             where l.org_id = v_org and l.concepto_id = v_k.id and o.revierte_a is null
               and o.fecha >= p_vigente_desde and (v_sig is null or o.fecha < v_sig)
               and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)) then
    raise exception 'hay operaciones del concepto % desde el %: una tarifa no reescribe la historia%', p_concepto, p_vigente_desde,
      case when p_vigente_desde = app.hoy(v_org) then '; el cambio de precio puede empezar mañana' else '' end
      using errcode = 'P0001';
  end if;

  -- La regla que generar_asiento elegiría para un cobro en Bs ese día (la de moneda propia gana).
  select r.* into v_r from app.regla_contable r
  where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = 'entrada' and r.reemplazada_en is null
    and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde <= p_vigente_desde
  order by (r.moneda is not null) desc, r.vigente_desde desc limit 1;
  v_reparte := found and exists (select 1 from app.regla_linea l join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
                                 where l.org_id = v_org and l.regla_id = v_r.id);
  if v_reparte then
    -- El reparto nuevo se pone igual en todas las líneas que repartían: si hoy difieren, igualarlos cambiaría la regla sin avisar.
    if (select count(distinct r.rep) from (
          select (select string_agg(c.codigo || '=' || f.importe, ',' order by c.codigo) from app.regla_linea_fondo f
                  join app.centro_costo c on c.org_id = f.org_id and c.id = f.centro_costo_id where f.org_id = l.org_id and f.regla_linea_id = l.id) as rep
          from app.regla_linea l where l.org_id = v_org and l.regla_id = v_r.id) r where r.rep is not null) > 1 then
      raise exception 'la regla de % reparte distinto en cada línea: un cambio de precio no puede igualarlos; revisa antes la regla', p_concepto using errcode = 'P0001';
    end if;
    if p_fondos is null or jsonb_typeof(p_fondos) <> 'array'
       or exists (select 1 from jsonb_array_elements(p_fondos) x
                  where jsonb_typeof(x) <> 'object' or jsonb_typeof(x -> 'importe') is distinct from 'number') then
      raise exception 'la regla de % reparte por fondo: indica el reparto de cada fondo, que debe sumar el precio', p_concepto using errcode = 'P0001';
    end if;
    select sum((x ->> 'importe')::numeric) into v_suma from jsonb_array_elements(p_fondos) x;
    if v_suma <> p_precio then
      raise exception 'el reparto suma Bs % y el precio es Bs %: % Bs %', to_char(v_suma, 'FM999999999999990.00'), to_char(p_precio, 'FM999999999999990.00'),
        case when v_suma < p_precio then 'falta' else 'sobra' end, to_char(abs(p_precio - v_suma), 'FM999999999999990.00') using errcode = 'P0001';
    end if;
  elsif p_fondos is not null then
    raise exception 'el concepto % no reparte por fondo en la regla de esa fecha: quita el reparto, o crea antes la regla que reparte', p_concepto using errcode = 'P0001';
  end if;

  insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) values (v_org, v_k.id, p_vigente_desde, p_precio)
  on conflict (org_id, concepto_id, vigente_desde) do update set precio = excluded.precio, creado_por = auth.uid(), created_at = now()
  returning id into v_id;

  if v_reparte then
    -- Mismas líneas, con el reparto nuevo en las que repartían. Una versión con otra fecha deja la anterior intacta; con la misma, la reemplaza.
    select jsonb_agg(
             jsonb_build_object('lado', l.lado, 'importe', l.importe, 'persona', l.con_persona)
             || case when l.cuenta_codigo is not null then jsonb_build_object('cuenta', l.cuenta_codigo) else '{}'::jsonb end
             || case when l.caja_ref is not null then jsonb_build_object('caja', l.caja_ref) else '{}'::jsonb end
             || case when exists (select 1 from app.regla_linea_fondo f where f.org_id = l.org_id and f.regla_linea_id = l.id)
                       then jsonb_build_object('fondos', p_fondos)
                     when l.con_fondo then jsonb_build_object('fondo', true)
                     else '{}'::jsonb end
             order by l.n)
      into v_lineas from app.regla_linea l where l.org_id = v_org and l.regla_id = v_r.id;
    perform public.guardar_regla(p_concepto, v_r.sentido, v_r.moneda, p_vigente_desde, v_lineas);
  end if;
  perform app.verificar_reparto_futuro(v_org, v_k.id, p_vigente_desde);
  return v_id;
end $$;

-- ---------------------------------------------------------------- guardar_regla_simple
-- La regla de una sola cuenta: el cobro (entrada) es Debe caja de origen / Haber cuenta; el egreso (salida), Debe cuenta / Haber caja.
-- El sentido sale de la naturaleza (egreso: salida; el resto: entrada). Materiales (costo) y traspasos (dos cajas) llevan más líneas: las crean
-- INV-01 y BAN-01. Si la regla que rige esa fecha tiene más de dos líneas, se rechaza: esta pantalla no la reescribe.
-- p_con_fondo: el fondo lo pone cada operación. p_fondos [{fondo, importe}]: reparto fijo por fondo (solo entrada; suma la tarifa si ya hay).
-- La cuenta que exige persona pide que el concepto exija persona y la línea la lleve; una cuenta en dólares no vale para un concepto con tarifa (Bs).
-- p_confirmar: si una versión posterior de la regla (p. ej. de un precio programado) tiene otra cuenta, esa versión no se toca y ese día vuelve
-- su cuenta: se rechaza hasta que se confirme.
-- Bloqueos: plan compartido (como contabilizar), luego el concepto (guardar_regla) y los fondos.
create function public.guardar_regla_simple(
  p_concepto text, p_cuenta text, p_con_persona boolean, p_con_fondo boolean, p_fondos jsonb, p_vigente_desde date, p_confirmar boolean default false
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k app.concepto;
  v_sentido text;
  v_plan uuid;
  v_ant app.regla_contable;
  v_moneda text;
  v_suma numeric;
  v_precio numeric;
  v_lineas jsonb;
  v_cuenta jsonb;
  v_hay boolean;
  v_id uuid;
  v_futuro date;
  v_c app.cuenta;
  v_sig_desde date;
  v_sig_cuenta text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_concepto is null or p_cuenta is null or p_cuenta !~ '^[0-9]+$' or length(p_cuenta) not in (1, 2, 3, 5, 7)
     or p_vigente_desde is null or not isfinite(p_vigente_desde) then
    raise exception 'regla inválida: concepto, cuenta (1, 2, 3, 5 o 7 cifras) y vigencia' using errcode = 'P0001';
  end if;
  if coalesce(p_con_fondo, false) and p_fondos is not null then
    raise exception 'elige una cosa: el fondo de cada operación o un reparto fijo entre fondos, no las dos' using errcode = 'P0001';
  end if;
  if p_fondos is not null and (jsonb_typeof(p_fondos) <> 'array'
     or exists (select 1 from jsonb_array_elements(p_fondos) x where jsonb_typeof(x) <> 'object' or jsonb_typeof(x -> 'importe') is distinct from 'number')) then
    raise exception 'el reparto es una lista de {fondo, importe}' using errcode = 'P0001';
  end if;

  perform app.bloquear_plan_compartido(v_org);
  select * into v_k from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;
  if v_k.naturaleza in ('material', 'traspaso') then
    raise exception 'el concepto % es de %: su regla lleva más de dos líneas y no se arma aquí', p_concepto,
      case v_k.naturaleza when 'material' then 'material (costo)' else 'traspaso (dos cajas)' end using errcode = 'P0001';
  end if;
  v_sentido := case when v_k.naturaleza = 'egreso' then 'salida' else 'entrada' end;
  if p_fondos is not null and v_sentido <> 'entrada' then
    raise exception 'el reparto por fondo solo vale en los cobros (entrada)' using errcode = 'P0001';
  end if;

  -- La cuenta sirve en el plan que rige esa fecha: existe, es imputable y está activa; no es la de una caja.
  select p.id into v_plan from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= p_vigente_desde order by p.vigente_desde desc limit 1;
  if v_plan is null then
    raise exception 'no hay un plan de cuentas activo al %: activa un plan antes de crear la regla', p_vigente_desde using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = p_cuenta) then
    raise exception 'la cuenta % no existe en el plan de cuentas vigente', p_cuenta using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = p_cuenta and c.imputable and c.activa) then
    raise exception 'la cuenta % no es imputable o está desactivada: elige una cuenta de detalle', p_cuenta using errcode = 'P0001';
  end if;
  -- Un plan ya programado para después también debe tener la cuenta: si no, la regla fallaría el día que ese plan empiece.
  select p.vigente_desde into v_futuro from app.plan_cuentas p
  where p.org_id = v_org and p.vigente_desde > p_vigente_desde
    and not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = p.id and c.codigo = p_cuenta and c.imputable and c.activa)
  order by p.vigente_desde limit 1;
  if v_futuro is not null then
    raise exception 'la cuenta % no está activa en el plan que rige desde el %: elige una cuenta que esté en los dos planes', p_cuenta, v_futuro using errcode = 'P0001';
  end if;
  if exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % es la de una caja: elige la cuenta del ingreso, del ahorro o del gasto', p_cuenta using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = p_cuenta;
  if v_c.requiere_auxiliar and not (coalesce(p_con_persona, false) and v_k.exige_persona) then
    raise exception 'la cuenta % exige persona en cada asiento: activa «Pedir el socio o persona en cada operación» en los datos del concepto y marca «Pedir el socio o persona en el asiento», o elige otra cuenta', p_cuenta using errcode = 'P0001';
  end if;
  if v_c.moneda <> 'BOB' and not v_k.importe_libre then
    raise exception 'la cuenta % es en dólares y el concepto % cobra un precio en Bs: elige una cuenta en bolivianos', p_cuenta, p_concepto using errcode = 'P0001';
  end if;

  -- La regla vigente (la que elegiría generar_asiento en Bs): más de dos líneas no se toca; su moneda se conserva para no quedar tapada por ella.
  select r.* into v_ant from app.regla_contable r
  where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = v_sentido and r.reemplazada_en is null
    and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde <= p_vigente_desde
  order by (r.moneda is not null) desc, r.vigente_desde desc limit 1;
  v_hay := found;
  v_moneda := case when v_hay then v_ant.moneda end;
  if v_hay and (select count(*) from app.regla_linea l where l.org_id = v_org and l.regla_id = v_ant.id) > 2 then
    raise exception 'la regla vigente de % tiene más de dos líneas: no se edita desde esta pantalla', p_concepto using errcode = 'P0001';
  end if;

  if p_fondos is not null and not v_k.importe_libre then
    select sum((x ->> 'importe')::numeric) into v_suma from jsonb_array_elements(p_fondos) x;
    select t.precio into v_precio from app.tarifa t where t.org_id = v_org and t.concepto_id = v_k.id and t.vigente_desde <= p_vigente_desde
    order by t.vigente_desde desc limit 1;
    if found and v_suma <> v_precio then
      raise exception 'el reparto suma Bs % y el precio es Bs %: % Bs %', to_char(v_suma, 'FM999999999999990.00'), to_char(v_precio, 'FM999999999999990.00'),
        case when v_suma < v_precio then 'falta' else 'sobra' end, to_char(abs(v_precio - v_suma), 'FM999999999999990.00') using errcode = 'P0001';
    end if;
  end if;

  v_cuenta := jsonb_build_object('cuenta', p_cuenta, 'importe', 'total', 'persona', coalesce(p_con_persona, false))
              || case when p_fondos is not null then jsonb_build_object('fondos', p_fondos)
                      else jsonb_build_object('fondo', coalesce(p_con_fondo, false)) end;
  v_lineas := case when v_sentido = 'entrada'
                   then jsonb_build_array(jsonb_build_object('lado', 'debe', 'caja', 'origen', 'importe', 'total'), v_cuenta || '{"lado":"haber"}')
                   else jsonb_build_array(v_cuenta || '{"lado":"debe"}', jsonb_build_object('lado', 'haber', 'caja', 'origen', 'importe', 'total')) end;
  -- La primera versión posterior viva con otra cuenta: guardar_regla no la toca, y ese día la cuenta de hoy se deshace sola.
  select r.vigente_desde, l.cuenta_codigo into v_sig_desde, v_sig_cuenta from app.regla_contable r
  join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.cuenta_codigo is not null
  where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = v_sentido and r.moneda is not distinct from v_moneda
    and r.reemplazada_en is null and r.vigente_desde > p_vigente_desde and l.cuenta_codigo <> p_cuenta
  order by r.vigente_desde, l.n limit 1;
  if found and p_confirmar is not true then
    raise exception 'desde el % ya hay programada la cuenta %: ese día vuelve esa cuenta y este cambio se deshace. Confirma para guardar de todos modos, o programa también ese cambio', v_sig_desde, v_sig_cuenta using errcode = 'P0001';
  end if;
  v_id := public.guardar_regla(p_concepto, v_sentido, v_moneda, p_vigente_desde, v_lineas);
  if v_sentido = 'entrada' then
    perform app.verificar_reparto_futuro(v_org, v_k.id, p_vigente_desde);
  end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------- v_conceptos: precio_estable al final
-- Última versión: 20261223100000_reparto_fondos.sql; solo se agrega la columna.
create or replace view public.v_conceptos with (security_invoker = true) as
  select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo,
         c.importe_libre, c.roles_habilitados,
         (select t.precio from app.tarifa t where t.org_id = c.org_id and t.concepto_id = c.id and not c.importe_libre
            and t.vigente_desde <= h.hoy order by t.vigente_desde desc limit 1) as precio_vigente,
         case when (select app.rol_actual()) in ('ADM', 'CON') then exists (
           select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = c.org_id and r.concepto_id = c.id and r.vigente_desde <= h.hoy) end as tiene_regla,
         c.uso,
         c.precio_estable
  from app.concepto c
  left join app.centro_costo f on f.org_id = c.org_id and f.id = c.centro_costo_id
  join app.org o on o.id = c.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;

-- ---------------------------------------------------------------- permisos
revoke execute on function
  public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean),
  public.guardar_tarifa(text, date, numeric, boolean, jsonb),
  public.guardar_regla_simple(text, text, boolean, boolean, jsonb, date, boolean)
from public, anon;
grant execute on function
  public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean),
  public.guardar_tarifa(text, date, numeric, boolean, jsonb),
  public.guardar_regla_simple(text, text, boolean, boolean, jsonb, date, boolean)
to authenticated;
