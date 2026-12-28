-- Mínimo de hojas desde la gestión 2027 (Anett, PR #140; aprobado por el CTO el 27-dic). Solo hoja de ruta:
--  · quien entró al sindicato después del 1 de julio de la gestión cumple con 27 y recibe medio Canastón;
--  · los demás completan 52 si les faltan 12 o más (margen_hojas pasa de 12 a 11); si no, 48.
-- Las gestiones anteriores a 2027 conservan margen 12 y no tienen mínimo de vehículo nuevo.
alter table app.parametro_gestion
  add column minimo_hojas_nuevo int default 27 check (minimo_hojas_nuevo between 0 and 52), -- null: la gestión no tiene esta regla
  alter column margen_hojas set default 11;
update app.parametro_gestion p set
  minimo_hojas_nuevo = case when g.anio >= 2027 then p.minimo_hojas_nuevo end,
  margen_hojas = case when g.anio >= 2027 and p.margen_hojas = 12 then 11 else p.margen_hojas end -- un margen cambiado a mano se respeta
from app.gestion g where g.org_id = p.org_id and g.id = p.gestion_id;

alter table app.canaston_entrega add column medio boolean not null default false;
comment on column app.canaston_entrega.medio is 'Se entregó medio Canastón: el vehículo entró a mitad de gestión y cumplió solo su mínimo';

create function pg_temp.parchar_minimo(p_fn regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) = 0 then
    return;
  end if;
  if (length(v_def) - length(replace(v_def, p_antes, ''))) <> length(p_antes) then
    raise exception '% cambió: revisar esta migración (%)', p_fn, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parchar_minimo('public.abrir_gestion(integer,date,date)', 'insert into app.parametro_gestion (org_id, gestion_id) values (v_org, v_id);',
  'insert into app.parametro_gestion (org_id, gestion_id) values (v_org, v_id);
  if p_anio < 2027 then -- las reglas de hojas de 2027 no alcanzan a las anteriores
    update app.parametro_gestion set margen_hojas = 12, minimo_hojas_nuevo = null where gestion_id = v_id;
  end if;');

-- La regla de hoja de ruta se usa en dos sitios (el mínimo de hoy y el de «pagada con otra modalidad»): pasa a calcularse una vez.
select pg_temp.parchar_minimo('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)', 'v_camioneta int;', 'v_camioneta int;
  v_nuevo int;      -- mínimo de quien entró después del 1 de julio (null: la gestión no tiene esa regla)
  v_hoja int;       -- mínimo de hoja de ruta de este vehículo');
select pg_temp.parchar_minimo('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)', 'coalesce(max(pg.minimo_camioneta), 52)
    into v_min, v_cero, v_margen, v_radio, v_camioneta', 'coalesce(max(pg.minimo_camioneta), 52), max(pg.minimo_hojas_nuevo)
    into v_min, v_cero, v_margen, v_radio, v_camioneta, v_nuevo');
select pg_temp.parchar_minimo('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)', '
                  -- hoja de ruta: si compró algo y le faltan hasta `margen` para llegar al total, completa hasta el mínimo; si no, hasta el total
                  else case when v_sem > 0 and v_cero - v_sem <= v_margen then v_min else v_cero end end;', '
                  else v_hoja end;');
select pg_temp.parchar_minimo('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'case f when ''hoja'' then case when v_sem > 0 and v_cero - v_sem <= v_margen then v_min else v_cero end', 'case f when ''hoja'' then v_hoja');
select pg_temp.parchar_minimo('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)', 'if v_mia = ''frecuencia_anual'' then',
  '-- Si compró algo y le faltan hasta `margen` para llegar al total, completa hasta el mínimo; si no, hasta el total.
  v_hoja := case when v_sem > 0 and v_cero - v_sem <= v_margen then v_min else v_cero end;
  -- Quien entró al sindicato después del 1 de julio y no llega a ese mínimo cumple con el suyo. La fecha es la de su primera placa o
  -- titular, no la de carga. Quien vuelve (reactivado, o dado de alta otra vez con su placa) no es nuevo: quien no trabaja paga todo el
  -- tiempo parado. Límite: si años después la placa pasa a otro vehículo, ese también se lee como antiguo.
  if v_nuevo < v_hoja and v_sem + v_niv + 52 * v_anual < v_hoja
     and app.vehiculo_alta(p_org, p_vehiculo) > make_date(p_gestion, 7, 1)
     and not exists (select 1 from app.vehiculo_placa mp join app.vehiculo_placa vp on vp.org_id = mp.org_id and vp.placa = mp.placa and vp.vehiculo_id <> mp.vehiculo_id
                     where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo and vp.vigente_desde <= make_date(p_gestion, 7, 1)) then
    v_hoja := v_nuevo;
  end if;

  if v_mia = ''frecuencia_anual'' then');

-- Canastón: medio para quien cumplió con menos que el mínimo normal (solo pasa con el vehículo nuevo).
select pg_temp.parchar_minimo('public.elegibilidad_canaston(integer,date,uuid)', 'v_radio int;', 'v_radio int;
  v_nuevo int;');
select pg_temp.parchar_minimo('public.elegibilidad_canaston(integer,date,uuid)', 'pg.minimo_radio_movil into v_limite, v_min, v_cero, v_margen, v_radio',
  'pg.minimo_radio_movil, pg.minimo_hojas_nuevo into v_limite, v_min, v_cero, v_margen, v_radio, v_nuevo');
select pg_temp.parchar_minimo('public.elegibilidad_canaston(integer,date,uuid)', '''minimo_radio'', v_radio,', '''minimo_radio'', v_radio, ''minimo_nuevo'', v_nuevo,');
select pg_temp.parchar_minimo('public.elegibilidad_canaston(integer,date,uuid)', '''faltante'', f.pendiente,',
  '''medio'', f.veredicto = ''elegible'' and f.cobra = ''hoja'' and f.minimo < v_min, ''faltante'', f.pendiente,');

select pg_temp.parchar_minimo('app.canaston_fila(uuid,uuid,integer,text)', '''observacion'', e.observacion)', '''observacion'', e.observacion, ''medio'', e.medio)');

select pg_temp.parchar_minimo('public.entregar_canaston(uuid,integer,text)', 'v_id uuid;', 'v_id uuid;
  v_medio boolean;');
select pg_temp.parchar_minimo('public.entregar_canaston(uuid,integer,text)',
  'insert into app.canaston_entrega (org_id, vehiculo_id, gestion, persona_id, fecha, observacion)
  values (v_org, p_vehiculo, p_gestion, v_pers, v_hoy, v_obs) returning id into v_id;
  return jsonb_build_object(''id'', v_id,',
  'v_medio := v_cobra = ''hoja'' and not v_f.exento and v_f.minimo < coalesce((select pg.minimo_hojas from app.gestion g
    join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = v_org and g.anio = p_gestion), 48);
  insert into app.canaston_entrega (org_id, vehiculo_id, gestion, persona_id, fecha, observacion, medio)
  values (v_org, p_vehiculo, p_gestion, v_pers, v_hoy, v_obs, v_medio) returning id into v_id;
  return jsonb_build_object(''id'', v_id, ''medio'', v_medio,');

drop function pg_temp.parchar_minimo(regprocedure, text, text);
