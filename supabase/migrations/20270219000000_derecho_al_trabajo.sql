-- Derecho al trabajo (CTO con la contadora, 28-dic-2026; docs/plan-correcciones-contadora.md): el vehículo de línea marcado paga Bs 60 por
-- semana, enteros a FON-BC (cuenta 4110103), en lugar de la hoja de ruta. La marca rige por fecha: las semanas anteriores se siguen debiendo
-- como hoja, nada se condona. Esas semanas no cuentan para mínimos, nivelación ni Canastón, y quien debe no trabaja: se paga en orden.
-- Precio y cuenta salen de la configuración. No se toca ningún asiento ni se borra historia.

-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create or replace function pg_temp.parche(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  v_n int := (length(v_def) - length(replace(v_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche de % esperaba 1 coincidencia y halló %: %', p_f, v_n, p_viejo;
  end if;
  execute replace(v_def, p_viejo, p_nuevo);
end $$;

-- ---------------------------------------------------------------- la marca
-- Rige de `desde` (lunes) a `hasta` (lunes, excluido; vacío: sigue). hasta = desde: marca quitada antes de regir.
create table app.derecho_trabajo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  desde date not null check (extract(isodow from desde) = 1),
  hasta date check (extract(isodow from hasta) = 1 and hasta >= desde),
  motivo text not null check (btrim(motivo) <> ''),
  motivo_fin text,
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  cerrado_por uuid references auth.users (id),
  cerrado_en timestamptz,
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  check ((hasta is null) = (cerrado_en is null)),
  constraint derecho_trabajo_sin_solape exclude using gist (org_id with =, vehiculo_id with =, daterange(desde, hasta, '[)') with &&)
);
create index derecho_trabajo_vehiculo on app.derecho_trabajo (org_id, vehiculo_id);
alter table app.derecho_trabajo enable row level security;
revoke all on app.derecho_trabajo from public, anon, authenticated;
grant select on app.derecho_trabajo to authenticated;
create policy derecho_trabajo_select on app.derecho_trabajo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'AUX', 'VEN', 'FIS'));
create trigger auditar_ins_del after insert or delete on app.derecho_trabajo for each row execute function app.auditar('org_id');
create trigger auditar_upd after update on app.derecho_trabajo for each row when (old.* is distinct from new.*) execute function app.auditar('org_id');
create trigger auditar_no_truncar before truncate on app.derecho_trabajo for each statement execute function app.audit_log_inmutable();
create trigger no_borrar before delete on app.derecho_trabajo for each row execute function app.no_borrar();
alter table app.derecho_trabajo enable always trigger auditar_ins_del;
alter table app.derecho_trabajo enable always trigger auditar_upd;
alter table app.derecho_trabajo enable always trigger auditar_no_truncar;
alter table app.derecho_trabajo enable always trigger no_borrar;

comment on table app.derecho_trabajo is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Derecho al trabajo","registro":["vehiculo_id","desde"]}';

create view public.v_derecho_trabajo with (security_invoker = true) as
  select vehiculo_id, desde, hasta, motivo, motivo_fin from app.derecho_trabajo;
revoke all on public.v_derecho_trabajo from public, anon, authenticated;
grant select on public.v_derecho_trabajo to authenticated;

create function app.es_derecho(p_org uuid, p_vehiculo uuid, p_lunes date) returns boolean
language sql stable set search_path = '' as $$
  select exists (select 1 from app.derecho_trabajo d where d.org_id = p_org and d.vehiculo_id = p_vehiculo
                 and p_lunes >= d.desde and (d.hasta is null or p_lunes < d.hasta))
$$;

-- Cuántas semanas de la gestión van por derecho al trabajo (pagadas o no, pasadas o por venir).
create function app.semanas_derecho(p_org uuid, p_vehiculo uuid, p_gestion integer) returns integer
language sql stable set search_path = '' as $$
  select case when not exists (select 1 from app.derecho_trabajo d where d.org_id = p_org and d.vehiculo_id = p_vehiculo) then 0
         else (select count(*)::int from generate_series(1, 52) n
               where app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, p_gestion, n))) end
$$;

-- Lo que debe por derecho al trabajo antes de la semana de p_hoy (mismo contrato que app.frecuencias_atrasadas).
create function app.derecho_atrasadas(p_org uuid, p_vehiculo uuid, p_hoy date) returns table (gestion integer, semana integer, lunes date)
language sql stable set search_path = '' as $$
  select s.gestion, s.semana, l.lunes
  from app.derecho_trabajo d
  cross join lateral (select g::date as lunes from generate_series(d.desde::timestamp,
                        (least(d.hasta, p_hoy - (extract(isodow from p_hoy)::int - 1)) - 1)::timestamp, interval '7 days') g) l
  cross join lateral app.semana_operativa(p_org, l.lunes) s
  where d.org_id = p_org and d.vehiculo_id = p_vehiculo and s.semana is not null
    and exists (select 1 from app.semanas_en_servicio(p_org, s.gestion, p_vehiculo) e where e.semana = s.semana)
    and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = s.gestion and h.semana = s.semana)
  order by 1, 2
$$;

create function app.debidas(p_uso text, p_org uuid, p_vehiculo uuid, p_hoy date, p_corte date default null)
returns table (gestion integer, semana integer, lunes date) language sql stable set search_path = '' as $$
  select * from app.derecho_atrasadas(p_org, p_vehiculo, coalesce(p_corte, p_hoy)) where p_uso = 'derecho_trabajo'
  union all
  select * from app.frecuencias_atrasadas(p_org, p_vehiculo, p_hoy, p_corte) where p_uso is distinct from 'derecho_trabajo'
  order by 1, 2
$$;

-- Lo que va antes del derecho al trabajo de la semana p_lunes: lo mismo que hoy frena una hoja de ruta, las gestiones pasadas (null: nada).
-- Las hojas atrasadas de la gestión en curso no lo frenan: se nivelan después (regla del CTO).
create function app.derecho_hoja_pendiente(p_org uuid, p_vehiculo uuid, p_lunes date, p_hoy date) returns text
language plpgsql stable set search_path = '' as $$
declare
  v_gc int := app.gestion_en_curso(p_org, p_hoy);
  v_g int;
  v_f record;
begin
  select s.gestion into v_g from app.semana_operativa(p_org, p_lunes) s;
  if app.hojas_autorizado(p_org, p_vehiculo) or not app.hojas_revisar_anteriores(p_org, p_vehiculo, v_gc) then
    return null;
  end if;
  -- una semana de derecho de una gestión ya pasada también espera las hojas de esa gestión
  select * into v_f from app.hojas_debidas(p_org, p_vehiculo, least(v_g + 1, v_gc)) d order by d.gestion limit 1;
  if not found then
    return null;
  end if;
  return case v_f.estado
    when 'falta' then format('primero se pagan las hojas de ruta de la gestión %s: le faltan %s', v_f.gestion, v_f.faltante)
    when 'revisar' then format('la gestión %s se pagó en parte con otra modalidad: Contabilidad tiene que revisarla antes de cobrar', v_f.gestion)
    else format('falta cargar cuántas hojas compró en %s: lo carga la contadora', v_f.gestion) end;
end $$;

-- Orden entre las dos clases de semanas: el motivo por el que este cobro todavía no va, o null.
create function app.derecho_orden(p_org uuid, p_vehiculo uuid, p_uso text, p_lunes date, p_gestion integer, p_hoy date) returns text
language plpgsql stable set search_path = '' as $$
declare
  v_gc int := app.gestion_en_curso(p_org, p_hoy);
  v_g int := p_gestion;
  v_d record;
begin
  if p_uso = 'derecho_trabajo' then
    return app.derecho_hoja_pendiente(p_org, p_vehiculo, p_lunes, p_hoy);
  end if;
  if p_uso not in ('hoja', 'nivelacion') then
    return null;
  end if;
  if p_uso = 'hoja' then
    select s.gestion into v_g from app.semana_operativa(p_org, p_lunes) s;
  end if;
  select d.gestion, d.semana into v_d from app.derecho_atrasadas(p_org, p_vehiculo, p_hoy + 7) d
  where d.lunes <= p_hoy and case when p_uso = 'hoja' then d.lunes < p_lunes else d.gestion < v_g end
    -- el autorizado compra la gestión en curso sin las pasadas
    and not (d.gestion < v_gc and v_g >= v_gc and app.hojas_autorizado(p_org, p_vehiculo))
  order by d.lunes limit 1;
  if not found then
    return null;
  end if;
  return format('debe derecho al trabajo desde la semana %s de %s: se paga primero', v_d.semana, v_d.gestion);
end $$;

revoke all on function app.es_derecho(uuid, uuid, date), app.semanas_derecho(uuid, uuid, integer), app.derecho_atrasadas(uuid, uuid, date),
  app.debidas(text, uuid, uuid, date, date), app.derecho_hoja_pendiente(uuid, uuid, date, date), app.derecho_orden(uuid, uuid, text, date, integer, date)
  from public, anon, authenticated;

-- ---------------------------------------------------------------- poner y quitar la marca
create function public.marcar_derecho_trabajo(p_vehiculo uuid, p_activar boolean, p_desde date default null, p_motivo text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid;
  v_hoy date;
  v_l date;
  v_veh app.vehiculo;
  v_m app.derecho_trabajo;
  v_motivo text;
  v_p record;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual();
  v_hoy := app.hoy(v_org);
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'la carta o motivo', 300, true);
  if p_activar is null then
    raise exception 'indica si paga hoja de ruta o derecho al trabajo' using errcode = 'P0001';
  end if;
  -- Nunca hacia atrás de la semana en curso: lo ya transcurrido se sigue debiendo como lo que era.
  if p_desde is not null and (not isfinite(p_desde) or p_desde < date_trunc('week', v_hoy)::date or p_desde > v_hoy + 60) then
    raise exception 'la fecha va desde el lunes de la semana en curso (%) hasta dos meses adelante', to_char(date_trunc('week', v_hoy), 'DD/MM/YYYY')
      using errcode = 'P0001';
  end if;
  v_l := date_trunc('week', coalesce(p_desde, v_hoy))::date;
  -- El mismo candado que toma el cobro: nadie paga una semana mientras cambia de clase.
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for no key update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  select * into v_m from app.derecho_trabajo d where d.org_id = v_org and d.vehiculo_id = p_vehiculo and d.hasta is null;
  if p_activar then
    if v_veh.modalidad <> 'hoja_ruta' or v_veh.baja_fecha is not null then
      raise exception 'el derecho al trabajo es solo para vehículos de línea (hoja de ruta) activos' using errcode = 'P0001';
    end if;
    if v_m.id is not null then
      raise exception 'el vehículo ya paga derecho al trabajo desde el %', to_char(v_m.desde, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    if not exists (select 1 from app.concepto k where k.org_id = v_org and k.uso = 'derecho_trabajo' and k.activo) then
      raise exception 'falta configurar el concepto de derecho al trabajo, o está inactivo: sin él no se podría cobrar' using errcode = 'P0001';
    end if;
    select c.gestion, c.semana into v_p from app.hoja_condonada c
    where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.anulado_at is null and app.lunes_de(v_org, c.gestion, c.semana) >= v_l
    order by c.gestion, c.semana limit 1;
    if found then
      raise exception 'la semana % de % está condonada: vuelve a «Sin pagar» en el Kardex o elige desde una semana posterior', v_p.semana, v_p.gestion
        using errcode = 'P0001';
    end if;
  else
    if v_m.id is null then
      raise exception 'el vehículo no paga derecho al trabajo' using errcode = 'P0001';
    end if;
    v_l := greatest(v_l, v_m.desde);
  end if;
  -- Lo ya pagado no cambia de clase.
  select h.gestion, h.semana, app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) as recibo into v_p
  from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  where h.org_id = v_org and h.vehiculo_id = p_vehiculo and app.lunes_de(v_org, h.gestion, h.semana) >= v_l
  order by h.gestion desc, h.semana desc limit 1;
  if found then
    raise exception 'la semana % de % ya está pagada (%): elige desde una semana posterior', v_p.semana, v_p.gestion, v_p.recibo using errcode = 'P0001';
  end if;
  if p_activar and exists (select 1 from app.kardex_cobro c, app.semana_operativa(v_org, v_l) s
                           where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.tipo = 'nivelacion' and c.semana is null
                             and c.anulada_por is null and c.gestion >= s.gestion) then
    raise exception 'las hojas de esa gestión ya se nivelaron: elige desde una fecha posterior' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  begin
    if p_activar then
      insert into app.derecho_trabajo (org_id, vehiculo_id, desde, motivo) values (v_org, p_vehiculo, v_l, v_motivo);
    else
      update app.derecho_trabajo set hasta = v_l, motivo_fin = v_motivo, cerrado_por = auth.uid(), cerrado_en = now() where id = v_m.id;
    end if;
  exception when exclusion_violation then
    raise exception 'esas semanas ya estuvieron con derecho al trabajo: elige desde una fecha posterior' using errcode = 'P0001';
  end;
end $$;
revoke all on function public.marcar_derecho_trabajo(uuid, boolean, date, text) from public, anon;
grant execute on function public.marcar_derecho_trabajo(uuid, boolean, date, text) to authenticated;

-- Y al revés: una semana de derecho al trabajo no se condona.
select pg_temp.parche('public.condonar_hoja(uuid,integer,integer,boolean,text)',
  'if app.cobra_modalidad(v_veh.modalidad) is distinct from ''hoja'' then',
  'if app.es_derecho(v_org, p_vehiculo, app.lunes_de(v_org, p_gestion, p_semana)) then
    raise exception ''la semana % de % paga derecho al trabajo: no se condona'', p_semana, p_gestion using errcode = ''P0001'';
  end if;
  if app.cobra_modalidad(v_veh.modalidad) is distinct from ''hoja'' then');

-- Alta con la marca, de una vez: rige desde la semana en curso salvo que se indique otra.
create function public.registrar_vehiculo_derecho(p_codigo text, p_modalidad text, p_linea_id uuid, p_placa text, p_titular_id uuid, p_motivo text,
  p_desde date default null, p_derecho_desde date default null, p_es_doble boolean default null, p_nro_movil text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_id := public.registrar_vehiculo(p_codigo, p_modalidad, p_linea_id, p_placa, p_titular_id, p_desde, p_es_doble => p_es_doble, p_nro_movil => p_nro_movil);
  perform public.marcar_derecho_trabajo(v_id, true, p_derecho_desde, p_motivo);
  return v_id;
end $$;
revoke all on function public.registrar_vehiculo_derecho(text, text, uuid, text, uuid, text, date, date, boolean, text) from public, anon;
grant execute on function public.registrar_vehiculo_derecho(text, text, uuid, text, uuid, text, date, date, boolean, text) to authenticated;

-- Cambiar de modalidad con la marca puesta o semanas sin pagar las dejaría sin cobrador.
select pg_temp.parche('public.guardar_vehiculo(uuid,text,uuid,text,integer,text,boolean,text)',
  'perform app.fijar_contexto_auditoria(null);',
  'if p_modalidad <> ''hoja_ruta'' and (exists (select 1 from app.derecho_trabajo d where d.org_id = v_org and d.vehiculo_id = p_id
        and (d.hasta is null or d.hasta > app.hoy(v_org)))
      or exists (select 1 from app.derecho_atrasadas(v_org, p_id, app.hoy(v_org) + 7))) then
    raise exception ''el vehículo tiene derecho al trabajo vigente o sin pagar: quita la marca y cobra lo que debe antes de cambiar la modalidad'' using errcode = ''P0001'';
  end if;
  perform app.fijar_contexto_auditoria(null);');

-- ---------------------------------------------------------------- el uso nuevo
alter table app.concepto drop constraint concepto_uso_valor, drop constraint concepto_uso_naturaleza;
alter table app.concepto add constraint concepto_uso_valor check (uso = any (array['hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal',
    'frecuencia_anual', 'frecuencia_camioneta', 'derecho_trabajo', 'deuda_entrada', 'deuda_salida', 'banco_comision', 'banco_interes'])),
  add constraint concepto_uso_naturaleza check (uso is null
    or uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre
    or uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta', 'derecho_trabajo')
       and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not importe_libre
    or uso = 'deuda_entrada' and naturaleza = 'cobro_cxc' and importe_libre and serie not in ('HR', 'AH', 'EG')
    or uso = 'deuda_salida' and naturaleza = 'egreso' and importe_libre and serie = 'EG'
    or uso = 'banco_comision' and naturaleza = 'egreso' and importe_libre and serie = 'EG'
    or uso = 'banco_interes' and naturaleza = 'ingreso_libre' and importe_libre and serie not in ('HR', 'AH', 'EG'));
select pg_temp.parche('app.concepto_uso_validar()',
  '(new.uso in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'') and',
  '(new.uso in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'', ''derecho_trabajo'') and');
select pg_temp.parche('public.fijar_uso_concepto(text,text)',
  '''frecuencia_camioneta'', ''deuda_entrada''', '''frecuencia_camioneta'', ''derecho_trabajo'', ''deuda_entrada''');
select pg_temp.parche('public.fijar_uso_concepto(text,text)',
  'frecuencia_camioneta, deuda_entrada', 'frecuencia_camioneta, derecho_trabajo, deuda_entrada');
select pg_temp.parche('app.bitacora_texto(text)'::regprocedure,
  '(''frecuencia_camioneta'', ''Frecuencia de camionetas'')', '(''frecuencia_camioneta'', ''Frecuencia de camionetas''), (''derecho_trabajo'', ''Derecho al trabajo'')');
select pg_temp.parche('app.fecha_precio(uuid,text,integer,integer,date)',
  '''frecuencia_camioneta'')', '''frecuencia_camioneta'', ''derecho_trabajo'')');
select pg_temp.parche('app.operacion_hija_validar()',
  'if v_k.uso in (''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'')',
  'if v_k.uso in (''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'', ''derecho_trabajo'')');
select pg_temp.parche('app.operacion_hija_validar()',
  'not in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'')',
  'not in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'', ''derecho_trabajo'')');

-- ---------------------------------------------------------------- kardex
alter table app.kardex_cobro drop constraint kardex_cobro_tipo_check, drop constraint kardex_cobro_semana_tipo;
alter table app.kardex_cobro add constraint kardex_cobro_tipo_check check (tipo in ('nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta',
    'frecuencia_anual', 'frecuencia_camioneta', 'derecho_trabajo')),
  add constraint kardex_cobro_semana_tipo check (semana is null or tipo in ('nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta',
    'frecuencia_camioneta', 'derecho_trabajo'));

select pg_temp.parche('app.kardex_hoja_registrar()',
  'if v_uso is null or v_uso not in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'') then',
  'if v_uso is null or v_uso not in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'', ''derecho_trabajo'') then');
select pg_temp.parche('app.kardex_hoja_registrar()',
  'and k.uso in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'') limit 1;',
  'and k.uso in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'', ''derecho_trabajo'') limit 1;');
-- Anular un recibo de derecho al trabajo deja la semana debiéndose como tal: no abre una falta de hojas.
select pg_temp.parche('app.kardex_hoja_registrar()',
  'c.operacion_id = v_o.revierte_a loop', 'c.operacion_id = v_o.revierte_a and c.tipo <> ''derecho_trabajo'' loop');
-- Cada semana se paga con lo que le toca, entre por donde entre.
select pg_temp.parche('app.kardex_hoja_registrar()',
  'select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
    from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
    where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana;',
  'if app.es_derecho(new.org_id, v_o.vehiculo_id, app.lunes_de(new.org_id, new.gestion, new.semana)) then
      raise exception ''la semana % de % paga derecho al trabajo, no hoja de ruta'', new.semana, new.gestion using errcode = ''P0001'';
    end if;
    select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
    from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
    where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana;');
select pg_temp.parche('app.kardex_hoja_registrar()',
  'insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
      values (new.org_id, new.operacion_id, v_o.vehiculo_id, v_uso, v_g, v_s, 1);',
  'if (v_uso = ''derecho_trabajo'') <> app.es_derecho(new.org_id, v_o.vehiculo_id, app.lunes_de(new.org_id, v_g, v_s)) then
        raise exception ''%'', format(case when v_uso = ''derecho_trabajo'' then ''la semana %s de %s no paga derecho al trabajo''
          else ''la semana %s de %s paga derecho al trabajo'' end, v_s, v_g) using errcode = ''P0001'';
      end if;
      insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
      values (new.org_id, new.operacion_id, v_o.vehiculo_id, v_uso, v_g, v_s, 1);');
select pg_temp.parche('app.kardex_hoja_registrar()',
  'if v_uso = ''frecuencia_anual'' and (new.semana is not null or new.cantidad <> 1) then',
  'if v_uso = ''derecho_trabajo'' then
    raise exception ''el derecho al trabajo se cobra por semana'' using errcode = ''P0001'';
  end if;
  if v_uso = ''frecuencia_anual'' and (new.semana is not null or new.cantidad <> 1) then');

select pg_temp.parche('app.kardex_hoja_registrar()',
  'case when v_uso = ''nivelacion'' then ''la semana'' else', 'case when v_uso in (''nivelacion'', ''derecho_trabajo'') then ''la semana'' else');

-- ---------------------------------------------------------------- las hojas no cuentan esas semanas
-- Con fecha límite se mira el Canastón: allí el derecho al trabajo no rebaja el mínimo (no cuenta para ningún beneficio).
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)', 'v_falta int;', 'v_falta int;
  v_dt int;         -- semanas de la gestión con derecho al trabajo');
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'select coalesce(v_prev.hojas, 0) + p_extra + count(*)::int into v_sem',
  'v_dt := app.semanas_derecho(p_org, p_vehiculo, p_gestion);
  select coalesce(v_prev.hojas, 0) + p_extra + count(*)::int into v_sem');
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'and (p_limite is null or o.fecha <= greatest(p_limite, app.inicio_gestion(p_org, p_gestion + 1) - 1));',
  'and (p_limite is null or o.fecha <= greatest(p_limite, app.inicio_gestion(p_org, p_gestion + 1) - 1))
    and (v_dt = 0 or not app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, p_gestion, h.semana)));');
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'and o.fecha > greatest(p_limite, app.inicio_gestion(p_org, p_gestion + 1) - 1));',
  'and o.fecha > greatest(p_limite, app.inicio_gestion(p_org, p_gestion + 1) - 1)
        and (v_dt = 0 or not app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, p_gestion, h.semana))));');
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'else v_hoja end;', 'else v_hoja end;
    -- Las semanas de derecho al trabajo no se deben como hoja (el mínimo de quien entró a mitad de año también las resta). Con todas
    -- las semanas desde su alta en derecho no debe ninguna, salvo que la placa ya circulara en otro registro: ese no es nuevo.
    if v_dt > 0 and p_limite is null then
      v_minimo := case when not exists (select 1 from generate_series(1, 52) n
          where app.lunes_de(p_org, p_gestion, n) + 6 >= app.vehiculo_alta(p_org, p_vehiculo)
            and not app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, p_gestion, n)))
        and not exists (select 1 from app.vehiculo_placa mp join app.vehiculo_placa vp on vp.org_id = mp.org_id and vp.placa = mp.placa and vp.vehiculo_id <> mp.vehiculo_id
                        where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo and vp.vigente_desde <= make_date(p_gestion, 7, 1)) then 0
        else greatest(0, least(v_minimo - case when v_hoja = v_nuevo then v_dt else 0 end, v_cero - v_dt)) end;
    end if;');
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'else c.tipo end from app.kardex_cobro c
        where', 'else c.tipo end from app.kardex_cobro c
        where c.tipo <> ''derecho_trabajo'' and');
select pg_temp.parche('app.otra_modalidad(uuid,uuid,integer,text)',
  'else c.tipo end <> p_cobra)', 'else c.tipo end <> p_cobra and c.tipo <> ''derecho_trabajo'')');

create or replace function app.hojas_revisar_anteriores(p_org uuid, p_vehiculo uuid, p_gestion integer)
returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from app.autorizacion_hojas a where a.org_id = p_org and a.vehiculo_id = p_vehiculo)
      or not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion
                     and not app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, h.gestion, h.semana)))
$$;
-- La semana 52 con derecho al trabajo no es una hoja que todavía se venda.
select pg_temp.parche('app.semana_52_por_vender(uuid,uuid,integer,date)',
  's.semana = 52)', 's.semana = 52 and not app.es_derecho(p_org, p_vehiculo, s.lunes))');
-- Quien pagó derecho al trabajo el año anterior no «vuelve»: estaba trabajando.
select pg_temp.parche('app.semanas_retorno(uuid,uuid,integer,date)',
  '-- exento (también el incorporado después) y sin datos no entran',
  'and not app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, p_gestion, s.n))
    and app.semanas_derecho(p_org, p_vehiculo, p_gestion - 1) = 0
    -- exento (también el incorporado después) y sin datos no entran');

select pg_temp.parche('public.semanas_sin_comprar(integer,uuid,text)',
  'e.vehiculo_id = v.id and e.lunes <= v_hoy', 'e.vehiculo_id = v.id and e.lunes <= v_hoy and not app.es_derecho(v_org, v.id, e.lunes)');
select pg_temp.parche('public.kardex_vehiculo(uuid,integer)',
  'when vivo.operacion_id is not null then ''comprada''',
  'when vivo.cobro = ''derecho_trabajo'' then ''derecho''
                when vivo.operacion_id is not null then ''comprada''');
select pg_temp.parche('public.kardex_vehiculo(uuid,integer)',
  'when s.lunes <= v_hoy then ''sin_comprar''',
  'when s.lunes <= v_hoy then case when app.es_derecho(v_org, v_veh.id, s.lunes) then ''derecho_debe'' else ''sin_comprar'' end');

-- ---------------------------------------------------------------- Canastón
select pg_temp.parche('public.elegibilidad_canaston(integer,date,uuid)',
  'when f.faltante > 0 then ''no_elegible''',
  'when f.faltante > 0 and app.semanas_derecho(v_org, v.id, v_g) > 0 then ''no_corresponde'' when f.faltante > 0 then ''no_elegible''');
select pg_temp.parche('public.elegibilidad_canaston(integer,date,uuid)',
  'then ''La gestión tiene semanas pagadas con otra modalidad'' end)',
  'then ''La gestión tiene semanas pagadas con otra modalidad''
        when f.veredicto = ''no_corresponde'' and app.semanas_derecho(v_org, f.id, v_g) > 0 then ''Derecho al trabajo: esas semanas no cuentan para el Canastón'' end)');
select pg_temp.parche('public.entregar_canaston(uuid,integer,text)',
  'elsif not v_f.exento and v_f.faltante > 0 then',
  'elsif not v_f.exento and v_f.faltante > 0 and app.semanas_derecho(v_org, p_vehiculo, p_gestion) > 0 then
    raise exception ''no le corresponde el Canastón %: las semanas con derecho al trabajo no cuentan'', p_gestion using errcode = ''P0001'';
  elsif not v_f.exento and v_f.faltante > 0 then');
select pg_temp.parche('app.cobro_vehiculo_plazos(uuid,uuid,jsonb)',
  'and f.estado = ''falta'' and not f.exento', 'and f.estado = ''falta'' and not f.exento and app.semanas_derecho(p_org, p_vehiculo, c.gestion) = 0');

-- ---------------------------------------------------------------- el cobro
select pg_temp.parche('app.cobro_items(uuid,text,date[],integer)', 'where p_uso in (''hoja'', ''frecuencia_semanal'')',
  'where p_uso in (''hoja'', ''frecuencia_semanal'', ''derecho_trabajo'')');
select pg_temp.parche('app.cobro_items(uuid,text,date[],integer)', 'where p_uso not in (''hoja'', ''frecuencia_semanal'')',
  'where p_uso not in (''hoja'', ''frecuencia_semanal'', ''derecho_trabajo'')');

do $$
declare
  v_f constant regprocedure := 'app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text)';
begin
  perform pg_temp.parche(v_f, 'v_semanal boolean := p_uso in (''hoja'', ''frecuencia_semanal'');',
    'v_semanal boolean := p_uso in (''hoja'', ''frecuencia_semanal'', ''derecho_trabajo'');');
  perform pg_temp.parche(v_f, 'p_uso not in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'')',
    'p_uso not in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''derecho_trabajo'')');
  perform pg_temp.parche(v_f, 'when c.tipo = ''frecuencia_anual'' then ''frecuencia_anual'' when c.semana is null',
    'when c.tipo in (''frecuencia_anual'', ''derecho_trabajo'') then c.tipo when c.semana is null');
  -- las semanas de derecho al trabajo se cobran como las de frecuencia: en orden y cada gestión a su precio
  perform pg_temp.parche(v_f, 'v_frec := p_uso = ''frecuencia_semanal'' and',
    'v_frec := p_uso = ''derecho_trabajo'' or p_uso = ''frecuencia_semanal'' and');
  perform pg_temp.parche(v_f, 'l in (select a.lunes from app.frecuencias_atrasadas(v_org, p_vehiculo, v_hoy) a)',
    'l in (select a.lunes from app.debidas(p_uso, v_org, p_vehiculo, v_hoy) a)');
  perform pg_temp.parche(v_f, 'from app.frecuencias_atrasadas(v_org, p_vehiculo, v_hoy, greatest(v_hoy, v_lunes[cardinality(v_lunes)])) a',
    'from app.debidas(p_uso, v_org, p_vehiculo, v_hoy, greatest(v_hoy, v_lunes[cardinality(v_lunes)])) a');
  perform pg_temp.parche(v_f, 'la frecuencia se paga en orden, desde la semana más antigua'', v_placa, v_i, v_g',
    '% se paga en orden, desde la semana más antigua'', v_placa, v_i, v_g, case when p_uso = ''derecho_trabajo'' then ''el derecho al trabajo'' else ''la frecuencia'' end');
  perform pg_temp.parche(v_f, 'when ''frecuencia_camioneta'' then ''la frecuencia de camionetas'' else',
    'when ''frecuencia_camioneta'' then ''la frecuencia de camionetas'' when ''derecho_trabajo'' then ''el derecho al trabajo'' else');
  perform pg_temp.parche(v_f, 'concepto de % (fijar_uso_concepto)'', replace(v_et, ''hojas de ruta'', ''hoja de ruta'')',
    'concepto de % (fijar_uso_concepto)'', replace(replace(v_et, ''hojas de ruta'', ''hoja de ruta''), ''el derecho'', ''derecho'')');
  perform pg_temp.parche(v_f, 'el concepto de % % está inactivo'', replace(v_et, ''hojas de ruta'', ''hoja de ruta'')',
    'el concepto de % % está inactivo'', replace(replace(v_et, ''hojas de ruta'', ''hoja de ruta''), ''el derecho'', ''derecho'')');
  perform pg_temp.parche(v_f, 'v_pal := case when v_mod = ''hoja'' then', 'v_pal := case when v_mod = ''hoja'' and p_uso <> ''derecho_trabajo'' then');
  perform pg_temp.parche(v_f, 'or (p_uso = ''frecuencia_semanal'' and v_corresponde not in',
    'or (p_uso = ''derecho_trabajo'' and v_corresponde <> ''hoja'') or (p_uso = ''frecuencia_semanal'' and v_corresponde not in');
  -- las reglas de hojas (nivelar antes, 52, retorno) no son del derecho al trabajo: su orden lo mira app.derecho_orden
  perform pg_temp.parche(v_f, 'for v_g in select distinct g from unnest(v_gs) g loop',
    'for v_g in select distinct g from unnest(v_gs) g where p_uso <> ''derecho_trabajo'' loop');
  perform pg_temp.parche(v_f, 'perform 1 from app.persona p where p.org_id = v_org and p.id = v_titular for share;',
    'perform 1 from app.persona p where p.org_id = v_org and p.id = v_titular for share;
  if app.derecho_orden(v_org, p_vehiculo, p_uso, v_lunes[cardinality(v_lunes)], p_gestion, v_hoy) is not null then
    raise exception ''%'', app.derecho_orden(v_org, p_vehiculo, p_uso, v_lunes[cardinality(v_lunes)], p_gestion, v_hoy) using errcode = ''P0001'';
  end if;');
end $$;

create function public.cobrar_derecho(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_total_esperado numeric, p_precio numeric default null,
  p_caja text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  -- Vehículo bloqueado (feat/socios-bloqueados): el disparador bloqueado_no_compra de app.kardex_cobro ya rechaza la semana en curso y las
  -- futuras, también aquí. Si el bloqueo debe frenar además lo atrasado, va aquí: app.bloqueo_de(app.org_actual(), p_vehiculo).
  return app.cobrar('derecho_trabajo', p_clave, p_vehiculo, p_lunes, null, null, p_total_esperado, p_precio => p_precio, p_caja => p_caja);
end $$;
revoke all on function public.cobrar_derecho(uuid, uuid, date[], numeric, numeric, text) from public, anon;
grant execute on function public.cobrar_derecho(uuid, uuid, date[], numeric, numeric, text) to authenticated;

select pg_temp.parche('public.registrar_contingencia(date,uuid,text,text,jsonb)', 'when ''cobrar_frecuencia_anual'' then',
  'when ''cobrar_derecho'' then public.cobrar_derecho(v_clave, (p_args ->> ''p_vehiculo'')::uuid, array(select x::date from jsonb_array_elements_text(p_args -> ''p_lunes'') x),
      (p_args ->> ''p_total_esperado'')::numeric, (p_args ->> ''p_precio'')::numeric, p_args ->> ''p_caja'')
    when ''cobrar_frecuencia_anual'' then');

select pg_temp.parche('app.cobro_resultado(uuid,uuid)', 'when c.tipo = ''frecuencia_anual'' then c.tipo',
  'when c.tipo in (''frecuencia_anual'', ''derecho_trabajo'') then c.tipo');
select pg_temp.parche('app.cobro_resultado(uuid,uuid)', 'case when c.tipo like ''frecuencia%'' then',
  'case when c.tipo like ''frecuencia%'' or c.tipo = ''derecho_trabajo'' then');
select pg_temp.parche('public.imprimir_recibos(uuid[])', '''frecuencia_camioneta'', ''banco_interes''',
  '''frecuencia_camioneta'', ''derecho_trabajo'', ''banco_interes''');

-- La pantalla de cobro: el vehículo marcado muestra su derecho al trabajo, salvo que deba hojas anteriores (van primero).
do $$
declare
  v_f constant regprocedure := 'public.cobro_vehiculo(uuid)';
begin
  perform pg_temp.parche(v_f, 'v_res jsonb;', 'v_res jsonb;
  v_dt date;      -- la primera semana de derecho al trabajo por cobrar
  v_primero text; -- lo que va antes');
  perform pg_temp.parche(v_f, 'v_semanal := coalesce(v_cobra <> ''frecuencia_anual'', false);',
    'if v_cobra = ''hoja'' then
    select min(d.lunes) into v_dt from app.derecho_atrasadas(v_org, v_veh.id, v_hoy + 7) d where d.lunes <= v_hoy;
    -- al día en derecho pero le faltan hojas de la gestión (anteriores a la marca): la pantalla las ofrece para nivelarlas
    -- shortcut: entonces la semana siguiente de derecho se paga junto con la actual o el lunes; un selector si la ventanilla lo pide
    if v_dt is null and app.es_derecho(v_org, v_veh.id, date_trunc(''week'', v_hoy)::date)
       and not exists (select 1 from app.faltante_hojas_a(v_org, v_veh.id, app.gestion_en_curso(v_org, v_hoy)) f where f.estado = ''falta'') then
      v_dt := date_trunc(''week'', v_hoy)::date;
    end if;
    if v_dt is not null then
      v_primero := app.derecho_hoja_pendiente(v_org, v_veh.id, v_dt, v_hoy);
      if v_primero is null then v_cobra := ''derecho_trabajo''; end if;
    end if;
  end if;
  v_semanal := coalesce(v_cobra <> ''frecuencia_anual'', false);');
  perform pg_temp.parche(v_f, 'sv as materialized (select * from app.semanas_vendibles(v_org, v_cobra, v_hoy)),',
    'sv as materialized (select * from app.semanas_vendibles(v_org, v_cobra, v_hoy) x
        where case v_cobra when ''derecho_trabajo'' then app.es_derecho(v_org, v_veh.id, x.lunes)
                           when ''hoja'' then not app.es_derecho(v_org, v_veh.id, x.lunes) else true end),');
  perform pg_temp.parche(v_f, 'app.frecuencias_atrasadas(v_org, v_veh.id, v_hoy, (select max(sv.lunes) from sv) + 7) where v_cobra <> ''hoja''',
    'app.debidas(v_cobra, v_org, v_veh.id, v_hoy, (select max(x.lunes) from app.semanas_vendibles(v_org, v_cobra, v_hoy) x) + 7) where v_cobra <> ''hoja''');
  perform pg_temp.parche(v_f, 'if v_cobra <> ''hoja'' and coalesce(v_sin_datos, v_revisar) is null then',
    'if v_cobra = ''derecho_trabajo'' or v_cobra <> ''hoja'' and coalesce(v_sin_datos, v_revisar) is null then');
  perform pg_temp.parche(v_f, 'app.cobro_vehiculo_deudas(v_org, v_veh.id, v_res)',
    'app.cobro_vehiculo_deudas(v_org, v_veh.id, v_res || case
      when v_dt is not null or exists (select 1 from app.derecho_trabajo d where d.org_id = v_org and d.vehiculo_id = v_veh.id and (d.hasta is null or d.hasta > v_hoy))
      then jsonb_build_object(''derecho'', jsonb_build_object(
        ''desde'', (select max(d.desde) from app.derecho_trabajo d where d.org_id = v_org and d.vehiculo_id = v_veh.id and (d.hasta is null or d.hasta > d.desde)),
        ''primero'', v_primero))
      else ''{}''::jsonb end)');
end $$;

-- ---------------------------------------------------------------- configuración
-- Solo donde están la cuenta 4110103 (activa, de ingreso) y el fondo FON-BC, y no existe el concepto. El fondo va en el concepto (como las
-- frecuencias): lo cobrado va entero a FON-BC aunque cambie el precio.
create function app.configurar_derecho_trabajo() returns integer language plpgsql set search_path = '' as $$
declare
  v_o record;
  v_plan record;
  v_fondo app.centro_costo;
  v_desde date;
  v_k uuid;
  v_r uuid;
  v_n integer := 0;
begin
  perform app.fijar_contexto_auditoria('Derecho al trabajo, regla del CTO con la contadora, 28-dic-2026');
  for v_o in select o.id, app.hoy(o.id) as hoy from app.org o order by o.id loop
    select p.id, p.vigente_desde into v_plan from app.plan_cuentas p
    where p.org_id = v_o.id and p.vigente_desde <= v_o.hoy order by p.vigente_desde desc limit 1;
    continue when not found;
    continue when not exists (select 1 from app.cuenta c where c.org_id = v_o.id and c.plan_id = v_plan.id and c.codigo = '4110103'
                              and c.activa and c.imputable and c.clase = 'ingreso' and c.moneda = 'BOB' and not c.requiere_auxiliar);
    select * into v_fondo from app.centro_costo c where c.org_id = v_o.id and c.codigo = 'FON-BC' and c.vigente_hasta is null;
    continue when not found;
    continue when exists (select 1 from app.concepto k where k.org_id = v_o.id and (k.codigo = '20000' or k.uso = 'derecho_trabajo'));
    v_desde := greatest(date '2026-01-01', v_plan.vigente_desde, v_fondo.vigente_desde);
    insert into app.serie (org_id, codigo, nombre) values (v_o.id, 'DT', 'Derecho al trabajo') on conflict (org_id, codigo) do nothing;
    insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, centro_costo_id, exige_persona, activo, importe_libre, roles_habilitados, uso, precio_estable)
    values (v_o.id, '20000', 'Derecho al trabajo', 'ingreso_libre', 'DT', v_fondo.id, false, true, false, '{ADM,CON,AUX}', 'derecho_trabajo', true)
    returning id into v_k;
    insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) values (v_o.id, v_k, v_desde, 60);
    insert into app.regla_contable (org_id, concepto_id, sentido, moneda, vigente_desde) values (v_o.id, v_k, 'entrada', null, v_desde) returning id into v_r;
    insert into app.regla_linea (org_id, regla_id, n, lado, cuenta_codigo, caja_ref, importe, con_persona, con_fondo)
    values (v_o.id, v_r, 1, 'debe', null, 'origen', 'total', false, false), (v_o.id, v_r, 2, 'haber', '4110103', null, 'total', false, true);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;
revoke all on function app.configurar_derecho_trabajo() from public, anon, authenticated;
select app.configurar_derecho_trabajo();
