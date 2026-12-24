-- INV-01 y AUX-04/05: inventario y venta de materiales (docs/plan-inventario.md).
-- Un artículo es un concepto 'material' con existencia. Todo lo que mueve stock pasa por un solo sitio (app.inventario_mover):
-- las líneas de una operación (trigger), la compra al crédito, la existencia inicial y la reversión de sus asientos.
-- Al confirmar, el valor de las existencias de cada cuenta de inventario es el saldo de esa cuenta en el libro.

-- ---------------------------------------------------------------- tablas
create table app.existencia (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  concepto_id uuid not null,
  cuenta_codigo text not null check (cuenta_codigo ~ '^[0-9]+$' and length(cuenta_codigo) in (1, 2, 3, 5, 7)),
  cantidad int not null default 0 check (cantidad >= 0),
  valor numeric(18, 2) not null default 0 check (valor >= 0),
  created_at timestamptz not null default now(),
  foreign key (org_id, concepto_id) references app.concepto (org_id, id),
  unique (org_id, concepto_id),
  unique (org_id, id),
  check (cantidad > 0 or valor = 0)
);

-- Inmutable: la existencia es la suma de sus movimientos. Cantidad y valor con signo.
create table app.inventario_movimiento (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  existencia_id uuid not null,
  orden bigint generated always as identity,
  clase text not null check (clase in ('inicial', 'compra', 'venta', 'anulacion')),
  cantidad int not null check (cantidad <> 0),
  valor numeric(18, 2) not null,
  saldo_cantidad int not null check (saldo_cantidad >= 0),
  saldo_valor numeric(18, 2) not null check (saldo_valor >= 0),
  operacion_id uuid,
  n int,
  asiento_id uuid,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  foreign key (org_id, existencia_id) references app.existencia (org_id, id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  unique (org_id, operacion_id, n),
  check ((operacion_id is null) <> (asiento_id is null)),
  check ((operacion_id is null) = (n is null))
);
create index inventario_movimiento_existencia on app.inventario_movimiento (org_id, existencia_id, orden);
create index inventario_movimiento_asiento on app.inventario_movimiento (org_id, asiento_id) where asiento_id is not null;

-- Idempotencia: una fila por orden aceptada (venta, compra o existencia inicial), con la huella de lo que se pidió.
create table app.inventario_envio (
  org_id uuid not null references app.org (id),
  clave text not null,
  huella text not null,
  operacion_id uuid,
  asiento_id uuid,
  importe numeric(18, 2) not null,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  primary key (org_id, clave),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  check ((operacion_id is null) <> (asiento_id is null))
);

-- Sin grants: se lee y se escribe solo por las funciones de abajo (los valores no llegan a AUX).
alter table app.existencia enable row level security;
alter table app.inventario_movimiento enable row level security;
alter table app.inventario_envio enable row level security;

create trigger inmutable before update or delete on app.inventario_movimiento for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.inventario_movimiento for each statement execute function app.libro_inmutable();
alter table app.inventario_movimiento enable always trigger inmutable;
alter table app.inventario_movimiento enable always trigger inmutable_truncar;
create trigger inmutable before update or delete on app.inventario_envio for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.inventario_envio for each statement execute function app.libro_inmutable();
alter table app.inventario_envio enable always trigger inmutable;
alter table app.inventario_envio enable always trigger inmutable_truncar;

select app.auditar_tabla('app.existencia');
select app.auditar_tabla('app.inventario_movimiento');
select app.auditar_tabla('app.inventario_envio');
comment on table app.existencia is 'bitacora:{"modulo":"Inventario","nombre":"existencia de artículo","registro":["cuenta_codigo"]}';
comment on table app.inventario_movimiento is 'bitacora:{"modulo":"Inventario","nombre":"movimiento de inventario","registro":["clase","cantidad"]}';
comment on table app.inventario_envio is 'bitacora:{"modulo":"Inventario","nombre":"orden de inventario","registro":["clave"]}';

-- El costo de la línea se guarda exacto (cantidad × unitario redondeado no lo reproduce). Ni él ni el unitario se leen por la API.
alter table app.operacion_linea add column costo numeric(18, 2) check (costo >= 0);
revoke select on app.operacion_linea from authenticated;
grant select (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, centro_costo_id, semana, gestion) on app.operacion_linea to authenticated;

-- ---------------------------------------------------------------- el único sitio que mueve stock
-- p_e es la fila de la existencia YA BLOQUEADA (for update) por quien llama.
create function app.inventario_mover(p_e app.existencia, p_clase text, p_cantidad int, p_valor numeric, p_operacion uuid, p_n int, p_asiento uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  v_q int := p_e.cantidad + p_cantidad;
  v_v numeric := p_e.valor + p_valor;
begin
  -- Solo una compra que se anula puede llegar aquí: la venta revisa la existencia antes, con su propio mensaje.
  if v_q < 0 or v_v < 0 or (v_q = 0 and v_v <> 0) then
    raise exception 'no se puede anular: parte de lo que entró de % ya salió. Anula primero las ventas posteriores',
      (select k.nombre from app.concepto k where k.org_id = p_e.org_id and k.id = p_e.concepto_id) using errcode = 'P0001';
  end if;
  update app.existencia set cantidad = v_q, valor = v_v where id = p_e.id;
  insert into app.inventario_movimiento (org_id, existencia_id, clase, cantidad, valor, saldo_cantidad, saldo_valor, operacion_id, n, asiento_id)
  values (p_e.org_id, p_e.id, p_clase, p_cantidad, p_valor, v_q, v_v, p_operacion, p_n, p_asiento);
end $$;
revoke execute on function app.inventario_mover(app.existencia, text, int, numeric, uuid, int, uuid) from public, anon, authenticated;

-- Un movimiento de compra, venta o existencia inicial sigue vivo mientras no se anule su operación o su asiento.
create function app.inventario_vivo(p_m app.inventario_movimiento) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_m.clase <> 'anulacion'
    and not exists (select 1 from app.operacion x where x.org_id = p_m.org_id and x.revierte_a = p_m.operacion_id)
    and not exists (select 1 from app.asiento x where x.org_id = p_m.org_id and x.revierte_a = p_m.asiento_id);
$$;
revoke execute on function app.inventario_vivo(app.inventario_movimiento) from public, anon, authenticated;

-- El control diferido frenaría el lote entero de contabilizar_pendientes: la operación que no movió stock se rechaza al generar su
-- asiento (P0001) y queda pendiente ella sola, con su motivo.
create function app.inventario_solo_material(p_org uuid, p_operacion uuid, p_cuentas uuid[]) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_cod text;
begin
  if exists (select 1 from app.inventario_movimiento m where m.org_id = p_org and m.operacion_id = p_operacion) then
    return;
  end if;
  select c.codigo into v_cod from app.cuenta c join app.existencia e on e.org_id = c.org_id and e.cuenta_codigo = c.codigo
  where c.org_id = p_org and c.id = any (p_cuentas) limit 1;
  if found then
    raise exception 'la cuenta % es de inventario: solo la mueven la compra y la venta de artículos', v_cod using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.inventario_solo_material(uuid, uuid, uuid[]) from public, anon, authenticated;

-- La cuenta de un artículo no puede pasar a ser la de una caja o un banco (guardar_caja, guardar_cuenta_bancaria).
-- marcar_cuenta_deuda ya la rechaza: la usa la regla del artículo.
create function app.inventario_cuenta_libre() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from app.existencia e where e.org_id = new.org_id and e.cuenta_codigo = new.cuenta_codigo) then
    raise exception 'la cuenta % es de inventario: no sirve para una caja ni un banco', new.cuenta_codigo using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.inventario_cuenta_libre() from public, anon, authenticated;
create trigger inventario_cuenta_libre before insert or update of cuenta_codigo on app.caja for each row execute function app.inventario_cuenta_libre();

-- Líneas de un artículo (con existencia): aquí se calcula el costo; el que llegue se ignora. Venta: promedio móvil por valor
-- (vender todo lo que queda se lleva todo el valor). Compra: entra su importe. Anulación: vuelve lo que salió, o sale lo que entró.
create function app.inventario_linea() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_o app.operacion;
  v_e app.existencia;
  v_m app.inventario_movimiento;
  v_nombre text;
  v_q int;
  v_v numeric;
  v_clase text;
begin
  new.costo := null;
  select * into v_e from app.existencia e where e.org_id = new.org_id and e.concepto_id = new.concepto_id for update;
  if not found then
    return new;
  end if;
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  select k.nombre into v_nombre from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id;
  if new.cantidad <> trunc(new.cantidad) then
    raise exception 'la cantidad de % debe ser entera', v_nombre using errcode = 'P0001';
  end if;
  if v_o.revierte_a is not null then
    select * into v_m from app.inventario_movimiento m where m.org_id = new.org_id and m.operacion_id = v_o.revierte_a and m.n = new.n;
    if not found then
      raise exception 'no hay un movimiento de inventario de % que devolver', v_nombre using errcode = 'P0001';
    end if;
    v_clase := 'anulacion';
    v_q := -v_m.cantidad;
    v_v := -v_m.valor;
  elsif v_o.caja_destino_id is not null then
    raise exception '% es un artículo: no se mueve en un traspaso', v_nombre using errcode = 'P0001';
  elsif v_o.sentido = 'entrada' then
    if new.cantidad > v_e.cantidad then
      raise exception 'no quedan suficientes unidades de %: quedan %', v_nombre, v_e.cantidad using errcode = 'P0001', hint = 'recargar';
    end if;
    v_clase := 'venta';
    v_q := -new.cantidad::int;
    v_v := -round(v_e.valor * new.cantidad / v_e.cantidad, 2); -- todas las unidades: todo el valor, exacto
  else
    v_clase := 'compra';
    v_q := new.cantidad::int;
    v_v := new.importe;
  end if;
  new.costo := abs(v_v);
  new.costo_unitario := round(abs(v_v) / new.cantidad, 4);
  perform app.inventario_mover(v_e, v_clase, v_q, v_v, new.operacion_id, new.n, null);
  return new;
end $$;
revoke execute on function app.inventario_linea() from public, anon, authenticated;
-- Corre después de operacion_hija_validar (orden alfabético).
create trigger operacion_linea_inventario before insert on app.operacion_linea for each row execute function app.inventario_linea();

-- Un asiento sin operación que movió stock (compra al crédito, existencia inicial) y se revierte, devuelve el stock.
create function app.inventario_revertir() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_m app.inventario_movimiento;
  v_e app.existencia;
begin
  for v_m in select * from app.inventario_movimiento m where m.org_id = new.org_id and m.asiento_id = new.revierte_a order by m.existencia_id loop
    select * into v_e from app.existencia e where e.org_id = new.org_id and e.id = v_m.existencia_id for update;
    perform app.inventario_mover(v_e, 'anulacion', -v_m.cantidad, -v_m.valor, null, null, new.id);
  end loop;
  return null;
end $$;
revoke execute on function app.inventario_revertir() from public, anon, authenticated;
create trigger inventario_revertir after insert on app.asiento for each row when (new.revierte_a is not null and new.operacion_id is null)
  execute function app.inventario_revertir();

-- Invariante, al confirmar: por cuenta de inventario, valor de sus artículos = saldo de la cuenta. Cierra el paso a usarla a mano,
-- en deudas, en egresos o con una regla que no mueva el stock. Sin cifras en el mensaje (puede verlo AUX).
create function app.inventario_cuadra() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_cod text;
begin
  if tg_table_name = 'asiento_linea' then
    select c.codigo into v_cod from app.cuenta c where c.org_id = new.org_id and c.id = new.cuenta_id;
  else
    select e.cuenta_codigo into v_cod from app.existencia e where e.org_id = new.org_id and e.id = new.existencia_id;
  end if;
  if not exists (select 1 from app.existencia e where e.org_id = new.org_id and e.cuenta_codigo = v_cod) then
    return null;
  end if;
  -- Una sola consulta: las dos sumas salen de la misma foto.
  if (select coalesce(sum(e.valor), 0) from app.existencia e where e.org_id = new.org_id and e.cuenta_codigo = v_cod)
     <> (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l
         join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = new.org_id and c.codigo = v_cod) then
    raise exception 'la cuenta % es de inventario: solo se mueve al comprar, vender o anular artículos (revisa las reglas del artículo o la cuenta elegida)', v_cod
      using errcode = 'P0001';
  end if;
  return null;
end $$;
revoke execute on function app.inventario_cuadra() from public, anon, authenticated;
create constraint trigger inventario_cuadra after insert on app.asiento_linea deferrable initially deferred
  for each row execute function app.inventario_cuadra();
create constraint trigger inventario_cuadra after insert on app.inventario_movimiento deferrable initially deferred
  for each row execute function app.inventario_cuadra();

-- Con existencia, el concepto no puede convertirse en otra cosa: se vendería sin descontar stock.
create function app.inventario_concepto() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if (new.naturaleza, new.importe_libre, new.serie) is distinct from (old.naturaleza, old.importe_libre, old.serie)
     and exists (select 1 from app.existencia e where e.org_id = old.org_id and e.concepto_id = old.id) then
    raise exception 'el concepto % es un artículo con inventario: su tipo, su serie y su forma de cobro no cambian', old.codigo using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.inventario_concepto() from public, anon, authenticated;
create trigger inventario_concepto before update on app.concepto for each row execute function app.inventario_concepto();

-- ---------------------------------------------------------------- cambios puntuales en funciones vigentes
-- Se reescriben desde la definición actual (como en cierre_dia) para no copiar cientos de líneas ni pisar a otras ramas.
-- El CLI aplica todas las migraciones en una sesión: otra puede tener un parchar con esta firma, así que se reemplaza y se borra al final.
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de inventario («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- Un material se compra (salida) con el importe de la factura aunque tenga tarifa de venta.
select pg_temp.parchar('app.registrar_operacion(jsonb, boolean)',
  'select k.importe_libre, k.codigo into v_libre, v_cod from app.concepto k',
  'select k.importe_libre or (k.naturaleza = ''material'' and v_sentido = ''salida'' and v_dest is null), k.codigo into v_libre, v_cod from app.concepto k');
select pg_temp.parchar('app.operacion_hija_validar()',
  'if not v_k.importe_libre then',
  'if not v_k.importe_libre and not (v_k.naturaleza = ''material'' and v_o.sentido = ''salida'' and v_o.caja_destino_id is null) then');
-- El asiento toma el costo exacto de la línea.
select pg_temp.parchar('app.generar_asiento(app.operacion)',
  'when ''costo'' then round(v_ol.cantidad * v_ol.costo_unitario, 2)',
  'when ''costo'' then coalesce(v_ol.costo, round(v_ol.cantidad * v_ol.costo_unitario, 2))');
select pg_temp.parchar('app.generar_asiento(app.operacion)',
  'return app.revertir_asiento(v_orig, p_o.fecha, v_glosa, p_o.id);',
  'perform app.inventario_solo_material(v_org, p_o.id, (select array_agg(l.cuenta_id) from app.asiento_linea l where l.org_id = v_org and l.asiento_id = v_orig));
    return app.revertir_asiento(v_orig, p_o.fecha, v_glosa, p_o.id);');
select pg_temp.parchar('app.generar_asiento(app.operacion)',
  'select coalesce(array_agg(c.id), ''{}'') into v_cajas',
  'perform app.inventario_solo_material(v_org, p_o.id, (select array_agg((x ->> ''cuenta_id'')::uuid) from unnest(v_res) x));

  select coalesce(array_agg(c.id), ''{}'') into v_cajas');
-- El precio de venta de un material se puede cambiar el mismo día que se compró: la compra no usa la tarifa.
select pg_temp.parchar('public.guardar_tarifa(text, date, numeric, boolean, jsonb)',
  'where l.org_id = v_org and l.concepto_id = v_k.id and o.revierte_a is null',
  'where l.org_id = v_org and l.concepto_id = v_k.id and o.revierte_a is null and (v_k.naturaleza <> ''material'' or o.sentido = ''entrada'')');
-- Anular varias ventas: las existencias por id (el orden de la compra al crédito) y después de las series, como en la venta.
select pg_temp.parchar('public.anular_recibos(uuid[], text)',
  'order by s.codigo for update;',
  'order by s.codigo for update;
  perform 1 from app.existencia e where e.org_id = v_org and e.id in (
    select m.existencia_id from app.inventario_movimiento m where m.org_id = v_org and m.operacion_id = any (v_ids)) order by e.id for update;');
-- El asiento manual tampoco toca (ni ofrece) una cuenta de existencias.
select pg_temp.parchar('app.cuenta_reservada(uuid, text)', $a$then 'ahorro'$a$, $b$then 'ahorro'
    when exists (select 1 from app.existencia e where e.org_id = p_org and (starts_with(p_codigo, e.cuenta_codigo) or starts_with(e.cuenta_codigo, p_codigo))) then 'inventario'$b$);
select pg_temp.parchar('public.registrar_asiento_manual(text, jsonb)', $a$elsif r.reservada = 'ahorro' then$a$, $b$elsif r.reservada = 'inventario' then
      raise exception 'línea %: la cuenta % es de inventario: se mueve al comprar, vender o anular artículos', r.n, r.codigo using errcode = 'P0001';
    elsif r.reservada = 'ahorro' then$b$);
-- Anular una compra al crédito: las existencias se bloquean antes que la serie AS, como en la venta.
select pg_temp.parchar('public.anular_asiento_obligacion(uuid, text)',
  'v_rev := app.revertir_asiento(p_asiento_id, v_hoy',
  'perform 1 from app.existencia e where e.org_id = v_org and exists (select 1 from app.inventario_movimiento m
     where m.org_id = e.org_id and m.existencia_id = e.id and m.asiento_id = p_asiento_id) order by e.id for update;
  v_rev := app.revertir_asiento(p_asiento_id, v_hoy');
-- La venta de artículos se imprime como recibo de ingreso, con todas sus líneas.
select pg_temp.parchar('public.imprimir_recibos(uuid[])',
  'o.serie in (''HR'', ''AH'', ''EG'')',
  'o.serie in (''HR'', ''AH'', ''EG'') or (o.sentido = ''entrada'' and exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id))');
select pg_temp.parchar('public.imprimir_recibos(uuid[])',
  'where l.org_id = o.org_id and l.operacion_id = o.id) <> 1)',
  'where l.org_id = o.org_id and l.operacion_id = o.id) <> 1
             and not exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id))');
select pg_temp.parchar('public.imprimir_recibos(uuid[])',
  '''importe'', l.importe, ''total'', o.total)',
  '''importe'', l.importe, ''total'', o.total)
      || coalesce((select jsonb_build_object(''lineas'', jsonb_agg(jsonb_build_object(''concepto_codigo'', c.codigo, ''concepto_nombre'', c.nombre,
                     ''cantidad'', x.cantidad, ''precio'', x.precio, ''importe'', x.importe) order by x.n))
                   from app.operacion_linea x join app.concepto c on c.org_id = x.org_id and c.id = x.concepto_id
                   where x.org_id = o.org_id and x.operacion_id = o.id
                     and exists (select 1 from app.inventario_movimiento m where m.org_id = x.org_id and m.operacion_id = x.operacion_id)
                   having count(*) > 0), ''{}''::jsonb)');

-- AUX reimprime solo las ventas de material que registró, como sus demás ingresos.
select pg_temp.parchar('public.imprimir_recibos(uuid[])',
  '-- AUX imprime solo lo que registró cuando hay detalle',
  'if app.rol_actual() = ''AUX'' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.creado_por is distinct from auth.uid()
      and exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id)) then
    raise exception ''solo puedes imprimir los ingresos que registraste tú'' using errcode = ''42501'';
  end if;
  -- AUX imprime solo lo que registró cuando hay detalle');

-- ---------------------------------------------------------------- ayudas de las órdenes
-- Valida la lista y la devuelve ordenada por existencia (el orden en que se bloquean).
create function app.inventario_lineas(p_org uuid, p_lineas jsonb, p_con_importe boolean) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_l jsonb;
  v_cant numeric;
  v_imp numeric;
  v_e record;
  v_res jsonb := '[]'::jsonb;
begin
  if jsonb_typeof(p_lineas) is distinct from 'array' or jsonb_array_length(p_lineas) not between 1 and 20 then
    raise exception 'indica de 1 a 20 artículos' using errcode = 'P0001';
  end if;
  for v_l in select value from jsonb_array_elements(p_lineas) loop
    perform app.obl_claves(v_l, case when p_con_importe then array['articulo', 'cantidad', 'importe'] else array['articulo', 'cantidad'] end, 'la línea');
    v_cant := app.num_json(v_l -> 'cantidad', 'cantidad', 4);
    if v_cant is null or v_cant < 1 or v_cant <> trunc(v_cant) or v_cant > 1000000 then
      raise exception 'la cantidad debe ser un número entero mayor que cero' using errcode = 'P0001';
    end if;
    if p_con_importe then
      v_imp := app.num_json(v_l -> 'importe', 'importe', 2);
      if v_imp is null or v_imp <= 0 or v_imp > 999999999.99 then
        raise exception 'indica cuánto costó cada artículo (mayor que cero)' using errcode = 'P0001';
      end if;
    end if;
    select e.id, k.codigo, k.nombre, k.activo into v_e from app.existencia e join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
    where e.org_id = p_org and k.codigo = v_l ->> 'articulo';
    if not found then
      raise exception 'artículo % no encontrado', v_l ->> 'articulo' using errcode = 'P0002';
    end if;
    -- La venta lo revisa aparte, con su propio mensaje y según el rol.
    if p_con_importe and not v_e.activo then
      raise exception '% está inactivo: no se compra ni recibe existencia', v_e.nombre using errcode = 'P0001', hint = 'recargar';
    end if;
    v_res := v_res || jsonb_build_object('existencia_id', v_e.id, 'concepto', v_e.codigo, 'nombre', v_e.nombre, 'cantidad', v_cant, 'importe', v_imp);
  end loop;
  if (select count(distinct x ->> 'existencia_id') from jsonb_array_elements(v_res) x) <> jsonb_array_length(v_res) then
    raise exception 'un artículo aparece dos veces: junta las cantidades' using errcode = 'P0001';
  end if;
  return (select jsonb_agg(x order by (x ->> 'existencia_id')::uuid) from jsonb_array_elements(v_res) x);
end $$;
revoke execute on function app.inventario_lineas(uuid, jsonb, boolean) from public, anon, authenticated;

-- Lo que quedó registrado con esa clave. p_orden = tipo:clave.
create function app.inventario_respuesta(p_org uuid, p_orden text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('operacion_id', v.operacion_id, 'asiento_id', v.asiento_id, 'importe', v.importe,
           'referencia', case when o.id is not null then app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(p_org))
                              else coalesce(d.codigo, 'asiento ' || a.numero) end,
           'anulado', exists (select 1 from app.operacion x where x.org_id = v.org_id and x.revierte_a = v.operacion_id)
                      or exists (select 1 from app.asiento x where x.org_id = v.org_id and x.revierte_a = v.asiento_id))
  from app.inventario_envio v
  left join app.operacion o on o.org_id = v.org_id and o.id = v.operacion_id
  left join app.asiento a on a.org_id = v.org_id and a.id = v.asiento_id
  left join app.obligacion_movimiento m on m.org_id = v.org_id and m.asiento_id = v.asiento_id
  left join app.obligacion d on d.org_id = m.org_id and d.id = m.obligacion_id
  where v.org_id = p_org and v.clave = p_orden;
$$;
revoke execute on function app.inventario_respuesta(uuid, text) from public, anon, authenticated;

-- Candado de la clave (el de registrar_operacion) y lo ya registrado con ella; null si es nueva.
create function app.inventario_repetida(p_org uuid, p_tipo text, p_clave text, p_huella text) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_v app.inventario_envio;
begin
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'la clave es obligatoria (texto de hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || p_org::text || ':' || p_tipo || ':' || p_clave, 0));
  select * into v_v from app.inventario_envio v where v.org_id = p_org and v.clave = p_tipo || ':' || p_clave;
  if not found then
    return null;
  end if;
  if v_v.huella <> p_huella or v_v.creado_por is distinct from auth.uid() then
    raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
  end if;
  return app.inventario_respuesta(p_org, v_v.clave);
end $$;
revoke execute on function app.inventario_repetida(uuid, text, text, text) from public, anon, authenticated;

-- Caja en efectivo (vende y compra la de ingresos en Bs), periodo y plan de hoy. Devuelve el código de la caja.
create function app.inventario_abrir(p_org uuid, p_fecha date) returns text
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_caja text;
begin
  perform app.bloquear_plan_compartido(p_org);
  perform app.exigir_periodo_abierto(p_org, p_fecha);
  perform app.plan_vigente(p_org, p_fecha); -- sin plan activo no se compra ni se vende (lo dice ella)
  select k.codigo into v_caja from app.caja k where k.org_id = p_org and k.tipo = 'ingresos' and k.moneda = 'BOB';
  if not found then
    raise exception 'no hay una caja de ingresos en bolivianos configurada' using errcode = 'P0001';
  end if;
  return v_caja;
end $$;
revoke execute on function app.inventario_abrir(uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- alta de artículo
-- Concepto 'material', precio desde hoy, las dos reglas y la existencia en una sola orden. Solo CON: pone un precio.
create function public.crear_articulo(p_datos jsonb) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_plan uuid;
  v_cod text;
  v_nombre text;
  v_fondo text;
  v_precio numeric;
  v_inv text;
  v_venta text;
  v_costo text;
  v_x record;
  v_c app.cuenta;
  v_concepto uuid;
begin
  perform app.exigir_rol('CON');
  perform app.obl_claves(p_datos, array['codigo', 'nombre', 'fondo', 'precio', 'cuenta_inventario', 'cuenta_venta', 'cuenta_costo'], 'el artículo');
  v_cod := app.obl_texto(p_datos -> 'codigo', 'el código', 20, true);
  v_nombre := app.obl_texto(p_datos -> 'nombre', 'el nombre', 100, true);
  v_fondo := app.obl_texto(p_datos -> 'fondo', 'el fondo', 50, false);
  v_precio := app.num_json(p_datos -> 'precio', 'precio', 2);
  if v_precio is null or v_precio < 0.10 or v_precio > 999999.99 then
    raise exception 'el precio de venta debe estar entre 0,10 y 999.999,99' using errcode = 'P0001';
  end if;
  v_inv := app.obl_texto(p_datos -> 'cuenta_inventario', 'la cuenta de inventario', 20, true);
  v_venta := app.obl_texto(p_datos -> 'cuenta_venta', 'la cuenta de ingreso por venta', 20, true);
  v_costo := app.obl_texto(p_datos -> 'cuenta_costo', 'la cuenta de costo de ventas', 20, true);

  -- Exclusivo, como marcar_cuenta_deuda: la cuenta no gana líneas entre la comprobación y el alta.
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  v_hoy := app.hoy(v_org);
  v_plan := app.plan_vigente(v_org, v_hoy);
  for v_x in select * from (values (v_inv, 'activo', 'de inventario'), (v_venta, 'ingreso', 'de venta'), (v_costo, 'gasto', 'de costo')) t (codigo, clase, uso) loop
    select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_x.codigo;
    if not found then
      raise exception 'la cuenta % no existe en el plan vigente', v_x.codigo using errcode = 'P0002';
    end if;
    if not v_c.imputable or not v_c.activa or v_c.moneda <> 'BOB' or v_c.clase::text <> v_x.clase or v_c.requiere_auxiliar then
      raise exception 'la cuenta % no sirve como cuenta %: debe ser de %, en Bs, imputable, activa y sin auxiliar', v_x.codigo, v_x.uso, v_x.clase using errcode = 'P0001';
    end if;
  end loop;
  if exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = v_inv)
     or exists (select 1 from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = v_inv) then
    raise exception 'la cuenta % es de una caja o de deudas: el inventario necesita la suya', v_inv using errcode = 'P0001';
  end if;
  -- Sin usar, o la de otro artículo. Saldo cero no basta: anular después un recibo viejo de la cuenta dejaría su asiento pendiente
  -- para siempre (inventario_solo_material) y el mes no cerraría.
  if not exists (select 1 from app.existencia e where e.org_id = v_org and e.cuenta_codigo = v_inv) then
    if app.cuenta_con_lineas(v_org, v_inv) then
      raise exception 'la cuenta % ya tiene movimientos en el libro: el inventario necesita una cuenta sin usar', v_inv using errcode = 'P0001';
    end if;
    if exists (select 1 from app.operacion_pendiente p
               join app.operacion_linea l on l.org_id = p.org_id and l.operacion_id = p.id
               join app.regla_contable r on r.org_id = p.org_id and r.concepto_id = l.concepto_id and r.sentido = p.sentido and r.reemplazada_en is null
               join app.regla_linea x on x.org_id = r.org_id and x.regla_id = r.id
               where p.org_id = v_org and x.cuenta_codigo = v_inv) then
      raise exception 'la cuenta % tiene operaciones pendientes de contabilizar: el inventario necesita una cuenta sin usar', v_inv using errcode = 'P0001';
    end if;
  end if;

  v_concepto := public.guardar_concepto(v_cod, v_nombre, 'material', 'MV', v_fondo, false, true, false, '{ADM,CON,AUX}', false, true);
  perform public.guardar_tarifa(v_cod, v_hoy, v_precio);
  -- Fondo siempre: sin él hoy, el que se le ponga después al concepto vale en las ventas siguientes.
  perform public.guardar_regla(v_cod, 'entrada', null, v_hoy, jsonb_build_array(
    jsonb_build_object('lado', 'debe', 'caja', 'origen', 'importe', 'total'),
    jsonb_build_object('lado', 'haber', 'cuenta', v_venta, 'importe', 'total', 'fondo', true),
    jsonb_build_object('lado', 'debe', 'cuenta', v_costo, 'importe', 'costo', 'fondo', true),
    jsonb_build_object('lado', 'haber', 'cuenta', v_inv, 'importe', 'costo')));
  perform public.guardar_regla(v_cod, 'salida', null, v_hoy, jsonb_build_array(
    jsonb_build_object('lado', 'debe', 'cuenta', v_inv, 'importe', 'total'),
    jsonb_build_object('lado', 'haber', 'caja', 'origen', 'importe', 'total')));
  insert into app.existencia (org_id, concepto_id, cuenta_codigo) values (v_org, v_concepto, v_inv);
  return v_cod;
end $$;

-- ---------------------------------------------------------------- venta
-- p_datos {lineas:[{articulo, cantidad}], total, persona_id? | vehiculo_id?}. total = el que vio la pantalla.
create function public.vender(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_huella text := md5(p_datos::text);
  v_res jsonb;
  v_lineas jsonb;
  v_l jsonb;
  v_k app.concepto;
  v_precio numeric;
  v_total numeric := 0;
  v_ops jsonb := '[]'::jsonb;
  v_pers uuid;
  v_veh uuid;
  v_ve app.vehiculo;
  v_caja text;
  v_op uuid;
  v_visto numeric;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  perform app.obl_claves(p_datos, array['lineas', 'total', 'persona_id', 'vehiculo_id'], 'la venta');
  v_res := app.inventario_repetida(v_org, 'venta', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_visto := app.num_json(p_datos -> 'total', 'total', 2);
  v_pers := app.obl_uuid(p_datos -> 'persona_id', 'persona_id', false);
  v_veh := app.obl_uuid(p_datos -> 'vehiculo_id', 'vehiculo_id', false);
  if v_pers is not null and v_veh is not null then
    raise exception 'indica el vehículo o la persona, no los dos' using errcode = 'P0001';
  end if;
  v_lineas := app.inventario_lineas(v_org, p_datos -> 'lineas', false);
  v_hoy := app.hoy(v_org);
  v_caja := app.inventario_abrir(v_org, v_hoy);
  for v_l in select value from jsonb_array_elements(v_lineas) loop
    select * into v_k from app.concepto k where k.org_id = v_org and k.codigo = v_l ->> 'concepto' for share;
    if not (v_rol = any (v_k.roles_habilitados)) then
      raise exception 'tu rol no está habilitado para vender %', v_k.nombre using errcode = '42501';
    end if;
    if not v_k.activo then
      raise exception '% ya no se vende: recarga los datos', v_k.nombre using errcode = 'P0001', hint = 'recargar';
    end if;
    select t.precio into v_precio from app.tarifa t where t.org_id = v_org and t.concepto_id = v_k.id and t.vigente_desde <= v_hoy
    order by t.vigente_desde desc limit 1;
    if not found then
      raise exception '% no tiene precio: pide a Contabilidad que lo ponga', v_k.nombre using errcode = 'P0001', hint = 'recargar';
    end if;
    v_total := v_total + (v_l ->> 'cantidad')::numeric * v_precio;
    v_ops := v_ops || jsonb_build_object('concepto', v_k.codigo, 'cantidad', (v_l ->> 'cantidad')::numeric, 'precio', v_precio,
                                         'importe', (v_l ->> 'cantidad')::numeric * v_precio, 'costo_unitario', 0);
  end loop;
  if v_visto is distinct from v_total then
    raise exception 'el precio cambió: ahora el total es Bs %. Recarga los datos y vuelve a cobrar', v_total using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_total < 0.10 or v_total > 999999.99 then
    raise exception 'el total debe estar entre 0,10 y 999.999,99: el recibo no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  if v_veh is not null then
    select * into v_ve from app.vehiculo v where v.org_id = v_org and v.id = v_veh for share;
    if not found then
      raise exception 'vehículo no encontrado' using errcode = 'P0002';
    end if;
    if v_ve.baja_fecha is not null then
      raise exception 'el vehículo está dado de baja' using errcode = 'P0001';
    end if;
    select t.persona_id into v_pers from app.titularidad t where t.org_id = v_org and t.vehiculo_id = v_veh and t.vigente_hasta is null;
    if not found then
      raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001';
    end if;
  end if;

  v_op := app.registrar_operacion(jsonb_build_object('idempotency_key', 'venta:' || p_clave, 'sentido', 'entrada', 'caja', v_caja,
    'persona_id', v_pers, 'vehiculo_id', v_veh, 'lineas', v_ops), false);
  -- Sin asiento no hay venta. El motivo puede traer el costo: AUX recibe uno genérico.
  if app.contabilizar_operacion(v_op) is null then
    raise exception 'no se pudo registrar la venta: %', case when v_rol = 'AUX' then 'Contabilidad debe revisar la configuración del artículo'
      else coalesce((select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_op), 'falta una regla contable') end
      using errcode = 'P0001';
  end if;
  insert into app.inventario_envio (org_id, clave, huella, operacion_id, importe) values (v_org, 'venta:' || p_clave, v_huella, v_op, v_total);
  return app.inventario_respuesta(v_org, 'venta:' || p_clave);
end $$;

-- ---------------------------------------------------------------- compra
-- p_datos {forma: contado|credito, lineas:[{articulo, cantidad, importe}], persona_id?, respaldo?, cuenta?, vencimiento?, descripcion?}.
-- cuenta (de deudas por pagar), vencimiento y descripcion solo al crédito, que exige el proveedor (persona_id).
create function public.comprar_articulos(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_huella text := md5(p_datos::text);
  v_res jsonb;
  v_forma text;
  v_lineas jsonb;
  v_l jsonb;
  v_total numeric;
  v_pers uuid;
  v_resp text;
  v_caja text;
  v_op uuid;
  v_cuenta text;
  v_desc text;
  v_serie text;
  v_id uuid;
  v_cod text;
  v_cuotas jsonb;
  v_asi uuid;
  v_e app.existencia;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['forma', 'lineas', 'persona_id', 'respaldo', 'cuenta', 'vencimiento', 'descripcion'], 'la compra');
  v_forma := p_datos ->> 'forma';
  if v_forma is null or v_forma not in ('contado', 'credito') then
    raise exception 'indica si la compra es al contado o al crédito' using errcode = 'P0001';
  end if;
  if v_forma = 'contado' and (p_datos ? 'cuenta' or p_datos ? 'vencimiento' or p_datos ? 'descripcion') then
    raise exception 'la cuenta, el vencimiento y la descripción son de una compra al crédito' using errcode = 'P0001';
  end if;
  v_res := app.inventario_repetida(v_org, 'compra', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_pers := app.obl_uuid(p_datos -> 'persona_id', 'el proveedor', v_forma = 'credito');
  v_resp := app.obl_texto(p_datos -> 'respaldo', 'el respaldo', 200, false);
  v_lineas := app.inventario_lineas(v_org, p_datos -> 'lineas', true);
  select sum((x ->> 'importe')::numeric) into v_total from jsonb_array_elements(v_lineas) x;
  v_hoy := app.hoy(v_org);
  v_caja := app.inventario_abrir(v_org, v_hoy);

  if v_forma = 'contado' then
    v_op := app.registrar_operacion(jsonb_build_object('idempotency_key', 'compra:' || p_clave, 'sentido', 'salida', 'caja', v_caja,
      'persona_id', v_pers, 'numero_externo', v_resp, 'lineas',
      (select jsonb_agg(jsonb_build_object('concepto', x ->> 'concepto', 'cantidad', (x ->> 'cantidad')::numeric, 'importe', (x ->> 'importe')::numeric) order by n)
       from jsonb_array_elements(v_lineas) with ordinality t (x, n))), false);
    if app.contabilizar_operacion(v_op) is null then
      raise exception 'no se pudo registrar la compra: %',
        coalesce((select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_op), 'falta una regla contable') using errcode = 'P0001';
    end if;
    insert into app.inventario_envio (org_id, clave, huella, operacion_id, importe) values (v_org, 'compra:' || p_clave, v_huella, v_op, v_total);
    return app.inventario_respuesta(v_org, 'compra:' || p_clave);
  end if;

  v_cuenta := app.obl_texto(p_datos -> 'cuenta', 'la cuenta de la deuda', 20, true);
  if not exists (select 1 from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = v_cuenta and d.tipo = 'pagar') then
    raise exception 'la cuenta % no es de deudas por pagar', v_cuenta using errcode = 'P0001';
  end if;
  v_desc := coalesce(app.obl_texto(p_datos -> 'descripcion', 'la descripción', 500, false),
    'Compra de ' || left((select string_agg(x ->> 'nombre', ', ') from jsonb_array_elements(v_lineas) x), 400));
  v_cuotas := app.obl_cuotas(null, p_datos -> 'vencimiento', v_total);
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_pers for share;
  if not found then
    raise exception 'persona no encontrada' using errcode = 'P0002';
  end if;
  -- Existencias antes que las series, como en la venta (las líneas ya vienen en orden de existencia).
  perform 1 from app.existencia e where e.org_id = v_org and e.id in (select (x ->> 'existencia_id')::uuid from jsonb_array_elements(v_lineas) x)
  order by e.id for update;
  v_serie := app.obl_serie(v_org, 'pagar');
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, fecha, descripcion, respaldo)
  values (v_org, 'pagar', v_serie, app.siguiente_numero(v_serie), v_pers, v_cuenta, 'BOB', v_total, v_hoy, v_desc, v_resp)
  returning id, codigo into v_id, v_cod;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, vencimiento, importe)
  select v_org, v_id, x.n, x.vencimiento, x.importe from jsonb_to_recordset(v_cuotas) as x (n int, vencimiento date, importe numeric) order by x.n;
  v_asi := app.crear_asiento(v_hoy, 'ajuste', left(v_cod || ' ' || v_desc, 500),
    (select jsonb_agg(jsonb_build_object('cuenta', t.cuenta_codigo, 'debe', t.importe, 'glosa', v_cod) order by t.cuenta_codigo)
     from (select e.cuenta_codigo, sum((x ->> 'importe')::numeric) as importe
           from jsonb_array_elements(v_lineas) x join app.existencia e on e.org_id = v_org and e.id = (x ->> 'existencia_id')::uuid
           group by e.cuenta_codigo) t)
    || jsonb_build_object('cuenta', v_cuenta, 'persona_id', v_pers, 'obligacion_id', v_id, 'glosa', v_cod, 'haber', v_total));
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  values (v_org, v_id, 'origen', v_asi, v_total, 'compra:' || p_clave, v_huella);
  for v_l in select value from jsonb_array_elements(v_lineas) loop
    select * into v_e from app.existencia e where e.org_id = v_org and e.id = (v_l ->> 'existencia_id')::uuid;
    perform app.inventario_mover(v_e, 'compra', (v_l ->> 'cantidad')::numeric::int, (v_l ->> 'importe')::numeric, null, null, v_asi);
  end loop;
  insert into app.inventario_envio (org_id, clave, huella, asiento_id, importe) values (v_org, 'compra:' || p_clave, v_huella, v_asi, v_total);
  return app.inventario_respuesta(v_org, 'compra:' || p_clave);
end $$;

-- ---------------------------------------------------------------- existencia inicial
-- p_datos {articulo, cantidad, valor, cuenta, fondo?}: contra la cuenta que elija Contabilidad. Antes de cualquier movimiento vivo.
create function public.cargar_existencia_inicial(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_huella text := md5(p_datos::text);
  v_res jsonb;
  v_l jsonb;
  v_valor numeric;
  v_contra jsonb;
  v_e app.existencia;
  v_asi uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['articulo', 'cantidad', 'valor', 'cuenta', 'fondo'], 'la existencia inicial');
  v_res := app.inventario_repetida(v_org, 'inicial', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_valor := app.num_json(p_datos -> 'valor', 'valor', 2);
  v_l := app.inventario_lineas(v_org, jsonb_build_array(jsonb_build_object('articulo', p_datos -> 'articulo', 'cantidad', p_datos -> 'cantidad',
                                                                           'importe', p_datos -> 'valor')), true) -> 0;
  v_hoy := app.hoy(v_org);
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  perform app.plan_vigente(v_org, v_hoy);
  select * into v_e from app.existencia e where e.org_id = v_org and e.id = (v_l ->> 'existencia_id')::uuid for update;
  if exists (select 1 from app.inventario_movimiento m where m.org_id = v_org and m.existencia_id = v_e.id and app.inventario_vivo(m)) then
    raise exception '% ya tiene movimientos: la existencia inicial se carga una sola vez y antes de todo', v_l ->> 'nombre' using errcode = 'P0001';
  end if;
  v_contra := app.obl_contrapartida(v_org, app.obl_texto(p_datos -> 'cuenta', 'la cuenta', 20, true),
                                    app.obl_texto(p_datos -> 'fondo', 'el fondo', 50, false), v_hoy);
  v_asi := app.crear_asiento(v_hoy, 'ajuste', left('Existencia inicial de ' || (v_l ->> 'nombre'), 500), jsonb_build_array(
    jsonb_build_object('cuenta', v_e.cuenta_codigo, 'debe', v_valor), v_contra || jsonb_build_object('haber', v_valor)));
  perform app.inventario_mover(v_e, 'inicial', (v_l ->> 'cantidad')::numeric::int, v_valor, null, null, v_asi);
  insert into app.inventario_envio (org_id, clave, huella, asiento_id, importe) values (v_org, 'inicial:' || p_clave, v_huella, v_asi, v_valor);
  return app.inventario_respuesta(v_org, 'inicial:' || p_clave);
end $$;

-- Anula una existencia inicial mal cargada, si no hay movimientos vivos posteriores.
create function public.anular_existencia_inicial(p_asiento_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_motivo text;
  v_m app.inventario_movimiento;
  v_rev uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if length(v_motivo) < 5 then
    raise exception 'el motivo debe explicar la anulación (mínimo 5 caracteres)' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_m from app.inventario_movimiento m where m.org_id = v_org and m.asiento_id = p_asiento_id and m.clase = 'inicial';
  if not found then
    raise exception 'ese asiento no es una existencia inicial' using errcode = 'P0002';
  end if;
  -- La existencia antes que la serie AS, como en la venta; después se mira qué pasó mientras se esperaba.
  perform 1 from app.existencia e where e.org_id = v_org and e.id = v_m.existencia_id for update;
  if not app.inventario_vivo(v_m) then
    raise exception 'la existencia inicial ya está anulada' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.inventario_movimiento m where m.org_id = v_org and m.existencia_id = v_m.existencia_id
             and m.orden > v_m.orden and app.inventario_vivo(m)) then
    raise exception 'hay compras o ventas posteriores: anúlalas antes que la existencia inicial' using errcode = 'P0001';
  end if;
  v_rev := app.revertir_asiento(p_asiento_id, v_hoy, 'Anulación: ' || v_motivo);
  return jsonb_build_object('asiento_id', v_rev, 'revierte_a', p_asiento_id);
end $$;

-- ---------------------------------------------------------------- lecturas
-- ¿Quedó registrada la orden de esta persona con esta clave? (tras un corte de red). AUX solo puede haber vendido.
create function public.inventario_consultar(p_tipo text, p_clave text) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  -- El candado de la orden (inventario_repetida): con ella en vuelo se espera, o se diría «no se guardó» y se cobraría dos veces.
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':' || p_tipo || ':' || p_clave, 0));
  if not exists (select 1 from app.inventario_envio v where v.org_id = v_org and v.clave = p_tipo || ':' || p_clave and v.creado_por = auth.uid()) then
    return null;
  end if;
  return app.inventario_respuesta(v_org, p_tipo || ':' || p_clave);
end $$;

-- Lo que se puede vender: con precio y habilitado para el rol. Sin costos.
create function public.articulos_en_venta() returns table (codigo text, nombre text, precio numeric, cantidad int)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  return query
  select k.codigo, k.nombre, t.precio, e.cantidad
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  cross join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= app.hoy(v_org)
                      order by x.vigente_desde desc limit 1) t
  where e.org_id = v_org and k.activo and v_rol = any (k.roles_habilitados)
  order by k.nombre;
end $$;

-- Las ventas de material de hoy, para reimprimir o anular. AUX ve las suyas. Sin costos.
-- (ingresos_de_hoy no sirve: solo lista entradas con detalle de pagador, y una venta no lo lleva.)
create function public.ventas_de_hoy() returns table (operacion_id uuid, recibo text, hora text, comprador text, total numeric, anulado boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  v_hoy := app.hoy(v_org);
  return query
  select o.id, app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'), p.nombre, o.total,
         exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)
  from app.operacion o
  join app.org g on g.id = o.org_id
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  where o.org_id = v_org and o.fecha = v_hoy and o.sentido = 'entrada' and o.revierte_a is null
    and (v_rol in ('ADM', 'CON') or o.creado_por = auth.uid())
    and exists (select 1 from app.inventario_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id and m.clase = 'venta')
  order by o.created_at desc, o.numero desc
  limit 50; -- shortcut: las últimas 50; la historia completa está en /materiales por artículo
end $$;

-- Existencias con su valor (= saldo de la cuenta de inventario). Quien solo mira (VEN, FIS) también ve el costo.
create function public.materiales() returns table (codigo text, nombre text, activo boolean, precio numeric, cantidad int, valor numeric, cuenta text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
  select k.codigo, k.nombre, k.activo, t.precio, e.cantidad, e.valor, e.cuenta_codigo
  from app.existencia e
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  left join lateral (select x.precio from app.tarifa x where x.org_id = k.org_id and x.concepto_id = k.id and x.vigente_desde <= app.hoy(v_org)
                     order by x.vigente_desde desc limit 1) t on true
  where e.org_id = v_org
  order by k.nombre;
end $$;

-- Movimientos de un artículo, el último primero. anulable_como: 'recibo' (con su operación) o 'deuda' (compra al crédito).
create function public.inventario_movimientos(p_articulo text) returns table (
  fecha date, hora text, clase text, referencia text, cantidad int, valor numeric, saldo_cantidad int, saldo_valor numeric,
  operacion_id uuid, obligacion_id uuid, anulable_como text, respaldo text, asiento_id uuid, asiento_numero bigint)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  return query
  select coalesce(o.fecha, a.fecha), to_char(m.created_at at time zone g.zona_horaria, 'HH24:MI'), m.clase,
         case when o.id is not null then app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) else coalesce(d.codigo, 'asiento ' || a.numero) end,
         m.cantidad, m.valor, m.saldo_cantidad, m.saldo_valor, m.operacion_id, d.id,
         case when not app.inventario_vivo(m) then null
              when m.operacion_id is not null then 'recibo'
              when m.clase = 'compra' then 'deuda'
              when not exists (select 1 from app.inventario_movimiento x where x.org_id = m.org_id and x.existencia_id = m.existencia_id
                               and x.orden > m.orden and app.inventario_vivo(x)) then 'inicial' end,
         case when m.clase = 'compra' then coalesce(o.numero_externo, d.respaldo) end, m.asiento_id, a.numero
  from app.inventario_movimiento m
  join app.existencia e on e.org_id = m.org_id and e.id = m.existencia_id
  join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  join app.org g on g.id = m.org_id
  left join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
  left join app.asiento a on a.org_id = m.org_id and a.id = m.asiento_id
  left join app.obligacion_movimiento om on om.org_id = m.org_id and om.asiento_id = coalesce(a.revierte_a, a.id)
  left join app.obligacion d on d.org_id = om.org_id and d.id = om.obligacion_id
  where m.org_id = v_org and k.codigo = p_articulo
  order by m.orden desc
  limit 200; -- shortcut: sin paginar; paginar cuando un artículo pase de 200 movimientos
end $$;

revoke execute on function public.crear_articulo(jsonb), public.vender(text, jsonb), public.comprar_articulos(text, jsonb),
  public.cargar_existencia_inicial(text, jsonb), public.anular_existencia_inicial(uuid, text), public.inventario_consultar(text, text), public.articulos_en_venta(), public.materiales(),
  public.inventario_movimientos(text), public.ventas_de_hoy() from public, anon;
grant execute on function public.crear_articulo(jsonb), public.vender(text, jsonb), public.comprar_articulos(text, jsonb),
  public.cargar_existencia_inicial(text, jsonb), public.anular_existencia_inicial(uuid, text), public.inventario_consultar(text, text), public.articulos_en_venta(), public.materiales(),
  public.inventario_movimientos(text), public.ventas_de_hoy() to authenticated;

drop function pg_temp.parchar(regprocedure, text, text);
