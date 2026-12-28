-- Arqueo: en una caja de ingresos en bolivianos se pueden contar aparte los billetes en dólares, con su equivalente a la tasa
-- registrada para ese día. Es un dato informativo: el saldo, la diferencia y el asiento siguen solo en la moneda de la caja.
-- Las dos columnas nuevas tienen valor por defecto: los conteos ya guardados no cambian.

create or replace function pg_temp.parche_dolares(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de dólares en el arqueo («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

alter table app.arqueo_conteo
  add column if not exists detalle_usd jsonb not null default '[]'::jsonb,
  add column if not exists contado_usd numeric(18, 2) not null default 0 check (contado_usd >= 0),
  add column if not exists tasa_usd numeric(18, 6) check (tasa_usd > 0);

create function app.arqueo_con_dolares(p_caja app.caja) returns boolean language sql immutable set search_path = ''
as $$ select p_caja.tipo = 'ingresos' and p_caja.moneda = 'BOB' $$;
revoke execute on function app.arqueo_con_dolares(app.caja) from public, anon, authenticated;

-- El recuento por cortes que hacía registrar_conteo, para usarlo con las dos monedas: valida, ordena y suma.
create function app.contar_cortes(p_cortes jsonb, p_moneda text, out detalle jsonb, out contado numeric)
language plpgsql stable set search_path = ''
as $$
declare
  v_validos numeric[] := app.cortes_arqueo(p_moneda);
  v_corte numeric;
  v_cant numeric;
  v_ent record;
  v_vistos numeric[] := array[]::numeric[];
begin
  contado := 0;
  if p_cortes is null or jsonb_typeof(p_cortes) <> 'object' then
    raise exception 'Los cortes deben ser un objeto: {"200": 3, "0.5": 2}.' using errcode = 'P0001';
  end if;
  for v_ent in select e.key, e.value from jsonb_each(p_cortes) e loop
    if v_ent.key !~ '^[0-9]{1,4}(\.[0-9]{1,2})?$' then
      raise exception 'El corte «%» no es un número.', v_ent.key using errcode = 'P0001';
    end if;
    v_corte := trim_scale(v_ent.key::numeric);
    if not (v_corte = any (v_validos)) then
      raise exception 'En % no existe el corte de %.', p_moneda, v_corte using errcode = 'P0001';
    end if;
    if v_corte = any (v_vistos) then
      raise exception 'El corte de % está repetido.', v_corte using errcode = 'P0001';
    end if;
    v_vistos := v_vistos || v_corte;
    if jsonb_typeof(v_ent.value) <> 'number' then
      raise exception 'La cantidad del corte de % debe ser un número.', v_corte using errcode = 'P0001';
    end if;
    v_cant := (v_ent.value #>> '{}')::numeric;
    if v_cant <> trunc(v_cant) or v_cant not between 0 and 1000000 then
      raise exception 'La cantidad del corte de % debe ser un entero de 0 a 1.000.000.', v_corte using errcode = 'P0001';
    end if;
    contado := contado + v_corte * v_cant;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('corte', x.corte, 'cantidad', x.cantidad) order by x.corte desc), '[]'::jsonb) into detalle
  from (select trim_scale(e.key::numeric) as corte, (e.value #>> '{}')::int as cantidad from jsonb_each(p_cortes) e where (e.value #>> '{}')::numeric > 0) x;
  if contado > 9999999999999999.99 then
    raise exception 'El total contado es demasiado grande.' using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.contar_cortes(jsonb, text) from public, anon, authenticated;

-- Una sola firma: la anterior se borra y la web publicada (cuatro argumentos) sigue entrando en esta.
drop function if exists public.registrar_conteo(text, uuid, jsonb);
drop function if exists public.registrar_conteo(text, uuid, jsonb, text);
drop function if exists public.registrar_conteo(text, uuid, jsonb, text, jsonb);
create function public.registrar_conteo(p_clave text, p_caja uuid, p_cortes jsonb, p_motivo text default null, p_cortes_usd jsonb default null)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  v_pre := app.precierre_vigente(v_org);
  if v_motivo is null and app.conteo_pide_motivo(v_org, p_caja) then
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
    and m.fecha <= coalesce(v_pre.fecha, v_hoy);
  select coalesce(max(o.seq) filter (where o.fecha <= coalesce(v_pre.fecha, v_hoy)), 0), coalesce(max(o.seq), 0) into v_hasta, v_ultima
  from app.operacion o where o.org_id = v_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja);
  -- La ventana empieza donde terminó el último arqueo cerrado: un recuento no la acorta.
  -- Solo se cierra el último conteo, así que los cerrados van en orden de n.
  select c.hasta_seq, coalesce(p.fecha, c.fecha) into v_desde, v_desde_fecha from app.arqueo a
  join app.arqueo_conteo c on c.org_id = a.org_id and c.id = a.conteo_id
  left join app.precierre p on p.org_id = c.org_id and p.id = c.precierre_id
  where a.org_id = v_org and a.caja_id = p_caja order by c.n desc limit 1;
  v_desde := coalesce(v_desde, 0);
  select coalesce(sum(m.delta), 0) into v_inicial from app.caja_movimiento m
  join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
  where m.org_id = v_org and m.caja_id = p_caja and o.seq <= v_desde and m.fecha <= least(v_desde_fecha, coalesce(v_pre.fecha, v_hoy));

  insert into app.arqueo_conteo (org_id, caja_id, moneda, clave, huella, detalle, contado, esperado, diferencia, saldo_inicial,
                                 desde_seq, hasta_seq, fecha, precierre_id, motivo, corte, desde_fecha, detalle_usd, contado_usd, tasa_usd)
  values (v_org, p_caja, v_k.moneda, p_clave, v_huella, v_det, v_contado, v_esperado, v_contado - v_esperado, v_inicial,
          v_desde, greatest(v_desde, v_hasta), v_hoy, v_pre.id, v_motivo, v_ultima, v_desde_fecha, v_det_usd, v_contado_usd, v_tasa)
  returning id into v_id;
  return app.arqueo_conteo_json(v_org, v_id);
end $function$;
revoke execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb) from public, anon;
grant execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb) to authenticated;

select pg_temp.parche_dolares('app.arqueo_conteo_json(uuid, uuid)',
  $a$'cortes', c.detalle,$a$,
  $d$'cortes', c.detalle, 'cortes_usd', c.detalle_usd, 'contado_usd', c.contado_usd, 'tasa_usd', c.tasa_usd,
    'equivalente_usd', round(c.contado_usd * c.tasa_usd, 2),$d$);

-- La pantalla sabe por la base en qué cajas se cuentan dólares y con qué tasa (la del día que se cuenta; nula si falta).
select pg_temp.parche_dolares('public.arqueo_datos(uuid)',
  $a$'cortes', to_jsonb(app.cortes_arqueo(v_k.moneda)),$a$,
  $d$'cortes', to_jsonb(app.cortes_arqueo(v_k.moneda)),
    'cortes_usd', case when app.arqueo_con_dolares(v_k) then to_jsonb(app.cortes_arqueo('USD')) end,
    'tasa_usd', case when app.arqueo_con_dolares(v_k) then
      (select t.valor from app.tipo_cambio t where t.org_id = v_org and t.fecha = coalesce(v_pre.fecha, app.hoy(v_org))) end,$d$);

drop function pg_temp.parche_dolares(regprocedure, text, text);
