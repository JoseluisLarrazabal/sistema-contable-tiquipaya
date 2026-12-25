-- Otros ingresos en dólares y la moneda en los recibos (lineamiento de caja en dólares del 22-dic, punto 3.1: «pago en dólares por ingreso de una línea»).
do $$
declare
  v_def text;
begin
  create or replace function pg_temp.parchar(p_def text, p_antes text, p_despues text) returns text language plpgsql as $f$
  begin
    if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> 1 then
      raise exception 'la función cambió: revisar la migración de ingresos en dólares (%)', left(p_antes, 60);
    end if;
    return replace(p_def, p_antes, p_despues);
  end $f$;

  v_def := pg_get_functiondef('public.registrar_ingreso(text, jsonb, boolean)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '''respaldo'', ''gestion''];', '''respaldo'', ''gestion'', ''moneda''];
  v_mon text := coalesce(p_datos ->> ''moneda'', ''BOB'');');
  v_def := pg_temp.parchar(v_def, '  if jsonb_typeof(p_datos -> ''concepto'') is distinct from ''string'' then', '  if v_mon not in (''BOB'', ''USD'') then
    raise exception ''Elige la moneda: bolivianos o dólares.'' using errcode = ''P0001'';
  end if;
  if jsonb_typeof(p_datos -> ''concepto'') is distinct from ''string'' then');
  v_def := pg_temp.parchar(v_def, '    if not found or v_o.creado_por is distinct from auth.uid()', '    if not found or v_o.moneda <> v_mon or v_o.creado_por is distinct from auth.uid()');
  v_def := pg_temp.parchar(v_def, 'app.caja_de(v_org, ''ingresos'', ''BOB'')', 'app.caja_de(v_org, ''ingresos'', v_mon)');
  v_def := pg_temp.parchar(v_def, 'raise exception ''no hay una caja de ingresos en bolivianos configurada'' using', 'raise exception ''no hay una caja de ingresos en % configurada'', case v_mon when ''BOB'' then ''bolivianos'' else ''dólares'' end using');
  -- Los precios están en bolivianos: en dólares solo se cobra lo que no tiene precio fijo.
  v_def := pg_temp.parchar(v_def, '  if v_conc.importe_libre then
    if v_cant <> 1', '  if v_mon = ''USD'' and not v_conc.importe_libre then
    raise exception ''el concepto % tiene precio en bolivianos: no se cobra en dólares'', v_conc.nombre using errcode = ''P0001'';
  end if;
  -- Lo que se devolverá va como deuda en dólares: en una cuenta en bolivianos, el ajuste por tipo de cambio subiría la caja y no la deuda.
  if v_mon = ''USD'' and v_conc.naturaleza in (''garantia'', ''pasivo_tercero'') then
    raise exception ''Una garantía o dinero de otra persona en dólares se registra en Cuentas, como deuda por pagar.'' using errcode = ''P0001'';
  end if;
  if v_conc.importe_libre then
    if v_cant <> 1');
  v_def := pg_temp.parchar(v_def, 'and o.moneda = ''BOB'' and l.concepto_id', 'and o.moneda = v_mon and l.concepto_id');
  v_def := pg_temp.parchar(v_def, '  if v_pers is not null then
    v_op := v_op', '  if v_mon = ''USD'' then
    v_op := v_op || jsonb_build_object(''tc'', app.tc_del_dia(v_org, v_hoy));
  end if;
  if v_pers is not null then
    v_op := v_op');
  execute v_def;

  -- Con la caja de custodia ya hay dos de ingresos en dólares: quien cobra necesita la suya asignada, y Configuración lo avisa.
  v_def := pg_get_functiondef('app.sin_caja(uuid)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '(''ahorro'', ''BOB'', ''ahorro Bs''', '(''ingresos'', ''USD'', ''ingresos $us'', array[''CON'']),
               (''ahorro'', ''BOB'', ''ahorro Bs''');
  execute v_def;

  v_def := pg_get_functiondef('public.imprimir_recibos(uuid[])'::regprocedure);
  v_def := pg_temp.parchar(v_def, '''importe'', l.importe, ''total'', o.total)', '''importe'', l.importe, ''total'', o.total, ''moneda'', o.moneda, ''tc'', case when o.moneda = ''USD'' then o.tc end)');
  v_def := pg_temp.parchar(v_def, '''caja_nombre'', ca.nombre, ''moneda'', o.moneda,', '''caja_nombre'', ca.nombre,');
  execute v_def;
end $$;
