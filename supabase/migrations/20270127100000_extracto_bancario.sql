-- BAN-02: movimientos del extracto bancario (docs/backlog.md, fila BAN-02).
-- Guarda lo que dice el extracto del banco para compararlo después con el sistema. No mueve dinero, no crea asientos y no cambia
-- ningún saldo: el «lado banco» del libro sigue siendo app.caja_movimiento. El extracto es una fuente aparte, de solo lectura.
-- Un movimiento mal cargado se anula con motivo; no se borra.

-- ---------------------------------------------------------------- tablas
-- Cada carga (un archivo o una tanda escrita a mano) deja una fila con la huella de lo que trajo. Cargar dos veces el mismo archivo
-- no repite nada: se dice cuántas filas ya estaban. La huella no es única: volver a cargarlo recupera lo que se anuló por error.
create table app.extracto_envio (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  origen text not null check (btrim(origen) <> '' and char_length(btrim(origen)) <= 120),
  huella text not null check (huella ~ '^[0-9a-f]{32}$'),
  filas int not null check (filas >= 0),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  unique (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id)
);

-- Los movimientos del extracto. El importe va con signo: positivo entra al banco, negativo sale. El saldo es el que trae el
-- extracto, para poder comparar después; puede no venir.
create table app.extracto_mov (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  envio_id uuid not null,
  fila int not null check (fila >= 1),
  fecha date not null check (isfinite(fecha)),
  descripcion text not null check (btrim(descripcion) <> '' and char_length(btrim(descripcion)) <= 200),
  numero_operacion text check (numero_operacion is null or (btrim(numero_operacion) <> '' and char_length(btrim(numero_operacion)) <= 60)),
  importe numeric(18, 2) not null check (importe <> 0 and abs(importe) <= 9999999999999999.99),
  saldo numeric(18, 2) check (saldo is null or abs(saldo) <= 9999999999999999.99),
  anulada_por uuid references auth.users (id),
  anulada_motivo text check (char_length(btrim(anulada_motivo)) <= 200),
  anulada_at timestamptz,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  -- Anulada siempre con el motivo con el que se anuló.
  constraint extracto_mov_anulada check (anulada_por is null or btrim(coalesce(anulada_motivo, '')) <> ''),
  unique (org_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id),
  foreign key (org_id, envio_id) references app.extracto_envio (org_id, id)
);
create index extracto_envio_huella on app.extracto_envio (org_id, caja_id, huella);
create index extracto_mov_caja_fecha on app.extracto_mov (org_id, caja_id, fecha);
create index extracto_mov_envio on app.extracto_mov (org_id, envio_id);

-- Un movimiento mal cargado no se borra: se anula con su motivo y queda en la bitácora (más abajo).
create trigger no_borrar before delete on app.extracto_mov for each row execute function app.no_borrar();

-- Sin grants: se lee y se escribe solo por las funciones de abajo.
alter table app.extracto_envio enable row level security;
alter table app.extracto_mov enable row level security;

select app.auditar_tabla('app.extracto_envio');
select app.auditar_tabla('app.extracto_mov');
comment on table app.extracto_envio is 'bitacora:{"modulo":"Bancos","nombre":"carga de extracto","registro":["origen","filas"]}';
comment on table app.extracto_mov is 'bitacora:{"modulo":"Bancos","nombre":"movimiento de extracto","registro":["fecha","descripcion","importe"]}';

-- ---------------------------------------------------------------- una fila del extracto, ya validada
-- Devuelve el error de la fila, o null si sirve. La fila viene como un objeto jsonb del que se lee cada campo.
create function app.extracto_fila(p_fila jsonb, p_n int, p_hoy date) returns table (fecha date, descripcion text, numero text, importe numeric, saldo numeric, error text)
language plpgsql stable set search_path = ''
as $$
declare
  v_fecha date;
  v_desc text;
  v_num text;
  v_imp numeric;
  v_saldo numeric;
  v_err text;
begin
  if p_fila is null or jsonb_typeof(p_fila) <> 'object' then
    return query select null::date, null::text, null::text, null::numeric, null::numeric, 'la fila ' || p_n || ' no es un objeto con los datos del movimiento';
    return;
  end if;
  begin
    v_fecha := app.obl_fecha(p_fila -> 'fecha', 'la fecha');
    if v_fecha is null then
      v_err := 'la fecha es obligatoria';
    elsif v_fecha > p_hoy then
      v_err := 'la fecha ' || to_char(v_fecha, 'DD/MM/YYYY') || ' es futura';
    elsif v_fecha < date '2000-01-01' then
      v_err := 'revisa el año de la fecha ' || to_char(v_fecha, 'DD/MM/YYYY');
    end if;
  exception when others then
    v_err := 'la fecha no es válida';
  end;
  begin
    v_desc := app.obl_texto(p_fila -> 'descripcion', 'la descripción', 200, true);
  exception when others then
    v_err := coalesce(v_err, sqlerrm);
    v_desc := null;
  end;
  begin
    v_num := app.obl_texto(p_fila -> 'numero_operacion', 'el número de operación', 60, false);
  exception when others then
    v_err := coalesce(v_err, sqlerrm);
    v_num := null;
  end;
  -- El importe va con signo: entra positivo y sale negativo. No sirve app.num_json, que rechaza los negativos.
  if p_fila -> 'importe' is null or jsonb_typeof(p_fila -> 'importe') = 'null' then
    v_err := coalesce(v_err, 'el importe es obligatorio');
  elsif jsonb_typeof(p_fila -> 'importe') <> 'number' then
    v_err := coalesce(v_err, 'el importe debe ser un número');
  else
    v_imp := (p_fila ->> 'importe')::numeric;
    if v_imp <> round(v_imp, 2) then
      v_err := coalesce(v_err, 'el importe admite como máximo 2 decimales');
    elsif v_imp = 0 then
      v_err := coalesce(v_err, 'el importe no puede ser cero: entra o sale');
    elsif abs(v_imp) >= 10000000000000000 then
      v_err := coalesce(v_err, 'el importe está fuera de rango');
    end if;
  end if;
  if p_fila -> 'saldo' is not null and jsonb_typeof(p_fila -> 'saldo') <> 'null' then
    if jsonb_typeof(p_fila -> 'saldo') <> 'number' then
      v_err := coalesce(v_err, 'el saldo debe ser un número');
    else
      v_saldo := (p_fila ->> 'saldo')::numeric;
      if v_saldo <> round(v_saldo, 2) then
        v_err := coalesce(v_err, 'el saldo admite como máximo 2 decimales');
      elsif abs(v_saldo) >= 10000000000000000 then
        v_err := coalesce(v_err, 'el saldo está fuera de rango');
      end if;
    end if;
  end if;
  return query select v_fecha, v_desc, v_num, v_imp, v_saldo, v_err;
end $$;
revoke execute on function app.extracto_fila(jsonb, int, date) from public, anon, authenticated;

-- El movimiento vivo que corresponde a una fila, si ya estaba: la misma fila del mismo archivo, uno con el mismo número de operación o,
-- entre archivos, uno sin número y con el mismo saldo (así dos extractos que se pisan no repiten comisiones). Con números distintos son dos.
-- «seguro» en falso: puede ser el mismo o no (a uno le falta el número, o se escribió a mano); se avisa y se guarda.
-- Un movimiento vivo justifica una sola fila (p_usados): si el banco lista dos veces lo mismo, son dos.
create function app.extracto_previo(p_org uuid, p_caja uuid, p_huella text, p_a_mano boolean, p_fila int, p_fecha date, p_desc text, p_num text, p_importe numeric, p_saldo numeric, p_usados uuid[])
returns table (id uuid, seguro boolean) language sql stable set search_path = ''
as $$
  select m.id, r.propia or r.seguro
  from app.extracto_mov m join app.extracto_envio e on e.org_id = m.org_id and e.id = m.envio_id
  cross join lateral (select e.huella = p_huella and m.fila = p_fila as propia,
    coalesce(m.numero_operacion = p_num, not p_a_mano and m.numero_operacion is null and p_num is null and coalesce(m.saldo = p_saldo, true)) as seguro) r
  where m.org_id = p_org and m.caja_id = p_caja and m.anulada_por is null and m.id <> all (p_usados)
    and m.fecha = p_fecha and btrim(m.descripcion) = btrim(p_desc) and m.importe = p_importe
    and (r.propia or (e.huella <> p_huella and (r.seguro or m.numero_operacion is null or p_num is null)))
  order by r.propia desc, r.seguro desc, (m.saldo is not distinct from p_saldo) desc, m.id
  limit 1
$$;
revoke execute on function app.extracto_previo(uuid, uuid, text, boolean, int, date, text, text, numeric, numeric, uuid[]) from public, anon, authenticated;

-- ---------------------------------------------------------------- carga
-- A mano o desde un archivo CSV: las filas llegan igual, ya leídas. Con p_aplicar en falso solo se revisa y nada se guarda: la
-- pantalla muestra los errores por fila y cuántas ya estaban antes de confirmar. Devuelve el resultado; no corta por filas malas.
create function public.cargar_extracto(p_caja_id uuid, p_origen text, p_filas jsonb, p_aplicar boolean, p_huella text, p_a_mano boolean default false) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date := app.hoy(v_org);
  v_caja app.caja;
  v_n int;
  v_f jsonb;
  v_r record;
  v_dup record;
  v_usados uuid[] := array[]::uuid[];
  v_ok jsonb := '[]'::jsonb;
  v_errores jsonb := '[]'::jsonb;
  v_avisos jsonb := '[]'::jsonb;
  v_guardadas int := 0;
  v_ya int := 0;
  v_envio uuid;
  v_origen text;
  v_hecho boolean := false;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_huella is null or p_huella !~ '^[0-9a-f]{32}$' then
    raise exception 'recarga la página e intenta de nuevo' using errcode = 'P0001';
  end if;
  v_origen := app.obl_texto(to_jsonb(p_origen), 'el origen', 120, true);
  select * into v_caja from app.caja c where c.org_id = v_org and c.id = p_caja_id;
  if not found then
    raise exception 'la cuenta de banco no existe' using errcode = 'P0002';
  end if;
  if v_caja.tipo <> 'banco' then
    raise exception '% no es una cuenta de banco', v_caja.nombre using errcode = 'P0001';
  end if;
  if p_filas is null or jsonb_typeof(p_filas) <> 'array' then
    raise exception 'los movimientos deben ser una lista' using errcode = 'P0001';
  end if;
  v_n := jsonb_array_length(p_filas);
  if v_n < 1 or v_n > 500 then
    raise exception 'se cargan entre 1 y 500 movimientos por vez' using errcode = 'P0001';
  end if;

  -- Dos cargas a la vez en la misma cuenta: la segunda espera y ve lo que guardó la primera.
  perform pg_advisory_xact_lock(hashtextextended('extracto:' || p_caja_id::text, 0));

  -- Primero se revisa todo: con un solo error de forma no se guarda nada, igual que la importación del plan.
  for v_i in 1 .. v_n loop
    v_f := p_filas -> (v_i - 1);
    select * into v_r from app.extracto_fila(v_f, v_i, v_hoy);
    if v_r.error is not null then
      v_errores := v_errores || jsonb_build_array(jsonb_build_object('fila', v_i, 'mensaje', v_r.error));
      continue;
    end if;
    v_ok := v_ok || jsonb_build_array(jsonb_build_object('fila', v_i, 'fecha', v_r.fecha, 'descripcion', v_r.descripcion,
      'numero_operacion', v_r.numero, 'importe', v_r.importe, 'saldo', v_r.saldo));
  end loop;
  if jsonb_array_length(v_errores) > 0 then
    return jsonb_build_object('aplicado', false, 'caja', v_caja.codigo, 'origen', v_origen,
      'guardadas', 0, 'ya_estaban', 0, 'errores', v_errores, 'avisos', v_avisos);
  end if;

  for v_i in 0 .. jsonb_array_length(v_ok) - 1 loop
    v_f := v_ok -> v_i;
    select * into v_dup from app.extracto_previo(v_org, p_caja_id, p_huella, coalesce(p_a_mano, false), (v_f ->> 'fila')::int, (v_f ->> 'fecha')::date,
      v_f ->> 'descripcion', v_f ->> 'numero_operacion', (v_f ->> 'importe')::numeric, (v_f ->> 'saldo')::numeric, v_usados);
    if v_dup.seguro then
      v_ya := v_ya + 1;
      v_usados := v_usados || v_dup.id;
      continue;
    end if;
    if v_dup.id is not null then
      v_avisos := v_avisos || jsonb_build_array(jsonb_build_object('fila', (v_f ->> 'fila')::int,
        'mensaje', 'ya hay un movimiento igual de ese día y falta el número de operación para distinguirlos: se guarda igual, pero revísalo'));
    end if;
    if coalesce(p_aplicar, false) then
      if v_envio is null then
        insert into app.extracto_envio (org_id, caja_id, origen, huella, filas)
        values (v_org, p_caja_id, v_origen, p_huella, 0)
        returning id into v_envio;
      end if;
      insert into app.extracto_mov (org_id, caja_id, envio_id, fila, fecha, descripcion, numero_operacion, importe, saldo)
      values (v_org, p_caja_id, v_envio, (v_f ->> 'fila')::int, (v_f ->> 'fecha')::date, v_f ->> 'descripcion',
        v_f ->> 'numero_operacion', (v_f ->> 'importe')::numeric, (v_f ->> 'saldo')::numeric);
      v_guardadas := v_guardadas + 1;
    end if;
  end loop;

  if v_envio is not null then
    update app.extracto_envio e set filas = v_guardadas where e.org_id = v_org and e.id = v_envio;
    v_hecho := true;
  end if;
  return jsonb_build_object('aplicado', v_hecho, 'caja', v_caja.codigo, 'origen', v_origen,
    'guardadas', v_guardadas, 'ya_estaban', v_ya, 'errores', v_errores, 'avisos', v_avisos);
end $$;

-- ---------------------------------------------------------------- anulación
-- Un movimiento mal cargado se anula con motivo; no se borra. El cambio queda en la bitácora.
create function public.anular_extracto_mov(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_m app.extracto_mov;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo de la anulación', 200, true);
  select * into v_m from app.extracto_mov m where m.org_id = v_org and m.id = p_id for update;
  if not found then
    raise exception 'el movimiento del extracto no existe' using errcode = 'P0002';
  end if;
  if v_m.anulada_por is not null then
    raise exception 'este movimiento del extracto ya está anulado' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.extracto_mov m set anulada_por = auth.uid(), anulada_motivo = v_motivo, anulada_at = now()
    where m.org_id = v_org and m.id = p_id;
end $$;

-- ---------------------------------------------------------------- consulta
-- Los movimientos del extracto de una cuenta en un rango de fechas, con los totales de entradas y salidas. Solo lectura.
create function public.extracto_movs(p_caja_id uuid, p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_caja app.caja;
  v_desde date;
  v_hasta date;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_caja from app.caja c where c.org_id = v_org and c.id = p_caja_id;
  if not found then
    raise exception 'la cuenta de banco no existe' using errcode = 'P0002';
  end if;
  v_desde := coalesce(p_desde, app.hoy(v_org));
  v_hasta := coalesce(p_hasta, app.hoy(v_org));
  if v_desde > v_hasta then
    raise exception 'la fecha inicial % es posterior a la final %', to_char(v_desde, 'DD/MM/YYYY'), to_char(v_hasta, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  return (
    select jsonb_build_object(
      'caja', jsonb_build_object('id', v_caja.id, 'codigo', v_caja.codigo, 'nombre', v_caja.nombre, 'banco', v_caja.banco, 'moneda', v_caja.moneda),
      'desde', v_desde, 'hasta', v_hasta,
      'entradas', coalesce(sum(case when m.importe > 0 and m.anulada_por is null then m.importe end), 0),
      'salidas', coalesce(-sum(case when m.importe < 0 and m.anulada_por is null then m.importe end), 0),
      'cantidad', count(*) filter (where m.anulada_por is null),
      'anuladas', count(*) filter (where m.anulada_por is not null),
      'filas', coalesce(jsonb_agg(jsonb_build_object(
        'id', m.id, 'fila', m.fila, 'fecha', m.fecha, 'descripcion', m.descripcion, 'numero_operacion', m.numero_operacion,
        'importe', m.importe, 'saldo', m.saldo, 'anulada', m.anulada_por is not null, 'anulada_motivo', m.anulada_motivo
      ) order by m.fecha, m.fila, m.created_at), '[]'::jsonb))
    from app.extracto_mov m
    where m.org_id = v_org and m.caja_id = p_caja_id and m.fecha between v_desde and v_hasta
  );
end $$;

-- ---------------------------------------------------------------- permisos
revoke execute on function public.cargar_extracto(uuid, text, jsonb, boolean, text, boolean) from public, anon;
grant execute on function public.cargar_extracto(uuid, text, jsonb, boolean, text, boolean) to authenticated;
revoke execute on function public.anular_extracto_mov(uuid, text) from public, anon;
grant execute on function public.anular_extracto_mov(uuid, text) to authenticated;
revoke execute on function public.extracto_movs(uuid, date, date) from public, anon;
grant execute on function public.extracto_movs(uuid, date, date) to authenticated;

