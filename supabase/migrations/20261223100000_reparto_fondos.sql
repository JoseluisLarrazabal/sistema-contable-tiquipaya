-- CC-01 (parte A): reparto de una línea de regla entre varios fondos. Una hoja de Bs 90 es un solo ingreso y el asiento la reparte
-- (57/18/3/6/6). El reparto vive en la línea de la regla, que ya tiene vigencia; los importes son fijos por unidad.

-- ---------------------------------------------------------------- revisión de una regla usada
-- Una versión usada no se edita ni se borra: guardar_regla la marca como reemplazada (reemplazada_en) y crea la nueva con la misma fecha.
-- Los asientos hechos siguen apuntando a la vieja; los cobros pendientes y los nuevos usan la nueva. La unicidad por concepto, sentido,
-- moneda y fecha vale solo entre versiones no reemplazadas. Toda lectura de reglas ignora las reemplazadas.
alter table app.regla_contable add column reemplazada_en timestamptz;
alter table app.regla_contable drop constraint regla_contable_org_id_concepto_id_sentido_moneda_vigente_de_key;
create unique index regla_contable_version_viva on app.regla_contable (org_id, concepto_id, sentido, moneda, vigente_desde) nulls not distinct
  where reemplazada_en is null;

-- Único cambio permitido: reemplazada_en de null a un valor. Nunca al revés ni otra columna.
create function app.regla_contable_inmutable() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if old.reemplazada_en is null and new.reemplazada_en is not null
     and (to_jsonb(new) - 'reemplazada_en') = (to_jsonb(old) - 'reemplazada_en') then
    return new;
  end if;
  raise exception 'las reglas no se modifican: crea una versión nueva' using errcode = 'P0001';
end $$;
revoke execute on function app.regla_contable_inmutable() from public, anon, authenticated;
drop trigger regla_inmutable on app.regla_contable;
create trigger regla_inmutable before update on app.regla_contable for each row execute function app.regla_contable_inmutable();
alter table app.regla_contable enable always trigger regla_inmutable;

-- ¿Ninguna versión viva de la misma clave (concepto, sentido, moneda) empieza después de p_desde y a más tardar en p_limite?
-- Con p_limite = fecha de cierre de un fondo + 1: la versión desde p_desde sigue rigiendo después del cierre.
create function app.regla_sin_sucesora(p_org uuid, p_concepto uuid, p_sentido text, p_moneda text, p_desde date, p_limite date) returns boolean
language sql stable set search_path = ''
as $$
  select not exists (select 1 from app.regla_contable q
                     where q.org_id = p_org and q.concepto_id = p_concepto and q.sentido = p_sentido and q.moneda is not distinct from p_moneda
                       and q.reemplazada_en is null and q.vigente_desde > p_desde and q.vigente_desde <= p_limite)
$$;
revoke execute on function app.regla_sin_sucesora(uuid, uuid, text, text, date, date) from public, anon, authenticated;

create table app.regla_linea_fondo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  regla_linea_id uuid not null,
  centro_costo_id uuid not null,
  importe numeric(18, 2) not null check (importe > 0),
  -- guardar_regla borra y recrea una regla no usada: el reparto se va con su línea.
  foreign key (org_id, regla_linea_id) references app.regla_linea (org_id, id) on delete cascade,
  foreign key (org_id, centro_costo_id) references app.centro_costo (org_id, id),
  unique (regla_linea_id, centro_costo_id)
);

create trigger regla_inmutable before update on app.regla_linea_fondo for each row execute function app.regla_inmutable();
alter table app.regla_linea_fondo enable always trigger regla_inmutable;

-- Una regla usada es inmutable: su reparto no se agrega ni se borra (ni por cascada). 23503 = el mismo error que da la FK de asiento_linea.
-- El índice parcial evita recorrer asiento_linea (la FK de regla_linea_id no trae índice).
create index asiento_linea_regla on app.asiento_linea (org_id, regla_linea_id) where regla_linea_id is not null;
create function app.regla_linea_fondo_usada() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_fila app.regla_linea_fondo := case tg_op when 'DELETE' then old else new end;
begin
  if exists (select 1 from app.asiento_linea l where l.org_id = v_fila.org_id and l.regla_linea_id = v_fila.regla_linea_id) then
    raise exception 'la regla ya se usó en un asiento: su reparto es inmutable' using errcode = '23503';
  end if;
  return v_fila;
end $$;
revoke execute on function app.regla_linea_fondo_usada() from public, anon, authenticated;
create trigger regla_linea_fondo_usada before insert or delete on app.regla_linea_fondo for each row execute function app.regla_linea_fondo_usada();
alter table app.regla_linea_fondo enable always trigger regla_linea_fondo_usada;

select app.auditar_tabla('app.regla_linea_fondo');

alter table app.regla_linea_fondo enable row level security;
grant select on app.regla_linea_fondo to authenticated;
create policy regla_linea_fondo_select on app.regla_linea_fondo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- ---------------------------------------------------------------- guardar_regla: acepta fondos: [{fondo, importe}]
-- Línea: {lado, cuenta | caja, importe, persona?, fondo?, fondos?}. «fondos» (2 a 20, sin repetidos, importes > 0 con hasta 2 decimales)
-- solo con importe total, sin fondo: true y en reglas en Bs o sin moneda; la línea queda con con_fondo = true.
create or replace function public.guardar_regla(p_concepto text, p_sentido text, p_moneda text, p_vigente_desde date, p_lineas jsonb) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k uuid;
  v_regla uuid;
  v_l jsonb;
  v_n int := 0;
  v_key text;
  v_permitidas text[] := array['lado', 'cuenta', 'caja', 'importe', 'persona', 'fondo', 'fondos'];
  v_rl uuid;
  v_fd jsonb;
  v_e jsonb;
  v_imp numeric;
  v_cod text;
  v_libre boolean;
  v_hasta date;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_sentido is null or p_sentido not in ('entrada', 'salida') or (p_moneda is not null and p_moneda not in ('BOB', 'USD'))
     or p_vigente_desde is null or not isfinite(p_vigente_desde) then
    raise exception 'regla inválida: sentido, moneda y vigencia' using errcode = 'P0001';
  end if;
  if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' or jsonb_array_length(p_lineas) not between 2 and 20 then
    raise exception 'las líneas deben ser una lista de 2 a 20' using errcode = 'P0001';
  end if;
  select k.id, k.importe_libre into v_k, v_libre from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;

  select r.id into v_regla from app.regla_contable r
  where r.org_id = v_org and r.concepto_id = v_k and r.sentido = p_sentido and r.moneda is not distinct from p_moneda
    and r.vigente_desde = p_vigente_desde and r.reemplazada_en is null for update;
  if found then
    -- Sin usar: se borra y se recrea. Usada (la FK de asiento_linea lo impide): queda intacta, marcada como reemplazada (revisión).
    begin
      delete from app.regla_linea where regla_id = v_regla;
      delete from app.regla_contable where id = v_regla;
    exception when foreign_key_violation then
      perform app.fijar_contexto_auditoria('revisión de una regla usada: la versión queda reemplazada y se crea otra con la misma fecha');
      update app.regla_contable set reemplazada_en = now() where id = v_regla;
    end;
  end if;
  insert into app.regla_contable (org_id, concepto_id, sentido, moneda, vigente_desde)
  values (v_org, v_k, p_sentido, p_moneda, p_vigente_desde) returning id into v_regla;

  for v_l in select value from jsonb_array_elements(p_lineas) loop
    v_n := v_n + 1;
    if jsonb_typeof(v_l) <> 'object' then
      raise exception 'línea %: no es un objeto', v_n using errcode = 'P0001';
    end if;
    for v_key in select k from jsonb_object_keys(v_l) k where k <> all (v_permitidas) order by k loop
      raise exception 'línea %: clave desconocida %', v_n, v_key using errcode = 'P0001';
    end loop;
    v_fd := case when jsonb_typeof(v_l -> 'fondos') = 'null' then null else v_l -> 'fondos' end;
    if jsonb_typeof(v_l -> 'lado') is distinct from 'string' or jsonb_typeof(v_l -> 'importe') is distinct from 'string'
       or jsonb_typeof(v_l -> 'cuenta') not in ('string', 'null') and v_l ? 'cuenta'
       or jsonb_typeof(v_l -> 'caja') not in ('string', 'null') and v_l ? 'caja'
       or jsonb_typeof(v_l -> 'persona') not in ('boolean', 'null') and v_l ? 'persona'
       or jsonb_typeof(v_l -> 'fondo') not in ('boolean', 'null') and v_l ? 'fondo'
       or v_fd is not null and jsonb_typeof(v_fd) <> 'array' then
      raise exception 'línea %: tipos inválidos', v_n using errcode = 'P0001';
    end if;
    if v_fd is not null then
      if jsonb_array_length(v_fd) not between 2 and 20 then
        raise exception 'línea %: el reparto por fondo lleva de 2 a 20 fondos', v_n using errcode = 'P0001';
      end if;
      if coalesce((v_l ->> 'fondo')::boolean, false) then
        raise exception 'línea %: el reparto por fondo no se combina con fondo: true', v_n using errcode = 'P0001';
      end if;
      if v_l ->> 'importe' <> 'total' then
        raise exception 'línea %: el reparto por fondo solo vale con importe total', v_n using errcode = 'P0001';
      end if;
      if p_moneda = 'USD' then
        raise exception 'línea %: el reparto por fondo solo vale en reglas en Bs o sin moneda', v_n using errcode = 'P0001';
      end if;
      if v_libre then
        raise exception 'línea %: el concepto % es de importe libre: el reparto por fondo necesita una tarifa', v_n, p_concepto using errcode = 'P0001';
      end if;
      for v_e in select value from jsonb_array_elements(v_fd) loop
        if jsonb_typeof(v_e) <> 'object' then
          raise exception 'línea %: cada fondo del reparto es {"fondo": código, "importe": número}', v_n using errcode = 'P0001';
        end if;
        for v_key in select k from jsonb_object_keys(v_e) k where k <> all (array['fondo', 'importe']) order by k loop
          raise exception 'línea %: clave desconocida % en el reparto', v_n, v_key using errcode = 'P0001';
        end loop;
        if jsonb_typeof(v_e -> 'fondo') is distinct from 'string' or jsonb_typeof(v_e -> 'importe') is distinct from 'number' then
          raise exception 'línea %: cada fondo del reparto es {"fondo": código, "importe": número}', v_n using errcode = 'P0001';
        end if;
        v_imp := (v_e ->> 'importe')::numeric;
        if v_imp <= 0 or v_imp <> round(v_imp, 2) or v_imp > 9999999999999999.99 then
          raise exception 'línea %: el importe de cada fondo debe ser mayor que cero, con hasta 2 decimales', v_n using errcode = 'P0001';
        end if;
      end loop;
      if (select count(distinct x ->> 'fondo') from jsonb_array_elements(v_fd) x) <> jsonb_array_length(v_fd) then
        raise exception 'línea %: hay fondos repetidos en el reparto', v_n using errcode = 'P0001';
      end if;
    end if;
    begin
      insert into app.regla_linea (org_id, regla_id, n, lado, cuenta_codigo, caja_ref, importe, con_persona, con_fondo)
      values (v_org, v_regla, v_n, v_l ->> 'lado', v_l ->> 'cuenta', v_l ->> 'caja', v_l ->> 'importe',
              coalesce((v_l ->> 'persona')::boolean, false), coalesce((v_l ->> 'fondo')::boolean, false) or v_fd is not null)
      returning id into v_rl;
    exception when check_violation then
      raise exception 'línea %: valores inválidos (lado, importe, y cuenta o caja según el importe)', v_n using errcode = 'P0001';
    end;
    if v_fd is not null then
      -- Fondos bloqueados por id (FOR SHARE) antes de leerlos: un cierre concurrente espera a esta regla.
      perform 1 from app.centro_costo f where f.org_id = v_org and f.codigo in (select x ->> 'fondo' from jsonb_array_elements(v_fd) x)
      order by f.id for share;
      select x ->> 'fondo' into v_cod from jsonb_array_elements(v_fd) x
      where not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.codigo = x ->> 'fondo') limit 1;
      if found then
        raise exception 'línea %: fondo % no encontrado', v_n, v_cod using errcode = 'P0002';
      end if;
      -- Se lee después del bloqueo: un cierre que acaba de confirmarse se ve. Un fondo que cierra solo se acepta si otra versión de esta
      -- regla empieza a más tardar el día siguiente al cierre (el mismo criterio que centro_costo_validar).
      select f.codigo into v_cod from app.centro_costo f
      where f.org_id = v_org and f.codigo in (select x ->> 'fondo' from jsonb_array_elements(v_fd) x)
        and p_vigente_desde not between f.vigente_desde and coalesce(f.vigente_hasta, 'infinity') order by f.codigo limit 1;
      if found then
        raise exception 'línea %: el fondo % no está vigente al %', v_n, v_cod, p_vigente_desde using errcode = 'P0001';
      end if;
      select f.codigo, f.vigente_hasta into v_cod, v_hasta from app.centro_costo f
      where f.org_id = v_org and f.codigo in (select x ->> 'fondo' from jsonb_array_elements(v_fd) x) and f.vigente_hasta is not null
        and app.regla_sin_sucesora(v_org, v_k, p_sentido, p_moneda, p_vigente_desde, f.vigente_hasta + 1) order by f.codigo limit 1;
      if found then
        raise exception 'línea %: el fondo % cierra el % y esta regla seguiría rigiendo después: crea antes la versión siguiente, desde el % o antes',
          v_n, v_cod, v_hasta, v_hasta + 1 using errcode = 'P0001';
      end if;
      insert into app.regla_linea_fondo (org_id, regla_linea_id, centro_costo_id, importe)
      select v_org, v_rl, f.id, (x ->> 'importe')::numeric
      from jsonb_array_elements(v_fd) x join app.centro_costo f on f.org_id = v_org and f.codigo = x ->> 'fondo';
    end if;
  end loop;
  if not exists (select 1 from app.regla_linea l where l.regla_id = v_regla and l.lado = 'debe')
     or not exists (select 1 from app.regla_linea l where l.regla_id = v_regla and l.lado = 'haber') then
    raise exception 'la regla necesita al menos una línea al Debe y una al Haber' using errcode = 'P0001';
  end if;
  return v_regla;
end $$;


-- ---------------------------------------------------------------- generar_asiento: una línea por fondo
-- Última versión: 20261214100100_operaciones.sql. Cambia solo el bloque «Reparto por fondo». Una regla sin moneda con reparto y una
-- operación en USD no genera asiento: la operación queda pendiente con el motivo.
create or replace function app.generar_asiento(p_o app.operacion) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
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
begin
  if p_o.revierte_a is not null then
    select a.id into v_orig from app.asiento a where a.org_id = v_org and a.operacion_id = p_o.revierte_a;
    if not found then
      raise exception 'la operación original aún no está contabilizada' using errcode = 'P0001';
    end if;
    select format('Anulación de %s-%s: %s', o.serie, o.numero, p_o.motivo) into v_glosa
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
  end loop;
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
end $$;

revoke execute on function app.generar_asiento(app.operacion) from public, anon, authenticated;

-- ---------------------------------------------------------------- regla_validar: revisiones y operaciones anuladas
-- Última versión: 20261214100100_operaciones.sql. Cambios: (1) ignora las versiones reemplazadas; (2) una revisión (hay una versión
-- reemplazada de la misma clave y fecha) no cubre fechas nuevas: cubre exactamente las de la que reemplaza y no se revalida contra los
-- asientos; (3) el asiento de una operación anulada no impide una versión nueva el mismo día (mismo criterio que guardar_tarifa: la
-- anulación espeja el asiento y no consulta la regla). El (3) sigue haciendo falta: una versión con fecha nueva sí cubre fechas.
create or replace function app.regla_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_sig date;
begin
  perform 1 from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id for update;
  if exists (select 1 from app.regla_contable r
             where r.org_id = new.org_id and r.concepto_id = new.concepto_id and r.sentido = new.sentido
               and r.moneda is not distinct from new.moneda and r.vigente_desde = new.vigente_desde and r.reemplazada_en is not null) then
    return new;
  end if;
  select min(r.vigente_desde) into v_sig from app.regla_contable r
  where r.org_id = new.org_id and r.concepto_id = new.concepto_id and r.sentido = new.sentido and r.reemplazada_en is null
    and r.moneda is not distinct from new.moneda and r.vigente_desde > new.vigente_desde;
  if exists (
       select 1 from app.asiento a
       join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id
       join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
       where a.org_id = new.org_id and l.concepto_id = new.concepto_id and a.revierte_a is null and a.fecha >= new.vigente_desde
         and (v_sig is null or a.fecha < v_sig)
         and o.sentido = new.sentido and (new.moneda is null or o.moneda = new.moneda)
         and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)) then
    if v_sig is null then
      raise exception 'la versión debe regir después del último asiento del concepto' using errcode = 'P0001';
    end if;
    raise exception 'la versión cubriría asientos del concepto anteriores a la versión del %', v_sig using errcode = 'P0001';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- centro_costo_validar: tampoco se cierra bajo una regla que reparte al fondo
-- Última versión: 20261214100100_operaciones.sql (mensajes existentes sin cambios: la pantalla de fondos los traduce). Se agrega:
-- una versión de regla con reparto al fondo que aún rige después del cierre (sin una versión posterior que empiece a más tardar el día
-- siguiente). Cubre también a las operaciones pendientes posteriores: su regla vigente es una de ésas. guardar_regla toma el fondo
-- FOR SHARE y valida su vigencia después, y cerrar_centro_costo lo toma FOR UPDATE: cada lado ve lo que el otro confirmó.
create or replace function app.centro_costo_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.codigo <> old.codigo or new.vigente_desde <> old.vigente_desde then
    raise exception 'el código y el inicio de vigencia de un fondo no cambian' using errcode = 'P0001';
  end if;
  if new.vigente_hasta is not null and new.vigente_hasta is distinct from old.vigente_hasta then
    if exists (
         select 1 from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
         where l.org_id = new.org_id and l.centro_costo_id = new.id and a.fecha > new.vigente_hasta
           and a.revierte_a is null and a.tipo not in ('cierre', 'traspaso_plan')) then
      raise exception 'el fondo tiene asientos posteriores al %', new.vigente_hasta using errcode = 'P0001';
    end if;
    if exists (
         select 1 from app.operacion_linea l join app.operacion_pendiente o on o.org_id = l.org_id and o.id = l.operacion_id
         where l.org_id = new.org_id and l.centro_costo_id = new.id and o.fecha > new.vigente_hasta and o.revierte_a is null) then
      raise exception 'el fondo tiene operaciones pendientes de contabilizar posteriores al %', new.vigente_hasta using errcode = 'P0001';
    end if;
    if exists (
         select 1 from app.regla_linea_fondo f
         join app.regla_linea l on l.org_id = f.org_id and l.id = f.regla_linea_id
         join app.regla_contable r on r.org_id = l.org_id and r.id = l.regla_id
         where f.org_id = new.org_id and f.centro_costo_id = new.id and r.reemplazada_en is null
           and app.regla_sin_sucesora(r.org_id, r.concepto_id, r.sentido, r.moneda, r.vigente_desde, new.vigente_hasta + 1)) then
      raise exception 'una regla contable reparte a este fondo después del %: crea antes una versión de la regla sin este fondo, desde el % o antes',
        new.vigente_hasta, new.vigente_hasta + 1 using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- estado_configuracion: un reparto que no suma la tarifa es un aviso
-- Devuelve, para el concepto con tarifa, el texto del desvío entre el reparto de la regla de entrada en Bs que rige hoy y la tarifa vigente
-- (null si no hay reparto, no hay tarifa o suman igual). Elige la regla como generar_asiento. Es solo un aviso: el cobro no se frena.
create function app.reparto_no_suma(p_org uuid, p_concepto uuid, p_hoy date) returns text
language sql stable security definer set search_path = ''
as $$
  select 'el reparto por fondo suma Bs ' || to_char(x.suma, 'FM999999999999990.00') || ' y la tarifa vigente es Bs ' || to_char(x.precio, 'FM999999999999990.00')
  from (select s.suma, t.precio
        from (select r.id from app.regla_contable r
              where r.org_id = p_org and r.concepto_id = p_concepto and r.sentido = 'entrada' and r.reemplazada_en is null
                and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde <= p_hoy
              order by (r.moneda is not null) desc, r.vigente_desde desc limit 1) r
        join app.regla_linea l on l.org_id = p_org and l.regla_id = r.id
        join lateral (select sum(f.importe) as suma from app.regla_linea_fondo f where f.regla_linea_id = l.id) s on s.suma is not null
        join lateral (select q.precio from app.tarifa q where q.org_id = p_org and q.concepto_id = p_concepto and q.vigente_desde <= p_hoy
                      order by q.vigente_desde desc limit 1) t on true
        where s.suma <> t.precio limit 1) x
$$;
revoke execute on function app.reparto_no_suma(uuid, uuid, date) from public, anon, authenticated;

-- Última versión: 20261221100000_estado_configuracion.sql. Cambia solo lo marcado con CC-01: «conceptos» y los usos hoja/ahorro avisan.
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
  for s in select * from (values ('hoja', 'Concepto de la hoja de ruta (uso «hoja»)'), ('ahorro', 'Concepto del ahorro (uso «ahorro»)')) t (uso, tit) loop
    select * into kc from app.concepto z where z.org_id = v_org and z.uso = s.uso and z.activo;
    clave := 'uso_' || s.uso; titulo := s.tit; ruta := '/configuracion/conceptos'; aviso := false;
    v_prob := array[]::text[];
    if found then
      if s.uso = 'hoja' and not ('AUX'::app.rol = any (kc.roles_habilitados)) then
        v_prob := v_prob || 'no está habilitado para la ventanilla (AUX): habilítalo en el concepto'::text;
      end if;
      if kc.centro_costo_id is not null then
        select * into fc from app.centro_costo z where z.org_id = v_org and z.id = kc.centro_costo_id;
        if fc.vigente_desde > v_hoy or fc.vigente_hasta < v_hoy then
          v_prob := v_prob || ('su fondo por defecto ' || fc.codigo || ' no está vigente hoy (rige del ' || to_char(fc.vigente_desde, 'DD/MM/YYYY')
                     || coalesce(' al ' || to_char(fc.vigente_hasta, 'DD/MM/YYYY'), ' en adelante') || '): elige otro fondo en el concepto o crea uno vigente');
        end if;
      end if;
      if not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = v_org and r.concepto_id = kc.id and r.sentido = 'entrada'
                       and r.vigente_desde <= v_hoy and (r.moneda is null or r.moneda = 'BOB')) then
        v_prob := v_prob || 'no tiene una regla contable de entrada vigente en Bs: créala en el concepto'::text;
      end if;
    end if;
    ok := kc.id is not null and cardinality(v_prob) = 0;
    v_rep := case when kc.id is not null then app.reparto_no_suma(v_org, kc.id, v_hoy) end;
    aviso := ok and v_rep is not null;
    detalle := case when kc.id is null then 'Ningún concepto activo tiene este uso.'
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
revoke execute on function public.estado_configuracion() from public, anon;
grant execute on function public.estado_configuracion() to authenticated;

-- ---------------------------------------------------------------- lectores de reglas que ignoran las reemplazadas
-- Última versión de cada uno: v_conceptos en 20261216100000_cobro_hoja.sql; sin_resolver en 20261214100100_operaciones.sql.
create or replace view public.v_conceptos with (security_invoker = true) as
  select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo,
         c.importe_libre, c.roles_habilitados,
         (select t.precio from app.tarifa t where t.org_id = c.org_id and t.concepto_id = c.id and not c.importe_libre
            and t.vigente_desde <= h.hoy order by t.vigente_desde desc limit 1) as precio_vigente,
         case when (select app.rol_actual()) in ('ADM', 'CON') then exists (
           select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = c.org_id and r.concepto_id = c.id and r.vigente_desde <= h.hoy) end as tiene_regla,
         c.uso
  from app.concepto c
  left join app.centro_costo f on f.org_id = c.org_id and f.id = c.centro_costo_id
  join app.org o on o.id = c.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;

create or replace function app.sin_resolver(p_org uuid, p_plan uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'reglas', coalesce((
      select jsonb_agg(jsonb_build_object('concepto', k.codigo, 'sentido', r.sentido, 'moneda', r.moneda, 'cuenta', l.cuenta_codigo)
                       order by k.codigo, r.sentido, r.moneda, l.cuenta_codigo)
      from app.regla_contable r
      join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
      join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
      where r.org_id = p_org and l.cuenta_codigo is not null and r.reemplazada_en is null
        and r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                               where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.reemplazada_en is null
                                 and q.moneda is not distinct from r.moneda)
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = l.cuenta_codigo
                        and c.imputable and c.activa)), '[]'::jsonb),
    'cajas', coalesce((
      select jsonb_agg(jsonb_build_object('caja', k.codigo, 'cuenta', k.cuenta_codigo) order by k.codigo)
      from app.caja k
      where k.org_id = p_org
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = k.cuenta_codigo
                        and c.imputable and c.activa and c.moneda = k.moneda)), '[]'::jsonb));
$$;

-- ---------------------------------------------------------------- guardar_concepto: un concepto con reparto no pasa a importe libre
-- Última versión: 20261215100000_catalogo_tarifas.sql. Solo se agrega el rechazo marcado.
create or replace function public.guardar_concepto(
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
  -- CC-01: un reparto por fondo es de importes fijos: pide una tarifa. Cuenta la versión vigente de cada clave y las futuras.
  if v_id is not null and p_importe_libre is true and exists (
       select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
       join app.regla_linea_fondo f on f.org_id = l.org_id and f.regla_linea_id = l.id
       where r.org_id = v_org and r.concepto_id = v_id and r.reemplazada_en is null
         and app.regla_sin_sucesora(r.org_id, r.concepto_id, r.sentido, r.moneda, r.vigente_desde, app.hoy(v_org))) then
    raise exception 'el concepto % tiene reglas que reparten por fondo: un concepto de importe libre no puede repartir', p_codigo using errcode = 'P0001';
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



-- ---------------------------------------------------------------- v_reglas: columna fondos al final; solo versiones no reemplazadas
-- (el historial de revisiones está en la bitácora: UPDATE de regla_contable con reemplazada_en).
-- Una sola agregación por línea, unida (no una subconsulta por fila). Con security_invoker la RLS de las tablas aplica al lector.
create or replace view public.v_reglas with (security_invoker = true) as
  select r.id as regla_id, k.codigo as concepto, r.sentido, r.moneda, r.vigente_desde,
         r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                            where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.reemplazada_en is null
                              and q.moneda is not distinct from r.moneda and q.vigente_desde <= h.hoy) as vigente,
         l.n, l.lado, l.cuenta_codigo, l.caja_ref, l.importe, l.con_persona, l.con_fondo,
         lf.fondos
  from app.regla_contable r
  join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
  join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
  join app.org o on o.id = r.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h
  left join (select x.org_id, x.regla_linea_id,
                    jsonb_agg(jsonb_build_object('fondo', c.codigo, 'importe', x.importe) order by c.codigo) as fondos
             from app.regla_linea_fondo x join app.centro_costo c on c.org_id = x.org_id and c.id = x.centro_costo_id
             group by x.org_id, x.regla_linea_id) lf on lf.org_id = l.org_id and lf.regla_linea_id = l.id
  where r.reemplazada_en is null;
