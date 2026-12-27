-- Reglas del CEO para activos fijos, etapa 2: la ficha (docs/plan-activos-reglas-ceo.md, puntos 6 a 8).
-- Disponibilidad para el uso, valor residual y vida útil propia. Con residual 0 y disponibilidad igual a la compra, todo calcula como antes.

alter table app.activo_fijo
  add column en_uso_desde date,
  add column valor_residual numeric(18, 2) not null default 0,
  add column vida_util_anios int check (vida_util_anios between 1 and 100); -- vacía = la de su categoría
update app.activo_fijo set en_uso_desde = fecha_compra;
alter table app.activo_fijo
  alter column en_uso_desde set not null,
  add constraint activo_fijo_en_uso check (isfinite(en_uso_desde) and en_uso_desde >= fecha_compra),
  add constraint activo_fijo_residual check (valor_residual between 0 and costo and dep_inicial <= costo - valor_residual);

-- ---------------------------------------------------------------- cálculo
-- Desde el mes en que quedó disponible (entero) se reparte costo − residual − acumulada entre los meses de vida que quedan.
create or replace function app.depreciacion_calculo(p_org uuid, p_hasta date) returns table (activo_id uuid, categoria text, acumulada numeric, meses int, importe numeric)
language sql stable set search_path = '' as $$
  select z.id, z.categoria, z.acumulada, least(z.meses, greatest(z.quedan, 1)),
         case when z.meses >= z.quedan then z.saldo else round(z.saldo * z.meses / z.quedan, 2) end
  from (
    select a.id, a.categoria, d.acumulada, a.costo - a.valor_residual - d.acumulada as saldo,
           ((extract(year from p_hasta) - extract(year from x.desde)) * 12 + extract(month from p_hasta) - extract(month from x.desde) + 1)::int as meses,
           (coalesce(a.vida_util_anios, c.vida_util_anios) * 12 - ((extract(year from x.desde) - extract(year from a.en_uso_desde)) * 12 + extract(month from x.desde) - extract(month from a.en_uso_desde)))::int as quedan
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria and c.deprecia
    join app.activo_depreciado(p_org) d on d.activo_id = a.id
    cross join lateral (select greatest(date_trunc('month', a.en_uso_desde)::date, d.hasta + 1) as desde) x
    where a.org_id = p_org and a.estado <> 'baja' and coalesce(a.vida_util_anios, c.vida_util_anios) is not null) z
  where z.meses > 0 and z.saldo > 0 and (z.meses >= z.quedan or round(z.saldo * z.meses / z.quedan, 2) > 0)
$$;

create or replace function app.activo_sin_vida(p_org uuid, p_hasta date) returns setof uuid language sql stable set search_path = '' as $$
  select a.id from app.activo_fijo a
  join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria and c.deprecia
  join app.activo_depreciado(p_org) d on d.activo_id = a.id
  where a.org_id = p_org and a.estado <> 'baja' and coalesce(a.vida_util_anios, c.vida_util_anios) is null
    and a.en_uso_desde <= p_hasta and a.costo - a.valor_residual > d.acumulada and (d.hasta is null or d.hasta < p_hasta)
$$;

-- ---------------------------------------------------------------- alta, corrección e historial
create or replace function pg_temp.parchar_activos(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de la ficha de activos («%»)', p_funcion, left(p_antes, 60);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', '''dep_inicial'', ''dep_inicial_hasta''], ''el activo'');',
  '''dep_inicial'', ''dep_inicial_hasta'', ''en_uso_desde'', ''valor_residual'', ''vida_util_anios'', ''motivo''], ''el activo'');');
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', '  v_dep_hasta date;', '  v_dep_hasta date;
  v_uso date;
  v_residual numeric;
  v_vida numeric;
  v_motivo text;');
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', $a$  if v_dep > v_costo then
    raise exception 'lo ya depreciado no puede ser más que el costo' using errcode = 'P0001';
  end if;$a$, $d$  v_uso := coalesce(app.obl_fecha(p_datos -> 'en_uso_desde', 'la fecha en que quedó disponible'), v_fecha);
  -- Puede ser futura: un bien comprado que todavía no se usa.
  if v_uso < v_fecha then
    raise exception 'la fecha en que quedó disponible no puede ser anterior a la de compra' using errcode = 'P0001';
  end if;
  v_residual := coalesce(app.num_json(p_datos -> 'valor_residual', 'el valor residual', 2), 0);
  if v_residual < 0 or v_residual > v_costo then
    raise exception 'el valor residual va entre 0 y el costo' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_datos -> 'vida_util_anios') <> 'null' then
    v_vida := app.num_json(p_datos -> 'vida_util_anios', 'la vida útil', 0);
    if v_vida < 1 or v_vida > 100 then
      raise exception 'la vida útil debe estar entre 1 y 100 años' using errcode = 'P0001';
    end if;
  end if;
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo del cambio', 200, false);
  if v_dep > v_costo - v_residual then
    raise exception 'lo ya depreciado no puede ser más que el costo menos el valor residual' using errcode = 'P0001';
  end if;$d$);
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)',
  $a$v_dep_hasta < v_fecha or v_dep_hasta > (date_trunc('month', app.hoy(v_org)) + interval '1 month - 1 day')::date then
    raise exception 'indica hasta qué mes está depreciado: desde el mes de la compra y no más allá de este mes'$a$,
  $d$v_dep_hasta < v_uso or v_dep_hasta > (date_trunc('month', app.hoy(v_org)) + interval '1 month - 1 day')::date then
    raise exception 'indica hasta qué mes está depreciado: desde el mes en que quedó disponible y no más allá de este mes'$d$);
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', '  v_ubicacion := app.obl_texto(', $d$  if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_categoria and not c.deprecia) and (v_residual > 0 or v_vida is not null) then
    raise exception 'la categoría % no se deprecia: deja vacíos el valor residual y la vida útil', v_categoria using errcode = 'P0001';
  end if;
  v_ubicacion := app.obl_texto($d$);
-- Un terreno u obra comprado contra su cuenta sale de ahí solo por reclasificación; lo mal anotado en otra cuenta se corrige.
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', $a$      raise exception 'un activo dado de baja ya no se corrige' using errcode = 'P0001';
    end if;$a$,
  $d$      raise exception 'un activo dado de baja ya no se corrige' using errcode = 'P0001';
    end if;
    if v_viejo.categoria <> v_categoria and exists (
         select 1 from app.activo_categoria c
         join app.asiento_linea l on l.org_id = c.org_id and l.asiento_id = v_viejo.asiento_id
         join app.cuenta q on q.org_id = l.org_id and q.id = l.cuenta_id and q.codigo = c.cuenta_activo
         where c.org_id = v_org and c.codigo = v_viejo.categoria and not c.deprecia) then
      raise exception '% se compró contra la cuenta de su categoría, que no se deprecia: pasarlo a otra se hace como reclasificación, que todavía no está en el sistema.', v_viejo.codigo using errcode = 'P0001';
    end if;
    -- 6. Terminado de depreciar, bajar el residual cargaría de golpe lo de años que ya pasaron.
    if (v_viejo.vida_util_anios, v_viejo.valor_residual) is distinct from (v_vida::int, v_residual)
       and exists (select 1 from app.activo_depreciado(v_org) d where d.activo_id = v_id and d.acumulada > 0 and d.acumulada >= v_viejo.costo - v_viejo.valor_residual) then
      raise exception '% ya terminó de depreciarse: su valor residual y su vida útil no se cambian. Si están mal, anula antes su depreciación.', v_viejo.codigo using errcode = 'P0001';
    end if;$d$);
-- Con depreciación registrada: la disponibilidad queda fija; vida útil y residual cambian hacia adelante y con motivo.
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)',
  $a$    if (v_viejo.categoria, v_viejo.fecha_compra, v_viejo.costo, v_viejo.dep_inicial, v_viejo.dep_inicial_hasta) is distinct from (v_categoria, v_fecha, v_costo, v_dep, v_dep_hasta)
       and exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = v_id and l.vivo) then
      raise exception '% ya tiene depreciación registrada: la categoría, la fecha de compra, el costo y lo ya depreciado no se cambian. Si están mal, anula antes su depreciación.', v_viejo.codigo using errcode = 'P0001';
    end if;$a$,
  $d$    if exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = v_id and l.vivo) then
      if (v_viejo.categoria, v_viejo.fecha_compra, v_viejo.costo, v_viejo.dep_inicial, v_viejo.dep_inicial_hasta, v_viejo.en_uso_desde) is distinct from (v_categoria, v_fecha, v_costo, v_dep, v_dep_hasta, v_uso) then
        raise exception '% ya tiene depreciación registrada: la categoría, la fecha de compra, la de disponibilidad, el costo y lo ya depreciado no se cambian. Si están mal, anula antes su depreciación.', v_viejo.codigo using errcode = 'P0001';
      end if;
      if (v_viejo.vida_util_anios, v_viejo.valor_residual) is distinct from (v_vida::int, v_residual) and v_motivo is null then
        raise exception 'escribe el motivo del cambio de la vida útil o del valor residual' using errcode = 'P0001';
      end if;
      if v_vida is null and exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_categoria and c.vida_util_anios is null) then
        raise exception '% ya tiene depreciación registrada y su categoría no tiene vida útil: no puede quedar sin la suya.', v_viejo.codigo using errcode = 'P0001';
      end if;
      if v_residual > v_costo - (select d.acumulada from app.activo_depreciado(v_org) d where d.activo_id = v_id) then
        raise exception 'el valor residual es demasiado alto: con lo ya depreciado, % valdría menos que eso', v_viejo.codigo using errcode = 'P0001';
      end if;
    end if;$d$);
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', 'dep_inicial = v_dep, dep_inicial_hasta = v_dep_hasta
    where', 'dep_inicial = v_dep, dep_inicial_hasta = v_dep_hasta, en_uso_desde = v_uso, valor_residual = v_residual, vida_util_anios = v_vida
    where');
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', '  if v_id is not null then
    update app.activo_fijo a set', '  perform app.fijar_contexto_auditoria(v_motivo);
  if v_id is not null then
    update app.activo_fijo a set');
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', 'dep_inicial, dep_inicial_hasta)
    values', 'dep_inicial, dep_inicial_hasta, en_uso_desde, valor_residual, vida_util_anios)
    values');
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', 'v_asiento, v_dep, v_dep_hasta)', 'v_asiento, v_dep, v_dep_hasta, v_uso, v_residual, v_vida)');

select pg_temp.parchar_activos('public.activo_historial(uuid)', '''dep_inicial_hasta'', ''baja_fecha''', '''dep_inicial_hasta'', ''baja_fecha'', ''en_uso_desde'', ''valor_residual'', ''vida_util_anios''');
-- El historial de cada activo sin vida propia incluye los cambios de la de su categoría: se mira cómo estaba el activo en ese momento.
select pg_temp.parchar_activos('public.activo_historial(uuid)', $a$g.registro_id = p_id::text and g.accion = 'UPDATE') x$a$,
  $d$g.registro_id = p_id::text and g.accion = 'UPDATE'
            union all
            select g.id, g.created_at, g.actor, g.motivo,
              jsonb_build_array(jsonb_build_object('campo', 'vida_categoria', 'antes', g.antes ->> 'vida_util_anios', 'despues', g.despues ->> 'vida_util_anios'))
            from app.audit_log g
            cross join lateral (select f.despues from app.audit_log f
              where f.org_id = v_org and f.tabla = 'activo_fijo' and f.registro_id = p_id::text and f.id < g.id order by f.id desc limit 1) e
            where g.org_id = v_org and g.tabla = 'activo_categoria' and g.accion = 'UPDATE' and g.antes ->> 'vida_util_anios' is distinct from g.despues ->> 'vida_util_anios'
              and g.despues ->> 'codigo' = e.despues ->> 'categoria' and e.despues ->> 'vida_util_anios' is null and e.despues ->> 'estado' <> 'baja') x$d$);

-- Un año no se cierra en silencio con depreciación pendiente.
select pg_temp.parchar_activos('app.gestion_faltas(uuid, int)', '  return v_faltas;', $d$  select count(*) into v_n from app.depreciacion_calculo(p_org, v_g.fecha_fin);
  if v_n > 0 then
    v_faltas := v_faltas || format('Falta registrar la depreciación al %s de %s, en Activos fijos, Depreciación. Lo que solo se controla va en una categoría que no se deprecia.',
      to_char(v_g.fecha_fin, 'DD/MM/YYYY'), case v_n when 1 then '1 activo' else v_n || ' activos' end);
  end if;
  select count(*) into v_n from app.activo_sin_vida(p_org, v_g.fecha_fin);
  if v_n > 0 then
    v_faltas := v_faltas || (case v_n when 1 then '1 activo no tiene' else v_n || ' activos no tienen' end
      || ' vida útil y su depreciación no se calcula: complétala en Configuración, Activos fijos.');
  end if;
  return v_faltas;$d$);
-- Lo pendiente de una gestión sin cerrar va primero: registrado con el año nuevo, su gasto caería en el año equivocado.
select pg_temp.parchar_activos('public.registrar_depreciacion(date, numeric)',
  $a$  v_anterior := (date_trunc('year', p_hasta) - interval '1 day')::date;
  if exists (select 1 from app.periodo p where p.org_id = v_org and p.fecha_fin = v_anterior and p.estado = 'abierto')
     and exists (select 1 from app.depreciacion_calculo(v_org, v_anterior)) then
    raise exception 'Registra primero la depreciación al %: hay meses de ese año sin depreciar.', to_char(v_anterior, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;$a$,
  $d$  select min(g.fecha_fin) into v_anterior from app.gestion g
  where g.org_id = v_org and g.fecha_fin < p_hasta and g.etapa <> 'cerrada'
    and (exists (select 1 from app.depreciacion_calculo(v_org, g.fecha_fin)) or exists (select 1 from app.activo_sin_vida(v_org, g.fecha_fin)));
  if v_anterior is not null then
    raise exception 'Registra primero la depreciación al %: hay meses de esa gestión sin depreciar. Si ese mes está cerrado, reábrelo (si la gestión está en revisión, antes devuélvela a ajustes); si a un activo le falta la vida útil, complétala en Configuración, Activos fijos.', to_char(v_anterior, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;$d$);
drop function pg_temp.parchar_activos(regprocedure, text, text);

-- ---------------------------------------------------------------- consultas
-- vida_util_anios es la que se aplica; vida_propia, la escrita en la ficha.
drop function public.activos_fijos();
create function public.activos_fijos() returns table (
  id uuid, codigo text, categoria text, categoria_nombre text, deprecia boolean, vida_util_anios int, nombre text,
  fecha_compra date, costo numeric, ubicacion text, responsable text, estado text, asiento_id uuid, asiento_numero bigint, asiento_fecha date, asiento_anulado boolean, baja_motivo text,
  dep_inicial numeric, dep_inicial_hasta date, acumulada numeric, depreciado_hasta date, con_depreciacion boolean,
  baja_fecha date, baja_asiento_id uuid, baja_asiento_numero bigint, baja_recibo text, baja_importe numeric,
  en_uso_desde date, valor_residual numeric, vida_propia int
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select a.id, a.codigo, a.categoria, c.nombre, c.deprecia, case when c.deprecia then coalesce(a.vida_util_anios, c.vida_util_anios) end, a.nombre, a.fecha_compra,
           a.costo, a.ubicacion, a.responsable, a.estado, s.id, s.numero, s.fecha,
           exists (select 1 from app.asiento x where x.org_id = a.org_id and x.revierte_a = s.id), a.baja_motivo,
           a.dep_inicial, a.dep_inicial_hasta, d.acumulada, d.hasta, exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = a.id and l.vivo),
           a.baja_fecha, b.id, b.numero, app.comprobante(o.serie, o.numero, o.fecha), a.baja_importe,
           a.en_uso_desde, a.valor_residual, a.vida_util_anios
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria
    join app.activo_depreciado(v_org) d on d.activo_id = a.id
    left join app.asiento s on s.org_id = a.org_id and s.id = a.asiento_id
    left join app.asiento b on b.org_id = a.org_id and b.id = a.baja_asiento_id
    left join app.operacion o on o.org_id = a.org_id and o.id = a.baja_operacion_id
    where a.org_id = v_org
    order by length(a.codigo), a.codigo; -- AF-10000 va después de AF-9999
end $$;
revoke all on function public.activos_fijos() from public, anon;
grant execute on function public.activos_fijos() to authenticated;

-- «periodo»: lo registrado en el año de la fecha pedida, hasta esa fecha.
create or replace function public.reporte_activos(p_fecha date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > app.hoy(v_org) then
    raise exception 'La fecha del reporte no puede ser futura.' using errcode = 'P0001';
  end if;
  return (
    with d as (select l.activo_id, sum(l.importe) as importe, sum(l.importe) filter (where l.hasta >= date_trunc('year', p_fecha)) as periodo
                 from app.depreciacion_linea l where l.org_id = v_org and l.vivo and l.hasta <= p_fecha group by l.activo_id),
    a as (
      select a.*, c.nombre as categoria_nombre, case when c.deprecia then coalesce(a.vida_util_anios, c.vida_util_anios) end as vida, c.deprecia, c.cuenta_activo, c.cuenta_acumulada,
             a.dep_inicial + coalesce(d.importe, 0) as acumulada, coalesce(d.periodo, 0) as periodo
      from app.activo_fijo a
      join app.activo_categoria c on c.org_id = v_org and c.codigo = a.categoria
      left join d on d.activo_id = a.id
      where a.org_id = v_org and a.fecha_compra <= p_fecha and (a.estado <> 'baja' or a.baja_fecha > p_fecha)),
    r as (
      select x.cuenta, coalesce(sum(x.importe), 0) as registro from (
        select c.cuenta_activo as cuenta, a.costo as importe from app.activo_categoria c left join a on a.categoria = c.codigo where c.org_id = v_org
        union all
        select c.cuenta_acumulada, -a.acumulada from app.activo_categoria c left join a on a.categoria = c.codigo where c.org_id = v_org) x
      where x.cuenta is not null group by x.cuenta)
    select jsonb_build_object(
      'fecha', p_fecha,
      -- El gasto del año de lo que ya no está: con esto el total es el del Mayor.
      'periodo_bajas', (select coalesce(sum(d.periodo), 0) from d where not exists (select 1 from a where a.id = d.activo_id)),
      'activos', (select coalesce(jsonb_agg(jsonb_build_object('codigo', a.codigo, 'nombre', a.nombre, 'categoria', a.categoria_nombre, 'vida', a.vida, 'deprecia', a.deprecia, 'fecha_compra', a.fecha_compra,
                                                               'ubicacion', a.ubicacion, 'responsable', a.responsable, 'costo', a.costo, 'residual', a.valor_residual, 'periodo', a.periodo, 'acumulada', a.acumulada) order by a.categoria_nombre, length(a.codigo), a.codigo), '[]') from a),
      -- Con una categoría por cuenta del plan hay muchas sin nada en ningún lado: no se listan.
      'cuadre', (select coalesce(jsonb_agg(jsonb_build_object('cuenta', k.cuenta, 'registro', k.registro, 'libros', k.libros,
          'nombre', (select q.nombre from app.cuenta q join app.plan_cuentas p on p.org_id = q.org_id and p.id = q.plan_id where q.org_id = v_org and q.codigo = k.cuenta order by p.vigente_desde desc nulls last limit 1)) order by k.cuenta collate "C"), '[]')
        -- Sin cuenta no hay con qué comparar: nunca cuenta como coincidencia.
        || coalesce((select jsonb_build_array(jsonb_build_object('cuenta', null, 'nombre', 'Costo menos depreciación de categorías sin cuenta',
              'registro', coalesce(sum(a.costo) filter (where a.cuenta_activo is null), 0) - coalesce(sum(a.acumulada) filter (where a.cuenta_acumulada is null), 0), 'libros', null))
            from a having coalesce(sum(a.costo) filter (where a.cuenta_activo is null), 0) <> 0 or coalesce(sum(a.acumulada) filter (where a.cuenta_acumulada is null), 0) <> 0), '[]'::jsonb)
        from (select r.cuenta, r.registro, coalesce((select sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta q on q.org_id = v_org and q.id = l.cuenta_id
                join app.asiento s on s.org_id = v_org and s.id = l.asiento_id where l.org_id = v_org and q.codigo = r.cuenta and s.fecha <= p_fecha), 0) as libros from r) k
        where k.registro <> 0 or k.libros <> 0)));
end $$;
