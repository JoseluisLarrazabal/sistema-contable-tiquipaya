-- REP-08 y REP-09: Libro Diario y Libro Mayor con el formato del CEO (23-dic). El Diario llega a la gestión completa por páginas de asientos enteros,
-- con filtros por tipo, origen, fondo y texto; el Mayor se puede ver de una sola persona o vehículo. Diseño: docs/plan-28-dic.md.

-- Lo que se cita como documento de un asiento: el recibo o comprobante de su operación o, si no movió caja, el código de su deuda. La apertura junta
-- las deudas de muchas personas en un asiento: ese no cita ninguna.
create function app.asiento_comprobante(p_org uuid, p_asiento uuid, p_operacion uuid) returns text
language sql stable set search_path = '' as $$
  select coalesce(
    (select app.comprobante(o.serie, o.numero, o.fecha) from app.operacion o where o.org_id = p_org and o.id = p_operacion),
    (select min(d.codigo) from app.obligacion_movimiento m join app.obligacion d on d.org_id = m.org_id and d.id = m.obligacion_id
     where m.org_id = p_org and m.asiento_id = p_asiento having count(*) = 1))
$$;

drop function public.libro_diario(date, date, uuid, uuid, boolean, int);
drop function app.libro_diario_lineas(uuid, date, date, uuid, uuid, boolean);
drop function public.libro_mayor(uuid, date, date, uuid, int);
drop function app.libro_mayor_movs(uuid, uuid, date, date, uuid);

-- Los asientos que cumplen los filtros. «Sin fondo»: ninguna de sus líneas tiene fondo (la caja nunca lo lleva; por eso no se mira línea por línea).
-- p_buscar llega sin tildes y en minúsculas. La glosa ya trae concepto, semana, placa y comprobante; aparte se busca por persona, cuenta, placa escrita
-- con guion, número de asiento, código de deuda y recibo escrito como en el papel («HR 000001») o con su año («HR-2027-000001»). En la glosa se busca desde el comienzo de una palabra: «ana» no es «semana». Personas, cuentas y vehículos se resuelven antes: 60 mil asientos en 1 s.
create function app.diario_asientos(p_org uuid, p_desde date, p_hasta date, p_cuenta uuid, p_fondo uuid, p_sin_fondo boolean, p_tipo text, p_origen text, p_buscar text)
returns table (id uuid, fecha date, numero bigint)
language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare
  v_pat text := '%' || replace(replace(replace(p_buscar, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  v_palabra text := case when p_buscar ~ '^[[:alnum:]]' then '\m' else '' end || regexp_replace(p_buscar, '([^[:alnum:] ])', '\\\1', 'g');
  v_placa text := app.norm_id(p_buscar);
  v_recibo text[] := coalesce(regexp_match(p_buscar, '^([a-z]+)[ -](2[0-9]{3})[ -]([0-9]{1,12})$'), regexp_match(p_buscar, '^([a-z]+)()[ -]*([0-9]{1,12})$'));
  v_numero bigint := case when p_buscar ~ '^[0-9]{1,12}$' then p_buscar::bigint end;
  v_cuentas uuid[];
  v_personas uuid[];
  v_vehiculos uuid[];
  v_asientos uuid[];
  v_operaciones uuid[];
begin
  if p_buscar is not null then
    select array_agg(c.id) into v_cuentas from app.cuenta c where c.org_id = p_org and (c.codigo = p_buscar or lower(extensions.unaccent(c.nombre)) like v_pat);
    select array_agg(x.id) into v_personas from app.persona x where x.org_id = p_org and lower(extensions.unaccent(x.nombre)) like v_pat;
    select array_agg(m.asiento_id), array_agg(m.operacion_id) into v_asientos, v_operaciones
    from app.obligacion d join app.obligacion_movimiento m on m.org_id = d.org_id and m.obligacion_id = d.id where d.org_id = p_org and lower(d.codigo) = p_buscar;
    if length(v_placa) >= 3 then
      select array_agg(distinct v.vehiculo_id) into v_vehiculos from app.vehiculo_placa v where v.org_id = p_org and v.placa like '%' || v_placa || '%';
    end if;
  end if;
  return query
  select a.id, a.fecha, a.numero from app.asiento a
  where a.org_id = p_org and a.fecha between p_desde and p_hasta
    and (p_tipo is null or a.tipo::text = p_tipo)
    and (p_origen is null or (p_origen = 'manual') = exists (
      select 1 from app.asiento_manual m where m.org_id = a.org_id and m.asiento_id in (a.id, a.revierte_a)))
    and (p_cuenta is null and p_fondo is null or exists (
      select 1 from app.asiento_linea x where x.org_id = a.org_id and x.asiento_id = a.id
        and (p_cuenta is null or x.cuenta_id = p_cuenta) and (p_fondo is null or x.centro_costo_id = p_fondo)))
    and (not p_sin_fondo or not exists (select 1 from app.asiento_linea x where x.org_id = a.org_id and x.asiento_id = a.id and x.centro_costo_id is not null))
    and (p_buscar is null
      or a.numero = v_numero or a.id = any (v_asientos) or a.operacion_id = any (v_operaciones)
      or lower(extensions.unaccent(a.glosa)) ~ v_palabra
      or exists (select 1 from app.asiento_linea x where x.org_id = a.org_id and x.asiento_id = a.id
                   and (x.cuenta_id = any (v_cuentas) or x.persona_id = any (v_personas) or lower(extensions.unaccent(x.glosa)) ~ v_palabra))
      or exists (select 1 from app.operacion o where o.org_id = a.org_id and o.id = a.operacion_id
                   and (o.persona_id = any (v_personas) or o.vehiculo_id = any (v_vehiculos) or lower(o.serie) = v_recibo[1] and o.numero = v_recibo[3]::bigint
                     and (v_recibo[2] = '' or extract(year from o.fecha) = v_recibo[2]::int))));
end $$;

create function public.libro_diario(p_desde date default null, p_hasta date default null, p_cuenta uuid default null, p_fondo uuid default null, p_detalle boolean default false,
  p_tipo text default null, p_origen text default null, p_buscar text default null, p_sin_fondo boolean default false, p_pagina int default null, p_tam int default 200)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_filtro boolean := p_cuenta is not null or p_fondo is not null;
  v_det boolean := coalesce(p_detalle, false) or p_fondo is not null;
  v_sin boolean := coalesce(p_sin_fondo, false);
  v_buscar text := nullif(lower(extensions.unaccent(btrim(regexp_replace(coalesce(p_buscar, ''), '\s+', ' ', 'g')))), '');
  v_cuenta jsonb;
  v_fondo jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  if p_pagina < 1 or p_tam is null or p_tam not between 1 and 1000 then
    raise exception 'la página va de 1 en adelante, con 1 a 1000 asientos' using errcode = 'P0001';
  end if;
  if p_tipo is not null and p_tipo not in (select unnest(enum_range(null::app.tipo_asiento))::text) then
    raise exception 'tipo de asiento desconocido' using errcode = 'P0001';
  end if;
  if p_origen is not null and p_origen not in ('automatico', 'manual') then
    raise exception 'el origen es automático o manual' using errcode = 'P0001';
  end if;
  if length(v_buscar) > 80 then
    raise exception 'el texto a buscar tiene hasta 80 letras' using errcode = 'P0001';
  end if;
  if v_sin and p_fondo is not null then
    raise exception 'elige un fondo o «sin fondo», no los dos' using errcode = 'P0001';
  end if;
  v_cuenta := app.libro_cuenta(v_org, p_cuenta);
  v_fondo := app.libro_fondo(v_org, p_fondo);
  return (
    with f as materialized (select * from app.diario_asientos(v_org, v_p[1], v_p[2], p_cuenta, p_fondo, v_sin, p_tipo, p_origen, v_buscar)),
    -- Los totales son de todo lo que cumple el filtro, no de la página.
    t as (
      select count(distinct l.asiento_id) as asientos, count(*) as lineas, coalesce(sum(l.debe), 0) as debe, coalesce(sum(l.haber), 0) as haber,
             coalesce(sum(l.debe) filter (where x.coincide), 0) as c_debe, coalesce(sum(l.haber) filter (where x.coincide), 0) as c_haber
      from f join app.asiento_linea l on l.org_id = v_org and l.asiento_id = f.id
      cross join lateral (select (p_cuenta is null or l.cuenta_id = p_cuenta) and (p_fondo is null or l.centro_costo_id = p_fondo) as coincide) x),
    h as (select greatest(1, ceil(t.asientos / p_tam::numeric))::int as paginas, least(p_pagina, greatest(1, ceil(t.asientos / p_tam::numeric))::int) as pagina from t),
    pag as materialized (
      select f.id from f order by f.fecha, f.numero
      limit case when p_pagina is not null then p_tam end offset case when p_pagina is not null then ((select h.pagina from h) - 1) * p_tam else 0 end),
    g as (
      select l.asiento_id, min(l.n) as n, l.cuenta_id, l.persona_id, l.tc, l.glosa, sum(l.debe) as debe, sum(l.haber) as haber, sum(l.importe_me) as importe_me,
             min(l.centro_costo_id::text)::uuid as fid, count(distinct l.centro_costo_id) as nf, bool_or(l.centro_costo_id is null) as sin_f,
             bool_or((p_cuenta is null or l.cuenta_id = p_cuenta) and (p_fondo is null or l.centro_costo_id = p_fondo)) as coincide
      from pag join app.asiento_linea l on l.org_id = v_org and l.asiento_id = pag.id
      group by l.asiento_id, l.cuenta_id, l.debe > 0, l.persona_id, l.tc, l.glosa, case when v_det then l.n end),
    s as (
      select g.asiento_id, sum(g.debe) as debe, sum(g.haber) as haber,
             jsonb_agg(jsonb_strip_nulls(jsonb_build_object('n', g.n, 'cuenta_id', g.cuenta_id, 'codigo', c.codigo, 'cuenta', c.nombre,
               'fondo', app.libro_fondo_texto(fo.codigo, g.nf, g.sin_f), 'fondo_nombre', case when g.nf = 1 and not g.sin_f then fo.nombre end,
               'persona', pe.nombre, 'glosa', g.glosa, 'debe', g.debe, 'haber', g.haber,
               'importe_me', g.importe_me, 'tc', g.tc, 'coincide', case when v_filtro then g.coincide end)) order by g.n) as js
      from g
      join app.cuenta c on c.org_id = v_org and c.id = g.cuenta_id
      left join app.centro_costo fo on fo.org_id = v_org and fo.id = g.fid
      left join app.persona pe on pe.org_id = v_org and pe.id = g.persona_id
      group by g.asiento_id)
    select jsonb_strip_nulls(jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2], 'cuenta', v_cuenta, 'fondo', v_fondo, 'detalle', v_det,
      'pagina', h.pagina, 'paginas', case when p_pagina is not null then h.paginas end,
      'asientos', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'id', a.id, 'numero', a.numero, 'fecha', a.fecha, 'tipo', a.tipo, 'glosa', a.glosa,
          'comprobante', app.asiento_comprobante(v_org, a.id, a.operacion_id),
          'manual', case when exists (select 1 from app.asiento_manual m where m.org_id = v_org and m.asiento_id in (a.id, a.revierte_a)) then true end,
          'revierte', case when extract(year from r.fecha) <> extract(year from a.fecha) then to_jsonb(r.numero || ' de ' || extract(year from r.fecha)) else to_jsonb(r.numero) end,
          'revertido_por', case when extract(year from rv.fecha) <> extract(year from a.fecha) then to_jsonb(rv.numero || ' de ' || extract(year from rv.fecha)) else to_jsonb(rv.numero) end,
          'debe', s.debe, 'haber', s.haber, 'lineas', s.js)) order by a.fecha, a.numero)
        from s
        join app.asiento a on a.org_id = v_org and a.id = s.asiento_id
        left join app.asiento r on r.org_id = v_org and r.id = a.revierte_a
        left join app.asiento rv on rv.org_id = v_org and rv.revierte_a = a.id), '[]'::jsonb),
      'total', jsonb_build_object('asientos', t.asientos, 'lineas', t.lineas, 'debe', t.debe, 'haber', t.haber),
      'coincidentes', case when v_filtro then jsonb_build_object('debe', t.c_debe, 'haber', t.c_haber) end,
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])))
    from t, h
  );
end $$;

-- Las líneas de una cuenta con la persona y el vehículo de cada una: los de la línea (deuda, ahorro) o, si no dice, los de la operación que la originó.
-- Cada línea tiene a lo sumo una persona y un vehículo: los Mayores por persona, más lo que no tiene persona, suman el Mayor de la cuenta.
create function app.mayor_lineas(p_org uuid, p_cuenta uuid, p_fondo uuid, p_persona uuid, p_vehiculo uuid)
returns table (asiento_id uuid, numero bigint, fecha date, tipo app.tipo_asiento, glosa_asiento text, operacion_id uuid, revierte_a uuid, n int, debe numeric, haber numeric,
  importe_me numeric, tc numeric, glosa text, fondo_id uuid, persona_id uuid, vehiculo_id uuid, deuda text)
language sql stable set search_path = '' as $$
  select a.id, a.numero, a.fecha, a.tipo, a.glosa, a.operacion_id, a.revierte_a, l.n, l.debe, l.haber, l.importe_me, l.tc, l.glosa, l.centro_costo_id,
         coalesce(l.persona_id, o.persona_id), coalesce(d.vehiculo_id, o.vehiculo_id), d.codigo
  from app.asiento_linea l
  join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  left join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id
  left join app.obligacion d on d.org_id = l.org_id and d.id = l.obligacion_id
  where l.org_id = p_org and l.cuenta_id = p_cuenta and (p_fondo is null or l.centro_costo_id = p_fondo)
    and (p_persona is null or coalesce(l.persona_id, o.persona_id) = p_persona) and (p_vehiculo is null or coalesce(d.vehiculo_id, o.vehiculo_id) = p_vehiculo)
$$;

create function public.libro_mayor(p_cuenta uuid, p_desde date default null, p_hasta date default null, p_fondo uuid default null, p_tope int default null,
  p_persona uuid default null, p_vehiculo uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_c app.cuenta;
  v_plan text;
  v_sg int;
  v_ant numeric;
  v_n bigint;
  v_debe numeric;
  v_haber numeric;
  v_cab jsonb;
  v_movs jsonb;
  v_personas uuid[];
  v_vehiculos uuid[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_cuenta is null then
    raise exception 'elige la cuenta del libro mayor' using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c where c.org_id = v_org and c.id = p_cuenta;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if not v_c.imputable then
    raise exception 'la cuenta % no es imputable: no recibe movimientos, mira sus subtotales en Sumas y Saldos', v_c.codigo using errcode = 'P0001';
  end if;
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  if p_tope is not null and p_tope < 1 then
    raise exception 'el tope es de 1 en adelante' using errcode = 'P0001';
  end if;
  if p_persona is not null and not exists (select 1 from app.persona p where p.org_id = v_org and p.id = p_persona) then
    raise exception 'persona no encontrada' using errcode = 'P0002';
  end if;
  if p_vehiculo is not null and not exists (select 1 from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo) then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  select p.codigo into v_plan from app.plan_cuentas p where p.org_id = v_org and p.id = v_c.plan_id;
  v_sg := case v_c.naturaleza when 'deudora' then 1 else -1 end;
  -- Una sola lectura de la cuenta, agrupada por persona, vehículo y fondo, para los saldos y para saber a quién se puede acotar.
  select coalesce(sum(m.ant) filter (where x.va), 0), coalesce(sum(m.debe) filter (where x.va), 0), coalesce(sum(m.haber) filter (where x.va), 0),
         array_agg(distinct m.persona_id), array_agg(distinct m.vehiculo_id)
    into v_ant, v_debe, v_haber, v_personas, v_vehiculos
  from (select l.persona_id, l.vehiculo_id, l.fondo_id, sum(l.debe - l.haber) filter (where l.fecha < v_p[1]) as ant,
               sum(l.debe) filter (where l.fecha >= v_p[1]) as debe, sum(l.haber) filter (where l.fecha >= v_p[1]) as haber
        from app.mayor_lineas(v_org, p_cuenta, null, null, null) l where l.fecha <= v_p[2] group by 1, 2, 3) m
  cross join lateral (select (p_fondo is null or m.fondo_id = p_fondo) and (p_persona is null or m.persona_id = p_persona) and (p_vehiculo is null or m.vehiculo_id = p_vehiculo) as va) x;
  if p_tope is not null then
    select count(*) into v_n from (
      select 1 from app.mayor_lineas(v_org, p_cuenta, p_fondo, p_persona, p_vehiculo) m where m.fecha between v_p[1] and v_p[2]
      group by m.asiento_id, m.debe > 0, m.persona_id, m.vehiculo_id, m.tc, m.glosa) x;
  end if;

  v_cab := jsonb_strip_nulls(jsonb_build_object(
    'desde', v_p[1], 'hasta', v_p[2],
    'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza, 'moneda', v_c.moneda, 'plan', v_plan),
    'fondo', app.libro_fondo(v_org, p_fondo),
    'persona', (select jsonb_build_object('id', p.id, 'nombre', p.nombre) from app.persona p where p.org_id = v_org and p.id = p_persona),
    'vehiculo', (select jsonb_build_object('id', v.vehiculo_id, 'placa', v.placa) from app.vehiculo_placa v where v.org_id = v_org and v.vehiculo_id = p_vehiculo order by v.vigente_desde desc limit 1),
    -- A quién se puede acotar: solo las personas y los vehículos que esta cuenta tiene hasta el fin del periodo.
    'personas', (select jsonb_agg(jsonb_build_object('id', p.id, 'nombre', p.nombre) order by p.nombre, p.id) from app.persona p where p.org_id = v_org and p.id = any (v_personas)),
    'vehiculos', (select jsonb_agg(jsonb_build_object('id', x.vehiculo_id, 'placa', x.placa) order by x.placa) from (
                    select distinct on (v.vehiculo_id) v.vehiculo_id, v.placa from app.vehiculo_placa v
                    where v.org_id = v_org and v.vehiculo_id = any (v_vehiculos)
                    order by v.vehiculo_id, v.vigente_desde desc) x),
    'saldo_anterior', v_ant * v_sg,
    'total', jsonb_build_object('movimientos', v_n, 'debe', v_debe, 'haber', v_haber),
    'saldo_final', (v_ant + v_debe - v_haber) * v_sg,
    'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])));
  if v_n > p_tope then
    return v_cab || jsonb_build_object('excede', true, 'filas', v_n, 'movimientos', '[]'::jsonb);
  end if;
  v_movs := (
    with g as (
      select m.asiento_id, m.numero, m.fecha, m.tipo, m.glosa_asiento, m.operacion_id, m.revierte_a, m.persona_id, m.tc, m.glosa, min(m.n) as n, sum(m.debe) as debe, sum(m.haber) as haber,
             sum(m.importe_me) as importe_me, min(m.fondo_id::text)::uuid as fid, count(distinct m.fondo_id) as nf, bool_or(m.fondo_id is null) as sin_f,
             case when min(m.deuda) = max(m.deuda) then min(m.deuda) end as deuda
      from app.mayor_lineas(v_org, p_cuenta, p_fondo, p_persona, p_vehiculo) m
      where m.fecha between v_p[1] and v_p[2]
      group by m.asiento_id, m.numero, m.fecha, m.tipo, m.glosa_asiento, m.operacion_id, m.revierte_a, m.debe > 0, m.persona_id, m.vehiculo_id, m.tc, m.glosa),
    m as (select g.*, (v_ant + sum(g.debe - g.haber) over (order by g.fecha, g.numero, g.n rows unbounded preceding)) * v_sg as saldo from g)
    select coalesce(jsonb_agg(jsonb_build_object(
      'fecha', m.fecha, 'numero', m.numero, 'asiento_id', m.asiento_id, 'tipo', m.tipo, 'glosa', m.glosa_asiento, 'glosa_linea', m.glosa,
      'comprobante', coalesce(app.comprobante(o.serie, o.numero, o.fecha), m.deuda, ob.codigo),
      'revierte', case when extract(year from r.fecha) <> extract(year from m.fecha) then to_jsonb(r.numero || ' de ' || extract(year from r.fecha)) else to_jsonb(r.numero) end,
      'revertido_por', case when extract(year from rv.fecha) <> extract(year from m.fecha) then to_jsonb(rv.numero || ' de ' || extract(year from rv.fecha)) else to_jsonb(rv.numero) end,
      'fondo', app.libro_fondo_texto(f.codigo, m.nf, m.sin_f), 'fondo_nombre', case when m.nf = 1 and not m.sin_f then f.nombre end, 'persona', pe.nombre,
      'importe_me', m.importe_me, 'tc', m.tc, 'debe', m.debe, 'haber', m.haber, 'saldo', m.saldo) order by m.fecha, m.numero, m.n), '[]'::jsonb)
    from m
    left join app.centro_costo f on f.org_id = v_org and f.id = m.fid
    left join app.persona pe on pe.org_id = v_org and pe.id = m.persona_id
    left join app.asiento r on r.org_id = v_org and r.id = m.revierte_a
    left join app.asiento rv on rv.org_id = v_org and rv.revierte_a = m.asiento_id
    left join app.operacion o on o.org_id = v_org and o.id = m.operacion_id
    left join (select x.asiento_id, min(d.codigo) as codigo from app.obligacion_movimiento x join app.obligacion d on d.org_id = x.org_id and d.id = x.obligacion_id
               where x.org_id = v_org and x.asiento_id is not null group by x.asiento_id having count(*) = 1) ob on ob.asiento_id = m.asiento_id);
  return jsonb_set(v_cab, '{total,movimientos}', to_jsonb(coalesce(v_n, jsonb_array_length(v_movs)))) || jsonb_build_object('movimientos', v_movs);
end $$;

-- Ficha de un asiento: de dónde sale, quién y cuándo lo registró, y sus líneas. La fecha contable y la hora real de registro pueden ser de días distintos.
create function public.asiento_ficha(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  select jsonb_strip_nulls(jsonb_build_object(
    'id', a.id, 'numero', a.numero, 'fecha', a.fecha, 'tipo', a.tipo, 'glosa', a.glosa, 'comprobante', app.asiento_comprobante(v_org, a.id, a.operacion_id),
    'registrado', to_char(a.created_at at time zone g.zona_horaria, 'DD/MM/YYYY HH24:MI'),
    'usuario', (select u.email::text from auth.users u where u.id = coalesce(o.creado_por, a.creado_por)),
    'origen', case
      when a.revierte_a is not null then 'Anulación'
      when am.asiento_id is not null then 'Asiento manual de Contabilidad'
      when o.origen = 'arqueo_ajuste' then 'Ajuste de arqueo de caja'
      when o.origen = 'cierre_pase' then 'Pase de caja a banco'
      when o.origen = 'apertura' or exists (select 1 from app.apertura x where x.org_id = v_org and x.asiento_id = a.id) then 'Saldos de apertura'
      when o.caja_destino_id is not null then 'Traspaso entre cajas'
      when o.id is not null then case o.sentido when 'entrada' then 'Cobro en caja' else 'Pago desde caja' end
      when exists (select 1 from app.obligacion_movimiento x where x.org_id = v_org and x.asiento_id = a.id) then 'Cuentas por cobrar y por pagar'
      when exists (select 1 from app.activo_fijo x where x.org_id = v_org and x.asiento_id = a.id) then 'Activos fijos'
      when exists (select 1 from app.inventario_movimiento x where x.org_id = v_org and x.asiento_id = a.id) then 'Inventario'
      else 'Contabilidad' end,
    'caja', k.nombre, 'caja_destino', kd.nombre, 
    -- La carta de una devolución anticipada puede decir la enfermedad: se lee en su comprobante, no en el libro.
    'respaldo', coalesce(am.respaldo, case when od.respaldo not like 'Carta: %' then od.respaldo end, o.numero_externo,
      (select min(d.respaldo) from app.obligacion_movimiento x join app.obligacion d on d.org_id = x.org_id and d.id = x.obligacion_id
       where x.org_id = v_org and x.asiento_id = a.id having count(*) = 1)),
    'motivo', o.motivo, 'contingencia', nullif(o.contingencia, false),
    'persona', pe.nombre,
    'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = o.vehiculo_id and vp.vigente_desde <= o.fecha
              and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) order by vp.vigente_desde desc limit 1),
    'conceptos', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('concepto', c.nombre, 'gestion', l.gestion, 'semana', l.semana, 'importe', l.importe)) order by l.n)
                  from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id where l.org_id = v_org and l.operacion_id = o.id),
    'revierte', (select jsonb_build_object('id', r.id, 'numero', r.numero, 'fecha', r.fecha) from app.asiento r where r.org_id = v_org and r.id = a.revierte_a),
    'revertido_por', (select jsonb_build_object('id', r.id, 'numero', r.numero, 'fecha', r.fecha) from app.asiento r where r.org_id = v_org and r.revierte_a = a.id),
    'lineas', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('n', l.n, 'cuenta_id', l.cuenta_id, 'codigo', c.codigo, 'cuenta', c.nombre, 'fondo', f.codigo, 'fondo_nombre', f.nombre,
                 'persona', p.nombre, 'glosa', l.glosa, 'debe', l.debe, 'haber', l.haber, 'importe_me', l.importe_me, 'tc', l.tc)) order by l.n)
               from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
               left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id left join app.persona p on p.org_id = l.org_id and p.id = l.persona_id
               where l.org_id = v_org and l.asiento_id = a.id)))
  into v
  from app.asiento a join app.org g on g.id = a.org_id
  left join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id
  left join app.operacion_detalle od on od.org_id = a.org_id and od.operacion_id = a.operacion_id
  left join app.asiento_manual am on am.org_id = a.org_id and am.asiento_id = a.id
  left join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  left join app.caja kd on kd.org_id = o.org_id and kd.id = o.caja_destino_id
  left join app.persona pe on pe.org_id = o.org_id and pe.id = o.persona_id
  where a.org_id = v_org and a.id = p_id;
  if v is null then raise exception 'asiento no encontrado' using errcode = 'P0002'; end if;
  return v;
end $$;

revoke all on function app.asiento_comprobante(uuid, uuid, uuid), app.diario_asientos(uuid, date, date, uuid, uuid, boolean, text, text, text),
  app.mayor_lineas(uuid, uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function public.libro_diario(date, date, uuid, uuid, boolean, text, text, text, boolean, int, int), public.libro_mayor(uuid, date, date, uuid, int, uuid, uuid) from public, anon;
grant execute on function public.libro_diario(date, date, uuid, uuid, boolean, text, text, text, boolean, int, int), public.libro_mayor(uuid, date, date, uuid, int, uuid, uuid) to authenticated;
revoke all on function public.asiento_ficha(uuid) from public, anon;
grant execute on function public.asiento_ficha(uuid) to authenticated;
