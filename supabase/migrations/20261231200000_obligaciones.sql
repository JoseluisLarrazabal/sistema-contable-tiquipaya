-- CXC-01/02 y CXP-01/02 (PR 1, base de datos): cuentas por cobrar y por pagar. Plan: docs/plan-obligaciones.md.
-- La deuda es un auxiliar del libro: su saldo es la suma de las líneas del asiento con su obligacion_id (arquitectura §1, principio 4).
-- No hay un segundo libro: obligacion_movimiento solo vincula la deuda con la operación o el asiento que la mueve.
-- Orden de bloqueos (plan, punto 20): clave -> plan (compartido) -> periodo -> operaciones originales por id -> cajas por id ->
-- deudas por id -> conceptos -> personas -> fondos -> serie del recibo -> serie CXC/CXP -> serie AS.
-- Funciones que se redefinen, cada una desde su ÚLTIMA versión:
--   asiento_linea_validar, insertar_asiento, revertir_asiento (20261214100100_operaciones); asiento_verificar, crear_asiento (20261212100000_libro_contable);
--   generar_asiento (20261223100000_reparto_fondos); anular_recibos (20261227100000_anulacion_arqueo); registrar_egreso (20261222100000_egresos);
--   imprimir_recibos (20261228100000_ingresos); filas_ingresos e ingresos_json (20261229100000_reportes);
--   fijar_uso_concepto, concepto_uso_validar y estado_configuracion (20261224100000_nivelacion_frecuencias); sin_resolver (20261223100000_reparto_fondos).

-- ---------------------------------------------------------------- usos de concepto: deuda_entrada y deuda_salida
-- Un concepto por uso (índice único existente). deuda_entrada = entra efectivo (cobro de una deuda, préstamo recibido); deuda_salida = sale
-- efectivo (pago de una deuda, préstamo o anticipo entregado). Ambos de importe libre: el importe sale de la deuda.
alter table app.concepto
  drop constraint concepto_uso_valor,
  drop constraint concepto_uso_naturaleza,
  add constraint concepto_uso_valor check (uso in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'deuda_entrada', 'deuda_salida')),
  add constraint concepto_uso_naturaleza check (uso is null
    or (uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre)
    or (uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual') and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not importe_libre)
    or (uso = 'deuda_entrada' and naturaleza = 'cobro_cxc' and importe_libre and serie not in ('HR', 'AH', 'EG'))
    or (uso = 'deuda_salida' and naturaleza = 'egreso' and importe_libre and serie = 'EG')),
  -- CXC y CXP son las series de las deudas (se crean solas, como AS): un recibo con ellas chocaría con su numeración.
  add constraint concepto_serie_reservada check (serie not in ('AS', 'CXC', 'CXP'));

-- Última versión: 20261224100000_nivelacion_frecuencias.sql. Cambia solo lo de las deudas.
create or replace function app.concepto_uso_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.serie in ('CXC', 'CXP') then
    raise exception 'la serie % es de las deudas: elige otra serie para el concepto', new.serie using errcode = 'P0001';
  end if;
  if new.uso is not null and not (
       (new.uso = 'ahorro' and new.naturaleza = 'ahorro' and new.importe_libre)
       or (new.uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual') and new.naturaleza in ('ingreso_libre', 'ingreso_restringido') and not new.importe_libre)
       or (new.uso = 'deuda_entrada' and new.naturaleza = 'cobro_cxc' and new.importe_libre and new.serie not in ('HR', 'AH', 'EG'))
       or (new.uso = 'deuda_salida' and new.naturaleza = 'egreso' and new.importe_libre and new.serie = 'EG')) then
    raise exception 'el uso hoja exige un concepto de ingreso (libre o restringido) con tarifa (importe_libre = false), igual que nivelacion, frecuencia_semanal y '
      'frecuencia_anual; el uso ahorro, naturaleza ahorro con importe libre; deuda_entrada, naturaleza cobro_cxc con importe libre y una serie que no sea HR, AH ni EG; '
      'deuda_salida, naturaleza egreso con importe libre y serie EG. Quita o mueve el uso con fijar_uso_concepto' using errcode = 'P0001';
  end if;
  return new;
end $$;

-- Última versión: 20261224100000_nivelacion_frecuencias.sql. Cambia solo la lista de usos.
create or replace function public.fijar_uso_concepto(p_uso text, p_concepto text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_otro text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_uso is null or p_uso not in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'deuda_entrada', 'deuda_salida') then
    raise exception 'uso inválido: hoja, ahorro, nivelacion, frecuencia_semanal, frecuencia_anual, deuda_entrada o deuda_salida' using errcode = 'P0001';
  end if;
  -- Dos cambios del mismo uso se serializan: el segundo ve el resultado del primero.
  perform pg_advisory_xact_lock(hashtextextended('concepto_uso:' || v_org::text, 0));
  -- Todos los conceptos afectados (el destino y el que hoy tiene el uso) se bloquean juntos y por id: un solo orden, sin deadlock con el cobro.
  perform 1 from app.concepto k where k.org_id = v_org and (k.codigo = p_concepto or k.uso = p_uso) order by k.id for update;
  if p_concepto is not null then
    select k.id into v_id from app.concepto k where k.org_id = v_org and k.codigo = p_concepto;
    if not found then
      raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
    end if;
  end if;
  if v_id is not null then
    select k.uso into v_otro from app.concepto k where k.id = v_id;
    if v_otro is not null and v_otro <> p_uso then
      raise exception 'el concepto % ya tiene el uso %: quítalo primero con fijar_uso_concepto(''%'', null)', p_concepto, v_otro, v_otro using errcode = 'P0001';
    end if;
  end if;
  update app.concepto set uso = null where org_id = v_org and uso = p_uso and id is distinct from v_id;
  if v_id is not null then
    update app.concepto set uso = p_uso where id = v_id;
  end if;
end $$;

-- ---------------------------------------------------------------- regla_linea.importe = 'obligacion'
-- Como 'retencion', sin cuenta ni caja: la cuenta sale de la deuda. El importe sale del movimiento de la deuda.
alter table app.regla_linea
  drop constraint regla_linea_importe_check,
  drop constraint regla_linea_check,
  add constraint regla_linea_importe_check check (importe in ('total', 'neto', 'retencion', 'costo', 'destino', 'diferencia_cambio', 'obligacion')),
  add constraint regla_linea_check check (case when importe in ('retencion', 'obligacion') then cuenta_codigo is null and caja_ref is null
                                               else (cuenta_codigo is null) <> (caja_ref is null) end);

-- La línea de deuda solo va en la regla de un concepto de deuda, y en el sentido que el uso dice.
create function app.regla_linea_obligacion_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_uso text;
  v_sentido text;
begin
  if new.importe = 'obligacion' then
    select k.uso, r.sentido into v_uso, v_sentido from app.regla_contable r
    join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
    where r.org_id = new.org_id and r.id = new.regla_id;
    if v_uso is distinct from (case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end) then
      raise exception 'la línea de deuda solo va en la regla de entrada del concepto con uso deuda_entrada o en la de salida del concepto con uso deuda_salida'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke execute on function app.regla_linea_obligacion_validar() from public, anon, authenticated;
create trigger regla_linea_obligacion_validar before insert on app.regla_linea for each row execute function app.regla_linea_obligacion_validar();

-- ---------------------------------------------------------------- cuentas que llevan el saldo por deuda
-- En ellas toda línea exige obligacion_id; en las demás se prohíbe. No sirve requiere_auxiliar (marca también ahorros, garantías y sueldos).
-- El código de cuenta vale para cualquier plan (como el de las cajas y las reglas).
create table app.cuenta_deuda (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  cuenta_codigo text not null check (cuenta_codigo ~ '^[0-9]+$' and length(cuenta_codigo) in (1, 2, 3, 5, 7)),
  tipo text not null check (tipo in ('cobrar', 'pagar')),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, cuenta_codigo),
  unique (org_id, id)
);
select app.auditar_tabla('app.cuenta_deuda');

-- Una cuenta de caja no lleva deudas, ni al revés (la caja es el efectivo y sus líneas nacen de una operación).
create function app.cuenta_deuda_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from app.caja k where k.org_id = new.org_id and k.cuenta_codigo = new.cuenta_codigo) then
    raise exception 'la cuenta % es de una caja: no puede llevar deudas', new.cuenta_codigo using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.cuenta_deuda_validar() from public, anon, authenticated;
create trigger cuenta_deuda_validar before insert on app.cuenta_deuda for each row execute function app.cuenta_deuda_validar();

create function app.caja_cuenta_deuda_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from app.cuenta_deuda d where d.org_id = new.org_id and d.cuenta_codigo = new.cuenta_codigo) then
    raise exception 'la cuenta % lleva deudas: no puede ser la de una caja', new.cuenta_codigo using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.caja_cuenta_deuda_validar() from public, anon, authenticated;
create trigger caja_cuenta_deuda_validar before insert or update of cuenta_codigo on app.caja for each row execute function app.caja_cuenta_deuda_validar();

-- ---------------------------------------------------------------- la deuda (inmutable)
create table app.obligacion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  tipo text not null check (tipo in ('cobrar', 'pagar')),
  serie text not null, -- CXC (por cobrar) o CXP (por pagar): se crean solas
  numero bigint not null check (numero >= 1),
  codigo text generated always as (serie || '-' || lpad(numero::text, 3, '0')) stored,
  persona_id uuid not null, -- el deudor o el acreedor
  vehiculo_id uuid,
  cuenta_codigo text not null check (cuenta_codigo ~ '^[0-9]+$' and length(cuenta_codigo) in (1, 2, 3, 5, 7)),
  moneda text not null check (moneda in ('BOB', 'USD')),
  importe numeric(18, 2) not null check (importe > 0 and importe <= 9999999999999999.99), -- en la moneda de la deuda
  tasa_pactada numeric(18, 6) check (tasa_pactada > 0 and tasa_pactada <= 1000), -- solo deudas en USD; no mueve el libro
  fecha date not null check (isfinite(fecha)),
  descripcion text not null check (btrim(descripcion) <> '' and length(descripcion) <= 500
    and descripcion !~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]'),
  respaldo text check (respaldo is null or (btrim(respaldo) <> '' and length(respaldo) <= 200
    and respaldo !~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]')),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  txid xid8 not null, -- lo fija el trigger: el origen solo entra en esta transacción
  check ((tipo = 'cobrar' and serie = 'CXC') or (tipo = 'pagar' and serie = 'CXP')),
  check (tasa_pactada is null or moneda = 'USD'),
  constraint obligacion_numero_unico unique (org_id, serie, numero),
  unique (org_id, id),
  foreign key (org_id, serie) references app.serie (org_id, codigo),
  foreign key (org_id, persona_id) references app.persona (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id)
);
create index obligacion_persona on app.obligacion (org_id, persona_id);

-- Cuotas: reprogramar es normal y no toca el libro, así que no es inmutable (sí auditada). La suma es el importe de la deuda.
create table app.obligacion_cuota (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  obligacion_id uuid not null,
  n int not null check (n between 1 and 120),
  vencimiento date check (vencimiento is null or isfinite(vencimiento)), -- opcional solo si es la única cuota
  importe numeric(18, 2) not null check (importe > 0 and importe <= 9999999999999999.99),
  unique (obligacion_id, n),
  unique (org_id, id),
  foreign key (org_id, obligacion_id) references app.obligacion (org_id, id)
);
select app.auditar_tabla('app.obligacion_cuota');

-- Qué movió la deuda: una operación (con efectivo) o un asiento (sin efectivo). No guarda saldo: el saldo es del libro.
create table app.obligacion_movimiento (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  obligacion_id uuid not null,
  clase text not null check (clase in ('origen', 'aplicacion')),
  operacion_id uuid,
  asiento_id uuid,
  importe numeric(18, 2) not null check (importe > 0 and importe <= 9999999999999999.99), -- en la moneda de la deuda
  clave text not null check (btrim(clave) <> '' and length(clave) <= 120),
  huella text not null,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  txid xid8 not null,
  check ((operacion_id is null) <> (asiento_id is null)),
  constraint obligacion_movimiento_operacion_unico unique (org_id, operacion_id), -- una operación mueve una sola deuda
  constraint obligacion_movimiento_asiento_unico unique (org_id, asiento_id, obligacion_id), -- un asiento puede mover varias (apertura)
  constraint obligacion_movimiento_clave_unica unique (org_id, clave),
  unique (org_id, id),
  foreign key (org_id, obligacion_id) references app.obligacion (org_id, id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id)
);
create unique index obligacion_movimiento_origen on app.obligacion_movimiento (org_id, obligacion_id) where clase = 'origen';
create index obligacion_movimiento_deuda on app.obligacion_movimiento (org_id, obligacion_id);
create index obligacion_movimiento_asiento on app.obligacion_movimiento (org_id, asiento_id) where asiento_id is not null;

-- La línea del libro lleva la deuda. La reversión también (el espejo copia la columna).
alter table app.asiento_linea add column obligacion_id uuid;
alter table app.asiento_linea add foreign key (org_id, obligacion_id) references app.obligacion (org_id, id);
create index asiento_linea_obligacion on app.asiento_linea (org_id, obligacion_id) where obligacion_id is not null;

-- ---------------------------------------------------------------- inmutabilidad
create trigger inmutable before update or delete on app.obligacion for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.obligacion for each statement execute function app.libro_inmutable();
create trigger inmutable before update or delete on app.obligacion_movimiento for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.obligacion_movimiento for each statement execute function app.libro_inmutable();
alter table app.obligacion enable always trigger inmutable;
alter table app.obligacion enable always trigger inmutable_truncar;
alter table app.obligacion_movimiento enable always trigger inmutable;
alter table app.obligacion_movimiento enable always trigger inmutable_truncar;

-- Ni una regla ni una retención escriben en una cuenta de deudas: su línea no tendría deuda y la operación quedaría pendiente.
create function app.cuenta_deuda_reservada() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.cuenta_codigo is not null then
    perform app.bloquear_plan_compartido(new.org_id); -- marcar_cuenta_deuda toma la clave exclusiva
    if exists (select 1 from app.cuenta_deuda d where d.org_id = new.org_id and d.cuenta_codigo = new.cuenta_codigo) then
      raise exception 'la cuenta % lleva el saldo por deuda: se mueve desde Cuentas por cobrar o por pagar, no con una regla ni con una retención', new.cuenta_codigo
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke execute on function app.cuenta_deuda_reservada() from public, anon, authenticated;
create trigger regla_linea_cuenta_deuda before insert on app.regla_linea for each row execute function app.cuenta_deuda_reservada();
create trigger operacion_retencion_cuenta_deuda before insert on app.operacion_retencion for each row execute function app.cuenta_deuda_reservada();

-- ---------------------------------------------------------------- saldo: sale del mayor
-- Bs y, en las deudas en USD, dólares. Suma de las líneas con obligacion_id (el origen suma, las aplicaciones y las reversiones restan).
create function app.obligacion_saldo(p_org uuid, p_id uuid) returns table (bs numeric, me numeric)
language sql stable security definer set search_path = ''
as $$
  select coalesce(sum(case when (l.debe > 0) = (d.tipo = 'cobrar') then l.debe + l.haber else -(l.debe + l.haber) end), 0),
         coalesce(sum(case when l.importe_me is null then 0 when (l.debe > 0) = (d.tipo = 'cobrar') then l.importe_me else -l.importe_me end), 0)
  from app.obligacion d
  join app.asiento_linea l on l.org_id = d.org_id and l.obligacion_id = d.id
  where d.org_id = p_org and d.id = p_id;
$$;
revoke execute on function app.obligacion_saldo(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- validación de la deuda (BEFORE INSERT)
create function app.obligacion_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_cd app.cuenta_deuda;
  v_c app.cuenta;
begin
  perform app.bloquear_plan_compartido(new.org_id);
  new.txid := pg_current_xact_id();
  new.creado_por := auth.uid();
  new.created_at := now();
  if new.fecha > app.hoy(new.org_id) then
    raise exception 'la fecha % es futura', new.fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(new.org_id, new.fecha);
  select * into v_cd from app.cuenta_deuda d where d.org_id = new.org_id and d.cuenta_codigo = new.cuenta_codigo for share;
  if not found then
    raise exception 'la cuenta % no está marcada como cuenta de deudas', new.cuenta_codigo using errcode = 'P0001';
  end if;
  if v_cd.tipo <> new.tipo then
    raise exception 'la cuenta % es de deudas %: no sirve para una deuda %', new.cuenta_codigo,
      case v_cd.tipo when 'cobrar' then 'por cobrar' else 'por pagar' end, case new.tipo when 'cobrar' then 'por cobrar' else 'por pagar' end
      using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c
  where c.org_id = new.org_id and c.plan_id = app.plan_vigente(new.org_id, new.fecha) and c.codigo = new.cuenta_codigo for share;
  if not found then
    raise exception 'la cuenta % no existe en el plan de cuentas vigente al %', new.cuenta_codigo, new.fecha using errcode = 'P0001';
  end if;
  if not v_c.imputable or not v_c.activa then
    raise exception 'la cuenta % debe ser imputable y estar activa', new.cuenta_codigo using errcode = 'P0001';
  end if;
  if v_c.moneda <> new.moneda then
    raise exception 'la cuenta % es en % y la deuda en %: elige una cuenta de la misma moneda', new.cuenta_codigo, v_c.moneda, new.moneda
      using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.obligacion_validar() from public, anon, authenticated;
create trigger obligacion_validar before insert on app.obligacion for each row execute function app.obligacion_validar();

-- ---------------------------------------------------------------- validación del movimiento (BEFORE INSERT)
create function app.obligacion_movimiento_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_d app.obligacion;
  v_o app.operacion;
  v_a app.asiento;
  v_uso text;
  v_n int;
  v_suma numeric;
  v_sentido text;
begin
  new.txid := pg_current_xact_id();
  new.creado_por := auth.uid();
  new.created_at := now();
  select * into v_d from app.obligacion d where d.org_id = new.org_id and d.id = new.obligacion_id for update;
  if not found then
    raise exception 'deuda no encontrada' using errcode = 'P0002';
  end if;
  if new.clase = 'origen' and (v_d.txid <> pg_current_xact_id() or v_d.created_at <> now()) then
    raise exception 'el origen de una deuda se registra en la transacción que la crea' using errcode = 'P0001';
  end if;

  if new.operacion_id is not null then
    select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
    if not found or v_o.txid <> pg_current_xact_id() or v_o.created_at <> now() then
      raise exception 'el movimiento de una deuda se registra en la transacción de su operación' using errcode = 'P0001';
    end if;
    if v_o.revierte_a is not null or v_o.caja_destino_id is not null then
      raise exception 'una anulación o un traspaso entre cajas no mueve una deuda' using errcode = 'P0001';
    end if;
    if v_o.persona_id is distinct from v_d.persona_id then
      raise exception 'el recibo debe ir a nombre de la persona de la deuda %', v_d.codigo using errcode = 'P0001';
    end if;
    if v_o.fecha < v_d.fecha then
      raise exception 'un movimiento no puede ser anterior a su deuda (%): la deuda es del %', v_d.codigo, v_d.fecha using errcode = 'P0001';
    end if;
    -- cobrar: nace con una salida (préstamo, anticipo) y se cobra con una entrada; pagar: al revés.
    v_sentido := case when (new.clase = 'origen') = (v_d.tipo = 'cobrar') then 'salida' else 'entrada' end;
    if v_o.sentido <> v_sentido then
      raise exception 'este movimiento de la deuda % exige una % de caja', v_d.codigo, case v_sentido when 'entrada' then 'entrada' else 'salida' end
        using errcode = 'P0001';
    end if;
    select count(*), min(k.uso) into v_n, v_uso from app.operacion_linea l
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    where l.org_id = new.org_id and l.operacion_id = new.operacion_id;
    if v_n <> 1 or v_uso is distinct from (case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end) then
      raise exception 'el recibo de una deuda lleva una sola línea del concepto con uso %', case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end
        using errcode = 'P0001';
    end if;
    if not exists (select 1 from app.caja k where k.org_id = new.org_id and k.id = v_o.caja_id and k.tipo = 'ingresos') then
      raise exception 'las deudas se mueven con una caja de ingresos' using errcode = 'P0001';
    end if;
    -- Combinaciones admitidas: Bs con Bs, USD con USD, y cobrar una deuda en USD con una caja en Bs.
    if v_o.moneda = v_d.moneda then
      if v_o.total <> new.importe then
        raise exception 'el importe de la deuda (%) y el de la caja (%) deben ser iguales', new.importe, v_o.total using errcode = 'P0001';
      end if;
    elsif not (new.clase = 'aplicacion' and v_d.moneda = 'USD' and v_d.tipo = 'cobrar' and v_o.moneda = 'BOB') then
      raise exception 'combinación de monedas no admitida: la deuda es en % y la caja en %', v_d.moneda, v_o.moneda using errcode = 'P0001';
    end if;
  else
    select * into v_a from app.asiento a where a.org_id = new.org_id and a.id = new.asiento_id;
    if not found or v_a.txid <> pg_current_xact_id() or v_a.created_at <> now() then
      raise exception 'el movimiento de una deuda se registra en la transacción de su asiento' using errcode = 'P0001';
    end if;
    if v_a.operacion_id is not null or v_a.revierte_a is not null or v_a.tipo not in ('ajuste', 'apertura') then
      raise exception 'un movimiento sin efectivo va en un asiento de ajuste o de apertura que no sea de una operación' using errcode = 'P0001';
    end if;
    if v_a.fecha < v_d.fecha or (new.clase = 'origen' and v_a.fecha <> v_d.fecha) then
      raise exception 'el asiento no puede ser anterior a la deuda % (%)', v_d.codigo, v_d.fecha using errcode = 'P0001';
    end if;
    -- Lo que el asiento mueve de la deuda: con signo, en la moneda de la deuda. El origen suma; la aplicación resta.
    select count(*), coalesce(sum(case when (l.debe > 0) = (v_d.tipo = 'cobrar') then 1 else -1 end
                                    * case when v_d.moneda = 'USD' then l.importe_me else l.debe + l.haber end), 0)
    into v_n, v_suma
    from app.asiento_linea l where l.org_id = new.org_id and l.asiento_id = new.asiento_id and l.obligacion_id = new.obligacion_id;
    if v_n = 0 then
      raise exception 'el asiento no tiene líneas de la deuda %', v_d.codigo using errcode = 'P0001';
    end if;
    if v_suma <> (case new.clase when 'origen' then new.importe else -new.importe end) then
      raise exception 'el asiento mueve % de la deuda % y el movimiento dice %', v_suma, v_d.codigo, new.importe using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke execute on function app.obligacion_movimiento_validar() from public, anon, authenticated;
create trigger obligacion_movimiento_validar before insert on app.obligacion_movimiento for each row execute function app.obligacion_movimiento_validar();

-- ---------------------------------------------------------------- invariantes de la deuda (diferidos)
-- Saldo nunca negativo; con cero dólares, cero bolivianos (y al revés: si quedan dólares, quedan bolivianos). Cubre VAL-04, anular
-- un origen con pagos vigentes y cualquier vía futura. Toma la fila de la deuda: dos transacciones que la tocan se serializan y la
-- segunda ve las líneas de la primera.
create function app.obligacion_saldo_verificar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_d app.obligacion;
  v_s record;
begin
  select * into v_d from app.obligacion d where d.org_id = new.org_id and d.id = new.obligacion_id for update;
  select * into v_s from app.obligacion_saldo(new.org_id, new.obligacion_id);
  if v_s.bs < 0 or v_s.me < 0 then
    raise exception 'la deuda % quedaría con saldo negativo (Bs %, USD %): el importe supera lo que se debe, o hay pagos posteriores que anular antes',
      v_d.codigo, v_s.bs, v_s.me using errcode = 'P0001';
  end if;
  if v_d.moneda = 'USD' and (v_s.me = 0) <> (v_s.bs = 0) then
    raise exception 'la deuda % en dólares queda con USD % y Bs %: sin dólares no deben quedar bolivianos, y con dólares tampoco pueden faltar',
      v_d.codigo, v_s.me, v_s.bs using errcode = 'P0001';
  end if;
  return null;
end $$;
revoke execute on function app.obligacion_saldo_verificar() from public, anon, authenticated;
create constraint trigger obligacion_saldo after insert on app.asiento_linea
  deferrable initially deferred for each row when (new.obligacion_id is not null) execute function app.obligacion_saldo_verificar();

-- Una deuda nace con su movimiento de origen y con cuotas que suman su importe; sin eso no se confirma.
create function app.obligacion_verificar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_id uuid;
  v_d app.obligacion;
  v_n int;
  v_suma numeric;
begin
  if tg_table_name = 'obligacion' then
    v_id := new.id;
  elsif tg_op = 'DELETE' then
    v_id := old.obligacion_id;
  else
    v_id := new.obligacion_id;
  end if;
  select * into v_d from app.obligacion d where d.id = v_id;
  if not found then
    return null; -- la deuda ya no está (solo la limpieza de las pruebas la borra, con sus triggers de inmutabilidad apagados)
  end if;
  select count(*), coalesce(sum(c.importe), 0) into v_n, v_suma from app.obligacion_cuota c where c.org_id = v_d.org_id and c.obligacion_id = v_id;
  if v_n = 0 or v_suma <> v_d.importe then
    raise exception 'las cuotas de la deuda % suman % y la deuda es de %', v_d.codigo, v_suma, v_d.importe using errcode = 'P0001';
  end if;
  if v_n > 1 and exists (select 1 from app.obligacion_cuota c where c.obligacion_id = v_id and c.vencimiento is null) then
    raise exception 'con varias cuotas, cada una lleva su vencimiento' using errcode = 'P0001';
  end if;
  if tg_table_name = 'obligacion' and not exists (
       select 1 from app.obligacion_movimiento m where m.org_id = v_d.org_id and m.obligacion_id = v_id and m.clase = 'origen') then
    raise exception 'la deuda % no tiene su movimiento de origen', v_d.codigo using errcode = 'P0001';
  end if;
  return null;
end $$;
revoke execute on function app.obligacion_verificar() from public, anon, authenticated;
create constraint trigger obligacion_verificar after insert on app.obligacion
  deferrable initially deferred for each row execute function app.obligacion_verificar();
create constraint trigger obligacion_cuota_verificar after insert or update or delete on app.obligacion_cuota
  deferrable initially deferred for each row execute function app.obligacion_verificar();

-- ---------------------------------------------------------------- avisos de configuración: activar un plan y estado inicial
-- Última versión: 20261223100000_reparto_fondos.sql. Se agrega 'deudas'.
create or replace function app.sin_resolver(p_org uuid, p_plan uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'reglas', coalesce((
      select jsonb_agg(jsonb_build_object('concepto', k.codigo, 'sentido', r.sentido, 'moneda', r.moneda, 'cuenta', l.cuenta_codigo)
                       order by k.codigo, r.sentido, r.moneda, l.cuenta_codigo)
      from app.regla_contable r
      join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
      join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
      where r.org_id = p_org and l.cuenta_codigo is not null and r.reemplazada_en is null
        and r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                               where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.reemplazada_en is null
                                 and q.moneda is not distinct from r.moneda)
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = l.cuenta_codigo
                        and c.imputable and c.activa)), '[]'::jsonb),
    'cajas', coalesce((
      select jsonb_agg(jsonb_build_object('caja', k.codigo, 'cuenta', k.cuenta_codigo) order by k.codigo)
      from app.caja k
      where k.org_id = p_org
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = k.cuenta_codigo
                        and c.imputable and c.activa and c.moneda = k.moneda)), '[]'::jsonb),
    -- Cuentas de deuda que el plan no tiene, o no sirven, o cambian la moneda de sus deudas: desde ahí no se cobran ni se pagan.
    'deudas', coalesce((
      select jsonb_agg(jsonb_build_object('cuenta', d.cuenta_codigo, 'tipo', d.tipo) order by d.cuenta_codigo)
      from app.cuenta_deuda d
      where d.org_id = p_org
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = d.cuenta_codigo
                        and c.imputable and c.activa
                        and not exists (select 1 from app.obligacion o where o.org_id = p_org and o.cuenta_codigo = d.cuenta_codigo and o.moneda <> c.moneda))),
      '[]'::jsonb));
$$;

-- Última versión: 20261224100000_nivelacion_frecuencias.sql. Se agrega la fila de las deudas.
create or replace function public.estado_configuracion()
returns table (clave text, titulo text, ok boolean, aviso boolean, detalle text, ruta text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_n int;
  v_a int;
  v_b int;
  v_c int;
  v_d int;
  v_m int;
  v_txt text;
  v_plan uuid;
  v_pest text;
  v_pmes int;
  v_prob text[];
  v_rep text;
  v_listo boolean;
  v_hay boolean;
  v_nrep int;
  s record;
  kc app.concepto;
  fc app.centro_costo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy();

  -- Gestión abierta que cubre hoy y, dentro de ella, un periodo abierto que contenga hoy (cobrar exige el periodo, no solo la gestión).
  select g.anio::text, p.estado::text, p.mes into v_txt, v_pest, v_pmes
  from app.gestion g left join app.periodo p on p.org_id = g.org_id and p.gestion_id = g.id and v_hoy between p.fecha_inicio and p.fecha_fin
  where g.org_id = v_org and g.estado = 'abierto' and v_hoy between g.fecha_inicio and g.fecha_fin;
  clave := 'gestion'; titulo := 'Gestión contable abierta'; ruta := '/configuracion/gestion'; aviso := false;
  ok := v_txt is not null and v_pest = 'abierto';
  detalle := case when v_txt is null then 'No hay una gestión abierta que cubra hoy.'
                  when v_pest is distinct from 'abierto' then 'El periodo de hoy (' || lpad(coalesce(v_pmes, 0)::text, 2, '0') || '/' || v_txt || ') '
                       || case v_pest when 'cerrado' then 'está cerrado: Administración debe reabrirlo para poder cobrar.'
                                      when 'en_revision' then 'está en revisión: devuélvelo a abierto para poder cobrar.'
                                      else 'no existe: revisa la gestión.' end
                  else 'Gestión ' || v_txt || ' abierta, con el periodo de hoy abierto.' end;
  return next;

  -- Plan de cuentas que rige hoy.
  select p.codigo, p.id into v_txt, v_plan from app.plan_cuentas p
  where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1;
  clave := 'plan'; titulo := 'Plan de cuentas activo'; ruta := '/configuracion/plan'; aviso := false;
  ok := v_txt is not null;
  detalle := case when ok then 'Plan «' || v_txt || '» vigente.' else 'Ningún plan de cuentas está activo.' end;
  return next;

  -- Series con número inicial confirmado: existir en app.serie ya significa que alguien lo fijó con configurar_serie.
  for s in select * from (values ('HR', 'hojas de ruta'), ('AH', 'ahorro'), ('MV', 'materiales y otros cobros'), ('EG', 'egresos')) t (codigo, uso) loop
    select e.ultimo into v_n from app.serie e where e.org_id = v_org and e.codigo = s.codigo;
    clave := 'serie_' || lower(s.codigo); titulo := 'Serie ' || s.codigo || ' (' || s.uso || ')'; ruta := '/configuracion/series'; aviso := false;
    ok := v_n is not null;
    detalle := case when ok then 'El próximo recibo será el N.º ' || (v_n + 1) || '.' else 'Falta fijar el número inicial.' end;
    return next;
  end loop;

  -- Cajas: ingresos y ahorro en Bs son las que usa la ventanilla. Aviso: una caja cuya cuenta no sirve en el plan vigente.
  select count(*) filter (where c.tipo = 'ingresos' and c.moneda = 'BOB'),
         count(*) filter (where c.tipo = 'ahorro' and c.moneda = 'BOB'),
         count(*)
    into v_a, v_b, v_n from app.caja c where c.org_id = v_org;
  -- Cuenta ausente o no imputable en el plan vigente (v_c) y cuenta en otra moneda que la caja (v_m).
  select count(*) filter (where not exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.imputable and u.activa)),
         count(*) filter (where exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.moneda <> c.moneda))
    into v_c, v_m from app.caja c where c.org_id = v_org and v_plan is not null;
  clave := 'cajas'; titulo := 'Cajas de ingresos y de ahorro (Bs)'; ruta := '/configuracion/cajas';
  ok := v_a > 0 and v_b > 0;
  aviso := ok and (v_c > 0 or v_m > 0);
  detalle := case when not ok then 'Faltan: ' || concat_ws(' y ', case when v_a = 0 then 'caja de ingresos en Bs' end, case when v_b = 0 then 'caja de ahorro en Bs' end) || '.'
                  when aviso then concat_ws(' ', case when v_c > 0 then v_c || ' caja(s) usan una cuenta que no existe o no es imputable en el plan vigente.' end,
                                                 case when v_m > 0 then v_m || ' caja(s) usan una cuenta de otra moneda que la caja.' end)
                  else v_n || ' caja(s) configuradas.' end;
  return next;

  select count(*) into v_n from app.centro_costo f where f.org_id = v_org and f.vigente_desde <= v_hoy and (f.vigente_hasta is null or f.vigente_hasta >= v_hoy);
  clave := 'fondos'; titulo := 'Fondos'; ruta := '/configuracion/fondos'; aviso := false;
  ok := v_n > 0;
  detalle := case when ok then v_n || ' fondo(s) vigentes.' else 'No hay fondos vigentes.' end;
  return next;

  select count(*) into v_n from app.linea l where l.org_id = v_org;
  clave := 'lineas'; titulo := 'Líneas'; ruta := '/configuracion/lineas'; aviso := false;
  ok := v_n > 0;
  detalle := case when ok then v_n || ' línea(s).' else 'No hay líneas registradas.' end;
  return next;

  -- Conceptos activos: cada uno necesita regla contable vigente del sentido que usa (cobros: entrada; egresos: salida)
  -- y, si no es de importe libre, tarifa vigente. El sentido solo se exige a las naturalezas que lo fijan.
  select count(*),
         count(*) filter (where not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy)),
         count(*) filter (where not k.importe_libre and not exists (select 1 from app.tarifa t where t.org_id = k.org_id and t.concepto_id = k.id and t.vigente_desde <= v_hoy)),
         count(*) filter (where exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy)
                            and not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy
                                              and r.sentido = case when k.naturaleza = 'egreso' then 'salida' else 'entrada' end)
                            and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'material', 'cobro_cxc', 'aporte_patrimonial', 'ahorro', 'egreso'))
    into v_n, v_a, v_b, v_d from app.concepto k where k.org_id = v_org and k.activo;
  clave := 'conceptos'; titulo := 'Conceptos con regla contable y tarifa'; ruta := '/configuracion/conceptos'; aviso := false;
  ok := v_n > 0 and v_a = 0 and v_b = 0 and v_d = 0;
  select count(*) into v_nrep from app.concepto k where k.org_id = v_org and k.activo and app.reparto_no_suma(v_org, k.id, v_hoy) is not null;
  aviso := ok and v_nrep > 0;
  detalle := case when v_n = 0 then 'No hay conceptos activos.'
                  when ok then v_n || ' concepto(s) activos, todos con regla' || (case when exists (select 1 from app.concepto z where z.org_id = v_org and z.activo and not z.importe_libre) then ' y tarifa' else '' end) || '.'
                       || case when aviso then ' Aviso: ' || v_nrep || ' con un reparto por fondo que no suma la tarifa vigente (sus cobros quedan pendientes).' else '' end
                  else concat_ws(' · ', case when v_a > 0 then v_a || ' sin regla vigente' end,
                                        case when v_d > 0 then v_d || ' con regla del sentido contrario (los cobros usan «entrada»; los egresos, «salida»)' end,
                                        case when v_b > 0 then v_b || ' sin tarifa vigente' end) || '.' end;
  return next;

  -- Concepto de la hoja y del ahorro: lo que cobrar_hojas exige de ellos. AUX es el rol de la ventanilla: la hoja debe estar habilitada para AUX;
  -- el ahorro no (cobrar_hojas exime a AUX de su habilitación: solo ahorra dentro del cobro, y el constraint concepto_aux_solo_venta lo prohíbe).
  for s in select * from (values ('hoja', 'Concepto de la hoja de ruta (uso «hoja»)', null), ('ahorro', 'Concepto del ahorro (uso «ahorro»)', null),
                                 ('nivelacion', 'Concepto de la nivelación (uso «nivelacion»)', null),
                                 ('frecuencia_semanal', 'Concepto de la frecuencia semanal (uso «frecuencia_semanal»)', 'radio_movil'),
                                 ('frecuencia_anual', 'Concepto de la frecuencia anual (uso «frecuencia_anual»)', 'volqueta')) t (uso, tit, modalidad) loop
    select * into kc from app.concepto z where z.org_id = v_org and z.uso = s.uso and z.activo;
    clave := 'uso_' || s.uso; titulo := s.tit; ruta := '/configuracion/conceptos'; aviso := false;
    v_prob := array[]::text[];
    if found then
      if s.uso <> 'ahorro' and not ('AUX'::app.rol = any (kc.roles_habilitados)) then
        v_prob := v_prob || 'no está habilitado para la ventanilla (AUX): habilítalo en el concepto'::text;
      end if;
      if kc.centro_costo_id is not null then
        select * into fc from app.centro_costo z where z.org_id = v_org and z.id = kc.centro_costo_id;
        if fc.vigente_desde > v_hoy or fc.vigente_hasta < v_hoy then
          v_prob := v_prob || ('su fondo por defecto ' || fc.codigo || ' no está vigente hoy (rige del ' || to_char(fc.vigente_desde, 'DD/MM/YYYY')
                     || coalesce(' al ' || to_char(fc.vigente_hasta, 'DD/MM/YYYY'), ' en adelante') || '): elige otro fondo en el concepto o crea uno vigente');
        end if;
      end if;
      if s.uso <> 'ahorro' and not exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = kc.id and t.vigente_desde <= v_hoy) then
        v_prob := v_prob || 'no tiene una tarifa vigente: créala en el concepto'::text;
      end if;
      if not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = v_org and r.concepto_id = kc.id and r.sentido = 'entrada'
                       and r.vigente_desde <= v_hoy and (r.moneda is null or r.moneda = 'BOB')) then
        v_prob := v_prob || 'no tiene una regla contable de entrada vigente en Bs: créala en el concepto'::text;
      end if;
    end if;
    v_listo := kc.id is not null and cardinality(v_prob) = 0;
    -- Frecuencias: solo hacen falta si hay vehículos de esa modalidad; sin concepto listo es un aviso, no un bloqueo.
    v_hay := s.modalidad is not null and exists (select 1 from app.vehiculo ve where ve.org_id = v_org and ve.modalidad = s.modalidad and ve.baja_fecha is null);
    ok := v_listo or s.modalidad is not null;
    v_rep := case when kc.id is not null then app.reparto_no_suma(v_org, kc.id, v_hoy) end;
    aviso := (v_listo and v_rep is not null) or (not v_listo and v_hay);
    detalle := case when not v_listo and s.modalidad is not null and not v_hay then 'No hay vehículos de esta modalidad: no hace falta.'
                    when not v_listo and s.modalidad is not null and kc.id is null then 'Aviso: hay vehículos de esta modalidad y ningún concepto activo tiene este uso.'
                    when not v_listo and s.modalidad is not null then 'Aviso: hay vehículos de esta modalidad y el concepto ' || kc.codigo || ' ' || array_to_string(v_prob, '; y ') || '.'
                    when kc.id is null then 'Ningún concepto activo tiene este uso.'
                    when aviso then 'Concepto ' || kc.codigo || '. Aviso: ' || v_rep || ' (los cobros quedan pendientes hasta corregir la regla).'
                    when ok then 'Concepto ' || kc.codigo || '.'
                    else 'El concepto ' || kc.codigo || ' ' || array_to_string(v_prob, '; y ') || '.' end;
    return next;
  end loop;

  -- Usuarios: hace falta al menos un ADM y un AUX; sin CON es solo aviso.
  select count(*) filter (where u.rol = 'ADM'), count(*) filter (where u.rol = 'CON'), count(*) filter (where u.rol = 'AUX')
    into v_a, v_b, v_c from app.usuario_rol u where u.org_id = v_org and u.activo;
  clave := 'usuarios'; titulo := 'Usuarios con rol'; ruta := '/configuracion/usuarios';
  ok := v_a > 0 and v_c > 0;
  aviso := ok and v_b = 0;
  detalle := 'ADM ' || v_a || ' · CON ' || v_b || ' · AUX ' || v_c || case when not ok then '. Hace falta al menos un ADM y un AUX.' when aviso then '. Sin usuario de Contabilidad.' else '.' end;
  return next;

  -- Deudas (opcional): solo aparece si algo de ellas está configurado; avisa si quedó a medias.
  select count(*) into v_a from app.concepto k where k.org_id = v_org and k.activo and k.uso in ('deuda_entrada', 'deuda_salida');
  select count(*) into v_b from app.cuenta_deuda d where d.org_id = v_org;
  if v_a > 0 or v_b > 0 then
    clave := 'deudas'; titulo := 'Cuentas por cobrar y por pagar'; ruta := case when v_b = 0 then '/configuracion/plan' else '/configuracion/conceptos' end;
    ok := true; aviso := v_a < 2 or v_b = 0;
    detalle := case when v_b = 0 then 'Aviso: hay un concepto de deudas y ninguna cuenta marcada como cuenta de deudas.'
                    when v_a < 2 then 'Aviso: hay cuentas de deudas y falta un concepto activo con uso «deuda_entrada» o «deuda_salida».'
                    else v_b || ' cuenta(s) de deudas y sus dos conceptos.' end;
    return next;
  end if;
end $$;

-- ---------------------------------------------------------------- RLS
-- ADM y CON leen; AUX no entra (la deuda es de tesorería). Se escribe solo por las RPC.
alter table app.cuenta_deuda enable row level security;
alter table app.obligacion enable row level security;
alter table app.obligacion_cuota enable row level security;
alter table app.obligacion_movimiento enable row level security;
grant select on app.cuenta_deuda, app.obligacion, app.obligacion_cuota, app.obligacion_movimiento to authenticated;
create policy cuenta_deuda_select on app.cuenta_deuda for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy obligacion_select on app.obligacion for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy obligacion_cuota_select on app.obligacion_cuota for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
create policy obligacion_movimiento_select on app.obligacion_movimiento for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
-- obligacion y obligacion_movimiento no se auditan: son inmutables y guardan autor y fecha (excepción explícita en 30_bitacora).



-- ---------------------------------------------------------------- libro (última versión: 20261214100100_operaciones.sql)
create or replace function app.asiento_linea_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_a app.asiento;
  v_c app.cuenta;
  v_f app.centro_costo;
  v_rev boolean; -- reversión: exenta de cuenta activa, plan y fondo vigentes
  v_cd app.cuenta_deuda;
  v_d app.obligacion;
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
  -- CXC/CXP: una cuenta de deudas exige la deuda de la línea (misma cuenta, moneda y persona, y no anterior a ella); las demás la prohíben.
  select * into v_cd from app.cuenta_deuda x where x.org_id = new.org_id and x.cuenta_codigo = v_c.codigo for share;
  if found then
    if new.obligacion_id is null then
      raise exception 'la cuenta % lleva el saldo por deuda: indica la deuda de la línea', v_c.codigo using errcode = 'P0001';
    end if;
    select * into v_d from app.obligacion o where o.org_id = new.org_id and o.id = new.obligacion_id;
    if not found then
      raise exception 'deuda no encontrada' using errcode = 'P0002';
    end if;
    if v_d.cuenta_codigo <> v_c.codigo then
      raise exception 'la deuda % es de la cuenta %, no de la %', v_d.codigo, v_d.cuenta_codigo, v_c.codigo using errcode = 'P0001';
    end if;
    if v_d.moneda <> v_c.moneda then
      raise exception 'la deuda % es en % y la cuenta % en %', v_d.codigo, v_d.moneda, v_c.codigo, v_c.moneda using errcode = 'P0001';
    end if;
    if new.persona_id is distinct from v_d.persona_id then
      raise exception 'la línea de la deuda % debe ir a nombre de su persona', v_d.codigo using errcode = 'P0001';
    end if;
    if v_a.fecha < v_d.fecha then
      raise exception 'un movimiento no puede ser anterior a su deuda (%): la deuda es del %', v_d.codigo, v_d.fecha using errcode = 'P0001';
    end if;
  elsif new.obligacion_id is not null then
    raise exception 'la cuenta % no lleva deudas: la línea no puede indicar una deuda', v_c.codigo using errcode = 'P0001';
  end if;
  return new;
end $$;


-- Última versión: 20261212100000_libro_contable.sql. El espejo compara también obligacion_id.
create or replace function app.asiento_verificar() returns trigger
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
         or (r.cuenta_id, r.debe, r.haber, r.importe_me, r.tc, r.centro_costo_id, r.persona_id, r.obligacion_id)
            is distinct from (o.cuenta_id, o.haber, o.debe, o.importe_me, o.tc, o.centro_costo_id, o.persona_id, o.obligacion_id)
    ) then
      raise exception 'la reversión no es el espejo exacto del asiento original' using errcode = 'P0001';
    end if;
  end if;
  return null;
end $$;


-- Última versión: 20261214100100_operaciones.sql. Las líneas llevan obligacion_id y las deudas se bloquean por id.
create or replace function app.insertar_asiento(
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
  -- Las deudas, por id: después de las cajas y antes de las series (plan de obligaciones, punto 20), como el cobro. Al revés sería un deadlock.
  perform 1 from app.obligacion d
  where d.org_id = v_org and d.id in (select (x ->> 'obligacion_id')::uuid from jsonb_array_elements(p_lineas) x) order by d.id for update;

  insert into app.serie (org_id, codigo, nombre) values (v_org, 'AS', 'Asientos') on conflict (org_id, codigo) do nothing;
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, revierte_a, operacion_id)
  values (v_org, app.siguiente_numero('AS'), p_fecha, p_tipo, btrim(p_glosa), p_revierte_a, p_operacion_id)
  returning id into v_id;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc, centro_costo_id, persona_id, glosa, regla_linea_id, obligacion_id)
  select v_org, v_id, x.n, x.cuenta_id, x.debe, x.haber, x.importe_me, x.tc, x.centro_costo_id, x.persona_id, x.glosa, x.regla_linea_id, x.obligacion_id
  from jsonb_to_recordset(p_lineas) as x (n int, cuenta_id uuid, debe numeric, haber numeric, importe_me numeric,
                                          tc numeric, centro_costo_id uuid, persona_id uuid, glosa text, regla_linea_id uuid, obligacion_id uuid)
  order by x.n;
  return v_id;
end $$;


-- Última versión: 20261214100100_operaciones.sql. La reversión lleva la deuda de cada línea.
create or replace function app.revertir_asiento(p_id uuid, p_fecha date, p_glosa text, p_operacion_id uuid default null) returns uuid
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
      'centro_costo_id', l.centro_costo_id, 'persona_id', l.persona_id, 'glosa', l.glosa, 'regla_linea_id', l.regla_linea_id, 'obligacion_id', l.obligacion_id) order by l.n)
    from app.asiento_linea l where l.org_id = v_org and l.asiento_id = v_o.id), p_operacion_id);
end $$;


-- Última versión: 20261212100000_libro_contable.sql. Cada línea puede llevar obligacion_id.
create or replace function app.crear_asiento(p_fecha date, p_tipo app.tipo_asiento, p_glosa text, p_lineas jsonb) returns uuid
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
  v_obl uuid;
  v_debe numeric;
  v_haber numeric;
  v_me numeric;
  v_tc numeric;
  v_permitidas text[] := array['cuenta', 'debe', 'haber', 'importe_me', 'tc', 'centro_costo', 'persona_id', 'glosa', 'plan', 'obligacion_id'];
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

    v_obl := null;
    if jsonb_typeof(v_l -> 'obligacion_id') = 'string' then
      if not pg_input_is_valid(v_l ->> 'obligacion_id', 'uuid') then
        raise exception 'línea %: obligacion_id inválido', v_n using errcode = 'P0001';
      end if;
      v_obl := (v_l ->> 'obligacion_id')::uuid;
    elsif v_l ? 'obligacion_id' and jsonb_typeof(v_l -> 'obligacion_id') <> 'null' then
      raise exception 'línea %: obligacion_id inválido', v_n using errcode = 'P0001';
    end if;

    v_res[v_n] := jsonb_build_object(
      'n', v_n, 'cuenta_id', v_cuenta, 'debe', v_debe, 'haber', v_haber, 'importe_me', v_me, 'tc', v_tc,
      'centro_costo_id', v_cc, 'persona_id', v_pers, 'glosa', nullif(btrim(v_l ->> 'glosa'), ''), 'obligacion_id', v_obl);
  end loop;
  return app.insertar_asiento(p_fecha, p_tipo, p_glosa, null, to_jsonb(v_res));
end $$;


-- ---------------------------------------------------------------- motor: la línea de la deuda
-- Arma la línea de la deuda de una operación (regla con importe 'obligacion'). La cuenta sale de la deuda, no de la regla.
-- En Bs: el importe del movimiento. En USD: el origen vale importe × tc de la operación; una aplicación baja la deuda a su valor en
-- libros (Bs pendientes × USD aplicados ÷ USD pendientes; el último pago toma todo lo que queda en Bs), así no queda residuo aunque
-- cambie la tasa. La diferencia contra el efectivo la arma generar_asiento en las cuentas de ganancia y pérdida de la regla.
-- La línea lleva la tasa que resulta de su valor en libros.
create function app.armar_linea_obligacion(
  p_plan uuid, p_o app.operacion, p_m app.obligacion_movimiento, p_d app.obligacion, p_rl app.regla_linea
) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_c app.cuenta;
  v_s record;
  v_bs numeric;
  v_tc numeric;
  v_lado text;
begin
  -- cobrar: nace al Debe y se cobra al Haber; pagar: al revés.
  v_lado := case when (p_m.clase = 'origen') = (p_d.tipo = 'cobrar') then 'debe' else 'haber' end;
  if p_rl.lado <> v_lado then
    raise exception 'la regla pone la deuda % al % y este movimiento la lleva al %', p_d.codigo, upper(left(p_rl.lado, 1)) || substr(p_rl.lado, 2),
      upper(left(v_lado, 1)) || substr(v_lado, 2) using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c where c.org_id = p_o.org_id and c.plan_id = p_plan and c.codigo = p_d.cuenta_codigo;
  if not found then
    raise exception 'la cuenta % de la deuda % no existe en el plan vigente al %', p_d.cuenta_codigo, p_d.codigo, p_o.fecha using errcode = 'P0001';
  end if;
  if not v_c.imputable or not v_c.activa then
    raise exception 'la cuenta % de la deuda % debe ser imputable y estar activa', p_d.cuenta_codigo, p_d.codigo using errcode = 'P0001';
  end if;
  if v_c.moneda <> p_d.moneda then
    raise exception 'la cuenta % es en % y la deuda % en %', v_c.codigo, v_c.moneda, p_d.codigo, p_d.moneda using errcode = 'P0001';
  end if;

  if p_d.moneda = 'BOB' then
    if p_o.moneda <> 'BOB' then
      raise exception 'una deuda en bolivianos se mueve con una caja en bolivianos' using errcode = 'P0001';
    end if;
    v_bs := p_m.importe;
  elsif p_m.clase = 'origen' then
    if p_o.moneda <> 'USD' then
      raise exception 'una deuda en dólares nace con una caja en dólares' using errcode = 'P0001';
    end if;
    v_bs := round(p_m.importe * p_o.tc, 2);
  else
    select * into v_s from app.obligacion_saldo(p_d.org_id, p_d.id);
    if p_m.importe > v_s.me then
      raise exception 'el importe (USD %) supera el saldo de la deuda % (USD %)', p_m.importe, p_d.codigo, v_s.me using errcode = 'P0001';
    end if;
    v_bs := round(v_s.bs * p_m.importe / v_s.me, 2); -- el último pago (importe = saldo) da exactamente lo que queda en Bs
  end if;
  if v_bs <= 0 then
    raise exception 'el importe es demasiado pequeño: no baja la deuda % ni un centavo de boliviano', p_d.codigo using errcode = 'P0001';
  end if;
  v_tc := case when p_d.moneda = 'USD' then round(v_bs / p_m.importe, 6) end;
  return jsonb_build_object(
    'cuenta_id', v_c.id, 'debe', case when v_lado = 'debe' then v_bs else 0 end, 'haber', case when v_lado = 'haber' then v_bs else 0 end,
    'importe_me', case when p_d.moneda = 'USD' then p_m.importe end, 'tc', v_tc,
    'centro_costo_id', null, 'persona_id', p_d.persona_id, 'glosa', null, 'regla_linea_id', p_rl.id, 'obligacion_id', p_d.id);
end $$;
revoke execute on function app.armar_linea_obligacion(uuid, app.operacion, app.obligacion_movimiento, app.obligacion, app.regla_linea) from public, anon, authenticated;



-- Última versión: 20261223100000_reparto_fondos.sql. Cambia solo lo de la deuda (CXC/CXP).
create or replace function app.generar_asiento(p_o app.operacion) returns uuid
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
  v_f app.regla_linea_fondo;
  v_nf int;
  v_sf numeric;
  v_su numeric;
  v_om app.obligacion_movimiento;
  v_d app.obligacion;
  v_difs app.regla_linea[] := '{}'::app.regla_linea[];
  v_nob int := 0;
  v_falta numeric;
  v_dl app.regla_linea;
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

  -- Operación de una deuda (CXC/CXP): su movimiento dice qué deuda y cuánto; la regla pone la línea con importe 'obligacion'.
  select * into v_om from app.obligacion_movimiento m where m.org_id = v_org and m.operacion_id = p_o.id;
  if found then
    select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_om.obligacion_id;
    if (select count(*) from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id) <> 1 then
      raise exception 'la operación de una deuda lleva una sola línea' using errcode = 'P0001';
    end if;
  end if;

  for v_ol in select * from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id order by l.n loop
    select r.id into v_regla from app.regla_contable r
    where r.org_id = v_org and r.concepto_id = v_ol.concepto_id and r.sentido = p_o.sentido and r.reemplazada_en is null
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
      if v_rl.importe = 'obligacion' then
        if v_om.id is null then
          raise exception 'la regla usa la deuda y la operación no tiene deuda' using errcode = 'P0001';
        end if;
        v_n := v_n + 1;
        v_nob := v_nob + 1;
        v_res[v_n] := app.armar_linea_obligacion(v_plan, p_o, v_om, v_d, v_rl) || jsonb_build_object('n', v_n);
        continue;
      end if;
      -- En la operación de una deuda, la diferencia de cambio es lo que falta para balancear: se arma al final, en el lado que falte.
      if v_rl.importe = 'diferencia_cambio' and p_o.caja_destino_id is null and v_om.id is not null then
        v_difs := array_append(v_difs, v_rl);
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
      -- Reparto por fondo (CC-01): una línea por fondo, con la misma cuenta y lado. El reparto de la regla manda sobre el fondo de la
      -- línea de operación. La suma tiene que ser exactamente el importe de la línea: no se reescala ni se ajusta en silencio.
      if v_rl.importe = 'total' and v_rl.con_fondo then
        select count(*), coalesce(sum(f.importe * v_ol.cantidad), 0), coalesce(sum(f.importe), 0) into v_nf, v_sf, v_su
        from app.regla_linea_fondo f where f.org_id = v_org and f.regla_linea_id = v_rl.id;
        if v_nf > 0 then
          if p_o.moneda <> 'BOB' then
            raise exception 'el reparto por fondo solo vale para operaciones en Bs y esta es en %', p_o.moneda using errcode = 'P0001';
          end if;
          if v_ol.cantidad <> trunc(v_ol.cantidad) then
            raise exception 'el reparto por fondo exige cantidad entera y la línea tiene %', trim_scale(v_ol.cantidad) using errcode = 'P0001';
          end if;
          if v_sf <> v_ol.importe then
            raise exception 'el reparto por fondo suma Bs % por unidad y el precio cobrado es Bs %: crea una versión de la regla con el reparto nuevo',
              to_char(v_su, 'FM999999999999990.00'), to_char(round(v_ol.importe / v_ol.cantidad, 2), 'FM999999999999990.00') using errcode = 'P0001';
          end if;
          for v_f in select f.* from app.regla_linea_fondo f join app.centro_costo c on c.org_id = f.org_id and c.id = f.centro_costo_id
                     where f.org_id = v_org and f.regla_linea_id = v_rl.id order by c.codigo loop
            v_n := v_n + 1;
            v_res[v_n] := app.armar_linea(v_plan, p_o, v_rl, v_f.importe * v_ol.cantidad, 'BOB', v_codigo, v_f.centro_costo_id, null)
                          || jsonb_build_object('n', v_n);
          end loop;
          continue;
        end if;
      end if;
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
    if v_om.id is not null then
      select coalesce(sum((x ->> 'debe')::numeric - (x ->> 'haber')::numeric), 0) into v_falta from unnest(v_res) x;
      if v_falta <> 0 then
        if v_d.moneda = 'BOB' then
          raise exception 'la regla no balancea: el efectivo y la deuda % difieren en Bs % y en bolivianos no hay diferencia de cambio', v_d.codigo, abs(v_falta)
            using errcode = 'P0001';
        end if;
        v_dl := null;
        foreach v_rl in array v_difs loop
          if v_rl.lado = (case when v_falta > 0 then 'haber' else 'debe' end) then
            v_dl := v_rl;
          end if;
        end loop;
        if v_dl.id is null then
          raise exception 'el efectivo y la deuda difieren en Bs %: la regla necesita una línea de diferencia de cambio al %', abs(v_falta),
            case when v_falta > 0 then 'Haber' else 'Debe' end using errcode = 'P0001';
        end if;
        v_n := v_n + 1;
        v_res[v_n] := app.armar_linea(v_plan, p_o, v_dl, abs(v_falta), 'BOB', v_dl.cuenta_codigo, v_ol.centro_costo_id, null) || jsonb_build_object('n', v_n);
      end if;
    end if;
  end loop;
  if v_om.id is not null and v_nob <> 1 then
    raise exception 'la regla de una operación de deuda lleva exactamente una línea de deuda' using errcode = 'P0001';
  end if;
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

  select format('%s-%s %s', p_o.serie, p_o.numero, left(string_agg(k.nombre, ', ' order by l.n), 150)) into v_glosa
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = v_org and l.operacion_id = p_o.id;
  return app.insertar_asiento(p_o.fecha, case when p_o.caja_destino_id is not null then 'traspaso'
                                              when p_o.sentido = 'entrada' then 'ingreso' else 'egreso' end::app.tipo_asiento,
                              v_glosa, null, to_jsonb(v_res), p_o.id);
end $$;

revoke execute on function app.generar_asiento(app.operacion) from public, anon, authenticated;


-- Última versión: 20261227100000_anulacion_arqueo.sql. Se agrega el bloqueo de las deudas, entre las cajas y las series.
create or replace function public.anular_recibos(p_operaciones uuid[], p_motivo text) returns jsonb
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

  -- 1) plan (compartido) 2) periodo 3) operaciones originales por id 4) cajas por id 5) deudas por id 6) series por código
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
  -- Las deudas que esas operaciones mueven, antes de las series: un cobro toma la deuda y después la serie del recibo, y si esta
  -- anulación tomara la serie primero, los dos se esperarían.
  perform 1 from app.obligacion d where d.org_id = v_org and d.id in (
    select m.obligacion_id from app.obligacion_movimiento m where m.org_id = v_org and m.operacion_id = any (v_ids)) order by d.id for update;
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


-- Última versión: 20261222100000_egresos.sql. Rechaza un concepto con uso (como registrar_ingreso): el pago de una deuda no es un egreso nuevo.
create or replace function public.registrar_egreso(p_clave text, p_datos jsonb, p_aceptar_duplicado boolean default false) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_perm text[] := array['caja', 'concepto', 'importe', 'fondo', 'persona_id', 'beneficiario', 'glosa', 'respaldo'];
  v_k text;
  v_mal constant text := '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_mal_glosa constant text := '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_key text;
  v_importe numeric;
  v_pers uuid;
  v_ben text;
  v_glosa text;
  v_resp text;
  v_linea jsonb;
  v_op jsonb;
  v_hoy date;
  v_caja uuid;
  v_tipo text;
  v_conc app.concepto;
  v_prev record;
  v_id uuid;
  v_o app.operacion;
  v_d app.operacion_detalle;
begin
  perform app.exigir_rol('CON', 'ADM');
  v_rol := app.rol_actual();
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  if p_aceptar_duplicado is null then
    raise exception 'p_aceptar_duplicado no puede ser nulo' using errcode = 'P0001';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'los datos del egreso deben ser un objeto' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'clave desconocida %', v_k using errcode = 'P0001';
  end loop;
  if jsonb_typeof(p_datos -> 'caja') is distinct from 'string' then
    raise exception 'la caja es obligatoria (código)' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_datos -> 'concepto') is distinct from 'string' then
    raise exception 'el concepto es obligatorio (código)' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'el importe debe ser mayor que cero' using errcode = 'P0001';
  end if;
  if v_importe < 0.10 then
    raise exception 'el importe mínimo es 0,10: el comprobante no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  foreach v_k in array array['fondo', 'beneficiario', 'respaldo', 'glosa'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) not in ('string', 'null') then
      raise exception '% debe ser texto', v_k using errcode = 'P0001';
    end if;
  end loop;
  if p_datos ? 'persona_id' and jsonb_typeof(p_datos -> 'persona_id') <> 'null'
     and (jsonb_typeof(p_datos -> 'persona_id') <> 'string' or not pg_input_is_valid(p_datos ->> 'persona_id', 'uuid')) then
    raise exception 'persona_id inválido' using errcode = 'P0001';
  end if;
  v_pers := (p_datos ->> 'persona_id')::uuid;
  v_ben := nullif(btrim(regexp_replace(normalize(p_datos ->> 'beneficiario', nfc), '\s+', ' ', 'g')), ''); -- NFC y espacios internos colapsados
  if (v_pers is null) = (v_ben is null) then
    raise exception 'indica el beneficiario: una persona registrada o un nombre, no ambos ni ninguno' using errcode = 'P0001';
  end if;
  if length(v_ben) > 200 then
    raise exception 'el beneficiario admite hasta 200 caracteres' using errcode = 'P0001';
  end if;
  if v_ben ~ v_mal then
    raise exception 'el beneficiario contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;
  v_glosa := nullif(btrim(p_datos ->> 'glosa'), '');
  if v_glosa is null then
    raise exception 'la glosa es obligatoria' using errcode = 'P0001';
  end if;
  if length(v_glosa) > 500 then
    raise exception 'la glosa admite hasta 500 caracteres' using errcode = 'P0001';
  end if;
  v_resp := nullif(btrim(p_datos ->> 'respaldo'), '');
  if v_resp is null then
    raise exception 'el respaldo es obligatorio (número de factura o recibo, o «sin respaldo»)' using errcode = 'P0001';
  end if;
  if length(v_resp) > 200 then
    raise exception 'el respaldo admite hasta 200 caracteres' using errcode = 'P0001';
  end if;
  if v_glosa ~ v_mal_glosa then
    raise exception 'la glosa contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;
  if v_resp ~ v_mal then
    raise exception 'el respaldo contiene caracteres no permitidos (de control, de dirección de texto o invisibles)' using errcode = 'P0001';
  end if;

  v_key := 'egreso:' || p_clave;
  v_linea := jsonb_build_object('concepto', p_datos ->> 'concepto', 'cantidad', 1, 'importe', v_importe);
  if p_datos ? 'fondo' and jsonb_typeof(p_datos -> 'fondo') = 'string' then
    v_linea := v_linea || jsonb_build_object('fondo', p_datos ->> 'fondo');
  end if;
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', 'salida', 'caja', p_datos ->> 'caja', 'lineas', jsonb_build_array(v_linea));
  if v_pers is not null then
    v_op := v_op || jsonb_build_object('persona_id', v_pers);
  end if;

  -- 0) Clave (el mismo candado que registrar_operacion): una repetición espera al primer envío y ve su egreso.
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    select * into v_d from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = v_o.id;
    if not found or v_o.creado_por is distinct from auth.uid()
       or (v_d.beneficiario is distinct from v_ben) or v_d.glosa <> v_glosa or v_d.respaldo is distinct from v_resp
       or v_o.persona_id is distinct from v_pers then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    perform app.registrar_operacion(v_op); -- compara la huella del resto (caja, concepto, importe, fondo)
    return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'duplicado', false,
      'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_o.id));
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja 4) concepto
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select k.id, k.tipo into v_caja, v_tipo from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if v_tipo <> 'ingresos' then
    raise exception 'los egresos salen de una caja de ingresos; la devolución de ahorros tiene su propio registro' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_caja for update;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.codigo = p_datos ->> 'concepto' for share;
  if not found then
    raise exception 'concepto % no encontrado', p_datos ->> 'concepto' using errcode = 'P0002';
  end if;
  -- También sin el uso: su regla pide una deuda y el egreso quedaría pendiente para siempre.
  if v_conc.uso is not null or exists (select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
       where r.org_id = v_org and r.concepto_id = v_conc.id and r.reemplazada_en is null and l.importe = 'obligacion') then
    raise exception 'el concepto % es de deudas: se paga desde Cuentas por pagar', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_conc.naturaleza <> 'egreso' then
    raise exception 'el concepto % no es de egreso', v_conc.codigo using errcode = 'P0001';
  end if;
  if v_conc.serie <> 'EG' then
    raise exception 'el concepto % no es de la serie EG', v_conc.codigo using errcode = 'P0001';
  end if;
  if not v_conc.activo then
    raise exception 'el concepto % está inactivo', v_conc.codigo using errcode = 'P0001';
  end if;
  if not (v_rol = any (v_conc.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para el concepto %', v_conc.codigo using errcode = '42501';
  end if;

  -- El concepto ganó fondo después de que la pantalla cargó sus datos: sin esto se registraría con un fondo que la persona no vio.
  -- La pantalla siempre envía la clave «fondo» (null = sin fondo). El hint le dice que recargue.
  if v_conc.centro_costo_id is not null and jsonb_typeof(p_datos -> 'fondo') is distinct from 'string' then
    raise exception 'el concepto % ahora tiene fondo: recarga los datos y elige el fondo', v_conc.codigo using errcode = 'P0001', hint = 'recargar';
  end if;

  -- Posible duplicado: egreso vivo de hoy, misma caja, mismo concepto y mismo beneficiario. Con la caja bloqueada, ve lo confirmado.
  if not p_aceptar_duplicado then
    select o.serie, o.numero, o.total, (select u.email from auth.users u where u.id = o.creado_por)::text as email into v_prev
    from app.operacion o
    join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    where o.org_id = v_org and o.serie = 'EG' and o.revierte_a is null and o.fecha = v_hoy and o.caja_id = v_caja and l.concepto_id = v_conc.id
      and (case when v_pers is not null then o.persona_id = v_pers else o.persona_id is null and lower(extensions.unaccent(normalize(d.beneficiario, nfc))) = lower(extensions.unaccent(v_ben)) end)
      and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)
    order by o.numero desc limit 1;
    if found then
      return jsonb_build_object('duplicado', true, 'previo', jsonb_build_object(
        'serie', v_prev.serie, 'numero', v_prev.numero, 'total', v_prev.total, 'creado_por_email', v_prev.email));
    end if;
  end if;

  v_id := app.registrar_operacion(v_op);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, v_ben, v_glosa, v_resp);
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'duplicado', false, 'anulado', false);
end $$;


-- Última versión: 20261228100000_ingresos.sql. El cobro de una deuda (uso deuda_entrada) tiene formato de recibo de ingreso; el pago, el de egreso (serie EG).
create or replace function public.imprimir_recibos(p_operaciones uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  if p_operaciones is null or array_ndims(p_operaciones) is distinct from 1 or cardinality(p_operaciones) not between 1 and 60 then
    raise exception 'indica de 1 a 60 recibos' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(p_operaciones) x where x is null) then
    raise exception 'los recibos no pueden ser nulos' using errcode = 'P0001';
  end if;
  select array_agg(distinct x order by x) into v_ids from unnest(p_operaciones) x;
  if cardinality(v_ids) <> cardinality(p_operaciones) then
    raise exception 'hay recibos repetidos' using errcode = 'P0001';
  end if;
  if (select count(*) from app.operacion o where o.org_id = v_org and o.id = any (v_ids)) <> cardinality(v_ids) then
    raise exception 'recibo no encontrado' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (o.revierte_a is not null or not (o.serie in ('HR', 'AH', 'EG')
                  -- Las series son libres (las fija cada concepto): lo que da formato es el concepto. Cobros de ingreso (los mismos que registrar_ingreso admite) y nivelación o frecuencias.
                  or (o.sentido = 'entrada' and o.caja_destino_id is null and exists (
                        select 1 from app.obligacion_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id))
                  or (o.sentido = 'entrada' and o.caja_destino_id is null and exists (
                        select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
                        where l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
                          and (k.uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_anual')
                               or (k.uso is null and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia', 'aporte_patrimonial')))))))) then
    raise exception 'este recibo aún no tiene formato' using errcode = 'P0001';
  end if;
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.sentido = 'salida') then
    raise exception 'tu rol no imprime comprobantes de egreso' using errcode = '42501';
  end if;
  -- AUX imprime solo lo que registró cuando hay detalle (pagador, glosa): sin él (hojas, ahorros, nivelaciones, frecuencias) no hay nada ajeno que leer.
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
                                          where o.org_id = v_org and o.id = any (v_ids) and o.creado_por is distinct from auth.uid()) then
    raise exception 'solo puedes imprimir los ingresos que registraste tú' using errcode = '42501';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie <> 'HR' and (o.total < 0.10 or o.total > 999999.99)) then
    raise exception 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)' using errcode = 'P0001';
  end if;
  -- El formato imprime una sola línea por recibo: si no, no se imprime a medias.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (select count(*) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id) <> 1) then
    raise exception 'este recibo no tiene el formato de una sola línea' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie = 'EG'
             and not exists (select 1 from app.operacion_detalle d where d.org_id = o.org_id and d.operacion_id = o.id)) then
    raise exception 'este egreso no tiene detalle: no se puede imprimir' using errcode = 'P0001';
  end if;
  -- Dos impresiones simultáneas del mismo recibo se serializan: solo una es el original.
  perform pg_advisory_xact_lock(hashtextextended('impresion:' || v_org::text || ':' || x::text, 0)) from unnest(v_ids) x;

  select coalesce(jsonb_agg(r.j order by r.ord), '[]'::jsonb) into v_res
  from (
    select p.ord, jsonb_build_object(
      'operacion_id', o.id, 'serie', o.serie, 'numero', o.numero, 'numero_texto', lpad(o.numero::text, 6, '0'),
      'copia', exists (select 1 from app.impresion i where i.org_id = o.org_id and i.operacion_id = o.id),
      'anulado', exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id),
      'fecha', o.fecha, 'hora', to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
      'titular', pe.nombre,
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
                  and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
      'linea', li.codigo,
      'semana', coalesce(h.semana, l.semana), 'gestion', coalesce(h.gestion, l.gestion), -- solo lo guardado: nunca se recalcula con el calendario de hoy
      'concepto_codigo', k.codigo, 'concepto_nombre', k.nombre,
      'cantidad', l.cantidad, 'precio', coalesce(l.precio, l.importe), 'importe', l.importe, 'total', o.total)
      || case when o.serie = 'EG' then jsonb_build_object(
           'caja_codigo', ca.codigo, 'caja_nombre', ca.nombre, 'moneda', o.moneda,
           'beneficiario', coalesce(d.beneficiario, pe.nombre), 'glosa', d.glosa, 'respaldo', d.respaldo,
           'fondo_codigo', f.codigo, 'fondo_nombre', f.nombre)
         when o.serie not in ('HR', 'AH') then jsonb_build_object(
           'caja_nombre', ca.nombre, 'pagador', coalesce(d.beneficiario, pe.nombre), 'glosa', coalesce(d.glosa, k.nombre), 'respaldo', d.respaldo,
           'fondo_codigo', fa.codigo, 'fondo_nombre', fa.nombre)
         else '{}'::jsonb end as j
    from unnest(p_operaciones) with ordinality p (id, ord)
    join app.operacion o on o.org_id = v_org and o.id = p.id
    join app.org g on g.id = o.org_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id
    left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
    -- Fondo del recibo de ingreso: el que el asiento usó (un solo fondo). Si la regla reparte entre varios o no lleva fondo, no se imprime ninguno.
    left join lateral (select max(c.codigo) as codigo, max(c.nombre) as nombre from app.asiento a
                       join app.asiento_linea al on al.org_id = a.org_id and al.asiento_id = a.id and al.centro_costo_id is not null
                       join app.centro_costo c on c.org_id = al.org_id and c.id = al.centro_costo_id
                       where a.org_id = o.org_id and a.operacion_id = o.id having count(distinct al.centro_costo_id) = 1) fa on true
    left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
    left join app.persona pe on pe.org_id = o.org_id and pe.id = o.persona_id
    left join app.vehiculo ve on ve.org_id = o.org_id and ve.id = o.vehiculo_id
    left join app.linea li on li.org_id = ve.org_id and li.id = ve.linea_id
  ) r;
  if jsonb_array_length(v_res) <> cardinality(v_ids) then
    raise exception 'no se pudieron preparar todos los recibos' using errcode = 'P0001';
  end if;
  insert into app.impresion (org_id, operacion_id) select v_org, x from unnest(v_ids) x;
  return v_res;
end $$;


-- Última versión: 20261229100000_reportes.sql. El cobro de una deuda y el préstamo recibido van en su propio grupo, no en los ingresos.
create or replace function app.filas_ingresos(p_org uuid, p_desde date, p_hasta date)
returns table (grupo text, concepto_id uuid, codigo text, nombre text, fecha date, creado timestamptz, recibo text, cliente text,
               cantidad numeric, bs numeric, usd numeric, anulado boolean, anula text)
language sql stable set search_path = ''
as $$
  -- Es de deudas por lo que pasó (tiene movimiento; la anulación, el de su original), no por el uso que el concepto tenga hoy.
  select case when exists (select 1 from app.obligacion_movimiento m where m.org_id = o.org_id and m.operacion_id = coalesce(o.revierte_a, o.id)) then 'deudas'
              else case k.naturaleza when 'ingreso_libre' then 'servicios' when 'ingreso_restringido' then 'servicios' when 'cobro_cxc' then 'servicios'
                     when 'material' then 'materiales' else 'otras' end end,
         k.id, k.codigo, k.nombre, o.fecha, o.created_at, app.recibo_texto(o.serie, o.numero), p.nombre,
         l.cantidad * s.signo,
         case when o.moneda = 'BOB' then l.importe * s.signo else 0 end,
         case when o.moneda = 'USD' then l.importe * s.signo else 0 end,
         (a.id is not null and a.fecha <= p_hasta),
         case when r.id is not null then app.recibo_texto(r.serie, r.numero) end
  from app.operacion o
  join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id and ca.tipo = 'ingresos'
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
  left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
  cross join lateral (select case when o.revierte_a is null then 1 else -1 end as signo) s
  where o.org_id = p_org and o.sentido = 'entrada' and o.fecha between p_desde and p_hasta
    and not (r.id is not null and r.fecha >= p_desde);
$$;


create or replace function app.ingresos_json(p_org uuid, p_desde date, p_hasta date, p_detalle boolean) returns jsonb
language sql stable set search_path = ''
as $$
  with f as (select * from app.filas_ingresos(p_org, p_desde, p_hasta)),
  c as (
    select f.grupo, f.codigo, f.nombre,
           coalesce(sum(f.cantidad) filter (where not f.anulado), 0) as cantidad,
           coalesce(sum(f.bs) filter (where not f.anulado), 0) as bs,
           coalesce(sum(f.usd) filter (where not f.anulado), 0) as usd,
           jsonb_agg(jsonb_build_object('fecha', f.fecha, 'recibo', f.recibo, 'cliente', f.cliente, 'cantidad', f.cantidad,
                'bs', f.bs, 'usd', f.usd, 'anulado', f.anulado, 'anula', f.anula) order by f.fecha, f.creado, f.recibo) filter (where p_detalle) as documentos
    from f group by f.grupo, f.codigo, f.nombre),
  g as (
    select c.grupo, sum(c.cantidad) as cantidad, sum(c.bs) as bs, sum(c.usd) as usd,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre, 'cantidad', c.cantidad, 'bs', c.bs, 'usd', c.usd,
                'documentos', c.documentos)) order by c.codigo) as conceptos
    from c group by c.grupo)
  select jsonb_build_object(
    'desde', p_desde, 'hasta', p_hasta,
    'grupos', coalesce((select jsonb_agg(jsonb_build_object('grupo', g.grupo,
        'nombre', case g.grupo when 'servicios' then 'Servicios' when 'materiales' then 'Materiales' when 'deudas' then 'Cobros de deudas y préstamos' else 'Otras entradas' end,
        'cantidad', g.cantidad, 'bs', g.bs, 'usd', g.usd, 'conceptos', g.conceptos)
        order by case g.grupo when 'servicios' then 1 when 'materiales' then 2 when 'otras' then 3 else 4 end) from g), '[]'::jsonb),
    -- El grupo 'deudas' sale en su renglón y no suma al total de ingresos.
    'total', jsonb_build_object('cantidad', coalesce((select sum(g.cantidad) from g where g.grupo <> 'deudas'), 0),
                                'bs', coalesce((select sum(g.bs) from g where g.grupo <> 'deudas'), 0),
                                'usd', coalesce((select sum(g.usd) from g where g.grupo <> 'deudas'), 0)));
$$;
