-- CTB-02b (1/2): cajas, conceptos y reglas contables. Solo base de datos; sin RPC de registro (llegan con AUX-01, OPE-01/02, ROL-02).
-- Cajas y reglas guardan el CÓDIGO de la cuenta, no su id: se resuelve contra el plan vigente en la fecha de la operación.
-- shortcut: la caja no tiene vigencia de código; un cambio de plan (CTB-07) deberá versionarla.

-- ---------------------------------------------------------------- caja
create table app.caja (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Za-z0-9_-]{1,20}$'),
  nombre text not null check (btrim(nombre) <> ''),
  tipo text not null check (tipo in ('ingresos', 'ahorro')),
  moneda text not null check (moneda in ('BOB', 'USD')),
  cuenta_codigo text not null check (cuenta_codigo ~ '^[0-9]+$' and length(cuenta_codigo) in (1, 2, 3, 5, 7)),
  created_at timestamptz not null default now(),
  unique (org_id, codigo),
  unique (org_id, tipo, moneda), -- las 4 cajas: ingresos y ahorro, en Bs y en USD
  unique (org_id, cuenta_codigo), -- dos cajas sobre una misma cuenta mezclarían sus saldos
  unique (org_id, id)
);

create function app.caja_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.org_id <> old.org_id or new.codigo <> old.codigo or new.tipo <> old.tipo or new.moneda <> old.moneda then
    raise exception 'el código, el tipo y la moneda de una caja no cambian' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.caja_validar() from public, anon, authenticated;
create trigger caja_validar before update on app.caja for each row execute function app.caja_validar();

-- ---------------------------------------------------------------- concepto (DEC-16; CAT-01 agrega tarifas, roles y requisitos)
create table app.concepto (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Za-z0-9_-]{1,20}$'),
  nombre text not null check (btrim(nombre) <> ''),
  naturaleza text not null check (naturaleza in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia',
    'aporte_patrimonial', 'cobro_cxc', 'material', 'ahorro', 'egreso', 'traspaso')),
  serie text not null check (serie <> 'AS'), -- AS es la serie interna de los asientos: un recibo con ella chocaría con su numeración
  centro_costo_id uuid, -- fondo por defecto
  exige_persona boolean not null default false,
  activo boolean not null default true,
  created_at timestamptz not null default now(),
  unique (org_id, codigo),
  unique (org_id, id),
  foreign key (org_id, serie) references app.serie (org_id, codigo),
  foreign key (org_id, centro_costo_id) references app.centro_costo (org_id, id)
);

create function app.concepto_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.org_id <> old.org_id or new.codigo <> old.codigo then
    raise exception 'el código de un concepto no cambia' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.concepto_validar() from public, anon, authenticated;
create trigger concepto_validar before update on app.concepto for each row execute function app.concepto_validar();

-- ---------------------------------------------------------------- reglas contables (versionadas)
-- Una versión nueva rige desde vigente_desde; la de un concepto/sentido/moneda es la de mayor vigente_desde <= fecha.
-- moneda null = cualquier moneda. La regla con moneda específica gana siempre a la general; dentro de cada una rige la de mayor vigente_desde <= fecha.
create table app.regla_contable (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  concepto_id uuid not null,
  sentido text not null check (sentido in ('entrada', 'salida')),
  moneda text check (moneda in ('BOB', 'USD')),
  vigente_desde date not null check (isfinite(vigente_desde)),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  foreign key (org_id, concepto_id) references app.concepto (org_id, id),
  unique nulls not distinct (org_id, concepto_id, sentido, moneda, vigente_desde),
  unique (org_id, id)
);

-- cuenta_codigo (código fijo) o caja_ref (caja de la operación); las retenciones toman la cuenta de cada retención.
-- importe: total, neto (total - retenciones), retencion (una línea por retención), costo (cantidad x costo_unitario, siempre en Bs: DEC-07),
-- destino (importe de la caja destino) y diferencia_cambio (Bs que salen - Bs que entran; Debe si es positiva, Haber si es negativa).
create table app.regla_linea (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  regla_id uuid not null,
  n int not null check (n >= 1),
  lado text not null check (lado in ('debe', 'haber')),
  cuenta_codigo text check (cuenta_codigo ~ '^[0-9]+$' and length(cuenta_codigo) in (1, 2, 3, 5, 7)),
  caja_ref text check (caja_ref in ('origen', 'destino')),
  importe text not null check (importe in ('total', 'neto', 'retencion', 'costo', 'destino', 'diferencia_cambio')),
  con_persona boolean not null default false,
  con_fondo boolean not null default false,
  foreign key (org_id, regla_id) references app.regla_contable (org_id, id),
  unique (regla_id, n),
  unique (org_id, id),
  check (case when importe = 'retencion' then cuenta_codigo is null and caja_ref is null
              else (cuenta_codigo is null) <> (caja_ref is null) end),
  check (importe <> 'diferencia_cambio' or cuenta_codigo is not null)
);

-- Las reglas no se modifican: se reemplazan (si no se usaron) o se crea otra versión. Borrar una usada lo impide
-- la FK de asiento_linea.regla_linea_id (CTB-02b, migración siguiente).
create function app.regla_inmutable() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  raise exception 'las reglas no se modifican: crea una versión nueva' using errcode = 'P0001';
end $$;
revoke execute on function app.regla_inmutable() from public, anon, authenticated;
create trigger regla_inmutable before update on app.regla_contable for each row execute function app.regla_inmutable();
create trigger regla_inmutable before update on app.regla_linea for each row execute function app.regla_inmutable();
alter table app.regla_contable enable always trigger regla_inmutable;
alter table app.regla_linea enable always trigger regla_inmutable;

select app.auditar_tabla('app.caja');
select app.auditar_tabla('app.concepto');
select app.auditar_tabla('app.regla_contable');
select app.auditar_tabla('app.regla_linea');

-- ---------------------------------------------------------------- RLS
-- Cajas y reglas: ADM y CON. El concepto lo leen todos (AUX lo necesita para vender); AUX no lee reglas.
alter table app.caja enable row level security;
alter table app.concepto enable row level security;
alter table app.regla_contable enable row level security;
alter table app.regla_linea enable row level security;
grant select on app.caja, app.concepto, app.regla_contable, app.regla_linea to authenticated;
create policy caja_select on app.caja for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy concepto_select on app.concepto for select to authenticated
  using (org_id = (select app.org_actual()));
create policy regla_contable_select on app.regla_contable for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy regla_linea_select on app.regla_linea for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- ---------------------------------------------------------------- RPC
-- ¿La cuenta (por código, en cualquier plan) ya tiene líneas en el libro? Cambiar de cuenta a una caja con saldo, o
-- asignarle una con historia, rompería la igualdad entre el saldo de la caja y el del mayor.
create function app.cuenta_con_lineas(p_org uuid, p_codigo text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
                 where l.org_id = p_org and c.codigo = p_codigo);
$$;
revoke execute on function app.cuenta_con_lineas(uuid, text) from public, anon, authenticated;

-- Crea la caja, o cambia su nombre y su cuenta si el código ya existe (código, tipo y moneda no cambian).
create function public.guardar_caja(p_codigo text, p_nombre text, p_tipo text, p_moneda text, p_cuenta_codigo text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.caja;
  v_id uuid;
  v_plan uuid;
  v_cta app.cuenta;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_codigo is null or p_codigo !~ '^[A-Za-z0-9_-]{1,20}$' or coalesce(btrim(p_nombre), '') = ''
     or p_tipo is null or p_tipo not in ('ingresos', 'ahorro') or p_moneda is null or p_moneda not in ('BOB', 'USD')
     or p_cuenta_codigo is null or p_cuenta_codigo !~ '^[0-9]+$' or length(p_cuenta_codigo) not in (1, 2, 3, 5, 7) then
    raise exception 'caja inválida: código, nombre, tipo, moneda y código de cuenta requeridos' using errcode = 'P0001';
  end if;
  -- Misma clave que activar_plan, exclusiva: espera a los asientos en curso y los siguientes esperan a este cambio.
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  select * into v_c from app.caja c where c.org_id = v_org and c.codigo = p_codigo for update;
  if v_c.id is not null then
    if v_c.tipo <> p_tipo or v_c.moneda <> p_moneda then
      raise exception 'el tipo y la moneda de una caja no cambian' using errcode = 'P0001';
    end if;
    if v_c.cuenta_codigo = p_cuenta_codigo then
      update app.caja set nombre = btrim(p_nombre) where id = v_c.id;
      return v_c.id;
    end if;
    if app.cuenta_con_lineas(v_org, v_c.cuenta_codigo) then
      raise exception 'la cuenta % de la caja ya tiene líneas en el libro: no se cambia', v_c.cuenta_codigo using errcode = 'P0001';
    end if;
  end if;
  if app.cuenta_con_lineas(v_org, p_cuenta_codigo) then
    raise exception 'la cuenta % ya tiene líneas en el libro: no se asigna a una caja', p_cuenta_codigo using errcode = 'P0001';
  end if;
  -- Si la cuenta ya existe en el plan que rige hoy, debe servir como cuenta de caja (sin plan o sin la cuenta, se resuelve después).
  select p.id into v_plan from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= app.hoy(v_org)
  order by p.vigente_desde desc limit 1;
  select * into v_cta from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = p_cuenta_codigo;
  if found and (not v_cta.imputable or not v_cta.activa or v_cta.moneda <> p_moneda) then
    raise exception 'la cuenta % del plan vigente debe ser imputable, activa y en %', p_cuenta_codigo, p_moneda using errcode = 'P0001';
  end if;
  if v_c.id is not null then
    update app.caja set nombre = btrim(p_nombre), cuenta_codigo = p_cuenta_codigo where id = v_c.id;
    return v_c.id;
  end if;
  insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo)
  values (v_org, p_codigo, btrim(p_nombre), p_tipo, p_moneda, p_cuenta_codigo) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'ya existe una caja con ese código, o con ese tipo y moneda, o sobre esa cuenta' using errcode = 'P0001';
end $$;

-- Crea el concepto, o lo edita si el código ya existe. La serie debe existir (configurar_serie); el fondo va por código.
create function public.guardar_concepto(
  p_codigo text, p_nombre text, p_naturaleza text, p_serie text, p_fondo text, p_exige_persona boolean, p_activo boolean
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_cc uuid;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_codigo is null or p_codigo !~ '^[A-Za-z0-9_-]{1,20}$' or coalesce(btrim(p_nombre), '') = ''
     or p_naturaleza is null or p_naturaleza not in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia',
        'aporte_patrimonial', 'cobro_cxc', 'material', 'ahorro', 'egreso', 'traspaso')
     or p_serie is null or p_exige_persona is null or p_activo is null then
    raise exception 'concepto inválido: código, nombre, naturaleza, serie, exige_persona y activo requeridos' using errcode = 'P0001';
  end if;
  if p_serie = 'AS' then
    raise exception 'la serie AS es de los asientos: elige otra serie para el concepto' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.serie s where s.org_id = v_org and s.codigo = p_serie) then
    raise exception 'serie % no encontrada', p_serie using errcode = 'P0002';
  end if;
  if p_fondo is not null then
    select f.id into v_cc from app.centro_costo f where f.org_id = v_org and f.codigo = p_fondo for share;
    if not found then
      raise exception 'fondo % no encontrado', p_fondo using errcode = 'P0002';
    end if;
  end if;
  select c.id into v_id from app.concepto c where c.org_id = v_org and c.codigo = p_codigo for update;
  if found then
    update app.concepto set nombre = btrim(p_nombre), naturaleza = p_naturaleza, serie = p_serie, centro_costo_id = v_cc,
      exige_persona = p_exige_persona, activo = p_activo where id = v_id;
    return v_id;
  end if;
  insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, centro_costo_id, exige_persona, activo)
  values (v_org, p_codigo, btrim(p_nombre), p_naturaleza, p_serie, v_cc, p_exige_persona, p_activo) returning id into v_id;
  return v_id;
end $$;

-- Crea una versión de la regla (concepto, sentido, moneda) desde p_vigente_desde. Líneas:
-- [{lado, cuenta | caja, importe, persona?, fondo?}]. Si ya hay una versión con esa fecha y no se usó, la reemplaza;
-- una usada es inmutable. El orden de las versiones y su fecha respecto de los asientos lo exige el trigger.
create function public.guardar_regla(p_concepto text, p_sentido text, p_moneda text, p_vigente_desde date, p_lineas jsonb) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k uuid;
  v_regla uuid;
  v_l jsonb;
  v_n int := 0;
  v_key text;
  v_permitidas text[] := array['lado', 'cuenta', 'caja', 'importe', 'persona', 'fondo'];
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_sentido is null or p_sentido not in ('entrada', 'salida') or (p_moneda is not null and p_moneda not in ('BOB', 'USD'))
     or p_vigente_desde is null or not isfinite(p_vigente_desde) then
    raise exception 'regla inválida: sentido, moneda y vigencia' using errcode = 'P0001';
  end if;
  if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' or jsonb_array_length(p_lineas) not between 2 and 20 then
    raise exception 'las líneas deben ser una lista de 2 a 20' using errcode = 'P0001';
  end if;
  select k.id into v_k from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;

  select r.id into v_regla from app.regla_contable r
  where r.org_id = v_org and r.concepto_id = v_k and r.sentido = p_sentido and r.moneda is not distinct from p_moneda
    and r.vigente_desde = p_vigente_desde for update;
  if found then
    begin
      delete from app.regla_linea where regla_id = v_regla;
      delete from app.regla_contable where id = v_regla;
    exception when foreign_key_violation then
      raise exception 'la regla ya se usó en un asiento: es inmutable, crea una versión con otra fecha' using errcode = 'P0001';
    end;
  end if;
  insert into app.regla_contable (org_id, concepto_id, sentido, moneda, vigente_desde)
  values (v_org, v_k, p_sentido, p_moneda, p_vigente_desde) returning id into v_regla;

  for v_l in select value from jsonb_array_elements(p_lineas) loop
    v_n := v_n + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception 'línea %: no es un objeto', v_n using errcode = 'P0001';
    end if;
    for v_key in select k from jsonb_object_keys(v_l) k where k <> all (v_permitidas) order by k loop
      raise exception 'línea %: clave desconocida %', v_n, v_key using errcode = 'P0001';
    end loop;
    if jsonb_typeof(v_l -> 'lado') is distinct from 'string' or jsonb_typeof(v_l -> 'importe') is distinct from 'string'
       or jsonb_typeof(v_l -> 'cuenta') not in ('string', 'null') and v_l ? 'cuenta'
       or jsonb_typeof(v_l -> 'caja') not in ('string', 'null') and v_l ? 'caja'
       or jsonb_typeof(v_l -> 'persona') not in ('boolean', 'null') and v_l ? 'persona'
       or jsonb_typeof(v_l -> 'fondo') not in ('boolean', 'null') and v_l ? 'fondo' then
      raise exception 'línea %: tipos inválidos', v_n using errcode = 'P0001';
    end if;
    begin
      insert into app.regla_linea (org_id, regla_id, n, lado, cuenta_codigo, caja_ref, importe, con_persona, con_fondo)
      values (v_org, v_regla, v_n, v_l ->> 'lado', v_l ->> 'cuenta', v_l ->> 'caja', v_l ->> 'importe',
              coalesce((v_l ->> 'persona')::boolean, false), coalesce((v_l ->> 'fondo')::boolean, false));
    exception when check_violation then
      raise exception 'línea %: valores inválidos (lado, importe, y cuenta o caja según el importe)', v_n using errcode = 'P0001';
    end;
  end loop;
  if not exists (select 1 from app.regla_linea l where l.regla_id = v_regla and l.lado = 'debe')
     or not exists (select 1 from app.regla_linea l where l.regla_id = v_regla and l.lado = 'haber') then
    raise exception 'la regla necesita al menos una línea al Debe y una al Haber' using errcode = 'P0001';
  end if;
  return v_regla;
end $$;

-- ---------------------------------------------------------------- vistas
create view public.v_conceptos with (security_invoker = true) as
  select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo
  from app.concepto c left join app.centro_costo f on f.org_id = c.org_id and f.id = c.centro_costo_id;

-- Todas las versiones; `vigente` marca la que rige hoy (zona de la org) para su concepto, sentido y moneda.
create view public.v_reglas with (security_invoker = true) as
  select r.id as regla_id, k.codigo as concepto, r.sentido, r.moneda, r.vigente_desde,
         r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                            where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido
                              and q.moneda is not distinct from r.moneda and q.vigente_desde <= h.hoy) as vigente,
         l.n, l.lado, l.cuenta_codigo, l.caja_ref, l.importe, l.con_persona, l.con_fondo
  from app.regla_contable r
  join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
  join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
  join app.org o on o.id = r.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;
revoke all on public.v_conceptos, public.v_reglas from public, anon, authenticated;
grant select on public.v_conceptos, public.v_reglas to authenticated;

revoke execute on function
  public.guardar_caja(text, text, text, text, text),
  public.guardar_concepto(text, text, text, text, text, boolean, boolean),
  public.guardar_regla(text, text, text, date, jsonb)
from public, anon;
grant execute on function
  public.guardar_caja(text, text, text, text, text),
  public.guardar_concepto(text, text, text, text, text, boolean, boolean),
  public.guardar_regla(text, text, text, date, jsonb)
to authenticated;
