-- CTB-04: asiento manual (docs/plan-asiento-manual.md).
-- La base ya valida y numera (app.crear_asiento). Aquí: la RPC con clave de reintento, lo que un asiento escrito a mano no puede tocar y la anulación.
-- Todo asiento manual es de tipo 'ajuste': las excepciones de apertura y traspaso_plan quedan fuera del alcance de estas RPC.
-- shortcut: líneas sin glosa propia (el plan no la pide); agregarla a la lista de claves cuando haga falta.

-- ---------------------------------------------------------------- marca de asiento manual
create table app.asiento_manual (
  org_id uuid not null references app.org(id),
  asiento_id uuid primary key,
  clave text not null check (clave <> '' and length(clave) <= 80),
  huella text not null,
  respaldo text not null,
  unique (org_id, clave),
  foreign key (org_id, asiento_id) references app.asiento(org_id, id)
);
alter table app.asiento_manual enable row level security;
revoke all on app.asiento_manual from public, anon, authenticated;
grant select on app.asiento_manual to authenticated;
create policy asiento_manual_select on app.asiento_manual for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON'));
-- No se edita ni se borra; se audita para que la bitácora diga quién lo registró.
create trigger inmutable before update or delete on app.asiento_manual for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.asiento_manual for each statement execute function app.libro_inmutable();
alter table app.asiento_manual enable always trigger inmutable;
alter table app.asiento_manual enable always trigger inmutable_truncar;
comment on table app.asiento_manual is 'bitacora:{"modulo":"Contabilidad","nombre":"Asiento manual","registro":["respaldo"]}';
select app.auditar_tabla('app.asiento_manual');

-- ---------------------------------------------------------------- cuentas que un asiento manual no toca
-- Devuelve 'caja' (caja o banco), 'deuda', 'ahorro' o null. Por prefijo del código y en los dos sentidos: ni la cuenta, ni una que cuelgue de ella,
-- ni una agrupadora suya (el plan puede cambiar de versión y el código es lo que identifica la cuenta).
-- Es de caja o banco la configurada como tal y, aunque todavía no lo esté, la del rubro «Disponibilidades» (si no, un asiento manual la dejaría
-- con líneas y ya no se podría dar de alta). Deudas y ahorro no tienen en el plan un dato que las distinga: solo cuenta lo configurado.
create function app.cuenta_reservada(p_org uuid, p_codigo text) returns text
language sql stable set search_path = ''
as $$
  select case
    when exists (select 1 from app.caja k where k.org_id = p_org and (starts_with(p_codigo, k.cuenta_codigo) or starts_with(k.cuenta_codigo, p_codigo)))
      or exists (select 1 from app.cuenta c where c.org_id = p_org and lower(btrim(c.rubro_eeff)) = 'disponibilidades'
                 and (starts_with(p_codigo, c.codigo) or starts_with(c.codigo, p_codigo))) then 'caja'
    when exists (select 1 from app.cuenta_deuda d where d.org_id = p_org and (starts_with(p_codigo, d.cuenta_codigo) or starts_with(d.cuenta_codigo, p_codigo))) then 'deuda'
    -- El pasivo de ahorro: la cuenta de las reglas (de cualquier versión) de los conceptos de ahorro, sin la de diferencia de cambio.
    when exists (select 1 from app.concepto c
                 join app.regla_contable q on q.org_id = c.org_id and q.concepto_id = c.id
                 join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id
                 where c.org_id = p_org and c.naturaleza = 'ahorro' and l.cuenta_codigo is not null and l.importe <> 'diferencia_cambio'
                   and (starts_with(p_codigo, l.cuenta_codigo) or starts_with(l.cuenta_codigo, p_codigo))) then 'ahorro'
  end
$$;
revoke execute on function app.cuenta_reservada(uuid, text) from public, anon, authenticated;

-- El sentido contrario: una cuenta con asientos manuales no pasa a ser la del ahorro (caja, banco y deudas ya lo impiden con app.cuenta_con_lineas).
-- El bloqueo compartido espera al asiento manual en curso, que toma la clave exclusiva; la consulta va en otra sentencia y lo ve confirmado.
create function app.ahorro_sin_asiento_manual() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_codigos text[];
  v_codigo text;
begin
  if tg_table_name = 'regla_linea' then
    if new.cuenta_codigo is null or new.importe = 'diferencia_cambio' or not exists (
         select 1 from app.regla_contable q join app.concepto c on c.org_id = q.org_id and c.id = q.concepto_id
         where q.org_id = new.org_id and q.id = new.regla_id and c.naturaleza = 'ahorro') then
      return new;
    end if;
    v_codigos := array[new.cuenta_codigo];
  else -- concepto que pasa a ser de ahorro con reglas ya escritas
    select array_agg(l.cuenta_codigo) into v_codigos
    from app.regla_contable q join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id
    where q.org_id = new.org_id and q.concepto_id = new.id and l.cuenta_codigo is not null and l.importe <> 'diferencia_cambio';
  end if;
  -- Solo el candado del plan: app.bloquear_plan_compartido toma antes el del cierre del día, y aquí el concepto ya puede estar bloqueado
  -- (el cierre del día toma el suyo y después el concepto).
  perform pg_advisory_xact_lock_shared(hashtextextended('plan_cuentas:' || new.org_id::text, 0));
  select x into v_codigo from unnest(v_codigos) x
  where exists (select 1 from app.asiento_manual m
                join app.asiento_linea al on al.org_id = m.org_id and al.asiento_id = m.asiento_id
                join app.cuenta c on c.org_id = al.org_id and c.id = al.cuenta_id
                where m.org_id = new.org_id and (starts_with(c.codigo, x) or starts_with(x, c.codigo))
                  -- uno anulado no cuenta: su inverso lo deja en cero
                  and not exists (select 1 from app.asiento r where r.org_id = al.org_id and r.revierte_a = al.asiento_id))
  limit 1;
  if v_codigo is not null then
    raise exception 'la cuenta % ya tiene asientos manuales: no puede ser la del ahorro', v_codigo using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.ahorro_sin_asiento_manual() from public, anon, authenticated;
create trigger regla_linea_ahorro_manual before insert on app.regla_linea
  for each row execute function app.ahorro_sin_asiento_manual();
create trigger concepto_ahorro_manual before update of naturaleza on app.concepto
  for each row when (new.naturaleza = 'ahorro' and old.naturaleza is distinct from new.naturaleza) execute function app.ahorro_sin_asiento_manual();

-- ---------------------------------------------------------------- registrar
create function app.asiento_manual_doc(p_org uuid, p_id uuid) returns jsonb
language sql stable set search_path = ''
as $$
  select jsonb_build_object('asiento_id', a.id, 'numero', a.numero, 'fecha', a.fecha,
    'importe', (select sum(l.debe) from app.asiento_linea l where l.org_id = a.org_id and l.asiento_id = a.id),
    'anulado', exists (select 1 from app.asiento r where r.org_id = a.org_id and r.revierte_a = a.id))
  from app.asiento a where a.org_id = p_org and a.id = p_id
$$;
revoke execute on function app.asiento_manual_doc(uuid, uuid) from public, anon, authenticated;

create function public.registrar_asiento_manual(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_huella text;
  v_prev app.asiento_manual;
  v_fecha date;
  v_glosa text;
  v_respaldo text;
  v_lineas jsonb;
  v_l jsonb;
  v_n bigint;
  r record;
  v_tc numeric;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or p_clave = '' or length(p_clave) > 80 then
    raise exception 'clave de idempotencia requerida (hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  perform app.obl_claves(p_datos, array['fecha', 'glosa', 'respaldo', 'lineas'], 'el asiento');

  v_huella := md5(p_datos::text);
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':asiento:' || p_clave, 0));
  -- Antes que el periodo y las cuentas: repetir lo ya guardado responde aunque el mes se haya cerrado después.
  select * into v_prev from app.asiento_manual m where m.org_id = v_org and m.clave = p_clave;
  if found then
    if v_prev.huella <> v_huella
       or (select a.creado_por from app.asiento a where a.org_id = v_org and a.id = v_prev.asiento_id) is distinct from auth.uid() then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    return app.asiento_manual_doc(v_org, v_prev.asiento_id);
  end if;

  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'fecha');
  if v_fecha is null then
    raise exception 'la fecha es obligatoria' using errcode = 'P0001';
  end if;
  v_glosa := app.obl_texto(p_datos -> 'glosa', 'glosa', 500, true);
  v_respaldo := app.obl_texto(p_datos -> 'respaldo', 'respaldo', 200, true);
  v_lineas := p_datos -> 'lineas';
  if jsonb_typeof(v_lineas) is distinct from 'array' or jsonb_array_length(v_lineas) not between 2 and 100 then
    raise exception 'el asiento lleva de 2 a 100 líneas' using errcode = 'P0001';
  end if;
  for v_l, v_n in select x.l, x.n from jsonb_array_elements(v_lineas) with ordinality x(l, n) loop
    perform app.obl_claves(v_l, array['cuenta', 'debe', 'haber', 'importe_me', 'tc', 'fondo', 'persona_id'], 'la línea ' || v_n);
  end loop;

  -- El candado del cierre del día va antes que el del plan, como en app.bloquear_plan_compartido y en el cierre: al revés sería un deadlock.
  -- No se puede llamar a bloquear_plan_compartido aquí: tomar el plan compartido y después exclusivo interbloquea dos asientos a la vez.
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || v_org::text, 0));
  -- Clave exclusiva del plan (guardar_caja, marcar_cuenta_deuda y las reglas esperan): lo que se compruebe abajo no cambia hasta confirmar.
  -- En su propia sentencia, para que las consultas siguientes vean lo confirmado mientras se esperaba.
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  for r in
    select x.n, c.codigo, c.clase, c.moneda, c.requiere_auxiliar, app.cuenta_reservada(v_org, c.codigo) as reservada,
           x.l -> 'tc' as tc, x.l ->> 'fondo' as fondo, x.l ->> 'persona_id' as persona
    from jsonb_array_elements(v_lineas) with ordinality x(l, n)
    join app.cuenta c on c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, v_fecha) and c.codigo = x.l ->> 'cuenta'
    order by x.n
  loop
    if r.reservada = 'caja' then
      raise exception 'línea %: la cuenta % es de caja o banco: el dinero se mueve con recibo, egreso o traspaso', r.n, r.codigo using errcode = 'P0001';
    elsif r.reservada = 'deuda' then
      raise exception 'línea %: la cuenta % lleva el saldo por deuda: se mueve desde Cuentas por cobrar o por pagar', r.n, r.codigo using errcode = 'P0001';
    elsif r.reservada = 'ahorro' then
      raise exception 'línea %: la cuenta % es del ahorro de los afiliados: se mueve con depósito o devolución', r.n, r.codigo using errcode = 'P0001';
    end if;
    if r.clase in ('ingreso', 'gasto') then
      if r.fondo is null then
        raise exception 'línea %: la cuenta % es de ingreso o gasto: exige fondo', r.n, r.codigo using errcode = 'P0001';
      end if;
    elsif r.fondo is not null then
      raise exception 'línea %: la cuenta % no es de ingreso ni gasto: no lleva fondo', r.n, r.codigo using errcode = 'P0001';
    end if;
    if r.persona is not null and not r.requiere_auxiliar then
      raise exception 'línea %: la cuenta % no lleva persona', r.n, r.codigo using errcode = 'P0001';
    end if;
    -- En dólares va la tasa contable del día del asiento, no una escrita a mano. Sin tasa registrada, app.tc_del_dia rechaza.
    if r.moneda = 'USD' then
      v_tc := coalesce(v_tc, app.tc_del_dia(v_org, v_fecha));
      if r.tc is distinct from to_jsonb(v_tc) then
        raise exception 'línea %: el tipo de cambio registrado del % es %: el asiento lleva ese', r.n, to_char(v_fecha, 'DD/MM/YYYY'), trim_scale(v_tc)
          using errcode = 'P0001';
      end if;
    end if;
  end loop;

  v_id := app.crear_asiento(v_fecha, 'ajuste', v_glosa, (
    select jsonb_agg((x.l - 'fondo') || case when x.l ? 'fondo' then jsonb_build_object('centro_costo', x.l -> 'fondo') else '{}'::jsonb end order by x.n)
    from jsonb_array_elements(v_lineas) with ordinality x(l, n)));
  insert into app.asiento_manual (org_id, asiento_id, clave, huella, respaldo) values (v_org, v_id, p_clave, v_huella, v_respaldo);
  return app.asiento_manual_doc(v_org, v_id);
end $$;
revoke execute on function public.registrar_asiento_manual(text, jsonb) from public, anon;
grant execute on function public.registrar_asiento_manual(text, jsonb) to authenticated;

-- «¿Quedó registrado?»: espera al envío en curso con la misma clave; null = no se guardó.
create function public.asiento_manual_por_clave(p_clave text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('CON', 'ADM');
  if p_clave is null or p_clave = '' or length(p_clave) > 80 then
    raise exception 'clave de idempotencia requerida (hasta 80 caracteres)' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':asiento:' || p_clave, 0));
  return (select app.asiento_manual_doc(v_org, m.asiento_id)
          from app.asiento_manual m join app.asiento a on a.org_id = m.org_id and a.id = m.asiento_id
          where m.org_id = v_org and m.clave = p_clave and a.creado_por = auth.uid());
end $$;
revoke execute on function public.asiento_manual_por_clave(text) from public, anon;
grant execute on function public.asiento_manual_por_clave(text) to authenticated;

-- ---------------------------------------------------------------- anular
-- Asiento inverso con fecha de hoy. CON solo anula los que llevan la fecha de hoy; ADM cualquiera (como anular_asiento_obligacion).
create function public.anular_asiento_manual(p_asiento_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_a app.asiento;
  v_hoy date;
  v_motivo text;
  v_rev uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'motivo', 300, true);
  if length(v_motivo) < 5 then
    raise exception 'el motivo debe explicar la anulación (mínimo 5 caracteres)' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select a.* into v_a from app.asiento a
  join app.asiento_manual m on m.org_id = a.org_id and m.asiento_id = a.id
  where a.org_id = v_org and a.id = p_asiento_id;
  if not found then
    raise exception 'asiento manual no encontrado' using errcode = 'P0002';
  end if;
  if app.rol_actual() = 'CON' and v_a.fecha <> v_hoy then
    raise exception 'solo el administrador anula un asiento de otro día' using errcode = '42501';
  end if;
  -- revertir_asiento bloquea el original: de dos anulaciones a la vez, una recibe «ya fue revertido».
  v_rev := app.revertir_asiento(v_a.id, v_hoy, 'Anulación: ' || v_motivo);
  return app.asiento_manual_doc(v_org, v_rev); -- en otra sentencia: la función estable no ve lo que se inserta en la misma
end $$;
revoke execute on function public.anular_asiento_manual(uuid, text) from public, anon;
grant execute on function public.anular_asiento_manual(uuid, text) to authenticated;

-- ---------------------------------------------------------------- consultar
-- Los asientos manuales con fecha en el mes de p_mes (null = el mes de hoy), con sus líneas y su anulación.
create function public.asientos_manuales(p_mes date default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_desde date;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_desde := date_trunc('month', coalesce(p_mes, app.hoy(v_org))::timestamp)::date;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', a.id, 'numero', a.numero, 'fecha', a.fecha, 'glosa', a.glosa, 'respaldo', m.respaldo,
      'anulacion', (select jsonb_build_object('numero', r.numero, 'fecha', r.fecha, 'glosa', r.glosa)
                    from app.asiento r where r.org_id = v_org and r.revierte_a = a.id),
      'lineas', (select jsonb_agg(jsonb_build_object('cuenta', c.codigo, 'nombre', c.nombre, 'debe', l.debe, 'haber', l.haber,
                   'importe_me', l.importe_me, 'tc', l.tc, 'fondo', f.codigo, 'persona', p.nombre) order by l.n)
                 from app.asiento_linea l
                 join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
                 left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
                 left join app.persona p on p.org_id = l.org_id and p.id = l.persona_id
                 where l.org_id = v_org and l.asiento_id = a.id))
      order by a.fecha desc, a.numero desc)
    from app.asiento_manual m join app.asiento a on a.org_id = m.org_id and a.id = m.asiento_id
    where m.org_id = v_org and a.fecha >= v_desde and a.fecha < v_desde + interval '1 month'), '[]'::jsonb);
end $$;
revoke execute on function public.asientos_manuales(date) from public, anon;
grant execute on function public.asientos_manuales(date) to authenticated;

-- Lo que el formulario deja elegir: cuentas imputables y activas del plan de hoy, sin las reservadas.
-- shortcut: con fecha de un plan anterior la base rechaza la cuenta; pedir las opciones por fecha si alguna vez hay dos planes vivos.
create function public.asiento_manual_opciones() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_plan := app.plan_vigente(v_org, app.hoy(v_org));
  return jsonb_build_object(
    'hoy', app.hoy(v_org),
    'cuentas', coalesce((
      select jsonb_agg(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre, 'clase', c.clase, 'moneda', c.moneda,
                                          'persona', c.requiere_auxiliar) order by c.codigo collate "C")
      from app.cuenta c
      where c.org_id = v_org and c.plan_id = v_plan and c.imputable and c.activa and app.cuenta_reservada(v_org, c.codigo) is null), '[]'::jsonb),
    'fondos', coalesce((
      select jsonb_agg(jsonb_build_object('codigo', f.codigo, 'nombre', f.nombre) order by f.codigo)
      from app.centro_costo f where f.org_id = v_org), '[]'::jsonb));
end $$;
revoke execute on function public.asiento_manual_opciones() from public, anon;
grant execute on function public.asiento_manual_opciones() to authenticated;

-- ---------------------------------------------------------------- cierre de mes
-- El cambio de estado sigue siendo public.cambiar_estado_periodo. Reglas nuevas: no se manda a revisión ni se cierra un mes que todavía no empezó
-- (dejaría sin registrar lo de cuando llegue), ni el mes de un día en precierre o el de su pase a banco (ese día ya no se podría cerrar).
-- En un trigger propio, para no redefinir app.periodo_validar.
create function app.periodo_sin_adelantar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_dia date;
  v_pase date;
begin
  if new.estado = 'abierto' then
    return new;
  end if;
  if new.fecha_inicio > app.hoy(new.org_id) then
    raise exception 'Ese mes todavía no empezó: no se puede pasar a revisión ni cerrar.' using errcode = 'P0001';
  end if;
  -- Sin el candado «cierre»: el mes ya está bloqueado y se cruzaría con precierre_dia, que al pedir esta fila espera a que se confirme.
  v_dia := (app.precierre_vigente(new.org_id)).fecha; -- null sin precierre: las dos comparaciones quedan en null
  v_pase := app.fecha_pase(new.org_id, v_dia);
  if v_dia between new.fecha_inicio and new.fecha_fin or v_pase between new.fecha_inicio and new.fecha_fin then
    raise exception 'No se puede pasar a revisión ni cerrar este mes: el día % está en precierre%. Primero cierra ese día o reábrelo en Cajas y arqueo, Cierre del día.',
      to_char(v_dia, 'DD/MM/YYYY'),
      case when v_dia < new.fecha_inicio then format(' y al cerrarlo el efectivo pasa a banco con fecha %s, de este mes', to_char(v_pase, 'DD/MM/YYYY')) else '' end
      using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.periodo_sin_adelantar() from public, anon, authenticated;
create trigger periodo_sin_adelantar before update of estado on app.periodo
  for each row when (new.estado is distinct from old.estado) execute function app.periodo_sin_adelantar();

-- Los meses de una gestión con lo que impide cerrarlos (app.periodo_validar no deja cerrar un mes con operaciones sin asiento) y cuántos meses
-- anteriores siguen sin cerrar, para avisarlo. La lista de gestiones siempre incluye la de hoy, esté abierta o no.
create function public.periodos_cierre(p_anio int default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_actual int;
  v_anio int;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  v_actual := coalesce((select g.anio from app.gestion g where g.org_id = v_org and v_hoy between g.fecha_inicio and g.fecha_fin),
                       extract(year from v_hoy)::int);
  v_anio := coalesce(p_anio, v_actual);
  return jsonb_build_object(
    'hoy', v_hoy, 'anio', v_anio,
    'anios', (select jsonb_agg(x.anio order by x.anio)
              from (select g.anio::int as anio from app.gestion g where g.org_id = v_org union select v_actual) x),
    'periodos', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'fecha_inicio', p.fecha_inicio, 'fecha_fin', p.fecha_fin, 'estado', p.estado,
        'pendientes', (select count(*) from app.operacion_pendiente o where o.org_id = v_org and o.fecha between p.fecha_inicio and p.fecha_fin),
        'sin_cerrar_antes', (select count(*) from app.periodo q where q.org_id = v_org and q.fecha_inicio < p.fecha_inicio and q.estado <> 'cerrado'),
        'sin_cerrar_desde', (select min(q.fecha_inicio) from app.periodo q where q.org_id = v_org and q.fecha_inicio < p.fecha_inicio and q.estado <> 'cerrado'))
        order by p.fecha_inicio)
      from app.periodo p join app.gestion g on g.org_id = p.org_id and g.id = p.gestion_id
      where p.org_id = v_org and g.anio = v_anio), '[]'::jsonb));
end $$;
revoke execute on function public.periodos_cierre(int) from public, anon;
grant execute on function public.periodos_cierre(int) to authenticated;
