-- AHO-03: devolución de ahorros. La ordinaria la hace la secretaria en la campaña que fija la dirigencia; la anticipada (venta de la línea o
-- salud, con carta), Contabilidad. Baja lo que se debe al socio: no es un gasto. Diseño: docs/plan-devolucion-ahorros.md.

create function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de devolución de ahorros («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- la campaña
create table app.campana_ahorro (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null default app.org_actual() references app.org (id),
  gestion int not null generated always as (extract(year from desde)::int) stored,
  desde date not null check (desde between date '2000-01-01' and date '2200-12-31'),
  hasta date not null check (hasta between desde and desde + 60),
  comunicado text not null check (comunicado = btrim(comunicado) and length(comunicado) between 3 and 200),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now()
);
create index campana_ahorro_org on app.campana_ahorro (org_id, desde);
alter table app.campana_ahorro enable row level security;
revoke all on app.campana_ahorro from public, anon, authenticated;
grant select on app.campana_ahorro to authenticated;
create policy campana_ahorro_select on app.campana_ahorro for select to authenticated using (org_id = app.org_actual() and app.rol_actual() <> 'AUX');
comment on table app.campana_ahorro is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Campaña de devolución de ahorros","registro":["gestion"]}';
select app.auditar_tabla('app.campana_ahorro');

-- Mientras una no terminó, guardar mueve sus fechas, aunque pasen al año siguiente: nunca quedan dos abiertas. También si se corrige una terminada
-- con fechas que la pisan. Todo queda en la bitácora.
create function public.guardar_campana_ahorro(p_desde date, p_hasta date, p_comunicado text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_com text := btrim(p_comunicado);
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_desde is null or p_hasta is null or p_desde not between date '2000-01-01' and date '2200-12-31' or p_hasta < p_desde then
    raise exception 'Indica desde y hasta qué día se devuelve el ahorro; el último no puede ser anterior al primero.' using errcode = 'P0001';
  end if;
  if p_hasta > p_desde + 60 then
    raise exception 'La campaña dura como mucho 60 días: revisa las fechas.' using errcode = 'P0001';
  end if;
  if v_com is null or length(v_com) not between 3 and 200 or v_com ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'Escribe el comunicado de la dirigencia que fija las fechas (de 3 a 200 caracteres).' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('campana_ahorro:' || v_org::text, 0));
  select c.id into v_id from app.campana_ahorro c
  where c.org_id = v_org and (c.hasta >= app.hoy(v_org) or (c.desde <= p_hasta and c.hasta >= p_desde)) order by c.desde desc limit 1;
  if found then
    update app.campana_ahorro c set desde = p_desde, hasta = p_hasta, comunicado = v_com
    where c.id = v_id and (c.desde, c.hasta, c.comunicado) is distinct from (p_desde, p_hasta, v_com);
  else
    insert into app.campana_ahorro (org_id, desde, hasta, comunicado) values (v_org, p_desde, p_hasta, v_com);
  end if;
end $$;

-- ---------------------------------------------------------------- a nadie se le devuelve más de lo que ahorró (VAL-02)
create function app.ahorro_saldo(p_org uuid, p_persona uuid, p_moneda text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(m.delta), 0)::numeric(18, 2)
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro' and k.moneda = p_moneda
  join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
  where o.org_id = p_org and o.persona_id = p_persona
$$;
revoke execute on function app.ahorro_saldo(uuid, uuid, text) from public, anon, authenticated;

-- Vale para la devolución y para anular un ahorro que ya se devolvió. El candado se toma después de las series y antes del asiento: quien resta
-- ahorro espera al que ya empezó y ve lo suyo. Es uno por sindicato y no por socio: anular una carga resta el de muchos socios, y con uno por cada
-- uno se cruzaría con una devolución. Por su nombre corre antes que operacion_saldo: primero el socio, después la caja.
create function app.operacion_ahorro_saldo() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_saldo numeric;
begin
  if not exists (select 1 from app.caja k where k.org_id = new.org_id and k.id = new.caja_id and k.tipo = 'ahorro') then
    return null;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ahorro:' || new.org_id::text, 0));
  v_saldo := app.ahorro_saldo(new.org_id, new.persona_id, new.moneda);
  if v_saldo < 0 then
    if new.revierte_a is not null then
      raise exception 'Ese ahorro ya se devolvió al socio: anula primero la devolución.' using errcode = 'P0001';
    end if;
    raise exception 'El socio tiene ahorrado % % y no se le puede devolver más.', case new.moneda when 'BOB' then 'Bs' else 'USD' end,
      to_char(v_saldo + new.total, 'FM999999999999990.00') using errcode = 'P0001';
  end if;
  return null;
end $$;
revoke execute on function app.operacion_ahorro_saldo() from public, anon, authenticated;
create trigger operacion_ahorro_saldo after insert on app.operacion
  for each row when (new.persona_id is not null and (new.sentido = 'salida') = (new.revierte_a is null)) execute function app.operacion_ahorro_saldo();

-- ---------------------------------------------------------------- registrar
create function public.registrar_devolucion_ahorro(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_perm text[] := array['persona_id', 'importe', 'moneda', 'tipo', 'motivo', 'carta'];
  v_k text;
  v_key text;
  v_importe numeric;
  v_moneda text;
  v_sim text;
  v_pers uuid;
  v_tipo text;
  v_motivo text;
  v_carta text;
  v_hoy date;
  v_camp app.campana_ahorro;
  v_nombre text;
  v_caja app.caja;
  v_conc app.concepto;
  v_saldo numeric;
  v_tc numeric;
  v_prev app.operacion;
  v_id uuid;
  v_cta text;
  v_r app.operacion;
begin
  perform app.exigir_rol('CON', 'ADM', 'SEC');
  v_rol := app.rol_actual();
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'Los datos de la devolución deben ser un objeto.' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'El formulario envió un dato que no se reconoce (%). Recarga la página y vuelve a intentar.', v_k using errcode = 'P0001';
  end loop;
  foreach v_k in array array['persona_id', 'moneda', 'tipo', 'motivo', 'carta'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) not in ('string', 'null') then
      raise exception '% inválido.', v_k using errcode = 'P0001';
    end if;
  end loop;
  if p_datos ->> 'persona_id' is null or not pg_input_is_valid(p_datos ->> 'persona_id', 'uuid') then
    raise exception 'Elige al socio.' using errcode = 'P0001';
  end if;
  v_pers := (p_datos ->> 'persona_id')::uuid;
  v_moneda := p_datos ->> 'moneda';
  if v_moneda is null or v_moneda not in ('BOB', 'USD') then
    raise exception 'Elige la moneda del ahorro: bolivianos o dólares.' using errcode = 'P0001';
  end if;
  v_sim := case v_moneda when 'BOB' then 'Bs' else 'USD' end;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe < 0.10 or v_importe > 999999.99 then
    raise exception 'El importe de la devolución va de 0,10 a 999.999,99: el recibo lo escribe en letras.' using errcode = 'P0001';
  end if;
  v_tipo := p_datos ->> 'tipo';
  if v_tipo is null or v_tipo not in ('ordinaria', 'anticipada') then
    raise exception 'Elige el tipo de devolución: ordinaria o anticipada.' using errcode = 'P0001';
  end if;
  if v_tipo = 'anticipada' then
    if v_rol <> 'CON' then
      raise exception 'Tu rol no registra devoluciones anticipadas: las hace Contabilidad.' using errcode = '42501';
    end if;
    v_motivo := case p_datos ->> 'motivo' when 'venta_linea' then 'venta de la línea' when 'salud' then 'emergencia de salud' end;
    v_carta := btrim(p_datos ->> 'carta');
    if v_motivo is null then
      raise exception 'La devolución anticipada solo procede por venta de la línea o por emergencia de salud.' using errcode = 'P0001';
    end if;
    if v_carta is null or length(v_carta) not between 3 and 200 or v_carta ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
      raise exception 'Escribe la fecha o el número de la carta del socio (de 3 a 200 caracteres).' using errcode = 'P0001';
    end if;
  elsif p_datos ->> 'motivo' is not null or p_datos ->> 'carta' is not null then
    raise exception 'El motivo y la carta son de la devolución anticipada.' using errcode = 'P0001';
  end if;

  -- 0) Clave: la misma familia que el ahorro, así ahorro_por_clave también responde por ella.
  v_key := 'ahorro:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_prev from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    if v_prev.creado_por is distinct from auth.uid() or v_prev.persona_id is distinct from v_pers or v_prev.sentido <> 'salida'
       or v_prev.total <> v_importe or v_prev.moneda <> v_moneda then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return jsonb_build_object('operacion_id', v_prev.id, 'serie', v_prev.serie, 'numero', v_prev.numero, 'total', v_prev.total, 'moneda', v_prev.moneda,
      'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_prev.id));
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  if v_tipo = 'ordinaria' then
    select * into v_camp from app.campana_ahorro c where c.org_id = v_org and v_hoy between c.desde and c.hasta order by c.desde desc limit 1;
    if not found then
      raise exception 'Hoy no hay campaña de devolución de ahorros. Contabilidad pone las fechas del comunicado en esta misma pantalla.' using errcode = 'P0001';
    end if;
  end if;
  select p.nombre into v_nombre from app.persona p where p.org_id = v_org and p.id = v_pers;
  if not found then
    raise exception 'Socio no encontrado.' using errcode = 'P0002';
  end if;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.uso = 'ahorro';
  if not found then
    raise exception 'Falta configurar el concepto de ahorro (uso «ahorro»).' using errcode = 'P0001';
  end if;
  if v_rol <> 'SEC' and not (v_rol = any (v_conc.roles_habilitados)) then
    raise exception 'Tu rol no está habilitado para el concepto %.', v_conc.codigo using errcode = '42501';
  end if;
  select * into v_caja from app.caja k where k.id = (select app.caja_de(v_org, 'ahorro', v_moneda)) for update;
  if not found then
    raise exception 'Falta configurar la caja de ahorro en %.', case v_moneda when 'BOB' then 'bolivianos' else 'dólares' end using errcode = 'P0001';
  end if;
  v_saldo := app.ahorro_saldo(v_org, v_pers, v_moneda); -- el tope lo garantiza operacion_ahorro_saldo; aquí, la regla de quién devuelve una parte
  if v_rol = 'SEC' and v_importe < v_saldo then
    raise exception 'El socio tiene ahorrado % %: se devuelve completo. Una parte la autoriza y la registra Contabilidad.', v_sim, to_char(v_saldo, 'FM999999999999990.00') using errcode = 'P0001';
  end if;
  if v_saldo - v_importe between 0.01 and 0.09 then
    raise exception 'Quedarían % % sin poder devolverse: devuelve % o deja al menos 0,10.', v_sim, to_char(v_saldo - v_importe, 'FM990.00'), to_char(v_saldo, 'FM999999999999990.00') using errcode = 'P0001';
  end if;
  if v_importe <= v_saldo and (select coalesce(sum(m.delta), 0) from app.caja_movimiento m where m.org_id = v_org and m.caja_id = v_caja.id) < v_importe then
    raise exception 'En la caja % no alcanza el dinero para esta devolución. Trae el ahorro del banco o de otra caja con un traspaso y vuelve a intentar.', v_caja.nombre using errcode = 'P0001';
  end if;
  if v_moneda = 'USD' then
    v_tc := app.tc_del_dia(v_org, v_hoy);
  end if;
  v_id := app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object(
    'idempotency_key', v_key, 'sentido', 'salida', 'caja', v_caja.codigo, 'persona_id', v_pers, 'tc', v_tc,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', v_conc.codigo, 'cantidad', 1, 'importe', v_importe)))));
  -- El dinero no sale si la cuenta que baja no es la que tiene el ahorro de ese socio: por cualquier camino que haya cambiado la cuenta (otra fecha,
  -- otra moneda, otro concepto), una quedaría debiendo lo ya pagado y la otra al revés.
  if not exists (select 1 from app.asiento a where a.org_id = v_org and a.operacion_id = v_id) then
    raise exception 'La devolución no se puede contabilizar (%). Contabilidad tiene que volver a guardar la cuenta del ahorro en Configuración.',
      (select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_id) using errcode = 'P0001';
  end if;
  select c.codigo into v_cta from app.asiento a
  join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id and l.debe > 0
  join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where a.org_id = v_org and a.operacion_id = v_id
    and (select sum(sign(x.haber - x.debe) * case v_moneda when 'USD' then coalesce(x.importe_me, 0) else x.haber + x.debe end) from app.asiento_linea x
         where x.org_id = v_org and x.cuenta_id = l.cuenta_id and x.persona_id is not distinct from l.persona_id) < 0 limit 1;
  if found then
    raise exception 'El ahorro de este socio no está completo en la cuenta %, que es la que bajaría. Contabilidad tiene que revisar la cuenta del ahorro en Configuración y lo que esté sin contabilizar.', v_cta using errcode = 'P0001';
  end if;
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_id, v_nombre,
          case v_tipo when 'ordinaria' then 'Devolución de ahorros, campaña ' || v_camp.gestion else 'Devolución anticipada de ahorros por ' || v_motivo end,
          case v_tipo when 'ordinaria' then v_camp.comunicado else 'Carta: ' || v_carta end);
  select * into v_r from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_r.id, 'serie', v_r.serie, 'numero', v_r.numero, 'total', v_r.total, 'moneda', v_r.moneda, 'anulado', false);
end $$;

-- ---------------------------------------------------------------- la lista de la campaña
-- Todo en un objeto: la API corta las listas en 1000 filas y aquí faltarían socios sin aviso.
create function public.devolucion_ahorros() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_c app.campana_ahorro;
begin
  perform app.exigir_rol('ADM', 'CON', 'SEC', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  -- La que está abierta; si no, la próxima; si no, la última.
  select * into v_c from app.campana_ahorro c where c.org_id = v_org order by c.hasta < v_hoy, abs(c.desde - v_hoy) limit 1;
  return (
    with mov as (
      select o.id, o.fecha, o.seq, o.serie, o.numero, o.persona_id, o.sentido, k.moneda, o.total, m.delta, o.revierte_a,
             exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado
      from app.operacion o
      join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
      join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
      where o.org_id = v_org and o.persona_id is not null),
    hechas as (select * from mov where sentido = 'salida' and revierte_a is null)
    select jsonb_build_object(
      'hoy', v_hoy,
      'campana', case when v_c.id is not null then jsonb_build_object('desde', v_c.desde, 'hasta', v_c.hasta, 'comunicado', v_c.comunicado,
                                                                   'abierta', v_hoy between v_c.desde and v_c.hasta) end,
      'socios', coalesce((select jsonb_agg(jsonb_build_object('persona_id', s.persona_id, 'persona', p.nombre, 'codigo', p.codigo, 'moneda', s.moneda, 'saldo', s.saldo)
                                           order by p.nombre, p.id, s.moneda)
                          from (select persona_id, moneda, sum(delta) as saldo from mov group by persona_id, moneda having sum(delta) > 0) s
                          join app.persona p on p.org_id = v_org and p.id = s.persona_id), '[]'::jsonb),
      'devuelto', coalesce((select jsonb_agg(jsonb_build_object('moneda', d.moneda, 'total', d.total, 'cantidad', d.n) order by d.moneda)
                            from (select moneda, sum(total) as total, count(*) as n from hechas
                                  where not anulado and fecha between v_c.desde and v_c.hasta group by moneda) d), '[]'::jsonb),
      'hechas', coalesce((select jsonb_agg(jsonb_build_object('operacion_id', h.id, 'fecha', h.fecha, 'serie', h.serie, 'numero', h.numero, 'persona', p.nombre,
                                             'moneda', h.moneda, 'total', h.total, 'glosa', d.glosa, 'anulado', h.anulado) order by h.seq desc)
                          from (select * from hechas order by seq desc limit 100) h
                          join app.persona p on p.org_id = v_org and p.id = h.persona_id
                          left join app.operacion_detalle d on d.org_id = v_org and d.operacion_id = h.id), '[]'::jsonb)));
end $$;

-- ---------------------------------------------------------------- asiento y recibo
-- La cuenta del ahorro vale para los dos lados: al guardarla se crea también la regla de la devolución, con el Debe y el Haber invertidos.
select pg_temp.parchar('public.guardar_regla_simple(text,text,boolean,boolean,jsonb,date,boolean)',
  'v_id := public.guardar_regla(p_concepto, v_sentido, v_moneda, p_vigente_desde, v_lineas);',
  'v_id := public.guardar_regla(p_concepto, v_sentido, v_moneda, p_vigente_desde, v_lineas);
  if v_k.naturaleza = ''ahorro'' then
    perform public.guardar_regla(p_concepto, ''salida'', v_moneda, p_vigente_desde,
      jsonb_build_array(v_cuenta || ''{"lado":"debe"}'', jsonb_build_object(''lado'', ''haber'', ''caja'', ''origen'', ''importe'', ''total'')));
  end if;');

-- Con ahorro por devolver, su cuenta no cambia: lo ahorrado quedaría en una y la devolución bajaría la otra. Es el aviso temprano en el camino normal;
-- registrar_devolucion_ahorro lo comprueba siempre. Si la cuenta ya no existe en el plan
-- que rige desde esa fecha, el cambio de plan trasladó el saldo y sí hay que poner la nueva.
create function app.ahorro_cuenta_fija(p_concepto uuid, p_moneda text, p_desde date, p_lineas jsonb) returns void
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_ant text;
begin
  if not exists (select 1 from app.concepto k where k.org_id = v_org and k.id = p_concepto and k.uso = 'ahorro') then
    return;
  end if;
  select l.cuenta_codigo into v_ant from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.cuenta_codigo is not null
  where r.org_id = v_org and r.concepto_id = p_concepto and r.sentido = 'entrada' and r.moneda is not distinct from p_moneda
    and r.reemplazada_en is null and r.vigente_desde <= p_desde order by r.vigente_desde desc limit 1;
  if v_ant is null or exists (select 1 from jsonb_array_elements(p_lineas) x where x ->> 'cuenta' = v_ant)
     or not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(p_desde) and c.codigo = v_ant and c.imputable and c.activa) then
    return;
  end if;
  if exists (select 1 from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro' and k.moneda = coalesce(p_moneda, 'BOB')
             join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
             where o.org_id = v_org and o.persona_id is not null group by o.persona_id having sum(m.delta) > 0) then
    raise exception 'Hay ahorro por devolver en la cuenta %: si la cambias, ese saldo queda partido entre dos cuentas.', v_ant using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.ahorro_cuenta_fija(uuid, text, date, jsonb) from public, anon, authenticated;
select pg_temp.parchar('public.guardar_regla(text,text,text,date,jsonb)', '  select r.id into v_regla from app.regla_contable r
  where', '  perform app.ahorro_cuenta_fija(v_k, p_moneda, p_vigente_desde, p_lineas);

  select r.id into v_regla from app.regla_contable r
  where');

-- Anular una carga de saldos: resta el ahorro de varios socios y hace un asiento por fila. Las series y el candado del ahorro van antes, en el
-- orden de todos; si no, tendría la serie de asientos mientras espera a una devolución que la necesita.
select pg_temp.parchar('public.anular_apertura(uuid,text)', '  -- Lo cargado no se puede sacar si ya se usó.', '  perform 1 from app.serie s where s.org_id = v_org and s.codigo in (select o.serie from app.operacion o where o.org_id = v_org and o.grupo_id = p_id)
  order by s.codigo for update;
  perform pg_advisory_xact_lock(hashtextextended(''ahorro:'' || v_org::text, 0));

  -- Lo cargado no se puede sacar si ya se usó.');
-- El ahorro de un socio se cuenta en todas las cajas de esa moneda: se le puede devolver desde una distinta de la que lo recibió.
select pg_temp.parchar('public.anular_apertura(uuid,text)', 'select distinct o.caja_id, o.persona_id from', 'select distinct k.moneda, o.persona_id from');
select pg_temp.parchar('public.anular_apertura(uuid,text)', 'm.caja_id = c.caja_id and o.persona_id = c.persona_id',
  'm.caja_id in (select k.id from app.caja k where k.org_id = v_org and k.tipo = ''ahorro'' and k.moneda = c.moneda) and o.persona_id = c.persona_id');

-- El recibo de la devolución usa el comprobante de egreso (beneficiario, glosa, respaldo y firmas), con su número AH. SEC imprime las suyas.
select pg_temp.parchar('public.imprimir_recibos(uuid[])', '(o.sentido <> ''entrada'' or not case app.rol_actual()', '((o.sentido <> ''entrada'' and app.rol_actual() <> ''SEC'') or not case app.rol_actual()');
select pg_temp.parchar('public.imprimir_recibos(uuid[])', 'o.id = any (v_ids) and o.serie = ''EG''', 'o.id = any (v_ids) and (o.serie = ''EG'' or (o.serie = ''AH'' and o.sentido = ''salida''))');
select pg_temp.parchar('public.imprimir_recibos(uuid[])', '|| case when o.serie = ''EG'' then', '|| case when o.serie = ''EG'' or (o.serie = ''AH'' and o.sentido = ''salida'') then');
drop function pg_temp.parchar(regprocedure, text, text, int);

revoke execute on function public.guardar_campana_ahorro(date, date, text), public.registrar_devolucion_ahorro(text, jsonb), public.devolucion_ahorros() from public, anon;
grant execute on function public.guardar_campana_ahorro(date, date, text), public.registrar_devolucion_ahorro(text, jsonb), public.devolucion_ahorros() to authenticated;
