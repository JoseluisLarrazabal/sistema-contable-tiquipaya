-- Cuentas por cobrar y por pagar, decisiones del 28-dic (contadora, CEO y CTO):
-- 1. No se condonan deudas. Lo ya registrado se sigue leyendo.
-- 2. Planes de hasta 100 cuotas.
-- 3. La deuda en dólares lleva la tasa que se escribe al registrarla y el libro la usa (ya no la del día). Se cobra o se paga a esa tasa o a la que se
--    escriba, también en Bs; solo lo que difiera va a diferencia de cambio. Esas deudas no entran en el ajuste por tipo de cambio.
-- 4. Sin tasa del día, vale la última registrada antes.
-- Y de la revisión de lo anterior: una tasa heredada se dice y no se corrige si ya se usó; no se condona por otra vía (tasa absurda, rendir lo que
-- no salió de caja, un resto que no cabe en un recibo).

-- Las deudas anteriores quedan en false: su asiento se hizo a la tasa del día y su tasa pactada era solo informativa. Las nuevas nacen en true.
alter table app.obligacion add column tasa_en_libros boolean not null default false;
alter table app.obligacion alter column tasa_en_libros set default true;
comment on column app.obligacion.tasa_en_libros is 'true: registrada desde el 28-dic; si tiene tasa_pactada, el libro usa esa tasa y no la del día';

create function pg_temp.parche_cuentas(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception 'la función % cambió: revisar la migración (%)', p_funcion, left(p_antes, 60);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $f$;

-- Se rinde lo que salió de caja o viene de la apertura; si la deuda se reclasificó, se mira la primera de la cadena. Rendir una multa o unas
-- semanas reconocidas sería condonarlas con otro nombre.
create function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as $f$
  with recursive cadena as (
    select m.operacion_id, m.asiento_id from app.obligacion_movimiento m where m.org_id = p_org and m.obligacion_id = p_id and m.clase = 'origen'
    union all
    select o.operacion_id, o.asiento_id from cadena c
    join app.obligacion_movimiento a on a.org_id = p_org and a.asiento_id = c.asiento_id and a.clase = 'aplicacion' and a.clave like 'reclas-ant:%'
    join app.obligacion_movimiento o on o.org_id = p_org and o.obligacion_id = a.obligacion_id and o.clase = 'origen'
  )
  select exists (select 1 from cadena c where c.operacion_id is not null
    or exists (select 1 from app.asiento s where s.org_id = p_org and s.id = c.asiento_id and s.tipo = 'apertura'))
$f$;
revoke execute on function app.obl_se_rinde(uuid, uuid) from public, anon, authenticated;

-- Sin la del día vale la última anterior. El candado de esa otra fecha impide corregirla mientras se usa; con él tomado se vuelve a leer.
create or replace function app.tc_del_dia(p_org uuid, p_fecha date) returns numeric language plpgsql security definer set search_path = '' as $f$
declare
  v_de date;
  v_valor numeric;
begin
  perform pg_advisory_xact_lock_shared(hashtextextended('tipo_cambio:' || p_org::text || ':' || p_fecha::text, 0));
  select max(t.fecha) into v_de from app.tipo_cambio t where t.org_id = p_org and t.fecha <= p_fecha;
  if v_de <> p_fecha then
    perform pg_advisory_xact_lock_shared(hashtextextended('tipo_cambio:' || p_org::text || ':' || v_de::text, 0));
  end if;
  select t.valor into v_valor from app.tipo_cambio t where t.org_id = p_org and t.fecha <= p_fecha order by t.fecha desc limit 1;
  if v_valor is null then
    raise exception 'Falta el tipo de cambio del %. Regístralo en Configuración, Tipo de cambio, y vuelve a intentar.', to_char(p_fecha, 'DD/MM/YYYY')
      using errcode = 'P0001', hint = 'sin_tasa';
  end if;
  return v_valor;
end $f$;

-- Una tasa está usada si algo vivo la usó desde su fecha hasta el día anterior a la siguiente registrada (los días que la heredan).
create or replace function app.tc_usada(p_org uuid, p_fecha date) returns boolean language sql stable security definer set search_path = '' as $f$
  select exists (
    select 1 from generate_series(p_fecha::timestamp,
        coalesce((select min(t.fecha) - 1 from app.tipo_cambio t where t.org_id = p_org and t.fecha > p_fecha), greatest(app.hoy(p_org), p_fecha))::timestamp,
        interval '1 day') g (dia)
    cross join lateral app.tasas_vivas(p_org, g.dia::date))
$f$;

do $$
begin
  -- ---------------------------------------------------------------- 1. sin condonación
  -- Después de mirar la clave: un reintento de una condonación ya registrada sigue respondiendo lo que se guardó.
  perform pg_temp.parche_cuentas('public.rendir_condonar_obligacion(text, jsonb)', '  v_key := ''rend:'' || p_clave;',
    '  v_key := ''rend:'' || p_clave;
  if v_clase = ''condonacion'' then
    raise exception ''Las deudas no se condonan.'' using errcode = ''P0001'';
  end if;');
  perform pg_temp.parche_cuentas('public.rendir_condonar_obligacion(text, jsonb)', 'una deuda por pagar solo admite condonación', 'una deuda por pagar se paga');

  -- ---------------------------------------------------------------- 2. hasta 100 cuotas
  perform pg_temp.parche_cuentas('app.obl_cuotas(jsonb, jsonb, numeric)', 'not between 1 and 10 then', 'not between 1 and 100 then');
  perform pg_temp.parche_cuentas('app.obl_cuotas(jsonb, jsonb, numeric)', 'una lista de 1 a 10''', 'una lista de 1 a 100''');

  -- ---------------------------------------------------------------- 3. la tasa de la deuda
  -- Con dinero: la caja sigue a la tasa del día (su valor en libros) y la deuda a la suya; la diferencia la ponen las líneas de diferencia de
  -- cambio de la regla, como en los cobros.
  perform pg_temp.parche_cuentas('public.crear_obligacion_efectivo(text, jsonb)', '    v_tc := app.obl_tasa(v_org, v_hoy, v_tc); -- el candado de la tasa va después del de la caja',
    '    if v_tasa is null or v_tasa <= 0 or v_tasa > 1000 then
      raise exception ''Escribe la tasa de la deuda: Bs por dólar.'' using errcode = ''P0001'';
    end if;
    v_tc := app.obl_tasa(v_org, v_hoy, v_tc); -- el candado de la tasa va después del de la caja');
  -- Sin dinero: el asiento entero va a la tasa de la deuda; la del día no interviene.
  perform pg_temp.parche_cuentas('public.crear_obligacion_sin_efectivo(text, jsonb)', '    v_tc := app.obl_tasa(v_org, v_fecha, v_tc);',
    '    if v_tasa is null or v_tasa <= 0 or v_tasa > 1000 then
      raise exception ''Escribe la tasa de la deuda: Bs por dólar.'' using errcode = ''P0001'';
    end if;
    if v_tc <> v_tasa then
      raise exception ''La deuda en dólares se registra a su tasa (%), no a %.'', trim_scale(v_tasa), trim_scale(v_tc) using errcode = ''P0001'';
    end if;
    v_tc := v_tasa;');
  perform pg_temp.parche_cuentas('app.armar_linea_obligacion(uuid, app.operacion, app.obligacion_movimiento, app.obligacion, app.regla_linea)',
    'v_bs := round(p_m.importe * p_o.tc, 2);', 'v_bs := round(p_m.importe * coalesce(case when p_d.tasa_en_libros then p_d.tasa_pactada end, p_o.tc), 2);');

  -- Cobrar y también pagar en Bs una deuda en dólares, a la tasa de la deuda o a la que se escriba.
  perform pg_temp.parche_cuentas('public.cobrar_pagar_obligacion(text, jsonb)', 'v_caja.moneda = ''BOB'' and v_d.tipo = ''cobrar'' then', 'v_caja.moneda = ''BOB'' then');
  perform pg_temp.parche_cuentas('public.cobrar_pagar_obligacion(text, jsonb)', 'cobrar una deuda en dólares con una caja en Bs exige', 'una deuda en dólares con una caja en Bs exige');
  perform pg_temp.parche_cuentas('public.cobrar_pagar_obligacion(text, jsonb)', 'o cobrar en Bs una deuda en dólares', 'o una deuda en dólares con una caja en Bs');

  -- El disparador del movimiento repite la regla de monedas.
  perform pg_temp.parche_cuentas('app.obligacion_movimiento_validar()', 'and v_d.tipo = ''cobrar'' and v_o.moneda = ''BOB''', 'and v_o.moneda = ''BOB''');

  -- La línea de una deuda a tasa propia no es una «tasa del día usada».
  perform pg_temp.parche_cuentas('app.tasas_vivas(uuid, date)',
    'from app.obligacion_movimiento m where m.org_id = a.org_id and m.asiento_id = a.id and m.clase = ''aplicacion'')',
    'from app.obligacion_movimiento m join app.obligacion d on d.org_id = m.org_id and d.id = m.obligacion_id
                    where m.org_id = a.org_id and m.asiento_id = a.id and (m.clase = ''aplicacion'' or d.tasa_en_libros and d.tasa_pactada is not null))');

  -- FX-02/03: lo que debe cada deuda con tasa pactada no se reexpresa.
  perform pg_temp.parche_cuentas('app.cambio_calculo(uuid, date, numeric)', '    group by c.codigo,',
    '      and not exists (select 1 from app.obligacion d where d.org_id = p_org and d.id = l.obligacion_id and d.tasa_pactada is not null)
    group by c.codigo,');

  -- Conciliación (auxiliar = mayor): el detalle de una deuda que nació con dinero vale a la tasa con que se registró.
  perform pg_temp.parche_cuentas('public.conciliacion(date)', 's.imp, o.tc, m.clase', 's.imp, coalesce(case when d.tasa_en_libros then d.tasa_pactada end, o.tc) as tc, m.clase');
  perform pg_temp.parche_cuentas('public.conciliacion(date)', '-s.imp, r.tc, m.clase', '-s.imp, coalesce(case when d.tasa_en_libros then d.tasa_pactada end, r.tc), m.clase');

  -- ---------------------------------------------------------------- 4. sin la tasa del día vale la última anterior
  -- El ajuste por tipo de cambio dice de qué fecha es la tasa, en la pantalla y en la glosa.
  perform pg_temp.parche_cuentas('public.ajuste_cambio_previo(date)', 't.fecha = p_fecha;', 't.fecha <= p_fecha order by t.fecha desc limit 1;');
  perform pg_temp.parche_cuentas('public.ajuste_cambio_previo(date)', 'jsonb_build_object(''tc'', v_tc, ''plan_viejo'',',
    'jsonb_build_object(''tc'', v_tc, ''tc_fecha'', (select max(t.fecha) from app.tipo_cambio t where t.org_id = v_org and t.fecha <= p_fecha), ''plan_viejo'',');
  perform pg_temp.parche_cuentas('public.registrar_ajuste_cambio(date, numeric, numeric)', ''' por dólar'', v_lineas);',
    ''' por dólar'' || coalesce('' (última tasa, del '' || to_char(nullif((select max(t.fecha) from app.tipo_cambio t where t.org_id = v_org and t.fecha <= p_fecha), p_fecha), ''DD/MM/YYYY'') || '')'', ''''), v_lineas);');

  -- ---------------------------------------------------------------- 5. que no se condone por otra vía
  -- Una tasa mal tecleada daría la deuda por saldada con una fracción: se admite de la mitad al doble de la de la deuda.
  perform pg_temp.parche_cuentas('public.cobrar_pagar_obligacion(text, jsonb)', '    v_aplic := round(v_importe / v_tcr, 2);',
    '    if v_tcr * 2 < coalesce(v_d.tasa_pactada, v_s.bs / nullif(v_s.me, 0)) or v_tcr > 2 * coalesce(v_d.tasa_pactada, v_s.bs / nullif(v_s.me, 0)) then
      raise exception ''La tasa % se aleja demasiado de la de la deuda (%): se admite de la mitad al doble. Revisa que esté bien escrita.'',
        trim_scale(v_tcr), trim_scale(round(coalesce(v_d.tasa_pactada, v_s.bs / v_s.me), 6)) using errcode = ''P0001'';
    end if;
    v_aplic := round(v_importe / v_tcr, 2);');
  -- En Bs no puede quedar un resto que ningún recibo podría cobrar.
  perform pg_temp.parche_cuentas('public.cobrar_pagar_obligacion(text, jsonb)', '  if app.obl_fecha(p_datos -> ''nueva_fecha'', ''la nueva fecha'') is not null then',
    '  if v_d.moneda = ''BOB'' and v_s.bs - v_aplic > 0 and v_s.bs - v_aplic < 0.10 then
    raise exception ''Quedaría un resto que no cabe en un recibo: paga todo o deja al menos Bs 0,10.'' using errcode = ''P0001'';
  end if;

  if app.obl_fecha(p_datos -> ''nueva_fecha'', ''la nueva fecha'') is not null then');
  perform pg_temp.parche_cuentas('public.rendir_condonar_obligacion(text, jsonb)', '  select * into v_s from app.obligacion_saldo(v_org, v_idd);',
    '  if not app.obl_se_rinde(v_org, v_idd) then
    raise exception ''La deuda % no se rinde: solo se rinde el dinero entregado de una caja o el saldo de apertura. Se cobra.'', v_d.codigo using errcode = ''P0001'';
  end if;
  select * into v_s from app.obligacion_saldo(v_org, v_idd);');
  -- La pantalla ofrece «Rendir» solo donde la base lo acepta.
  perform pg_temp.parche_cuentas('public.ficha_obligacion(uuid)', '''vence'', v_r.vence,', '''vence'', v_r.vence, ''se_rinde'', v_d.tipo = ''cobrar'' and app.obl_se_rinde(v_org, p_id),');

  -- ---------------------------------------------------------------- 6. la reclasificada conserva su regla de tasa
  perform pg_temp.parche_cuentas('public.reclasificar_obligacion(text, jsonb)', 'moneda, importe, tasa_pactada, fecha,', 'moneda, importe, tasa_pactada, tasa_en_libros, fecha,');
  perform pg_temp.parche_cuentas('public.reclasificar_obligacion(text, jsonb)', 'v_d.tasa_pactada, v_hoy,', 'v_d.tasa_pactada, v_d.tasa_en_libros, v_hoy,');
end $$;
