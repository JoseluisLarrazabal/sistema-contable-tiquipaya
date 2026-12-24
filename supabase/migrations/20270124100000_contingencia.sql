-- CNT-01: recibos del talonario de contingencia. Si no hubo sistema, la ventanilla escribió recibos a mano; Contabilidad los registra después
-- con su fecha original, el número del talonario y la caja de quien cobró. Diseño: docs/plan-contingencia.md.
--
-- El registro usa las mismas funciones de cobro de siempre: mientras dura la llamada, app.hoy es la fecha del recibo y app.caja_propia la caja
-- de quien cobró. Así las semanas, los precios y la numeración salen como si se hubiera cobrado ese día. El ajuste app.contingencia es local a la
-- transacción y solo lo escriben las tres funciones de abajo (PostgREST no deja fijar ajustes propios).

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

-- El número del talonario, la marca y quién cobró van en la operación misma, que es inmutable. creado_por sigue siendo quien la registró.
alter table app.operacion add column cobrado_por uuid references auth.users (id);

create function app.operacion_contingencia() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.contingencia := true;
  new.numero_externo := app.contingencia() ->> 'numero';
  new.cobrado_por := (app.contingencia() ->> 'usuario')::uuid;
  return new;
end $$;
revoke execute on function app.operacion_contingencia() from public, anon, authenticated;
create trigger operacion_contingencia before insert on app.operacion
  for each row when (nullif(current_setting('app.contingencia', true), '') is not null) execute function app.operacion_contingencia();

create index operacion_talonario on app.operacion (org_id, numero_externo) where contingencia;

-- ---------------------------------------------------------------- cambios en funciones que ya existen
create function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de contingencia («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- El titular es el de la fecha del recibo: si el vehículo se transfirió o se dio de baja después del corte, el ahorro y el recibo son de quien pagó.
create function app.vigente_al_cobrar(p_desde date, p_hasta date) returns boolean
language sql stable set search_path = '' as $$
  select case when app.contingencia() is null then p_hasta is null
              else (app.contingencia() ->> 'fecha')::date between p_desde and coalesce(p_hasta, 'infinity') end
$$;
create function app.baja_al_cobrar(p_baja date) returns boolean
language sql stable set search_path = '' as $$
  select p_baja is not null and (app.contingencia() is null or p_baja < (app.contingencia() ->> 'fecha')::date)
$$;
revoke execute on function app.vigente_al_cobrar(date, date), app.baja_al_cobrar(date) from public, anon, authenticated;

do $do$
declare
  v_f regprocedure;
begin
  foreach v_f in array array(select p.oid::regprocedure from pg_proc p where p.oid in ('app.cobrar'::regproc, 'public.registrar_ingreso'::regproc, 'public.vender'::regproc)) loop
    perform pg_temp.parchar(v_f, 'and t.vigente_hasta is null;', 'and app.vigente_al_cobrar(t.vigente_desde, t.vigente_hasta);');
  end loop;
  perform pg_temp.parchar('app.cobrar'::regproc::oid::regprocedure, 'if v_veh.baja_fecha is not null then', 'if app.baja_al_cobrar(v_veh.baja_fecha) then');
  perform pg_temp.parchar('public.registrar_ingreso'::regproc::oid::regprocedure, 'if v_ve.baja_fecha is not null then', 'if app.baja_al_cobrar(v_ve.baja_fecha) then');
  perform pg_temp.parchar('public.vender'::regproc::oid::regprocedure, 'if v_ve.baja_fecha is not null then', 'if app.baja_al_cobrar(v_ve.baja_fecha) then');
end $do$;
select pg_temp.parchar('public.cobro_vehiculo(uuid)', 'and ti.vigente_hasta is null', 'and app.vigente_al_cobrar(ti.vigente_desde, ti.vigente_hasta)', 2);
select pg_temp.parchar('public.cobro_vehiculo(uuid)', 'and vp.vigente_hasta is null', 'and app.vigente_al_cobrar(vp.vigente_desde, vp.vigente_hasta)');
select pg_temp.parchar('public.cobro_vehiculo(uuid)', 'v_veh.baja_fecha is not null', 'app.baja_al_cobrar(v_veh.baja_fecha)', 2);

-- El dinero del papel ya estaba en el cajón cuando se contó: registrarlo después deja ese conteo sin valor, como un saldo de apertura.
select pg_temp.parchar('app.conteo_superado(uuid,uuid)', 'select case when r.revierte_a is null then',
  'select case when r.contingencia and r.revierte_a is null then format(''Después de este conteo se registró el recibo %s del talonario, del %s (%s): cuenta de nuevo la caja.'',
        r.numero_externo, to_char(r.fecha, ''DD/MM/YYYY''), app.recibo_texto(o.serie, o.numero))
      when r.revierte_a is null then');
select pg_temp.parchar('app.conteo_superado(uuid,uuid)', 'or r.origen = ''apertura'')', 'or r.origen = ''apertura'' or r.contingencia)');
select pg_temp.parchar('app.conteo_superado(uuid,uuid)', '(r.revierte_a is null and r.seq > c.visto and', '(r.revierte_a is null and r.seq > c.visto and (r.origen = ''apertura'' or r.fecha <= c.dia) and');

-- En el arqueo, el dinero sale a nombre de quien lo cobró, no de quien pasó el papel al sistema.
select pg_temp.parchar('app.arqueo_usuarios(uuid,uuid)', 'u.id = o.creado_por', 'u.id = coalesce(o.cobrado_por, o.creado_por)');
drop function pg_temp.parchar(regprocedure, text, text, int);

-- ---------------------------------------------------------------- lectura y registro
-- Una fecha en la que todavía se puede registrar.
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

-- Sin vehículo: si a esa fecha se le puede registrar algo. Con vehículo: lo que se le podía cobrar ese día. Leer no exige el día abierto:
-- con un cobro sin respuesta, la pantalla tiene que poder releer aunque lo hayan cerrado mientras tanto.
create function public.contingencia_vehiculo(p_fecha date, p_vehiculo uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_vehiculo is null then
    perform app.exigir_contingencia(app.org_actual(), p_fecha);
    return null;
  end if;
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > app.hoy(app.org_actual()) then
    raise exception 'La fecha del recibo no puede ser futura.' using errcode = 'P0001';
  end if;
  perform set_config('app.contingencia', jsonb_build_object('fecha', p_fecha)::text, true);
  v_res := public.cobro_vehiculo(p_vehiculo);
  perform set_config('app.contingencia', '', true);
  return v_res;
end $$;

-- Los precios de ese día: el de cada concepto y el de cada artículo en existencia.
create function public.contingencia_precios(p_fecha date) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > app.hoy(v_org) then
    raise exception 'La fecha del recibo no puede ser futura.' using errcode = 'P0001';
  end if;
  perform set_config('app.contingencia', jsonb_build_object('fecha', p_fecha)::text, true);
  v_res := jsonb_build_object(
    'conceptos', (select coalesce(jsonb_object_agg(k.codigo, t.precio), '{}') from app.concepto k
                  cross join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= p_fecha
                                      order by x.vigente_desde desc limit 1) t
                  where k.org_id = v_org and k.activo and not k.importe_libre),
    'articulos', (select coalesce(jsonb_agg(to_jsonb(a) order by a.nombre), '[]') from public.articulos_en_venta() a));
  perform set_config('app.contingencia', '', true);
  return v_res;
end $$;

-- Las operaciones que nacieron con una clave: el cobro de un vehículo las agrupa; los demás la llevan en su llave de idempotencia.
create function app.contingencia_de_clave(p_org uuid, p_clave uuid) returns uuid[]
language sql stable security definer set search_path = '' as $$
  select array_agg(o.id order by o.seq) from app.operacion o
  where o.org_id = p_org and o.revierte_a is null
    and (o.grupo_id = p_clave or o.idempotency_key in ('ahorro:' || p_clave, 'ingreso:' || p_clave, 'venta:' || p_clave))
$$;
revoke execute on function app.contingencia_de_clave(uuid, uuid) from public, anon, authenticated;

-- p_funcion y p_args: la función de cobro y sus argumentos, tal como los manda la pantalla normal. Devuelve lo que ella devuelve.
create function public.registrar_contingencia(p_fecha date, p_usuario uuid, p_numero text, p_funcion text, p_args jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_num text := regexp_replace(upper(btrim(p_numero)), '^0+(?=[0-9])', ''); -- 0012 y 12 son el mismo recibo
  v_clave uuid;
  v_ref text;
  v_ops uuid[];
  v_previas uuid[]; -- lo ya registrado con esta clave: el envío es un reintento
  v_o app.operacion;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if v_num is null or v_num !~ '^[A-Z0-9-]{1,20}$' then
    raise exception 'Escribe el número del recibo del talonario (hasta 20 letras, números o guiones).' using errcode = 'P0001';
  end if;
  if not coalesce(pg_input_is_valid(p_args ->> 'p_clave', 'uuid'), false) then
    raise exception 'la clave es obligatoria' using errcode = 'P0001';
  end if;
  v_clave := (p_args ->> 'p_clave')::uuid;

  -- Un número del talonario, un cobro. Dos puestos con el mismo número se esperan aquí, antes de cualquier otro candado.
  perform pg_advisory_xact_lock(hashtextextended('talonario:' || v_org::text || ':' || v_num, 0));
  v_previas := app.contingencia_de_clave(v_org, v_clave);
  if v_previas is not null then
    -- Reintento: devuelve lo registrado, aunque mientras tanto hayan cerrado el día. Con otro número u otra fecha, dice con cuál quedó.
    select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_previas[1];
    if not v_o.contingencia then
      raise exception 'la clave ya se usó con otros datos' using errcode = 'P0001';
    end if;
    if (v_o.numero_externo, v_o.fecha, v_o.cobrado_por) is distinct from (v_num, p_fecha, p_usuario) then
      raise exception 'Este cobro ya está registrado con el recibo % del talonario, del % (%).', v_o.numero_externo, to_char(v_o.fecha, 'DD/MM/YYYY'),
        app.recibo_texto(v_o.serie, v_o.numero) using errcode = 'P0001';
    end if;
  else
    if not exists (select 1 from app.usuario_rol r where r.org_id = v_org and r.user_id = p_usuario and r.activo) then
      raise exception 'Elige quién cobró: tiene que ser un usuario activo.' using errcode = 'P0001';
    end if;
    perform app.exigir_contingencia(v_org, p_fecha);
    select app.recibo_texto(o.serie, o.numero) into v_ref from app.operacion o
    where o.org_id = v_org and o.contingencia and o.numero_externo = v_num and o.revierte_a is null
      and not exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = o.id)
    limit 1;
    if found then
      raise exception 'El recibo % del talonario ya está registrado (%).', v_num, v_ref using errcode = 'P0001';
    end if;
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

  v_ops := app.contingencia_de_clave(v_org, v_clave);
  if v_previas is not null then
    if v_ops <> v_previas then -- la misma clave con otra función de cobro
      raise exception 'la clave ya se usó con otros datos' using errcode = 'P0001';
    end if;
    return v_res;
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ops)
             and (not o.contingencia or (o.numero_externo, o.fecha, o.cobrado_por) is distinct from (v_num, p_fecha, p_usuario))) then
    raise exception 'la clave ya se usó con otros datos' using errcode = 'P0001'; -- otro envío con la misma clave se confirmó mientras este esperaba
  end if;
  -- Un ajuste de arqueo posterior se calculó sin este papel: su sobrante es este mismo dinero, y quedaría dos veces en la caja.
  select app.recibo_texto(j.serie, j.numero) into v_ref
  from app.operacion o join app.operacion j on j.org_id = o.org_id and j.caja_id = o.caja_id and j.origen = 'arqueo_ajuste' and j.revierte_a is null and j.fecha >= p_fecha
  where o.org_id = v_org and o.id = any (v_ops) and not exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = j.id)
  order by j.seq limit 1;
  if found then
    raise exception 'La caja ya tiene un ajuste de arqueo (%) hecho sin este recibo. Anula el ajuste, registra los recibos del talonario y vuelve a contar.', v_ref using errcode = 'P0001';
  end if;
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, motivo)
  select v_org, 'operacion', v_clave::text, 'CONTINGENCIA', auth.uid(), app.rol_actual(),
         format('Talonario %s del %s: %s, %s, cobró %s', v_num, to_char(p_fecha, 'DD/MM/YYYY'), string_agg(app.recibo_texto(o.serie, o.numero), ', ' order by o.seq),
                string_agg(distinct k.nombre, ' y '), (select u.email from auth.users u where u.id = p_usuario))
  from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  where o.org_id = v_org and o.id = any (v_ops);
  return v_res;
end $$;

-- Lo registrado del talonario, para cotejarlo con las copias de papel.
create function public.contingencias(p_limite int default 100)
returns table (fecha date, talonario text, recibos text[], total numeric, moneda text, caja text, cobro text, paga text, registrado timestamptz, registro text, anulado boolean)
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
         max(q.email::text), max(coalesce(p.nombre, d.beneficiario)), min(o.created_at), max(u.email::text), bool_and(x.anulada)
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  left join auth.users u on u.id = o.creado_por
  left join auth.users q on q.id = o.cobrado_por
  cross join lateral (select exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulada) x
  where o.org_id = v_org and o.contingencia and o.revierte_a is null
  group by o.fecha, o.numero_externo, o.moneda, coalesce(o.grupo_id, o.id)
  order by min(o.seq) desc
  limit p_limite;
end $$;

revoke execute on function public.contingencia_vehiculo(date, uuid), public.contingencia_precios(date), public.registrar_contingencia(date, uuid, text, text, jsonb), public.contingencias(int) from public, anon;
grant execute on function public.contingencia_vehiculo(date, uuid), public.contingencia_precios(date), public.registrar_contingencia(date, uuid, text, text, jsonb), public.contingencias(int) to authenticated;
