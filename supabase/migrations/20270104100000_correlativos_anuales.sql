-- NUM-01 / RF-02.03: los correlativos empiezan en 1 cada 1 de enero (CEO, 21-dic). El año es el de la FECHA DEL DOCUMENTO.
-- La identidad de un comprobante pasa a ser serie + año + número. CXC y CXP no se reinician: identifican deudas de varios años.
-- Plan: docs/plan-correlativos-anuales.md.

-- ================================================================ contador por año
-- app.serie guarda el contador del último año usado; los años ya pasados quedan en app.serie_anio (siempre menores que app.serie.anio).
-- El año por defecto solo importa en una serie con número inicial: «vale para el año en que se fija».
alter table app.serie
  add column anio int not null default (extract(year from (now() at time zone 'America/La_Paz'))),
  add column anual boolean not null generated always as (codigo not in ('CXC', 'CXP')) stored;

create table app.serie_anio (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null,
  codigo text not null,
  anio int not null,
  ultimo bigint not null check (ultimo >= 0),
  unique (org_id, codigo, anio),
  foreign key (org_id, codigo) references app.serie (org_id, codigo) on update cascade
);
alter table app.serie_anio enable row level security;
grant select on app.serie_anio to authenticated;
create policy serie_anio_select on app.serie_anio for select to authenticated
  using (org_id = (select app.org_actual()));

-- Datos ya cargados: cada año con documentos recibe como contador su número más alto. Ningún documento se renumera.
-- Va antes de auditar app.serie_anio: el relleno no entra en la bitácora (sí los contadores de app.serie que cambien).
with docs as (
  select org_id, codigo, anio, max(numero) as ultimo
  from (select org_id, serie as codigo, extract(year from fecha)::int as anio, numero from app.operacion
        union all
        select org_id, 'AS', extract(year from fecha)::int, numero from app.asiento) d
  where codigo not in ('CXC', 'CXP')
  group by org_id, codigo, anio
), ult as (
  select org_id, codigo, max(anio) as anio, max(ultimo) as tope from docs group by org_id, codigo
), pasados as (
  insert into app.serie_anio (org_id, codigo, anio, ultimo)
  select d.org_id, d.codigo, d.anio, d.ultimo from docs d join ult u using (org_id, codigo) where d.anio < u.anio
)
update app.serie s
-- Un contador por encima de todo documento (subido a mano) se respeta.
set anio = u.anio, ultimo = case when s.ultimo > u.tope then s.ultimo else d.ultimo end
from ult u join docs d using (org_id, codigo, anio)
where s.org_id = u.org_id and s.codigo = u.codigo;

comment on table app.serie_anio is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Contador de un año anterior","registro":["codigo","anio"]}';
select app.auditar_tabla('app.serie_anio');
-- Igual que en app.serie: el avance exacto (un documento de un año pasado) no se audita; cualquier otro cambio sí.
drop trigger auditar_upd on app.serie_anio;
create trigger auditar_upd after update on app.serie_anio for each row
  when (old.* is distinct from new.* and not (new.ultimo = old.ultimo + 1
        and (to_jsonb(old) - 'ultimo') = (to_jsonb(new) - 'ultimo')))
  execute function app.auditar('org_id');
alter table app.serie_anio enable always trigger auditar_upd;

-- El cambio de año de app.serie tampoco se audita: deja UNA fila, la del contador archivado. Solo se calla si ese archivo existe
-- (insertarlo se audita), así un reinicio hecho a mano sin archivar queda en la bitácora.
-- Tampoco el primer número de una serie sin usar ni inicial, aunque su año no sea el del alta: es un cobro, no un cambio. Con algún contador
-- archivado siguiente_numero ya no adopta otro año, así que ese cambio solo puede ser a mano y sí se audita.
create function app.serie_archivada(p app.serie) returns boolean
language sql set search_path = ''
as $$
  select exists (select 1 from app.serie_anio a where a.org_id = p.org_id and a.codigo = p.codigo and a.anio = p.anio and a.ultimo = p.ultimo)
$$;
revoke execute on function app.serie_archivada(app.serie) from public, anon, authenticated;
create function app.serie_con_archivo(p app.serie) returns boolean
language sql set search_path = ''
as $$
  select exists (select 1 from app.serie_anio a where a.org_id = p.org_id and a.codigo = p.codigo)
$$;
revoke execute on function app.serie_con_archivo(app.serie) from public, anon, authenticated;
drop trigger auditar_upd on app.serie;
create trigger auditar_upd after update on app.serie for each row
  when (old.* is distinct from new.* and not (new.usada
        and (to_jsonb(old) - 'ultimo' - 'usada' - 'anio') = (to_jsonb(new) - 'ultimo' - 'usada' - 'anio')
        and ((new.anio = old.anio and new.ultimo = old.ultimo + 1)
             or (not old.usada and old.ultimo = 0 and new.ultimo = 1 and not app.serie_con_archivo(old))
             or (new.anio > old.anio and new.ultimo = 1 and app.serie_archivada(old)))))
  execute function app.auditar('org_id');
alter table app.serie enable always trigger auditar_upd;

-- ================================================================ unicidad: serie + año + número
-- Primero el índice nuevo y después se quita el anterior: en ningún momento queda sin protección. Conservan el nombre.
create unique index operacion_numero_anual on app.operacion (org_id, serie, (extract(year from fecha)), numero);
alter table app.operacion drop constraint operacion_numero_unico;
alter index app.operacion_numero_anual rename to operacion_numero_unico;
create unique index asiento_numero_anual on app.asiento (org_id, (extract(year from fecha)), numero);
alter table app.asiento drop constraint asiento_numero_unico;
alter index app.asiento_numero_anual rename to asiento_numero_unico;

-- ================================================================ tomar número
-- Bloquea SIEMPRE primero la fila de app.serie (mismo orden de bloqueos que antes); app.serie_anio solo se toca con ella tomada.
-- p_fecha es la del documento; solo las series que no se reinician pueden omitirla.
drop function app.siguiente_numero(text);
create function app.siguiente_numero(p_codigo text, p_fecha date default null) returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_anio int := extract(year from p_fecha);
  v_s app.serie;
  v_n bigint;
begin
  select * into v_s from app.serie s where s.org_id = v_org and s.codigo = p_codigo for no key update;
  if not found then
    raise exception 'serie desconocida: %', p_codigo using errcode = 'P0002';
  end if;
  if v_s.anual and v_anio is null then
    raise exception 'la serie % se reinicia cada año: falta la fecha del documento', p_codigo using errcode = 'P0001';
  end if;

  -- Sin números emitidos ni inicial fijado no hay «último año usado»: la serie toma el de su primer documento.
  if v_s.anual and not v_s.usada and v_s.ultimo = 0
     and not exists (select 1 from app.serie_anio a where a.org_id = v_org and a.codigo = p_codigo) then
    v_s.anio := v_anio;
  end if;

  if not v_s.anual or v_anio = v_s.anio then
    update app.serie set anio = v_s.anio, ultimo = ultimo + 1, usada = true where id = v_s.id returning ultimo into v_n;
  elsif v_anio > v_s.anio then -- primer documento de un año nuevo: se archiva el contador y empieza en 1
    insert into app.serie_anio (org_id, codigo, anio, ultimo) values (v_org, p_codigo, v_s.anio, v_s.ultimo);
    update app.serie set anio = v_anio, ultimo = 1, usada = true where id = v_s.id returning ultimo into v_n;
  else -- documento de un año ya pasado (p. ej. un asiento de diciembre hecho en enero)
    insert into app.serie_anio as a (org_id, codigo, anio, ultimo) values (v_org, p_codigo, v_anio, 1)
    on conflict (org_id, codigo, anio) do update set ultimo = a.ultimo + 1
    returning a.ultimo into v_n;
    update app.serie set usada = true where id = v_s.id and not usada;
  end if;
  return v_n;
end $$;
revoke execute on function app.siguiente_numero(text, date) from public, anon, authenticated;

-- Misma regla de siempre (una serie usada no cambia de número, en ningún año). En una sin usar, el número vale para el año en curso;
-- el fijado un año anterior sigue valiendo para los documentos de ese año.
-- p_anio es el año que se confirmó en el formulario: si cambió mientras estaba abierto, no se guarda.
drop function public.configurar_serie(text, text, bigint);
create function public.configurar_serie(p_codigo text, p_nombre text, p_ultimo bigint, p_anio int default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_anio int;
  v_s app.serie;
begin
  perform app.exigir_rol('ADM');
  if p_codigo is null or p_codigo !~ '^[A-Z]{2,6}$' or coalesce(trim(p_nombre), '') = '' or p_ultimo is null or p_ultimo < 0 then
    raise exception 'serie inválida' using errcode = 'P0001';
  end if;
  v_anio := extract(year from app.hoy(v_org));
  if p_anio <> v_anio then
    raise exception 'Cambió el año mientras tenías el formulario abierto. Recarga la página y vuelve a confirmar.' using errcode = 'P0001';
  end if;
  select * into v_s from app.serie s where s.org_id = v_org and s.codigo = p_codigo for update;
  if not found then
    insert into app.serie (org_id, codigo, nombre, ultimo, anio) values (v_org, p_codigo, p_nombre, p_ultimo, v_anio);
  elsif v_s.usada then
    if p_ultimo <> v_s.ultimo then
      raise exception 'serie en uso: el correlativo no se modifica' using errcode = 'P0001';
    end if;
    update app.serie set nombre = p_nombre where id = v_s.id;
  else
    if v_s.anual and v_s.anio < v_anio and v_s.ultimo > 0 then
      insert into app.serie_anio (org_id, codigo, anio, ultimo) values (v_org, p_codigo, v_s.anio, v_s.ultimo);
    end if;
    update app.serie set nombre = p_nombre, ultimo = p_ultimo, anio = v_anio where id = v_s.id;
  end if;
end $$;
revoke execute on function public.configurar_serie(text, text, bigint, int) from public, anon;
grant execute on function public.configurar_serie(text, text, bigint, int) to authenticated;

-- «ultimo» y «anio» son los del próximo recibo de hoy: en un año sin números todavía, 0 y el año en curso.
create or replace view public.v_series with (security_invoker = true) as
  select s.codigo, s.nombre,
         case when s.anual and s.anio < h.anio then 0 else s.ultimo end as ultimo,
         s.usada,
         case when s.anual then greatest(s.anio, h.anio) end as anio
  from app.serie s
  join app.org o on o.id = s.org_id
  cross join lateral (select extract(year from now() at time zone o.zona_horaria)::int as anio) h;


-- ================================================================ quién toma número: pasa la fecha del documento
-- El resto de cada función es la definición vigente, sin cambios (pg_get_functiondef). crear_obligacion_* no se redefine: CXC y CXP no se reinician.

-- registrar_operacion: solo cambia la llamada a siguiente_numero.
CREATE OR REPLACE FUNCTION app.registrar_operacion(p_datos jsonb, p_contabilizar boolean DEFAULT true)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
          v_pers, v_veh, v_serie, app.siguiente_numero(v_serie, v_fecha), v_ext, v_cont, v_key, v_huella, v_grupo)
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
end $function$;

-- anular_operacion: la anulación numera en el año de SU fecha, no el del original.
CREATE OR REPLACE FUNCTION app.anular_operacion(p_id uuid, p_fecha date, p_motivo text, p_contabilizar boolean DEFAULT true)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
          v_o.persona_id, v_o.vehiculo_id, v_o.serie, app.siguiente_numero(v_o.serie, p_fecha), v_o.id, btrim(p_motivo), v_o.grupo_id)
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
end $function$;

-- insertar_asiento: pasa la fecha; la serie AS nace en el año de su primer asiento.
CREATE OR REPLACE FUNCTION app.insertar_asiento(p_fecha date, p_tipo app.tipo_asiento, p_glosa text, p_revierte_a uuid, p_lineas jsonb, p_operacion_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  insert into app.serie (org_id, codigo, nombre, anio) values (v_org, 'AS', 'Asientos', extract(year from p_fecha)) on conflict (org_id, codigo) do nothing;
  insert into app.asiento (org_id, numero, fecha, tipo, glosa, revierte_a, operacion_id)
  values (v_org, app.siguiente_numero('AS', p_fecha), p_fecha, p_tipo, btrim(p_glosa), p_revierte_a, p_operacion_id)
  returning id into v_id;
  insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber, importe_me, tc, centro_costo_id, persona_id, glosa, regla_linea_id, obligacion_id)
  select v_org, v_id, x.n, x.cuenta_id, x.debe, x.haber, x.importe_me, x.tc, x.centro_costo_id, x.persona_id, x.glosa, x.regla_linea_id, x.obligacion_id
  from jsonb_to_recordset(p_lineas) as x (n int, cuenta_id uuid, debe numeric, haber numeric, importe_me numeric,
                                          tc numeric, centro_costo_id uuid, persona_id uuid, glosa text, regla_linea_id uuid, obligacion_id uuid)
  order by x.n;
  return v_id;
end $function$;

-- ================================================================ lista de configuración

-- estado_configuracion: en un año sin números todavía, el próximo es el 1.
CREATE OR REPLACE FUNCTION public.estado_configuracion()
 RETURNS TABLE(clave text, titulo text, ok boolean, aviso boolean, detalle text, ruta text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    select case when e.anual and e.anio < extract(year from v_hoy) then 0 else e.ultimo end into v_n from app.serie e where e.org_id = v_org and e.codigo = s.codigo;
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
end $function$;

-- ================================================================ números que se leen sin fecha al lado
-- Desde que las series se reinician, «HR 000001» se repite cada año: donde un documento nombra a OTRO, se agrega el año si no es el mismo.
create function app.recibo_ref(p_serie text, p_numero bigint, p_fecha date, p_ref date) returns text
language sql immutable set search_path = ''
as $$
  select app.recibo_texto(p_serie, p_numero)
    || case when extract(year from p_fecha) <> extract(year from p_ref) then ' (' || extract(year from p_fecha) || ')' else '' end
$$;
revoke execute on function app.recibo_ref(text, bigint, date, date) from public, anon, authenticated;

-- generar_asiento: la glosa de una anulación dice el año del recibo anulado si es otro.
CREATE OR REPLACE FUNCTION app.generar_asiento(p_o app.operacion)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    select format('Anulación de %s-%s%s: %s', o.serie, o.numero,
                  case when extract(year from o.fecha) <> extract(year from p_o.fecha) then ' (' || extract(year from o.fecha) || ')' end,
                  p_o.motivo) into v_glosa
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
end $function$;

-- reporte_caja: columna «anula».
CREATE OR REPLACE FUNCTION public.reporte_caja(p_tipo text, p_desde date DEFAULT NULL::date, p_hasta date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_zona text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_tipo is null or p_tipo not in ('ingresos', 'ahorro') then
    raise exception 'tipo de caja inválido: ingresos o ahorro' using errcode = 'P0001';
  end if;
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 31);
  select o.zona_horaria into v_zona from app.org o where o.id = v_org;
  return (
    with k as (select * from app.caja c where c.org_id = v_org and c.tipo = p_tipo),
    m as (
      select k.codigo, k.moneda, cm.caja_id, cm.fecha, cm.base, cm.delta, o.id as operacion_id, o.created_at, o.serie, o.numero,
             o.persona_id, o.vehiculo_id, o.caja_id as origen_id, o.caja_destino_id,
             (a.id is not null and a.fecha <= v_p[2]) as anulado, app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) as anula
      from k
      join app.caja_movimiento cm on cm.org_id = k.org_id and cm.caja_id = k.id and cm.fecha between v_p[1] and v_p[2]
      join app.operacion o on o.org_id = cm.org_id and o.id = cm.operacion_id
      left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
      left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
      where not (r.id is not null and r.fecha >= v_p[1])),
    ini as (select cm.caja_id, sum(cm.delta) as saldo from app.caja_movimiento cm
            where cm.org_id = v_org and cm.caja_id in (select id from k) and cm.fecha < v_p[1] group by cm.caja_id),
    tot as (select m.caja_id, coalesce(sum(m.delta) filter (where m.base > 0 and not m.anulado and m.anula is null), 0) as ingresos,
                   -coalesce(sum(m.delta) filter (where m.base < 0 and not m.anulado and m.anula is null), 0) as egresos,
                   coalesce(sum(m.delta) filter (where m.anula is not null), 0) as anulaciones_previas
            from m group by m.caja_id)
    select jsonb_build_object(
      'tipo', p_tipo, 'desde', v_p[1], 'hasta', v_p[2],
      'cajas', coalesce((select jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'moneda', k.moneda,
          'saldo_inicial', coalesce(i.saldo, 0), 'ingresos', coalesce(t.ingresos, 0), 'egresos', coalesce(t.egresos, 0),
          'anulaciones_previas', coalesce(t.anulaciones_previas, 0),
          'neto', coalesce(t.ingresos, 0) - coalesce(t.egresos, 0) + coalesce(t.anulaciones_previas, 0),
          'saldo_final', coalesce(i.saldo, 0) + coalesce(t.ingresos, 0) - coalesce(t.egresos, 0) + coalesce(t.anulaciones_previas, 0)) order by k.moneda, k.codigo)
        from k left join ini i on i.caja_id = k.id left join tot t on t.caja_id = k.id), '[]'::jsonb),
      'movimientos', coalesce((select jsonb_agg(jsonb_build_object(
          'fecha', m.fecha, 'hora', to_char(m.created_at at time zone v_zona, 'HH24:MI'), 'caja', m.codigo, 'moneda', m.moneda,
          'operacion', x.concepto, 'cliente', coalesce(pe.nombre, d.beneficiario),
          'detalle', case when m.caja_destino_id is not null
                          then case when m.caja_id = m.origen_id then 'Traspaso a ' else 'Traspaso desde ' end
                               || (select z.codigo from app.caja z where z.org_id = v_org and z.id = (case when m.caja_id = m.origen_id then m.caja_destino_id else m.origen_id end))
                          else coalesce(d.glosa, (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = m.vehiculo_id
                                                   and vp.vigente_desde <= m.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= m.fecha)
                                                   order by vp.vigente_desde desc limit 1)) end,
          'recibo', app.recibo_texto(m.serie, m.numero),
          'ingreso', case when m.base > 0 then case when m.anulado then m.base else m.delta end end,
          'egreso', case when m.base < 0 then case when m.anulado then -m.base else -m.delta end end,
          'anulado', m.anulado, 'anula', m.anula) order by m.fecha, m.created_at, m.serie, m.numero, m.codigo)
        from m
        left join app.persona pe on pe.org_id = v_org and pe.id = m.persona_id
        left join app.operacion_detalle d on d.org_id = v_org and d.operacion_id = m.operacion_id
        cross join lateral (
          select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end as concepto
          from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
          where l.org_id = v_org and l.operacion_id = m.operacion_id) x), '[]'::jsonb))
  );
end $function$;

-- movimientos_caja: columna «anula».
CREATE OR REPLACE FUNCTION public.movimientos_caja(p_caja uuid, p_fecha date DEFAULT NULL::date)
 RETURNS TABLE(operacion_id uuid, hora text, recibo text, concepto text, placa text, titular text, contraparte text, entrada numeric, salida numeric, usuario text, anulada boolean, es_anulacion boolean, anula text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_fecha date;
  v_zona text;
begin
  perform app.exigir_rol('ADM', 'CON');
  select o.zona_horaria into v_zona from app.org o where o.id = v_org;
  v_fecha := coalesce(p_fecha, app.hoy(v_org));
  if v_fecha > app.hoy(v_org) then
    raise exception 'la fecha % es futura', v_fecha using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.caja k where k.org_id = v_org and k.id = p_caja) then
    raise exception 'caja no encontrada' using errcode = 'P0002';
  end if;
  return query
  select o.id, to_char(o.created_at at time zone v_zona, 'HH24:MI'), app.recibo_texto(o.serie, o.numero),
         (select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end
          from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
          where l.org_id = o.org_id and l.operacion_id = o.id),
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
            and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha)
            order by vp.vigente_desde desc limit 1),
         (select p.nombre from app.persona p where p.org_id = o.org_id and p.id = o.persona_id),
         (select k2.codigo from app.caja k2 where k2.org_id = o.org_id and k2.id = (case when o.caja_id = p_caja then o.caja_destino_id else o.caja_id end)),
         case when m.base > 0 then m.delta end, case when m.base < 0 then -m.delta end,
         (select u.email::text from auth.users u where u.id = o.creado_por),
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id and a.fecha = o.fecha),
         o.revierte_a is not null,
         (select app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) from app.operacion r where r.org_id = o.org_id and r.id = o.revierte_a)
  from app.operacion o
  join app.caja_movimiento m on m.org_id = o.org_id and m.operacion_id = o.id and m.caja_id = p_caja
  where o.org_id = v_org and o.fecha = v_fecha
    and (o.revierte_a is null or exists (select 1 from app.operacion r where r.org_id = o.org_id and r.id = o.revierte_a and r.fecha < o.fecha))
  order by o.created_at, o.serie, o.numero; -- las HR de un mismo cobro comparten created_at
end $function$;

-- filas_ingresos: columna «anula».
CREATE OR REPLACE FUNCTION app.filas_ingresos(p_org uuid, p_desde date, p_hasta date)
 RETURNS TABLE(grupo text, concepto_id uuid, codigo text, nombre text, fecha date, creado timestamp with time zone, recibo text, cliente text, cantidad numeric, bs numeric, usd numeric, anulado boolean, anula text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  -- Es de deudas por lo que pasó (tiene movimiento; la anulación, el de su original), no por el uso que el concepto tenga hoy.
  select case when exists (select 1 from app.obligacion_movimiento m where m.org_id = o.org_id and m.operacion_id = coalesce(o.revierte_a, o.id)) then 'deudas'
              else case k.naturaleza when 'ingreso_libre' then 'servicios' when 'ingreso_restringido' then 'servicios' when 'cobro_cxc' then 'servicios'
                     when 'material' then 'materiales' else 'otras' end end,
         k.id, k.codigo, k.nombre, o.fecha, o.created_at, app.recibo_texto(o.serie, o.numero), p.nombre,
         l.cantidad * s.signo,
         case when o.moneda = 'BOB' then l.importe * s.signo else 0 end,
         case when o.moneda = 'USD' then l.importe * s.signo else 0 end,
         (a.id is not null and a.fecha <= p_hasta),
         case when r.id is not null then app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) end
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
$function$;

-- libro_diario: «anula el asiento N» lleva el año si es de otro.
CREATE OR REPLACE FUNCTION public.libro_diario(p_desde date DEFAULT NULL::date, p_hasta date DEFAULT NULL::date, p_cuenta uuid DEFAULT NULL::uuid, p_fondo uuid DEFAULT NULL::uuid, p_detalle boolean DEFAULT false, p_tope integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_filtro boolean := p_cuenta is not null or p_fondo is not null;
  v_det boolean := coalesce(p_detalle, false) or p_fondo is not null;
  v_cuenta jsonb;
  v_fondo jsonb;
  v_n bigint;
  v_as bigint;
  v_lin bigint;
  v_debe numeric;
  v_haber numeric;
  v_cdebe numeric;
  v_chaber numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 31);
  if p_tope is not null and p_tope < 1 then
    raise exception 'el tope es de 1 en adelante' using errcode = 'P0001';
  end if;
  v_cuenta := app.libro_cuenta(v_org, p_cuenta);
  v_fondo := app.libro_fondo(v_org, p_fondo);
  if p_tope is not null then
    select count(distinct g.asiento_id), count(*), coalesce(sum(g.debe), 0), coalesce(sum(g.haber), 0),
           coalesce(sum(g.debe) filter (where g.coincide), 0), coalesce(sum(g.haber) filter (where g.coincide), 0)
      into v_as, v_lin, v_debe, v_haber, v_cdebe, v_chaber
    from app.libro_diario_lineas(v_org, v_p[1], v_p[2], p_cuenta, p_fondo, v_det) g;
    v_n := v_as + v_lin;
    if v_n > p_tope then
      return jsonb_strip_nulls(jsonb_build_object(
        'desde', v_p[1], 'hasta', v_p[2], 'cuenta', v_cuenta, 'fondo', v_fondo, 'detalle', v_det,
        'excede', true, 'filas', v_n, 'asientos', '[]'::jsonb,
        'total', jsonb_build_object('asientos', v_as, 'lineas', v_lin, 'debe', v_debe, 'haber', v_haber),
        'coincidentes', case when v_filtro then jsonb_build_object('debe', v_cdebe, 'haber', v_chaber) end,
        'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])));
    end if;
  end if;
  return (
    with g as (select * from app.libro_diario_lineas(v_org, v_p[1], v_p[2], p_cuenta, p_fondo, v_det)),
    s as (
      select g.asiento_id, count(*) as lineas, sum(g.debe) as debe, sum(g.haber) as haber,
             coalesce(sum(g.debe) filter (where g.coincide), 0) as c_debe, coalesce(sum(g.haber) filter (where g.coincide), 0) as c_haber,
             jsonb_agg(jsonb_strip_nulls(jsonb_build_object('n', g.n, 'cuenta_id', g.cuenta_id, 'codigo', c.codigo, 'cuenta', c.nombre,
               'fondo', app.libro_fondo_texto(f.codigo, g.nf, g.sin_f), 'persona', pe.nombre, 'glosa', g.glosa, 'debe', g.debe, 'haber', g.haber,
               'importe_me', g.importe_me, 'tc', g.tc, 'coincide', case when v_filtro then g.coincide end)) order by g.n) as js
      from g
      join app.cuenta c on c.org_id = v_org and c.id = g.cuenta_id
      left join app.centro_costo f on f.org_id = v_org and f.id = g.fid
      left join app.persona pe on pe.org_id = v_org and pe.id = g.persona_id
      group by g.asiento_id)
    select jsonb_strip_nulls(jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2], 'cuenta', v_cuenta, 'fondo', v_fondo, 'detalle', v_det,
      'asientos', coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
          'id', a.id, 'numero', a.numero, 'fecha', a.fecha, 'tipo', a.tipo, 'glosa', a.glosa,
          'recibo', case when o.id is not null then app.recibo_texto(o.serie, o.numero) end,
          'revierte', case when extract(year from r.fecha) <> extract(year from a.fecha) then to_jsonb(r.numero || ' de ' || extract(year from r.fecha)) else to_jsonb(r.numero) end,
          'revertido_por', case when extract(year from rv.fecha) <> extract(year from a.fecha) then to_jsonb(rv.numero || ' de ' || extract(year from rv.fecha)) else to_jsonb(rv.numero) end,
          'debe', s.debe, 'haber', s.haber, 'lineas', s.js)) order by a.fecha, a.numero)
        from s
        join app.asiento a on a.org_id = v_org and a.id = s.asiento_id
        left join app.operacion o on o.org_id = v_org and o.id = a.operacion_id
        left join app.asiento r on r.org_id = v_org and r.id = a.revierte_a
        left join app.asiento rv on rv.org_id = v_org and rv.revierte_a = a.id), '[]'::jsonb),
      'total', jsonb_build_object('asientos', (select count(*) from s), 'lineas', coalesce((select sum(s.lineas) from s), 0),
                                  'debe', coalesce((select sum(s.debe) from s), 0), 'haber', coalesce((select sum(s.haber) from s), 0)),
      'coincidentes', case when v_filtro then jsonb_build_object('debe', coalesce((select sum(s.c_debe) from s), 0), 'haber', coalesce((select sum(s.c_haber) from s), 0)) end,
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])))
  );
end $function$;

-- libro_mayor: «anula el asiento N» lleva el año si es de otro.
CREATE OR REPLACE FUNCTION public.libro_mayor(p_cuenta uuid, p_desde date DEFAULT NULL::date, p_hasta date DEFAULT NULL::date, p_fondo uuid DEFAULT NULL::uuid, p_tope integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_c app.cuenta;
  v_plan text;
  v_sg int;
  v_ant numeric;
  v_fondo jsonb;
  v_n bigint;
  v_debe numeric;
  v_haber numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_cuenta is null then
    raise exception 'elige la cuenta del libro mayor' using errcode = 'P0001';
  end if;
  select * into v_c from app.cuenta c where c.org_id = v_org and c.id = p_cuenta;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  if not v_c.imputable then
    raise exception 'la cuenta % no es imputable: no recibe movimientos, mira sus subtotales en Sumas y Saldos', v_c.codigo using errcode = 'P0001';
  end if;
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  if p_tope is not null and p_tope < 1 then
    raise exception 'el tope es de 1 en adelante' using errcode = 'P0001';
  end if;
  v_fondo := app.libro_fondo(v_org, p_fondo);
  select p.codigo into v_plan from app.plan_cuentas p where p.org_id = v_org and p.id = v_c.plan_id;
  v_sg := case v_c.naturaleza when 'deudora' then 1 else -1 end;
  select coalesce(sum(l.debe - l.haber), 0) into v_ant
  from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  where l.org_id = v_org and l.cuenta_id = p_cuenta and a.fecha < v_p[1] and (p_fondo is null or l.centro_costo_id = p_fondo);
  if p_tope is not null then
    select count(*), coalesce(sum(m.debe), 0), coalesce(sum(m.haber), 0) into v_n, v_debe, v_haber
    from app.libro_mayor_movs(v_org, p_cuenta, v_p[1], v_p[2], p_fondo) m;
    if v_n > p_tope then
      return jsonb_strip_nulls(jsonb_build_object(
        'desde', v_p[1], 'hasta', v_p[2],
        'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza, 'moneda', v_c.moneda, 'plan', v_plan),
        'fondo', v_fondo, 'saldo_anterior', v_ant * v_sg, 'excede', true, 'filas', v_n, 'movimientos', '[]'::jsonb,
        'total', jsonb_build_object('movimientos', v_n, 'debe', v_debe, 'haber', v_haber), 'saldo_final', (v_ant + v_debe - v_haber) * v_sg,
        'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])));
    end if;
  end if;
  return (
    with m as (
      select g.*, (v_ant + sum(g.debe - g.haber) over (order by g.fecha, g.numero, g.n rows unbounded preceding)) * v_sg as saldo
      from app.libro_mayor_movs(v_org, p_cuenta, v_p[1], v_p[2], p_fondo) g),
    t as (select count(*) as n, coalesce(sum(m.debe), 0) as debe, coalesce(sum(m.haber), 0) as haber from m)
    select jsonb_strip_nulls(jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2],
      'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza, 'moneda', v_c.moneda, 'plan', v_plan),
      'fondo', v_fondo,
      'saldo_anterior', v_ant * v_sg,
      'movimientos', coalesce((
        select jsonb_agg(jsonb_build_object(
          'fecha', m.fecha, 'numero', m.numero, 'asiento_id', m.asiento_id, 'tipo', m.tipo, 'glosa', coalesce(m.glosa, m.glosa_asiento),
          'recibo', case when o.id is not null then app.recibo_texto(o.serie, o.numero) end,
          'revierte', case when extract(year from r.fecha) <> extract(year from m.fecha) then to_jsonb(r.numero || ' de ' || extract(year from r.fecha)) else to_jsonb(r.numero) end,
          'revertido_por', case when extract(year from rv.fecha) <> extract(year from m.fecha) then to_jsonb(rv.numero || ' de ' || extract(year from rv.fecha)) else to_jsonb(rv.numero) end, 'fondo', app.libro_fondo_texto(f.codigo, m.nf, m.sin_f), 'persona', pe.nombre,
          'importe_me', m.importe_me, 'tc', m.tc, 'debe', m.debe, 'haber', m.haber, 'saldo', m.saldo) order by m.fecha, m.numero, m.n)
        from m
        left join app.centro_costo f on f.org_id = v_org and f.id = m.fid
        left join app.persona pe on pe.org_id = v_org and pe.id = m.persona_id
        left join app.operacion o on o.org_id = v_org and o.id = m.operacion_id
        left join app.asiento r on r.org_id = v_org and r.id = m.revierte_a
        left join app.asiento rv on rv.org_id = v_org and rv.revierte_a = m.asiento_id), '[]'::jsonb),
      'total', (select jsonb_build_object('movimientos', t.n, 'debe', t.debe, 'haber', t.haber) from t),
      'saldo_final', (select (v_ant + t.debe - t.haber) * v_sg from t),
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2])))
  );
end $function$;

-- kardex_hoja_registrar: «ya está pagada (HR 000001 (2026))» cuando el recibo es de otro año.
CREATE OR REPLACE FUNCTION app.kardex_hoja_registrar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_o app.operacion;
  v_uso text;
  v_pagada text;
  v_g int;
  v_f record;
begin
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  if v_o.revierte_a is not null then
    -- Manda la fila del kardex, no el uso actual del concepto (pudo cambiar después de la venta).
    update app.kardex_hoja set anulada_por = v_o.id where org_id = new.org_id and operacion_id = v_o.revierte_a and anulada_por is null;
    update app.kardex_cobro set anulada_por = v_o.id where org_id = new.org_id and operacion_id = v_o.revierte_a and anulada_por is null;
    -- Anular una hoja o una nivelación de G puede dejar a G en falta; si el vehículo ya compró hojas de G+1, el bloqueo ya no actuaría: se rechaza.
    select x.gestion into v_g from (select h.gestion from app.kardex_hoja h where h.org_id = new.org_id and h.operacion_id = v_o.revierte_a
                                    union all
                                    select c.gestion from app.kardex_cobro c where c.org_id = new.org_id and c.operacion_id = v_o.revierte_a and c.tipo = 'nivelacion') x;
    if v_g is not null and v_o.vehiculo_id is not null
       and exists (select 1 from app.kardex_hoja h where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = v_g + 1 and h.anulada_por is null) then
      select * into v_f from app.faltante_hojas(new.org_id, v_o.vehiculo_id, v_g);
      if v_f.estado = 'falta' then
        raise exception 'no se puede anular: a la gestión % del vehículo le faltarían % hojas y ya compró hojas de la gestión %; anula primero esas hojas de % o carga las hojas previas',
          v_g, v_f.faltante, v_g + 1, v_g + 1 using errcode = 'P0001';
      end if;
    end if;
    return null;
  end if;
  select k.uso into v_uso from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id;
  if v_uso is null or v_uso not in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual') then
    select k.uso into v_uso from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    where l.org_id = new.org_id and l.operacion_id = new.operacion_id and k.uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual') limit 1;
    if found then
      raise exception '% va sola en su operación', case v_uso when 'hoja' then 'una hoja de ruta' else 'una nivelación o frecuencia' end using errcode = 'P0001';
    end if;
    return null;
  end if;
  if v_o.sentido <> 'entrada' or v_o.vehiculo_id is null or new.gestion is null or new.cantidad <> trunc(new.cantidad)
     or exists (select 1 from app.operacion_linea l where l.org_id = new.org_id and l.operacion_id = new.operacion_id and l.n <> new.n) then
    raise exception '%', case when v_uso = 'hoja' then 'una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión'
                              else 'un cobro de nivelación o frecuencia es una entrada de una sola línea, con vehículo, gestión y cantidad entera' end using errcode = 'P0001';
  end if;
  if v_uso = 'hoja' then
    if new.semana is null or new.cantidad <> 1 then
      raise exception 'una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión' using errcode = 'P0001';
    end if;
    if new.semana < 1 or new.semana > 52 then
      raise exception 'la gestión % no tiene semana % (una gestión operativa tiene 52 semanas)', new.gestion, new.semana using errcode = 'P0001';
    end if;
    begin
      insert into app.kardex_hoja (org_id, operacion_id, vehiculo_id, gestion, semana)
      values (new.org_id, new.operacion_id, v_o.vehiculo_id, new.gestion, new.semana);
    exception when unique_violation then
      select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
      from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
      where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana and h.anulada_por is null;
      raise exception 'la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
    end;
    return null;
  end if;
  if (v_uso = 'frecuencia_semanal') <> (new.semana is not null) or (v_uso <> 'nivelacion' and new.cantidad <> 1) or new.cantidad not between 1 and 52 then
    raise exception 'la nivelación lleva gestión y cantidad (1 a 52); la frecuencia semanal, semana y cantidad 1; la anual, gestión y cantidad 1' using errcode = 'P0001';
  end if;
  begin
    insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
    values (new.org_id, new.operacion_id, v_o.vehiculo_id, v_uso, new.gestion, new.semana, new.cantidad);
  exception when unique_violation then
    select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
    from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
    where c.org_id = new.org_id and c.vehiculo_id = v_o.vehiculo_id and c.tipo = v_uso and c.gestion = new.gestion
      and c.semana is not distinct from new.semana and c.anulada_por is null;
    if v_uso = 'frecuencia_anual' then
      raise exception 'la frecuencia anual de % ya está pagada (%)', new.gestion, v_pagada using errcode = 'P0001';
    end if;
    raise exception 'la frecuencia de la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
  end;
  return null;
end $function$;

-- bitacora_nombre: la fecha de la fila es la del cambio, no la del recibo: el año va siempre.
CREATE OR REPLACE FUNCTION app.bitacora_nombre(p_org uuid, p_clave text, p_valor text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
begin
  begin
    v_id := p_valor::uuid;
  exception when others then
    return null;
  end;
  return case p_clave
    when 'persona_id' then (select x.nombre from app.persona x where x.org_id = p_org and x.id = v_id)
    when 'vehiculo_id' then (select coalesce(regexp_replace((select vp.placa from app.vehiculo_placa vp where vp.org_id = p_org and vp.vehiculo_id = x.id
                                                           order by vp.vigente_desde desc limit 1), '^(\d+)([A-Z]+)$', '\1 \2'), x.codigo) from app.vehiculo x where x.org_id = p_org and x.id = v_id)
    when 'linea_id' then (select x.nombre from app.linea x where x.org_id = p_org and x.id = v_id)
    when 'concepto_id' then (select x.codigo || ' · ' || x.nombre from app.concepto x where x.org_id = p_org and x.id = v_id)
    when 'centro_costo_id' then (select x.codigo || ' · ' || x.nombre from app.centro_costo x where x.org_id = p_org and x.id = v_id)
    when 'caja_id' then (select x.nombre from app.caja x where x.org_id = p_org and x.id = v_id)
    when 'plan_id' then (select x.codigo || ' · ' || x.nombre from app.plan_cuentas x where x.org_id = p_org and x.id = v_id)
    when 'padre_id' then (select x.codigo || ' · ' || x.nombre from app.cuenta x where x.org_id = p_org and x.id = v_id)
    when 'gestion_id' then (select x.anio::text from app.gestion x where x.org_id = p_org and x.id = v_id)
    when 'regla_id' then (select k.codigo || ' desde ' || to_char(x.vigente_desde, 'DD/MM/YYYY') from app.regla_contable x join app.concepto k on k.org_id = x.org_id and k.id = x.concepto_id
                          where x.org_id = p_org and x.id = v_id)
    when 'regla_linea_id' then (select k.codigo || ', línea ' || l.n from app.regla_linea l join app.regla_contable x on x.org_id = l.org_id and x.id = l.regla_id
                                join app.concepto k on k.org_id = x.org_id and k.id = x.concepto_id where l.org_id = p_org and l.id = v_id)
    when 'operacion_id' then (select app.recibo_texto(x.serie, x.numero) || ' (' || extract(year from x.fecha) || ')' from app.operacion x where x.org_id = p_org and x.id = v_id)
    when 'obligacion_id' then (select x.codigo from app.obligacion x where x.org_id = p_org and x.id = v_id)
    when 'conteo_id' then (select 'conteo del ' || to_char(x.fecha, 'DD/MM/YYYY') from app.arqueo_conteo x where x.org_id = p_org and x.id = v_id)
    when 'user_id' then (select u.email::text from auth.users u where u.id = v_id)
  end;
end $function$;

-- cobro_vehiculo: la rejilla de semanas y gestiones muestra el recibo sin fecha.
CREATE OR REPLACE FUNCTION public.cobro_vehiculo(p_vehiculo uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_veh app.vehiculo;
  v_cobra text;
  v_c record;
  v_n record;
  v_f record;
  v_gmax int;
  v_g int;
  v_ng int;
  v_bloquea boolean;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  if p_vehiculo is null or not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy(v_org);
  v_cobra := app.cobra_modalidad(v_veh.modalidad);
  select k.codigo, k.nombre, t.precio,
         case when k.id is null then 'falta configurar el concepto'
              when not k.activo then 'el concepto ' || k.codigo || ' está inactivo'
              when t.precio is null then 'falta la tarifa vigente del concepto ' || k.codigo
              when not (v_rol = any (k.roles_habilitados)) then 'tu rol no está habilitado para este cobro' end as motivo
    into v_c
  from (select 1) u left join app.concepto k on k.org_id = v_org and k.uso = v_cobra
  left join lateral (select tt.precio from app.tarifa tt where tt.org_id = v_org and tt.concepto_id = k.id and tt.vigente_desde <= v_hoy
                     order by tt.vigente_desde desc limit 1) t on true;
  v_res := jsonb_build_object(
    'vehiculo', jsonb_build_object('id', v_veh.id, 'codigo', v_veh.codigo, 'modalidad', v_veh.modalidad, 'baja', v_veh.baja_fecha is not null,
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = v_veh.id and vp.vigente_hasta is null limit 1),
      'titular', (select pe.nombre from app.titularidad ti join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
                  where ti.org_id = v_org and ti.vehiculo_id = v_veh.id and ti.vigente_hasta is null)),
    'cobra', v_cobra,
    'concepto', case when v_c.codigo is not null then jsonb_build_object('codigo', v_c.codigo, 'nombre', v_c.nombre) end,
    'precio', v_c.precio,
    'motivo', case when v_cobra is null then 'esta modalidad aún no tiene cobro'
                   when v_veh.baja_fecha is not null then 'el vehículo está dado de baja'
                   when not exists (select 1 from app.titularidad ti where ti.org_id = v_org and ti.vehiculo_id = v_veh.id and ti.vigente_hasta is null)
                     then 'el vehículo no tiene titular vigente'
                   else v_c.motivo end,
    'semanas', '[]'::jsonb, 'gestiones', '[]'::jsonb);
  if v_cobra in ('hoja', 'frecuencia_semanal') then
    v_res := v_res || jsonb_build_object('semanas', (
      select coalesce(jsonb_agg(jsonb_build_object('lunes', s.lunes, 'gestion', s.gestion, 'semana', s.semana, 'actual', s.actual,
               'operacion_id', o.id, 'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), 'pagada_el', o.created_at) order by s.lunes), '[]'::jsonb)
      from app.semanas_cobrables(v_org, v_hoy) s
      left join app.kardex_hoja h on v_cobra = 'hoja' and h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = s.gestion and h.semana = s.semana
                                  and h.anulada_por is null
      left join app.kardex_cobro c on v_cobra = 'frecuencia_semanal' and c.org_id = v_org and c.vehiculo_id = v_veh.id and c.tipo = 'frecuencia_semanal'
                                  and c.gestion = s.gestion and c.semana = s.semana and c.anulada_por is null
      left join app.operacion o on o.org_id = v_org and o.id = coalesce(h.operacion_id, c.operacion_id)));
  elsif v_cobra = 'frecuencia_anual' then
    v_res := v_res || jsonb_build_object('gestiones', (
      select jsonb_agg(jsonb_build_object('gestion', g, 'operacion_id', o.id, 'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), 'pagada_el', o.created_at) order by g)
      from generate_series(extract(year from v_hoy)::int, extract(year from v_hoy)::int + 1) g
      left join app.kardex_cobro c on c.org_id = v_org and c.vehiculo_id = v_veh.id and c.tipo = 'frecuencia_anual' and c.gestion = g and c.anulada_por is null
      left join app.operacion o on o.org_id = v_org and o.id = c.operacion_id));
  end if;
  if v_cobra = 'hoja' then
    -- La gestión que bloquea de verdad: la más antigua de las que se cobran ahora, sin hoja viva, cuya anterior no está al día. Si ninguna bloquea, la anterior a la última.
    select max(s.gestion) into v_gmax from app.semanas_cobrables(v_org, v_hoy) s;
    v_ng := null;
    for v_g in select distinct s.gestion from app.semanas_cobrables(v_org, v_hoy) s order by 1 loop
      if not exists (select 1 from app.kardex_hoja h where h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = v_g and h.anulada_por is null) then
        select * into v_f from app.faltante_hojas(v_org, v_veh.id, v_g - 1);
        if v_f.estado <> 'al_dia' then
          v_ng := v_g;
          exit;
        end if;
      end if;
    end loop;
    v_bloquea := v_ng is not null;
    if not v_bloquea then
      v_ng := v_gmax;
      select * into v_f from app.faltante_hojas(v_org, v_veh.id, v_ng - 1);
    end if;
    select k.codigo, t.precio,
           case when k.id is null then 'falta configurar el concepto de nivelación'
                when not k.activo then 'el concepto ' || k.codigo || ' está inactivo'
                when t.precio is null then 'falta la tarifa vigente del concepto ' || k.codigo
                when not (v_rol = any (k.roles_habilitados)) then 'tu rol no está habilitado para la nivelación' end as motivo
      into v_n
    from (select 1) u left join app.concepto k on k.org_id = v_org and k.uso = 'nivelacion'
    left join lateral (select tt.precio from app.tarifa tt where tt.org_id = v_org and tt.concepto_id = k.id and tt.vigente_desde <= v_hoy
                       order by tt.vigente_desde desc limit 1) t on true;
    v_res := v_res || jsonb_build_object('nivelacion', jsonb_build_object(
      'gestion', v_ng - 1, 'estado', v_f.estado, 'exento', v_f.exento, 'base', v_f.base, 'nivelado', v_f.nivelado, 'minimo', v_f.minimo,
      'faltante', v_f.faltante, 'precio', v_n.precio, 'total', v_n.precio * v_f.faltante,
      'bloquea', v_bloquea,
      'motivo', case when v_f.estado = 'falta' then v_n.motivo end));
  end if;
  return v_res;
end $function$;

-- anular_recibos: en enero el recibo anulado y el de anulación pueden tener el mismo número; el anulado lleva su año.
CREATE OR REPLACE FUNCTION public.anular_recibos(p_operaciones uuid[], p_motivo text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      raise exception 'El recibo % es una anulación: no se puede anular.', app.recibo_ref(v_o.serie, v_o.numero, v_o.fecha, v_hoy) using errcode = 'P0001';
    end if;
    if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_o.id) then
      raise exception 'El recibo % ya está anulado.', app.recibo_ref(v_o.serie, v_o.numero, v_o.fecha, v_hoy) using errcode = 'P0001';
    end if;
    if date_trunc('month', v_o.fecha) < date_trunc('month', v_hoy)
       and not exists (select 1 from app.asiento s where s.org_id = v_org and s.operacion_id = v_o.id) then
      raise exception 'El recibo % es de un mes anterior y todavía no tiene asiento: primero hay que contabilizarlo.',
        app.recibo_ref(v_o.serie, v_o.numero, v_o.fecha, v_hoy) using errcode = 'P0001';
    end if;
    if v_rol = 'CON' and v_o.fecha <> v_hoy then
      raise exception 'El recibo % es del %: solo el administrador anula recibos de otros días.',
        app.recibo_ref(v_o.serie, v_o.numero, v_o.fecha, v_hoy), to_char(v_o.fecha, 'DD/MM/YYYY') using errcode = '42501';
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
  select jsonb_agg(jsonb_build_object('operacion_id', o.id, 'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, a.fecha),
                                      'anulacion_id', a.id, 'anulacion_recibo', app.recibo_texto(a.serie, a.numero)) order by array_position(v_orden, o.id))
  into v_res
  from app.operacion o join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
  where o.org_id = v_org and o.id = any (v_orden);
  return v_res;
end $function$;
