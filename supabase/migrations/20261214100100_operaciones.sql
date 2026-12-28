-- CTB-02b (2/2): operaciones, su asiento y su anulación. Solo base de datos; las RPC públicas de registrar y anular
-- llegan con AUX-01, OPE-01/02 y ROL-02, que deciden qué rol puede qué.
-- Orden de bloqueos (plan CTB-02a, punto 12): clave de idempotencia -> plan (compartido) -> periodo -> cajas por id ->
-- conceptos, personas, vehículos y fondos -> serie del documento -> serie AS. Todas las operaciones antes que los asientos.

-- ---------------------------------------------------------------- tablas
create table app.operacion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  fecha date not null check (isfinite(fecha)), -- fecha contable
  sentido text not null check (sentido in ('entrada', 'salida')),
  caja_id uuid not null,
  caja_destino_id uuid, -- cambio o traspaso entre cajas: sentido salida de caja_id, entrada a esta
  moneda text not null check (moneda in ('BOB', 'USD')), -- la de la caja
  total numeric(18, 2) not null check (total > 0 and total <= 9999999999999999.99), -- efectivo que mueve la caja (neto de retenciones), en su moneda
  importe_destino numeric(18, 2) check (importe_destino > 0 and importe_destino <= 9999999999999999.99), -- en la moneda de caja_destino
  tc numeric(18, 6) check (tc > 0 and tc <= 1000), -- tasa contable (Bs por USD)
  tc_real numeric(18, 6) check (tc_real > 0 and tc_real <= 1000), -- FX-01
  persona_id uuid,
  vehiculo_id uuid,
  serie text not null,
  numero bigint not null,
  numero_externo text check (numero_externo is null or btrim(numero_externo) <> ''), -- CNT-01
  contingencia boolean not null default false, -- CNT-01
  revierte_a uuid, -- anulación: espejo de la operación original
  corrige_a uuid, -- ROL-02
  motivo text,
  idempotency_key text check (idempotency_key is null or (btrim(idempotency_key) <> '' and length(idempotency_key) <= 100)),
  huella text, -- md5 de los datos recibidos: repetir la clave con otros datos es un error
  grupo_id uuid, -- operaciones creadas juntas en ventanilla
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  txid xid8 not null, -- lo fija el trigger; las líneas solo entran en esa transacción
  check ((caja_destino_id is null) = (importe_destino is null)),
  check (caja_destino_id is null or (sentido = 'salida' and caja_destino_id <> caja_id)),
  check (moneda <> 'USD' or tc is not null),
  check (revierte_a is null or btrim(coalesce(motivo, '')) <> ''),
  constraint operacion_numero_unico unique (org_id, serie, numero),
  constraint operacion_clave_unica unique (org_id, idempotency_key),
  constraint operacion_revierte_unico unique (org_id, revierte_a), -- se anula una sola vez
  unique (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id),
  foreign key (org_id, caja_destino_id) references app.caja (org_id, id),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  foreign key (org_id, serie) references app.serie (org_id, codigo),
  foreign key (org_id, revierte_a) references app.operacion (org_id, id),
  foreign key (org_id, corrige_a) references app.operacion (org_id, id)
);
-- INCLUDE: el saldo de una caja, total y por día, se suma solo con el índice.
create index operacion_caja on app.operacion (org_id, caja_id) include (fecha, sentido, total, revierte_a);
create index operacion_caja_destino on app.operacion (org_id, caja_destino_id) include (fecha, importe_destino, revierte_a) where caja_destino_id is not null;
create index operacion_fecha on app.operacion (org_id, fecha);
create index operacion_autor on app.operacion (org_id, creado_por);

create table app.operacion_linea (
  org_id uuid not null references app.org (id),
  operacion_id uuid not null,
  n int not null check (n >= 1 and n <= 50),
  concepto_id uuid not null,
  cantidad numeric(18, 4) not null default 1 check (cantidad > 0 and cantidad <= 1000000),
  precio numeric(18, 2) check (precio >= 0 and precio <= 9999999999999999.99),
  importe numeric(18, 2) not null check (importe > 0 and importe <= 9999999999999999.99),
  costo_unitario numeric(18, 4) check (costo_unitario >= 0 and costo_unitario <= 1000000000), -- siempre en Bs (DEC-07), aunque la venta sea en USD
  centro_costo_id uuid, -- fondo ya resuelto (el indicado o el del concepto)
  semana int check (semana between 1 and 53),
  gestion int check (gestion between 2000 and 2200),
  primary key (operacion_id, n),
  check (precio is null or importe = round(cantidad * precio, 2)),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id),
  foreign key (org_id, concepto_id) references app.concepto (org_id, id),
  foreign key (org_id, centro_costo_id) references app.centro_costo (org_id, id)
);
create index operacion_linea_concepto on app.operacion_linea (org_id, concepto_id);

create table app.operacion_retencion (
  org_id uuid not null references app.org (id),
  operacion_id uuid not null,
  n int not null check (n >= 1 and n <= 20),
  cuenta_codigo text not null check (cuenta_codigo ~ '^[0-9]+$' and length(cuenta_codigo) in (1, 2, 3, 5, 7)),
  base numeric(18, 2) check (base >= 0 and base <= 9999999999999999.99),
  importe numeric(18, 2) not null check (importe > 0 and importe <= 9999999999999999.99),
  respaldo text not null check (btrim(respaldo) <> ''),
  primary key (operacion_id, n),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);

-- Motivo de la última vez que una operación no pudo contabilizarse. Es un diagnóstico, no un dato de negocio: se reescribe
-- en cada intento fallido (intentado_en) y por eso no se audita (cada reintento llenaría la bitácora).
create table app.operacion_motivo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  operacion_id uuid not null,
  motivo text not null,
  intentado_en timestamptz not null default now(),
  unique (org_id, operacion_id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);

-- Cambios al libro: el asiento nace de una operación y la línea recuerda la regla que la generó.
alter table app.asiento add column operacion_id uuid;
alter table app.asiento add constraint asiento_operacion_unico unique (org_id, operacion_id); -- un asiento por operación
alter table app.asiento add foreign key (org_id, operacion_id) references app.operacion (org_id, id);
alter table app.asiento_linea add column regla_linea_id uuid;
alter table app.asiento_linea add foreign key (org_id, regla_linea_id) references app.regla_linea (org_id, id);

-- Pendiente = sin asiento y sin cancelar. Anular una operación sin asiento (solo en su mismo mes, lo exige operacion_validar)
-- cancela el par: ninguna de las dos queda pendiente (el saldo ya las suma con signo opuesto).
-- shortcut: la vista recorre las operaciones con anti-joins por índice (~50 mil al año, decenas de ms); indexar si pasa de unos 500 mil.
create view app.operacion_pendiente with (security_invoker = true) as
  select o.* from app.operacion o
  where not exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)
    and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)
    and not (o.revierte_a is not null
             and not exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.revierte_a));
revoke all on app.operacion_pendiente from public, anon, authenticated;
grant select on app.operacion_pendiente to authenticated;

-- Saldo de una caja: entradas - salidas (+ traspasos recibidos), con signo opuesto en las anulaciones. Siempre de operacion.
-- shortcut: suma todas las operaciones de la caja; con ARQ-03 (apertura de jornada) sumar desde la última apertura.
create function app.caja_saldo(p_org uuid, p_caja uuid) returns numeric
language sql stable set search_path = ''
as $$
  select coalesce(sum((case when o.caja_id = p_caja then (case o.sentido when 'entrada' then o.total else -o.total end)
                            else o.importe_destino end) * (case when o.revierte_a is null then 1 else -1 end)), 0)
  from app.operacion o
  where o.org_id = p_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja);
$$;
revoke execute on function app.caja_saldo(uuid, uuid) from public, anon;
grant execute on function app.caja_saldo(uuid, uuid) to authenticated; -- invoker: la RLS de operacion decide qué suma

-- Primer día desde p_desde en que el saldo acumulado de la caja (al cierre del día) es negativo; null si nunca lo es.
create function app.caja_dia_negativo(p_org uuid, p_caja uuid, p_desde date) returns date
language sql stable security definer set search_path = ''
as $$
  select min(t.fecha) from (
    select d.fecha, sum(sum(d.delta)) over (order by d.fecha) as saldo
    from (select o.fecha, (case when o.caja_id = p_caja then (case o.sentido when 'entrada' then o.total else -o.total end)
                                else o.importe_destino end) * (case when o.revierte_a is null then 1 else -1 end) as delta
          from app.operacion o where o.org_id = p_org and (o.caja_id = p_caja or o.caja_destino_id = p_caja)) d
    group by d.fecha) t
  where t.fecha >= p_desde and t.saldo < 0;
$$;
revoke execute on function app.caja_dia_negativo(uuid, uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- inmutabilidad (misma función que el libro)
create trigger inmutable before update or delete on app.operacion for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.operacion for each statement execute function app.libro_inmutable();
create trigger inmutable before update or delete on app.operacion_linea for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.operacion_linea for each statement execute function app.libro_inmutable();
create trigger inmutable before update or delete on app.operacion_retencion for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.operacion_retencion for each statement execute function app.libro_inmutable();
alter table app.operacion enable always trigger inmutable;
alter table app.operacion enable always trigger inmutable_truncar;
alter table app.operacion_linea enable always trigger inmutable;
alter table app.operacion_linea enable always trigger inmutable_truncar;
alter table app.operacion_retencion enable always trigger inmutable;
alter table app.operacion_retencion enable always trigger inmutable_truncar;

-- ---------------------------------------------------------------- validación de la operación (BEFORE INSERT)
create function app.operacion_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_c app.caja;
  v_d app.caja;
  v_p app.operacion;
begin
  perform app.bloquear_plan_compartido(new.org_id);
  new.txid := pg_current_xact_id();
  new.creado_por := auth.uid();
  new.created_at := now();
  if new.fecha > app.hoy(new.org_id) then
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
end $$;
revoke execute on function app.operacion_validar() from public, anon, authenticated;
create trigger operacion_validar before insert on app.operacion for each row execute function app.operacion_validar();

-- VAL-01: la caja no queda en negativo ningún día, desde la fecha de la operación en adelante (una salida con fecha anterior
-- al fondeo también se rechaza). Después del INSERT (el BEFORE ya bloqueó las cajas FOR UPDATE, así que ve lo confirmado).
-- Solo se revisan las cajas cuyo saldo baja: la de origen en una salida o en la anulación de una entrada, y la de destino
-- en la anulación de un traspaso.
create function app.operacion_saldo() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_caja uuid;
  v_dia date;
begin
  for v_caja in
    select c from (values (case when (new.sentido = 'salida') = (new.revierte_a is null) then new.caja_id end),
                          (case when new.revierte_a is not null then new.caja_destino_id end)) v (c) where c is not null
  loop
    v_dia := app.caja_dia_negativo(new.org_id, v_caja, new.fecha);
    if v_dia is not null then
      raise exception 'saldo insuficiente en la caja % al %', (select k.codigo from app.caja k where k.org_id = new.org_id and k.id = v_caja), v_dia
        using errcode = 'P0001';
    end if;
  end loop;
  return null;
end $$;
revoke execute on function app.operacion_saldo() from public, anon, authenticated;
create trigger operacion_saldo after insert on app.operacion for each row execute function app.operacion_saldo();

-- Líneas y retenciones solo en la transacción que crea la operación.
create function app.operacion_hija_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_o app.operacion;
  v_k app.concepto;
  v_f app.centro_costo;
  v_plan uuid;
  v_c app.cuenta;
begin
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  if not found or v_o.txid <> pg_current_xact_id() or v_o.created_at <> now() then
    raise exception 'las líneas solo se agregan en la transacción que crea la operación' using errcode = 'P0001';
  end if;
  if tg_table_name = 'operacion_linea' then
    select * into v_k from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id for share;
    if not found then
      raise exception 'concepto no encontrado' using errcode = 'P0002';
    end if;
    -- La anulación copia las líneas del original: no exige concepto activo ni fondo vigente.
    if v_o.revierte_a is null then
      if not v_k.activo then
        raise exception 'el concepto % está inactivo', v_k.codigo using errcode = 'P0001';
      end if;
      if new.centro_costo_id is not null then
        select * into v_f from app.centro_costo f where f.org_id = new.org_id and f.id = new.centro_costo_id for share;
        if not found then
          raise exception 'fondo no encontrado' using errcode = 'P0002';
        end if;
        if v_o.fecha not between v_f.vigente_desde and coalesce(v_f.vigente_hasta, 'infinity') then
          raise exception 'el fondo % no está vigente al %', v_f.codigo, v_o.fecha using errcode = 'P0001';
        end if;
      end if;
    end if;
  elsif v_o.revierte_a is null then
    -- Retención: la cuenta es un pasivo, nunca la de una caja (el efectivo no saldría de la caja que dice) y, si ya hay plan
    -- para la fecha, debe servir. Sin plan se resuelve al contabilizar.
    if exists (select 1 from app.caja k where k.org_id = new.org_id and k.cuenta_codigo = new.cuenta_codigo) then
      raise exception 'la cuenta % es de una caja: no puede ser la de una retención', new.cuenta_codigo using errcode = 'P0001';
    end if;
    select p.id into v_plan from app.plan_cuentas p where p.org_id = new.org_id and p.vigente_desde <= v_o.fecha
    order by p.vigente_desde desc limit 1;
    if v_plan is not null then
      select * into v_c from app.cuenta c where c.org_id = new.org_id and c.plan_id = v_plan and c.codigo = new.cuenta_codigo for share;
      if not found then
        raise exception 'la cuenta % de la retención no existe en el plan vigente al %', new.cuenta_codigo, v_o.fecha using errcode = 'P0001';
      end if;
      if not v_c.imputable or not v_c.activa then
        raise exception 'la cuenta % de la retención debe ser imputable y estar activa', new.cuenta_codigo using errcode = 'P0001';
      end if;
    end if;
  end if;
  return new;
end $$;
revoke execute on function app.operacion_hija_validar() from public, anon, authenticated;
create trigger operacion_hija_validar before insert on app.operacion_linea for each row execute function app.operacion_hija_validar();
create trigger operacion_hija_validar before insert on app.operacion_retencion for each row execute function app.operacion_hija_validar();

-- ---------------------------------------------------------------- invariantes de la operación completa
-- Se llama al COMMIT por el trigger diferido (SQL directo) y al final de registrar/anular (error inmediato y legible).
create function app.operacion_verificar_id(p_org uuid, p_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_o app.operacion;
  v_p app.operacion;
  v_n int;
  v_sum numeric;
  v_ret numeric;
  v_nret int;
  v_series int;
  v_serie text;
begin
  select * into v_o from app.operacion o where o.org_id = p_org and o.id = p_id;
  select count(*), coalesce(sum(l.importe), 0) into v_n, v_sum from app.operacion_linea l where l.org_id = p_org and l.operacion_id = p_id;
  select count(*), coalesce(sum(r.importe), 0) into v_nret, v_ret from app.operacion_retencion r where r.org_id = p_org and r.operacion_id = p_id;
  if v_n = 0 then
    raise exception 'la operación % lleva al menos una línea', v_o.numero using errcode = 'P0001';
  end if;
  if v_o.caja_destino_id is not null and v_n <> 1 then
    raise exception 'un cambio o traspaso entre cajas lleva una sola línea' using errcode = 'P0001';
  end if;
  if v_nret > 0 and (v_o.sentido <> 'salida' or v_n <> 1) then
    raise exception 'las retenciones van en un egreso de una sola línea' using errcode = 'P0001';
  end if;
  if v_o.total <> v_sum - v_ret then
    raise exception 'el total % no coincide con las líneas (%) menos las retenciones (%)', v_o.total, v_sum, v_ret using errcode = 'P0001';
  end if;
  select count(distinct k.serie), min(k.serie) into v_series, v_serie
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = p_org and l.operacion_id = p_id;
  -- La anulación copia a la original (el espejo se verifica abajo): un concepto que cambió de serie después no la frena.
  if v_o.revierte_a is null and (v_series <> 1 or v_serie <> v_o.serie) then
    raise exception 'los conceptos de la operación deben ser de su serie %', v_o.serie using errcode = 'P0001';
  end if;
  if v_o.revierte_a is null and v_o.persona_id is null and exists (
       select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
       where l.org_id = p_org and l.operacion_id = p_id and k.exige_persona) then
    raise exception 'el concepto exige persona' using errcode = 'P0001';
  end if;

  if v_o.revierte_a is not null then
    select * into v_p from app.operacion o where o.org_id = p_org and o.id = v_o.revierte_a;
    if v_p.revierte_a is not null then
      raise exception 'una anulación no se anula' using errcode = 'P0001';
    end if;
    if v_o.fecha < v_p.fecha then
      raise exception 'la anulación no puede ser anterior a la operación original' using errcode = 'P0001';
    end if;
    if (v_o.sentido, v_o.caja_id, v_o.caja_destino_id, v_o.moneda, v_o.total, v_o.importe_destino, v_o.tc, v_o.persona_id, v_o.vehiculo_id, v_o.serie)
       is distinct from (v_p.sentido, v_p.caja_id, v_p.caja_destino_id, v_p.moneda, v_p.total, v_p.importe_destino, v_p.tc, v_p.persona_id, v_p.vehiculo_id, v_p.serie)
       or exists (
         select 1
         from (select * from app.operacion_linea where org_id = p_org and operacion_id = v_p.id) o
         full join (select * from app.operacion_linea where org_id = p_org and operacion_id = v_o.id) r on r.n = o.n
         where o.n is null or r.n is null
            or (r.concepto_id, r.cantidad, r.precio, r.importe, r.costo_unitario, r.centro_costo_id, r.semana, r.gestion)
               is distinct from (o.concepto_id, o.cantidad, o.precio, o.importe, o.costo_unitario, o.centro_costo_id, o.semana, o.gestion))
       or exists (
         select 1
         from (select * from app.operacion_retencion where org_id = p_org and operacion_id = v_p.id) o
         full join (select * from app.operacion_retencion where org_id = p_org and operacion_id = v_o.id) r on r.n = o.n
         where o.n is null or r.n is null
            or (r.cuenta_codigo, r.base, r.importe, r.respaldo) is distinct from (o.cuenta_codigo, o.base, o.importe, o.respaldo)) then
      raise exception 'la anulación no es el espejo exacto de la operación original' using errcode = 'P0001';
    end if;
  end if;
end $$;
revoke execute on function app.operacion_verificar_id(uuid, uuid) from public, anon, authenticated;

create function app.operacion_verificar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_table_name = 'operacion' then
    perform app.operacion_verificar_id(new.org_id, new.id);
  else
    perform app.operacion_verificar_id(new.org_id, new.operacion_id);
  end if;
  return null;
end $$;
revoke execute on function app.operacion_verificar() from public, anon, authenticated;
-- En las tres tablas, como el balance del asiento: SET CONSTRAINTS ... IMMEDIATE no permite agregar una línea después del control.
create constraint trigger operacion_verificar after insert on app.operacion
  deferrable initially deferred for each row execute function app.operacion_verificar();
create constraint trigger operacion_verificar after insert on app.operacion_linea
  deferrable initially deferred for each row execute function app.operacion_verificar();
create constraint trigger operacion_verificar after insert on app.operacion_retencion
  deferrable initially deferred for each row execute function app.operacion_verificar();

-- ---------------------------------------------------------------- RLS
-- Sin auditoría (app.auditar_tabla): operacion* son inmutables y guardan autor y fecha, y operacion_motivo es un diagnóstico
-- (excepción explícita en 30_bitacora).
-- ADM y CON leen todo; AUX solo sus propios recibos (arquitectura §5).
alter table app.operacion enable row level security;
alter table app.operacion_linea enable row level security;
alter table app.operacion_retencion enable row level security;
alter table app.operacion_motivo enable row level security;
grant select on app.operacion, app.operacion_linea, app.operacion_retencion, app.operacion_motivo to authenticated;
create policy operacion_select on app.operacion for select to authenticated
  using (org_id = (select app.org_actual())
         and ((select app.rol_actual()) in ('ADM', 'CON') or ((select app.rol_actual()) = 'AUX' and creado_por = (select auth.uid()))));
-- Las líneas siguen a la operación: la RLS de operacion también aplica dentro de la subconsulta.
create policy operacion_linea_select on app.operacion_linea for select to authenticated
  using (org_id = (select app.org_actual())
         and exists (select 1 from app.operacion o where o.org_id = operacion_linea.org_id and o.id = operacion_linea.operacion_id));
create policy operacion_retencion_select on app.operacion_retencion for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy operacion_motivo_select on app.operacion_motivo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
-- operacion_motivo tampoco se audita (diagnóstico que se reescribe en cada intento; excepción en 30_bitacora).

-- ---------------------------------------------------------------- cambios en el libro (asiento y línea)
-- Un asiento con operación solo se revierte anulando la operación; las cuentas de caja solo reciben líneas con operación.
create or replace function app.asiento_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_op app.operacion;
  v_orig app.asiento;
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
end $$;

create or replace function app.asiento_linea_validar() returns trigger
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

  -- CTB-02b: las cuentas de caja solo reciben líneas con operación, salvo apertura y traspaso_plan (y sus reversiones,
  -- que conservan el tipo). Se lee con FOR SHARE: guardar_caja espera a los asientos en curso.
  -- Excepción: la reexpresión de una caja en USD (ajuste solo en Bs, importe_me = 0) no mueve sus dólares.
  if v_a.operacion_id is null and v_a.tipo not in ('apertura', 'traspaso_plan')
     and not (v_a.tipo = 'ajuste' and v_c.moneda = 'USD' and new.importe_me = 0) then
    perform 1 from app.caja k where k.org_id = new.org_id and k.cuenta_codigo = v_c.codigo for share;
    if found then
      raise exception 'la cuenta de caja % solo recibe líneas de una operación', v_c.codigo using errcode = 'P0001';
    end if;
  end if;
  if new.regla_linea_id is not null and v_a.operacion_id is null then
    raise exception 'regla_linea_id solo se indica en asientos de una operación' using errcode = 'P0001';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- insertar_asiento / revertir_asiento con operación
-- Reemplazan a las de CTB-02a (se borran sus firmas): una sola firma, con la operación opcional al final.
drop function app.insertar_asiento(date, app.tipo_asiento, text, uuid, jsonb);
create function app.insertar_asiento(
  p_fecha date, p_tipo app.tipo_asiento, p_glosa text, p_revierte_a uuid, p_lineas jsonb, p_operacion_id uuid default null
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
  -- Sin operación, la validación de la línea lee las cajas de sus cuentas (FOR SHARE): se toman aquí, antes de la serie AS,
  -- porque registrar y anular retienen la caja (FOR UPDATE) y piden la serie después; al revés sería un deadlock.
  if p_operacion_id is null then
    perform 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo in (
      select c.codigo from app.cuenta c
      where c.org_id = v_org and c.id in (select (x ->> 'cuenta_id')::uuid from jsonb_array_elements(p_lineas) x))
    order by k.id for share;
  end if;

  insert into app.serie (org_id, codigo, nombre) values (v_org, 'AS', 'Asientos') on conflict (org_id, codigo) do nothing;
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, revierte_a, operacion_id)
  values (v_org, app.siguiente_numero('AS'), p_fecha, p_tipo, btrim(p_glosa), p_revierte_a, p_operacion_id)
  returning id into v_id;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc, centro_costo_id, persona_id, glosa, regla_linea_id)
  select v_org, v_id, x.n, x.cuenta_id, x.debe, x.haber, x.importe_me, x.tc, x.centro_costo_id, x.persona_id, x.glosa, x.regla_linea_id
  from jsonb_to_recordset(p_lineas) as x (n int, cuenta_id uuid, debe numeric, haber numeric, importe_me numeric,
                                          tc numeric, centro_costo_id uuid, persona_id uuid, glosa text, regla_linea_id uuid)
  order by x.n;
  return v_id;
end $$;
revoke execute on function app.insertar_asiento(date, app.tipo_asiento, text, uuid, jsonb, uuid) from public, anon, authenticated;

drop function app.revertir_asiento(uuid, date, text);
create function app.revertir_asiento(p_id uuid, p_fecha date, p_glosa text, p_operacion_id uuid default null) returns uuid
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
  if (v_o.operacion_id is null) <> (p_operacion_id is null) then
    raise exception 'el asiento pertenece a una operación: se revierte anulándola' using errcode = 'P0001';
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
      'centro_costo_id', l.centro_costo_id, 'persona_id', l.persona_id, 'glosa', l.glosa, 'regla_linea_id', l.regla_linea_id) order by l.n)
    from app.asiento_linea l where l.org_id = v_org and l.asiento_id = v_o.id), p_operacion_id);
end $$;
revoke execute on function app.revertir_asiento(uuid, date, text, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- reglas: versiones y primer plan
-- Una versión nueva no puede cubrir asientos ya hechos: entre su vigente_desde y la versión siguiente de la misma clave
-- (excluida) no hay asientos del concepto. Así puede ser anterior a otras (recibos de contingencia anteriores a la primera regla).
create function app.regla_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_sig date;
begin
  -- contabilizar toma el concepto FOR SHARE: la regla nueva espera a los asientos en curso y los ve al despertar.
  perform 1 from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id for update;
  select min(r.vigente_desde) into v_sig from app.regla_contable r
  where r.org_id = new.org_id and r.concepto_id = new.concepto_id and r.sentido = new.sentido
    and r.moneda is not distinct from new.moneda and r.vigente_desde > new.vigente_desde;
  if exists (
       select 1 from app.asiento a
       join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id
       join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
       where a.org_id = new.org_id and l.concepto_id = new.concepto_id and a.revierte_a is null and a.fecha >= new.vigente_desde
         and (v_sig is null or a.fecha < v_sig)
         and o.sentido = new.sentido and (new.moneda is null or o.moneda = new.moneda)) then
    if v_sig is null then
      raise exception 'la versión debe regir después del último asiento del concepto' using errcode = 'P0001';
    end if;
    raise exception 'la versión cubriría asientos del concepto anteriores a la versión del %', v_sig using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.regla_validar() from public, anon, authenticated;
create trigger regla_validar before insert on app.regla_contable for each row execute function app.regla_validar();

-- plan_cuentas_validar: el primer plan no puede regir después de la operación más antigua.
create or replace function app.plan_cuentas_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_min date;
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
  -- CTB-02b (punto 13): sin plan anterior, esos días quedarían sin plan para siempre.
  if old.vigente_desde is null and new.vigente_desde is not null
     and not exists (select 1 from app.plan_cuentas p where p.org_id = new.org_id and p.id <> new.id and p.vigente_desde is not null) then
    select min(o.fecha) into v_min from app.operacion o where o.org_id = new.org_id;
    if v_min < new.vigente_desde then
      raise exception 'hay operaciones desde el %: el primer plan debe regir desde esa fecha o antes', v_min using errcode = 'P0001';
    end if;
  end if;
  if old.vigente_desde is not null and new.vigente_desde is null and exists (
       select 1 from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
       where c.org_id = old.org_id and c.plan_id = old.id) then
    raise exception 'el plan tiene asientos: no vuelve a borrador' using errcode = 'P0001';
  end if;
  return new;
end $$;

-- Reglas y cajas que no resuelven en un plan: cuenta inexistente, no imputable o inactiva (y, en las cajas, de otra moneda).
-- Se mira la última versión de cada regla.
create function app.sin_resolver(p_org uuid, p_plan uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'reglas', coalesce((
      select jsonb_agg(jsonb_build_object('concepto', k.codigo, 'sentido', r.sentido, 'moneda', r.moneda, 'cuenta', l.cuenta_codigo)
                       order by k.codigo, r.sentido, r.moneda, l.cuenta_codigo)
      from app.regla_contable r
      join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
      join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
      where r.org_id = p_org and l.cuenta_codigo is not null
        and r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                               where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido
                                 and q.moneda is not distinct from r.moneda)
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = l.cuenta_codigo
                        and c.imputable and c.activa)), '[]'::jsonb),
    'cajas', coalesce((
      select jsonb_agg(jsonb_build_object('caja', k.codigo, 'cuenta', k.cuenta_codigo) order by k.codigo)
      from app.caja k
      where k.org_id = p_org
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = k.cuenta_codigo
                        and c.imputable and c.activa and c.moneda = k.moneda)), '[]'::jsonb));
$$;
revoke execute on function app.sin_resolver(uuid, uuid) from public, anon, authenticated;

-- activar_plan ahora informa las reglas y cajas que no resuelven en el plan nuevo (void -> jsonb: misma firma de argumentos).
drop function public.activar_plan(uuid, date);
create function public.activar_plan(p_plan_id uuid, p_vigente_desde date) returns jsonb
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
  return app.sin_resolver(v_org, p_plan_id);
end $$;
revoke execute on function public.activar_plan(uuid, date) from public, anon;
grant execute on function public.activar_plan(uuid, date) to authenticated;

-- ---------------------------------------------------------------- fondo: tampoco se cierra sobre pendientes
-- centro_costo_validar de CTB-02a, más las operaciones pendientes que usan el fondo después del cierre (al contabilizarse
-- ya no tendrían fondo vigente). Las anulaciones no cuentan: las reversiones no exigen fondo vigente. La carrera es la de hoy:
-- registrar y contabilizar toman el fondo FOR SHARE y cerrar_centro_costo lo toma FOR UPDATE.
create or replace function app.centro_costo_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.codigo <> old.codigo or new.vigente_desde <> old.vigente_desde then
    raise exception 'el código y el inicio de vigencia de un fondo no cambian' using errcode = 'P0001';
  end if;
  -- Cierre y traspaso_plan no exigen fondo vigente, y las reversiones tampoco: no cuentan.
  if new.vigente_hasta is not null and new.vigente_hasta is distinct from old.vigente_hasta then
    if exists (
         select 1 from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
         where l.org_id = new.org_id and l.centro_costo_id = new.id and a.fecha > new.vigente_hasta
           and a.revierte_a is null and a.tipo not in ('cierre', 'traspaso_plan')) then
      raise exception 'el fondo tiene asientos posteriores al %', new.vigente_hasta using errcode = 'P0001';
    end if;
    if exists (
         select 1 from app.operacion_linea l join app.operacion_pendiente o on o.org_id = l.org_id and o.id = l.operacion_id
         where l.org_id = new.org_id and l.centro_costo_id = new.id and o.fecha > new.vigente_hasta and o.revierte_a is null) then
      raise exception 'el fondo tiene operaciones pendientes de contabilizar posteriores al %', new.vigente_hasta using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- periodo con pendientes no se cierra
create function app.periodo_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  -- cambiar_estado_periodo ya tiene el periodo FOR UPDATE: espera a las operaciones en curso (FOR SHARE) y las ve al despertar.
  if new.estado = 'cerrado' and old.estado <> 'cerrado' and exists (
       select 1 from app.operacion_pendiente o where o.org_id = new.org_id and o.fecha between new.fecha_inicio and new.fecha_fin) then
    raise exception 'el periodo tiene operaciones pendientes de contabilizar' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.periodo_validar() from public, anon, authenticated;
create trigger periodo_validar before update on app.periodo for each row execute function app.periodo_validar();

-- ---------------------------------------------------------------- contabilizar
-- Arma una línea de asiento desde una línea de regla. Monto con signo (diferencia de cambio): negativo invierte el lado.
-- p_nativa: moneda del monto. En USD se convierte con tc; la cuenta decide si la línea lleva importe_me.
create function app.armar_linea(
  p_plan uuid, p_o app.operacion, p_rl app.regla_linea, p_monto numeric, p_nativa text, p_cuenta_codigo text,
  p_fondo uuid, p_glosa text
) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_c app.cuenta;
  v_bs numeric;
  v_lado text := p_rl.lado;
begin
  if p_monto = 0 then
    return null; -- los pares en cero se omiten
  end if;
  if p_monto < 0 then
    v_lado := case v_lado when 'debe' then 'haber' else 'debe' end;
  end if;
  select * into v_c from app.cuenta c where c.org_id = p_o.org_id and c.plan_id = p_plan and c.codigo = p_cuenta_codigo;
  if not found then
    raise exception 'la cuenta % no existe en el plan vigente al %', p_cuenta_codigo, p_o.fecha using errcode = 'P0001';
  end if;
  v_bs := case when p_nativa = 'USD' then round(abs(p_monto) * p_o.tc, 2) else abs(p_monto) end;
  if v_c.moneda = 'USD' and p_nativa <> 'USD' then
    raise exception 'la cuenta % es en USD y el importe es en Bs', p_cuenta_codigo using errcode = 'P0001';
  end if;
  return jsonb_build_object(
    'cuenta_id', v_c.id, 'debe', case when v_lado = 'debe' then v_bs else 0 end, 'haber', case when v_lado = 'haber' then v_bs else 0 end,
    'importe_me', case when v_c.moneda = 'USD' then abs(p_monto) end, 'tc', case when v_c.moneda = 'USD' then p_o.tc end,
    'centro_costo_id', case when p_rl.con_fondo then p_fondo end, 'persona_id', case when p_rl.con_persona then p_o.persona_id end,
    'glosa', p_glosa, 'regla_linea_id', p_rl.id);
end $$;
revoke execute on function app.armar_linea(uuid, app.operacion, app.regla_linea, numeric, text, text, uuid, text) from public, anon, authenticated;

-- Genera el asiento de una operación (o, si es anulación, revierte el de la original). Lanza P0001/P0002 si no puede.
-- Antes de insertarlo comprueba que el asiento mueva cada caja exactamente como la operación (la regla no puede desviar el efectivo).
create function app.generar_asiento(p_o app.operacion) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := p_o.org_id;
  v_plan uuid;
  v_orig uuid;
  v_ol app.operacion_linea;
  v_rl app.regla_linea;
  v_regla uuid;
  v_ret app.operacion_retencion;
  v_caja app.caja;
  v_dest app.caja;
  v_k app.caja;
  v_cid uuid;
  v_cajas uuid[]; -- cuentas de caja del plan
  v_esp numeric;
  v_mov numeric;
  v_nret int;
  v_res jsonb[] := '{}'::jsonb[]; -- asignación por índice: O(1) por línea
  v_n int := 0;
  v_j jsonb;
  v_neto numeric;
  v_ret_total numeric;
  v_bs_o numeric;
  v_bs_d numeric;
  v_residuo numeric;
  v_mayor int;
  v_glosa text;
  v_codigo text;
begin
  if p_o.revierte_a is not null then
    select a.id into v_orig from app.asiento a where a.org_id = v_org and a.operacion_id = p_o.revierte_a;
    if not found then
      raise exception 'la operación original aún no está contabilizada' using errcode = 'P0001';
    end if;
    select format('Anulación de %s-%s: %s', o.serie, o.numero, p_o.motivo) into v_glosa
    from app.operacion o where o.org_id = v_org and o.id = p_o.revierte_a;
    return app.revertir_asiento(v_orig, p_o.fecha, v_glosa, p_o.id);
  end if;

  v_plan := app.plan_vigente(v_org, p_o.fecha);
  select * into v_caja from app.caja k where k.org_id = v_org and k.id = p_o.caja_id for share;
  select * into v_dest from app.caja k where k.org_id = v_org and k.id = p_o.caja_destino_id for share; -- sin destino: campos nulos
  for v_k in select * from app.caja k where k.org_id = v_org and k.id in (p_o.caja_id, p_o.caja_destino_id) loop
    if exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_k.cuenta_codigo
               and c.moneda <> v_k.moneda) then
      raise exception 'la cuenta % de la caja % no es en %', v_k.cuenta_codigo, v_k.codigo, v_k.moneda using errcode = 'P0001';
    end if;
  end loop;

  for v_ol in select * from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id order by l.n loop
    select r.id into v_regla from app.regla_contable r
    where r.org_id = v_org and r.concepto_id = v_ol.concepto_id and r.sentido = p_o.sentido
      and (r.moneda is null or r.moneda = p_o.moneda) and r.vigente_desde <= p_o.fecha
    order by (r.moneda is not null) desc, r.vigente_desde desc limit 1; -- la de moneda específica gana siempre
    if not found then
      select k.codigo into v_codigo from app.concepto k where k.org_id = v_org and k.id = v_ol.concepto_id;
      raise exception 'no hay regla contable para el concepto % (%, %) al %', v_codigo, p_o.sentido, p_o.moneda, p_o.fecha
        using errcode = 'P0001';
    end if;
    select coalesce(sum(r.importe), 0), count(*) into v_ret_total, v_nret from app.operacion_retencion r where r.org_id = v_org and r.operacion_id = p_o.id;
    v_neto := v_ol.importe - v_ret_total;
    -- Sin línea de retención, lo retenido desaparecería del pasivo aunque el asiento balancee.
    if v_nret > 0 and not exists (select 1 from app.regla_linea l where l.org_id = v_org and l.regla_id = v_regla and l.importe = 'retencion') then
      raise exception 'la operación tiene retenciones y su regla no tiene línea de retención' using errcode = 'P0001';
    end if;

    for v_rl in select * from app.regla_linea l where l.org_id = v_org and l.regla_id = v_regla order by l.n loop
      if v_rl.importe = 'retencion' then
        for v_ret in select * from app.operacion_retencion r where r.org_id = v_org and r.operacion_id = p_o.id order by r.n loop
          v_j := app.armar_linea(v_plan, p_o, v_rl, v_ret.importe, p_o.moneda, v_ret.cuenta_codigo, v_ol.centro_costo_id, null);
          if v_j is not null then
            v_n := v_n + 1;
            v_res[v_n] := v_j || jsonb_build_object('n', v_n);
          end if;
        end loop;
        continue;
      end if;
      if v_rl.importe in ('destino', 'diferencia_cambio') and p_o.caja_destino_id is null then
        raise exception 'la regla usa la caja destino y la operación no tiene' using errcode = 'P0001';
      end if;
      if v_rl.importe = 'costo' and v_ol.costo_unitario is null then
        raise exception 'la línea % no tiene costo_unitario y la regla genera costo', v_ol.n using errcode = 'P0001';
      end if;
      v_codigo := case when v_rl.cuenta_codigo is not null then v_rl.cuenta_codigo
                       when v_rl.caja_ref = 'origen' then v_caja.cuenta_codigo else v_dest.cuenta_codigo end;
      if v_rl.importe = 'diferencia_cambio' then
        v_bs_o := case when p_o.moneda = 'USD' then round(p_o.total * p_o.tc, 2) else p_o.total end;
        v_bs_d := case when v_dest.moneda = 'USD' then round(p_o.importe_destino * p_o.tc, 2) else p_o.importe_destino end;
        v_j := app.armar_linea(v_plan, p_o, v_rl, v_bs_o - v_bs_d, 'BOB', v_codigo, v_ol.centro_costo_id, null);
      else
        v_j := app.armar_linea(v_plan, p_o, v_rl,
          case v_rl.importe when 'total' then v_ol.importe when 'neto' then v_neto
                            when 'costo' then round(v_ol.cantidad * v_ol.costo_unitario, 2)
                            when 'destino' then p_o.importe_destino end,
          case v_rl.importe when 'destino' then v_dest.moneda when 'costo' then 'BOB' else p_o.moneda end, -- el costo es en Bs (DEC-07)
          v_codigo, v_ol.centro_costo_id, null);
      end if;
      if v_j is not null then
        v_n := v_n + 1;
        v_res[v_n] := v_j || jsonb_build_object('n', v_n);
      end if;
    end loop;
  end loop;
  if v_n < 2 then
    raise exception 'la regla genera menos de 2 líneas' using errcode = 'P0001';
  end if;

  select coalesce(array_agg(c.id), '{}') into v_cajas from app.cuenta c
  where c.org_id = v_org and c.plan_id = v_plan and c.codigo in (select k.cuenta_codigo from app.caja k where k.org_id = v_org);

  -- Residuo de redondeo: solo nace de convertir USD a Bs línea por línea (con todo en Bs, cualquier residuo es una regla mal
  -- armada). Va a la línea mayor que no sea de caja, mejor si es de una cuenta en Bs; la caja nunca se toca.
  select sum((x ->> 'debe')::numeric) - sum((x ->> 'haber')::numeric) into v_residuo from unnest(v_res) x;
  if v_residuo <> 0 then
    if abs(v_residuo) > 0.05 or (p_o.moneda <> 'USD' and v_dest.moneda is distinct from 'USD') then
      raise exception 'la regla no balancea: diferencia de %', v_residuo using errcode = 'P0001';
    end if;
    select (x ->> 'n')::int into v_mayor from unnest(v_res) x
    where (x ->> 'cuenta_id')::uuid <> all (v_cajas)
    order by (x ->> 'importe_me') is null desc, greatest((x ->> 'debe')::numeric, (x ->> 'haber')::numeric) desc, (x ->> 'n')::int limit 1;
    if not found then
      raise exception 'la regla no balancea (diferencia de %) y no hay una línea fuera de las cajas donde ajustarla', v_residuo using errcode = 'P0001';
    end if;
    v_j := v_res[v_mayor];
    if (v_j ->> 'debe')::numeric > 0 then
      v_j := v_j || jsonb_build_object('debe', (v_j ->> 'debe')::numeric - v_residuo);
    else
      v_j := v_j || jsonb_build_object('haber', (v_j ->> 'haber')::numeric + v_residuo);
    end if;
    v_res[v_mayor] := v_j;
  end if;

  -- C1: cada caja se mueve exactamente como la operación: ±total en la de origen, +importe_destino en la de destino, 0 en las demás
  -- (en su moneda: importe_me con signo en las de USD, Bs en las de Bs). Si no, la regla desviaría el efectivo del mayor.
  for v_k in select * from app.caja k where k.org_id = v_org order by k.codigo loop
    select c.id into v_cid from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_k.cuenta_codigo;
    v_esp := case when v_k.id = p_o.caja_id then (case p_o.sentido when 'entrada' then p_o.total else -p_o.total end)
                  when v_k.id = p_o.caja_destino_id then p_o.importe_destino else 0 end;
    select coalesce(sum(case when v_k.moneda = 'USD' then coalesce((x ->> 'importe_me')::numeric, 0) * (case when (x ->> 'debe')::numeric > 0 then 1 else -1 end)
                             else (x ->> 'debe')::numeric - (x ->> 'haber')::numeric end), 0)
    into v_mov from unnest(v_res) x where (x ->> 'cuenta_id')::uuid = v_cid;
    if v_mov <> v_esp then
      raise exception 'la regla mueve la caja % en % y la operación en %', v_k.codigo, v_mov, v_esp using errcode = 'P0001';
    end if;
  end loop;

     select format('%s-%s %s%s%s%s%s',
     p_o.serie, p_o.numero,
     left(string_agg(k.nombre, ', ' order by l.n), 150),
     coalesce((select ' (semana ' || string_agg(distinct l.semana::text, ', ') from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id and l.semana is not null), ''),
     coalesce((select ', gestión ' || string_agg(distinct l.gestion::text, ', ') from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id and l.gestion is not null), ''),
     coalesce((select ', placa ' || v.placa from app.vehiculo v where v.org_id = v_org and v.id = p_o.vehiculo_id), ''),
     ', según recibo ' || p_o.serie || '-' || p_o.numero
   ) into v_glosa
   from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
   where l.org_id = v_org and l.operacion_id = p_o.id;
  return app.insertar_asiento(p_o.fecha, case when p_o.caja_destino_id is not null then 'traspaso'
                                              when p_o.sentido = 'entrada' then 'ingreso' else 'egreso' end::app.tipo_asiento,
                              v_glosa, null, to_jsonb(v_res), p_o.id);
end $$;
revoke execute on function app.generar_asiento(app.operacion) from public, anon, authenticated;

-- Contabiliza una operación. Idempotente: si ya tiene asiento lo devuelve; si es la mitad de un par cancelado (original sin
-- asiento y anulada), no hace nada (null).
-- Un fallo de negocio (sin plan, sin regla, cuenta inexistente, periodo no abierto) NO frena la ventanilla: la operación queda
-- pendiente con su motivo. Otros errores (bloqueos, deadlock) se propagan.
create function app.contabilizar_operacion(p_id uuid) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_a uuid;
  v_msg text;
begin
  perform app.bloquear_plan_compartido(v_org);
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = p_id for update;
  if not found then
    raise exception 'operación no encontrada' using errcode = 'P0002';
  end if;
  -- Releído después del bloqueo: otra sesión pudo contabilizarla mientras se esperaba (contabilizar dos veces no duplica).
  select a.id into v_a from app.asiento a where a.org_id = v_org and a.operacion_id = p_id;
  if found then
    return v_a;
  end if;
  if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = p_id)
     or (v_o.revierte_a is not null
         and not exists (select 1 from app.asiento a where a.org_id = v_org and a.operacion_id = v_o.revierte_a)) then
    return null;
  end if;
  begin
    perform app.exigir_periodo_abierto(v_org, v_o.fecha);
    perform 1 from app.concepto k where k.org_id = v_org
      and k.id in (select l.concepto_id from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_id) order by k.id for share;
    v_a := app.generar_asiento(v_o);
  exception when sqlstate 'P0001' or sqlstate 'P0002' or sqlstate '23514' then
    get stacked diagnostics v_msg = message_text;
    insert into app.operacion_motivo (org_id, operacion_id, motivo) values (v_org, p_id, v_msg)
    on conflict (org_id, operacion_id) do update set motivo = excluded.motivo, intentado_en = now();
    return null;
  end;
  return v_a;
end $$;
revoke execute on function app.contabilizar_operacion(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- registrar y anular (internas)
-- p_datos: {idempotency_key, sentido, caja, caja_destino?, importe_destino?, fecha?, tc?, tc_real?, persona_id?, vehiculo_id?,
--           numero_externo?, contingencia?, grupo_id?, lineas: [{concepto, cantidad?, precio?, importe?, costo_unitario?, fondo?,
--           semana?, gestion?}], retenciones?: [{cuenta, base?, importe, respaldo}]}. Cajas, conceptos y fondos por código.
-- El total sale de las líneas (menos las retenciones). Con p_contabilizar = false solo registra: un grupo de operaciones
-- (hoja + ahorro) se registra completo y se contabiliza después, para respetar el orden «operaciones, luego asientos».
create function app.registrar_operacion(p_datos jsonb, p_contabilizar boolean default true) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_perm text[] := array['idempotency_key', 'sentido', 'caja', 'caja_destino', 'importe_destino', 'fecha', 'tc', 'tc_real',
                         'persona_id', 'vehiculo_id', 'numero_externo', 'contingencia', 'grupo_id', 'lineas', 'retenciones'];
  v_perm_l text[] := array['concepto', 'cantidad', 'precio', 'importe', 'costo_unitario', 'fondo', 'semana', 'gestion'];
  v_perm_r text[] := array['cuenta', 'base', 'importe', 'respaldo'];
  v_k text;
  v_key text;
  v_huella text;
  v_prev app.operacion;
  v_fecha date;
  v_sentido text;
  v_caja uuid;
  v_dest uuid;
  v_imp_dest numeric;
  v_moneda text;
  v_tc numeric;
  v_tc_real numeric;
  v_pers uuid;
  v_veh uuid;
  v_grupo uuid;
  v_ext text;
  v_cont boolean;
  v_lineas jsonb[] := '{}'::jsonb[];
  v_rets jsonb[] := '{}'::jsonb[];
  v_l jsonb;
  v_n int;
  v_id uuid;
  v_cant numeric;
  v_prec numeric;
  v_imp numeric;
  v_sum numeric := 0;
  v_ret numeric := 0;
  v_serie text;
  v_series int;
  v_fondos uuid[];
  v_conceptos uuid[];
begin
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'los datos de la operación deben ser un objeto' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'clave desconocida %', v_k using errcode = 'P0001';
  end loop;

  -- Forma de los datos (sin leer ni bloquear nada).
  if jsonb_typeof(p_datos -> 'idempotency_key') is distinct from 'string' or btrim(p_datos ->> 'idempotency_key') = ''
     or length(p_datos ->> 'idempotency_key') > 100 then
    raise exception 'idempotency_key es obligatoria (texto de hasta 100 caracteres)' using errcode = 'P0001';
  end if;
  v_key := p_datos ->> 'idempotency_key';
  v_sentido := p_datos ->> 'sentido';
  if jsonb_typeof(p_datos -> 'sentido') is distinct from 'string' or v_sentido not in ('entrada', 'salida') then
    raise exception 'sentido debe ser entrada o salida' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_datos -> 'caja') is distinct from 'string' then
    raise exception 'la caja es obligatoria (código)' using errcode = 'P0001';
  end if;
  if p_datos ? 'fecha' and (jsonb_typeof(p_datos -> 'fecha') <> 'string' or not pg_input_is_valid(p_datos ->> 'fecha', 'date')) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  v_fecha := (p_datos ->> 'fecha')::date;
  if v_fecha is not null and not isfinite(v_fecha) then
    raise exception 'fecha inválida' using errcode = 'P0001';
  end if;
  v_tc := app.num_json(p_datos -> 'tc', 'tc', 6);
  v_tc_real := app.num_json(p_datos -> 'tc_real', 'tc_real', 6);
  v_imp_dest := app.num_json(p_datos -> 'importe_destino', 'importe_destino', 2);
  if coalesce(jsonb_typeof(p_datos -> 'caja_destino') = 'string', false) <> (v_imp_dest is not null) then
    raise exception 'caja_destino e importe_destino van juntos' using errcode = 'P0001';
  end if;
  if p_datos ? 'caja_destino' and jsonb_typeof(p_datos -> 'caja_destino') not in ('string', 'null') then
    raise exception 'la caja destino se indica por código' using errcode = 'P0001';
  end if;
  foreach v_k in array array['persona_id', 'vehiculo_id', 'grupo_id'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) <> 'null'
       and (jsonb_typeof(p_datos -> v_k) <> 'string' or not pg_input_is_valid(p_datos ->> v_k, 'uuid')) then
      raise exception '% inválido', v_k using errcode = 'P0001';
    end if;
  end loop;
  v_pers := (p_datos ->> 'persona_id')::uuid;
  v_veh := (p_datos ->> 'vehiculo_id')::uuid;
  v_grupo := (p_datos ->> 'grupo_id')::uuid;
  if p_datos ? 'numero_externo' and jsonb_typeof(p_datos -> 'numero_externo') not in ('string', 'null') then
    raise exception 'numero_externo debe ser texto' using errcode = 'P0001';
  end if;
  v_ext := nullif(btrim(p_datos ->> 'numero_externo'), '');
  if p_datos ? 'contingencia' and jsonb_typeof(p_datos -> 'contingencia') <> 'boolean' then
    raise exception 'contingencia debe ser booleano' using errcode = 'P0001';
  end if;
  v_cont := coalesce((p_datos ->> 'contingencia')::boolean, false);

  if jsonb_typeof(p_datos -> 'lineas') is distinct from 'array' or jsonb_array_length(p_datos -> 'lineas') not between 1 and 50 then
    raise exception 'lineas debe ser una lista de 1 a 50' using errcode = 'P0001';
  end if;
  v_n := 0;
  for v_l in select value from jsonb_array_elements(p_datos -> 'lineas') loop
    v_n := v_n + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception 'línea %: no es un objeto', v_n using errcode = 'P0001';
    end if;
    for v_k in select k from jsonb_object_keys(v_l) k where k <> all (v_perm_l) order by k loop
      raise exception 'línea %: clave desconocida %', v_n, v_k using errcode = 'P0001';
    end loop;
    if jsonb_typeof(v_l -> 'concepto') is distinct from 'string' then
      raise exception 'línea %: el concepto es obligatorio (código)', v_n using errcode = 'P0001';
    end if;
    if v_l ? 'fondo' and jsonb_typeof(v_l -> 'fondo') not in ('string', 'null') then
      raise exception 'línea %: el fondo se indica por código', v_n using errcode = 'P0001';
    end if;
    foreach v_k in array array['semana', 'gestion'] loop
      if v_l ? v_k and jsonb_typeof(v_l -> v_k) <> 'null' then
        if jsonb_typeof(v_l -> v_k) <> 'number' then
          raise exception 'línea %: % debe ser un entero', v_n, v_k using errcode = 'P0001';
        elsif (v_l ->> v_k)::numeric <> trunc((v_l ->> v_k)::numeric) then
          raise exception 'línea %: % debe ser un entero', v_n, v_k using errcode = 'P0001';
        end if;
      end if;
    end loop;
    v_cant := coalesce(app.num_json(v_l -> 'cantidad', 'cantidad', 4), 1);
    v_prec := app.num_json(v_l -> 'precio', 'precio', 2);
    v_imp := app.num_json(v_l -> 'importe', 'importe', 2);
    if v_imp is null then
      if v_prec is null then
        raise exception 'línea %: indica el importe o el precio', v_n using errcode = 'P0001';
      end if;
      v_imp := round(v_cant * v_prec, 2);
    end if;
    v_sum := v_sum + v_imp;
    v_lineas[v_n] := jsonb_build_object('n', v_n, 'concepto', v_l ->> 'concepto', 'cantidad', v_cant, 'precio', v_prec, 'importe', v_imp,
      'costo_unitario', app.num_json(v_l -> 'costo_unitario', 'costo_unitario', 4), 'fondo', v_l ->> 'fondo',
      'semana', (v_l ->> 'semana')::int, 'gestion', (v_l ->> 'gestion')::int);
  end loop;
  if p_datos ? 'retenciones' then
    if jsonb_typeof(p_datos -> 'retenciones') <> 'array' or jsonb_array_length(p_datos -> 'retenciones') > 20 then
      raise exception 'retenciones debe ser una lista de hasta 20' using errcode = 'P0001';
    end if;
    v_n := 0;
    for v_l in select value from jsonb_array_elements(p_datos -> 'retenciones') loop
      v_n := v_n + 1;
      if jsonb_typeof(v_l) <> 'object' then
        raise exception 'retención %: no es un objeto', v_n using errcode = 'P0001';
      end if;
      for v_k in select k from jsonb_object_keys(v_l) k where k <> all (v_perm_r) order by k loop
        raise exception 'retención %: clave desconocida %', v_n, v_k using errcode = 'P0001';
      end loop;
      if jsonb_typeof(v_l -> 'cuenta') is distinct from 'string' or jsonb_typeof(v_l -> 'respaldo') is distinct from 'string' then
        raise exception 'retención %: cuenta (código) y respaldo son obligatorios', v_n using errcode = 'P0001';
      end if;
      v_imp := app.num_json(v_l -> 'importe', 'importe', 2);
      if v_imp is null or v_imp = 0 then
        raise exception 'retención %: el importe debe ser mayor que cero', v_n using errcode = 'P0001';
      end if;
      v_ret := v_ret + v_imp;
      v_rets[v_n] := jsonb_build_object('n', v_n, 'cuenta', v_l ->> 'cuenta', 'base', app.num_json(v_l -> 'base', 'base', 2),
                                        'importe', v_imp, 'respaldo', btrim(v_l ->> 'respaldo'));
    end loop;
  end if;
  v_huella := md5(p_datos::text);

  -- 0) Clave de idempotencia: dos sesiones con la misma clave se serializan y la segunda ve la operación de la primera.
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_prev from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    if v_prev.huella is distinct from v_huella then
      raise exception 'la clave de idempotencia % ya se usó con otros datos', v_key using errcode = 'P0001';
    end if;
    return v_prev.id;
  end if;

  -- 1) plan (compartido) 2) periodo 3) cajas por id
  perform app.bloquear_plan_compartido(v_org);
  v_fecha := coalesce(v_fecha, app.hoy(v_org));
  if v_fecha > app.hoy(v_org) then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, v_fecha);
  select k.id into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_datos -> 'caja_destino') = 'string' then
    if v_sentido <> 'salida' then
      raise exception 'un cambio o traspaso entre cajas es una salida de la caja de origen' using errcode = 'P0001';
    end if;
    select k.id into v_dest from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja_destino';
    if not found then
      raise exception 'caja % no encontrada', p_datos ->> 'caja_destino' using errcode = 'P0002';
    end if;
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_caja, v_dest) order by k.id for update;
  select k.moneda into v_moneda from app.caja k where k.org_id = v_org and k.id = v_caja;
  if v_moneda = 'USD' and v_tc is null then
    raise exception 'una operación en USD exige tc' using errcode = 'P0001';
  end if;

  -- 4) conceptos (por id), personas, vehículos y fondos
  select array_agg(distinct k.id), count(distinct k.serie), min(k.serie) into v_conceptos, v_series, v_serie
  from app.concepto k where k.org_id = v_org and k.codigo in (select x ->> 'concepto' from unnest(v_lineas) x);
  if coalesce(array_length(v_conceptos, 1), 0) <> (select count(distinct x ->> 'concepto') from unnest(v_lineas) x) then
    raise exception 'concepto no encontrado' using errcode = 'P0002';
  end if;
  perform 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) order by k.id for share;
  -- Releído con el bloqueo: un concepto pudo cambiar de serie o desactivarse mientras se esperaba.
  select count(distinct k.serie), min(k.serie) into v_series, v_serie from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos);
  if v_series <> 1 then
    raise exception 'los conceptos de una operación deben ser de una sola serie' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) and not k.activo) then
    raise exception 'hay un concepto inactivo' using errcode = 'P0001';
  end if;
  if v_sentido = 'entrada' and exists (
       select 1 from unnest(v_lineas) x join app.concepto k on k.org_id = v_org and k.codigo = x ->> 'concepto'
       where k.naturaleza = 'material' and x ->> 'costo_unitario' is null) then
    raise exception 'una venta de material exige costo_unitario en cada línea (0 si no tiene costo)' using errcode = 'P0001';
  end if;
  if v_pers is null and exists (select 1 from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos) and k.exige_persona) then
    raise exception 'el concepto exige persona' using errcode = 'P0001';
  end if;
  if v_pers is not null then
    perform 1 from app.persona p where p.org_id = v_org and p.id = v_pers for share;
    if not found then
      raise exception 'persona no encontrada' using errcode = 'P0002';
    end if;
  end if;
  if v_veh is not null then
    perform 1 from app.vehiculo v where v.org_id = v_org and v.id = v_veh for share;
    if not found then
      raise exception 'vehículo no encontrado' using errcode = 'P0002';
    end if;
  end if;
  select array_agg(distinct f.id) into v_fondos from app.centro_costo f
  where f.org_id = v_org and (f.codigo in (select x ->> 'fondo' from unnest(v_lineas) x)
                              or f.id in (select k.centro_costo_id from app.concepto k where k.org_id = v_org and k.id = any (v_conceptos)));
  if (select count(distinct x ->> 'fondo') from unnest(v_lineas) x) > (select count(*) from app.centro_costo f
       where f.org_id = v_org and f.codigo in (select x ->> 'fondo' from unnest(v_lineas) x)) then
    raise exception 'fondo no encontrado' using errcode = 'P0002';
  end if;
  perform 1 from app.centro_costo f where f.org_id = v_org and f.id = any (v_fondos) order by f.id for share;

  -- 5) serie del documento (el número se toma al final: la fila de la serie se retiene hasta el COMMIT)
  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, tc_real,
                             persona_id, vehiculo_id, serie, numero, numero_externo, contingencia, idempotency_key, huella, grupo_id)
  values (v_org, v_fecha, v_sentido, v_caja, v_dest, v_moneda, v_sum - v_ret, v_imp_dest, v_tc, v_tc_real,
          v_pers, v_veh, v_serie, app.siguiente_numero(v_serie), v_ext, v_cont, v_key, v_huella, v_grupo)
  returning id into v_id;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion)
  select v_org, v_id, x.n, k.id, x.cantidad, x.precio, x.importe, x.costo_unitario, coalesce(f.id, k.centro_costo_id), x.semana, x.gestion
  from jsonb_to_recordset(to_jsonb(v_lineas)) as x (n int, concepto text, cantidad numeric, precio numeric, importe numeric,
                                                  costo_unitario numeric, fondo text, semana int, gestion int)
  join app.concepto k on k.org_id = v_org and k.codigo = x.concepto
  left join app.centro_costo f on f.org_id = v_org and f.codigo = x.fondo
  order by x.n;
  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo)
  select v_org, v_id, x.n, x.cuenta, x.base, x.importe, x.respaldo
  from jsonb_to_recordset(to_jsonb(v_rets)) as x (n int, cuenta text, base numeric, importe numeric, respaldo text)
  order by x.n;
  perform app.operacion_verificar_id(v_org, v_id);

  if p_contabilizar then
    perform app.contabilizar_operacion(v_id);
  end if;
  return v_id;
end $$;
revoke execute on function app.registrar_operacion(jsonb, boolean) from public, anon, authenticated;

-- Operación espejo con revierte_a. Si hay asiento lo revierte; si estaba pendiente, cancela el par (solo con fecha de su mismo mes).
create function app.anular_operacion(p_id uuid, p_fecha date, p_motivo text, p_contabilizar boolean default true) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_id uuid;
begin
  if p_fecha is null or not isfinite(p_fecha) or coalesce(btrim(p_motivo), '') = '' then
    raise exception 'la fecha y el motivo son obligatorios' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  if p_fecha > app.hoy(v_org) then
    raise exception 'la fecha % es futura', p_fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, p_fecha);
  -- Una sola vez: el bloqueo del original serializa a dos anulaciones simultáneas (la segunda ve la primera al despertar).
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = p_id for update;
  if not found then
    raise exception 'operación no encontrada' using errcode = 'P0002';
  end if;
  if v_o.revierte_a is not null then
    raise exception 'una anulación no se anula' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_o.id) then
    raise exception 'la operación % ya fue anulada', v_o.numero using errcode = 'P0001';
  end if;
  if p_fecha < v_o.fecha then
    raise exception 'la anulación no puede ser anterior a la operación original' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_o.caja_id, v_o.caja_destino_id) order by k.id for update;

  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, tc_real,
                             persona_id, vehiculo_id, serie, numero, revierte_a, motivo, grupo_id)
  values (v_org, p_fecha, v_o.sentido, v_o.caja_id, v_o.caja_destino_id, v_o.moneda, v_o.total, v_o.importe_destino, v_o.tc, v_o.tc_real,
          v_o.persona_id, v_o.vehiculo_id, v_o.serie, app.siguiente_numero(v_o.serie), v_o.id, btrim(p_motivo), v_o.grupo_id)
  returning id into v_id;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion)
  select org_id, v_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion
  from app.operacion_linea where org_id = v_org and operacion_id = v_o.id order by n;
  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo)
  select org_id, v_id, n, cuenta_codigo, base, importe, respaldo
  from app.operacion_retencion where org_id = v_org and operacion_id = v_o.id order by n;
  perform app.operacion_verificar_id(v_org, v_id);

  if p_contabilizar then
    perform app.contabilizar_operacion(v_id);
  end if;
  return v_id;
end $$;
revoke execute on function app.anular_operacion(uuid, date, text, boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------- RPC pública: contabilizar pendientes
-- Un lote por llamada (Supabase corta las consultas de authenticated a los 8 s): primero las nunca intentadas, luego las
-- intentadas hace más tiempo (las atascadas rotan y no tapan a las demás), en orden de fecha y creación, saltando lo que otra
-- sesión ya tiene bloqueado. Repetir mientras `contabilizadas` > 0; con 0 y más `pendientes` que el lote aún quedan operaciones
-- por intentar (seguir hasta recorrer ceil(pendientes / lote) lotes seguidos sin contabilizar nada). Con 0 y `pendientes` <= lote,
-- lo que queda está atascado: ver v_operaciones_pendientes.motivo.
create function public.contabilizar_pendientes(p_limite int default 200) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_id uuid;
  v_hechas int := 0;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_limite is null or p_limite not between 1 and 200 then
    raise exception 'el lote es de 1 a 200 operaciones' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  -- Primero se bloquean todas las operaciones del lote; después se contabiliza (y se toman los asientos).
  select array_agg(p.id) into v_ids from (
    select o.id from app.operacion_pendiente o
    left join app.operacion_motivo m on m.org_id = o.org_id and m.operacion_id = o.id
    where o.org_id = v_org
    order by m.intentado_en nulls first, o.fecha, o.created_at, o.id limit p_limite
    for update of o skip locked) p;
  -- Las cajas del lote también antes de cualquier asiento: registrar y anular las toman FOR UPDATE antes de contabilizar.
  perform 1 from app.caja k where k.org_id = v_org and k.id in (
    select o.caja_id from app.operacion o where o.org_id = v_org and o.id = any (coalesce(v_ids, '{}'))
    union select o.caja_destino_id from app.operacion o where o.org_id = v_org and o.id = any (coalesce(v_ids, '{}'))) order by k.id for share;
  foreach v_id in array coalesce(v_ids, '{}') loop
    if app.contabilizar_operacion(v_id) is not null then
      v_hechas := v_hechas + 1;
    end if;
  end loop;
  return jsonb_build_object('procesadas', coalesce(array_length(v_ids, 1), 0), 'contabilizadas', v_hechas,
    'pendientes', (select count(*) from app.operacion_pendiente o where o.org_id = v_org));
end $$;
revoke execute on function public.contabilizar_pendientes(int) from public, anon;
grant execute on function public.contabilizar_pendientes(int) to authenticated;

-- ---------------------------------------------------------------- vistas
create view public.v_cajas with (security_invoker = true) as
  select k.id, k.codigo, k.nombre, k.tipo, k.moneda, k.cuenta_codigo, app.caja_saldo(k.org_id, k.id) as saldo
  from app.caja k;
create view public.v_operaciones_pendientes with (security_invoker = true) as
  select o.id, o.serie, o.numero, o.fecha, o.sentido, k.codigo as caja, o.moneda, o.total, o.persona_id, o.revierte_a,
         m.motivo, m.intentado_en
  from app.operacion_pendiente o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  left join app.operacion_motivo m on m.org_id = o.org_id and m.operacion_id = o.id;
revoke all on public.v_cajas, public.v_operaciones_pendientes from public, anon, authenticated;
grant select on public.v_cajas, public.v_operaciones_pendientes to authenticated;
