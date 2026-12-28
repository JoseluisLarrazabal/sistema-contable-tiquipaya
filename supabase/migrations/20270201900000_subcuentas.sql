-- Subcuentas contables (CTB-11, CEO 22 y 23-dic). Cada persona y cada vehículo recibe un número fijo; con el código de la cuenta forma el de su subcuenta:
-- 1120103-0007 es la persona 7 en esa cuenta y 1120103-0007-0012, su vehículo 12. El plan no crece con una cuenta por socio.
-- El vehículo separa solo en las cuentas de deudas por cobrar; ahí 0000 es lo que no corresponde a ningún vehículo, y el código corto, el total de la persona.
create function pg_temp.parchar(p_f regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare v text := pg_get_functiondef(p_f); n int := (length(v) - length(replace(v, p_antes, ''))) / length(p_antes);
begin
  if n <> p_veces then raise exception '%: se esperaban % coincidencias y hay %', p_f, p_veces, n; end if;
  execute replace(v, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- el número
alter table app.persona add column subcuenta int;
alter table app.vehiculo add column subcuenta int;
update app.persona p set subcuenta = x.n from (select id, row_number() over (partition by org_id order by created_at, codigo) as n from app.persona) x where x.id = p.id;
update app.vehiculo v set subcuenta = x.n from (select id, row_number() over (partition by org_id order by created_at, codigo) as n from app.vehiculo) x where x.id = v.id;
set constraints all immediate;
alter table app.persona alter column subcuenta set not null, add constraint persona_subcuenta_unica unique (org_id, subcuenta), add constraint persona_subcuenta_check check (subcuenta > 0);
alter table app.vehiculo alter column subcuenta set not null, add constraint vehiculo_subcuenta_unica unique (org_id, subcuenta), add constraint vehiculo_subcuenta_check check (subcuenta > 0);

-- Lo pone siempre la base y no cambia nunca: está impreso en los libros. El candado es el mismo de app.codigo_siguiente.
create function app.numerar_subcuenta() returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    raise exception 'el número de subcuenta no se cambia' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(new.org_id::text || ':' || case tg_table_name when 'persona' then 'PER' else 'VEH' end, 0));
  if tg_table_name = 'persona' then
    select coalesce(max(p.subcuenta), 0) + 1 into new.subcuenta from app.persona p where p.org_id = new.org_id;
  else
    select coalesce(max(v.subcuenta), 0) + 1 into new.subcuenta from app.vehiculo v where v.org_id = new.org_id;
  end if;
  return new;
end $$;
revoke all on function app.numerar_subcuenta() from public, anon, authenticated;
create trigger numerar_subcuenta before insert on app.persona for each row execute function app.numerar_subcuenta();
create trigger numerar_subcuenta before insert on app.vehiculo for each row execute function app.numerar_subcuenta();
create trigger subcuenta_fija before update of subcuenta on app.persona for each row when (old.subcuenta is distinct from new.subcuenta) execute function app.numerar_subcuenta();
create trigger subcuenta_fija before update of subcuenta on app.vehiculo for each row when (old.subcuenta is distinct from new.subcuenta) execute function app.numerar_subcuenta();

create function app.subcuenta(p_cuenta text, p_persona int, p_vehiculo int default null) returns text language sql immutable set search_path = '' as $$
  select p_cuenta || '-' || lpad(p_persona::text, greatest(4, length(p_persona::text)), '0') || coalesce('-' || lpad(p_vehiculo::text, greatest(4, length(p_vehiculo::text)), '0'), '') $$;
revoke all on function app.subcuenta(text, int, int) from public, anon, authenticated;

drop view if exists public.v_personas;
create view public.v_personas with (security_invoker = true) as
select p.id, p.codigo, p.nombre, p.documento, p.tipo, p.telefono, p.es_proveedor, p.es_trabajador, p.es_cliente,
       exists (select 1 from app.afiliacion a where a.org_id = p.org_id and a.persona_id = p.id and a.vigente_hasta is null) as es_socio, p.subcuenta
from app.persona p;

-- ---------------------------------------------------------------- en los libros: en las cuentas que exigen persona y en las de deudas, que siempre la llevan
select pg_temp.parchar('app.mayor_lineas(uuid,uuid,uuid,uuid,uuid)', 'coalesce(d.vehiculo_id, o.vehiculo_id), d.codigo',
  'case when d.id is not null then d.vehiculo_id else o.vehiculo_id end, d.codigo');
-- El vehículo 0000… pide lo que no es de ninguno.
select pg_temp.parchar('app.mayor_lineas(uuid,uuid,uuid,uuid,uuid)', 'coalesce(d.vehiculo_id, o.vehiculo_id) = p_vehiculo',
  'coalesce(case when d.id is not null then d.vehiculo_id else o.vehiculo_id end, ''00000000-0000-0000-0000-000000000000'') = p_vehiculo');
select pg_temp.parchar('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', 'l.cuenta_id, l.persona_id, l.tc, l.glosa, sum(l.debe)',
  'l.cuenta_id, l.persona_id, d.vehiculo_id, l.tc, l.glosa, sum(l.debe)');
select pg_temp.parchar('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', 'l.asiento_id = pag.id
',
  'l.asiento_id = pag.id
      left join app.obligacion d on d.org_id = v_org and d.id = l.obligacion_id
');
select pg_temp.parchar('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', 'l.debe > 0, l.persona_id, l.tc',
  'l.debe > 0, l.persona_id, d.vehiculo_id, l.tc');
select pg_temp.parchar('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', '''persona'', pe.nombre, ''glosa''',
  '''persona'', pe.nombre, ''subcuenta'', case when c.requiere_auxiliar or cd.id is not null then app.subcuenta(c.codigo, pe.subcuenta, case when cd.tipo = ''cobrar'' then coalesce(ve.subcuenta, 0) end) end, ''glosa''');
select pg_temp.parchar('public.libro_diario(date,date,uuid,uuid,boolean,text,text,text,boolean,integer,integer)', '      left join app.persona pe on pe.org_id = v_org and pe.id = g.persona_id
',
  '      left join app.persona pe on pe.org_id = v_org and pe.id = g.persona_id
      left join app.cuenta_deuda cd on cd.org_id = v_org and cd.cuenta_codigo = c.codigo
      left join app.vehiculo ve on ve.org_id = v_org and ve.id = g.vehiculo_id
');
select pg_temp.parchar('public.asiento_ficha(uuid)', '''persona'', p.nombre, ''glosa''',
  '''persona'', p.nombre, ''subcuenta'', case when c.requiere_auxiliar or cd.id is not null then app.subcuenta(c.codigo, p.subcuenta, case when cd.tipo = ''cobrar'' then coalesce(ve.subcuenta, 0) end) end, ''glosa''');
select pg_temp.parchar('public.asiento_ficha(uuid)', 'left join app.persona p on p.org_id = l.org_id and p.id = l.persona_id
',
  'left join app.persona p on p.org_id = l.org_id and p.id = l.persona_id
               left join app.cuenta_deuda cd on cd.org_id = l.org_id and cd.cuenta_codigo = c.codigo left join app.obligacion d on d.org_id = l.org_id and d.id = l.obligacion_id
               left join app.vehiculo ve on ve.org_id = d.org_id and ve.id = d.vehiculo_id
');
select pg_temp.parchar('public.libro_opciones()', '''activa'', c.activa)',
  '''activa'', c.activa,
          ''auxiliar'', c.requiere_auxiliar or exists (select 1 from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = c.codigo))');
select pg_temp.parchar('app.bitacora_campo(text)', '''Requiere auxiliar''',
  '''Lleva subcuenta contable''');

select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '  v_plan text;',
  '  v_plan text;
  v_deuda text;
  v_sub boolean;
  v_par boolean;');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '  v_sg := case v_c.naturaleza',
  '  select d.tipo into v_deuda from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = v_c.codigo;
  v_sub := v_c.requiere_auxiliar or v_deuda is not null;
  v_sg := case v_c.naturaleza');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '  if p_vehiculo is not null and not exists',
  '  if p_vehiculo <> ''00000000-0000-0000-0000-000000000000'' and not exists');
-- La cabecera lleva código solo si esa persona tiene movimientos con ese vehículo: con otro no hay tal subcuenta.
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', 'array_agg(distinct m.vehiculo_id)
    into v_ant, v_debe, v_haber, v_personas, v_vehiculos',
  'array_agg(distinct m.vehiculo_id),
         bool_or(m.persona_id = p_persona and coalesce(m.vehiculo_id, ''00000000-0000-0000-0000-000000000000'') = p_vehiculo)
    into v_ant, v_debe, v_haber, v_personas, v_vehiculos, v_par');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '(p_vehiculo is null or m.vehiculo_id = p_vehiculo) as va',
  '(p_vehiculo is null or coalesce(m.vehiculo_id, ''00000000-0000-0000-0000-000000000000'') = p_vehiculo) as va');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '''persona'', (select jsonb_build_object(''id'', p.id, ''nombre'', p.nombre) from',
  '''subcuenta'', case when v_sub and (p_vehiculo is null or v_deuda = ''cobrar'' and v_par) then (
      select app.subcuenta(v_c.codigo, p.subcuenta, case when p_vehiculo is not null then coalesce((select v.subcuenta from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo), 0) end)
      from app.persona p where p.org_id = v_org and p.id = p_persona) end,
    ''persona'', (select jsonb_build_object(''id'', p.id, ''nombre'', p.nombre) from');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', 'v.vehiculo_id = p_vehiculo order by v.vigente_desde desc limit 1),',
  'v.vehiculo_id = p_vehiculo order by v.vigente_desde desc limit 1),
    ''sin_placa'', nullif(p_vehiculo = ''00000000-0000-0000-0000-000000000000'', false),');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', 'jsonb_agg(jsonb_build_object(''id'', p.id, ''nombre'', p.nombre) order by',
  'jsonb_agg(jsonb_build_object(''id'', p.id, ''nombre'', p.nombre, ''subcuenta'', case when v_sub then app.subcuenta(v_c.codigo, p.subcuenta) end) order by');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '    ''saldo_anterior'', v_ant * v_sg,',
  '    ''sin_vehiculo'', nullif(v_deuda = ''cobrar'' and array_position(v_vehiculos, null) is not null, false),
    ''saldo_anterior'', v_ant * v_sg,');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', 'm.revierte_a, m.persona_id, m.tc, m.glosa, min(m.n)',
  'm.revierte_a, m.persona_id, m.vehiculo_id, m.tc, m.glosa, min(m.n)');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '''persona'', pe.nombre,',
  '''persona'', pe.nombre, ''subcuenta'', case when v_sub then app.subcuenta(v_c.codigo, pe.subcuenta, case when v_deuda = ''cobrar'' then coalesce(ve.subcuenta, 0) end) end,');
select pg_temp.parchar('public.libro_mayor(uuid,date,date,uuid,integer,uuid,uuid)', '    left join app.asiento r on',
  '    left join app.vehiculo ve on ve.org_id = v_org and ve.id = m.vehiculo_id
    left join app.asiento r on');

-- ---------------------------------------------------------------- saldos por subcuenta: cada persona y, en las deudas por cobrar, cada vehículo suyo. Suman el Mayor de la cuenta.
create function public.libro_subcuentas(p_cuenta uuid, p_desde date default null, p_hasta date default null, p_fondo uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p date[];
  v_c app.cuenta;
  v_sg int;
  v_deuda text;
  v_veh boolean;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_cuenta is null then
    raise exception 'elige la cuenta' using errcode = 'P0001';
  end if;
  perform app.libro_cuenta(v_org, p_cuenta); -- existe y es imputable
  select * into v_c from app.cuenta c where c.org_id = v_org and c.id = p_cuenta;
  select d.tipo into v_deuda from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = v_c.codigo;
  if not v_c.requiere_auxiliar and v_deuda is null then
    raise exception 'la cuenta % no lleva subcuentas: mira su Libro Mayor', v_c.codigo using errcode = 'P0001';
  end if;
  v_p := app.periodo_reporte(v_org, p_desde, p_hasta, 366);
  v_sg := case v_c.naturaleza when 'deudora' then 1 else -1 end;
  v_veh := coalesce(v_deuda = 'cobrar', false);
  return (
    with m as materialized (
      select l.persona_id, case when v_veh then l.vehiculo_id end as vehiculo_id, coalesce(sum(l.debe - l.haber) filter (where l.fecha < v_p[1]), 0) as ant,
             coalesce(sum(l.debe) filter (where l.fecha >= v_p[1]), 0) as debe, coalesce(sum(l.haber) filter (where l.fecha >= v_p[1]), 0) as haber
      from app.mayor_lineas(v_org, p_cuenta, p_fondo, null, null) l where l.fecha <= v_p[2] group by 1, 2),
    v as (
      select m.*, ve.subcuenta as num, (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = m.vehiculo_id order by vp.vigente_desde desc limit 1) as placa
      from m left join app.vehiculo ve on ve.org_id = v_org and ve.id = m.vehiculo_id
      where m.ant <> 0 or m.debe <> 0 or m.haber <> 0),
    p as (
      select v.persona_id, sum(v.ant) as ant, sum(v.debe) as debe, sum(v.haber) as haber, bool_or(v.vehiculo_id is not null) as con_veh,
             jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', coalesce(v.vehiculo_id, '00000000-0000-0000-0000-000000000000'), 'subcuenta', app.subcuenta(v_c.codigo, pe.subcuenta, coalesce(v.num, 0)), 'placa', v.placa,
               'saldo_anterior', v.ant * v_sg, 'debe', v.debe, 'haber', v.haber, 'saldo_final', (v.ant + v.debe - v.haber) * v_sg)) order by v.num nulls first) as vehiculos
      from v left join app.persona pe on pe.org_id = v_org and pe.id = v.persona_id group by v.persona_id)
    select jsonb_strip_nulls(jsonb_build_object(
      'desde', v_p[1], 'hasta', v_p[2],
      'cuenta', jsonb_build_object('id', v_c.id, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'naturaleza', v_c.naturaleza,
        'plan', (select x.codigo from app.plan_cuentas x where x.org_id = v_org and x.id = v_c.plan_id)),
      'fondo', app.libro_fondo(v_org, p_fondo),
      'personas', coalesce((select jsonb_agg(jsonb_build_object('id', p.persona_id, 'subcuenta', app.subcuenta(v_c.codigo, pe.subcuenta), 'nombre', pe.nombre,
          'saldo_anterior', p.ant * v_sg, 'debe', p.debe, 'haber', p.haber, 'saldo_final', (p.ant + p.debe - p.haber) * v_sg,
          'vehiculos', case when p.con_veh then p.vehiculos end) order by pe.subcuenta nulls last)
        from p left join app.persona pe on pe.org_id = v_org and pe.id = p.persona_id), '[]'::jsonb),
      'total', (select jsonb_build_object('subcuentas', count(*), 'saldo_anterior', coalesce(sum(p.ant), 0) * v_sg, 'debe', coalesce(sum(p.debe), 0), 'haber', coalesce(sum(p.haber), 0),
          'saldo_final', coalesce(sum(p.ant + p.debe - p.haber), 0) * v_sg) from p),
      'pendientes', app.libro_pendientes(v_org, v_p[1], v_p[2]))));
end $$;
revoke all on function public.libro_subcuentas(uuid, date, date, uuid) from public, anon;
grant execute on function public.libro_subcuentas(uuid, date, date, uuid) to authenticated;

drop function pg_temp.parchar(regprocedure, text, text, int);
