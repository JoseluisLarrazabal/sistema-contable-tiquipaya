-- Cuentas por cobrar y por pagar, decisiones del 28-dic (contadora, CEO y CTO):
-- 1. No se condonan deudas. Lo ya registrado se sigue leyendo.
-- 2. Planes de hasta 100 cuotas.
-- 3. La deuda en dólares lleva la tasa que se escribe al registrarla y el libro la usa (ya no la del día). Se cobra o se paga a esa tasa o a la que se
--    escriba, también en Bs; solo lo que difiera va a diferencia de cambio. Esas deudas no entran en el ajuste por tipo de cambio.
-- 4. Sin tasa del día, vale la última registrada antes.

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
  perform pg_temp.parche_cuentas('app.tc_del_dia(uuid, date)', 't.fecha = p_fecha;', 't.fecha <= p_fecha order by t.fecha desc limit 1;');
  perform pg_temp.parche_cuentas('public.ajuste_cambio_previo(date)', 't.fecha = p_fecha;', 't.fecha <= p_fecha order by t.fecha desc limit 1;');
end $$;
