-- AHO-07: el ahorro contado también pasa solo al cerrar el día, a su banco de ahorros, y la contadora puede escribir la glosa de cada pase.
-- (Contadora, 23-dic: docs/fuentes/respuestas-contadora-2026-12-23.md. Deja sin efecto el «ahorro a mano» de CAJ-01.)
-- Nombre propio: el CLI aplica todas las migraciones en una sesión y otra dejó un «parchar» con otros parámetros.
create function pg_temp.parche(p_fn regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception 'parche sin aplicar en %: %', p_fn, left(p_antes, 80);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- a qué banco pasa cada caja
create or replace function app.caja_destino_validar() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.tipo = 'banco' and new.uso is null then
    new.uso := 'general';
  end if;
  if new.destino_id is not null and (new.tipo = 'banco' or not exists (select 1 from app.caja b
       where b.org_id = new.org_id and b.id = new.destino_id and b.tipo = 'banco' and b.moneda = new.moneda)) then
    raise exception 'El destino de una caja de efectivo es una cuenta de banco de su misma moneda.' using errcode = 'P0001';
  end if;
  if new.destino_id is not null and not exists (select 1 from app.caja b where b.org_id = new.org_id and b.id = new.destino_id and b.uso = app.caja_lado(new)) then
    raise exception 'El ahorro es dinero de los socios: su caja solo pasa al banco de ahorros, y las de ingresos, al banco general.' using errcode = 'P0001';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- la glosa de cada pase
-- Viaja dentro de su pase y no cuenta para saber si lo que se vio cambió.
select pg_temp.parche('public.cerrar_dia(text, uuid, jsonb)',
  'if p_pases is distinct from (',
  $d$if (select coalesce(jsonb_object_agg(e.key, case jsonb_typeof(e.value) when 'object' then e.value - 'glosa' else e.value end), '{}') from jsonb_each(p_pases) e) is distinct from ($d$);
-- 150 caracteres: al cambiar la fecha se le suma la anterior y el motivo, y el detalle admite 500.
select pg_temp.parche('public.cerrar_dia(text, uuid, jsonb)',
  $a$values (v_org, v_id, 'Pase del cierre del día ' || to_char(v_pre.fecha, 'DD/MM/YYYY'));$a$,
  $d$values (v_org, v_id, coalesce(app.obl_texto(p_pases -> v_x.caja_id::text -> 'glosa', 'La glosa del pase', 150, false),
                               'Pase del cierre del día ' || to_char(v_pre.fecha, 'DD/MM/YYYY')));$d$);

-- Al cambiar la fecha se conserva la glosa con la que se cerró el día.
select pg_temp.parche('public.cambiar_fecha_pase(uuid, date, text)',
  '  v_cierre date;', E'  v_cierre date;\n  v_glosa text;');
select pg_temp.parche('public.cambiar_fecha_pase(uuid, date, text)',
  'select p.fecha into v_cierre from app.cierre_caja cc',
  E'select p.fecha, d.glosa into v_cierre, v_glosa from app.cierre_caja cc\n  join app.operacion_detalle d on d.org_id = cc.org_id and d.operacion_id = cc.operacion_id');
select pg_temp.parche('public.cambiar_fecha_pase(uuid, date, text)',
  $a$'Pase del cierre del día ' || to_char(v_cierre, 'DD/MM/YYYY') || ', antes con fecha '$a$,
  $d$v_glosa || ', antes con fecha '$d$);
drop function pg_temp.parche(regprocedure, text, text, int);
