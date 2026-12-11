-- AUD-01: bitácora append-only. Vive en `app`; la lectura sale por public.v_bitacora.

create table app.audit_log (
  id bigint generated always as identity primary key,
  -- Sin FK a app.org a propósito: la fila de auditoría de un DELETE sobre org no debe poder bloquearse.
  org_id uuid not null,
  tabla text not null,
  registro_id text,
  accion text not null, -- 'INSERT' | 'UPDATE' | 'DELETE' o una acción propia de un RPC
  actor uuid, -- auth.uid(); null = sistema (migraciones, jobs)
  rol app.rol,
  antes jsonb,
  despues jsonb,
  motivo text,
  created_at timestamptz not null default now()
);
create index audit_log_org_fecha on app.audit_log (org_id, created_at);
create index audit_log_org_tabla on app.audit_log (org_id, tabla);
create index audit_log_org_actor on app.audit_log (org_id, actor);

alter table app.audit_log enable row level security;
grant select on app.audit_log to authenticated; -- sin INSERT/UPDATE/DELETE: solo escriben los triggers

create policy audit_log_select on app.audit_log for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));

-- Inmutabilidad: bloquea también al dueño. postgres/service_role podrían deshabilitar el trigger;
-- la mitigación es la cadena de hash de SEG-02 (fuera de alcance aquí).
create function app.audit_log_inmutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  raise exception 'la bitácora es append-only' using errcode = '42501';
end $$;
revoke execute on function app.audit_log_inmutable() from public, anon;

create trigger audit_log_no_mutar before update or delete on app.audit_log
  for each row execute function app.audit_log_inmutable();
create trigger audit_log_no_truncar before truncate on app.audit_log
  for each statement execute function app.audit_log_inmutable();

-- Trigger genérico para tablas con org_id (app.org usa su propio id). Motivo opcional:
-- los RPC futuros hacen set_config('app.motivo', '...', true) antes de escribir.
create function app.auditar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_antes jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_despues jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  v_fila jsonb := coalesce(v_despues, v_antes);
begin
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, antes, despues, motivo)
  values (
    (case when tg_table_name = 'org' then v_fila ->> 'id' else v_fila ->> 'org_id' end)::uuid,
    tg_table_name, v_fila ->> 'id', tg_op, auth.uid(), app.rol_actual(), v_antes, v_despues,
    nullif(current_setting('app.motivo', true), '')
  );
  return null;
end $$;
revoke execute on function app.auditar() from public, anon;

create trigger auditar after insert or update or delete on app.usuario_rol
  for each row execute function app.auditar();
create trigger auditar after insert or update or delete on app.org
  for each row execute function app.auditar();

create view public.v_bitacora with (security_invoker = true) as
  select id, org_id, tabla, registro_id, accion, actor, rol, antes, despues, motivo, created_at
  from app.audit_log;
revoke all on public.v_bitacora from public, anon, authenticated;
grant select on public.v_bitacora to authenticated;
