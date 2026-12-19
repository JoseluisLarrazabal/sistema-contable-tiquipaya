-- RF-02.02: calendario operativo de hojas, configurable por gestión. Corrige la decisión del 14-dic (semanas ISO, gestión = año ISO):
-- la contadora fijó que la semana 01 de la gestión 2027 empieza el lunes 28-dic-2026 (con ISO sería la 53 de 2026) y que
-- «solo pueden existir 52 hojas por gestión» (entrega 01): toda gestión operativa tiene exactamente 52 semanas.
-- Regla por defecto, mientras la gestión no esté configurada: la semana 1 de G es la semana de lunes a domingo que contiene el 1-ene de G.
-- Con 52 semanas, entre el fin de una gestión y el inicio de la siguiente puede quedar una semana (7 días) que no es de ninguna gestión
-- (con la regla por defecto, la primera es del 25 al 31-dic-2028); cómo se tratan esos días lo define la contadora (pendiente).
-- La fecha contable de la operación no cambia: gestión y semana operativas son datos de la línea (RF-02.02).
-- Las filas de kardex ya guardadas no cambian (en 0 km no hay datos reales; las de la demo se regeneran).

-- ---------------------------------------------------------------- guarda: ventas hechas con semanas ISO
-- Con ISO, la semana 53 de 2026 empieza el 28-dic-2026; con el calendario operativo ese lunes es la semana 1 de 2027. Una venta viva guardada
-- con ISO (gestión, semana) cuyo lunes ISO no es el lunes operativo (el de la regla por defecto: aún no hay gestiones configuradas) dejaría
-- pagar dos veces el mismo lunes (como 2026/53 y como 2027/1). Si existe, la migración se detiene: hay que regularizarla antes. Base vacía: no hace nada.
do $$
declare
  v record;
begin
  select h.gestion, h.semana, app.recibo_texto(o.serie, o.numero) as recibo into v
  from app.kardex_hoja h left join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  where h.anulada_por is null
    and (h.semana > 52
         or make_date(h.gestion, 1, 4) - (extract(isodow from make_date(h.gestion, 1, 4))::int - 1)
            <> make_date(h.gestion, 1, 1) - (extract(isodow from make_date(h.gestion, 1, 1))::int - 1))
  order by h.gestion, h.semana limit 1;
  if found then
    raise exception 'hay hojas vendidas con semana ISO que no coincide con el calendario operativo (p. ej. % de la gestión %, recibo %): regularízalas antes de migrar, o se podría cobrar dos veces el mismo lunes',
      v.semana, v.gestion, v.recibo;
  end if;
end $$;

-- ---------------------------------------------------------------- tabla
-- inicio = lunes de la semana 1; la semana n va de inicio + 7(n-1) a inicio + 7n - 1; la 52 termina en inicio + 363.
-- Las gestiones de una org no se solapan: inicio(G+1) >= inicio(G) + 364. Solo la escribe configurar_gestion_hojas (que lo verifica).
create table app.gestion_hojas (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  gestion int not null check (gestion between 2000 and 2200),
  inicio date not null check (isfinite(inicio) and extract(isodow from inicio) = 1),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, gestion)
);
select app.auditar_tabla('app.gestion_hojas');
alter table app.gestion_hojas enable row level security; -- sin políticas ni grants: solo las RPC definer la leen y escriben

comment on column app.kardex_hoja.gestion is 'gestión operativa (app.gestion_hojas), no el año ISO';
comment on column app.kardex_hoja.semana is 'semana operativa de 1 a 52 (app.gestion_hojas), no la semana ISO';

-- ---------------------------------------------------------------- funciones únicas (toda la aritmética de semanas vive aquí)
-- Lunes de la semana 1 de la gestión: el configurado o, por defecto, el lunes en o antes del 1-ene.
create function app.inicio_gestion(p_org uuid, p_gestion int) returns date
language sql stable set search_path = ''
as $$
  select coalesce((select h.inicio from app.gestion_hojas h where h.org_id = p_org and h.gestion = p_gestion),
                  make_date(p_gestion, 1, 1) - (extract(isodow from make_date(p_gestion, 1, 1))::int - 1))
$$;

-- Lunes de la semana n (1 a 52) de la gestión; null si no existe esa semana.
create function app.lunes_de(p_org uuid, p_gestion int, p_semana int) returns date
language sql stable set search_path = ''
as $$
  select app.inicio_gestion(p_org, p_gestion) + 7 * (p_semana - 1) where p_semana between 1 and 52
$$;

-- Gestión, semana y lunes de la fecha. Un día que no es de ninguna gestión (o fuera de 2000-2200) devuelve gestion y semana null.
-- Mejor una vez por consulta que por fila (lleva SET search_path: no se integra en la consulta).
create function app.semana_operativa(p_org uuid, p_fecha date) returns table (gestion int, semana int, lunes date)
language sql stable set search_path = ''
as $$
  select x.g, x.s, b.l
  from (select p_fecha - (extract(isodow from p_fecha)::int - 1) as l) b
  left join lateral (
    select g.g, (b.l - app.inicio_gestion(p_org, g.g)) / 7 + 1 as s
    from generate_series(extract(year from b.l + 6)::int - 1, extract(year from b.l + 6)::int + 1) g (g)
    where p_fecha between date '2000-01-01' and date '2200-12-31'
      and b.l >= app.inicio_gestion(p_org, g.g) and b.l < app.inicio_gestion(p_org, g.g) + 364
    order by g.g limit 1) x on true
$$;
revoke execute on function app.inicio_gestion(uuid, int), app.lunes_de(uuid, int, int), app.semana_operativa(uuid, date)
  from public, anon, authenticated;

-- Semanas que se pueden cobrar con la fecha p_hoy: las de su gestión operativa hasta la actual, más la siguiente (la semana 1 de la gestión
-- siguiente si la actual es la 52). Si hoy cae entre dos gestiones (días sin semana), ninguna es «actual»: se ofrece la gestión que terminó y la
-- semana 1 de la que sigue. Como máximo 53 (la gestión completa más la siguiente): es el tope de cobrar_hojas, así todo lo que se muestra se puede cobrar.
-- La fecha es argumento para probar los cambios de año sin tocar el reloj.
drop function app.semanas_cobrables(date);
create function app.semanas_cobrables(p_org uuid, p_hoy date) returns table (lunes date, gestion int, semana int, actual boolean)
language sql stable set search_path = ''
as $$
  with b as (select p_hoy - (extract(isodow from p_hoy)::int - 1) as l, extract(year from p_hoy + 6)::int as y),
       g as (select c.g, app.inicio_gestion(p_org, c.g) as ini
             from b cross join generate_series(b.y - 1, b.y + 1) c (g) where app.inicio_gestion(p_org, c.g) <= b.l order by c.g desc limit 1),
       w as (select g.g, g.ini, least(52, (b.l - g.ini) / 7 + 1) as n, b.l < g.ini + 364 as dentro from g cross join b)
  select case when k < 52 then w.ini + 7 * k else app.inicio_gestion(p_org, w.g + 1) end,
         case when k < 52 then w.g else w.g + 1 end, case when k < 52 then k + 1 else 1 end, w.dentro and k + 1 = w.n
  from w cross join generate_series(0, w.n) k
  order by 1
$$;
revoke execute on function app.semanas_cobrables(uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- configuración
-- Fija el lunes de inicio de una gestión (52 semanas). Rechaza si la gestión ya tiene hojas vendidas (kardex vivo) y si se solapa con la
-- anterior o la siguiente (configuradas o por defecto). Entre una gestión y la siguiente puede quedar un hueco. La pantalla llega con CFG-01.
create function public.configurar_gestion_hojas(p_gestion int, p_inicio date) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ant date;
  v_sig date;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_gestion is null or p_gestion not between 2000 and 2200 or p_inicio is null or not isfinite(p_inicio) then
    raise exception 'calendario inválido: gestión de 2000 a 2200 y lunes de inicio' using errcode = 'P0001';
  end if;
  if extract(isodow from p_inicio) <> 1 then
    raise exception 'el inicio de la gestión % debe ser un lunes (%)', p_gestion, p_inicio using errcode = 'P0001';
  end if;
  -- cobrar_hojas lo toma compartido: nadie cobra mientras se cambia el calendario, y viceversa.
  perform pg_advisory_xact_lock(hashtextextended('calendario_hojas:' || v_org::text, 0));
  if exists (select 1 from app.kardex_hoja h where h.org_id = v_org and h.gestion = p_gestion and h.anulada_por is null) then
    raise exception 'ya hay hojas vendidas en la gestión %: el calendario no se cambia', p_gestion using errcode = 'P0001';
  end if;
  v_ant := app.inicio_gestion(v_org, p_gestion - 1);
  if p_inicio < v_ant + 364 then
    raise exception 'la gestión % empieza el % y termina el %: la gestión % no puede empezar antes del %',
      p_gestion - 1, v_ant, v_ant + 363, p_gestion, v_ant + 364 using errcode = 'P0001';
  end if;
  v_sig := app.inicio_gestion(v_org, p_gestion + 1);
  if p_inicio + 364 > v_sig then
    raise exception 'la gestión % empieza el %: la gestión % (52 semanas) no puede empezar después del %; si quieres ese inicio, configura antes la gestión % con un inicio desde el %',
      p_gestion + 1, v_sig, p_gestion, v_sig - 364, p_gestion + 1, p_inicio + 364 using errcode = 'P0001';
  end if;
  insert into app.gestion_hojas (org_id, gestion, inicio) values (v_org, p_gestion, p_inicio)
  on conflict (org_id, gestion) do update set inicio = excluded.inicio, creado_por = auth.uid(), created_at = now()
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.configurar_gestion_hojas(int, date) from public, anon;
grant execute on function public.configurar_gestion_hojas(int, date) to authenticated;

-- ---------------------------------------------------------------- reemplazo de los usos ISO (create or replace de 20261216 y 20261217)
create or replace function app.kardex_hoja_registrar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_o app.operacion;
  v_uso text;
  v_pagada text;
begin
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  if v_o.revierte_a is not null then
    -- La anulación copia las líneas del original: libera su semana. Manda la fila del kardex, no el uso actual del concepto
    -- (pudo cambiar después de la venta); si el original no es una hoja, no hay fila y no pasa nada.
    update app.kardex_hoja set anulada_por = v_o.id where org_id = new.org_id and operacion_id = v_o.revierte_a and anulada_por is null;
    return null;
  end if;
  select k.uso into v_uso from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id;
  if v_uso is distinct from 'hoja' then
    if exists (select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
               where l.org_id = new.org_id and l.operacion_id = new.operacion_id and k.uso = 'hoja') then
      raise exception 'una hoja de ruta va sola en su operación' using errcode = 'P0001';
    end if;
    return null;
  end if;
  if v_o.sentido <> 'entrada' or v_o.vehiculo_id is null or new.semana is null or new.gestion is null or new.cantidad <> 1
     or exists (select 1 from app.operacion_linea l where l.org_id = new.org_id and l.operacion_id = new.operacion_id and l.n <> new.n) then
    raise exception 'una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión' using errcode = 'P0001';
  end if;
  -- La gestión fuera de 2000 a 2200 y la semana fuera de 1 a 53 ya las rechaza el check de la línea; aquí, las semanas que la gestión no tiene.
  if new.semana < 1 or new.semana > 52 then
    raise exception 'la gestión % no tiene semana % (una gestión operativa tiene 52 semanas)', new.gestion, new.semana using errcode = 'P0001';
  end if;
  begin
    insert into app.kardex_hoja (org_id, operacion_id, vehiculo_id, gestion, semana)
    values (new.org_id, new.operacion_id, v_o.vehiculo_id, new.gestion, new.semana);
  exception when unique_violation then
    select app.recibo_texto(o.serie, o.numero) into v_pagada
    from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
    where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana and h.anulada_por is null;
    raise exception 'la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
  end;
  return null;
end $$;

create or replace function public.cobrar_hojas(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_ahorro numeric, p_total_esperado numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_lunes date[];
  v_l date;
  v_i int := 0;
  v_ci app.caja;
  v_ca app.caja;
  v_hoja app.concepto;
  v_aho app.concepto;
  v_precio numeric;
  v_total numeric;
  v_veh app.vehiculo;
  v_titular uuid;
  v_sem int;
  v_s record;
  v_ges int;
  v_pagada text;
  v_ids uuid[] := array[]::uuid[];
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  if p_clave is null or p_vehiculo is null then
    raise exception 'la clave y el vehículo son obligatorios' using errcode = 'P0001';
  end if;
  if p_total_esperado is null or p_total_esperado <= 0 or p_total_esperado <> round(p_total_esperado, 2) then
    raise exception 'indica el total que viste en pantalla (mayor que cero, hasta 2 decimales)' using errcode = 'P0001';
  end if;
  if p_lunes is null or array_ndims(p_lunes) is distinct from 1 or cardinality(p_lunes) not between 1 and 53 then
    raise exception 'las semanas deben ser una lista de 1 a 53 lunes' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(p_lunes) l where l is null or not isfinite(l)) then
    raise exception 'las semanas no pueden ser nulas' using errcode = 'P0001';
  end if;
  if (select count(distinct l) from unnest(p_lunes) l) <> cardinality(p_lunes) then
    raise exception 'hay semanas repetidas' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(p_lunes) l where extract(isodow from l) <> 1) then
    raise exception 'cada semana se indica por su lunes' using errcode = 'P0001';
  end if;
  if p_ahorro is not null and (p_ahorro <= 0 or p_ahorro <> round(p_ahorro, 2) or p_ahorro > 9999999999999999.99) then
    raise exception 'el ahorro debe ser mayor que cero, con hasta 2 decimales' using errcode = 'P0001';
  end if;

  -- 0) Clave del grupo: dos llamadas con la misma clave se serializan y la segunda ve los recibos de la primera.
  perform pg_advisory_xact_lock(hashtextextended('cobro_grupo:' || v_org::text || ':' || p_clave::text, 0));
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) then
    -- Repetición: solo vale con los mismos datos y el mismo usuario (el precio de hoy ya no importa: manda lo cobrado).
    if exists (select 1 from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
               and (o.creado_por is distinct from auth.uid() or o.vehiculo_id is distinct from p_vehiculo
                    or o.idempotency_key is null or o.idempotency_key not like 'cobro:' || p_clave::text || ':%'))
       or (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) <> p_total_esperado
       or (select sum(l.importe) from app.operacion o join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
           where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
             and not exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)) is distinct from p_ahorro
       or (select count(*) from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
           where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) <> cardinality(p_lunes)
       or exists (select 1 from unnest(p_lunes) l where not exists (
            select 1 from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
            where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
              and (h.gestion, h.semana) = (select so.gestion, so.semana from app.semana_operativa(v_org, l) so))) then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    return app.cobro_resultado(v_org, p_clave);
  end if;

  -- El calendario no cambia mientras se cobra (configurar_gestion_hojas lo pide exclusivo).
  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  -- Semanas cobrables con la fecha de hoy (zona de la org).
  v_hoy := app.hoy(v_org);
  select array_agg(l order by l) into v_lunes from unnest(p_lunes) l;
  select l into v_l from unnest(v_lunes) l where l not in (select s.lunes from app.semanas_cobrables(v_org, v_hoy) s) order by l limit 1;
  if found then
    if v_l < (select min(s.lunes) from app.semanas_cobrables(v_org, v_hoy) s) then
      raise exception 'la semana del % es de una gestión anterior: se regulariza aparte', v_l using errcode = 'P0001';
    end if;
    raise exception 'la semana del % aún no se puede cobrar: solo hasta la semana siguiente', v_l using errcode = 'P0001';
  end if;

  -- 1) plan (compartido) 2) periodo 3) todas las cajas por id, antes de la primera operación
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_ci from app.caja k where k.org_id = v_org and k.tipo = 'ingresos' and k.moneda = 'BOB';
  if not found then
    raise exception 'falta configurar la caja de ingresos en Bs (guardar_caja)' using errcode = 'P0001';
  end if;
  if p_ahorro is not null then
    select * into v_ca from app.caja k where k.org_id = v_org and k.tipo = 'ahorro' and k.moneda = 'BOB';
    if not found then
      raise exception 'falta configurar la caja de ahorro en Bs (guardar_caja)' using errcode = 'P0001';
    end if;
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_ci.id, v_ca.id) order by k.id for update;

  -- 4) conceptos (por id; con ellos bloqueados, la tarifa leída es la que registrar_operacion aplicará)
  perform 1 from app.concepto k where k.org_id = v_org and (k.uso = 'hoja' or (p_ahorro is not null and k.uso = 'ahorro')) order by k.id for share;
  select * into v_hoja from app.concepto k where k.org_id = v_org and k.uso = 'hoja';
  if not found then
    raise exception 'falta configurar el concepto de hoja de ruta (fijar_uso_concepto)' using errcode = 'P0001';
  end if;
  if p_ahorro is not null then
    select * into v_aho from app.concepto k where k.org_id = v_org and k.uso = 'ahorro';
    if not found then
      raise exception 'falta configurar el concepto de ahorro (fijar_uso_concepto)' using errcode = 'P0001';
    end if;
  end if;
  if not v_hoja.activo then
    raise exception 'el concepto de hoja de ruta % está inactivo', v_hoja.codigo using errcode = 'P0001';
  end if;
  if not (v_rol = any (v_hoja.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para cobrar hojas de ruta' using errcode = '42501';
  end if;
  if p_ahorro is not null then
    if not v_aho.activo then
      raise exception 'el concepto de ahorro % está inactivo', v_aho.codigo using errcode = 'P0001';
    end if;
    -- AUX registra ahorro solo por aquí (junto a la hoja): no está ni puede estar habilitado en el concepto.
    if v_rol <> 'AUX' and not (v_rol = any (v_aho.roles_habilitados)) then
      raise exception 'tu rol no está habilitado para registrar ahorro' using errcode = '42501';
    end if;
  end if;
  select t.precio into v_precio from app.tarifa t
  where t.org_id = v_org and t.concepto_id = v_hoja.id and t.vigente_desde <= v_hoy order by t.vigente_desde desc limit 1;
  if not found then
    raise exception 'falta la tarifa vigente del concepto % (guardar_tarifa)', v_hoja.codigo using errcode = 'P0001';
  end if;
  v_total := v_precio * cardinality(v_lunes) + coalesce(p_ahorro, 0);
  if v_total <> p_total_esperado then
    raise exception 'el total cambió: ahora es Bs % y esperabas Bs %', v_total, p_total_esperado using errcode = 'P0001';
  end if;

  -- 4b) vehículo y titular (la transferencia o la baja esperan a este cobro, y viceversa)
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for share;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if v_veh.baja_fecha is not null then
    raise exception 'el vehículo está dado de baja' using errcode = 'P0001';
  end if;
  select t.persona_id into v_titular from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null;
  if not found then
    raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001';
  end if;
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_titular for share;

  -- Semanas ya pagadas (con el mensaje claro; el índice del kardex es la última defensa).
  select h.semana, h.gestion, app.recibo_texto(o.serie, o.numero) into v_sem, v_ges, v_pagada
  from unnest(v_lunes) l
  cross join lateral app.semana_operativa(v_org, l) so
  join app.kardex_hoja h on h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = so.gestion
                        and h.semana = so.semana and h.anulada_por is null
  join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  order by l limit 1;
  if found then
    raise exception 'la semana % de % ya está pagada (%)', v_sem, v_ges, v_pagada using errcode = 'P0001';
  end if;

  -- Operaciones (sin contabilizar), de la semana más antigua a la más nueva.
  foreach v_l in array v_lunes loop
    v_i := v_i + 1;
    select so.gestion, so.semana into v_s from app.semana_operativa(v_org, v_l) so;
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':' || v_i, 'sentido', 'entrada', 'caja', v_ci.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_hoja.codigo, 'cantidad', 1,
        'semana', v_s.semana, 'gestion', v_s.gestion))), false);
  end loop;
  if p_ahorro is not null then
    -- El recibo de ahorro lleva la semana y la gestión operativas de hoy, guardadas en su línea: imprimirlo (original o copia) no recalcula con el calendario
    -- de ese momento. En un día sin semana (entre dos gestiones) quedan nulas y el recibo las deja en blanco, antes y después.
    select so.gestion, so.semana into v_s from app.semana_operativa(v_org, v_hoy) so;
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':ahorro', 'sentido', 'entrada', 'caja', v_ca.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_aho.codigo, 'cantidad', 1, 'importe', p_ahorro,
        'semana', v_s.semana, 'gestion', v_s.gestion))), false);
  end if;
  -- Defensa barata contra una carrera estrecha (el uso del concepto cambió a mitad de camino y la tarifa se leyó sin bloqueo):
  -- lo registrado debe sumar lo que el cajero vio.
  if (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) is distinct from p_total_esperado then
    raise exception 'el total cambió: ahora es Bs % y esperabas Bs %',
      (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null), p_total_esperado
      using errcode = 'P0001';
  end if;
  -- Después de todas las operaciones, los asientos. Sin plan o regla quedan pendientes: la ventanilla no se frena.
  foreach v_id in array v_ids loop
    perform app.contabilizar_operacion(v_id);
  end loop;
  return app.cobro_resultado(v_org, p_clave);
end $$;

create or replace function public.semanas_vehiculo(p_vehiculo uuid)
returns table (lunes date, gestion int, semana int, actual boolean, recibo text, pagada_el timestamptz)
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  if p_vehiculo is null or not exists (select 1 from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo) then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  return query
  select s.lunes, s.gestion, s.semana, s.actual, app.recibo_texto(o.serie, o.numero), o.created_at
  from app.semanas_cobrables(v_org, app.hoy(v_org)) s
  left join app.kardex_hoja h on h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = s.gestion and h.semana = s.semana
                              and h.anulada_por is null
  left join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  order by s.lunes;
end $$;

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
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and (o.serie not in ('HR', 'AH') or o.revierte_a is not null)) then
    raise exception 'este recibo aún no tiene formato' using errcode = 'P0001';
  end if;
  -- El monto en letras del recibo AH solo cubre 0,10 a 999.999,99: fuera de eso no se imprime ni se registra.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie = 'AH' and (o.total < 0.10 or o.total > 999999.99)) then
    raise exception 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)' using errcode = 'P0001';
  end if;
  -- El formato imprime una sola línea por recibo: los de cobro tienen exactamente una; si no, no se imprime a medias.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (select count(*) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id) <> 1) then
    raise exception 'este recibo no tiene el formato de una sola línea' using errcode = 'P0001';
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
      'cantidad', l.cantidad, 'precio', coalesce(l.precio, l.importe), 'importe', l.importe, 'total', o.total) as j
    from unnest(p_operaciones) with ordinality p (id, ord)
    join app.operacion o on o.org_id = v_org and o.id = p.id
    join app.org g on g.id = o.org_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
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

revoke execute on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric), public.semanas_vehiculo(uuid), public.imprimir_recibos(uuid[])
  from public, anon;
grant execute on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric), public.semanas_vehiculo(uuid), public.imprimir_recibos(uuid[])
  to authenticated;
