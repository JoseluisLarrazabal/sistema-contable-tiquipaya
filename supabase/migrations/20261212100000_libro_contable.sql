-- CTB-02a: libro contable (asiento y líneas). Solo base de datos; las RPC de operaciones llegan en CTB-02b.
-- Tablas 100 % inmutables: se corrige con un asiento de reversión (espejo exacto del original).

create type app.tipo_asiento as enum ('ingreso', 'egreso', 'traspaso', 'ajuste', 'apertura', 'cierre', 'traspaso_plan');

-- ---------------------------------------------------------------- helpers con la org como parámetro
-- Los triggers no tienen JWT útil (corren al COMMIT con el rol activo): usan la org de la fila.
-- Las versiones sin parámetro delegan, para no duplicar lógica.
create function app.hoy(p_org uuid) returns date
language sql stable security definer set search_path = ''
as $$
  select (now() at time zone o.zona_horaria)::date from app.org o where o.id = p_org;
$$;
revoke execute on function app.hoy(uuid) from public, anon, authenticated;

create or replace function app.hoy() returns date
language sql stable security definer set search_path = ''
as $$
  select app.hoy(app.org_actual());
$$;

create function app.exigir_periodo_abierto(p_org uuid, p_fecha date) returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_estado app.estado_periodo;
begin
  if p_fecha is null then
    raise exception 'fecha contable requerida' using errcode = 'P0001';
  end if;
  begin
    select p.estado into strict v_estado from app.periodo p
    where p.org_id = p_org and p_fecha between p.fecha_inicio and p.fecha_fin for share;
  exception when no_data_found then
    raise exception 'no existe periodo para la fecha %', p_fecha using errcode = 'P0001';
  end;
  if v_estado <> 'abierto' then
    raise exception 'el periodo de la fecha % está %', p_fecha, v_estado using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.exigir_periodo_abierto(uuid, date) from public, anon, authenticated;

create or replace function app.exigir_periodo_abierto(p_fecha date) returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  -- FOR SHARE: cambiar_estado_periodo (FOR UPDATE) espera a los registros en curso.
  perform app.exigir_periodo_abierto(app.org_actual(), p_fecha);
end $$;

-- VOLATILE a propósito: una función STABLE reutiliza el snapshot de quien la llama y no vería un plan
-- activado mientras se esperaba el bloqueo.
create function app.plan_vigente(p_org uuid, p_fecha date) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_id uuid;
begin
  select p.id into v_id from app.plan_cuentas p
  where p.org_id = p_org and p.vigente_desde <= p_fecha
  order by p.vigente_desde desc limit 1;
  if v_id is null then
    raise exception 'no hay plan de cuentas vigente al %', p_fecha using errcode = 'P0001';
  end if;
  return v_id;
end $$;
revoke execute on function app.plan_vigente(uuid, date) from public, anon, authenticated;

-- Misma clave que activar_plan / desactivar_plan. Compartido: los asientos no se bloquean entre sí, pero
-- una activación (exclusivo) espera a los que están en curso y los siguientes esperan a la activación.
create function app.bloquear_plan_compartido(p_org uuid) returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  -- El candado + snapshot por sentencia solo funciona en READ COMMITTED: en otro nivel el snapshot es de la transacción.
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'el libro exige aislamiento READ COMMITTED' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock_shared(hashtextextended('plan_cuentas:' || p_org::text, 0));
end $$;
revoke execute on function app.bloquear_plan_compartido(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- tablas
create table app.asiento (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  numero bigint not null,
  fecha date not null check (isfinite(fecha)),
  tipo app.tipo_asiento not null,
  glosa text not null check (btrim(glosa) <> ''),
  revierte_a uuid,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  txid xid8 not null, -- lo fija el trigger; las líneas solo entran en esa transacción
  constraint asiento_numero_unico unique (org_id, numero),
  constraint asiento_revierte_unico unique (org_id, revierte_a), -- se revierte una sola vez
  unique (org_id, id),
  foreign key (org_id, revierte_a) references app.asiento (org_id, id)
);
create index asiento_fecha on app.asiento (org_id, fecha);

create table app.asiento_linea (
  org_id uuid not null references app.org (id),
  asiento_id uuid not null,
  n int not null check (n >= 1),
  cuenta_id uuid not null,
  debe numeric(18, 2) not null check (debe between 0 and 9999999999999999.99),
  haber numeric(18, 2) not null check (haber between 0 and 9999999999999999.99),
  importe_me numeric(18, 2) check (importe_me between 0 and 9999999999999999.99),
  tc numeric(18, 6) check (tc > 0 and tc <= 1000),
  centro_costo_id uuid,
  persona_id uuid,
  glosa text,
  primary key (asiento_id, n),
  check ((debe > 0) <> (haber > 0)), -- Debe o Haber, nunca ambos ni ninguno
  check ((importe_me is null) = (tc is null)),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, cuenta_id) references app.cuenta (org_id, id),
  foreign key (org_id, centro_costo_id) references app.centro_costo (org_id, id),
  foreign key (org_id, persona_id) references app.persona (org_id, id)
);
create index asiento_linea_cuenta on app.asiento_linea (org_id, cuenta_id);
create index asiento_linea_persona on app.asiento_linea (org_id, persona_id) where persona_id is not null;
create index asiento_linea_fondo on app.asiento_linea (org_id, centro_costo_id) where centro_costo_id is not null;

-- ---------------------------------------------------------------- inmutabilidad
create function app.libro_inmutable() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  raise exception 'el libro contable es inmutable: se corrige con un asiento de reversión' using errcode = 'P0001';
end $$;
revoke execute on function app.libro_inmutable() from public, anon, authenticated;

create trigger inmutable before update or delete on app.asiento for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.asiento for each statement execute function app.libro_inmutable();
create trigger inmutable before update or delete on app.asiento_linea for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.asiento_linea for each statement execute function app.libro_inmutable();
-- ALWAYS: session_replication_role = replica no debe saltarlos.
alter table app.asiento enable always trigger inmutable;
alter table app.asiento enable always trigger inmutable_truncar;
alter table app.asiento_linea enable always trigger inmutable;
alter table app.asiento_linea enable always trigger inmutable_truncar;

-- ---------------------------------------------------------------- validación del asiento (BEFORE INSERT)
create function app.asiento_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  -- Antes de resolver el plan: así un asiento y una activación de plan no se cruzan.
  perform app.bloquear_plan_compartido(new.org_id);
  new.txid := pg_current_xact_id();
  new.creado_por := auth.uid();
  new.created_at := now();
  if new.fecha > app.hoy(new.org_id) then
    raise exception 'la fecha % es futura', new.fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(new.org_id, new.fecha);
  return new;
end $$;
revoke execute on function app.asiento_validar() from public, anon, authenticated;
create trigger asiento_validar before insert on app.asiento for each row execute function app.asiento_validar();

-- ---------------------------------------------------------------- validación de la línea (BEFORE INSERT)
create function app.asiento_linea_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_a app.asiento;
  v_c app.cuenta;
  v_f app.centro_costo;
  v_rev boolean; -- reversión: exenta de cuenta activa, plan y fondo vigentes
begin
  select * into v_a from app.asiento a where a.org_id = new.org_id and a.id = new.asiento_id;
  if not found or v_a.txid <> pg_current_xact_id() or v_a.created_at <> now() then
    raise exception 'las líneas solo se agregan en la transacción que crea el asiento' using errcode = 'P0001';
  end if;
  v_rev := v_a.revierte_a is not null;

  select * into v_c from app.cuenta c where c.org_id = new.org_id and c.id = new.cuenta_id for share;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if not v_c.imputable then
    raise exception 'la cuenta % no es imputable', v_c.codigo using errcode = 'P0001';
  end if;
  if not v_c.activa and not (v_rev or v_a.tipo in ('cierre', 'traspaso_plan')) then
    raise exception 'la cuenta % está inactiva', v_c.codigo using errcode = 'P0001';
  end if;
  if not (v_rev or v_a.tipo = 'traspaso_plan') and v_c.plan_id <> app.plan_vigente(new.org_id, v_a.fecha) then
    raise exception 'la cuenta % no es del plan vigente al %', v_c.codigo, v_a.fecha using errcode = 'P0001';
  end if;
  -- Un plan borrador puede cambiar de moneda o imputabilidad después: no admite asientos ni en traspaso_plan.
  if v_a.tipo = 'traspaso_plan' and not exists (
       select 1 from app.plan_cuentas p where p.org_id = new.org_id and p.id = v_c.plan_id and p.vigente_desde is not null) then
    raise exception 'la cuenta % es de un plan borrador', v_c.codigo using errcode = 'P0001';
  end if;

  if v_c.moneda = 'USD' then
    if new.importe_me is null or new.tc is null then
      raise exception 'la cuenta % es en USD: exige importe_me y tc', v_c.codigo using errcode = 'P0001';
    end if;
    if new.importe_me = 0 and not (v_a.tipo in ('ajuste', 'apertura', 'cierre', 'traspaso_plan')) then
      raise exception 'importe_me = 0 solo se admite en ajuste, apertura, cierre y traspaso_plan' using errcode = 'P0001';
    end if;
    -- Con importe_me = 0 (solo diferencia en Bs) no hay conversión que comparar.
    if new.importe_me <> 0 and abs(new.debe + new.haber - new.importe_me * new.tc) > 0.005 * new.tc + 0.01 then
      raise exception 'el importe en Bs no coincide con importe_me × tc' using errcode = 'P0001';
    end if;
  elsif new.importe_me is not null or new.tc is not null then
    raise exception 'la cuenta % es en Bs: importe_me y tc deben ser nulos', v_c.codigo using errcode = 'P0001';
  end if;

  if v_c.requiere_auxiliar and new.persona_id is null then
    raise exception 'la cuenta % exige persona', v_c.codigo using errcode = 'P0001';
  end if;
  if new.persona_id is not null
     and not exists (select 1 from app.persona p where p.org_id = new.org_id and p.id = new.persona_id) then
    raise exception 'persona no encontrada' using errcode = 'P0002';
  end if;

  if new.centro_costo_id is not null then
    select * into v_f from app.centro_costo f where f.org_id = new.org_id and f.id = new.centro_costo_id for share;
    if not found then
      raise exception 'fondo no encontrado' using errcode = 'P0002';
    end if;
    if not (v_rev or v_a.tipo in ('cierre', 'traspaso_plan'))
       and v_a.fecha not between v_f.vigente_desde and coalesce(v_f.vigente_hasta, 'infinity') then
      raise exception 'el fondo % no está vigente al %', v_f.codigo, v_a.fecha using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke execute on function app.asiento_linea_validar() from public, anon, authenticated;
create trigger asiento_linea_validar before insert on app.asiento_linea for each row execute function app.asiento_linea_validar();

-- ---------------------------------------------------------------- balance y espejo (diferido)
-- Mismo trigger en asiento y en asiento_linea: si solo estuviera en asiento, SET CONSTRAINTS ... IMMEDIATE
-- permitiría agregar una línea después del control. SECURITY DEFINER: al COMMIT corre con el rol activo
-- (p. ej. AUX), cuya RLS ocultaría las líneas. Tampoco se habilita ALWAYS: una restauración de datos lo salta.
create function app.asiento_verificar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_id uuid;
  v_a app.asiento;
  v_o app.asiento;
  v_n int;
  v_debe numeric;
  v_haber numeric;
begin
  if tg_table_name = 'asiento' then v_id := new.id; else v_id := new.asiento_id; end if;
  select * into v_a from app.asiento a where a.org_id = new.org_id and a.id = v_id;
  -- shortcut: se re-suma el asiento entero por cada línea al COMMIT (cuadrático; 4000 líneas = 2,5 s medido).
  -- Mejorar (trigger por sentencia o solo en la última línea) si un asiento supera ~1000 líneas.
  select count(*), coalesce(sum(l.debe), 0), coalesce(sum(l.haber), 0) into v_n, v_debe, v_haber
  from app.asiento_linea l where l.org_id = new.org_id and l.asiento_id = v_id;
  if v_n < 2 then
    raise exception 'el asiento % lleva menos de 2 líneas', v_a.numero using errcode = 'P0001';
  end if;
  if v_debe <> v_haber then
    raise exception 'el asiento % no balancea: Debe % y Haber %', v_a.numero, v_debe, v_haber using errcode = 'P0001';
  end if;

  if v_a.revierte_a is not null then
    select * into v_o from app.asiento o where o.org_id = new.org_id and o.id = v_a.revierte_a;
    if not found then
      raise exception 'asiento original no encontrado' using errcode = 'P0002';
    end if;
    if v_o.revierte_a is not null then
      raise exception 'una reversión no se revierte' using errcode = 'P0001';
    end if;
    if v_a.fecha < v_o.fecha then
      raise exception 'la reversión no puede ser anterior al asiento original' using errcode = 'P0001';
    end if;
    if v_a.tipo <> v_o.tipo then
      raise exception 'la reversión conserva el tipo del original' using errcode = 'P0001';
    end if;
    if exists (
      select 1
      from (select * from app.asiento_linea where org_id = new.org_id and asiento_id = v_o.id) o
      full join (select * from app.asiento_linea where org_id = new.org_id and asiento_id = v_a.id) r on r.n = o.n
      where o.n is null or r.n is null
         or (r.cuenta_id, r.debe, r.haber, r.importe_me, r.tc, r.centro_costo_id, r.persona_id)
            is distinct from (o.cuenta_id, o.haber, o.debe, o.importe_me, o.tc, o.centro_costo_id, o.persona_id)
    ) then
      raise exception 'la reversión no es el espejo exacto del asiento original' using errcode = 'P0001';
    end if;
  end if;
  return null;
end $$;
revoke execute on function app.asiento_verificar() from public, anon, authenticated;
create constraint trigger asiento_balance after insert on app.asiento
  deferrable initially deferred for each row execute function app.asiento_verificar();
create constraint trigger asiento_balance after insert on app.asiento_linea
  deferrable initially deferred for each row execute function app.asiento_verificar();

-- ---------------------------------------------------------------- RLS
-- Sin auditoría (app.auditar_tabla): ya guardan autor y fecha y son inmutables; auditarlas costaría ~220 MB/año.
alter table app.asiento enable row level security;
alter table app.asiento_linea enable row level security;
grant select on app.asiento, app.asiento_linea to authenticated;
create policy asiento_select on app.asiento for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy asiento_linea_select on app.asiento_linea for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- ---------------------------------------------------------------- bitácora de serie
-- Solo el avance exacto (ultimo + 1, usada = true, nada más cambia) no se audita; cualquier otro cambio sí,
-- incluidos un retroceso o reinicio de ultimo.
drop trigger auditar_upd on app.serie;
create trigger auditar_upd after update on app.serie for each row
  when (old.* is distinct from new.* and not (new.usada and new.ultimo = old.ultimo + 1
        and (to_jsonb(old) - 'ultimo' - 'usada') = (to_jsonb(new) - 'ultimo' - 'usada')))
  execute function app.auditar('org_id');
alter table app.serie enable always trigger auditar_upd;

-- ---------------------------------------------------------------- cambios en lo ya mergeado (punto 13)
-- Van en los triggers de las tablas, no en las RPC: cubren también el SQL directo. activar_plan y
-- desactivar_plan ya toman el bloqueo exclusivo antes de actualizar, y cerrar_centro_costo el FOR UPDATE del fondo.
create or replace function app.plan_cuentas_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.vigente_desde is distinct from old.vigente_desde then
    if current_setting('transaction_isolation') <> 'read committed' then
      raise exception 'el libro exige aislamiento READ COMMITTED' using errcode = 'P0001';
    end if;
    -- Misma clave que activar_plan (reentrante): también el SQL directo espera a los asientos en curso.
    perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || old.org_id::text, 0));
  end if;
  if old.vigente_desde is not null and new.vigente_desde is distinct from old.vigente_desde then
    if new.vigente_desde is not null or exists (
         select 1 from app.plan_cuentas p where p.org_id = old.org_id and p.vigente_desde > old.vigente_desde) then
      raise exception 'la vigencia de un plan activo no cambia' using errcode = 'P0001';
    end if;
  end if;
  if old.vigente_desde is null and new.vigente_desde is not null
     and exists (select 1 from app.asiento a where a.org_id = new.org_id and a.fecha >= new.vigente_desde) then
    raise exception 'ya hay asientos con fecha igual o posterior a %: el plan no puede regir desde esa fecha', new.vigente_desde
      using errcode = 'P0001';
  end if;
  if old.vigente_desde is not null and new.vigente_desde is null and exists (
       select 1 from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
       where c.org_id = old.org_id and c.plan_id = old.id) then
    raise exception 'el plan tiene asientos: no vuelve a borrador' using errcode = 'P0001';
  end if;
  return new;
end $$;

create or replace function app.centro_costo_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.codigo <> old.codigo or new.vigente_desde <> old.vigente_desde then
    raise exception 'el código y el inicio de vigencia de un fondo no cambian' using errcode = 'P0001';
  end if;
  -- Cierre y traspaso_plan no exigen fondo vigente, y las reversiones tampoco: no cuentan.
  if new.vigente_hasta is not null and new.vigente_hasta is distinct from old.vigente_hasta and exists (
       select 1 from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
       where l.org_id = new.org_id and l.centro_costo_id = new.id and a.fecha > new.vigente_hasta
         and a.revierte_a is null and a.tipo not in ('cierre', 'traspaso_plan')) then
    raise exception 'el fondo tiene asientos posteriores al %', new.vigente_hasta using errcode = 'P0001';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- funciones internas (sin RPC pública)
-- Número JSON con escala máxima; las cadenas ("NaN", "Infinity") y los redondeos silenciosos se rechazan.
create function app.num_json(p jsonb, p_campo text, p_escala int) returns numeric
language plpgsql immutable set search_path = ''
as $$
declare v numeric;
begin
  if p is null or jsonb_typeof(p) = 'null' then
    return null;
  end if;
  if jsonb_typeof(p) <> 'number' then
    raise exception '% debe ser un número', p_campo using errcode = 'P0001';
  end if;
  v := (p #>> '{}')::numeric;
  if v <> round(v, p_escala) then
    raise exception '% admite como máximo % decimales', p_campo, p_escala using errcode = 'P0001';
  end if;
  if v < 0 or v >= 10000000000000000 then
    raise exception '% fuera de rango', p_campo using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke execute on function app.num_json(jsonb, text, int) from public, anon, authenticated;

-- Inserta asiento y líneas ya resueltas (cuenta_id, centro_costo_id). Todo lo que puede esperar un bloqueo va
-- antes del número: la fila de la serie AS se retiene hasta el COMMIT y serializa a todos los asientos.
create function app.insertar_asiento(
  p_fecha date, p_tipo app.tipo_asiento, p_glosa text, p_revierte_a uuid, p_lineas jsonb
) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
begin
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, p_fecha);
  perform 1 from app.cuenta c
  where c.org_id = v_org and c.id in (select (x ->> 'cuenta_id')::uuid from jsonb_array_elements(p_lineas) x) for share;
  perform 1 from app.centro_costo f
  where f.org_id = v_org and f.id in (select (x ->> 'centro_costo_id')::uuid from jsonb_array_elements(p_lineas) x) for share;

  insert into app.serie (org_id, codigo, nombre) values (v_org, 'AS', 'Asientos') on conflict (org_id, codigo) do nothing;
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, revierte_a)
  values (v_org, app.siguiente_numero('AS'), p_fecha, p_tipo, btrim(p_glosa), p_revierte_a)
  returning id into v_id;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc, centro_costo_id, persona_id, glosa)
  select v_org, v_id, x.n, x.cuenta_id, x.debe, x.haber, x.importe_me, x.tc, x.centro_costo_id, x.persona_id, x.glosa
  from jsonb_to_recordset(p_lineas) as x (n int, cuenta_id uuid, debe numeric, haber numeric, importe_me numeric,
                                          tc numeric, centro_costo_id uuid, persona_id uuid, glosa text)
  order by x.n;
  return v_id;
end $$;
revoke execute on function app.insertar_asiento(date, app.tipo_asiento, text, uuid, jsonb) from public, anon, authenticated;

-- Líneas: [{cuenta (código), debe, haber, importe_me, tc, centro_costo (código), persona_id, glosa}], n = orden del
-- arreglo. En traspaso_plan cada línea indica además plan (código del plan), porque usa cuentas de dos planes.
-- El balance y el mínimo de líneas se verifican al COMMIT (trigger diferido).
create function app.crear_asiento(p_fecha date, p_tipo app.tipo_asiento, p_glosa text, p_lineas jsonb) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan uuid;
  v_plan_linea uuid;
  v_res jsonb[] := '{}'::jsonb[]; -- asignación por índice: O(1) por línea (concatenar jsonb es cuadrático)
  v_l jsonb;
  v_n int := 0;
  v_k text;
  v_cuenta uuid;
  v_cc uuid;
  v_pers uuid;
  v_debe numeric;
  v_haber numeric;
  v_me numeric;
  v_tc numeric;
  v_permitidas text[] := array['cuenta', 'debe', 'haber', 'importe_me', 'tc', 'centro_costo', 'persona_id', 'glosa', 'plan'];
begin
  if p_fecha is null or not isfinite(p_fecha) or p_tipo is null then
    raise exception 'fecha y tipo son obligatorios' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_glosa), '') = '' then
    raise exception 'la glosa es obligatoria' using errcode = 'P0001';
  end if;
  if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' then
    raise exception 'las líneas deben ser una lista' using errcode = 'P0001';
  end if;

  -- El bloqueo va en su propia sentencia: el plan se lee después, con un snapshot que ve lo confirmado mientras se esperaba.
  perform app.bloquear_plan_compartido(v_org);
  if p_tipo <> 'traspaso_plan' then
    v_plan := app.plan_vigente(v_org, p_fecha);
  end if;

  for v_l in select value from jsonb_array_elements(p_lineas) loop
    v_n := v_n + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception 'línea %: no es un objeto', v_n using errcode = 'P0001';
    end if;
    for v_k in select k from jsonb_object_keys(v_l) k where k <> all (v_permitidas) order by k loop
      raise exception 'línea %: clave desconocida %', v_n, v_k using errcode = 'P0001';
    end loop;
    if jsonb_typeof(v_l -> 'cuenta') is distinct from 'string' then
      raise exception 'línea %: la cuenta es obligatoria (código)', v_n using errcode = 'P0001';
    end if;

    if p_tipo = 'traspaso_plan' then
      if jsonb_typeof(v_l -> 'plan') is distinct from 'string' then
        raise exception 'línea %: traspaso_plan exige el plan de cada cuenta', v_n using errcode = 'P0001';
      end if;
      select p.id into v_plan_linea from app.plan_cuentas p
      where p.org_id = v_org and p.codigo = v_l ->> 'plan' and p.vigente_desde is not null;
      if not found then
        raise exception 'línea %: plan % no encontrado', v_n, v_l ->> 'plan' using errcode = 'P0002';
      end if;
    elsif v_l ? 'plan' then
      raise exception 'línea %: plan solo se indica en traspaso_plan', v_n using errcode = 'P0001';
    else
      v_plan_linea := v_plan;
    end if;
    select c.id into v_cuenta from app.cuenta c
    where c.org_id = v_org and c.plan_id = v_plan_linea and c.codigo = v_l ->> 'cuenta';
    if not found then
      raise exception 'línea %: cuenta % no encontrada en el plan', v_n, v_l ->> 'cuenta' using errcode = 'P0002';
    end if;

    v_debe := coalesce(app.num_json(v_l -> 'debe', 'debe', 2), 0);
    v_haber := coalesce(app.num_json(v_l -> 'haber', 'haber', 2), 0);
    if (v_debe > 0) = (v_haber > 0) then
      raise exception 'línea %: lleva Debe o Haber (uno solo, mayor que cero)', v_n using errcode = 'P0001';
    end if;
    v_me := app.num_json(v_l -> 'importe_me', 'importe_me', 2);
    v_tc := app.num_json(v_l -> 'tc', 'tc', 6);

    v_cc := null;
    if jsonb_typeof(v_l -> 'centro_costo') = 'string' then
      select f.id into v_cc from app.centro_costo f where f.org_id = v_org and f.codigo = v_l ->> 'centro_costo';
      if not found then
        raise exception 'línea %: fondo % no encontrado', v_n, v_l ->> 'centro_costo' using errcode = 'P0002';
      end if;
    elsif jsonb_typeof(v_l -> 'centro_costo') not in ('null') and v_l ? 'centro_costo' then
      raise exception 'línea %: el fondo se indica por código', v_n using errcode = 'P0001';
    end if;

    v_pers := null;
    if jsonb_typeof(v_l -> 'persona_id') = 'string' then
      if not pg_input_is_valid(v_l ->> 'persona_id', 'uuid') then
        raise exception 'línea %: persona_id inválido', v_n using errcode = 'P0001';
      end if;
      v_pers := (v_l ->> 'persona_id')::uuid;
    elsif v_l ? 'persona_id' and jsonb_typeof(v_l -> 'persona_id') <> 'null' then
      raise exception 'línea %: persona_id inválido', v_n using errcode = 'P0001';
    end if;

    v_res[v_n] := jsonb_build_object(
      'n', v_n, 'cuenta_id', v_cuenta, 'debe', v_debe, 'haber', v_haber, 'importe_me', v_me, 'tc', v_tc,
      'centro_costo_id', v_cc, 'persona_id', v_pers, 'glosa', nullif(btrim(v_l ->> 'glosa'), ''));
  end loop;
  return app.insertar_asiento(p_fecha, p_tipo, p_glosa, null, to_jsonb(v_res));
end $$;
revoke execute on function app.crear_asiento(date, app.tipo_asiento, text, jsonb) from public, anon, authenticated;

-- Espejo exacto del original, con su tipo. Una sola vez: el FOR NO KEY UPDATE sobre el original serializa a dos
-- sesiones simultáneas (la segunda ve, al despertar, la reversión de la primera).
create function app.revertir_asiento(p_id uuid, p_fecha date, p_glosa text) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.asiento;
begin
  if p_fecha is null or coalesce(btrim(p_glosa), '') = '' then
    raise exception 'la fecha y la glosa son obligatorias' using errcode = 'P0001';
  end if;
  select * into v_o from app.asiento a where a.id = p_id and a.org_id = v_org for no key update;
  if not found then
    raise exception 'asiento no encontrado' using errcode = 'P0002';
  end if;
  if v_o.revierte_a is not null then
    raise exception 'una reversión no se revierte' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.asiento r where r.org_id = v_org and r.revierte_a = v_o.id) then
    raise exception 'el asiento % ya fue revertido', v_o.numero using errcode = 'P0001';
  end if;
  if p_fecha < v_o.fecha then
    raise exception 'la reversión no puede ser anterior al asiento original' using errcode = 'P0001';
  end if;
  return app.insertar_asiento(p_fecha, v_o.tipo, p_glosa, v_o.id, (
    select jsonb_agg(jsonb_build_object(
      'n', l.n, 'cuenta_id', l.cuenta_id, 'debe', l.haber, 'haber', l.debe, 'importe_me', l.importe_me, 'tc', l.tc,
      'centro_costo_id', l.centro_costo_id, 'persona_id', l.persona_id, 'glosa', l.glosa) order by l.n)
    from app.asiento_linea l where l.org_id = v_org and l.asiento_id = v_o.id));
end $$;
revoke execute on function app.revertir_asiento(uuid, date, text) from public, anon, authenticated;
