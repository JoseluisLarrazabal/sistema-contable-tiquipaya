-- SIS-161 / ARQ-07: arqueo por responsable. Cada persona que maneja efectivo tiene su control de caja.
-- La auxiliar entrega el efectivo a la contadora mediante una constancia firmada; la contadora hace el cierre general.
-- Trazabilidad de cada entrega para evitar duplicar el efectivo.

create table app.entrega_efectivo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  responsable_id uuid not null references auth.users (id),
  receptor_id uuid not null references auth.users (id),
  fecha date not null check (isfinite(fecha)),
  importe numeric(18, 2) not null check (importe > 0),
  constancia text not null check (btrim(constancia) <> '' and length(constancia) <= 300),
  created_at timestamptz not null default now(),
  unique (org_id, id)
);

comment on table app.entrega_efectivo is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Entrega de efectivo con constancia","registro":["responsable_id","receptor_id","fecha"]}';

create trigger inmutable before update or delete on app.entrega_efectivo for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.entrega_efectivo for each statement execute function app.libro_inmutable();
alter table app.entrega_efectivo enable always trigger inmutable;
alter table app.entrega_efectivo enable always trigger inmutable_truncar;

select app.auditar_tabla('app.entrega_efectivo');

alter table app.entrega_efectivo enable row level security;
grant select on app.entrega_efectivo to authenticated;
create policy entrega_efectivo_select on app.entrega_efectivo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

create function public.registrar_entrega_efectivo(
  p_responsable uuid, p_receptor uuid, p_fecha date, p_importe numeric, p_constancia text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_rol app.rol;
  v_org uuid;
  v_id uuid;
begin
  v_rol := app.rol_actual();
  if v_rol not in ('ADM', 'CON') then
    raise exception 'Solo la contadora puede registrar la entrega de efectivo.' using errcode = 'P0001';
  end if;
  v_org := app.org_actual();
  if p_importe is null or p_importe <= 0 then
    raise exception 'El importe de la entrega debe ser mayor que cero.' using errcode = 'P0001';
  end if;
  if p_constancia is null or btrim(p_constancia) = '' or length(p_constancia) > 300 then
    raise exception 'La constancia firmada es obligatoria (hasta 300 caracteres).' using errcode = 'P0001';
  end if;
  insert into app.entrega_efectivo (org_id, responsable_id, receptor_id, fecha, importe, constancia)
    values (v_org, p_responsable, p_receptor, p_fecha, p_importe, btrim(p_constancia))
    returning id into v_id;
  return v_id;
end $$;

revoke execute on function public.registrar_entrega_efectivo(uuid, uuid, date, numeric, text) from public, anon;
grant execute on function public.registrar_entrega_efectivo(uuid, uuid, date, numeric, text) to authenticated;

create or replace view public.v_entregas_efectivo with (security_invoker = true) as
  select e.id, e.org_id, e.responsable_id, e.receptor_id, e.fecha, e.importe, e.constancia, e.created_at
    from app.entrega_efectivo e;
revoke all on public.v_entregas_efectivo from public, anon, authenticated;
grant select on public.v_entregas_efectivo to authenticated;
