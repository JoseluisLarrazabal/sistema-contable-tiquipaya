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

-- ---------------------------------------------------------------- cuánto ahorro pasa
-- Una devolución hecha después del día que se cierra ya sacó dinero de esa caja: pasa lo que queda. Así el ahorro no frena el cierre.
-- De lo contado se resta solo lo que salió DESPUÉS de contar (lo de antes ya faltaba en el conteo); del libro, todo lo posterior.
select pg_temp.parche('app.cierre_cajas(uuid, date, uuid)',
  'greatest(least(c.contado, s.saldo), 0)',
  $d$greatest(least(c.contado + case when k.tipo = 'ahorro' then least(0, (select coalesce(sum(m.delta), 0)
                from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
                where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha and o.seq > greatest(c.corte, c.hasta_seq))) else 0 end,
              s.saldo, s.saldo + case when k.tipo = 'ahorro' then
              (select min(t.suma) from (select sum(sum(m.delta)) over (order by m.fecha) as suma from app.caja_movimiento m
                                        where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha group by m.fecha) t) end), 0)$d$);
-- La contadora puede dejar el ahorro en su caja ese día (hay devoluciones el fin de semana): esa caja no viene en p_pases.
select pg_temp.parche('public.cerrar_dia(text, uuid, jsonb)',
  E'x where x.importe > 0) then\n    raise exception ''Lo que pasa a banco',
  E'x where x.importe > 0\n         and (p_pases ? x.caja_id::text or not exists (select 1 from app.caja k where k.org_id = v_org and k.id = x.caja_id and k.tipo = ''ahorro''))) then\n    raise exception ''Lo que pasa a banco');
select pg_temp.parche('public.cerrar_dia(text, uuid, jsonb)',
  E'    v_id := null;\n', E'    v_id := null;\n    if not p_pases ? v_x.caja_id::text then\n      v_x.importe := 0;\n    end if;\n');

-- Sin nada que pasar no hace falta tener configurados los traspasos.
select pg_temp.parche('public.cerrar_dia(text, uuid, jsonb)', 'v_pre.id) x where x.importe > 0) then', 'v_pre.id) x where x.importe > 0 and p_pases ? x.caja_id::text) then');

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
-- Repetir el envío con otra glosa u otra marca de ahorro (se cortó la conexión y se corrigió) no cambia nada: los asientos ya existen. Se dice.
select pg_temp.parche('public.cerrar_dia(text, uuid, jsonb)',
  $a$      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;$a$,
  $d$      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    if exists (select 1 from app.cierre_caja cc join app.operacion_detalle d on d.org_id = cc.org_id and d.operacion_id = cc.operacion_id
               where cc.org_id = v_org and cc.fin_id = v_prev.id
                 and app.obl_texto(p_pases -> cc.caja_id::text -> 'glosa', 'La glosa del pase', 150, false) <> d.glosa)
       or exists (select 1 from app.cierre_caja cc join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id and k.tipo = 'ahorro'
                  where cc.org_id = v_org and cc.fin_id = v_prev.id and (cc.importe > 0) <> (p_pases ? cc.caja_id::text)) then
      raise exception 'El día ya se había cerrado con el envío anterior: quedaron las glosas y los pases de ese envío. Míralos en «Último cierre» y en el Libro Diario.' using errcode = 'P0001';
    end if;$d$);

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
