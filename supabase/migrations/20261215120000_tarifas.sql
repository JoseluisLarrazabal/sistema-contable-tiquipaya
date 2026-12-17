-- CAT-01 (base): tarifas por concepto con vigencia. Los precios viven en la base, nunca en el código.
-- Una tarifa nueva no modifica operaciones pasadas: operacion_linea guarda el precio aplicado.
create table app.tarifa (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  concepto_id uuid not null,
  precio numeric(18, 2) not null check (precio > 0 and precio <= 9999999999999999.99),
  moneda text not null check (moneda in ('BOB', 'USD')),
  vigente_desde date not null check (isfinite(vigente_desde)),
  vigente_hasta date check (vigente_hasta is null or isfinite(vigente_hasta)),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, id),
  foreign key (org_id, concepto_id) references app.concepto (org_id, id),
  check (vigente_hasta is null or vigente_hasta >= vigente_desde),
  constraint tarifa_sin_solape exclude using gist (
    org_id extensions.gist_uuid_ops with =,
    concepto_id extensions.gist_uuid_ops with =,
    moneda with =,
    daterange(vigente_desde, vigente_hasta, '[]') with &&
  )
);
create index tarifa_concepto_vigencia on app.tarifa (org_id, concepto_id, vigente_desde desc);

select app.auditar_tabla('app.tarifa');

alter table app.tarifa enable row level security;
grant select on app.tarifa to authenticated;
create policy tarifa_select on app.tarifa for select to authenticated
  using (org_id = (select app.org_actual()));

-- Crea una tarifa. No se edita: una corrección se registra cerrando la vigencia o creando otra versión.
create function public.guardar_tarifa(
  p_concepto text, p_precio numeric, p_moneda text, p_vigente_desde date, p_vigente_hasta date default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_concepto uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_precio is null or p_precio <= 0 or p_precio > 9999999999999999.99
     or p_moneda is null or p_moneda not in ('BOB', 'USD')
     or p_vigente_desde is null or not isfinite(p_vigente_desde)
     or (p_vigente_hasta is not null and (not isfinite(p_vigente_hasta) or p_vigente_hasta < p_vigente_desde)) then
    raise exception 'tarifa inválida: precio, moneda y vigencia requeridos' using errcode = 'P0001';
  end if;
  select c.id into v_concepto from app.concepto c where c.org_id = v_org and c.codigo = p_concepto for share;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;
  insert into app.tarifa (org_id, concepto_id, precio, moneda, vigente_desde, vigente_hasta)
  values (v_org, v_concepto, p_precio, p_moneda, p_vigente_desde, p_vigente_hasta)
  returning id into v_id;
  return v_id;
exception
  when exclusion_violation then
    raise exception 'la tarifa se solapa con otra vigencia del concepto %', p_concepto using errcode = 'P0001';
end $$;
revoke execute on function public.guardar_tarifa(text, numeric, text, date, date) from public, anon;
grant execute on function public.guardar_tarifa(text, numeric, text, date, date) to authenticated;

create view public.v_tarifas with (security_invoker = true) as
  select t.id, c.codigo as concepto, t.precio, t.moneda, t.vigente_desde, t.vigente_hasta, t.created_at
  from app.tarifa t join app.concepto c on c.org_id = t.org_id and c.id = t.concepto_id;
revoke all on public.v_tarifas from public, anon, authenticated;
grant select on public.v_tarifas to authenticated;
