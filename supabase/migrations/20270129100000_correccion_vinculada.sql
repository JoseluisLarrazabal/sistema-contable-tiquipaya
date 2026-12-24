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

-- p_recibo: el número del correcto como sale impreso («HR 000123»); vacío quita el vínculo.
create function public.vincular_correccion(p_anulada uuid, p_recibo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_partes text[] := regexp_match(upper(btrim(p_recibo)), '^([A-Z]{2,6})[ -]*([0-9]{1,12})$');
  v_id uuid;
  v_a app.operacion;
  v_c app.operacion;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_a from app.operacion o where o.org_id = v_org and o.id = p_anulada;
  if not found then
    raise exception 'Recibo no encontrado.' using errcode = 'P0002';
  end if;
  if v_a.revierte_a is not null or v_a.origen is not null or not exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_a.id) then
    raise exception 'El recibo % no es un recibo anulado: primero hay que anularlo.', app.recibo_texto(v_a.serie, v_a.numero) using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_recibo), '') = '' then
    delete from app.correccion c where c.org_id = v_org and c.operacion_id = v_a.id;
    return;
  end if;
  if v_partes is null then
    raise exception 'Escribe el recibo con sus letras y su número, como sale impreso: HR 000123.' using errcode = 'P0001';
  end if;
  -- La numeración empieza de nuevo cada año: vale el más reciente con ese número.
  select o.id into v_id from app.operacion o where o.org_id = v_org and o.serie = v_partes[1] and o.numero = v_partes[2]::bigint order by o.seq desc limit 1;
  if not found then
    raise exception 'No hay un recibo %.', app.recibo_texto(v_partes[1], v_partes[2]::bigint) using errcode = 'P0001';
  end if;
  -- anular_recibos lo bloquea para cambiarlo: así no se anula entre la comprobación y el guardado.
  select * into v_c from app.operacion o where o.org_id = v_org and o.id = v_id for key share;
  if v_c.revierte_a is not null or v_c.origen is not null or exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_c.id) then
    raise exception 'El recibo % no sirve como correcto: está anulado, es una anulación o lo hizo el sistema.', app.recibo_texto(v_c.serie, v_c.numero) using errcode = 'P0001';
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
revoke execute on function public.vincular_correccion(uuid, text) from public, anon;
grant execute on function public.vincular_correccion(uuid, text) to authenticated;

create function app.correccion_recibo(p_o app.operacion, p_ref date) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', p_o.id, 'recibo', app.recibo_ref(p_o.serie, p_o.numero, p_o.fecha, p_ref), 'fecha', p_o.fecha, 'total', p_o.total, 'moneda', p_o.moneda,
    'anulado', exists (select 1 from app.operacion z where z.org_id = p_o.org_id and z.revierte_a = p_o.id),
    'concepto', (select string_agg(distinct c.nombre, ', ') from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
                 where l.org_id = p_o.org_id and l.operacion_id = p_o.id),
    'semanas', (select string_agg(distinct x.semana || '/' || x.gestion, ', ') from (
                  select l.semana, l.gestion from app.operacion_linea l where l.org_id = p_o.org_id and l.operacion_id = p_o.id and l.semana is not null
                  union select k.semana, k.gestion from app.kardex_cobro k where k.org_id = p_o.org_id and k.operacion_id = p_o.id and k.semana is not null) x),
    'placa', (select v.placa from app.vehiculo_placa v where v.org_id = p_o.org_id and v.vehiculo_id = p_o.vehiculo_id and v.vigente_desde <= p_o.fecha
              order by v.vigente_desde desc limit 1),
    'persona', coalesce((select p.nombre from app.persona p where p.org_id = p_o.org_id and p.id = p_o.persona_id), d.beneficiario),
    'glosa', d.glosa)
  from (select 1) uno left join app.operacion_detalle d on d.org_id = p_o.org_id and d.operacion_id = p_o.id
$$;
revoke execute on function app.correccion_recibo(app.operacion, date) from public, anon, authenticated;

-- Los 100 recibos anulados más recientes y su correcto. Las anulaciones de aperturas y ajustes de arqueo no son correcciones de un recibo.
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
      'original', app.correccion_recibo(o, v_hoy), 'fecha', x.fecha, 'recibo', app.recibo_ref(x.serie, x.numero, x.fecha, v_hoy), 'motivo', x.motivo,
      'correcto', (select app.correccion_recibo(k, v_hoy) from app.correccion c join app.operacion k on k.org_id = c.org_id and k.id = c.correcta_id
                   where c.org_id = v_org and c.operacion_id = o.id)) order by x.seq desc), '[]')
    from (select a.* from app.operacion a join app.operacion r on r.org_id = a.org_id and r.id = a.revierte_a and r.origen is null
          where a.org_id = v_org order by a.seq desc limit 100) x
    join app.operacion o on o.org_id = v_org and o.id = x.revierte_a);
end $$;
revoke execute on function public.correcciones() from public, anon;
grant execute on function public.correcciones() to authenticated;
