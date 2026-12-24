-- ROL-03: corregir un recibo de cualquier fecha es anularlo (anular_recibos: operación y asiento inversos, con fecha de hoy) y registrar el
-- correcto. Aquí se guarda cuál es el correcto. El vínculo va aparte y se pone después: la operación es inmutable y el correcto puede salir de
-- cualquier pantalla. No mueve dinero ni asientos; se puede cambiar o quitar, y queda en la bitácora.
comment on column app.operacion.corrige_a is 'Sin uso: el recibo correcto de uno anulado está en app.correccion.';

create table app.correccion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  operacion_id uuid not null, -- el recibo anulado
  correcta_id uuid not null,
  unique (org_id, operacion_id), -- un anulado tiene un correcto; un correcto puede reemplazar a varios anulados
  foreign key (org_id, operacion_id) references app.operacion (org_id, id),
  foreign key (org_id, correcta_id) references app.operacion (org_id, id)
);
create index correccion_correcta on app.correccion (org_id, correcta_id);
alter table app.correccion enable row level security; -- sin permisos: se lee y se escribe solo por las funciones de abajo
revoke all on app.correccion from public, anon, authenticated;
select app.auditar_tabla('app.correccion');
comment on table app.correccion is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Recibo correcto de uno anulado","registro":["operacion_id"]}';

do $$
declare
  v_def text := pg_get_functiondef('app.bitacora_nombre(uuid,text,text)'::regprocedure);
begin
  if v_def not like '%return case p_clave%' then
    raise exception 'app.bitacora_nombre cambió: revisar la migración de correcciones';
  end if;
  execute replace(v_def, 'return case p_clave', 'return case replace(p_clave, ''correcta_id'', ''operacion_id'')');
end $$;

-- p_correcta null quita el vínculo.
create function public.vincular_correccion(p_anulada uuid, p_correcta uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_a app.operacion;
  v_c app.operacion;
begin
  perform app.exigir_rol('ADM', 'CON');
  -- Por id y a la vez: anular_recibos los toma igual, y así el correcto no se anula entre la comprobación y el guardado.
  perform 1 from app.operacion o where o.org_id = v_org and o.id in (p_anulada, p_correcta) order by o.id for key share;
  select * into v_a from app.operacion o where o.org_id = v_org and o.id = p_anulada;
  if not found then
    raise exception 'Recibo no encontrado.' using errcode = 'P0002';
  end if;
  if v_a.revierte_a is not null or v_a.origen is not null or not exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_a.id) then
    raise exception 'El recibo % no es un recibo anulado: primero hay que anularlo.', app.recibo_texto(v_a.serie, v_a.numero) using errcode = 'P0001';
  end if;
  if p_correcta is null then
    delete from app.correccion c where c.org_id = v_org and c.operacion_id = v_a.id;
    return;
  end if;
  select * into v_c from app.operacion o where o.org_id = v_org and o.id = p_correcta;
  if not found then
    raise exception 'Recibo no encontrado.' using errcode = 'P0002';
  end if;
  if v_c.revierte_a is not null or v_c.origen is not null or exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_c.id) then
    raise exception 'El recibo % no sirve como correcto: está anulado o no es un recibo.', app.recibo_texto(v_c.serie, v_c.numero) using errcode = 'P0001';
  end if;
  if v_c.seq < v_a.seq then
    raise exception 'El recibo % se registró antes que el anulado: no puede ser su corrección.', app.recibo_texto(v_c.serie, v_c.numero) using errcode = 'P0001';
  end if;
  if v_c.sentido <> v_a.sentido then
    raise exception 'Uno es una entrada de dinero y el otro una salida: no se corrigen entre sí.' using errcode = 'P0001';
  end if;
  insert into app.correccion as c (org_id, operacion_id, correcta_id) values (v_org, v_a.id, v_c.id)
  on conflict (org_id, operacion_id) do update set correcta_id = excluded.correcta_id;
end $$;
revoke execute on function public.vincular_correccion(uuid, uuid) from public, anon;
grant execute on function public.vincular_correccion(uuid, uuid) to authenticated;

create function app.correccion_recibo(p_o app.operacion, p_ref date) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', p_o.id, 'recibo', app.recibo_ref(p_o.serie, p_o.numero, p_o.fecha, p_ref), 'fecha', p_o.fecha, 'total', p_o.total, 'moneda', p_o.moneda,
    'persona', (select p.nombre from app.persona p where p.org_id = p_o.org_id and p.id = p_o.persona_id),
    'concepto', (select string_agg(distinct c.nombre, ', ') from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
                 where l.org_id = p_o.org_id and l.operacion_id = p_o.id))
$$;
revoke execute on function app.correccion_recibo(app.operacion, date) from public, anon, authenticated;

-- Los 100 recibos anulados más recientes, su correcto y, si falta, los que podrían serlo: del mismo sentido, registrados después del anulado y
-- entre una semana antes y un mes después de la anulación. Primero los de la misma persona o vehículo.
create function public.correcciones() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'anulado', app.correccion_recibo(o, v_hoy), 'fecha', x.fecha, 'recibo', app.recibo_ref(x.serie, x.numero, x.fecha, v_hoy), 'motivo', x.motivo,
      'correcto', (select app.correccion_recibo(k, v_hoy) || jsonb_build_object('anulado', exists (select 1 from app.operacion z where z.org_id = v_org and z.revierte_a = k.id))
                   from app.correccion c join app.operacion k on k.org_id = c.org_id and k.id = c.correcta_id where c.org_id = v_org and c.operacion_id = o.id),
      'candidatos', (select coalesce(jsonb_agg(app.correccion_recibo(k, v_hoy) order by q.n), '[]') from (
          select y.id, row_number() over (order by (y.vehiculo_id = o.vehiculo_id or y.persona_id = o.persona_id) is true desc, abs(y.seq - x.seq)) as n
          from app.operacion y
          where y.org_id = v_org and y.fecha between x.fecha - 7 and x.fecha + 31 and y.sentido = o.sentido and y.seq > o.seq and y.revierte_a is null and y.origen is null
            and not exists (select 1 from app.operacion z where z.org_id = v_org and z.revierte_a = y.id)
          order by n limit 15) q join app.operacion k on k.org_id = v_org and k.id = q.id
        where not exists (select 1 from app.correccion c join app.operacion w on w.org_id = c.org_id and w.id = c.correcta_id
                          where c.org_id = v_org and c.operacion_id = o.id and not exists (select 1 from app.operacion z where z.org_id = v_org and z.revierte_a = w.id)))
      ) order by x.seq desc), '[]')
    from (select * from app.operacion a where a.org_id = v_org and a.revierte_a is not null and a.origen is null order by a.seq desc limit 100) x
    join app.operacion o on o.org_id = v_org and o.id = x.revierte_a and o.origen is null);
end $$;
revoke execute on function public.correcciones() from public, anon;
grant execute on function public.correcciones() to authenticated;
