-- CTB-08: el número de boleta del depósito. El pase de caja a banco nace solo al cerrar el día, antes de ir al banco;
-- la boleta la anota después la contadora (SIS-145, 22-dic-2026). El traspaso a mano ya la pide como referencia.
create table app.deposito_boleta (
  org_id uuid not null references app.org (id),
  operacion_id uuid primary key,
  boleta text not null,
  anotada_por uuid default auth.uid() references auth.users (id),
  anotada_el timestamptz not null default now(),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
create index deposito_boleta_org on app.deposito_boleta (org_id);
comment on table app.deposito_boleta is 'bitacora:{"modulo":"Bancos","nombre":"Boleta de depósito","registro":["operacion_id"]}';
alter table app.deposito_boleta enable row level security;
revoke all on app.deposito_boleta from public, anon, authenticated;
grant select on app.deposito_boleta to authenticated;
create policy deposito_boleta_select on app.deposito_boleta for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
select app.auditar_tabla('app.deposito_boleta');

-- Los pases vigentes, con su boleta o sin ella.
create view public.v_depositos with (security_invoker = true) as
select o.id as operacion_id, o.fecha, o.serie, o.numero, ko.nombre as caja, kd.nombre as banco, o.total, o.moneda, b.boleta, b.operacion_id is null as pendiente
from app.operacion o
join app.caja ko on ko.org_id = o.org_id and ko.id = o.caja_id
join app.caja kd on kd.org_id = o.org_id and kd.id = o.caja_destino_id
left join app.deposito_boleta b on b.org_id = o.org_id and b.operacion_id = o.id
where o.origen = 'cierre_pase' and o.revierte_a is null and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS')
  and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id);
revoke all on public.v_depositos from public, anon, authenticated;
grant select on public.v_depositos to authenticated;

-- Corregir una boleta mal escrita la reemplaza; la anterior queda en la bitácora. Dos cajas pueden ir en la misma boleta.
create function public.anotar_boleta(p_operacion uuid, p_boleta text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_boleta text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_boleta := app.obl_texto(to_jsonb(p_boleta), 'Boleta', 60, true);
  -- El mismo candado que toma quien anula o mueve el pase.
  perform 1 from app.operacion o where o.org_id = v_org and o.id = p_operacion and o.origen = 'cierre_pase' and o.revierte_a is null for update;
  if not found then
    raise exception 'Pase a banco no encontrado.' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.operacion a where a.org_id = v_org and a.revierte_a = p_operacion) then
    raise exception 'Ese pase se anuló: anota la boleta en el que lo reemplaza.' using errcode = 'P0001', hint = 'recargar';
  end if;
  insert into app.deposito_boleta (org_id, operacion_id, boleta) values (v_org, p_operacion, v_boleta)
  on conflict (operacion_id) do update set boleta = excluded.boleta, anotada_por = excluded.anotada_por, anotada_el = excluded.anotada_el
  where deposito_boleta.boleta <> excluded.boleta;
end $$;
revoke all on function public.anotar_boleta(uuid, text) from public, anon;
grant execute on function public.anotar_boleta(uuid, text) to authenticated;

-- Cambiar la fecha de un pase conserva su boleta: el papel del banco es el mismo.
do $$
declare
  v_def text := pg_get_functiondef('public.cambiar_fecha_pase(uuid,date,text)'::regprocedure);
  v_ancla text := '  insert into app.correccion (org_id, operacion_id, correcta_id) values (v_org, v_o.id, v_id);';
begin
  if (length(v_def) - length(replace(v_def, v_ancla, ''))) / length(v_ancla) <> 1 then
    raise exception 'cambiar_fecha_pase cambió: revisar la migración de la boleta';
  end if;
  execute replace(v_def, v_ancla, v_ancla || '
  insert into app.deposito_boleta (org_id, operacion_id, boleta, anotada_por, anotada_el)
  select b.org_id, v_id, b.boleta, b.anotada_por, b.anotada_el from app.deposito_boleta b where b.org_id = v_org and b.operacion_id = v_o.id;');
end $$;
