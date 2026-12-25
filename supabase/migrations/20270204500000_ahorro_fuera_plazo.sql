-- AHO-05 y AHO-04: la recepción de ahorros termina el 30 de noviembre y reabre en la semana 1 de la gestión siguiente. Entre las dos fechas
-- solo registra Contabilidad, con un motivo (CEO, 21-dic-2026; SIS-152, SIS-164). Rige desde la gestión 2027. Además, los avisos de plazo.

-- El último día en que se recibe ahorro en la gestión de esa fecha. Entre el fin de una gestión y la semana 1 de la otra, sigue siendo la que terminó.
create function app.ahorro_cierre(p_org uuid, p_fecha date) returns date language sql stable set search_path = '' as $$
  select make_date(x.g, 11, 30)
  from (select coalesce((select so.gestion from app.semana_operativa(p_org, p_fecha) so),
                        extract(year from p_fecha)::int - case when extract(month from p_fecha) < 7 then 1 else 0 end) as g) x
  where x.g >= 2027
$$;
revoke all on function app.ahorro_cierre(uuid, date) from public, anon, authenticated;

-- El Canastón cuyo plazo vence en los próximos 30 días. El mismo límite de public.elegibilidad_canaston: el configurado o el último sábado de la semana 52.
create function app.canaston_por_vencer(p_org uuid, p_hoy date) returns table (gestion int, limite date) language sql stable set search_path = '' as $$
  select x.g, x.l
  from (select g, coalesce((select pg.fecha_limite_regularizacion from app.gestion ge join app.parametro_gestion pg on pg.org_id = ge.org_id and pg.gestion_id = ge.id
                            where ge.org_id = p_org and ge.anio = g), app.lunes_de(p_org, g, 52) + 5) as l
        from generate_series(extract(year from p_hoy)::int - 1, extract(year from p_hoy)::int) g) x
  where x.l between p_hoy and p_hoy + 30 order by x.l limit 1
$$;
revoke all on function app.canaston_por_vencer(uuid, date) from public, anon, authenticated;

-- p_fecha: la del recibo del talonario; sin ella, hoy.
create function public.avisos_plazo(p_fecha date default null) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_cierre date;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  v_hoy := coalesce(p_fecha, app.hoy(v_org));
  if v_hoy not between date '2000-01-01' and date '2200-12-31' then
    raise exception 'Fecha fuera de rango.' using errcode = 'P0001';
  end if;
  v_cierre := app.ahorro_cierre(v_org, v_hoy);
  return jsonb_build_object(
    'ahorro', case when v_cierre is not null then jsonb_build_object('limite', v_cierre, 'cerrado', v_hoy > v_cierre, 'dias', v_cierre - v_hoy,
                                                                    'reabre', app.inicio_gestion(v_org, extract(year from v_cierre)::int + 1)) end,
    'canaston', (select jsonb_build_object('gestion', c.gestion, 'limite', c.limite, 'dias', c.limite - v_hoy) from app.canaston_por_vencer(v_org, v_hoy) c));
end $$;
revoke all on function public.avisos_plazo(date) from public, anon;
grant execute on function public.avisos_plazo(date) to authenticated;

-- Lo que la ventanilla agrega a un vehículo: si ya no se recibe ahorro con la hoja, y cuánto le falta para el Canastón que está por vencer.
create function app.cobro_vehiculo_plazos(p_org uuid, p_vehiculo uuid, p_res jsonb) returns jsonb language sql stable set search_path = '' as $$
  select p_res || case when h.hoy > app.ahorro_cierre(p_org, h.hoy) then '{"ahorro_cerrado": true}'::jsonb else '{}'::jsonb end
    || coalesce((select jsonb_build_object('canaston', jsonb_build_object('gestion', c.gestion, 'limite', c.limite, 'dias', c.limite - h.hoy,
                          'pagadas', f.base + f.nivelado, 'faltan', f.faltante, 'minimo', f.minimo))
                 from app.canaston_por_vencer(p_org, h.hoy) c cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, c.gestion, 0, h.hoy, c.limite) f
                 -- camioneta y volqueta no tienen Canastón; con el talonario la fecha es la del papel y el aviso no viene al caso
                 where p_res ->> 'cobra' in ('hoja', 'frecuencia_semanal') and app.contingencia() is null and f.estado = 'falta' and not f.exento
                   -- igual que elegibilidad_canaston: ni dado de baja antes de la gestión, ni con pagos de otra modalidad (lo revisa Contabilidad)
                   and not app.otra_modalidad(p_org, p_vehiculo, c.gestion, p_res ->> 'cobra')
                   and not exists (select 1 from app.vehiculo v where v.org_id = p_org and v.id = p_vehiculo and v.baja_fecha < app.inicio_gestion(p_org, c.gestion))), '{}'::jsonb)
  from (select app.hoy(p_org) as hoy) h
$$;
revoke all on function app.cobro_vehiculo_plazos(uuid, uuid, jsonb) from public, anon, authenticated;

create function pg_temp.parchar(p_fn regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del ahorro fuera de plazo', p_fn;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parchar('public.cobro_vehiculo(uuid)', 'return app.cobro_vehiculo_deudas(v_org, v_veh.id, v_res);',
  'return app.cobro_vehiculo_plazos(v_org, v_veh.id, app.cobro_vehiculo_deudas(v_org, v_veh.id, v_res));');

-- Con la hoja nadie registra ahorro fuera de plazo: va aparte, en Ahorros, donde se escribe el motivo. Después del reintento, que devuelve lo ya cobrado.
select pg_temp.parchar('app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer)', '  v_hoy := app.hoy(v_org);
  select app.cobra_modalidad(v.modalidad) into v_mod', '  v_hoy := app.hoy(v_org);
  if p_ahorro is not null and v_hoy > app.ahorro_cierre(v_org, v_hoy) then
    raise exception ''La recepción de ahorros cerró el %: cobra la hoja sin ahorro. Si corresponde, Contabilidad lo registra en Ahorros con un motivo.'',
      to_char(app.ahorro_cierre(v_org, v_hoy), ''DD/MM/YYYY'') using errcode = ''P0001'';
  end if;
  select app.cobra_modalidad(v.modalidad) into v_mod');

select pg_temp.parchar('public.registrar_ahorro(text,jsonb)', 'array[''persona_id'', ''vehiculo_id'', ''importe'', ''moneda''];',
  'array[''persona_id'', ''vehiculo_id'', ''importe'', ''moneda'', ''motivo''];
  v_motivo text;');
select pg_temp.parchar('public.registrar_ahorro(text,jsonb)', '  perform app.exigir_periodo_abierto(v_org, v_hoy);
', '  perform app.exigir_periodo_abierto(v_org, v_hoy);
  if v_hoy > app.ahorro_cierre(v_org, v_hoy) then
    if v_rol not in (''CON'', ''ADM'') then
      raise exception ''La recepción de ahorros cerró el %. Hasta que reabra solo la registra Contabilidad, con un motivo.'',
        to_char(app.ahorro_cierre(v_org, v_hoy), ''DD/MM/YYYY'') using errcode = ''P0001'';
    end if;
    v_motivo := app.obl_texto(p_datos -> ''motivo'', ''el motivo de recibirlo fuera de plazo'', 200, true);
    if length(v_motivo) < 3 then
      raise exception ''Escribe el motivo de recibirlo fuera de plazo.'' using errcode = ''P0001'';
    end if;
  end if;
');
select pg_temp.parchar('public.registrar_ahorro(text,jsonb)', '  select * into v_r from app.operacion o where o.org_id = v_org and o.id = v_id;
', '  -- El motivo lo escribe una persona: queda en el movimiento y la bitácora, no en la glosa de un asiento que no se borra.
  if v_motivo is not null then
    insert into app.operacion_detalle (org_id, operacion_id, glosa) values (v_org, v_id, ''Fuera de plazo: '' || v_motivo);
  end if;
  select * into v_r from app.operacion o where o.org_id = v_org and o.id = v_id;
');
-- El asiento puede quedar pendiente y contabilizarse después, cuando el motivo ya está guardado: la glosa de un ahorro que entra nunca lo lee.
select pg_temp.parchar('app.glosa_operacion(app.operacion)', 'from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = p_o.id;',
  'from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = p_o.id and not (p_o.serie = ''AH'' and p_o.sentido = ''entrada'' and d.glosa like ''Fuera de plazo: %'');');
drop function pg_temp.parchar(regprocedure, text, text);

-- El kardex de ahorros del socio dice cuál se recibió fuera de plazo y por qué. El motivo no lo ven la auxiliar ni la secretaria.
drop function public.ahorro_movimientos(uuid);
create function public.ahorro_movimientos(p_persona uuid)
returns table (operacion_id uuid, fecha date, serie text, numero bigint, moneda text, importe numeric, anulado boolean, fuera_plazo text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_ve boolean;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  v_ve := app.rol_actual() not in ('AUX', 'SEC');
  return query
  select o.id, o.fecha, o.serie, o.numero, k.moneda, m.delta::numeric(18, 2),
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id),
         (select case when v_ve then substr(d.glosa, 17) else '' end from app.operacion_detalle d
          where d.org_id = o.org_id and d.operacion_id = o.id and o.sentido = 'entrada' and d.glosa like 'Fuera de plazo: %')
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.tipo = 'ahorro'
  join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
  where o.org_id = v_org and o.persona_id = p_persona and o.revierte_a is null
  order by o.created_at desc, o.numero desc
  limit 200; -- shortcut: los 200 últimos (unos 4 años de ahorro semanal); paginar si alguien necesita más
end $$;
revoke all on function public.ahorro_movimientos(uuid) from public, anon;
grant execute on function public.ahorro_movimientos(uuid) to authenticated;
