-- QA del 28-dic, parte B (docs/plan-correcciones-qa-28-dic.md): «Caja o banco» en Otros ingresos y Vender, la reposición de material en
-- Otros ingresos, cada quien ve sus cajas, el banco de ahorros y los conceptos de egreso que faltaban.
-- No se toca ningún asiento ni se borra nada. Las firmas de las funciones que ya usa la web no cambian.

-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create or replace function pg_temp.parche_ventanilla(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  v_n int := (length(v_def) - length(replace(v_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche de % esperaba 1 coincidencia y halló %: %', p_f, v_n, p_viejo;
  end if;
  execute replace(v_def, p_viejo, p_nuevo);
end $$;

-- ---------------------------------------------------------------- cobrar en banco (Otros ingresos y Vender)
-- Solo estas dos pantallas lo piden: cajas_cobro la usan Cobrar y otras, que siguen siendo de efectivo.
create function public.bancos_cobro() returns table (codigo text, nombre text, tipo text, moneda text, habitual boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return query
  select k.codigo, k.nombre, k.tipo, k.moneda, false from app.caja k
  where k.org_id = v_org and k.tipo = 'banco' and k.uso = 'general' -- el de ahorros nunca: es dinero de los socios
    and (not exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= app.hoy(v_org))
         or app.cuenta_sirve_de_caja(v_org, k.cuenta_codigo, k.moneda))
  order by k.moneda, k.codigo;
end $$;
revoke all on function public.bancos_cobro() from public, anon;
grant execute on function public.bancos_cobro() to authenticated;

-- Dónde entra un ingreso: la caja de quien cobra (app.caja_de, como siempre) o un banco de uso general, con su boleta.
create function app.caja_ingreso(p_org uuid, p_moneda text, p_caja text, p_respaldo text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_k app.caja;
begin
  select * into v_k from app.caja k where k.org_id = p_org and k.codigo = p_caja and k.tipo = 'banco';
  if not found then
    return app.caja_de(p_org, 'ingresos', p_moneda, p_caja);
  end if;
  if v_k.uso <> 'general' then
    raise exception 'La cuenta % es del ahorro de los socios: este cobro va a una caja o a una cuenta general.', v_k.nombre using errcode = 'P0001';
  end if;
  if v_k.moneda <> p_moneda then
    raise exception 'La cuenta % no es en %. Recarga la página y vuelve a intentar.', v_k.nombre,
      case p_moneda when 'BOB' then 'bolivianos' else 'dólares' end using errcode = 'P0001';
  end if;
  if app.contingencia() is not null then
    raise exception 'Un recibo del talonario es dinero en efectivo: elige una caja.' using errcode = 'P0001';
  end if;
  if coalesce(p_respaldo, '') !~ '[0-9]' then -- como en egresos
    raise exception 'Escribe el número de boleta o de operación del banco.' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.plan_cuentas p where p.org_id = p_org and p.vigente_desde <= app.hoy(p_org))
     and not app.cuenta_sirve_de_caja(p_org, v_k.cuenta_codigo, v_k.moneda) then
    raise exception 'La cuenta % está inactiva: su cuenta contable no está activa en el plan. Avisa a Contabilidad.', v_k.nombre using errcode = 'P0001';
  end if;
  return v_k.id;
end $$;
revoke all on function app.caja_ingreso(uuid, text, text, text) from public, anon, authenticated;

-- La boleta ya usada en un banco, leída como la lee la conciliación: el último movimiento vivo de esa cuenta con el mismo número.
create function app.boleta_usada(p_org uuid, p_caja uuid, p_boleta text) returns uuid language sql stable set search_path = '' as $$
  select o.id from app.caja k
  join app.operacion o on o.org_id = k.org_id and k.id in (o.caja_id, o.caja_destino_id)
  left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
  left join app.deposito_boleta b on b.org_id = o.org_id and b.operacion_id = o.id
  where k.org_id = p_org and k.id = p_caja and k.tipo = 'banco' and o.revierte_a is null
    and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)
    and app.banco_numero(coalesce(b.boleta, case when o.caja_destino_id is not null or o.idempotency_key ~ '^(banco|pago|ingreso|venta):' then d.respaldo end)) = app.banco_numero(p_boleta)
  order by o.created_at desc, o.numero desc limit 1
$$;
revoke all on function app.boleta_usada(uuid, uuid, text) from public, anon, authenticated;

-- La venta: lo mismo que app.inventario_abrir (que sigue igual para las compras), aceptando además un banco.
create function app.venta_abrir(p_org uuid, p_fecha date, p_caja text, p_respaldo text) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_caja text;
begin
  if not exists (select 1 from app.caja k where k.org_id = p_org and k.codigo = p_caja and k.tipo = 'banco') then
    if p_respaldo is not null then
      raise exception 'El número de boleta solo va con un banco. Recarga la página y vuelve a intentar.' using errcode = 'P0001';
    end if;
    return app.inventario_abrir(p_org, p_fecha, p_caja);
  end if;
  perform app.bloquear_plan_compartido(p_org);
  perform app.exigir_periodo_abierto(p_org, p_fecha);
  perform app.plan_vigente(p_org, p_fecha);
  select k.codigo into v_caja from app.caja k where k.id = (select app.caja_ingreso(p_org, 'BOB', p_caja, p_respaldo)) for update;
  return v_caja;
end $$;
revoke all on function app.venta_abrir(uuid, date, text, text) from public, anon, authenticated;

do $$
declare
  v_f regprocedure;
begin
  v_f := 'public.registrar_ingreso(text, jsonb, boolean)';
  perform pg_temp.parche_ventanilla(v_f, 'app.caja_de(v_org, ''ingresos'', v_mon, p_datos ->> ''caja'')',
    'app.caja_ingreso(v_org, v_mon, p_datos ->> ''caja'', v_resp)');
  -- La reposición de material ya no se cobra en Vender: la auxiliar la cobra aquí. Los demás de importe libre, no.
  perform pg_temp.parche_ventanilla(v_f, 'if v_rol = ''AUX'' and v_conc.importe_libre then',
    'if v_rol = ''AUX'' and v_conc.importe_libre and v_conc.codigo <> ''10016'' then');
  perform pg_temp.parche_ventanilla(v_f, 'raise exception ''% se cobra en «Vender material», con su detalle'', v_conc.nombre using errcode = ''P0001'';',
    'raise exception ''% lo cobra Contabilidad: es de importe libre'', v_conc.nombre using errcode = ''P0001'';');
  perform pg_temp.parche_ventanilla(v_f, '  v_conc.centro_costo_id := app.fondo_de(v_org, v_conc.id, v_hoy);',
    '  if v_conc.codigo = ''10016'' and v_glosa is null then
    raise exception ''Escribe qué se repuso.'' using errcode = ''P0001'';
  end if;
  v_conc.centro_costo_id := app.fondo_de(v_org, v_conc.id, v_hoy);');
  -- Un depósito puede pagar dos cosas: la boleta repetida se avisa con el comprobante anterior y se confirma como el otro duplicado.
  perform pg_temp.parche_ventanilla(v_f, '  if not p_aceptar_duplicado then
', '  if not p_aceptar_duplicado then
    select o.serie, o.numero, o.total into v_prev from app.operacion o where o.id = app.boleta_usada(v_org, v_caja, v_resp);
    if found then
      return jsonb_build_object(''duplicado'', true, ''previo'', jsonb_build_object(
        ''serie'', v_prev.serie, ''numero'', v_prev.numero, ''total'', v_prev.total, ''creado_por_email'', null, ''boleta'', true));
    end if;
');
  -- En banco el asiento es obligatorio: sin él el depósito no llega a los libros ni se puede conciliar.
  perform pg_temp.parche_ventanilla(v_f, '  perform app.contabilizar_operacion(v_id);',
    '  if app.contabilizar_operacion(v_id) is null and exists (select 1 from app.caja k where k.org_id = v_org and k.id = v_caja and k.tipo = ''banco'') then
    raise exception ''No se pudo contabilizar: %'', coalesce((select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_id), ''el concepto no tiene cuenta'')
      using errcode = ''P0001'';
  end if;');

  v_f := 'public.vender(text, jsonb)';
  perform pg_temp.parche_ventanilla(v_f, '''vehiculo_id'', ''caja'', ''reposiciones''', '''vehiculo_id'', ''caja'', ''reposiciones'', ''respaldo'', ''boleta_repetida''');
  perform pg_temp.parche_ventanilla(v_f, '  v_repo jsonb;', '  v_repo jsonb;
  v_resp text;
  v_previo text;');
  perform pg_temp.parche_ventanilla(v_f, '  v_op := app.registrar_operacion(jsonb_build_object(''idempotency_key'', ''venta:''',
    '  if v_resp is not null and p_datos -> ''boleta_repetida'' is distinct from ''true''::jsonb then
    select app.comprobante(o.serie, o.numero, o.fecha) into v_previo from app.operacion o
    where o.id = app.boleta_usada(v_org, (select k.id from app.caja k where k.org_id = v_org and k.codigo = v_caja), v_resp);
    if v_previo is not null then
      raise exception ''Esa boleta ya está en el comprobante %. Si el mismo depósito paga las dos cosas, confírmalo.'', v_previo using errcode = ''P0001'', hint = ''boleta_repetida'';
    end if;
  end if;
  v_op := app.registrar_operacion(jsonb_build_object(''idempotency_key'', ''venta:''');
  perform pg_temp.parche_ventanilla(v_f, 'v_caja := app.inventario_abrir(v_org, v_hoy, p_datos ->> ''caja'');',
    'v_resp := app.obl_texto(p_datos -> ''respaldo'', ''respaldo'', 200, false);
  v_caja := app.venta_abrir(v_org, v_hoy, p_datos ->> ''caja'', v_resp);');
  -- Solo en banco (venta_abrir no deja boleta con caja): la boleta queda donde la lee la conciliación, antes del asiento que la nombra.
  perform pg_temp.parche_ventanilla(v_f, '  -- Sin asiento no hay venta.',
    '  if v_resp is not null then
    insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
    values (v_org, v_op, (select nullif(left(btrim(regexp_replace(regexp_replace(normalize(p.nombre, nfc),
              ''[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]'', '''', ''g''), ''\s+'', '' '', ''g'')), 200), '''')
            from app.persona p where p.org_id = v_org and p.id = v_pers), ''Cobrado en banco'', v_resp);
  end if;
  -- Sin asiento no hay venta.');
end $$;

-- Un banco recibe, además de lo de siempre, los cobros de esas dos pantallas.
select pg_temp.parche_ventanilla('app.operacion_tesoreria()', 'and not (new.sentido = ''salida'' and coalesce(new.idempotency_key, '''') like ''pago:%'') then',
  'and not (new.sentido = ''salida'' and coalesce(new.idempotency_key, '''') like ''pago:%'')
       and not (new.sentido = ''entrada'' and coalesce(new.idempotency_key, '''') ~ ''^(ingreso|venta):'') then');

-- La conciliación reconoce su número de boleta.
do $$
declare
  v_f regprocedure;
begin
  for v_f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where p.proname in ('banco_estado', 'relacionar_banco_auto') and n.nspname in ('app', 'public') loop
    perform pg_temp.parche_ventanilla(v_f, '''^(banco|pago):''', '''^(banco|pago|ingreso|venta):''');
  end loop;
end $$;

-- Una venta en banco guarda detalle: sigue siendo una venta, no un «otro ingreso».
select pg_temp.parche_ventanilla('public.ingresos_de_hoy()', 'and o.revierte_a is null', 'and o.revierte_a is null and not app.es_venta(o.org_id, o.id)');
do $$
declare
  v_f regprocedure;
begin
  select p.oid::regprocedure into strict v_f from pg_proc p where p.proname = 'informe_movimientos' and p.pronamespace = 'public'::regnamespace;
  perform pg_temp.parche_ventanilla(v_f, 'd.operacion_id is not null as con_detalle',
    'd.operacion_id is not null and not app.es_venta(o.org_id, coalesce(o.revierte_a, o.id)) as con_detalle');
end $$;

-- En el informe de bases una venta dice lo que se vendió (la glosa del asiento), no el «Cobrado en banco» de su detalle.
select pg_temp.parche_ventanilla('public.informe_bases(date, date, boolean, int)', 'coalesce(od.glosa, asi.glosa)',
  'coalesce(case when not app.es_venta(v_org, coalesce(o.revierte_a, o.id)) then od.glosa end, asi.glosa)');
select pg_temp.parche_ventanilla('public.asiento_ficha(uuid)', 'case o.sentido when ''entrada'' then ''Cobro en caja'' else ''Pago desde caja'' end',
  'case when k.tipo = ''banco'' then case o.sentido when ''entrada'' then ''Cobro en banco'' else ''Pago desde el banco'' end
      else case o.sentido when ''entrada'' then ''Cobro en caja'' else ''Pago desde caja'' end end');

-- ---------------------------------------------------------------- cada quien ve sus cajas
-- «La única de su tipo y moneda» vale sin asignar solo si no es de nadie: la única caja en dólares de otra persona no es de quien cobra.
create function app.caja_unica_libre(p_org uuid, p_tipo text, p_moneda text) returns uuid language sql stable security definer set search_path = '' as $$
  select (array_agg(k.id))[1] from app.caja k where k.org_id = p_org and k.tipo = p_tipo and k.moneda = p_moneda
  having count(*) = 1 and not exists (select 1 from app.caja_usuario a join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id and r.activo
                                      where a.org_id = p_org and a.tipo = p_tipo and a.moneda = p_moneda)
$$;
revoke all on function app.caja_unica_libre(uuid, text, text) from public, anon, authenticated;

create or replace function app.cajas_de_persona(p_org uuid, p_usuario uuid, p_tipo text, p_moneda text) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select a.caja_id from app.caja_usuario a where a.org_id = p_org and a.user_id = p_usuario and a.tipo = p_tipo and a.moneda = p_moneda
  union
  select c from app.caja_unica_libre(p_org, p_tipo, p_moneda) c where c is not null
$$;

create or replace function app.caja_propia(p_org uuid, p_tipo text, p_moneda text) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select a.caja_id from app.caja_usuario a where a.org_id = p_org and a.user_id = app.quien_cobra() and a.tipo = p_tipo and a.moneda = p_moneda and a.habitual),
    app.caja_unica_libre(p_org, p_tipo, p_moneda))
$$;

-- El aviso «sin caja asignada»: a quien no tiene ninguna y tampoco le sirve la única (porque hay varias o es de otra persona).
select pg_temp.parche_ventanilla('app.sin_caja(uuid)', '(select count(*) from app.caja k where k.org_id = p_org and k.tipo = t.tipo and k.moneda = t.moneda) > 1',
  'exists (select 1 from app.caja k where k.org_id = p_org and k.tipo = t.tipo and k.moneda = t.moneda)
    and app.caja_unica_libre(p_org, t.tipo, t.moneda) is null');
-- Al crear una cuenta con caja, «la única que había» se reparte solo si de verdad era de todos; y solo entonces se anuncia como tal.
do $$
declare
  v_f regprocedure := 'public.agregar_cuenta_con_uso(uuid, text, text, text, text, boolean, text, text, jsonb)';
begin
  perform pg_temp.parche_ventanilla(v_f, 'select (array_agg(k.codigo))[1] into v_otra from app.caja k where k.org_id = v_org and k.tipo = v_sub and k.moneda = p_moneda having count(*) = 1;',
    'select k.codigo into v_otra from app.caja k where k.id = app.caja_unica_libre(v_org, v_sub, p_moneda);');
  perform pg_temp.parche_ventanilla(v_f, 'select count(*) = 1 into v_unica from app.caja k where k.org_id = v_org and k.tipo = v_sub and k.moneda = p_moneda;',
    'v_unica := app.caja_unica_libre(v_org, v_sub, p_moneda) is not null;');
end $$;

-- Para contar y mostrar, AUX y SEC tienen solo lo que se les asignó (y la auxiliar, la del delegado): nunca «la única».
select pg_temp.parche_ventanilla('app.exigir_contar(uuid, uuid)', 'k.id in (select app.cajas_de_persona(p_org, auth.uid(), k.tipo, k.moneda))',
  'exists (select 1 from app.caja_usuario m where m.org_id = p_org and m.user_id = auth.uid() and m.caja_id = k.id)');

-- Las que el rol puede contar (la regla que ya tenía el arqueo).
create function app.cajas_contables(p_org uuid) returns setof app.caja language sql stable set search_path = '' as $$
  select k.* from app.caja k
  where k.org_id = p_org and k.tipo <> 'banco'
    and (app.rol_actual() not in ('AUX', 'SEC')
         or exists (select 1 from app.caja_usuario m where m.org_id = p_org and m.user_id = auth.uid() and m.caja_id = k.id)
            and (app.rol_actual() = 'AUX' or k.tipo = 'ahorro')
         or app.rol_actual() = 'AUX' and exists (select 1 from app.caja_usuario a
              join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id and r.activo and r.rol = 'VEN'
              where a.org_id = p_org and a.caja_id = k.id))
$$;
revoke all on function app.cajas_contables(uuid) from public, anon, authenticated;

-- Las que se muestran en Cajas y arqueo. AUX y SEC: las suyas. CON: las suyas y los bancos. ADM, FIS y VEN: las que alguien usa o
-- tienen movimientos, y los bancos. El cierre del día y los traspasos no pasan por aquí: necesitan todas.
create function app.cajas_a_la_vista(p_org uuid) returns setof uuid language sql stable set search_path = '' as $$
  select k.id from app.caja k
  where k.org_id = p_org and case
    when app.rol_actual() in ('AUX', 'SEC') then k.id in (select c.id from app.cajas_contables(p_org) c)
    when app.rol_actual() = 'CON' then k.tipo = 'banco' or k.id in (select app.cajas_de_persona(p_org, auth.uid(), k.tipo, k.moneda))
    else k.tipo = 'banco'
      or exists (select 1 from app.caja_usuario a join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id and r.activo
                 where a.org_id = p_org and a.caja_id = k.id)
      or exists (select 1 from app.caja_movimiento m where m.org_id = p_org and m.caja_id = k.id)
  end
$$;
revoke all on function app.cajas_a_la_vista(uuid) from public, anon, authenticated;

create function public.cajas_visibles() returns setof uuid language plpgsql stable security definer set search_path = '' as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC');
  return query select app.cajas_a_la_vista(app.org_actual());
end $$;
revoke all on function public.cajas_visibles() from public, anon;
grant execute on function public.cajas_visibles() to authenticated;

create or replace function public.cajas_arqueo() returns table (id uuid, codigo text, nombre text, tipo text, moneda text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC');
  return query
  select k.id, k.codigo, k.nombre, k.tipo, k.moneda from app.cajas_contables(v_org) k
  where k.id in (select app.cajas_a_la_vista(v_org))
  order by k.moneda, k.tipo desc, k.codigo;
end $$;

-- El aviso de cajas sin contar sigue mirando todas las que el rol puede contar: la contadora cierra el día con todas.
select pg_temp.parche_ventanilla('public.cajas_sin_arqueo()', 'from public.cajas_arqueo() k', 'from app.cajas_contables(v_org) k');

-- ---------------------------------------------------------------- completar un banco creado sin sus datos
select pg_temp.parche_ventanilla('public.guardar_cuenta_bancaria(text, text, text, text, text, text, text)',
  '(v_c.banco <> p_banco or v_c.numero_cuenta <> p_numero)',
  '(v_c.banco not in (p_banco, ''Por completar'') or v_c.numero_cuenta not in (p_numero, ''Por completar''))');

-- ---------------------------------------------------------------- datos de las organizaciones que ya existen
-- Idempotente: solo crea lo que falta y donde las cuentas ya están activas.
create function app.configurar_ventanilla_qa() returns jsonb language plpgsql set search_path = '' as $$
declare
  v_o record;
  v_plan record;
  v_x record;
  v_fondo app.centro_costo;
  v_desde date;
  v_k uuid;
  v_r uuid;
  v_n integer;
  v_cajas integer := 0;
  v_bancos integer := 0;
  v_conceptos integer := 0;
begin
  perform app.fijar_contexto_auditoria('Correcciones del QA del 28-dic: caja en dólares, banco de ahorros y conceptos de egreso');
  for v_o in select o.id, app.hoy(o.id) as hoy from app.org o order by o.id loop
    -- La caja en dólares sin nadie: a quien lleva Contabilidad.
    insert into app.caja_usuario (org_id, user_id, caja_id, tipo, moneda)
    select k.org_id, r.user_id, k.id, k.tipo, k.moneda
    from app.caja k join app.usuario_rol r on r.org_id = k.org_id and r.activo and r.rol = 'CON'
    where k.org_id = v_o.id and k.tipo = 'ingresos' and k.moneda = 'USD'
      and not exists (select 1 from app.caja_usuario a where a.org_id = k.org_id and a.caja_id = k.id);
    get diagnostics v_n = row_count;
    v_cajas := v_cajas + v_n;

    select p.id, p.vigente_desde into v_plan from app.plan_cuentas p
    where p.org_id = v_o.id and p.vigente_desde <= v_o.hoy order by p.vigente_desde desc limit 1;
    continue when not found;

    -- El banco de ahorros, con los datos por completar en Configuración, «Cajas y bancos» (no van al repositorio). Sin destino de cierre:
    -- eso lo decide Contabilidad.
    if app.cuenta_sirve_de_caja(v_o.id, '1110302', 'BOB') and not app.cuenta_ocupada(v_o.id, '1110302')
       and not exists (select 1 from app.caja k where k.org_id = v_o.id and (k.cuenta_codigo = '1110302' or k.codigo = 'BCO-Ahorros')) then
      insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta, uso)
      values (v_o.id, 'BCO-Ahorros', 'Banco cuenta Otros Ingresos M/N', 'banco', 'BOB', '1110302', 'Por completar', 'Por completar', 'ahorro');
      v_bancos := v_bancos + 1;
    end if;

    -- Conceptos de egreso: fondo nulo = lo elige quien registra, como los administrativos.
    -- Los pagos a personas piden la persona registrada, como sueldos y dietas.
    for v_x in select * from (values
      ('6110103', 'Aguinaldos', null, true),
      ('6110104', 'Aportes patronales y obligaciones laborales', null, false),
      ('6110105', 'Indemnizaciones del personal', null, true),
      ('6110106', 'Otros haberes del personal', null, true),
      ('6110111', 'Viáticos de directorio', null, true),
      ('6110304', 'Otros servicios básicos', null, false),
      ('6110503', 'Otros trámites administrativos', null, false),
      ('6110602', 'Seguros propios del sindicato', null, false),
      ('6110801', 'Panters, letreros y logos para uso propio', null, false),
      ('6110802', 'Neumáticos y materiales de uso propio', null, false),
      ('6110903', 'Mantenimiento de sistemas y equipos', null, false),
      ('6111005', 'Otros impuestos y gastos fiscales', null, false),
      ('6120101', 'Insumos y abarrotes del Canastón entregados', 'FON-PCA', false),
      ('6120102', 'Logística y entrega del Canastón', 'FON-PCA', false),
      ('6120104', 'Cuota mortuoria y apoyo por fallecimiento', 'FON-FAS', false),
      ('6120105', 'Beneficios FAS no reembolsables', 'FON-FAS', false),
      ('6120106', 'Seguro integrado de transporte y apoyo a socios', 'FON-FAS', false),
      ('6120203', 'Agasajos y eventos institucionales', 'FON-PFE', false),
      ('6120204', 'Otros beneficios sociales a socios', null, false),
      ('6130104', 'Gastos de compra de terreno (no se suman al terreno)', null, false),
      ('6310103', 'Otros gastos financieros', null, false),
      ('5120101', 'Costos directos de otros servicios', null, false)) v (cuenta, nombre, fondo, persona)
    loop
      continue when not exists (select 1 from app.cuenta c where c.org_id = v_o.id and c.plan_id = v_plan.id and c.codigo = v_x.cuenta
                                and c.clase = 'gasto' and c.imputable and c.activa and c.moneda = 'BOB' and not c.requiere_auxiliar);
      continue when app.cuenta_reservada(v_o.id, v_x.cuenta) is not null;
      continue when exists (select 1 from app.concepto k where k.org_id = v_o.id and lower(k.codigo) = lower('EG-' || v_x.cuenta));
      continue when exists (select 1 from app.concepto k
        join app.regla_contable q on q.org_id = k.org_id and q.concepto_id = k.id and q.reemplazada_en is null
        join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id
        where k.org_id = v_o.id and k.naturaleza = 'egreso' and l.cuenta_codigo = v_x.cuenta);

      select * into v_fondo from app.centro_costo c where c.org_id = v_o.id and c.codigo = v_x.fondo and c.vigente_hasta is null;
      v_desde := greatest(v_plan.vigente_desde, v_fondo.vigente_desde); -- greatest ignora el nulo
      insert into app.serie (org_id, codigo, nombre) values (v_o.id, 'EG', 'Egresos') on conflict (org_id, codigo) do nothing;
      insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, centro_costo_id, exige_persona, activo, importe_libre, roles_habilitados, precio_estable)
      values (v_o.id, 'EG-' || v_x.cuenta, v_x.nombre, 'egreso', 'EG', v_fondo.id, v_x.persona, true, true, '{ADM,CON}', false)
      returning id into v_k;
      insert into app.regla_contable (org_id, concepto_id, sentido, moneda, vigente_desde) values (v_o.id, v_k, 'salida', null, v_desde) returning id into v_r;
      insert into app.regla_linea (org_id, regla_id, n, lado, cuenta_codigo, caja_ref, importe, con_persona, con_fondo)
      values (v_o.id, v_r, 1, 'debe', v_x.cuenta, null, 'total', false, true), (v_o.id, v_r, 2, 'haber', null, 'origen', 'total', false, false);
      v_conceptos := v_conceptos + 1;
    end loop;
  end loop;
  return jsonb_build_object('cajas', v_cajas, 'bancos', v_bancos, 'conceptos', v_conceptos);
end $$;
revoke all on function app.configurar_ventanilla_qa() from public, anon, authenticated;
select app.configurar_ventanilla_qa();
