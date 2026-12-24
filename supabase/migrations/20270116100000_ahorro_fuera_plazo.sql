-- AHO-05 / SIS-164: ahorro fuera de plazo. La recepción ordinaria cierra el 30 de noviembre y se reanuda
-- en la semana 1 de la gestión nueva. Desde la gestión 2027 (primera del sistema), después de esa fecha
-- solo la contadora (CON) puede registrar el ahorro, con motivo y autorización guardados.

-- ---------------------------------------------------------------- recepción del ahorro
-- La regla rige desde la gestión 2027. La gestión 2026 es anterior a la entrega y no se bloquea.
create function app.ahorro_fuera_plazo(p_org uuid, p_fecha date) returns boolean
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_g int;
begin
  if p_fecha is null then
    return true;
  end if;
  select s.gestion into v_g from app.semana_operativa(p_org, p_fecha) s;
  if v_g is null or v_g < 2027 then
    return false;
  end if;
  return p_fecha > make_date(v_g, 11, 30);
end $$;
revoke execute on function app.ahorro_fuera_plazo(uuid, date) from public, anon, authenticated;

-- Autorización de la contadora para un ahorro fuera de plazo. Una operación tiene a lo sumo una.
create table app.ahorro_autorizacion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  operacion_id uuid not null,
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 300
    and motivo !~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]'),
  autorizado_por uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, operacion_id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
comment on table app.ahorro_autorizacion is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Autorización de ahorro fuera de plazo","registro":["operacion_id"]}';

create trigger inmutable before update or delete on app.ahorro_autorizacion for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.ahorro_autorizacion for each statement execute function app.libro_inmutable();
alter table app.ahorro_autorizacion enable always trigger inmutable;
alter table app.ahorro_autorizacion enable always trigger inmutable_truncar;
select app.auditar_tabla('app.ahorro_autorizacion');

alter table app.ahorro_autorizacion enable row level security;
grant select on app.ahorro_autorizacion to authenticated;
create policy ahorro_autorizacion_select on app.ahorro_autorizacion for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- Toda entrada a una caja de ahorro fuera de plazo debe venir de registrar_ahorro con motivo y ser de CON.
-- El cobro de hojas (grupo_id no nulo) no puede agregar ahorro fuera de plazo: se registra aparte desde Ahorros.
create function app.ahorro_fuera_plazo_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_caja app.caja;
  v_rol app.rol;
  v_motivo text;
begin
  select * into v_caja from app.caja k where k.org_id = new.org_id and k.id = new.caja_id;
  if not found or v_caja.tipo <> 'ahorro' or new.sentido <> 'entrada' or new.caja_destino_id is not null then
    return new;
  end if;
  if not app.ahorro_fuera_plazo(new.org_id, new.fecha) then
    return new;
  end if;
  v_rol := app.rol_actual();
  if v_rol is distinct from 'CON' then
    raise exception 'La recepción ordinaria de ahorros cerró el 30 de noviembre. Solo la contadora puede registrar un ahorro fuera de plazo, con motivo, desde Ahorros.' using errcode = 'P0001';
  end if;
  if new.grupo_id is not null then
    raise exception 'La recepción ordinaria de ahorros cerró el 30 de noviembre. El ahorro fuera de plazo se registra aparte, desde Ahorros y con autorización de la contadora.' using errcode = 'P0001';
  end if;
  v_motivo := nullif(btrim(current_setting('app.ahorro_motivo', true)), '');
  if v_motivo is null or length(v_motivo) < 3 then
    raise exception 'Escribe el motivo de la autorización del ahorro fuera de plazo (al menos 3 letras).' using errcode = 'P0001';
  end if;
  if length(v_motivo) > 300 or v_motivo ~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception 'El motivo del ahorro fuera de plazo contiene caracteres no permitidos o pasa de 300 caracteres.' using errcode = 'P0001';
  end if;
  insert into app.ahorro_autorizacion (org_id, operacion_id, motivo, autorizado_por)
  values (new.org_id, new.id, v_motivo, auth.uid());
  return new;
end $$;
revoke execute on function app.ahorro_fuera_plazo_validar() from public, anon, authenticated;
create trigger operacion_ahorro_autorizacion after insert on app.operacion for each row execute function app.ahorro_fuera_plazo_validar();
alter table app.operacion enable always trigger operacion_ahorro_autorizacion;

-- Estado para las pantallas: abierta = recepción ordinaria disponible; reanuda = lunes de la semana 1 siguiente.
create function public.ahorro_recepcion() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_fuera boolean;
  v_g int;
  v_reanuda date;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_hoy := app.hoy(v_org);
  select s.gestion into v_g from app.semana_operativa(v_org, v_hoy) s;
  v_fuera := app.ahorro_fuera_plazo(v_org, v_hoy);
  if v_fuera then
    v_reanuda := app.inicio_gestion(v_org, extract(year from v_hoy)::int + 1);
  end if;
  return jsonb_build_object('abierta', not v_fuera, 'fecha', v_hoy, 'gestion', v_g, 'reanuda', v_reanuda);
end $$;
revoke execute on function public.ahorro_recepcion() from public, anon;
grant execute on function public.ahorro_recepcion() to authenticated;

-- ---------------------------------------------------------------- registrar_ahorro con motivo
-- Misma función que AHO-01, con dos cambios: acepta motivo (solo se exige fuera de plazo) y valida la
-- autorización antes de registrar. La operación se escribe igual y el recibo sigue saliendo por AH.
create or replace function public.registrar_ahorro(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_perm text[] := array['persona_id', 'vehiculo_id', 'importe', 'moneda', 'motivo'];
  v_k text;
  v_key text;
  v_importe numeric;
  v_moneda text;
  v_pers uuid;
  v_veh uuid;
  v_motivo text;
  v_motivo_prev text;
  v_fuera boolean;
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
  perform app.exigir_rol('CON', 'ADM', 'AUX', 'SEC');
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
  if p_datos ? 'motivo' and jsonb_typeof(p_datos -> 'motivo') <> 'null' then
    if jsonb_typeof(p_datos -> 'motivo') <> 'string' then
      raise exception 'motivo inválido.' using errcode = 'P0001';
    end if;
    v_motivo := nullif(btrim(p_datos ->> 'motivo'), '');
    if v_motivo is not null and (length(v_motivo) > 300
       or v_motivo ~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]') then
      raise exception 'El motivo contiene caracteres no permitidos o pasa de 300 caracteres.' using errcode = 'P0001';
    end if;
  end if;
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
    select a.motivo into v_motivo_prev from app.ahorro_autorizacion a where a.org_id = v_org and a.operacion_id = v_prev.id;
    if v_prev.creado_por is distinct from auth.uid() or v_prev.persona_id is distinct from v_pers or v_prev.vehiculo_id is distinct from v_veh
       or v_prev.total <> v_importe or v_prev.moneda <> v_moneda or v_prev.caja_destino_id is not null
       or coalesce(v_motivo_prev, '') is distinct from coalesce(v_motivo, '') then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    return jsonb_build_object('operacion_id', v_prev.id, 'serie', v_prev.serie, 'numero', v_prev.numero, 'total', v_prev.total, 'moneda', v_prev.moneda,
      'anulado', exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = v_prev.id));
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja (la bloquea registrar_operacion)
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  v_fuera := app.ahorro_fuera_plazo(v_org, v_hoy);
  if v_fuera then
    if v_rol is distinct from 'CON' then
      raise exception 'La recepción ordinaria de ahorros cerró el 30 de noviembre. Solo la contadora puede registrar un ahorro fuera de plazo, con motivo.' using errcode = 'P0001';
    end if;
    if v_motivo is null or length(v_motivo) < 3 then
      raise exception 'Escribe el motivo de la autorización del ahorro fuera de plazo (al menos 3 letras).' using errcode = 'P0001';
    end if;
    perform set_config('app.ahorro_motivo', v_motivo, true);
  else
    perform set_config('app.ahorro_motivo', '', true);
  end if;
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
  if v_rol not in ('AUX', 'SEC') and not (v_rol = any (v_conc.roles_habilitados)) then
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
