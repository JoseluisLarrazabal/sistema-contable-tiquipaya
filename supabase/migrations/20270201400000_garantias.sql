-- OPE-06: garantías de alquiler (CEO, 23-dic-2026). La garantía es una deuda por devolver: entra y sale por Cuentas, que ya impide devolver más de lo
-- recibido o dos veces. Lo que falta es retener una parte al devolver, en un solo asiento: Debe garantía 1.000, Haber caja 800, Haber ingreso 200.

create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de garantías («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- la retención lleva su propio fondo
-- El egreso no lo tiene (devolver una deuda no es un gasto); lo retenido sí, porque es un ingreso.
alter table app.operacion_retencion add column centro_costo_id uuid,
  add foreign key (org_id, centro_costo_id) references app.centro_costo (org_id, id);
create index operacion_retencion_fondo on app.operacion_retencion (org_id, centro_costo_id) where centro_costo_id is not null;

select pg_temp.parchar('app.registrar_operacion(jsonb,boolean)', 'array[''cuenta'', ''base'', ''importe'', ''respaldo'']', 'array[''cuenta'', ''base'', ''importe'', ''respaldo'', ''fondo'']');
select pg_temp.parchar('app.registrar_operacion(jsonb,boolean)', '''importe'', v_imp, ''respaldo'', btrim(v_l ->> ''respaldo''))', '''importe'', v_imp, ''respaldo'', btrim(v_l ->> ''respaldo''), ''fondo'', v_l ->> ''fondo'')');
select pg_temp.parchar('app.registrar_operacion(jsonb,boolean)', '  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo)
  select v_org, v_id, x.n, x.cuenta, x.base, x.importe, x.respaldo
  from jsonb_to_recordset(to_jsonb(v_rets)) as x (n int, cuenta text, base numeric, importe numeric, respaldo text)
', '  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo, centro_costo_id)
  select v_org, v_id, x.n, x.cuenta, x.base, x.importe, x.respaldo, f.id
  from jsonb_to_recordset(to_jsonb(v_rets)) as x (n int, cuenta text, base numeric, importe numeric, respaldo text, fondo text)
  left join app.centro_costo f on f.org_id = v_org and f.codigo = x.fondo
');
select pg_temp.parchar('app.anular_operacion(uuid,date,text,boolean)', '  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo)
  select org_id, v_id, n, cuenta_codigo, base, importe, respaldo
', '  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo, centro_costo_id)
  select org_id, v_id, n, cuenta_codigo, base, importe, respaldo, centro_costo_id
');

-- ---------------------------------------------------------------- pagar una deuda reteniendo una parte
-- importe = lo que sale de la caja; la deuda baja importe + retención.
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '''a_nombre_de'', ''glosa'']', '''a_nombre_de'', ''glosa'', ''retencion'']');
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '  v_msg text;
begin
', '  v_msg text;
  v_r jsonb;
  v_ret numeric := 0;
begin
');
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '  v_huella := md5(''cobrar_pagar_obligacion:''', '  if p_datos ? ''retencion'' then
    if jsonb_typeof(p_datos -> ''retencion'') <> ''object'' then
      raise exception ''la retención no es un objeto'' using errcode = ''P0001'';
    end if;
    perform app.obl_claves(p_datos -> ''retencion'', array[''importe'', ''cuenta'', ''fondo'', ''motivo''], ''la retención'');
    v_ret := app.num_json(p_datos -> ''retencion'' -> ''importe'', ''importe retenido'', 2);
    if v_ret is null or v_ret <= 0 then
      raise exception ''el importe retenido debe ser mayor que cero'' using errcode = ''P0001'';
    end if;
    v_r := jsonb_build_object(''cuenta'', app.obl_texto(p_datos -> ''retencion'' -> ''cuenta'', ''la cuenta de la retención'', 20, true),
      ''fondo'', app.obl_texto(p_datos -> ''retencion'' -> ''fondo'', ''el fondo de la retención'', 50, false),
      ''importe'', v_ret, ''respaldo'', app.obl_texto(p_datos -> ''retencion'' -> ''motivo'', ''el motivo de la retención'', 200, true));
  end if;

  v_huella := md5(''cobrar_pagar_obligacion:''');
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '  if v_aplic <= 0 then', '  if v_r is not null then
    if v_d.tipo <> ''pagar'' or v_d.moneda <> ''BOB'' then
      raise exception ''solo se retiene al pagar o devolver una deuda en bolivianos'' using errcode = ''P0001'';
    end if;
    if v_r ->> ''respaldo'' !~ ''[[:alnum:]]'' then
      raise exception ''Escribe el motivo de la retención.'' using errcode = ''P0001'';
    end if;
    perform app.obl_contrapartida(v_org, v_r ->> ''cuenta'', v_r ->> ''fondo'', v_hoy);
    if not exists (select 1 from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, v_hoy) and c.codigo = v_r ->> ''cuenta'' and c.clase = ''ingreso'') then
      raise exception ''lo retenido va a una cuenta de ingreso: la % no lo es'', v_r ->> ''cuenta'' using errcode = ''P0001'';
    end if;
    v_aplic := v_aplic + v_ret;
  end if;
  if v_aplic <= 0 then');
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '''cantidad'', 1, ''importe'', v_importe)));', '''cantidad'', 1, ''importe'', v_importe + v_ret)));
  if v_r is not null then
    v_op := v_op || jsonb_build_object(''retenciones'', jsonb_build_array(v_r));
  end if;');

select pg_temp.parchar('app.obligacion_movimiento_validar()', '      if v_o.total <> new.importe then',
  '      if v_o.total + coalesce((select sum(r.importe) from app.operacion_retencion r where r.org_id = new.org_id and r.operacion_id = new.operacion_id), 0) <> new.importe then');

-- ---------------------------------------------------------------- asiento y glosa
-- La regla de las deudas es fija (caja, deuda, diferencia de cambio): la caja va por lo que salió y lo retenido entra solo, con la cuenta que se eligió.
select pg_temp.parchar('app.generar_asiento(app.operacion)', 'if v_nret > 0 and not exists', 'if v_nret > 0 and v_om.id is null and not exists');
select pg_temp.parchar('app.generar_asiento(app.operacion)', 'case v_rl.importe when ''total'' then v_ol.importe when', 'case v_rl.importe when ''total'' then (case when v_om.id is null then v_ol.importe else v_neto end) when');
select pg_temp.parchar('app.generar_asiento(app.operacion)', '    if v_om.id is not null then
      select coalesce(sum(', '    if v_om.id is not null then
      for v_ret in select * from app.operacion_retencion r where r.org_id = v_org and r.operacion_id = p_o.id order by r.n loop
        select c.id into v_cid from app.cuenta c where c.org_id = v_org and c.plan_id = v_plan and c.codigo = v_ret.cuenta_codigo;
        v_n := v_n + 1;
        v_res[v_n] := jsonb_build_object(''n'', v_n, ''cuenta_id'', v_cid, ''debe'', 0, ''haber'', v_ret.importe, ''centro_costo_id'', v_ret.centro_costo_id, ''glosa'', v_ret.respaldo);
      end loop;
      select coalesce(sum(');
select pg_temp.parchar('app.glosa_operacion(app.operacion)', '|| d.codigo || '' ('' || d.descripcion || '')'' end into v_deuda', '|| d.codigo || '' ('' || d.descripcion || '')''
                || coalesce((select '', con retención de Bs '' || replace(r.importe::text, ''.'', '','') || '' por '' || app.en_frase(btrim(r.respaldo, '' .'')) from app.operacion_retencion r
                             where r.org_id = v_org and r.operacion_id = p_o.id order by r.n limit 1), '''') end into v_deuda');

-- ---------------------------------------------------------------- comprobante y lista
select pg_temp.parchar('public.imprimir_recibos(uuid[])', '''fondo_codigo'', f.codigo, ''fondo_nombre'', f.nombre)', '''fondo_codigo'', f.codigo, ''fondo_nombre'', f.nombre,
           ''retenido'', (select sum(q.importe) from app.operacion_retencion q where q.org_id = o.org_id and q.operacion_id = o.id),
           ''retenido_por'', (select string_agg(q.respaldo, ''; '' order by q.n) from app.operacion_retencion q where q.org_id = o.org_id and q.operacion_id = o.id))');
select pg_temp.parchar('public.lista_obligaciones(jsonb)', '''vehiculo_id'', ''estado'']', '''vehiculo_id'', ''estado'', ''cuenta'']');
select pg_temp.parchar('public.lista_obligaciones(jsonb)', 'and (v_veh is null or d.vehiculo_id = v_veh)', 'and (v_veh is null or d.vehiculo_id = v_veh)
      and (p_filtros ->> ''cuenta'' is null or d.cuenta_codigo = p_filtros ->> ''cuenta'')');

drop function pg_temp.parchar(regprocedure, text, text, int);
