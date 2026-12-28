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
  autorizado_por uuid, -- quién autorizó (p. ej. aprobación de un ADM); lo fija el RPC con app.fijar_contexto_auditoria
  created_at timestamptz not null default now()
);
create index audit_log_org_tabla_fecha on app.audit_log (org_id, tabla, created_at);
create index audit_log_org_actor_fecha on app.audit_log (org_id, actor, created_at);
create index audit_log_tabla_registro on app.audit_log (tabla, registro_id);

alter table app.audit_log enable row level security;
grant select on app.audit_log to authenticated; -- sin INSERT/UPDATE/DELETE: solo escriben los triggers

-- ADM ve todo lo de su org. CON ve lo de su org salvo las tablas listadas: las tablas cuya RLS propia
-- es más estricta que CON, o que guardan datos personales, se agregan a esa lista (si no, v_bitacora
-- filtraría por antes/despues lo que la RLS de la tabla le niega). AUX no ve nada.
create policy audit_log_select on app.audit_log for select to authenticated
  using (
    org_id = (select app.org_actual())
    and (
      (select app.rol_actual()) = 'ADM'
      or ((select app.rol_actual()) = 'CON' and tabla not in ('usuario_rol'))
    )
  );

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
-- ALWAYS: session_replication_role = replica (que postgres puede fijar) no debe desactivarlos.
alter table app.audit_log enable always trigger audit_log_no_mutar;
alter table app.audit_log enable always trigger audit_log_no_truncar;

-- Trigger genérico. TG_ARGV[0] = nombre de la columna de org de la tabla (app.org usa 'id').
-- Contexto opcional por transacción: app.fijar_contexto_auditoria (motivo, autorizado_por).
-- Tablas calientes/masivas (asiento_linea, cargas de migración): usar triggers por sentencia con
-- tablas de transición cuando lleguen, no este trigger por fila.
create function app.auditar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_col text := tg_argv[0];
  v_antes jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_despues jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  v_fila jsonb := coalesce(v_despues, v_antes);
  v_rol app.rol;
begin
  if tg_op = 'UPDATE' and (v_antes ->> v_col) is distinct from (v_despues ->> v_col) then
    raise exception 'no se puede cambiar de organización' using errcode = '42501';
  end if;
  -- Autocambio de membresía: rol_actual() ya refleja el estado posterior (o null si se desactivó);
  -- se registra el rol con el que actuó, el anterior.
  if tg_table_name = 'usuario_rol' and tg_op in ('UPDATE', 'DELETE')
     and (v_antes ->> 'user_id')::uuid = auth.uid() then
    v_rol := (v_antes ->> 'rol')::app.rol;
  else
    v_rol := app.rol_actual();
  end if;
  insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, antes, despues, motivo, autorizado_por)
  values (
    (v_fila ->> v_col)::uuid, tg_table_name, v_fila ->> 'id', tg_op, auth.uid(), v_rol, v_antes, v_despues,
    nullif(current_setting('app.motivo', true), ''),
    nullif(current_setting('app.autorizado_por', true), '')::uuid
  );
  return null;
end $$;
revoke execute on function app.auditar() from public, anon, authenticated;

-- Engancha la auditoría a una tabla: fila INSERT/DELETE, fila UPDATE solo si algo cambió, y bloqueo de
-- TRUNCATE. Todo ENABLE ALWAYS para que session_replication_role = replica no lo salte.
create function app.auditar_tabla(p_tabla regclass, p_col_org text default 'org_id') returns void
language plpgsql set search_path = ''
as $$
begin
  if not exists (select 1 from pg_trigger where tgrelid = p_tabla and tgname = 'auditar_ins_del') then
    execute format(
      'create trigger auditar_ins_del after insert or delete on %s for each row execute function app.auditar(%L)',
      p_tabla, p_col_org);
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = p_tabla and tgname = 'auditar_upd') then
    execute format(
      'create trigger auditar_upd after update on %s for each row when (old.* is distinct from new.*) execute function app.auditar(%L)',
      p_tabla, p_col_org);
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = p_tabla and tgname = 'auditar_no_truncar') then
    execute format(
      'create trigger auditar_no_truncar before truncate on %s for each statement execute function app.audit_log_inmutable()',
      p_tabla);
  end if;
  execute format('alter table %s enable always trigger auditar_ins_del', p_tabla);
  execute format('alter table %s enable always trigger auditar_upd', p_tabla);
  execute format('alter table %s enable always trigger auditar_no_truncar', p_tabla);
end $$;
revoke execute on function app.auditar_tabla(regclass, text) from public, anon, authenticated;

select app.auditar_tabla('app.org', 'id');
select app.auditar_tabla('app.usuario_rol');
select app.auditar_tabla('app.gestion');
select app.auditar_tabla('app.periodo');
select app.auditar_tabla('app.parametro_gestion');
select app.auditar_tabla('app.serie');

-- Los RPC llaman esto antes de escribir. set_config(..., true) = local a la transacción: con
-- conexiones en pool, un valor de sesión se filtraría al siguiente cliente.
create function app.fijar_contexto_auditoria(p_motivo text, p_autorizado_por uuid default null) returns void
language sql set search_path = ''
as $$
  select set_config('app.motivo', coalesce(p_motivo, ''), true),
         set_config('app.autorizado_por', coalesce(p_autorizado_por::text, ''), true);
$$;
revoke execute on function app.fijar_contexto_auditoria(text, uuid) from public, anon, authenticated;

create view public.v_bitacora with (security_invoker = true) as
  select id, org_id, tabla, registro_id, accion, actor, rol, antes, despues, motivo, autorizado_por, created_at
  from app.audit_log;
revoke all on public.v_bitacora from public, anon, authenticated;
grant select on public.v_bitacora to authenticated;
