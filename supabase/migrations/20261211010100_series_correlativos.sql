-- NUM-01: series (HR, AH, MV, EG, IN, TR…) con correlativo sin saltos ni duplicados.
create table app.serie (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  codigo text not null check (codigo ~ '^[A-Z]{2,6}$'),
  nombre text not null,
  ultimo bigint not null default 0 check (ultimo >= 0),
  usada boolean not null default false, -- true cuando ya se emitió algún número
  unique (org_id, codigo),
  unique (org_id, id)
);
alter table app.serie enable row level security;
grant select on app.serie to authenticated;
create policy serie_select on app.serie for select to authenticated
  using (org_id = (select app.org_actual()));

-- El UPDATE toma el bloqueo de fila: en la transacción del llamador, sin saltos bajo concurrencia.
-- Un rollback del llamador devuelve el número (no hay hueco).
create function app.siguiente_numero(p_codigo text) returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_n bigint;
begin
  update app.serie set ultimo = ultimo + 1, usada = true
  where org_id = v_org and codigo = p_codigo
  returning ultimo into v_n;
  if v_n is null then
    raise exception 'serie desconocida: %', p_codigo using errcode = 'P0002';
  end if;
  return v_n;
end $$;
revoke execute on function app.siguiente_numero(text) from public, anon, authenticated;

-- Fija el número inicial (continúa la numeración heredada, MIG-05). Solo ADM.
create function public.configurar_serie(p_codigo text, p_nombre text, p_ultimo bigint) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_actual bigint;
  v_usada boolean;
begin
  perform app.exigir_rol('ADM');
  if p_codigo is null or p_codigo !~ '^[A-Z]{2,6}$' or coalesce(trim(p_nombre), '') = '' or p_ultimo is null or p_ultimo < 0 then
    raise exception 'serie inválida' using errcode = 'P0001';
  end if;
  select s.ultimo, s.usada into v_actual, v_usada from app.serie s
  where s.org_id = v_org and s.codigo = p_codigo for update;
  if not found then
    insert into app.serie (org_id, codigo, nombre, ultimo) values (v_org, p_codigo, p_nombre, p_ultimo);
  else
    if v_usada and p_ultimo < v_actual then
      raise exception 'no se puede bajar el último número de % (% < %)', p_codigo, p_ultimo, v_actual using errcode = 'P0001';
    end if;
    update app.serie set nombre = p_nombre, ultimo = p_ultimo where org_id = v_org and codigo = p_codigo;
  end if;
end $$;
revoke execute on function public.configurar_serie(text, text, bigint) from public, anon;
grant execute on function public.configurar_serie(text, text, bigint) to authenticated;

create view public.v_series with (security_invoker = true) as
  select codigo, nombre, ultimo from app.serie;
revoke all on public.v_series from public, anon, authenticated;
grant select on public.v_series to authenticated;
