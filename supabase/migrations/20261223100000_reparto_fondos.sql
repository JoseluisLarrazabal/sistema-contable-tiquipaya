-- CC-01 (parte A): reparto de una línea de regla entre varios fondos. Una hoja de Bs 90 es un solo ingreso y el asiento la reparte
-- (57/18/3/6/6). El reparto vive en la línea de la regla, que ya tiene vigencia; los importes son fijos por unidad.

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
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_sentido is null or p_sentido not in ('entrada', 'salida') or (p_moneda is not null and p_moneda not in ('BOB', 'USD'))
     or p_vigente_desde is null or not isfinite(p_vigente_desde) then
    raise exception 'regla inválida: sentido, moneda y vigencia' using errcode = 'P0001';
  end if;
  if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' or jsonb_array_length(p_lineas) not between 2 and 20 then
    raise exception 'las líneas deben ser una lista de 2 a 20' using errcode = 'P0001';
  end if;
  select k.id into v_k from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;

  select r.id into v_regla from app.regla_contable r
  where r.org_id = v_org and r.concepto_id = v_k and r.sentido = p_sentido and r.moneda is not distinct from p_moneda
    and r.vigente_desde = p_vigente_desde for update;
  if found then
    begin
      delete from app.regla_linea where regla_id = v_regla;
      delete from app.regla_contable where id = v_regla;
    exception when foreign_key_violation then
      raise exception 'la regla ya se usó en un asiento: es inmutable, crea una versión con otra fecha' using errcode = 'P0001';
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
      -- Se lee después del bloqueo: un cierre que acaba de confirmarse se ve. Un fondo con cierre puesto tampoco: la regla seguiría
      -- rigiendo después de la fecha de cierre (lo mismo que impide cerrar un fondo bajo una regla).
      select f.codigo into v_cod from app.centro_costo f
      where f.org_id = v_org and f.codigo in (select x ->> 'fondo' from jsonb_array_elements(v_fd) x)
        and (p_vigente_desde not between f.vigente_desde and coalesce(f.vigente_hasta, 'infinity') or f.vigente_hasta is not null)
      order by f.codigo limit 1;
      if found then
        raise exception 'línea %: el fondo % no está vigente al %', v_n, v_cod, p_vigente_desde using errcode = 'P0001';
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
    where r.org_id = v_org and r.concepto_id = v_ol.concepto_id and r.sentido = p_o.sentido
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
          -- Si hay cobros anteriores del mismo concepto sin asiento bajo esta misma regla, ésta no se usa todavía: así sigue siendo
          -- reemplazable y los pendientes se pueden arreglar. Pendiente = el mismo criterio del motor (operacion_pendiente: una anulada,
          -- y su anulación, ya no cuentan). Se parte de operacion_motivo (solo lo que alguna vez falló), no de todas las operaciones.
          if exists (
               select 1 from app.operacion_motivo m
               join app.operacion_pendiente p on p.org_id = m.org_id and p.id = m.operacion_id
               join app.operacion_linea pl on pl.org_id = p.org_id and pl.operacion_id = p.id
               where m.org_id = v_org and p.id <> p_o.id and p.revierte_a is null and p.sentido = p_o.sentido
                 and pl.concepto_id = v_ol.concepto_id
                 and (p.fecha, p.created_at, p.numero, p.id) < (p_o.fecha, p_o.created_at, p_o.numero, p_o.id)
                 and (select r.id from app.regla_contable r
                      where r.org_id = v_org and r.concepto_id = pl.concepto_id and r.sentido = p.sentido
                        and (r.moneda is null or r.moneda = p.moneda) and r.vigente_desde <= p.fecha
                      order by (r.moneda is not null) desc, r.vigente_desde desc limit 1) = v_regla) then
            raise exception 'hay cobros anteriores sin asiento con esta misma regla: corrige primero el reparto' using errcode = 'P0001';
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

-- ---------------------------------------------------------------- contabilizar_pendientes: en orden de fecha y registro
-- Última versión: 20261214100100_operaciones.sql. Igual salvo el bucle: el lote se elige como siempre (las atascadas rotan), pero
-- se contabiliza en orden (fecha, registro): con reparto, una operación espera a las anteriores de su regla y, así, una corrección
-- de la regla las resuelve todas en una sola llamada.
create or replace function public.contabilizar_pendientes(p_limite int default 200) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_id uuid;
  v_hechas int := 0;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_limite is null or p_limite not between 1 and 200 then
    raise exception 'el lote es de 1 a 200 operaciones' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  select array_agg(p.id) into v_ids from (
    select o.id from app.operacion_pendiente o
    left join app.operacion_motivo m on m.org_id = o.org_id and m.operacion_id = o.id
    where o.org_id = v_org
    order by m.intentado_en nulls first, o.fecha, o.created_at, o.id limit p_limite
    for update of o skip locked) p;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (
    select o.caja_id from app.operacion o where o.org_id = v_org and o.id = any (coalesce(v_ids, '{}'))
    union select o.caja_destino_id from app.operacion o where o.org_id = v_org and o.id = any (coalesce(v_ids, '{}'))) order by k.id for share;
  for v_id in select o.id from app.operacion o where o.org_id = v_org and o.id = any (coalesce(v_ids, '{}'))
              order by o.fecha, o.created_at, o.numero, o.id loop
    if app.contabilizar_operacion(v_id) is not null then
      v_hechas := v_hechas + 1;
    end if;
  end loop;
  return jsonb_build_object('procesadas', coalesce(array_length(v_ids, 1), 0), 'contabilizadas', v_hechas,
    'pendientes', (select count(*) from app.operacion_pendiente o where o.org_id = v_org));
end $$;

-- ---------------------------------------------------------------- regla_validar: una operación anulada no cuenta
-- Última versión: 20261214100100_operaciones.sql. Mismo criterio que guardar_tarifa: el asiento de una operación anulada no
-- impide una versión nueva el mismo día (la anulación espeja el asiento y no consulta la regla).
create or replace function app.regla_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_sig date;
begin
  perform 1 from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id for update;
  select min(r.vigente_desde) into v_sig from app.regla_contable r
  where r.org_id = new.org_id and r.concepto_id = new.concepto_id and r.sentido = new.sentido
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
         where f.org_id = new.org_id and f.centro_costo_id = new.id
           and not exists (select 1 from app.regla_contable q
                           where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido
                             and q.moneda is not distinct from r.moneda and q.vigente_desde > r.vigente_desde
                             and q.vigente_desde <= new.vigente_hasta + 1)) then
      raise exception 'una regla contable reparte a este fondo después del %: crea antes una versión de la regla sin este fondo, desde el % o antes',
        new.vigente_hasta, new.vigente_hasta + 1 using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- v_reglas: columna fondos al final
-- Una sola agregación por línea, unida (no una subconsulta por fila). Con security_invoker la RLS de las tablas aplica al lector.
create or replace view public.v_reglas with (security_invoker = true) as
  select r.id as regla_id, k.codigo as concepto, r.sentido, r.moneda, r.vigente_desde,
         r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                            where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido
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
             group by x.org_id, x.regla_linea_id) lf on lf.org_id = l.org_id and lf.regla_linea_id = l.id;
