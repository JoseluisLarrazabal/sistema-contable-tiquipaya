-- CFG-02: a qué fondo va cada concepto, con fecha desde la que rige. Se cambian varios a la vez y solo lo hace Contabilidad.
-- El reparto entre varios fondos ya tenía fecha (regla contable). El fondo único era una columna del concepto, sin fecha: ahora `concepto.centro_costo_id`
-- es el fondo con el que nació y cada cambio posterior es una fila de `concepto_fondo`.
create function pg_temp.parchar(p_f regprocedure, p_antes text, p_despues text, p_veces int) returns void language plpgsql as $$
declare v text := pg_get_functiondef(p_f); n int := (length(v) - length(replace(v, p_antes, ''))) / length(p_antes);
begin
  if n = 0 then return; end if;
  if n <> p_veces then raise exception '%: se esperaban % coincidencias y hay %', p_f, p_veces, n; end if;
  execute replace(v, p_antes, p_despues);
end $$;

create table app.concepto_fondo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  concepto_id uuid not null,
  vigente_desde date not null check (isfinite(vigente_desde)),
  centro_costo_id uuid, -- null: sin fondo fijo desde esa fecha
  creado_por uuid references auth.users (id) default auth.uid(),
  created_at timestamptz not null default now(),
  foreign key (org_id, concepto_id) references app.concepto (org_id, id),
  foreign key (org_id, centro_costo_id) references app.centro_costo (org_id, id),
  unique (org_id, concepto_id, vigente_desde)
);
create index concepto_fondo_fondo on app.concepto_fondo (org_id, centro_costo_id);
select app.auditar_tabla('app.concepto_fondo');
comment on table app.concepto_fondo is 'bitacora:{"modulo":"Conceptos y tarifas","nombre":"Fondo del concepto","registro":["concepto_id","vigente_desde"]}';
alter table app.concepto_fondo enable row level security;
revoke all on app.concepto_fondo from public, anon, authenticated;
grant select on app.concepto_fondo to authenticated;
create policy concepto_fondo_select on app.concepto_fondo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) <> 'SEC');

-- El fondo de un concepto en una fecha (null: ninguno).
create function app.fondo_de(p_org uuid, p_concepto uuid, p_fecha date) returns uuid
language plpgsql stable set search_path = '' as $$
declare
  v uuid;
begin
  select f.centro_costo_id into v from app.concepto_fondo f
  where f.org_id = p_org and f.concepto_id = p_concepto and f.vigente_desde <= p_fecha order by f.vigente_desde desc limit 1;
  if not found then
    select k.centro_costo_id into v from app.concepto k where k.org_id = p_org and k.id = p_concepto;
  end if;
  return v;
end $$;
revoke all on function app.fondo_de(uuid, uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- cada lectura toma el fondo del día de la operación
select pg_temp.parchar('app.registrar_operacion(jsonb, boolean)', 'f.id in (select k.centro_costo_id from', 'f.id in (select app.fondo_de(v_org, k.id, v_fecha) from', 1);
select pg_temp.parchar('app.registrar_operacion(jsonb, boolean)', 'coalesce(f.id, k.centro_costo_id)', 'coalesce(f.id, app.fondo_de(v_org, k.id, v_fecha))', 1);
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)', '  select f.codigo into v_fondo_c from',
  E'  v_conc.centro_costo_id := app.fondo_de(v_org, v_conc.id, v_hoy);\n  select f.codigo into v_fondo_c from', 1);
select pg_temp.parchar('public.registrar_egreso(text, jsonb, boolean)', 'f.id = v_conc.centro_costo_id', 'f.id = app.fondo_de(v_org, v_conc.id, v_hoy)', 1);
select pg_temp.parchar('public.registrar_movimiento_banco(text, jsonb)', 'v_c.centro_costo_id is null', 'app.fondo_de(v_org, v_c.id, v_fecha) is null', 1);
select pg_temp.parchar('app.deuda_hojas_haber(uuid, uuid, numeric, numeric, uuid, date, date, date)', 'f.id = v_k.centro_costo_id', 'f.id = app.fondo_de(p_org, v_k.id, p_hoy)', 1);
select pg_temp.parchar('public.estado_configuracion()', '      if kc.centro_costo_id is not null then',
  E'      kc.centro_costo_id := app.fondo_de(v_org, kc.id, v_hoy);\n      if kc.centro_costo_id is not null then', 1);

-- Los conceptos se bloquean por id, como en guardar_distribucion: por artículo podían cruzarse.
select pg_temp.parchar('public.vender(text, jsonb)', '  v_caja := app.inventario_abrir(v_org, v_hoy);', E'  v_caja := app.inventario_abrir(v_org, v_hoy);
  perform 1 from app.concepto k where k.org_id = v_org and k.codigo in (select x ->> ''concepto'' from jsonb_array_elements(v_lineas) x) order by k.id for share;', 1);
-- Contingencia: la pantalla muestra y envía el fondo del día del papel, no el de hoy.
select pg_temp.parchar('public.contingencia_precios(date)', '    ''articulos'', (select', E'    ''fondos'', (select coalesce(jsonb_object_agg(k.codigo, f.codigo), ''{}'') from app.concepto k
               join app.centro_costo f on f.org_id = k.org_id and f.id = app.fondo_de(k.org_id, k.id, p_fecha) where k.org_id = v_org and k.activo),
    ''articulos'', (select', 1);

create or replace view public.v_conceptos with (security_invoker = true) as
select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo, c.importe_libre, c.roles_habilitados,
  (select t.precio from app.tarifa t where t.org_id = c.org_id and t.concepto_id = c.id and not c.importe_libre and t.vigente_desde <= h.hoy
   order by t.vigente_desde desc limit 1) as precio_vigente,
  case when (select app.rol_actual()) in ('ADM', 'CON') then exists (select 1 from app.regla_contable r
    where r.reemplazada_en is null and r.org_id = c.org_id and r.concepto_id = c.id and r.vigente_desde <= h.hoy) end as tiene_regla,
  c.uso, c.precio_estable, c.moneda, c.requisito
from app.concepto c
join app.org o on o.id = c.org_id
cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h
left join lateral (select cf.id, cf.centro_costo_id from app.concepto_fondo cf where cf.org_id = c.org_id and cf.concepto_id = c.id and cf.vigente_desde <= h.hoy
                   order by cf.vigente_desde desc limit 1) q on true
left join app.centro_costo f on f.org_id = c.org_id and f.id = case when q.id is null then c.centro_costo_id else q.centro_costo_id end;

create view public.v_concepto_fondos with (security_invoker = true) as
select k.codigo as concepto, cf.vigente_desde, f.codigo as fondo
from app.concepto_fondo cf
join app.concepto k on k.org_id = cf.org_id and k.id = cf.concepto_id
left join app.centro_costo f on f.org_id = cf.org_id and f.id = cf.centro_costo_id;
revoke all on public.v_concepto_fondos from public, anon, authenticated;
grant select on public.v_concepto_fondos to authenticated;

-- ---------------------------------------------------------------- las funciones de antes ya no cambian el fondo por su cuenta
-- guardar_concepto pone el fondo al crear. Después solo lo corrige Contabilidad, y solo si el concepto todavía no se usó ni tiene cambios con fecha.
select pg_temp.parchar('public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean, text)', E'  v_cta text;\n  v_moneda text;\nbegin',
  E'  v_cta text;\n  v_moneda text;\n  v_cambia boolean;\nbegin', 1);
select pg_temp.parchar('public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean, text)', E'  begin\n    if v_id is not null then\n      update',
  $n$  v_cambia := v_id is not null and v_cc is distinct from app.fondo_de(v_org, v_id, app.hoy(v_org));
  if v_cambia and (app.rol_actual() <> 'CON' or exists (select 1 from app.operacion_linea l where l.org_id = v_org and l.concepto_id = v_id)
                   or exists (select 1 from app.concepto_fondo f where f.org_id = v_org and f.concepto_id = v_id)) then
    raise exception 'el fondo del concepto % se cambia en Configuración, «Distribución por fondo»: lo hace Contabilidad, con la fecha desde la que rige', p_codigo
      using errcode = 'P0001';
  end if;
  -- Al crear o reactivar: con un fondo cerrado quedaría activo y sin poder cobrarse.
  if p_activo and not exists (select 1 from app.concepto k where k.org_id = v_org and k.id = v_id and k.activo) then
    select f.codigo into v_cta from app.centro_costo f
    where f.org_id = v_org and f.vigente_hasta is not null
      and (f.id = v_cc or f.id in (select q.centro_costo_id from app.concepto_fondo q where q.org_id = v_org and q.concepto_id = v_id and q.vigente_desde > app.hoy(v_org)))
    order by f.codigo limit 1;
    if found then
      raise exception 'el fondo % del concepto % está cerrado: %', v_cta, p_codigo,
        case when v_id is null then 'elige otro' else 'antes de activarlo, cámbialo en «Distribución por fondo»' end using errcode = 'P0001';
    end if;
  end if;
  begin
    if v_id is not null then
      update$n$, 1);
select pg_temp.parchar('public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean, text)', 'centro_costo_id = v_cc,',
  'centro_costo_id = case when v_cambia then v_cc else centro_costo_id end,', 1);

-- Lo que una regla hace con los fondos, sin mirar la cuenta: dos versiones con el mismo texto reparten igual.
create function app.regla_fondos(p_org uuid, p_regla uuid) returns text
language sql stable set search_path = '' as $$
  select string_agg(l.lado || case when f.r is not null then f.r when l.con_fondo then ' fondo' else ' -' end, ' | ' order by l.n)
  from app.regla_linea l
  left join lateral (select ' ' || string_agg(c.codigo || '=' || x.importe, ',' order by c.codigo) as r
                     from app.regla_linea_fondo x join app.centro_costo c on c.org_id = x.org_id and c.id = x.centro_costo_id
                     where x.org_id = l.org_id and x.regla_linea_id = l.id) f on true
  where l.org_id = p_org and l.regla_id = p_regla
$$;
revoke all on function app.regla_fondos(uuid, uuid) from public, anon, authenticated;

-- Quien no es de Contabilidad puede cambiar la cuenta, no el fondo ni el reparto. Se compara con la regla que rige esa fecha (o la primera que hubo).
select pg_temp.parchar('public.guardar_regla(text, text, text, date, jsonb)', E'  v_hasta date;\nbegin', E'  v_hasta date;\n  v_antes text;\nbegin', 1);
select pg_temp.parchar('public.guardar_regla(text, text, text, date, jsonb)', '  perform app.ahorro_cuenta_fija(', $n$  if app.rol_actual() <> 'CON' then
    select app.regla_fondos(v_org, r.id) into v_antes from app.regla_contable r
    where r.org_id = v_org and r.concepto_id = v_k and r.sentido = p_sentido and r.reemplazada_en is null and (r.moneda is null or r.moneda = p_moneda)
    order by (r.vigente_desde <= p_vigente_desde) desc, (r.moneda is not null) desc,
      case when r.vigente_desde <= p_vigente_desde then r.vigente_desde end desc nulls last, r.vigente_desde limit 1;
  end if;

  perform app.ahorro_cuenta_fija($n$, 1);
select pg_temp.parchar('public.guardar_regla(text, text, text, date, jsonb)', '  return v_regla;', $n$  if v_antes is not null and v_antes is distinct from app.regla_fondos(v_org, v_regla) then
    raise exception 'solo Contabilidad cambia el fondo o el reparto del concepto %: guarda la cuenta con el que ya tiene', p_concepto using errcode = 'P0001';
  end if;
  return v_regla;$n$, 1);

-- Un fondo no se cierra mientras un concepto activo vaya a él después del cierre.
select pg_temp.parchar('app.centro_costo_validar()', '    -- El reparto de un precio se usa', $n$    select k.codigo into v_precio from app.concepto k
    where k.org_id = new.org_id and k.activo and (app.fondo_de(k.org_id, k.id, new.vigente_hasta + 1) = new.id
      or exists (select 1 from app.concepto_fondo q where q.org_id = k.org_id and q.concepto_id = k.id and q.centro_costo_id = new.id and q.vigente_desde > new.vigente_hasta))
    order by k.codigo limit 1;
    if found then
      raise exception 'el concepto % va a este fondo después del %: cámbialo antes en «Distribución por fondo», desde el % o antes',
        v_precio, new.vigente_hasta, new.vigente_hasta + 1 using errcode = 'P0001';
    end if;
    -- El reparto de un precio se usa$n$, 1);

-- ---------------------------------------------------------------- el cambio
-- p_fondo: todo a ese fondo. p_fondos: [{fondo, importe}] por unidad. Ninguno de los dos: sin fondo fijo (se elige al registrar, donde se pueda).
-- Todo o nada. Los candados: plan, conceptos por id, fondos (el mismo orden que guardar_regla_simple).
create function public.guardar_distribucion(p_conceptos text[], p_fondo text, p_fondos jsonb, p_vigente_desde date, p_confirmar boolean default false) returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_cc uuid;
  v_k app.concepto;
  v_r uuid;
  v_cuenta text;
  v_persona boolean;
  v_n int;
  v_con_fondo boolean;
  v_reparte boolean;
  v_fija boolean;
  v_rep text;
  v_suma numeric;
  v_txt text;
  v_sentido text;
  v_d date;
  v_hechos int := 0;
begin
  perform app.exigir_rol('CON');
  if p_conceptos is null or cardinality(p_conceptos) not between 1 and 300 or array_position(p_conceptos, null) is not null
     or (select count(distinct x) from unnest(p_conceptos) x) <> cardinality(p_conceptos) then
    raise exception 'elige al menos un concepto, cada uno una sola vez' using errcode = 'P0001';
  end if;
  if p_fondo is not null and p_fondos is not null then
    raise exception 'elige una cosa: un solo fondo o un reparto entre varios' using errcode = 'P0001';
  end if;
  if p_vigente_desde is null or not isfinite(p_vigente_desde) or p_vigente_desde < app.hoy(v_org) then
    raise exception 'el cambio rige desde hoy o desde una fecha posterior: lo ya registrado no cambia de fondo' using errcode = 'P0001';
  end if;
  if p_fondos is not null and (jsonb_typeof(p_fondos) <> 'array'
     or exists (select 1 from jsonb_array_elements(p_fondos) x where jsonb_typeof(x) <> 'object' or jsonb_typeof(x -> 'importe') is distinct from 'number'
                or jsonb_typeof(x -> 'fondo') is distinct from 'string')) then
    raise exception 'el reparto es una lista de {fondo, importe}' using errcode = 'P0001';
  end if;

  perform app.bloquear_plan_compartido(v_org);
  perform 1 from app.concepto k where k.org_id = v_org and k.codigo = any (p_conceptos) order by k.id for update;
  select string_agg(x, ', ' order by x) into v_txt from unnest(p_conceptos) x
  where not exists (select 1 from app.concepto k where k.org_id = v_org and k.codigo = x);
  if v_txt is not null then
    raise exception 'concepto no encontrado: %', v_txt using errcode = 'P0002';
  end if;
  -- Quitarles un fondo que ya tenían sí se puede: si no, ese fondo no se podría cerrar nunca.
  select string_agg(k.codigo, ', ' order by k.codigo) into v_txt from app.concepto k
  where k.org_id = v_org and k.codigo = any (p_conceptos) and coalesce(p_fondo, p_fondos::text) is not null and k.naturaleza in ('ahorro', 'traspaso');
  if v_txt is not null then
    raise exception 'los ahorros y los traspasos entre cajas no van a un fondo: quita %', v_txt using errcode = 'P0001';
  end if;

  if p_fondo is not null then
    select f.id into v_cc from app.centro_costo f where f.org_id = v_org and f.codigo = p_fondo for share;
    if not found then
      raise exception 'fondo % no encontrado', p_fondo using errcode = 'P0002';
    end if;
    -- Se lee después del bloqueo: un cierre que acaba de confirmarse se ve.
    if not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.id = v_cc and f.vigente_desde <= p_vigente_desde and f.vigente_hasta is null) then
      raise exception 'el fondo % no está vigente al % o tiene fecha de cierre: elige otro', p_fondo, to_char(p_vigente_desde, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
  elsif p_fondos is not null then
    select sum((x ->> 'importe')::numeric), string_agg((x ->> 'fondo') || '=' || (x ->> 'importe')::numeric(18, 2), ',' order by x ->> 'fondo') into v_suma, v_rep
    from jsonb_array_elements(p_fondos) x;
    -- Todos los que no cuadran, no solo el primero.
    select string_agg(k.codigo || ' (' || case when k.importe_libre then 'importe libre' when t.precio is null then 'sin precio'
                        else 'Bs ' || to_char(t.precio, 'FM999999999999990.00') end || ')', ', ' order by k.codigo) into v_txt
    from app.concepto k
    left join lateral (select t.precio from app.tarifa t where t.org_id = v_org and t.concepto_id = k.id and t.vigente_desde <= p_vigente_desde
                       order by t.vigente_desde desc limit 1) t on true
    where k.org_id = v_org and k.codigo = any (p_conceptos) and (k.importe_libre or t.precio is distinct from v_suma);
    if v_txt is not null then
      raise exception 'el reparto suma Bs % y tiene que ser igual al precio de cada concepto. No cuadra con: %',
        to_char(coalesce(v_suma, 0), 'FM999999999999990.00'), v_txt using errcode = 'P0001';
    end if;
  end if;

  for v_k in select * from app.concepto k where k.org_id = v_org and k.codigo = any (p_conceptos) order by k.id loop
    v_sentido := case when v_k.naturaleza = 'egreso' then 'salida' else 'entrada' end;
    if p_confirmar is not true then
      select min(x.d) into v_d from (
        select f.vigente_desde as d from app.concepto_fondo f where f.org_id = v_org and f.concepto_id = v_k.id and f.vigente_desde > p_vigente_desde
        union all select r.vigente_desde from app.regla_contable r
        where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = v_sentido and r.reemplazada_en is null and r.vigente_desde > p_vigente_desde) x;
      if v_d is not null then
        raise exception 'el concepto % ya tiene un cambio programado para el %, y desde ese día vuelve a mandar ese. Confirma para guardar de todos modos',
          v_k.codigo, to_char(v_d, 'DD/MM/YYYY') using errcode = 'P0001';
      end if;
    end if;

    -- La regla que rige esa fecha, como la elige generar_asiento en Bs.
    v_r := null;
    select r.id into v_r from app.regla_contable r
    where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = v_sentido and r.reemplazada_en is null
      and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde <= p_vigente_desde
    order by (r.moneda is not null) desc, r.vigente_desde desc limit 1;
    select count(*), max(l.cuenta_codigo), coalesce(bool_or(l.con_persona), false), coalesce(bool_or(l.con_fondo), false) into v_n, v_cuenta, v_persona, v_con_fondo
    from app.regla_linea l where l.org_id = v_org and l.regla_id = v_r;
    v_reparte := exists (select 1 from app.regla_linea l join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
                         where l.org_id = v_org and l.regla_id = v_r);
    -- Lo programado queda completo en su fecha, aunque hoy ya sea así: si después se cambia algo antes de ese día, ese día vuelve a mandar esto.
    v_fija := p_vigente_desde > app.hoy(v_org)
      and exists (select 1 from app.regla_contable r where r.org_id = v_org and r.id = v_r and r.vigente_desde < p_vigente_desde) and v_n <= 2;
    -- Un cobro de ese día sin asiento guardó su fondo según la regla de entonces: con la otra forma iría a un fondo equivocado o a ninguno.
    if v_r is not null and v_reparte is distinct from (p_fondos is not null) and exists (
         select 1 from app.operacion_pendiente o join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
         where o.org_id = v_org and l.concepto_id = v_k.id and o.fecha >= p_vigente_desde) then
      raise exception 'el concepto % tiene movimientos sin contabilizar desde esa fecha: contabilízalos antes o elige una fecha posterior', v_k.codigo using errcode = 'P0001';
    end if;
    -- Una cuenta ya programada para después conserva también el fondo que iba a tener.
    if app.fondo_de(v_org, v_k.id, p_vigente_desde) is distinct from v_cc then
      insert into app.concepto_fondo (org_id, concepto_id, vigente_desde, centro_costo_id)
      select v_org, v_k.id, x.d, app.fondo_de(v_org, v_k.id, x.d)
      from (select min(r.vigente_desde) as d from app.regla_contable r
            where r.org_id = v_org and r.concepto_id = v_k.id and r.sentido = v_sentido and r.reemplazada_en is null and r.vigente_desde > p_vigente_desde) x
      where x.d is not null and not exists (select 1 from app.concepto_fondo f where f.org_id = v_org and f.concepto_id = v_k.id
                                            and f.vigente_desde > p_vigente_desde and f.vigente_desde <= x.d);
    end if;
    begin
      if p_fondos is not null then
        if v_r is null then
          raise exception 'todavía no tiene cuenta contable: ponla antes de repartir' using errcode = 'P0001';
        end if;
        if v_fija or app.regla_fondos(v_org, v_r) is distinct from 'debe - | haber ' || v_rep then
          perform public.guardar_regla_simple(v_k.codigo, v_cuenta, v_persona, false, p_fondos, p_vigente_desde, p_confirmar);
        end if;
      elsif v_r is not null and (v_fija or v_reparte or (v_cc is not null and not v_con_fondo)) then
        -- Su asiento tiene que llevar el fondo de la operación en vez del reparto (o en vez de ninguno).
        if v_n > 2 then
          raise exception 'su asiento lleva más de dos líneas y no indica el fondo: hay que corregir su regla contable' using errcode = 'P0001';
        end if;
        perform public.guardar_regla_simple(v_k.codigo, v_cuenta, v_persona, v_reparte or v_con_fondo or v_cc is not null, null, p_vigente_desde, p_confirmar);
      end if;
    exception when raise_exception or no_data_found then
      raise exception 'concepto %: %', v_k.codigo, case when sqlerrm like 'la versión debe regir después%'
        then 'ya tiene movimientos ese día o después: elige una fecha posterior' else sqlerrm end using errcode = 'P0001';
    end;
    if p_vigente_desde > app.hoy(v_org) or app.fondo_de(v_org, v_k.id, p_vigente_desde) is distinct from v_cc then
      insert into app.concepto_fondo (org_id, concepto_id, vigente_desde, centro_costo_id) values (v_org, v_k.id, p_vigente_desde, v_cc)
      on conflict (org_id, concepto_id, vigente_desde) do update set centro_costo_id = excluded.centro_costo_id, creado_por = auth.uid(), created_at = now();
    end if;
    v_hechos := v_hechos + 1;
  end loop;
  return v_hechos;
end $$;
revoke all on function public.guardar_distribucion(text[], text, jsonb, date, boolean) from public, anon, authenticated;
grant execute on function public.guardar_distribucion(text[], text, jsonb, date, boolean) to authenticated;

drop function pg_temp.parchar(regprocedure, text, text, int);
