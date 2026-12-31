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
  'left join app.precierre pc on pc.org_id = c.org_id and pc.id = c.precierre_id
    left join app.precierre px on px.org_id = x.org_id and px.id = x.precierre_id
    where c.org_id = p_org and c.id = p_conteo and coalesce(px.fecha, x.fecha) = coalesce(pc.fecha, c.fecha)'); -- sin llamar a conteo_dia por fila: se volvía cuadrático

-- ============================================================ el ajuste: una diferencia, una sola vez, y solo la que sigue en pie
-- El conteo que manda en una caja es el último que se contó: uno posterior desmiente al anterior aunque sean de días distintos.
-- Dos excepciones. Si se terminó un día viejo después de contar uno más nuevo CON diferencia, sigue mandando el del día nuevo (el
-- viejo que cuadra no la borra). Con un precierre abierto manda el suyo, salvo que después se contara hoy y diera otra cosa:
-- entonces solo recupera el mando si ya tiene su ajuste registrado (que el de hoy quede superado no revive la diferencia). El
-- control de la auxiliar sobre su caja sigue sin anular el conteo que otra persona hizo para el precierre (cierre por caja).
create function app.conteo_vigente(p_org uuid, p_caja uuid, p_precierre uuid) returns uuid
language sql stable security definer set search_path = ''
as $$
  with x as (
    select c.id, c.n, c.diferencia, c.creado_por, coalesce(p.fecha, c.fecha) as dia, coalesce(c.precierre_id = p_precierre, false) as suyo
    from app.arqueo_conteo c left join app.precierre p on p.org_id = c.org_id and p.id = c.precierre_id
    where c.org_id = p_org and c.caja_id = p_caja
  ), u as (select * from x order by n desc limit 1),
     s as (select * from x where suyo order by n desc limit 1),
     d as (select * from x order by dia desc, n desc limit 1)
  select case
    when s.id is not null then
      case when u.dia > s.dia and u.diferencia <> s.diferencia
        and not exists (select 1 from app.arqueo_ajuste j join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id
                        where j.org_id = p_org and j.conteo_id = s.id)
        and not (exists (select 1 from app.usuario_rol r where r.org_id = p_org and r.user_id = u.creado_por and r.activo and r.rol = 'AUX')
                 and not exists (select 1 from app.usuario_rol r where r.org_id = p_org and r.user_id = s.creado_por and r.activo and r.rol = 'AUX'))
        then u.id else s.id end
    when d.id <> u.id and d.diferencia <> 0 and app.conteo_superado(p_org, d.id) is null then d.id
    else u.id end
  from u cross join d left join s on true
$$;
revoke execute on function app.conteo_vigente(uuid, uuid, uuid) from public, anon, authenticated;

-- Por qué la diferencia de este conteo no se puede ajustar, o null. La usan el ajuste, «Cierre del día» y el arqueo, para que digan lo mismo.
-- Con un día en precierre va primero la suya: si se ajustara antes la de hoy, el conteo de ese día no la vería y se ajustaría dos veces.
create function app.ajuste_razon(p_org uuid, p_conteo uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select case
    when p.id is not null and c.precierre_id is distinct from p.id and app.conteo_dia(c) > p.fecha
      then format('Primero termina el día %s, que sigue en precierre.', to_char(p.fecha, 'DD/MM/YYYY'))
    when (p.id is not null and c.precierre_id is distinct from p.id)
      or exists (select 1 from app.precierre_fin f where f.org_id = c.org_id and f.precierre_id = c.precierre_id and f.tipo = 'reapertura')
      then 'Ese conteo ya no sirve: cuenta de nuevo la caja.'
    else coalesce(app.conteo_superado(c.org_id, c.id),
      case when app.conteo_vigente(c.org_id, c.caja_id, p.id) <> c.id
        -- Un día pasado solo se vuelve a contar si está en precierre.
        then 'Un conteo posterior de esta caja es el que vale: cuenta de nuevo '
          || case when c.precierre_id = p.id or app.conteo_dia(c) = app.hoy(c.org_id)
               then format('ese día (%s).', to_char(app.conteo_dia(c), 'DD/MM/YYYY')) else 'la caja.' end end)
  end
  from app.arqueo_conteo c
  cross join lateral app.precierre_de_caja(c.org_id, c.caja_id) p
  where c.org_id = p_org and c.id = p_conteo
$$;
revoke execute on function app.ajuste_razon(uuid, uuid) from public, anon, authenticated;

select pg_temp.parchar_dia('public.preparar_ajuste(text,uuid,text,text)', 'v_pre := app.precierre_de_caja(v_org, v_c.caja_id);',
  'v_pre := app.precierre_de_caja(v_org, v_c.caja_id);
  if app.ajuste_razon(v_org, v_c.id) is not null then
    raise exception ''%'', app.ajuste_razon(v_org, v_c.id) using errcode = ''P0001'';
  end if;');
-- Al autorizar, al final: lo que ya se decía sigue igual y se agrega que el conteo tiene que ser el que vale.
select pg_temp.parchar_dia('public.autorizar_ajuste(uuid)', 'v_falta := v_c.diferencia < 0;',
  'if app.ajuste_razon(v_org, v_c.id) is not null then
    raise exception ''%'', app.ajuste_razon(v_org, v_c.id) using errcode = ''P0001'';
  end if;
  v_falta := v_c.diferencia < 0;');

-- «Diferencias sin regularizar» muestra el conteo que manda, con la misma razón que daría el ajuste.
select pg_temp.parchar_dia('public.cierre_estado()', 'join lateral (select x.* from app.arqueo_conteo x where x.org_id = k.org_id and x.caja_id = k.id
                    order by coalesce(x.precierre_id = pc.id, false) desc, x.n desc limit 1) u on true',
  'join app.arqueo_conteo u on u.org_id = k.org_id and u.id = app.conteo_vigente(k.org_id, k.id, pc.id)');
select pg_temp.parchar_dia('public.cierre_estado()', 'when case when pc.id is not null then c.precierre_id is distinct from pc.id',
  'when app.ajuste_razon(c.org_id, c.id) is not null then app.ajuste_razon(c.org_id, c.id)
          when case when pc.id is not null then c.precierre_id is distinct from pc.id');

-- La excepción de la auxiliar deja ajustar aunque después a otra persona le cuadrara la caja: se avisa antes, con su nombre.
select pg_temp.parchar_dia('public.cierre_estado()', '''ajustable'', m.razon is null, ''razon'', m.razon,', '''ajustable'', m.razon is null, ''razon'', m.razon,
          ''despues'', (select coalesce(app.nombre_de(x.org_id, x.creado_por), (select e.email::text from auth.users e where e.id = x.creado_por))
              from (select * from app.arqueo_conteo y where y.org_id = c.org_id and y.caja_id = c.caja_id and y.n > c.n order by y.n desc limit 1) x
              where x.diferencia = 0 and x.creado_por <> auth.uid() and app.conteo_superado(x.org_id, x.id) is null),');

-- ============================================================ lo de días anteriores va en su propia línea
-- «Movido por cada usuario» queda con lo del día contado; lo anterior que ningún arqueo cerrado vio, aparte. El esperado no cambia.
select pg_temp.parchar_dia('app.arqueo_usuarios(uuid,uuid)',
  'and m.fecha <= coalesce((select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id), c.fecha)',
  'and m.fecha = coalesce((select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id), c.fecha)');

create function app.arqueo_anteriores(p_org uuid, p_conteo uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when count(*) > 0 then jsonb_build_object(
    'entradas', coalesce(sum(m.delta) filter (where m.delta > 0), 0)::numeric(18, 2),
    'salidas', (-coalesce(sum(m.delta) filter (where m.delta < 0), 0))::numeric(18, 2), 'operaciones', count(*)) end
  from app.arqueo_conteo c
  left join app.precierre p on p.org_id = c.org_id and p.id = c.precierre_id
  join app.caja_movimiento m on m.org_id = c.org_id and m.caja_id = c.caja_id and m.fecha < coalesce(p.fecha, c.fecha)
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
    'ultimo', case when v_ult is not null then app.arqueo_conteo_json(v_org, v_ult) end,
    -- El último arqueo cerrado con diferencia sin ajuste registrado, y por qué no se podría ajustar. Solo para quien ajusta.
    'por_ajustar', (select jsonb_build_object('conteo_id', c.id, 'dia', app.conteo_dia(c), 'diferencia', c.diferencia, 'razon', app.ajuste_razon(v_org, c.id))
      from app.arqueo_conteo c where c.org_id = v_org and c.id = v_ult and c.diferencia <> 0 and app.rol_actual() in ('ADM', 'CON')
        and not exists (select 1 from app.arqueo_ajuste j join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id
                        where j.org_id = v_org and j.conteo_id = c.id)));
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
      raise exception 'El día % ya no se puede contar: cambió la fecha, o ese día se cerró o se reabrió. Revisa la pantalla antes de seguir.', to_char(p_dia, 'DD/MM/YYYY')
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
