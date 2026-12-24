-- ACT-01: registro de activos fijos (docs/backlog.md, fila ACT-01).
-- Solo registro: no mueve dinero, no crea asientos y no toca cobro, caja ni cierre. El asiento de la compra se hace aparte y
-- aquí solo se anota su número, que se comprueba contra los asientos que existen. La depreciación (ACT-02) y la venta o baja con
-- asiento (ACT-03) las construye el equipo técnico encima de este registro.
-- Los terrenos no se deprecian. La vida útil de cada categoría se escribe en Configuración: la confirma la contadora, no el código.

-- ---------------------------------------------------------------- tablas
-- Categoría del activo: si se deprecia y en cuántos años. Ambos van juntos: no puede haber vida útil sin depreciación ni al revés.
create table app.activo_categoria (
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Z0-9_-]{1,20}$'),
  nombre text not null check (btrim(nombre) <> '' and char_length(btrim(nombre)) <= 100),
  deprecia boolean not null default true,
  vida_util_anios int check (vida_util_anios between 1 and 100),
  primary key (org_id, codigo),
  constraint activo_categoria_vida check (deprecia = (vida_util_anios is not null))
);

-- Un activo no se borra: se da de baja con motivo y queda en la bitácora (más abajo).
create table app.activo_fijo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^AF-[0-9]{4,10}$'), -- el código lo numera el sistema
  categoria text not null,
  nombre text not null check (btrim(nombre) <> '' and char_length(btrim(nombre)) <= 100),
  fecha_compra date not null check (isfinite(fecha_compra)),
  costo numeric(18, 2) not null check (costo >= 0 and costo <= 9999999999999999.99),
  ubicacion text check (char_length(btrim(ubicacion)) <= 100),
  responsable text check (char_length(btrim(responsable)) <= 100),
  estado text not null default 'en_uso' check (estado in ('en_uso', 'en_reparacion', 'baja')),
  -- El número del asiento se escribe en pantalla; aquí queda el asiento que ese número identifica.
  asiento_id uuid,
  baja_motivo text check (char_length(btrim(baja_motivo)) <= 200),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  constraint activo_fijo_codigo_unico unique (org_id, codigo),
  -- Dado de baja siempre con el motivo con el que se dio.
  constraint activo_fijo_baja check (estado <> 'baja' or btrim(coalesce(baja_motivo, '')) <> ''),
  unique (org_id, id),
  foreign key (org_id, categoria) references app.activo_categoria (org_id, codigo),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id)
);
create index activo_fijo_categoria on app.activo_fijo (org_id, categoria);
create index activo_fijo_estado on app.activo_fijo (org_id, estado);

-- Un terreno no se deprecia: la categoría TERRENO queda siempre sin vida útil, la ponga quien la ponga.
create function app.activo_categoria_terreno() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.codigo = 'TERRENO' and (new.deprecia or new.vida_util_anios is not null) then
    raise exception 'un terreno no se deprecia: la categoría TERRENO va sin vida útil' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.activo_categoria_terreno() from public, anon, authenticated;
create trigger activo_categoria_terreno before insert or update on app.activo_categoria
  for each row execute function app.activo_categoria_terreno();

create trigger no_borrar before delete on app.activo_fijo for each row execute function app.no_borrar();

-- Sin grants: se lee y se escribe solo por las funciones de abajo.
alter table app.activo_categoria enable row level security;
alter table app.activo_fijo enable row level security;

select app.auditar_tabla('app.activo_categoria');
select app.auditar_tabla('app.activo_fijo');
comment on table app.activo_categoria is 'bitacora:{"modulo":"Activos","nombre":"categoría de activo","registro":["codigo","nombre"]}';
comment on table app.activo_fijo is 'bitacora:{"modulo":"Activos","nombre":"activo fijo","registro":["codigo","nombre","estado"]}';

-- ---------------------------------------------------------------- categorías (Configuración)
-- Alta y corrección de una categoría. La vida útil vive aquí: el código no la trae escrita, la confirma la contadora.
create function public.guardar_activo_categoria(p_datos jsonb) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_codigo text;
  v_nombre text;
  v_deprecia boolean;
  v_vida numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['codigo', 'nombre', 'deprecia', 'vida_util_anios'], 'la categoría de activo');
  v_codigo := upper(app.obl_texto(p_datos -> 'codigo', 'el código', 20, true)); -- «terreno» y «TERRENO» son la misma
  if v_codigo !~ '^[A-Z0-9_-]{1,20}$' then
    raise exception 'el código de la categoría admite letras, números, guion y guion bajo' using errcode = 'P0001';
  end if;
  v_nombre := app.obl_texto(p_datos -> 'nombre', 'el nombre', 100, true);
  if p_datos -> 'deprecia' is null or jsonb_typeof(p_datos -> 'deprecia') = 'null' then
    v_deprecia := false;
  elsif jsonb_typeof(p_datos -> 'deprecia') <> 'boolean' then
    raise exception 'deprecia debe ser verdadero o falso' using errcode = 'P0001';
  else
    v_deprecia := (p_datos ->> 'deprecia')::boolean;
  end if;
  if p_datos -> 'vida_util_anios' is not null and jsonb_typeof(p_datos -> 'vida_util_anios') <> 'null' then
    v_vida := app.num_json(p_datos -> 'vida_util_anios', 'la vida útil', 0);
    if v_vida < 1 or v_vida > 100 then
      raise exception 'la vida útil debe estar entre 1 y 100 años' using errcode = 'P0001';
    end if;
  end if;
  if v_deprecia and v_vida is null then
    raise exception 'una categoría que se deprecia necesita la vida útil en años' using errcode = 'P0001';
  end if;
  if not v_deprecia and v_vida is not null then
    raise exception 'una categoría que no se deprecia va sin vida útil' using errcode = 'P0001';
  end if;
  insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios)
  values (v_org, v_codigo, v_nombre, v_deprecia, v_vida)
  on conflict (org_id, codigo) do update set nombre = excluded.nombre, deprecia = excluded.deprecia, vida_util_anios = excluded.vida_util_anios;
  return v_codigo;
end $$;

-- ---------------------------------------------------------------- alta y corrección de un activo
-- p_id vacío = alta: el código se numera solo. Con p_id corrige el que ya existe. No registra dinero: el asiento es aparte.
create function public.guardar_activo(p_id uuid, p_datos jsonb) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_categoria text;
  v_nombre text;
  v_fecha date;
  v_costo numeric;
  v_ubicacion text;
  v_responsable text;
  v_estado text;
  v_asiento uuid;
  v_numero bigint;
  v_anio int;
  v_txt text;
  v_cuantos int;
  v_id uuid := p_id;
  v_codigo text;
  v_n int;
  v_viejo app.activo_fijo;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['categoria', 'nombre', 'fecha_compra', 'costo', 'ubicacion', 'responsable', 'asiento_numero', 'asiento_anio', 'estado'], 'el activo');
  v_categoria := app.obl_texto(p_datos -> 'categoria', 'la categoría', 20, true);
  v_nombre := app.obl_texto(p_datos -> 'nombre', 'el nombre', 100, true);
  v_fecha := app.obl_fecha(p_datos -> 'fecha_compra', 'la fecha de compra');
  if v_fecha is null then
    raise exception 'el campo fecha de compra es obligatorio' using errcode = 'P0001';
  end if;
  if v_fecha > app.hoy(v_org) then
    raise exception 'la fecha de compra no puede ser futura' using errcode = 'P0001';
  end if;
  v_costo := app.num_json(p_datos -> 'costo', 'el costo', 2);
  if v_costo is null then
    raise exception 'el campo costo es obligatorio' using errcode = 'P0001';
  end if;
  v_ubicacion := app.obl_texto(p_datos -> 'ubicacion', 'la ubicación', 100, false);
  v_responsable := app.obl_texto(p_datos -> 'responsable', 'el responsable', 100, false);
  -- El estado se corrige entre «en uso» y «en reparación». Llegar a «dado de baja» es otra cosa: se hace aparte, con su motivo.
  v_estado := app.obl_texto(p_datos -> 'estado', 'el estado', 20, false);
  if v_estado is not null and v_estado not in ('en_uso', 'en_reparacion') then
    raise exception 'el estado solo puede ser en uso o en reparación: la baja se da aparte, con su motivo' using errcode = 'P0001';
  end if;

  if v_id is not null then
    select * into v_viejo from app.activo_fijo a where a.org_id = v_org and a.id = v_id for update;
    if not found then
      raise exception 'el activo no existe' using errcode = 'P0002';
    end if;
    if v_viejo.estado = 'baja' then
      raise exception 'un activo dado de baja ya no se corrige' using errcode = 'P0001';
    end if;
  end if;

  -- El número del asiento se comprueba contra los que existen. La numeración se reinicia cada año, así que un número puede
  -- aparecer en más de un año: si es el caso se pide el año y no se guarda nada. Un asiento anulado, o el que lo anula, no es una compra;
  -- si se anuló después de enlazarlo, el activo se puede seguir corrigiendo y la consulta avisa.
  v_txt := app.obl_texto(p_datos -> 'asiento_numero', 'el número de asiento', 12, false);
  if v_txt is not null then
    if v_txt !~ '^[0-9]{1,12}$' then
      raise exception 'el número de asiento debe ser un número entero' using errcode = 'P0001';
    end if;
    v_numero := v_txt::bigint;
    v_txt := app.obl_texto(p_datos -> 'asiento_anio', 'el año del asiento', 4, false);
    if v_txt is not null and v_txt !~ '^[0-9]{4}$' then
      raise exception 'el año del asiento debe tener cuatro cifras' using errcode = 'P0001';
    end if;
    v_anio := v_txt::int;
    select count(*), (array_agg(s.id))[1] into v_cuantos, v_asiento from app.asiento s
    where s.org_id = v_org and s.numero = v_numero and (v_anio is null or extract(year from s.fecha) = v_anio);
    if v_cuantos = 0 then
      raise exception 'el asiento % no existe%', v_numero, coalesce(' en ' || v_anio, '') using errcode = 'P0002';
    end if;
    if v_cuantos > 1 then
      raise exception 'el número de asiento % aparece en más de un año: indica el año del asiento', v_numero using errcode = 'P0001';
    end if;
    if v_asiento is distinct from v_viejo.asiento_id
       and exists (select 1 from app.asiento s where s.org_id = v_org and (s.revierte_a = v_asiento or s.id = v_asiento and s.revierte_a is not null)) then
      raise exception 'el asiento % está anulado o es una anulación: escribe el de la compra', v_numero using errcode = 'P0001';
    end if;
  end if;

  if not exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_categoria) then
    raise exception 'la categoría % no existe: créala primero en Configuración', v_categoria using errcode = 'P0002';
  end if;

  if v_id is not null then
    update app.activo_fijo a set categoria = v_categoria, nombre = v_nombre, fecha_compra = v_fecha, costo = v_costo,
      ubicacion = v_ubicacion, responsable = v_responsable, asiento_id = v_asiento, estado = coalesce(v_estado, a.estado)
    where a.org_id = v_org and a.id = v_id;
  else
    -- Un solo número por organización a la vez: dos altas seguidas no pueden tomar el mismo código.
    perform pg_advisory_xact_lock(hashtext('activo_fijo' || v_org::text));
    select coalesce(max((substring(a.codigo from 4))::int), 0) + 1 into v_n from app.activo_fijo a where a.org_id = v_org;
    v_codigo := 'AF-' || lpad(v_n::text, greatest(4, length(v_n::text)), '0');
    insert into app.activo_fijo (org_id, codigo, categoria, nombre, fecha_compra, costo, ubicacion, responsable, estado, asiento_id)
    values (v_org, v_codigo, v_categoria, v_nombre, v_fecha, v_costo, v_ubicacion, v_responsable, coalesce(v_estado, 'en_uso'), v_asiento)
    returning id into v_id;
  end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------- baja
-- No borra: deja el activo con su motivo, y el cambio queda en la bitácora.
create function public.dar_baja_activo(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_a app.activo_fijo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo de la baja', 200, true);
  select * into v_a from app.activo_fijo a where a.org_id = v_org and a.id = p_id for update;
  if not found then
    raise exception 'el activo no existe' using errcode = 'P0002';
  end if;
  if v_a.estado = 'baja' then
    raise exception 'este activo ya está dado de baja' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.activo_fijo a set estado = 'baja', baja_motivo = v_motivo where a.org_id = v_org and a.id = p_id;
end $$;

-- ---------------------------------------------------------------- consulta
-- Listado de activos con su categoría y el asiento de la compra. Sirve también para la ficha: se abre el renglón por su id.
create function public.activos_fijos() returns table (
  id uuid, codigo text, categoria text, categoria_nombre text, deprecia boolean, vida_util_anios int, nombre text,
  fecha_compra date, costo numeric, ubicacion text, responsable text, estado text, asiento_numero bigint, asiento_fecha date, asiento_anulado boolean, baja_motivo text
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select a.id, a.codigo, a.categoria, c.nombre, c.deprecia, c.vida_util_anios, a.nombre, a.fecha_compra,
           a.costo, a.ubicacion, a.responsable, a.estado, s.numero, s.fecha,
           exists (select 1 from app.asiento x where x.org_id = a.org_id and x.revierte_a = s.id), a.baja_motivo
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria
    left join app.asiento s on s.org_id = a.org_id and s.id = a.asiento_id
    where a.org_id = v_org
    order by length(a.codigo), a.codigo; -- AF-10000 va después de AF-9999
end $$;

-- Categorías para el formulario y para la pantalla de Configuración.
create function public.activo_categorias() returns table (
  codigo text, nombre text, deprecia boolean, vida_util_anios int, en_uso bigint
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select c.codigo, c.nombre, c.deprecia, c.vida_util_anios,
           (select count(*) from app.activo_fijo a where a.org_id = v_org and a.categoria = c.codigo)
    from app.activo_categoria c
    where c.org_id = v_org
    order by c.nombre;
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function public.guardar_activo_categoria(jsonb) from public, anon;
grant execute on function public.guardar_activo_categoria(jsonb) to authenticated;
revoke execute on function public.guardar_activo(uuid, jsonb) from public, anon;
grant execute on function public.guardar_activo(uuid, jsonb) to authenticated;
revoke execute on function public.dar_baja_activo(uuid, text) from public, anon;
grant execute on function public.dar_baja_activo(uuid, text) to authenticated;
revoke execute on function public.activos_fijos() from public, anon;
grant execute on function public.activos_fijos() to authenticated;
revoke execute on function public.activo_categorias() from public, anon;
grant execute on function public.activo_categorias() to authenticated;
