-- SEG-02: cada archivo de Excel con datos del sindicato queda en la bitácora: quién lo bajó, cuándo y cuál. Lo registra el servidor antes de entregarlo; sin registro no hay archivo.

create table app.descarga (
  id bigint generated always as identity primary key,
  org_id uuid not null references app.org (id),
  archivo text not null check (char_length(btrim(archivo)) between 1 and 150),
  detalle text check (char_length(btrim(detalle)) between 1 and 200), -- de quién es, si es de una persona
  creado_por uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now()
);
create index descarga_org on app.descarga (org_id);
alter table app.descarga enable row level security;
revoke all on app.descarga from public, anon, authenticated;
create trigger no_borrar before delete on app.descarga for each row execute function app.no_borrar();
select app.auditar_tabla('app.descarga');
comment on table app.descarga is 'bitacora:{"modulo":"Sindicato y usuarios","nombre":"archivo de Excel","registro":["archivo"]}';

create function public.registrar_descarga(p_archivo text, p_detalle text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS'); -- los que descargan
  insert into app.descarga (org_id, archivo, detalle)
  values (app.org_actual(), app.obl_texto(to_jsonb(p_archivo), 'el archivo', 150, true), app.obl_texto(to_jsonb(p_detalle), 'el detalle', 200, false));
end $$;
revoke all on function public.registrar_descarga(text, text) from public, anon;
grant execute on function public.registrar_descarga(text, text) to authenticated;

do $$
declare
  v_def text := pg_get_functiondef('app.bitacora_fila(uuid, text, jsonb, app.audit_log)'::regprocedure);
begin
  if position('case a.accion when ''INSERT'' then ''Creó''' in v_def) = 0 then
    raise exception 'cambió app.bitacora_fila: revisar esta migración';
  end if;
  execute replace(v_def, 'case a.accion when ''INSERT'' then ''Creó''', 'case a.accion when ''INSERT'' then case a.tabla when ''descarga'' then ''Descargó'' else ''Creó'' end');
end $$;
