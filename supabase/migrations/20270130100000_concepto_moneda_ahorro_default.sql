-- Moneda del concepto (Bs o $) y monto de ahorro habitual del socio.

-- 1) concepto.moneda
alter table app.concepto add column moneda text not null default 'BOB' check (moneda in ('BOB', 'USD'));

-- 2) persona.ahorro_habitual (monto que suele aportar al ahorro)
alter table app.persona add column ahorro_habitual numeric(14,2) check (ahorro_habitual is null or ahorro_habitual >= 0);

-- 3) guardar_concepto: agregar p_moneda (null conserva; al crear, BOB)
drop function public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean);
create function public.guardar_concepto(
  p_codigo text, p_nombre text, p_naturaleza text, p_serie text, p_fondo text, p_exige_persona boolean, p_activo boolean,
  p_importe_libre boolean default null, p_roles text[] default null, p_precio_estable boolean default null,
  p_crear boolean default false, p_moneda text default null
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
  v_moneda text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_moneda is not null and p_moneda not in ('BOB', 'USD') then
    raise exception 'moneda inválida: %', p_moneda using errcode = 'P0001';
  end if;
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
  select c.id, c.naturaleza, c.importe_libre, c.precio_estable into v_id, v_nat, v_libre, v_estable
  from app.concepto c where c.org_id = v_org and lower(c.codigo) = lower(p_codigo) for update;
  if found and p_crear is true then
    raise exception 'ya existe un concepto con el código %: ábrelo desde la lista para editarlo', p_codigo using errcode = 'P0001';
  end if;
  if v_id is not null and app.rol_actual() <> 'CON' and exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = v_id)
     and ((p_importe_libre is not null and p_importe_libre <> v_libre) or (v_estable and p_precio_estable is false)) then
    raise exception 'el concepto % ya tiene precio: solo Contabilidad cambia el cobro a importe libre o quita el precio estable', p_codigo using errcode = 'P0001';
  end if;
  if found and v_nat <> p_naturaleza and exists (
       select 1 from app.operacion_linea l where l.org_id = v_org and l.concepto_id = v_id) then
    raise exception 'el concepto % tiene operaciones: su naturaleza no cambia', p_codigo using errcode = 'P0001';
  end if;
  if v_id is not null and p_importe_libre is true and exists (
       select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
       join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
       where r.org_id = v_org and r.concepto_id = v_id and r.reemplazada_en is null
         and app.regla_sin_sucesora(r.org_id, r.concepto_id, r.sentido, r.moneda, r.vigente_desde, app.hoy(v_org))) then
    raise exception 'el concepto % tiene reglas que reparten por fondo: un concepto de importe libre no puede repartir', p_codigo using errcode = 'P0001';
  end if;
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
        precio_estable = coalesce(p_precio_estable, precio_estable),
        moneda = coalesce(p_moneda, moneda)
      where id = v_id;
    else
      insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, centro_costo_id, exige_persona, activo, importe_libre, roles_habilitados,
                                precio_estable, moneda)
      values (v_org, p_codigo, btrim(p_nombre), p_naturaleza, p_serie, v_cc, p_exige_persona, p_activo, coalesce(p_importe_libre, true),
              coalesce(p_roles::app.rol[], '{ADM,CON}'), coalesce(p_precio_estable, false), coalesce(p_moneda, 'BOB'))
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

-- 4) guardar_persona: agregar p_ahorro_habitual (numeric, null conserva; '' borra)
drop function public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean);
create function public.guardar_persona(
  p_id uuid, p_codigo text, p_nombre text, p_documento text, p_tipo text, p_telefono text default null,
  p_es_proveedor boolean default null, p_es_trabajador boolean default null, p_es_cliente boolean default null,
  p_ahorro_habitual numeric default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_id uuid;
  v_codigo text := nullif(upper(trim(p_codigo)), '');
  v_nombre text := nullif(trim(p_nombre), '');
  v_doc text := app.norm_documento(trim(p_documento));
  v_c text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  if v_nombre is null and (p_nombre is not null or p_id is null) then
    raise exception 'el nombre es obligatorio' using errcode = 'P0001';
  end if;
  if (p_tipo is null and p_id is null) or (p_tipo is not null and p_tipo not in ('natural', 'juridica')) then
    raise exception 'tipo inválido: %', p_tipo using errcode = 'P0001';
  end if;
  if nullif(trim(p_documento), '') is not null and v_doc is null then
    raise exception 'documento inválido' using errcode = 'P0001';
  end if;
  if p_ahorro_habitual is not null and p_ahorro_habitual < 0 then
    raise exception 'ahorro habitual inválido' using errcode = 'P0001';
  end if;
  if p_id is null then
    insert into app.persona (org_id, codigo, nombre, documento, tipo, telefono, es_proveedor, es_trabajador, es_cliente, ahorro_habitual)
    values (v_org, coalesce(v_codigo, app.codigo_siguiente('PER')), v_nombre, v_doc, p_tipo, nullif(trim(p_telefono), ''),
            coalesce(p_es_proveedor, false), coalesce(p_es_trabajador, false), coalesce(p_es_cliente, false),
            p_ahorro_habitual)
    returning id into v_id;
  else
    update app.persona set codigo = coalesce(v_codigo, codigo), nombre = coalesce(v_nombre, nombre), tipo = coalesce(p_tipo, tipo),
      documento = case when p_documento is null then documento else v_doc end,
      telefono = case when p_telefono is null then telefono else nullif(trim(p_telefono), '') end,
      es_proveedor = coalesce(p_es_proveedor, es_proveedor), es_trabajador = coalesce(p_es_trabajador, es_trabajador),
      es_cliente = coalesce(p_es_cliente, es_cliente),
      ahorro_habitual = case when p_ahorro_habitual is null then ahorro_habitual else p_ahorro_habitual end
    where id = p_id and org_id = v_org returning id into v_id;
    if v_id is null then
      raise exception 'persona no encontrada' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
exception when unique_violation then
  get stacked diagnostics v_c = constraint_name;
  raise exception '%', app.mensaje_restriccion(v_c) using errcode = 'P0001';
end $$;

-- 5) v_personas: agregar ahorro_habitual
drop view if exists public.v_personas;
create view public.v_personas with (security_invoker = true) as
  select p.id, p.codigo, p.nombre, p.documento, p.tipo, p.telefono, p.es_proveedor, p.es_trabajador, p.es_cliente,
    exists (select 1 from app.afiliacion a where a.org_id = p.org_id and a.persona_id = p.id and a.vigente_hasta is null) as es_socio,
    p.ahorro_habitual
  from app.persona p;

-- 6) v_conceptos: agregar moneda
drop view if exists public.v_conceptos;
create view public.v_conceptos with (security_invoker = true) as
  select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo,
         c.importe_libre, c.roles_habilitados,
         (select t.precio from app.tarifa t where t.org_id = c.org_id and t.concepto_id = c.id and not c.importe_libre
            and t.vigente_desde <= h.hoy order by t.vigente_desde desc limit 1) as precio_vigente,
         case when (select app.rol_actual()) in ('ADM', 'CON') then exists (
           select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = c.org_id and r.concepto_id = c.id and r.vigente_desde <= h.hoy) end as tiene_regla,
         c.uso,
         c.precio_estable,
         c.moneda,
         c.requisito
  from app.concepto c
  left join app.centro_costo f on f.org_id = c.org_id and f.id = c.centro_costo_id
  join app.org o on o.id = c.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;

revoke all on public.v_conceptos from public, anon, authenticated;
grant select on public.v_conceptos to authenticated;

-- 7) permisos guardar_concepto y guardar_persona (firmas actualizadas)
revoke execute on function
  public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean, text),
  public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, numeric)
from public, anon;
grant execute on function
  public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean, text),
  public.guardar_persona(uuid, text, text, text, text, text, boolean, boolean, boolean, numeric)
to authenticated;