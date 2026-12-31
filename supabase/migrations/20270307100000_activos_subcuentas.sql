-- Subcuenta por activo (lista del 31-dic, punto 1). Es el mismo mecanismo de la persona y el vehículo: la línea del asiento dice de qué activo es
-- y los libros la muestran como «cuenta-número», con el número del código AF-nnnn (igual en la cuenta del activo y en su depreciación acumulada).
-- Las funciones se parchan sobre su definición viva; si el texto cambió, la migración falla.
create function pg_temp.parchar_act(p_f regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare v text := pg_get_functiondef(p_f); n int := (length(v) - length(replace(v, p_antes, ''))) / length(p_antes);
begin
  if n <> p_veces then raise exception '%: se esperaban % coincidencias de «%» y hay %', p_f, p_veces, p_antes, n; end if;
  execute replace(v, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- la línea
alter table app.asiento_linea add column activo_id uuid,
  add constraint asiento_linea_activo_fk foreign key (org_id, activo_id) references app.activo_fijo (org_id, id),
  add constraint asiento_linea_un_auxiliar check (activo_id is null or (persona_id is null and obligacion_id is null));
create index asiento_linea_activo on app.asiento_linea (org_id, activo_id) where activo_id is not null;

-- Con quién se arma un libro por subcuentas: personas y activos.
create view app.titular with (security_invoker = true) as
  select org_id, id, nombre, subcuenta from app.persona
  union all
  select org_id, id, nombre, (substring(codigo from 4))::int from app.activo_fijo;

-- Solo la cuenta que ya recibió líneas de un activo: las demás siguen como antes.
create function app.cuenta_de_activo(p_org uuid, p_cuenta uuid) returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from app.asiento_linea l
                 join app.cuenta z on z.org_id = l.org_id and z.id = l.cuenta_id
                 join app.cuenta q on q.org_id = l.org_id and q.codigo = z.codigo
                 where l.org_id = p_org and l.activo_id is not null and q.id = p_cuenta)
$$;
revoke all on function app.cuenta_de_activo(uuid, uuid) from public, anon, authenticated;

select pg_temp.parchar_act('app.crear_asiento(date,app.tipo_asiento,text,jsonb)', '''plan'', ''obligacion_id''];', '''plan'', ''obligacion_id'', ''activo_id''];');
select pg_temp.parchar_act('app.crear_asiento(date,app.tipo_asiento,text,jsonb)', '''glosa''), ''''), ''obligacion_id'', v_obl);',
  '''glosa''), ''''), ''obligacion_id'', v_obl, ''activo_id'', (v_l ->> ''activo_id'')::uuid);');
select pg_temp.parchar_act('app.insertar_asiento(date,app.tipo_asiento,text,uuid,jsonb,uuid)', 'glosa, regla_linea_id, obligacion_id)
  select', 'glosa, regla_linea_id, obligacion_id, activo_id)
  select');
select pg_temp.parchar_act('app.insertar_asiento(date,app.tipo_asiento,text,uuid,jsonb,uuid)', 'x.regla_linea_id, x.obligacion_id
  from', 'x.regla_linea_id, x.obligacion_id, x.activo_id
  from');
select pg_temp.parchar_act('app.insertar_asiento(date,app.tipo_asiento,text,uuid,jsonb,uuid)', 'obligacion_id uuid)', 'obligacion_id uuid, activo_id uuid)');
select pg_temp.parchar_act('app.revertir_asiento(uuid,date,text,uuid)', '''obligacion_id'', l.obligacion_id)', '''obligacion_id'', l.obligacion_id, ''activo_id'', l.activo_id)');
select pg_temp.parchar_act('app.asiento_verificar()', 'r.persona_id, r.obligacion_id)', 'r.persona_id, r.obligacion_id, r.activo_id)');
select pg_temp.parchar_act('app.asiento_verificar()', 'o.persona_id, o.obligacion_id)', 'o.persona_id, o.obligacion_id, o.activo_id)');
select pg_temp.parchar_act('app.asiento_linea_validar()', '  if new.centro_costo_id is not null then',
  '  if new.activo_id is not null and exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = v_a.operacion_id and o.vehiculo_id is not null) then
    raise exception ''una línea no lleva a la vez un activo y un vehículo'' using errcode = ''P0001'';
  end if;

  if new.centro_costo_id is not null then');

-- ---------------------------------------------------------------- los libros
-- En una cuenta de activos la única subcuenta es el activo: la persona de la operación (el proveedor) no cuenta.
select pg_temp.parchar_act('app.mayor_lineas(uuid,uuid,uuid,uuid,uuid)', 'coalesce(l.persona_id, o.persona_id), case when d.id',
  'coalesce(l.activo_id, l.persona_id, case when not (select app.cuenta_de_activo(p_org, p_cuenta)) then o.persona_id end), case when d.id');
select pg_temp.parchar_act('app.mayor_lineas(uuid,uuid,uuid,uuid,uuid)', 'coalesce(l.persona_id, o.persona_id) = p_persona',
  'coalesce(l.activo_id, l.persona_id, case when not (select app.cuenta_de_activo(p_org, p_cuenta)) then o.persona_id end) = p_persona');

select pg_temp.parchar_act('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', 'app.persona ', 'app.titular ', 5);
select pg_temp.parchar_act('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', 'v_sub := v_c.requiere_auxiliar or v_deuda is not null;',
  'v_sub := v_c.requiere_auxiliar or v_deuda is not null or app.cuenta_de_activo(v_org, p_cuenta);');
select pg_temp.parchar_act('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '''moneda'', v_c.moneda, ''plan'', v_plan),',
  '''moneda'', v_c.moneda, ''plan'', v_plan, ''de_activos'', nullif(app.cuenta_de_activo(v_org, p_cuenta), false)),');

select pg_temp.parchar_act('public.libro_subcuentas(uuid,date,date,uuid)', 'app.persona ', 'app.titular ', 2);
select pg_temp.parchar_act('public.libro_subcuentas(uuid,date,date,uuid)', 'if not v_c.requiere_auxiliar and v_deuda is null then',
  'if not v_c.requiere_auxiliar and v_deuda is null and not app.cuenta_de_activo(v_org, p_cuenta) then');
select pg_temp.parchar_act('public.libro_subcuentas(uuid,date,date,uuid)', '''naturaleza'', v_c.naturaleza,',
  '''naturaleza'', v_c.naturaleza, ''de_activos'', nullif(app.cuenta_de_activo(v_org, p_cuenta), false),');

select pg_temp.parchar_act('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', 'l.cuenta_id, l.persona_id, d.vehiculo_id, l.tc',
  'l.cuenta_id, coalesce(l.activo_id, l.persona_id) as persona_id, bool_or(l.activo_id is not null) as activo, d.vehiculo_id, l.tc');
select pg_temp.parchar_act('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', 'l.debe > 0, l.persona_id, d.vehiculo_id',
  'l.debe > 0, coalesce(l.activo_id, l.persona_id), d.vehiculo_id');
select pg_temp.parchar_act('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', 'c.requiere_auxiliar or cd.id is not null then',
  'c.requiere_auxiliar or cd.id is not null or g.activo then');
select pg_temp.parchar_act('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', 'left join app.persona pe', 'left join app.titular pe');

select pg_temp.parchar_act('app.diario_asientos(uuid,date,date,uuid,uuid,boolean,text,text,text)', 'from app.persona x where', 'from app.titular x where');
select pg_temp.parchar_act('app.diario_asientos(uuid,date,date,uuid,uuid,boolean,text,text,text)', 'x.persona_id = any (v_personas)', 'coalesce(x.activo_id, x.persona_id) = any (v_personas)');

select pg_temp.parchar_act('public.asiento_ficha(uuid)', 'c.requiere_auxiliar or cd.id is not null then', 'c.requiere_auxiliar or cd.id is not null or l.activo_id is not null then');
select pg_temp.parchar_act('public.asiento_ficha(uuid)', 'left join app.persona p on p.org_id = l.org_id and p.id = l.persona_id',
  'left join app.titular p on p.org_id = l.org_id and p.id = coalesce(l.activo_id, l.persona_id)');

select pg_temp.parchar_act('public.libro_opciones()', 'd.cuenta_codigo = c.codigo)) order by',
  'd.cuenta_codigo = c.codigo) or app.cuenta_de_activo(v_org, c.id)) order by');

-- ---------------------------------------------------------------- el cambio de plan lleva cada subcuenta a la cuenta nueva
drop function app.plan_saldos_viejos(uuid, uuid, date);
create function app.plan_saldos_viejos(p_org uuid, p_plan uuid, p_fecha date)
returns table (cuenta_id uuid, plan text, codigo text, moneda text, persona_id uuid, centro_costo_id uuid, obligacion_id uuid, bs numeric, me numeric, tc numeric, activo_id uuid)
language sql stable set search_path = '' as $$
  select c.id, p.codigo, c.codigo, c.moneda::text, l.persona_id, l.centro_costo_id, l.obligacion_id, sum(l.debe - l.haber),
         sum(case when l.debe > 0 then coalesce(l.importe_me, 0) else -coalesce(l.importe_me, 0) end), max(l.tc), l.activo_id
  from app.plan_cuentas n
  join app.plan_cuentas p on p.org_id = p_org and p.vigente_desde < n.vigente_desde
  join app.cuenta c on c.org_id = p_org and c.plan_id = p.id
  join app.asiento_linea l on l.org_id = p_org and l.cuenta_id = c.id
  join app.asiento a on a.org_id = p_org and a.id = l.asiento_id
  where n.org_id = p_org and n.id = p_plan and (c.clase not in ('ingreso', 'gasto') or a.fecha >= date_trunc('year', p_fecha))
  group by c.id, p.codigo, c.codigo, c.moneda, l.persona_id, l.centro_costo_id, l.obligacion_id, l.activo_id
  having sum(l.debe - l.haber) <> 0 or sum(case when l.debe > 0 then coalesce(l.importe_me, 0) else -coalesce(l.importe_me, 0) end) <> 0
$$;
revoke all on function app.plan_saldos_viejos(uuid, uuid, date) from public, anon, authenticated;
select pg_temp.parchar_act('public.traspasar_saldos_plan(uuid)', 's.centro_costo_id, s.obligacion_id) as pos', 's.centro_costo_id, s.obligacion_id, s.activo_id) as pos');
select pg_temp.parchar_act('public.traspasar_saldos_plan(uuid)', '''obligacion_id'', z.obligacion_id)) as linea', '''obligacion_id'', z.obligacion_id, ''activo_id'', z.activo_id)) as linea');

-- ---------------------------------------------------------------- quién escribe en la subcuenta
-- Lo que sale de una cuenta: primero lo que el activo tiene en su subcuenta; el resto (lo cargado antes de las subcuentas o «ya en los libros»)
-- sale de la cuenta sin subcuenta. Así la subcuenta queda en cero y la historia no se toca.
create function app.activo_salida(p_org uuid, p_activo uuid, p_cuenta text, p_lado text, p_importe numeric) returns jsonb
language sql stable set search_path = '' as $$
  with s as (
    select least(p_importe, greatest(coalesce(sum(case when p_lado = 'haber' then l.debe - l.haber else l.haber - l.debe end), 0), 0)) as sub
    from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
    where l.org_id = p_org and l.activo_id = p_activo and c.codigo = p_cuenta)
  select coalesce(jsonb_agg(x.l order by x.n), '[]')
  from s cross join lateral (values
    (1, s.sub, jsonb_build_object('cuenta', p_cuenta, p_lado, s.sub, 'activo_id', p_activo)),
    (2, p_importe - s.sub, jsonb_build_object('cuenta', p_cuenta, p_lado, p_importe - s.sub))) x (n, importe, l)
  where x.importe > 0
$$;
revoke all on function app.activo_salida(uuid, uuid, text, text, numeric) from public, anon, authenticated;

-- Depreciación: el gasto sigue agrupado por cuenta y fondo; la acumulada, una línea por activo.
-- shortcut: comprobar el asiento cuesta el cuadrado de sus líneas (app.asiento_verificar); con más de ~1000 activos, partirlo.
select pg_temp.parchar_act('public.registrar_depreciacion(date,numeric)',
  'select jsonb_agg(x.l order by x.lado, x.cuenta, x.fondo) into v_lineas from (
    select 1 as lado, c.cuenta_gasto as cuenta, c.fondo,', 'select jsonb_agg(x.l order by x.lado, x.cuenta, x.fondo, x.activo) into v_lineas from (
    select 1 as lado, c.cuenta_gasto as cuenta, c.fondo, null::text as activo,');
select pg_temp.parchar_act('public.registrar_depreciacion(date,numeric)',
  'select 2, c.cuenta_acumulada, null, jsonb_build_object(''cuenta'', c.cuenta_acumulada, ''haber'', sum(k.importe))
    from app.depreciacion_calculo(v_org, p_hasta) k join app.activo_categoria c on c.org_id = v_org and c.codigo = k.categoria group by c.cuenta_acumulada) x;',
  'select 2, c.cuenta_acumulada, null, a.codigo, jsonb_build_object(''cuenta'', c.cuenta_acumulada, ''haber'', k.importe, ''activo_id'', k.activo_id)
    from app.depreciacion_calculo(v_org, p_hasta) k join app.activo_categoria c on c.org_id = v_org and c.codigo = k.categoria
    join app.activo_fijo a on a.org_id = v_org and a.id = k.activo_id) x;');

select pg_temp.parchar_act('public.dar_baja_activo(uuid,jsonb)', 'select jsonb_agg(x.l order by x.n) from (values
        (1, v_d.acumulada, jsonb_build_object(''cuenta'', v_c.cuenta_acumulada, ''debe'', v_d.acumulada)),
        (1.5, v_d.deterioro, jsonb_build_object(''cuenta'', v_o.activo_deterioro_acumulado, ''debe'', v_d.deterioro)),
        (2, least(v_neto, v_cobrado), jsonb_build_object(''cuenta'', v_o.activo_ganancia, ''debe'', least(v_neto, v_cobrado), ''centro_costo'', v_fondo)),
        (3, v_neto - v_cobrado, jsonb_build_object(''cuenta'', v_o.activo_perdida, ''debe'', v_neto - v_cobrado, ''centro_costo'', v_c.fondo)),
        (4, v_a.costo + v_d.mejoras, jsonb_build_object(''cuenta'', v_c.cuenta_activo, ''haber'', v_a.costo + v_d.mejoras))) x (n, importe, l) where x.importe > 0));',
  'select app.activo_salida(v_org, p_id, v_c.cuenta_acumulada, ''debe'', v_d.acumulada)
        || app.activo_salida(v_org, p_id, v_o.activo_deterioro_acumulado, ''debe'', v_d.deterioro)
        || coalesce((select jsonb_agg(x.l order by x.n) from (values
          (2, least(v_neto, v_cobrado), jsonb_build_object(''cuenta'', v_o.activo_ganancia, ''debe'', least(v_neto, v_cobrado), ''centro_costo'', v_fondo)),
          (3, v_neto - v_cobrado, jsonb_build_object(''cuenta'', v_o.activo_perdida, ''debe'', v_neto - v_cobrado, ''centro_costo'', v_c.fondo))) x (n, importe, l) where x.importe > 0), ''[]''::jsonb)
        || app.activo_salida(v_org, p_id, v_c.cuenta_activo, ''haber'', v_a.costo + v_d.mejoras)));');

select pg_temp.parchar_act('public.reclasificar_activo(uuid,jsonb)', 'select jsonb_agg(x.l order by x.n) into v_lineas from (values
    (1, v_costo, jsonb_build_object(''cuenta'', v_a_cat.cuenta_activo, ''debe'', v_costo)),
    (2, v_costo, jsonb_build_object(''cuenta'', v_de.cuenta_activo, ''haber'', v_costo)),
    (3, v_d.acumulada, jsonb_build_object(''cuenta'', v_de.cuenta_acumulada, ''debe'', v_d.acumulada)),
    (4, v_d.acumulada, jsonb_build_object(''cuenta'', v_a_cat.cuenta_acumulada, ''haber'', v_d.acumulada))) x (n, importe, l) where x.importe > 0;',
  '-- El activo conserva su número en las cuentas nuevas.
  v_lineas := case when v_costo > 0 then jsonb_build_array(jsonb_build_object(''cuenta'', v_a_cat.cuenta_activo, ''debe'', v_costo, ''activo_id'', p_id))
      || app.activo_salida(v_org, p_id, v_de.cuenta_activo, ''haber'', v_costo) else ''[]''::jsonb end
    || case when v_d.acumulada > 0 then app.activo_salida(v_org, p_id, v_de.cuenta_acumulada, ''debe'', v_d.acumulada)
      || jsonb_build_array(jsonb_build_object(''cuenta'', v_a_cat.cuenta_acumulada, ''haber'', v_d.acumulada, ''activo_id'', p_id)) else ''[]''::jsonb end;
  v_lineas := nullif(v_lineas, ''[]''::jsonb);');

select pg_temp.parchar_act('public.registrar_deterioro(uuid,jsonb)', 'jsonb_build_object(''cuenta'', v_o.activo_deterioro_acumulado, ''haber'', v_importe)',
  'jsonb_build_object(''cuenta'', v_o.activo_deterioro_acumulado, ''haber'', v_importe, ''activo_id'', p_id)');

-- La mejora se sigue enlazando al asiento que la pagó. Ese cargó la cuenta del activo sin subcuenta: un segundo asiento, dentro de la misma cuenta,
-- lo pasa a la subcuenta. Se anula junto con la mejora.
alter table app.activo_movimiento add column sub_asiento_id uuid,
  add constraint activo_movimiento_sub_fk foreign key (org_id, sub_asiento_id) references app.asiento (org_id, id);
select pg_temp.parchar_act('public.registrar_mejora(uuid,jsonb)', 'insert into app.activo_movimiento (org_id, activo_id, tipo, fecha, importe, cuenta, vida_antes, vida_despues, asiento_id, motivo)
  values (v_org, p_id, ''mejora'', v_fecha, v_importe, v_c.cuenta_activo, case when v_vida is not null then v_a.vida_util_anios end, v_vida, v_asiento, v_motivo)',
  'insert into app.activo_movimiento (org_id, activo_id, tipo, fecha, importe, cuenta, vida_antes, vida_despues, asiento_id, motivo, sub_asiento_id)
  values (v_org, p_id, ''mejora'', v_fecha, v_importe, v_c.cuenta_activo, case when v_vida is not null then v_a.vida_util_anios end, v_vida, v_asiento, v_motivo,
    app.crear_asiento(v_fecha, ''ajuste'', left(''Mejora de '' || v_a.codigo || '' '' || v_a.nombre || '' a su subcuenta: '' || v_motivo, 500), jsonb_build_array(
      jsonb_build_object(''cuenta'', v_c.cuenta_activo, ''debe'', v_importe, ''activo_id'', p_id),
      jsonb_build_object(''cuenta'', v_c.cuenta_activo, ''haber'', v_importe))))');
select pg_temp.parchar_act('public.anular_movimiento_activo(uuid,text)', '  update app.activo_movimiento m set anulacion_id = v_rev,',
  '  if v_m.sub_asiento_id is not null then
    v_rev := app.revertir_asiento(v_m.sub_asiento_id, v_m.fecha, ''Anulación: '' || v_motivo);
  end if;
  update app.activo_movimiento m set anulacion_id = v_rev,');
select pg_temp.parchar_act('public.asiento_ficha(uuid)', 'x.tipo <> ''mejora'' and x.asiento_id = a.id) then ''Activos fijos''',
  '(x.tipo <> ''mejora'' and x.asiento_id = a.id or x.sub_asiento_id = a.id)) then ''Activos fijos''');
