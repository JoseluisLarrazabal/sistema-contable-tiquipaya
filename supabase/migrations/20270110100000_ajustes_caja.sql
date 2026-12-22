-- SIS-162 / CTB-08: ajustes de caja. Solo la contadora (CON) autoriza faltantes o sobrantes.
-- Cada ajuste registra motivo, importe, fecha, responsable y queda en bitácora.
-- No se genera automáticamente un gasto o ingreso por diferencias sin causa determinada.
-- El depósito bancario se registra cuando efectivamente se realiza.

create table app.ajuste_caja (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  fecha date not null check (isfinite(fecha)),
  sentido text not null check (sentido in ('faltante', 'sobrante')),
  importe numeric(18, 2) not null check (importe > 0),
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 300
    and motivo !~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]'),
  responsable uuid not null references auth.users (id),
  autorizado_por uuid not null default auth.uid() references auth.users (id),
  deposito_operacion_id uuid,
  created_at timestamptz not null default now(),
  unique (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id),
  foreign key (org_id, deposito_operacion_id) references app.operacion (org_id, id)
);

comment on table app.ajuste_caja is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Ajuste de caja","registro":["caja_id","fecha","sentido"]}';

create trigger inmutable before update or delete on app.ajuste_caja for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.ajuste_caja for each statement execute function app.libro_inmutable();
alter table app.ajuste_caja enable always trigger inmutable;
alter table app.ajuste_caja enable always trigger inmutable_truncar;

select app.auditar_tabla('app.ajuste_caja');

alter table app.ajuste_caja enable row level security;
grant select on app.ajuste_caja to authenticated;
create policy ajuste_caja_select on app.ajuste_caja for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- Registrar un ajuste. Solo la contadora (CON) o el superadministrador (ADM).
create function app.registrar_ajuste_caja(
  p_caja uuid, p_fecha date, p_sentido text, p_importe numeric, p_motivo text
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_rol app.rol;
  v_org uuid;
  v_id uuid;
begin
  v_rol := app.rol_actual();
  v_org := app.org_actual();
  if v_rol not in ('ADM', 'CON') then
    raise exception 'Solo la contadora puede autorizar ajustes de caja.' using errcode = 'P0001';
  end if;
  if p_sentido not in ('faltante', 'sobrante') then
    raise exception 'El sentido del ajuste debe ser faltante o sobrante.' using errcode = 'P0001';
  end if;
  if p_importe is null or p_importe <= 0 then
    raise exception 'El importe del ajuste debe ser mayor que cero.' using errcode = 'P0001';
  end if;
  if p_motivo is null or btrim(p_motivo) = '' or length(btrim(p_motivo)) < 3 or length(p_motivo) > 300 then
    raise exception 'El motivo del ajuste es obligatorio (entre 3 y 300 caracteres).' using errcode = 'P0001';
  end if;
  insert into app.ajuste_caja (org_id, caja_id, fecha, sentido, importe, motivo, responsable, autorizado_por)
    values (v_org, p_caja, p_fecha, p_sentido, p_importe, btrim(p_motivo), auth.uid(), auth.uid())
    returning id into v_id;
  return v_id;
end $$;

revoke execute on function app.registrar_ajuste_caja(uuid, date, text, numeric, text) from public, anon;
grant execute on function app.registrar_ajuste_caja(uuid, date, text, numeric, text) to authenticated;

-- Registrar el depósito bancario real asociado a un ajuste. Solo la contadora.
create function app.registrar_deposito_ajuste(p_ajuste uuid, p_operacion uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_rol app.rol;
  v_org uuid;
begin
  v_rol := app.rol_actual();
  v_org := app.org_actual();
  if v_rol not in ('ADM', 'CON') then
    raise exception 'Solo la contadora puede registrar el depósito del ajuste.' using errcode = 'P0001';
  end if;
  update app.ajuste_caja
     set deposito_operacion_id = p_operacion
   where org_id = v_org and id = p_ajuste and deposito_operacion_id is null;
  if not found then
    raise exception 'El ajuste no existe o ya tiene un depósito registrado.' using errcode = 'P0001';
  end if;
end $$;

revoke execute on function app.registrar_deposito_ajuste(uuid, uuid) from public, anon;
grant execute on function app.registrar_deposito_ajuste(uuid, uuid) to authenticated;

-- Vista de lectura para la pantalla.
create or replace view public.v_ajustes_caja with (security_invoker = true) as
  select a.id, a.org_id, a.caja_id, c.nombre as caja_nombre, c.moneda, a.fecha, a.sentido, a.importe,
         a.motivo, a.responsable, a.autorizado_por, a.deposito_operacion_id, a.created_at
    from app.ajuste_caja a join app.caja c on c.org_id = a.org_id and c.id = a.caja_id;
revoke all on public.v_ajustes_caja from public, anon, authenticated;
grant select on public.v_ajustes_caja to authenticated;
