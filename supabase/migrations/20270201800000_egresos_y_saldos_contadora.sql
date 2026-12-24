-- Respuestas de la contadora del 24-dic. OPE-04: en egresos no se elige fondo, sale del concepto. CXC-08: al cobrar o pagar una parte de una deuda de una
-- sola fecha se puede pactar otra para el saldo. Partió de los PR #95 y #96.
create function pg_temp.parchar(p_f regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare v text := pg_get_functiondef(p_f); n int := (length(v) - length(replace(v, p_antes, ''))) / length(p_antes);
begin
  if n <> p_veces then raise exception '%: se esperaban % coincidencias y hay %', p_f, p_veces, n; end if;
  execute replace(v, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- egresos: el fondo lo pone el concepto
select pg_temp.parchar('public.registrar_egreso(text,jsonb,boolean)', '  -- El concepto ganó fondo después de que la pantalla cargó sus datos: sin esto se registraría con un fondo que la persona no vio.
  -- La pantalla siempre envía la clave «fondo» (null = sin fondo). El hint le dice que recargue.
  if v_conc.centro_costo_id is not null and jsonb_typeof(p_datos -> ''fondo'') is distinct from ''string'' then
    raise exception ''el concepto % ahora tiene fondo: recarga los datos y elige el fondo''', '  -- «fondo» es el que la pantalla mostró (null = ninguno), no una elección: si ya no es el del concepto, se rechaza y el hint le dice que recargue.
  if p_datos ? ''fondo'' and p_datos ->> ''fondo'' is distinct from (select f.codigo from app.centro_costo f where f.org_id = v_org and f.id = v_conc.centro_costo_id) then
    raise exception ''el fondo del concepto % cambió: recarga los datos y vuelve a registrar''');

-- ---------------------------------------------------------------- nueva fecha del saldo
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '''glosa'', ''retencion''], ''el movimiento'')', '''glosa'', ''retencion'', ''nueva_fecha''], ''el movimiento'')');
select pg_temp.parchar('public.cobrar_pagar_obligacion(text,jsonb)', '  -- La tasa del día, solo si la caja es en dólares', '  if app.obl_fecha(p_datos -> ''nueva_fecha'', ''la nueva fecha'') is not null then
    if (p_datos ->> ''nueva_fecha'')::date < v_hoy then
      raise exception ''la nueva fecha no puede ser anterior a hoy'' using errcode = ''P0001'';
    end if;
    if (select count(*) from app.obligacion_cuota c where c.org_id = v_org and c.obligacion_id = v_idd) <> 1 then
      raise exception ''una deuda en cuotas conserva sus fechas'' using errcode = ''P0001'';
    end if;
    if v_aplic = (case v_d.moneda when ''USD'' then v_s.me else v_s.bs end) then
      raise exception ''con este importe la deuda queda saldada: no lleva nueva fecha'' using errcode = ''P0001'';
    end if;
    -- Si después se anula el cobro, la fecha pactada queda. La anterior y quién la cambió están en la bitácora.
    update app.obligacion_cuota c set vencimiento = (p_datos ->> ''nueva_fecha'')::date where c.org_id = v_org and c.obligacion_id = v_idd;
  end if;

  -- La tasa del día, solo si la caja es en dólares');

-- ---------------------------------------------------------------- pasar una deuda: el saldo que se vio («saldo»), como «quedan» al ajustar existencias
select pg_temp.parchar('public.reclasificar_obligacion(text,jsonb)', '''motivo'', ''respaldo''], ''la reclasificación'')', '''motivo'', ''respaldo'', ''saldo''], ''la reclasificación'')');
select pg_temp.parchar('public.reclasificar_obligacion(text,jsonb)', '
  v_serie := app.obl_serie(v_org, v_d.tipo);', '  if app.num_json(p_datos -> ''saldo'', ''saldo'', 2) <> v_saldo then
    raise exception ''el saldo de la deuda % cambió: ahora es %. Revísalo y vuelve a registrar'', v_d.codigo, v_saldo using errcode = ''P0001'', hint = ''recargar'';
  end if;

  v_serie := app.obl_serie(v_org, v_d.tipo);');

drop function pg_temp.parchar(regprocedure, text, text, int);
