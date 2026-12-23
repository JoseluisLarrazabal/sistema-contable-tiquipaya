-- CNT-01: recibos del talonario de contingencia. Si no hubo sistema, la ventanilla escribió recibos a mano; Contabilidad los registra después
-- con su fecha original, el número del talonario y la caja de quien cobró. Diseño: docs/plan-contingencia.md.
--
-- El registro usa las mismas funciones de cobro de siempre: mientras dura la llamada, app.hoy es la fecha del recibo y app.caja_propia la caja
-- de quien cobró. Así las semanas, los precios y la numeración salen como si se hubiera cobrado ese día. El ajuste app.contingencia es local a la
-- transacción y solo lo escriben las dos funciones de abajo (PostgREST no deja fijar ajustes propios).

create function app.contingencia() returns jsonb
language sql stable set search_path = '' as $$
  select nullif(current_setting('app.contingencia', true), '')::jsonb
$$;
revoke execute on function app.contingencia() from public, anon, authenticated;

create or replace function app.hoy(p_org uuid) returns date
language sql stable security definer set search_path = '' as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, (now() at time zone o.zona_horaria)::date) from app.org o where o.id = p_org;
$$;

create or replace function app.caja_propia(p_org uuid, p_tipo text, p_moneda text) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select a.caja_id from app.caja_usuario a where a.org_id = p_org and a.user_id = coalesce((app.contingencia() ->> 'usuario')::uuid, auth.uid())
       and a.tipo = p_tipo and a.moneda = p_moneda),
    (select (array_agg(k.id))[1] from app.caja k where k.org_id = p_org and k.tipo = p_tipo and k.moneda = p_moneda having count(*) = 1))
$$;

-- El número del talonario y la marca van en la operación misma, que es inmutable.
create function app.operacion_contingencia() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.contingencia := true;
  new.numero_externo := app.contingencia() ->> 'numero';
  return new;
end $$;
revoke execute on function app.operacion_contingencia() from public, anon, authenticated;
create trigger operacion_contingencia before insert on app.operacion
  for each row when (nullif(current_setting('app.contingencia', true), '') is not null) execute function app.operacion_contingencia();

create index operacion_talonario on app.operacion (org_id, numero_externo) where contingencia;

-- Datos comunes de la contingencia, ya comprobados.
create function app.exigir_contingencia(p_org uuid, p_fecha date) returns void
language plpgsql stable security definer set search_path = '' as $$
declare
  v_msg text;
begin
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > app.hoy(p_org) then
    raise exception 'La fecha del recibo no puede ser futura.' using errcode = 'P0001';
  end if;
  v_msg := app.rechazo_cierre(p_org, p_fecha);
  if v_msg is not null then
    raise exception '%', v_msg using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.exigir_contingencia(uuid, date) from public, anon, authenticated;

-- Lo que se le podía cobrar al vehículo ese día. Sin vehículo solo comprueba la fecha.
create function public.contingencia_vehiculo(p_fecha date, p_vehiculo uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.exigir_contingencia(app.org_actual(), p_fecha);
  if p_vehiculo is null then
    return null;
  end if;
  perform set_config('app.contingencia', jsonb_build_object('fecha', p_fecha)::text, true);
  v_res := public.cobro_vehiculo(p_vehiculo);
  perform set_config('app.contingencia', '', true);
  return v_res;
end $$;

-- p_funcion y p_args: la función de cobro y sus argumentos, tal como los manda la pantalla normal. Devuelve lo que ella devuelve.
create function public.registrar_contingencia(p_fecha date, p_usuario uuid, p_numero text, p_funcion text, p_args jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_num text := regexp_replace(upper(btrim(p_numero)), '^0+(?=[0-9])', ''); -- 0012 y 12 son el mismo recibo
  v_clave uuid;
  v_ref text;
  v_ops uuid[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if v_num is null or v_num !~ '^[A-Z0-9-]{1,20}$' then
    raise exception 'Escribe el número del recibo del talonario (hasta 20 letras, números o guiones).' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.usuario_rol r where r.org_id = v_org and r.user_id = p_usuario and r.activo) then
    raise exception 'Elige quién cobró: tiene que ser un usuario activo.' using errcode = 'P0001';
  end if;
  if not coalesce(pg_input_is_valid(p_args ->> 'p_clave', 'uuid'), false) then
    raise exception 'la clave es obligatoria' using errcode = 'P0001';
  end if;
  v_clave := (p_args ->> 'p_clave')::uuid;
  perform app.exigir_contingencia(v_org, p_fecha);

  -- Un número del talonario, un cobro. Dos puestos con el mismo número se esperan aquí, antes de cualquier otro candado.
  perform pg_advisory_xact_lock(hashtextextended('talonario:' || v_org::text || ':' || v_num, 0));
  select app.recibo_texto(o.serie, o.numero) into v_ref from app.operacion o
  where o.org_id = v_org and o.contingencia and o.numero_externo = v_num and o.revierte_a is null
    and o.grupo_id is distinct from v_clave and split_part(o.idempotency_key, ':', 2) <> v_clave::text
    and not exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = o.id)
  limit 1;
  if found then
    raise exception 'El recibo % del talonario ya está registrado (%).', v_num, v_ref using errcode = 'P0001';
  end if;

  perform set_config('app.contingencia', jsonb_build_object('fecha', p_fecha, 'usuario', p_usuario, 'numero', v_num)::text, true);
  v_res := case p_funcion
    when 'cobrar_hojas' then public.cobrar_hojas(v_clave, (p_args ->> 'p_vehiculo')::uuid, array(select x::date from jsonb_array_elements_text(p_args -> 'p_lunes') x),
      (p_args ->> 'p_ahorro')::numeric, (p_args ->> 'p_total_esperado')::numeric, (p_args ->> 'p_atrasadas')::int)
    when 'cobrar_frecuencias' then public.cobrar_frecuencias(v_clave, (p_args ->> 'p_vehiculo')::uuid, array(select x::date from jsonb_array_elements_text(p_args -> 'p_lunes') x),
      (p_args ->> 'p_total_esperado')::numeric)
    when 'cobrar_frecuencia_anual' then public.cobrar_frecuencia_anual(v_clave, (p_args ->> 'p_vehiculo')::uuid, (p_args ->> 'p_gestion')::int, (p_args ->> 'p_total_esperado')::numeric)
    when 'nivelar_hojas' then public.nivelar_hojas(v_clave, (p_args ->> 'p_vehiculo')::uuid, (p_args ->> 'p_gestion')::int, (p_args ->> 'p_total_esperado')::numeric)
    when 'registrar_ingreso' then public.registrar_ingreso(v_clave::text, p_args -> 'p_datos', (p_args ->> 'p_aceptar_duplicado')::boolean)
    when 'registrar_ahorro' then public.registrar_ahorro(v_clave::text, p_args -> 'p_datos')
    when 'vender' then public.vender(v_clave::text, p_args -> 'p_datos')
  end;
  perform set_config('app.contingencia', '', true);
  if v_res is null then
    raise exception 'ese cobro no se registra como contingencia' using errcode = 'P0001';
  end if;
  if (v_res ->> 'duplicado')::boolean then -- registrar_ingreso pregunta antes de repetir: no registró nada
    return v_res;
  end if;

  -- Una clave repetida devuelve lo que ya se registró con ella: tiene que ser este mismo recibo del talonario.
  select array_agg(o.id) into v_ops from app.operacion o
  where o.org_id = v_org and o.revierte_a is null and (o.grupo_id = v_clave or o.id = (v_res ->> 'operacion_id')::uuid);
  if v_ops is null or exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ops)
                              and not (o.contingencia and o.numero_externo = v_num and o.fecha = p_fecha)) then
    raise exception 'la clave ya se usó con otros datos' using errcode = 'P0001';
  end if;
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, motivo)
  select v_org, 'operacion', v_clave::text, 'CONTINGENCIA', auth.uid(), app.rol_actual(),
         format('Talonario %s del %s: %s, %s, cobró %s', v_num, to_char(p_fecha, 'DD/MM/YYYY'), string_agg(app.recibo_texto(o.serie, o.numero), ', ' order by o.seq),
                string_agg(distinct k.nombre, ' y '), (select u.email from auth.users u where u.id = p_usuario))
  from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  where o.org_id = v_org and o.id = any (v_ops)
    and not exists (select 1 from app.audit_log l where l.org_id = v_org and l.tabla = 'operacion' and l.registro_id = v_clave::text)
  having count(*) > 0;
  return v_res;
end $$;

-- Lo registrado del talonario, para cotejarlo con las copias de papel.
create function public.contingencias(p_limite int default 100)
returns table (fecha date, talonario text, recibos text[], total numeric, moneda text, caja text, paga text, registrado timestamptz, registro text, anulado boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_limite is null or p_limite not between 1 and 500 then
    raise exception 'el límite es de 1 a 500' using errcode = 'P0001';
  end if;
  return query
  select o.fecha, o.numero_externo, array_agg(app.recibo_texto(o.serie, o.numero) order by o.seq), sum(o.total), o.moneda, string_agg(distinct k.nombre, ', '),
         max(coalesce(p.nombre, d.beneficiario)), min(o.created_at), max(u.email::text), bool_and(x.anulada)
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  left join auth.users u on u.id = o.creado_por
  cross join lateral (select exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulada) x
  where o.org_id = v_org and o.contingencia and o.revierte_a is null
  group by o.fecha, o.numero_externo, o.moneda, coalesce(o.grupo_id, o.id)
  order by min(o.seq) desc
  limit p_limite;
end $$;

revoke execute on function public.contingencia_vehiculo(date, uuid), public.registrar_contingencia(date, uuid, text, text, jsonb), public.contingencias(int) from public, anon;
grant execute on function public.contingencia_vehiculo(date, uuid), public.registrar_contingencia(date, uuid, text, text, jsonb), public.contingencias(int) to authenticated;
