-- Regla de nivelación de hojas del CEO, 28-dic-2026 (docs/fuentes/regla-nivelacion-hojas-ceo-2026-12-28.md):
-- tres cuentas según la gestión operativa (4110101, 4110102 y 4110104), nada pendiente genera asiento ni cuenta por cobrar, y las
-- frecuencias no se nivelan: se pagan en orden, desde la semana más antigua que se debe, al precio de su gestión.
-- No se toca ningún asiento ni se borra historia.

-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create function pg_temp.parche(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  v_n int := (length(v_def) - length(replace(v_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche de % esperaba 1 coincidencia y halló %: %', p_f, v_n, p_viejo;
  end if;
  execute replace(v_def, p_viejo, p_nuevo);
end $$;

-- ---------------------------------------------------------------- cuentas
do $$
declare
  v_c app.cuenta;
  v_x app.cuenta;
begin
  perform app.fijar_contexto_auditoria('Regla de nivelación de hojas del CEO, 28-dic-2026');
  for v_c in select * from app.cuenta c where c.codigo = '4110102' and c.nombre ilike '%nivelaci%' order by c.org_id, c.plan_id loop
    select * into v_x from app.cuenta c where c.org_id = v_c.org_id and c.plan_id = v_c.plan_id and c.codigo = '4110104';
    if not found then
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff, activa)
      values (v_c.org_id, v_c.plan_id, '4110104', 'Ingresos por nivelación de hojas de gestiones pasadas', v_c.naturaleza, v_c.clase, true,
              v_c.requiere_auxiliar, v_c.moneda, v_c.rubro_eeff, v_c.activa);
    elsif v_x.nombre not ilike '%nivelaci%' or not v_x.imputable then
      raise exception 'la cuenta 4110104 ya existe como «%»: no se puede usar para la nivelación de gestiones pasadas', v_x.nombre using errcode = 'P0001';
    end if;
    update app.cuenta set nombre = 'Ingresos por nivelación de hojas de la gestión actual' where org_id = v_c.org_id and id = v_c.id;
  end loop;
  if exists (select 1 from app.cuenta c where c.codigo = '4110102'
             and not exists (select 1 from app.cuenta x where x.org_id = c.org_id and x.plan_id = c.plan_id and x.codigo = '4110104')) then
    raise exception 'hay un plan con la cuenta 4110102 y sin la 4110104: 4110102 no se llama «…nivelación…». Revisa ese nombre o crea 4110104 antes de migrar';
  end if;
end $$;

-- ---------------------------------------------------------------- cuenta del Haber
-- La gestión operativa (app.gestion_hojas), no el año calendario, a la fecha del recibo.
create function app.nivelacion_pasada(p_org uuid, p_gestion integer, p_fecha date) returns boolean
language sql stable set search_path = '' as $$ select coalesce(p_gestion < app.gestion_en_curso(p_org, p_fecha), false) $$;
revoke all on function app.nivelacion_pasada(uuid, integer, date) from public, anon, authenticated;

-- La regla contable del concepto sigue mandando; solo la de la gestión actual (4110102) se cambia por la de las pasadas. Un concepto
-- aparte pediría otra tarifa y su historia. Las semanas de la gestión actual van en una línea sin gestión: nunca son pasadas.
select pg_temp.parche('app.generar_asiento(app.operacion)',
  'when v_rl.caja_ref = ''origen'' then v_caja.cuenta_codigo else v_dest.cuenta_codigo end;',
  'when v_rl.caja_ref = ''origen'' then v_caja.cuenta_codigo else v_dest.cuenta_codigo end;
      if v_codigo = ''4110102'' and app.nivelacion_pasada(v_org, v_ol.gestion, p_o.fecha)
         and exists (select 1 from app.concepto k where k.org_id = v_org and k.id = v_ol.concepto_id and k.uso = ''nivelacion'') then
        v_codigo := ''4110104'';
      end if;');

-- Ninguna regla la nombra: sin esto se podría apagar y la nivelación de gestiones pasadas quedaría sin asiento.
select pg_temp.parche('app.cuentas_usos(uuid,text)',
  'select e.cuenta_codigo, ''el inventario de «''',
  'select ''4110104'', ''la nivelación de hojas de gestiones pasadas''
    where exists (select 1 from app.regla_contable r
                  join app.concepto c on c.org_id = r.org_id and c.id = r.concepto_id and c.uso = ''nivelacion'' and c.activo
                  join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.cuenta_codigo = ''4110102''
                  where r.org_id = p_org and r.reemplazada_en is null)
    union
    select e.cuenta_codigo, ''el inventario de «''');

-- ---------------------------------------------------------------- sin cuentas por cobrar
-- La función de antes queda en app, sin permisos, como referencia de las deudas que ya existieran; la pública rechaza.
alter function public.reconocer_deuda_hojas(text, uuid, integer, date, numeric) set schema app;
revoke all on function app.reconocer_deuda_hojas(text, uuid, integer, date, numeric) from public, anon, authenticated;

create function public.reconocer_deuda_hojas(p_clave text, p_vehiculo uuid, p_gestion integer, p_fecha date, p_importe_esperado numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('CON');
  perform p_clave, p_vehiculo, p_gestion, p_fecha, p_importe_esperado; -- la firma se conserva; sin esto db lint los marca sin usar
  raise exception 'las deudas de hojas ya no se registran: lo pendiente no genera cuenta por cobrar y se contabiliza recién al cobrarlo' using errcode = 'P0001';
end $$;
revoke all on function public.reconocer_deuda_hojas(text, uuid, integer, date, numeric) from public, anon;
grant execute on function public.reconocer_deuda_hojas(text, uuid, integer, date, numeric) to authenticated;

-- Su pantalla se retiró: la lista de propuestas queda sin acceso.
alter function public.deudas_hojas_propuestas(integer) set schema app;
revoke all on function app.deudas_hojas_propuestas(integer) from public, anon, authenticated;

-- Una deuda viva con saldo bloquea el cobro de esas semanas: cobrarlas aquí podría ser un segundo ingreso.
create or replace function app.deuda_hojas_motivo(p_org uuid, p_vehiculo uuid, p_gestion integer, p_importe numeric)
returns text language sql stable set search_path = '' as $$
  select format('la gestión %s tiene la deuda %s registrada (quedan Bs %s): no se cobra aquí hasta que Contabilidad la concilie en «CxC y CxP»',
                p_gestion, d.codigo, app.deuda_hojas_saldo(p_org, d.id))
  from app.deuda_hojas h join app.obligacion d on d.org_id = h.org_id and d.id = h.obligacion_id
  where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is null and app.deuda_hojas_saldo(p_org, d.id) > 0
$$;

-- ---------------------------------------------------------------- frecuencias: en orden
-- Se llama por cada semana de cada vehículo: en plpgsql el plan queda en caché (en sql, con su search_path, se rehace en cada llamada).
create or replace function app.inicio_gestion(p_org uuid, p_gestion integer)
returns date language plpgsql stable set search_path = '' as $$
begin
  return coalesce((select h.inicio from app.gestion_hojas h where h.org_id = p_org and h.gestion = p_gestion),
                  make_date(p_gestion, 1, 1) - (extract(isodow from make_date(p_gestion, 1, 1))::int - 1));
end $$;

-- Las semanas de una gestión que cuentan para la frecuencia: mientras estuvo en servicio y las que exige la vuelta de una inactividad
-- (quien entró a mitad de año no debe las anteriores a su alta, y el tiempo de baja no se debe). Con un dato del sistema anterior de
-- esa gestión, el vehículo ya circulaba aunque aquí su alta sea posterior (la lista de socios entró el 23-dic-2026): cuentan también
-- las anteriores a su primera alta.
-- shortcut: quien pasó de hoja de ruta a frecuencia a mitad de año debe como frecuencia lo anterior sin hoja; acotar cuando haya un «desde»
-- fiable del cambio de modalidad (audit_log solo dice cuándo se tecleó).
create function app.frecuencia_semanas(p_org uuid, p_vehiculo uuid, p_gestion integer, p_corte date)
returns table (semana integer) language sql stable set search_path = '' as $$
  select n from generate_series(1, 52) n
  where exists (select 1 from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion)
    and app.lunes_de(p_org, p_gestion, n) < (select coalesce(app.vehiculo_alta(p_org, p_vehiculo), date '9999-12-31'))
  union
  select e.semana from app.semanas_en_servicio(p_org, p_gestion, p_vehiculo) e
  union
  select r.semana from app.semanas_retorno(p_org, p_vehiculo, p_gestion, p_corte) r
  where not exists (select 1 from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo and v.baja_fecha < app.lunes_de(p_org, p_gestion, r.semana))
$$;

-- Lo que debe antes de la semana de p_corte (sin él, la de p_hoy), de la más antigua a la más nueva. p_hoy fija la gestión en curso: en
-- las semanas 51 y 52 el corte cae en la siguiente y la actual no puede tratarse como pasada. Cuántas faltan de una gestión pasada lo
-- dice la regla de siempre (app.hojas_debidas); en la actual y las siguientes, todas. Las del sistema anterior y las niveladas no tienen
-- número: cubren las primeras sin pagar.
create function app.frecuencias_atrasadas(p_org uuid, p_vehiculo uuid, p_hoy date, p_corte date default null)
returns table (gestion integer, semana integer, lunes date) language sql stable set search_path = '' as $$
  with c as (select app.gestion_en_curso(p_org, p_hoy) as g, x.corte, x.corte - (extract(isodow from x.corte)::int - 1) as lunes
             from (select coalesce(p_corte, p_hoy) as corte) x),
  d as materialized (
    select x.g, x.faltante, f.previas + f.nivelado as cubiertas
    from (select h.gestion as g, h.faltante from c cross join lateral app.hojas_debidas(p_org, p_vehiculo, c.g) h where h.estado = 'falta'
          union all
          select n.g, null from c cross join lateral generate_series(c.g, greatest(c.g, app.gestion_en_curso(p_org, c.lunes - 7))) n (g)) x
    cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, x.g) f
    where not f.exento),
  -- una vez por gestión: preguntarlo por cada semana tardaba 18 s con 105 radiomóviles
  sv as materialized (select d.g, s.semana as n from d cross join c cross join lateral app.frecuencia_semanas(p_org, p_vehiculo, d.g, c.corte) s),
  libres as (
    select d.g, sv.n, d.faltante, d.cubiertas, row_number() over (partition by d.g order by sv.n) as i
    from d join sv on sv.g = d.g cross join c
    where not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = d.g and h.semana = sv.n)
      and app.lunes_de(p_org, d.g, sv.n) < c.lunes)
  select l.g, l.n, app.lunes_de(p_org, l.g, l.n) from libres l
  where l.i > l.cubiertas and (l.faltante is null or l.i <= l.cubiertas + l.faltante)
  order by 1, 2
$$;

-- Las semanas sin pagar de una gestión hasta la actual, como las cobra la ventanilla: kardex y «sin comprar» dicen lo mismo.
create function app.frecuencia_impagas(p_org uuid, p_vehiculo uuid, p_gestion integer, p_hoy date)
returns table (semana integer) language sql stable set search_path = '' as $$
  select a.semana from app.frecuencias_atrasadas(p_org, p_vehiculo, p_hoy, p_hoy + 7) a where a.gestion = p_gestion
  union
  -- una gestión pasada sin datos o por revisar todavía no tiene cuenta: nada se da por cubierto
  select s.semana from app.frecuencia_semanas(p_org, p_vehiculo, p_gestion, p_hoy + 7) s
  where p_gestion < app.gestion_en_curso(p_org, p_hoy)
    and exists (select 1 from app.faltante_hojas_a(p_org, p_vehiculo, p_gestion) f where f.estado in ('sin_datos', 'revisar'))
    and app.lunes_de(p_org, p_gestion, s.semana) <= p_hoy
    and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = s.semana)
$$;
revoke all on function app.frecuencia_semanas(uuid, uuid, integer, date), app.frecuencias_atrasadas(uuid, uuid, date, date),
  app.frecuencia_impagas(uuid, uuid, integer, date) from public, anon, authenticated;

-- «0 semanas en G-1» (la vuelta de una inactividad) no cambia porque después se paguen como frecuencia atrasada.
select pg_temp.parche('app.semanas_retorno(uuid,uuid,integer,date)', 'and g.estado <> ''sin_datos'' and g.base = 0)',
  'and g.estado <> ''sin_datos'' and g.base = (select count(*) from app.semana_pagada h
                 join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
               where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion - 1 and o.fecha >= app.inicio_gestion(p_org, p_gestion)))');

-- ---------------------------------------------------------------- el cobro
select pg_temp.parche(f.f, v.viejo, v.nuevo)
from (select 'app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text)'::regprocedure as f) f
cross join lateral (values (1, -- declaraciones
$viejo$  v_deuda app.obligacion;
begin$viejo$,
$nuevo$  v_deuda app.obligacion;
  v_frec boolean; -- semanas de frecuencia: se pagan en orden y cada gestión a su precio
  v_gc int;       -- la gestión operativa en curso
begin$nuevo$),
(2, -- tope de la lista: quien debe varias gestiones de frecuencia las paga juntas
$viejo$cardinality(p_lunes) not between 1 and 53 then
      raise exception 'las semanas deben ser una lista de 1 a 53 lunes' using errcode = 'P0001';$viejo$,
$nuevo$cardinality(p_lunes) not between 1 and (case when p_uso = 'hoja' then 53 else 530 end) then
      raise exception 'las semanas deben ser una lista de 1 a % lunes', case when p_uso = 'hoja' then 53 else 530 end using errcode = 'P0001';$nuevo$),
(3,
$viejo$  select app.cobra_modalidad(v.modalidad) into v_mod from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;$viejo$,
$nuevo$  select app.cobra_modalidad(v.modalidad) into v_mod from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  if p_uso = 'nivelacion' and v_mod in ('frecuencia_semanal', 'frecuencia_camioneta') then
    raise exception 'la frecuencia no se nivela: las semanas atrasadas se cobran en orden, desde la más antigua, como frecuencia' using errcode = 'P0001';
  end if;
  v_frec := p_uso = 'frecuencia_semanal' and coalesce(v_mod in ('frecuencia_semanal', 'frecuencia_camioneta'), false);
  v_gc := app.gestion_en_curso(v_org, v_hoy);$nuevo$),
(4,
$viejo$app.semanas_vendibles(v_org, v_mod, v_hoy) s) order by l limit 1;
    if found then$viejo$,
-- de una frecuencia, una semana ya pasada solo se cobra si se debe (una pagada sigue hasta el rechazo que dice su recibo)
$nuevo$app.semanas_vendibles(v_org, v_mod, v_hoy) s
        where not v_frec or s.lunes >= date_trunc('week', v_hoy)::date
          or exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = s.gestion and h.semana = s.semana))
      and not (v_frec and l in (select a.lunes from app.frecuencias_atrasadas(v_org, p_vehiculo, v_hoy) a)) order by l limit 1;
    if found then
      if v_frec and v_l < date_trunc('week', v_hoy)::date then
        raise exception 'la semana del % no se debe (anterior a su alta, cubierta, exenta o de baja): no se cobra', v_l using errcode = 'P0001';
      end if;$nuevo$),
(5,
$viejo$    for v_g in select distinct g from unnest(v_gs) g loop
$viejo$,
$nuevo$    if v_frec then
      -- Con una semana van, en el mismo cobro, todas las que debe antes (con una futura, también la semana en curso y las intermedias).
      -- El autorizado paga la gestión en curso sin las pasadas.
      select a.gestion, a.semana into v_g, v_i from app.frecuencias_atrasadas(v_org, p_vehiculo, v_hoy, greatest(v_hoy, v_lunes[cardinality(v_lunes)])) a
      where a.lunes < v_lunes[cardinality(v_lunes)] and a.lunes <> all (v_lunes)
        and not (a.gestion < v_gc and v_gs[1] >= v_gc and app.hojas_autorizado(v_org, p_vehiculo))
      order by a.lunes limit 1;
      if found then
        raise exception 'el vehículo % debe la semana % de %: la frecuencia se paga en orden, desde la semana más antigua', v_placa, v_i, v_g using errcode = 'P0001';
      end if;
    end if;
    for v_g in select distinct g from unnest(v_gs) g loop
      if app.deuda_hojas_motivo(v_org, p_vehiculo, v_g, null) is not null then
        raise exception '%', app.deuda_hojas_motivo(v_org, p_vehiculo, v_g, null) using errcode = 'P0001';
      end if;
$nuevo$),
(6, -- lo que falta de una frecuencia ya lo exige el orden; y al pagar una gestión atrasada no se piden datos de antes de la primera del vehículo
$viejo$x where x = v_g - 1)) d
        order by d.gestion limit 1;$viejo$,
$nuevo$x where x = v_g - 1)) d
        where not v_frec or d.estado <> 'falta'
          and not (d.estado = 'sin_datos' and v_g < v_gc and d.gestion < app.primera_gestion(v_org, p_vehiculo)) order by d.gestion limit 1;$nuevo$),
(7,
$viejo$      where not exists (select 1 from unnest(v_gs, v_ss) x (g, s) where x.g = v_g and x.s = r.semana);$viejo$,
$nuevo$      where not v_frec and not exists (select 1 from unnest(v_gs, v_ss) x (g, s) where x.g = v_g and x.s = r.semana);$nuevo$),
(8,
$viejo$  v_total := v_precio * case when v_semanal then cardinality(v_lunes) - v_np else v_cant end + coalesce(v_patr * v_np, 0) + coalesce(p_ahorro, 0);$viejo$,
$nuevo$  if v_frec then
    select x into v_g from unnest(v_gs) x where app.precio_gestion(v_org, v_uso, x, v_hoy) is null order by x limit 1;
    if found then
      raise exception 'falta el precio que regía en la gestión % del concepto %: la contadora lo carga en Configuración, Conceptos, con una fecha de esa gestión',
        v_g, v_con.codigo using errcode = 'P0001';
    end if;
  end if;
  v_total := case when v_frec then (select sum(coalesce(p_precio, app.precio_gestion(v_org, v_uso, x, v_hoy))) from unnest(v_gs) x)
                  else v_precio * case when v_semanal then cardinality(v_lunes) - v_np else v_cant end + coalesce(v_patr * v_np, 0) end
             + coalesce(p_ahorro, 0);$nuevo$),
(9,
$viejo$  v_junto := case when p_uso = 'frecuencia_semanal' then cardinality(v_gs) else v_np end;$viejo$,
$nuevo$  if v_frec then
    -- Un recibo por cada gestión atrasada (a su precio; la gestión en la línea fecha el precio y el reparto) y uno con las de la actual.
    -- La clave de cada recibo termina en las semanas acumuladas, como antes: con una sola gestión queda igual.
    for v_f in select least(x.g, v_gc) as gestion, count(*)::int as n, sum(count(*)) over (order by least(x.g, v_gc))::int as k, min(x.s) as s, min(x.g) as g,
                      jsonb_agg(jsonb_build_array(x.g, x.s) order by x.g, x.s) as semanas
               from unnest(v_gs, v_ss) x (g, s) group by 1 order by 1 loop
      if v_f.n > 1 or v_f.gestion < v_gc then
        perform set_config('app.semanas_recibo', v_f.semanas::text, true);
      end if;
      v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
        'idempotency_key', 'cobro:' || p_clave::text || ':' || v_f.k, 'sentido', 'entrada', 'caja', v_ci.codigo,
        'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
        'lineas', jsonb_build_array(jsonb_build_object('concepto', v_con.codigo, 'cantidad', v_f.n,
          'gestion', case when v_f.gestion < v_gc then v_f.gestion when v_f.n = 1 then v_f.g end,
          'semana', case when v_f.gestion >= v_gc and v_f.n = 1 then v_f.s end)
          || case when p_precio is null then '{}'::jsonb
                  else jsonb_build_object('precio', p_precio, 'tarifa', app.precio_gestion(v_org, v_uso, v_f.gestion, v_hoy)) end)), false);
    end loop;
  end if;
  v_junto := v_np;$nuevo$),
(10,
$viejo$  for v_k in greatest(v_junto, 1) .. cardinality(v_gs) loop$viejo$,
$nuevo$  for v_k in greatest(v_junto, 1) .. case when v_frec then 0 else cardinality(v_gs) end loop$nuevo$),
(11, -- la ventanilla ya no cobra deudas reconocidas: deuda_hojas_cobrar solo devuelve null o rechaza (con la deuda bloqueada)
$viejo$    v_deuda := app.deuda_hojas_cobrar(v_org, p_vehiculo, p_gestion, v_tarifa * v_cant, v_cant);
    if v_deuda.id is not null and v_precio <> v_tarifa then
      raise exception 'la gestión % ya está registrada como deuda (%): se cobra completa, Bs %', p_gestion, v_deuda.codigo, v_tarifa * v_cant using errcode = 'P0001';
    end if;
    v_titular := coalesce(v_deuda.persona_id, v_titular);
$viejo$,
$nuevo$    perform app.deuda_hojas_cobrar(v_org, p_vehiculo, p_gestion, v_tarifa * v_cant, v_cant);
$nuevo$),
(12,
$viejo$  -- El movimiento antes del asiento: con él, app.generar_asiento abona la cuenta por cobrar y no el ingreso.
  if v_deuda.id is not null then
    insert into app.obligacion_movimiento (org_id, obligacion_id, clase, operacion_id, importe, clave, huella)
    values (v_org, v_deuda.id, 'aplicacion', v_ids[1], v_total, 'cobro:' || p_clave::text, md5('cobro_deuda_hojas:' || p_clave::text));
  end if;
$viejo$,
$nuevo$$nuevo$),
(13,
$viejo$  -- Gestión con deuda reconocida: el recibo va a nombre de quien la debe.$viejo$,
$nuevo$  -- Con una deuda viva de esa gestión no se cobra aquí.$nuevo$),
(14, -- al final: mientras la función la usaba, no se podía quitar
$viejo$  v_deuda app.obligacion;
$viejo$,
$nuevo$$nuevo$)
) v (n, viejo, nuevo)
order by v.n;

-- Un recibo de frecuencias de una gestión pasada lleva la gestión en la línea y sus semanas en el ajuste de la transacción.
select pg_temp.parche('app.kardex_hoja_registrar()', 'if not (new.semana is null and new.gestion is not null) then',
  'if not (new.semana is null and new.gestion is not null) or coalesce(current_setting(''app.semanas_recibo'', true), '''') <> '''' then');
select pg_temp.parche('app.kardex_hoja_registrar()', 'elsif new.semana is null and new.gestion is null and new.cantidad between 2 and 53 then',
  'elsif new.semana is null and (new.gestion is not null or new.cantidad between 2 and 53) then');

-- ---------------------------------------------------------------- lo que ve la ventanilla
-- La frecuencia lista lo que debe (con el precio de su gestión si es pasada) y no ofrece nivelar.
select pg_temp.parche('public.cobro_vehiculo(uuid)', v.viejo, v.nuevo)
from (values (1,
$viejo$app.semanas_retorno(v_org, v_veh.id, g.gestion, v_hoy) x)$viejo$,
$nuevo$app.semanas_retorno(v_org, v_veh.id, g.gestion, v_hoy) x where v_cobra = 'hoja'),
      sv as materialized (select * from app.semanas_vendibles(v_org, v_cobra, v_hoy)),
      -- hasta la última que se ofrece: las pasadas salen como «debe»; la actual y las siguientes, como «orden» (se pagan seguidas)
      a as materialized (select * from app.frecuencias_atrasadas(v_org, v_veh.id, v_hoy, (select max(sv.lunes) from sv) + 7) where v_cobra <> 'hoja')$nuevo$),
(2,
$viejo$|| case when s.adelantada then '{"adelantada": true}'::jsonb else '{}'::jsonb end order by s.lunes)$viejo$,
$nuevo$|| case when s.adelantada then '{"adelantada": true}'::jsonb else '{}'::jsonb end
               || case when a.lunes is null then '{}'::jsonb
                       when a.lunes >= v_hoy - (extract(isodow from v_hoy)::int - 1) then '{"orden": true}'::jsonb
                       when a.gestion >= app.gestion_en_curso(v_org, v_hoy) then '{"debe": true}'::jsonb
                       else jsonb_build_object('debe', true, 'precio', app.precio_gestion(v_org, v_cobra, a.gestion, v_hoy))
                            || case when app.hojas_autorizado(v_org, v_veh.id) then '{"optativa": true}'::jsonb else '{}'::jsonb end end
               order by s.lunes)$nuevo$),
(3,
$viejo$from app.semanas_vendibles(v_org, v_cobra, v_hoy) s
      left join$viejo$,
$nuevo$from (select * from sv
            union all
            select a.lunes, a.gestion, a.semana, false, false from a where a.lunes not in (select sv.lunes from sv)) s
      left join a on a.lunes = s.lunes
      left join$nuevo$),
(4,
$viejo$and exists (select 1 from app.hojas_debidas(v_org, v_veh.id, v_g)) then$viejo$,
$nuevo$and exists (select 1 from app.hojas_debidas(v_org, v_veh.id, v_g) d where v_cobra = 'hoja' or d.estado <> 'falta') then$nuevo$),
(5,
$viejo$select min(d.gestion) filter (where d.estado = 'falta'),$viejo$,
$nuevo$select min(d.gestion) filter (where d.estado = 'falta' and v_cobra = 'hoja'),$nuevo$),
(6,
$viejo$where d.estado = 'falta';$viejo$,
$nuevo$where d.estado = 'falta' and v_cobra = 'hoja';$nuevo$),
(7,
$viejo$left join r on r.gestion = s.gestion and r.semana = s.semana));$viejo$,
-- de una frecuencia, las pasadas sin pagar que no se deben no se ofrecen
$nuevo$left join r on r.gestion = s.gestion and r.semana = s.semana
      where v_cobra = 'hoja' or s.lunes >= date_trunc('week', v_hoy)::date or a.lunes is not null or h.semana is not null));$nuevo$),
(8,
$viejo$|| case when v_52 then '{"antes52": true}'::jsonb else '{}'::jsonb end);$viejo$,
$nuevo$|| case when v_52 then '{"antes52": true}'::jsonb else '{}'::jsonb end);
    if v_cobra <> 'hoja' and coalesce(v_sin_datos, v_revisar) is null then
      v_res := v_res - 'nivelacion';
    end if;$nuevo$)
) v (n, viejo, nuevo)
order by v.n;

-- ---------------------------------------------------------------- Canastón
-- Una semana de frecuencia pagada con la gestión ya terminada y pasada la fecha límite libera el cobro pero no el Canastón, como la nivelación.
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and (p_corte is null or o.fecha <= p_corte);',
  'where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and (p_corte is null or o.fecha <= p_corte)
    and (p_limite is null or o.fecha <= greatest(p_limite, app.inicio_gestion(p_org, p_gestion + 1) - 1));');
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  '-- La deuda reconocida ya saldada cuenta como nivelación',
  'if p_limite is not null then
    v_tarde := v_tarde + (select count(*) from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
      where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and (p_corte is null or o.fecha <= p_corte)
        and o.fecha > greatest(p_limite, app.inicio_gestion(p_org, p_gestion + 1) - 1));
  end if;
  -- La deuda reconocida ya saldada cuenta como nivelación');

-- ---------------------------------------------------------------- kardex: comprada o regularizada
select pg_temp.parche('public.kardex_vehiculo(uuid,integer)', v.viejo, v.nuevo)
from (values (1, 'select distinct on (m.semana) m.semana, m.operacion_id from mov m', 'select distinct on (m.semana) m.semana, m.operacion_id, m.cobro from mov m'),
  (2, 'case when vivo.operacion_id is not null then ''comprada''',
      'case when vivo.cobro = ''nivelacion'' then ''regularizada''
                when vivo.operacion_id is not null then ''comprada'''),
  (3, '''compradas'', count(*) filter (where f.estado = ''comprada''),',
      '''compradas'', count(*) filter (where f.estado = ''comprada''), ''regularizadas'', count(*) filter (where f.estado = ''regularizada''),
                            ''cubiertas'', count(*) filter (where f.estado = ''cubierta''),'),
  -- la frecuencia cuenta las semanas, lo que falta y su importe como la ventanilla; las primeras sin recibo que cubren las previas o una
  -- nivelación salen «cubierta»
  (4, 'serv as (select e.semana from app.semanas_en_servicio(v_org, v_g, v_veh.id) e),',
      'serv as (select e.semana from app.semanas_en_servicio(v_org, v_g, v_veh.id) e where v_cobra not in (''frecuencia_semanal'', ''frecuencia_camioneta'')
           union all select x.semana from app.frecuencia_semanas(v_org, v_veh.id, v_g, v_hoy + 7) x where v_cobra in (''frecuencia_semanal'', ''frecuencia_camioneta'')),
  impagas as materialized (select i.semana from app.frecuencia_impagas(v_org, v_veh.id, v_g, v_hoy) i where v_cobra in (''frecuencia_semanal'', ''frecuencia_camioneta'')),'),
  (5, 'when s.lunes <= v_hoy then ''sin_comprar''',
      'when s.lunes <= v_hoy and v_cobra in (''frecuencia_semanal'', ''frecuencia_camioneta'') and not exists (select 1 from impagas i where i.semana = s.n)
                  then case when exists (select 1 from app.faltante_hojas_a(v_org, v_veh.id, v_g) x where x.exento) then ''fuera'' else ''cubierta'' end
                when s.lunes <= v_hoy then ''sin_comprar'''),
  (6, '''minimo'', v_f.minimo, ''faltante'', v_f.faltante, ''precio'', v_precio, ''total'', v_precio * v_f.faltante));',
      '''minimo'', v_f.minimo, ''faltante'', v_f.faltante, ''precio'', v_precio, ''total'', v_precio * v_f.faltante)
        || coalesce((select jsonb_build_object(''faltante'', x.n, ''total'', v_precio * x.n)
                       || case when v_f.estado in (''falta'', ''al_dia'') then jsonb_build_object(''estado'', case when x.n > 0 then ''falta'' else ''al_dia'' end) else ''{}''::jsonb end
                     from (select count(*)::int as n from app.frecuencia_impagas(v_org, v_veh.id, v_g, v_hoy)) x
                     where v_cobra in (''frecuencia_semanal'', ''frecuencia_camioneta'') and not v_f.exento), ''{}''::jsonb));')
) v (n, viejo, nuevo)
order by v.n;

-- ---------------------------------------------------------------- listas
-- Semanas sin comprar: compradas y niveladas separadas, como en el kardex.
select pg_temp.parche('public.semanas_sin_comprar(integer,uuid,text)', v.viejo, v.nuevo)
from (values (1, 'compras as (select distinct h.vehiculo_id, h.semana from app.semana_pagada h where h.org_id = v_org and h.gestion = v_g),',
    'compras as (select distinct h.vehiculo_id, h.semana from app.semana_pagada h where h.org_id = v_org and h.gestion = v_g),
  regu as (select distinct c.vehiculo_id, c.semana from app.kardex_cobro c
           where c.org_id = v_org and c.gestion = v_g and c.tipo = ''nivelacion'' and c.semana is not null and c.anulada_por is null),'),
  (2, 'count(*) filter (where k.semana is not null)::int as compradas,',
    'count(*) filter (where k.semana is not null and n.semana is null)::int as compradas,
           count(n.semana)::int as regularizadas,'),
  (3, 'left join compras k on k.vehiculo_id = v.id and k.semana = s.semana',
    'left join compras k on k.vehiculo_id = v.id and k.semana = s.semana
    left join regu n on n.vehiculo_id = v.id and n.semana = s.semana'),
  (4, 'y) as niveladas', 'y) + p.regularizadas as niveladas'),
  -- la frecuencia: lo pagado y lo que la ventanilla le cobraría
  (5, 'por_veh as (', 'semv as materialized (
    select v.id as vehiculo_id, e.semana from veh v join app.semanas_en_servicio(v_org, v_g) e on e.vehiculo_id = v.id and e.lunes <= v_hoy
    where v.modalidad = ''hoja_ruta''
    union all
    select v.id, x.semana from veh v
    cross join lateral (select c.semana from compras c where c.vehiculo_id = v.id and app.lunes_de(v_org, v_g, c.semana) <= v_hoy
                        union select i.semana from app.frecuencia_impagas(v_org, v.id, v_g, v_hoy) i) x
    where v.modalidad <> ''hoja_ruta''),
  por_veh as ('),
  (6, 'join app.semanas_en_servicio(v_org, v_g) s on s.vehiculo_id = v.id and s.lunes <= v_hoy', 'join semv s on s.vehiculo_id = v.id')
) v (n, viejo, nuevo)
order by v.n;

-- Frecuencias pendientes: cuenta como la ventanilla (lo atrasado de cualquier gestión, desde el alta, más la semana en curso).
create or replace function public.frecuencias_pendientes()
returns table (vehiculo_id uuid, codigo text, placa text, titular text, gestion integer, semana integer, debe integer)
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  return query
  select ve.id, ve.codigo, vp.placa, pe.nombre, app.gestion_en_curso(v_org, v_hoy),
         coalesce((select so.semana from app.semana_operativa(v_org, v_hoy) so), 52), d.n -- sin semana: los días entre dos gestiones
  from app.vehiculo ve
  left join app.vehiculo_placa vp on vp.org_id = ve.org_id and vp.vehiculo_id = ve.id and vp.vigente_hasta is null
  left join app.titularidad ti on ti.org_id = ve.org_id and ti.vehiculo_id = ve.id and ti.vigente_hasta is null
  left join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
  cross join lateral (select count(*)::int as n from app.frecuencias_atrasadas(v_org, ve.id, v_hoy, v_hoy + 7)) d
  where ve.org_id = v_org and ve.modalidad in ('radio_movil', 'camioneta') and ve.baja_fecha is null and d.n > 0
  order by d.n desc, vp.placa, ve.codigo;
end $$;

-- ---------------------------------------------------------------- reportes
-- Ingresos: la nivelación sale en un renglón por la gestión actual y uno por cada gestión pasada.
select pg_temp.parche('app.filas_ingresos(uuid,date,date)', 'k.id, k.codigo, k.nombre,',
  'k.id, k.codigo, k.nombre || case when k.uso is distinct from ''nivelacion'' then ''''
           when app.nivelacion_pasada(o.org_id, l.gestion, coalesce(r.fecha, o.fecha)) then '', gestión '' || l.gestion
           else '', gestión actual'' end,');
select pg_temp.parche('app.ingresos_json(uuid,date,date,boolean)', 'order by c.codigo) as conceptos', 'order by c.codigo, c.nombre) as conceptos');

-- Nivelaciones: además del detalle, el total de la gestión actual y el de cada gestión pasada.
create or replace function public.reporte_nivelaciones(p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS'); -- los de reporte_ingresos
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  return (
    with f as materialized (
      select o.fecha, o.created_at, app.recibo_texto(o.serie, o.numero) as recibo, pe.nombre as titular, c.nombre as concepto,
             (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = k.vehiculo_id
                and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha)
              order by vp.vigente_desde desc limit 1) as placa,
             k.gestiones, k.semanas, l.cantidad * s.signo as cantidad,
             case when o.moneda = 'BOB' then l.importe * s.signo else 0 end as bs,
             case when o.moneda = 'USD' then l.importe * s.signo else 0 end as usd,
             (a.id is not null and a.fecha <= v_p[2]) as anulado,
             case when r.id is not null then app.recibo_ref(r.serie, r.numero, r.fecha, o.fecha) end as anula,
             -- null: gestión actual. Las de frecuencia son de antes de que dejaran de nivelarse.
             case when k.hoja and app.nivelacion_pasada(v_org, k.gestion, coalesce(r.fecha, o.fecha)) then k.gestion end as pasada,
             not k.hoja as frecuencia
      from app.operacion o
      join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id and (ca.tipo = 'ingresos' or ca.tipo = 'banco' and o.serie <> 'AP')
      -- la anulación no tiene filas en el kardex: se miran las de su original
      cross join lateral (
        select (array_agg(x.vehiculo_id))[1] as vehiculo_id, jsonb_agg(distinct x.gestion) as gestiones,
               jsonb_agg(jsonb_build_object('gestion', x.gestion, 'semana', x.semana) order by x.gestion, x.semana)
                 filter (where x.semana is not null) as semanas,
               min(x.gestion) as gestion, bool_and(x.tipo = 'nivelacion') as hoja
        from app.kardex_cobro x
        where x.org_id = o.org_id and x.operacion_id = coalesce(o.revierte_a, o.id)
          and (x.tipo = 'nivelacion' or x.semana is null and x.tipo <> 'frecuencia_anual')
        having count(*) > 0) k
      join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
      join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
      left join app.persona pe on pe.org_id = o.org_id and pe.id = o.persona_id
      left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
      left join app.operacion a on a.org_id = o.org_id and a.revierte_a = o.id
      cross join lateral (select case when o.revierte_a is null then 1 else -1 end as signo) s
      where o.org_id = v_org and o.sentido = 'entrada' and o.fecha between v_p[1] and v_p[2]
        and not (r.id is not null and r.fecha >= v_p[1]))
    select jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2],
      'filas', coalesce(jsonb_agg(jsonb_build_object('fecha', f.fecha, 'recibo', f.recibo, 'placa', f.placa, 'titular', f.titular,
          'concepto', f.concepto, 'gestiones', f.gestiones, 'semanas', f.semanas, 'cantidad', f.cantidad, 'bs', f.bs, 'usd', f.usd,
          'anulado', f.anulado, 'anula', f.anula) order by f.fecha, f.created_at, f.recibo), '[]'::jsonb),
      'resumen', (select coalesce(jsonb_agg(jsonb_build_object('gestion', t.pasada, 'frecuencia', t.frecuencia, 'cantidad', t.cantidad, 'bs', t.bs, 'usd', t.usd)
                                            order by t.frecuencia, t.pasada nulls first), '[]'::jsonb)
                  from (select g.pasada, g.frecuencia, sum(g.cantidad) as cantidad, sum(g.bs) as bs, sum(g.usd) as usd
                        from f g where not g.anulado group by g.pasada, g.frecuencia) t),
      'total', jsonb_build_object('cantidad', coalesce(sum(f.cantidad) filter (where not f.anulado), 0),
          'bs', coalesce(sum(f.bs) filter (where not f.anulado), 0), 'usd', coalesce(sum(f.usd) filter (where not f.anulado), 0)))
    from f);
end $$;
