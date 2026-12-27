-- «Plan de cuentas», parte 3 (docs/plan-modulo-plan-cuentas.md): una cuenta de siete cifras nace con su uso, en una sola transacción, o no
-- nace. La cuenta la crea agregar_cuenta (que exige el permiso de la contraseña) y el uso, las mismas funciones de Configuración, con sus
-- validaciones y sus roles. Nada se supone: el fondo, el precio y quién cobra llegan en p_uso.
--
-- p_uso, según tipo:
--   caja    {caja: ingresos|ahorro, usuarios: [{id, habitual}]}
--   banco   {banco, numero, uso: general|ahorro}
--   ingreso {cobro: libre|precio, precio, fondo, reparto: [{fondo, importe}], roles: [ADM|CON|AUX]}
--   gasto   {fondo}                      -- la clave va siempre; null = sin fondo fijo
--   deuda   {deuda: cobrar|pagar}
--   activo  {acumulada: {codigo, nombre}, gasto: {codigo, nombre?}, vida, fondo}   -- gasto con nombre: cuenta nueva
create function public.agregar_cuenta_con_uso(
  p_plan_id uuid, p_codigo text, p_nombre text, p_naturaleza text, p_clase text, p_requiere_auxiliar boolean, p_moneda text,
  p_rubro_eeff text, p_uso jsonb
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_tipo text := p_uso ->> 'tipo';
  v_nombre text := btrim(p_nombre);
  v_hoy date;
  v_base text;
  v_cod text;
  v_n int := 1;
  v_sub text;
  v_fondo text;
  v_precio numeric;
  v_libre boolean;
  v_reparto jsonb;
  v_roles text[];
  v_otra text;
  v_conservan int := 0;
  v_unica boolean;
  v_u record;
  v_ac text;
  v_gasto text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if v_tipo is null or v_tipo not in ('caja', 'banco', 'ingreso', 'gasto', 'deuda', 'activo') then
    raise exception 'di para qué se usa la cuenta, o agrégala como «Solo contabilidad»' using errcode = 'P0001';
  end if;
  if p_codigo is null or p_codigo !~ '^[0-9]{7}$' then
    raise exception 'solo una cuenta de siete cifras lleva un uso' using errcode = 'P0001';
  end if;
  if v_tipo <> 'deuda' and length(v_nombre) > 80 then
    raise exception 'con un uso, el nombre admite hasta 80 caracteres' using errcode = 'P0001';
  end if;
  if v_tipo = 'activo' and p_requiere_auxiliar then
    raise exception 'un bien que se deprecia no lleva subcuenta por persona: desmarca «Lleva subcuenta contable por persona»' using errcode = 'P0001';
  end if;
  -- El del cierre del día va antes que el del plan, como en el asiento manual: la regla del concepto lo pide, y el cierre toma los dos
  -- en ese orden. Al revés se interbloquean.
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || v_org::text, 0));
  -- El mismo candado que guardar_caja, y antes que la fila del plan (el orden de cambiar_estado_cuenta).
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  perform public.agregar_cuenta(p_plan_id, p_codigo, p_nombre, p_naturaleza, p_clase, true, p_requiere_auxiliar, p_moneda, p_rubro_eeff);
  v_hoy := app.hoy(v_org);
  if p_plan_id is distinct from app.plan_vigente(v_org, v_hoy) then
    raise exception 'el uso se pone solo en el plan vigente: en un borrador agrega la cuenta como «Solo contabilidad»' using errcode = 'P0001';
  end if;

  if v_tipo = 'caja' then
    perform app.obl_claves(p_uso, array['tipo', 'caja', 'usuarios'], 'el uso de la cuenta');
    v_sub := p_uso ->> 'caja';
    if p_codigo not like '11101%' or v_sub is null or v_sub not in ('ingresos', 'ahorro') then
      raise exception 'una caja va dentro de 11101 y es general o de ahorro' using errcode = 'P0001';
    end if;
    if jsonb_typeof(p_uso -> 'usuarios') is distinct from 'array' or jsonb_array_length(p_uso -> 'usuarios') = 0 then
      raise exception 'elige quién usa la caja' using errcode = 'P0001';
    end if;
    v_base := 'CJ-' || p_codigo;
    v_cod := v_base;
    while exists (select 1 from app.caja k where k.org_id = v_org and k.codigo = v_cod) loop
      v_n := v_n + 1; v_cod := v_base || '-' || v_n;
    end loop;
    -- Con una sola caja de este tipo y moneda, quien no tiene asignada cobra en ella. Al haber dos deja de ocurrir: antes de crear la
    -- segunda, a esas personas se les asigna la que ya usaban, para que ninguna se quede sin caja.
    select (array_agg(k.codigo))[1] into v_otra from app.caja k where k.org_id = v_org and k.tipo = v_sub and k.moneda = p_moneda having count(*) = 1;
    if v_otra is not null then
      for v_u in
        select r.user_id from app.usuario_rol r
        where r.org_id = v_org and r.activo and r.rol::text = any (case v_sub when 'ingresos' then array['ADM', 'CON', 'AUX', 'VEN'] else array['ADM', 'CON', 'AUX', 'SEC', 'VEN'] end)
          -- El delegado, solo con su cobro encendido (el criterio de app.sin_caja); hojas, solo en bolivianos.
          and (r.rol <> 'VEN' or exists (select 1 from app.org g where g.id = v_org
                 and case v_sub when 'ahorro' then g.delegado_ahorro else g.delegado_hojas and p_moneda = 'BOB' end))
          and not exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = r.user_id and a.tipo = v_sub and a.moneda = p_moneda)
      loop
        perform public.cambiar_caja_asignada(v_u.user_id, v_otra, 'agregar');
        v_conservan := v_conservan + 1;
      end loop;
    end if;
    perform public.guardar_caja(v_cod, v_nombre, v_sub, p_moneda, p_codigo);
    for v_u in select x ->> 'id' as id, coalesce(x -> 'habitual' = 'true', false) as habitual from jsonb_array_elements(p_uso -> 'usuarios') x loop
      perform public.cambiar_caja_asignada(v_u.id::uuid, v_cod, 'agregar');
      if v_u.habitual then
        perform public.cambiar_caja_asignada(v_u.id::uuid, v_cod, 'habitual');
      end if;
    end loop;
    select count(*) = 1 into v_unica from app.caja k where k.org_id = v_org and k.tipo = v_sub and k.moneda = p_moneda;
    return jsonb_build_object('caja', v_cod, 'unica', v_unica, 'conservan', v_conservan);

  elsif v_tipo = 'banco' then
    perform app.obl_claves(p_uso, array['tipo', 'banco', 'numero', 'uso'], 'el uso de la cuenta');
    v_sub := p_uso ->> 'uso';
    if p_codigo not like '11103%' or v_sub is null or v_sub not in ('general', 'ahorro') then
      raise exception 'una cuenta de banco va dentro de 11103 y es general o de ahorros' using errcode = 'P0001';
    end if;
    v_base := 'BCO-' || p_codigo;
    v_cod := v_base;
    while exists (select 1 from app.caja k where k.org_id = v_org and k.codigo = v_cod) loop
      v_n := v_n + 1; v_cod := v_base || '-' || v_n;
    end loop;
    perform public.guardar_cuenta_bancaria(v_cod, v_nombre, p_uso ->> 'banco', p_uso ->> 'numero', p_moneda, p_codigo, v_sub);
    return jsonb_build_object('caja', v_cod);

  elsif v_tipo = 'deuda' then
    perform app.obl_claves(p_uso, array['tipo', 'deuda'], 'el uso de la cuenta');
    v_sub := p_uso ->> 'deuda';
    if not coalesce((v_sub = 'cobrar' and p_clase = 'activo' and p_naturaleza = 'deudora')
                    or (v_sub = 'pagar' and p_clase = 'pasivo' and p_naturaleza = 'acreedora'), false) then
      raise exception 'una deuda por cobrar es de activo y deudora; una por pagar, de pasivo y acreedora' using errcode = 'P0001';
    end if;
    perform public.marcar_cuenta_deuda(p_codigo, v_sub);
    return jsonb_build_object('deuda', v_sub);

  elsif v_tipo = 'activo' then
    perform app.obl_claves(p_uso, array['tipo', 'acumulada', 'gasto', 'vida', 'fondo'], 'el uso de la cuenta');
    if p_codigo not like '123%' or p_clase <> 'activo' or p_naturaleza <> 'deudora' or p_moneda <> 'BOB' or app.cuenta_no_depreciable(p_codigo) is not null then
      raise exception 'la depreciación se crea solo para un bien que se deprecia: activo, deudor, en bolivianos, dentro de 123 y que no sea terreno ni obra en curso' using errcode = 'P0001';
    end if;
    if exists (select 1 from app.activo_categoria c where c.org_id = v_org and (upper(c.codigo) = p_codigo or c.cuenta_activo = p_codigo)) then
      raise exception 'ya hay una categoría de activo con la cuenta %', p_codigo using errcode = 'P0001';
    end if;
    v_ac := p_uso -> 'acumulada' ->> 'codigo';
    v_gasto := p_uso -> 'gasto' ->> 'codigo';
    if v_ac is null or v_ac !~ '^124[0-9]{4}$' or v_gasto is null then
      raise exception 'indica la cuenta de la depreciación acumulada (dentro de 124) y la del gasto' using errcode = 'P0001';
    end if;
    -- El rubro, el de sus cuentas hermanas.
    perform public.agregar_cuenta(p_plan_id, v_ac, p_uso -> 'acumulada' ->> 'nombre', 'acreedora', 'activo', true, false, 'BOB',
      (select c.rubro_eeff from app.cuenta c where c.org_id = v_org and c.plan_id = p_plan_id and c.imputable and left(c.codigo, 5) = left(v_ac, 5)
       order by c.codigo limit 1));
    if (p_uso -> 'gasto') ? 'nombre' then
      perform public.agregar_cuenta(p_plan_id, v_gasto, p_uso -> 'gasto' ->> 'nombre', 'deudora', 'gasto', true, false, 'BOB',
        (select c.rubro_eeff from app.cuenta c where c.org_id = v_org and c.plan_id = p_plan_id and c.imputable and left(c.codigo, 5) = left(v_gasto, 5)
         order by c.codigo limit 1));
    end if;
    perform public.guardar_activo_categoria(jsonb_build_object('codigo', p_codigo, 'nombre', v_nombre, 'deprecia', true,
      'vida_util_anios', p_uso -> 'vida', 'cuenta_activo', p_codigo, 'cuenta_gasto', v_gasto, 'cuenta_acumulada', v_ac, 'fondo', p_uso ->> 'fondo'));
    return jsonb_build_object('categoria', p_codigo, 'falta', p_uso ->> 'vida' is null or p_uso ->> 'fondo' is null);
  end if;

  -- Ingreso y gasto: un concepto con su regla.
  if p_moneda <> 'BOB' or p_clase <> (case v_tipo when 'gasto' then 'gasto' else 'ingreso' end)
     or p_naturaleza <> (case v_tipo when 'gasto' then 'deudora' else 'acreedora' end) then
    raise exception 'para cobrar o pagar con ella, la cuenta es de % y en bolivianos',
      case v_tipo when 'gasto' then 'gasto, deudora' else 'ingreso, acreedora' end using errcode = 'P0001';
  end if;
  if exists (select 1 from app.concepto k where k.org_id = v_org and k.activo
             and k.naturaleza::text = case v_tipo when 'gasto' then 'egreso' else 'ingreso_libre' end and lower(k.nombre) = lower(v_nombre)) then
    raise exception 'ya hay un concepto de % con el nombre «%»: usa otro nombre, o agrega la cuenta como «Solo contabilidad» y cámbiale la cuenta a ese concepto',
      case v_tipo when 'gasto' then 'egreso' else 'ingreso' end, v_nombre using errcode = 'P0001';
  end if;
  v_base := 'PC-' || p_codigo;
  v_cod := v_base;
  while exists (select 1 from app.concepto k where k.org_id = v_org and lower(k.codigo) = lower(v_cod)) loop
    v_n := v_n + 1; v_cod := v_base || '-' || v_n;
  end loop;

  if v_tipo = 'gasto' then
    perform app.obl_claves(p_uso, array['tipo', 'fondo'], 'el uso de la cuenta');
    if not p_uso ? 'fondo' then
      raise exception 'elige el fondo del gasto, o «Sin fondo fijo»' using errcode = 'P0001';
    end if;
    perform public.guardar_concepto(v_cod, v_nombre, 'egreso', 'EG', p_uso ->> 'fondo', p_requiere_auxiliar, true, true, '{ADM,CON}', false, true);
    perform public.guardar_regla_simple(v_cod, p_codigo, p_requiere_auxiliar, true, null, v_hoy, false);
    return jsonb_build_object('concepto', v_cod);
  end if;

  perform app.obl_claves(p_uso, array['tipo', 'cobro', 'precio', 'fondo', 'reparto', 'roles'], 'el uso de la cuenta');
  v_sub := p_uso ->> 'cobro';
  v_fondo := p_uso ->> 'fondo';
  v_reparto := nullif(p_uso -> 'reparto', 'null');
  v_precio := app.num_json(p_uso -> 'precio', 'el precio', 2);
  if v_sub is null or v_sub not in ('libre', 'precio') then
    raise exception 'elige si tiene precio fijo o el importe se escribe al cobrar' using errcode = 'P0001';
  end if;
  v_libre := v_sub = 'libre';
  if (v_fondo is null) = (v_reparto is null) then
    raise exception 'elige un fondo o un reparto entre fondos' using errcode = 'P0001';
  end if;
  if v_libre and (v_precio is not null or v_reparto is not null) then
    raise exception 'con importe libre no hay precio ni reparto' using errcode = 'P0001';
  end if;
  if v_precio is not null and app.rol_actual() <> 'CON' then
    raise exception 'el precio lo pone solo Contabilidad: guarda sin precio y pídelo' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_uso -> 'roles') is distinct from 'array' or jsonb_array_length(p_uso -> 'roles') = 0 then
    raise exception 'elige quién lo cobra' using errcode = 'P0001';
  end if;
  select array_agg(x) into v_roles from jsonb_array_elements_text(p_uso -> 'roles') x;
  perform public.guardar_concepto(v_cod, v_nombre, 'ingreso_libre', 'IN', v_fondo, p_requiere_auxiliar, true, v_libre, v_roles, false, true);
  perform public.guardar_regla_simple(v_cod, p_codigo, p_requiere_auxiliar, v_reparto is null, v_reparto, v_hoy, false);
  if v_precio is not null then
    perform public.guardar_tarifa(v_cod, v_hoy, v_precio, false, v_reparto);
  end if;
  return jsonb_build_object('concepto', v_cod, 'ofrecido', v_libre or v_precio is not null);
end $$;
revoke execute on function public.agregar_cuenta_con_uso(uuid, text, text, text, text, boolean, text, text, jsonb) from public, anon;
grant execute on function public.agregar_cuenta_con_uso(uuid, text, text, text, text, boolean, text, text, jsonb) to authenticated;
