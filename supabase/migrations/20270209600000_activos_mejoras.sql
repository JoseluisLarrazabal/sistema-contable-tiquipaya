-- Activos fijos, etapa 3 (docs/plan-activos-reglas-ceo.md, puntos 9 y 10): mejoras, reclasificación y deterioro.
-- Las tres van en un solo registro de movimientos del activo. La ficha guarda el costo de compra; las mejoras y el deterioro se suman aparte.
-- Orden: cada movimiento se registra con la depreciación al día hasta el mes anterior y sin ninguna de su mes en adelante, así la cuota
-- cambia solo hacia adelante y el año entero da lo mismo que mes a mes.

alter table app.org add column activo_deterioro text, add column activo_deterioro_acumulado text;

create table app.activo_movimiento (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  activo_id uuid not null,
  n bigint generated always as identity, -- el orden en que se registraron
  tipo text not null check (tipo in ('mejora', 'reclasificacion', 'deterioro')),
  fecha date not null check (isfinite(fecha)),
  importe numeric(18, 2) not null check (importe >= 0), -- mejora: lo que suma al costo; reclasificación: el costo que pasa; deterioro: lo que baja
  acumulada numeric(18, 2) not null default 0 check (acumulada >= 0), -- reclasificación: la depreciación que pasa
  cuenta text,                -- mejora: la cuenta del activo que cargó su asiento
  categoria_antes text,
  categoria_despues text,
  en_uso_antes date,
  vida_antes int,             -- la vida propia que había, si el movimiento la cambió
  vida_despues int,
  residual_antes numeric(18, 2),
  asiento_id uuid,            -- mejora: el de la compra o el egreso, enlazado; lo demás: el que hace este registro
  motivo text not null check (char_length(btrim(motivo)) between 1 and 200),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulacion_id uuid,
  anulada_motivo text check (char_length(btrim(anulada_motivo)) between 1 and 200),
  constraint activo_movimiento_reclasificacion check ((tipo = 'reclasificacion') = (categoria_antes is not null) and (categoria_antes is null) = (categoria_despues is null)),
  unique (org_id, id),
  foreign key (org_id, activo_id) references app.activo_fijo (org_id, id),
  foreign key (org_id, categoria_antes) references app.activo_categoria (org_id, codigo),
  foreign key (org_id, categoria_despues) references app.activo_categoria (org_id, codigo),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, anulacion_id) references app.asiento (org_id, id)
);
create index activo_movimiento_activo on app.activo_movimiento (org_id, activo_id);
create index activo_movimiento_asiento on app.activo_movimiento (org_id, asiento_id);
alter table app.activo_movimiento enable row level security;
revoke all on app.activo_movimiento from public, anon, authenticated;
create trigger no_borrar before delete on app.activo_movimiento for each row execute function app.no_borrar();
select app.auditar_tabla('app.activo_movimiento');
comment on table app.activo_movimiento is 'bitacora:{"modulo":"Activos","nombre":"mejora, reclasificación o deterioro de un activo","registro":["tipo","fecha","importe"]}';

-- ---------------------------------------------------------------- cálculo
-- A lo depreciado se suman las mejoras, el deterioro y el día del último movimiento.
drop function app.activo_depreciado(uuid);
create function app.activo_depreciado(p_org uuid) returns table (activo_id uuid, acumulada numeric, hasta date, mejoras numeric, deterioro numeric, movido date)
language sql stable set search_path = '' as $$
  with m as (
    select x.activo_id, coalesce(sum(x.importe) filter (where x.tipo = 'mejora'), 0) as mejoras,
           coalesce(sum(x.importe) filter (where x.tipo = 'deterioro'), 0) as deterioro, max(x.fecha) as movido
    from app.activo_movimiento x where x.org_id = p_org and x.anulada_motivo is null group by x.activo_id)
  select a.id, a.dep_inicial + coalesce(sum(l.importe), 0), greatest(a.dep_inicial_hasta, max(l.hasta)),
         coalesce(m.mejoras, 0), coalesce(m.deterioro, 0), m.movido
  from app.activo_fijo a
  left join app.depreciacion_linea l on l.org_id = a.org_id and l.activo_id = a.id and l.vivo
  left join m on m.activo_id = a.id
  where a.org_id = p_org group by a.id, m.mejoras, m.deterioro, m.movido
$$;
revoke all on function app.activo_depreciado(uuid) from public, anon, authenticated;

-- El saldo es costo + mejoras − residual − depreciado − deterioro, y no se calcula ningún mes anterior al del último movimiento
-- (a un activo ya terminado, la mejora no le cobra los meses que pasaron antes de ella).
create or replace function app.depreciacion_calculo(p_org uuid, p_hasta date) returns table (activo_id uuid, categoria text, acumulada numeric, meses int, importe numeric)
language sql stable set search_path = '' as $$
  select z.id, z.categoria, z.acumulada, least(z.meses, greatest(z.quedan, 1)),
         case when z.meses >= z.quedan then z.saldo else round(z.saldo * z.meses / z.quedan, 2) end
  from (
    select a.id, a.categoria, d.acumulada, a.costo + d.mejoras - a.valor_residual - d.acumulada - d.deterioro as saldo,
           ((extract(year from p_hasta) - extract(year from x.desde)) * 12 + extract(month from p_hasta) - extract(month from x.desde) + 1)::int as meses,
           (coalesce(a.vida_util_anios, c.vida_util_anios) * 12 - ((extract(year from x.desde) - extract(year from a.en_uso_desde)) * 12 + extract(month from x.desde) - extract(month from a.en_uso_desde)))::int as quedan
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria and c.deprecia
    join app.activo_depreciado(p_org) d on d.activo_id = a.id
    cross join lateral (select greatest(date_trunc('month', a.en_uso_desde)::date, d.hasta + 1, date_trunc('month', d.movido)::date) as desde) x
    where a.org_id = p_org and a.estado <> 'baja' and coalesce(a.vida_util_anios, c.vida_util_anios) is not null) z
  where z.meses > 0 and z.saldo > 0 and (z.meses >= z.quedan or round(z.saldo * z.meses / z.quedan, 2) > 0)
$$;

create or replace function app.activo_sin_vida(p_org uuid, p_hasta date) returns setof uuid language sql stable set search_path = '' as $$
  select a.id from app.activo_fijo a
  join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria and c.deprecia
  join app.activo_depreciado(p_org) d on d.activo_id = a.id
  where a.org_id = p_org and a.estado <> 'baja' and coalesce(a.vida_util_anios, c.vida_util_anios) is null
    and a.en_uso_desde <= p_hasta and a.costo + d.mejoras - a.valor_residual - d.deterioro > d.acumulada and (d.hasta is null or d.hasta < p_hasta)
$$;

-- ---------------------------------------------------------------- ayudas de los movimientos
-- Lo que un asiento carga (neto) en una cuenta.
create function app.activo_debe(p_org uuid, p_asiento uuid, p_cuenta text) returns numeric language sql stable set search_path = '' as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = p_org and l.asiento_id = p_asiento and c.codigo = p_cuenta
$$;
revoke all on function app.activo_debe(uuid, uuid, text) from public, anon, authenticated;

-- Lo que un asiento cargó en una cuenta y todavía no está anotado en fichas (como compra) ni en mejoras. p_sin: la ficha que se está guardando.
-- Una ficha reclasificada cuenta en la cuenta de la categoría donde se compró.
create function app.activo_libre(p_org uuid, p_asiento uuid, p_cuenta text, p_sin uuid) returns numeric language sql stable set search_path = '' as $$
  select app.activo_debe(p_org, p_asiento, p_cuenta)
       - coalesce((select sum(a.costo) from app.activo_fijo a
                   join app.activo_categoria c on c.org_id = p_org and c.codigo = coalesce(
                     (select m.categoria_antes from app.activo_movimiento m where m.org_id = p_org and m.activo_id = a.id and m.tipo = 'reclasificacion' and m.anulada_motivo is null order by m.n limit 1),
                     a.categoria)
                   where a.org_id = p_org and a.asiento_id = p_asiento and a.id is distinct from p_sin and c.cuenta_activo = p_cuenta), 0)
       - coalesce((select sum(m.importe) from app.activo_movimiento m
                   where m.org_id = p_org and m.tipo = 'mejora' and m.anulada_motivo is null and m.asiento_id = p_asiento and m.cuenta = p_cuenta), 0)
$$;
revoke all on function app.activo_libre(uuid, uuid, text, uuid) from public, anon, authenticated;

-- Lo común a los tres: activo en uso, fecha en un mes abierto y en orden, y la depreciación justo hasta el mes anterior.
create function app.activo_para_movimiento(p_org uuid, p_id uuid, p_fecha date) returns app.activo_fijo
language plpgsql set search_path = '' as $$
declare
  v_a app.activo_fijo;
  v_hasta date;
  v_mes date;
  v_otro date;
begin
  select * into v_a from app.activo_fijo a where a.org_id = p_org and a.id = p_id for update;
  if not found then
    raise exception 'el activo no existe' using errcode = 'P0002';
  end if;
  if v_a.estado = 'baja' then
    raise exception '% está dado de baja: anula primero la baja.', v_a.codigo using errcode = 'P0001';
  end if;
  if p_fecha is null or p_fecha > app.hoy(p_org) or p_fecha < v_a.fecha_compra then
    raise exception 'la fecha va entre la de la compra (%) y hoy', to_char(v_a.fecha_compra, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(p_org, p_fecha);
  select max(m.fecha) into v_otro from app.activo_movimiento m where m.org_id = p_org and m.activo_id = p_id and m.anulada_motivo is null;
  if v_otro > p_fecha then
    raise exception '% ya tiene un movimiento del %: el nuevo no puede ser anterior.', v_a.codigo, to_char(v_otro, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select d.hasta into v_hasta from app.activo_depreciado(p_org) d where d.activo_id = p_id;
  if v_hasta >= p_fecha then
    raise exception '% ya está depreciado hasta el %: la fecha tiene que ser posterior. Si esa depreciación se registró aquí, anúlala antes.', v_a.codigo, to_char(v_hasta, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  v_mes := (date_trunc('month', p_fecha) - interval '1 day')::date;
  if exists (select 1 from app.activo_sin_vida(p_org, v_mes) s where s = p_id) then
    raise exception 'A % le falta la vida útil: complétala en Configuración, Activos fijos, y registra la depreciación hasta el %.', v_a.codigo, to_char(v_mes, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if exists (select 1 from app.depreciacion_calculo(p_org, v_mes) k where k.activo_id = p_id) then
    raise exception 'Registra primero la depreciación al %: a % le faltan meses.', to_char(v_mes, 'DD/MM/YYYY'), v_a.codigo using errcode = 'P0001';
  end if;
  return v_a;
end $$;
revoke all on function app.activo_para_movimiento(uuid, uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- mejora
-- El dinero ya salió por un egreso o una compra con su asiento: aquí se enlaza, sin asiento nuevo, y su fecha es la de ese asiento
-- (desde ese día el costo está en la cuenta). p_datos: asiento_numero, asiento_anio, importe, vida_util_anios (la nueva, si se amplía),
-- motivo y neto (el valor neto que se vio en pantalla: un doble envío ya no coincide).
create function public.registrar_mejora(p_id uuid, p_datos jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_a app.activo_fijo;
  v_c app.activo_categoria;
  v_d record;
  v_motivo text;
  v_importe numeric;
  v_vida numeric;
  v_actual int;
  v_txt text;
  v_numero bigint;
  v_anio int;
  v_cuantos int;
  v_asiento uuid;
  v_fecha date;
  v_tipo app.tipo_asiento;
  v_ref text;
  v_libre numeric;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['asiento_numero', 'asiento_anio', 'importe', 'vida_util_anios', 'motivo', 'neto'], 'la mejora');
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo', 200, true);
  v_importe := app.num_json(p_datos -> 'importe', 'el importe de la mejora', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'el importe de la mejora tiene que ser mayor que cero' using errcode = 'P0001';
  end if;
  v_txt := app.obl_texto(p_datos -> 'asiento_numero', 'el número de asiento', 12, true);
  if v_txt !~ '^[0-9]{1,12}$' then
    raise exception 'el número de asiento debe ser un número entero' using errcode = 'P0001';
  end if;
  v_numero := v_txt::bigint;
  v_txt := app.obl_texto(p_datos -> 'asiento_anio', 'el año del asiento', 4, false);
  if v_txt is not null and v_txt !~ '^[0-9]{4}$' then
    raise exception 'el año del asiento debe tener cuatro cifras' using errcode = 'P0001';
  end if;
  v_anio := v_txt::int;
  perform app.activos_candado(v_org);
  select count(*), (array_agg(s.id))[1] into v_cuantos, v_asiento from app.asiento s
  where s.org_id = v_org and s.numero = v_numero and (v_anio is null or extract(year from s.fecha) = v_anio);
  if v_cuantos = 0 then
    raise exception 'el asiento % no existe%', v_numero, coalesce(' en ' || v_anio, '') using errcode = 'P0002';
  end if;
  if v_cuantos > 1 then
    raise exception 'el número de asiento % aparece en más de un año: indica el año del asiento', v_numero using errcode = 'P0001';
  end if;
  -- El mismo candado que toma quien lo revierte: no se anula mientras se enlaza.
  select s.fecha, s.tipo into v_fecha, v_tipo from app.asiento s where s.org_id = v_org and s.id = v_asiento for share;
  v_ref := v_numero || '/' || extract(year from v_fecha);
  if exists (select 1 from app.asiento s where s.org_id = v_org and (s.revierte_a = v_asiento or s.id = v_asiento and s.revierte_a is not null)) then
    raise exception 'el asiento % está anulado o es una anulación: escribe el de la mejora', v_ref using errcode = 'P0001';
  end if;
  if v_tipo = 'apertura' or v_asiento in (select app.asientos_apertura(v_org))
     or exists (select 1 from app.activo_movimiento m where m.org_id = v_org and m.tipo <> 'mejora' and m.asiento_id = v_asiento) then
    raise exception 'El asiento % no es de una compra ni de un egreso: la mejora se enlaza al que pagó la obra.', v_ref using errcode = 'P0001';
  end if;
  v_a := app.activo_para_movimiento(v_org, p_id, v_fecha);
  select * into v_c from app.activo_categoria c where c.org_id = v_org and c.codigo = v_a.categoria;
  if v_c.cuenta_activo is null then
    raise exception 'Falta la cuenta del activo de la categoría %. Se elige en Configuración, Activos fijos.', v_c.nombre using errcode = 'P0001';
  end if;
  select * into v_d from app.activo_depreciado(v_org) d where d.activo_id = p_id;
  if app.num_json(p_datos -> 'neto', 'el valor neto', 2) is distinct from v_a.costo + v_d.mejoras - v_d.acumulada - v_d.deterioro then
    raise exception 'El activo cambió desde que abriste la página: recárgala y revisa antes de repetirlo.' using errcode = 'P0001', hint = 'recargar';
  end if;

  -- El asiento tiene que haber cargado la cuenta del activo, y lo que cargó no se anota dos veces (ni con la ficha de la compra).
  if app.activo_debe(v_org, v_asiento, v_c.cuenta_activo) <= 0 then
    raise exception 'El asiento % no carga la cuenta % del activo. La mejora se enlaza al asiento que pagó la obra contra esa cuenta: si se anotó en otra, corrígelo antes.', v_ref, v_c.cuenta_activo using errcode = 'P0001';
  end if;
  v_libre := app.activo_libre(v_org, v_asiento, v_c.cuenta_activo, null);
  if v_importe > v_libre then
    raise exception 'Del asiento % quedan Bs % sin anotar en la cuenta %: la mejora no puede ser más.', v_ref, replace(greatest(v_libre, 0)::text, '.', ','), v_c.cuenta_activo using errcode = 'P0001';
  end if;

  v_actual := coalesce(v_a.vida_util_anios, v_c.vida_util_anios);
  if jsonb_typeof(p_datos -> 'vida_util_anios') <> 'null' then
    v_vida := app.num_json(p_datos -> 'vida_util_anios', 'la vida útil', 0);
    if not v_c.deprecia then
      raise exception 'la categoría % no se deprecia: deja vacía la vida útil', v_c.nombre using errcode = 'P0001';
    end if;
    if v_vida < 1 or v_vida > 100 then
      raise exception 'la vida útil debe estar entre 1 y 100 años' using errcode = 'P0001';
    end if;
    if v_vida <= v_actual then
      raise exception 'la mejora solo amplía la vida útil: hoy son % años', v_actual using errcode = 'P0001';
    end if;
  end if;
  if v_c.deprecia and coalesce(v_vida, v_actual) * 12 <= (extract(year from v_fecha) - extract(year from v_a.en_uso_desde)) * 12 + extract(month from v_fecha) - extract(month from v_a.en_uso_desde) then
    raise exception '% ya cumplió su vida útil: escribe la nueva, para repartir la mejora en los meses que queden.', v_a.codigo using errcode = 'P0001';
  end if;

  perform app.fijar_contexto_auditoria(v_motivo);
  insert into app.activo_movimiento (org_id, activo_id, tipo, fecha, importe, cuenta, vida_antes, vida_despues, asiento_id, motivo)
  values (v_org, p_id, 'mejora', v_fecha, v_importe, v_c.cuenta_activo, case when v_vida is not null then v_a.vida_util_anios end, v_vida, v_asiento, v_motivo)
  returning id into v_id;
  if v_vida is not null then
    update app.activo_fijo a set vida_util_anios = v_vida where a.org_id = v_org and a.id = p_id;
  end if;
  return v_id;
end $$;

-- El asiento enlazado como mejora no se anula suelto: el costo del activo cuenta con él.
create function app.asiento_mejora() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_cod text;
begin
  select a.codigo into v_cod from app.activo_movimiento m join app.activo_fijo a on a.org_id = m.org_id and a.id = m.activo_id
  where m.org_id = new.org_id and m.asiento_id = new.revierte_a and m.tipo = 'mejora' and m.anulada_motivo is null limit 1;
  if found then
    raise exception 'Este asiento es una mejora del activo %: anula primero la mejora, en su ficha.', v_cod using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function app.asiento_mejora() from public, anon, authenticated;
create trigger activo_mejora before insert on app.asiento for each row when (new.revierte_a is not null) execute function app.asiento_mejora();

-- ---------------------------------------------------------------- reclasificación
-- p_datos: fecha, categoria (la nueva), disponible (solo al salir de una que no se deprecia; vacía es la fecha) y motivo.
-- Asiento: Debe la cuenta nueva, Haber la anterior, por el costo; y la depreciación acumulada, de una a la otra. El deterioro no se mueve.
create function public.reclasificar_activo(p_id uuid, p_datos jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_a app.activo_fijo;
  v_de app.activo_categoria;
  v_a_cat app.activo_categoria;
  v_d record;
  v_motivo text;
  v_fecha date;
  v_disponible date;
  v_uso date;
  v_costo numeric;
  v_lineas jsonb;
  v_asiento uuid;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['fecha', 'categoria', 'disponible', 'motivo'], 'la reclasificación');
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo', 200, true);
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'la fecha de la reclasificación');
  v_disponible := app.obl_fecha(p_datos -> 'disponible', 'la fecha en que quedó disponible');
  perform app.activos_candado(v_org);
  select * into v_a_cat from app.activo_categoria c where c.org_id = v_org and c.codigo = app.obl_texto(p_datos -> 'categoria', 'la categoría nueva', 20, true);
  if not found then
    raise exception 'la categoría nueva no existe' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.activo_fijo a where a.org_id = v_org and a.id = p_id and a.categoria = v_a_cat.codigo) then
    raise exception 'El activo ya está en la categoría %.', v_a_cat.nombre using errcode = 'P0001', hint = 'recargar';
  end if;
  v_a := app.activo_para_movimiento(v_org, p_id, v_fecha);
  select * into v_de from app.activo_categoria c where c.org_id = v_org and c.codigo = v_a.categoria;
  select * into v_d from app.activo_depreciado(v_org) d where d.activo_id = p_id;
  if not v_a_cat.deprecia and v_d.acumulada > 0 then
    raise exception '% ya tiene depreciación: no puede pasar a una categoría que no se deprecia.', v_a.codigo using errcode = 'P0001';
  end if;
  if v_de.cuenta_activo is null or v_a_cat.cuenta_activo is null or (v_d.acumulada > 0 and (v_de.cuenta_acumulada is null or v_a_cat.cuenta_acumulada is null)) then
    raise exception 'Faltan las cuentas de % o de %. Se eligen en Configuración, Activos fijos.', v_de.nombre, v_a_cat.nombre using errcode = 'P0001';
  end if;
  -- Lo que no se depreciaba empieza el mes en que se reclasifica, o en el que quede disponible.
  v_uso := v_a.en_uso_desde;
  if not v_de.deprecia and v_a_cat.deprecia then
    v_uso := coalesce(v_disponible, v_fecha);
    if v_uso < v_fecha then
      raise exception 'la fecha en que quedó disponible no puede ser anterior a la de la reclasificación' using errcode = 'P0001';
    end if;
  elsif v_disponible is not null then
    raise exception 'la fecha en que quedó disponible solo se escribe al pasar de una obra en curso o un terreno a algo que se deprecia' using errcode = 'P0001';
  end if;

  v_costo := v_a.costo + v_d.mejoras;
  -- Con la vida útil ya pasada, el saldo entero se cargaría en el registro siguiente sin que se note.
  if v_a_cat.deprecia and v_costo - v_a.valor_residual - v_d.acumulada - v_d.deterioro > 0
     and coalesce(v_a.vida_util_anios, v_a_cat.vida_util_anios) * 12 <= (extract(year from v_fecha) - extract(year from v_uso)) * 12 + extract(month from v_fecha) - extract(month from v_uso) then
    raise exception '% ya cumplió la vida útil que tendría en % (% años): todo su saldo se cargaría de una vez. Escribe antes en su ficha una vida útil propia más larga.',
      v_a.codigo, v_a_cat.nombre, coalesce(v_a.vida_util_anios, v_a_cat.vida_util_anios) using errcode = 'P0001';
  end if;
  select jsonb_agg(x.l order by x.n) into v_lineas from (values
    (1, v_costo, jsonb_build_object('cuenta', v_a_cat.cuenta_activo, 'debe', v_costo)),
    (2, v_costo, jsonb_build_object('cuenta', v_de.cuenta_activo, 'haber', v_costo)),
    (3, v_d.acumulada, jsonb_build_object('cuenta', v_de.cuenta_acumulada, 'debe', v_d.acumulada)),
    (4, v_d.acumulada, jsonb_build_object('cuenta', v_a_cat.cuenta_acumulada, 'haber', v_d.acumulada))) x (n, importe, l) where x.importe > 0;
  perform app.fijar_contexto_auditoria(v_motivo);
  if v_lineas is not null then
    v_asiento := app.crear_asiento(v_fecha, 'ajuste', left('Reclasificación de ' || v_a.codigo || ' ' || v_a.nombre || ' a ' || v_a_cat.nombre || ': ' || v_motivo, 500), v_lineas);
  end if;
  insert into app.activo_movimiento (org_id, activo_id, tipo, fecha, importe, acumulada, categoria_antes, categoria_despues, en_uso_antes, vida_antes, residual_antes, asiento_id, motivo)
  values (v_org, p_id, 'reclasificacion', v_fecha, v_costo, v_d.acumulada, v_de.codigo, v_a_cat.codigo, v_a.en_uso_desde,
          case when not v_a_cat.deprecia then v_a.vida_util_anios end, case when not v_a_cat.deprecia then v_a.valor_residual end, v_asiento, v_motivo)
  returning id into v_id;
  -- Lo que no se deprecia va sin vida propia ni residual.
  update app.activo_fijo a set categoria = v_a_cat.codigo, en_uso_desde = v_uso,
    vida_util_anios = case when v_a_cat.deprecia then a.vida_util_anios end, valor_residual = case when v_a_cat.deprecia then a.valor_residual else 0 end
  where a.org_id = v_org and a.id = p_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------- deterioro
-- p_datos: fecha, importe, motivo y neto (el que se vio en pantalla). Debe gasto por deterioro (con el fondo de la categoría), Haber deterioro acumulado.
create function public.registrar_deterioro(p_id uuid, p_datos jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_o app.org;
  v_a app.activo_fijo;
  v_c app.activo_categoria;
  v_d record;
  v_motivo text;
  v_fecha date;
  v_importe numeric;
  v_neto numeric;
  v_asiento uuid;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['fecha', 'importe', 'motivo', 'neto'], 'el deterioro');
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo', 200, true);
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'la fecha del deterioro');
  v_importe := app.num_json(p_datos -> 'importe', 'el importe del deterioro', 2);
  if v_importe is null or v_importe <= 0 then
    raise exception 'el importe del deterioro tiene que ser mayor que cero' using errcode = 'P0001';
  end if;
  perform app.activos_candado(v_org);
  v_a := app.activo_para_movimiento(v_org, p_id, v_fecha);
  select * into v_o from app.org g where g.id = v_org;
  select * into v_c from app.activo_categoria c where c.org_id = v_org and c.codigo = v_a.categoria;
  if v_o.activo_deterioro is null or v_o.activo_deterioro_acumulado is null or v_c.fondo is null then
    raise exception 'Falta elegir las cuentas del deterioro o el fondo de la categoría %, en Configuración, Activos fijos.', v_c.nombre using errcode = 'P0001';
  end if;
  select * into v_d from app.activo_depreciado(v_org) d where d.activo_id = p_id;
  v_neto := v_a.costo + v_d.mejoras - v_d.acumulada - v_d.deterioro;
  if app.num_json(p_datos -> 'neto', 'el valor neto', 2) is distinct from v_neto then
    raise exception 'El activo cambió desde que abriste la página: recárgala y revisa antes de repetirlo.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_importe > v_neto - v_a.valor_residual then
    raise exception 'El deterioro no puede pasar del valor neto menos el valor residual: como mucho Bs %.', replace(greatest(v_neto - v_a.valor_residual, 0)::text, '.', ',') using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  v_asiento := app.crear_asiento(v_fecha, 'ajuste', left('Deterioro de ' || v_a.codigo || ' ' || v_a.nombre || ': ' || v_motivo, 500), jsonb_build_array(
    jsonb_build_object('cuenta', v_o.activo_deterioro, 'debe', v_importe, 'centro_costo', v_c.fondo),
    jsonb_build_object('cuenta', v_o.activo_deterioro_acumulado, 'haber', v_importe)));
  insert into app.activo_movimiento (org_id, activo_id, tipo, fecha, importe, asiento_id, motivo)
  values (v_org, p_id, 'deterioro', v_fecha, v_importe, v_asiento, v_motivo) returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------- anulación
-- Primero el último movimiento del activo y la depreciación que lo cuenta. Reclasificación y deterioro hacen el asiento contrario de su fecha.
create function public.anular_movimiento_activo(p_movimiento uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_m app.activo_movimiento;
  v_a app.activo_fijo;
  v_otro record;
  v_hasta date;
  v_rev uuid;
  v_neto numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  perform app.activos_candado(v_org);
  select * into v_m from app.activo_movimiento m where m.org_id = v_org and m.id = p_movimiento;
  if not found then
    raise exception 'el movimiento no existe' using errcode = 'P0002';
  end if;
  if v_m.anulada_motivo is not null then
    raise exception 'Este movimiento ya está anulado.' using errcode = 'P0001', hint = 'recargar';
  end if;
  select * into v_a from app.activo_fijo a where a.org_id = v_org and a.id = v_m.activo_id for update;
  if v_a.estado = 'baja' then
    raise exception '% está dado de baja: anula primero la baja.', v_a.codigo using errcode = 'P0001';
  end if;
  select m.tipo, m.fecha into v_otro from app.activo_movimiento m
  where m.org_id = v_org and m.activo_id = v_a.id and m.anulada_motivo is null and m.n > v_m.n order by m.n desc limit 1;
  if found then
    raise exception 'Anula primero % del %, que se registró después.', case v_otro.tipo when 'mejora' then 'la mejora' when 'deterioro' then 'el deterioro' else 'la reclasificación' end,
      to_char(v_otro.fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select max(l.hasta) into v_hasta from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = v_a.id and l.vivo and l.hasta >= v_m.fecha;
  if v_hasta is not null then
    raise exception 'Anula primero la depreciación al %: se calculó contando este movimiento.', to_char(v_hasta, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, v_m.fecha);
  if v_m.tipo = 'mejora' then
    select v_a.costo + d.mejoras - v_m.importe - d.acumulada - d.deterioro into v_neto from app.activo_depreciado(v_org) d where d.activo_id = v_a.id;
    if v_neto < v_a.valor_residual then
      raise exception 'Sin esta mejora, % valdría Bs %, menos que su valor residual (Bs %). Baja antes el valor residual en su ficha y vuelve a anular.',
        v_a.codigo, replace(v_neto::text, '.', ','), replace(v_a.valor_residual::text, '.', ',') using errcode = 'P0001';
    end if;
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  if v_m.tipo <> 'mejora' and v_m.asiento_id is not null then
    v_rev := app.revertir_asiento(v_m.asiento_id, v_m.fecha, 'Anulación: ' || v_motivo);
  end if;
  update app.activo_movimiento m set anulacion_id = v_rev, anulada_motivo = v_motivo where m.org_id = v_org and m.id = v_m.id;
  if v_m.tipo = 'reclasificacion' then
    -- Lo que no se deprecia vuelve sin vida propia ni residual, aunque después se hayan escrito.
    update app.activo_fijo a set categoria = v_m.categoria_antes, en_uso_desde = v_m.en_uso_antes,
      vida_util_anios = case when c.deprecia then coalesce(v_m.vida_antes, a.vida_util_anios) end,
      valor_residual = case when c.deprecia then coalesce(v_m.residual_antes, a.valor_residual) else 0 end
    from app.activo_categoria c
    where a.org_id = v_org and a.id = v_a.id and c.org_id = v_org and c.codigo = v_m.categoria_antes;
  elsif v_m.vida_despues is not null then
    -- Si la vida se volvió a cambiar en la ficha, esa queda.
    update app.activo_fijo a set vida_util_anios = v_m.vida_antes where a.org_id = v_org and a.id = v_a.id and a.vida_util_anios = v_m.vida_despues;
  end if;
end $$;

-- ---------------------------------------------------------------- cuentas del deterioro
drop function public.guardar_cuentas_activos(text, text);
create function public.guardar_cuentas_activos(p_ganancia text, p_perdida text, p_deterioro text default null, p_deterioro_acumulado text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.activos_candado(v_org);
  if p_ganancia is null or p_perdida is null then
    raise exception 'elige las dos cuentas: ganancia y pérdida' using errcode = 'P0001';
  end if;
  if (p_deterioro is null) <> (p_deterioro_acumulado is null) then
    raise exception 'elige las dos cuentas del deterioro: la del gasto y la del deterioro acumulado' using errcode = 'P0001';
  end if;
  if p_deterioro is null and exists (select 1 from app.org g where g.id = v_org and g.activo_deterioro is not null) then
    raise exception 'Las cuentas del deterioro se pueden cambiar, pero no vaciar: elige las dos.' using errcode = 'P0001';
  end if;
  -- Lo ya deteriorado está en esa cuenta del libro.
  if p_deterioro_acumulado is distinct from (select g.activo_deterioro_acumulado from app.org g where g.id = v_org) and p_deterioro_acumulado is not null
     and exists (select 1 from app.activo_movimiento m where m.org_id = v_org and m.tipo = 'deterioro' and m.anulada_motivo is null) then
    raise exception 'Ya hay deterioro registrado: la cuenta del deterioro acumulado no se cambia.' using errcode = 'P0001';
  end if;
  update app.org set activo_ganancia = app.activo_cuenta(v_org, p_ganancia, 'ingreso', 'acreedora', 'la ganancia por venta de activos'),
    activo_perdida = app.activo_cuenta(v_org, p_perdida, 'gasto', 'deudora', 'la pérdida por baja de activos'),
    activo_deterioro = app.activo_cuenta(v_org, p_deterioro, 'gasto', 'deudora', 'el gasto por deterioro'),
    activo_deterioro_acumulado = app.activo_cuenta(v_org, p_deterioro_acumulado, 'activo', 'acreedora', 'el deterioro acumulado')
  where id = v_org;
end $$;

-- ---------------------------------------------------------------- funciones que ya estaban
create function pg_temp.parchar_activos(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de las mejoras de activos («%»)', p_funcion, left(p_antes, 60);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- Con movimientos, lo que ellos cuentan queda fijo; el residual no pasa de lo que todavía vale.
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', $a$    if exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = v_id and l.vivo) then
      if (v_viejo.categoria,$a$,
  $d$    if exists (select 1 from app.activo_movimiento m where m.org_id = v_org and m.activo_id = v_id and m.anulada_motivo is null) then
      if (v_viejo.categoria, v_viejo.fecha_compra, v_viejo.costo, v_viejo.dep_inicial, v_viejo.dep_inicial_hasta, v_viejo.en_uso_desde) is distinct from (v_categoria, v_fecha, v_costo, v_dep, v_dep_hasta, v_uso) then
        raise exception '% tiene mejoras, reclasificaciones o deterioro registrados: la categoría, las fechas, el costo y lo ya depreciado no se cambian. Si están mal, anula antes esos movimientos.', v_viejo.codigo using errcode = 'P0001';
      end if;
      if v_residual > v_costo + (select d.mejoras - d.acumulada - d.deterioro from app.activo_depreciado(v_org) d where d.activo_id = v_id) then
        raise exception 'el valor residual es demasiado alto: con lo ya depreciado, % valdría menos que eso', v_viejo.codigo using errcode = 'P0001';
      end if;
    end if;
    if exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = v_id and l.vivo) then
      if (v_viejo.categoria,$d$);
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)',
  'if v_residual > v_costo - (select d.acumulada from app.activo_depreciado(v_org) d where d.activo_id = v_id) then',
  'if v_residual > v_costo + (select d.mejoras - d.acumulada - d.deterioro from app.activo_depreciado(v_org) d where d.activo_id = v_id) then');
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', 'd.acumulada >= v_viejo.costo - v_viejo.valor_residual)',
  'd.acumulada >= v_viejo.costo + d.mejoras - d.deterioro - v_viejo.valor_residual)');
-- Un terreno u obra comprado contra su cuenta ya no sale de ahí ni quitándole el asiento: para eso está «Reclasificar».
-- Va después de resolver el asiento escrito. Y un asiento con mejoras no se anota dos veces: el costo cabe en lo que queda libre.
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)', '  perform app.fijar_contexto_auditoria(v_motivo);',
  $d$  if v_id is not null and v_viejo.asiento_id is distinct from v_asiento
     and not exists (select 1 from app.asiento x where x.org_id = v_org and x.revierte_a = v_viejo.asiento_id)
     and exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_viejo.categoria and not c.deprecia
                 and app.activo_debe(v_org, v_viejo.asiento_id, c.cuenta_activo) > 0 and coalesce(app.activo_debe(v_org, v_asiento, c.cuenta_activo), 0) <= 0) then
    raise exception '% se compró contra la cuenta de su categoría, que no se deprecia: ese asiento no se quita ni el activo cambia de categoría desde aquí. Se hace como reclasificación, con «Reclasificar» en su ficha.', v_viejo.codigo using errcode = 'P0001';
  end if;
  select c.cuenta_activo into v_txt from app.activo_categoria c where c.org_id = v_org and c.codigo = coalesce(
    (select m.categoria_antes from app.activo_movimiento m where m.org_id = v_org and m.activo_id = v_id and m.tipo = 'reclasificacion' and m.anulada_motivo is null order by m.n limit 1),
    v_categoria);
  if exists (select 1 from app.activo_movimiento m where m.org_id = v_org and m.tipo = 'mejora' and m.anulada_motivo is null and m.asiento_id = v_asiento and m.cuenta = v_txt)
     and v_costo > app.activo_libre(v_org, v_asiento, v_txt, v_id) then
    raise exception 'Ese asiento ya está anotado como mejora: para el costo de este activo quedan Bs % sin anotar en la cuenta %.',
      replace(greatest(app.activo_libre(v_org, v_asiento, v_txt, v_id), 0)::text, '.', ','), v_txt using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);$d$);
select pg_temp.parchar_activos('public.guardar_activo(uuid, jsonb)',
  '% se compró contra la cuenta de su categoría, que no se deprecia: pasarlo a otra se hace como reclasificación, que todavía no está en el sistema.',
  '% se compró contra la cuenta de su categoría, que no se deprecia: ese asiento no se quita ni el activo cambia de categoría desde aquí. Se hace como reclasificación, con «Reclasificar» en su ficha.');

-- Las cuentas de una categoría con movimientos no cambian: lo registrado está en ellas.
select pg_temp.parchar_activos('public.guardar_activo_categoria(jsonb)', $a$  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo del cambio', 200, false);$a$,
  $d$  if exists (select 1 from app.activo_movimiento m join app.activo_fijo a on a.org_id = m.org_id and a.id = m.activo_id
             where m.org_id = v_org and m.anulada_motivo is null and v_codigo in (a.categoria, m.categoria_antes, m.categoria_despues))
     and exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_codigo
                 and (c.deprecia <> v_deprecia or c.cuenta_activo <> coalesce(v_activo, '') or c.cuenta_acumulada <> coalesce(v_acumulada, ''))) then
    raise exception 'La categoría % tiene mejoras, reclasificaciones o deterioro registrados: sus cuentas del activo y de la depreciación acumulada, y «se deprecia», no se cambian.', v_codigo using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo del cambio', 200, false);$d$);

-- La venta y la baja sacan el costo con sus mejoras, la depreciación y el deterioro.
select pg_temp.parchar_activos('public.dar_baja_activo(uuid, jsonb)', '  select * into v_c from app.activo_categoria c where c.org_id = v_org and c.codigo = v_a.categoria;',
  $d$  if exists (select 1 from app.activo_movimiento m where m.org_id = v_org and m.activo_id = p_id and m.anulada_motivo is null and m.fecha > v_fecha) then
    raise exception '% tiene un movimiento posterior a esa fecha: la baja no puede ser anterior.', v_a.codigo using errcode = 'P0001';
  end if;
  select * into v_c from app.activo_categoria c where c.org_id = v_org and c.codigo = v_a.categoria;$d$);
select pg_temp.parchar_activos('public.dar_baja_activo(uuid, jsonb)', 'v_a.asiento_id is not null or exists (',
  'v_a.asiento_id is not null or exists (select 1 from app.activo_movimiento m where m.org_id = v_org and m.activo_id = p_id and m.anulada_motivo is null) or exists (');
select pg_temp.parchar_activos('public.dar_baja_activo(uuid, jsonb)', 'elsif v_a.costo > 0 then', 'elsif v_a.costo + v_d.mejoras > 0 then');
select pg_temp.parchar_activos('public.dar_baja_activo(uuid, jsonb)', 'v_neto := v_a.costo - v_d.acumulada;', 'v_neto := v_a.costo + v_d.mejoras - v_d.acumulada - v_d.deterioro;');
select pg_temp.parchar_activos('public.dar_baja_activo(uuid, jsonb)', $a$(1, v_d.acumulada, jsonb_build_object('cuenta', v_c.cuenta_acumulada, 'debe', v_d.acumulada)),$a$,
  $d$(1, v_d.acumulada, jsonb_build_object('cuenta', v_c.cuenta_acumulada, 'debe', v_d.acumulada)),
        (1.5, v_d.deterioro, jsonb_build_object('cuenta', v_o.activo_deterioro_acumulado, 'debe', v_d.deterioro)),$d$);
select pg_temp.parchar_activos('public.dar_baja_activo(uuid, jsonb)', $a$(4, v_a.costo, jsonb_build_object('cuenta', v_c.cuenta_activo, 'haber', v_a.costo))$a$,
  $d$(4, v_a.costo + v_d.mejoras, jsonb_build_object('cuenta', v_c.cuenta_activo, 'haber', v_a.costo + v_d.mejoras))$d$);

-- Una depreciación con la que se registró un movimiento posterior no se anula antes que él.
select pg_temp.parchar_activos('public.anular_depreciacion(uuid, text)', $a$  perform app.fijar_contexto_auditoria(v_motivo);$a$,
  $d$  select a.codigo || ' del ' || to_char(m.fecha, 'DD/MM/YYYY') into v_otro
  from app.depreciacion_linea l join app.activo_movimiento m on m.org_id = v_org and m.activo_id = l.activo_id and m.anulada_motivo is null and m.fecha > l.hasta
  join app.activo_fijo a on a.org_id = v_org and a.id = m.activo_id
  where l.org_id = v_org and l.depreciacion_id = p_id order by m.fecha desc limit 1;
  if v_otro is not null then
    raise exception 'Anula primero la mejora, reclasificación o deterioro de %: se registró contando esta depreciación.', v_otro using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);$d$);

select pg_temp.parchar_activos('public.depreciacion_previa(date)', 'select a.id, a.codigo, a.nombre, c.nombre, a.costo,',
  'select a.id, a.codigo, a.nombre, c.nombre, a.costo + (select d.mejoras from app.activo_depreciado(v_org) d where d.activo_id = a.id),');

select pg_temp.parchar_activos('public.activos_configuracion()', $a$'perdida', (select g.activo_perdida from app.org g where g.id = v_org),$a$,
  $d$'perdida', (select g.activo_perdida from app.org g where g.id = v_org),
    'deterioro', (select g.activo_deterioro from app.org g where g.id = v_org), 'deterioro_acumulado', (select g.activo_deterioro_acumulado from app.org g where g.id = v_org),$d$);

select pg_temp.parchar_activos('public.activo_historial(uuid)', $a$    'depreciaciones', (select coalesce($a$,
  $d$    'movimientos', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'tipo', m.tipo, 'fecha', m.fecha, 'importe', m.importe, 'acumulada', m.acumulada,
        'de', (select c.nombre from app.activo_categoria c where c.org_id = v_org and c.codigo = m.categoria_antes),
        'a', (select c.nombre from app.activo_categoria c where c.org_id = v_org and c.codigo = m.categoria_despues),
        'vida', m.vida_despues, 'motivo', m.motivo, 'anulada', m.anulada_motivo, 'asiento_id', m.asiento_id, 'asiento', s.numero,
        'quien', (select u.email from auth.users u where u.id = m.creado_por)) order by m.n desc), '[]')
      from app.activo_movimiento m left join app.asiento s on s.org_id = v_org and s.id = m.asiento_id
      where m.org_id = v_org and m.activo_id = p_id),
    'depreciaciones', (select coalesce($d$);

select pg_temp.parchar_activos('public.asiento_ficha(uuid)', 'or exists (select 1 from app.depreciacion x where x.org_id = v_org and x.asiento_id = a.id) then ''Activos fijos''',
  'or exists (select 1 from app.depreciacion x where x.org_id = v_org and x.asiento_id = a.id)
        or exists (select 1 from app.activo_movimiento x where x.org_id = v_org and x.tipo <> ''mejora'' and x.asiento_id = a.id) then ''Activos fijos''');

-- Las dos cuentas nuevas: no se apagan por descuido ni cambian de código al pasar de plan.
select pg_temp.parchar_activos('app.cuentas_usos(uuid, text)', $a$(o.activo_perdida, 'la venta y baja de activos fijos'),$a$,
  $d$(o.activo_perdida, 'la venta y baja de activos fijos'),
      (o.activo_deterioro, 'el deterioro de activos fijos'), (o.activo_deterioro_acumulado, 'el deterioro de activos fijos'),$d$);
select pg_temp.parchar_activos('app.cuenta_codigo_fijo(uuid, text)', 'o.activo_ganancia, o.activo_perdida,', 'o.activo_ganancia, o.activo_perdida, o.activo_deterioro, o.activo_deterioro_acumulado,');
drop function pg_temp.parchar_activos(regprocedure, text, text);

-- ---------------------------------------------------------------- consultas
-- costo: el de compra. mejoras y deterioro: lo vigente hoy.
drop function public.activos_fijos();
create function public.activos_fijos() returns table (
  id uuid, codigo text, categoria text, categoria_nombre text, deprecia boolean, vida_util_anios int, nombre text,
  fecha_compra date, costo numeric, ubicacion text, responsable text, estado text, asiento_id uuid, asiento_numero bigint, asiento_fecha date, asiento_anulado boolean, baja_motivo text,
  dep_inicial numeric, dep_inicial_hasta date, acumulada numeric, depreciado_hasta date, con_depreciacion boolean,
  baja_fecha date, baja_asiento_id uuid, baja_asiento_numero bigint, baja_recibo text, baja_importe numeric,
  en_uso_desde date, valor_residual numeric, vida_propia int, mejoras numeric, deterioro numeric, con_movimientos boolean
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select a.id, a.codigo, a.categoria, c.nombre, c.deprecia, case when c.deprecia then coalesce(a.vida_util_anios, c.vida_util_anios) end, a.nombre, a.fecha_compra,
           a.costo, a.ubicacion, a.responsable, a.estado, s.id, s.numero, s.fecha,
           exists (select 1 from app.asiento x where x.org_id = a.org_id and x.revierte_a = s.id), a.baja_motivo,
           a.dep_inicial, a.dep_inicial_hasta, d.acumulada, d.hasta, exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = a.id and l.vivo),
           a.baja_fecha, b.id, b.numero, app.comprobante(o.serie, o.numero, o.fecha), a.baja_importe,
           a.en_uso_desde, a.valor_residual, a.vida_util_anios, d.mejoras, d.deterioro, d.movido is not null
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria
    join app.activo_depreciado(v_org) d on d.activo_id = a.id
    left join app.asiento s on s.org_id = a.org_id and s.id = a.asiento_id
    left join app.asiento b on b.org_id = a.org_id and b.id = a.baja_asiento_id
    left join app.operacion o on o.org_id = a.org_id and o.id = a.baja_operacion_id
    where a.org_id = v_org
    order by length(a.codigo), a.codigo; -- AF-10000 va después de AF-9999
end $$;

-- El registro a una fecha: el costo con las mejoras hasta ese día, la categoría que tenía entonces y el deterioro, contra los libros.
create or replace function public.reporte_activos(p_fecha date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > app.hoy(v_org) then
    raise exception 'La fecha del reporte no puede ser futura.' using errcode = 'P0001';
  end if;
  return (
    with d as (select l.activo_id, sum(l.importe) as importe, sum(l.importe) filter (where l.hasta >= date_trunc('year', p_fecha)) as periodo
                 from app.depreciacion_linea l where l.org_id = v_org and l.vivo and l.hasta <= p_fecha group by l.activo_id),
    m as (select x.* from app.activo_movimiento x where x.org_id = v_org and x.anulada_motivo is null),
    s as (select m.activo_id, coalesce(sum(m.importe) filter (where m.tipo = 'mejora'), 0) as mejoras, coalesce(sum(m.importe) filter (where m.tipo = 'deterioro'), 0) as deterioro
            from m where m.fecha <= p_fecha group by m.activo_id),
    a as (
      select a.codigo, a.nombre, a.id, a.fecha_compra, a.ubicacion, a.responsable, c.nombre as categoria_nombre, c.deprecia, c.cuenta_activo, c.cuenta_acumulada,
             case when c.deprecia then coalesce(case when v.hay then v.vida_antes else coalesce(k.vida_antes, a.vida_util_anios) end, c.vida_util_anios) end as vida,
             coalesce(k.residual_antes, a.valor_residual) as residual, a.costo + coalesce(s.mejoras, 0) as costo, coalesce(s.mejoras, 0) as mejoras, coalesce(s.deterioro, 0) as deterioro,
             a.dep_inicial + coalesce(d.importe, 0) as acumulada, coalesce(d.periodo, 0) as periodo
      from app.activo_fijo a
      -- La primera reclasificación posterior a la fecha dice dónde estaba el activo ese día; la primera mejora que amplió la vida, cuánta tenía.
      left join lateral (select m.categoria_antes, m.vida_antes, m.residual_antes from m where m.activo_id = a.id and m.tipo = 'reclasificacion' and m.fecha > p_fecha order by m.n limit 1) k on true
      left join lateral (select true as hay, m.vida_antes from m where m.activo_id = a.id and m.tipo = 'mejora' and m.vida_despues is not null and m.fecha > p_fecha order by m.n limit 1) v on true
      join app.activo_categoria c on c.org_id = v_org and c.codigo = coalesce(k.categoria_antes, a.categoria)
      left join d on d.activo_id = a.id
      left join s on s.activo_id = a.id
      where a.org_id = v_org and a.fecha_compra <= p_fecha and (a.estado <> 'baja' or a.baja_fecha > p_fecha)),
    r as (
      select x.cuenta, coalesce(sum(x.importe), 0) as registro from (
        select c.cuenta_activo as cuenta, a.costo as importe from app.activo_categoria c left join a on a.cuenta_activo = c.cuenta_activo where c.org_id = v_org
        union all
        select c.cuenta_acumulada, -a.acumulada from app.activo_categoria c left join a on a.cuenta_acumulada = c.cuenta_acumulada where c.org_id = v_org
        union all
        select g.activo_deterioro_acumulado, -a.deterioro from app.org g left join a on true where g.id = v_org) x
      where x.cuenta is not null group by x.cuenta)
    select jsonb_build_object(
      'fecha', p_fecha,
      -- El gasto del año de lo que ya no está: con esto el total es el del Mayor.
      'periodo_bajas', (select coalesce(sum(d.periodo), 0) from d where not exists (select 1 from a where a.id = d.activo_id)),
      'activos', (select coalesce(jsonb_agg(jsonb_build_object('codigo', a.codigo, 'nombre', a.nombre, 'categoria', a.categoria_nombre, 'vida', a.vida, 'deprecia', a.deprecia, 'fecha_compra', a.fecha_compra,
                                                               'ubicacion', a.ubicacion, 'responsable', a.responsable, 'costo', a.costo, 'mejoras', a.mejoras, 'residual', a.residual,
                                                               'periodo', a.periodo, 'acumulada', a.acumulada, 'deterioro', a.deterioro) order by a.categoria_nombre, length(a.codigo), a.codigo), '[]') from a),
      'movimientos', (select coalesce(jsonb_agg(jsonb_build_object('fecha', m.fecha, 'codigo', f.codigo, 'nombre', f.nombre, 'tipo', m.tipo, 'importe', m.importe, 'motivo', m.motivo,
                        'de', (select c.nombre from app.activo_categoria c where c.org_id = v_org and c.codigo = m.categoria_antes),
                        'a', (select c.nombre from app.activo_categoria c where c.org_id = v_org and c.codigo = m.categoria_despues),
                        'asiento_id', m.asiento_id, 'asiento', q.numero) order by m.fecha, m.n), '[]')
                      from m join app.activo_fijo f on f.org_id = v_org and f.id = m.activo_id left join app.asiento q on q.org_id = v_org and q.id = m.asiento_id
                      where m.fecha between date_trunc('year', p_fecha)::date and p_fecha),
      -- Con una categoría por cuenta del plan hay muchas sin nada en ningún lado: no se listan.
      'cuadre', (select coalesce(jsonb_agg(jsonb_build_object('cuenta', k.cuenta, 'registro', k.registro, 'libros', k.libros,
          'nombre', (select q.nombre from app.cuenta q join app.plan_cuentas p on p.org_id = q.org_id and p.id = q.plan_id where q.org_id = v_org and q.codigo = k.cuenta order by p.vigente_desde desc nulls last limit 1)) order by k.cuenta collate "C"), '[]')
        -- Sin cuenta no hay con qué comparar: nunca cuenta como coincidencia.
        || coalesce((select jsonb_build_array(jsonb_build_object('cuenta', null, 'nombre', 'Costo menos depreciación de categorías sin cuenta',
              'registro', coalesce(sum(a.costo) filter (where a.cuenta_activo is null), 0) - coalesce(sum(a.acumulada) filter (where a.cuenta_acumulada is null), 0), 'libros', null))
            from a having coalesce(sum(a.costo) filter (where a.cuenta_activo is null), 0) <> 0 or coalesce(sum(a.acumulada) filter (where a.cuenta_acumulada is null), 0) <> 0), '[]'::jsonb)
        from (select r.cuenta, r.registro, coalesce((select sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta q on q.org_id = v_org and q.id = l.cuenta_id
                join app.asiento s on s.org_id = v_org and s.id = l.asiento_id where l.org_id = v_org and q.codigo = r.cuenta and s.fecha <= p_fecha), 0) as libros from r) k
        where k.registro <> 0 or k.libros <> 0)));
end $$;

do $$
declare f text;
begin
  foreach f in array array['registrar_mejora(uuid, jsonb)', 'reclasificar_activo(uuid, jsonb)', 'registrar_deterioro(uuid, jsonb)', 'anular_movimiento_activo(uuid, text)',
                           'guardar_cuentas_activos(text, text, text, text)', 'activos_fijos()'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- plan de cuentas
-- Las del documento para el deterioro vienen apagadas en el plan modelo: se encienden con sus grupos, primero el de arriba. Se puede repetir.
-- Cuál usar se elige en Configuración, igual que las de venta y baja.
create function app.activos_plan_deterioro() returns void language plpgsql set search_path = '' as $$
declare
  v_id uuid;
begin
  perform app.fijar_contexto_auditoria('Deterioro de activos fijos, reglas del CEO, 26-dic-2026');
  for v_id in
    select c.id from app.cuenta c
    where not c.activa and exists (select 1 from unnest(array['1240201', '6410105']) e where starts_with(e, c.codigo))
      and exists (select 1 from app.cuenta h where h.org_id = c.org_id and h.plan_id = c.plan_id and h.codigo = '12401')
    order by length(c.codigo)
  loop
    update app.cuenta set activa = true where id = v_id;
  end loop;
end $$;
revoke all on function app.activos_plan_deterioro() from public, anon, authenticated;
select app.activos_plan_deterioro();

notify pgrst, 'reload schema';
