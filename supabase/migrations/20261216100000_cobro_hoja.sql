-- AUX-01: cobro de hojas de ruta y ahorro en ventanilla. Solo base de datos.
-- Una hoja = una operación = un número HR (cada hoja lleva una sola semana). Cobrar N semanas crea N operaciones HR y, como
-- máximo, una AH, unidas por grupo_id. Orden de bloqueos (plan CTB-02a, punto 12): clave del grupo -> plan (compartido) ->
-- periodo -> cajas por id (TODAS, antes de la primera operación) -> conceptos -> vehículo y persona -> series. Se registra todo
-- con p_contabilizar = false y se contabiliza al final.

-- ---------------------------------------------------------------- concepto.uso
-- Qué concepto es «la hoja» y cuál «el ahorro»: la ventanilla no recibe el concepto, lo resuelve el servidor.
alter table app.concepto
  add column uso text,
  add constraint concepto_uso_valor check (uso in ('hoja', 'ahorro')),
  add constraint concepto_uso_naturaleza check (uso is null
    or (uso = 'hoja' and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not importe_libre)
    or (uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre));
create unique index concepto_uso_unico on app.concepto (org_id, uso) where uso is not null;

-- Mueve el uso al concepto indicado (p_concepto null lo quita). El concepto que lo tenía lo pierde.
create function public.fijar_uso_concepto(p_uso text, p_concepto text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_uso is null or p_uso not in ('hoja', 'ahorro') then
    raise exception 'uso inválido: hoja o ahorro' using errcode = 'P0001';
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
  update app.concepto set uso = null where org_id = v_org and uso = p_uso and id is distinct from v_id;
  if v_id is not null then
    update app.concepto set uso = p_uso where id = v_id;
  end if;
end $$;

-- Mensaje claro cuando algo (fijar_uso_concepto o guardar_concepto) deja a un concepto con un uso que no le corresponde. Un trigger
-- y no una copia de guardar_concepto: así esa función queda como la define CAT-01. El constraint sigue siendo la defensa de fondo.
create function app.concepto_uso_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.uso is not null and not (
       (new.uso = 'hoja' and new.naturaleza in ('ingreso_libre', 'ingreso_restringido') and not new.importe_libre)
       or (new.uso = 'ahorro' and new.naturaleza = 'ahorro' and new.importe_libre)) then
    raise exception 'el uso hoja exige un concepto de ingreso (libre o restringido) con tarifa (importe_libre = false); '
      'el uso ahorro, naturaleza ahorro con importe libre. Quita o mueve el uso con fijar_uso_concepto' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.concepto_uso_validar() from public, anon, authenticated;
create trigger concepto_uso_validar before insert or update on app.concepto for each row execute function app.concepto_uso_validar();

-- ---------------------------------------------------------------- kardex de hojas
-- Qué semanas tiene pagadas cada vehículo. Se llena sola al insertar una línea de un concepto con uso hoja (también por SQL
-- directo) y se libera sola al anular. Deriva de operaciones inmutables que ya guardan autor y fecha: no se audita (excepción
-- CTB-02, como las operaciones; auditarla duplicaría cada cobro en la bitácora).
create table app.kardex_hoja (
  org_id uuid not null references app.org (id),
  operacion_id uuid primary key,
  vehiculo_id uuid not null,
  gestion int not null check (gestion between 2000 and 2200), -- año ISO
  semana int not null check (semana between 1 and 53), -- semana ISO
  anulada_por uuid, -- operación que anuló el cobro; null si sigue vigente
  check (anulada_por is null or anulada_por <> operacion_id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  foreign key (org_id, anulada_por) references app.operacion (org_id, id)
);
-- VAL-07: una semana vigente por vehículo. Anular la libera.
create unique index kardex_hoja_semana_unica on app.kardex_hoja (org_id, vehiculo_id, gestion, semana) where anulada_por is null;
create index kardex_hoja_anulada on app.kardex_hoja (org_id, anulada_por) where anulada_por is not null;
create index operacion_grupo on app.operacion (org_id, grupo_id) where grupo_id is not null;

-- Solo el trigger de las líneas la escribe (pg_trigger_depth() > 1: el UPDATE o INSERT ocurre dentro de otro trigger), y lo único
-- que cambia es anulada_por, de null a una operación. El resto, también para el dueño de la base, se rechaza.
create function app.kardex_hoja_guardia() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if pg_trigger_depth() > 1 then
    if tg_op = 'INSERT' then
      return new;
    elsif tg_op = 'UPDATE' and old.anulada_por is null and new.anulada_por is not null
          and (new.org_id, new.operacion_id, new.vehiculo_id, new.gestion, new.semana)
              is not distinct from (old.org_id, old.operacion_id, old.vehiculo_id, old.gestion, old.semana) then
      return new;
    end if;
  end if;
  raise exception 'el kardex de hojas lo escribe el sistema al registrar o anular un cobro' using errcode = 'P0001';
end $$;
revoke execute on function app.kardex_hoja_guardia() from public, anon, authenticated;
create trigger kardex_escritura before insert or update or delete on app.kardex_hoja for each row execute function app.kardex_hoja_guardia();
create trigger kardex_truncar before truncate on app.kardex_hoja for each statement execute function app.kardex_hoja_guardia();
alter table app.kardex_hoja enable always trigger kardex_escritura;
alter table app.kardex_hoja enable always trigger kardex_truncar;

-- «HR 004881»
create function app.recibo_texto(p_serie text, p_numero bigint) returns text
language sql immutable set search_path = ''
as $$ select p_serie || ' ' || lpad(p_numero::text, 6, '0') $$;
revoke execute on function app.recibo_texto(text, bigint) from public, anon, authenticated;

create function app.kardex_hoja_registrar() returns trigger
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
  if new.semana < 1 or new.semana > extract(week from make_date(new.gestion, 12, 28))::int then
    raise exception 'la gestión % no tiene semana % (tiene % semanas)', new.gestion, new.semana, extract(week from make_date(new.gestion, 12, 28))::int
      using errcode = 'P0001';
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
revoke execute on function app.kardex_hoja_registrar() from public, anon, authenticated;
create trigger kardex_hoja_registrar after insert on app.operacion_linea for each row execute function app.kardex_hoja_registrar();

-- RLS: ADM y CON leen todo; AUX solo las semanas de sus propios recibos (la RLS de operacion aplica dentro de la subconsulta).
alter table app.kardex_hoja enable row level security;
grant select on app.kardex_hoja to authenticated;
create policy kardex_hoja_select on app.kardex_hoja for select to authenticated
  using (org_id = (select app.org_actual())
         and exists (select 1 from app.operacion o where o.org_id = kardex_hoja.org_id and o.id = kardex_hoja.operacion_id));

-- ---------------------------------------------------------------- semanas ISO
-- Semanas que se pueden cobrar con la fecha p_hoy: las de su año ISO hasta la actual, más la siguiente (aunque sea del otro año).
-- Como máximo 54 (año de 53 semanas, en su semana 53): es el tope de cobrar_hojas, así todo lo que se muestra se puede cobrar.
-- Función pura: la fecha es argumento para probar los cambios de año sin tocar el reloj.
create function app.semanas_cobrables(p_hoy date) returns table (lunes date, gestion int, semana int, actual boolean)
language sql immutable set search_path = ''
as $$
  with b as (
    select p_hoy - (extract(isodow from p_hoy)::int - 1) as cur,
           make_date(extract(isoyear from p_hoy)::int, 1, 4) - (extract(isodow from make_date(extract(isoyear from p_hoy)::int, 1, 4))::int - 1) as ini)
  select b.ini + 7 * k, extract(isoyear from b.ini + 7 * k)::int, extract(week from b.ini + 7 * k)::int, b.ini + 7 * k = b.cur
  from b cross join generate_series(0, (b.cur - b.ini) / 7 + 1) k
  order by 1
$$;
revoke execute on function app.semanas_cobrables(date) from public, anon, authenticated;

-- ---------------------------------------------------------------- cobrar
-- {grupo, total, recibos: [...]}: hojas por número y el ahorro al final. Sale del propio grupo, no del concepto actual. «anulado»
-- avisa, en una repetición, de los recibos que se anularon después de cobrarlos.
create function app.cobro_resultado(p_org uuid, p_grupo uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('grupo', p_grupo, 'total', coalesce(sum(r.importe), 0),
    'recibos', coalesce(jsonb_agg(jsonb_build_object('operacion_id', r.id, 'serie', r.serie, 'numero', r.numero, 'uso', r.uso,
                                                      'gestion', r.gestion, 'semana', r.semana, 'importe', r.importe, 'anulado', r.anulado)
                                  order by (r.uso <> 'hoja'), r.numero), '[]'::jsonb))
  from (select o.id, o.serie, o.numero, case when h.operacion_id is not null then 'hoja' else 'ahorro' end as uso,
               l.gestion, l.semana, l.importe,
               exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado
        from app.operacion o
        join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
        left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
        where o.org_id = p_org and o.grupo_id = p_grupo and o.revierte_a is null) r
$$;
revoke execute on function app.cobro_resultado(uuid, uuid) from public, anon, authenticated;

-- Cobra las semanas p_lunes (lunes ISO) del vehículo, más un ahorro opcional, a nombre del titular vigente, con la fecha de hoy.
-- p_clave identifica el intento: repetirlo con los mismos datos devuelve los mismos recibos. p_total_esperado es el total que vio
-- el cajero: si el precio cambió, no se cobra otro.
create function public.cobrar_hojas(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_ahorro numeric, p_total_esperado numeric) returns jsonb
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
  if p_lunes is null or array_ndims(p_lunes) is distinct from 1 or cardinality(p_lunes) not between 1 and 54 then
    raise exception 'las semanas deben ser una lista de 1 a 54 lunes' using errcode = 'P0001';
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
              and h.gestion = extract(isoyear from l) and h.semana = extract(week from l))) then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    return app.cobro_resultado(v_org, p_clave);
  end if;

  -- Semanas cobrables con la fecha de hoy (zona de la org).
  v_hoy := app.hoy(v_org);
  select array_agg(l order by l) into v_lunes from unnest(p_lunes) l;
  select l into v_l from unnest(v_lunes) l where l not in (select s.lunes from app.semanas_cobrables(v_hoy) s) order by l limit 1;
  if found then
    if v_l < (select min(s.lunes) from app.semanas_cobrables(v_hoy) s) then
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
  join app.kardex_hoja h on h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = extract(isoyear from l)
                        and h.semana = extract(week from l) and h.anulada_por is null
  join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  order by l limit 1;
  if found then
    raise exception 'la semana % de % ya está pagada (%)', v_sem, v_ges, v_pagada using errcode = 'P0001';
  end if;

  -- Operaciones (sin contabilizar), de la semana más antigua a la más nueva.
  foreach v_l in array v_lunes loop
    v_i := v_i + 1;
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':' || v_i, 'sentido', 'entrada', 'caja', v_ci.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_hoja.codigo, 'cantidad', 1,
        'semana', extract(week from v_l)::int, 'gestion', extract(isoyear from v_l)::int))), false);
  end loop;
  if p_ahorro is not null then
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':ahorro', 'sentido', 'entrada', 'caja', v_ca.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_aho.codigo, 'cantidad', 1, 'importe', p_ahorro))), false);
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

-- ---------------------------------------------------------------- consultas de ventanilla
-- Semanas de la gestión ISO de hoy hasta la actual, más la siguiente. AUX no lee el kardex de otros: va por definer.
create function public.semanas_vehiculo(p_vehiculo uuid)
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
  from app.semanas_cobrables(app.hoy(v_org)) s
  left join app.kardex_hoja h on h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = s.gestion and h.semana = s.semana
                              and h.anulada_por is null
  left join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  order by s.lunes;
end $$;

-- Cobros por grupo hechos hoy por el propio usuario, del más nuevo al más viejo. El total no cuenta lo anulado.
create function public.ultimos_cobros(p_limite int default 10)
returns table (grupo uuid, hora timestamptz, placa text, titular text, recibos text[], total numeric, anulado boolean, parcial boolean)
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  if p_limite is null or p_limite not between 1 and 50 then
    raise exception 'el límite es de 1 a 50 cobros' using errcode = 'P0001';
  end if;
  return query
  select g.grupo_id, g.hora,
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = g.vehiculo_id
            and vp.vigente_desde <= g.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= g.fecha)
            order by vp.vigente_desde desc limit 1),
         (select p.nombre from app.persona p where p.org_id = v_org and p.id = g.persona_id),
         g.recibos, g.total, g.n_anuladas = g.n, g.n_anuladas > 0 and g.n_anuladas < g.n
  from (
    select o.grupo_id, min(o.created_at) as hora, min(o.fecha) as fecha, (array_agg(o.vehiculo_id))[1] as vehiculo_id,
           (array_agg(o.persona_id))[1] as persona_id,
           array_agg(app.recibo_texto(o.serie, o.numero) order by not x.es_hoja, o.numero) as recibos,
           coalesce(sum(o.total) filter (where not x.anulada), 0) as total,
           count(*) filter (where x.anulada) as n_anuladas, count(*) as n
    from app.operacion o
    cross join lateral (select exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulada,
                               exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id) as es_hoja) x
    where o.org_id = v_org and o.creado_por = auth.uid() and o.revierte_a is null and o.grupo_id is not null
      and o.idempotency_key like 'cobro:%' and o.fecha = app.hoy(v_org)
    group by o.grupo_id) g
  order by g.hora desc, g.grupo_id
  limit p_limite;
end $$;

-- ---------------------------------------------------------------- vista (columna nueva al final)
create or replace view public.v_conceptos with (security_invoker = true) as
  select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo,
         c.importe_libre, c.roles_habilitados,
         (select t.precio from app.tarifa t where t.org_id = c.org_id and t.concepto_id = c.id and not c.importe_libre
            and t.vigente_desde <= h.hoy order by t.vigente_desde desc limit 1) as precio_vigente,
         case when (select app.rol_actual()) in ('ADM', 'CON') then exists (
           select 1 from app.regla_contable r where r.org_id = c.org_id and r.concepto_id = c.id and r.vigente_desde <= h.hoy) end as tiene_regla,
         c.uso
  from app.concepto c
  left join app.centro_costo f on f.org_id = c.org_id and f.id = c.centro_costo_id
  join app.org o on o.id = c.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;

-- ---------------------------------------------------------------- permisos
revoke execute on function
  public.fijar_uso_concepto(text, text),
  public.cobrar_hojas(uuid, uuid, date[], numeric, numeric),
  public.semanas_vehiculo(uuid),
  public.ultimos_cobros(int)
from public, anon;
grant execute on function
  public.fijar_uso_concepto(text, text),
  public.cobrar_hojas(uuid, uuid, date[], numeric, numeric),
  public.semanas_vehiculo(uuid),
  public.ultimos_cobros(int)
to authenticated;
