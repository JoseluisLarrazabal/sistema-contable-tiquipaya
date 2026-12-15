-- CAT-01: tarifas por vigencia y roles habilitados por concepto. Solo base de datos; las RPC públicas de cobro llegan con AUX-01.

-- ---------------------------------------------------------------- concepto: importe libre y roles
-- Sin subconsulta no hay CHECK de «sin repetidos»: una función inmutable la resuelve.
create function app.roles_validos(p app.rol[]) returns boolean
language sql immutable set search_path = ''
as $$ select cardinality(p) >= 1 and count(r) = cardinality(p) and count(distinct r) = cardinality(p) from unnest(p) r $$;
revoke execute on function app.roles_validos(app.rol[]) from public, anon, authenticated;

alter table app.concepto
  add column importe_libre boolean not null default true, -- true: quien registra pone el importe; false: el precio sale de la tarifa
  -- Quién puede usar el concepto. Lo exigirán las RPC públicas (AUX-01, OPE-01/02); app.registrar_operacion es interna y NO lo valida.
  add column roles_habilitados app.rol[] not null default '{ADM,CON}',
  add constraint concepto_roles_validos check (app.roles_validos(roles_habilitados)),
  -- T01 / DEC-03: AUX solo vende (hoja, frecuencias, reposición, panters, letreros) y nunca pone el precio.
  add constraint concepto_aux_solo_venta check (array_position(roles_habilitados, 'AUX'::app.rol) is null
    or (naturaleza in ('ingreso_libre', 'ingreso_restringido', 'material') and not importe_libre));

-- ---------------------------------------------------------------- tarifa
-- La vigente es la de mayor vigente_desde <= fecha de la operación. Se escribe solo por guardar_tarifa.
create table app.tarifa (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  concepto_id uuid not null,
  vigente_desde date not null check (isfinite(vigente_desde)),
  precio numeric(18, 2) not null check (precio > 0 and precio <= 9999999999999999.99), -- Bs
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  foreign key (org_id, concepto_id) references app.concepto (org_id, id),
  unique (org_id, concepto_id, vigente_desde)
);
select app.auditar_tabla('app.tarifa');

-- La lee toda la org: AUX la necesita para vender.
alter table app.tarifa enable row level security;
grant select on app.tarifa to authenticated;
create policy tarifa_select on app.tarifa for select to authenticated
  using (org_id = (select app.org_actual()));

-- Crea la tarifa o reemplaza la de esa fecha (el cambio queda en la bitácora). Una tarifa de hoy o anterior no puede reescribir la historia:
-- entre su fecha y la tarifa siguiente (excluida) no debe haber operaciones vivas del concepto (las anuladas no cuentan). Un cambio de precio a media jornada rige desde mañana.
create function public.guardar_tarifa(p_concepto text, p_vigente_desde date, p_precio numeric) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k app.concepto;
  v_sig date;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_concepto is null or p_vigente_desde is null or not isfinite(p_vigente_desde) or p_precio is null
     or p_precio <= 0 or p_precio <> round(p_precio, 2) or p_precio > 9999999999999999.99 then
    raise exception 'tarifa inválida: concepto, vigencia y precio mayor que cero con hasta 2 decimales' using errcode = 'P0001';
  end if;
  -- Registrar toma el concepto FOR SHARE: la tarifa espera a las operaciones en curso y las ve al despertar.
  select * into v_k from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;
  if v_k.importe_libre then
    raise exception 'el concepto % tiene importe libre: no lleva tarifa', p_concepto using errcode = 'P0001';
  end if;
  -- Sin operaciones futuras (el trigger las rechaza), para una fecha futura la búsqueda da falso.
  select min(t.vigente_desde) into v_sig from app.tarifa t
  where t.org_id = v_org and t.concepto_id = v_k.id and t.vigente_desde > p_vigente_desde;
  if exists (select 1 from app.operacion_linea l join app.operacion o on o.org_id = l.org_id and o.id = l.operacion_id
             where l.org_id = v_org and l.concepto_id = v_k.id and o.revierte_a is null
               and o.fecha >= p_vigente_desde and (v_sig is null or o.fecha < v_sig)
               and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)) then
    raise exception 'hay operaciones del concepto % desde el %: una tarifa no reescribe la historia%', p_concepto, p_vigente_desde,
      case when p_vigente_desde = app.hoy(v_org) then '; el cambio de precio puede empezar mañana' else '' end
      using errcode = 'P0001';
  end if;
  insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) values (v_org, v_k.id, p_vigente_desde, p_precio)
  on conflict (org_id, concepto_id, vigente_desde) do update set precio = excluded.precio, creado_por = auth.uid(), created_at = now()
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------- guardar_concepto: importe libre y roles
drop function public.guardar_concepto(text, text, text, text, text, boolean, boolean);
-- Crea el concepto, o lo edita si el código ya existe. La serie debe existir (configurar_serie); el fondo va por código.
-- La naturaleza de un concepto con operaciones no cambia: reclasificaría la historia.
-- p_importe_libre y p_roles en null: al crear, importe libre y {ADM,CON}; al editar, conservan el valor actual.
create function public.guardar_concepto(
  p_codigo text, p_nombre text, p_naturaleza text, p_serie text, p_fondo text, p_exige_persona boolean, p_activo boolean,
  p_importe_libre boolean default null, p_roles text[] default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_cc uuid;
  v_id uuid;
  v_nat text;
  v_cons text;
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
  select c.id, c.naturaleza into v_id, v_nat from app.concepto c where c.org_id = v_org and c.codigo = p_codigo for update;
  if found and v_nat <> p_naturaleza and exists (
       select 1 from app.operacion_linea l where l.org_id = v_org and l.concepto_id = v_id) then
    raise exception 'el concepto % tiene operaciones: su naturaleza no cambia', p_codigo using errcode = 'P0001';
  end if;
  begin
    if v_id is not null then
      update app.concepto set nombre = btrim(p_nombre), naturaleza = p_naturaleza, serie = p_serie, centro_costo_id = v_cc,
        exige_persona = p_exige_persona, activo = p_activo, importe_libre = coalesce(p_importe_libre, importe_libre),
        roles_habilitados = coalesce(p_roles::app.rol[], roles_habilitados)
      where id = v_id;
    else
      insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, centro_costo_id, exige_persona, activo, importe_libre, roles_habilitados)
      values (v_org, p_codigo, btrim(p_nombre), p_naturaleza, p_serie, v_cc, p_exige_persona, p_activo, coalesce(p_importe_libre, true),
              coalesce(p_roles::app.rol[], '{ADM,CON}'))
      returning id into v_id;
    end if;
  exception
    when invalid_text_representation then
      raise exception 'rol desconocido en p_roles (ADM, CON o AUX)' using errcode = 'P0001';
    when check_violation then
      get stacked diagnostics v_cons = constraint_name;
      if v_cons = 'concepto_roles_validos' then
        raise exception 'p_roles debe ser una lista no vacía, sin nulos ni repetidos' using errcode = 'P0001';
      elsif v_cons = 'concepto_aux_solo_venta' then
        raise exception 'AUX solo se habilita en conceptos ingreso_libre, ingreso_restringido o material con importe_libre = false' using errcode = 'P0001';
      end if;
      raise;
  end;
  return v_id;
end $$;

-- ---------------------------------------------------------------- SQL directo: el trigger de las líneas exige la tarifa
-- (las anulaciones copian al original y quedan exentas)
create or replace function app.operacion_hija_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_o app.operacion;
  v_k app.concepto;
  v_f app.centro_costo;
  v_plan uuid;
  v_c app.cuenta;
  v_precio numeric;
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
      -- Concepto con tarifa: el precio es el vigente a la fecha de la operación (también por SQL directo; el concepto ya está bloqueado).
      if not v_k.importe_libre then
        if v_o.moneda <> 'BOB' then
          raise exception 'el concepto % cobra por tarifa: solo en caja BOB', v_k.codigo using errcode = 'P0001';
        end if;
        -- Un traspaso o cambio siempre es salida (check de la tabla): basta el sentido.
        if v_o.sentido <> 'entrada' then
          raise exception 'el concepto % cobra por tarifa: solo en ventas (entrada, sin caja destino)', v_k.codigo using errcode = 'P0001';
        end if;
        if new.cantidad <> trunc(new.cantidad) then
          raise exception 'el concepto % cobra por tarifa: la cantidad debe ser entera', v_k.codigo using errcode = 'P0001';
        end if;
        select t.precio into v_precio from app.tarifa t
        where t.org_id = new.org_id and t.concepto_id = new.concepto_id and t.vigente_desde <= v_o.fecha order by t.vigente_desde desc limit 1;
        if not found then
          raise exception 'el concepto % no tiene tarifa vigente al %', v_k.codigo, v_o.fecha using errcode = 'P0001';
        end if;
        if new.precio is distinct from v_precio then
          raise exception 'el concepto % cobra por tarifa (Bs %): la línea no puede llevar otro precio', v_k.codigo, v_precio using errcode = 'P0001';
        end if;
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

-- ---------------------------------------------------------------- registrar_operacion: precio por tarifa
-- Misma función de CTB-02b; cambia solo el cálculo del precio de las líneas.
create or replace function app.registrar_operacion(p_datos jsonb, p_contabilizar boolean default true) returns uuid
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
  v_libre boolean;
  v_cod text;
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
    -- Sin precio ni importe se decide con el concepto ya bloqueado: si cobra por tarifa, el precio sale de ella.
    if v_imp is null and v_prec is not null then
      v_imp := round(v_cant * v_prec, 2);
    end if;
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
  -- Precio de las líneas: libre (el payload debe traer precio o importe) o el de la tarifa vigente a la fecha de la operación
  -- (no a hoy: recibos de contingencia), con el concepto ya bloqueado FOR SHARE.
  for v_i in 1 .. array_length(v_lineas, 1) loop
    v_l := v_lineas[v_i];
    select k.importe_libre, k.codigo into v_libre, v_cod from app.concepto k where k.org_id = v_org and k.codigo = v_l ->> 'concepto';
    if v_libre then
      if v_l ->> 'importe' is null then
        raise exception 'línea %: indica el importe o el precio', v_i using errcode = 'P0001';
      end if;
    else
      if v_moneda <> 'BOB' then
        raise exception 'el concepto % cobra por tarifa: solo en caja BOB', v_cod using errcode = 'P0001';
      end if;
      if v_sentido <> 'entrada' or v_dest is not null then
        raise exception 'línea %: el concepto % cobra por tarifa: solo en ventas (entrada, sin caja destino)', v_i, v_cod using errcode = 'P0001';
      end if;
      if (v_l ->> 'cantidad')::numeric <> trunc((v_l ->> 'cantidad')::numeric) then
        raise exception 'línea %: el concepto % cobra por tarifa: la cantidad debe ser entera', v_i, v_cod using errcode = 'P0001';
      end if;
      select t.precio into v_prec from app.tarifa t join app.concepto k on k.org_id = t.org_id and k.id = t.concepto_id
      where t.org_id = v_org and k.codigo = v_cod and t.vigente_desde <= v_fecha order by t.vigente_desde desc limit 1;
      if not found then
        raise exception 'el concepto % no tiene tarifa vigente al %', v_cod, v_fecha using errcode = 'P0001';
      end if;
      v_cant := (v_l ->> 'cantidad')::numeric;
      if ((v_l ->> 'precio') is not null and (v_l ->> 'precio')::numeric <> v_prec)
         or ((v_l ->> 'importe') is not null and (v_l ->> 'importe')::numeric <> round(v_cant * v_prec, 2)) then
        raise exception 'línea %: el concepto % cobra por tarifa (Bs %): omite el precio y el importe o usa los de la tarifa', v_i, v_cod, v_prec using errcode = 'P0001';
      end if;
      v_lineas[v_i] := v_l || jsonb_build_object('precio', v_prec, 'importe', round(v_cant * v_prec, 2));
    end if;
    v_sum := v_sum + (v_lineas[v_i] ->> 'importe')::numeric;
  end loop;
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

-- ---------------------------------------------------------------- vistas
-- Columnas nuevas al final. tiene_regla (regla vigente hoy, de cualquier sentido o moneda) solo la ve ADM y CON: AUX no lee reglas,
-- así que para AUX es null en vez de un falso «no».
create or replace view public.v_conceptos with (security_invoker = true) as
  select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo,
         c.importe_libre, c.roles_habilitados,
         (select t.precio from app.tarifa t where t.org_id = c.org_id and t.concepto_id = c.id and not c.importe_libre
            and t.vigente_desde <= h.hoy order by t.vigente_desde desc limit 1) as precio_vigente,
         case when (select app.rol_actual()) in ('ADM', 'CON') then exists (
           select 1 from app.regla_contable r where r.org_id = c.org_id and r.concepto_id = c.id and r.vigente_desde <= h.hoy) end as tiene_regla
  from app.concepto c
  left join app.centro_costo f on f.org_id = c.org_id and f.id = c.centro_costo_id
  join app.org o on o.id = c.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;

-- Todas las versiones; `vigente` marca la que rige hoy (zona de la org) para su concepto.
create view public.v_tarifas with (security_invoker = true) as
  select t.id, k.codigo as concepto, t.vigente_desde, t.precio,
         t.vigente_desde = (select max(q.vigente_desde) from app.tarifa q
                            where q.org_id = t.org_id and q.concepto_id = t.concepto_id and q.vigente_desde <= h.hoy) as vigente,
         t.creado_por, t.created_at
  from app.tarifa t
  join app.concepto k on k.org_id = t.org_id and k.id = t.concepto_id
  join app.org o on o.id = t.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;
revoke all on public.v_tarifas from public, anon, authenticated;
grant select on public.v_tarifas to authenticated;

revoke execute on function
  public.guardar_tarifa(text, date, numeric),
  public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[])
from public, anon;
grant execute on function
  public.guardar_tarifa(text, date, numeric),
  public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[])
to authenticated;
