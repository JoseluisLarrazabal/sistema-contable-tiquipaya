-- ROL-02 y ARQ-01 a ARQ-05: anulación de recibos y arqueo de caja. Solo base de datos.
-- Orden de bloqueos de la anulación (el mismo de anular_operacion y contabilizar_pendientes): plan (compartido) -> periodo ->
-- operaciones originales por id -> cajas por id -> series por código -> (anulaciones, la más nueva primero) -> asientos.
-- El arqueo solo toma la clave de idempotencia y la caja: nunca el plan ni el periodo, porque no registra nada contable.

-- ---------------------------------------------------------------- orden de registro por caja
-- Los cortes del arqueo («lo movido desde el corte anterior») necesitan un orden que coincida con el orden en que las operaciones
-- toman la caja. created_at no sirve (es la hora de inicio de la transacción, no de su turno) y txid no sobrevive a una restauración
-- de pg_dump. seq se asigna dentro de operacion_validar, que ya bloqueó las cajas: en una caja, mayor seq = registrado después.
create sequence app.operacion_seq;
-- Las filas existentes reciben su número al reescribir la tabla (no dispara los triggers de inmutabilidad).
alter table app.operacion add column seq bigint not null default nextval('app.operacion_seq');
alter table app.operacion alter column seq drop default;
create index operacion_caja_seq on app.operacion (org_id, caja_id, seq);
create index operacion_caja_destino_seq on app.operacion (org_id, caja_destino_id, seq) where caja_destino_id is not null;

-- El nombre va después de operacion_validar (orden alfabético de los BEFORE INSERT): la caja ya está bloqueada.
create function app.operacion_seq() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  new.seq := nextval('app.operacion_seq');
  return new;
end $$;
revoke execute on function app.operacion_seq() from public, anon, authenticated;
create trigger operacion_z_seq before insert on app.operacion for each row execute function app.operacion_seq();

-- ---------------------------------------------------------------- cortes válidos (un solo lugar)
-- Billetes y monedas que se cuentan, de mayor a menor. La pantalla los recibe de arqueo_datos.
create function app.cortes_arqueo(p_moneda text) returns numeric[]
language sql immutable set search_path = ''
as $$
  select case p_moneda
    when 'BOB' then array[200, 100, 50, 20, 10, 5, 2, 1, 0.5, 0.2, 0.1]::numeric[]
    when 'USD' then array[100, 50, 20, 10, 5, 2, 1]::numeric[]
  end
$$;
revoke execute on function app.cortes_arqueo(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- tablas
-- Un conteo guardado: lo contado, lo esperado en ese momento y la ventana de operaciones que lo explica (desde_seq, hasta_seq].
create table app.arqueo_conteo (
  id uuid primary key default gen_random_uuid(),
  n bigint generated always as identity, -- orden de registro (se asigna con la caja ya bloqueada)
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  moneda text not null check (moneda in ('BOB', 'USD')),
  clave text not null check (btrim(clave) <> '' and length(clave) <= 80),
  huella text not null,
  detalle jsonb not null check (jsonb_typeof(detalle) = 'array'), -- [{corte, cantidad}], de mayor a menor, sin cantidades en cero
  contado numeric(18, 2) not null check (contado >= 0),
  esperado numeric(18, 2) not null,
  diferencia numeric(18, 2) not null, -- contado - esperado: negativa = faltan
  saldo_inicial numeric(18, 2) not null, -- saldo de la caja en el último arqueo cerrado
  desde_seq bigint not null,
  hasta_seq bigint not null,
  fecha date not null check (isfinite(fecha)),
  creado_por uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  check (diferencia = contado - esperado),
  check (hasta_seq >= desde_seq),
  unique (org_id, clave),
  unique (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id)
);
create index arqueo_conteo_caja on app.arqueo_conteo (org_id, caja_id, n desc);

-- El cierre de un arqueo: apunta al conteo que se acepta. Con diferencia exige justificación.
create table app.arqueo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  conteo_id uuid not null,
  justificacion text check (justificacion is null or (btrim(justificacion) <> '' and length(justificacion) <= 500
    and justificacion !~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]')),
  cerrado_por uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, conteo_id),
  unique (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id),
  foreign key (org_id, conteo_id) references app.arqueo_conteo (org_id, id)
);
create index arqueo_caja on app.arqueo (org_id, caja_id, created_at desc);

-- Solo se cierra el último conteo de la caja, y con diferencia hace falta la justificación (también por SQL directo).
create function app.arqueo_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_c app.arqueo_conteo;
begin
  select * into v_c from app.arqueo_conteo c where c.org_id = new.org_id and c.id = new.conteo_id;
  if not found or v_c.caja_id <> new.caja_id then
    raise exception 'el conteo no es de esta caja' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.arqueo_conteo c where c.org_id = new.org_id and c.caja_id = new.caja_id and c.n > v_c.n) then
    raise exception 'hay un conteo más reciente: cierra ese' using errcode = 'P0001';
  end if;
  if v_c.diferencia <> 0 and new.justificacion is null then
    raise exception 'un arqueo con diferencia se cierra con una justificación' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.arqueo_validar() from public, anon, authenticated;
create trigger arqueo_validar before insert on app.arqueo for each row execute function app.arqueo_validar();

create function app.arqueo_inmutable() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  raise exception 'los arqueos no se modifican: se hace un conteo nuevo' using errcode = 'P0001';
end $$;
revoke execute on function app.arqueo_inmutable() from public, anon, authenticated;
create trigger inmutable before update or delete on app.arqueo_conteo for each row execute function app.arqueo_inmutable();
create trigger inmutable_truncar before truncate on app.arqueo_conteo for each statement execute function app.arqueo_inmutable();
create trigger inmutable before update or delete on app.arqueo for each row execute function app.arqueo_inmutable();
create trigger inmutable_truncar before truncate on app.arqueo for each statement execute function app.arqueo_inmutable();
alter table app.arqueo_conteo enable always trigger inmutable;
alter table app.arqueo_conteo enable always trigger inmutable_truncar;
alter table app.arqueo enable always trigger inmutable;
alter table app.arqueo enable always trigger inmutable_truncar;
select app.auditar_tabla('app.arqueo_conteo');
select app.auditar_tabla('app.arqueo');

alter table app.arqueo_conteo enable row level security;
alter table app.arqueo enable row level security;
grant select on app.arqueo_conteo, app.arqueo to authenticated;
create policy arqueo_conteo_select on app.arqueo_conteo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy arqueo_select on app.arqueo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- ---------------------------------------------------------------- lectura de un conteo
-- Movimiento por usuario en la ventana (desde, hasta] de una caja: lo que cada persona sumó o restó. Una anulación resta
-- (es una salida de quien anuló). Siempre sale de operaciones inmutables, así que el mismo conteo da siempre lo mismo.
create function app.arqueo_usuarios(p_org uuid, p_caja uuid, p_desde bigint, p_hasta bigint) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('usuario', t.email, 'entradas', t.entradas, 'salidas', t.salidas, 'neto', t.neto,
                                               'operaciones', t.n, 'anulaciones', t.anulaciones) order by t.email), '[]'::jsonb)
  from (
    select coalesce(u.email::text, '(sin usuario)') as email,
           coalesce(sum(m.delta) filter (where m.delta > 0), 0)::numeric(18, 2) as entradas,
           (-coalesce(sum(m.delta) filter (where m.delta < 0), 0))::numeric(18, 2) as salidas,
           sum(m.delta)::numeric(18, 2) as neto, count(*) as n, count(*) filter (where m.revierte_a is not null) as anulaciones
    from app.caja_movimiento m
    join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
    left join auth.users u on u.id = o.creado_por
    where m.org_id = p_org and m.caja_id = p_caja and o.seq > p_desde and o.seq <= p_hasta
    group by coalesce(u.email::text, '(sin usuario)')) t
$$;
revoke execute on function app.arqueo_usuarios(uuid, uuid, bigint, bigint) from public, anon, authenticated;

-- Todo lo de un conteo para pantalla e impresión. Estado: cerrado, pendiente (el último sin cerrar) o recontado (hay uno más nuevo).
create function app.arqueo_conteo_json(p_org uuid, p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'conteo_id', c.id, 'caja_id', k.id, 'caja_codigo', k.codigo, 'caja_nombre', k.nombre, 'moneda', c.moneda,
    'org_nombre', g.nombre, 'fecha', c.fecha, 'hora', to_char(c.created_at at time zone g.zona_horaria, 'HH24:MI'),
    'usuario', (select u.email::text from auth.users u where u.id = c.creado_por),
    'cortes', c.detalle, 'contado', c.contado, 'esperado', c.esperado, 'diferencia', c.diferencia, 'saldo_inicial', c.saldo_inicial,
    'usuarios', app.arqueo_usuarios(c.org_id, c.caja_id, c.desde_seq, c.hasta_seq),
    'estado', case when a.id is not null then 'cerrado'
                   when exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n) then 'recontado'
                   else 'pendiente' end,
    'cierre', case when a.id is not null then jsonb_build_object('justificacion', a.justificacion, 'cerrado_por',
        (select u.email::text from auth.users u where u.id = a.cerrado_por),
        'fecha', (a.created_at at time zone g.zona_horaria)::date, 'hora', to_char(a.created_at at time zone g.zona_horaria, 'HH24:MI')) end)
  from app.arqueo_conteo c
  join app.caja k on k.org_id = c.org_id and k.id = c.caja_id
  join app.org g on g.id = c.org_id
  left join app.arqueo a on a.org_id = c.org_id and a.conteo_id = c.id
  where c.org_id = p_org and c.id = p_id
$$;
revoke execute on function app.arqueo_conteo_json(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- RPC: arqueo
-- Datos para empezar a contar una caja. No muestra el esperado: se cuenta a ciegas y la diferencia aparece al guardar.
-- pendiente: el último conteo si aún no se cerró (para retomar la pantalla); ultimo: el último arqueo cerrado.
create function public.arqueo_datos(p_caja uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k app.caja;
  v_pend uuid;
  v_ult uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_k from app.caja k where k.org_id = v_org and k.id = p_caja;
  if not found then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  select c.id into v_pend from app.arqueo_conteo c
  where c.org_id = v_org and c.caja_id = p_caja and not exists (select 1 from app.arqueo a where a.org_id = c.org_id and a.conteo_id = c.id)
    and not exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n)
  order by c.n desc limit 1;
  select a.conteo_id into v_ult from app.arqueo a where a.org_id = v_org and a.caja_id = p_caja order by a.created_at desc, a.id limit 1;
  return jsonb_build_object(
    'caja', jsonb_build_object('id', v_k.id, 'codigo', v_k.codigo, 'nombre', v_k.nombre, 'tipo', v_k.tipo, 'moneda', v_k.moneda),
    'cortes', to_jsonb(app.cortes_arqueo(v_k.moneda)),
    'pendiente', case when v_pend is not null then app.arqueo_conteo_json(v_org, v_pend) end,
    'ultimo', case when v_ult is not null then app.arqueo_conteo_json(v_org, v_ult) end);
end $$;

-- Guarda un conteo. p_cortes: {"200": 3, "0.5": 2} = cantidad de billetes o monedas por corte (los cortes salen de arqueo_datos).
-- El esperado es el saldo de la caja con la caja bloqueada: lo registrado después entra en el corte siguiente. Repetir la clave con
-- los mismos datos y el mismo usuario devuelve el mismo conteo.
create function public.registrar_conteo(p_clave text, p_caja uuid, p_cortes jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k app.caja;
  v_validos numeric[];
  v_corte numeric;
  v_cant numeric;
  v_ent record;
  v_det jsonb := '[]'::jsonb;
  v_vistos numeric[] := array[]::numeric[];
  v_contado numeric := 0;
  v_huella text;
  v_prev app.arqueo_conteo;
  v_esperado numeric;
  v_inicial numeric;
  v_desde bigint;
  v_hasta bigint;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if p_caja is null then
    raise exception 'Elige la caja.' using errcode = 'P0001';
  end if;
  if p_cortes is null or jsonb_typeof(p_cortes) <> 'object' then
    raise exception 'Los cortes deben ser un objeto: {"200": 3, "0.5": 2}.' using errcode = 'P0001';
  end if;
  select * into v_k from app.caja k where k.org_id = v_org and k.id = p_caja;
  if not found then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  v_validos := app.cortes_arqueo(v_k.moneda);
  for v_ent in select e.key, e.value from jsonb_each(p_cortes) e loop
    if v_ent.key !~ '^[0-9]{1,4}(\.[0-9]{1,2})?$' then
      raise exception 'El corte «%» no es un número.', v_ent.key using errcode = 'P0001';
    end if;
    v_corte := trim_scale(v_ent.key::numeric);
    if not (v_corte = any (v_validos)) then
      raise exception 'En % no existe el corte de %.', v_k.moneda, v_corte using errcode = 'P0001';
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
    v_contado := v_contado + v_corte * v_cant;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('corte', x.corte, 'cantidad', x.cantidad) order by x.corte desc), '[]'::jsonb) into v_det
  from (select trim_scale(e.key::numeric) as corte, (e.value #>> '{}')::int as cantidad from jsonb_each(p_cortes) e where (e.value #>> '{}')::numeric > 0) x;
  if v_contado > 9999999999999999.99 then
    raise exception 'El total contado es demasiado grande.' using errcode = 'P0001';
  end if;
  v_huella := md5(p_caja::text || v_det::text);

  -- 0) Clave: una repetición espera al primer envío y ve su conteo.
  perform pg_advisory_xact_lock(hashtextextended('arqueo_clave:' || v_org::text || ':' || p_clave, 0));
  select * into v_prev from app.arqueo_conteo c where c.org_id = v_org and c.clave = p_clave;
  if found then
    if v_prev.creado_por is distinct from auth.uid() or v_prev.huella <> v_huella then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return app.arqueo_conteo_json(v_org, v_prev.id);
  end if;

  -- 1) la caja: desde aquí nadie registra en ella hasta el COMMIT; el esperado y el corte son este instante.
  perform 1 from app.caja k where k.org_id = v_org and k.id = p_caja for update;
  select coalesce(sum(m.delta), 0) into v_esperado from app.caja_movimiento m where m.org_id = v_org and m.caja_id = p_caja;
  select coalesce(max(o.seq), 0) into v_hasta from app.operacion o
  where o.org_id = v_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja);
  -- La ventana empieza donde terminó el último arqueo cerrado: un recuento no la acorta.
  select coalesce(max(c.hasta_seq), 0) into v_desde from app.arqueo a
  join app.arqueo_conteo c on c.org_id = a.org_id and c.id = a.conteo_id where a.org_id = v_org and a.caja_id = p_caja;
  select coalesce(sum(m.delta), 0) into v_inicial from app.caja_movimiento m
  join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
  where m.org_id = v_org and m.caja_id = p_caja and o.seq <= v_desde;

  insert into app.arqueo_conteo (org_id, caja_id, moneda, clave, huella, detalle, contado, esperado, diferencia, saldo_inicial,
                                 desde_seq, hasta_seq, fecha)
  values (v_org, p_caja, v_k.moneda, p_clave, v_huella, v_det, v_contado, v_esperado, v_contado - v_esperado, v_inicial,
          v_desde, v_hasta, app.hoy(v_org))
  returning id into v_id;
  return app.arqueo_conteo_json(v_org, v_id);
end $$;

-- Cierra un arqueo con el conteo indicado (el último de su caja). Con diferencia, la justificación es obligatoria.
-- Repetir con el mismo usuario y la misma justificación devuelve el cierre ya hecho.
create function public.cerrar_arqueo(p_conteo uuid, p_justificacion text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.arqueo_conteo;
  v_just text;
  v_a app.arqueo;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_c from app.arqueo_conteo c where c.org_id = v_org and c.id = p_conteo;
  if not found then
    raise exception 'Conteo no encontrado.' using errcode = 'P0002';
  end if;
  v_just := nullif(btrim(p_justificacion), '');
  if length(v_just) > 500 then
    raise exception 'La justificación admite hasta 500 caracteres.' using errcode = 'P0001';
  end if;
  if v_just ~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'La justificación contiene caracteres no permitidos.' using errcode = 'P0001';
  end if;
  -- La misma caja que registrar_conteo: un conteo nuevo y este cierre se serializan.
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_c.caja_id for update;
  select * into v_a from app.arqueo a where a.org_id = v_org and a.conteo_id = p_conteo;
  if found then
    if v_a.cerrado_por is distinct from auth.uid() or v_a.justificacion is distinct from v_just then
      raise exception 'Este arqueo ya está cerrado.' using errcode = 'P0001';
    end if;
    return app.arqueo_conteo_json(v_org, p_conteo);
  end if;
  if exists (select 1 from app.arqueo_conteo x where x.org_id = v_org and x.caja_id = v_c.caja_id and x.n > v_c.n) then
    raise exception 'Hay un conteo más reciente en esta caja: cierra ese.' using errcode = 'P0001';
  end if;
  if v_c.diferencia <> 0 and v_just is null then
    raise exception 'La caja no cuadra: para cerrar el arqueo escribe la justificación.' using errcode = 'P0001';
  end if;
  insert into app.arqueo (org_id, caja_id, conteo_id, justificacion) values (v_org, v_c.caja_id, p_conteo, v_just);
  return app.arqueo_conteo_json(v_org, p_conteo);
end $$;

-- Un conteo completo (para ver o imprimir).
create function public.arqueo_detalle(p_conteo uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_j jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_j := app.arqueo_conteo_json(v_org, p_conteo);
  if v_j is null then
    raise exception 'Conteo no encontrado.' using errcode = 'P0002';
  end if;
  return v_j;
end $$;

-- Conteos anteriores de una caja, del más nuevo al más viejo.
create function public.arqueos_anteriores(p_caja uuid, p_limite int default 30)
returns table (conteo_id uuid, fecha date, hora text, usuario text, contado numeric, esperado numeric, diferencia numeric, estado text, justificacion text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_limite is null or p_limite not between 1 and 100 then
    raise exception 'El límite es de 1 a 100 conteos.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.caja k where k.org_id = v_org and k.id = p_caja) then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  return query
  select c.id, c.fecha, to_char(c.created_at at time zone g.zona_horaria, 'HH24:MI'), (select u.email::text from auth.users u where u.id = c.creado_por),
         c.contado, c.esperado, c.diferencia,
         case when a.id is not null then 'cerrado'
              when exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n) then 'recontado'
              else 'pendiente' end,
         a.justificacion
  from app.arqueo_conteo c
  join app.org g on g.id = c.org_id
  left join app.arqueo a on a.org_id = c.org_id and a.conteo_id = c.id
  where c.org_id = v_org and c.caja_id = p_caja
  order by c.n desc
  limit p_limite;
end $$;

-- ---------------------------------------------------------------- RPC: anulación de recibos
-- Anula uno o varios recibos en una sola transacción (todo o nada). CON solo los de hoy (app.hoy); ADM, de cualquier fecha; AUX, nunca.
-- Cada anulación es una operación inversa con fecha de hoy, su motivo y quien la hizo; el original no se toca. Las anulaciones se
-- hacen de la operación más nueva a la más vieja. Devuelve [{operacion_id, recibo, anulacion_id, anulacion_recibo}] en ese orden.
create function public.anular_recibos(p_operaciones uuid[], p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol := app.rol_actual();
  v_hoy date;
  v_motivo text := btrim(p_motivo);
  v_ids uuid[];
  v_orden uuid[];
  v_o app.operacion;
  v_id uuid;
  v_new uuid;
  v_news uuid[] := array[]::uuid[];
  v_res jsonb := '[]'::jsonb;
begin
  if v_rol is distinct from 'ADM' and v_rol is distinct from 'CON' then
    raise exception 'Tu rol no puede anular recibos. Pídelo a la contadora o al administrador.' using errcode = '42501';
  end if;
  if p_operaciones is null or array_ndims(p_operaciones) is distinct from 1 or cardinality(p_operaciones) not between 1 and 60 then
    raise exception 'Indica de 1 a 60 recibos.' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(p_operaciones) x where x is null) then
    raise exception 'Los recibos no pueden ser nulos.' using errcode = 'P0001';
  end if;
  select array_agg(distinct x order by x) into v_ids from unnest(p_operaciones) x;
  if cardinality(v_ids) <> cardinality(p_operaciones) then
    raise exception 'Hay recibos repetidos.' using errcode = 'P0001';
  end if;
  if v_motivo is null or length(v_motivo) < 3 then
    raise exception 'Escribe el motivo de la anulación (al menos 3 letras).' using errcode = 'P0001';
  end if;
  if length(v_motivo) > 300 then
    raise exception 'El motivo admite hasta 300 caracteres.' using errcode = 'P0001';
  end if;
  if v_motivo ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'El motivo contiene caracteres no permitidos.' using errcode = 'P0001';
  end if;

  -- 1) plan (compartido) 2) periodo 3) operaciones originales por id 4) cajas por id 5) series por código
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  perform 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) order by o.id for update;
  if (select count(*) from app.operacion o where o.org_id = v_org and o.id = any (v_ids)) <> cardinality(v_ids) then
    raise exception 'Recibo no encontrado.' using errcode = 'P0002';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (
    select o.caja_id from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
    union select o.caja_destino_id from app.operacion o where o.org_id = v_org and o.id = any (v_ids)) order by k.id for update;
  perform 1 from app.serie s where s.org_id = v_org and s.codigo in (select o.serie from app.operacion o where o.org_id = v_org and o.id = any (v_ids))
  order by s.codigo for update;

  -- La más nueva primero.
  select array_agg(o.id order by o.seq desc) into v_orden
  from app.operacion o where o.org_id = v_org and o.id = any (v_ids);
  foreach v_id in array v_orden loop
    select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_id;
    if v_o.revierte_a is not null then
      raise exception 'El recibo % es una anulación: no se puede anular.', app.recibo_texto(v_o.serie, v_o.numero) using errcode = 'P0001';
    end if;
    if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_o.id) then
      raise exception 'El recibo % ya está anulado.', app.recibo_texto(v_o.serie, v_o.numero) using errcode = 'P0001';
    end if;
    if date_trunc('month', v_o.fecha) < date_trunc('month', v_hoy)
       and not exists (select 1 from app.asiento s where s.org_id = v_org and s.operacion_id = v_o.id) then
      raise exception 'El recibo % es de un mes anterior y todavía no tiene asiento: primero hay que contabilizarlo.',
        app.recibo_texto(v_o.serie, v_o.numero) using errcode = 'P0001';
    end if;
    if v_rol = 'CON' and v_o.fecha <> v_hoy then
      raise exception 'El recibo % es del %: solo el administrador anula recibos de otros días.',
        app.recibo_texto(v_o.serie, v_o.numero), to_char(v_o.fecha, 'DD/MM/YYYY') using errcode = '42501';
    end if;
  end loop;
  foreach v_id in array v_orden loop
    v_new := app.anular_operacion(v_id, v_hoy, v_motivo, false);
    v_news := v_news || v_new;
  end loop;
  -- Los asientos al final, con todas las operaciones ya creadas. Sin plan o regla quedan pendientes: la anulación no se frena.
  foreach v_new in array v_news loop
    perform app.contabilizar_operacion(v_new);
  end loop;
  select jsonb_agg(jsonb_build_object('operacion_id', o.id, 'recibo', app.recibo_texto(o.serie, o.numero),
                                      'anulacion_id', a.id, 'anulacion_recibo', app.recibo_texto(a.serie, a.numero)) order by array_position(v_orden, o.id))
  into v_res
  from app.operacion o join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
  where o.org_id = v_org and o.id = any (v_orden);
  return v_res;
end $$;

-- Los recibos que se pueden anular juntos con el que se tocó: los del mismo cobro (p_grupo, o el grupo de p_operacion).
-- Para la ventana de anulación: qué se anula, cuáles ya están anulados y por qué alguno no se puede. Solo ADM y CON.
create function public.recibos_anulables(p_operacion uuid default null, p_grupo uuid default null)
returns table (operacion_id uuid, recibo text, serie text, concepto text, semana int, gestion int, total numeric, moneda text, caja text,
               fecha date, hora text, usuario text, anulado boolean, anulable boolean, motivo_no text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_grupo uuid := p_grupo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_rol := app.rol_actual();
  v_hoy := app.hoy(v_org);
  if (p_operacion is null) = (p_grupo is null) then
    raise exception 'Indica el recibo o el cobro.' using errcode = 'P0001';
  end if;
  if p_operacion is not null then
    select o.grupo_id into v_grupo from app.operacion o where o.org_id = v_org and o.id = p_operacion;
    if not found then
      raise exception 'Recibo no encontrado.' using errcode = 'P0002';
    end if;
  end if;
  if not exists (select 1 from app.operacion o where o.org_id = v_org and o.revierte_a is null
                 and (o.id = p_operacion or (v_grupo is not null and o.grupo_id = v_grupo))) then
    raise exception 'Cobro no encontrado.' using errcode = 'P0002';
  end if;
  return query
  select o.id, app.recibo_texto(o.serie, o.numero), o.serie,
         (select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end
          from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
          where l.org_id = o.org_id and l.operacion_id = o.id),
         (select min(l.semana) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         (select min(l.gestion) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         o.total, o.moneda, k.codigo, o.fecha, to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
         (select u.email::text from auth.users u where u.id = o.creado_por),
         x.anulado,
         not x.anulado and not x.sin_asiento and (v_rol = 'ADM' or o.fecha = v_hoy),
         case when x.anulado then 'Ya está anulado.'
              when x.sin_asiento then 'Es de un mes anterior y todavía no tiene asiento: primero hay que contabilizarlo.'
              when v_rol = 'CON' and o.fecha <> v_hoy then 'Es del ' || to_char(o.fecha, 'DD/MM/YYYY') || ': solo el administrador anula recibos de otros días.' end
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  join app.org g on g.id = o.org_id
  cross join lateral (select exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado,
                             (date_trunc('month', o.fecha) < date_trunc('month', v_hoy)
                              and not exists (select 1 from app.asiento s where s.org_id = o.org_id and s.operacion_id = o.id)) as sin_asiento) x
  where o.org_id = v_org and o.revierte_a is null and (o.id = p_operacion or (v_grupo is not null and o.grupo_id = v_grupo))
  order by o.serie <> 'HR', o.numero;
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function
  public.arqueo_datos(uuid), public.registrar_conteo(text, uuid, jsonb), public.cerrar_arqueo(uuid, text), public.arqueo_detalle(uuid),
  public.arqueos_anteriores(uuid, int), public.anular_recibos(uuid[], text), public.recibos_anulables(uuid, uuid)
from public, anon;
grant execute on function
  public.arqueo_datos(uuid), public.registrar_conteo(text, uuid, jsonb), public.cerrar_arqueo(uuid, text), public.arqueo_detalle(uuid),
  public.arqueos_anteriores(uuid, int), public.anular_recibos(uuid[], text), public.recibos_anulables(uuid, uuid)
to authenticated;
