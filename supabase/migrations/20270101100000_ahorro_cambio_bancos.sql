-- AHO-01, FX-01 y BAN-01: ahorro sin hoja, tipo de cambio contable y cuentas de banco con traspasos. Solo base de datos.
-- Orden de bloqueos (el de registrar_operacion): clave -> plan (compartido) -> periodo -> cajas por id -> conceptos, personas, vehículos y fondos -> serie.
-- El tipo de cambio de una fecha va aparte, con un candado consultivo por organización y fecha: quien lo usa lo toma compartido y quien lo
-- corrige, exclusivo. Quien corrige no toma ningún otro bloqueo, así que el candado nunca cierra un ciclo con las cajas.
-- Obligaciones toma de aquí la tasa del día (al final se redefinen app.obl_tasa, las tres funciones que la llaman y estado_configuracion).
-- No toca registrar_egreso, imprimir_recibos, filas_ingresos ni las funciones del asiento: el egreso en dólares y desde banco y el comprobante
-- impreso del traspaso llegan en un segundo paso.

-- ---------------------------------------------------------------- cajas: la cuenta de banco es una caja
alter table app.caja drop constraint caja_tipo_check;
alter table app.caja add constraint caja_tipo_check check (tipo in ('ingresos', 'ahorro', 'banco'));
-- Las cuatro cajas de efectivo siguen siendo únicas por tipo y moneda; de bancos puede haber varias por moneda.
alter table app.caja drop constraint caja_org_id_tipo_moneda_key;
create unique index caja_tipo_moneda_efectivo on app.caja (org_id, tipo, moneda) where tipo <> 'banco';
alter table app.caja
  add column banco text check (banco is null or (btrim(banco) <> '' and length(banco) <= 80)),
  add column numero_cuenta text check (numero_cuenta is null or (btrim(numero_cuenta) <> '' and length(numero_cuenta) <= 40)),
  add constraint caja_banco_datos check ((tipo = 'banco') = (banco is not null and numero_cuenta is not null));

create or replace view public.v_cajas_catalogo with (security_invoker = true) as
  select id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta from app.caja;

-- Un banco no se cuenta con billetes: se compara con su extracto. Toda entrada al arqueo pasa por arqueo_conteo.
create function app.arqueo_conteo_sin_banco() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from app.caja k where k.org_id = new.org_id and k.id = new.caja_id and k.tipo = 'banco') then
    raise exception 'Una cuenta de banco no se arquea: su saldo se compara con el extracto del banco.' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.arqueo_conteo_sin_banco() from public, anon, authenticated;
create trigger arqueo_conteo_sin_banco before insert on app.arqueo_conteo for each row execute function app.arqueo_conteo_sin_banco();

-- ---------------------------------------------------------------- tipo de cambio (FX-01)
-- Una tasa contable por organización y fecha, en Bs por dólar. Se escribe solo por guardar_tipo_cambio.
create table app.tipo_cambio (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  fecha date not null check (isfinite(fecha)),
  valor numeric(18, 6) not null check (valor > 0 and valor <= 1000), -- el mismo tope que operacion.tc
  fuente text not null default 'BCB' check (fuente in ('BCB', 'manual')),
  evidencia text not null check (btrim(evidencia) <> '' and length(evidencia) <= 500
    and evidencia !~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]'),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, fecha),
  unique (org_id, id)
);
select app.auditar_tabla('app.tipo_cambio');

alter table app.tipo_cambio enable row level security;
grant select on app.tipo_cambio to authenticated;
create policy tipo_cambio_select on app.tipo_cambio for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- Las tasas del día que usó algo VIVO: ni las anulaciones (conservan la tasa del original) ni lo anulado cuentan, porque anular es la
-- forma de corregir una tasa mal puesta. En una operación manda su tc; sus líneas pueden llevar además una tasa de valor en libros.
-- De los asientos sin operación cuentan sus líneas, salvo las que no llevan la tasa del día sino la de valor en libros
-- (round(bs / importe_me, 6)): rendir o condonar una deuda (movimiento «aplicacion») y los arrastres de saldo (cierre, traspaso_plan).
create function app.tasas_vivas(p_org uuid, p_fecha date) returns setof numeric
language sql stable security definer set search_path = ''
as $$
  select o.tc from app.operacion o where o.org_id = p_org and o.fecha = p_fecha and o.tc is not null and o.revierte_a is null
    and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)
  union all
  select l.tc from app.asiento a join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id
  where a.org_id = p_org and a.fecha = p_fecha and l.tc is not null and a.operacion_id is null and a.revierte_a is null
    and a.tipo not in ('cierre', 'traspaso_plan')
    and not exists (select 1 from app.asiento r where r.org_id = a.org_id and r.revierte_a = a.id)
    and not exists (select 1 from app.obligacion_movimiento m where m.org_id = a.org_id and m.asiento_id = a.id and m.clase = 'aplicacion');
$$;
revoke execute on function app.tasas_vivas(uuid, date) from public, anon, authenticated;

create function app.tc_usada(p_org uuid, p_fecha date) returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from app.tasas_vivas(p_org, p_fecha)) $$;
revoke execute on function app.tc_usada(uuid, date) from public, anon, authenticated;

-- La única vía para obtener la tasa de un día. Toma el candado compartido (quien corrige espera a que esta transacción termine) y lo lee
-- DESPUÉS de tomarlo. Sin tasa, rechaza: nunca usa la de otro día.
create function app.tc_del_dia(p_org uuid, p_fecha date) returns numeric
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_valor numeric;
begin
  perform pg_advisory_xact_lock_shared(hashtextextended('tipo_cambio:' || p_org::text || ':' || p_fecha::text, 0));
  select t.valor into v_valor from app.tipo_cambio t where t.org_id = p_org and t.fecha = p_fecha;
  if v_valor is null then
    raise exception 'Falta el tipo de cambio del %. Regístralo en Configuración, Tipo de cambio, y vuelve a intentar.', to_char(p_fecha, 'DD/MM/YYYY')
      using errcode = 'P0001', hint = 'sin_tasa';
  end if;
  return v_valor;
end $$;
revoke execute on function app.tc_del_dia(uuid, date) from public, anon, authenticated;

-- Registra la tasa de un día o la corrige. Corregir exige motivo y solo se puede si nada vivo la usó; el cambio queda en la bitácora.
-- Si la tasa se aleja más de 5 % de la última registrada antes (o, si no hay, de la más cercana) y no se confirmó, no escribe nada y
-- devuelve {requiere_confirmar: true, fecha, valor, ultima: {fecha, valor}, desvio}.
create function public.guardar_tipo_cambio(p_fecha date, p_valor numeric, p_fuente text, p_evidencia text, p_motivo text default null,
  p_confirmar boolean default false) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ev text := nullif(btrim(p_evidencia), '');
  v_mot text := nullif(btrim(p_motivo), '');
  v_t app.tipo_cambio;
  v_ref app.tipo_cambio;
  v_pide jsonb;
begin
  perform app.exigir_rol('CON', 'ADM');
  if p_fecha is null or not isfinite(p_fecha) then
    raise exception 'Indica la fecha del tipo de cambio.' using errcode = 'P0001';
  end if;
  if p_fecha > app.hoy(v_org) then
    raise exception 'No se registra el tipo de cambio de un día que todavía no llegó.' using errcode = 'P0001';
  end if;
  if p_valor is null or p_valor <= 0 or p_valor > 1000 or p_valor <> round(p_valor, 6) then
    raise exception 'El tipo de cambio debe ser mayor que cero, con hasta 6 decimales.' using errcode = 'P0001';
  end if;
  if p_fuente is null or p_fuente not in ('BCB', 'manual') then
    raise exception 'La fuente del tipo de cambio es BCB o manual.' using errcode = 'P0001';
  end if;
  if v_ev is null then
    raise exception 'Escribe la evidencia del tipo de cambio (la página del BCB, el número de comunicado o de dónde salió).' using errcode = 'P0001';
  end if;
  if length(v_ev) > 500 or v_ev ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'La evidencia admite hasta 500 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;
  if v_mot is not null and (length(v_mot) > 300 or v_mot ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]') then
    raise exception 'El motivo admite hasta 300 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;

  -- Exclusivo: espera a quien está usando la tasa de ese día y hace esperar a quien quiera usarla.
  perform pg_advisory_xact_lock(hashtextextended('tipo_cambio:' || v_org::text || ':' || p_fecha::text, 0));
  select * into v_t from app.tipo_cambio t where t.org_id = v_org and t.fecha = p_fecha;
  if v_t.id is not null and v_t.valor = p_valor and v_t.fuente = p_fuente and v_t.evidencia = v_ev then
    return jsonb_build_object('requiere_confirmar', false, 'fecha', p_fecha, 'valor', p_valor, 'corregida', false);
  end if;
  select * into v_ref from app.tipo_cambio t where t.org_id = v_org and t.fecha <> p_fecha order by (t.fecha > p_fecha), abs(t.fecha - p_fecha) limit 1;
  if v_ref.id is not null and round(abs(p_valor - v_ref.valor) / v_ref.valor, 4) > 0.05 and not coalesce(p_confirmar, false) then
    v_pide := jsonb_build_object('requiere_confirmar', true, 'fecha', p_fecha, 'valor', p_valor,
      'ultima', jsonb_build_object('fecha', v_ref.fecha, 'valor', v_ref.valor), 'desvio', round(abs(p_valor - v_ref.valor) / v_ref.valor, 4));
  end if;
  if v_t.id is null then
    -- Algo vivo ya usó una tasa ese día sin tasa registrada (anterior a esta tabla, o una deuda sin efectivo): la nueva no la contradice.
    if exists (select 1 from app.tasas_vivas(v_org, p_fecha) t (tc) where t.tc <> p_valor) then
      raise exception 'Ya hay operaciones o asientos en dólares del % con otra tasa: no se puede registrar una distinta.', to_char(p_fecha, 'DD/MM/YYYY')
        using errcode = 'P0001';
    end if;
    if v_pide is not null then
      return v_pide;
    end if;
    insert into app.tipo_cambio (org_id, fecha, valor, fuente, evidencia) values (v_org, p_fecha, p_valor, p_fuente, v_ev);
    return jsonb_build_object('requiere_confirmar', false, 'fecha', p_fecha, 'valor', p_valor, 'corregida', false);
  end if;
  if app.tc_usada(v_org, p_fecha) then
    raise exception 'La tasa del % ya se usó en operaciones o asientos: no se corrige. Si está mal, anula primero esas operaciones.',
      to_char(p_fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if v_mot is null or length(v_mot) < 3 then
    raise exception 'Escribe el motivo de la corrección (al menos 3 letras).' using errcode = 'P0001';
  end if;
  if v_pide is not null then
    return v_pide;
  end if;
  perform app.fijar_contexto_auditoria(v_mot);
  update app.tipo_cambio set valor = p_valor, fuente = p_fuente, evidencia = v_ev, creado_por = auth.uid() where id = v_t.id;
  return jsonb_build_object('requiere_confirmar', false, 'fecha', p_fecha, 'valor', p_valor, 'corregida', true);
end $$;

-- La tasa de un día (hoy por defecto) y la última registrada antes: la pantalla la propone con su fecha y la persona la confirma.
create function public.tipo_cambio_del_dia(p_fecha date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_f date;
  v_t app.tipo_cambio;
  v_u app.tipo_cambio;
begin
  perform app.exigir_rol('CON', 'ADM');
  v_f := coalesce(p_fecha, app.hoy(v_org));
  select * into v_t from app.tipo_cambio t where t.org_id = v_org and t.fecha = v_f;
  select * into v_u from app.tipo_cambio t where t.org_id = v_org and t.fecha < v_f order by t.fecha desc limit 1;
  return jsonb_build_object('fecha', v_f,
    'valor', v_t.valor, 'fuente', v_t.fuente, 'evidencia', v_t.evidencia,
    'ultima', case when v_u.id is not null then jsonb_build_object('fecha', v_u.fecha, 'valor', v_u.valor, 'fuente', v_u.fuente) end);
end $$;

-- Historial, del día más nuevo al más viejo. `usada`: ya hay operaciones o asientos con esa tasa, así que no se corrige.
create function public.tipos_cambio(p_limite int default 60)
returns table (fecha date, valor numeric, fuente text, evidencia text, registrado_por text, registrado_en timestamptz, usada boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('CON', 'ADM');
  if p_limite is null or p_limite not between 1 and 400 then
    raise exception 'El historial muestra de 1 a 400 días.' using errcode = 'P0001';
  end if;
  return query
  select t.fecha, t.valor, t.fuente, t.evidencia, (select u.email::text from auth.users u where u.id = t.creado_por), t.created_at,
         app.tc_usada(t.org_id, t.fecha)
  from app.tipo_cambio t where t.org_id = v_org order by t.fecha desc limit p_limite;
end $$;

-- ---------------------------------------------------------------- guardas de la operación: bancos y tasa
-- 1) Una cuenta de banco solo se mueve con traspasos con una caja de ingresos u otro banco (los cobros siguen siendo en efectivo, CEO 10-dic).
-- 2) Una operación con tasa contable usa la registrada ese día, si hay una. Las anulaciones conservan la del original (nada se recalcula).
-- Los traspasos con la caja de ahorro los rechaza registrar_traspaso: el motor los admite (pruebas de CTB-02b) y no se cambia.
create function app.operacion_tesoreria() returns trigger
language plpgsql security definer set search_path = ''
as $$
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
    if v_ct = 'ahorro' or v_dt = 'ahorro' then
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
end $$;
revoke execute on function app.operacion_tesoreria() from public, anon, authenticated;
-- Después de operacion_validar (orden alfabético de los BEFORE INSERT): las cajas ya están bloqueadas.
create trigger operacion_validar_tesoreria before insert on app.operacion for each row execute function app.operacion_tesoreria();

-- ---------------------------------------------------------------- cuentas de banco
-- La cuenta de una caja o de un banco: en el plan que rige hoy, de la clase activo, imputable, activa, en su moneda y sin auxiliar.
create function app.cuenta_sirve_de_caja(p_org uuid, p_codigo text, p_moneda text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = app.plan_vigente(p_org, app.hoy(p_org)) and c.codigo = p_codigo
                 and c.clase = 'activo' and c.imputable and c.activa and c.moneda = p_moneda and not c.requiere_auxiliar);
$$;
revoke execute on function app.cuenta_sirve_de_caja(uuid, text, text) from public, anon, authenticated;

-- Crea la cuenta o, si el código ya existe, cambia su nombre, banco, número y cuenta contable. Misma disciplina que guardar_caja.
create function public.guardar_cuenta_bancaria(p_codigo text, p_nombre text, p_banco text, p_numero text, p_moneda text, p_cuenta_codigo text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.caja;
  v_id uuid;
  v_mal constant text := '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
begin
  perform app.exigir_rol('ADM', 'CON');
  p_nombre := btrim(p_nombre);
  p_banco := btrim(p_banco);
  p_numero := btrim(p_numero);
  if p_codigo is null or p_codigo !~ '^[A-Za-z0-9_-]{1,20}$' or coalesce(p_nombre, '') = '' or coalesce(p_banco, '') = '' or coalesce(p_numero, '') = ''
     or p_moneda is null or p_moneda not in ('BOB', 'USD')
     or p_cuenta_codigo is null or p_cuenta_codigo !~ '^[0-9]+$' or length(p_cuenta_codigo) not in (1, 2, 3, 5, 7) then
    raise exception 'Cuenta de banco inválida: código, nombre, banco, número de cuenta, moneda y cuenta contable son obligatorios.' using errcode = 'P0001';
  end if;
  if length(p_nombre) > 80 or length(p_banco) > 80 or length(p_numero) > 40 or p_nombre ~ v_mal or p_banco ~ v_mal or p_numero ~ v_mal then
    raise exception 'Nombre y banco admiten hasta 80 caracteres y el número de cuenta hasta 40, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  select * into v_c from app.caja c where c.org_id = v_org and c.codigo = p_codigo for update;
  if v_c.id is not null then
    if v_c.tipo <> 'banco' then
      raise exception 'El código % es de una caja de efectivo, no de una cuenta de banco.', p_codigo using errcode = 'P0001';
    end if;
    if v_c.moneda <> p_moneda then
      raise exception 'La moneda de una cuenta no cambia.' using errcode = 'P0001';
    end if;
    -- Con movimientos, cambiar el banco o el número renombraría el historial.
    if (v_c.banco <> p_banco or v_c.numero_cuenta <> p_numero)
       and (exists (select 1 from app.operacion o where o.org_id = v_org and (o.caja_id = v_c.id or o.caja_destino_id = v_c.id))
            or app.cuenta_con_lineas(v_org, v_c.cuenta_codigo)) then
      raise exception 'La cuenta % ya tiene movimientos: el banco y el número de cuenta no se cambian. Si es otra cuenta, créala con otro código.', p_codigo
        using errcode = 'P0001';
    end if;
    if v_c.cuenta_codigo <> p_cuenta_codigo then
      if app.cuenta_con_lineas(v_org, v_c.cuenta_codigo) then
        raise exception 'La cuenta % de este banco ya tiene líneas en el libro: no se cambia.', v_c.cuenta_codigo using errcode = 'P0001';
      end if;
      if app.cuenta_con_lineas(v_org, p_cuenta_codigo) then
        raise exception 'La cuenta % ya tiene líneas en el libro: no se asigna a un banco.', p_cuenta_codigo using errcode = 'P0001';
      end if;
    end if;
  elsif app.cuenta_con_lineas(v_org, p_cuenta_codigo) then
    raise exception 'La cuenta % ya tiene líneas en el libro: no se asigna a un banco.', p_cuenta_codigo using errcode = 'P0001';
  end if;
  if (v_c.id is null or v_c.cuenta_codigo <> p_cuenta_codigo) and not app.cuenta_sirve_de_caja(v_org, p_cuenta_codigo, p_moneda) then
    raise exception 'La cuenta % del plan vigente debe ser imputable, activa y en %, de la clase activo y sin auxiliar (sin persona).', p_cuenta_codigo, p_moneda
      using errcode = 'P0001';
  end if;
  if v_c.id is not null then
    update app.caja set nombre = p_nombre, banco = p_banco, numero_cuenta = p_numero, cuenta_codigo = p_cuenta_codigo where id = v_c.id;
    return v_c.id;
  end if;
  insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta)
  values (v_org, p_codigo, p_nombre, 'banco', p_moneda, p_cuenta_codigo, p_banco, p_numero) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'Ya existe una caja con ese código o sobre esa cuenta contable.' using errcode = 'P0001';
end $$;

-- ---------------------------------------------------------------- traspasos (BAN-01)
-- p_datos: {origen, destino, importe, recibido?, referencia?, glosa}. origen y destino son códigos de caja. `recibido` solo cuando cambia la moneda
-- (lo que entra a la caja destino); la tasa real sale de importe y recibido, y la contable, de la tabla. Fecha = hoy.
-- Devuelve {requiere_confirmar: false, operacion_id, serie, numero, total, importe_destino, tc, tc_real, anulado}, o, sin registrar nada,
-- {requiere_confirmar: true, tc, tc_real, desvio} si la tasa real se aleja más de 5 % de la contable y no se confirmó.
create function public.registrar_traspaso(p_clave text, p_datos jsonb, p_confirmar boolean default false) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_perm text[] := array['origen', 'destino', 'importe', 'recibido', 'referencia', 'glosa'];
  v_k text;
  v_mal constant text := '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_mal_glosa constant text := '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]';
  v_key text;
  v_importe numeric;
  v_recibido numeric;
  v_ref text;
  v_glosa text;
  v_hoy date;
  v_o app.caja;
  v_d app.caja;
  v_conc app.concepto;
  v_n int;
  v_tc numeric;
  v_tc_real numeric;
  v_desvio numeric;
  v_prev app.operacion;
  v_det app.operacion_detalle;
  v_id uuid;
  v_r app.operacion;
begin
  perform app.exigir_rol('CON', 'ADM');
  v_rol := app.rol_actual();
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if p_confirmar is null then
    raise exception 'No se pudo leer la confirmación. Recarga la página y vuelve a intentar.' using errcode = 'P0001';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'Los datos del traspaso deben ser un objeto.' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'El formulario envió un dato que no se reconoce (%). Recarga la página y vuelve a intentar.', v_k using errcode = 'P0001';
  end loop;
  if jsonb_typeof(p_datos -> 'origen') is distinct from 'string' or jsonb_typeof(p_datos -> 'destino') is distinct from 'string' then
    raise exception 'Elige la caja de origen y la de destino.' using errcode = 'P0001';
  end if;
  if p_datos ->> 'origen' = p_datos ->> 'destino' then
    raise exception 'El origen y el destino son la misma caja.' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'El importe debe ser mayor que cero.' using errcode = 'P0001';
  end if;
  v_recibido := app.num_json(p_datos -> 'recibido', 'recibido', 2);
  if v_recibido is not null and v_recibido <= 0 then
    raise exception 'El importe recibido debe ser mayor que cero.' using errcode = 'P0001';
  end if;
  foreach v_k in array array['referencia', 'glosa'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) not in ('string', 'null') then
      raise exception '% debe ser texto.', v_k using errcode = 'P0001';
    end if;
  end loop;
  v_glosa := nullif(btrim(p_datos ->> 'glosa'), '');
  if v_glosa is null then
    raise exception 'Escribe la glosa: para qué es este traspaso.' using errcode = 'P0001';
  end if;
  if length(v_glosa) > 500 or v_glosa ~ v_mal_glosa then
    raise exception 'La glosa admite hasta 500 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;
  v_ref := nullif(btrim(p_datos ->> 'referencia'), '');
  if v_ref is not null and (length(v_ref) > 200 or v_ref ~ v_mal) then
    raise exception 'La referencia admite hasta 200 caracteres, sin caracteres de control ni invisibles.' using errcode = 'P0001';
  end if;

  -- 0) Clave (el mismo candado que registrar_operacion): una repetición espera al primer envío y ve su traspaso.
  v_key := 'traspaso:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'origen';
  if not found then
    raise exception 'Caja % no encontrada.', p_datos ->> 'origen' using errcode = 'P0002';
  end if;
  select * into v_d from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'destino';
  if not found then
    raise exception 'Caja % no encontrada.', p_datos ->> 'destino' using errcode = 'P0002';
  end if;
  select * into v_prev from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    select * into v_det from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = v_prev.id;
    if not found or v_prev.creado_por is distinct from auth.uid() or v_prev.caja_id <> v_o.id or v_prev.caja_destino_id is distinct from v_d.id
       or v_prev.total <> v_importe or v_prev.importe_destino <> coalesce(v_recibido, v_importe)
       or v_det.glosa <> v_glosa or v_det.respaldo is distinct from v_ref then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return jsonb_build_object('requiere_confirmar', false, 'operacion_id', v_prev.id, 'serie', v_prev.serie, 'numero', v_prev.numero,
      'total', v_prev.total, 'importe_destino', v_prev.importe_destino, 'tc', v_prev.tc, 'tc_real', v_prev.tc_real,
      'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_prev.id));
  end if;

  -- 1) plan (compartido) 2) periodo 3) cajas (las bloquea registrar_operacion, por id)
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  if v_o.tipo = 'ahorro' or v_d.tipo = 'ahorro' then
    raise exception 'La caja de ahorro no se traspasa: es dinero de los socios en custodia y se guarda separado.' using errcode = 'P0001';
  end if;
  if (v_o.tipo = 'banco' or v_d.tipo = 'banco') and v_ref is null then
    raise exception 'Escribe la referencia del banco (número de boleta, de transferencia o de cheque).' using errcode = 'P0001';
  end if;
  -- Un solo concepto de traspaso activo: el que da la serie y la regla contable.
  select count(*) into v_n from app.concepto k where k.org_id = v_org and k.naturaleza = 'traspaso' and k.activo;
  if v_n = 0 then
    raise exception 'Los traspasos todavía no están configurados. Pide a Contabilidad que los configure en Configuración, Traspasos y ahorro en dólares.' using errcode = 'P0001';
  elsif v_n > 1 then
    raise exception 'Hay más de un concepto de traspaso activo: en Configuración, Conceptos, deja activo solo uno.' using errcode = 'P0001';
  end if;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.naturaleza = 'traspaso' and k.activo;
  if not (v_rol = any (v_conc.roles_habilitados)) then
    raise exception 'Tu rol no está habilitado para el concepto %.', v_conc.codigo using errcode = '42501';
  end if;

  if v_o.moneda <> v_d.moneda then
    if v_recibido is null then
      raise exception 'Escribe cuánto se recibe: las cajas son de distinta moneda.' using errcode = 'P0001';
    end if;
  elsif v_recibido is not null and v_recibido <> v_importe then
    raise exception 'Entre cajas de la misma moneda se recibe lo mismo que sale.' using errcode = 'P0001';
  end if;
  v_recibido := coalesce(v_recibido, v_importe);
  -- La tasa contable, de la tabla, siempre que haya dólares de por medio (el motor la exige en toda operación en USD).
  if v_o.moneda = 'USD' or v_d.moneda = 'USD' then
    v_tc := app.tc_del_dia(v_org, v_hoy);
  end if;
  if v_o.moneda <> v_d.moneda then
    v_tc_real := round((case when v_o.moneda = 'BOB' then v_importe / v_recibido else v_recibido / v_importe end), 6);
    if v_tc_real < 0.000001 then
      raise exception 'Con esos importes la tasa real sería cero Bs por dólar: revisa los importes.' using errcode = 'P0001';
    end if;
    if v_tc_real > 1000 then
      raise exception 'Con esos importes la tasa real sería % Bs por dólar: revisa los importes.', v_tc_real using errcode = 'P0001';
    end if;
    v_desvio := round(abs(v_tc_real - v_tc) / v_tc, 4);
    if v_desvio > 0.05 and not p_confirmar then
      return jsonb_build_object('requiere_confirmar', true, 'tc', v_tc, 'tc_real', v_tc_real, 'desvio', v_desvio);
    end if;
  end if;

  v_id := app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object(
    'idempotency_key', v_key, 'sentido', 'salida', 'caja', v_o.codigo, 'caja_destino', v_d.codigo, 'importe_destino', v_recibido,
    'tc', v_tc, 'tc_real', v_tc_real,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', v_conc.codigo, 'cantidad', 1, 'importe', v_importe)))));
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, null, v_glosa, v_ref);
  select * into v_r from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('requiere_confirmar', false, 'operacion_id', v_r.id, 'serie', v_r.serie, 'numero', v_r.numero, 'total', v_r.total,
    'importe_destino', v_r.importe_destino, 'tc', v_r.tc, 'tc_real', v_r.tc_real, 'anulado', false);
end $$;

-- Para la pantalla que perdió la respuesta de un envío: ¿quedó registrado el traspaso con esta clave? Solo claves del propio usuario.
create function public.traspaso_por_clave(p_clave text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_key text;
begin
  perform app.exigir_rol('CON', 'ADM');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  v_key := 'traspaso:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key and o.caja_destino_id is not null and o.creado_por = auth.uid();
  if not found then
    return null;
  end if;
  return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'fecha', v_o.fecha,
    'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_o.id));
end $$;

-- Una fila por traspaso (no por anulación). Vista invoker: la RLS de operacion y del detalle aplican al lector. Solo ADM y CON.
create view public.v_traspasos with (security_invoker = true) as
  select o.id as operacion_id, o.fecha as dia, o.serie, o.numero, ko.codigo as origen, ko.nombre as origen_nombre, ko.moneda as moneda_origen,
         kd.codigo as destino, kd.nombre as destino_nombre, kd.moneda as moneda_destino, o.total, o.importe_destino, o.tc, o.tc_real,
         d.respaldo as referencia, d.glosa,
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado, o.created_at
  from app.operacion o
  join app.caja ko on ko.org_id = o.org_id and ko.id = o.caja_id
  join app.caja kd on kd.org_id = o.org_id and kd.id = o.caja_destino_id
  left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  where o.revierte_a is null and (select app.rol_actual()) in ('ADM', 'CON');

-- ---------------------------------------------------------------- ahorro sin hoja (AHO-01)
-- p_datos: {persona_id, vehiculo_id?, importe, moneda}. Entra a la caja de ahorro de esa moneda con el concepto de uso «ahorro»; aumenta la
-- caja y el pasivo del afiliado. Nunca es ingreso. Fecha = hoy. Importe de 0,10 a 999.999,99 (el recibo lo escribe en letras).
-- Devuelve {operacion_id, serie, numero, total, moneda, anulado}.
create function public.registrar_ahorro(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_perm text[] := array['persona_id', 'vehiculo_id', 'importe', 'moneda'];
  v_k text;
  v_key text;
  v_importe numeric;
  v_moneda text;
  v_pers uuid;
  v_veh uuid;
  v_hoy date;
  v_caja app.caja;
  v_conc app.concepto;
  v_tc numeric;
  v_g int;
  v_s int;
  v_prev app.operacion;
  v_id uuid;
  v_r app.operacion;
  v_linea jsonb;
begin
  perform app.exigir_rol('CON', 'ADM');
  v_rol := app.rol_actual();
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'Los datos del ahorro deben ser un objeto.' using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (v_perm) order by k loop
    raise exception 'El formulario envió un dato que no se reconoce (%). Recarga la página y vuelve a intentar.', v_k using errcode = 'P0001';
  end loop;
  foreach v_k in array array['persona_id', 'vehiculo_id'] loop
    if p_datos ? v_k and jsonb_typeof(p_datos -> v_k) <> 'null'
       and (jsonb_typeof(p_datos -> v_k) <> 'string' or not pg_input_is_valid(p_datos ->> v_k, 'uuid')) then
      raise exception '% inválido.', v_k using errcode = 'P0001';
    end if;
  end loop;
  v_pers := (p_datos ->> 'persona_id')::uuid;
  v_veh := (p_datos ->> 'vehiculo_id')::uuid;
  if v_pers is null then
    raise exception 'Elige al socio que ahorra.' using errcode = 'P0001';
  end if;
  v_moneda := p_datos ->> 'moneda';
  if jsonb_typeof(p_datos -> 'moneda') is distinct from 'string' or v_moneda not in ('BOB', 'USD') then
    raise exception 'Elige la moneda del ahorro: bolivianos o dólares.' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'El importe debe ser mayor que cero.' using errcode = 'P0001';
  end if;
  if v_importe < 0.10 or v_importe > 999999.99 then
    raise exception 'El importe del ahorro va de 0,10 a 999.999,99: el recibo lo escribe en letras.' using errcode = 'P0001';
  end if;

  -- 0) Clave (el mismo candado que registrar_operacion).
  v_key := 'ahorro:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_prev from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key;
  if found then
    if v_prev.creado_por is distinct from auth.uid() or v_prev.persona_id is distinct from v_pers or v_prev.vehiculo_id is distinct from v_veh
       or v_prev.total <> v_importe or v_prev.moneda <> v_moneda or v_prev.caja_destino_id is not null then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return jsonb_build_object('operacion_id', v_prev.id, 'serie', v_prev.serie, 'numero', v_prev.numero, 'total', v_prev.total, 'moneda', v_prev.moneda,
      'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_prev.id));
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja (la bloquea registrar_operacion)
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_caja from app.caja k where k.org_id = v_org and k.tipo = 'ahorro' and k.moneda = v_moneda;
  if not found then
    raise exception 'Falta configurar la caja de ahorro en %.', case v_moneda when 'BOB' then 'bolivianos' else 'dólares' end using errcode = 'P0001';
  end if;
  select count(*) into v_g from app.concepto k where k.org_id = v_org and k.uso = 'ahorro';
  select * into v_conc from app.concepto k where k.org_id = v_org and k.uso = 'ahorro';
  if v_g = 0 then
    raise exception 'Falta configurar el concepto de ahorro (uso «ahorro»).' using errcode = 'P0001';
  end if;
  if not v_conc.activo then
    raise exception 'El concepto de ahorro % está inactivo.', v_conc.codigo using errcode = 'P0001';
  end if;
  if not (v_rol = any (v_conc.roles_habilitados)) then
    raise exception 'Tu rol no está habilitado para el concepto %.', v_conc.codigo using errcode = '42501';
  end if;
  -- El socio: afiliado vigente o titular vigente de un vehículo (el ahorro de la hoja ya va a su titular).
  if not exists (select 1 from app.persona p where p.org_id = v_org and p.id = v_pers) then
    raise exception 'Socio no encontrado.' using errcode = 'P0002';
  end if;
  if not exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = v_pers and a.vigente_desde <= v_hoy
                   and (a.vigente_hasta is null or a.vigente_hasta >= v_hoy))
     and not exists (select 1 from app.titularidad t where t.org_id = v_org and t.persona_id = v_pers and t.vigente_desde <= v_hoy
                       and (t.vigente_hasta is null or t.vigente_hasta >= v_hoy)) then
    raise exception 'Esa persona no es socia: no tiene afiliación ni vehículo vigente.' using errcode = 'P0001';
  end if;
  if v_veh is not null and not exists (select 1 from app.titularidad t where t.org_id = v_org and t.vehiculo_id = v_veh and t.persona_id = v_pers
                                         and t.vigente_desde <= v_hoy and (t.vigente_hasta is null or t.vigente_hasta >= v_hoy)) then
    raise exception 'Ese vehículo no es de ese socio.' using errcode = 'P0001';
  end if;
  if v_moneda = 'USD' then
    v_tc := app.tc_del_dia(v_org, v_hoy);
  end if;
  -- Como el ahorro de la hoja: el recibo lleva la semana y la gestión de hoy, guardadas; sin semana (entre dos gestiones) quedan nulas.
  select so.gestion, so.semana into v_g, v_s from app.semana_operativa(v_org, v_hoy) so;
  v_linea := jsonb_build_object('concepto', v_conc.codigo, 'cantidad', 1, 'importe', v_importe, 'semana', v_s, 'gestion', v_g);
  v_id := app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object(
    'idempotency_key', v_key, 'sentido', 'entrada', 'caja', v_caja.codigo, 'persona_id', v_pers, 'vehiculo_id', v_veh, 'tc', v_tc,
    'lineas', jsonb_build_array(jsonb_strip_nulls(v_linea)))));
  select * into v_r from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_r.id, 'serie', v_r.serie, 'numero', v_r.numero, 'total', v_r.total, 'moneda', v_r.moneda, 'anulado', false);
end $$;

create function public.ahorro_por_clave(p_clave text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_key text;
begin
  perform app.exigir_rol('CON', 'ADM');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  v_key := 'ahorro:' || p_clave;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || v_key, 0));
  select * into v_o from app.operacion o where o.org_id = v_org and o.idempotency_key = v_key and o.creado_por = auth.uid();
  if not found then
    return null;
  end if;
  return jsonb_build_object('operacion_id', v_o.id, 'serie', v_o.serie, 'numero', v_o.numero, 'total', v_o.total, 'moneda', v_o.moneda, 'fecha', v_o.fecha,
    'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_o.id));
end $$;

-- Los ahorros sin hoja (los que da registrar_ahorro: sin grupo). Los que se pagan junto con una hoja se anulan con su cobro. Solo ADM y CON.
create view public.v_ahorros with (security_invoker = true) as
  select o.id as operacion_id, o.fecha as dia, o.serie, o.numero, o.persona_id, p.nombre as persona, p.codigo as persona_codigo,
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
            and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1) as placa,
         k.codigo as caja, o.moneda, o.total,
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado, o.created_at
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  where o.sentido = 'entrada' and o.revierte_a is null and o.caja_destino_id is null and o.grupo_id is null
    and (select app.rol_actual()) in ('ADM', 'CON');

-- Lo ahorrado por una persona, por moneda (nunca se suman monedas): lo que entró a las cajas de ahorro con su nombre, menos sus anulaciones.
create function public.ahorro_de_persona(p_persona uuid)
returns table (moneda text, saldo numeric)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('CON', 'ADM');
  if not exists (select 1 from app.persona p where p.org_id = v_org and p.id = p_persona) then
    raise exception 'Socio no encontrado.' using errcode = 'P0002';
  end if;
  return query
  select k.moneda, coalesce(sum(m.delta), 0)::numeric(18, 2)
  from app.caja k
  join app.caja_movimiento m on m.org_id = k.org_id and m.caja_id = k.id
  join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id and o.persona_id = p_persona
  where k.org_id = v_org and k.tipo = 'ahorro'
  group by k.moneda order by k.moneda;
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function
  public.guardar_tipo_cambio(date, numeric, text, text, text, boolean), public.tipo_cambio_del_dia(date), public.tipos_cambio(int),
  public.guardar_cuenta_bancaria(text, text, text, text, text, text),
  public.registrar_traspaso(text, jsonb, boolean), public.traspaso_por_clave(text),
  public.registrar_ahorro(text, jsonb), public.ahorro_por_clave(text), public.ahorro_de_persona(uuid)
from public, anon;
grant execute on function
  public.guardar_tipo_cambio(date, numeric, text, text, text, boolean), public.tipo_cambio_del_dia(date), public.tipos_cambio(int),
  public.guardar_cuenta_bancaria(text, text, text, text, text, text),
  public.registrar_traspaso(text, jsonb, boolean), public.traspaso_por_clave(text),
  public.registrar_ahorro(text, jsonb), public.ahorro_por_clave(text), public.ahorro_de_persona(uuid)
to authenticated;
revoke all on public.v_traspasos, public.v_ahorros from public, anon, authenticated;
grant select on public.v_traspasos, public.v_ahorros to authenticated;

-- ---------------------------------------------------------------- guardar_caja: la misma regla de cuenta que un banco
-- Última versión: 20261214100000_operaciones_catalogos.sql. Cambia solo la comprobación de la cuenta: si hay un plan vigente, la cuenta tiene
-- que existir en él, ser de activo y no pedir auxiliar.
create or replace function public.guardar_caja(p_codigo text, p_nombre text, p_tipo text, p_moneda text, p_cuenta_codigo text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.caja;
  v_id uuid;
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
  -- Sin ningún plan vigente todavía no hay contra qué comprobar: los movimientos quedan pendientes (CTB-02b) y el plan se revisa al activarlo.
  if exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= app.hoy(v_org))
     and not app.cuenta_sirve_de_caja(v_org, p_cuenta_codigo, p_moneda) then
    raise exception 'la cuenta % del plan vigente debe ser imputable, activa y en %, de la clase activo y sin auxiliar (sin persona)', p_cuenta_codigo, p_moneda
      using errcode = 'P0001';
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

-- ---------------------------------------------------------------- obligaciones: la tasa del día (FX-01)
-- La tasa contable ya no la pone la orden: es la registrada ese día. `tc` es opcional y, si viene, tiene que ser esa.
create or replace function app.obl_tasa(p_org uuid, p_fecha date, p_dado numeric) returns numeric
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_valor numeric := app.tc_del_dia(p_org, p_fecha);
begin
  if p_dado <> v_valor then
    raise exception 'El tipo de cambio registrado del % es % y la orden trae %: la tasa contable es la registrada ese día.',
      to_char(p_fecha, 'DD/MM/YYYY'), trim_scale(v_valor), trim_scale(p_dado) using errcode = 'P0001';
  end if;
  return v_valor;
end $$;

-- Las tres siguientes son las de 20261231200100_obligaciones_rpc.sql; solo cambian dónde y cuándo piden la tasa (solo con dólares).
create or replace function public.crear_obligacion_efectivo(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_tipo text;
  v_pers uuid;
  v_veh uuid;
  v_cuenta text;
  v_caja app.caja;
  v_importe numeric;
  v_hoy date;
  v_tc numeric;
  v_tasa numeric;
  v_desc text;
  v_resp text;
  v_cuotas jsonb;
  v_huella text;
  v_res jsonb;
  v_key text;
  v_conc app.concepto;
  v_sentido text;
  v_op jsonb;
  v_opid uuid;
  v_serie text;
  v_id uuid;
  v_mov uuid;
  v_asi uuid;
  v_msg text;
begin
  perform app.exigir_rol('CON');
  perform app.obl_claves(p_datos, array['tipo', 'persona_id', 'vehiculo_id', 'cuenta', 'caja', 'importe', 'tc', 'tasa_pactada', 'descripcion',
                                        'respaldo', 'vencimiento', 'cuotas'], 'la deuda');
  v_tipo := p_datos ->> 'tipo';
  if jsonb_typeof(p_datos -> 'tipo') is distinct from 'string' or v_tipo not in ('cobrar', 'pagar') then
    raise exception 'tipo debe ser cobrar o pagar' using errcode = 'P0001';
  end if;
  v_pers := app.obl_uuid(p_datos -> 'persona_id', 'persona_id', true);
  v_veh := app.obl_uuid(p_datos -> 'vehiculo_id', 'vehiculo_id', false);
  v_cuenta := app.obl_texto(p_datos -> 'cuenta', 'la cuenta', 20, true);
  if jsonb_typeof(p_datos -> 'caja') is distinct from 'string' then
    raise exception 'la caja es obligatoria (código)' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe < 0.10 then
    raise exception 'el importe mínimo es 0,10: el comprobante no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  v_tc := app.num_json(p_datos -> 'tc', 'tc', 6);
  v_tasa := app.num_json(p_datos -> 'tasa_pactada', 'tasa_pactada', 6);
  v_desc := app.obl_texto(p_datos -> 'descripcion', 'la descripción', 500, true);
  v_resp := app.obl_texto(p_datos -> 'respaldo', 'el respaldo', 200, false);
  v_cuotas := app.obl_cuotas(p_datos -> 'cuotas', p_datos -> 'vencimiento', v_importe);

  v_huella := md5('crear_obligacion_efectivo:' || p_datos::text);
  v_res := app.obl_clave(v_org, 'deuda', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_key := 'deuda:' || p_clave;

  -- 1) plan (compartido) 2) periodo 3) caja
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if v_caja.tipo <> 'ingresos' then
    raise exception 'las deudas se mueven con una caja de ingresos' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_caja.id for update;
  if v_caja.moneda = 'BOB' and (v_tc is not null or v_tasa is not null) then
    raise exception 'tc y tasa_pactada solo van en una deuda en dólares' using errcode = 'P0001';
  end if;
  if v_caja.moneda = 'USD' then
    v_tc := app.obl_tasa(v_org, v_hoy, v_tc); -- el candado de la tasa va después del de la caja
  end if;

  -- 4) concepto con el uso que corresponde
  v_sentido := case v_tipo when 'cobrar' then 'salida' else 'entrada' end;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.uso = case v_sentido when 'salida' then 'deuda_salida' else 'deuda_entrada' end for share;
  if not found then
    raise exception 'falta el concepto con uso %: créalo y asígnale su regla en Configuración', case v_sentido when 'salida' then 'deuda_salida' else 'deuda_entrada' end
      using errcode = 'P0001';
  end if;
  if not v_conc.activo then
    raise exception 'el concepto % está inactivo', v_conc.codigo using errcode = 'P0001';
  end if;
  if not (app.rol_actual() = any (v_conc.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para el concepto %', v_conc.codigo using errcode = '42501';
  end if;

  -- 5) operación sin contabilizar (toma persona, fondos y la serie del recibo); 6) la deuda (serie CXC/CXP); 7) movimiento; 8) asiento
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', v_sentido, 'caja', v_caja.codigo, 'fecha', v_hoy, 'persona_id', v_pers,
                             'lineas', jsonb_build_array(jsonb_build_object('concepto', v_conc.codigo, 'cantidad', 1, 'importe', v_importe)));
  if v_veh is not null then
    v_op := v_op || jsonb_build_object('vehiculo_id', v_veh);
  end if;
  if v_caja.moneda = 'USD' then
    v_op := v_op || jsonb_build_object('tc', v_tc);
  end if;
  v_opid := app.registrar_operacion(v_op, false);

  v_serie := app.obl_serie(v_org, v_tipo);
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, vehiculo_id, cuenta_codigo, moneda, importe, tasa_pactada, fecha, descripcion, respaldo)
  values (v_org, v_tipo, v_serie, app.siguiente_numero(v_serie), v_pers, v_veh, v_cuenta, v_caja.moneda, v_importe, v_tasa, v_hoy, v_desc, v_resp)
  returning id into v_id;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, vencimiento, importe)
  select v_org, v_id, x.n, x.vencimiento, x.importe from jsonb_to_recordset(v_cuotas) as x (n int, vencimiento date, importe numeric) order by x.n;
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, operacion_id, importe, clave, huella)
  values (v_org, v_id, 'origen', v_opid, v_importe, v_key, v_huella) returning id into v_mov;

  v_asi := app.contabilizar_operacion(v_opid);
  if v_asi is null then
    select m.motivo into v_msg from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_opid;
    raise exception 'no se pudo contabilizar la deuda: %', coalesce(v_msg, 'sin motivo registrado') using errcode = 'P0001';
  end if;
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_opid, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_pers), v_desc, v_resp);
  return app.obl_respuesta(v_org, v_mov);
end $$;

create or replace function public.crear_obligacion_sin_efectivo(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_tipo text;
  v_pers uuid;
  v_veh uuid;
  v_cuenta text;
  v_contra jsonb;
  v_moneda text;
  v_importe numeric;
  v_fecha date;
  v_hoy date;
  v_tc numeric;
  v_tasa numeric;
  v_desc text;
  v_resp text;
  v_cuotas jsonb;
  v_huella text;
  v_res jsonb;
  v_key text;
  v_serie text;
  v_id uuid;
  v_cod text;
  v_bs numeric;
  v_linea jsonb;
  v_cl jsonb;
  v_asi uuid;
  v_mov uuid;
begin
  perform app.exigir_rol('CON');
  perform app.obl_claves(p_datos, array['tipo', 'persona_id', 'vehiculo_id', 'cuenta', 'contrapartida', 'moneda', 'importe', 'fecha', 'tc', 'tasa_pactada',
                                        'descripcion', 'respaldo', 'vencimiento', 'cuotas'], 'la deuda');
  v_tipo := p_datos ->> 'tipo';
  if jsonb_typeof(p_datos -> 'tipo') is distinct from 'string' or v_tipo not in ('cobrar', 'pagar') then
    raise exception 'tipo debe ser cobrar o pagar' using errcode = 'P0001';
  end if;
  v_pers := app.obl_uuid(p_datos -> 'persona_id', 'persona_id', true);
  v_veh := app.obl_uuid(p_datos -> 'vehiculo_id', 'vehiculo_id', false);
  v_cuenta := app.obl_texto(p_datos -> 'cuenta', 'la cuenta', 20, true);
  if jsonb_typeof(p_datos -> 'contrapartida') is distinct from 'object' then
    raise exception 'la contrapartida es obligatoria: {cuenta, fondo?}' using errcode = 'P0001';
  end if;
  perform app.obl_claves(p_datos -> 'contrapartida', array['cuenta', 'fondo'], 'la contrapartida');
  v_moneda := p_datos ->> 'moneda';
  if jsonb_typeof(p_datos -> 'moneda') is distinct from 'string' or v_moneda not in ('BOB', 'USD') then
    raise exception 'moneda debe ser BOB o USD' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'el importe debe ser mayor que cero' using errcode = 'P0001';
  end if;
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'fecha');
  v_tc := app.num_json(p_datos -> 'tc', 'tc', 6);
  v_tasa := app.num_json(p_datos -> 'tasa_pactada', 'tasa_pactada', 6);
  if v_moneda = 'BOB' and (v_tc is not null or v_tasa is not null) then
    raise exception 'tc y tasa_pactada solo van en una deuda en dólares' using errcode = 'P0001';
  end if;
  v_desc := app.obl_texto(p_datos -> 'descripcion', 'la descripción', 500, true);
  v_resp := app.obl_texto(p_datos -> 'respaldo', 'el respaldo', 200, false);
  v_cuotas := app.obl_cuotas(p_datos -> 'cuotas', p_datos -> 'vencimiento', v_importe);

  v_huella := md5('crear_obligacion_sin_efectivo:' || p_datos::text);
  v_res := app.obl_clave(v_org, 'deuda-sin', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_key := 'deuda-sin:' || p_clave;

  -- 1) plan (compartido) 2) periodo 3) persona, fondo 4) serie CXC/CXP 5) AS (dentro de crear_asiento)
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  v_fecha := coalesce(v_fecha, v_hoy);
  if v_fecha > v_hoy then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, v_fecha);
  if v_moneda = 'USD' then
    v_tc := app.obl_tasa(v_org, v_fecha, v_tc);
  end if;
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_pers for share;
  if not found then
    raise exception 'persona no encontrada' using errcode = 'P0002';
  end if;
  v_contra := app.obl_contrapartida(v_org, app.obl_texto(p_datos -> 'contrapartida' -> 'cuenta', 'la cuenta de contrapartida', 20, true),
                                    app.obl_texto(p_datos -> 'contrapartida' -> 'fondo', 'el fondo', 50, false), v_fecha);

  v_serie := app.obl_serie(v_org, v_tipo);
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, vehiculo_id, cuenta_codigo, moneda, importe, tasa_pactada, fecha, descripcion, respaldo)
  values (v_org, v_tipo, v_serie, app.siguiente_numero(v_serie), v_pers, v_veh, v_cuenta, v_moneda, v_importe, v_tasa, v_fecha, v_desc, v_resp)
  returning id, codigo into v_id, v_cod;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, vencimiento, importe)
  select v_org, v_id, x.n, x.vencimiento, x.importe from jsonb_to_recordset(v_cuotas) as x (n int, vencimiento date, importe numeric) order by x.n;

  v_bs := case v_moneda when 'USD' then round(v_importe * v_tc, 2) else v_importe end;
  v_linea := jsonb_build_object('cuenta', v_cuenta, 'persona_id', v_pers, 'obligacion_id', v_id, 'glosa', v_cod)
             || case when v_tipo = 'cobrar' then jsonb_build_object('debe', v_bs) else jsonb_build_object('haber', v_bs) end
             || case when v_moneda = 'USD' then jsonb_build_object('importe_me', v_importe, 'tc', v_tc) else '{}'::jsonb end;
  v_cl := v_contra || case when v_tipo = 'cobrar' then jsonb_build_object('haber', v_bs) else jsonb_build_object('debe', v_bs) end
          || jsonb_build_object('glosa', v_cod);
  v_asi := app.crear_asiento(v_fecha, 'ajuste', left(v_cod || ' ' || v_desc, 500), jsonb_build_array(v_linea, v_cl));
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  values (v_org, v_id, 'origen', v_asi, v_importe, v_key, v_huella) returning id into v_mov;
  return app.obl_respuesta(v_org, v_mov);
end $$;

create or replace function public.cobrar_pagar_obligacion(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_idd uuid;
  v_d app.obligacion;
  v_caja app.caja;
  v_importe numeric;
  v_tc numeric;
  v_tcr numeric;
  v_nom text;
  v_glosa text;
  v_huella text;
  v_res jsonb;
  v_key text;
  v_hoy date;
  v_s record;
  v_aplic numeric;
  v_sentido text;
  v_conc app.concepto;
  v_op jsonb;
  v_opid uuid;
  v_mov uuid;
  v_asi uuid;
  v_msg text;
begin
  perform app.exigir_rol('CON');
  perform app.obl_claves(p_datos, array['obligacion_id', 'caja', 'importe', 'tc', 'tc_real', 'a_nombre_de', 'glosa'], 'el movimiento');
  v_idd := app.obl_uuid(p_datos -> 'obligacion_id', 'obligacion_id', true);
  if jsonb_typeof(p_datos -> 'caja') is distinct from 'string' then
    raise exception 'la caja es obligatoria (código)' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe < 0.10 then
    raise exception 'el importe mínimo es 0,10: el comprobante no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  v_tc := app.num_json(p_datos -> 'tc', 'tc', 6);
  v_tcr := app.num_json(p_datos -> 'tc_real', 'tc_real', 6);
  v_nom := app.obl_texto(p_datos -> 'a_nombre_de', 'a_nombre_de', 200, false);
  v_glosa := app.obl_texto(p_datos -> 'glosa', 'la glosa', 500, false);

  v_huella := md5('cobrar_pagar_obligacion:' || p_datos::text);
  v_res := app.obl_clave(v_org, 'pago', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_key := 'pago:' || p_clave;

  -- 1) plan (compartido) 2) periodo 3) caja 4) deuda
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_idd;
  if not found then
    raise exception 'deuda no encontrada' using errcode = 'P0002';
  end if;
  select * into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if v_caja.tipo <> 'ingresos' then
    raise exception 'las deudas se mueven con una caja de ingresos' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_caja.id for update;
  perform 1 from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;
  select * into v_s from app.obligacion_saldo(v_org, v_idd);
  if exists (select 1 from app.obligacion_resumen(v_org, array[v_idd]) r where r.anulada) then
    raise exception 'la deuda % está anulada', v_d.codigo using errcode = 'P0001';
  end if;

  -- Monedas (punto 14) e importe aplicado a la deuda, en su moneda.
  if v_d.moneda = v_caja.moneda then
    if v_caja.moneda = 'BOB' and (v_tc is not null or v_tcr is not null) then
      raise exception 'tc y tc_real solo van en una operación en dólares' using errcode = 'P0001';
    end if;
    v_aplic := v_importe;
  elsif v_d.moneda = 'USD' and v_caja.moneda = 'BOB' and v_d.tipo = 'cobrar' then
    if v_tcr is null then
      raise exception 'cobrar una deuda en dólares con una caja en Bs exige la tasa usada (tc_real)' using errcode = 'P0001';
    end if;
    if v_tc is not null then
      raise exception 'con una caja en Bs no se indica tc: usa tc_real' using errcode = 'P0001';
    end if;
    v_aplic := round(v_importe / v_tcr, 2);
    if abs(v_importe - v_s.me * v_tcr) <= 0.005 * v_tcr + 0.01 then
      v_aplic := v_s.me;
    end if;
  else
    raise exception 'combinación de monedas no admitida: la deuda es en % y la caja en %; solo se admite el mismo tipo de moneda, o cobrar en Bs una deuda en dólares',
      v_d.moneda, v_caja.moneda using errcode = 'P0001';
  end if;
  if v_aplic <= 0 then
    raise exception 'el importe es demasiado pequeño para bajar la deuda' using errcode = 'P0001';
  end if;
  if v_aplic > (case v_d.moneda when 'USD' then v_s.me else v_s.bs end) then
    raise exception 'el importe supera el saldo de la deuda %: quedan % %', v_d.codigo, (case v_d.moneda when 'USD' then v_s.me else v_s.bs end), v_d.moneda
      using errcode = 'P0001';
  end if;

  -- La tasa del día, solo si la caja es en dólares (cobrar en Bs usa tc_real); su candado va después de los de caja y deuda.
  if v_caja.moneda = 'USD' then
    v_tc := app.obl_tasa(v_org, v_hoy, v_tc);
  end if;

  -- 5) concepto 6) operación sin contabilizar 7) movimiento 8) asiento
  v_sentido := case v_d.tipo when 'cobrar' then 'entrada' else 'salida' end;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.uso = case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end for share;
  if not found then
    raise exception 'falta el concepto con uso %: créalo y asígnale su regla en Configuración', case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end
      using errcode = 'P0001';
  end if;
  if not v_conc.activo then
    raise exception 'el concepto % está inactivo', v_conc.codigo using errcode = 'P0001';
  end if;
  if not (app.rol_actual() = any (v_conc.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para el concepto %', v_conc.codigo using errcode = '42501';
  end if;
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', v_sentido, 'caja', v_caja.codigo, 'persona_id', v_d.persona_id,
                             'lineas', jsonb_build_array(jsonb_build_object('concepto', v_conc.codigo, 'cantidad', 1, 'importe', v_importe)));
  if v_d.vehiculo_id is not null then
    v_op := v_op || jsonb_build_object('vehiculo_id', v_d.vehiculo_id);
  end if;
  if v_tc is not null then
    v_op := v_op || jsonb_build_object('tc', v_tc);
  end if;
  if v_tcr is not null then
    v_op := v_op || jsonb_build_object('tc_real', v_tcr);
  end if;
  v_opid := app.registrar_operacion(v_op, false);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, operacion_id, importe, clave, huella)
  values (v_org, v_idd, 'aplicacion', v_opid, v_aplic, v_key, v_huella) returning id into v_mov;
  v_asi := app.contabilizar_operacion(v_opid);
  if v_asi is null then
    select m.motivo into v_msg from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_opid;
    raise exception 'no se pudo contabilizar: %', coalesce(v_msg, 'sin motivo registrado') using errcode = 'P0001';
  end if;
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_opid, coalesce(v_nom, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_d.persona_id)), coalesce(v_glosa, (case v_d.tipo when 'cobrar' then 'Cobro de ' else 'Pago de ' end) || v_d.codigo), null);
  return app.obl_respuesta(v_org, v_mov);
end $$;

-- La de 20261231200000_obligaciones.sql, sin contar bancos como cajas y con las filas de traspasos y ahorro en dólares.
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
         count(*) filter (where c.tipo <> 'banco')
    into v_a, v_b, v_n from app.caja c where c.org_id = v_org;
  -- Cuenta ausente o no imputable en el plan vigente (v_c) y cuenta en otra moneda que la caja (v_m).
  select count(*) filter (where not exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.imputable and u.activa)),
         count(*) filter (where exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.moneda <> c.moneda))
    into v_c, v_m from app.caja c where c.org_id = v_org and c.tipo <> 'banco' and v_plan is not null;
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

  -- Traspasos y ahorro en dólares (BAN-01): no hacen falta para cobrar, así que solo aparecen si hay con qué usarlos y, sin configurar, avisan.
  if exists (select 1 from app.caja c where c.org_id = v_org and (c.tipo = 'banco' or (c.tipo = 'ingresos' and c.moneda = 'USD'))) then
    select * into kc from app.concepto z where z.org_id = v_org and z.naturaleza = 'traspaso' and z.activo order by z.codigo limit 1;
    v_listo := kc.id is not null
      and (select count(*) from app.concepto z where z.org_id = v_org and z.naturaleza = 'traspaso' and z.activo) = 1
      and exists (select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.importe = 'diferencia_cambio'
                  where r.org_id = v_org and r.concepto_id = kc.id and r.sentido = 'salida' and r.moneda is null and r.reemplazada_en is null
                    and r.vigente_desde <= v_hoy);
    clave := 'traspasos'; titulo := 'Traspasos entre cajas y bancos'; ruta := '/configuracion/traspasos'; ok := true; aviso := not v_listo;
    detalle := case when v_listo then 'Concepto ' || kc.codigo || '.'
                    else 'Aviso: hay cuentas de banco o cajas en dólares y los traspasos todavía no se pueden registrar: falta su cuenta de diferencia de cambio.' end;
    return next;
  end if;
  if exists (select 1 from app.caja c where c.org_id = v_org and c.tipo = 'ahorro' and c.moneda = 'USD') then
    v_listo := exists (
      select 1 from app.concepto k
      join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.sentido = 'entrada' and r.reemplazada_en is null
        and (r.moneda = 'USD' or r.moneda is null) and r.vigente_desde <= v_hoy
      join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.lado = 'haber'
      join app.cuenta u on u.org_id = k.org_id and u.plan_id = v_plan and u.codigo = l.cuenta_codigo and u.moneda = 'USD'
      where k.org_id = v_org and k.uso = 'ahorro' and k.activo);
    clave := 'ahorro_usd'; titulo := 'Ahorro en dólares'; ruta := '/configuracion/traspasos'; ok := true; aviso := not v_listo;
    detalle := case when v_listo then 'La cuenta del ahorro en dólares está configurada.'
                    else 'Aviso: hay una caja de ahorro en dólares y falta la cuenta donde se registra: esos ahorros quedarían sin asiento.' end;
    return next;
  end if;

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
