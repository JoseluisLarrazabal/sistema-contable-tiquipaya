-- ACT-02 y ACT-03: depreciación por periodo, venta y baja de activos fijos (docs/plan-activos.md).
-- Línea recta sobre el costo, por meses completos desde el mes de compra. El sistema calcula y propone; el asiento sale solo cuando Contabilidad lo registra.
-- Un activo nunca se deprecia dos veces el mismo mes ni más que su costo. Nada de esto mueve dinero: la venta se cobra con su recibo y aquí se enlaza.

-- ---------------------------------------------------------------- columnas
-- Las cuentas van por código, como en las reglas: el asiento las busca en el plan vigente de su fecha.
alter table app.activo_categoria
  add column cuenta_activo text,
  add column cuenta_gasto text,
  add column cuenta_acumulada text,
  add column fondo text,
  add constraint activo_categoria_cuentas check ((cuenta_gasto is null) = (cuenta_acumulada is null) and (deprecia or cuenta_gasto is null));

alter table app.activo_fijo
  -- Lo depreciado antes de usar el sistema y hasta qué mes: de ahí sigue el cálculo.
  add column dep_inicial numeric(18, 2) not null default 0,
  add column dep_inicial_hasta date,
  add column baja_fecha date,
  add column baja_asiento_id uuid,
  add column baja_operacion_id uuid,
  add column baja_importe numeric(18, 2), -- lo cobrado, en Bs según el libro
  add constraint activo_fijo_dep_inicial check (dep_inicial between 0 and costo and (dep_inicial = 0 or dep_inicial_hasta is not null)),
  add constraint activo_fijo_dep_hasta check (dep_inicial_hasta = (date_trunc('month', dep_inicial_hasta) + interval '1 month - 1 day')::date),
  add constraint activo_fijo_baja_datos check (estado = 'baja' or num_nonnulls(baja_fecha, baja_asiento_id, baja_operacion_id, baja_importe) = 0),
  add constraint activo_fijo_baja_recibo check ((baja_operacion_id is null) = (baja_importe is null) and (baja_operacion_id is null or baja_asiento_id is not null)),
  add foreign key (org_id, baja_asiento_id) references app.asiento (org_id, id),
  add foreign key (org_id, baja_operacion_id) references app.operacion (org_id, id);
create unique index activo_fijo_venta on app.activo_fijo (org_id, baja_operacion_id) where baja_operacion_id is not null; -- un recibo vende un solo activo
create index activo_fijo_baja_asiento on app.activo_fijo (org_id, baja_asiento_id);

alter table app.org add column activo_ganancia text, add column activo_perdida text;

create table app.depreciacion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  hasta date not null check (hasta = (date_trunc('month', hasta) + interval '1 month - 1 day')::date),
  asiento_id uuid not null,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulacion_id uuid,
  anulada_motivo text check (char_length(btrim(anulada_motivo)) between 1 and 200),
  constraint depreciacion_anulada check ((anulacion_id is null) = (anulada_motivo is null)),
  unique (org_id, id),
  unique (org_id, asiento_id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, anulacion_id) references app.asiento (org_id, id)
);
create table app.depreciacion_linea (
  org_id uuid not null,
  depreciacion_id uuid not null,
  activo_id uuid not null,
  hasta date not null,
  meses int not null check (meses > 0),
  importe numeric(18, 2) not null check (importe > 0),
  vivo boolean not null default true,
  primary key (depreciacion_id, activo_id),
  foreign key (org_id, depreciacion_id) references app.depreciacion (org_id, id),
  foreign key (org_id, activo_id) references app.activo_fijo (org_id, id)
);
create unique index depreciacion_linea_viva on app.depreciacion_linea (org_id, activo_id, hasta) where vivo; -- el mismo mes no se deprecia dos veces

alter table app.depreciacion enable row level security;
alter table app.depreciacion_linea enable row level security;
revoke all on app.depreciacion, app.depreciacion_linea from public, anon, authenticated;
create trigger no_borrar before delete on app.depreciacion for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.depreciacion_linea for each row execute function app.no_borrar();
select app.auditar_tabla('app.depreciacion');
select app.auditar_tabla('app.depreciacion_linea');
comment on table app.depreciacion is 'bitacora:{"modulo":"Activos","nombre":"depreciación","registro":["hasta"]}';
comment on table app.depreciacion_linea is 'bitacora:{"modulo":"Activos","nombre":"depreciación de un activo","registro":["hasta","importe"]}';

-- ---------------------------------------------------------------- ayudas
-- Todo lo que cambia un activo, su categoría o su depreciación va de a uno. Después del candado del plan y antes del periodo.
create function app.activos_candado(p_org uuid) returns void language plpgsql set search_path = '' as $$
begin
  perform app.bloquear_plan_compartido(p_org);
  perform pg_advisory_xact_lock(hashtextextended('activos:' || p_org::text, 0));
end $$;
revoke all on function app.activos_candado(uuid) from public, anon, authenticated;

create function app.activo_cuenta(p_org uuid, p_codigo text, p_clase app.clase_cuenta, p_naturaleza app.naturaleza_cuenta, p_que text) returns text
language plpgsql set search_path = '' as $$
declare
  v_c app.cuenta;
begin
  if p_codigo is null then
    return null;
  end if;
  select * into v_c from app.cuenta c where c.org_id = p_org and c.plan_id = app.plan_vigente(p_org, app.hoy(p_org)) and c.codigo = p_codigo;
  if not found or not v_c.imputable or not v_c.activa or v_c.clase <> p_clase or v_c.naturaleza <> p_naturaleza or v_c.moneda <> 'BOB' or v_c.requiere_auxiliar
     or app.cuenta_reservada(p_org, p_codigo) is not null then
    raise exception 'la cuenta % no sirve para %: elige una de la lista', p_codigo, p_que using errcode = 'P0001';
  end if;
  return p_codigo;
end $$;
revoke all on function app.activo_cuenta(uuid, text, app.clase_cuenta, app.naturaleza_cuenta, text) from public, anon, authenticated;

-- Lo depreciado de cada activo: lo que traía al empezar más lo registrado aquí, y hasta qué mes.
create function app.activo_depreciado(p_org uuid) returns table (activo_id uuid, acumulada numeric, hasta date) language sql stable set search_path = '' as $$
  select a.id, a.dep_inicial + coalesce(sum(l.importe), 0), greatest(a.dep_inicial_hasta, max(l.hasta))
  from app.activo_fijo a left join app.depreciacion_linea l on l.org_id = a.org_id and l.activo_id = a.id and l.vivo
  where a.org_id = p_org group by a.id
$$;
revoke all on function app.activo_depreciado(uuid) from public, anon, authenticated;

-- Lo que falta depreciar hasta un fin de mes. El saldo por depreciar se reparte entre los meses de vida que quedan: si la vida útil cambia, el cambio
-- vale hacia adelante; y el último mes se lleva los centavos. El mes de compra cuenta entero.
create function app.depreciacion_calculo(p_org uuid, p_hasta date) returns table (activo_id uuid, categoria text, acumulada numeric, meses int, importe numeric)
language sql stable set search_path = '' as $$
  select z.id, z.categoria, z.acumulada, least(z.meses, greatest(z.quedan, 1)),
         case when z.meses >= z.quedan then z.saldo else round(z.saldo * z.meses / z.quedan, 2) end
  from (
    select a.id, a.categoria, d.acumulada, a.costo - d.acumulada as saldo,
           ((extract(year from p_hasta) - extract(year from x.desde)) * 12 + extract(month from p_hasta) - extract(month from x.desde) + 1)::int as meses,
           (c.vida_util_anios * 12 - ((extract(year from x.desde) - extract(year from a.fecha_compra)) * 12 + extract(month from x.desde) - extract(month from a.fecha_compra)))::int as quedan
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria and c.deprecia
    join app.activo_depreciado(p_org) d on d.activo_id = a.id
    cross join lateral (select greatest(date_trunc('month', a.fecha_compra)::date, d.hasta + 1) as desde) x
    where a.org_id = p_org and a.estado <> 'baja') z
  where z.meses > 0 and z.saldo > 0 and (z.meses >= z.quedan or round(z.saldo * z.meses / z.quedan, 2) > 0)
$$;
revoke all on function app.depreciacion_calculo(uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- categorías y activos: campos nuevos
do $$
declare
  v_def text;
begin
  create function pg_temp.parchar(p_def text, p_antes text, p_despues text) returns text language plpgsql as $f$
  begin
    if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> 1 then
      raise exception 'activos fijos cambió: revisar la migración de la depreciación (%)', left(p_antes, 60);
    end if;
    return replace(p_def, p_antes, p_despues);
  end $f$;

  v_def := pg_get_functiondef('public.guardar_activo_categoria(jsonb)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '''vida_util_anios''], ''la categoría de activo'');', '''vida_util_anios'', ''cuenta_activo'', ''cuenta_gasto'', ''cuenta_acumulada'', ''fondo''], ''la categoría de activo'');
  perform app.activos_candado(v_org);');
  v_def := pg_temp.parchar(v_def, '  insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios)
  values (v_org, v_codigo, v_nombre, v_deprecia, v_vida)
  on conflict (org_id, codigo) do update set nombre = excluded.nombre, deprecia = excluded.deprecia, vida_util_anios = excluded.vida_util_anios;',
'  v_activo := app.activo_cuenta(v_org, app.obl_texto(p_datos -> ''cuenta_activo'', ''la cuenta del activo'', 20, false), ''activo'', ''deudora'', ''el costo del activo'');
  v_gasto := app.activo_cuenta(v_org, app.obl_texto(p_datos -> ''cuenta_gasto'', ''la cuenta de gasto'', 20, false), ''gasto'', ''deudora'', ''el gasto de depreciación'');
  v_acumulada := app.activo_cuenta(v_org, app.obl_texto(p_datos -> ''cuenta_acumulada'', ''la cuenta de depreciación acumulada'', 20, false), ''activo'', ''acreedora'', ''la depreciación acumulada'');
  if not v_deprecia and num_nonnulls(v_gasto, v_acumulada) > 0 then
    raise exception ''una categoría que no se deprecia va sin cuentas de depreciación'' using errcode = ''P0001'';
  end if;
  if (v_gasto is null) <> (v_acumulada is null) then
    raise exception ''elige las dos cuentas de la depreciación: la de gasto y la acumulada'' using errcode = ''P0001'';
  end if;
  v_fondo := app.obl_texto(p_datos -> ''fondo'', ''el fondo'', 20, false);
  if v_fondo is not null and not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.codigo = v_fondo) then
    raise exception ''el fondo % no existe'', v_fondo using errcode = ''P0002'';
  end if;
  -- El costo y lo acumulado ya están en esas cuentas del libro: cambiarlas aquí los dejaría en la vieja.
  if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_codigo
               and (c.cuenta_activo <> coalesce(v_activo, '''') or c.cuenta_acumulada <> coalesce(v_acumulada, ''''))
               and exists (select 1 from app.activo_fijo a where a.org_id = v_org and a.categoria = v_codigo
                             and (a.baja_asiento_id is not null or exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = a.id and l.vivo)))) then
    raise exception ''La categoría % ya tiene depreciación o bajas registradas: sus cuentas del activo y de la depreciación acumulada no se cambian.'', v_codigo using errcode = ''P0001'';
  end if;
  if not v_deprecia and exists (select 1 from app.activo_fijo a join app.activo_depreciado(v_org) d on d.activo_id = a.id where a.org_id = v_org and a.categoria = v_codigo and d.acumulada > 0) then
    raise exception ''La categoría % tiene activos con depreciación: no puede pasar a no depreciarse.'', v_codigo using errcode = ''P0001'';
  end if;
  insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios, cuenta_activo, cuenta_gasto, cuenta_acumulada, fondo)
  values (v_org, v_codigo, v_nombre, v_deprecia, v_vida, v_activo, v_gasto, v_acumulada, v_fondo)
  on conflict (org_id, codigo) do update set nombre = excluded.nombre, deprecia = excluded.deprecia, vida_util_anios = excluded.vida_util_anios,
    cuenta_activo = excluded.cuenta_activo, cuenta_gasto = excluded.cuenta_gasto, cuenta_acumulada = excluded.cuenta_acumulada, fondo = excluded.fondo;');
  v_def := pg_temp.parchar(v_def, '  v_vida numeric;', '  v_vida numeric;
  v_activo text;
  v_gasto text;
  v_acumulada text;
  v_fondo text;');
  execute v_def;

  v_def := pg_get_functiondef('public.guardar_activo(uuid, jsonb)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '''asiento_anio'', ''estado''], ''el activo'');', '''asiento_anio'', ''estado'', ''dep_inicial'', ''dep_inicial_hasta''], ''el activo'');
  perform app.activos_candado(v_org);');
  v_def := pg_temp.parchar(v_def, '  v_viejo app.activo_fijo;', '  v_viejo app.activo_fijo;
  v_dep numeric;
  v_dep_hasta date;');
  v_def := pg_temp.parchar(v_def, '  v_ubicacion := app.obl_texto(', '  v_dep := coalesce(app.num_json(p_datos -> ''dep_inicial'', ''lo ya depreciado'', 2), 0);
  v_dep_hasta := app.obl_fecha(p_datos -> ''dep_inicial_hasta'', ''el mes hasta el que ya se depreció'');
  v_dep_hasta := (date_trunc(''month'', v_dep_hasta) + interval ''1 month - 1 day'')::date;
  if v_dep > v_costo then
    raise exception ''lo ya depreciado no puede ser más que el costo'' using errcode = ''P0001'';
  end if;
  if (v_dep > 0 and v_dep_hasta is null) or v_dep_hasta < v_fecha or v_dep_hasta > (date_trunc(''month'', app.hoy(v_org)) + interval ''1 month - 1 day'')::date then
    raise exception ''indica hasta qué mes está depreciado: desde el mes de la compra y no más allá de este mes'' using errcode = ''P0001'';
  end if;
  if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_categoria and not c.deprecia) and (v_dep > 0 or v_dep_hasta is not null) then
    raise exception ''la categoría % no se deprecia: deja vacío lo ya depreciado'', v_categoria using errcode = ''P0001'';
  end if;
  v_ubicacion := app.obl_texto(');
  v_def := pg_temp.parchar(v_def, '      raise exception ''un activo dado de baja ya no se corrige'' using errcode = ''P0001'';
    end if;', '      raise exception ''un activo dado de baja ya no se corrige'' using errcode = ''P0001'';
    end if;
    if (v_viejo.categoria, v_viejo.fecha_compra, v_viejo.costo, v_viejo.dep_inicial, v_viejo.dep_inicial_hasta) is distinct from (v_categoria, v_fecha, v_costo, v_dep, v_dep_hasta)
       and exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = v_id and l.vivo) then
      raise exception ''% ya tiene depreciación registrada: la categoría, la fecha de compra, el costo y lo ya depreciado no se cambian. Si están mal, anula antes su depreciación.'', v_viejo.codigo using errcode = ''P0001'';
    end if;');
  v_def := pg_temp.parchar(v_def, 'estado = coalesce(v_estado, a.estado)', 'estado = coalesce(v_estado, a.estado), dep_inicial = v_dep, dep_inicial_hasta = v_dep_hasta');
  v_def := pg_temp.parchar(v_def, 'responsable, estado, asiento_id)', 'responsable, estado, asiento_id, dep_inicial, dep_inicial_hasta)');
  v_def := pg_temp.parchar(v_def, 'coalesce(v_estado, ''en_uso''), v_asiento)', 'coalesce(v_estado, ''en_uso''), v_asiento, v_dep, v_dep_hasta)');
  execute v_def;

  -- El libro dice de dónde sale cada asiento.
  v_def := pg_get_functiondef('public.asiento_ficha(uuid)'::regprocedure);
  v_def := pg_temp.parchar(v_def, 'x.org_id = v_org and x.asiento_id = a.id) then ''Activos fijos''', 'x.org_id = v_org and a.id in (x.asiento_id, x.baja_asiento_id))
        or exists (select 1 from app.depreciacion x where x.org_id = v_org and x.asiento_id = a.id) then ''Activos fijos''');
  execute v_def;

  -- Una cuenta que usan los activos no se apaga por descuido.
  v_def := pg_get_functiondef('app.cuenta_usos(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '    select ''el cierre de gestión'' from', '    select ''los activos fijos de «'' || c.nombre || ''»'' from app.activo_categoria c where c.org_id = p_org and p_codigo in (c.cuenta_activo, c.cuenta_gasto, c.cuenta_acumulada)
    union
    select ''la venta y baja de activos fijos'' from app.org o where o.id = p_org and p_codigo in (o.activo_ganancia, o.activo_perdida)
    union
    select ''el cierre de gestión'' from');
  execute v_def;

  -- Lo cobrado al vender un activo es de inversión, igual que lo pagado al comprarlo.
  v_def := pg_get_functiondef('public.flujo_efectivo(date)'::regprocedure);
  v_def := pg_temp.parchar(v_def, 'else app.flujo_actividad(c.clase, c.codigo) end as actividad', 'when c.codigo = (select g.activo_ganancia from app.org g where g.id = v_org) then ''inversion'' else app.flujo_actividad(c.clase, c.codigo) end as actividad');
  execute v_def;
  drop function pg_temp.parchar(text, text, text);
end $$;

-- Las cuentas de la venta o la baja: ganancia (ingreso) y pérdida (gasto).
create function public.guardar_cuentas_activos(p_ganancia text, p_perdida text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.activos_candado(v_org);
  if p_ganancia is null or p_perdida is null then
    raise exception 'elige las dos cuentas: ganancia y pérdida' using errcode = 'P0001';
  end if;
  update app.org set activo_ganancia = app.activo_cuenta(v_org, p_ganancia, 'ingreso', 'acreedora', 'la ganancia por venta de activos'),
                     activo_perdida = app.activo_cuenta(v_org, p_perdida, 'gasto', 'deudora', 'la pérdida por baja de activos') where id = v_org;
end $$;

-- ---------------------------------------------------------------- ACT-02: depreciación
-- p_hasta: último día de un mes ya terminado (o que termina hoy). Trae lo que se registraría y lo que falta configurar.
create function public.depreciacion_previa(p_hasta date) returns table (activo_id uuid, codigo text, nombre text, categoria text, costo numeric, acumulada numeric, meses int, importe numeric, falta text, sin_compra boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return query
    select a.id, a.codigo, a.nombre, c.nombre, a.costo, k.acumulada, k.meses, k.importe,
           case when c.cuenta_gasto is null or c.cuenta_activo is null then 'cuentas' when c.fondo is null then 'fondo' end,
           a.asiento_id is null and a.dep_inicial_hasta is null -- puede ser un activo que solo se controla y no está en los libros
    from app.depreciacion_calculo(v_org, p_hasta) k
    join app.activo_fijo a on a.org_id = v_org and a.id = k.activo_id
    join app.activo_categoria c on c.org_id = v_org and c.codigo = k.categoria
    order by length(a.codigo), a.codigo;
end $$;

-- p_total: el que se vio en pantalla. Si otra persona cambió algo entretanto, no se registra un importe que nadie revisó.
create function public.registrar_depreciacion(p_hasta date, p_total numeric) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_total numeric;
  v_falta text;
  v_anterior date;
  v_lineas jsonb;
  v_asiento uuid;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.activos_candado(v_org);
  if p_hasta is null or not isfinite(p_hasta) or p_hasta <> (date_trunc('month', p_hasta) + interval '1 month - 1 day')::date or p_hasta > app.hoy(v_org) then
    raise exception 'La depreciación se registra al último día de un mes ya terminado.' using errcode = 'P0001';
  end if;
  -- Lo de un año se registra en ese año mientras siga abierto: junto con el siguiente, su gasto caería en el año equivocado.
  v_anterior := (date_trunc('year', p_hasta) - interval '1 day')::date;
  if exists (select 1 from app.periodo p where p.org_id = v_org and p.fecha_fin = v_anterior and p.estado = 'abierto')
     and exists (select 1 from app.depreciacion_calculo(v_org, v_anterior)) then
    raise exception 'Registra primero la depreciación al %: hay meses de ese año sin depreciar.', to_char(v_anterior, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select sum(k.importe), string_agg(distinct c.nombre, ', ') filter (where num_nulls(c.cuenta_gasto, c.cuenta_activo, c.fondo) > 0) into v_total, v_falta
  from app.depreciacion_calculo(v_org, p_hasta) k join app.activo_categoria c on c.org_id = v_org and c.codigo = k.categoria;
  if v_total is null then
    raise exception 'No queda nada por depreciar al %.', to_char(p_hasta, 'DD/MM/YYYY') using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_falta is not null then
    raise exception 'Faltan las cuentas o el fondo de: %. Se eligen en Configuración, Activos fijos.', v_falta using errcode = 'P0001';
  end if;
  if v_total is distinct from p_total then
    raise exception 'El cálculo cambió desde que abriste la página: recárgala y revisa los importes.' using errcode = 'P0001', hint = 'recargar';
  end if;
  select jsonb_agg(x.l order by x.lado, x.cuenta, x.fondo) into v_lineas from (
    select 1 as lado, c.cuenta_gasto as cuenta, c.fondo, jsonb_build_object('cuenta', c.cuenta_gasto, 'debe', sum(k.importe), 'centro_costo', c.fondo) as l
    from app.depreciacion_calculo(v_org, p_hasta) k join app.activo_categoria c on c.org_id = v_org and c.codigo = k.categoria group by c.cuenta_gasto, c.fondo
    union all
    select 2, c.cuenta_acumulada, null, jsonb_build_object('cuenta', c.cuenta_acumulada, 'haber', sum(k.importe))
    from app.depreciacion_calculo(v_org, p_hasta) k join app.activo_categoria c on c.org_id = v_org and c.codigo = k.categoria group by c.cuenta_acumulada) x;
  v_asiento := app.crear_asiento(p_hasta, 'ajuste', 'Depreciación de activos fijos al ' || to_char(p_hasta, 'DD/MM/YYYY'), v_lineas);
  insert into app.depreciacion (org_id, hasta, asiento_id) values (v_org, p_hasta, v_asiento) returning id into v_id;
  insert into app.depreciacion_linea (org_id, depreciacion_id, activo_id, hasta, meses, importe)
  select v_org, v_id, k.activo_id, p_hasta, k.meses, k.importe from app.depreciacion_calculo(v_org, p_hasta) k;
  -- La del último día del año es un ajuste de cierre: entra como tal en el balance ajustado.
  insert into app.ajuste_cierre (org_id, asiento_id, tipo)
  select v_org, v_asiento, 'depreciacion' from app.gestion g
  where g.org_id = v_org and g.fecha_fin = p_hasta
    and coalesce((select t.activo from app.ajuste_tipo t where t.org_id = v_org and t.tipo = 'depreciacion'), true);
  return jsonb_build_object('id', v_id, 'asiento_id', v_asiento, 'numero', (select a.numero from app.asiento a where a.org_id = v_org and a.id = v_asiento), 'total', v_total);
end $$;

-- Se anula con el asiento contrario de la misma fecha, así el mes queda como si no se hubiera registrado y se puede volver a calcular.
create function public.anular_depreciacion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_d app.depreciacion;
  v_otro text;
  v_rev uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  perform app.activos_candado(v_org);
  select * into v_d from app.depreciacion d where d.org_id = v_org and d.id = p_id;
  if not found then
    raise exception 'la depreciación no existe' using errcode = 'P0002';
  end if;
  if v_d.anulacion_id is not null then
    raise exception 'Esta depreciación ya está anulada.' using errcode = 'P0001', hint = 'recargar';
  end if;
  select min(a.codigo) into v_otro from app.depreciacion_linea l join app.activo_fijo a on a.org_id = v_org and a.id = l.activo_id
  where l.org_id = v_org and l.depreciacion_id = p_id and a.estado = 'baja';
  if v_otro is not null then
    raise exception '% se dio de baja con esta depreciación: anula primero la baja.', v_otro using errcode = 'P0001';
  end if;
  select to_char(max(x.hasta), 'DD/MM/YYYY') into v_otro from app.depreciacion_linea l
  join app.depreciacion_linea x on x.org_id = v_org and x.activo_id = l.activo_id and x.vivo and x.hasta > l.hasta
  where l.org_id = v_org and l.depreciacion_id = p_id;
  if v_otro is not null then
    raise exception 'Anula primero la depreciación al %: parte de esta.', v_otro using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  v_rev := app.revertir_asiento(v_d.asiento_id, v_d.hasta, 'Anulación: ' || v_motivo);
  update app.depreciacion d set anulacion_id = v_rev, anulada_motivo = v_motivo where d.org_id = v_org and d.id = p_id;
  update app.depreciacion_linea l set vivo = false where l.org_id = v_org and l.depreciacion_id = p_id;
end $$;

create function public.depreciaciones() returns table (id uuid, hasta date, activos bigint, total numeric, asiento_id uuid, asiento_numero bigint, creado timestamptz, por text, anulada_motivo text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select d.id, d.hasta, count(*), sum(l.importe), d.asiento_id, s.numero, d.created_at, (select u.email::text from auth.users u where u.id = d.creado_por), d.anulada_motivo
    from app.depreciacion d join app.depreciacion_linea l on l.org_id = d.org_id and l.depreciacion_id = d.id
    join app.asiento s on s.org_id = d.org_id and s.id = d.asiento_id
    where d.org_id = v_org group by d.id, s.numero order by d.hasta desc, d.created_at desc;
end $$;

-- ---------------------------------------------------------------- ACT-03: venta y baja
-- Los recibos que cobraron la venta de un activo: los que acreditaron la cuenta de ganancia y todavía no se enlazaron.
create function app.activo_recibos(p_org uuid) returns table (operacion_id uuid, fecha date, importe numeric, fondo text, fondos bigint) language sql stable set search_path = '' as $$
  select o.id, o.fecha, sum(l.haber - l.debe), min(f.codigo), count(distinct coalesce(f.codigo, ''))
  from app.org g
  join app.asiento_linea l on l.org_id = g.id
  join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id and c.codigo = g.activo_ganancia
  join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  join app.operacion o on o.org_id = a.org_id and o.id = a.operacion_id and o.revierte_a is null
  left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
  where g.id = p_org and not exists (select 1 from app.operacion z where z.org_id = p_org and z.revierte_a = o.id)
    and not exists (select 1 from app.activo_fijo x where x.org_id = p_org and x.baja_operacion_id = o.id)
  group by o.id, o.fecha having sum(l.haber - l.debe) > 0
$$;
revoke all on function app.activo_recibos(uuid) from public, anon, authenticated;

create function public.activos_configuracion() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return jsonb_build_object(
    'ganancia', (select g.activo_ganancia from app.org g where g.id = v_org), 'perdida', (select g.activo_perdida from app.org g where g.id = v_org),
    -- Las mismas cuentas que admite app.activo_cuenta.
    'cuentas', (select coalesce(jsonb_agg(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre, 'para', case when c.clase = 'activo' and c.naturaleza = 'acreedora' then 'acumulada' else c.clase::text end) order by c.codigo collate "C"), '[]')
                from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and c.imputable and c.activa and c.moneda = 'BOB' and not c.requiere_auxiliar
                  and (c.clase, c.naturaleza) in (('activo', 'deudora'), ('activo', 'acreedora'), ('ingreso', 'acreedora'), ('gasto', 'deudora')) and app.cuenta_reservada(v_org, c.codigo) is null),
    'fondos', (select coalesce(jsonb_agg(jsonb_build_object('codigo', f.codigo, 'nombre', f.nombre, 'cerrado', coalesce(f.vigente_hasta < app.hoy(v_org), false)) order by f.codigo), '[]') from app.centro_costo f where f.org_id = v_org),
    'recibos', (select coalesce(jsonb_agg(jsonb_build_object('id', r.operacion_id, 'recibo', app.comprobante(o.serie, o.numero, o.fecha), 'fecha', r.fecha, 'importe', r.importe) order by r.fecha desc), '[]')
                from app.activo_recibos(v_org) r join app.operacion o on o.org_id = v_org and o.id = r.operacion_id));
end $$;

-- p_datos: fecha, motivo, recibo (el de la venta, si se vendió) y sin_asiento (un activo que nunca estuvo en los libros).
-- Asiento: sale el costo y su depreciación acumulada. Lo que valía todavía se descuenta de lo cobrado (la ganancia queda por la diferencia) y lo que no alcanza es pérdida.
drop function public.dar_baja_activo(uuid, text);
create function public.dar_baja_activo(p_id uuid, p_datos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_o app.org;
  v_a app.activo_fijo;
  v_c app.activo_categoria;
  v_d record;
  v_r record;
  v_motivo text;
  v_fecha date;
  v_recibo text;
  v_sin boolean;
  v_neto numeric;
  v_cobrado numeric := 0;
  v_fondo text; -- el del recibo de la venta
  v_mes date;
  v_asiento uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['fecha', 'motivo', 'recibo', 'sin_asiento'], 'la baja');
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo de la baja', 200, true);
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'la fecha de la baja');
  v_recibo := app.obl_texto(p_datos -> 'recibo', 'el recibo de la venta', 36, false);
  v_sin := coalesce(p_datos -> 'sin_asiento' = 'true'::jsonb, false);
  perform app.activos_candado(v_org);
  select * into v_a from app.activo_fijo a where a.org_id = v_org and a.id = p_id for update;
  if not found then
    raise exception 'el activo no existe' using errcode = 'P0002';
  end if;
  if v_a.estado = 'baja' then
    raise exception 'este activo ya está dado de baja' using errcode = 'P0001';
  end if;
  if v_fecha is null or v_fecha > app.hoy(v_org) or v_fecha < v_a.fecha_compra then
    raise exception 'la fecha de la baja va entre la de la compra y hoy' using errcode = 'P0001';
  end if;
  select * into v_c from app.activo_categoria c where c.org_id = v_org and c.codigo = v_a.categoria;
  select * into v_d from app.activo_depreciado(v_org) d where d.activo_id = p_id;

  if v_sin then
    if v_recibo is not null or v_a.asiento_id is not null or exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = p_id and l.vivo) then
      raise exception 'Este activo está en los libros: su baja lleva asiento.' using errcode = 'P0001';
    end if;
  elsif v_a.costo > 0 then
    v_mes := (date_trunc('month', v_fecha) - interval '1 day')::date;
    if v_d.hasta > (date_trunc('month', v_fecha) + interval '1 month - 1 day')::date then
      raise exception '% ya está depreciado hasta el %: la baja no puede ser de un mes anterior.', v_a.codigo, to_char(v_d.hasta, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    if exists (select 1 from app.depreciacion_calculo(v_org, v_mes) k where k.activo_id = p_id) then
      raise exception 'Registra primero la depreciación al %: a % le faltan meses.', to_char(v_mes, 'DD/MM/YYYY'), v_a.codigo using errcode = 'P0001';
    end if;
    if v_c.cuenta_activo is null or (v_d.acumulada > 0 and v_c.cuenta_acumulada is null) then
      raise exception 'Faltan las cuentas de la categoría %. Se eligen en Configuración, Activos fijos.', v_c.nombre using errcode = 'P0001';
    end if;
    select * into v_o from app.org g where g.id = v_org;
    v_neto := v_a.costo - v_d.acumulada;
    if v_recibo is not null then
      -- El recibo no se anula mientras tanto: anular_recibos toma esta misma fila.
      perform 1 from app.operacion o where o.org_id = v_org and o.id::text = v_recibo for update;
      select * into v_r from app.activo_recibos(v_org) r where r.operacion_id::text = v_recibo;
      if not found then
        raise exception 'Ese recibo no es de la venta de un activo, está anulado o ya se usó: recarga la página.' using errcode = 'P0002', hint = 'recargar';
      end if;
      if v_r.fondos <> 1 then
        raise exception 'El recibo de la venta reparte su importe en varios fondos: la venta de un activo va a uno solo.' using errcode = 'P0001';
      end if;
      if extract(year from v_r.fecha) <> extract(year from v_fecha) then
        raise exception 'El recibo de la venta es del % y la baja del %: tienen que ser del mismo año, o la ganancia queda repartida en dos.', to_char(v_r.fecha, 'DD/MM/YYYY'), to_char(v_fecha, 'DD/MM/YYYY') using errcode = 'P0001';
      end if;
      v_cobrado := v_r.importe;
      v_fondo := v_r.fondo;
    end if;
    if v_neto > v_cobrado and (v_o.activo_perdida is null or v_c.fondo is null) then
      raise exception 'Falta elegir la cuenta de pérdida o el fondo de la categoría %, en Configuración, Activos fijos.', v_c.nombre using errcode = 'P0001';
    end if;
    v_asiento := app.crear_asiento(v_fecha, 'ajuste', left(case when v_recibo is null then 'Baja de ' else 'Venta de ' end || v_a.codigo || ' ' || v_a.nombre || ': ' || v_motivo, 500), (
      select jsonb_agg(x.l order by x.n) from (values
        (1, v_d.acumulada, jsonb_build_object('cuenta', v_c.cuenta_acumulada, 'debe', v_d.acumulada)),
        (2, least(v_neto, v_cobrado), jsonb_build_object('cuenta', v_o.activo_ganancia, 'debe', least(v_neto, v_cobrado), 'centro_costo', v_fondo)),
        (3, v_neto - v_cobrado, jsonb_build_object('cuenta', v_o.activo_perdida, 'debe', v_neto - v_cobrado, 'centro_costo', v_c.fondo)),
        (4, v_a.costo, jsonb_build_object('cuenta', v_c.cuenta_activo, 'haber', v_a.costo))) x (n, importe, l) where x.importe > 0));
  elsif v_recibo is not null then
    raise exception 'Un activo sin costo no lleva recibo de venta en su baja.' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.activo_fijo a set estado = 'baja', baja_motivo = v_motivo, baja_fecha = v_fecha, baja_asiento_id = v_asiento, baja_operacion_id = v_recibo::uuid,
    baja_importe = case when v_recibo is not null then v_cobrado end
  where a.org_id = v_org and a.id = p_id;
end $$;

-- La baja se deshace con el asiento contrario de su misma fecha; el activo vuelve a estar en uso y el recibo queda libre.
create function public.anular_baja_activo(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_a app.activo_fijo;
  v_motivo text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  perform app.activos_candado(v_org);
  select * into v_a from app.activo_fijo a where a.org_id = v_org and a.id = p_id for update;
  if not found then
    raise exception 'el activo no existe' using errcode = 'P0002';
  end if;
  if v_a.estado <> 'baja' then
    raise exception 'Este activo no está dado de baja.' using errcode = 'P0001', hint = 'recargar';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  if v_a.baja_asiento_id is not null then
    perform app.revertir_asiento(v_a.baja_asiento_id, v_a.baja_fecha, 'Anulación: ' || v_motivo);
  end if;
  update app.activo_fijo a set estado = 'en_uso', baja_motivo = null, baja_fecha = null, baja_asiento_id = null, baja_operacion_id = null, baja_importe = null where a.org_id = v_org and a.id = p_id;
end $$;

-- El recibo de una venta ya enlazada no se anula suelto: el asiento de la baja cuenta con ese dinero.
create function app.operacion_activo() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_cod text;
begin
  select a.codigo into v_cod from app.activo_fijo a where a.org_id = new.org_id and a.baja_operacion_id = new.revierte_a;
  if found then
    raise exception 'Este recibo es la venta del activo %: anula primero la baja, en Contabilidad, Activos fijos.', v_cod using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function app.operacion_activo() from public, anon, authenticated;
create trigger activo_vendido before insert on app.operacion for each row when (new.revierte_a is not null) execute function app.operacion_activo();

-- ---------------------------------------------------------------- consultas
drop function public.activos_fijos();
create function public.activos_fijos() returns table (
  id uuid, codigo text, categoria text, categoria_nombre text, deprecia boolean, vida_util_anios int, nombre text,
  fecha_compra date, costo numeric, ubicacion text, responsable text, estado text, asiento_id uuid, asiento_numero bigint, asiento_fecha date, asiento_anulado boolean, baja_motivo text,
  dep_inicial numeric, dep_inicial_hasta date, acumulada numeric, depreciado_hasta date, con_depreciacion boolean,
  baja_fecha date, baja_asiento_id uuid, baja_asiento_numero bigint, baja_recibo text, baja_importe numeric
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select a.id, a.codigo, a.categoria, c.nombre, c.deprecia, c.vida_util_anios, a.nombre, a.fecha_compra,
           a.costo, a.ubicacion, a.responsable, a.estado, s.id, s.numero, s.fecha,
           exists (select 1 from app.asiento x where x.org_id = a.org_id and x.revierte_a = s.id), a.baja_motivo,
           a.dep_inicial, a.dep_inicial_hasta, d.acumulada, d.hasta, exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = a.id and l.vivo),
           a.baja_fecha, b.id, b.numero, app.comprobante(o.serie, o.numero, o.fecha), a.baja_importe
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria
    join app.activo_depreciado(v_org) d on d.activo_id = a.id
    left join app.asiento s on s.org_id = a.org_id and s.id = a.asiento_id
    left join app.asiento b on b.org_id = a.org_id and b.id = a.baja_asiento_id
    left join app.operacion o on o.org_id = a.org_id and o.id = a.baja_operacion_id
    where a.org_id = v_org
    order by length(a.codigo), a.codigo; -- AF-10000 va después de AF-9999
end $$;

drop function public.activo_categorias();
create function public.activo_categorias() returns table (
  codigo text, nombre text, deprecia boolean, vida_util_anios int, cuenta_activo text, cuenta_gasto text, cuenta_acumulada text, fondo text, en_uso bigint
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  return query
    select c.codigo, c.nombre, c.deprecia, c.vida_util_anios, c.cuenta_activo, c.cuenta_gasto, c.cuenta_acumulada, c.fondo,
           (select count(*) from app.activo_fijo a where a.org_id = v_org and a.categoria = c.codigo)
    from app.activo_categoria c
    where c.org_id = v_org
    order by c.nombre;
end $$;

-- La vida de un activo: cambios de lugar, responsable y demás datos (de la bitácora) y cada depreciación.
create function public.activo_historial(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if not exists (select 1 from app.activo_fijo a where a.org_id = v_org and a.id = p_id) then
    raise exception 'el activo no existe' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'cambios', (select coalesce(jsonb_agg(jsonb_build_object('cuando', x.created_at, 'quien', (select u.email from auth.users u where u.id = x.actor), 'motivo', x.motivo, 'campos', x.campos) order by x.id desc), '[]')
      from (select g.id, g.created_at, g.actor, g.motivo,
              (select jsonb_agg(jsonb_build_object('campo', k.campo, 'antes', g.antes ->> k.campo, 'despues', g.despues ->> k.campo) order by k.n)
               from unnest(array['nombre', 'ubicacion', 'responsable', 'estado', 'categoria', 'fecha_compra', 'costo', 'dep_inicial', 'dep_inicial_hasta', 'baja_fecha']) with ordinality k (campo, n)
               where g.antes -> k.campo is distinct from g.despues -> k.campo) as campos
            from app.audit_log g where g.org_id = v_org and g.tabla = 'activo_fijo' and g.registro_id = p_id::text and g.accion = 'UPDATE') x
      where x.campos is not null),
    'depreciaciones', (select coalesce(jsonb_agg(jsonb_build_object('hasta', l.hasta, 'meses', l.meses, 'importe', l.importe, 'asiento_id', d.asiento_id, 'asiento', s.numero) order by l.hasta desc), '[]')
      from app.depreciacion_linea l join app.depreciacion d on d.org_id = v_org and d.id = l.depreciacion_id join app.asiento s on s.org_id = v_org and s.id = d.asiento_id
      where l.org_id = v_org and l.activo_id = p_id and l.vivo));
end $$;

-- El registro a una fecha, y por cuenta contra los libros: el costo de lo que seguía en uso y su depreciación acumulada. Una diferencia es algo que está en un lado y no en el otro.
create function public.reporte_activos(p_fecha date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > app.hoy(v_org) then
    raise exception 'La fecha del reporte no puede ser futura.' using errcode = 'P0001';
  end if;
  return (
    with a as (
      select a.*, c.nombre as categoria_nombre, c.vida_util_anios, c.cuenta_activo, c.cuenta_acumulada, a.dep_inicial + coalesce(d.importe, 0) as acumulada
      from app.activo_fijo a
      join app.activo_categoria c on c.org_id = v_org and c.codigo = a.categoria
      left join (select l.activo_id, sum(l.importe) as importe from app.depreciacion_linea l where l.org_id = v_org and l.vivo and l.hasta <= p_fecha group by l.activo_id) d on d.activo_id = a.id
      where a.org_id = v_org and a.fecha_compra <= p_fecha and (a.estado <> 'baja' or a.baja_fecha > p_fecha)),
    r as (
      select x.cuenta, coalesce(sum(x.importe), 0) as registro from (
        select c.cuenta_activo as cuenta, a.costo as importe from app.activo_categoria c left join a on a.categoria = c.codigo where c.org_id = v_org
        union all
        select c.cuenta_acumulada, -a.acumulada from app.activo_categoria c left join a on a.categoria = c.codigo where c.org_id = v_org) x
      where x.cuenta is not null group by x.cuenta)
    select jsonb_build_object(
      'fecha', p_fecha,
      'activos', (select coalesce(jsonb_agg(jsonb_build_object('codigo', a.codigo, 'nombre', a.nombre, 'categoria', a.categoria_nombre, 'vida', a.vida_util_anios, 'fecha_compra', a.fecha_compra,
                                                               'ubicacion', a.ubicacion, 'responsable', a.responsable, 'costo', a.costo, 'acumulada', a.acumulada) order by a.categoria_nombre, length(a.codigo), a.codigo), '[]') from a),
      'cuadre', (select coalesce(jsonb_agg(jsonb_build_object('cuenta', r.cuenta, 'registro', r.registro,
          'nombre', (select k.nombre from app.cuenta k join app.plan_cuentas p on p.org_id = k.org_id and p.id = k.plan_id where k.org_id = v_org and k.codigo = r.cuenta order by p.vigente_desde desc nulls last limit 1),
          'libros', coalesce((select sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta k on k.org_id = v_org and k.id = l.cuenta_id
                              join app.asiento s on s.org_id = v_org and s.id = l.asiento_id where l.org_id = v_org and k.codigo = r.cuenta and s.fecha <= p_fecha), 0)) order by r.cuenta collate "C"), '[]') from r)));
end $$;

do $$
declare f text;
begin
  foreach f in array array['guardar_cuentas_activos(text, text)', 'depreciacion_previa(date)', 'registrar_depreciacion(date, numeric)', 'anular_depreciacion(uuid, text)', 'depreciaciones()', 'activos_configuracion()',
                           'dar_baja_activo(uuid, jsonb)', 'anular_baja_activo(uuid, text)', 'activos_fijos()', 'activo_categorias()', 'activo_historial(uuid)', 'reporte_activos(date)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
