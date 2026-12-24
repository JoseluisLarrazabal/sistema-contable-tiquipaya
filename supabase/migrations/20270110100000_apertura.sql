-- CTB-03: saldos de apertura (docs/plan-apertura.md).
-- Caja, banco y ahorro entran como operaciones (el saldo de una caja sale de ellas); las cuentas comunes y las deudas, en un asiento de tipo
-- apertura por carga. Todo contra una cuenta puente. No redefine funciones de otras ramas: a las dos que cambia les reemplaza un texto puntual.

-- ============================================================ tablas
create table app.apertura (
  id uuid primary key,
  org_id uuid not null references app.org (id),
  fecha date not null check (isfinite(fecha)),
  puente_codigo text not null,
  filas int not null check (filas > 0),
  debe numeric(18, 2) not null,  -- suma en Bs de los saldos deudores cargados
  haber numeric(18, 2) not null, -- y de los acreedores
  claves text[] not null,        -- qué saldó cada fila: el mismo no se carga dos veces
  asiento_id uuid,               -- el de cuentas y deudas; null si la carga solo trae caja, banco o ahorro
  clave text not null check (btrim(clave) <> '' and length(clave) <= 80),
  huella text not null,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, clave),
  unique (org_id, id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id)
);

create table app.apertura_anulacion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  apertura_id uuid not null,
  fecha date not null check (isfinite(fecha)),
  motivo text not null check (btrim(motivo) <> ''),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  txid xid8 not null default pg_current_xact_id(), -- las reversiones solo entran en la transacción que anula la carga
  unique (org_id, apertura_id),
  unique (org_id, id),
  foreign key (org_id, apertura_id) references app.apertura (org_id, id)
);

alter table app.apertura enable row level security;
alter table app.apertura_anulacion enable row level security;
create policy apertura_select on app.apertura for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
create policy apertura_anulacion_select on app.apertura_anulacion for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
revoke all on app.apertura, app.apertura_anulacion from public, anon, authenticated;
grant select on app.apertura, app.apertura_anulacion to authenticated;

create trigger inmutable before update or delete on app.apertura for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.apertura for each statement execute function app.libro_inmutable();
create trigger inmutable before update or delete on app.apertura_anulacion for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.apertura_anulacion for each statement execute function app.libro_inmutable();
alter table app.apertura enable always trigger inmutable;
alter table app.apertura enable always trigger inmutable_truncar;
alter table app.apertura_anulacion enable always trigger inmutable;
alter table app.apertura_anulacion enable always trigger inmutable_truncar;

comment on table app.apertura is 'bitacora:{"modulo":"Contabilidad","nombre":"Saldos de apertura","registro":["fecha"]}';
comment on table app.apertura_anulacion is 'bitacora:{"modulo":"Contabilidad","nombre":"Anulación de saldos de apertura","registro":["motivo"]}';
select app.auditar_tabla('app.apertura');
select app.auditar_tabla('app.apertura_anulacion');

-- ============================================================ conceptos y serie reservados
-- Los dos conceptos de la serie AP: siempre inactivos (así no salen en ninguna lista ni los acepta otra función) e intocables.
alter table app.concepto add constraint concepto_apertura_reservado check ((serie = 'AP') = (upper(codigo) in ('AP-SALDO', 'AP-AHORRO')));
alter table app.concepto add constraint concepto_apertura_inactivo check (serie <> 'AP' or not activo);

create function app.concepto_apertura() returns trigger
language plpgsql set search_path = ''
as $$
begin
  raise exception 'El concepto % es de los saldos de apertura: lo maneja el sistema y no se cambia.', old.codigo using errcode = 'P0001';
end $$;
revoke execute on function app.concepto_apertura() from public, anon, authenticated;
create trigger concepto_apertura before update on app.concepto for each row when (old.serie = 'AP') execute function app.concepto_apertura();

alter table app.operacion drop constraint operacion_origen_check;
alter table app.operacion add constraint operacion_origen_check check (origen in ('arqueo_ajuste', 'cierre_pase', 'apertura'));

-- La serie AP solo nace de registrar_apertura, y un saldo de apertura solo se deshace anulando su carga entera.
create function app.operacion_apertura() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.revierte_a is null then
    if new.serie = 'AP' and new.origen is distinct from 'apertura' then
      raise exception 'la serie AP es de los saldos de apertura' using errcode = 'P0001';
    end if;
  elsif exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = 'apertura'
                  and not exists (select 1 from app.apertura_anulacion x
                                  where x.org_id = o.org_id and x.apertura_id = o.grupo_id and x.txid = pg_current_xact_id())) then
    raise exception 'Es un saldo de apertura: se anula la carga completa en Contabilidad, Saldos de apertura.' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.operacion_apertura() from public, anon, authenticated;
create trigger apertura_guardia before insert on app.operacion for each row execute function app.operacion_apertura();

create function app.asiento_apertura() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from app.apertura a where a.org_id = new.org_id and a.asiento_id = new.revierte_a
               and not exists (select 1 from app.apertura_anulacion x
                               where x.org_id = a.org_id and x.apertura_id = a.id and x.txid = pg_current_xact_id())) then
    raise exception 'Es un saldo de apertura: se anula la carga completa en Contabilidad, Saldos de apertura.' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.asiento_apertura() from public, anon, authenticated;
create trigger apertura_guardia before insert on app.asiento for each row when (new.revierte_a is not null) execute function app.asiento_apertura();

-- ============================================================ cambios puntuales en funciones vigentes
-- El CLI aplica todas las migraciones en una sesión: otra puede tener un parchar con esta firma, así que se reemplaza y se borra al final.
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de apertura («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
-- Los conceptos de apertura están inactivos, como el del ajuste de arqueo.
select pg_temp.parchar('app.operacion_hija_validar()',
  'and v_o.origen is distinct from ''arqueo_ajuste'' then',
  'and v_o.origen is distinct from ''arqueo_ajuste'' and v_o.origen is distinct from ''apertura'' then');
-- El saldo inicial es lo único que entra a un banco sin traspaso (y sale al anularlo).
select pg_temp.parchar('app.operacion_tesoreria()',
  'if new.caja_destino_id is null then',
  'if new.caja_destino_id is null and new.origen is distinct from ''apertura''
       and not exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = ''apertura'') then');

-- Los saldos de apertura no son ingresos: salen en su renglón y, como las deudas, no suman al total.
select pg_temp.parchar('app.filas_ingresos(uuid, date, date)',
  'select case when exists (select 1 from app.obligacion_movimiento m',
  'select case when o.serie = ''AP'' then ''apertura'' when exists (select 1 from app.obligacion_movimiento m');
select pg_temp.parchar('app.ingresos_json(uuid, date, date, boolean)',
  'else ''Otras entradas'' end', 'when ''apertura'' then ''Saldos de apertura (no suma al total)'' else ''Otras entradas'' end');
select pg_temp.parchar('app.ingresos_json(uuid, date, date, boolean)', 'when ''otras'' then 3 else 4 end', 'when ''otras'' then 3 when ''deudas'' then 4 else 5 end');
select pg_temp.parchar('app.ingresos_json(uuid, date, date, boolean)', 'sum(g.cantidad) from g where g.grupo <> ''deudas''', 'sum(g.cantidad) from g where g.grupo not in (''deudas'', ''apertura'')');
select pg_temp.parchar('app.ingresos_json(uuid, date, date, boolean)', 'sum(g.bs) from g where g.grupo <> ''deudas''', 'sum(g.bs) from g where g.grupo not in (''deudas'', ''apertura'')');
select pg_temp.parchar('app.ingresos_json(uuid, date, date, boolean)', 'sum(g.usd) from g where g.grupo <> ''deudas''', 'sum(g.usd) from g where g.grupo not in (''deudas'', ''apertura'')');
-- Una operación de la carga no se anula sola.
select pg_temp.parchar('public.recibos_anulables(uuid, uuid)', 'not x.anulado and not x.sin_asiento', 'o.serie <> ''AP'' and not x.anulado and not x.sin_asiento');
select pg_temp.parchar('public.recibos_anulables(uuid, uuid)', 'case when x.anulado then ''Ya está anulado.''',
  'case when x.anulado then ''Ya está anulado.''
              when o.serie = ''AP'' then ''Es un saldo de apertura: se anula la carga completa.''');
-- Ni se imprime como recibo de ingreso: antes de anotar nada en app.impresion.
select pg_temp.parchar('public.imprimir_recibos(uuid[])', 'raise exception ''recibo no encontrado'' using errcode = ''P0002'';',
  'raise exception ''recibo no encontrado'' using errcode = ''P0002'';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie = ''AP'') then
    raise exception ''Es un saldo de apertura: no tiene recibo.'' using errcode = ''P0001'';');

-- Un saldo de apertura que entra después de contar deja superado el conteo: ajustar su diferencia lo registraría dos veces.
select pg_temp.parchar('app.conteo_superado(uuid, uuid)', 'and r.revierte_a is not null and', 'and (r.revierte_a is not null or r.origen = ''apertura'') and');
select pg_temp.parchar('app.conteo_superado(uuid, uuid)', 'o.id = r.revierte_a', 'o.id = coalesce(r.revierte_a, r.id)');
select pg_temp.parchar('app.conteo_superado(uuid, uuid)', 'or (r.seq > c.visto and o.seq <= c.visto)',
  'or (r.seq > c.visto and o.seq <= c.visto)
     or (r.revierte_a is null and r.seq > c.visto and not exists (select 1 from app.operacion x where x.org_id = r.org_id and x.revierte_a = r.id))');
select pg_temp.parchar('app.conteo_superado(uuid, uuid)', 'select case when v.fuera_del_dia',
  'select case when r.revierte_a is null then format(''Después de este conteo entró un saldo de apertura (%s): cuenta de nuevo la caja.'', app.recibo_texto(o.serie, o.numero))
      when v.fuera_del_dia');

-- ============================================================ validación (la misma para revisar y para registrar)
-- Importe del archivo: texto con punto decimal. Vacío o cero = no hay importe en esa columna.
create function app.apertura_monto(p text, p_columna text) returns numeric
language plpgsql immutable set search_path = ''
as $$
declare
  v text := btrim(coalesce(p, ''));
begin
  if v = '' then
    return null;
  end if;
  if v !~ '^[0-9]{1,13}(\.[0-9]{1,2})?$' then
    raise exception 'en «%» hay un importe no válido (%): sin signo y con hasta 2 decimales', p_columna, left(v, 30) using errcode = 'P0001';
  end if;
  return nullif(v::numeric, 0);
end $$;
revoke execute on function app.apertura_monto(text, text) from public, anon, authenticated;

-- La puente: patrimonio en bolivianos, de último nivel, sin auxiliar y sin otro uso reservado, en el plan dado.
create function app.apertura_puente_sirve(p_org uuid, p_plan uuid, p_codigo text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = p_codigo and c.clase = 'patrimonio'
                 and c.imputable and c.activa and not c.requiere_auxiliar and c.moneda = 'BOB')
     and app.cuenta_reservada(p_org, p_codigo) is null
$$;
revoke execute on function app.apertura_puente_sirve(uuid, uuid, text) from public, anon, authenticated;

-- Un conteo sin cerrar o un ajuste preparado y sin autorizar: si la carga entra antes, la diferencia se contaría dos veces.
create function app.apertura_arqueo_pendiente(p_org uuid, p_caja uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from app.arqueo_conteo c where c.org_id = p_org and c.caja_id = p_caja
      and not exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n)
      and not exists (select 1 from app.precierre_fin f where f.org_id = c.org_id and f.precierre_id = c.precierre_id and f.tipo = 'reapertura')
      and (not exists (select 1 from app.arqueo a where a.org_id = c.org_id and a.conteo_id = c.id)
           or exists (select 1 from app.arqueo_ajuste j where j.org_id = c.org_id and j.conteo_id = c.id
                      and not exists (select 1 from app.arqueo_ajuste_hecho h where h.org_id = j.org_id and h.ajuste_id = j.id))))
$$;
revoke execute on function app.apertura_arqueo_pendiente(uuid, uuid) from public, anon, authenticated;

-- p_datos: {fecha, puente, filas: [{fila, tipo, codigo, persona, debe, haber, dolares, vencimiento, detalle}]}, todo texto salvo fila.
-- Devuelve {errores: [{fila, mensaje}] (fila null = de toda la carga), filas: [resueltas], debe, haber}. No escribe nada.
create function app.apertura_validar(p_org uuid, p_datos jsonb) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  -- 200: cada fila de caja o ahorro es una operación con su asiento; anular 500 tardó 3,4 s y la API corta a los 8 s.
  v_max constant int := 200;
  v_err jsonb[] := '{}'::jsonb[];
  v_res jsonb[] := '{}'::jsonb[];
  v_debe_t numeric := 0;
  v_haber_t numeric := 0;
  v_hoy date := app.hoy(p_org);
  v_fecha date;
  v_plan uuid;
  v_puente text := btrim(coalesce(p_datos ->> 'puente', ''));
  v_msg text;
  v_otra record;
  v_ya jsonb;
  v_vistas jsonb := '{}'::jsonb;
  v_f jsonb;
  v_i bigint;
  v_n int;
  v_tipo text;
  v_cod text;
  v_per text;
  v_pers uuid;
  v_debe numeric;
  v_haber numeric;
  v_usd numeric;
  v_ven text;
  v_det text;
  v_lado text;
  v_moneda text;
  v_tc numeric;
  v_bs numeric;
  v_dado numeric;
  v_c app.cuenta;
  v_k app.caja;
  v_cc app.cuenta;
  v_cd text;
  v_pasivo text;
  v_clave text;
  v_venc date;
begin
  perform app.obl_claves(p_datos, array['fecha', 'puente', 'filas'], 'la carga');
  if jsonb_typeof(p_datos -> 'filas') is distinct from 'array' then
    raise exception 'filas debe ser una lista' using errcode = 'P0001';
  end if;
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'fecha');
  if v_fecha is null then
    raise exception 'Elige la fecha de los saldos.' using errcode = 'P0001';
  end if;

  select p.id into v_plan from app.plan_cuentas p where p.org_id = p_org and p.vigente_desde <= v_fecha order by p.vigente_desde desc limit 1;
  if v_plan is null then
    return jsonb_build_object('errores', jsonb_build_array(jsonb_build_object('fila', null, 'mensaje',
      format('No hay un plan de cuentas activo al %s: actívalo en Configuración, Plan de cuentas.', to_char(v_fecha, 'DD/MM/YYYY')))),
      'filas', '[]'::jsonb, 'debe', 0, 'haber', 0);
  end if;
  if v_fecha > v_hoy then
    v_err := v_err || jsonb_build_object('fila', null, 'mensaje', 'La fecha de los saldos no puede ser futura.');
  else
    begin
      perform app.exigir_periodo_abierto(p_org, v_fecha);
    exception when sqlstate 'P0001' or sqlstate 'P0002' then
      get stacked diagnostics v_msg = message_text;
      v_err := v_err || jsonb_build_object('fila', null, 'mensaje', v_msg);
    end;
    -- El cierre del día protege las cajas: una carga que no mueve dinero no lo toca.
    if exists (select 1 from jsonb_array_elements(p_datos -> 'filas') x where lower(btrim(x ->> 'tipo')) in ('caja', 'ahorro')) then
      v_msg := app.rechazo_cierre(p_org, v_fecha);
      if v_msg is not null then
        v_err := v_err || jsonb_build_object('fila', null, 'mensaje', v_msg);
      end if;
    end if;
  end if;

  select a.puente_codigo, a.fecha into v_otra from app.apertura a
  where a.org_id = p_org and not exists (select 1 from app.apertura_anulacion x where x.org_id = a.org_id and x.apertura_id = a.id) limit 1;
  if v_otra.puente_codigo is not null and not app.apertura_puente_sirve(p_org, v_plan, v_otra.puente_codigo) then
    v_err := v_err || jsonb_build_object('fila', null, 'mensaje',
      format('La cuenta puente %s, fijada por la carga del %s, ya no sirve en el plan vigente al %s: con un cambio de plan entre cargas no se puede seguir cargando. Lo que falte se registra con asientos manuales.',
        v_otra.puente_codigo, to_char(v_otra.fecha, 'DD/MM/YYYY'), to_char(v_fecha, 'DD/MM/YYYY')));
  elsif not app.apertura_puente_sirve(p_org, v_plan, v_puente) then
    v_err := v_err || jsonb_build_object('fila', null, 'mensaje',
      'Elige la cuenta puente: una cuenta de patrimonio en bolivianos, de último nivel y sin auxiliar.');
  elsif v_otra.puente_codigo <> v_puente then
    v_err := v_err || jsonb_build_object('fila', null, 'mensaje',
      format('La cuenta puente es la %s (la fijó la carga del %s).', v_otra.puente_codigo, to_char(v_otra.fecha, 'DD/MM/YYYY')));
  end if;

  if jsonb_array_length(p_datos -> 'filas') not between 1 and v_max then
    v_err := v_err || jsonb_build_object('fila', null, 'mensaje',
      format('El archivo trae %s filas: una carga admite de 1 a %s. Divídelo en partes.', jsonb_array_length(p_datos -> 'filas'), v_max));
    return jsonb_build_object('errores', to_jsonb(v_err), 'filas', '[]'::jsonb, 'debe', 0, 'haber', 0);
  end if;

  select coalesce(jsonb_object_agg(k.clave, to_char(a.fecha, 'DD/MM/YYYY')), '{}') into v_ya
  from app.apertura a cross join lateral unnest(a.claves) k (clave)
  where a.org_id = p_org and not exists (select 1 from app.apertura_anulacion x where x.org_id = a.org_id and x.apertura_id = a.id);

  for v_f, v_i in select x.value, x.ordinality from jsonb_array_elements(p_datos -> 'filas') with ordinality x loop
    v_n := case when jsonb_typeof(v_f -> 'fila') = 'number' then (v_f ->> 'fila')::numeric::int else v_i::int end;
    begin
      v_tipo := lower(btrim(coalesce(v_f ->> 'tipo', '')));
      v_cod := upper(btrim(coalesce(v_f ->> 'codigo', '')));
      v_per := upper(btrim(coalesce(v_f ->> 'persona', '')));
      v_ven := btrim(coalesce(v_f ->> 'vencimiento', ''));
      v_det := app.obl_texto(v_f -> 'detalle', 'el detalle', 200, false);
      v_debe := app.apertura_monto(v_f ->> 'debe', 'debe');
      v_haber := app.apertura_monto(v_f ->> 'haber', 'haber');
      v_usd := app.apertura_monto(v_f ->> 'dolares', 'dolares');
      v_pers := null;
      v_tc := null;
      v_venc := null;
      v_k := null;

      if v_tipo not in ('cuenta', 'caja', 'ahorro', 'deuda') then
        raise exception 'el tipo «%» no existe: usa cuenta, caja, ahorro o deuda', left(v_tipo, 20) using errcode = 'P0001';
      end if;
      if v_debe is not null and v_haber is not null then
        raise exception 'llena «debe» o «haber», no los dos' using errcode = 'P0001';
      end if;
      if v_ven <> '' and v_tipo <> 'deuda' then
        raise exception 'el vencimiento solo va en las filas «deuda»' using errcode = 'P0001';
      end if;
      if v_per <> '' then
        select p.id into v_pers from app.persona p where p.org_id = p_org and p.codigo = v_per;
        if not found then
          raise exception 'no hay ninguna persona con el código «%»', left(v_per, 30) using errcode = 'P0001';
        end if;
      end if;

      if v_tipo = 'caja' then
        -- El código de caja admite minúsculas: manda el exacto; sin él, vale sin distinguirlas solo si hay una.
        select * into v_k from app.caja k where k.org_id = p_org and upper(k.codigo) = v_cod
        order by k.codigo = btrim(v_f ->> 'codigo') desc limit 1;
        if not found then
          raise exception 'no existe la caja o banco «%» (hay: %)', left(v_cod, 20),
            coalesce((select string_agg(k.codigo, ', ' order by k.codigo) from app.caja k where k.org_id = p_org and k.tipo <> 'ahorro'), 'ninguna')
            using errcode = 'P0001';
        end if;
        if v_k.codigo <> btrim(v_f ->> 'codigo') and (select count(*) from app.caja k where k.org_id = p_org and upper(k.codigo) = v_cod) > 1 then
          raise exception 'hay varias cajas «%» que solo se distinguen por las mayúsculas (%): escribe el código exacto', v_cod,
            (select string_agg(k.codigo, ', ' order by k.codigo collate "C") from app.caja k where k.org_id = p_org and upper(k.codigo) = v_cod)
            using errcode = 'P0001';
        end if;
        if v_k.tipo = 'ahorro' then
          raise exception '% es la caja de ahorro: usa filas «ahorro», una por socio', v_k.codigo using errcode = 'P0001';
        end if;
        if v_pers is not null then
          raise exception 'una fila «caja» no lleva persona' using errcode = 'P0001';
        end if;
        if v_haber is not null then
          raise exception 'el saldo de una caja o banco va en «debe»' using errcode = 'P0001';
        end if;
        v_lado := 'debe';
        v_moneda := v_k.moneda;
        v_clave := 'caja:' || v_k.codigo;

      elsif v_tipo = 'ahorro' then
        if v_cod <> '' then
          raise exception 'en una fila «ahorro» la columna «codigo» va vacía: el socio va en «persona»' using errcode = 'P0001';
        end if;
        if v_pers is null then
          raise exception 'falta el código del socio en «persona»' using errcode = 'P0001';
        end if;
        if v_debe is not null then
          raise exception 'el ahorro va en «haber»' using errcode = 'P0001';
        end if;
        v_lado := 'haber';
        v_moneda := case when v_usd is null then 'BOB' else 'USD' end;
        select * into v_k from app.caja k where k.org_id = p_org and k.tipo = 'ahorro' and k.moneda = v_moneda;
        if not found then
          raise exception 'falta la caja de ahorro en %', case v_moneda when 'BOB' then 'bolivianos' else 'dólares' end using errcode = 'P0001';
        end if;
        -- El mismo pasivo que el concepto de ahorro: la línea del Haber de su regla vigente.
        select l.cuenta_codigo into v_pasivo
        from app.concepto k
        join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.sentido = 'entrada' and r.reemplazada_en is null
          and (r.moneda is null or r.moneda = v_moneda) and r.vigente_desde <= v_fecha
        join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.lado = 'haber' and l.importe = 'total' and l.cuenta_codigo is not null
        where k.org_id = p_org and k.uso = 'ahorro'
        order by (r.moneda is not null) desc, r.vigente_desde desc, l.n limit 1;
        if v_pasivo is null then
          raise exception 'falta el concepto de ahorro con su regla contable vigente al % (Configuración, Conceptos)', to_char(v_fecha, 'DD/MM/YYYY')
            using errcode = 'P0001';
        end if;
        select * into v_c from app.cuenta c where c.org_id = p_org and c.plan_id = v_plan and c.codigo = v_pasivo;
        if not found or not v_c.imputable or not v_c.activa then
          raise exception 'la cuenta % del ahorro no está en el plan vigente', v_pasivo using errcode = 'P0001';
        end if;
        v_clave := 'ahorro:' || v_per || ':' || v_moneda;

      elsif v_tipo = 'deuda' then
        select d.tipo into v_cd from app.cuenta_deuda d where d.org_id = p_org and d.cuenta_codigo = v_cod;
        if not found then
          raise exception '«%» no es una cuenta de deudas (se marcan en Obligaciones)', left(v_cod, 20) using errcode = 'P0001';
        end if;
        select * into v_c from app.cuenta c where c.org_id = p_org and c.plan_id = v_plan and c.codigo = v_cod;
        if not found or not v_c.imputable or not v_c.activa then
          raise exception 'la cuenta % no está en el plan vigente', v_cod using errcode = 'P0001';
        end if;
        if v_pers is null then
          raise exception 'falta el código de la persona' using errcode = 'P0001';
        end if;
        v_lado := case v_cd when 'cobrar' then 'debe' else 'haber' end;
        if (v_lado = 'debe' and v_haber is not null) or (v_lado = 'haber' and v_debe is not null) then
          raise exception 'la cuenta % es por %: el importe va en «%»', v_cod, v_cd, v_lado using errcode = 'P0001';
        end if;
        if v_ven <> '' then
          if v_ven !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or not pg_input_is_valid(v_ven, 'date') then
            raise exception 'el vencimiento «%» no es una fecha (dd/mm/aaaa)', left(v_ven, 20) using errcode = 'P0001';
          end if;
          v_venc := v_ven::date;
        end if;
        v_moneda := v_c.moneda;
        v_clave := concat_ws(':', 'deuda', v_cod, v_per, coalesce(v_usd, v_debe, v_haber)::numeric(18, 2), coalesce(v_venc::text, ''), lower(coalesce(v_det, '')));

      else
        select * into v_c from app.cuenta c where c.org_id = p_org and c.plan_id = v_plan and c.codigo = v_cod;
        if not found then
          raise exception 'la cuenta «%» no está en el plan vigente', left(v_cod, 20) using errcode = 'P0001';
        end if;
        if v_cod = v_puente then
          raise exception 'la cuenta puente no se carga: es la contrapartida de todo lo demás' using errcode = 'P0001';
        end if;
        case coalesce(app.cuenta_reservada(p_org, v_cod), '')
          when 'caja' then raise exception 'la cuenta % es de caja o banco: usa una fila «caja» con el código de la caja', v_cod using errcode = 'P0001';
          when 'deuda' then raise exception 'la cuenta % lleva deudas: usa una fila «deuda»', v_cod using errcode = 'P0001';
          when 'ahorro' then raise exception 'la cuenta % es del ahorro: usa una fila «ahorro» por socio', v_cod using errcode = 'P0001';
          when 'inventario' then raise exception 'la cuenta % es de inventario: las existencias se cargan en Materiales, «Existencia inicial»', v_cod using errcode = 'P0001';
          when '' then null;
          else raise exception 'la cuenta % está reservada: su saldo se carga desde su propia pantalla', v_cod using errcode = 'P0001';
        end case;
        if not v_c.imputable or not v_c.activa then
          raise exception 'la cuenta % no recibe saldos: usa una cuenta activa de último nivel', v_cod using errcode = 'P0001';
        end if;
        if v_c.clase in ('ingreso', 'gasto') then
          raise exception 'la cuenta % es de %: los ingresos y gastos no tienen saldo de apertura', v_cod, v_c.clase using errcode = 'P0001';
        end if;
        if lower(btrim(v_c.rubro_eeff)) = 'inventarios' then
          raise exception 'la cuenta % es de inventario: las existencias se cargan en Materiales, «Existencia inicial»', v_cod using errcode = 'P0001';
        end if;
        if v_c.requiere_auxiliar and v_pers is null then
          raise exception 'la cuenta % lleva el saldo por persona: falta su código en «persona»', v_cod using errcode = 'P0001';
        end if;
        if not v_c.requiere_auxiliar and v_pers is not null then
          raise exception 'la cuenta % no lleva persona: deja esa columna vacía', v_cod using errcode = 'P0001';
        end if;
        v_moneda := v_c.moneda;
        -- En dólares los bolivianos pueden faltar: sin columna llena, el lado es el natural de la cuenta.
        v_lado := case when v_debe is not null then 'debe' when v_haber is not null then 'haber'
                       when v_c.naturaleza = 'deudora' then 'debe' else 'haber' end;
        v_clave := 'cuenta:' || v_cod || ':' || v_per;
      end if;

      -- La cuenta de la caja también tiene que servir en el plan vigente.
      if v_k.id is not null then
        if app.apertura_arqueo_pendiente(p_org, v_k.id) then
          raise exception 'la caja % tiene un arqueo o un ajuste sin terminar: ciérralo o autorízalo antes de cargar su saldo', v_k.codigo
            using errcode = 'P0001';
        end if;
        select * into v_cc from app.cuenta c where c.org_id = p_org and c.plan_id = v_plan and c.codigo = v_k.cuenta_codigo;
        if not found or not v_cc.imputable or not v_cc.activa or v_cc.requiere_auxiliar or v_cc.moneda <> v_k.moneda then
          raise exception 'la cuenta % de la caja % no sirve en el plan vigente', v_k.cuenta_codigo, v_k.codigo using errcode = 'P0001';
        end if;
      end if;

      v_dado := coalesce(v_debe, v_haber);
      if v_moneda = 'USD' then
        if v_usd is null then
          raise exception 'es un saldo en dólares: llena la columna «dolares»' using errcode = 'P0001';
        end if;
        v_tc := app.tc_del_dia(p_org, v_fecha);
        v_bs := round(v_usd * v_tc, 2);
        if v_dado <> v_bs then
          raise exception 'los bolivianos (%) no coinciden con % dólares a % (son %): deja la columna vacía o corrígela', v_dado, v_usd, v_tc, v_bs
            using errcode = 'P0001';
        end if;
      else
        if v_usd is not null then
          raise exception 'es un saldo en bolivianos: deja vacía la columna «dolares»' using errcode = 'P0001';
        end if;
        if v_dado is null then
          raise exception 'falta el importe en «%»', case when v_tipo = 'cuenta' then 'debe» o en «haber' else v_lado end using errcode = 'P0001';
        end if;
        v_bs := v_dado;
      end if;

      if v_vistas ? v_clave then
        raise exception '%', format('repite lo de la fila %s%s', v_vistas ->> v_clave,
          case when v_tipo = 'deuda' then ': si son dos deudas, distínguelas en «detalle»' end) using errcode = 'P0001';
      end if;
      v_vistas := v_vistas || jsonb_build_object(v_clave, v_n);
      if v_ya ? v_clave then
        raise exception 'este saldo ya está en la carga del %: quítalo del archivo (o anula esa carga)', v_ya ->> v_clave using errcode = 'P0001';
      end if;

      v_res := v_res || jsonb_build_object('tipo', v_tipo, 'lado', v_lado, 'moneda', v_moneda, 'bs', v_bs, 'usd', v_usd, 'tc', v_tc,
        'caja_id', v_k.id, 'caja_cuenta', case when v_k.id is not null then v_cc.id end, 'caja_me', v_k.moneda = 'USD',
        'cuenta_id', case when v_tipo <> 'caja' then v_c.id end, 'cuenta_codigo', case when v_tipo <> 'caja' then v_c.codigo end,
        'cuenta_me', v_tipo <> 'caja' and v_c.moneda = 'USD', 'persona_id', v_pers, 'deuda_tipo', case when v_tipo = 'deuda' then v_cd end,
        'vencimiento', v_venc, 'detalle', v_det, 'clave', v_clave);
      -- El ahorro deja a la vez el dinero en su caja (Debe) y lo que se le debe al socio (Haber): no pasa por la puente.
      if v_lado = 'debe' or v_tipo = 'ahorro' then v_debe_t := v_debe_t + v_bs; end if;
      if v_lado = 'haber' then v_haber_t := v_haber_t + v_bs; end if;
    exception when sqlstate 'P0001' then
      get stacked diagnostics v_msg = message_text;
      v_err := v_err || jsonb_build_object('fila', v_n, 'mensaje', v_msg);
    end;
  end loop;
  return jsonb_build_object('errores', to_jsonb(v_err), 'filas', to_jsonb(v_res), 'debe', v_debe_t, 'haber', v_haber_t);
end $$;
revoke execute on function app.apertura_validar(uuid, jsonb) from public, anon, authenticated;

-- Saldo acreedor de la puente: positivo = se cargaron más saldos deudores que acreedores.
create function app.apertura_puente_saldo(p_org uuid, p_codigo text) returns numeric
language sql stable security definer set search_path = ''
as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.cuenta c
  join app.asiento_linea l on l.org_id = c.org_id and l.cuenta_id = c.id
  where c.org_id = p_org and c.codigo = p_codigo
$$;
revoke execute on function app.apertura_puente_saldo(uuid, text) from public, anon, authenticated;

-- Lo que hay que ver antes de confirmar y la huella de eso y de los datos. registrar la recalcula con los candados tomados.
create function app.apertura_revision(p_org uuid, p_datos jsonb, p_validado jsonb) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with f as (select x from jsonb_array_elements(p_validado -> 'filas') x),
  c as (  -- cajas y bancos que reciben saldo y ya tenían movimientos
    select coalesce(jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'moneda', k.moneda, 'saldo', s.saldo,
             'resultante', s.saldo + t.entra) order by k.codigo), '[]') as j
    from (select (x ->> 'caja_id')::uuid as id, sum(coalesce((x ->> 'usd')::numeric, (x ->> 'bs')::numeric)) as entra
          from f where x ->> 'caja_id' is not null group by 1) t
    join app.caja k on k.org_id = p_org and k.id = t.id
    cross join lateral (select app.caja_saldo(p_org, k.id) as saldo) s
    where exists (select 1 from app.caja_movimiento m where m.org_id = p_org and m.caja_id = k.id)),
  u as (  -- cuentas con persona que no están marcadas como de deudas
    select coalesce(jsonb_agg(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre) order by c.codigo), '[]') as j
    from app.cuenta c where c.org_id = p_org
      and c.id in (select (x ->> 'cuenta_id')::uuid from f where x ->> 'tipo' = 'cuenta' and x ->> 'persona_id' is not null)),
  r as (select jsonb_build_object('cajas', c.j, 'cuentas', u.j) as avisos,
          app.apertura_puente_saldo(p_org, btrim(p_datos ->> 'puente')) + (p_validado ->> 'debe')::numeric - (p_validado ->> 'haber')::numeric as queda
        from c, u)
  select jsonb_build_object('avisos', r.avisos, 'queda', r.queda,
    'revision', case when jsonb_array_length(p_validado -> 'errores') = 0
                     then md5(jsonb_build_array(p_datos, p_validado -> 'filas', r.avisos, r.queda)::text) end)
  from r
$$;
revoke execute on function app.apertura_revision(uuid, jsonb, jsonb) from public, anon, authenticated;

-- ============================================================ RPC
-- Revisa sin escribir. queda = lo que quedaría por cuadrar en la puente después de registrar esta carga.
create function public.revisar_apertura(p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_r jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_r := app.apertura_validar(v_org, p_datos);
  return jsonb_build_object('errores', v_r -> 'errores', 'debe', v_r -> 'debe', 'haber', v_r -> 'haber',
    'filas', jsonb_array_length(p_datos -> 'filas'),
    'por_tipo', (select coalesce(jsonb_agg(t order by t.tipo, t.lado), '[]')
                 from (select x ->> 'tipo' as tipo, x ->> 'lado' as lado, count(*) as filas, sum((x ->> 'bs')::numeric) as bs,
                              coalesce(sum((x ->> 'usd')::numeric), 0) as usd
                       from jsonb_array_elements(v_r -> 'filas') x group by 1, 2) t))
    || app.apertura_revision(v_org, p_datos, v_r);
end $$;

create function app.apertura_json(p_org uuid, p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', a.id, 'fecha', a.fecha, 'creado', a.created_at, 'filas', a.filas, 'debe', a.debe, 'haber', a.haber,
    'usuario', (select u.email from auth.users u where u.id = a.creado_por)::text,
    'anulada', (select jsonb_build_object('fecha', x.fecha, 'motivo', x.motivo) from app.apertura_anulacion x
                where x.org_id = a.org_id and x.apertura_id = a.id))
  from app.apertura a where a.org_id = p_org and a.id = p_id
$$;
revoke execute on function app.apertura_json(uuid, uuid) from public, anon, authenticated;

-- Todo o nada. Con errores, o si lo revisado cambió, devuelve {errores} y no escribe; repetir la clave con los mismos datos devuelve lo registrado.
create function public.registrar_apertura(p_clave text, p_datos jsonb, p_revision text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_huella text := md5(p_datos::text);
  v_prev app.apertura;
  v_r jsonb;
  v_id uuid := gen_random_uuid();
  v_fecha date;
  v_puente text;
  v_puente_id uuid;
  v_saldo uuid;
  v_ahorro uuid;
  v_f jsonb;
  v_total numeric;
  v_bs numeric;
  v_op uuid;
  v_glosa text;
  v_lineas jsonb[] := '{}'::jsonb[];
  v_deudas jsonb[] := '{}'::jsonb[];
  v_n int := 0;
  v_debe numeric := 0;
  v_haber numeric := 0;
  v_obl uuid;
  v_cod text;
  v_serie text;
  v_asi uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  -- 1) clave 2) una carga a la vez por organización 3) cierre y plan 4) periodo 5) cajas 6) series, y AS al final
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':apertura:' || p_clave, 0));
  select * into v_prev from app.apertura a where a.org_id = v_org and a.clave = p_clave;
  if found then
    if v_prev.huella <> v_huella or v_prev.creado_por is distinct from auth.uid() then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return app.apertura_json(v_org, v_prev.id);
  end if;
  perform pg_advisory_xact_lock(hashtextextended('apertura:' || v_org::text, 0));
  perform app.bloquear_plan_compartido(v_org);
  -- Periodo y cajas antes de validar: la revisión se recalcula sobre saldos que ya nadie puede mover.
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'fecha');
  perform 1 from app.periodo p where p.org_id = v_org and v_fecha between p.fecha_inicio and p.fecha_fin for share;
  perform 1 from app.caja k where k.org_id = v_org and exists (
    select 1 from jsonb_array_elements(case when jsonb_typeof(p_datos -> 'filas') = 'array' then p_datos -> 'filas' else '[]' end) x
    where (lower(btrim(x ->> 'tipo')) = 'caja' and upper(btrim(x ->> 'codigo')) = upper(k.codigo))
       or (lower(btrim(x ->> 'tipo')) = 'ahorro' and k.tipo = 'ahorro'))
  order by k.id for update;
  v_r := app.apertura_validar(v_org, p_datos);
  if jsonb_array_length(v_r -> 'errores') > 0 then
    return jsonb_build_object('errores', v_r -> 'errores');
  end if;
  if p_revision is distinct from app.apertura_revision(v_org, p_datos, v_r) ->> 'revision' then
    return jsonb_build_object('errores', jsonb_build_array(jsonb_build_object('fila', null, 'mensaje',
      'Los datos cambiaron desde la revisión (saldos de caja, cuentas o lo que queda por cuadrar): revisa el archivo de nuevo.')));
  end if;
  v_puente := btrim(p_datos ->> 'puente');
  select c.id into v_puente_id from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_fecha) and c.codigo = v_puente;

  insert into app.serie (org_id, codigo, nombre) values (v_org, 'AP', 'Saldos de apertura') on conflict (org_id, codigo) do nothing;
  insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, exige_persona, activo, importe_libre)
  values (v_org, 'AP-SALDO', 'Saldo de apertura', 'aporte_patrimonial', 'AP', false, false, true),
         (v_org, 'AP-AHORRO', 'Ahorro de apertura', 'ahorro', 'AP', true, false, true)
  on conflict (org_id, codigo) do nothing;
  select k.id into v_saldo from app.concepto k where k.org_id = v_org and k.codigo = 'AP-SALDO';
  select k.id into v_ahorro from app.concepto k where k.org_id = v_org and k.codigo = 'AP-AHORRO';
  perform app.obl_serie(v_org, t.tipo) from (select distinct x ->> 'deuda_tipo' as tipo from jsonb_array_elements(v_r -> 'filas') x
                                             where x ->> 'tipo' = 'deuda') t;
  perform 1 from app.serie s where s.org_id = v_org and s.codigo in ('AP', 'CXC', 'CXP') order by s.codigo for no key update;

  -- Las deudas primero (toman su número antes de la serie AS), y con ellas las líneas del asiento de apertura.
  for v_f in select value from jsonb_array_elements(v_r -> 'filas') with ordinality x where x.value ->> 'tipo' in ('cuenta', 'deuda') order by x.ordinality loop
    v_bs := (v_f ->> 'bs')::numeric;
    v_obl := null;
    v_cod := null;
    if v_f ->> 'tipo' = 'deuda' then
      v_serie := app.obl_serie(v_org, v_f ->> 'deuda_tipo');
      v_total := coalesce((v_f ->> 'usd')::numeric, v_bs);
      insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, fecha, descripcion)
      values (v_org, v_f ->> 'deuda_tipo', v_serie, app.siguiente_numero(v_serie), (v_f ->> 'persona_id')::uuid, v_f ->> 'cuenta_codigo',
              v_f ->> 'moneda', v_total, v_fecha, coalesce(v_f ->> 'detalle', 'Saldo de apertura'))
      returning id, codigo into v_obl, v_cod;
      insert into app.obligacion_cuota (org_id, obligacion_id, n, vencimiento, importe) values (v_org, v_obl, 1, (v_f ->> 'vencimiento')::date, v_total);
      v_deudas := v_deudas || jsonb_build_object('id', v_obl, 'importe', v_total, 'n', cardinality(v_deudas) + 1);
    end if;
    v_n := v_n + 1;
    v_lineas := v_lineas || jsonb_build_object('n', v_n, 'cuenta_id', v_f -> 'cuenta_id', 'persona_id', v_f -> 'persona_id', 'obligacion_id', v_obl,
      'debe', case when v_f ->> 'lado' = 'debe' then v_bs else 0 end, 'haber', case when v_f ->> 'lado' = 'haber' then v_bs else 0 end,
      'importe_me', case when (v_f ->> 'cuenta_me')::boolean then v_f -> 'usd' end, 'tc', case when (v_f ->> 'cuenta_me')::boolean then v_f -> 'tc' end,
      'glosa', nullif(concat_ws(' · ', v_cod, v_f ->> 'detalle'), ''));
    if v_f ->> 'lado' = 'debe' then v_debe := v_debe + v_bs; else v_haber := v_haber + v_bs; end if;
  end loop;

  -- Caja, banco y ahorro: una operación de entrada por fila, con su asiento contra la puente.
  for v_f in select value from jsonb_array_elements(v_r -> 'filas') with ordinality x where x.value ->> 'tipo' in ('caja', 'ahorro') order by x.ordinality loop
    v_bs := (v_f ->> 'bs')::numeric;
    v_total := coalesce((v_f ->> 'usd')::numeric, v_bs);
    insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, tc, persona_id, serie, numero, grupo_id, origen)
    values (v_org, v_fecha, 'entrada', (v_f ->> 'caja_id')::uuid, v_f ->> 'moneda', v_total, (v_f ->> 'tc')::numeric, (v_f ->> 'persona_id')::uuid,
            'AP', app.siguiente_numero('AP', v_fecha), v_id, 'apertura')
    returning id into v_op;
    insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
    values (v_org, v_op, 1, case v_f ->> 'tipo' when 'ahorro' then v_ahorro else v_saldo end, v_total);
    v_glosa := coalesce(v_f ->> 'detalle', case v_f ->> 'tipo' when 'ahorro' then 'Ahorro de apertura' else 'Saldo de apertura' end);
    perform app.insertar_asiento(v_fecha, 'ingreso', v_glosa, null, jsonb_build_array(
      jsonb_build_object('n', 1, 'cuenta_id', v_f -> 'caja_cuenta', 'debe', v_bs, 'haber', 0,
        'importe_me', case when (v_f ->> 'caja_me')::boolean then v_total end, 'tc', case when (v_f ->> 'caja_me')::boolean then v_f -> 'tc' end),
      -- El ahorro acredita el pasivo del socio; la caja o el banco, la puente.
      case v_f ->> 'tipo'
        when 'ahorro' then jsonb_build_object('n', 2, 'cuenta_id', v_f -> 'cuenta_id', 'debe', 0, 'haber', v_bs, 'persona_id', v_f -> 'persona_id',
          'importe_me', case when (v_f ->> 'cuenta_me')::boolean then v_total end, 'tc', case when (v_f ->> 'cuenta_me')::boolean then v_f -> 'tc' end)
        else jsonb_build_object('n', 2, 'cuenta_id', v_puente_id, 'debe', 0, 'haber', v_bs) end), v_op);
  end loop;

  if v_n > 0 then
    if v_haber > 0 then
      v_n := v_n + 1;
      v_lineas := v_lineas || jsonb_build_object('n', v_n, 'cuenta_id', v_puente_id, 'debe', v_haber, 'haber', 0);
    end if;
    if v_debe > 0 then
      v_n := v_n + 1;
      v_lineas := v_lineas || jsonb_build_object('n', v_n, 'cuenta_id', v_puente_id, 'debe', 0, 'haber', v_debe);
    end if;
    v_asi := app.insertar_asiento(v_fecha, 'apertura', 'Saldos de apertura', null, to_jsonb(v_lineas));
    insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
    select v_org, (x ->> 'id')::uuid, 'origen', v_asi, (x ->> 'importe')::numeric, 'apertura:' || v_id || ':' || (x ->> 'n'), v_huella
    from unnest(v_deudas) x;
  end if;

  insert into app.apertura (id, org_id, fecha, puente_codigo, filas, debe, haber, claves, asiento_id, clave, huella)
  select v_id, v_org, v_fecha, v_puente, jsonb_array_length(v_r -> 'filas'), (v_r ->> 'debe')::numeric, (v_r ->> 'haber')::numeric,
         array(select x ->> 'clave' from jsonb_array_elements(v_r -> 'filas') x), v_asi, p_clave, v_huella;
  return app.apertura_json(v_org, v_id);
end $$;

create function public.apertura_por_clave(p_clave text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_a app.apertura;
begin
  perform app.exigir_rol('ADM', 'CON');
  -- Espera al registro en curso con la misma clave antes de responder que no está.
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':apertura:' || p_clave, 0));
  select * into v_a from app.apertura a where a.org_id = v_org and a.clave = p_clave and a.creado_por = auth.uid();
  return case when v_a.id is not null then app.apertura_json(v_org, v_a.id) end;
end $$;

-- Lo que necesita la pantalla: plan, puente fijada o candidatas, lo que queda por cuadrar y las cargas.
create function public.apertura_estado() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_plan uuid;
  v_puente text;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  select p.id into v_plan from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1;
  select a.puente_codigo into v_puente from app.apertura a
  where a.org_id = v_org and not exists (select 1 from app.apertura_anulacion x where x.org_id = a.org_id and x.apertura_id = a.id) limit 1;
  return jsonb_build_object(
    'hoy', v_hoy,
    'plan', v_plan is not null,
    'puente', v_puente,
    'queda', case when v_puente is not null then app.apertura_puente_saldo(v_org, v_puente) end,
    'puentes', (select coalesce(jsonb_agg(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre) order by c.codigo), '[]')
                from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.clase = 'patrimonio' and c.imputable and c.activa
                  and not c.requiere_auxiliar and c.moneda = 'BOB' and (v_puente is null or c.codigo = v_puente)),
    'cargas', (select coalesce(jsonb_agg(app.apertura_json(v_org, a.id) order by a.created_at desc), '[]')
               from app.apertura a where a.org_id = v_org));
end $$;

-- Revierte todo con fecha de hoy. Si algo ya se usó (deuda con pagos, dinero que ya salió), no anula nada y dice qué.
create function public.anular_apertura(p_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_a app.apertura;
  v_hoy date;
  v_motivo text;
  v_msg text;
  v_op record;
  v_nueva uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if length(v_motivo) < 5 then
    raise exception 'El motivo debe explicar la anulación (mínimo 5 caracteres).' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('apertura:' || v_org::text, 0));
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  -- El cierre del día lo exige la propia anulación de cada operación: una carga solo de cuentas no lo toca.
  select * into v_a from app.apertura a where a.org_id = v_org and a.id = p_id;
  if not found then
    raise exception 'Carga no encontrada.' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.apertura_anulacion x where x.org_id = v_org and x.apertura_id = p_id) then
    raise exception 'La carga ya está anulada.' using errcode = 'P0001';
  end if;
  -- La reversión va a las cuentas del plan de la carga: tras un cambio de plan, esos saldos ya se trasladaron.
  if app.plan_vigente(v_a.fecha) <> app.plan_vigente(v_hoy) then
    raise exception 'El plan de cuentas cambió desde la carga: corrígela con asientos manuales.' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (select o.caja_id from app.operacion o where o.org_id = v_org and o.grupo_id = p_id)
  order by k.id for update;
  perform 1 from app.obligacion d where d.org_id = v_org and d.id in (
    select m.obligacion_id from app.obligacion_movimiento m where m.org_id = v_org and m.asiento_id = v_a.asiento_id) order by d.id for update;
  select string_agg(d.codigo || ' de ' || p.nombre, ', ' order by d.codigo) into v_msg
  from app.obligacion_movimiento m0
  join app.obligacion d on d.org_id = m0.org_id and d.id = m0.obligacion_id
  join app.persona p on p.org_id = d.org_id and p.id = d.persona_id
  where m0.org_id = v_org and m0.asiento_id = v_a.asiento_id and exists (
    select 1 from app.obligacion_movimiento m where m.org_id = d.org_id and m.obligacion_id = d.id and m.clase = 'aplicacion'
      and not exists (select 1 from app.operacion x where x.org_id = m.org_id and x.revierte_a = m.operacion_id)
      and not exists (select 1 from app.asiento x where x.org_id = m.org_id and x.revierte_a = m.asiento_id));
  if v_msg is not null then
    raise exception 'No se puede anular: ya hay pagos de %. Anula primero esos pagos.', v_msg using errcode = 'P0001';
  end if;

  -- Lo cargado no se puede sacar si ya se usó. Se mira el libro sin la carga y sin lo anulado (original y reversión):
  -- el ahorro de cada socio de la carga y, en cada una de sus cajas, el saldo de partida y el de cada operación posterior.
  select string_agg(p.nombre || ' (' || p.codigo || ')', ', ' order by p.codigo) into v_msg
  from (select distinct o.caja_id, o.persona_id from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
        where o.org_id = v_org and o.grupo_id = p_id and o.revierte_a is null) c
  join app.persona p on p.org_id = v_org and p.id = c.persona_id
  where (select coalesce(sum(m.delta), 0) from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
         where m.org_id = v_org and m.caja_id = c.caja_id and o.persona_id = c.persona_id and o.grupo_id is distinct from p_id
           and o.revierte_a is null and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)) < 0;
  if v_msg is not null then
    raise exception 'No se puede anular: sin esta carga, % quedaría con ahorro negativo porque ya retiró ese dinero. Anula primero sus retiros y vuelve a anular la carga.', v_msg
      using errcode = 'P0001';
  end if;
  select string_agg(k.codigo, ', ' order by k.codigo) into v_msg
  from (select o.caja_id, min(o.seq) as desde from app.operacion o where o.org_id = v_org and o.grupo_id = p_id and o.revierte_a is null
        group by o.caja_id) c
  join app.caja k on k.org_id = v_org and k.id = c.caja_id
  where exists (
    -- Lo anterior a la carga se junta en su posición: es el saldo de partida.
    select 1 from (select sum(m.delta) over (order by greatest(o.seq, c.desde)) as saldo
                   from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
                   where m.org_id = v_org and m.caja_id = c.caja_id and o.grupo_id is distinct from p_id
                     and o.revierte_a is null and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)) t
    where t.saldo < 0);
  if v_msg is not null then
    raise exception 'No se puede anular: sin esta carga, la caja % habría quedado en negativo porque ese dinero ya se usó. Anula primero lo que salió de ella después de la carga (traspasos, pases a banco, egresos, retiros o ajustes de arqueo) y vuelve a anular la carga.', v_msg
      using errcode = 'P0001';
  end if;

  insert into app.apertura_anulacion (org_id, apertura_id, fecha, motivo) values (v_org, p_id, v_hoy, v_motivo);
  -- shortcut: una operación y un asiento por fila, sin agrupar; el tope de filas de una carga lo mantiene dentro del límite de la API.
  for v_op in select o.id, a.id as asiento_id from app.operacion o join app.asiento a on a.org_id = o.org_id and a.operacion_id = o.id
              where o.org_id = v_org and o.grupo_id = p_id and o.revierte_a is null order by o.id loop
    v_nueva := app.anular_operacion(v_op.id, v_hoy, v_motivo, false);
    perform app.revertir_asiento(v_op.asiento_id, v_hoy, left('Anulación de saldos de apertura: ' || v_motivo, 500), v_nueva);
  end loop;
  if v_a.asiento_id is not null then
    perform app.revertir_asiento(v_a.asiento_id, v_hoy, left('Anulación de saldos de apertura: ' || v_motivo, 500));
  end if;
  return app.apertura_json(v_org, p_id);
end $$;

revoke execute on function public.revisar_apertura(jsonb), public.registrar_apertura(text, jsonb, text), public.apertura_por_clave(text),
  public.apertura_estado(), public.anular_apertura(uuid, text) from public, anon;
grant execute on function public.revisar_apertura(jsonb), public.registrar_apertura(text, jsonb, text), public.apertura_por_clave(text),
  public.apertura_estado(), public.anular_apertura(uuid, text) to authenticated;

drop function pg_temp.parchar(regprocedure, text, text);
