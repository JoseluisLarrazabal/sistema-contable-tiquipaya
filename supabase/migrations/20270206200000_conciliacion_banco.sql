-- BAN-03, BAN-04 y BAN-05: conciliación bancaria. Compara el extracto (app.extracto_mov) con lo que los libros dicen de esa cuenta
-- (app.caja_movimiento). No mueve dinero ni crea asientos: una comisión que falta en los libros se registra como egreso y después se relaciona.

-- ---------------------------------------------------------------- tablas
-- Una relación: movimientos del banco y de los libros que son lo mismo. La suma de un lado es igual a la del otro (RPC); se deshace con motivo.
create table app.banco_grupo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  automatico boolean not null default false,
  nota text check (nota is null or char_length(btrim(nota)) between 1 and 200),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  deshecho_por uuid references auth.users (id),
  deshecho_motivo text check (char_length(btrim(deshecho_motivo)) between 1 and 200),
  deshecho_at timestamptz,
  constraint banco_grupo_deshecho check ((deshecho_at is null) = (deshecho_por is null) and (deshecho_at is null) = (deshecho_motivo is null)),
  unique (org_id, caja_id, id),
  foreign key (org_id, caja_id) references app.caja (org_id, id)
);
-- caja_id: un traspaso de banco a banco es la misma operación en dos cuentas, y se concilia una vez en cada una.
create table app.banco_grupo_item (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  grupo_id uuid not null,
  mov_id uuid,
  operacion_id uuid,
  vivo boolean not null default true,
  check (num_nonnulls(mov_id, operacion_id) = 1),
  foreign key (org_id, caja_id, grupo_id) references app.banco_grupo (org_id, caja_id, id),
  foreign key (org_id, mov_id) references app.extracto_mov (org_id, id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
-- Nada se concilia dos veces.
create unique index banco_grupo_item_mov on app.banco_grupo_item (org_id, mov_id) where vivo and mov_id is not null;
create unique index banco_grupo_item_op on app.banco_grupo_item (org_id, caja_id, operacion_id) where vivo and operacion_id is not null;
create index banco_grupo_item_grupo on app.banco_grupo_item (org_id, grupo_id);
create index banco_grupo_item_operacion on app.banco_grupo_item (org_id, operacion_id);

-- Qué es lo que todavía no tiene pareja. Se corrige sobre la misma fila; lo anterior queda en la bitácora.
create table app.banco_partida (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  mov_id uuid,
  operacion_id uuid,
  tipo text not null,
  nota text check (nota is null or char_length(btrim(nota)) between 1 and 200),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  check (num_nonnulls(mov_id, operacion_id) = 1),
  check (case when mov_id is not null then tipo in ('comision', 'interes', 'sin_identificar', 'error_banco', 'otro') else tipo in ('transito', 'error_libro', 'otro') end),
  check (tipo not in ('otro', 'error_banco', 'error_libro') or nota is not null),
  foreign key (org_id, caja_id) references app.caja (org_id, id),
  foreign key (org_id, mov_id) references app.extracto_mov (org_id, id),
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
create unique index banco_partida_mov on app.banco_partida (org_id, mov_id) where mov_id is not null;
create unique index banco_partida_op on app.banco_partida (org_id, caja_id, operacion_id) where operacion_id is not null;
create index banco_partida_operacion on app.banco_partida (org_id, operacion_id);

-- La conciliación cerrada: lo que se vio ese día no cambia aunque después se registre algo. Reabrir la conserva; volver a cerrar hace otra versión.
create table app.banco_cierre (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  caja_id uuid not null,
  corte date not null check (isfinite(corte)),
  version int not null check (version >= 1),
  saldo_libros numeric(18, 2) not null,
  saldo_extracto numeric(18, 2) not null,
  contenido jsonb not null,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  reabierto_por uuid references auth.users (id),
  reabierto_motivo text check (char_length(btrim(reabierto_motivo)) between 1 and 200),
  reabierto_at timestamptz,
  constraint banco_cierre_reabierto check ((reabierto_at is null) = (reabierto_por is null) and (reabierto_at is null) = (reabierto_motivo is null)),
  unique (org_id, caja_id, corte, version),
  foreign key (org_id, caja_id) references app.caja (org_id, id)
);
create unique index banco_cierre_vivo on app.banco_cierre (org_id, caja_id, corte) where reabierto_at is null;

-- Sin grants ni políticas: se lee y se escribe solo por las funciones de abajo.
alter table app.banco_grupo enable row level security;
alter table app.banco_grupo_item enable row level security;
alter table app.banco_partida enable row level security;
alter table app.banco_cierre enable row level security;
revoke all on app.banco_grupo, app.banco_grupo_item, app.banco_partida, app.banco_cierre from public, anon, authenticated;
create trigger no_borrar before delete on app.banco_grupo for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.banco_grupo_item for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.banco_partida for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.banco_cierre for each row execute function app.no_borrar();
select app.auditar_tabla('app.banco_grupo');
select app.auditar_tabla('app.banco_grupo_item');
select app.auditar_tabla('app.banco_partida');
select app.auditar_tabla('app.banco_cierre');
comment on table app.banco_grupo is 'bitacora:{"modulo":"Bancos","nombre":"relación de conciliación","registro":["nota"]}';
comment on table app.banco_grupo_item is 'bitacora:{"modulo":"Bancos","nombre":"movimiento relacionado","registro":["caja_id"]}';
comment on table app.banco_partida is 'bitacora:{"modulo":"Bancos","nombre":"partida de conciliación","registro":["tipo","nota"]}';
comment on table app.banco_cierre is 'bitacora:{"modulo":"Bancos","nombre":"conciliación cerrada","registro":["corte","version"]}';

-- ---------------------------------------------------------------- ayudas
create function app.banco_cerrado_hasta(p_org uuid, p_caja uuid) returns date language sql stable set search_path = '' as $$
  select max(c.corte) from app.banco_cierre c where c.org_id = p_org and c.caja_id = p_caja and c.reabierto_at is null
$$;
revoke all on function app.banco_cerrado_hasta(uuid, uuid) from public, anon, authenticated;

-- La cuenta, ya validada y con su candado: el mismo de la carga del extracto, así una carga, una relación y un cierre van de a uno.
create function app.banco_de(p_org uuid, p_caja uuid, p_candado boolean) returns app.caja language plpgsql volatile set search_path = '' as $$
declare
  v app.caja;
begin
  select * into v from app.caja c where c.org_id = p_org and c.id = p_caja;
  if not found then
    raise exception 'la cuenta de banco no existe' using errcode = 'P0002';
  end if;
  if v.tipo <> 'banco' then
    raise exception '% no es una cuenta de banco', v.nombre using errcode = 'P0001';
  end if;
  if p_candado then
    perform pg_advisory_xact_lock(hashtextextended('extracto:' || p_caja::text, 0));
  end if;
  return v;
end $$;
revoke all on function app.banco_de(uuid, uuid, boolean) from public, anon, authenticated;

-- Con la conciliación cerrada, el extracto hasta ese día no cambia; y un movimiento relacionado no se anula sin deshacer la relación.
create function app.extracto_mov_cerrado() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_c date;
begin
  if tg_op = 'INSERT' or (new.anulada_por is not null and old.anulada_por is null) then
    v_c := app.banco_cerrado_hasta(new.org_id, new.caja_id);
    if new.fecha <= v_c then
      raise exception 'La conciliación de esta cuenta está cerrada hasta el %: el movimiento del % no se puede %. Administración puede reabrirla.',
        to_char(v_c, 'DD/MM/YYYY'), to_char(new.fecha, 'DD/MM/YYYY'), case tg_op when 'INSERT' then 'cargar' else 'anular' end using errcode = 'P0001';
    end if;
    if tg_op = 'UPDATE' and exists (select 1 from app.banco_grupo_item i where i.org_id = new.org_id and i.mov_id = new.id and i.vivo) then
      raise exception 'Este movimiento ya está relacionado con los libros: deshaz primero la relación en Conciliación bancaria.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
revoke all on function app.extracto_mov_cerrado() from public, anon, authenticated;
create trigger conciliacion_cerrada before insert or update on app.extracto_mov for each row execute function app.extracto_mov_cerrado();

-- La anulación esperaba solo por la fila: ahora también por el candado de la cuenta, para no cruzarse con una relación o un cierre en curso.
do $$
declare
  v_def text := pg_get_functiondef('public.anular_extracto_mov(uuid, text)'::regprocedure);
  v_antes text := '  select * into v_m from app.extracto_mov m where m.org_id = v_org and m.id = p_id for update;';
begin
  if strpos(v_def, v_antes) = 0 then
    raise exception 'anular_extracto_mov cambió: revisar la migración de la conciliación bancaria';
  end if;
  execute replace(v_def, v_antes, '  perform pg_advisory_xact_lock(hashtextextended(''extracto:'' || m.caja_id::text, 0)) from app.extracto_mov m where m.org_id = v_org and m.id = p_id;
' || v_antes);
  -- «Revisar» avisa lo mismo que rechazaría «Guardar»: una fila nueva dentro de lo ya conciliado. Lo que ya estaba cargado no molesta.
  v_def := pg_get_functiondef('public.cargar_extracto(uuid, text, jsonb, boolean, text, boolean)'::regprocedure);
  v_antes := '    if v_dup.id is not null then';
  if (length(v_def) - length(replace(v_def, v_antes, ''))) / length(v_antes) <> 1 then
    raise exception 'cargar_extracto cambió: revisar la migración de la conciliación bancaria';
  end if;
  execute replace(v_def, v_antes, '    if not coalesce(p_aplicar, false) and (v_f ->> ''fecha'')::date <= app.banco_cerrado_hasta(v_org, p_caja_id) then
      v_errores := v_errores || jsonb_build_array(jsonb_build_object(''fila'', (v_f ->> ''fila'')::int,
        ''mensaje'', format(''la conciliación de esta cuenta está cerrada hasta el %s: Administración puede reabrirla'', to_char(app.banco_cerrado_hasta(v_org, p_caja_id), ''DD/MM/YYYY''))));
      continue;
    end if;
' || v_antes);
end $$;

-- El número de una boleta escrito de cualquier forma: «Boleta 00501» y «501» son la misma.
create function app.banco_numero(p text) returns text language sql immutable set search_path = '' as $$
  select nullif(ltrim(regexp_replace(p, '\D', '', 'g'), '0'), '')
$$;
revoke all on function app.banco_numero(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- estado a una fecha
-- Lo que no tiene pareja hasta el corte. Una relación con una parte posterior al corte todavía no existía ese día: lo anterior sale como pendiente
-- y ya explicado («despues»). De los libros, solo un movimiento de los últimos siete días se propone en tránsito: uno más viejo, o una anulación suelta,
-- se explica igual que lo del banco. Con las partidas de los dos lados, saldo del extracto + libros sin banco = saldo de libros + banco sin libros.
create function app.banco_estado(p_org uuid, p_caja uuid, p_corte date) returns jsonb language sql stable set search_path = '' as $$
  with it as materialized (
    select i.grupo_id, i.mov_id, i.operacion_id, coalesce(m.fecha, o.fecha) as fecha
    from app.banco_grupo_item i
    left join app.extracto_mov m on m.org_id = i.org_id and m.id = i.mov_id
    left join app.operacion o on o.org_id = i.org_id and o.id = i.operacion_id
    where i.org_id = p_org and i.caja_id = p_caja and i.vivo),
  g as (select it.grupo_id, max(it.fecha) as hasta from it group by it.grupo_id),
  ban as (
    select m.id, m.fecha, m.fila, m.descripcion, m.numero_operacion, m.importe, m.saldo, m.created_at, g.hasta
    from app.extracto_mov m left join it on it.mov_id = m.id left join g on g.grupo_id = it.grupo_id
    where m.org_id = p_org and m.caja_id = p_caja and m.anulada_por is null and m.fecha <= p_corte),
  lib as (
    select x.operacion_id as id, x.fecha, x.delta, x.revierte_a, g.hasta
    from app.caja_movimiento x left join it on it.operacion_id = x.operacion_id left join g on g.grupo_id = it.grupo_id
    where x.org_id = p_org and x.caja_id = p_caja and x.fecha <= p_corte),
  pb as (
    select b.*, p.tipo, p.nota from ban b left join app.banco_partida p on p.org_id = p_org and p.mov_id = b.id
    where b.hasta is null or b.hasta > p_corte),
  pl as (
    select l.*, o.serie, o.numero, o.created_at, p.tipo, p.nota, coalesce(bo.boleta, case when o.caja_destino_id is not null or o.idempotency_key like 'banco:%' then d.respaldo end) as boleta,
           (select app.comprobante(r.serie, r.numero, r.fecha) from app.operacion r where r.org_id = p_org and r.id = l.revierte_a) as anula,
           coalesce((select a.glosa from app.asiento a where a.org_id = p_org and a.operacion_id = o.id order by a.numero limit 1),
                    (select k.nombre from app.operacion_linea z join app.concepto k on k.org_id = z.org_id and k.id = z.concepto_id where z.org_id = p_org and z.operacion_id = o.id and z.n = 1)) as glosa
    from lib l join app.operacion o on o.org_id = p_org and o.id = l.id
    left join app.banco_partida p on p.org_id = p_org and p.caja_id = p_caja and p.operacion_id = l.id
    left join app.deposito_boleta bo on bo.org_id = p_org and bo.operacion_id = l.id
    left join app.operacion_detalle d on d.org_id = p_org and d.operacion_id = l.id
    where l.hasta is null or l.hasta > p_corte)
  select jsonb_build_object(
    'saldo_libros', (select coalesce(sum(l.delta), 0) from lib l),
    'ultimo_extracto', (select max(b.fecha) from ban b),
    -- El que imprime el banco al terminar el último día. Hay bancos que listan primero lo último: vale el saldo del que ningún otro movimiento parte.
    'saldo_banco', (with u as (select b.id, b.importe, b.saldo from ban b where b.fecha = (select max(z.fecha) from ban z))
      select min(u.saldo) from u where not exists (select 1 from u x where x.id <> u.id and x.saldo - x.importe = u.saldo) having count(*) = 1),
    'relacionados', (select count(*) from g where g.hasta <= p_corte),
    'total_banco', (select coalesce(sum(b.importe), 0) from pb b), 'total_libros', (select coalesce(sum(l.delta), 0) from pl l),
    'banco', (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'fecha', b.fecha, 'descripcion', b.descripcion, 'numero', b.numero_operacion, 'importe', b.importe,
                'tipo', case when b.hasta is not null then 'despues' else b.tipo end, 'nota', b.nota) order by b.fecha, b.created_at, b.fila), '[]') from pb b),
    'libros', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'fecha', l.fecha, 'comprobante', app.comprobante(l.serie, l.numero, l.fecha), 'descripcion', l.glosa, 'boleta', l.boleta, 'anula', l.anula,
                'importe', l.delta, 'tipo', case when l.hasta is not null then 'despues' else coalesce(l.tipo, case when l.revierte_a is null and l.fecha > p_corte - 7 then 'transito' end) end, 'nota', l.nota) order by l.fecha, l.created_at), '[]') from pl l))
$$;
revoke all on function app.banco_estado(uuid, uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- BAN-03: relacionar
create function app.banco_agrupar(p_org uuid, p_caja uuid, p_movs uuid[], p_ops uuid[], p_auto boolean, p_nota text) returns uuid
language plpgsql set search_path = '' as $$
declare
  v_id uuid;
begin
  insert into app.banco_grupo (org_id, caja_id, automatico, nota) values (p_org, p_caja, p_auto, p_nota) returning id into v_id;
  insert into app.banco_grupo_item (org_id, caja_id, grupo_id, mov_id) select p_org, p_caja, v_id, x from unnest(p_movs) x;
  insert into app.banco_grupo_item (org_id, caja_id, grupo_id, operacion_id) select p_org, p_caja, v_id, x from unnest(p_ops) x;
  return v_id;
end $$;
revoke all on function app.banco_agrupar(uuid, uuid, uuid[], uuid[], boolean, text) from public, anon, authenticated;

-- Uno o varios del banco con uno o varios de los libros; las dos sumas son iguales. Solo de un lado también vale si suma cero (un cobro y su anulación).
create function public.relacionar_banco(p_caja_id uuid, p_movs uuid[], p_operaciones uuid[], p_nota text default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_movs uuid[] := coalesce(p_movs, '{}');
  v_ops uuid[] := coalesce(p_operaciones, '{}');
  v_nota text;
  v_cierre date;
  v_ban numeric;
  v_lib numeric;
  v_nb int;
  v_nl int;
  v_max date;
  v_max2 date;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.banco_de(v_org, p_caja_id, true);
  v_nota := app.obl_texto(to_jsonb(p_nota), 'la nota', 200, false);
  if array_position(v_movs, null) is not null or array_position(v_ops, null) is not null
     or cardinality(v_movs) <> (select count(distinct x) from unnest(v_movs) x) or cardinality(v_ops) <> (select count(distinct x) from unnest(v_ops) x) then
    raise exception 'la lista de movimientos no es válida: recarga la página' using errcode = 'P0001';
  end if;
  if cardinality(v_movs) + cardinality(v_ops) not between 2 and 200 then
    raise exception 'Marca al menos dos movimientos (y como máximo 200).' using errcode = 'P0001';
  end if;
  select count(*), coalesce(sum(m.importe), 0), max(m.fecha) into v_nb, v_ban, v_max
  from app.extracto_mov m where m.org_id = v_org and m.caja_id = p_caja_id and m.id = any (v_movs) and m.anulada_por is null;
  select count(*), coalesce(sum(x.delta), 0), max(x.fecha) into v_nl, v_lib, v_max2
  from app.caja_movimiento x where x.org_id = v_org and x.caja_id = p_caja_id and x.operacion_id = any (v_ops);
  if v_nb <> cardinality(v_movs) or v_nl <> cardinality(v_ops) then
    raise exception 'Alguno de los movimientos ya no está en esta cuenta: recarga la página.' using errcode = 'P0002', hint = 'recargar';
  end if;
  if exists (select 1 from app.banco_grupo_item i where i.org_id = v_org and i.caja_id = p_caja_id and i.vivo and (i.mov_id = any (v_movs) or i.operacion_id = any (v_ops))) then
    raise exception 'Alguno de los movimientos ya está relacionado: recarga la página.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_ban <> v_lib then
    raise exception 'Las sumas no coinciden: % en el banco y % en los libros.', replace(v_ban::text, '.', ','), replace(v_lib::text, '.', ',') using errcode = 'P0001';
  end if;
  v_cierre := app.banco_cerrado_hasta(v_org, p_caja_id);
  if greatest(v_max, v_max2) <= v_cierre then
    raise exception 'La conciliación de esta cuenta está cerrada hasta el %. Administración puede reabrirla.', to_char(v_cierre, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  return app.banco_agrupar(v_org, p_caja_id, v_movs, v_ops, false, v_nota);
end $$;

-- Relaciona solo lo que no admite duda, en este orden: cada anulación con su original; la boleta anotada con el número del banco; y el mismo importe a
-- siete días o menos, si las boletas no se contradicen; las dos últimas, si hay un único candidato de cada lado. Los candidatos se cuentan hasta siete días
-- después del corte, para que el resultado no dependa de la fecha elegida; una anulación se junta con su original sea del día que sea. Lo demás queda para la persona, también todo lo anulado.
create function public.relacionar_banco_auto(p_caja_id uuid, p_corte date) returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_cierre date;
  v_n int := 0;
  r record;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.banco_de(v_org, p_caja_id, true);
  if p_corte is null or not isfinite(p_corte) or p_corte > app.hoy(v_org) then
    raise exception 'la fecha de corte no puede ser posterior a hoy' using errcode = 'P0001';
  end if;
  v_cierre := coalesce(app.banco_cerrado_hasta(v_org, p_caja_id), date '0001-01-01');
  for v_paso in 1 .. 3 loop
    for r in
      with ban as materialized (
        select m.id, m.fecha, m.importe, app.banco_numero(m.numero_operacion) as numero from app.extracto_mov m
        where m.org_id = v_org and m.caja_id = p_caja_id and m.anulada_por is null and m.fecha <= p_corte + 7
          and not exists (select 1 from app.banco_grupo_item i where i.org_id = v_org and i.mov_id = m.id and i.vivo)),
      lib as materialized (
        select x.operacion_id as id, x.fecha, x.delta, x.revierte_a, app.banco_numero(coalesce(b.boleta, case when o.caja_destino_id is not null or o.idempotency_key like 'banco:%' then d.respaldo end)) as boleta,
               x.revierte_a is not null or exists (select 1 from app.operacion z where z.org_id = v_org and z.revierte_a = x.operacion_id) as anulada
        from app.caja_movimiento x join app.operacion o on o.org_id = v_org and o.id = x.operacion_id
        left join app.deposito_boleta b on b.org_id = v_org and b.operacion_id = x.operacion_id
        left join app.operacion_detalle d on d.org_id = v_org and d.operacion_id = x.operacion_id
        where x.org_id = v_org and x.caja_id = p_caja_id and (x.fecha <= p_corte + 7 or x.revierte_a is not null)
          and not exists (select 1 from app.banco_grupo_item i where i.org_id = v_org and i.caja_id = p_caja_id and i.operacion_id = x.operacion_id and i.vivo)),
      par as (
        select null::uuid as mov, a.id as op, o.id as op2, greatest(a.fecha, o.fecha) as fecha from lib a join lib o on o.id = a.revierte_a where v_paso = 1
        union all
        select b.id, l.id, null, greatest(b.fecha, l.fecha) from ban b join lib l on l.delta = b.importe and not l.anulada
          and case v_paso when 2 then l.boleta = b.numero when 3 then abs(l.fecha - b.fecha) <= 7 and (l.boleta is null or b.numero is null or l.boleta = b.numero) else false end)
      select p.mov, p.op, p.op2 from (
        select par.*, count(*) over (partition by par.mov) as nm, count(*) over (partition by par.op) as no from par) p
      where (p.mov is null or (p.nm = 1 and p.no = 1)) and p.fecha > v_cierre and (p.mov is null or p.fecha <= p_corte)
    loop
      perform app.banco_agrupar(v_org, p_caja_id, array_remove(array[r.mov], null), array_remove(array[r.op, r.op2], null), true, null);
      v_n := v_n + 1;
    end loop;
  end loop;
  return v_n;
end $$;

create function public.deshacer_relacion_banco(p_grupo uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.banco_grupo;
  v_motivo text;
  v_cierre date;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  select * into v_g from app.banco_grupo g where g.org_id = v_org and g.id = p_grupo;
  if not found then
    raise exception 'la relación no existe' using errcode = 'P0002';
  end if;
  perform app.banco_de(v_org, v_g.caja_id, true);
  select * into v_g from app.banco_grupo g where g.org_id = v_org and g.id = p_grupo; -- otra vez, ya con el candado
  if v_g.deshecho_at is not null then
    raise exception 'Esta relación ya se deshizo.' using errcode = 'P0001', hint = 'recargar';
  end if;
  v_cierre := app.banco_cerrado_hasta(v_org, v_g.caja_id);
  if (select max(coalesce(m.fecha, o.fecha)) from app.banco_grupo_item i left join app.extracto_mov m on m.org_id = v_org and m.id = i.mov_id
      left join app.operacion o on o.org_id = v_org and o.id = i.operacion_id where i.org_id = v_org and i.grupo_id = p_grupo) <= v_cierre then
    raise exception 'La conciliación de esta cuenta está cerrada hasta el %. Administración puede reabrirla.', to_char(v_cierre, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.banco_grupo g set deshecho_por = auth.uid(), deshecho_motivo = v_motivo, deshecho_at = now() where g.org_id = v_org and g.id = p_grupo;
  update app.banco_grupo_item i set vivo = false where i.org_id = v_org and i.grupo_id = p_grupo;
end $$;

-- ---------------------------------------------------------------- BAN-04: partidas
create function public.clasificar_partida_banco(p_caja_id uuid, p_mov uuid, p_operacion uuid, p_tipo text, p_nota text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_nota text;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.banco_de(v_org, p_caja_id, true);
  v_nota := app.obl_texto(to_jsonb(p_nota), 'la nota', 200, false);
  if num_nonnulls(p_mov, p_operacion) <> 1
     or p_tipo is null or p_tipo <> all (case when p_mov is not null then array['comision', 'interes', 'sin_identificar', 'error_banco', 'otro'] else array['transito', 'error_libro', 'otro'] end) then
    raise exception 'elige qué es el movimiento' using errcode = 'P0001';
  end if;
  if v_nota is null and p_tipo in ('otro', 'error_banco', 'error_libro') then
    raise exception 'Explica en la nota de qué se trata.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.extracto_mov m where m.org_id = v_org and m.caja_id = p_caja_id and m.id = p_mov and m.anulada_por is null)
     and not exists (select 1 from app.caja_movimiento x where x.org_id = v_org and x.caja_id = p_caja_id and x.operacion_id = p_operacion) then
    raise exception 'Ese movimiento ya no está en esta cuenta: recarga la página.' using errcode = 'P0002', hint = 'recargar';
  end if;
  if exists (select 1 from app.banco_grupo_item i where i.org_id = v_org and i.caja_id = p_caja_id and i.vivo and (i.mov_id = p_mov or i.operacion_id = p_operacion)) then
    raise exception 'Ese movimiento ya está relacionado: no necesita explicación.' using errcode = 'P0001', hint = 'recargar';
  end if;
  update app.banco_partida p set tipo = p_tipo, nota = v_nota
  where p.org_id = v_org and p.caja_id = p_caja_id and (p.mov_id = p_mov or p.operacion_id = p_operacion);
  if not found then
    insert into app.banco_partida (org_id, caja_id, mov_id, operacion_id, tipo, nota) values (v_org, p_caja_id, p_mov, p_operacion, p_tipo, v_nota);
  end if;
end $$;

-- ---------------------------------------------------------------- BAN-05: cierre, reapertura y consulta
-- p_saldo_banco: el que dice el extracto impreso. diferencia = (saldo del banco + partidas de los libros) - (saldo de los libros + partidas del banco).
create function public.cerrar_conciliacion_banco(p_caja_id uuid, p_corte date, p_saldo_banco numeric) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_caja app.caja;
  v_e jsonb;
  v_ultimo date;
  v_dif numeric;
  v_faltan int;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_caja := app.banco_de(v_org, p_caja_id, true);
  if p_corte is null or not isfinite(p_corte) or p_corte >= app.hoy(v_org) then
    raise exception 'Se concilia hasta un día ya terminado: elige una fecha anterior a hoy.' using errcode = 'P0001';
  end if;
  if p_saldo_banco is null or p_saldo_banco in ('NaN', 'Infinity', '-Infinity') or p_saldo_banco <> round(p_saldo_banco, 2) or abs(p_saldo_banco) >= 10000000000000000 then
    raise exception 'escribe el saldo que dice el extracto, con dos decimales como máximo' using errcode = 'P0001';
  end if;
  v_ultimo := app.banco_cerrado_hasta(v_org, p_caja_id);
  if p_corte <= v_ultimo then
    raise exception 'Esta cuenta ya está conciliada hasta el %.', to_char(v_ultimo, 'DD/MM/YYYY') using errcode = 'P0001', hint = 'recargar';
  end if;
  -- Después del primer cierre, un mes sin movimientos del banco también se concilia: con el mismo saldo.
  if v_ultimo is null and not exists (select 1 from app.extracto_mov m where m.org_id = v_org and m.caja_id = p_caja_id and m.anulada_por is null and m.fecha <= p_corte) then
    raise exception 'No hay movimientos del extracto hasta esa fecha: cárgalo primero.' using errcode = 'P0001';
  end if;
  v_e := app.banco_estado(v_org, p_caja_id, p_corte);
  select count(*) into v_faltan from jsonb_array_elements((v_e -> 'banco') || (v_e -> 'libros')) b where b ->> 'tipo' is null;
  if v_faltan > 0 then
    raise exception '%: relaciona lo que coincide o di qué es.', case v_faltan when 1 then 'Falta explicar 1 movimiento' else 'Faltan explicar ' || v_faltan || ' movimientos' end using errcode = 'P0001';
  end if;
  v_dif := (p_saldo_banco + (v_e ->> 'total_libros')::numeric) - ((v_e ->> 'saldo_libros')::numeric + (v_e ->> 'total_banco')::numeric);
  if v_dif <> 0 then
    raise exception 'Queda una diferencia de % sin explicar: falta cargar algún movimiento del extracto, o el saldo escrito no es el del %.', replace(v_dif::numeric(18, 2)::text, '.', ','), to_char(p_corte, 'DD/MM/YYYY')
      using errcode = 'P0001';
  end if;
  insert into app.banco_cierre (org_id, caja_id, corte, version, saldo_libros, saldo_extracto, contenido)
  values (v_org, p_caja_id, p_corte, coalesce((select max(c.version) from app.banco_cierre c where c.org_id = v_org and c.caja_id = p_caja_id and c.corte = p_corte), 0) + 1,
          (v_e ->> 'saldo_libros')::numeric, p_saldo_banco,
          v_e || jsonb_build_object('caja', jsonb_build_object('codigo', v_caja.codigo, 'nombre', v_caja.nombre, 'banco', v_caja.banco, 'moneda', v_caja.moneda), 'desde', v_ultimo + 1,
            'extracto', (select coalesce(jsonb_agg(jsonb_build_object('fecha', m.fecha, 'descripcion', m.descripcion, 'numero', m.numero_operacion, 'importe', m.importe, 'saldo', m.saldo) order by m.fecha, m.created_at, m.fila), '[]')
                         from app.extracto_mov m where m.org_id = v_org and m.caja_id = p_caja_id and m.anulada_por is null and m.fecha <= p_corte and m.fecha > coalesce(v_ultimo, date '0001-01-01'))))
  returning id into v_id;
  return v_id;
end $$;

-- Solo la última cerrada: las anteriores son su punto de partida.
create function public.reabrir_conciliacion_banco(p_cierre uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_c app.banco_cierre;
  v_motivo text;
begin
  perform app.exigir_rol('ADM');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  select * into v_c from app.banco_cierre c where c.org_id = v_org and c.id = p_cierre;
  if not found then
    raise exception 'la conciliación no existe' using errcode = 'P0002';
  end if;
  perform app.banco_de(v_org, v_c.caja_id, true);
  select * into v_c from app.banco_cierre c where c.org_id = v_org and c.id = p_cierre;
  if v_c.reabierto_at is not null then
    raise exception 'Esta conciliación ya se reabrió.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_c.corte <> app.banco_cerrado_hasta(v_org, v_c.caja_id) then
    raise exception 'Reabre primero la conciliación más reciente de esta cuenta.' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.banco_cierre c set reabierto_por = auth.uid(), reabierto_motivo = v_motivo, reabierto_at = now() where c.org_id = v_org and c.id = p_cierre;
end $$;

-- La pantalla: el estado al corte (sin fecha, el último día del extracto), lo ya relacionado y las conciliaciones cerradas.
-- libros_cambiaron: desde el último cierre entró algo con fecha anterior, aunque sume cero. Se mira también la suma, por lo que estaba a medio guardar al cerrar.
create function public.conciliacion_banco(p_caja_id uuid, p_corte date) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_caja app.caja;
  v_ultimo app.banco_cierre;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_caja := app.banco_de(v_org, p_caja_id, false);
  if p_corte is null then
    select coalesce(max(m.fecha), app.hoy(v_org)) into p_corte from app.extracto_mov m where m.org_id = v_org and m.caja_id = p_caja_id and m.anulada_por is null;
  end if;
  if not isfinite(p_corte) or p_corte > app.hoy(v_org) then
    raise exception 'la fecha de corte no puede ser posterior a hoy' using errcode = 'P0001';
  end if;
  select * into v_ultimo from app.banco_cierre c where c.org_id = v_org and c.caja_id = p_caja_id and c.reabierto_at is null order by c.corte desc limit 1;
  return app.banco_estado(v_org, p_caja_id, p_corte) || jsonb_build_object(
    'caja', jsonb_build_object('id', v_caja.id, 'codigo', v_caja.codigo, 'nombre', v_caja.nombre, 'banco', v_caja.banco, 'moneda', v_caja.moneda),
    'corte', p_corte, 'cerrado_hasta', v_ultimo.corte,
    'libros_cambiaron', v_ultimo.id is not null and exists (
      select 1 from app.caja_movimiento x join app.operacion o on o.org_id = v_org and o.id = x.operacion_id
      where x.org_id = v_org and x.caja_id = p_caja_id and x.fecha <= v_ultimo.corte
      having coalesce(sum(x.delta), 0) <> v_ultimo.saldo_libros or coalesce(bool_or(o.created_at > v_ultimo.created_at), false)),
    'grupos', (select coalesce(jsonb_agg(z.j order by z.hasta desc, z.created_at desc), '[]') from (
        select x.hasta, g.created_at, jsonb_build_object('id', g.id, 'automatico', g.automatico, 'nota', g.nota, 'importe', x.importe, 'cerrado', coalesce(x.hasta <= v_ultimo.corte, false),
                 'banco', x.banco, 'libros', x.libros) as j
        from app.banco_grupo g
        cross join lateral (
          select max(coalesce(m.fecha, o.fecha)) as hasta,
                 coalesce(sum(m.importe), 0) as importe,
                 coalesce(jsonb_agg(jsonb_build_object('fecha', m.fecha, 'descripcion', m.descripcion, 'importe', m.importe) order by m.fecha) filter (where m.id is not null), '[]') as banco,
                 coalesce(jsonb_agg(jsonb_build_object('fecha', o.fecha, 'comprobante', app.comprobante(o.serie, o.numero, o.fecha),
                   'importe', (select c.delta from app.caja_movimiento c where c.org_id = v_org and c.caja_id = p_caja_id and c.operacion_id = o.id)) order by o.fecha) filter (where o.id is not null), '[]') as libros
          from app.banco_grupo_item i left join app.extracto_mov m on m.org_id = v_org and m.id = i.mov_id
          left join app.operacion o on o.org_id = v_org and o.id = i.operacion_id
          where i.org_id = v_org and i.grupo_id = g.id) x
        where g.org_id = v_org and g.caja_id = p_caja_id and g.deshecho_at is null and x.hasta <= p_corte
        order by x.hasta desc, g.created_at desc limit 50) z), -- shortcut: 50; a las más viejas se llega con un corte anterior, paginar si un solo día pasa de 50
    'cierres', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'corte', c.corte, 'version', c.version, 'saldo_libros', c.saldo_libros, 'saldo_extracto', c.saldo_extracto,
                  'creado', c.created_at, 'por', (select u.email from auth.users u where u.id = c.creado_por), 'reabierto', c.reabierto_at, 'motivo', c.reabierto_motivo) order by c.corte desc, c.version desc), '[]')
                from app.banco_cierre c where c.org_id = v_org and c.caja_id = p_caja_id));
end $$;

-- Una conciliación cerrada, tal como quedó: para imprimirla o exportarla.
create function public.conciliacion_banco_cerrada(p_cierre uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  select c.contenido || jsonb_build_object('id', c.id, 'corte', c.corte, 'version', c.version, 'saldo_extracto', c.saldo_extracto, 'creado', c.created_at,
           'por', (select u.email from auth.users u where u.id = c.creado_por), 'reabierto', c.reabierto_at, 'motivo', c.reabierto_motivo)
    into v_res from app.banco_cierre c where c.org_id = v_org and c.id = p_cierre;
  if v_res is null then
    raise exception 'la conciliación no existe' using errcode = 'P0002';
  end if;
  return v_res;
end $$;

do $$
declare f text;
begin
  foreach f in array array['relacionar_banco(uuid, uuid[], uuid[], text)', 'relacionar_banco_auto(uuid, date)', 'deshacer_relacion_banco(uuid, text)', 'clasificar_partida_banco(uuid, uuid, uuid, text, text)',
                           'cerrar_conciliacion_banco(uuid, date, numeric)', 'reabrir_conciliacion_banco(uuid, text)', 'conciliacion_banco(uuid, date)', 'conciliacion_banco_cerrada(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
