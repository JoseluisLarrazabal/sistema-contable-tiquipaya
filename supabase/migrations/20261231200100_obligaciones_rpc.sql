-- CXC-01/02 y CXP-01/02 (PR 1, parte 2): RPC públicas de las deudas. Plan: docs/plan-obligaciones.md.
-- Registran solo CON; consultan y anulan ADM y CON; AUX no entra. Orden de bloqueos (punto 20): clave -> plan (compartido) -> periodo ->
-- operaciones originales -> cajas por id -> deudas por id -> conceptos -> personas -> fondos -> serie del recibo -> serie CXC/CXP -> AS.

-- ---------------------------------------------------------------- ayudas internas
-- Texto de una sola línea (NFC, espacios colapsados), sin caracteres de control, bidi ni invisibles: se imprime en comprobantes.
create or replace function app.obl_texto(p_v jsonb, p_nombre text, p_max int, p_obligatorio boolean) returns text
language plpgsql stable set search_path = ''
as $$
declare
  v text;
begin
  if p_v is not null and jsonb_typeof(p_v) not in ('string', 'null') then
    raise exception '% debe ser texto', p_nombre using errcode = 'P0001';
  end if;
  v := nullif(btrim(regexp_replace(normalize(p_v #>> '{}', nfc), '\s+', ' ', 'g')), '');
  if v is null then
    if p_obligatorio then
      raise exception 'el campo % es obligatorio', p_nombre using errcode = 'P0001';
    end if;
    return null;
  end if;
  if length(v) > p_max then
    raise exception '% admite hasta % caracteres', p_nombre, p_max using errcode = 'P0001';
  end if;
  if v ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception '% contiene caracteres no permitidos (de control, de dirección de texto o invisibles)', p_nombre using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke execute on function app.obl_texto(jsonb, text, int, boolean) from public, anon, authenticated;

create or replace function app.obl_uuid(p_v jsonb, p_nombre text, p_obligatorio boolean) returns uuid
language plpgsql stable set search_path = ''
as $$
begin
  if p_v is null or jsonb_typeof(p_v) = 'null' then
    if p_obligatorio then
      raise exception 'el campo % es obligatorio', p_nombre using errcode = 'P0001';
    end if;
    return null;
  end if;
  if jsonb_typeof(p_v) <> 'string' or not pg_input_is_valid(p_v #>> '{}', 'uuid') then
    raise exception '% inválido', p_nombre using errcode = 'P0001';
  end if;
  return (p_v #>> '{}')::uuid;
end $$;
revoke execute on function app.obl_uuid(jsonb, text, boolean) from public, anon, authenticated;

create or replace function app.obl_fecha(p_v jsonb, p_nombre text) returns date
language plpgsql stable set search_path = ''
as $$
declare
  v date;
begin
  if p_v is null or jsonb_typeof(p_v) = 'null' then
    return null;
  end if;
  if jsonb_typeof(p_v) <> 'string' or not pg_input_is_valid(p_v #>> '{}', 'date') then
    raise exception '% inválida', p_nombre using errcode = 'P0001';
  end if;
  v := (p_v #>> '{}')::date;
  if not isfinite(v) then
    raise exception '% inválida', p_nombre using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke execute on function app.obl_fecha(jsonb, text) from public, anon, authenticated;

-- Claves desconocidas: error con el nombre, como el resto de las RPC.
create or replace function app.obl_claves(p_datos jsonb, p_permitidas text[], p_que text) returns void
language plpgsql stable set search_path = ''
as $$
declare
  v_k text;
begin
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then
    raise exception 'los datos de % deben ser un objeto', p_que using errcode = 'P0001';
  end if;
  for v_k in select k from jsonb_object_keys(p_datos) k where k <> all (p_permitidas) order by k loop
    raise exception 'clave desconocida %', v_k using errcode = 'P0001';
  end loop;
end $$;
revoke execute on function app.obl_claves(jsonb, text[], text) from public, anon, authenticated;

-- Cuotas: lista de {vencimiento, importe}, o una sola con el vencimiento opcional. Suman el importe de la deuda; con varias, todas llevan
-- vencimiento y no retroceden. Devuelve la lista normalizada [{n, vencimiento, importe}].
create or replace function app.obl_cuotas(p_cuotas jsonb, p_vencimiento jsonb, p_importe numeric) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_res jsonb := '[]'::jsonb;
  v_c jsonb;
  v_n int := 0;
  v_sum numeric := 0;
  v_imp numeric;
  v_ven date;
  v_ant date;
  v_k text;
begin
  if p_cuotas is null or jsonb_typeof(p_cuotas) = 'null' then
    return jsonb_build_array(jsonb_build_object('n', 1, 'vencimiento', app.obl_fecha(p_vencimiento, 'vencimiento'), 'importe', p_importe));
  end if;
  if p_vencimiento is not null and jsonb_typeof(p_vencimiento) <> 'null' then
    raise exception 'indica el vencimiento o las cuotas, no ambos' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_cuotas) <> 'array' or jsonb_array_length(p_cuotas) not between 1 and 120 then
    raise exception 'las cuotas deben ser una lista de 1 a 120' using errcode = 'P0001';
  end if;
  for v_c in select value from jsonb_array_elements(p_cuotas) loop
    v_n := v_n + 1;
    if jsonb_typeof(v_c) <> 'object' then
      raise exception 'cuota %: no es un objeto', v_n using errcode = 'P0001';
    end if;
    for v_k in select k from jsonb_object_keys(v_c) k where k not in ('vencimiento', 'importe') order by k loop
      raise exception 'cuota %: clave desconocida %', v_n, v_k using errcode = 'P0001';
    end loop;
    v_imp := app.num_json(v_c -> 'importe', 'importe de la cuota', 2);
    if v_imp is null or v_imp <= 0 then
      raise exception 'cuota %: el importe debe ser mayor que cero', v_n using errcode = 'P0001';
    end if;
    v_ven := app.obl_fecha(v_c -> 'vencimiento', 'vencimiento');
    if v_ven is null and jsonb_array_length(p_cuotas) > 1 then
      raise exception 'cuota %: con varias cuotas, cada una lleva su vencimiento', v_n using errcode = 'P0001';
    end if;
    if v_ant is not null and v_ven < v_ant then
      raise exception 'cuota %: los vencimientos no pueden retroceder', v_n using errcode = 'P0001';
    end if;
    v_ant := v_ven;
    v_sum := v_sum + v_imp;
    v_res := v_res || jsonb_build_array(jsonb_build_object('n', v_n, 'vencimiento', v_ven, 'importe', v_imp));
  end loop;
  if v_sum <> p_importe then
    raise exception 'las cuotas suman % y la deuda es de %', v_sum, p_importe using errcode = 'P0001';
  end if;
  return v_res;
end $$;
revoke execute on function app.obl_cuotas(jsonb, jsonb, numeric) from public, anon, authenticated;

-- La tasa contable (Bs por USD) se lee solo aquí. Hoy la trae la orden (tc); cuando exista app.tc_del_dia(org, fecha) basta cambiar este cuerpo.
create or replace function app.obl_tasa(p_org uuid, p_fecha date, p_dado numeric) returns numeric
language sql stable security definer set search_path = ''
as $$ select p_dado $$;
revoke execute on function app.obl_tasa(uuid, date, numeric) from public, anon, authenticated;

-- Las series de las deudas se crean solas (como AS): ningún concepto puede usarlas.
create or replace function app.obl_serie(p_org uuid, p_tipo text) returns text
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_serie text := case p_tipo when 'cobrar' then 'CXC' else 'CXP' end;
begin
  insert into app.serie (org_id, codigo, nombre) values (p_org, v_serie, case p_tipo when 'cobrar' then 'Cuentas por cobrar' else 'Cuentas por pagar' end)
  on conflict (org_id, codigo) do nothing;
  return v_serie;
end $$;
revoke execute on function app.obl_serie(uuid, text) from public, anon, authenticated;

-- La respuesta de una orden depende solo de lo que quedó registrado, no del saldo de hoy: repetir la clave devuelve lo mismo, salvo «anulado».
create or replace function app.obl_respuesta(p_org uuid, p_mov uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('obligacion_id', d.id, 'codigo', d.codigo, 'movimiento_id', m.id, 'clase', m.clase, 'importe', m.importe,
           'moneda', d.moneda, 'operacion_id', o.id, 'serie', o.serie, 'numero', o.numero, 'asiento_id', coalesce(m.asiento_id, a.id),
           'asiento_numero', coalesce(a2.numero, a.numero),
           'anulado', exists (select 1 from app.operacion x where x.org_id = m.org_id and x.revierte_a = m.operacion_id)
                      or exists (select 1 from app.asiento x where x.org_id = m.org_id and x.revierte_a = m.asiento_id))
  from app.obligacion_movimiento m
  join app.obligacion d on d.org_id = m.org_id and d.id = m.obligacion_id
  left join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
  left join app.asiento a on a.org_id = o.org_id and a.operacion_id = o.id
  left join app.asiento a2 on a2.org_id = m.org_id and a2.id = m.asiento_id
  where m.org_id = p_org and m.id = p_mov;
$$;
revoke execute on function app.obl_respuesta(uuid, uuid) from public, anon, authenticated;

-- Idempotencia (punto 21): primero el mismo candado que registrar_operacion; después, la clave en el movimiento. Datos distintos con la misma clave
-- son un error; iguales devuelven la respuesta de la primera vez. Sin movimiento no hay respuesta previa (null).
create or replace function app.obl_clave(p_org uuid, p_prefijo text, p_clave text, p_huella text) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_key text := p_prefijo || ':' || p_clave;
  v_m app.obligacion_movimiento;
begin
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || p_org::text || ':' || v_key, 0));
  select * into v_m from app.obligacion_movimiento m where m.org_id = p_org and m.clave = v_key;
  if not found then
    return null;
  end if;
  if v_m.huella <> p_huella or v_m.creado_por is distinct from auth.uid() then
    raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
  end if;
  return app.obl_respuesta(p_org, v_m.id);
end $$;
revoke execute on function app.obl_clave(uuid, text, text, text) from public, anon, authenticated;

-- Contrapartida de un asiento sin efectivo (punto 22): una cuenta común del plan vigente, en Bs. Ni caja, ni cuenta de deuda, ni cuenta con
-- auxiliar, ni inventario (cuenta que una regla acredita por costo). Los ingresos y gastos llevan fondo; las demás cuentas no.
-- Devuelve la línea sin importes: {cuenta, centro_costo?}.
create or replace function app.obl_contrapartida(p_org uuid, p_cuenta text, p_fondo text, p_fecha date) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_c app.cuenta;
begin
  select * into v_c from app.cuenta c where c.org_id = p_org and c.plan_id = app.plan_vigente(p_org, p_fecha) and c.codigo = p_cuenta;
  if not found then
    raise exception 'la cuenta % no existe en el plan de cuentas vigente al %', p_cuenta, p_fecha using errcode = 'P0002';
  end if;
  if not v_c.imputable or not v_c.activa then
    raise exception 'la cuenta % debe ser imputable y estar activa', p_cuenta using errcode = 'P0001';
  end if;
  if v_c.moneda <> 'BOB' then
    raise exception 'la cuenta % es en dólares: la contrapartida va en una cuenta en Bs', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.caja k where k.org_id = p_org and k.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % es de una caja: el efectivo se mueve con un recibo, no con un asiento', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.cuenta_deuda d where d.org_id = p_org and d.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % lleva el saldo por deuda: no sirve de contrapartida', p_cuenta using errcode = 'P0001';
  end if;
  if v_c.requiere_auxiliar then
    raise exception 'la cuenta % exige un auxiliar por persona: no sirve de contrapartida', p_cuenta using errcode = 'P0001';
  end if;
  -- shortcut: no hay una marca de inventario en la cuenta; se reconoce por la regla que la acredita por costo. Cuando exista la marca, usarla.
  if exists (select 1 from app.regla_linea l where l.org_id = p_org and l.importe = 'costo' and l.lado = 'haber' and l.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % es de inventario: el stock se mueve con el kardex', p_cuenta using errcode = 'P0001';
  end if;
  if v_c.clase in ('ingreso', 'gasto') then
    if p_fondo is null then
      raise exception 'la cuenta % es de % y exige fondo: sin él ese importe falta en el informe por fondo', p_cuenta, v_c.clase using errcode = 'P0001';
    end if;
    perform 1 from app.centro_costo f where f.org_id = p_org and f.codigo = p_fondo for share;
    if not found then
      raise exception 'fondo % no encontrado', p_fondo using errcode = 'P0002';
    end if;
    return jsonb_build_object('cuenta', p_cuenta, 'centro_costo', p_fondo);
  end if;
  if p_fondo is not null then
    raise exception 'la cuenta % no es de ingreso ni de gasto: no lleva fondo', p_cuenta using errcode = 'P0001';
  end if;
  return jsonb_build_object('cuenta', p_cuenta);
end $$;
revoke execute on function app.obl_contrapartida(uuid, text, text, date) from public, anon, authenticated;

-- Estado y cuotas, calculados del mayor (nunca guardados). Reparto a las cuotas: la más antigua primero.
-- saldo y aplicado en la moneda de la deuda; saldo_bs es el valor en libros.
create or replace function app.obligacion_resumen(p_org uuid, p_ids uuid[]) returns table (
  id uuid, saldo numeric, saldo_bs numeric, aplicado numeric, anulada boolean, estado text, vence date)
language sql stable security definer set search_path = ''
as $$
  with s as (
    select d.id, d.moneda, d.importe, d.tipo,
           coalesce(sum(case when (l.debe > 0) = (d.tipo = 'cobrar') then l.debe + l.haber else -(l.debe + l.haber) end), 0) as sbs,
           coalesce(sum(case when l.importe_me is null then 0 when (l.debe > 0) = (d.tipo = 'cobrar') then l.importe_me else -l.importe_me end), 0) as sme,
           exists (select 1 from app.obligacion_movimiento m where m.org_id = d.org_id and m.obligacion_id = d.id and m.clase = 'origen'
                     and (exists (select 1 from app.operacion o where o.org_id = m.org_id and o.revierte_a = m.operacion_id)
                          or exists (select 1 from app.asiento a where a.org_id = m.org_id and a.revierte_a = m.asiento_id))) as anulada
    from app.obligacion d
    left join app.asiento_linea l on l.org_id = d.org_id and l.obligacion_id = d.id
    where d.org_id = p_org and (p_ids is null or d.id = any (p_ids))
    group by d.id
  ), t as (
    select s.*, case s.moneda when 'USD' then s.sme else s.sbs end as sal from s
  ), c as (
    select q.obligacion_id as id,
           min(q.vencimiento) filter (where q.pend > 0) as vence
    from (select cu.obligacion_id, cu.vencimiento, cu.importe,
                 cu.importe - least(cu.importe, greatest(0, (t.importe - t.sal) - (sum(cu.importe) over (partition by cu.obligacion_id order by cu.n) - cu.importe))) as pend
          from app.obligacion_cuota cu join t on t.id = cu.obligacion_id where cu.org_id = p_org) q
    group by q.obligacion_id
  )
  select t.id, t.sal, t.sbs, case when t.anulada then 0 else t.importe - t.sal end, t.anulada,
         case when t.anulada then 'anulada' when t.sal = 0 then 'pagada' when t.sal < t.importe then
                case when c.vence < app.hoy(p_org) then 'vencida' else 'parcial' end
              else case when c.vence < app.hoy(p_org) then 'vencida' else 'pendiente' end end,
         c.vence
  from t left join c on c.id = t.id;
$$;
revoke execute on function app.obligacion_resumen(uuid, uuid[]) from public, anon, authenticated;

-- ---------------------------------------------------------------- cuentas de deuda
-- Marcar: la cuenta existe en el plan vigente y no tiene líneas en el libro (más estricto que «con saldo»: una línea vieja sin deuda
-- rompería al revertirla). Desmarcar: sin líneas ni deudas. Las dos toman la clave exclusiva del plan, como guardar_caja.
create or replace function public.marcar_cuenta_deuda(p_cuenta text, p_tipo text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.cuenta;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_cuenta is null or p_cuenta !~ '^[0-9]+$' or length(p_cuenta) not in (1, 2, 3, 5, 7) or p_tipo is null or p_tipo not in ('cobrar', 'pagar') then
    raise exception 'cuenta de deuda inválida: código de cuenta y tipo (cobrar o pagar) requeridos' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and c.codigo = p_cuenta;
  if not found then
    raise exception 'la cuenta % no existe en el plan de cuentas vigente', p_cuenta using errcode = 'P0002';
  end if;
  if not v_c.imputable or not v_c.activa then
    raise exception 'la cuenta % debe ser imputable y estar activa', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % ya está marcada como cuenta de deudas', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % es de una caja: no puede llevar deudas', p_cuenta using errcode = 'P0001';
  end if;
  if app.cuenta_con_lineas(v_org, p_cuenta) then
    raise exception 'la cuenta % ya tiene líneas en el libro sin deuda: no se marca', p_cuenta using errcode = 'P0001';
  end if;
  -- Una regla viva (la de hoy o una programada) o una retención ya registrada escribirían en ella sin deuda.
  if exists (select 1 from app.regla_contable q join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id
             where q.org_id = v_org and l.cuenta_codigo = p_cuenta and q.reemplazada_en is null
               and app.regla_sin_sucesora(q.org_id, q.concepto_id, q.sentido, q.moneda, q.vigente_desde, app.hoy(v_org))) then
    raise exception 'la cuenta % la usa una regla contable: cambia la regla antes de marcarla', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion_retencion x where x.org_id = v_org and x.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % la usa una retención: no se marca', p_cuenta using errcode = 'P0001';
  end if;
  insert into app.cuenta_deuda (org_id, cuenta_codigo, tipo) values (v_org, p_cuenta, p_tipo) returning id into v_id;
  return v_id;
end $$;

create or replace function public.desmarcar_cuenta_deuda(p_cuenta text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  perform 1 from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = p_cuenta for update;
  if not found then
    raise exception 'la cuenta % no está marcada como cuenta de deudas', p_cuenta using errcode = 'P0002';
  end if;
  if app.cuenta_con_lineas(v_org, p_cuenta) then
    raise exception 'la cuenta % ya tiene líneas en el libro: no se desmarca', p_cuenta using errcode = 'P0001';
  end if;
  delete from app.cuenta_deuda where org_id = v_org and cuenta_codigo = p_cuenta;
end $$;

create or replace view public.v_cuentas_deuda with (security_invoker = true) as
  select d.cuenta_codigo, d.tipo, c.nombre, c.moneda, d.created_at
  from app.cuenta_deuda d
  join app.org o on o.id = d.org_id
  -- sin app.plan_vigente ni app.hoy: la vista corre con el rol del usuario y esas funciones no se le conceden
  left join app.cuenta c on c.org_id = d.org_id and c.codigo = d.cuenta_codigo
    and c.plan_id = (select p.id from app.plan_cuentas p where p.org_id = d.org_id and p.vigente_desde <= (now() at time zone o.zona_horaria)::date
                     order by p.vigente_desde desc limit 1);

-- ---------------------------------------------------------------- crear una deuda con efectivo
-- p_datos: {tipo, persona_id, vehiculo_id?, cuenta, caja, importe, tc?, tasa_pactada?, descripcion, respaldo?, vencimiento? | cuotas?}. La fecha es siempre hoy: mueve la caja.
-- cobrar = préstamo o anticipo entregado (sale de la caja, concepto con uso deuda_salida); pagar = préstamo recibido (entra, uso deuda_entrada).
-- La moneda de la deuda es la de la caja; en USD exige tc (la tasa contable del día).
-- Devuelve {obligacion_id, codigo, movimiento_id, clase, importe, moneda, operacion_id, serie, numero, asiento_id, asiento_numero}.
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
  v_tc := app.obl_tasa(v_org, v_hoy, v_tc);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if v_caja.tipo <> 'ingresos' then
    raise exception 'las deudas se mueven con una caja de ingresos' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_caja.id for update;
  if v_caja.moneda = 'USD' and v_tc is null then
    raise exception 'una deuda en dólares exige la tasa contable del día (tc)' using errcode = 'P0001';
  end if;
  if v_caja.moneda = 'BOB' and (v_tc is not null or v_tasa is not null) then
    raise exception 'tc y tasa_pactada solo van en una deuda en dólares' using errcode = 'P0001';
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

-- ---------------------------------------------------------------- crear una deuda sin efectivo
-- p_datos: {tipo, persona_id, vehiculo_id?, cuenta, contrapartida: {cuenta, fondo?}, moneda, importe, fecha?, tc?, tasa_pactada?, descripcion,
-- respaldo?, vencimiento? | cuotas?}. cobrar: Debe la deuda, Haber la contrapartida (deuda reconocida, o anterior al sistema contra una cuenta
-- patrimonial); pagar: Debe la contrapartida (gasto o activo), Haber la deuda (compra o servicio a crédito).
-- En USD, tc es la tasa contable de la fecha. La contrapartida es siempre una cuenta en Bs.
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
  if v_moneda = 'USD' and v_tc is null then
    raise exception 'una deuda en dólares exige la tasa contable de la fecha (tc)' using errcode = 'P0001';
  end if;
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
  v_tc := app.obl_tasa(v_org, v_fecha, v_tc);
  if v_fecha > v_hoy then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, v_fecha);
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

-- ---------------------------------------------------------------- cobrar o pagar una deuda
-- p_datos: {obligacion_id, caja, importe, tc?, tc_real?, a_nombre_de?, glosa?}. cobrar la deuda = entra efectivo; pagarla = sale.
-- importe es lo que mueve la caja, en la moneda de la caja. Mismas monedas: baja la deuda en ese importe; en USD exige tc. Deuda por cobrar en
-- USD cobrada con una caja en Bs: exige tc_real (la tasa usada) y los dólares son importe ÷ tc_real; si eso cubre el saldo dentro del redondeo
-- de la tasa, se aplica todo el saldo («saldar», punto 13). La fecha es hoy; la diferencia contra el valor en libros la arma la regla.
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
  v_tc := app.obl_tasa(v_org, v_hoy, v_tc);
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
    if v_caja.moneda = 'USD' and v_tc is null then
      raise exception 'una operación en dólares exige la tasa contable del día (tc)' using errcode = 'P0001';
    end if;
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

-- ---------------------------------------------------------------- rendir o condonar (sin efectivo)
-- p_datos: {obligacion_id, clase: rendicion|condonacion, glosa?, lineas: [{cuenta, fondo?, importe, comprobante}]}. Los importes van en la moneda
-- de la deuda y suman a lo sumo el saldo. Por cobrar: Debe cada contrapartida (el gasto rendido o lo condonado), Haber la deuda. Por pagar: Debe la
-- deuda, Haber cada contrapartida (condonación recibida). Una deuda en USD baja a su valor en libros y los Bs se reparten entre las líneas por mayor
-- resto. Lo gastado de más es un egreso aparte; lo que sobra se cobra con cobrar_pagar_obligacion.
create or replace function public.rendir_condonar_obligacion(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_idd uuid;
  v_d app.obligacion;
  v_clase text;
  v_glosa text;
  v_ls jsonb := '[]'::jsonb;
  v_l jsonb;
  v_n int := 0;
  v_k text;
  v_imp numeric;
  v_total numeric := 0;
  v_huella text;
  v_res jsonb;
  v_key text;
  v_hoy date;
  v_s record;
  v_bs numeric;
  v_alloc jsonb;
  v_lineas jsonb := '[]'::jsonb;
  v_contra jsonb;
  v_asi uuid;
  v_mov uuid;
  v_comp text;
begin
  perform app.exigir_rol('CON');
  perform app.obl_claves(p_datos, array['obligacion_id', 'clase', 'glosa', 'lineas'], 'la rendición');
  v_idd := app.obl_uuid(p_datos -> 'obligacion_id', 'obligacion_id', true);
  v_clase := p_datos ->> 'clase';
  if jsonb_typeof(p_datos -> 'clase') is distinct from 'string' or v_clase not in ('rendicion', 'condonacion') then
    raise exception 'clase debe ser rendicion o condonacion' using errcode = 'P0001';
  end if;
  v_glosa := app.obl_texto(p_datos -> 'glosa', 'la glosa', 400, false);
  if jsonb_typeof(p_datos -> 'lineas') is distinct from 'array' or jsonb_array_length(p_datos -> 'lineas') not between 1 and 50 then
    raise exception 'lineas debe ser una lista de 1 a 50' using errcode = 'P0001';
  end if;
  for v_l in select value from jsonb_array_elements(p_datos -> 'lineas') loop
    v_n := v_n + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception 'línea %: no es un objeto', v_n using errcode = 'P0001';
    end if;
    for v_k in select k from jsonb_object_keys(v_l) k where k not in ('cuenta', 'fondo', 'importe', 'comprobante') order by k loop
      raise exception 'línea %: clave desconocida %', v_n, v_k using errcode = 'P0001';
    end loop;
    v_imp := app.num_json(v_l -> 'importe', 'importe', 2);
    if v_imp is null or v_imp <= 0 then
      raise exception 'línea %: el importe debe ser mayor que cero', v_n using errcode = 'P0001';
    end if;
    v_total := v_total + v_imp;
    v_ls := v_ls || jsonb_build_array(jsonb_build_object('n', v_n, 'cuenta', app.obl_texto(v_l -> 'cuenta', 'la cuenta', 20, true),
      'fondo', app.obl_texto(v_l -> 'fondo', 'el fondo', 50, false), 'importe', v_imp,
      'comprobante', app.obl_texto(v_l -> 'comprobante', 'el comprobante', 200, true)));
  end loop;

  v_huella := md5('rendir_condonar_obligacion:' || p_datos::text);
  v_res := app.obl_clave(v_org, 'rend', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_key := 'rend:' || p_clave;

  -- 1) plan (compartido) 2) periodo 3) deuda 4) fondos 5) AS
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;
  if not found then
    raise exception 'deuda no encontrada' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.obligacion_resumen(v_org, array[v_idd]) r where r.anulada) then
    raise exception 'la deuda % está anulada', v_d.codigo using errcode = 'P0001';
  end if;
  if v_clase = 'rendicion' and v_d.tipo <> 'cobrar' then
    raise exception 'la rendición es de dinero entregado (deudas por cobrar): una deuda por pagar solo admite condonación' using errcode = 'P0001';
  end if;
  select * into v_s from app.obligacion_saldo(v_org, v_idd);
  if v_total > (case v_d.moneda when 'USD' then v_s.me else v_s.bs end) then
    raise exception 'las líneas suman % y la deuda % solo tiene % por rendir: lo de más es un egreso aparte', v_total, v_d.codigo,
      (case v_d.moneda when 'USD' then v_s.me else v_s.bs end) using errcode = 'P0001';
  end if;

  -- Valor en libros que baja la deuda, y su reparto entre las líneas (mayor resto, a centavos).
  v_bs := case when v_d.moneda = 'BOB' then v_total
               when v_total = v_s.me then v_s.bs
               else round(v_s.bs * v_total / v_s.me, 2) end;
  if v_bs <= 0 then
    raise exception 'el importe es demasiado pequeño para bajar la deuda' using errcode = 'P0001';
  end if;
  select jsonb_agg(jsonb_build_object('n', r.n, 'bs', (r.c + case when r.rk <= r.resto then 1 else 0 end) / 100.0) order by r.n) into v_alloc
  from (select f.n, f.c, f.fr, row_number() over (order by f.fr desc, f.n) as rk, (round(v_bs * 100) - sum(f.c) over ())::int as resto
        from (select (x ->> 'n')::int as n, floor(v_bs * (x ->> 'importe')::numeric / v_total * 100) as c,
                     (v_bs * (x ->> 'importe')::numeric / v_total * 100) - floor(v_bs * (x ->> 'importe')::numeric / v_total * 100) as fr
              from jsonb_array_elements(v_ls) x) f) r;

  for v_l in select value from jsonb_array_elements(v_ls) loop
    v_contra := app.obl_contrapartida(v_org, v_l ->> 'cuenta', v_l ->> 'fondo', v_hoy);
    v_comp := v_l ->> 'comprobante';
    v_lineas := v_lineas || jsonb_build_array(v_contra || jsonb_build_object('glosa', v_comp)
      || case when v_d.tipo = 'cobrar' then jsonb_build_object('debe', (select (a ->> 'bs')::numeric from jsonb_array_elements(v_alloc) a where (a ->> 'n') = (v_l ->> 'n')))
              else jsonb_build_object('haber', (select (a ->> 'bs')::numeric from jsonb_array_elements(v_alloc) a where (a ->> 'n') = (v_l ->> 'n'))) end);
  end loop;
  v_lineas := v_lineas || jsonb_build_array(jsonb_build_object('cuenta', v_d.cuenta_codigo, 'persona_id', v_d.persona_id, 'obligacion_id', v_d.id, 'glosa', v_d.codigo)
    || case when v_d.tipo = 'cobrar' then jsonb_build_object('haber', v_bs) else jsonb_build_object('debe', v_bs) end
    || case when v_d.moneda = 'USD' then jsonb_build_object('importe_me', v_total, 'tc', round(v_bs / v_total, 6)) else '{}'::jsonb end);
  v_asi := app.crear_asiento(v_hoy, 'ajuste',
    left((case v_clase when 'rendicion' then 'Rendición de ' else 'Condonación de ' end) || v_d.codigo || coalesce(' ' || v_glosa, ''), 500), v_lineas);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  values (v_org, v_idd, 'aplicacion', v_asi, v_total, v_key, v_huella) returning id into v_mov;
  return app.obl_respuesta(v_org, v_mov);
end $$;

-- ---------------------------------------------------------------- anular un asiento sin efectivo
-- Solo asientos de ajuste ligados a una sola deuda (los de la apertura o con varias deudas se corrigen con un movimiento). CON el mismo día
-- del asiento, ADM cualquier fecha; la reversión es de hoy. El origen no se anula con pagos vigentes. Los movimientos con efectivo se anulan
-- con anular_recibos. Devuelve {asiento_id, revierte_a, obligacion_id}.
create or replace function public.anular_asiento_obligacion(p_asiento_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_a app.asiento;
  v_hoy date;
  v_m app.obligacion_movimiento;
  v_n int;
  v_d app.obligacion;
  v_s record;
  v_motivo text;
  v_rev uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_asiento_id is null then
    raise exception 'el asiento es obligatorio' using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if length(v_motivo) < 5 then
    raise exception 'el motivo debe explicar la anulación (mínimo 5 caracteres)' using errcode = 'P0001';
  end if;
  -- 1) plan (compartido) 2) periodo de hoy 3) deuda
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_a from app.asiento a where a.org_id = v_org and a.id = p_asiento_id;
  if not found then
    raise exception 'asiento no encontrado' using errcode = 'P0002';
  end if;
  select count(*) into v_n from app.obligacion_movimiento m where m.org_id = v_org and m.asiento_id = p_asiento_id;
  if v_n = 0 or v_a.operacion_id is not null then
    raise exception 'este asiento no es un movimiento sin efectivo de una deuda: los recibos se anulan con anular_recibos' using errcode = 'P0001';
  end if;
  if v_a.tipo <> 'ajuste' or v_n <> 1 then
    raise exception 'el asiento de apertura o de varias deudas no se anula: corrígelo con un movimiento en la deuda' using errcode = 'P0001';
  end if;
  select * into v_m from app.obligacion_movimiento m where m.org_id = v_org and m.asiento_id = p_asiento_id;
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_m.obligacion_id for update;
  if exists (select 1 from app.asiento r where r.org_id = v_org and r.revierte_a = p_asiento_id) then
    raise exception 'el asiento ya está anulado' using errcode = 'P0001';
  end if;
  if app.rol_actual() = 'CON' and v_a.fecha <> v_hoy then
    raise exception 'solo el administrador anula un asiento de otro día' using errcode = '42501';
  end if;
  if v_m.clase = 'origen' then
    select * into v_s from app.obligacion_saldo(v_org, v_d.id);
    if (case v_d.moneda when 'USD' then v_s.me else v_s.bs end) is distinct from (case v_d.moneda when 'USD' then v_d.importe else v_s.bs end)
       or v_s.bs <> (select coalesce(sum(case when (l.debe > 0) = (v_d.tipo = 'cobrar') then l.debe + l.haber else -(l.debe + l.haber) end), 0)
                     from app.asiento_linea l where l.org_id = v_org and l.asiento_id = p_asiento_id and l.obligacion_id = v_d.id) then
      raise exception 'la deuda % tiene pagos o movimientos vigentes: anúlalos antes que su origen', v_d.codigo using errcode = 'P0001';
    end if;
  end if;
  v_rev := app.revertir_asiento(p_asiento_id, v_hoy, 'Anulación: ' || v_motivo);
  return jsonb_build_object('asiento_id', v_rev, 'revierte_a', p_asiento_id, 'obligacion_id', v_d.id);
end $$;

-- ---------------------------------------------------------------- consultas
-- p_filtros: {tipo?, persona_id?, vehiculo_id?, estado?}. Devuelve {filas: [...], totales: [{tipo, moneda, cantidad, importe, saldo, saldo_bs}]}.
-- Los totales van por tipo y moneda, nunca sumados entre monedas, y no cuentan las deudas anuladas. Un solo jsonb: puede pasar de 1000 filas.
create or replace function public.lista_obligaciones(p_filtros jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_tipo text;
  v_pers uuid;
  v_veh uuid;
  v_estado text;
  v_filas jsonb;
  v_tot jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(coalesce(p_filtros, '{}'), array['tipo', 'persona_id', 'vehiculo_id', 'estado'], 'los filtros');
  v_tipo := p_filtros ->> 'tipo';
  if v_tipo is not null and v_tipo not in ('cobrar', 'pagar') then
    raise exception 'tipo debe ser cobrar o pagar' using errcode = 'P0001';
  end if;
  v_estado := p_filtros ->> 'estado';
  if v_estado is not null and v_estado not in ('pendiente', 'parcial', 'pagada', 'anulada', 'vencida') then
    raise exception 'estado inválido: pendiente, parcial, pagada, anulada o vencida' using errcode = 'P0001';
  end if;
  v_pers := app.obl_uuid(p_filtros -> 'persona_id', 'persona_id', false);
  v_veh := app.obl_uuid(p_filtros -> 'vehiculo_id', 'vehiculo_id', false);

  with ids as (
    select d.id from app.obligacion d
    where d.org_id = v_org and (v_tipo is null or d.tipo = v_tipo) and (v_pers is null or d.persona_id = v_pers) and (v_veh is null or d.vehiculo_id = v_veh)
  ), r as (
    select * from app.obligacion_resumen(v_org, (select coalesce(array_agg(ids.id), '{}') from ids))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'codigo', d.codigo, 'tipo', d.tipo, 'persona_id', d.persona_id, 'persona', p.nombre, 'vehiculo_id', d.vehiculo_id,
           'vehiculo', v.codigo, 'cuenta', d.cuenta_codigo, 'moneda', d.moneda, 'importe', d.importe, 'fecha', d.fecha, 'descripcion', d.descripcion,
           'saldo', r.saldo, 'saldo_bs', r.saldo_bs, 'aplicado', r.aplicado, 'estado', r.estado, 'vence', r.vence)
         order by d.fecha desc, d.codigo desc), '[]')
  into v_filas
  from r
  join app.obligacion d on d.org_id = v_org and d.id = r.id
  join app.persona p on p.org_id = d.org_id and p.id = d.persona_id
  left join app.vehiculo v on v.org_id = d.org_id and v.id = d.vehiculo_id
  where v_estado is null or r.estado = v_estado;

  select coalesce(jsonb_agg(t order by t.tipo, t.moneda), '[]') into v_tot
  from (select x ->> 'tipo' as tipo, x ->> 'moneda' as moneda, count(*) as cantidad, sum((x ->> 'importe')::numeric) as importe,
               sum((x ->> 'saldo')::numeric) as saldo, sum((x ->> 'saldo_bs')::numeric) as saldo_bs
        from jsonb_array_elements(v_filas) x where x ->> 'estado' <> 'anulada' group by 1, 2) t;
  return jsonb_build_object('filas', v_filas, 'totales', v_tot);
end $$;

-- Ficha: datos, cuotas con su reparto, movimientos con su recibo o asiento, y el estado. saldo y aplicado en la moneda de la deuda; saldo_bs es el
-- valor en libros. Una deuda de otra organización no existe para quien consulta.
create or replace function public.ficha_obligacion(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_d app.obligacion;
  v_r record;
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = p_id;
  if not found then
    raise exception 'deuda no encontrada' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy(v_org);
  select * into v_r from app.obligacion_resumen(v_org, array[p_id]);
  return jsonb_build_object(
    'id', v_d.id, 'codigo', v_d.codigo, 'tipo', v_d.tipo, 'persona_id', v_d.persona_id,
    'persona', (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_d.persona_id),
    'vehiculo_id', v_d.vehiculo_id, 'vehiculo', (select v.codigo from app.vehiculo v where v.org_id = v_org and v.id = v_d.vehiculo_id),
    'cuenta', v_d.cuenta_codigo, 'moneda', v_d.moneda, 'importe', v_d.importe, 'tasa_pactada', v_d.tasa_pactada, 'fecha', v_d.fecha,
    'descripcion', v_d.descripcion, 'respaldo', v_d.respaldo, 'estado', v_r.estado, 'saldo', v_r.saldo, 'saldo_bs', v_r.saldo_bs, 'aplicado', v_r.aplicado,
    'vence', v_r.vence,
    'cuotas', (select coalesce(jsonb_agg(jsonb_build_object('n', q.n, 'vencimiento', q.vencimiento, 'importe', q.importe, 'aplicado', q.ap,
                                                            'pendiente', q.importe - q.ap, 'vencida', q.importe - q.ap > 0 and q.vencimiento < v_hoy) order by q.n), '[]')
               from (select c.n, c.vencimiento, c.importe,
                            case when v_r.anulada then 0 else greatest(0, least(c.importe, v_r.aplicado - (sum(c.importe) over (order by c.n) - c.importe))) end as ap
                     from app.obligacion_cuota c where c.org_id = v_org and c.obligacion_id = p_id) q),
    'movimientos', (select coalesce(jsonb_agg(jsonb_build_object(
                      'id', m.id, 'clase', m.clase, 'importe', m.importe, 'fecha', coalesce(o.fecha, a2.fecha), 'created_at', m.created_at,
                      'operacion_id', o.id, 'serie', o.serie, 'numero', o.numero, 'asiento_id', coalesce(a.id, a2.id), 'asiento_numero', coalesce(a.numero, a2.numero),
                      'anulado', exists (select 1 from app.operacion x where x.org_id = m.org_id and x.revierte_a = m.operacion_id)
                                 or exists (select 1 from app.asiento x where x.org_id = m.org_id and x.revierte_a = m.asiento_id),
                      'creado_por', (select u.email from auth.users u where u.id = m.creado_por)::text) order by m.created_at, m.clase desc), '[]')
                    from app.obligacion_movimiento m
                    left join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
                    left join app.asiento a on a.org_id = o.org_id and a.operacion_id = o.id
                    left join app.asiento a2 on a2.org_id = m.org_id and a2.id = m.asiento_id
                    where m.org_id = v_org and m.obligacion_id = p_id));
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function
  public.marcar_cuenta_deuda(text, text), public.desmarcar_cuenta_deuda(text),
  public.crear_obligacion_efectivo(text, jsonb), public.crear_obligacion_sin_efectivo(text, jsonb), public.cobrar_pagar_obligacion(text, jsonb),
  public.rendir_condonar_obligacion(text, jsonb), public.anular_asiento_obligacion(uuid, text), public.lista_obligaciones(jsonb), public.ficha_obligacion(uuid)
from public, anon;
grant execute on function
  public.marcar_cuenta_deuda(text, text), public.desmarcar_cuenta_deuda(text),
  public.crear_obligacion_efectivo(text, jsonb), public.crear_obligacion_sin_efectivo(text, jsonb), public.cobrar_pagar_obligacion(text, jsonb),
  public.rendir_condonar_obligacion(text, jsonb), public.anular_asiento_obligacion(uuid, text), public.lista_obligaciones(jsonb), public.ficha_obligacion(uuid)
to authenticated;
revoke all on public.v_cuentas_deuda from public, anon, authenticated;
grant select on public.v_cuentas_deuda to authenticated;
