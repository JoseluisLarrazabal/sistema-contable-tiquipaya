-- Ahorro por vehículo (CEO, 28-dic; docs/plan-correcciones-qa-28-dic.md, parte D).
-- El saldo es de (vehículo, persona, moneda). Lo que no tiene vehículo (apertura y lo anterior) es el saldo «Sin vehículo».
-- Si el vehículo cambió de titular, lo que ahorró el anterior queda a su nombre y se le devuelve a él: el total por persona
-- sigue siendo el del auxiliar de la cuenta del ahorro y los asientos no cambian.

-- Una devolución sin vehículo no dice de qué vehículo salió y dejaría los saldos por vehículo sin cuadrar. En producción no hay
-- ninguna (cero ahorros al 29-dic): si apareciera, se resuelve a mano antes de migrar.
do $previo$
begin
  if exists (select 1 from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
             where o.sentido = 'salida' and o.persona_id is not null and o.vehiculo_id is null and o.revierte_a is null and o.caja_destino_id is null
               and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)) then
    raise exception 'Hay devoluciones de ahorro sin vehículo: no se puede pasar al ahorro por vehículo. Anúlalas, migra y regístralas por su vehículo.';
  end if;
end $previo$;

-- Cambia una parte exacta de la definición vigente de una función; si no está exactamente una vez, la migración se detiene.
create function pg_temp.parche_ahorro(p_def text, p_viejo text, p_nuevo text) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_viejo, ''))) / length(p_viejo) <> 1 then
    raise exception 'no se encontró exactamente una vez: %', p_viejo;
  end if;
  return replace(p_def, p_viejo, p_nuevo);
end $$;

comment on function app.admite_ahorro_suelto() is
  'Ahorro SIN vehículo: cerrado. El ahorro se registra por vehículo; las pruebas lo abren para fabricar saldos «Sin vehículo».';

-- Ahorro habitual: por vehículo (y su titular: quien lo compra después no hereda el monto).
alter table app.ahorro_habitual add column vehiculo_id uuid;
alter table app.ahorro_habitual add constraint ahorro_habitual_vehiculo_fk foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id);
alter table app.ahorro_habitual drop constraint ahorro_habitual_org_id_persona_id_key;
alter table app.ahorro_habitual add constraint ahorro_habitual_vehiculo_persona unique (org_id, vehiculo_id, persona_id);
comment on table app.ahorro_habitual is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Ahorro habitual","registro":["persona_id","vehiculo_id"]}';

-- Lo que era por persona pasa a cada uno de sus vehículos que ahorran: es lo que Cobrar ya proponía en cada uno.
-- La fila sin ningún vehículo que ahorre queda como estaba y no se usa.
do $repartir$
declare
  r record;
begin
  for r in
    select h.id, h.org_id, h.persona_id, h.importe, array_agg(t.vehiculo_id order by t.vehiculo_id) as vehiculos
    from app.ahorro_habitual h
    join app.titularidad t on t.org_id = h.org_id and t.persona_id = h.persona_id and t.vigente_hasta is null
    join app.vehiculo v on v.org_id = t.org_id and v.id = t.vehiculo_id and v.modalidad = 'hoja_ruta' and v.baja_fecha is null
    where h.vehiculo_id is null and h.importe is not null
    group by h.id
  loop
    update app.ahorro_habitual set vehiculo_id = r.vehiculos[1] where id = r.id;
    insert into app.ahorro_habitual (org_id, persona_id, importe, vehiculo_id)
    select r.org_id, r.persona_id, r.importe, x from unnest(r.vehiculos[2:]) x;
  end loop;
end $repartir$;

create function app.placa_de(p_org uuid, p_vehiculo uuid) returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select p.placa from app.vehiculo_placa p where p.org_id = p_org and p.vehiculo_id = p_vehiculo
                   order by p.vigente_hasta desc nulls first, p.vigente_desde desc limit 1),
                  (select v.codigo from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo))
$$;
revoke all on function app.placa_de(uuid, uuid) from public, anon, authenticated;

-- El saldo por (persona, vehículo, moneda).
create function app.ahorro_saldos(p_org uuid, p_persona uuid default null)
returns table (persona_id uuid, vehiculo_id uuid, moneda text, saldo numeric)
language sql stable security definer set search_path = '' as $$
  select o.persona_id, o.vehiculo_id, k.moneda, sum(m.delta)::numeric(18, 2)
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
  join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
  where o.org_id = p_org and o.persona_id is not null and (p_persona is null or o.persona_id = p_persona)
  group by o.persona_id, o.vehiculo_id, k.moneda
$$;
revoke all on function app.ahorro_saldos(uuid, uuid) from public, anon, authenticated;

drop function app.ahorro_saldo(uuid, uuid, text);
create function app.ahorro_saldo(p_org uuid, p_persona uuid, p_vehiculo uuid, p_moneda text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce((select s.saldo from app.ahorro_saldos(p_org, p_persona) s
                   where s.vehiculo_id is not distinct from p_vehiculo and s.moneda = p_moneda), 0)::numeric(18, 2)
$$;
revoke all on function app.ahorro_saldo(uuid, uuid, uuid, text) from public, anon, authenticated;

-- El tope: nada deja en negativo ni el saldo de ese vehículo ni el total de la persona.
create or replace function app.operacion_ahorro_saldo() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_propio numeric;
  v_total numeric;
begin
  if not exists (select 1 from app.caja k where k.org_id = new.org_id and k.id = new.caja_id and k.tipo = 'ahorro') then
    return null;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ahorro:' || new.org_id::text, 0));
  select coalesce(sum(m.delta) filter (where o.vehiculo_id is not distinct from new.vehiculo_id), 0), coalesce(sum(m.delta), 0)
    into v_propio, v_total
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro' and k.moneda = new.moneda
  join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
  where o.org_id = new.org_id and o.persona_id = new.persona_id;
  if least(v_propio, v_total) < 0 then
    if new.revierte_a is not null then
      raise exception '% ya se devolvió al socio: anula primero la devolución.',
        case when new.vehiculo_id is null then 'Ese ahorro' else 'El ahorro de la placa ' || app.placa_de(new.org_id, new.vehiculo_id) end using errcode = 'P0001';
    end if;
    raise exception 'El socio tiene ahorrado % % y no se le puede devolver más.', case new.moneda when 'BOB' then 'Bs' else 'USD' end,
      to_char(greatest(least(v_propio, v_total) + new.total, 0), 'FM999999999999990.00')
        || case when new.vehiculo_id is null then '' else ' por la placa ' || app.placa_de(new.org_id, new.vehiculo_id) end using errcode = 'P0001';
  end if;
  return null;
end $$;

do $migrar$
declare
  v_def text;
begin
  -- Anular una carga de apertura: sus saldos no tienen vehículo, se miran contra «Sin vehículo».
  v_def := pg_get_functiondef('public.anular_apertura(uuid,text)'::regprocedure);
  v_def := pg_temp.parche_ahorro(v_def, 'and o.persona_id = c.persona_id and o.grupo_id is distinct from p_id',
    'and o.persona_id = c.persona_id and o.vehiculo_id is null and o.grupo_id is distinct from p_id');
  execute v_def;

  -- Anular la hoja cuando su ahorro ya se devolvió: el saldo y la devolución son los de ese vehículo.
  v_def := pg_get_functiondef('public.anular_recibos(uuid[],text)'::regprocedure);
  v_def := pg_temp.parche_ahorro(v_def, 'app.ahorro_saldo(v_org, v_a.persona_id, v_a.moneda)', 'app.ahorro_saldo(v_org, v_a.persona_id, v_a.vehiculo_id, v_a.moneda)');
  v_def := pg_temp.parche_ahorro(v_def, 'and d.persona_id = v_a.persona_id and d.moneda = v_a.moneda',
    'and d.persona_id = v_a.persona_id and d.vehiculo_id is not distinct from v_a.vehiculo_id and d.moneda = v_a.moneda');
  v_def := pg_temp.parche_ahorro(v_def, 'se pasó a otro socio. Anúlalo', 'se pasó a otro vehículo o socio. Anúlalo');
  execute v_def;

  -- Registrar un ahorro por separado: vuelve, siempre con el vehículo que ahorra y a nombre de su titular.
  v_def := pg_get_functiondef('public.registrar_ahorro(text,jsonb)'::regprocedure);
  v_def := pg_temp.parche_ahorro(v_def, 'if not app.admite_ahorro_suelto() then', 'if v_veh is null and not app.admite_ahorro_suelto() then');
  v_def := pg_temp.parche_ahorro(v_def, 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.', 'Elige el vehículo que ahorra. Si no lo ves, recarga la página.');
  v_def := pg_temp.parche_ahorro(v_def, $t$  if v_veh is not null and not exists (select 1 from app.titularidad t$t$,
$t$  if v_veh is not null and not exists (select 1 from app.vehiculo v where v.org_id = v_org and v.id = v_veh
       and app.cobra_modalidad(v.modalidad) = 'hoja' and not app.baja_al_cobrar(v.baja_fecha)) then
    raise exception 'Ese vehículo no ahorra: solo ahorran los vehículos de hoja de ruta que siguen en servicio.' using errcode = 'P0001';
  end if;
  if v_veh is not null and app.es_derecho(v_org, v_veh, date_trunc('week', v_hoy)::date) then
    raise exception 'El vehículo de la placa % está con derecho al trabajo: mientras lo tenga no se ahorra.', app.placa_de(v_org, v_veh) using errcode = 'P0001';
  end if;
  if v_veh is not null and not exists (select 1 from app.titularidad t$t$);
  execute v_def;

  -- Devolver: de un vehículo (o de «Sin vehículo»).
  v_def := pg_get_functiondef('public.registrar_devolucion_ahorro(text,jsonb)'::regprocedure);
  v_def := pg_temp.parche_ahorro(v_def, $t$'motivo', 'carta'];$t$, $t$'motivo', 'carta', 'vehiculo_id'];$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$  v_pers uuid;$t$, $t$  v_pers uuid;
  v_veh uuid;
  v_n int;$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$  v_moneda := p_datos ->> 'moneda';$t$, $t$  if p_datos ->> 'vehiculo_id' is not null and not pg_input_is_valid(p_datos ->> 'vehiculo_id', 'uuid') then
    raise exception 'vehiculo_id inválido.' using errcode = 'P0001';
  end if;
  v_veh := (p_datos ->> 'vehiculo_id')::uuid;
  v_moneda := p_datos ->> 'moneda';$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$or v_prev.total <> v_importe or v_prev.moneda <> v_moneda$t$,
    $t$or v_prev.total <> v_importe or v_prev.moneda <> v_moneda or (p_datos ? 'vehiculo_id' and v_prev.vehiculo_id is distinct from v_veh)$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$  v_saldo := app.ahorro_saldo(v_org, v_pers, v_moneda);$t$, $t$  -- La web anterior no manda el vehículo: vale si la persona tiene saldo en un solo lugar; si no, no se adivina.
  if not (p_datos ? 'vehiculo_id') then
    select count(*), (array_agg(s.vehiculo_id))[1] into v_n, v_veh from app.ahorro_saldos(v_org, v_pers) s where s.moneda = v_moneda and s.saldo > 0;
    if v_n > 1 then
      raise exception 'El ahorro de este socio está repartido en varios vehículos: recarga la página y elige de cuál se devuelve.' using errcode = 'P0001';
    end if;
  end if;
  v_saldo := app.ahorro_saldo(v_org, v_pers, v_veh, v_moneda);$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$'persona_id', v_pers, 'tc', v_tc,$t$, $t$'persona_id', v_pers, 'vehiculo_id', v_veh, 'tc', v_tc,$t$);
  execute v_def;

  -- El ahorro habitual por persona ya no se pone al registrarla: en el alta no hay vehículo todavía.
  v_def := pg_get_functiondef('public.registrar_persona_con_ahorro(text,text,text,text,text,text,numeric,text,text)'::regprocedure);
  v_def := pg_temp.parche_ahorro(v_def, $t$    perform public.guardar_ahorro_habitual(v_id, p_ahorro);$t$,
    $t$    raise exception 'El ahorro habitual ahora se pone en la ficha de cada vehículo: registra a la persona sin él. Recarga la página.' using errcode = 'P0001';$t$);
  execute v_def;

  -- Cobrar: el habitual es el de este vehículo (con derecho al trabajo no se propone); ya no hace falta avisar que el titular tiene otro.
  v_def := pg_get_functiondef('app.cobro_vehiculo_habitual(uuid,uuid,jsonb)'::regprocedure);
  v_def := pg_temp.parche_ahorro(v_def, 'on h.org_id = t.org_id and h.persona_id = t.persona_id', 'on h.org_id = t.org_id and h.vehiculo_id = t.vehiculo_id and h.persona_id = t.persona_id');
  v_def := pg_temp.parche_ahorro(v_def, $t$'importe', h.importe,$t$,
    $t$'importe', case when not app.es_derecho(p_org, p_vehiculo, date_trunc('week', x.hoy)::date) then h.importe end,$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$,
             'otro', exists (select 1 from app.titularidad o join app.vehiculo v on v.org_id = o.org_id and v.id = o.vehiculo_id
                             where o.org_id = p_org and o.persona_id = t.persona_id and o.vehiculo_id <> p_vehiculo
                               and app.vigente_al_cobrar(o.vigente_desde, o.vigente_hasta) and app.cobra_modalidad(v.modalidad) = 'hoja'
                               and not app.baja_al_cobrar(v.baja_fecha))))$t$, '))');
  execute v_def;
end $migrar$;

-- El titular del vehículo en una fecha; si ese día no tenía, el de ahora.
create function app.titular_a(p_org uuid, p_vehiculo uuid, p_fecha date) returns uuid language sql stable security definer set search_path = '' as $$
  select t.persona_id from app.titularidad t
  where t.org_id = p_org and t.vehiculo_id = p_vehiculo
    and (t.vigente_hasta is null or p_fecha between t.vigente_desde and t.vigente_hasta)
  order by (p_fecha between t.vigente_desde and coalesce(t.vigente_hasta, 'infinity')) desc
  limit 1
$$;
revoke all on function app.titular_a(uuid, uuid, date) from public, anon, authenticated;

-- Para las pantallas que registran con otra fecha (talonario, corrección): a nombre de quién quedará. del_dia: era titular ese día.
create function public.ahorro_titular(p_vehiculo uuid, p_fecha date)
returns table (persona_id uuid, nombre text, codigo text, del_dia boolean)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return query
  select p.id, p.nombre, p.codigo,
         exists (select 1 from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.persona_id = p.id
                   and p_fecha between t.vigente_desde and coalesce(t.vigente_hasta, 'infinity'))
  from app.persona p where p.org_id = v_org and p.id = app.titular_a(v_org, p_vehiculo, p_fecha);
end $$;
revoke all on function public.ahorro_titular(uuid, date) from public, anon;
grant execute on function public.ahorro_titular(uuid, date) to authenticated;

-- Una fila por persona, vehículo y moneda, con lo que hace falta para reconocerla.
-- anterior: hoy otra persona es titular de ese vehículo. baja: el vehículo está dado de baja.
create function app.ahorro_filas(p_org uuid, p_persona uuid default null, p_vehiculo uuid default null)
returns table (persona_id uuid, persona text, persona_codigo text, vehiculo_id uuid, placa text, movil text, linea text, anterior boolean, baja boolean, moneda text, saldo numeric)
language sql stable security definer set search_path = '' as $$
  select s.persona_id, p.nombre, p.codigo, s.vehiculo_id, app.placa_de(p_org, s.vehiculo_id), v.nro_movil::text, li.nombre,
         exists (select 1 from app.titularidad t where t.org_id = p_org and t.vehiculo_id = s.vehiculo_id
                   and t.persona_id <> s.persona_id and t.vigente_hasta is null),
         v.baja_fecha is not null, s.moneda, s.saldo
  from app.ahorro_saldos(p_org, p_persona) s
  join app.persona p on p.org_id = p_org and p.id = s.persona_id
  left join app.vehiculo v on v.org_id = p_org and v.id = s.vehiculo_id
  left join app.linea li on li.org_id = p_org and li.id = v.linea_id
  where p_vehiculo is null or s.vehiculo_id = p_vehiculo
$$;
revoke all on function app.ahorro_filas(uuid, uuid, uuid) from public, anon, authenticated;

create function public.ahorro_por_vehiculo(p_persona uuid default null, p_vehiculo uuid default null)
returns table (persona_id uuid, persona text, persona_codigo text, vehiculo_id uuid, placa text, movil text, linea text, anterior boolean, baja boolean, moneda text, saldo numeric)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  perform app.exigir_rol('CON', 'ADM', 'AUX', 'SEC', 'VEN', 'FIS');
  -- Todos a la vez solo lo ven Contabilidad y Administración, como ahorro_general.
  if p_persona is null and p_vehiculo is null and app.rol_actual() not in ('CON', 'ADM') then
    raise exception 'Elige al socio o el vehículo.' using errcode = 'P0001';
  end if;
  return query
  select * from app.ahorro_filas(app.org_actual(), p_persona, p_vehiculo) f
  order by f.persona, f.persona_id, f.placa nulls last, f.vehiculo_id, f.moneda;
end $$;
revoke all on function public.ahorro_por_vehiculo(uuid, uuid) from public, anon;
grant execute on function public.ahorro_por_vehiculo(uuid, uuid) to authenticated;

do $migrar$
declare
  v_def text;
begin
  v_def := pg_get_functiondef('public.devolucion_ahorros()'::regprocedure);
  v_def := pg_temp.parche_ahorro(v_def, $t$      'socios', coalesce((select jsonb_agg(jsonb_build_object('persona_id', s.persona_id, 'persona', p.nombre, 'codigo', p.codigo, 'moneda', s.moneda, 'saldo', s.saldo)
                                           order by p.nombre, p.id, s.moneda)
                          from (select persona_id, moneda, sum(delta) as saldo from mov group by persona_id, moneda having sum(delta) > 0) s
                          join app.persona p on p.org_id = v_org and p.id = s.persona_id), '[]'::jsonb),$t$,
$t$      'socios', coalesce((select jsonb_agg(jsonb_build_object('persona_id', f.persona_id, 'persona', f.persona, 'codigo', f.persona_codigo, 'moneda', f.moneda, 'saldo', f.saldo,
                                             'vehiculo_id', f.vehiculo_id, 'placa', f.placa, 'movil', f.movil, 'linea', f.linea, 'anterior', f.anterior, 'baja', f.baja)
                                           order by f.persona, f.persona_id, f.placa nulls last, f.moneda)
                          from app.ahorro_filas(v_org) f where f.saldo > 0), '[]'::jsonb),$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$o.persona_id, o.sentido, k.moneda,$t$, $t$o.persona_id, o.vehiculo_id, o.sentido, k.moneda,$t$);
  v_def := pg_temp.parche_ahorro(v_def, $t$'glosa', d.glosa, 'anulado', h.anulado)$t$, $t$'glosa', d.glosa, 'anulado', h.anulado, 'placa', app.placa_de(v_org, h.vehiculo_id))$t$);
  execute v_def;
end $migrar$;

-- Movimientos de una persona, de un vehículo o de ambos.
drop function public.ahorro_movimientos(uuid);
create function public.ahorro_movimientos(p_persona uuid default null, p_vehiculo uuid default null, p_sin_vehiculo boolean default false)
returns table (operacion_id uuid, fecha date, serie text, numero bigint, moneda text, importe numeric, anulado boolean, fuera_plazo text,
               vehiculo_id uuid, placa text, persona text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
  v_ve boolean;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  if p_persona is null and p_vehiculo is null then
    raise exception 'Elige al socio o el vehículo.' using errcode = 'P0001';
  end if;
  v_ve := app.rol_actual() not in ('AUX', 'SEC');
  return query
  select o.id, o.fecha, o.serie, o.numero, k.moneda, m.delta::numeric(18, 2),
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id),
         (select case when v_ve then substr(d.glosa, 17) else '' end from app.operacion_detalle d
          where d.org_id = o.org_id and d.operacion_id = o.id and o.sentido = 'entrada' and d.glosa like 'Fuera de plazo: %'),
         o.vehiculo_id, app.placa_de(v_org, o.vehiculo_id), p.nombre
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.tipo = 'ahorro'
  join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
  join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  where o.org_id = v_org and o.revierte_a is null
    and (p_persona is null or o.persona_id = p_persona) and (p_vehiculo is null or o.vehiculo_id = p_vehiculo)
    and (p_sin_vehiculo is not true or o.vehiculo_id is null)
  order by o.created_at desc, o.numero desc
  limit 200; -- shortcut: los 200 últimos (unos 4 años de ahorro semanal); paginar si alguien necesita más
end $$;
revoke all on function public.ahorro_movimientos(uuid, uuid, boolean) from public, anon;
grant execute on function public.ahorro_movimientos(uuid, uuid, boolean) to authenticated;

-- Pasar un depósito mal cargado a otro vehículo: queda a nombre de quien era su titular el día del depósito (si no tenía, el actual).
-- No se exige que el vehículo siga en servicio ni que hoy ahorre: se corrige algo que ya entró. La respuesta dice a nombre de quién quedó.
drop function public.corregir_ahorro(uuid, uuid, text);
create function public.corregir_ahorro(p_operacion uuid, p_persona uuid, p_motivo text, p_vehiculo uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_o app.operacion;
  v_n app.operacion;
  v_motivo text;
  v_pers uuid;
  v_id uuid;
  v_anula uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if length(v_motivo) < 3 then
    raise exception 'Escribe el motivo de la corrección.' using errcode = 'P0001';
  end if;
  if p_vehiculo is null and (p_persona is null or not app.admite_ahorro_suelto()) then
    raise exception 'Elige el vehículo correcto. Si no lo ves, recarga la página.' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select o.* into v_o from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
  where o.org_id = v_org and o.id = p_operacion and o.sentido = 'entrada' and o.caja_destino_id is null and o.revierte_a is null and o.persona_id is not null
  for update of o;
  if not found then
    raise exception 'Depósito de ahorro no encontrado.' using errcode = 'P0002';
  end if;
  v_pers := p_persona;
  if p_vehiculo is not null then
    if p_persona is null then
      v_pers := app.titular_a(v_org, p_vehiculo, v_o.fecha);
      if v_pers is null then
        raise exception 'Ese vehículo no tiene titular: elige otro.' using errcode = 'P0001';
      end if;
    elsif not exists (select 1 from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.persona_id = p_persona
                        and (t.vigente_hasta is null or v_o.fecha between t.vigente_desde and t.vigente_hasta)) then
      raise exception 'Ese vehículo no es de ese socio.' using errcode = 'P0001';
    end if;
  end if;
  -- Un depósito se corrige una sola vez: repetir el envío responde lo mismo.
  select * into v_n from app.operacion o where o.org_id = v_org and o.idempotency_key = 'ahorro-corrige:' || v_o.id;
  if found then
    if v_n.persona_id <> v_pers or v_n.vehiculo_id is distinct from p_vehiculo then
      raise exception 'Ese depósito ya se pasó a otro % con el recibo %. Recarga la página.',
        case when p_vehiculo is null then 'socio' else 'vehículo' end, app.recibo_texto(v_n.serie, v_n.numero) using errcode = 'P0001';
    end if;
    if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_n.id) then
      raise exception 'Esa corrección ya se anuló con el recibo %. Recarga la página.', app.recibo_texto(v_n.serie, v_n.numero) using errcode = 'P0001';
    end if;
    return jsonb_build_object('operacion_id', v_n.id, 'recibo', app.recibo_texto(v_n.serie, v_n.numero),
      'persona', (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_n.persona_id));
  end if;
  if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_o.id) then
    raise exception 'Ese recibo está anulado.' using errcode = 'P0001';
  end if;
  if v_o.serie = 'AP' then
    raise exception 'Es un saldo de apertura: se corrige anulando la carga completa.' using errcode = 'P0001';
  end if;
  if v_pers = v_o.persona_id and p_vehiculo is not distinct from v_o.vehiculo_id then
    raise exception 'El depósito ya es de ese %.', case when p_vehiculo is null then 'socio' else 'vehículo' end using errcode = 'P0001';
  end if;
  if p_vehiculo is null then
    if not exists (select 1 from app.persona p where p.org_id = v_org and p.id = v_pers) then
      raise exception 'Socio no encontrado.' using errcode = 'P0002';
    end if;
    if not exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = v_pers and a.vigente_desde <= v_hoy and (a.vigente_hasta is null or a.vigente_hasta >= v_hoy))
       and not exists (select 1 from app.titularidad t where t.org_id = v_org and t.persona_id = v_pers and t.vigente_desde <= v_hoy and (t.vigente_hasta is null or t.vigente_hasta >= v_hoy)) then
      raise exception 'Esa persona no es socia: no tiene afiliación ni vehículo vigente.' using errcode = 'P0001';
    end if;
  end if;

  -- Primero entra el nuevo: con la caja ya vacía después del cierre, anular antes la dejaría en negativo.
  v_id := app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object('idempotency_key', 'ahorro-corrige:' || v_o.id, 'sentido', 'entrada',
    'caja', (select k.codigo from app.caja k where k.id = v_o.caja_id), 'persona_id', v_pers, 'vehiculo_id', p_vehiculo, 'tc', v_o.tc,
    'lineas', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('concepto', c.codigo, 'cantidad', 1, 'importe', l.importe, 'semana', l.semana, 'gestion', l.gestion)) order by l.n)
               from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id where l.org_id = v_org and l.operacion_id = v_o.id))), false);
  insert into app.operacion_detalle (org_id, operacion_id, glosa)
  values (v_org, v_id, 'corrige el recibo ' || app.comprobante(v_o.serie, v_o.numero, v_o.fecha) || ', cargado a otro '
          || case when v_pers = v_o.persona_id then 'vehículo' else 'socio' end);
  v_anula := app.anular_operacion(v_o.id, v_hoy, v_motivo, false);
  insert into app.correccion (org_id, operacion_id, correcta_id) values (v_org, v_o.id, v_id);
  if app.contabilizar_operacion(v_id) is null or app.contabilizar_operacion(v_anula) is null then
    raise exception 'No se puede corregir: el recibo no se puede contabilizar (%).',
      (select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id in (v_anula, v_id) limit 1) using errcode = 'P0001';
  end if;
  select * into v_n from app.operacion o where o.org_id = v_org and o.id = v_id;
  return jsonb_build_object('operacion_id', v_n.id, 'recibo', app.recibo_texto(v_n.serie, v_n.numero),
    'persona', (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_n.persona_id));
end $$;
revoke all on function public.corregir_ahorro(uuid, uuid, text, uuid) from public, anon;
grant execute on function public.corregir_ahorro(uuid, uuid, text, uuid) to authenticated;

drop function public.guardar_ahorro_habitual(uuid, numeric);
create function public.guardar_ahorro_habitual(p_persona uuid, p_importe numeric, p_vehiculo uuid default null)
returns numeric language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_antes numeric;
  v_veh uuid := p_vehiculo;
  v_pers uuid;
  v_n int;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN');
  if app.rol_actual() = 'VEN' and not app.delegado_cobra('ahorro') then
    raise exception 'El delegado solo mira: no registra ahorro. Administración puede habilitarlo en Configuración, Cajas.' using errcode = 'P0001';
  end if;
  -- La web anterior manda solo a la persona: vale si tiene un único vehículo que ahorra.
  if v_veh is null then
    if p_persona is null then
      raise exception 'Elige el vehículo.' using errcode = 'P0001';
    end if;
    if not exists (select 1 from app.persona p where p.org_id = v_org and p.id = p_persona) then
      raise exception 'Socio no encontrado.' using errcode = 'P0002';
    end if;
    select count(*), (array_agg(v.id))[1] into v_n, v_veh from app.titularidad t
    join app.vehiculo v on v.org_id = t.org_id and v.id = t.vehiculo_id and app.cobra_modalidad(v.modalidad) = 'hoja' and v.baja_fecha is null
    where t.org_id = v_org and t.persona_id = p_persona and t.vigente_hasta is null;
    if v_n = 0 and p_importe is null then
      return null; -- nada que quitar
    end if;
    if v_n <> 1 then
      raise exception 'El ahorro habitual va por vehículo: recarga la página y elige cuál.' using errcode = 'P0001';
    end if;
  end if;
  select t.persona_id into v_pers from app.vehiculo v
  join app.titularidad t on t.org_id = v.org_id and t.vehiculo_id = v.id and t.vigente_hasta is null
  where v.org_id = v_org and v.id = v_veh;
  if not found then
    raise exception 'Ese vehículo no tiene titular.' using errcode = 'P0001';
  end if;
  if p_persona is not null and p_persona <> v_pers then
    raise exception 'Ese vehículo no es de ese socio.' using errcode = 'P0001';
  end if;
  if p_importe is not null then
    -- Los límites del recibo de ahorro. NaN e infinito quedan fuera del rango.
    if not (p_importe between 0.10 and 999999.99) or p_importe <> round(p_importe, 2) then
      raise exception 'El ahorro habitual va de 0,10 a 999.999,99, con dos decimales como máximo.' using errcode = 'P0001';
    end if;
    if not exists (select 1 from app.vehiculo v where v.org_id = v_org and v.id = v_veh and app.cobra_modalidad(v.modalidad) = 'hoja' and v.baja_fecha is null) then
      raise exception 'Ese vehículo no ahorra: solo ahorran los vehículos de hoja de ruta que siguen en servicio.' using errcode = 'P0001';
    end if;
    if app.es_derecho(v_org, v_veh, date_trunc('week', app.hoy(v_org))::date) then
      raise exception 'El vehículo de la placa % está con derecho al trabajo: mientras lo tenga no se ahorra.', app.placa_de(v_org, v_veh) using errcode = 'P0001';
    end if;
  end if;
  select h.importe into v_antes from app.ahorro_habitual h where h.org_id = v_org and h.vehiculo_id = v_veh and h.persona_id = v_pers for update;
  if p_importe is null then
    update app.ahorro_habitual set importe = null where org_id = v_org and vehiculo_id = v_veh and persona_id = v_pers;
  else
    insert into app.ahorro_habitual (org_id, persona_id, vehiculo_id, importe) values (v_org, v_pers, v_veh, p_importe)
    on conflict (org_id, vehiculo_id, persona_id) do update set importe = excluded.importe;
  end if;
  return v_antes;
end $$;
revoke all on function public.guardar_ahorro_habitual(uuid, numeric, uuid) from public, anon;
grant execute on function public.guardar_ahorro_habitual(uuid, numeric, uuid) to authenticated;

-- Un renglón por vehículo con habitual de su titular vigente.
drop function public.ahorro_habitual_lista(text, integer, uuid);
create function public.ahorro_habitual_lista(p_texto text default null, p_pagina integer default 1, p_persona uuid default null, p_vehiculo uuid default null)
returns table (persona_id uuid, codigo text, nombre text, placas text, importe numeric, total bigint, vehiculo_id uuid)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_org uuid := app.org_actual();
  v_placa text := app.norm_id(p_texto);
  v_pats text[];
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  -- una palabra por patrón, con \ % _ escapados para que se busquen como texto; sin texto no hay patrones y entran todos
  select coalesce(array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'), '{}') into v_pats
  from unnest(regexp_split_to_array(lower(extensions.unaccent(left(coalesce(p_texto, ''), 60))), '\s+')) w where w <> '';
  return query
  select p.id, p.codigo, p.nombre, x.placa, h.importe, count(*) over (), v.id
  from app.ahorro_habitual h
  join app.persona p on p.org_id = h.org_id and p.id = h.persona_id
  join app.vehiculo v on v.org_id = h.org_id and v.id = h.vehiculo_id and v.baja_fecha is null and app.cobra_modalidad(v.modalidad) = 'hoja'
  join app.titularidad t on t.org_id = v.org_id and t.vehiculo_id = v.id and t.persona_id = h.persona_id and t.vigente_hasta is null
  cross join lateral (select app.placa_de(v_org, v.id) as placa) x
  where h.org_id = v_org and h.importe is not null and (p_persona is null or h.persona_id = p_persona) and (p_vehiculo is null or h.vehiculo_id = p_vehiculo)
    and (lower(extensions.unaccent(p.nombre)) like all (v_pats) or lower(p.codigo) like all (v_pats)
         or (length(v_placa) >= 3 and x.placa like '%' || v_placa || '%'))
  order by p.nombre, p.id, x.placa, v.id
  limit 50 offset (greatest(coalesce(p_pagina, 1), 1) - 1)::bigint * 50;
end $$;
revoke all on function public.ahorro_habitual_lista(text, integer, uuid, uuid) from public, anon;
grant execute on function public.ahorro_habitual_lista(text, integer, uuid, uuid) to authenticated;
