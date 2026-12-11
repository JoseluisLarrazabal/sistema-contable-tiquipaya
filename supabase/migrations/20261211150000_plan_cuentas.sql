-- CTB-01: plan de cuentas versionado (DEC-01, DEC-12). Un plan por vigencia; las cuentas viven dentro de su plan.
-- Un plan nace borrador (vigente_desde null). Al activarlo rige desde el día 1 de un mes y hasta que otro plan
-- con vigente_desde mayor lo reemplace: app.plan_vigente(fecha) devuelve el de mayor vigente_desde <= fecha.
-- Así v0 sigue rigiendo el 31-dic aunque los asientos de diciembre se registren en enero.

create type app.naturaleza_cuenta as enum ('deudora', 'acreedora');
create type app.clase_cuenta as enum ('activo', 'pasivo', 'patrimonio', 'ingreso', 'gasto');

create table app.plan_cuentas (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Za-z0-9_-]{1,20}$'), -- 'v0', 'v1'
  nombre text not null check (btrim(nombre) <> ''),
  vigente_desde date check (isfinite(vigente_desde) and extract(day from vigente_desde) = 1), -- null = borrador
  activado_por uuid references auth.users (id),
  created_at timestamptz not null default now(),
  check ((vigente_desde is null) = (activado_por is null)),
  unique (org_id, codigo),
  unique (org_id, vigente_desde), -- null no choca: varios borradores a la vez
  unique (org_id, id)
);

create table app.cuenta (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  plan_id uuid not null,
  -- clase·grupo·subgrupo·cuenta·subcuenta = 1, 2, 3, 5, 7 dígitos (codificación del sistema actual)
  codigo text not null check (codigo ~ '^[0-9]+$' and length(codigo) in (1, 2, 3, 5, 7)),
  nivel int generated always as (case length(codigo) when 1 then 1 when 2 then 2 when 3 then 3 when 5 then 4 else 5 end) stored,
  nombre text not null check (btrim(nombre) <> ''),
  padre_id uuid, -- lo fija el trigger a partir del prefijo del código
  -- Sin ligar naturaleza a clase: existen cuentas regularizadoras (activo con naturaleza acreedora).
  naturaleza app.naturaleza_cuenta not null,
  clase app.clase_cuenta not null,
  imputable boolean not null,
  requiere_auxiliar boolean not null default false,
  moneda text not null default 'BOB' check (moneda in ('BOB', 'USD')),
  rubro_eeff text check (rubro_eeff is null or btrim(rubro_eeff) <> ''),
  activa boolean not null default true,
  created_at timestamptz not null default now(),
  unique (org_id, plan_id, codigo),
  unique (org_id, id),
  unique (org_id, plan_id, id), -- destino de la FK del padre: hijo, padre y plan comparten org y plan
  foreign key (org_id, plan_id) references app.plan_cuentas (org_id, id),
  foreign key (org_id, plan_id, padre_id) references app.cuenta (org_id, plan_id, id)
);

-- Código del padre: el prefijo del código en el nivel anterior (null en el nivel 1).
create function app.codigo_padre(p_codigo text) returns text
language sql immutable set search_path = ''
as $$ select case length(p_codigo) when 1 then null when 2 then left(p_codigo, 1) when 3 then left(p_codigo, 2)
                                   when 5 then left(p_codigo, 3) else left(p_codigo, 5) end $$;
revoke execute on function app.codigo_padre(text) from public, anon, authenticated;

-- El plan activo no cambia su fecha de vigencia; solo vuelve a borrador (null) si es el último plan activo.
create function app.plan_cuentas_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if old.vigente_desde is not null and new.vigente_desde is distinct from old.vigente_desde then
    if new.vigente_desde is not null or exists (
         select 1 from app.plan_cuentas p where p.org_id = old.org_id and p.vigente_desde > old.vigente_desde) then
      raise exception 'la vigencia de un plan activo no cambia' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke execute on function app.plan_cuentas_validar() from public, anon, authenticated;
create trigger plan_cuentas_validar before update on app.plan_cuentas
  for each row execute function app.plan_cuentas_validar();

-- Invariantes de la jerarquía, para cualquier vía de escritura (RPC, importación, SQL directo).
-- Las RPC además bloquean la fila del plan (FOR UPDATE): serializa altas e inactivaciones concurrentes.
create function app.cuenta_validar() returns trigger
language plpgsql set search_path = ''
as $$
declare
  v_activo boolean;
  v_prefijo text;
  v_padre app.cuenta;
begin
  select p.vigente_desde is not null into v_activo
  from app.plan_cuentas p where p.org_id = coalesce(new.org_id, old.org_id) and p.id = coalesce(new.plan_id, old.plan_id);

  if tg_op = 'DELETE' then
    if v_activo then
      raise exception 'una cuenta de un plan activo no se elimina, se inactiva' using errcode = 'P0001';
    end if;
    return old;
  end if;

  if tg_op = 'UPDATE' then
    if new.plan_id <> old.plan_id or new.codigo <> old.codigo then
      raise exception 'el código y el plan de una cuenta no cambian' using errcode = 'P0001';
    end if;
    -- En un plan activo solo se corrigen nombre y rubro; el estado va por cambiar_estado_cuenta.
    if v_activo and (new.naturaleza, new.clase, new.imputable, new.requiere_auxiliar, new.moneda)
         is distinct from (old.naturaleza, old.clase, old.imputable, old.requiere_auxiliar, old.moneda) then
      raise exception 'en un plan activo solo se modifican nombre y rubro de EEFF' using errcode = 'P0001';
    end if;
  end if;

  -- El padre es el prefijo del código en el nivel anterior y debe existir.
  v_prefijo := app.codigo_padre(new.codigo);
  if v_prefijo is null then
    new.padre_id := null;
  else
    select * into v_padre from app.cuenta c
    where c.org_id = new.org_id and c.plan_id = new.plan_id and c.codigo = v_prefijo for share;
    if not found then
      raise exception 'falta la cuenta padre % de %', v_prefijo, new.codigo using errcode = 'P0001';
    end if;
    if v_padre.imputable then
      raise exception 'la cuenta % es imputable y no admite subcuentas', v_padre.codigo using errcode = 'P0001';
    end if;
    -- La raíz puede agrupar clases (p. ej. «7 Otros» con ingresos y gastos); desde el nivel 2 la clase se hereda.
    if length(v_padre.codigo) > 1 and v_padre.clase <> new.clase then
      raise exception 'la clase de % debe ser la de su padre %', new.codigo, v_padre.codigo using errcode = 'P0001';
    end if;
    if new.activa and not v_padre.activa then
      raise exception 'una cuenta activa no puede colgar de la cuenta inactiva %', v_padre.codigo using errcode = 'P0001';
    end if;
    new.padre_id := v_padre.id;
  end if;

  if tg_op = 'UPDATE' then
    if (new.imputable and not old.imputable or new.clase <> old.clase and length(new.codigo) > 1)
       and exists (select 1 from app.cuenta h where h.padre_id = new.id) then
      raise exception 'la cuenta % tiene subcuentas: no puede ser imputable ni cambiar de clase', new.codigo using errcode = 'P0001';
    end if;
    if old.activa and not new.activa
       and exists (select 1 from app.cuenta h where h.padre_id = new.id and h.activa) then
      raise exception 'la cuenta % tiene subcuentas activas', new.codigo using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke execute on function app.cuenta_validar() from public, anon, authenticated;
create trigger cuenta_validar before insert or update or delete on app.cuenta
  for each row execute function app.cuenta_validar();

select app.auditar_tabla('app.plan_cuentas');
select app.auditar_tabla('app.cuenta');

-- RLS: el plan lo leen ADM y CON; AUX opera por RPC y no necesita el catálogo.
alter table app.plan_cuentas enable row level security;
alter table app.cuenta enable row level security;
grant select on app.plan_cuentas, app.cuenta to authenticated;
create policy plan_cuentas_select on app.plan_cuentas for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy cuenta_select on app.cuenta for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- Plan que rige en una fecha: el de mayor vigente_desde <= fecha. Interno (CTB-02 lo usa al contabilizar).
create function app.plan_vigente(p_fecha date) returns uuid
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
begin
  select p.id into v_id from app.plan_cuentas p
  where p.org_id = v_org and p.vigente_desde <= p_fecha
  order by p.vigente_desde desc limit 1;
  if v_id is null then
    raise exception 'no hay plan de cuentas vigente al %', p_fecha using errcode = 'P0001';
  end if;
  return v_id;
end $$;
revoke execute on function app.plan_vigente(date) from public, anon, authenticated;

-- Texto -> enum sin error de cast: null si no es válido.
create function app.enum_o_null(p_texto text, p_valores text[]) returns text
language sql immutable set search_path = ''
as $$ select case when p_texto = any (p_valores) then p_texto end $$;
revoke execute on function app.enum_o_null(text, text[]) from public, anon, authenticated;

-- Acumula errores de importación: [{fila, codigo, error}].
create function app.fila_error(p_errores jsonb, p_fila int, p_codigo text, p_error text) returns jsonb
language sql immutable set search_path = ''
as $$ select p_errores || jsonb_build_array(jsonb_build_object('fila', p_fila, 'codigo', p_codigo, 'error', p_error)) $$;
revoke execute on function app.fila_error(jsonb, int, text, text) from public, anon, authenticated;

-- Bloquea el plan de la org (FOR UPDATE) y lo devuelve. P0002 si no existe en la org.
create function app.bloquear_plan(p_plan_id uuid) returns app.plan_cuentas
language plpgsql set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan app.plan_cuentas;
begin
  select * into v_plan from app.plan_cuentas p
  where p.id = p_plan_id and p.org_id = v_org for update;
  if not found then
    raise exception 'plan de cuentas no encontrado' using errcode = 'P0002';
  end if;
  return v_plan;
end $$;
revoke execute on function app.bloquear_plan(uuid) from public, anon, authenticated;

create function public.crear_plan(p_codigo text, p_nombre text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_codigo is null or p_codigo !~ '^[A-Za-z0-9_-]{1,20}$' or coalesce(btrim(p_nombre), '') = '' then
    raise exception 'plan inválido: código alfanumérico (máx. 20) y nombre requeridos' using errcode = 'P0001';
  end if;
  insert into app.plan_cuentas (org_id, codigo, nombre) values (app.org_actual(), p_codigo, btrim(p_nombre))
  returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'ya existe un plan con código %', p_codigo using errcode = 'P0001';
end $$;

-- Valida TODAS las filas y devuelve todos los problemas. Con p_aplicar y sin errores, reemplaza las cuentas del borrador.
-- Fila: {codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar?, moneda?, rubro_eeff?, padre?, nivel?, activa?};
-- cualquier otra clave es un error de fila.
create function public.importar_plan_cuentas(p_plan_id uuid, p_filas jsonb, p_aplicar boolean default false)
returns table (fila int, codigo text, error text)
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan app.plan_cuentas;
  v_e jsonb := '[]'::jsonb;
  v_validas jsonb := '{}'::jsonb; -- codigo -> {fila, clase, imputable} de la primera aparición válida
  v_j jsonb;
  v_cod text;
  v_pref text;
  v_p jsonb;
  v_k text;
  v_clase text;
  v_n int;
  v_permitidas text[] := array['codigo', 'nombre', 'naturaleza', 'clase', 'imputable', 'requiere_auxiliar', 'moneda',
                               'rubro_eeff', 'padre', 'nivel', 'activa'];
begin
  perform app.exigir_rol('ADM', 'CON');
  v_plan := app.bloquear_plan(p_plan_id);
  if v_plan.vigente_desde is not null then
    raise exception 'solo se importa a un plan borrador' using errcode = 'P0001';
  end if;
  if p_filas is null or jsonb_typeof(p_filas) <> 'array' or jsonb_array_length(p_filas) = 0 then
    raise exception 'el contenido debe ser una lista no vacía de cuentas' using errcode = 'P0001';
  end if;
  if jsonb_array_length(p_filas) > 2000 then
    raise exception 'máximo 2000 filas por importación' using errcode = 'P0001';
  end if;

  -- Pasada 1: campos de cada fila.
  for v_i in 1 .. jsonb_array_length(p_filas) loop
    v_j := p_filas -> (v_i - 1);
    if jsonb_typeof(v_j) <> 'object' then
      v_e := app.fila_error(v_e, v_i, null, 'la fila no es un objeto');
      continue;
    end if;
    for v_k in select k from jsonb_object_keys(v_j) k where k <> all (v_permitidas) order by k loop
      v_e := app.fila_error(v_e, v_i, null, 'clave desconocida: ' || v_k);
    end loop;
    v_cod := case when jsonb_typeof(v_j -> 'codigo') = 'string' then v_j ->> 'codigo' end;
    if v_cod is null then
      v_e := app.fila_error(v_e, v_i, null, 'codigo faltante o no es texto');
    elsif v_cod !~ '^[0-9]+$' or length(v_cod) not in (1, 2, 3, 5, 7) then
      v_e := app.fila_error(v_e, v_i, v_cod, 'codigo inválido: solo dígitos, de 1, 2, 3, 5 o 7 dígitos');
      v_cod := null;
    end if;
    if jsonb_typeof(v_j -> 'nombre') is distinct from 'string' or btrim(v_j ->> 'nombre') = '' then
      v_e := app.fila_error(v_e, v_i, v_cod, 'nombre vacío o faltante');
    end if;
    if app.enum_o_null(case when jsonb_typeof(v_j -> 'naturaleza') = 'string' then v_j ->> 'naturaleza' end,
                       array['deudora', 'acreedora']) is null then
      v_e := app.fila_error(v_e, v_i, v_cod, 'naturaleza inválida (deudora | acreedora)');
    end if;
    v_clase := app.enum_o_null(case when jsonb_typeof(v_j -> 'clase') = 'string' then v_j ->> 'clase' end,
                               array['activo', 'pasivo', 'patrimonio', 'ingreso', 'gasto']);
    if v_clase is null then
      v_e := app.fila_error(v_e, v_i, v_cod, 'clase inválida (activo | pasivo | patrimonio | ingreso | gasto)');
    end if;
    if jsonb_typeof(v_j -> 'imputable') is distinct from 'boolean' then
      v_e := app.fila_error(v_e, v_i, v_cod, 'imputable faltante o no booleano');
    end if;
    if v_j ? 'requiere_auxiliar' and jsonb_typeof(v_j -> 'requiere_auxiliar') <> 'boolean' then
      v_e := app.fila_error(v_e, v_i, v_cod, 'requiere_auxiliar no booleano');
    end if;
    if v_j ? 'moneda' and (jsonb_typeof(v_j -> 'moneda') <> 'string' or (v_j ->> 'moneda') not in ('BOB', 'USD')) then
      v_e := app.fila_error(v_e, v_i, v_cod, 'moneda inválida (BOB | USD)');
    end if;
    if v_j ? 'rubro_eeff' and jsonb_typeof(v_j -> 'rubro_eeff') not in ('string', 'null') then
      v_e := app.fila_error(v_e, v_i, v_cod, 'rubro_eeff no es texto');
    end if;
    if v_j ? 'activa' and jsonb_typeof(v_j -> 'activa') <> 'boolean' then
      v_e := app.fila_error(v_e, v_i, v_cod, 'activa no booleano');
    end if;
    if v_j ? 'nivel' then
      if jsonb_typeof(v_j -> 'nivel') <> 'number' then
        v_e := app.fila_error(v_e, v_i, v_cod, 'nivel no es un número');
      elsif v_cod is not null and (v_j ->> 'nivel')::numeric <>
            (case length(v_cod) when 1 then 1 when 2 then 2 when 3 then 3 when 5 then 4 else 5 end) then
        v_e := app.fila_error(v_e, v_i, v_cod, 'nivel no coincide con el del código');
      end if;
    end if;
    if v_cod is not null and v_j ? 'padre' and jsonb_typeof(v_j -> 'padre') <> 'null'
       and (jsonb_typeof(v_j -> 'padre') <> 'string' or v_j ->> 'padre' is distinct from app.codigo_padre(v_cod)) then
      v_e := app.fila_error(v_e, v_i, v_cod, 'padre no coincide con el prefijo del código');
    end if;

    if v_cod is not null then
      if v_validas ? v_cod then
        v_e := app.fila_error(v_e, v_i, v_cod, format('codigo duplicado (ya en la fila %s)', v_validas -> v_cod ->> 'fila'));
      else
        v_validas := v_validas || jsonb_build_object(v_cod, jsonb_build_object(
          'fila', v_i, 'clase', v_clase, 'imputable', v_j -> 'imputable',
          'activa', case when jsonb_typeof(v_j -> 'activa') = 'boolean' then v_j -> 'activa' else 'true'::jsonb end));
      end if;
    end if;
  end loop;

  -- Pasada 2: relaciones. Cada fila de código válido y primera aparición.
  for v_i in 1 .. jsonb_array_length(p_filas) loop
    v_j := p_filas -> (v_i - 1);
    continue when jsonb_typeof(v_j) <> 'object' or jsonb_typeof(v_j -> 'codigo') <> 'string';
    v_cod := v_j ->> 'codigo';
    continue when v_cod !~ '^[0-9]+$' or length(v_cod) not in (1, 2, 3, 5, 7);
    continue when (v_validas -> v_cod ->> 'fila') is distinct from v_i::text;
    v_pref := app.codigo_padre(v_cod);
    if v_pref is not null then
      v_p := v_validas -> v_pref;
      if v_p is null then
        v_e := app.fila_error(v_e, v_i, v_cod, format('falta la cuenta padre %s', v_pref));
      else
        -- Como en el trigger: bajo la raíz la clase puede variar. Una clase inválida ya tiene su propio error.
        v_clase := case when jsonb_typeof(v_j -> 'clase') = 'string' then v_j ->> 'clase' end;
        if length(v_pref) > 1 and v_p ->> 'clase' is not null
           and app.enum_o_null(v_clase, array['activo', 'pasivo', 'patrimonio', 'ingreso', 'gasto']) is not null
           and v_p ->> 'clase' <> v_clase then
          v_e := app.fila_error(v_e, v_i, v_cod, format('la clase difiere de la del padre %s', v_pref));
        end if;
        if v_p -> 'activa' = 'false'
           and coalesce(case when jsonb_typeof(v_j -> 'activa') = 'boolean' then v_j -> 'activa' end, 'true'::jsonb) = 'true' then
          v_e := app.fila_error(v_e, v_i, v_cod, format('una cuenta activa no puede colgar de la cuenta inactiva %s', v_pref));
        end if;
        if v_p -> 'imputable' = 'true' then
          v_e := app.fila_error(v_e, (v_p ->> 'fila')::int, v_pref, format('imputable con subcuentas (%s)', v_cod));
        end if;
      end if;
    end if;
  end loop;

  if p_aplicar and jsonb_array_length(v_e) = 0 then
    -- Reemplazo atómico del borrador; por nivel para que el padre exista cuando entra el hijo.
    begin
      delete from app.cuenta c where c.org_id = v_org and c.plan_id = p_plan_id;
    exception when foreign_key_violation then
      raise exception 'el borrador ya está en uso por reglas o equivalencias; no se puede reimportar' using errcode = 'P0001';
    end;
    foreach v_n in array array[1, 2, 3, 5, 7] loop
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff, activa)
      select v_org, p_plan_id, f ->> 'codigo', btrim(f ->> 'nombre'),
             (f ->> 'naturaleza')::app.naturaleza_cuenta, (f ->> 'clase')::app.clase_cuenta,
             (f ->> 'imputable')::boolean, coalesce((f ->> 'requiere_auxiliar')::boolean, false),
             coalesce(f ->> 'moneda', 'BOB'), nullif(btrim(f ->> 'rubro_eeff'), ''), coalesce((f ->> 'activa')::boolean, true)
      from jsonb_array_elements(p_filas) f
      where length(f ->> 'codigo') = v_n;
    end loop;
  end if;

  return query
    select (e ->> 'fila')::int, e ->> 'codigo', e ->> 'error'
    from jsonb_array_elements(v_e) e
    order by (e ->> 'fila')::int, e ->> 'error';
end $$;

-- Crea una cuenta, o la edita si el código ya existe en el plan. En un plan activo (agregar subcuentas)
-- una cuenta existente solo cambia nombre y rubro de EEFF (lo hace cumplir el trigger).
create function public.guardar_cuenta(
  p_plan_id uuid, p_codigo text, p_nombre text, p_naturaleza text, p_clase text, p_imputable boolean,
  p_requiere_auxiliar boolean, p_moneda text, p_rubro_eeff text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.cuenta;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_codigo is null or p_codigo !~ '^[0-9]+$' or length(p_codigo) not in (1, 2, 3, 5, 7)
     or coalesce(btrim(p_nombre), '') = ''
     or app.enum_o_null(p_naturaleza, array['deudora', 'acreedora']) is null
     or app.enum_o_null(p_clase, array['activo', 'pasivo', 'patrimonio', 'ingreso', 'gasto']) is null
     or p_imputable is null or p_requiere_auxiliar is null
     or p_moneda is null or p_moneda not in ('BOB', 'USD')
     or (p_rubro_eeff is not null and btrim(p_rubro_eeff) = '') then
    raise exception 'datos de cuenta inválidos' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan(p_plan_id);

  select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = p_plan_id and c.codigo = p_codigo for update;
  if not found then
    insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
    values (v_org, p_plan_id, p_codigo, btrim(p_nombre), p_naturaleza::app.naturaleza_cuenta, p_clase::app.clase_cuenta,
            p_imputable, p_requiere_auxiliar, p_moneda, p_rubro_eeff)
    returning id into v_id;
    return v_id;
  end if;

  update app.cuenta set nombre = btrim(p_nombre), naturaleza = p_naturaleza::app.naturaleza_cuenta,
    clase = p_clase::app.clase_cuenta, imputable = p_imputable, requiere_auxiliar = p_requiere_auxiliar,
    moneda = p_moneda, rubro_eeff = p_rubro_eeff
  where id = v_c.id;
  return v_c.id;
end $$;

-- No hay RPC de borrado: una cuenta se inactiva (con movimientos, o sin ellos).
create function public.cambiar_estado_cuenta(p_cuenta_id uuid, p_activa boolean, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan_id uuid;
  v_c app.cuenta;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_activa is null or coalesce(btrim(p_motivo), '') = '' then
    raise exception 'el cambio de estado requiere estado y motivo' using errcode = 'P0001';
  end if;
  select c.plan_id into v_plan_id from app.cuenta c where c.id = p_cuenta_id and c.org_id = v_org;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  perform app.bloquear_plan(v_plan_id);
  -- Releída con el plan bloqueado: pudo reemplazarse por una importación mientras esperaba.
  select * into v_c from app.cuenta c where c.id = p_cuenta_id and c.org_id = v_org for update;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if v_c.activa = p_activa then
    return;
  end if;
  perform app.fijar_contexto_auditoria(btrim(p_motivo));
  update app.cuenta set activa = p_activa where id = v_c.id;
end $$;

create function public.activar_plan(p_plan_id uuid, p_vigente_desde date) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan app.plan_cuentas;
  v_sin_hijos text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_vigente_desde is null or not isfinite(p_vigente_desde) or extract(day from p_vigente_desde) <> 1 then
    raise exception 'el plan rige desde el primer día de un mes' using errcode = 'P0001';
  end if;
  -- Dos activaciones simultáneas de planes distintos no pueden saltarse el orden de vigencias.
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  v_plan := app.bloquear_plan(p_plan_id);
  if v_plan.vigente_desde is not null then
    raise exception 'el plan ya está activo' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde >= p_vigente_desde) then
    raise exception 'la vigencia debe ser posterior a la de todos los planes activos' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.cuenta c where c.plan_id = p_plan_id and c.org_id = v_org and c.imputable and c.activa) then
    raise exception 'el plan no tiene cuentas imputables activas' using errcode = 'P0001';
  end if;
  select string_agg(c.codigo, ', ' order by c.codigo) into v_sin_hijos
  from app.cuenta c
  where c.plan_id = p_plan_id and c.org_id = v_org and c.activa and not c.imputable
    and not exists (select 1 from app.cuenta h where h.padre_id = c.id and h.activa);
  if v_sin_hijos is not null then
    raise exception 'cuentas de agrupación sin subcuentas activas: %', v_sin_hijos using errcode = 'P0001';
  end if;
  update app.plan_cuentas set vigente_desde = p_vigente_desde, activado_por = auth.uid() where id = p_plan_id;
end $$;

-- Devuelve a borrador el último plan activo (el de mayor vigencia). CTB-02 agrega el rechazo si hay asientos que lo usan.
create function public.desactivar_plan(p_plan_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan app.plan_cuentas;
begin
  perform app.exigir_rol('ADM', 'CON');
  if coalesce(btrim(p_motivo), '') = '' then
    raise exception 'desactivar un plan requiere motivo' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  v_plan := app.bloquear_plan(p_plan_id);
  if v_plan.vigente_desde is null then
    raise exception 'el plan ya es borrador' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde > v_plan.vigente_desde) then
    raise exception 'solo se desactiva el último plan activo' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(btrim(p_motivo));
  update app.plan_cuentas set vigente_desde = null, activado_por = null where id = p_plan_id;
end $$;

create view public.v_planes with (security_invoker = true) as
  -- La fecha de hoy sale de la zona de la org (app.org); app.hoy() no es ejecutable por authenticated.
  select p.id, p.codigo, p.nombre, p.vigente_desde,
         case when p.vigente_desde is null then 'borrador'
              when p.vigente_desde > h.hoy then 'futuro'
              when p.vigente_desde = (select max(q.vigente_desde) from app.plan_cuentas q
                                      where q.org_id = p.org_id and q.vigente_desde <= h.hoy) then 'vigente'
              else 'reemplazado' end as estado,
         p.activado_por, p.created_at
  from app.plan_cuentas p
  join app.org o on o.id = p.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;
create view public.v_cuentas with (security_invoker = true) as
  select id, plan_id, codigo, nombre, nivel, padre_id, naturaleza, clase, imputable, requiere_auxiliar,
         moneda, rubro_eeff, activa
  from app.cuenta;
revoke all on public.v_planes, public.v_cuentas from public, anon, authenticated;
grant select on public.v_planes, public.v_cuentas to authenticated;

revoke execute on function
  public.crear_plan(text, text),
  public.importar_plan_cuentas(uuid, jsonb, boolean),
  public.guardar_cuenta(uuid, text, text, text, text, boolean, boolean, text, text),
  public.cambiar_estado_cuenta(uuid, boolean, text),
  public.activar_plan(uuid, date),
  public.desactivar_plan(uuid, text)
from public, anon;
grant execute on function
  public.crear_plan(text, text),
  public.importar_plan_cuentas(uuid, jsonb, boolean),
  public.guardar_cuenta(uuid, text, text, text, text, boolean, boolean, text, text),
  public.cambiar_estado_cuenta(uuid, boolean, text),
  public.activar_plan(uuid, date),
  public.desactivar_plan(uuid, text)
to authenticated;
