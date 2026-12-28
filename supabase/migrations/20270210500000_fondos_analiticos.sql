-- El traspaso entre fondos es analítico, no un movimiento contable (CTO, 28-dic-2026; docs/plan-fondos-analiticos.md). Reemplaza a FON-01:
-- sin asiento y sin cuenta. No toca el libro, las cajas, los bancos ni los reportes; solo cambia el saldo de cada fondo.

-- En producción no había ninguno (comprobado el 28-dic). Si hubiera, esta migración los borraría: se detiene.
do $$
begin
  lock table app.traspaso_fondo in access exclusive mode;
  if exists (select 1 from app.traspaso_fondo) then
    raise exception 'hay traspasos entre fondos registrados: esta migración los borraría';
  end if;
end $$;

create function pg_temp.parchar_fondos(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de fondos analíticos («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- fuera lo del asiento
drop view public.v_traspasos_fondo;
drop function public.registrar_traspaso_fondo(text, jsonb);
drop table app.traspaso_fondo;
drop function public.guardar_cuenta_traspaso_fondo(text);

select pg_temp.parchar_fondos('app.cuentas_usos(uuid,text)',
  '(o.traspaso_fondo_debe, ''los traspasos entre fondos''), (o.traspaso_fondo_haber, ''los traspasos entre fondos''),', '');
select pg_temp.parchar_fondos('app.cuenta_codigo_fijo(uuid,text)', 'o.traspaso_fondo_debe, o.traspaso_fondo_haber, ', '');

drop view public.v_ajustes;
alter table app.org drop constraint org_traspaso_fondo_cuentas, drop column traspaso_fondo_debe, drop column traspaso_fondo_haber;
create view public.v_ajustes with (security_invoker = true) as select imprimir_hoja_ruta, delegado_hojas, delegado_ahorro from app.org;
revoke all on public.v_ajustes from public, anon, authenticated;
grant select on public.v_ajustes to authenticated;

-- ---------------------------------------------------------------- el traspaso
create table app.traspaso_fondo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  numero int not null check (numero > 0),
  clave text not null,
  fecha date not null check (isfinite(fecha)),
  desde_id uuid not null,
  hacia_id uuid not null check (hacia_id <> desde_id),
  desde_nombre text not null, -- como se llamaban ese día: la constancia reimpresa dice lo mismo que la firmada
  hacia_nombre text not null,
  importe numeric(18, 2) not null check (importe > 0),
  motivo text not null,
  creado_por uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulado_en timestamptz,
  anulado_por uuid references auth.users (id),
  anulado_motivo text check (btrim(anulado_motivo) <> '' and length(anulado_motivo) <= 300),
  check (num_nulls(anulado_en, anulado_por, anulado_motivo) in (0, 3)),
  unique (org_id, numero),
  unique (org_id, clave),
  foreign key (org_id, desde_id) references app.centro_costo (org_id, id),
  foreign key (org_id, hacia_id) references app.centro_costo (org_id, id)
);
alter table app.traspaso_fondo enable row level security;
revoke all on app.traspaso_fondo from public, anon, authenticated;
grant select on app.traspaso_fondo to authenticated;
create policy traspaso_fondo_select on app.traspaso_fondo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));

-- No se edita ni se borra: el único cambio posible es anular, una vez.
create function app.traspaso_fondo_solo_anular() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if old.anulado_en is null and new.anulado_en is not null
       and to_jsonb(new) - '{anulado_en,anulado_por,anulado_motivo}'::text[] = to_jsonb(old) - '{anulado_en,anulado_por,anulado_motivo}'::text[] then
      return new;
    end if;
  end if;
  raise exception 'un traspaso entre fondos no se cambia ni se borra: solo se anula, una vez' using errcode = 'P0001';
end $$;
revoke all on function app.traspaso_fondo_solo_anular() from public, anon, authenticated;
create trigger inmutable before update or delete on app.traspaso_fondo for each row execute function app.traspaso_fondo_solo_anular();
create trigger inmutable_truncar before truncate on app.traspaso_fondo for each statement execute function app.libro_inmutable();
alter table app.traspaso_fondo enable always trigger inmutable;
alter table app.traspaso_fondo enable always trigger inmutable_truncar;
comment on table app.traspaso_fondo is 'bitacora:{"modulo":"Contabilidad","nombre":"Traspaso entre fondos","registro":["desde_id","hacia_id"]}';
select app.auditar_tabla('app.traspaso_fondo');
-- Sin esto la bitácora diría «Anulado por: otro registro».
select pg_temp.parchar_fondos('app.bitacora_nombre(uuid,text,text)', 'when ''user_id'' then',
  'when ''anulado_por'' then (select u.email::text from auth.users u where u.id = v_id)
    when ''user_id'' then');

create view public.v_traspasos_fondo with (security_invoker = true) as
select t.id, t.numero, t.fecha, d.codigo as desde, t.desde_nombre, h.codigo as hacia, t.hacia_nombre, t.importe, t.motivo,
  t.anulado_en is not null as anulado, t.anulado_motivo
from app.traspaso_fondo t
join app.centro_costo d on d.org_id = t.org_id and d.id = t.desde_id
join app.centro_costo h on h.org_id = t.org_id and h.id = t.hacia_id;
revoke all on public.v_traspasos_fondo from public, anon, authenticated;
grant select on public.v_traspasos_fondo to authenticated;

-- {desde, hacia, importe, fecha, motivo}. Repetir la misma clave devuelve lo ya registrado, aunque después cambie el nombre de un fondo o se cierre el mes;
-- «anulado» avisa a la pantalla que ya no cuenta.
create function public.registrar_traspaso_fondo(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_d app.centro_costo;
  v_h app.centro_costo;
  v_f app.centro_costo;
  v_importe numeric;
  v_fecha date;
  v_motivo text;
  v_prev record;
  v_id uuid;
  v_numero int;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or p_clave = '' or length(p_clave) > 70 then
    raise exception 'clave de idempotencia requerida (hasta 70 caracteres)' using errcode = 'P0001';
  end if;
  perform app.obl_claves(p_datos, array['desde', 'hacia', 'importe', 'fecha', 'motivo'], 'el traspaso');
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 or v_importe > 999999999.99 then
    raise exception 'el importe tiene que ser mayor que cero y menor que mil millones' using errcode = 'P0001';
  end if;
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'fecha');
  if v_fecha is null or v_fecha > app.hoy(v_org) then
    raise exception 'la fecha del traspaso es de hoy o anterior' using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'motivo', 200, true);
  -- Uno a la vez por sindicato: la clave repetida se ve y el número no se repite ni salta.
  perform pg_advisory_xact_lock(hashtextextended('traspaso_fondo:' || v_org::text, 0));
  select t.id, t.numero, t.creado_por, t.fecha, t.importe, t.motivo, t.anulado_en, d.codigo as desde, h.codigo as hacia into v_prev
  from app.traspaso_fondo t
  join app.centro_costo d on d.org_id = t.org_id and d.id = t.desde_id
  join app.centro_costo h on h.org_id = t.org_id and h.id = t.hacia_id
  where t.org_id = v_org and t.clave = p_clave;
  if found then
    if (v_prev.creado_por, v_prev.desde, v_prev.hacia, v_prev.importe, v_prev.fecha, v_prev.motivo)
       is distinct from (auth.uid(), p_datos ->> 'desde', p_datos ->> 'hacia', v_importe, v_fecha, v_motivo) then
      raise exception 'el envío anterior sí quedó registrado, con el traspaso N.º %: recarga la página y revísalo antes de registrar otro', v_prev.numero
        using errcode = 'P0001', hint = 'recargar';
    end if;
    return jsonb_build_object('id', v_prev.id, 'numero', v_prev.numero, 'anulado', v_prev.anulado_en is not null);
  end if;
  select * into v_d from app.centro_costo f where f.org_id = v_org and f.codigo = p_datos ->> 'desde' for share;
  select * into v_h from app.centro_costo f where f.org_id = v_org and f.codigo = p_datos ->> 'hacia' for share;
  if v_d.id is null or v_h.id is null then
    raise exception 'elige el fondo del que sale y el fondo al que va' using errcode = 'P0001';
  end if;
  if v_d.id = v_h.id then
    raise exception 'el fondo del que sale y el fondo al que va tienen que ser distintos' using errcode = 'P0001';
  end if;
  foreach v_f in array array[v_d, v_h] loop
    if v_fecha not between v_f.vigente_desde and coalesce(v_f.vigente_hasta, 'infinity') then
      raise exception 'el fondo % no está vigente al %', v_f.codigo, v_fecha using errcode = 'P0001';
    end if;
  end loop;
  perform app.exigir_periodo_abierto(v_org, v_fecha);
  select coalesce(max(t.numero), 0) + 1 into v_numero from app.traspaso_fondo t where t.org_id = v_org;
  insert into app.traspaso_fondo (org_id, numero, clave, fecha, desde_id, hacia_id, desde_nombre, hacia_nombre, importe, motivo)
  values (v_org, v_numero, p_clave, v_fecha, v_d.id, v_h.id, v_d.nombre, v_h.nombre, v_importe, v_motivo)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'numero', v_numero, 'anulado', false);
end $$;
revoke all on function public.registrar_traspaso_fondo(text, jsonb) from public, anon;
grant execute on function public.registrar_traspaso_fondo(text, jsonb) to authenticated;

-- El mes abierto que se exige es el de hoy, como al anular un asiento manual: un error se corrige aunque su mes ya esté cerrado.
create function public.anular_traspaso_fondo(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_t app.traspaso_fondo;
  v_motivo text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'motivo', 300, true);
  if length(v_motivo) < 5 then
    raise exception 'el motivo debe explicar la anulación (mínimo 5 caracteres)' using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, app.hoy(v_org));
  -- Con el bloqueo de la fila, de dos anulaciones a la vez la segunda ya la ve anulada.
  select * into v_t from app.traspaso_fondo t where t.org_id = v_org and t.id = p_id for update;
  if not found then
    raise exception 'traspaso no encontrado' using errcode = 'P0002';
  end if;
  if v_t.anulado_en is not null then
    raise exception 'el traspaso N.º % ya está anulado', v_t.numero using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.traspaso_fondo set anulado_en = now(), anulado_por = auth.uid(), anulado_motivo = v_motivo where id = v_t.id;
end $$;
revoke all on function public.anular_traspaso_fondo(uuid, text) from public, anon;
grant execute on function public.anular_traspaso_fondo(uuid, text) to authenticated;

-- Saldo de cada fondo: lo cobrado menos lo gastado («Resultado por fondo» del informe de movimientos: dinero, no devengado),
-- más lo recibido y menos lo entregado en traspasos vigentes.
-- shortcut: calcula el informe de cada gestión en cada visita; con muchos años, guardar el saldo al cierre de cada gestión.
create function public.fondos_saldo() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  return (
    with movs as (
      -- Por gestión: el informe admite hasta 366 días.
      select x.f ->> 'codigo' as codigo, (x.f ->> 'resultado')::numeric as bs
      from generate_series((select extract(year from min(a.fecha))::int from app.asiento a where a.org_id = v_org), extract(year from v_hoy)::int) g (anio)
      cross join lateral jsonb_array_elements(public.informe_bases(make_date(g.anio, 1, 1), least(make_date(g.anio, 12, 31), v_hoy)) -> 'fondos') x (f)
      union all
      select c.codigo, v.bs
      from app.traspaso_fondo t
      cross join lateral (values (t.desde_id, -t.importe), (t.hacia_id, t.importe)) v (fondo_id, bs)
      join app.centro_costo c on c.org_id = v_org and c.id = v.fondo_id
      where t.org_id = v_org and t.anulado_en is null),
    s as (select movs.codigo, sum(movs.bs) as bs from movs group by movs.codigo),
    f as (
      select c.codigo, c.nombre, v_hoy between c.vigente_desde and coalesce(c.vigente_hasta, 'infinity') as activo, coalesce(s.bs, 0) as saldo
      from app.centro_costo c left join s on s.codigo = c.codigo
      where c.org_id = v_org)
    select jsonb_build_object(
      'fondos', coalesce((select jsonb_agg(to_jsonb(f) order by f.codigo collate "C") from f where f.activo or f.saldo <> 0), '[]'::jsonb),
      'sin_fondo', coalesce((select s.bs from s where s.codigo is null), 0)));
end $$;
revoke all on function public.fondos_saldo() from public, anon;
grant execute on function public.fondos_saldo() to authenticated;

drop function pg_temp.parchar_fondos(regprocedure, text, text);
