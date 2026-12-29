-- Socios y vehículos: correcciones del QA del 28-dic (docs/plan-correcciones-qa-28-dic.md, parte A).
--  1. De baja, el vehículo sigue mostrando su última placa y queda en la ficha de su último titular.
--  2. Dar de baja a un socio de una vez: sus vehículos y sus afiliaciones.
--  3. Modelo del vehículo (el año ya existía: entra también en el alta con derecho al trabajo).
--  4. Cambio de categoría (app.linea) con fecha y motivo; los recibos siguen mostrando la que había al cobrar.
-- La web publicada sigue funcionando: los parámetros nuevos tienen default y las columnas nuevas van al final.

create or replace function pg_temp.cambiar(p_def text, p_viejo text, p_nuevo text) returns text language plpgsql as $$
declare
  v_n int := (length(p_def) - length(replace(p_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche esperaba 1 coincidencia y halló %: %', v_n, p_viejo;
  end if;
  return replace(p_def, p_viejo, p_nuevo);
end $$;

-- Parche por texto sobre la definición vigente: pares (viejo, nuevo). Si cambia la firma, se borra la anterior y se vuelven a dar los permisos.
create or replace function pg_temp.parche(p_f regprocedure, variadic p_pares text[]) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  v_nueva regprocedure;
  v_nombre text := (select p.proname from pg_proc p where p.oid = p_f);
  v_antes oid[];
begin
  for i in 1 .. array_length(p_pares, 1) by 2 loop
    v_def := pg_temp.cambiar(v_def, p_pares[i], p_pares[i + 1]);
  end loop;
  select array_agg(p.oid) into v_antes from pg_proc p where p.proname = v_nombre;
  execute v_def;
  select p.oid::regprocedure into v_nueva from pg_proc p where p.proname = v_nombre and p.oid <> all (v_antes);
  if v_nueva is not null then
    execute format('drop function %s', p_f);
    execute format('revoke all on function %s from public, anon', v_nueva);
    execute format('grant execute on function %s to authenticated', v_nueva);
  end if;
end $$;

-- ---------------------------------------------------------------- columnas
alter table app.vehiculo add column modelo text check (length(modelo) between 1 and 60);

-- ---------------------------------------------------------------- de baja: la última placa y el último titular
-- placa_actual y titular_id siguen vacíos de baja (el cargador de socios lo usa como señal); la última va aparte.
create or replace view public.v_vehiculos with (security_invoker = true) as
select v.id, v.codigo, v.modalidad, v.linea_id, l.nombre as linea_nombre, v.baja_fecha, vp.placa as placa_actual,
       t.persona_id as titular_id, p.codigo as titular_codigo, p.nombre as titular_nombre, v.anio, v.nota, v.es_doble, v.nro_movil,
       coalesce(vp.placa, (select x.placa from app.vehiculo_placa x where x.org_id = v.org_id and x.vehiculo_id = v.id order by x.vigente_desde desc limit 1)) as placa_ultima,
       coalesce(t.persona_id, (select x.persona_id from app.titularidad x where x.org_id = v.org_id and x.vehiculo_id = v.id order by x.vigente_desde desc limit 1)) as ultimo_titular_id,
       v.modelo
from app.vehiculo v
left join app.linea l on l.org_id = v.org_id and l.id = v.linea_id
left join app.vehiculo_placa vp on vp.org_id = v.org_id and vp.vehiculo_id = v.id and vp.vigente_hasta is null
left join app.titularidad t on t.org_id = v.org_id and t.vehiculo_id = v.id and t.vigente_hasta is null
left join app.persona p on p.org_id = t.org_id and p.id = t.persona_id;

select pg_temp.parche('public.registrar_vehiculo(text, text, uuid, text, uuid, date, integer, text, boolean, text)',
  'p_nro_movil text DEFAULT NULL::text)', 'p_nro_movil text DEFAULT NULL::text, p_modelo text DEFAULT NULL::text)',
  'es_doble, nro_movil)', 'es_doble, nro_movil, modelo)',
  'app.nro_movil(p_nro_movil))', 'app.nro_movil(p_nro_movil), app.obl_texto(to_jsonb(p_modelo), ''el modelo'', 60, false))',
  'línea no encontrada', 'categoría no encontrada');

select pg_temp.parche('public.registrar_vehiculo_derecho(text, text, uuid, text, uuid, text, date, date, boolean, text)',
  'p_nro_movil text DEFAULT NULL::text)', 'p_nro_movil text DEFAULT NULL::text, p_anio integer DEFAULT NULL::integer, p_modelo text DEFAULT NULL::text)',
  'p_nro_movil => p_nro_movil);', 'p_nro_movil => p_nro_movil, p_anio => p_anio, p_modelo => p_modelo);');

select pg_temp.parche('public.registrar_vehiculo_baja(text, uuid, text, uuid, date, integer, text, text)',
  'p_motivo text)', 'p_motivo text, p_modelo text DEFAULT NULL::text)',
  'anio, nota, baja_fecha)', 'anio, nota, baja_fecha, modelo)',
  '''la nota'', 500, false), p_fecha)', '''la nota'', 500, false), p_fecha, app.obl_texto(to_jsonb(p_modelo), ''el modelo'', 60, false))',
  'línea no encontrada', 'categoría no encontrada');

-- En el modelo, como en las notas: null conserva y '' borra.
select pg_temp.parche('public.guardar_vehiculo(uuid, text, uuid, text, integer, text, boolean, text)',
  'p_nro_movil text DEFAULT NULL::text)', 'p_nro_movil text DEFAULT NULL::text, p_modelo text DEFAULT NULL::text)',
  'es_doble = coalesce(p_es_doble, es_doble),', 'es_doble = coalesce(p_es_doble, es_doble),
    modelo = case when p_modelo is null then modelo else app.obl_texto(to_jsonb(p_modelo), ''el modelo'', 60, false) end,',
  'línea no encontrada', 'categoría no encontrada');

select pg_temp.parche('public.afiliar(uuid, uuid, date)', 'línea no encontrada', 'categoría no encontrada');
select pg_temp.parche('app.mensaje_restriccion(text)', 'afiliada a esa línea', 'afiliada a esa categoría');

select pg_temp.parche('app.bitacora_campo(text)', '(''zona_horaria'', ''Zona horaria''),',
  '(''zona_horaria'', ''Zona horaria''), (''modelo'', ''Modelo''), (''linea_anterior_id'', ''Categoría anterior''), (''desde'', ''Desde''),');

-- ---------------------------------------------------------------- el buscador muestra la última placa de un vehículo de baja
-- Y buscarlo por ella no dice «placa anterior»: es la que se está mostrando.
select pg_temp.parche('public.buscar_socios(text)',
  'vp.vehiculo_id = ve.id and vp.vigente_hasta is null),', 'vp.vehiculo_id = ve.id order by vp.vigente_desde desc limit 1),',
  'u.placa, u.historica, u.coincidencia', 'u.placa, case when u.historica then u.placa is distinct from (select vp.placa from app.vehiculo_placa vp
      where vp.org_id = v_org and vp.vehiculo_id = ve.id order by vp.vigente_desde desc limit 1) else u.historica end, u.coincidencia');

-- ---------------------------------------------------------------- dar de baja a un socio
-- Una sola transacción sobre las bajas que ya existen: si una no se puede (la fecha, por ejemplo), no queda nada a medias.
create function public.dar_baja_socio(p_persona uuid, p_fecha date default null, p_motivo text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_id uuid;
  v_n int := 0;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, false);
  if v_motivo is null then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  perform 1 from app.persona where id = p_persona and org_id = v_org;
  if not found then raise exception 'persona no encontrada' using errcode = 'P0002'; end if;
  for v_id in select v.id from app.titularidad t join app.vehiculo v on v.org_id = t.org_id and v.id = t.vehiculo_id
      where t.org_id = v_org and t.persona_id = p_persona and t.vigente_hasta is null and v.baja_fecha is null
      order by v.id for update of v, t loop
    perform public.dar_baja_vehiculo(v_id, p_fecha, v_motivo);
    v_n := v_n + 1;
  end loop;
  for v_id in select a.id from app.afiliacion a where a.org_id = v_org and a.persona_id = p_persona and a.vigente_hasta is null
      order by a.id for update loop
    perform public.dar_baja_afiliacion(v_id, p_fecha, v_motivo);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then
    raise exception 'no tiene vehículos ni afiliaciones vigentes que dar de baja' using errcode = 'P0001';
  end if;
end $$;
revoke all on function public.dar_baja_socio(uuid, date, text) from public, anon;
grant execute on function public.dar_baja_socio(uuid, date, text) to authenticated;

-- ---------------------------------------------------------------- cambiar de categoría
create table app.vehiculo_categoria (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  linea_anterior_id uuid, -- null: no tenía
  linea_id uuid not null,
  desde date not null,
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 200),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  foreign key (org_id, linea_anterior_id) references app.linea (org_id, id),
  foreign key (org_id, linea_id) references app.linea (org_id, id)
);
create index vehiculo_categoria_por_vehiculo on app.vehiculo_categoria (org_id, vehiculo_id);
alter table app.vehiculo_categoria enable row level security;
revoke all on app.vehiculo_categoria from public, anon, authenticated;
grant select on app.vehiculo_categoria to authenticated;
create policy vehiculo_categoria_select on app.vehiculo_categoria for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
create trigger no_borrar before delete on app.vehiculo_categoria for each row execute function app.no_borrar();
alter table app.vehiculo_categoria enable always trigger no_borrar;
select app.auditar_tabla('app.vehiculo_categoria');
comment on table app.vehiculo_categoria is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Cambio de categoría","registro":["vehiculo_id","desde"]}';

select pg_temp.parche('app.bitacora_nombre(uuid, text, text)',
  'when ''linea_id'' then', 'when ''linea_anterior_id'' then (select x.nombre from app.linea x where x.org_id = p_org and x.id = v_id)
    when ''linea_id'' then');

create view public.v_categorias_vehiculo with (security_invoker = true) as
select c.vehiculo_id, c.desde, c.motivo, a.nombre as anterior_nombre, n.nombre as linea_nombre, c.created_at
from app.vehiculo_categoria c
left join app.linea a on a.org_id = c.org_id and a.id = c.linea_anterior_id
join app.linea n on n.org_id = c.org_id and n.id = c.linea_id;
revoke all on public.v_categorias_vehiculo from public, anon, authenticated;
grant select on public.v_categorias_vehiculo to authenticated;

create function public.cambiar_categoria(p_vehiculo uuid, p_linea uuid, p_desde date default null, p_motivo text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_desde date;
  v_motivo text;
  v_ultimo date;
  v app.vehiculo;
  c app.vehiculo_categoria;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_desde := coalesce(p_desde, app.hoy());
  if not isfinite(v_desde) then raise exception 'fecha inválida' using errcode = 'P0001'; end if;
  if v_desde > app.hoy() then raise exception 'la fecha no puede ser futura' using errcode = 'P0001'; end if;
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, false);
  if v_motivo is null then raise exception 'el motivo es obligatorio' using errcode = 'P0001'; end if;
  select * into v from app.vehiculo where id = p_vehiculo and org_id = v_org for update;
  if not found then raise exception 'vehículo no encontrado' using errcode = 'P0002'; end if;
  if v.baja_fecha is not null then raise exception 'el vehículo está dado de baja' using errcode = 'P0001'; end if;
  perform 1 from app.linea where id = p_linea and org_id = v_org;
  if not found then raise exception 'categoría no encontrada' using errcode = 'P0002'; end if;
  select * into c from app.vehiculo_categoria x where x.org_id = v_org and x.vehiculo_id = v.id order by x.desde desc, x.created_at desc limit 1;
  -- Elegir la que ya tiene corrige la fecha del último cambio, si fue a esa categoría.
  if v.linea_id = p_linea and (c.linea_id is distinct from p_linea or c.desde = v_desde) then
    raise exception 'el vehículo ya está en esa categoría' using errcode = 'P0001';
  end if;
  select max(x.desde) into v_ultimo from app.vehiculo_categoria x
  where x.org_id = v_org and x.vehiculo_id = v.id and (v.linea_id is distinct from p_linea or x.id <> c.id);
  if v_desde < v_ultimo then
    raise exception 'la fecha no puede ser anterior al último cambio de categoría (%)', to_char(v_ultimo, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  if v.linea_id = p_linea then
    update app.vehiculo_categoria set desde = v_desde, motivo = v_motivo where id = c.id;
    return;
  end if;
  insert into app.vehiculo_categoria (org_id, vehiculo_id, linea_anterior_id, linea_id, desde, motivo)
  values (v_org, v.id, v.linea_id, p_linea, v_desde, v_motivo);
  update app.vehiculo set linea_id = p_linea where id = v.id;
end $$;
revoke all on function public.cambiar_categoria(uuid, uuid, date, text) from public, anon;
grant execute on function public.cambiar_categoria(uuid, uuid, date, text) to authenticated;

-- ---------------------------------------------------------------- el recibo conserva la categoría que había al cobrar
-- La de ese momento es la «anterior» del primer cambio posterior que anotó la bitácora (vale también para lo cambiado al editar el vehículo).
create function app.linea_al(p_org uuid, p_vehiculo uuid, p_cuando timestamptz) returns uuid
language sql stable set search_path = '' as $$
  select case when x.hay then x.linea else v.linea_id end
  from app.vehiculo v
  left join lateral (
    select true as hay, (a.antes ->> 'linea_id')::uuid as linea from app.audit_log a
    where a.tabla = 'vehiculo' and a.registro_id = v.id::text and a.org_id = v.org_id and a.accion = 'UPDATE' and a.created_at > p_cuando
      and a.antes ->> 'linea_id' is distinct from a.despues ->> 'linea_id'
    order by a.created_at, a.id limit 1) x on true
  where v.org_id = p_org and v.id = p_vehiculo
$$;
revoke all on function app.linea_al(uuid, uuid, timestamptz) from public, anon, authenticated;

-- Un papel digitado después cuenta por su fecha. Un cambio con «desde» retroactivo no altera recibos: manda cuándo se anotó en la bitácora.
select pg_temp.parche('public.imprimir_recibos(uuid[])',
  'li.id = ve.linea_id', 'li.id = app.linea_al(ve.org_id, ve.id, least(o.created_at, (o.fecha + 1)::timestamp at time zone g.zona_horaria))');
