-- CTB-12: la glosa de un asiento automático dice qué se cobró o pagó, de qué semana y gestión, qué placa y según qué comprobante (CEO, 23-dic).
-- Solo cambia el texto de los asientos nuevos: ni cuentas ni importes, y ningún asiento existente. Diseño: docs/plan-28-dic.md.

create function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de la glosa («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- El número como lo aprobó la contadora (NUM-03): serie, año de la fecha del documento y seis cifras.
create function app.comprobante(p_serie text, p_numero bigint, p_fecha date) returns text
language sql immutable set search_path = '' as $$
  select p_serie || '-' || extract(year from p_fecha) || '-' || lpad(p_numero::text, greatest(6, length(p_numero::text)), '0')
$$;

-- «semana 2», «semanas 1 a 5 y 8»: dos seguidas se nombran, tres o más van como rango.
create function app.semanas_texto(p_semanas int[]) returns text
language sql immutable set search_path = '' as $$
  with s as (select distinct x from unnest(p_semanas) x),
  g as (select x, x - row_number() over (order by x) as isla from s),
  r as (select min(x) as a, max(x) as b, count(*) as n from g group by isla),
  p as (select a, case when n = 1 then a::text when n = 2 then a || ' y ' || b else a || ' a ' || b end as t, n from r),
  l as (select array_agg(t order by a) as ts, sum(n) as n from p)
  select case when n = 1 then 'semana ' else 'semanas ' end
         || case when cardinality(ts) = 1 then ts[1] else array_to_string(ts[1 : cardinality(ts) - 1], ', ') || ' y ' || ts[cardinality(ts)] end
  from l where n > 0
$$;

-- Un nombre de catálogo dentro de una frase: «Cuota sindical» pasa a «cuota sindical»; «Pro-Canastón» y «FAS» quedan igual.
create function app.en_frase(p_texto text) returns text
language sql immutable set search_path = '' as $$
  select case when p_texto ~ '^[[:upper:]][[:lower:]]+([ ,.:]|$)' then lower(left(p_texto, 1)) || substr(p_texto, 2) else p_texto end
$$;

-- El nombre del socio no va: la glosa no se puede corregir y la persona ya está en la línea del asiento.
create function app.glosa_operacion(p_o app.operacion) returns text
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := p_o.org_id;
  v_que text;
  v_det text;
  v_resp text;
  v_cuando text;
  v_placa text;
  v_deuda text;
begin
  select string_agg(case when k.uso = 'hoja' then 'venta de ' when k.naturaleza = 'material' and l.n = 1 then (case p_o.sentido when 'entrada' then 'venta de ' else 'compra de ' end) else '' end
                    || app.en_frase(k.nombre)
                    || case when k.naturaleza = 'material' then ' (' || trim_scale(l.cantidad) || ')' else '' end, ', ' order by l.n)
    into v_que
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = v_org and l.operacion_id = p_o.id;

  select btrim(regexp_replace(d.glosa, '\s+', ' ', 'g'), ' .'), btrim(d.respaldo, ' .') into v_det, v_resp
  from app.operacion_detalle d where d.org_id = v_org and d.operacion_id = p_o.id;
  -- La compra de artículos guarda su factura en el número externo; en contingencia ese número es el del talonario.
  v_resp := coalesce(v_resp, case when not p_o.contingencia then p_o.numero_externo end);

  -- Un traspaso dice de dónde a dónde; una deuda, su código: el concepto genérico no agrega nada.
  if p_o.caja_destino_id is not null then
    select 'traspaso de ' || a.nombre || ' a ' || b.nombre into v_que
    from app.caja a, app.caja b where a.org_id = v_org and a.id = p_o.caja_id and b.org_id = v_org and b.id = p_o.caja_destino_id;
  end if;
  select case when k.uso not in ('deuda_entrada', 'deuda_salida') or k.uso is null then v_que || ' ' || d.codigo
              when m.clase = 'origen' then d.descripcion || ' (' || d.codigo || ')'
              else case d.tipo when 'cobrar' then 'cobro de ' else 'pago de ' end || d.codigo || ' (' || d.descripcion || ')' end into v_deuda
  from app.obligacion_movimiento m
  join app.obligacion d on d.org_id = m.org_id and d.id = m.obligacion_id
  join app.operacion_linea l on l.org_id = m.org_id and l.operacion_id = m.operacion_id and l.n = 1
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where m.org_id = v_org and m.operacion_id = p_o.id;
  v_que := coalesce(regexp_replace(v_deuda, '\s+', ' ', 'g'), v_que);
  -- Devolución de ahorros: lo que se guardó ya lo dice. El motivo (puede ser de salud) queda en el recibo y en la carta, no en un asiento que no se borra.
  if p_o.sentido = 'salida' and exists (select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
                                        where l.org_id = v_org and l.operacion_id = p_o.id and k.uso = 'ahorro') then
    v_que := coalesce(split_part(v_det, ' por ', 1), v_que);
    v_resp := case when v_resp not like 'Carta: %' then v_resp end; -- la carta la escribe una persona y puede decir la enfermedad
  elsif starts_with(lower(v_det), lower(v_que)) then
    v_que := v_det;
  elsif v_det <> '' and strpos(lower(v_que), lower(v_det)) = 0 then
    v_que := v_que || ': ' || v_det;
  end if;

  -- Semanas de la línea, o las que guardó el kardex cuando un recibo cobra varias; una nivelación por cantidad no tiene semanas.
  with s as (
    select l.gestion, l.semana, l.cantidad from app.operacion_linea l
    where l.org_id = v_org and l.operacion_id = p_o.id and l.gestion is not null
      and not exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.operacion_id = p_o.id)
    union all
    select c.gestion, c.semana, c.cantidad from app.kardex_cobro c where c.org_id = v_org and c.operacion_id = p_o.id),
  g as (select s.gestion, array_agg(s.semana) filter (where s.semana is not null) as semanas,
               (select sum(c.cantidad) from app.kardex_cobro c where c.org_id = v_org and c.operacion_id = p_o.id and c.gestion = s.gestion and c.semana is null and c.tipo <> 'frecuencia_anual') as faltantes
        from s group by s.gestion)
  select string_agg(coalesce(app.semanas_texto(g.semanas) || ', ', case when g.faltantes = 1 then '1 semana, ' else g.faltantes || ' semanas, ' end, '')
                    || 'gestión ' || g.gestion, '; ' order by g.gestion) into v_cuando
  from g;

  select p.placa into v_placa from app.vehiculo_placa p
  where p.org_id = v_org and p.vehiculo_id = p_o.vehiculo_id and p.vigente_desde <= p_o.fecha and (p.vigente_hasta is null or p.vigente_hasta >= p_o.fecha);

  return 'Por concepto de ' || app.en_frase(v_que) || coalesce(', ' || v_cuando, '') || coalesce(', placa ' || v_placa, '')
    || ', según ' || case when p_o.sentido = 'entrada' then 'recibo ' else 'comprobante ' end || app.comprobante(p_o.serie, p_o.numero, p_o.fecha)
    || coalesce(', respaldo ' || nullif(v_resp, ''), '') || case when p_o.contingencia then coalesce(', talonario ' || p_o.numero_externo, '') else '' end || '.';
end $$;

revoke all on function app.comprobante(text, bigint, date), app.semanas_texto(int[]), app.en_frase(text), app.glosa_operacion(app.operacion) from public, anon, authenticated;

-- ---------------------------------------------------------------- el motor la usa
select pg_temp.parchar('app.generar_asiento(app.operacion)', '  select format(''%s-%s %s'', p_o.serie, p_o.numero, left(string_agg(k.nombre, '', '' order by l.n), 150)) into v_glosa
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = v_org and l.operacion_id = p_o.id;
', '  v_glosa := app.glosa_operacion(p_o);
');
select pg_temp.parchar('app.generar_asiento(app.operacion)', '    select format(''Anulación de %s-%s%s: %s'', o.serie, o.numero,
                  case when extract(year from o.fecha) <> extract(year from p_o.fecha) then '' ('' || extract(year from o.fecha) || '')'' end,
                  p_o.motivo) into v_glosa', '    select format(''Anulación de %s: %s'', app.comprobante(o.serie, o.numero, o.fecha), p_o.motivo) into v_glosa');
select pg_temp.parchar('app.asiento_deuda_hojas(app.operacion,app.obligacion_movimiento)', '  select format(''%s-%s %s'', p_o.serie, p_o.numero, left(string_agg(k.nombre, '', '' order by l.n), 150)) || '' · cobro de '' || v_d.codigo into v_glosa
  from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where l.org_id = v_org and l.operacion_id = p_o.id;
', '  v_glosa := app.glosa_operacion(p_o);
');
select pg_temp.parchar('public.autorizar_ajuste(uuid)', 'format(''AJ-%s %s'', v_num, v_glosa)', 'format(''Por concepto de %s: %s, según comprobante %s.'', app.en_frase(v_glosa), btrim(v_j.motivo, '' .''), app.comprobante(''AJ'', v_num, v_fecha))');

-- ---------------------------------------------------------------- el detalle, antes que el asiento
-- Lo que escribe quien registra se guardaba después de contabilizar y la glosa no podía incluirlo.
select pg_temp.parchar('public.registrar_egreso(text,jsonb,boolean)', '  v_id := app.registrar_operacion(v_op);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, v_ben, v_glosa, v_resp);
', '  v_id := app.registrar_operacion(v_op, false);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, v_ben, v_glosa, v_resp);
  perform app.contabilizar_operacion(v_id);
');
select pg_temp.parchar('public.registrar_ingreso(text,jsonb,boolean)', '  v_id := app.registrar_operacion(v_op);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_id, v_pag, coalesce(v_glosa, v_nom), v_resp);
', '  v_id := app.registrar_operacion(v_op, false);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_id, v_pag, coalesce(v_glosa, v_nom), v_resp);
  perform app.contabilizar_operacion(v_id);
');
select pg_temp.parchar('public.registrar_traspaso(text,jsonb,boolean)', '''cantidad'', 1, ''importe'', v_importe)))));
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, null, v_glosa, v_ref);
', '''cantidad'', 1, ''importe'', v_importe)))), false);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_id, null, v_glosa, v_ref);
  perform app.contabilizar_operacion(v_id);
');
select pg_temp.parchar('public.registrar_devolucion_ahorro(text,jsonb)', '''cantidad'', 1, ''importe'', v_importe)))));
', '''cantidad'', 1, ''importe'', v_importe)))), false);
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_id, v_nombre,
          case v_tipo when ''ordinaria'' then ''Devolución de ahorros, campaña '' || v_camp.gestion else ''Devolución anticipada de ahorros por '' || v_motivo end,
          case v_tipo when ''ordinaria'' then v_camp.comunicado else ''Carta: '' || v_carta end);
  perform app.contabilizar_operacion(v_id);
');
select pg_temp.parchar('public.registrar_devolucion_ahorro(text,jsonb)', '  end if;
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_id, v_nombre,
          case v_tipo when ''ordinaria'' then ''Devolución de ahorros, campaña '' || v_camp.gestion else ''Devolución anticipada de ahorros por '' || v_motivo end,
          case v_tipo when ''ordinaria'' then v_camp.comunicado else ''Carta: '' || v_carta end);
', '  end if;
');
select pg_temp.parchar('public.crear_obligacion_efectivo(text,jsonb)', '  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_opid, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_pers), v_desc, v_resp);
', '');
select pg_temp.parchar('public.crear_obligacion_efectivo(text,jsonb)', '  v_asi := app.contabilizar_operacion(v_opid);
', '  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo) values (v_org, v_opid, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_pers), v_desc, v_resp);
  v_asi := app.contabilizar_operacion(v_opid);
');
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_opid, coalesce(v_nom, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_d.persona_id)), coalesce(v_glosa, (case v_d.tipo when ''cobrar'' then ''Cobro de '' else ''Pago de '' end) || v_d.codigo), null);
', '');
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '  v_asi := app.contabilizar_operacion(v_opid);
', '  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_opid, coalesce(v_nom, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_d.persona_id)), coalesce(v_glosa, (case v_d.tipo when ''cobrar'' then ''Cobro de '' else ''Pago de '' end) || v_d.codigo), null);
  v_asi := app.contabilizar_operacion(v_opid);
');

drop function pg_temp.parchar(regprocedure, text, text, int);
