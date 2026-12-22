-- SIS-166 / FON-01: Bolsa Común como sexto fondo y traspasos entre fondos.
-- La Bolsa Común se crea como un centro_costo más (código BOLSA_COMUN) mediante la UI existente.
-- Los traspasos entre fondos no generan ingresos adicionales: solo mueven saldo entre centros de costo.

create table app.traspaso_fondo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  fondo_origen_id uuid not null,
  fondo_destino_id uuid not null,
  fecha date not null check (isfinite(fecha)),
  importe numeric(18, 2) not null check (importe > 0),
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 300),
  autorizado_por uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  check (fondo_origen_id <> fondo_destino_id),
  unique (org_id, id),
  foreign key (org_id, fondo_origen_id) references app.centro_costo (org_id, id),
  foreign key (org_id, fondo_destino_id) references app.centro_costo (org_id, id)
);

comment on table app.traspaso_fondo is 'bitacora:{"modulo":"Fondos","nombre":"Traspaso entre fondos","registro":["fondo_origen_id","fondo_destino_id","fecha"]}';

create trigger inmutable before update or delete on app.traspaso_fondo for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.traspaso_fondo for each statement execute function app.libro_inmutable();
alter table app.traspaso_fondo enable always trigger inmutable;
alter table app.traspaso_fondo enable always trigger inmutable_truncar;

select app.auditar_tabla('app.traspaso_fondo');

alter table app.traspaso_fondo enable row level security;
grant select on app.traspaso_fondo to authenticated;
create policy traspaso_fondo_select on app.traspaso_fondo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

create function public.registrar_traspaso_fondo(
  p_fondo_origen uuid, p_fondo_destino uuid, p_fecha date, p_importe numeric, p_motivo text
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
    raise exception 'Solo la contadora puede registrar traspasos entre fondos.' using errcode = 'P0001';
  end if;
  v_org := app.org_actual();
  if p_fondo_origen = p_fondo_destino then
    raise exception 'El fondo de origen y el de destino deben ser distintos.' using errcode = 'P0001';
  end if;
  if p_importe is null or p_importe <= 0 then
    raise exception 'El importe del traspaso debe ser mayor que cero.' using errcode = 'P0001';
  end if;
  if p_motivo is null or btrim(p_motivo) = '' or length(btrim(p_motivo)) < 3 or length(p_motivo) > 300 then
    raise exception 'El motivo del traspaso es obligatorio (entre 3 y 300 caracteres).' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.id = p_fondo_origen) then
    raise exception 'Fondo de origen no encontrado.' using errcode = 'P0002';
  end if;
  if not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.id = p_fondo_destino) then
    raise exception 'Fondo de destino no encontrado.' using errcode = 'P0002';
  end if;
  insert into app.traspaso_fondo (org_id, fondo_origen_id, fondo_destino_id, fecha, importe, motivo, autorizado_por)
    values (v_org, p_fondo_origen, p_fondo_destino, p_fecha, p_importe, btrim(p_motivo), auth.uid())
    returning id into v_id;
  return v_id;
end $$;

revoke execute on function public.registrar_traspaso_fondo(uuid, uuid, date, numeric, text) from public, anon;
grant execute on function public.registrar_traspaso_fondo(uuid, uuid, date, numeric, text) to authenticated;

create or replace view public.v_traspasos_fondo with (security_invoker = true) as
  select t.id, t.org_id, t.fondo_origen_id, o.nombre as origen_nombre,
         t.fondo_destino_id, d.nombre as destino_nombre, t.fecha, t.importe, t.motivo, t.created_at
    from app.traspaso_fondo t
    join app.centro_costo o on o.org_id = t.org_id and o.id = t.fondo_origen_id
    join app.centro_costo d on d.org_id = t.org_id and d.id = t.fondo_destino_id;
revoke all on public.v_traspasos_fondo from public, anon, authenticated;
grant select on public.v_traspasos_fondo to authenticated;
