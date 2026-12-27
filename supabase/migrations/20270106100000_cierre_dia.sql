-- BAN-01 / ARQ: cierre del día, ajuste de arqueo y pase automático a banco (docs/plan-cierre-a-banco.md; el número de cada punto va en el comentario).
-- Orden de bloqueos (puntos 23 y 27): cierre (candado de aviso por organización) → plan → periodo → cajas por id → series.
-- Las operaciones toman el candado del cierre COMPARTIDO; precierre, reapertura y cierre, EXCLUSIVO. Como es lo primero que toma todo camino, quien lo tiene
-- exclusivo no tiene operaciones en curso delante y ninguna operación puede estar esperándolo con una caja en la mano.

-- ============================================================ tablas
create table app.precierre (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  fecha date not null check (isfinite(fecha)), -- D: la barrera es «hasta D» (punto 24)
  clave text not null check (btrim(clave) <> '' and length(clave) <= 80),
  creado_por uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  unique (org_id, clave),
  unique (org_id, id)
);
create table app.precierre_saldo (
  org_id uuid not null references app.org (id),
  precierre_id uuid not null,
  caja_id uuid not null,
  saldo numeric(18, 2) not null, -- saldo según el sistema al precierre (punto 1)
  primary key (precierre_id, caja_id),
  foreign key (org_id, precierre_id) references app.precierre (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id)
);
create table app.precierre_fin (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  precierre_id uuid not null unique, -- un precierre termina una sola vez: reapertura o cierre
  tipo text not null check (tipo in ('reapertura', 'cierre')),
  motivo text,
  clave text not null check (btrim(clave) <> '' and length(clave) <= 80),
  creado_por uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  txid xid8 not null default pg_current_xact_id(), -- el pase solo nace en la transacción de su cierre
  check (tipo = 'cierre' or motivo is not null),
  unique (org_id, clave),
  unique (org_id, id),
  foreign key (org_id, precierre_id) references app.precierre (org_id, id)
);
create table app.cierre_caja (
  org_id uuid not null references app.org (id),
  fin_id uuid not null,
  caja_id uuid not null,
  conteo_id uuid,
  contado numeric(18, 2),
  saldo_libros numeric(18, 2) not null,
  importe numeric(18, 2) not null default 0,
  destino_id uuid,
  operacion_id uuid unique,
  primary key (fin_id, caja_id),
  foreign key (org_id, fin_id) references app.precierre_fin (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id),
  foreign key (org_id, conteo_id) references app.arqueo_conteo (org_id, id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
create table app.arqueo_ajuste (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  conteo_id uuid not null,
  motivo text not null,
  respaldo text not null,
  clave text not null check (btrim(clave) <> '' and length(clave) <= 80),
  preparado_por uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  unique (org_id, clave),
  unique (org_id, conteo_id), -- un conteo se regulariza una sola vez
  unique (org_id, id),
  foreign key (org_id, conteo_id) references app.arqueo_conteo (org_id, id)
);
create table app.arqueo_ajuste_hecho (
  org_id uuid not null references app.org (id),
  ajuste_id uuid primary key,
  operacion_id uuid not null unique,
  autorizado_por uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  foreign key (org_id, ajuste_id) references app.arqueo_ajuste (org_id, id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
-- Cuentas del ajuste (punto 9); sin fila valen las del plan modelo.
create table app.cierre_config (
  org_id uuid primary key references app.org (id),
  cuenta_faltante text not null default '6410101',
  cuenta_sobrante text not null default '4310103',
  pase_salta_domingo boolean not null default false
);

alter table app.caja add column destino_id uuid; -- banco que recibe el pase (punto 13); null = no hay pase
alter table app.caja add foreign key (org_id, destino_id) references app.caja (org_id, id);
alter table app.operacion add column origen text check (origen in ('arqueo_ajuste', 'cierre_pase'));
alter table app.arqueo_conteo add column precierre_id uuid;
alter table app.arqueo_conteo add column motivo text;
-- Última operación de la caja al contar, de cualquier fecha (hasta_seq solo llega al día que se cuenta): dice qué existía ya.
-- El 0 es para los conteos anteriores a esta columna; para ellos vale hasta_seq (greatest de las dos).
alter table app.arqueo_conteo add column corte bigint not null default 0;
alter table app.arqueo_conteo alter column corte drop default;
-- Día que cubrió el arqueo cerrado del que parte la ventana: «ya visto» es seq <= desde_seq Y con fecha hasta ese día.
-- null en los conteos anteriores a esta columna (entonces no había fechas posteriores): basta desde_seq.
alter table app.arqueo_conteo add column desde_fecha date;
alter table app.arqueo_conteo add foreign key (org_id, precierre_id) references app.precierre (org_id, id);
-- Los conceptos del ajuste nunca se activan: así no aparecen en ingresos ni egresos.
alter table app.concepto add constraint concepto_ajuste_inactivo check (serie <> 'AJ' or not activo);

comment on table app.precierre is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Precierre del día","registro":["fecha"]}';
comment on table app.precierre_saldo is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Saldo congelado del precierre","registro":["precierre_id","caja_id"]}';
comment on table app.precierre_fin is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Reapertura o cierre del día","registro":["precierre_id"]}';
comment on table app.cierre_caja is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Cierre del día por caja","registro":["fin_id","caja_id"]}';
comment on table app.arqueo_ajuste is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Ajuste de arqueo preparado","registro":["conteo_id"]}';
comment on table app.arqueo_ajuste_hecho is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Ajuste de arqueo autorizado","registro":["ajuste_id"]}';
-- Fecha del pase («por confirmar»): el día siguiente; si se configura, el de un cierre de sábado pasa al lunes.
create function app.fecha_pase(p_org uuid, p_dia date) returns date
language sql stable security definer set search_path = ''
as $$
  select p_dia + case when extract(isodow from p_dia + 1) = 7
    and exists (select 1 from app.cierre_config x where x.org_id = p_org and x.pase_salta_domingo) then 2 else 1 end
$$;
revoke execute on function app.fecha_pase(uuid, date) from public, anon, authenticated;
comment on table app.cierre_config is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Cuentas del ajuste de arqueo","registro":["org_id"]}';

create function app.cierre_inmutable() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  raise exception 'el precierre, el cierre y los ajustes no se modifican' using errcode = 'P0001';
end $$;
revoke execute on function app.cierre_inmutable() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['precierre', 'precierre_saldo', 'precierre_fin', 'cierre_caja', 'arqueo_ajuste', 'arqueo_ajuste_hecho'] loop
    execute format('create trigger inmutable before update or delete on app.%I for each row execute function app.cierre_inmutable()', t);
    execute format('create trigger inmutable_truncar before truncate on app.%I for each statement execute function app.cierre_inmutable()', t);
    execute format('alter table app.%I enable always trigger inmutable', t);
    execute format('alter table app.%I enable always trigger inmutable_truncar', t);
  end loop;
  foreach t in array array['precierre', 'precierre_saldo', 'precierre_fin', 'cierre_caja', 'arqueo_ajuste', 'arqueo_ajuste_hecho', 'cierre_config'] loop
    execute format('select app.auditar_tabla(%L)', 'app.' || t);
    execute format('alter table app.%I enable row level security', t);
    execute format('grant select on app.%I to authenticated', t);
    execute format('create policy %I on app.%I for select to authenticated using (org_id = app.org_actual() and app.rol_actual() in (''ADM'', ''CON''))', t || '_select', t);
  end loop;
end $$;

-- Quién autoriza un ajuste de arqueo y, por tanto, quién lo puede anular. Está consultado al CEO: cambiarlo es cambiar esta línea.
create function app.puede_autorizar_ajuste() returns boolean
language sql stable security definer set search_path = ''
as $$ select coalesce(app.rol_actual() = any (array['ADM']::app.rol[]), false) $$;
revoke execute on function app.puede_autorizar_ajuste() from public, anon, authenticated;

-- Dos personas (punto 10): se exige aquí, no en la RPC, para que no haya un camino que la salte.
create function app.ajuste_hecho_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from app.arqueo_ajuste a where a.org_id = new.org_id and a.id = new.ajuste_id and a.preparado_por = new.autorizado_por) then
    raise exception 'Quien preparó el ajuste no puede autorizarlo: lo autoriza otra persona.' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.ajuste_hecho_validar() from public, anon, authenticated;
create trigger ajuste_hecho_validar before insert on app.arqueo_ajuste_hecho for each row execute function app.ajuste_hecho_validar();
alter table app.arqueo_ajuste_hecho enable always trigger ajuste_hecho_validar;

create function app.caja_destino_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.destino_id is not null and (new.tipo = 'banco' or not exists (select 1 from app.caja b
       where b.org_id = new.org_id and b.id = new.destino_id and b.tipo = 'banco' and b.moneda = new.moneda)) then
    raise exception 'El destino de una caja de efectivo es una cuenta de banco de su misma moneda.' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.caja_destino_validar() from public, anon, authenticated;
create trigger caja_destino_validar before insert or update on app.caja for each row execute function app.caja_destino_validar();

-- ============================================================ candado y barrera
create function app.bloquear_cierre(p_org uuid) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'el libro exige aislamiento READ COMMITTED' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('cierre:' || p_org::text, 0));
end $$;
revoke execute on function app.bloquear_cierre(uuid) from public, anon, authenticated;

create or replace function app.bloquear_plan_compartido(p_org uuid)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  -- El candado + snapshot por sentencia solo funciona en READ COMMITTED: en otro nivel el snapshot es de la transacción.
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'el libro exige aislamiento READ COMMITTED' using errcode = 'P0001';
  end if;
  -- Primero el del cierre del día (punto 27): todo camino que registra pasa por aquí antes de tomar cajas o series.
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || p_org::text, 0));
  perform pg_advisory_xact_lock_shared(hashtextextended('plan_cuentas:' || p_org::text, 0));
end $function$;

-- guardar_regla llega aquí con el concepto ya bloqueado: si tomara el candado del cierre se cruzaría con el cierre, que bloquea ese concepto.
create or replace function app.cuenta_deuda_reservada()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if new.cuenta_codigo is not null then
    perform pg_advisory_xact_lock_shared(hashtextextended('plan_cuentas:' || new.org_id::text, 0)); -- marcar_cuenta_deuda toma la clave exclusiva
    if exists (select 1 from app.cuenta_deuda d where d.org_id = new.org_id and d.cuenta_codigo = new.cuenta_codigo) then
      raise exception 'la cuenta % lleva el saldo por deuda: se mueve desde Cuentas por cobrar o por pagar, no con una regla ni con una retención', new.cuenta_codigo
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end $function$;

-- El precierre o cierre que manda: el de fecha más alta entre los no reabiertos (punto 24).
create function app.barrera_cierre(p_org uuid) returns table (precierre_id uuid, fecha date, cerrado boolean, quien text, cuando text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.fecha, f.id is not null,
         (select u.email::text from auth.users u where u.id = coalesce(f.creado_por, p.creado_por)),
         to_char(coalesce(f.created_at, p.created_at) at time zone o.zona_horaria, 'DD/MM "a las" HH24:MI')
  from app.precierre p
  join app.org o on o.id = p.org_id
  left join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id
  where p.org_id = p_org and f.tipo is distinct from 'reapertura'
  order by p.fecha desc, p.created_at desc limit 1
$$;
revoke execute on function app.barrera_cierre(uuid) from public, anon, authenticated;

create function app.rechazo_cierre(p_org uuid, p_fecha date) returns text
language sql stable security definer set search_path = ''
as $$
  select case when b.cerrado
      then format('El día %s ya está cerrado (lo cerró %s el %s): no entran operaciones con esa fecha ni anteriores.', to_char(b.fecha, 'DD/MM/YYYY'), coalesce(b.quien, '—'), b.cuando)
      else format('El día %s está en precierre (lo hizo %s el %s): no entran operaciones con esa fecha ni anteriores. Contabilidad puede reabrirlo.', to_char(b.fecha, 'DD/MM/YYYY'), coalesce(b.quien, '—'), b.cuando)
    end
  from app.barrera_cierre(p_org) b where p_fecha <= b.fecha
$$;
revoke execute on function app.rechazo_cierre(uuid, date) from public, anon, authenticated;

-- El ÚNICO punto de la barrera (punto 3): toda operación, venga de donde venga, se inserta en app.operacion.
-- El nombre va antes de «operacion_validar» a propósito (los triggers corren en orden alfabético).
create function app.operacion_cierre() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_msg text;
begin
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || new.org_id::text, 0));
  -- Deshacer un ajuste vale lo mismo que autorizarlo: si no, quien cuenta lo anula y saca el sobrante sin que quede diferencia.
  if new.revierte_a is not null and not app.puede_autorizar_ajuste()
     and exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = 'arqueo_ajuste') then
    raise exception 'Un ajuste de arqueo solo lo anula quien puede autorizarlo (Administración).' using errcode = 'P0001';
  end if;
  if new.origen = 'arqueo_ajuste' then
    -- Solo el ajuste preparado, por el importe de su conteo, que sigue siendo el último de la caja.
    if new.revierte_a is not null or new.caja_destino_id is not null or not exists (
         select 1 from app.arqueo_ajuste a join app.arqueo_conteo c on c.org_id = a.org_id and c.id = a.conteo_id
         where a.org_id = new.org_id and new.idempotency_key = 'ajuste:' || a.id and c.caja_id = new.caja_id
           and new.total = abs(c.diferencia) and new.sentido = case when c.diferencia > 0 then 'entrada' else 'salida' end
           and not exists (select 1 from app.arqueo_ajuste_hecho h where h.org_id = a.org_id and h.ajuste_id = a.id)
           and not exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n)) then
      raise exception 'el ajuste no corresponde a un conteo vigente' using errcode = 'P0001';
    end if;
    -- Lo único que entra durante el precierre (punto 8): el ajuste de un conteo de ESE precierre, con su fecha.
    if exists (select 1 from app.precierre p
               join app.arqueo_conteo c on c.org_id = p.org_id and c.precierre_id = p.id
               join app.arqueo_ajuste a on a.org_id = c.org_id and a.conteo_id = c.id
               where p.org_id = new.org_id and new.idempotency_key = 'ajuste:' || a.id and new.fecha = p.fecha
                 and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)) then
      return new;
    end if;
  elsif new.origen = 'cierre_pase' then
    if new.revierte_a is not null or not exists (
         select 1 from app.precierre_fin f
         join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
         join app.caja k on k.org_id = f.org_id and k.id = new.caja_id
         where f.org_id = new.org_id and f.tipo = 'cierre' and f.txid = pg_current_xact_id() and new.fecha = app.fecha_pase(new.org_id, p.fecha)
           and k.tipo <> 'banco' and k.destino_id = new.caja_destino_id) then
      raise exception 'el pase a banco solo nace del cierre del día' using errcode = 'P0001';
    end if;
  elsif new.serie = 'AJ' and new.revierte_a is null then
    raise exception 'la serie AJ es de los ajustes de arqueo' using errcode = 'P0001';
  end if;
  v_msg := app.rechazo_cierre(new.org_id, new.fecha);
  if v_msg is not null then
    raise exception '%', v_msg using errcode = 'P0001', hint = 'precierre';
  end if;
  return new;
end $$;
revoke execute on function app.operacion_cierre() from public, anon, authenticated;
create trigger operacion_cierre before insert on app.operacion for each row execute function app.operacion_cierre();

-- ============================================================ excepciones del pase y del ajuste en las validaciones
create or replace function app.operacion_validar()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_c app.caja;
  v_d app.caja;
  v_p app.operacion;
begin
  perform app.bloquear_plan_compartido(new.org_id);
  new.txid := pg_current_xact_id();
  new.creado_por := auth.uid();
  new.created_at := now();
  -- Solo el pase del cierre lleva fecha de mañana (punto 15); operacion_cierre ya comprobó que es de un cierre.
  if new.fecha > app.hoy(new.org_id) and new.origen is distinct from 'cierre_pase' then
    raise exception 'la fecha % es futura', new.fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(new.org_id, new.fecha);
  -- Con plan activo, una fecha anterior al primero no podría contabilizarse nunca (y bloquearía el cierre del periodo).
  if exists (select 1 from app.plan_cuentas p where p.org_id = new.org_id and p.vigente_desde is not null)
     and not exists (select 1 from app.plan_cuentas p where p.org_id = new.org_id and p.vigente_desde <= new.fecha) then
    raise exception 'la fecha % es anterior al primer plan de cuentas', new.fecha using errcode = 'P0001';
  end if;

  -- Anular una operación sin asiento cancela el par: solo dentro de su mes, que sigue abierto porque tiene pendientes.
  -- El original se bloquea antes de mirar su asiento: contabilizarlo y anularlo a la vez se serializan.
  if new.revierte_a is not null then
    select * into v_p from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a for update;
    if found and date_trunc('month', new.fecha) <> date_trunc('month', v_p.fecha)
       and not exists (select 1 from app.asiento a where a.org_id = new.org_id and a.operacion_id = v_p.id) then
      raise exception 'la operación % aún no tiene asiento: anúlala con una fecha de su mismo mes (%) o contabilízala antes',
        v_p.numero, to_char(v_p.fecha, 'YYYY-MM') using errcode = 'P0001';
    end if;
  end if;

  -- Cajas por id: dos operaciones simultáneas sobre las mismas cajas se serializan sin cruzarse.
  perform 1 from app.caja k where k.org_id = new.org_id and k.id in (new.caja_id, new.caja_destino_id) order by k.id for update;
  select * into v_c from app.caja k where k.org_id = new.org_id and k.id = new.caja_id;
  if not found then
    raise exception 'caja no encontrada' using errcode = 'P0002';
  end if;
  if v_c.moneda <> new.moneda then
    raise exception 'la moneda de la operación debe ser la de la caja %', v_c.codigo using errcode = 'P0001';
  end if;
  if new.caja_destino_id is not null then
    select * into v_d from app.caja k where k.org_id = new.org_id and k.id = new.caja_destino_id;
    if not found then
      raise exception 'caja destino no encontrada' using errcode = 'P0002';
    end if;
    if v_d.moneda = v_c.moneda and new.importe_destino <> new.total then
      raise exception 'entre cajas de la misma moneda el importe destino es el total' using errcode = 'P0001';
    end if;
    if v_d.moneda <> v_c.moneda and new.tc is null then
      raise exception 'el cambio entre monedas exige tc' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $function$;

create or replace function app.asiento_validar()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_op app.operacion;
  v_orig app.asiento;
begin
  -- Antes de resolver el plan: así un asiento y una activación de plan no se cruzan.
  perform app.bloquear_plan_compartido(new.org_id);
  new.txid := pg_current_xact_id();
  new.creado_por := auth.uid();
  new.created_at := now();
  if new.fecha > app.hoy(new.org_id) and not exists (select 1 from app.operacion o
       where o.org_id = new.org_id and o.id = new.operacion_id and o.origen = 'cierre_pase') then
    raise exception 'la fecha % es futura', new.fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(new.org_id, new.fecha);

  select * into v_orig from app.asiento a where a.org_id = new.org_id and a.id = new.revierte_a; -- sin fila: campos nulos
  if new.operacion_id is not null then
    select * into v_op from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
    if v_op.fecha <> new.fecha then
      raise exception 'el asiento lleva la fecha de su operación (%)', v_op.fecha using errcode = 'P0001';
    end if;
    if v_op.revierte_a is null then
      if new.revierte_a is not null then
        raise exception 'solo la anulación de una operación revierte un asiento de operación' using errcode = 'P0001';
      end if;
      if new.tipo::text <> (case when v_op.caja_destino_id is not null then 'traspaso'
                                 when v_op.sentido = 'entrada' then 'ingreso' else 'egreso' end) then
        raise exception 'el tipo del asiento no corresponde a la operación' using errcode = 'P0001';
      end if;
    elsif v_orig.operacion_id is distinct from v_op.revierte_a then
      raise exception 'la anulación revierte el asiento de su operación original' using errcode = 'P0001';
    end if;
  elsif v_orig.operacion_id is not null then
    raise exception 'el asiento pertenece a una operación: se revierte anulándola' using errcode = 'P0001';
  end if;
  return new;
end $function$;

create or replace function app.operacion_tesoreria()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_ct text;
  v_dt text;
  v_valor numeric;
begin
  select k.tipo into v_ct from app.caja k where k.org_id = new.org_id and k.id = new.caja_id;
  if new.caja_destino_id is not null then
    select k.tipo into v_dt from app.caja k where k.org_id = new.org_id and k.id = new.caja_destino_id;
  end if;
  if v_ct = 'banco' or v_dt = 'banco' then
    if new.caja_destino_id is null then
      raise exception 'Una cuenta de banco solo se mueve con traspasos: los cobros y los pagos son en efectivo.' using errcode = 'P0001';
    end if;
    -- El ahorro sale a banco solo con el pase del cierre, hacia el destino de su caja (punto 19), y vuelve solo al anular ese pase.
    if (v_ct = 'ahorro' or v_dt = 'ahorro') and new.origen is distinct from 'cierre_pase' and not exists (
         select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = 'cierre_pase') then
      raise exception 'La caja de ahorro no se traspasa: es dinero de los socios en custodia y se guarda separado.' using errcode = 'P0001';
    end if;
  end if;
  if new.tc is not null and new.revierte_a is null then
    perform pg_advisory_xact_lock_shared(hashtextextended('tipo_cambio:' || new.org_id::text || ':' || new.fecha::text, 0));
    select t.valor into v_valor from app.tipo_cambio t where t.org_id = new.org_id and t.fecha = new.fecha;
    if v_valor is not null and v_valor <> new.tc then
      raise exception 'El tipo de cambio de la operación (%) no es el registrado para el % (%).', new.tc, to_char(new.fecha, 'DD/MM/YYYY'), v_valor
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end $function$;

-- El pase no «usa» la tasa de mañana: registrarla después no debe quedar bloqueado.
create or replace function app.tasas_vivas(p_org uuid, p_fecha date)
 returns setof numeric
 language sql
 stable security definer
 set search_path to ''
as $function$
  select o.tc from app.operacion o where o.org_id = p_org and o.fecha = p_fecha and o.tc is not null and o.revierte_a is null
    and o.origen is distinct from 'cierre_pase'
    and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)
  union all
  select l.tc from app.asiento a join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id
  where a.org_id = p_org and a.fecha = p_fecha and l.tc is not null and a.operacion_id is null and a.revierte_a is null
    and a.tipo not in ('cierre', 'traspaso_plan')
    and not exists (select 1 from app.asiento r where r.org_id = a.org_id and r.revierte_a = a.id)
    and not exists (select 1 from app.obligacion_movimiento m where m.org_id = a.org_id and m.asiento_id = a.id and m.clase = 'aplicacion');
$function$;

do $$
declare v_def text;
begin
  -- Único cambio: el concepto del ajuste está siempre inactivo. Se reescribe desde la definición vigente para no copiar 80 líneas.
  select pg_get_functiondef('app.operacion_hija_validar()'::regprocedure) into v_def;
  if position('if not v_k.activo then' in v_def) = 0 then
    raise exception 'operacion_hija_validar cambió: revisar esta migración';
  end if;
  execute replace(v_def, 'if not v_k.activo then', 'if not v_k.activo and v_o.origen is distinct from ''arqueo_ajuste'' then');
end $$;

-- ============================================================ arqueo
-- Anulaciones del periodo que abarca un conteo (punto 7): desde el último día cerrado hasta el día del conteo.
create function app.arqueo_anulaciones(p_org uuid, p_conteo uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with c as (
    select x.*, coalesce((select p.fecha from app.precierre p where p.org_id = x.org_id and p.id = x.precierre_id), x.fecha) as dia
    from app.arqueo_conteo x where x.org_id = p_org and x.id = p_conteo
  ), previo as (
    select max(p.fecha) as fecha from c
    join app.precierre p on p.org_id = c.org_id and p.fecha < c.dia
    join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, c.dia), 'anulacion', app.recibo_texto(r.serie, r.numero),
      'importe', r.total, 'motivo', r.motivo, 'usuario', (select u.email::text from auth.users u where u.id = r.creado_por),
      'fecha', r.fecha, 'hora', to_char(r.created_at at time zone g.zona_horaria, 'HH24:MI')) order by r.seq), '[]'::jsonb)
  from c
  cross join previo
  join app.org g on g.id = c.org_id
  join app.operacion r on r.org_id = c.org_id and r.revierte_a is not null and (r.caja_id = c.caja_id or r.caja_destino_id = c.caja_id)
    and r.seq <= c.hasta_seq and r.fecha <= c.dia
    and case when previo.fecha is null then r.seq > c.desde_seq or r.fecha = c.dia else r.fecha > previo.fecha end
  join app.operacion o on o.org_id = r.org_id and o.id = r.revierte_a
$$;
revoke execute on function app.arqueo_anulaciones(uuid, uuid) from public, anon, authenticated;

-- Lo movido por cada usuario: lo que este conteo ve (hasta su día) y el arqueo cerrado anterior no vio. Así siempre
-- saldo inicial + movido = esperado, y lo cobrado con fecha posterior al día que se cierra sale en el arqueo siguiente.
drop function app.arqueo_usuarios(uuid, uuid, bigint, bigint);
create function app.arqueo_usuarios(p_org uuid, p_conteo uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('usuario', t.email, 'entradas', t.entradas, 'salidas', t.salidas, 'neto', t.neto,
                                               'operaciones', t.n, 'anulaciones', t.anulaciones) order by t.email), '[]'::jsonb)
  from (
    select coalesce(u.email::text, '(sin usuario)') as email,
           coalesce(sum(m.delta) filter (where m.delta > 0), 0)::numeric(18, 2) as entradas,
           (-coalesce(sum(m.delta) filter (where m.delta < 0), 0))::numeric(18, 2) as salidas,
           sum(m.delta)::numeric(18, 2) as neto, count(*) as n, count(*) filter (where m.revierte_a is not null) as anulaciones
    from app.arqueo_conteo c
    join app.caja_movimiento m on m.org_id = c.org_id and m.caja_id = c.caja_id
      and m.fecha <= coalesce((select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id), c.fecha)
    join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id and o.seq <= c.hasta_seq
      and not (o.seq <= c.desde_seq and m.fecha <= coalesce(c.desde_fecha, 'infinity'))
    left join auth.users u on u.id = o.creado_por
    where c.org_id = p_org and c.id = p_conteo
    group by coalesce(u.email::text, '(sin usuario)')) t
$$;
revoke execute on function app.arqueo_usuarios(uuid, uuid) from public, anon, authenticated;

create or replace function app.arqueo_conteo_json(p_org uuid, p_id uuid)
 returns jsonb
 language sql
 stable security definer
 set search_path to ''
as $function$
  select jsonb_build_object(
    'conteo_id', c.id, 'caja_id', k.id, 'caja_codigo', k.codigo, 'caja_nombre', k.nombre, 'moneda', c.moneda,
    'org_nombre', g.nombre, 'fecha', c.fecha, 'hora', to_char(c.created_at at time zone g.zona_horaria, 'HH24:MI'),
    'usuario', (select u.email::text from auth.users u where u.id = c.creado_por),
    'cortes', c.detalle, 'contado', c.contado, 'esperado', c.esperado, 'diferencia', c.diferencia, 'saldo_inicial', c.saldo_inicial,
    'usuarios', app.arqueo_usuarios(c.org_id, c.id),
    'dia', (select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id),
    'motivo', c.motivo,
    'anulaciones', app.arqueo_anulaciones(c.org_id, c.id),
    'ajuste', (select jsonb_build_object('motivo', j.motivo, 'respaldo', j.respaldo,
        'preparado_por', (select u.email::text from auth.users u where u.id = j.preparado_por),
        'autorizado_por', (select u.email::text from auth.users u where u.id = h.autorizado_por),
        'recibo', (select app.recibo_texto(o.serie, o.numero) from app.operacion o where o.org_id = h.org_id and o.id = h.operacion_id),
        'anulado', exists (select 1 from app.operacion r where r.org_id = h.org_id and r.revierte_a = h.operacion_id))
      from app.arqueo_ajuste j left join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id
      where j.org_id = c.org_id and j.conteo_id = c.id),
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
$function$;

-- El precierre vigente (sin reapertura ni cierre). Solo hay uno (punto 25).
create function app.precierre_vigente(p_org uuid) returns app.precierre
language sql stable security definer set search_path = ''
as $$
  select p.* from app.precierre p where p.org_id = p_org
    and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)
  order by p.created_at desc limit 1
$$;
revoke execute on function app.precierre_vigente(uuid) from public, anon, authenticated;

-- La diferencia de un conteo puede estar ya corregida, y ajustarla la corregiría dos veces, si: (a) después de contar se anuló algo que
-- ya existía al contar, o (b) con fecha posterior al día que se cuenta se anuló algo de ese día, que un conteo de ese día no ve aunque se
-- repita. Devuelve qué decir, o null.
create function app.conteo_superado(p_org uuid, p_conteo uuid) returns text
language sql stable security definer set search_path = ''
as $$
  with c as (
    select x.*, coalesce((select p.fecha from app.precierre p where p.org_id = x.org_id and p.id = x.precierre_id), x.fecha) as dia,
           greatest(x.corte, x.hasta_seq) as visto
    from app.arqueo_conteo x where x.org_id = p_org and x.id = p_conteo
  )
  select case when v.fuera_del_dia
      then format('Con fecha posterior al %s se anuló %s, de ese día: la diferencia puede estar ya corregida. %s',
             to_char(c.dia, 'DD/MM/YYYY'), app.recibo_texto(o.serie, o.numero),
             case when c.precierre_id = (app.precierre_vigente(p_org)).id then 'Cierra o reabre el día y cuenta la caja de nuevo.'
                  else 'Cuenta de nuevo la caja.' end)
      else format('Después de este conteo se anuló %s, que ya estaba registrado al contar: cuenta de nuevo la caja.', app.recibo_texto(o.serie, o.numero)) end
  from c
  join app.operacion r on r.org_id = c.org_id and r.revierte_a is not null and (r.caja_id = c.caja_id or r.caja_destino_id = c.caja_id)
  join app.operacion o on o.org_id = r.org_id and o.id = r.revierte_a
  cross join lateral (select r.fecha > c.dia and o.fecha <= c.dia as fuera_del_dia) v
  where v.fuera_del_dia or (r.seq > c.visto and o.seq <= c.visto)
  order by v.fuera_del_dia desc, r.seq limit 1 -- primero la que contar de nuevo no resuelve
$$;
revoke execute on function app.conteo_superado(uuid, uuid) from public, anon, authenticated;

-- El siguiente conteo de la caja corrige uno anterior del mismo momento (punto 6): pide motivo.
create function app.conteo_pide_motivo(p_org uuid, p_caja uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.arqueo_conteo c where c.org_id = p_org and c.caja_id = p_caja
    and case when (app.precierre_vigente(p_org)).id is not null then c.precierre_id = (app.precierre_vigente(p_org)).id
             else c.precierre_id is null and c.fecha = app.hoy(p_org) end)
$$;
revoke execute on function app.conteo_pide_motivo(uuid, uuid) from public, anon, authenticated;

drop function public.registrar_conteo(text, uuid, jsonb);
create function public.registrar_conteo(p_clave text, p_caja uuid, p_cortes jsonb, p_motivo text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_ultima bigint;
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
  if length(v_motivo) > 300 or v_motivo ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'El motivo admite hasta 300 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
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

  -- 1) cierre y plan (compartidos) 2) periodo 3) la caja: desde aquí nadie registra en ella hasta el COMMIT.
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform 1 from app.periodo p where p.org_id = v_org and v_hoy between p.fecha_inicio and p.fecha_fin for share;
  perform 1 from app.caja k where k.org_id = v_org and k.id = p_caja for update;
  v_pre := app.precierre_vigente(v_org);
  if v_motivo is null and app.conteo_pide_motivo(v_org, p_caja) then
    raise exception 'Esta caja ya se contó: escribe el motivo del nuevo conteo.' using errcode = 'P0001', hint = 'motivo';
  end if;
  if length(v_motivo) < 3 then
    raise exception 'Escribe el motivo del nuevo conteo (al menos 3 letras).' using errcode = 'P0001';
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
                                 desde_seq, hasta_seq, fecha, precierre_id, motivo, corte, desde_fecha)
  values (v_org, p_caja, v_k.moneda, p_clave, v_huella, v_det, v_contado, v_esperado, v_contado - v_esperado, v_inicial,
          v_desde, greatest(v_desde, v_hasta), v_hoy, v_pre.id, v_motivo, v_ultima, v_desde_fecha)
  returning id into v_id;
  return app.arqueo_conteo_json(v_org, v_id);
end $function$;
revoke execute on function public.registrar_conteo(text, uuid, jsonb, text) from public, anon;
grant execute on function public.registrar_conteo(text, uuid, jsonb, text) to authenticated;

create or replace function public.cerrar_arqueo(p_conteo uuid, p_justificacion text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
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
  -- El mismo orden que registrar_conteo y el cierre del día (punto 23): plan, periodo, caja.
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform 1 from app.periodo p where p.org_id = v_org and v_hoy between p.fecha_inicio and p.fecha_fin for share;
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
  if exists (select 1 from app.precierre_fin f where f.org_id = v_org and f.precierre_id = v_c.precierre_id and f.tipo = 'reapertura') then
    raise exception 'Ese conteo es de un precierre que se reabrió: cuenta de nuevo.' using errcode = 'P0001';
  end if;
  if v_c.diferencia <> 0 and v_just is null then
    raise exception 'La caja no cuadra: para cerrar el arqueo escribe la justificación.' using errcode = 'P0001';
  end if;
  insert into app.arqueo (org_id, caja_id, conteo_id, justificacion) values (v_org, v_c.caja_id, p_conteo, v_just);
  return app.arqueo_conteo_json(v_org, p_conteo);
end $function$;

create or replace function public.arqueo_datos(p_caja uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
declare
  v_org uuid := app.org_actual();
  v_k app.caja;
  v_pre app.precierre;
  v_pend uuid;
  v_ult uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_k from app.caja k where k.org_id = v_org and k.id = p_caja;
  if not found then
    raise exception 'Caja no encontrada.' using errcode = 'P0002';
  end if;
  v_pre := app.precierre_vigente(v_org);
  select c.id into v_pend from app.arqueo_conteo c
  where c.org_id = v_org and c.caja_id = p_caja and not exists (select 1 from app.arqueo a where a.org_id = c.org_id and a.conteo_id = c.id)
    and not exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n)
    -- En precierre, un conteo anterior no sirve: no se ofrece cerrarlo. El de un precierre reabierto, tampoco.
    and (v_pre.id is null or c.precierre_id = v_pre.id)
    and not exists (select 1 from app.precierre_fin f where f.org_id = c.org_id and f.precierre_id = c.precierre_id and f.tipo = 'reapertura')
  order by c.n desc limit 1;
  select a.conteo_id into v_ult from app.arqueo a where a.org_id = v_org and a.caja_id = p_caja order by a.created_at desc, a.id limit 1;
  return jsonb_build_object(
    'caja', jsonb_build_object('id', v_k.id, 'codigo', v_k.codigo, 'nombre', v_k.nombre, 'tipo', v_k.tipo, 'moneda', v_k.moneda),
    'cortes', to_jsonb(app.cortes_arqueo(v_k.moneda)),
    'precierre', case when v_pre.id is not null then v_pre.fecha end,
    'posterior', case when v_pre.id is not null then (select coalesce(sum(m.delta), 0) from app.caja_movimiento m
                        where m.org_id = v_org and m.caja_id = p_caja and m.fecha > v_pre.fecha) end,
    'esperado', (select coalesce(sum(m.delta), 0) from app.caja_movimiento m
                  where m.org_id = v_org and m.caja_id = p_caja and m.fecha <= coalesce(v_pre.fecha, app.hoy(v_org))),
    'pide_motivo', app.conteo_pide_motivo(v_org, p_caja),
    'pendiente', case when v_pend is not null then app.arqueo_conteo_json(v_org, v_pend) end,
    'ultimo', case when v_ult is not null then app.arqueo_conteo_json(v_org, v_ult) end);
end $function$;

drop function public.arqueos_anteriores(uuid, integer);
create function public.arqueos_anteriores(p_caja uuid, p_limite integer default 30)
 returns table (conteo_id uuid, fecha date, hora text, usuario text, contado numeric, esperado numeric, diferencia numeric, estado text, justificacion text, motivo text)
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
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
         a.justificacion, c.motivo
  from app.arqueo_conteo c
  join app.org g on g.id = c.org_id
  left join app.arqueo a on a.org_id = c.org_id and a.conteo_id = c.id
  where c.org_id = v_org and c.caja_id = p_caja
  order by c.n desc
  limit p_limite;
end $function$;
revoke execute on function public.arqueos_anteriores(uuid, integer) from public, anon;
grant execute on function public.arqueos_anteriores(uuid, integer) to authenticated;

-- La ventana de anulación dice de antemano lo que la base va a rechazar (punto 2 y 20).
create or replace function public.recibos_anulables(p_operacion uuid default null::uuid, p_grupo uuid default null::uuid)
 returns table(operacion_id uuid, recibo text, serie text, concepto text, semana integer, gestion integer, total numeric, moneda text, caja text, fecha date, hora text, usuario text, anulado boolean, anulable boolean, motivo_no text)
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_rechazo text;
  v_grupo uuid := p_grupo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_rol := app.rol_actual();
  v_hoy := app.hoy(v_org);
  v_rechazo := app.rechazo_cierre(v_org, v_hoy);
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
          where l.org_id = o.org_id and l.operacion_id = o.id)
         || coalesce((select ' · semanas ' || string_agg(g.lista, '; ' order by g.gestion)
                      from (select c.gestion, string_agg(c.semana::text, ', ' order by c.semana) || ' de ' || c.gestion as lista, count(*) as n
                            from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and c.semana is not null group by c.gestion) g
                      having sum(g.n) > 1), ''),
         (select min(l.semana) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         (select min(l.gestion) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         o.total, o.moneda, k.codigo, o.fecha, to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
         (select u.email::text from auth.users u where u.id = o.creado_por),
         x.anulado,
         not x.anulado and not x.sin_asiento and v_rechazo is null and o.fecha <= v_hoy and (v_rol = 'ADM' or o.fecha = v_hoy)
           and (o.origen is distinct from 'arqueo_ajuste' or app.puede_autorizar_ajuste()),
         case when x.anulado then 'Ya está anulado.'
              when o.origen = 'arqueo_ajuste' and not app.puede_autorizar_ajuste() then 'Es un ajuste de arqueo: solo lo anula quien puede autorizarlo (Administración).'
              when v_rechazo is not null then v_rechazo
              when o.fecha > v_hoy then 'Es del ' || to_char(o.fecha, 'DD/MM/YYYY') || ': se puede anular desde ese día.'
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
end $function$;

-- ============================================================ precierre, ajuste y cierre
-- Estado de cada caja de efectivo al día D. La usan la pantalla y el cierre: lo que se avisa es lo que se registra (punto 18).
create function app.cierre_cajas(p_org uuid, p_fecha date, p_precierre uuid)
returns table (caja_id uuid, codigo text, nombre text, moneda text, saldo numeric, requerida boolean, conteo_id uuid, contado numeric,
               diferencia numeric, sirve boolean, cerrado boolean, destino_id uuid, destino_codigo text, destino_nombre text, importe numeric, posterior numeric)
language sql stable security definer set search_path = ''
as $$
  with previo as (
    select max(p.fecha) as fecha from app.precierre p
    join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
    where p.org_id = p_org and p.fecha < p_fecha
  )
  select k.id, k.codigo, k.nombre, k.moneda, s.saldo,
         s.saldo <> 0 or exists (select 1 from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
             where m.org_id = p_org and m.caja_id = k.id and m.fecha <= p_fecha and m.fecha > coalesce(previo.fecha, '-infinity')
               and o.origen is distinct from 'cierre_pase'),
         c.id, c.contado, c.diferencia,
         c.precierre_id is not distinct from p_precierre and c.id is not null and p_precierre is not null,
         a.id is not null,
         b.id, b.codigo, b.nombre,
         -- Lo contado, sin pasar del saldo según libros HASTA D (puntos 17 y 26).
         case when b.id is not null and c.precierre_id = p_precierre and a.id is not null then greatest(least(c.contado, s.saldo), 0) else 0 end,
         -- Lo que entró o salió con fecha posterior a D: está en la caja física y no en el saldo de D.
         (select coalesce(sum(m.delta), 0) from app.caja_movimiento m where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha)
  from app.caja k
  cross join previo
  cross join lateral (select coalesce(sum(m.delta), 0) as saldo from app.caja_movimiento m
                      where m.org_id = p_org and m.caja_id = k.id and m.fecha <= p_fecha) s
  left join lateral (select x.* from app.arqueo_conteo x where x.org_id = p_org and x.caja_id = k.id order by x.n desc limit 1) c on true
  left join app.arqueo a on a.org_id = p_org and a.conteo_id = c.id
  left join app.caja b on b.org_id = p_org and b.id = k.destino_id
  where k.org_id = p_org and k.tipo <> 'banco'
$$;
revoke execute on function app.cierre_cajas(uuid, date, uuid) from public, anon, authenticated;

-- Qué días se pueden precerrar (punto 25): hoy, o el último con operaciones si después de él no hay ninguna.
create function app.fechas_precierre(p_org uuid) returns date[]
language sql stable security definer set search_path = ''
as $$
  with x as (
    select app.hoy(p_org) as hoy,
      (select max(o.fecha) from app.operacion o where o.org_id = p_org and o.origen is distinct from 'cierre_pase') as ultima,
      (select b.fecha from app.barrera_cierre(p_org) b) as cerrada
  )
  select coalesce(array_agg(f order by f desc), '{}') from x,
    lateral (select x.hoy as f union select x.ultima where x.ultima < x.hoy) d
  where (x.cerrada is null or f > x.cerrada)
    -- Un pase fechado después de f (el lunes, por un cierre de sábado) no está en el saldo de f: cerrar f lo pasaría dos veces.
    and not exists (select 1 from app.operacion o where o.org_id = p_org and o.origen = 'cierre_pase' and o.fecha > f)
$$;
revoke execute on function app.fechas_precierre(uuid) from public, anon, authenticated;

create function public.cierre_estado() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_pre app.precierre;
  v_cerrada date;
  v_desde date;
  v_dia date;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  v_pre := app.precierre_vigente(v_org);
  v_dia := coalesce(v_pre.fecha, v_hoy);
  select b.fecha into v_cerrada from app.barrera_cierre(v_org) b where b.cerrado;
  -- Punto 22: días anteriores a hoy que quedaron sin cerrar (solo después del primer cierre).
  select min(o.fecha) into v_desde from app.operacion o
  where o.org_id = v_org and o.origen is distinct from 'cierre_pase' and o.fecha > v_cerrada and o.fecha < v_hoy;
  return jsonb_build_object(
    'hoy', v_hoy,
    'dia', v_dia,
    'manana', app.fecha_pase(v_org, v_dia),
    'precierre', case when v_pre.id is not null then (select jsonb_build_object('id', v_pre.id, 'fecha', v_pre.fecha,
        'hora', to_char(v_pre.created_at at time zone o.zona_horaria, 'DD/MM HH24:MI'),
        'usuario', (select u.email::text from auth.users u where u.id = v_pre.creado_por)) from app.org o where o.id = v_org) end,
    'fechas', case when v_pre.id is null then to_jsonb(app.fechas_precierre(v_org)) else '[]'::jsonb end,
    'sin_cerrar_desde', v_desde,
    'ultimo_cierre', (
      select jsonb_build_object('fecha', p.fecha, 'hora', to_char(f.created_at at time zone g.zona_horaria, 'DD/MM HH24:MI'),
        'usuario', (select u.email::text from auth.users u where u.id = f.creado_por),
        'pases', coalesce((select jsonb_agg(jsonb_build_object('caja', k.nombre, 'banco', b.nombre, 'moneda', k.moneda, 'importe', cc.importe,
              'recibo', app.recibo_texto(o.serie, o.numero), 'fecha', o.fecha,
              'anulado', exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)) order by k.codigo)
            from app.cierre_caja cc
            join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id
            join app.operacion o on o.org_id = cc.org_id and o.id = cc.operacion_id
            join app.caja b on b.org_id = cc.org_id and b.id = cc.destino_id
            where cc.org_id = f.org_id and cc.fin_id = f.id), '[]'::jsonb))
      from app.precierre_fin f
      join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
      join app.org g on g.id = f.org_id
      where f.org_id = v_org and f.tipo = 'cierre' order by p.fecha desc limit 1),
    'cajas', coalesce((select jsonb_agg(to_jsonb(x) order by x.codigo) from app.cierre_cajas(v_org, v_dia, v_pre.id) x), '[]'::jsonb),
    'autoriza_ajustes', app.puede_autorizar_ajuste(),
    -- Diferencias sin regularizar: el último conteo de cada caja, si no cuadró y no tiene ajuste autorizado. Un ajuste anulado
    -- devuelve la suya (la del conteo que ajustó) hasta que la caja se cuente otra vez. Con el día en precierre, si se anuló con
    -- fecha posterior, contar ese día otra vez no lo ve («ciego»): se muestra el último conteo, cuadre o no, hasta cerrar o reabrir.
    'diferencias', coalesce((
      select jsonb_agg(jsonb_build_object('conteo_id', c.id, 'caja_id', k.id, 'caja_nombre', k.nombre, 'moneda', c.moneda, 'diferencia', c.diferencia,
          'fecha', c.fecha, 'dia', (select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id),
          'ajustable', m.razon is null, 'razon', m.razon,
          'ajuste', case when j.id is not null and z.recibo is null then jsonb_build_object('id', j.id, 'motivo', j.motivo, 'respaldo', j.respaldo,
              'preparado_por', (select u.email::text from auth.users u where u.id = j.preparado_por), 'es_mio', j.preparado_por = auth.uid()) end)
        order by k.codigo)
      from app.caja k
      join lateral (select x.* from app.arqueo_conteo x where x.org_id = k.org_id and x.caja_id = k.id order by x.n desc limit 1) u on true
      left join lateral (select y.conteo_id, app.recibo_texto(o.serie, o.numero) as recibo,
            coalesce(o.fecha <= v_pre.fecha and r.fecha > v_pre.fecha, false) as ciego
          from app.arqueo_ajuste y
          join app.arqueo_conteo t on t.org_id = y.org_id and t.id = y.conteo_id
          join app.arqueo_ajuste_hecho h on h.org_id = y.org_id and h.ajuste_id = y.id
          join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
          join app.operacion r on r.org_id = o.org_id and r.revierte_a = o.id and r.seq > u.hasta_seq
          where y.org_id = k.org_id and t.caja_id = k.id order by ciego desc, r.seq desc limit 1) z on true
      join app.arqueo_conteo c on c.org_id = k.org_id and c.id = case when not z.ciego then z.conteo_id else u.id end
      left join app.arqueo_ajuste j on j.org_id = c.org_id and j.conteo_id = c.id
      cross join lateral (select case
          when z.ciego then format('El ajuste %s se anuló con fecha posterior al %s: cierra o reabre el día y cuenta la caja de nuevo.',
            z.recibo, to_char(v_pre.fecha, 'DD/MM/YYYY'))
          when z.recibo is not null then format('El ajuste %s se anuló: cuenta de nuevo la caja.', z.recibo)
          when case when v_pre.id is not null then c.precierre_id is distinct from v_pre.id
                    else exists (select 1 from app.precierre_fin f where f.org_id = c.org_id and f.precierre_id = c.precierre_id and f.tipo = 'reapertura') end
            then 'Ese conteo ya no sirve: cuenta de nuevo la caja.'
          else app.conteo_superado(c.org_id, c.id) end as razon) m
      where k.org_id = v_org and (c.diferencia <> 0 or z.ciego)
        and (z.recibo is not null or not exists (select 1 from app.arqueo_ajuste_hecho h where h.org_id = v_org and h.ajuste_id = j.id))), '[]'::jsonb));
end $$;

create function public.precierre_dia(p_clave text, p_fecha date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_prev app.precierre;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  perform app.bloquear_cierre(v_org);
  select * into v_prev from app.precierre p where p.org_id = v_org and p.clave = p_clave;
  if found then
    if v_prev.fecha is distinct from p_fecha then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    -- Repetir un envío cuyo precierre ya se reabrió no lo rehace: decir «hecho» dejaría el día abierto.
    if exists (select 1 from app.precierre_fin f where f.org_id = v_org and f.precierre_id = v_prev.id and f.tipo = 'reapertura') then
      raise exception 'Ese precierre ya se reabrió: haz el precierre de nuevo.' using errcode = 'P0001';
    end if;
    return public.cierre_estado();
  end if;
  if (app.precierre_vigente(v_org)).id is not null then
    raise exception 'Ya hay un precierre del día %: ciérralo o reábrelo antes de hacer otro.',
      to_char((app.precierre_vigente(v_org)).fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if p_fecha is null or not (p_fecha = any (app.fechas_precierre(v_org))) then
    raise exception 'Ese día no se puede precerrar: solo hoy, o el último con operaciones si después no hay ninguna.' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, p_fecha);
  insert into app.precierre (org_id, fecha, clave) values (v_org, p_fecha, p_clave)
  returning id into v_id;
  insert into app.precierre_saldo (org_id, precierre_id, caja_id, saldo)
  select v_org, v_id, x.caja_id, x.saldo from app.cierre_cajas(v_org, p_fecha, v_id) x;
  return public.cierre_estado();
end $$;

create function public.reabrir_dia(p_clave text, p_precierre uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text := btrim(p_motivo);
  v_prev app.precierre_fin;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if v_motivo is null or length(v_motivo) not between 3 and 300
     or v_motivo ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'Escribe el motivo de la reapertura (de 3 a 300 letras).' using errcode = 'P0001';
  end if;
  perform app.bloquear_cierre(v_org);
  select * into v_prev from app.precierre_fin f where f.org_id = v_org and f.clave = p_clave;
  if found then
    if v_prev.tipo <> 'reapertura' or v_prev.precierre_id <> p_precierre or v_prev.motivo <> v_motivo then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return public.cierre_estado();
  end if;
  if not exists (select 1 from app.precierre p where p.org_id = v_org and p.id = p_precierre) then
    raise exception 'Precierre no encontrado.' using errcode = 'P0002';
  end if;
  select * into v_prev from app.precierre_fin f where f.org_id = v_org and f.precierre_id = p_precierre;
  if found then
    raise exception '%', case v_prev.tipo when 'cierre' then 'El día ya está cerrado: no se reabre. Un error se corrige con una anulación en otro día.'
                                           else 'Ese precierre ya se reabrió.' end using errcode = 'P0001';
  end if;
  insert into app.precierre_fin (org_id, precierre_id, tipo, motivo, clave) values (v_org, p_precierre, 'reapertura', v_motivo, p_clave);
  return public.cierre_estado();
end $$;

create function public.preparar_ajuste(p_clave text, p_conteo uuid, p_motivo text, p_respaldo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_mal constant text := '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_motivo text := btrim(p_motivo);
  v_respaldo text := btrim(p_respaldo);
  v_prev app.arqueo_ajuste;
  v_c app.arqueo_conteo;
  v_pre app.precierre;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if v_motivo is null or length(v_motivo) not between 3 and 300 or v_motivo ~ v_mal then
    raise exception 'Escribe el motivo del ajuste (de 3 a 300 letras).' using errcode = 'P0001';
  end if;
  if v_respaldo is null or length(v_respaldo) not between 1 and 200 or v_respaldo ~ v_mal then
    raise exception 'Escribe el respaldo del ajuste (acta, informe o nota; hasta 200 letras).' using errcode = 'P0001';
  end if;
  select * into v_c from app.arqueo_conteo c where c.org_id = v_org and c.id = p_conteo;
  if not found then
    raise exception 'Conteo no encontrado.' using errcode = 'P0002';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_c.caja_id for update;
  select * into v_prev from app.arqueo_ajuste j where j.org_id = v_org and j.clave = p_clave;
  if found then
    if v_prev.conteo_id <> p_conteo or v_prev.motivo <> v_motivo or v_prev.respaldo <> v_respaldo or v_prev.preparado_por is distinct from auth.uid() then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return app.arqueo_conteo_json(v_org, p_conteo);
  end if;
  if exists (select 1 from app.arqueo_ajuste j join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id
             join app.operacion r on r.org_id = h.org_id and r.revierte_a = h.operacion_id where j.org_id = v_org and j.conteo_id = p_conteo) then
    raise exception 'El ajuste de ese conteo se anuló: cuenta de nuevo la caja.' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.arqueo_ajuste j where j.org_id = v_org and j.conteo_id = p_conteo) then
    raise exception 'Ese conteo ya tiene un ajuste preparado.' using errcode = 'P0001';
  end if;
  if v_c.diferencia = 0 then
    raise exception 'Ese conteo cuadra: no hay nada que ajustar.' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.arqueo_conteo x where x.org_id = v_org and x.caja_id = v_c.caja_id and x.n > v_c.n) then
    raise exception 'Hay un conteo más reciente en esta caja: ajusta ese.' using errcode = 'P0001';
  end if;
  v_pre := app.precierre_vigente(v_org);
  if (v_pre.id is not null and v_c.precierre_id is distinct from v_pre.id)
     or exists (select 1 from app.precierre_fin f where f.org_id = v_org and f.precierre_id = v_c.precierre_id and f.tipo = 'reapertura') then
    raise exception 'Ese conteo ya no sirve: cuenta de nuevo la caja.' using errcode = 'P0001';
  end if;
  if app.conteo_superado(v_org, p_conteo) is not null then
    raise exception '%', app.conteo_superado(v_org, p_conteo) using errcode = 'P0001';
  end if;
  insert into app.arqueo_ajuste (org_id, conteo_id, motivo, respaldo, clave) values (v_org, p_conteo, v_motivo, v_respaldo, p_clave);
  return app.arqueo_conteo_json(v_org, p_conteo);
end $$;

create function public.autorizar_ajuste(p_ajuste uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_j app.arqueo_ajuste;
  v_c app.arqueo_conteo;
  v_k app.caja;
  v_h app.arqueo_ajuste_hecho;
  v_pre app.precierre;
  v_hoy date;
  v_fecha date;
  v_plan uuid;
  v_cuenta app.cuenta;
  v_de_caja app.cuenta;
  v_codigo text;
  v_falta boolean;
  v_concepto uuid;
  v_total numeric;
  v_tc numeric;
  v_bs numeric;
  v_glosa text;
  v_id uuid;
  v_num bigint;
  v_lc jsonb;
  v_lk jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if not app.puede_autorizar_ajuste() then
    raise exception 'rol insuficiente' using errcode = '42501';
  end if;
  select * into v_j from app.arqueo_ajuste j where j.org_id = v_org and j.id = p_ajuste;
  if not found then
    raise exception 'Ajuste no encontrado.' using errcode = 'P0002';
  end if;
  select * into v_c from app.arqueo_conteo c where c.org_id = v_org and c.id = v_j.conteo_id;
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  v_pre := app.precierre_vigente(v_org);
  -- En precierre lleva la fecha del día que se cierra; otro día, la de ese día (punto 11).
  v_fecha := case when v_pre.id is not null and v_c.precierre_id = v_pre.id then v_pre.fecha else v_hoy end;
  perform app.exigir_periodo_abierto(v_org, v_fecha);
  select * into v_k from app.caja k where k.org_id = v_org and k.id = v_c.caja_id for update;
  select * into v_h from app.arqueo_ajuste_hecho h where h.org_id = v_org and h.ajuste_id = p_ajuste;
  if found then
    if v_h.autorizado_por is distinct from auth.uid() then
      raise exception 'Ese ajuste ya está autorizado.' using errcode = 'P0001';
    end if;
    return app.arqueo_conteo_json(v_org, v_c.id);
  end if;
  if exists (select 1 from app.arqueo_conteo x where x.org_id = v_org and x.caja_id = v_c.caja_id and x.n > v_c.n)
     or (v_pre.id is not null and v_c.precierre_id is distinct from v_pre.id)
     or exists (select 1 from app.precierre_fin f where f.org_id = v_org and f.precierre_id = v_c.precierre_id and f.tipo = 'reapertura') then
    raise exception 'El conteo de ese ajuste ya no es el vigente: cuenta de nuevo y prepara otro.' using errcode = 'P0001';
  end if;
  if app.conteo_superado(v_org, v_c.id) is not null then
    raise exception '%', app.conteo_superado(v_org, v_c.id) using errcode = 'P0001';
  end if;

  v_falta := v_c.diferencia < 0;
  v_total := abs(v_c.diferencia);
  select case when v_falta then x.cuenta_faltante else x.cuenta_sobrante end into v_codigo from app.cierre_config x where x.org_id = v_org;
  v_codigo := coalesce(v_codigo, case when v_falta then '6410101' else '4310103' end);
  v_plan := app.plan_vigente(v_org, v_fecha);
  select * into v_cuenta from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_codigo;
  if not found or not v_cuenta.activa or not v_cuenta.imputable then
    raise exception 'La cuenta % del % no está en el plan o está inactiva: actívala en Configuración, Plan de cuentas.', v_codigo,
      case when v_falta then 'faltante' else 'sobrante' end using errcode = 'P0001';
  end if;
  select * into v_de_caja from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_k.cuenta_codigo;
  if not found then
    raise exception 'La cuenta de la caja % no está en el plan de cuentas.', v_k.codigo using errcode = 'P0001';
  end if;

  -- El concepto y la serie del ajuste: se crean la primera vez; el concepto queda inactivo para que nadie lo elija.
  insert into app.serie (org_id, codigo, nombre, anio) values (v_org, 'AJ', 'Ajustes de arqueo', extract(year from v_fecha)) on conflict (org_id, codigo) do nothing;
  insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, activo)
  values (v_org, case when v_falta then 'ARQ-FALTANTE' else 'ARQ-SOBRANTE' end, case when v_falta then 'Faltante de arqueo' else 'Sobrante de arqueo' end,
          case when v_falta then 'egreso' else 'ingreso_libre' end, 'AJ', false)
  on conflict (org_id, codigo) do nothing;
  select k.id into v_concepto from app.concepto k where k.org_id = v_org and k.codigo = case when v_falta then 'ARQ-FALTANTE' else 'ARQ-SOBRANTE' end;
  if v_k.moneda = 'USD' then
    v_tc := app.tc_del_dia(v_org, v_fecha);
  end if;
  v_glosa := format('%s de arqueo en %s', case when v_falta then 'Faltante' else 'Sobrante' end, v_k.nombre);
  v_num := app.siguiente_numero('AJ', v_fecha);

  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, tc, serie, numero, idempotency_key, origen)
  values (v_org, v_fecha, case when v_falta then 'salida' else 'entrada' end, v_k.id, v_k.moneda, v_total, v_tc, 'AJ', v_num, 'ajuste:' || v_j.id, 'arqueo_ajuste')
  returning id into v_id;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, importe) values (v_org, v_id, 1, v_concepto, 1, v_total);
  insert into app.operacion_detalle (org_id, operacion_id, glosa, respaldo) values (v_org, v_id, v_j.motivo, v_j.respaldo);
  perform app.operacion_verificar_id(v_org, v_id);

  -- Asiento contra la cuenta configurada: no pasa por las reglas por concepto, el par es fijo (punto 9).
  v_bs := case when v_k.moneda = 'USD' then round(v_total * v_tc, 2) else v_total end;
  v_lk := jsonb_build_object('cuenta_id', v_de_caja.id, 'debe', case when v_falta then 0 else v_bs end, 'haber', case when v_falta then v_bs else 0 end,
            'importe_me', case when v_de_caja.moneda = 'USD' then v_total end, 'tc', case when v_de_caja.moneda = 'USD' then v_tc end);
  v_lc := jsonb_build_object('cuenta_id', v_cuenta.id, 'debe', case when v_falta then v_bs else 0 end, 'haber', case when v_falta then 0 else v_bs end);
  perform app.insertar_asiento(v_fecha, (case when v_falta then 'egreso' else 'ingreso' end)::app.tipo_asiento,
    format('AJ-%s %s', v_num, v_glosa), null,
    case when v_falta then jsonb_build_array(v_lc || '{"n": 1}', v_lk || '{"n": 2}') else jsonb_build_array(v_lk || '{"n": 1}', v_lc || '{"n": 2}') end, v_id);

  insert into app.arqueo_ajuste_hecho (org_id, ajuste_id, operacion_id) values (v_org, p_ajuste, v_id);
  return app.arqueo_conteo_json(v_org, v_c.id);
end $$;

-- p_pases: lo que la pantalla avisó que iba a pasar, {caja_id: {importe, destino, fecha}}. Si algo ya no coincide, no se cierra (punto 18).
create function public.cerrar_dia(p_clave text, p_precierre uuid, p_pases jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_pre app.precierre;
  v_prev app.precierre_fin;
  v_dia date;
  v_fin uuid;
  v_x record;
  v_concepto app.concepto;
  v_n int;
  v_tc numeric;
  v_id uuid;
  v_msg text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if p_pases is null or jsonb_typeof(p_pases) <> 'object' then
    raise exception 'Falta el detalle de lo que pasa a banco. Recarga la página.' using errcode = 'P0001';
  end if;
  perform app.bloquear_cierre(v_org);
  select * into v_prev from app.precierre_fin f where f.org_id = v_org and f.clave = p_clave;
  if found then
    if v_prev.tipo <> 'cierre' or v_prev.precierre_id <> p_precierre then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return public.cierre_estado();
  end if;
  select * into v_pre from app.precierre p where p.org_id = v_org and p.id = p_precierre;
  if not found then
    raise exception 'Precierre no encontrado.' using errcode = 'P0002';
  end if;
  select * into v_prev from app.precierre_fin f where f.org_id = v_org and f.precierre_id = p_precierre;
  if found then
    raise exception '%', case v_prev.tipo when 'cierre' then 'Ese día ya está cerrado.' else 'Ese precierre se reabrió: haz el precierre de nuevo.' end
      using errcode = 'P0001';
  end if;
  v_dia := app.fecha_pase(v_org, v_pre.fecha);

  -- Plan, periodo, cajas por id (punto 23). El periodo de mañana tiene que existir y estar abierto (punto 16).
  perform app.bloquear_plan_compartido(v_org);
  begin
    perform app.exigir_periodo_abierto(v_org, v_dia);
  exception when sqlstate 'P0001' then
    get stacked diagnostics v_msg = message_text;
    raise exception 'No se puede cerrar: el día siguiente no admite asientos (%).', v_msg using errcode = 'P0001';
  end;
  perform 1 from app.caja k where k.org_id = v_org order by k.id for update;

  for v_x in select * from app.cierre_cajas(v_org, v_pre.fecha, v_pre.id) x where x.requerida order by x.codigo loop
    if not v_x.sirve then
      raise exception 'Falta contar % después del precierre.', v_x.nombre using errcode = 'P0001';
    end if;
    if not v_x.cerrado then
      raise exception 'Falta cerrar el arqueo de %.', v_x.nombre using errcode = 'P0001';
    end if;
  end loop;
  if p_pases is distinct from (
       select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', v_dia)), '{}')
       from app.cierre_cajas(v_org, v_pre.fecha, v_pre.id) x where x.importe > 0) then
    raise exception 'Lo que pasa a banco cambió desde que lo viste (importe, banco o fecha): revisa y vuelve a cerrar.' using errcode = 'P0001';
  end if;

  insert into app.precierre_fin (org_id, precierre_id, tipo, clave) values (v_org, p_precierre, 'cierre', p_clave) returning id into v_fin;

  if exists (select 1 from app.cierre_cajas(v_org, v_pre.fecha, v_pre.id) x where x.importe > 0) then
    select count(*) into v_n from app.concepto k where k.org_id = v_org and k.naturaleza = 'traspaso' and k.activo;
    if v_n <> 1 then
      raise exception 'Para pasar el efectivo a banco, Contabilidad tiene que configurar los traspasos (Configuración, Traspasos y ahorro en dólares).' using errcode = 'P0001';
    end if;
    select * into v_concepto from app.concepto k where k.org_id = v_org and k.naturaleza = 'traspaso' and k.activo for share;
  end if;

  -- Todos los pases en esta transacción (punto 14): o quedan todos o ninguno.
  for v_x in select * from app.cierre_cajas(v_org, v_pre.fecha, v_pre.id) x order by x.codigo loop
    v_id := null;
    if v_x.importe > 0 then
      v_tc := null;
      if v_x.moneda = 'USD' then
        select t.valor into v_tc from app.tipo_cambio t where t.org_id = v_org and t.fecha = v_dia;
        v_tc := coalesce(v_tc, app.tc_del_dia(v_org, v_pre.fecha));
      end if;
      begin
        insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, serie, numero, idempotency_key, origen)
        values (v_org, v_dia, 'salida', v_x.caja_id, v_x.destino_id, v_x.moneda, v_x.importe, v_x.importe, v_tc, v_concepto.serie,
                app.siguiente_numero(v_concepto.serie, v_dia), 'cierre:' || v_fin || ':' || v_x.caja_id, 'cierre_pase')
        returning id into v_id;
      exception when sqlstate 'P0001' then
        get stacked diagnostics v_msg = message_text;
        if v_msg like 'saldo insuficiente%' then
          raise exception 'No se puede pasar % a banco: después del % salió dinero de esa caja (un pago, un traspaso o una anulación) y ya no alcanza para los % % de ese día. Puedes anular esa salida si se registró por error, o reabrir el precierre, hacer el de hoy y contar de nuevo la caja.',
            v_x.nombre, to_char(v_pre.fecha, 'DD/MM/YYYY'), case v_x.moneda when 'USD' then 'USD' else 'Bs' end, translate(to_char(v_x.importe, 'FM999,999,999,990.00'), ',.', '.,') using errcode = 'P0001';
        end if;
        raise exception 'No se puede pasar % a banco: %', v_x.nombre, v_msg using errcode = 'P0001';
      end;
      insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, importe) values (v_org, v_id, 1, v_concepto.id, 1, v_x.importe);
      insert into app.operacion_detalle (org_id, operacion_id, glosa)
      values (v_org, v_id, 'Pase del cierre del día ' || to_char(v_pre.fecha, 'DD/MM/YYYY'));
      perform app.operacion_verificar_id(v_org, v_id);
      if app.contabilizar_operacion(v_id) is null then
        raise exception 'No se puede cerrar: el pase de % no se puede contabilizar (%).', v_x.nombre,
          (select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_id) using errcode = 'P0001';
      end if;
    end if;
    insert into app.cierre_caja (org_id, fin_id, caja_id, conteo_id, contado, saldo_libros, importe, destino_id, operacion_id)
    values (v_org, v_fin, v_x.caja_id, case when v_x.sirve then v_x.conteo_id end, case when v_x.sirve then v_x.contado end, v_x.saldo,
            v_x.importe, case when v_x.importe > 0 then v_x.destino_id end, v_id);
  end loop;
  return public.cierre_estado();
end $$;

-- Configuración: a dónde pasa cada caja (punto 13) y las cuentas del ajuste. CON y ADM (CEO, 21-dic: la única administradora del sindicato es la contadora).
create function public.fijar_destino_cierre(p_caja text, p_banco text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_destino uuid;
  v_caja app.caja;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_cierre(v_org); -- no cambia el destino a mitad de un cierre
  select * into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_caja and k.tipo <> 'banco' for update;
  if not found then
    raise exception 'Caja de efectivo no encontrada.' using errcode = 'P0002';
  end if;
  if nullif(p_banco, '') is not null then
    select k.id into v_destino from app.caja k where k.org_id = v_org and k.codigo = p_banco;
    if not found then
      raise exception 'Cuenta de banco no encontrada.' using errcode = 'P0002';
    end if;
  end if;
  update app.caja set destino_id = v_destino where org_id = v_org and id = v_caja.id;
end $$;

create function public.guardar_cuentas_arqueo(p_faltante text, p_sobrante text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_codigo text;
  v_plan uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan_compartido(v_org);
  v_plan := app.plan_vigente(v_org, app.hoy(v_org));
  foreach v_codigo in array array[p_faltante, p_sobrante] loop
    if not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_codigo
                     and c.imputable and c.activa and c.moneda = 'BOB' and not c.requiere_auxiliar)
       or exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = v_codigo)
       or exists (select 1 from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = v_codigo) then
      raise exception 'La cuenta % no sirve para el ajuste: tiene que estar activa, ser imputable, en Bs, sin auxiliar y no ser de caja ni de deudas.',
        coalesce(v_codigo, '(vacía)') using errcode = 'P0001';
    end if;
  end loop;
  insert into app.cierre_config (org_id, cuenta_faltante, cuenta_sobrante) values (v_org, p_faltante, p_sobrante)
  on conflict (org_id) do update set cuenta_faltante = excluded.cuenta_faltante, cuenta_sobrante = excluded.cuenta_sobrante;
end $$;

-- El pase de un cierre de sábado, ¿con fecha del domingo o del lunes?
create function public.guardar_fecha_pase(p_salta_domingo boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_cierre(v_org); -- no cambia la fecha a mitad de un cierre
  insert into app.cierre_config (org_id, pase_salta_domingo) values (v_org, coalesce(p_salta_domingo, false))
  on conflict (org_id) do update set pase_salta_domingo = excluded.pase_salta_domingo;
end $$;

-- Lo que la pantalla de configuración necesita: cajas con su destino, bancos y las cuentas del ajuste.
create function public.cierre_configuracion() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return jsonb_build_object(
    'cajas', coalesce((select jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'moneda', k.moneda, 'destino', b.codigo) order by k.codigo)
      from app.caja k left join app.caja b on b.org_id = k.org_id and b.id = k.destino_id where k.org_id = v_org and k.tipo <> 'banco'), '[]'::jsonb),
    'bancos', coalesce((select jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'moneda', k.moneda) order by k.codigo)
      from app.caja k where k.org_id = v_org and k.tipo = 'banco'), '[]'::jsonb),
    'faltante', coalesce((select x.cuenta_faltante from app.cierre_config x where x.org_id = v_org), '6410101'),
    'sobrante', coalesce((select x.cuenta_sobrante from app.cierre_config x where x.org_id = v_org), '4310103'),
    'salta_domingo', coalesce((select x.pase_salta_domingo from app.cierre_config x where x.org_id = v_org), false));
end $$;

do $$
declare f text;
begin
  foreach f in array array['cierre_estado()', 'precierre_dia(text, date)', 'reabrir_dia(text, uuid, text)', 'preparar_ajuste(text, uuid, text, text)',
    'autorizar_ajuste(uuid)', 'cerrar_dia(text, uuid, jsonb)', 'fijar_destino_cierre(text, text)', 'guardar_cuentas_arqueo(text, text)', 'guardar_fecha_pase(boolean)', 'cierre_configuracion()'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
