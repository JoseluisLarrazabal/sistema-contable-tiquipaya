-- Deuda de hojas reconocida (KAR-08): la contadora registra como cuenta por cobrar lo que quedó sin pagar de una gestión
-- terminada; el ingreso se reconoce ahí y no otra vez al cobrar. Además, la autorización para seguir comprando.
-- Spec: docs/plan-deuda-hojas.md, «Cómo se construye».

-- ---------------------------------------------------------------- tablas
-- anulado_*: la llena la reversión del asiento de la deuda (app.deuda_hojas_revertir); libera la gestión.
create table app.deuda_hojas (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  gestion int not null check (gestion between 2000 and 2200),
  obligacion_id uuid not null,
  uso text not null check (uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_camioneta', 'frecuencia_anual')),
  cantidad int not null check (cantidad between 1 and 52),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulado_por uuid references auth.users (id),
  anulado_at timestamptz,
  anulado_motivo text,
  check ((anulado_at is null) = (anulado_motivo is null)),
  unique (org_id, obligacion_id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  foreign key (org_id, obligacion_id) references app.obligacion (org_id, id)
);
create unique index deuda_hojas_vigente on app.deuda_hojas (org_id, vehiculo_id, gestion) where anulado_at is null;

-- Quita solo el bloqueo de venta por gestiones anteriores. anulado_* es el retiro o el fin de la titularidad de persona_id, el titular
-- que la recibió (app.autorizacion_cerrar).
create table app.autorizacion_hojas (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  persona_id uuid not null,
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 300),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulado_por uuid references auth.users (id),
  anulado_at timestamptz,
  anulado_motivo text check (btrim(anulado_motivo) <> '' and length(anulado_motivo) <= 300),
  check ((anulado_at is null) = (anulado_motivo is null)),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  foreign key (org_id, persona_id) references app.persona (org_id, id)
);
create unique index autorizacion_hojas_vigente on app.autorizacion_hojas (org_id, vehiculo_id) where anulado_at is null;

create trigger inmutable before update or delete on app.deuda_hojas for each row execute function app.solo_anular();
create trigger inmutable_truncar before truncate on app.deuda_hojas for each statement execute function app.solo_anular();
create trigger inmutable before update or delete on app.autorizacion_hojas for each row execute function app.solo_anular();
create trigger inmutable_truncar before truncate on app.autorizacion_hojas for each statement execute function app.solo_anular();
alter table app.deuda_hojas enable always trigger inmutable;
alter table app.deuda_hojas enable always trigger inmutable_truncar;
alter table app.autorizacion_hojas enable always trigger inmutable;
alter table app.autorizacion_hojas enable always trigger inmutable_truncar;

comment on table app.deuda_hojas is 'bitacora:{"modulo":"Contabilidad","nombre":"Deuda de hojas reconocida","registro":["vehiculo_id","gestion"]}';
comment on table app.autorizacion_hojas is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Autorización para seguir comprando","registro":["vehiculo_id","motivo"]}';
select app.auditar_tabla('app.deuda_hojas');
select app.auditar_tabla('app.autorizacion_hojas');

alter table app.deuda_hojas enable row level security;
alter table app.autorizacion_hojas enable row level security;
revoke all on app.deuda_hojas, app.autorizacion_hojas from public, anon, authenticated;
grant select on app.deuda_hojas, app.autorizacion_hojas to authenticated;
create policy deuda_hojas_select on app.deuda_hojas for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
create policy autorizacion_hojas_select on app.autorizacion_hojas for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));

-- ---------------------------------------------------------------- qué se debe y qué está pagado
create function app.cuenta_deuda_hojas(p_uso text) returns text
language sql immutable set search_path = ''
as $$ select case p_uso when 'frecuencia_anual' then '1120104' else '1120103' end $$;

-- La autorización es del titular: se cierra al terminar su titularidad (transferencia o baja) o al corregir la persona, y no revive si
-- el vehículo vuelve a la misma. Las funciones que la cambian ya bloquearon el vehículo.
create function app.autorizacion_cerrar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  update app.autorizacion_hojas set anulado_por = auth.uid(), anulado_at = now(), anulado_motivo = 'terminó la titularidad: cambio de titular o baja'
  where org_id = new.org_id and vehiculo_id = new.vehiculo_id and anulado_at is null;
  return null;
end $$;
create trigger autorizacion_cerrar after update on app.titularidad for each row
  when (old.vigente_hasta is null and (new.vigente_hasta is not null or new.persona_id <> old.persona_id))
  execute function app.autorizacion_cerrar();
alter table app.titularidad enable always trigger autorizacion_cerrar;

create function app.hojas_autorizado(p_org uuid, p_vehiculo uuid) returns boolean
language sql stable set search_path = ''
as $$ select exists (select 1 from app.autorizacion_hojas a where a.org_id = p_org and a.vehiculo_id = p_vehiculo and a.anulado_at is null) $$;

-- ¿Hay que mirar las gestiones anteriores antes de vender en p_gestion? Sin semanas pagadas en ella, como siempre. Si el vehículo
-- tuvo alguna autorización, aunque ya las tenga: con ella pudo comprar debiendo, y retirarla tiene que volver a bloquear.
create function app.hojas_revisar_anteriores(p_org uuid, p_vehiculo uuid, p_gestion int) returns boolean
language sql stable set search_path = ''
as $$
  select exists (select 1 from app.autorizacion_hojas a where a.org_id = p_org and a.vehiculo_id = p_vehiculo)
      or not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion)
$$;

-- ¿La primera compra posterior a p_gestion se hizo con una autorización vigente en ese momento? Entonces anular lo anterior no abre
-- nada que no estuviera abierto.
create function app.hojas_compra_autorizada(p_org uuid, p_vehiculo uuid, p_gestion int) returns boolean
language sql stable set search_path = ''
as $$
  select exists (
    select 1 from (
      select min(o.created_at) as en from app.operacion o where o.org_id = p_org and o.id in (
        select h.operacion_id from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion > p_gestion
        union all
        select c.operacion_id from app.kardex_cobro c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion > p_gestion
          and c.tipo = 'frecuencia_anual' and c.anulada_por is null)) compra
    join app.autorizacion_hojas a on a.org_id = p_org and a.vehiculo_id = p_vehiculo
      and a.created_at <= compra.en and (a.anulado_at is null or a.anulado_at >= compra.en))
$$;

-- Fecha de la última reversa de un reconocimiento de ese vehículo y gestión (null: nunca se anuló). El nuevo se fecha desde ahí:
-- con la fecha del 31-dic, el ingreso de aquel año quedaría contado dos veces.
create function app.deuda_hojas_corrige(p_org uuid, p_vehiculo uuid, p_gestion int) returns date
language sql stable set search_path = ''
as $$
  select max(r.fecha) from app.deuda_hojas h
  join app.obligacion_movimiento m on m.org_id = h.org_id and m.obligacion_id = h.obligacion_id and m.clase = 'origen'
  join app.asiento r on r.org_id = m.org_id and r.revierte_a = m.asiento_id
  where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is not null
$$;

-- Saldo por movimientos y no por asientos: un recibo pendiente de asiento ya pagó (y no se cobra dos veces).
create function app.deuda_hojas_saldo(p_org uuid, p_obligacion uuid) returns numeric
language sql stable set search_path = ''
as $$
  select d.importe - coalesce((
    select sum(m.importe) from app.obligacion_movimiento m
    where m.org_id = d.org_id and m.obligacion_id = d.id and m.clase = 'aplicacion'
      and not exists (select 1 from app.operacion r where r.org_id = m.org_id and r.revierte_a = m.operacion_id)
      and not exists (select 1 from app.asiento r where r.org_id = m.org_id and r.revierte_a = m.asiento_id)), 0)
  from app.obligacion d where d.org_id = p_org and d.id = p_obligacion
$$;

-- La deuda de la gestión ya saldada (pagada o condonada) que cuenta como nivelación. La saldada en ventanilla no entra:
-- su recibo ya está en el kardex. p_corte: solo lo pagado hasta esa fecha.
create function app.deuda_hojas_pagada(p_org uuid, p_vehiculo uuid, p_gestion int, p_corte date default null)
returns table (uso text, cantidad int, fecha date, sin_pago boolean)
language plpgsql stable set search_path = ''
as $$
#variable_conflict use_column
begin
  -- plpgsql guarda el plan: se llama varias veces por vehículo en el Canastón.
  return query
  select h.uso, h.cantidad, x.fecha, x.sin_pago
  from app.deuda_hojas h
  join app.obligacion d on d.org_id = h.org_id and d.id = h.obligacion_id
  cross join lateral (
    select sum(m.importe) as pagado, max(coalesce(o.fecha, a.fecha)) as fecha, bool_or(m.operacion_id is null) as sin_pago,
           bool_or(exists (select 1 from app.kardex_cobro c where c.org_id = m.org_id and c.operacion_id = m.operacion_id and c.anulada_por is null)) as en_kardex
    from app.obligacion_movimiento m
    left join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
    left join app.asiento a on a.org_id = m.org_id and a.id = m.asiento_id
    where m.org_id = h.org_id and m.obligacion_id = h.obligacion_id and m.clase = 'aplicacion'
      and not exists (select 1 from app.operacion r where r.org_id = m.org_id and r.revierte_a = m.operacion_id)
      and not exists (select 1 from app.asiento r where r.org_id = m.org_id and r.revierte_a = m.asiento_id)
      and (p_corte is null or coalesce(o.fecha, a.fecha) <= p_corte)) x
  where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is null
    and x.pagado >= d.importe and not x.en_kardex;
end $$;

-- Por qué la ventanilla no puede cobrar la gestión con deuda reconocida (null: puede, o no hay deuda pendiente).
create function app.deuda_hojas_motivo(p_org uuid, p_vehiculo uuid, p_gestion int, p_importe numeric) returns text
language plpgsql stable set search_path = ''
as $$
declare
  v_d app.obligacion;
  v_saldo numeric;
begin
  select d.* into v_d from app.deuda_hojas h join app.obligacion d on d.org_id = h.org_id and d.id = h.obligacion_id
  where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is null;
  if not found then
    return null;
  end if;
  v_saldo := app.deuda_hojas_saldo(p_org, v_d.id);
  if v_saldo <= 0 then
    return null;
  elsif v_saldo < v_d.importe then
    return format('la gestión %s tiene pagos parciales en la deuda %s (quedan Bs %s): el saldo lo cobra Contabilidad en Cuentas', p_gestion, v_d.codigo, v_saldo);
  elsif p_importe is distinct from v_saldo then
    return format('la deuda %s de la gestión %s es de Bs %s y hoy la nivelación da %s: Contabilidad tiene que anular el asiento de la deuda y reconocerla de nuevo',
      v_d.codigo, p_gestion, v_saldo, coalesce('Bs ' || p_importe, 'otro importe'));
  end if;
  return null;
end $$;

-- La ventanilla: bloquea la deuda pendiente de la gestión y la devuelve (null si no hay nada que abonar). p_cantidad: lo que el cobro
-- va a nivelar; si la deuda se saldó mientras tanto, el cobro se rechaza: nunca sigue como una nivelación común (segundo ingreso).
create function app.deuda_hojas_cobrar(p_org uuid, p_vehiculo uuid, p_gestion int, p_importe numeric, p_cantidad int) returns app.obligacion
language plpgsql set search_path = ''
as $$
declare
  v_d app.obligacion;
  v_motivo text;
  v_f record;
begin
  select d.* into v_d from app.deuda_hojas h join app.obligacion d on d.org_id = h.org_id and d.id = h.obligacion_id
  where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is null;
  if not found then
    return null;
  end if;
  perform 1 from app.obligacion d where d.org_id = p_org and d.id = v_d.id for update;
  -- Releído con la deuda bloqueada: pudo anularse o pagarse en Cuentas mientras se esperaba.
  if not exists (select 1 from app.deuda_hojas h where h.org_id = p_org and h.obligacion_id = v_d.id and h.anulado_at is null) then
    return null;
  end if;
  if app.deuda_hojas_saldo(p_org, v_d.id) <= 0 then
    select * into v_f from app.faltante_hojas_a(p_org, p_vehiculo, p_gestion);
    if v_f.estado = 'al_dia' or (v_d.cuenta_codigo <> app.cuenta_deuda_hojas('frecuencia_anual') and v_f.faltante is distinct from p_cantidad) then
      raise exception 'la deuda % de la gestión % ya está saldada: vuelve a cargar el vehículo', v_d.codigo, p_gestion using errcode = 'P0001';
    end if;
    return null;
  end if;
  v_motivo := app.deuda_hojas_motivo(p_org, p_vehiculo, p_gestion, p_importe);
  if v_motivo is not null then
    raise exception '%', v_motivo using errcode = 'P0001';
  end if;
  perform 1 from app.persona p where p.org_id = p_org and p.id = v_d.persona_id for share;
  return v_d;
end $$;

-- Lo que la ficha del cobro agrega por deudas y autorización.
create function app.cobro_vehiculo_deudas(p_org uuid, p_vehiculo uuid, p_res jsonb) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_res jsonb := p_res;
  v_motivo text;
begin
  -- Las claves de deuda y autorización solo salen cuando aplican.
  v_res := v_res || coalesce((
    select jsonb_build_object('autorizacion', jsonb_build_object('motivo', a.motivo, 'desde', a.created_at,
      'gestion', (select min(s.gestion) from app.semanas_cobrables(p_org, app.hoy(p_org)) s))) from app.autorizacion_hojas a
    where a.org_id = p_org and a.vehiculo_id = p_vehiculo and a.anulado_at is null), '{}'::jsonb);
  if v_res ? 'nivelacion' then
    v_motivo := app.deuda_hojas_motivo(p_org, p_vehiculo, (v_res -> 'nivelacion' ->> 'gestion')::int, (v_res -> 'nivelacion' ->> 'total')::numeric);
    if v_motivo is not null then
      v_res := jsonb_set(v_res, '{nivelacion,motivo}', to_jsonb(v_motivo));
    end if;
  end if;
  -- Las pendientes con deuda ya pagada en parte muestran lo que queda, no la tarifa completa.
  if v_res ? 'nivelacion' then
    v_res := jsonb_set(v_res, '{nivelacion,pendientes}', (
      select coalesce(jsonb_agg(x || case when m is null then '{}'::jsonb else jsonb_build_object('motivo', m, 'total', (
                 select app.deuda_hojas_saldo(p_org, h.obligacion_id) from app.deuda_hojas h
                 where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = (x ->> 'gestion')::int and h.anulado_at is null)) end
               order by (x ->> 'gestion')::int), '[]'::jsonb)
      from jsonb_array_elements(v_res -> 'nivelacion' -> 'pendientes') x
      cross join lateral app.deuda_hojas_motivo(p_org, p_vehiculo, (x ->> 'gestion')::int, (x ->> 'total')::numeric) m));
    v_res := jsonb_set(v_res, '{nivelacion,total_pendiente}', (
      select coalesce(to_jsonb(case when bool_or(x ->> 'total' is null) then null else sum((x ->> 'total')::numeric) end), 'null'::jsonb)
      from jsonb_array_elements(v_res -> 'nivelacion' -> 'pendientes') x));
  end if;
  if v_res ? 'anual' then
    v_res := jsonb_set(v_res, '{anual,debidas}', (
      select coalesce(jsonb_agg(x || case when m is null then '{}'::jsonb else jsonb_build_object('motivo', m) end order by (x ->> 'gestion')::int), '[]'::jsonb)
      from jsonb_array_elements(v_res -> 'anual' -> 'debidas') x
      cross join lateral app.deuda_hojas_motivo(p_org, p_vehiculo, (x ->> 'gestion')::int, (x ->> 'precio')::numeric) m));
  end if;
  return v_res;
end $$;

-- ---------------------------------------------------------------- reconocer: el cálculo
-- Reparto por fondo de una línea de ingreso: importes POR UNIDAD (null si la línea no reparte). Es el que usaba
-- app.generar_asiento, movido aquí para que reconocer una deuda reparta igual que cobrar.
create function app.reparto_precio(p_org uuid, p_sentido text, p_moneda text, p_concepto uuid, p_rl app.regla_linea,
  p_cantidad numeric, p_importe numeric, p_fecha date, p_fecha_precio date) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_rep jsonb; v_alt jsonb; v_precio_de date; v_codigo_fondo text;
  v_sf numeric;
  v_su numeric;
begin
  select jsonb_agg(jsonb_build_object('fondo', c.codigo, 'importe', f.importe)) into v_rep
  from app.regla_linea_fondo f join app.centro_costo c on c.org_id = f.org_id and c.id = f.centro_costo_id
  where f.org_id = p_org and f.regla_linea_id = p_rl.id;
  if v_rep is null then
    return null;
  end if;
  -- Regla, cuentas y fondos son los del día de la operación; del precio cobrado solo vienen los importes por fondo.
  -- Un precio con sucesor puede llevar su reparto y ese manda. Si no, vale LA regla que regía en la fecha del precio
  -- (nunca una anterior) cuando reparte, suma lo cobrado y sus fondos siguen vigentes; si no, queda la del día.
  select t.reparto, t.vigente_desde into v_alt, v_precio_de from app.tarifa t
  where t.org_id = p_org and t.concepto_id = p_concepto and t.vigente_desde <= coalesce(p_fecha_precio, p_fecha)
  order by t.vigente_desde desc limit 1;
  if v_alt is not null then
    v_rep := v_alt;
    select x.fondo into v_codigo_fondo from jsonb_to_recordset(v_rep) x (fondo text)
    join app.centro_costo c on c.org_id = p_org and c.codigo = x.fondo
    where p_fecha not between c.vigente_desde and coalesce(c.vigente_hasta, 'infinity') order by x.fondo limit 1;
    if found then
      raise exception 'el fondo % no está vigente el %: corrige el reparto del precio del % (Conceptos y tarifas, con el mismo importe y la misma fecha)',
        v_codigo_fondo, to_char(p_fecha, 'DD/MM/YYYY'), to_char(v_precio_de, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
  elsif p_fecha_precio is not null then
    select jsonb_agg(jsonb_build_object('fondo', c.codigo, 'importe', f.importe)) into v_alt
    from app.regla_linea_fondo f join app.centro_costo c on c.org_id = f.org_id and c.id = f.centro_costo_id
    where f.org_id = p_org and f.regla_linea_id = (
      select l.id from app.regla_linea l where l.org_id = p_org and l.regla_id = (
          select r.id from app.regla_contable r
          where r.org_id = p_org and r.concepto_id = p_concepto and r.sentido = p_sentido and r.reemplazada_en is null
            and (r.moneda is null or r.moneda = p_moneda) and r.vigente_desde <= p_fecha_precio
          order by (r.moneda is not null) desc, r.vigente_desde desc limit 1)
        and exists (select 1 from app.regla_linea_fondo z where z.org_id = p_org and z.regla_linea_id = l.id)
      order by (l.n = p_rl.n) desc, (l.lado = p_rl.lado) desc, l.n limit 1)
    having sum(f.importe) * p_cantidad = p_importe
      and bool_and(p_fecha between c.vigente_desde and coalesce(c.vigente_hasta, 'infinity'));
    v_rep := coalesce(v_alt, v_rep);
  end if;
  select coalesce(sum(x.importe * p_cantidad), 0), coalesce(sum(x.importe), 0) into v_sf, v_su
  from jsonb_to_recordset(v_rep) x (fondo text, importe numeric);
  if p_moneda <> 'BOB' then
    raise exception 'el reparto por fondo solo vale para operaciones en Bs y esta es en %', p_moneda using errcode = 'P0001';
  end if;
  if p_cantidad <> trunc(p_cantidad) then
    raise exception 'el reparto por fondo exige cantidad entera y la línea tiene %', trim_scale(p_cantidad) using errcode = 'P0001';
  end if;
  if v_sf <> p_importe then
    -- Con sucesor se arregla el precio; el vigente, como siempre, en la regla.
    raise exception 'el reparto por fondo suma Bs % por unidad y el precio cobrado es Bs %: %',
      to_char(v_su, 'FM999999999999990.00'), to_char(round(p_importe / p_cantidad, 2), 'FM999999999999990.00'),
      case when exists (select 1 from app.tarifa t where t.org_id = p_org and t.concepto_id = p_concepto
             and t.vigente_desde > v_precio_de and t.vigente_desde <= app.hoy(p_org))
        then format('carga el reparto del precio del %s (Conceptos y tarifas, con el mismo importe y la misma fecha)', to_char(v_precio_de, 'DD/MM/YYYY'))
        else 'crea una versión de la regla con el reparto nuevo' end
      using errcode = 'P0001';
  end if;
  return v_rep;
end $$;

-- Lo que falta de una gestión y su precio. estado 'al_dia': no hay nada; motivo: por qué no se puede reconocer.
create function app.deuda_hojas_calculo(p_org uuid, p_vehiculo uuid, p_gestion int, p_hoy date) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_cobra text;
  v_uso text;
  v_f record;
  v_con app.concepto;
  v_precio numeric;
  v_cant int;
  v_pers uuid;
  v_pal text;
  v_motivo text;
  v_cuenta text;
begin
  select app.cobra_modalidad(v.modalidad) into v_cobra from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo;
  if v_cobra is null then
    return jsonb_build_object('motivo', 'esta modalidad no tiene cobro');
  end if;
  v_uso := case v_cobra when 'hoja' then 'nivelacion' else v_cobra end;
  select * into v_f from app.faltante_hojas_a(p_org, p_vehiculo, p_gestion);
  if v_f.estado = 'al_dia' then
    return jsonb_build_object('estado', 'al_dia', 'uso', v_uso);
  end if;
  v_pal := case when v_cobra = 'hoja' then 'hojas' else 'semanas' end;
  v_cant := case when v_f.estado = 'sin_datos' then null when v_uso = 'frecuencia_anual' then 1 else v_f.faltante end;
  select * into v_con from app.concepto k where k.org_id = p_org and k.uso = v_uso;
  select t.precio into v_precio from app.tarifa t
  where t.org_id = p_org and t.concepto_id = v_con.id and t.vigente_desde <= app.fecha_precio(p_org, v_uso, null, p_gestion, p_hoy)
  order by t.vigente_desde desc limit 1;
  select ti.persona_id into v_pers from app.titularidad ti where ti.org_id = p_org and ti.vehiculo_id = p_vehiculo
  order by (ti.vigente_hasta is null) desc, ti.vigente_desde desc limit 1;
  v_cuenta := app.cuenta_deuda_hojas(v_uso);
  v_motivo := case
    when v_f.estado = 'sin_datos' then format('falta cargar cuántas %s %s en %s: lo carga la contadora', v_pal,
      case when v_cobra = 'hoja' then 'compró' else 'pagó' end, p_gestion)
    when v_f.estado = 'revisar' then 'la gestión se pagó en parte con otra modalidad: hay que revisarla antes'
    when v_con.id is null then 'falta configurar el concepto de ' || case v_uso when 'nivelacion' then 'nivelación' when 'frecuencia_anual' then 'la frecuencia anual' else 'la frecuencia semanal' end
    when not v_con.activo then 'el concepto ' || v_con.codigo || ' está inactivo'
    when v_precio is null then 'falta el precio que regía en la gestión ' || p_gestion || ' del concepto ' || v_con.codigo
    when v_pers is null then 'el vehículo no tiene titular'
    when not exists (select 1 from app.cuenta_deuda x where x.org_id = p_org and x.cuenta_codigo = v_cuenta and x.tipo = 'cobrar')
      then 'la cuenta ' || v_cuenta || ' no está marcada como cuenta por cobrar' end;
  return jsonb_build_object('estado', v_f.estado, 'motivo', v_motivo, 'uso', v_uso, 'cantidad', v_cant, 'precio', v_precio,
    'importe', v_precio * v_cant, 'concepto_id', v_con.id, 'persona_id', v_pers, 'cuenta', v_cuenta);
end $$;

-- El Haber: las cuentas y el reparto por fondo que hoy usaría el cobro de la nivelación, con las reglas de app.generar_asiento.
create function app.deuda_hojas_haber(p_org uuid, p_concepto uuid, p_cantidad numeric, p_importe numeric, p_persona uuid,
  p_hoy date, p_fecha date, p_fecha_precio date) returns jsonb
language plpgsql stable set search_path = ''
as $$
declare
  v_k app.concepto;
  v_regla uuid;
  v_rl app.regla_linea;
  v_rep jsonb;
  v_base jsonb;
  v_res jsonb := '[]'::jsonb;
begin
  select * into v_k from app.concepto k where k.org_id = p_org and k.id = p_concepto;
  select r.id into v_regla from app.regla_contable r
  where r.org_id = p_org and r.concepto_id = p_concepto and r.sentido = 'entrada' and r.reemplazada_en is null
    and (r.moneda is null or r.moneda = 'BOB') and r.vigente_desde <= p_hoy
  order by (r.moneda is not null) desc, r.vigente_desde desc limit 1;
  if v_regla is null then
    raise exception 'no hay regla contable para el concepto % (entrada, BOB) al %', v_k.codigo, p_hoy using errcode = 'P0001';
  end if;
  if exists (select 1 from app.regla_linea l where l.org_id = p_org and l.regla_id = v_regla
             and not coalesce(l.importe in ('total', 'neto') and (l.lado = 'debe' and l.caja_ref = 'origen' or l.lado = 'haber' and l.cuenta_codigo is not null), false)) then
    raise exception 'la regla del concepto % no es la de un ingreso (caja al Debe y cuentas al Haber): la deuda no se puede reconocer', v_k.codigo using errcode = 'P0001';
  end if;
  for v_rl in select * from app.regla_linea l where l.org_id = p_org and l.regla_id = v_regla and l.lado = 'haber' order by l.n loop
    v_rep := null;
    if v_rl.importe = 'total' and v_rl.con_fondo then
      v_rep := app.reparto_precio(p_org, 'entrada', 'BOB', p_concepto, v_rl, p_cantidad, p_importe, p_fecha, p_fecha_precio);
    end if;
    v_base := jsonb_build_object('cuenta', v_rl.cuenta_codigo, 'persona_id', case when v_rl.con_persona then p_persona end);
    if v_rep is null then
      v_res := v_res || jsonb_build_array(v_base || jsonb_build_object('haber', p_importe,
        'centro_costo', case when v_rl.con_fondo then (select f.codigo from app.centro_costo f where f.org_id = p_org and f.id = v_k.centro_costo_id) end));
    else
      v_res := v_res || (select jsonb_agg(v_base || jsonb_build_object('haber', x.importe * p_cantidad, 'centro_costo', x.fondo) order by x.fondo)
                         from jsonb_to_recordset(v_rep) x (fondo text, importe numeric) where x.importe <> 0);
    end if;
  end loop;
  if (select coalesce(sum((x ->> 'haber')::numeric), 0) from jsonb_array_elements(v_res) x) <> p_importe then
    raise exception 'la regla del concepto % no abona el total: la deuda no se puede reconocer', v_k.codigo using errcode = 'P0001';
  end if;
  return v_res;
end $$;

-- ---------------------------------------------------------------- el asiento del cobro y los guardianes
-- El cobro en ventanilla de una deuda reconocida: Debe caja / Haber la cuenta por cobrar. El ingreso ya se reconoció.
create function app.asiento_deuda_hojas(p_o app.operacion, p_m app.obligacion_movimiento) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := p_o.org_id;
  v_plan uuid := app.plan_vigente(p_o.org_id, p_o.fecha);
  v_d app.obligacion;
  v_caja_codigo text;
  v_caja uuid;
  v_cxc uuid;
  v_glosa text;
begin
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = p_m.obligacion_id;
  select k.cuenta_codigo into v_caja_codigo from app.caja k where k.org_id = v_org and k.id = p_o.caja_id for share;
  select c.id into v_caja from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_caja_codigo and c.moneda = p_o.moneda;
  select c.id into v_cxc from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_d.cuenta_codigo;
  if v_caja is null or v_cxc is null then
    raise exception 'la cuenta % o la % no existe en el plan vigente al % (o no es en %)', v_caja_codigo, v_d.cuenta_codigo, p_o.fecha, p_o.moneda
      using errcode = 'P0001';
  end if;
  select format('%s-%s %s', p_o.serie, p_o.numero, left(string_agg(k.nombre, ', ' order by l.n), 150)) || ' · cobro de ' || v_d.codigo into v_glosa
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = v_org and l.operacion_id = p_o.id;
  return app.insertar_asiento(p_o.fecha, 'ingreso', v_glosa, null, jsonb_build_array(
    jsonb_build_object('n', 1, 'cuenta_id', v_caja, 'debe', p_m.importe, 'haber', 0),
    jsonb_build_object('n', 2, 'cuenta_id', v_cxc, 'debe', 0, 'haber', p_m.importe, 'persona_id', v_d.persona_id,
      'obligacion_id', v_d.id, 'glosa', v_d.codigo)), p_o.id);
end $$;

-- Revertir el asiento de la deuda libera la gestión. Un cobro pendiente de asiento no baja el saldo contable: se mira aquí.
create function app.deuda_hojas_revertir() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_d app.obligacion;
begin
  select d.* into v_d from app.obligacion_movimiento m
  join app.deuda_hojas h on h.org_id = m.org_id and h.obligacion_id = m.obligacion_id and h.anulado_at is null
  join app.obligacion d on d.org_id = m.org_id and d.id = m.obligacion_id
  where m.org_id = new.org_id and m.asiento_id = new.revierte_a and m.clase = 'origen';
  if found then
    if app.deuda_hojas_saldo(new.org_id, v_d.id) <> v_d.importe then
      raise exception 'la deuda % tiene pagos o movimientos vigentes: anúlalos antes que su origen', v_d.codigo using errcode = 'P0001';
    end if;
    update app.deuda_hojas set anulado_por = auth.uid(), anulado_at = now(), anulado_motivo = new.glosa
    where org_id = new.org_id and obligacion_id = v_d.id and anulado_at is null;
  end if;
  return null;
end $$;
create trigger deuda_hojas_revertir after insert on app.asiento for each row when (new.revierte_a is not null)
  execute function app.deuda_hojas_revertir();
alter table app.asiento enable always trigger deuda_hojas_revertir;

-- Las hojas previas de una gestión con deuda fijan su importe: no se corrigen por debajo.
create function app.deuda_hojas_previas() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_cod text;
begin
  select d.codigo into v_cod from app.deuda_hojas h join app.obligacion d on d.org_id = h.org_id and d.id = h.obligacion_id
  where h.org_id = new.org_id and h.vehiculo_id = new.vehiculo_id and h.gestion = new.gestion and h.anulado_at is null;
  if found then
    raise exception 'la gestión % ya tiene la deuda reconocida %: anula primero su asiento', new.gestion, v_cod using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger deuda_hojas_previas before insert or update on app.hoja_previa for each row execute function app.deuda_hojas_previas();

revoke execute on function app.cuenta_deuda_hojas(text), app.hojas_autorizado(uuid, uuid), app.deuda_hojas_saldo(uuid, uuid),
  app.autorizacion_cerrar(), app.hojas_revisar_anteriores(uuid, uuid, int), app.hojas_compra_autorizada(uuid, uuid, int),
  app.deuda_hojas_corrige(uuid, uuid, int),
  app.deuda_hojas_pagada(uuid, uuid, int, date), app.deuda_hojas_motivo(uuid, uuid, int, numeric), app.deuda_hojas_cobrar(uuid, uuid, int, numeric, int),
  app.cobro_vehiculo_deudas(uuid, uuid, jsonb), app.reparto_precio(uuid, text, text, uuid, app.regla_linea, numeric, numeric, date, date),
  app.deuda_hojas_calculo(uuid, uuid, int, date), app.deuda_hojas_haber(uuid, uuid, numeric, numeric, uuid, date, date, date),
  app.asiento_deuda_hojas(app.operacion, app.obligacion_movimiento), app.deuda_hojas_revertir(), app.deuda_hojas_previas()
  from public, anon, authenticated;

-- ---------------------------------------------------------------- RPC
-- La lista que ve la contadora antes de registrar. p_gestion null: la última terminada.
create function public.deudas_hojas_propuestas(p_gestion int default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_g int := p_gestion;
  v_gs int[];
  v_fin date;
  v_hasta date;
  v_v record;
  v_h record;
  v_c jsonb;
  v_motivo text;
  v_corrige date;
  v_filas jsonb[] := '{}'::jsonb[];
  v_total numeric := 0;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  v_hoy := app.hoy(v_org);
  select coalesce(array_agg(x.g order by x.g desc), '{}') into v_gs from (
    select g.anio as g from app.gestion g where g.org_id = v_org
    union select hp.gestion from app.hoja_previa hp where hp.org_id = v_org) x
  where app.inicio_gestion(v_org, x.g + 1) <= v_hoy;
  v_g := coalesce(v_g, v_gs[1]);
  if v_g is null then
    return jsonb_build_object('gestion', null, 'gestiones', '[]'::jsonb, 'filas', '[]'::jsonb, 'total', 0);
  end if;
  if app.inicio_gestion(v_org, v_g + 1) > v_hoy then
    raise exception 'la gestión % todavía no termina: solo se reconocen gestiones terminadas', v_g using errcode = 'P0001';
  end if;
  v_fin := app.inicio_gestion(v_org, v_g + 1) - 1;
  v_hasta := least(make_date(extract(year from v_fin)::int, 12, 31), v_hoy);

  for v_v in
    select ve.id, ve.codigo, ve.modalidad, ve.baja_fecha, d.placa, d.titular
    from app.vehiculo ve cross join lateral app.vehiculo_datos(v_org, ve.id) d
    where ve.org_id = v_org and app.cobra_modalidad(ve.modalidad) is not null
      and (ve.baja_fecha is null or ve.baja_fecha > app.inicio_gestion(v_org, v_g))
    order by d.placa, ve.codigo
  loop
    select x.codigo, x.importe, x.cuenta_codigo, app.deuda_hojas_saldo(v_org, x.id) as saldo, h.cantidad into v_h
    from app.deuda_hojas h join app.obligacion x on x.org_id = h.org_id and x.id = h.obligacion_id
    where h.org_id = v_org and h.vehiculo_id = v_v.id and h.gestion = v_g and h.anulado_at is null;
    if found then
      -- 'corrige' también en la ya registrada: la pantalla la deja en el grupo de correcciones.
      v_c := jsonb_build_object('estado', 'reconocida', 'cantidad', v_h.cantidad, 'importe', v_h.importe,
        'deuda', jsonb_build_object('codigo', v_h.codigo, 'saldo', v_h.saldo), 'corrige', app.deuda_hojas_corrige(v_org, v_v.id, v_g));
    else
      v_c := app.deuda_hojas_calculo(v_org, v_v.id, v_g, v_hoy);
      continue when v_c ->> 'estado' = 'al_dia';
      v_motivo := v_c ->> 'motivo';
      v_corrige := app.deuda_hojas_corrige(v_org, v_v.id, v_g);
      if v_motivo is null and v_corrige is not null and not exists (select 1 from app.periodo p where p.org_id = v_org
           and p.estado = 'abierto' and p.fecha_fin >= v_corrige and p.fecha_inicio <= v_hoy) then
        v_motivo := format('no hay un periodo contable abierto desde el %s para fechar la corrección', to_char(v_corrige, 'DD/MM/YYYY'));
      end if;
      if v_motivo is null then
        begin
          perform app.deuda_hojas_haber(v_org, (v_c ->> 'concepto_id')::uuid, (v_c ->> 'cantidad')::numeric, (v_c ->> 'importe')::numeric,
            (v_c ->> 'persona_id')::uuid, v_hoy, case when v_corrige is null then v_hasta else v_hoy end, v_fin);
        exception when sqlstate 'P0001' then
          v_motivo := sqlerrm;
        end;
      end if;
      v_c := jsonb_build_object('estado', case when v_motivo is null then 'proponer' else 'no_se_puede' end, 'motivo', v_motivo,
        'cantidad', v_c -> 'cantidad', 'precio', v_c -> 'precio', 'importe', v_c -> 'importe')
        || case when v_corrige is null then '{}'::jsonb else jsonb_build_object('corrige', v_corrige, 'desde', v_corrige, 'hasta', v_hoy) end;
      if v_motivo is null then
        v_total := v_total + (v_c ->> 'importe')::numeric;
      end if;
    end if;
    -- Multas, cuota y Pro-Canastón no entran en la deuda: se muestran para decidir.
    v_filas := v_filas || (app.canaston_fila(v_org, v_v.id, v_g, app.cobra_modalidad(v_v.modalidad)) - 'entrega' - 'titular_id' || v_c
      || jsonb_build_object('vehiculo_id', v_v.id, 'codigo', v_v.codigo, 'placa', v_v.placa, 'titular', v_v.titular,
           'modalidad', v_v.modalidad, 'baja', v_v.baja_fecha));
  end loop;

  return jsonb_build_object('gestion', v_g, 'gestiones', to_jsonb(v_gs), 'fin', v_fin, 'fecha_sugerida', v_hasta,
    'motivo', case when not exists (select 1 from app.periodo p where p.org_id = v_org and p.estado = 'abierto'
                                    and p.fecha_fin >= v_fin and p.fecha_inicio <= v_hasta)
                   then format('no hay un periodo contable abierto entre el %s y el %s para fechar el asiento', to_char(v_fin, 'DD/MM/YYYY'), to_char(v_hasta, 'DD/MM/YYYY')) end,
    'filas', to_jsonb(v_filas), 'total', v_total);
end $$;

-- Una deuda por llamada: la pantalla registra la lista con una clave estable por vehículo.
create function public.reconocer_deuda_hojas(p_clave text, p_vehiculo uuid, p_gestion int, p_fecha date, p_importe_esperado numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_huella text;
  v_res jsonb;
  v_hoy date;
  v_fin date;
  v_corrige date;
  v_veh app.vehiculo;
  v_uso text;
  v_c jsonb;
  v_importe numeric;
  v_cant int;
  v_pers uuid;
  v_placa text;
  v_haber jsonb;
  v_cuenta text;
  v_serie text;
  v_id uuid;
  v_cod text;
  v_desc text;
  v_asi uuid;
  v_mov uuid;
begin
  perform app.exigir_rol('CON');
  if p_vehiculo is null or p_gestion is null or p_gestion not between 2000 and 2200 or p_fecha is null or not isfinite(p_fecha) then
    raise exception 'indica el vehículo, la gestión (de 2000 a 2200) y la fecha del asiento' using errcode = 'P0001';
  end if;
  if p_importe_esperado is null or p_importe_esperado <= 0 or p_importe_esperado <> round(p_importe_esperado, 2) then
    raise exception 'indica el importe que viste en pantalla (mayor que cero, hasta 2 decimales)' using errcode = 'P0001';
  end if;

  v_huella := md5(format('reconocer_deuda_hojas:%s:%s:%s:%s', p_vehiculo, p_gestion, p_fecha, trim_scale(p_importe_esperado)));
  v_res := app.obl_clave(v_org, 'hojas', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;

  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  if app.inicio_gestion(v_org, p_gestion + 1) > v_hoy then
    raise exception 'la gestión % todavía no termina: solo se reconocen gestiones terminadas', p_gestion using errcode = 'P0001';
  end if;
  v_fin := app.inicio_gestion(v_org, p_gestion + 1) - 1;
  if p_fecha > v_hoy then
    raise exception 'la fecha % es futura', p_fecha using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, p_fecha);

  -- El concepto antes que el vehículo, como el cobro (la modalidad se confirma con el vehículo bloqueado).
  select case app.cobra_modalidad(v.modalidad) when 'hoja' then 'nivelacion' else app.cobra_modalidad(v.modalidad) end into v_uso
  from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  perform 1 from app.concepto k where k.org_id = v_org and k.uso = v_uso for share;
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for no key update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  select d.placa into v_placa from app.vehiculo_datos(v_org, p_vehiculo) d;
  v_placa := coalesce(v_placa, v_veh.codigo);
  v_corrige := app.deuda_hojas_corrige(v_org, p_vehiculo, p_gestion);
  if v_corrige is null and (p_fecha < v_fin or p_fecha > make_date(extract(year from v_fin)::int, 12, 31)) then
    raise exception 'la fecha del asiento va del % al 31/12/%: dentro de la gestión contable en que termina la gestión %',
      to_char(v_fin, 'DD/MM/YYYY'), extract(year from v_fin)::int, p_gestion using errcode = 'P0001';
  elsif p_fecha < v_corrige then
    raise exception 'la deuda de la gestión % del vehículo % se anuló el %: la nueva se fecha desde ese día hasta hoy',
      p_gestion, v_placa, to_char(v_corrige, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if v_veh.baja_fecha <= app.inicio_gestion(v_org, p_gestion) then
    raise exception 'el vehículo % ya estaba dado de baja en la gestión %', v_placa, p_gestion using errcode = 'P0001';
  end if;
  select d.codigo into v_cod from app.deuda_hojas h join app.obligacion d on d.org_id = h.org_id and d.id = h.obligacion_id
  where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is null;
  if found then
    raise exception 'el vehículo % ya tiene la deuda % de la gestión %', v_placa, v_cod, p_gestion using errcode = 'P0001';
  end if;
  v_c := app.deuda_hojas_calculo(v_org, p_vehiculo, p_gestion, v_hoy);
  if v_c ->> 'estado' = 'al_dia' then
    raise exception 'el vehículo % no debe nada de la gestión %', v_placa, p_gestion using errcode = 'P0001';
  end if;
  if v_c ->> 'motivo' is not null then
    raise exception 'vehículo %: %', v_placa, v_c ->> 'motivo' using errcode = 'P0001';
  end if;
  if v_c ->> 'uso' is distinct from v_uso then
    raise exception 'la modalidad del vehículo % acaba de cambiar: vuelve a cargar la lista', v_placa using errcode = 'P0001';
  end if;
  v_importe := (v_c ->> 'importe')::numeric;
  if v_importe <> p_importe_esperado then
    raise exception 'el importe cambió: ahora es Bs % y esperabas Bs %', v_importe, p_importe_esperado using errcode = 'P0001';
  end if;
  v_cant := (v_c ->> 'cantidad')::int;
  v_pers := (v_c ->> 'persona_id')::uuid;
  v_cuenta := v_c ->> 'cuenta';
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_pers for share;
  v_haber := app.deuda_hojas_haber(v_org, (v_c ->> 'concepto_id')::uuid, v_cant, v_importe, v_pers, v_hoy, p_fecha, v_fin);

  v_desc := case v_uso when 'nivelacion' then format('Nivelación de %s hojas de ruta', v_cant)
                       when 'frecuencia_anual' then 'Frecuencia anual'
                       else format('Frecuencia semanal de %s semanas', v_cant) end || format(' de la gestión %s · vehículo %s', p_gestion, v_placa);
  v_serie := app.obl_serie(v_org, 'cobrar');
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, vehiculo_id, cuenta_codigo, moneda, importe, fecha, descripcion)
  values (v_org, 'cobrar', v_serie, app.siguiente_numero(v_serie), v_pers, p_vehiculo, v_cuenta, 'BOB', v_importe, p_fecha, v_desc)
  returning id, codigo into v_id, v_cod;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, importe) values (v_org, v_id, 1, v_importe);
  v_asi := app.crear_asiento(p_fecha, 'ajuste', v_cod || ' ' || v_desc,
    jsonb_build_array(jsonb_build_object('cuenta', v_cuenta, 'persona_id', v_pers, 'obligacion_id', v_id, 'glosa', v_cod, 'debe', v_importe))
    || (select jsonb_agg(x || jsonb_build_object('glosa', v_cod)) from jsonb_array_elements(v_haber) x));
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  values (v_org, v_id, 'origen', v_asi, v_importe, 'hojas:' || p_clave, v_huella) returning id into v_mov;
  insert into app.deuda_hojas (org_id, vehiculo_id, gestion, obligacion_id, uso, cantidad)
  values (v_org, p_vehiculo, p_gestion, v_id, v_uso, v_cant);
  return app.obl_respuesta(v_org, v_mov);
end $$;

create function public.autorizar_compra_hojas(p_vehiculo uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_veh app.vehiculo;
  v_motivo text;
  v_pers uuid;
  v_g int;
begin
  perform app.exigir_rol('CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if coalesce(length(v_motivo), 0) < 5 then
    raise exception 'el motivo debe explicar la autorización (mínimo 5 caracteres)' using errcode = 'P0001';
  end if;
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for no key update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if v_veh.baja_fecha is not null or app.cobra_modalidad(v_veh.modalidad) is null then
    raise exception 'este vehículo no compra hojas ni paga frecuencias: está de baja o su modalidad no tiene cobro' using errcode = 'P0001';
  end if;
  select t.persona_id into v_pers from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null;
  if not found then
    raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001';
  end if;
  if app.hojas_autorizado(v_org, p_vehiculo) then
    raise exception 'el vehículo ya tiene una autorización vigente' using errcode = 'P0001';
  end if;
  -- Después de comprar, las previas de gestiones anteriores ya no se pueden cargar: van antes.
  select d.gestion into v_g from app.hojas_debidas(v_org, p_vehiculo,
    (select max(s.gestion) from app.semanas_cobrables(v_org, app.hoy(v_org)) s)) d
  where d.estado = 'sin_datos' order by d.gestion limit 1;
  if found then
    raise exception 'antes de autorizar, carga cuántas % el vehículo en %: después de comprar ya no se pueden cargar',
      case app.cobra_modalidad(v_veh.modalidad) when 'hoja' then 'hojas compró' else 'semanas pagó' end, v_g using errcode = 'P0001';
  end if;
  insert into app.autorizacion_hojas (org_id, vehiculo_id, persona_id, motivo) values (v_org, p_vehiculo, v_pers, v_motivo);
end $$;

create function public.retirar_autorizacion_hojas(p_vehiculo uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
begin
  perform app.exigir_rol('CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if coalesce(length(v_motivo), 0) < 5 then
    raise exception 'el motivo debe explicar el retiro (mínimo 5 caracteres)' using errcode = 'P0001';
  end if;
  perform 1 from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for no key update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if not app.hojas_autorizado(v_org, p_vehiculo) then
    raise exception 'el vehículo no tiene una autorización vigente' using errcode = 'P0001';
  end if;
  update app.autorizacion_hojas set anulado_por = auth.uid(), anulado_at = now(), anulado_motivo = v_motivo
  where org_id = v_org and vehiculo_id = p_vehiculo and anulado_at is null;
end $$;

revoke execute on function public.deudas_hojas_propuestas(int), public.reconocer_deuda_hojas(text, uuid, int, date, numeric),
  public.autorizar_compra_hojas(uuid, text), public.retirar_autorizacion_hojas(uuid, text) from public, anon;

-- ---------------------------------------------------------------- funciones existentes
-- Exactamente una coincidencia cada vez: si la función cambió, la migración falla en vez de no hacer nada.
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de la deuda de hojas («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- app.generar_asiento: el reparto por fondo pasa a app.reparto_precio (todo el tramo entre las dos marcas) y la deuda reconocida tiene su asiento.
do $m$
declare
  v_def text := pg_get_functiondef('app.generar_asiento(app.operacion)'::regprocedure);
  v_desde constant text := '        select jsonb_agg(jsonb_build_object(''fondo'', c.codigo, ''importe'', f.importe)), sum(f.importe) into v_rep, v_su';
  v_hasta constant text := '          for v_f in select c.id as centro_costo_id';
  v_i int := position(v_desde in v_def);
  v_j int := position(v_hasta in v_def);
begin
  if v_i = 0 or v_j <= v_i or position(v_desde in substr(v_def, v_i + 1)) > 0 or position(v_hasta in substr(v_def, v_j + 1)) > 0
     or md5(substr(v_def, v_i, v_j - v_i)) <> '75c87d79dafb6c957579d23ffdf600a6' then
    raise exception 'app.generar_asiento cambió: revisar la migración de la deuda de hojas (reparto por fondo)';
  end if;
  execute substr(v_def, 1, v_i - 1)
    || E'        v_rep := app.reparto_precio(v_org, p_o.sentido, p_o.moneda, v_ol.concepto_id, v_rl, v_ol.cantidad, v_ol.importe, p_o.fecha, v_ol.fecha_precio);\n        if v_rep is not null then\n'
    || substr(v_def, v_j);
end $m$;
select pg_temp.parchar('app.generar_asiento(app.operacion)',
  $a$v_rep jsonb; v_alt jsonb; v_precio_de date; v_codigo_fondo text; -- importes por fondo y por unidad del precio cobrado
  v_sf numeric;
  v_su numeric;$a$,
  $d$v_rep jsonb; -- importes por fondo y por unidad del precio cobrado$d$);
select pg_temp.parchar('app.generar_asiento(app.operacion)',
  $a$  select * into v_om from app.obligacion_movimiento m where m.org_id = v_org and m.operacion_id = p_o.id;
  if found then$a$,
  $d$  select * into v_om from app.obligacion_movimiento m where m.org_id = v_org and m.operacion_id = p_o.id;
  if found then
    -- Cobro en ventanilla de una deuda reconocida (su recibo es de nivelación, no del concepto de deudas).
    if exists (select 1 from app.deuda_hojas h where h.org_id = v_org and h.obligacion_id = v_om.obligacion_id)
       and exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.operacion_id = p_o.id) then
      return app.asiento_deuda_hojas(p_o, v_om);
    end if;$d$);

select pg_temp.parchar('app.obligacion_movimiento_validar()',
  $a$  if new.operacion_id is not null then$a$,
  $d$  -- Deuda de hojas: ningún pago pasa del saldo, contando los recibos todavía sin asiento.
  if new.clase = 'aplicacion' and exists (select 1 from app.deuda_hojas h where h.org_id = new.org_id and h.obligacion_id = new.obligacion_id) then
    if exists (select 1 from app.deuda_hojas h where h.org_id = new.org_id and h.obligacion_id = new.obligacion_id and h.anulado_at is not null) then
      raise exception 'la deuda % está anulada', v_d.codigo using errcode = 'P0001';
    end if;
    if new.importe > app.deuda_hojas_saldo(new.org_id, new.obligacion_id) then
      raise exception 'la deuda % ya está pagada en parte o del todo: queda Bs %', v_d.codigo, app.deuda_hojas_saldo(new.org_id, new.obligacion_id)
        using errcode = 'P0001';
    end if;
  end if;

  if new.operacion_id is not null then$d$);
select pg_temp.parchar('app.obligacion_movimiento_validar()',
  $a$    if v_n <> 1 or v_uso is distinct from (case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end) then$a$,
  $d$    -- La deuda de hojas también se cobra en ventanilla, con el recibo de nivelación de su vehículo y gestión.
    if v_n <> 1 or v_uso is distinct from (case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end)
       and not exists (select 1 from app.deuda_hojas h join app.kardex_cobro c on c.org_id = h.org_id and c.vehiculo_id = h.vehiculo_id and c.gestion = h.gestion
                       where h.org_id = new.org_id and h.obligacion_id = new.obligacion_id and h.anulado_at is null and c.operacion_id = new.operacion_id) then$d$);

select pg_temp.parchar('app.faltante_hojas_a(uuid, uuid, int, int, date, date)',
  $a$  v_otra int;$a$,
  $d$  v_otra int;
  v_duso text;      -- la deuda reconocida ya saldada de la gestión, si la hay
  v_dcant int;
  v_dfecha date;
  v_dsin boolean;$d$);
select pg_temp.parchar('app.faltante_hojas_a(uuid, uuid, int, int, date, date)',
  $a$  select app.cobra_modalidad(v.modalidad) into v_mia from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo;$a$,
  $d$  -- La deuda reconocida ya saldada cuenta como nivelación (la saldada en ventanilla ya está en el kardex). Condonada, en lo que mira
  -- una fecha límite (el Canastón) cuenta siempre como tarde.
  if exists (select 1 from app.deuda_hojas h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is null) then
    select y.uso, y.cantidad, y.fecha, y.sin_pago into v_duso, v_dcant, v_dfecha, v_dsin
    from app.deuda_hojas_pagada(p_org, p_vehiculo, p_gestion, p_corte) y;
    if v_duso is not null then
      if p_limite is not null and (v_dsin or v_dfecha > p_limite) then
        v_tarde := v_tarde + case when v_duso = 'frecuencia_anual' then 52 else v_dcant end;
      elsif v_duso = 'frecuencia_anual' then
        v_anual := v_anual + 1;
      else
        v_niv := v_niv + v_dcant;
      end if;
    end if;
  end if;
  select app.cobra_modalidad(v.modalidad) into v_mia from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo;$d$);
select pg_temp.parchar('app.faltante_hojas_a(uuid, uuid, int, int, date, date)',
  $a$where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.anulada_por is null) x;$a$,
  $d$where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.anulada_por is null
        union all
        select case v_duso when 'nivelacion' then 'hoja' else v_duso end where v_duso is not null) x;$d$);

-- Canastón: lo pagado en Cuentas con otra modalidad también manda a revisar.
select pg_temp.parchar('app.otra_modalidad(uuid, uuid, int, text)',
  $a$case c.tipo when 'nivelacion' then 'hoja' else c.tipo end <> p_cobra)$a$,
  $d$case c.tipo when 'nivelacion' then 'hoja' else c.tipo end <> p_cobra)
      -- Desde deuda_hojas: sin deuda reconocida no se suman los pagos (se llama varias veces por vehículo).
      or exists (select 1 from app.deuda_hojas h cross join lateral app.deuda_hojas_pagada(h.org_id, h.vehiculo_id, h.gestion) y
                 where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulado_at is null
                   and case y.uso when 'nivelacion' then 'hoja' else y.uso end <> p_cobra)$d$);

select pg_temp.parchar('public.semanas_sin_comprar(int, uuid, text)',
  $a$c.semana is null and c.anulada_por is null) as niveladas$a$,
  $d$c.semana is null and c.anulada_por is null)
             + (select coalesce(sum(case when y.uso = 'frecuencia_anual' then 52 else y.cantidad end), 0)::int
                from app.deuda_hojas_pagada(v_org, p.id, v_g) y) as niveladas$d$);

-- app.cobrar: la deuda reconocida se abona con el recibo de siempre; la autorización quita el bloqueo por gestiones anteriores.
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int)',
  $a$  v_anual_ref text;$a$,
  $d$  v_anual_ref text;
  v_deuda app.obligacion;$d$);
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int)',
  $a$      if not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = v_g) then$a$,
  $d$      if not app.hojas_autorizado(v_org, p_vehiculo) and app.hojas_revisar_anteriores(v_org, p_vehiculo, v_g) then$d$);
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int)',
  $a$    select d.gestion, d.estado into v_f from app.anual_debidas(v_org, p_vehiculo, v_hoy) d order by d.gestion limit 1;$a$,
  $d$    -- Autorizado: la gestión en curso se paga sin las anteriores; las anteriores siguen en orden entre ellas.
    select d.gestion, d.estado into v_f from app.anual_debidas(v_org, p_vehiculo, v_hoy) d
    where d.gestion >= p_gestion
       or not (app.hojas_autorizado(v_org, p_vehiculo) and p_gestion >= (select min(s.gestion) from app.semanas_cobrables(v_org, v_hoy) s))
    order by d.gestion limit 1;$d$);
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int)',
  $a$  v_total := v_precio * case when v_semanal$a$,
  $d$  -- Gestión con deuda reconocida: el recibo va a nombre de quien la debe.
  if v_gestional then
    v_deuda := app.deuda_hojas_cobrar(v_org, p_vehiculo, p_gestion, v_precio * v_cant, v_cant);
    v_titular := coalesce(v_deuda.persona_id, v_titular);
  end if;

  v_total := v_precio * case when v_semanal$d$);
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int)',
  $a$  foreach v_id in array v_ids loop
    perform app.contabilizar_operacion(v_id);$a$,
  $d$  -- El movimiento antes del asiento: con él, app.generar_asiento abona la cuenta por cobrar y no el ingreso.
  if v_deuda.id is not null then
    insert into app.obligacion_movimiento (org_id, obligacion_id, clase, operacion_id, importe, clave, huella)
    values (v_org, v_deuda.id, 'aplicacion', v_ids[1], v_total, 'cobro:' || p_clave::text, md5('cobro_deuda_hojas:' || p_clave::text));
  end if;
  foreach v_id in array v_ids loop
    perform app.contabilizar_operacion(v_id);$d$);

-- Si las compras posteriores se hicieron con autorización, anular no abre nada que no estuviera abierto (y retirada, bloquea).
select pg_temp.parchar('app.kardex_hoja_registrar()',
  $a$        if v_sig is not null then$a$,
  $d$        if v_sig is not null and not app.hojas_compra_autorizada(new.org_id, v_o.vehiculo_id, v_g) then$d$);

select pg_temp.parchar('public.cobro_vehiculo(uuid)',
  $a$      if not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = v_g)$a$,
  $d$      if app.hojas_revisar_anteriores(v_org, v_veh.id, v_g)$d$);
select pg_temp.parchar('public.cobro_vehiculo(uuid)',
  $a$    v_bloquea := v_ng is not null;$a$,
  $d$    v_bloquea := v_ng is not null and not app.hojas_autorizado(v_org, v_veh.id);$d$);
select pg_temp.parchar('public.cobro_vehiculo(uuid)',
  $a$  return v_res;$a$,
  $d$  return app.cobro_vehiculo_deudas(v_org, v_veh.id, v_res);$d$);

-- Orden de candados: las rutas de Cuentas toman el vehículo (compartido) antes que la deuda, como la ventanilla y la anulación de
-- recibos. Así quien nivela espera y relee lo que falta, y no hay interbloqueo.
select pg_temp.parchar('public.cobrar_pagar_obligacion(text, jsonb)',
  $a$  perform 1 from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;$a$,
  $d$  perform 1 from app.vehiculo v where v.org_id = v_org and v.id = v_d.vehiculo_id for share;
  perform 1 from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;$d$);
select pg_temp.parchar('public.rendir_condonar_obligacion(text, jsonb)',
  $a$  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;$a$,
  $d$  perform 1 from app.vehiculo v where v.org_id = v_org
    and v.id = (select d.vehiculo_id from app.obligacion d where d.org_id = v_org and d.id = v_idd) for share;
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;$d$);
select pg_temp.parchar('public.anular_asiento_obligacion(uuid, text)',
  $a$  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_m.obligacion_id for update;$a$,
  $d$  perform 1 from app.vehiculo v where v.org_id = v_org
    and v.id = (select d.vehiculo_id from app.obligacion d where d.org_id = v_org and d.id = v_m.obligacion_id) for share;
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_m.obligacion_id for update;$d$);

drop function pg_temp.parchar(regprocedure, text, text);
