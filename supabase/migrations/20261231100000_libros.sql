-- Libros contables (CTB-06): Libro Diario, Libro Mayor y Sumas y Saldos. Solo lectura sobre app.asiento y app.asiento_linea; sin tablas nuevas.
-- Los tres salen de las mismas líneas y cada uno devuelve una sola respuesta jsonb (PostgREST corta en 1000 filas sin avisar y un mes pasa de 10 mil líneas).
-- Los totales los suma la base: pantalla, impresión y Excel solo los muestran. Los libros están en bolivianos: importe_me y tc son datos de la línea y nunca se suman.
-- Una hoja de ruta tiene 6 líneas (caja y cinco de la misma cuenta de ingreso, una por fondo): por defecto Diario y Mayor juntan las líneas iguales de un asiento;
-- el filtro por fondo, o «detallar fondos», muestra cada línea. El Debe y el Haber no cambian. p_tope corta antes de armar las filas (ver libro_diario y libro_mayor).
-- La cuenta se identifica por su id (con otra versión del plan el mismo código puede ser otra cuenta). Periodo y rol: los mismos que los reportes diarios.

-- Cuenta o fondo pedidos como filtro: nulo = sin filtro; uno que no es de la organización es un error, no un libro vacío.
create function app.libro_cuenta(p_org uuid, p_id uuid) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_c app.cuenta;
begin
  if p_id is null then
    return null;
  end if;
  select * into v_c from app.cuenta c where c.org_id = p_org and c.id = p_id;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if not v_c.imputable then
    raise exception 'la cuenta % no es imputable: no recibe movimientos, mira sus subtotales en Sumas y Saldos', v_c.codigo using errcode = 'P0001';
  end if;
  return jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre);
end $$;
revoke execute on function app.libro_cuenta(uuid, uuid) from public, anon, authenticated;

create function app.libro_fondo(p_org uuid, p_id uuid) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_f app.centro_costo;
begin
  if p_id is null then
    return null;
  end if;
  select * into v_f from app.centro_costo f where f.org_id = p_org and f.id = p_id;
  if not found then
    raise exception 'fondo no encontrado' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', v_f.id, 'codigo', v_f.codigo, 'nombre', v_f.nombre);
end $$;
revoke execute on function app.libro_fondo(uuid, uuid) from public, anon, authenticated;

-- Operaciones sin asiento con fecha hasta el final del periodo: mientras existan, el libro está incompleto.
-- motivos: las 20 causas más repetidas de las que ya se intentaron (null = nunca se intentó); la vista v_operaciones_pendientes tiene el detalle.
-- anuladas: recibos anulados antes de contabilizarse (ni el original ni su anulación tienen asiento; no son pendientes). No es un error del libro, es para que
-- quien compare con la caja sepa por qué difiere. Cuenta cada par una vez si el tramo entre el original y su anulación toca el periodo que se ve (se solapan):
-- así la nota vale también cuando el original o la anulación caen fuera, o cuando el par rodea el periodo (ahí la caja, cortada por fecha, suma el original y el Mayor no).
create function app.libro_pendientes(p_org uuid, p_desde date, p_hasta date) returns jsonb
language sql stable set search_path = ''
as $$
  with p as (
    select m.motivo, count(*) as n
    from app.operacion_pendiente o
    left join app.operacion_motivo m on m.org_id = o.org_id and m.operacion_id = o.id
    where o.org_id = p_org and o.fecha <= p_hasta
    group by m.motivo)
  select jsonb_build_object(
    'cantidad', coalesce(sum(p.n), 0),
    'atascadas', coalesce(sum(p.n) filter (where p.motivo is not null), 0),
    'motivos', coalesce((select jsonb_agg(jsonb_build_object('motivo', t.motivo, 'cantidad', t.n) order by t.n desc, t.motivo)
                         from (select * from p where p.motivo is not null order by p.n desc, p.motivo limit 20) t), '[]'::jsonb),
    'anuladas', (select count(*) from app.operacion r join app.operacion o on o.org_id = r.org_id and o.id = r.revierte_a
                 where r.org_id = p_org and r.revierte_a is not null
                   and o.fecha <= p_hasta and r.fecha >= p_desde
                   and not exists (select 1 from app.asiento a where a.org_id = p_org and a.operacion_id in (o.id, r.id))))
  from p;
$$;
revoke execute on function app.libro_pendientes(uuid, date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- Libro Diario
-- Asientos por fecha y número, con sus líneas. Con filtro de cuenta o fondo salen los asientos enteros que tienen alguna línea que cumple (las dos condiciones
-- sobre la misma línea) y esas líneas van marcadas (coincide): medio asiento no se entiende ni cuadra. Hasta 31 días.
-- Las líneas de la misma cuenta, lado, persona, tasa y glosa de un asiento salen juntas con los importes sumados y su fondo (el código, o «5 fondos»), salvo con
-- p_detalle o con filtro de fondo (hay que marcar la línea que cumple): entonces sale cada línea. El Debe y el Haber son los mismos en los dos modos.
-- total: Debe y Haber de los asientos que salen (enteros); coincidentes: solo de las líneas marcadas (únicamente con filtro).
-- p_tope: si los renglones que saldrían (asientos + líneas) pasan de ese número, no se arman: vuelve excede = true, el conteo (filas) y los totales.
create function app.libro_diario_lineas(p_org uuid, p_desde date, p_hasta date, p_cuenta uuid, p_fondo uuid, p_det boolean)
returns table (asiento_id uuid, n int, cuenta_id uuid, es_debe boolean, persona_id uuid, tc numeric, glosa text, debe numeric, haber numeric, importe_me numeric,
               fid uuid, nf bigint, sin_f boolean, coincide boolean)
language sql stable set search_path = ''
as $$
  select l.asiento_id, min(l.n), l.cuenta_id, l.debe > 0, l.persona_id, l.tc, l.glosa, sum(l.debe), sum(l.haber), sum(l.importe_me),
         min(l.centro_costo_id::text)::uuid, count(distinct l.centro_costo_id), bool_or(l.centro_costo_id is null),
         bool_or((p_cuenta is null or l.cuenta_id = p_cuenta) and (p_fondo is null or l.centro_costo_id = p_fondo))
  from app.asiento a
  join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id
  where a.org_id = p_org and a.fecha between p_desde and p_hasta
    and ((p_cuenta is null and p_fondo is null) or exists (
      select 1 from app.asiento_linea x
      where x.org_id = a.org_id and x.asiento_id = a.id
        and (p_cuenta is null or x.cuenta_id = p_cuenta) and (p_fondo is null or x.centro_costo_id = p_fondo)))
  group by l.asiento_id, l.cuenta_id, l.debe > 0, l.persona_id, l.tc, l.glosa, case when p_det then l.n end
$$;
revoke execute on function app.libro_diario_lineas(uuid, date, date, uuid, uuid, boolean) from public, anon, authenticated;

-- El fondo de un renglón que junta líneas: el código si es uno solo; «N fondos» si son varios; nada si ninguna lo tiene. Si algunas líneas no tienen fondo se dice
-- aparte («F1 y sin fondo», «2 fondos y sin fondo»): una línea sin fondo no es un fondo más.
create function app.libro_fondo_texto(p_codigo text, p_nf bigint, p_sin boolean) returns text
language sql immutable parallel safe set search_path = ''
as $$ select case when p_nf = 0 then null
                  when p_nf = 1 and not p_sin then p_codigo
                  when p_nf = 1 then p_codigo || ' y sin fondo'
                  else p_nf || ' fondos' || case when p_sin then ' y sin fondo' else '' end end $$;
revoke execute on function app.libro_fondo_texto(text, bigint, boolean) from public, anon, authenticated;

create function public.libro_diario(p_desde date default null, p_hasta date default null, p_cuenta uuid default null, p_fondo uuid default null,
                                    p_detalle boolean default false, p_tope int default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_filtro boolean := p_cuenta is not null or p_fondo is not null;
  v_det boolean := coalesce(p_detalle, false) or p_fondo is not null;
  v_cuenta jsonb;
  v_fondo jsonb;
  v_n bigint;
  v_as bigint;
  v_lin bigint;
  v_debe numeric;
  v_haber numeric;
  v_cdebe numeric;
  v_chaber numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 31);
  if p_tope is not null and p_tope < 1 then
    raise exception 'el tope es de 1 en adelante' using errcode = 'P0001';
  end if;
  v_cuenta := app.libro_cuenta(v_org, p_cuenta);
  v_fondo := app.libro_fondo(v_org, p_fondo);
  if p_tope is not null then
    select count(distinct g.asiento_id), count(*), coalesce(sum(g.debe), 0), coalesce(sum(g.haber), 0),
           coalesce(sum(g.debe) filter (where g.coincide), 0), coalesce(sum(g.haber) filter (where g.coincide), 0)
      into v_as, v_lin, v_debe, v_haber, v_cdebe, v_chaber
    from app.libro_diario_lineas(v_org, v_p[1], v_p[2], p_cuenta, p_fondo, v_det) g;
    v_n := v_as + v_lin;
    if v_n > p_tope then
      return jsonb_strip_nulls(jsonb_build_object(
        'desde', v_p[1], 'hasta', v_p[2], 'cuenta', v_cuenta, 'fondo', v_fondo, 'detalle', v_det,
        'excede', true, 'filas', v_n, 'asientos', '[]'::jsonb,
        'total', jsonb_build_object('asientos', v_as, 'lineas', v_lin, 'debe', v_debe, 'haber', v_haber),
        'coincidentes', case when v_filtro then jsonb_build_object('debe', v_cdebe, 'haber', v_chaber) end,
        'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])));
    end if;
  end if;
  return (
    with g as (select * from app.libro_diario_lineas(v_org, v_p[1], v_p[2], p_cuenta, p_fondo, v_det)),
    s as (
      select g.asiento_id, count(*) as lineas, sum(g.debe) as debe, sum(g.haber) as haber,
             coalesce(sum(g.debe) filter (where g.coincide), 0) as c_debe, coalesce(sum(g.haber) filter (where g.coincide), 0) as c_haber,
             jsonb_agg(jsonb_strip_nulls(jsonb_build_object('n', g.n, 'cuenta_id', g.cuenta_id, 'codigo', c.codigo, 'cuenta', c.nombre,
               'fondo', app.libro_fondo_texto(f.codigo, g.nf, g.sin_f), 'persona', pe.nombre, 'glosa', g.glosa, 'debe', g.debe, 'haber', g.haber,
               'importe_me', g.importe_me, 'tc', g.tc, 'coincide', case when v_filtro then g.coincide end)) order by g.n) as js
      from g
      join app.cuenta c on c.org_id = v_org and c.id = g.cuenta_id
      left join app.centro_costo f on f.org_id = v_org and f.id = g.fid
      left join app.persona pe on pe.org_id = v_org and pe.id = g.persona_id
      group by g.asiento_id)
    select jsonb_strip_nulls(jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2], 'cuenta', v_cuenta, 'fondo', v_fondo, 'detalle', v_det,
      'asientos', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'id', a.id, 'numero', a.numero, 'fecha', a.fecha, 'tipo', a.tipo, 'glosa', a.glosa,
          'recibo', case when o.id is not null then app.recibo_texto(o.serie, o.numero) end,
          'revierte', r.numero, 'revertido_por', rv.numero,
          'debe', s.debe, 'haber', s.haber, 'lineas', s.js)) order by a.fecha, a.numero)
        from s
        join app.asiento a on a.org_id = v_org and a.id = s.asiento_id
        left join app.operacion o on o.org_id = v_org and o.id = a.operacion_id
        left join app.asiento r on r.org_id = v_org and r.id = a.revierte_a
        left join app.asiento rv on rv.org_id = v_org and rv.revierte_a = a.id), '[]'::jsonb),
      'total', jsonb_build_object('asientos', (select count(*) from s), 'lineas', coalesce((select sum(s.lineas) from s), 0),
                                  'debe', coalesce((select sum(s.debe) from s), 0), 'haber', coalesce((select sum(s.haber) from s), 0)),
      'coincidentes', case when v_filtro then jsonb_build_object('debe', coalesce((select sum(s.c_debe) from s), 0), 'haber', coalesce((select sum(s.c_haber) from s), 0)) end,
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])))
  );
end $$;

-- ---------------------------------------------------------------- Libro Mayor
-- Una cuenta imputable: saldo anterior, movimientos con saldo corrido y saldo final, hasta 366 días. Los saldos van según la naturaleza de la cuenta
-- (deudora: Debe - Haber; acreedora: Haber - Debe): uno negativo es contrario a su naturaleza y la hoja lo marca.
-- Un movimiento por asiento, lado (Debe o Haber), persona, tasa y glosa, con los importes sumados y el fondo (el código, o «5 fondos»); con filtro de fondo solo
-- cuentan las líneas de ese fondo. Los saldos y totales son los mismos que línea por línea.
-- p_tope: si los movimientos pasan de ese número no se arman: vuelve excede = true, el conteo (filas), los totales y el saldo final.
create function app.libro_mayor_movs(p_org uuid, p_cuenta uuid, p_desde date, p_hasta date, p_fondo uuid)
returns table (asiento_id uuid, numero bigint, fecha date, tipo app.tipo_asiento, glosa_asiento text, operacion_id uuid, revierte_a uuid, n int, es_debe boolean,
               persona_id uuid, tc numeric, glosa text, debe numeric, haber numeric, importe_me numeric, fid uuid, nf bigint, sin_f boolean)
language sql stable set search_path = ''
as $$
  select a.id, a.numero, a.fecha, a.tipo, a.glosa, a.operacion_id, a.revierte_a, min(l.n), l.debe > 0, l.persona_id, l.tc, l.glosa,
         sum(l.debe), sum(l.haber), sum(l.importe_me), min(l.centro_costo_id::text)::uuid, count(distinct l.centro_costo_id), bool_or(l.centro_costo_id is null)
  from app.asiento_linea l
  join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  where l.org_id = p_org and l.cuenta_id = p_cuenta and a.fecha between p_desde and p_hasta and (p_fondo is null or l.centro_costo_id = p_fondo)
  group by a.id, l.debe > 0, l.persona_id, l.tc, l.glosa
$$;
revoke execute on function app.libro_mayor_movs(uuid, uuid, date, date, uuid) from public, anon, authenticated;

create function public.libro_mayor(p_cuenta uuid, p_desde date default null, p_hasta date default null, p_fondo uuid default null, p_tope int default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_c app.cuenta;
  v_plan text;
  v_sg int;
  v_ant numeric;
  v_fondo jsonb;
  v_n bigint;
  v_debe numeric;
  v_haber numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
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
  v_fondo := app.libro_fondo(v_org, p_fondo);
  select p.codigo into v_plan from app.plan_cuentas p where p.org_id = v_org and p.id = v_c.plan_id;
  v_sg := case v_c.naturaleza when 'deudora' then 1 else -1 end;
  select coalesce(sum(l.debe - l.haber), 0) into v_ant
  from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  where l.org_id = v_org and l.cuenta_id = p_cuenta and a.fecha < v_p[1] and (p_fondo is null or l.centro_costo_id = p_fondo);
  if p_tope is not null then
    select count(*), coalesce(sum(m.debe), 0), coalesce(sum(m.haber), 0) into v_n, v_debe, v_haber
    from app.libro_mayor_movs(v_org, p_cuenta, v_p[1], v_p[2], p_fondo) m;
    if v_n > p_tope then
      return jsonb_strip_nulls(jsonb_build_object(
        'desde', v_p[1], 'hasta', v_p[2],
        'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza, 'moneda', v_c.moneda, 'plan', v_plan),
        'fondo', v_fondo, 'saldo_anterior', v_ant * v_sg, 'excede', true, 'filas', v_n, 'movimientos', '[]'::jsonb,
        'total', jsonb_build_object('movimientos', v_n, 'debe', v_debe, 'haber', v_haber), 'saldo_final', (v_ant + v_debe - v_haber) * v_sg,
        'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])));
    end if;
  end if;
  return (
    with m as (
      select g.*, (v_ant + sum(g.debe - g.haber) over (order by g.fecha, g.numero, g.n rows unbounded preceding)) * v_sg as saldo
      from app.libro_mayor_movs(v_org, p_cuenta, v_p[1], v_p[2], p_fondo) g),
    t as (select count(*) as n, coalesce(sum(m.debe), 0) as debe, coalesce(sum(m.haber), 0) as haber from m)
    select jsonb_strip_nulls(jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2],
      'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza, 'moneda', v_c.moneda, 'plan', v_plan),
      'fondo', v_fondo,
      'saldo_anterior', v_ant * v_sg,
      'movimientos', coalesce((
        select jsonb_agg(jsonb_build_object(
          'fecha', m.fecha, 'numero', m.numero, 'asiento_id', m.asiento_id, 'tipo', m.tipo, 'glosa', coalesce(m.glosa, m.glosa_asiento),
          'recibo', case when o.id is not null then app.recibo_texto(o.serie, o.numero) end,
          'revierte', r.numero, 'revertido_por', rv.numero, 'fondo', app.libro_fondo_texto(f.codigo, m.nf, m.sin_f), 'persona', pe.nombre,
          'importe_me', m.importe_me, 'tc', m.tc, 'debe', m.debe, 'haber', m.haber, 'saldo', m.saldo) order by m.fecha, m.numero, m.n)
        from m
        left join app.centro_costo f on f.org_id = v_org and f.id = m.fid
        left join app.persona pe on pe.org_id = v_org and pe.id = m.persona_id
        left join app.operacion o on o.org_id = v_org and o.id = m.operacion_id
        left join app.asiento r on r.org_id = v_org and r.id = m.revierte_a
        left join app.asiento rv on rv.org_id = v_org and rv.revierte_a = m.asiento_id), '[]'::jsonb),
      'total', (select jsonb_build_object('movimientos', t.n, 'debe', t.debe, 'haber', t.haber) from t),
      'saldo_final', (select (v_ant + t.debe - t.haber) * v_sg from t),
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])))
  );
end $$;

-- ---------------------------------------------------------------- Sumas y Saldos
-- Por cuenta: saldo anterior (al día antes del periodo), sumas Debe y Haber del periodo y saldo final, cada saldo en la columna Deudor o Acreedor según su signo.
-- Un saldo contrario a la naturaleza de la cuenta cae en la otra columna y sale marcado (contrario_ant, contrario). Una cuenta de nivel superior suma a sus descendientes
-- (netos: el saldo de un nivel es la suma de los saldos de sus hijas). p_nivel limita hasta qué nivel del plan (1 a 5) salen filas; el total se suma sobre las cuentas
-- imputables, así que no cambia con el nivel. Una cuenta sin saldo anterior ni movimiento en el periodo no sale. Hasta 366 días.
-- descuadre: sin filtro de fondo, el Debe y el Haber, y los saldos Deudor y Acreedor, tienen que coincidir; con un fondo pueden no hacerlo y la pantalla lo dice.
create function public.sumas_y_saldos(p_desde date default null, p_hasta date default null, p_fondo uuid default null, p_nivel int default 5) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  if p_nivel is null or p_nivel not between 1 and 5 then
    raise exception 'el nivel va de 1 a 5' using errcode = 'P0001';
  end if;
  return (
    with b as (
      select x.cuenta_id, x.ant, x.debe, x.haber
      from (select l.cuenta_id,
                   coalesce(sum(l.debe - l.haber) filter (where a.fecha < v_p[1]), 0) as ant,
                   coalesce(sum(l.debe) filter (where a.fecha >= v_p[1]), 0) as debe,
                   coalesce(sum(l.haber) filter (where a.fecha >= v_p[1]), 0) as haber
            from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
            where l.org_id = v_org and a.fecha <= v_p[2] and (p_fondo is null or l.centro_costo_id = p_fondo)
            group by l.cuenta_id) x
      where x.ant <> 0 or x.debe > 0 or x.haber > 0),
    -- Cada cuenta imputable suma a sus ancestros por el prefijo del código (niveles de 1, 2, 3, 5 y 7 dígitos), en su mismo plan.
    r as (
      select anc.id, anc.plan_id, anc.codigo, anc.nombre, anc.nivel, anc.naturaleza, anc.imputable,
             sum(b.ant) as ant, sum(b.debe) as debe, sum(b.haber) as haber
      from b
      join app.cuenta c on c.org_id = v_org and c.id = b.cuenta_id
      cross join lateral unnest(array[1, 2, 3, 5, 7]) with ordinality as t (largo, nivel)
      join app.cuenta anc on anc.org_id = v_org and anc.plan_id = c.plan_id and anc.codigo = left(c.codigo, t.largo)
      where t.nivel <= c.nivel and t.nivel <= p_nivel
      group by anc.id),
    f as (
      select r.*, p.codigo as plan, p.vigente_desde, r.ant + r.debe - r.haber as fin
      from r join app.plan_cuentas p on p.org_id = v_org and p.id = r.plan_id),
    tot as (
      select coalesce(sum(b.debe), 0) as debe, coalesce(sum(b.haber), 0) as haber,
             coalesce(sum(greatest(b.ant, 0)), 0) as ant_deudor, coalesce(sum(greatest(-b.ant, 0)), 0) as ant_acreedor,
             coalesce(sum(greatest(b.ant + b.debe - b.haber, 0)), 0) as fin_deudor, coalesce(sum(greatest(-(b.ant + b.debe - b.haber), 0)), 0) as fin_acreedor
      from b)
    select jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2], 'nivel', p_nivel,
      'fondo', app.libro_fondo(v_org, p_fondo),
      'cuentas', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', f.id, 'plan', f.plan, 'codigo', f.codigo, 'nombre', f.nombre, 'nivel', f.nivel, 'naturaleza', f.naturaleza, 'imputable', f.imputable,
          'ant_deudor', greatest(f.ant, 0), 'ant_acreedor', greatest(-f.ant, 0), 'debe', f.debe, 'haber', f.haber,
          'fin_deudor', greatest(f.fin, 0), 'fin_acreedor', greatest(-f.fin, 0),
          'contrario_ant', (f.naturaleza = 'deudora' and f.ant < 0) or (f.naturaleza = 'acreedora' and f.ant > 0),
          'contrario', (f.naturaleza = 'deudora' and f.fin < 0) or (f.naturaleza = 'acreedora' and f.fin > 0))
          order by f.vigente_desde, f.codigo collate "C")
        from f), '[]'::jsonb),
      'total', (select jsonb_build_object('ant_deudor', t.ant_deudor, 'ant_acreedor', t.ant_acreedor, 'debe', t.debe, 'haber', t.haber,
                                          'fin_deudor', t.fin_deudor, 'fin_acreedor', t.fin_acreedor) from tot t),
      'descuadre', (select t.debe <> t.haber or t.ant_deudor <> t.ant_acreedor or t.fin_deudor <> t.fin_acreedor from tot t),
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2]))
  );
end $$;

-- ---------------------------------------------------------------- opciones de los filtros
-- Cuentas imputables por plan (los borradores no tienen asientos) y fondos, en una sola respuesta: v_cuentas pasa de 1000 filas con tres versiones del plan.
create function public.libro_opciones() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return jsonb_build_object(
    'planes', coalesce((
      select jsonb_agg(jsonb_build_object('codigo', p.codigo, 'nombre', p.nombre, 'vigente_desde', p.vigente_desde, 'cuentas', coalesce((
        select jsonb_agg(jsonb_build_object('id', c.id, 'codigo', c.codigo, 'nombre', c.nombre, 'activa', c.activa) order by c.codigo collate "C")
        from app.cuenta c where c.org_id = v_org and c.plan_id = p.id and c.imputable), '[]'::jsonb)) order by p.vigente_desde desc)
      from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null), '[]'::jsonb),
    'fondos', coalesce((
      select jsonb_agg(jsonb_build_object('id', f.id, 'codigo', f.codigo, 'nombre', f.nombre) order by f.codigo)
      from app.centro_costo f where f.org_id = v_org), '[]'::jsonb));
end $$;

revoke execute on function public.libro_diario(date, date, uuid, uuid, boolean, int), public.libro_mayor(uuid, date, date, uuid, int),
  public.sumas_y_saldos(date, date, uuid, int), public.libro_opciones() from public, anon;
grant execute on function public.libro_diario(date, date, uuid, uuid, boolean, int), public.libro_mayor(uuid, date, date, uuid, int),
  public.sumas_y_saldos(date, date, uuid, int), public.libro_opciones() to authenticated;
