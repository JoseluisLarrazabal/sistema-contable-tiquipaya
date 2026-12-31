-- Puntos 6 y 7 de la lista del 31-dic (docs/plan-lista-31-dic.md): el arqueo abre en el día de hoy aunque un día anterior haya quedado
-- sin cerrar. Cada conteo es de un día (el de su precierre o, sin precierre, el que se hizo) y los de días distintos no se reemplazan.
-- La web anterior no manda el día: para ella todo se decide como antes, por el precierre abierto de la caja.

create function pg_temp.parchar_dia(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del arqueo del día («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ============================================================ de qué día es un conteo
create function app.conteo_dia(p_conteo app.arqueo_conteo) returns date
language sql stable security definer set search_path = ''
as $$
  select coalesce((select p.fecha from app.precierre p where p.org_id = p_conteo.org_id and p.id = p_conteo.precierre_id), p_conteo.fecha)
$$;
revoke execute on function app.conteo_dia(app.arqueo_conteo) from public, anon, authenticated;

-- Un conteo de otro día no reemplaza a este: el de hoy y el que quedó de ayer se cierran cada uno.
select pg_temp.parchar_dia('app.conteo_reemplazado(uuid,uuid)', 'where c.org_id = p_org and c.id = p_conteo',
  'where c.org_id = p_org and c.id = p_conteo and app.conteo_dia(x) = app.conteo_dia(c)');

-- ============================================================ el ajuste: una diferencia, una sola vez
-- Dos conteos de días distintos pueden ver el mismo faltante. Registrar un ajuste ya deja sin valor a los contados antes
-- (conteo_superado); lo que falta es el orden: con un día en precierre, su diferencia va primero. Si el ajuste del día de hoy se
-- registrara antes, el conteo de ayer no lo vería y se ajustaría dos veces. Devuelve por qué no se puede, o null.
create function app.ajuste_fuera_de_turno(p_org uuid, p_conteo uuid, p_precierre uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select format('Primero termina el día %s, que sigue en precierre.', to_char(p.fecha, 'DD/MM/YYYY'))
  from app.arqueo_conteo c
  join app.precierre p on p.org_id = c.org_id and p.id = p_precierre
  where c.org_id = p_org and c.id = p_conteo and c.precierre_id is distinct from p.id and app.conteo_dia(c) > p.fecha
$$;
revoke execute on function app.ajuste_fuera_de_turno(uuid, uuid, uuid) from public, anon, authenticated;

-- El conteo que manda en una caja: el del precierre abierto y, si no, el último. Si se contó hoy y después se terminó un día anterior,
-- manda el de hoy mientras siga sirviendo: su diferencia no desaparece de la lista porque el día viejo cuadre.
create function app.conteo_vigente(p_org uuid, p_caja uuid, p_precierre uuid) returns uuid
language sql stable security definer set search_path = ''
as $$
  with x as (
    select c.id, c.n, app.conteo_dia(c) as dia, coalesce(c.precierre_id = p_precierre, false) as suyo
    from app.arqueo_conteo c where c.org_id = p_org and c.caja_id = p_caja
  ), ultimo as (select id from x order by suyo desc, n desc limit 1),
     del_dia as (select id from x order by suyo desc, dia desc, n desc limit 1)
  select case when d.id <> u.id and app.conteo_superado(p_org, d.id) is null then d.id else u.id end from ultimo u, del_dia d
$$;
revoke execute on function app.conteo_vigente(uuid, uuid, uuid) from public, anon, authenticated;

select pg_temp.parchar_dia('public.preparar_ajuste(text,uuid,text,text)', 'v_pre := app.precierre_de_caja(v_org, v_c.caja_id);',
  'v_pre := app.precierre_de_caja(v_org, v_c.caja_id);
  if app.ajuste_fuera_de_turno(v_org, v_c.id, v_pre.id) is not null then
    raise exception ''%'', app.ajuste_fuera_de_turno(v_org, v_c.id, v_pre.id) using errcode = ''P0001'';
  end if;');
select pg_temp.parchar_dia('public.autorizar_ajuste(uuid)', 'if app.conteo_reemplazado(v_org, v_c.id)',
  'if app.ajuste_fuera_de_turno(v_org, v_c.id, v_pre.id) is not null then
    raise exception ''%'', app.ajuste_fuera_de_turno(v_org, v_c.id, v_pre.id) using errcode = ''P0001'';
  end if;
  if app.conteo_reemplazado(v_org, v_c.id)');

-- «Diferencias sin regularizar» muestra el conteo que manda, con la misma razón que daría el ajuste.
select pg_temp.parchar_dia('public.cierre_estado()', 'join lateral (select x.* from app.arqueo_conteo x where x.org_id = k.org_id and x.caja_id = k.id
                    order by coalesce(x.precierre_id = pc.id, false) desc, x.n desc limit 1) u on true',
  'join app.arqueo_conteo u on u.org_id = k.org_id and u.id = app.conteo_vigente(k.org_id, k.id, pc.id)');
select pg_temp.parchar_dia('public.cierre_estado()', 'when case when pc.id is not null then c.precierre_id is distinct from pc.id',
  'when app.ajuste_fuera_de_turno(c.org_id, c.id, pc.id) is not null then app.ajuste_fuera_de_turno(c.org_id, c.id, pc.id)
          when case when pc.id is not null then c.precierre_id is distinct from pc.id');

-- ============================================================ lo de días anteriores va en su propia línea
-- «Movido por cada usuario» queda con lo del día contado; lo anterior que ningún arqueo cerrado vio, aparte. El esperado no cambia.
select pg_temp.parchar_dia('app.arqueo_usuarios(uuid,uuid)',
  'and m.fecha <= coalesce((select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id), c.fecha)',
  'and m.fecha = app.conteo_dia(c)');

create function app.arqueo_anteriores(p_org uuid, p_conteo uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when count(*) > 0 then jsonb_build_object(
    'entradas', coalesce(sum(m.delta) filter (where m.delta > 0), 0)::numeric(18, 2),
    'salidas', (-coalesce(sum(m.delta) filter (where m.delta < 0), 0))::numeric(18, 2), 'operaciones', count(*)) end
  from app.arqueo_conteo c
  join app.caja_movimiento m on m.org_id = c.org_id and m.caja_id = c.caja_id and m.fecha < app.conteo_dia(c)
  join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id and o.seq <= c.hasta_seq
    and not (o.seq <= c.desde_seq and m.fecha <= coalesce(c.desde_fecha, 'infinity'))
  where c.org_id = p_org and c.id = p_conteo
$$;
revoke execute on function app.arqueo_anteriores(uuid, uuid) from public, anon, authenticated;
select pg_temp.parchar_dia('app.arqueo_conteo_json(uuid,uuid)', '''usuarios'', app.arqueo_usuarios(c.org_id, c.id),',
  '''usuarios'', app.arqueo_usuarios(c.org_id, c.id),
    ''anteriores'', app.arqueo_anteriores(c.org_id, c.id),');

-- ============================================================ contar el día que se ve
drop function app.conteo_pide_motivo(uuid, uuid);
create function app.conteo_pide_motivo(p_org uuid, p_caja uuid, p_precierre uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.arqueo_conteo c where c.org_id = p_org and c.caja_id = p_caja
    and case when p_precierre is not null then c.precierre_id = p_precierre
             else c.precierre_id is null and c.fecha = app.hoy(p_org) end)
$$;
revoke execute on function app.conteo_pide_motivo(uuid, uuid, uuid) from public, anon, authenticated;

-- p_dia: 'hoy' o una fecha anterior (AAAA-MM-DD). Sin él, el día del precierre abierto de la caja o, si no hay, hoy.
drop function public.arqueo_datos(uuid);
create function public.arqueo_datos(p_caja uuid, p_dia text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_dia date;
  v_k app.caja;
  v_pre app.precierre;
  v_atrasados jsonb;
  v_pend uuid;
  v_ult uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC');
  perform app.exigir_contar(v_org, p_caja);
  select * into v_k from app.caja k where k.org_id = v_org and k.id = p_caja;
  if not found then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy(v_org);
  v_pre := app.precierre_de_caja(v_org, p_caja);
  -- Lo que quedó sin cerrar antes de hoy: el precierre abierto sin arqueo cerrado, y los conteos sin cerrar de un día que
  -- ningún cierre alcanzó.
  select coalesce(jsonb_agg(t.dia order by t.dia), '[]'::jsonb) into v_atrasados from (
    select v_pre.fecha as dia where v_pre.fecha < v_hoy and not exists (
      select 1 from app.arqueo_conteo c join app.arqueo a on a.org_id = c.org_id and a.conteo_id = c.id
      where c.org_id = v_org and c.caja_id = p_caja and c.precierre_id = v_pre.id and not app.conteo_reemplazado(v_org, c.id))
    union
    select app.conteo_dia(c) from app.arqueo_conteo c
    where c.org_id = v_org and c.caja_id = p_caja and app.conteo_dia(c) < v_hoy
      and not exists (select 1 from app.arqueo a where a.org_id = c.org_id and a.conteo_id = c.id)
      and not app.conteo_reemplazado(v_org, c.id)
      -- Solo lo que se puede cerrar: no el de un precierre reabierto, ni el de un precierre abierto que no es el de quien mira.
      and not exists (select 1 from app.precierre_fin f where f.org_id = v_org and f.precierre_id = c.precierre_id and f.tipo = 'reapertura')
      and (c.precierre_id is null or c.precierre_id = v_pre.id
           or exists (select 1 from app.precierre_fin f where f.org_id = v_org and f.precierre_id = c.precierre_id))
      and not exists (select 1 from app.cierre_caja x
        join app.precierre_fin f on f.org_id = x.org_id and f.id = x.fin_id
        join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
        where x.org_id = v_org and x.caja_id = p_caja and p.fecha >= app.conteo_dia(c))
  ) t;
  v_dia := case when p_dia is null then coalesce(v_pre.fecha, v_hoy) when p_dia = 'hoy' then v_hoy else least(p_dia::date, v_hoy) end;
  if v_pre.fecha is distinct from v_dia then
    v_pre := null; -- no se cuenta ese precierre
  end if;
  select c.id into v_pend from app.arqueo_conteo c
  where c.org_id = v_org and c.caja_id = p_caja and not exists (select 1 from app.arqueo a where a.org_id = c.org_id and a.conteo_id = c.id)
    and not app.conteo_reemplazado(c.org_id, c.id)
    and (p_dia is null or app.conteo_dia(c) = v_dia)
    -- En precierre, un conteo anterior no sirve: no se ofrece cerrarlo. El de un precierre reabierto, tampoco.
    and (v_pre.id is null and not exists (select 1 from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id
      and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)) or c.precierre_id = v_pre.id)
    and not exists (select 1 from app.precierre_fin f where f.org_id = c.org_id and f.precierre_id = c.precierre_id and f.tipo = 'reapertura')
  order by c.n desc limit 1;
  select a.conteo_id into v_ult from app.arqueo a where a.org_id = v_org and a.caja_id = p_caja order by a.created_at desc, a.id limit 1;
  return jsonb_build_object(
    'caja', jsonb_build_object('id', v_k.id, 'codigo', v_k.codigo, 'nombre', v_k.nombre, 'tipo', v_k.tipo, 'moneda', v_k.moneda),
    'cortes', to_jsonb(app.cortes_arqueo(v_k.moneda)),
    'cortes_usd', case when app.arqueo_con_dolares(v_k) then to_jsonb(app.cortes_arqueo('USD')) end,
    'tasa_usd', case when app.arqueo_con_dolares(v_k) then
      (select t.valor from app.tipo_cambio t where t.org_id = v_org and t.fecha = v_dia) end,
    'hoy', v_hoy,
    'dia', v_dia,
    'atrasados', v_atrasados,
    'precierre', case when v_pre.id is not null then v_pre.fecha end,
    'posterior', case when v_pre.id is not null then (select coalesce(sum(m.delta), 0) from app.caja_movimiento m
                        where m.org_id = v_org and m.caja_id = p_caja and m.fecha > v_pre.fecha) end,
    'pide_motivo', app.conteo_pide_motivo(v_org, p_caja, v_pre.id),
    'esperado', (select coalesce(sum(m.delta), 0) from app.caja_movimiento m
                 where m.org_id = v_org and m.caja_id = p_caja and m.fecha <= v_dia),
    'pendiente', case when v_pend is not null then app.arqueo_conteo_json(v_org, v_pend) end,
    'ultimo', case when v_ult is not null then app.arqueo_conteo_json(v_org, v_ult) end);
end $$;
revoke execute on function public.arqueo_datos(uuid, text) from public, anon;
grant execute on function public.arqueo_datos(uuid, text) to authenticated;

-- p_dia: el día que mostraba la pantalla. Sin él, como antes.
drop function public.registrar_conteo(text, uuid, jsonb, text, jsonb);
create function public.registrar_conteo(p_clave text, p_caja uuid, p_cortes jsonb, p_motivo text default null, p_cortes_usd jsonb default null, p_dia date default null)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_ultima bigint;
  v_org uuid := app.org_actual();
  v_k app.caja;
  v_det jsonb;
  v_contado numeric;
  v_det_usd jsonb := '[]'::jsonb;
  v_contado_usd numeric := 0;
  v_tasa numeric;
  v_dia date;
  v_huella text;
  v_prev app.arqueo_conteo;
  v_pre app.precierre;
  v_hoy date;
  v_motivo text := nullif(btrim(p_motivo), '');
  v_esperado numeric;
  v_inicial numeric;
  v_desde bigint;
  v_desde_fecha date;
  v_hasta bigint;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if p_caja is null then
    raise exception 'Elige la caja.' using errcode = 'P0001';
  end if;
  if length(v_motivo) > 300 or v_motivo ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'El motivo admite hasta 300 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;
  select * into v_k from app.caja k where k.org_id = v_org and k.id = p_caja;
  if not found then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  select c.detalle, c.contado into v_det, v_contado from app.contar_cortes(p_cortes, v_k.moneda) c;
  if p_cortes_usd is not null then
    select c.detalle, c.contado into v_det_usd, v_contado_usd from app.contar_cortes(p_cortes_usd, 'USD') c;
    if v_contado_usd > 0 and not app.arqueo_con_dolares(v_k) then
      raise exception 'En esta caja no se cuentan dólares aparte.' using errcode = 'P0001';
    end if;
  end if;
  -- Sin dólares la huella es la de siempre: un reintento que cruce la publicación sigue siendo el mismo conteo.
  v_huella := md5(p_caja::text || v_det::text || case when v_contado_usd > 0 then v_det_usd::text else '' end);

  -- 0) Clave: una repetición espera al primer envío y ve su conteo.
  perform pg_advisory_xact_lock(hashtextextended('arqueo_clave:' || v_org::text || ':' || p_clave, 0));
  select * into v_prev from app.arqueo_conteo c where c.org_id = v_org and c.clave = p_clave;
  if found then
    if v_prev.creado_por is distinct from auth.uid() or v_prev.huella <> v_huella then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return app.arqueo_conteo_json(v_org, v_prev.id);
  end if;

  -- 1) cierre y plan (compartidos) 2) periodo 3) la caja: desde aquí nadie registra en ella hasta el COMMIT.
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform 1 from app.periodo p where p.org_id = v_org and v_hoy between p.fecha_inicio and p.fecha_fin for share;
  perform pg_advisory_xact_lock_shared(hashtextextended('caja_usuario:' || v_org::text, 0));
  perform app.exigir_contar(v_org, p_caja);
  perform 1 from app.caja k where k.org_id = v_org and k.id = p_caja for update;
  v_pre := app.precierre_de_caja(v_org, p_caja);
  -- Con día: el precierre solo vale si es de ese día; sin precierre solo se cuenta hoy (el pasado no se puede contar).
  if p_dia is not null and v_pre.fecha is distinct from p_dia then
    if p_dia <> v_hoy then
      raise exception 'El día % ya no se puede contar (se cerró, se reabrió o cambió la fecha): recarga la página.', to_char(p_dia, 'DD/MM/YYYY')
        using errcode = 'P0001';
    end if;
    v_pre := null;
  end if;
  if v_motivo is null and app.conteo_pide_motivo(v_org, p_caja, v_pre.id) then
    raise exception 'Esta caja ya se contó: escribe el motivo del nuevo conteo.' using errcode = 'P0001', hint = 'motivo';
  end if;
  if length(v_motivo) < 3 then
    raise exception 'Escribe el motivo del nuevo conteo (al menos 3 letras).' using errcode = 'P0001';
  end if;
  -- Los dólares de una caja en bolivianos son informativos: no entran en contado, esperado, diferencia ni asiento. La tasa es la
  -- registrada para el día que se cuenta, leída aquí; sin ella se guarda el conteo sin equivalente.
  v_dia := coalesce(v_pre.fecha, v_hoy);
  if v_contado_usd > 0 and exists (select 1 from app.tipo_cambio t where t.org_id = v_org and t.fecha = v_dia) then
    v_tasa := app.tc_del_dia(v_org, v_dia);
  end if;
  -- En precierre se compara con lo que hay HASTA ese día (puntos 5 y 26). Sin precierre, el pase de mañana todavía no salió de la caja.
  select coalesce(sum(m.delta), 0) into v_esperado from app.caja_movimiento m where m.org_id = v_org and m.caja_id = p_caja
    and m.fecha <= v_dia;
  select coalesce(max(o.seq) filter (where o.fecha <= v_dia), 0), coalesce(max(o.seq), 0) into v_hasta, v_ultima
  from app.operacion o where o.org_id = v_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja);
  -- La ventana empieza donde terminó el último arqueo cerrado de ese día o de uno anterior: un recuento no la acorta, y terminar
  -- un día atrasado no mira el arqueo de hoy.
  select c.hasta_seq, app.conteo_dia(c) into v_desde, v_desde_fecha from app.arqueo a
  join app.arqueo_conteo c on c.org_id = a.org_id and c.id = a.conteo_id
  where a.org_id = v_org and a.caja_id = p_caja and app.conteo_dia(c) <= v_dia
  order by app.conteo_dia(c) desc, c.n desc limit 1;
  v_desde := coalesce(v_desde, 0);
  select coalesce(sum(m.delta), 0) into v_inicial from app.caja_movimiento m
  join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
  where m.org_id = v_org and m.caja_id = p_caja and o.seq <= v_desde and m.fecha <= least(v_desde_fecha, v_dia);

  insert into app.arqueo_conteo (org_id, caja_id, moneda, clave, huella, detalle, contado, esperado, diferencia, saldo_inicial,
                                 desde_seq, hasta_seq, fecha, precierre_id, motivo, corte, desde_fecha, detalle_usd, contado_usd, tasa_usd)
  values (v_org, p_caja, v_k.moneda, p_clave, v_huella, v_det, v_contado, v_esperado, v_contado - v_esperado, v_inicial,
          v_desde, greatest(v_desde, v_hasta), v_hoy, v_pre.id, v_motivo, v_ultima, v_desde_fecha, v_det_usd, v_contado_usd, v_tasa)
  returning id into v_id;
  return app.arqueo_conteo_json(v_org, v_id);
end $$;
revoke execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb, date) from public, anon;
grant execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb, date) to authenticated;

drop function pg_temp.parchar_dia(regprocedure, text, text);
