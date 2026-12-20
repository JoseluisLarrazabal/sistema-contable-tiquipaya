-- KAR-03 y AUX-02: nivelación de hojas y frecuencias (radiomóviles y volquetas). Solo base de datos.
-- Reglas de la contadora (entrega 01, 17-dic): la primera hoja de la gestión G exige que G-1 tenga al menos 48 hojas (52 si no compró
-- ninguna); lo que falta se nivela de una vez, a la tarifa de hoy. Los radiomóviles pagan una frecuencia por semana y las volquetas una por año.
-- Los cuatro cobros (hoja, nivelación, frecuencia semanal, frecuencia anual) comparten UNA función, app.cobrar: idempotencia, total esperado,
-- orden de bloqueos y candado del calendario viven ahí. Orden de bloqueos: clave del grupo -> calendario (compartido) -> plan (compartido)
-- -> periodo -> cajas por id -> conceptos -> vehículo (compartido; EXCLUSIVO al nivelar y al corregir hojas previas) -> persona -> series.

-- ---------------------------------------------------------------- usos de concepto
alter table app.concepto
  drop constraint concepto_uso_valor,
  drop constraint concepto_uso_naturaleza,
  add constraint concepto_uso_valor check (uso in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual')),
  add constraint concepto_uso_naturaleza check (uso is null
    or (uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre)
    or (uso <> 'ahorro' and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not importe_libre));

create or replace function app.concepto_uso_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.uso is not null and not (
       (new.uso = 'ahorro' and new.naturaleza = 'ahorro' and new.importe_libre)
       or (new.uso <> 'ahorro' and new.naturaleza in ('ingreso_libre', 'ingreso_restringido') and not new.importe_libre)) then
    raise exception 'el uso hoja exige un concepto de ingreso (libre o restringido) con tarifa (importe_libre = false), igual que nivelacion, frecuencia_semanal y '
      'frecuencia_anual; el uso ahorro, naturaleza ahorro con importe libre. Quita o mueve el uso con fijar_uso_concepto' using errcode = 'P0001';
  end if;
  return new;
end $$;

create or replace function public.fijar_uso_concepto(p_uso text, p_concepto text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_otro text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_uso is null or p_uso not in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual') then
    raise exception 'uso inválido: hoja, ahorro, nivelacion, frecuencia_semanal o frecuencia_anual' using errcode = 'P0001';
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

-- ---------------------------------------------------------------- mínimos por gestión
-- minimo_hojas (48) ya existe; el mínimo de quien no compró ninguna hoja (52) es nuevo. Sin fila de gestión rigen 48 y 52.
alter table app.parametro_gestion add column minimo_hojas_cero int not null default 52 check (minimo_hojas_cero between 1 and 52);

-- ---------------------------------------------------------------- kardex de cobros (nivelación y frecuencias)
create table app.kardex_cobro (
  org_id uuid not null references app.org (id),
  operacion_id uuid primary key,
  vehiculo_id uuid not null,
  tipo text not null check (tipo in ('nivelacion', 'frecuencia_semanal', 'frecuencia_anual')),
  gestion int not null check (gestion between 2000 and 2200), -- gestión operativa
  semana int check (semana between 1 and 52), -- solo la frecuencia semanal
  cantidad int not null check (cantidad between 1 and 52), -- hojas niveladas; 1 en las frecuencias
  anulada_por uuid, -- operación que anuló el cobro; null si sigue vigente
  check ((tipo = 'frecuencia_semanal') = (semana is not null)),
  check (tipo = 'nivelacion' or cantidad = 1),
  check (anulada_por is null or anulada_por <> operacion_id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  foreign key (org_id, anulada_por) references app.operacion (org_id, id)
);
-- Una frecuencia viva por vehículo, gestión y semana (o gestión, la anual). Anular la libera. La nivelación no lleva unicidad:
-- el faltante lo decide el cálculo, y dos nivelaciones del mismo vehículo se serializan con el candado del vehículo.
create unique index kardex_cobro_semanal on app.kardex_cobro (org_id, vehiculo_id, gestion, semana) where tipo = 'frecuencia_semanal' and anulada_por is null;
create unique index kardex_cobro_anual on app.kardex_cobro (org_id, vehiculo_id, gestion) where tipo = 'frecuencia_anual' and anulada_por is null;
create index kardex_cobro_nivelacion on app.kardex_cobro (org_id, vehiculo_id, gestion) where tipo = 'nivelacion' and anulada_por is null;
create index kardex_cobro_anulada on app.kardex_cobro (org_id, anulada_por) where anulada_por is not null;

-- No se audita (como kardex_hoja): deriva de operaciones inmutables que ya guardan autor y fecha.
-- Como la de kardex_hoja: solo el trigger de líneas la escribe y lo único que cambia es anulada_por, de null a una operación.
create function app.kardex_cobro_guardia() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if pg_trigger_depth() > 1 then
    if tg_op = 'INSERT' then
      return new;
    elsif tg_op = 'UPDATE' and old.anulada_por is null and new.anulada_por is not null
          and to_jsonb(new) - 'anulada_por' = to_jsonb(old) - 'anulada_por' then
      return new;
    end if;
  end if;
  raise exception 'el kardex de cobros lo escribe el sistema al registrar o anular un cobro' using errcode = 'P0001';
end $$;
revoke execute on function app.kardex_cobro_guardia() from public, anon, authenticated;
create trigger kardex_escritura before insert or update or delete on app.kardex_cobro for each row execute function app.kardex_cobro_guardia();
create trigger kardex_truncar before truncate on app.kardex_cobro for each statement execute function app.kardex_cobro_guardia();
alter table app.kardex_cobro enable always trigger kardex_escritura;
alter table app.kardex_cobro enable always trigger kardex_truncar;

alter table app.kardex_cobro enable row level security;
grant select on app.kardex_cobro to authenticated;
create policy kardex_cobro_select on app.kardex_cobro for select to authenticated
  using (org_id = (select app.org_actual())
         and exists (select 1 from app.operacion o where o.org_id = kardex_cobro.org_id and o.id = kardex_cobro.operacion_id));

-- Un solo trigger para los dos kardex (misma función que 20261220: create or replace; el nombre queda por el trigger).
-- Una anulación libera lo que su original tenía en cualquiera de los dos; una línea de hoja, nivelación o frecuencia va sola en su operación.
create or replace function app.kardex_hoja_registrar() returns trigger
language plpgsql security definer set search_path = ''
as $$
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
      select app.recibo_texto(o.serie, o.numero) into v_pagada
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
    select app.recibo_texto(o.serie, o.numero) into v_pagada
    from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
    where c.org_id = new.org_id and c.vehiculo_id = v_o.vehiculo_id and c.tipo = v_uso and c.gestion = new.gestion
      and c.semana is not distinct from new.semana and c.anulada_por is null;
    if v_uso = 'frecuencia_anual' then
      raise exception 'la frecuencia anual de % ya está pagada (%)', new.gestion, v_pagada using errcode = 'P0001';
    end if;
    raise exception 'la frecuencia de la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
  end;
  return null;
end $$;

-- El calendario de una gestión tampoco cambia con frecuencias semanales vendidas: se podría cobrar dos veces el mismo lunes. (Las hojas previas y
-- la nivelación van por gestión, no por semana, y no dependen del lunes de inicio: no necesitan esta guarda.)
create or replace function public.configurar_gestion_hojas(p_gestion int, p_inicio date) returns uuid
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
  if exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.gestion = p_gestion and c.tipo = 'frecuencia_semanal' and c.anulada_por is null) then
    raise exception 'ya hay frecuencias semanales vendidas en la gestión %: el calendario no se cambia', p_gestion using errcode = 'P0001';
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

-- ---------------------------------------------------------------- estado de la configuración (parte de 20261223100000)
-- Suma al estado el uso nivelación (requisito) y los de frecuencia (aviso solo si hay vehículos de la modalidad); todos con tarifa y habilitados para AUX.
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
end $$;

-- ---------------------------------------------------------------- hojas previas
-- Hojas que un vehículo compró en una gestión en el sistema anterior, o su exención (vehículo nuevo), con motivo. Solo la escribe
-- guardar_hojas_previas (CON). Deriva de lo que la contadora carga: se audita, con su historia de correcciones.
create table app.hoja_previa (
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  gestion int not null check (gestion between 2000 and 2200),
  hojas int not null check (hojas between 0 and 52),
  exento boolean not null default false,
  motivo text,
  actualizado_por uuid default auth.uid() references auth.users (id),
  updated_at timestamptz not null default now(),
  primary key (org_id, vehiculo_id, gestion),
  check (not exento or (hojas = 0 and btrim(coalesce(motivo, '')) <> '')),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id)
);
select app.auditar_tabla('app.hoja_previa');
alter table app.hoja_previa enable row level security;
grant select on app.hoja_previa to authenticated;
create policy hoja_previa_select on app.hoja_previa for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- ---------------------------------------------------------------- faltante: el único cálculo
-- Estado de un vehículo en la gestión p_gestion. p_extra: hojas de esa gestión que se compran en este mismo cobro y aún no están en el kardex.
--   al_dia / falta: base = hojas vivas + previas; mínimo = mínimo_hojas_cero (52) si base es 0, si no minimo_hojas (48);
--                   faltante = max(0, mínimo - base - nivelado). Exento: al_dia sin cuenta.
--   sin_datos: sin previas ni exención y el sistema no cubrió toda la gestión (la org se creó después de su inicio).
-- Si el sistema sí la cubrió y el vehículo se creó después de que terminó, está exento sin cargar nada.
create function app.faltante_hojas(p_org uuid, p_vehiculo uuid, p_gestion int, p_extra int default 0)
returns table (estado text, base int, nivelado int, minimo int, faltante int, exento boolean)
language plpgsql set search_path = ''
as $$
declare
  v_prev app.hoja_previa;
  v_ini date := app.inicio_gestion(p_org, p_gestion);
  v_min int;
  v_cero int;
begin
  select * into v_prev from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion;
  select coalesce(max(pg.minimo_hojas), 48), coalesce(max(pg.minimo_hojas_cero), 52) into v_min, v_cero
  from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = p_org and g.anio = p_gestion;
  if v_prev.exento then
    return query select 'al_dia', 0, 0, 0, 0, true;
    return;
  end if;
  if v_prev.vehiculo_id is null then
    if (select (o.created_at at time zone o.zona_horaria)::date from app.org o where o.id = p_org) > v_ini then
      return query select 'sin_datos', 0, 0, 0, 0, false;
      return;
    end if;
    if (select (v.created_at at time zone o.zona_horaria)::date from app.vehiculo v join app.org o on o.id = v.org_id
        where v.org_id = p_org and v.id = p_vehiculo) > v_ini + 363 then
      -- Una baja y un alta con la misma placa no es un vehículo nuevo: si esa placa ya circulaba en la gestión, la contadora carga lo que corresponda.
      -- Cargado tarde: su placa o su titular ya valían antes del fin de G. Y una baja y un alta con la misma placa tampoco es un vehículo nuevo.
      if exists (select 1 from app.vehiculo_placa x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.titularidad x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.vehiculo_placa mp join app.vehiculo_placa vp on vp.org_id = mp.org_id and vp.placa = mp.placa and vp.vehiculo_id <> mp.vehiculo_id
                 where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo and vp.vigente_desde <= v_ini + 363
                   and (vp.vigente_hasta is null or vp.vigente_hasta >= v_ini)) then
        return query select 'sin_datos', 0, 0, 0, 0, false;
        return;
      end if;
      return query select 'al_dia', 0, 0, 0, 0, true;
      return;
    end if;
  end if;
  return query
  select case when x.faltante > 0 then 'falta' else 'al_dia' end, x.base, x.nivelado, x.minimo, x.faltante, false
  from (select b.base, n.nivelado, m.minimo, greatest(0, m.minimo - b.base - n.nivelado) as faltante
        from (select coalesce(v_prev.hojas, 0) + p_extra
                     + (select count(*)::int from app.kardex_hoja h
                        where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulada_por is null) as base) b
        cross join (select coalesce(sum(c.cantidad), 0)::int as nivelado from app.kardex_cobro c
                    where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.tipo = 'nivelacion' and c.anulada_por is null) n
        cross join lateral (select case when b.base = 0 then v_cero else v_min end as minimo) m) x;
end $$;
revoke execute on function app.faltante_hojas(uuid, uuid, int, int) from public, anon, authenticated;

-- CON carga o corrige las hojas previas. Mientras el vehículo no tenga una hoja viva de la gestión siguiente (desde entonces ya se
-- le aplicó el bloqueo con ese dato) ni una nivelación viva de esta. Toma el vehículo en exclusivo: espera a las ventas en curso.
create function public.guardar_hojas_previas(p_vehiculo uuid, p_gestion int, p_hojas int, p_exento boolean, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_veh app.vehiculo;
  v_placa text;
begin
  perform app.exigir_rol('CON');
  if p_vehiculo is null or p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica el vehículo y la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  if coalesce(p_exento, false) then
    if coalesce(p_hojas, 0) <> 0 or btrim(coalesce(p_motivo, '')) = '' then
      raise exception 'una exención lleva 0 hojas y el motivo (por ejemplo, vehículo nuevo)' using errcode = 'P0001';
    end if;
  elsif p_hojas is null or p_hojas not between 0 and 52 then
    raise exception 'las hojas previas van de 0 a 52' using errcode = 'P0001';
  end if;
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  select coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = p_vehiculo and vp.vigente_hasta is null limit 1), v_veh.codigo)
    into v_placa;
  if exists (select 1 from app.kardex_hoja h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion + 1 and h.anulada_por is null) then
    raise exception 'el vehículo % ya compró hojas de la gestión %: las hojas previas de % ya no se corrigen (anula esas hojas primero)',
      v_placa, p_gestion + 1, p_gestion using errcode = 'P0001';
  end if;
  if exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.tipo = 'nivelacion' and c.anulada_por is null) then
    raise exception 'el vehículo % tiene una nivelación vigente de la gestión %: anúlala antes de corregir las hojas previas', v_placa, p_gestion using errcode = 'P0001';
  end if;
  if coalesce(p_hojas, 0) + (select count(*) from app.kardex_hoja h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulada_por is null) > 52 then
    raise exception 'las hojas previas más las vendidas en el sistema pasarían de 52 en la gestión %', p_gestion using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
  values (v_org, p_vehiculo, p_gestion, coalesce(p_hojas, 0), coalesce(p_exento, false), nullif(btrim(p_motivo), ''))
  on conflict (org_id, vehiculo_id, gestion) do update
    set hojas = excluded.hojas, exento = excluded.exento, motivo = excluded.motivo, actualizado_por = auth.uid(), updated_at = now();
end $$;

-- ---------------------------------------------------------------- modalidad
-- Qué se cobra a cada modalidad: hojas (y su nivelación), frecuencia semanal o frecuencia anual. Taxis y minibuses aún no cobran.
create function app.cobra_modalidad(p_modalidad text) returns text
language sql immutable set search_path = ''
as $$ select case p_modalidad when 'hoja_ruta' then 'hoja' when 'camioneta' then 'hoja' when 'radio_movil' then 'frecuencia_semanal'
                              when 'volqueta' then 'frecuencia_anual' end $$;
revoke execute on function app.cobra_modalidad(text) from public, anon, authenticated;

-- Gestión y semana de cada línea de un cobro: una por lunes (hojas y frecuencia semanal) o la gestión sola (nivelación y anual). Calendario de hoy.
create function app.cobro_items(p_org uuid, p_uso text, p_lunes date[], p_gestion int) returns table (gestion int, semana int)
language sql stable set search_path = ''
as $$
  select x.gestion, x.semana from (
    select so.gestion, so.semana from unnest(p_lunes) l cross join lateral app.semana_operativa(p_org, l) so where p_uso in ('hoja', 'frecuencia_semanal')
    union all
    select p_gestion, null::int where p_uso not in ('hoja', 'frecuencia_semanal')) x
  order by x.gestion, x.semana
$$;
revoke execute on function app.cobro_items(uuid, text, date[], int) from public, anon, authenticated;

-- Resultado del grupo, ahora con la cantidad y el uso de cada recibo (hoja, nivelacion, frecuencia_semanal, frecuencia_anual o ahorro).
create or replace function app.cobro_resultado(p_org uuid, p_grupo uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('grupo', p_grupo, 'total', coalesce(sum(r.importe), 0),
    'recibos', coalesce(jsonb_agg(jsonb_build_object('operacion_id', r.id, 'serie', r.serie, 'numero', r.numero, 'uso', r.uso,
                                                      'gestion', r.gestion, 'semana', r.semana, 'cantidad', r.cantidad::int, 'importe', r.importe,
                                                      'anulado', r.anulado)
                                  order by (r.uso = 'ahorro'), r.numero), '[]'::jsonb))
  from (select o.id, o.serie, o.numero, case when h.operacion_id is not null then 'hoja' else coalesce(c.tipo, 'ahorro') end as uso,
               l.gestion, l.semana, l.cantidad, l.importe,
               exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado
        from app.operacion o
        join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
        left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
        left join app.kardex_cobro c on c.org_id = o.org_id and c.operacion_id = o.id
        where o.org_id = p_org and o.grupo_id = p_grupo and o.revierte_a is null) r
$$;

-- ---------------------------------------------------------------- el cobro (una sola copia de la lógica de dinero)
-- p_uso: hoja | nivelacion | frecuencia_semanal | frecuencia_anual. p_lunes solo en hoja y frecuencia_semanal; p_gestion solo en las otras dos;
-- p_ahorro solo en hoja. Lo llaman las RPC públicas, que fijan el uso.
create function app.cobrar(p_uso text, p_clave uuid, p_vehiculo uuid, p_lunes date[], p_gestion int, p_ahorro numeric, p_total_esperado numeric)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_semanal boolean := p_uso in ('hoja', 'frecuencia_semanal');
  v_et text := case p_uso when 'hoja' then 'hojas de ruta' when 'nivelacion' then 'la nivelación'
                          when 'frecuencia_semanal' then 'la frecuencia semanal' else 'la frecuencia anual' end;
  v_hoy date;
  v_lunes date[];
  v_l date;
  v_i int;
  v_ci app.caja;
  v_ca app.caja;
  v_con app.concepto;
  v_aho app.concepto;
  v_precio numeric;
  v_total numeric;
  v_cant int := 1;
  v_veh app.vehiculo;
  v_placa text;
  v_corresponde text;
  v_titular uuid;
  v_gs int[];
  v_ss int[];
  v_f record;
  v_g int;
  v_n bigint;
  v_ids uuid[] := array[]::uuid[];
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  if p_uso is null or p_uso not in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual') then
    raise exception 'uso de cobro inválido' using errcode = 'P0001';
  end if;
  if p_clave is null or p_vehiculo is null then
    raise exception 'la clave y el vehículo son obligatorios' using errcode = 'P0001';
  end if;
  if p_total_esperado is null or p_total_esperado <= 0 or p_total_esperado <> round(p_total_esperado, 2) then
    raise exception 'indica el total que viste en pantalla (mayor que cero, hasta 2 decimales)' using errcode = 'P0001';
  end if;
  if v_semanal then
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
  elsif p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  if p_ahorro is not null and (p_uso <> 'hoja' or p_ahorro <= 0 or p_ahorro <> round(p_ahorro, 2) or p_ahorro > 9999999999999999.99) then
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
             and not exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
             and not exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id)) is distinct from p_ahorro
       -- lo cobrado (uso:gestión:semana de cada recibo que no es ahorro) debe ser lo que se pide ahora
       or (select coalesce(array_agg(y.t order by y.t), '{}') from (
             select 'hoja:' || h.gestion || ':' || h.semana as t from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
             where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
             union all
             select c.tipo || ':' || c.gestion || ':' || coalesce(c.semana, 0) from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
             where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) y)
          is distinct from (select coalesce(array_agg(p_uso || ':' || x.gestion || ':' || coalesce(x.semana, 0) order by p_uso || ':' || x.gestion || ':' || coalesce(x.semana, 0)), '{}')
                            from app.cobro_items(v_org, p_uso, p_lunes, p_gestion) x) then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    return app.cobro_resultado(v_org, p_clave);
  end if;

  -- El calendario no cambia mientras se cobra (configurar_gestion_hojas lo pide exclusivo).
  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  v_hoy := app.hoy(v_org);
  if v_semanal then
    -- Semanas cobrables con la fecha de hoy (zona de la org).
    select array_agg(l order by l) into v_lunes from unnest(p_lunes) l;
    select l into v_l from unnest(v_lunes) l where l not in (select s.lunes from app.semanas_cobrables(v_org, v_hoy) s) order by l limit 1;
    if found then
      if v_l < (select min(s.lunes) from app.semanas_cobrables(v_org, v_hoy) s) then
        raise exception 'la semana del % es de una gestión anterior: se regulariza aparte', v_l using errcode = 'P0001';
      end if;
      raise exception 'la semana del % aún no se puede cobrar: solo hasta la semana siguiente', v_l using errcode = 'P0001';
    end if;
  elsif p_uso = 'nivelacion' then
    -- Se nivela la gestión anterior a cualquiera de las que se cobran ahora (en la semana 52 son dos: la actual y la siguiente).
    if not exists (select 1 from app.semanas_cobrables(v_org, v_hoy) s where s.gestion = p_gestion + 1) then
      raise exception 'solo se puede nivelar la gestión % (la anterior a la que se cobra ahora), no la %',
        (select coalesce(string_agg(q.g::text, ' o ' order by q.g), 'ninguna') from (select distinct s.gestion - 1 as g from app.semanas_cobrables(v_org, v_hoy) s) q), p_gestion
        using errcode = 'P0001';
    end if;
  elsif p_gestion not in (extract(year from v_hoy)::int, extract(year from v_hoy)::int + 1) then
    raise exception 'la frecuencia anual se cobra del año en curso (%) o el siguiente (%), no de %',
      extract(year from v_hoy)::int, extract(year from v_hoy)::int + 1, p_gestion using errcode = 'P0001';
  end if;
  select array_agg(x.gestion order by x.gestion, x.semana), array_agg(x.semana order by x.gestion, x.semana) into v_gs, v_ss
  from app.cobro_items(v_org, p_uso, v_lunes, p_gestion) x;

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
  perform 1 from app.concepto k where k.org_id = v_org and (k.uso = p_uso or (p_ahorro is not null and k.uso = 'ahorro')) order by k.id for share;
  select * into v_con from app.concepto k where k.org_id = v_org and k.uso = p_uso;
  if not found then
    raise exception 'falta configurar el concepto de % (fijar_uso_concepto)', replace(v_et, 'hojas de ruta', 'hoja de ruta') using errcode = 'P0001';
  end if;
  if p_ahorro is not null then
    select * into v_aho from app.concepto k where k.org_id = v_org and k.uso = 'ahorro';
    if not found then
      raise exception 'falta configurar el concepto de ahorro (fijar_uso_concepto)' using errcode = 'P0001';
    end if;
  end if;
  if not v_con.activo then
    raise exception 'el concepto de % % está inactivo', replace(v_et, 'hojas de ruta', 'hoja de ruta'), v_con.codigo using errcode = 'P0001';
  end if;
  if not (v_rol = any (v_con.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para cobrar %', v_et using errcode = '42501';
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
  where t.org_id = v_org and t.concepto_id = v_con.id and t.vigente_desde <= v_hoy order by t.vigente_desde desc limit 1;
  if not found then
    raise exception 'falta la tarifa vigente del concepto % (guardar_tarifa)', v_con.codigo using errcode = 'P0001';
  end if;

  -- 4b) vehículo y titular. Compartido en las ventas (la transferencia, la baja y la corrección de hojas previas esperan a este cobro y
  -- viceversa); exclusivo al nivelar. Entre cobros (dos nivelaciones, nivelación y venta) ya serializan las cajas; este candado es el que ordena a la nivelación
  -- frente a guardar_hojas_previas y a la transferencia.
  if p_uso = 'nivelacion' then
    select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  else
    select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for share;
  end if;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if v_veh.baja_fecha is not null then
    raise exception 'el vehículo está dado de baja' using errcode = 'P0001';
  end if;
  select coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = p_vehiculo and vp.vigente_hasta is null limit 1), v_veh.codigo)
    into v_placa;
  v_corresponde := app.cobra_modalidad(v_veh.modalidad);
  if v_corresponde is distinct from replace(p_uso, 'nivelacion', 'hoja') then
    raise exception 'el vehículo % es %: corresponde cobrar %', v_placa, replace(v_veh.modalidad, '_', ' '),
      case v_corresponde when 'hoja' then 'hojas de ruta y su nivelación' when 'frecuencia_semanal' then 'la frecuencia semanal'
           when 'frecuencia_anual' then 'la frecuencia anual' else 'nada (esta modalidad aún no tiene cobro)' end using errcode = 'P0001';
  end if;
  select t.persona_id into v_titular from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null;
  if not found then
    raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001';
  end if;
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_titular for share;

  -- Reglas de la nivelación (con el vehículo ya bloqueado: lo que se lee aquí no cambia hasta el commit).
  if p_uso = 'hoja' then
    for v_g in select distinct g from unnest(v_gs) g loop
      select coalesce((select hp.hojas from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = p_vehiculo and hp.gestion = v_g), 0)
           + (select count(*) from app.kardex_hoja h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = v_g and h.anulada_por is null)
           + (select coalesce(sum(c.cantidad), 0) from app.kardex_cobro c
              where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = v_g and c.tipo = 'nivelacion' and c.anulada_por is null)
           -- las semanas pedidas que ya están pagadas no suman: las rechaza el kardex con el recibo que las tiene
           + (select count(*) from unnest(v_gs, v_ss) x (g, s) where x.g = v_g
              and not exists (select 1 from app.kardex_hoja h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = x.g and h.semana = x.s and h.anulada_por is null))
           into v_n;
      if v_n > 52 then
        raise exception 'las hojas previas, las niveladas y las vendidas de la gestión % pasarían de 52 (%)', v_g, v_placa using errcode = 'P0001';
      end if;
      -- Primera hoja viva de la gestión: la anterior debe estar al día (con las hojas de G-1 que se compran en este mismo cobro).
      if not exists (select 1 from app.kardex_hoja h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = v_g and h.anulada_por is null) then
        select * into v_f from app.faltante_hojas(v_org, p_vehiculo, v_g - 1, (select count(*)::int from unnest(v_gs) x where x = v_g - 1));
        if v_f.estado = 'falta' then
          raise exception 'al vehículo % le faltan % hojas de la gestión %: primero hay que nivelar', v_placa, v_f.faltante, v_g - 1 using errcode = 'P0001';
        elsif v_f.estado = 'sin_datos' then
          raise exception 'falta cargar cuántas hojas compró el vehículo % en %: lo carga la contadora', v_placa, v_g - 1 using errcode = 'P0001';
        end if;
      end if;
    end loop;
  elsif p_uso = 'nivelacion' then
    select * into v_f from app.faltante_hojas(v_org, p_vehiculo, p_gestion);
    if v_f.estado = 'sin_datos' then
      raise exception 'falta cargar cuántas hojas compró el vehículo % en %: lo carga la contadora', v_placa, p_gestion using errcode = 'P0001';
    elsif v_f.faltante = 0 then
      raise exception 'al vehículo % no le falta ninguna hoja de la gestión %', v_placa, p_gestion using errcode = 'P0001';
    end if;
    v_cant := v_f.faltante;
  end if;

  v_total := v_precio * case when v_semanal then cardinality(v_lunes) else v_cant end + coalesce(p_ahorro, 0);
  if v_total <> p_total_esperado then
    raise exception 'el total cambió: ahora es Bs % y esperabas Bs %', v_total, p_total_esperado using errcode = 'P0001';
  end if;

  -- Operaciones (sin contabilizar), de la semana más antigua a la más nueva. Una semana ya pagada la rechaza el trigger del kardex
  -- con el recibo que la tiene, y todo el cobro se deshace.
  for v_k in 1 .. cardinality(v_gs) loop
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':' || v_k, 'sentido', 'entrada', 'caja', v_ci.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_con.codigo, 'cantidad', v_cant,
        'semana', v_ss[v_k], 'gestion', v_gs[v_k]))), false);
  end loop;
  if p_ahorro is not null then
    -- El recibo de ahorro lleva la semana y la gestión operativas de hoy, guardadas en su línea: imprimirlo (original o copia) no recalcula con el calendario
    -- de ese momento. En un día sin semana (entre dos gestiones) quedan nulas y el recibo las deja en blanco, antes y después.
    select so.gestion, so.semana into v_g, v_i from app.semana_operativa(v_org, v_hoy) so;
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':ahorro', 'sentido', 'entrada', 'caja', v_ca.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_aho.codigo, 'cantidad', 1, 'importe', p_ahorro,
        'semana', v_i, 'gestion', v_g))), false);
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
revoke execute on function app.cobrar(text, uuid, uuid, date[], int, numeric, numeric) from public, anon, authenticated;

-- ---------------------------------------------------------------- RPC de cobro
-- Misma firma de siempre: hojas y, opcionalmente, ahorro.
create or replace function public.cobrar_hojas(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_ahorro numeric, p_total_esperado numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('hoja', p_clave, p_vehiculo, p_lunes, null, p_ahorro, p_total_esperado);
end $$;

-- Cobra de una vez el faltante de la gestión p_gestion (la anterior a la de la semana cobrable más reciente), en una operación con cantidad N.
create function public.nivelar_hojas(p_clave uuid, p_vehiculo uuid, p_gestion int, p_total_esperado numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('nivelacion', p_clave, p_vehiculo, null, p_gestion, null, p_total_esperado);
end $$;

-- Radiomóviles: una frecuencia por semana, con las mismas semanas cobrables que las hojas.
create function public.cobrar_frecuencias(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_total_esperado numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('frecuencia_semanal', p_clave, p_vehiculo, p_lunes, null, null, p_total_esperado);
end $$;

-- Volquetas: un pago por gestión, del año en curso o el siguiente.
create function public.cobrar_frecuencia_anual(p_clave uuid, p_vehiculo uuid, p_gestion int, p_total_esperado numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('frecuencia_anual', p_clave, p_vehiculo, null, p_gestion, null, p_total_esperado);
end $$;

-- ---------------------------------------------------------------- lecturas para la pantalla
-- Todo lo que la ventanilla necesita de un vehículo en una llamada. Forma del jsonb:
--   vehiculo {id, codigo, placa, titular, modalidad, baja}
--   cobra: hoja | frecuencia_semanal | frecuencia_anual | null (modalidad sin cobro)
--   concepto {codigo, nombre} | null; precio (vigente hoy) | null; motivo: por qué no se puede cobrar (o null)
--   semanas [{lunes, gestion, semana, actual, operacion_id, recibo, pagada_el}] (hoja y frecuencia_semanal; recibo null = libre)
--   gestiones [{gestion, operacion_id, recibo, pagada_el}] (frecuencia_anual)
--   nivelacion (solo hoja): {gestion, estado (al_dia|falta|sin_datos), exento, base, nivelado, minimo, faltante, precio, total, bloquea, motivo}
--     gestion = la que bloquea la próxima primera hoja (la más antigua si son dos); bloquea = esa venta se rechazará mientras no se nivele o se carguen datos.
create function public.cobro_vehiculo(p_vehiculo uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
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
               'operacion_id', o.id, 'recibo', app.recibo_texto(o.serie, o.numero), 'pagada_el', o.created_at) order by s.lunes), '[]'::jsonb)
      from app.semanas_cobrables(v_org, v_hoy) s
      left join app.kardex_hoja h on v_cobra = 'hoja' and h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = s.gestion and h.semana = s.semana
                                  and h.anulada_por is null
      left join app.kardex_cobro c on v_cobra = 'frecuencia_semanal' and c.org_id = v_org and c.vehiculo_id = v_veh.id and c.tipo = 'frecuencia_semanal'
                                  and c.gestion = s.gestion and c.semana = s.semana and c.anulada_por is null
      left join app.operacion o on o.org_id = v_org and o.id = coalesce(h.operacion_id, c.operacion_id)));
  elsif v_cobra = 'frecuencia_anual' then
    v_res := v_res || jsonb_build_object('gestiones', (
      select jsonb_agg(jsonb_build_object('gestion', g, 'operacion_id', o.id, 'recibo', app.recibo_texto(o.serie, o.numero), 'pagada_el', o.created_at) order by g)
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
end $$;

-- Radiomóviles activos que no pagaron la semana actual, con cuántas semanas de la gestión deben (incluida la actual). Sin semana actual
-- (los días entre dos gestiones) no hay pendientes. Una sola consulta: sin funciones por fila.
create function public.frecuencias_pendientes()
returns table (vehiculo_id uuid, codigo text, placa text, titular text, gestion int, semana int, debe int)
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return query
  select ve.id, ve.codigo, vp.placa, pe.nombre, a.gestion, a.semana, a.semana - coalesce(p.n, 0)::int
  from app.semana_operativa(v_org, app.hoy(v_org)) a
  join app.vehiculo ve on ve.org_id = v_org and ve.modalidad = 'radio_movil' and ve.baja_fecha is null
  left join app.vehiculo_placa vp on vp.org_id = ve.org_id and vp.vehiculo_id = ve.id and vp.vigente_hasta is null
  left join app.titularidad ti on ti.org_id = ve.org_id and ti.vehiculo_id = ve.id and ti.vigente_hasta is null
  left join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
  left join lateral (select count(*) as n from app.kardex_cobro c
                     where c.org_id = ve.org_id and c.vehiculo_id = ve.id and c.tipo = 'frecuencia_semanal' and c.anulada_por is null
                       and c.gestion = a.gestion and c.semana <= a.semana) p on true
  where a.gestion is not null and a.semana - coalesce(p.n, 0) > 0
  order by a.semana - coalesce(p.n, 0) desc, vp.placa, ve.codigo;
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function
  public.cobrar_hojas(uuid, uuid, date[], numeric, numeric),
  public.nivelar_hojas(uuid, uuid, int, numeric),
  public.cobrar_frecuencias(uuid, uuid, date[], numeric),
  public.cobrar_frecuencia_anual(uuid, uuid, int, numeric),
  public.guardar_hojas_previas(uuid, int, int, boolean, text),
  public.cobro_vehiculo(uuid),
  public.frecuencias_pendientes(),
  public.fijar_uso_concepto(text, text)
from public, anon;
grant execute on function
  public.cobrar_hojas(uuid, uuid, date[], numeric, numeric),
  public.nivelar_hojas(uuid, uuid, int, numeric),
  public.cobrar_frecuencias(uuid, uuid, date[], numeric),
  public.cobrar_frecuencia_anual(uuid, uuid, int, numeric),
  public.guardar_hojas_previas(uuid, int, int, boolean, text),
  public.cobro_vehiculo(uuid),
  public.frecuencias_pendientes(),
  public.fijar_uso_concepto(text, text)
to authenticated;
