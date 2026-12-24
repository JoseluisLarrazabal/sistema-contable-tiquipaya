-- CXC-08: al cobrar una parte de una deuda de pago único, se puede dar una nueva fecha al saldo.
-- La fecha se guarda en la misma transacción que el cobro: o quedan los dos, o ninguno.
-- Cambiar la fecha no genera asiento; la bitácora guarda la fecha anterior y quién la cambió (trigger de app.obligacion_cuota).
-- Si se anula el cobro, la fecha pactada se mantiene: el cambio de fecha es un acuerdo aparte.
create or replace function public.cobrar_pagar_obligacion(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_idd uuid;
  v_d app.obligacion;
  v_caja app.caja;
  v_importe numeric;
  v_tc numeric;
  v_tcr numeric;
  v_nom text;
  v_glosa text;
  v_nueva date;
  v_ncuotas int;
  v_huella text;
  v_res jsonb;
  v_key text;
  v_hoy date;
  v_s record;
  v_aplic numeric;
  v_sentido text;
  v_conc app.concepto;
  v_op jsonb;
  v_opid uuid;
  v_mov uuid;
  v_asi uuid;
  v_msg text;
begin
  perform app.exigir_rol('CON');
  perform app.obl_claves(p_datos, array['obligacion_id', 'caja', 'importe', 'tc', 'tc_real', 'a_nombre_de', 'glosa', 'nueva_fecha'], 'el movimiento');
  v_idd := app.obl_uuid(p_datos -> 'obligacion_id', 'obligacion_id', true);
  if jsonb_typeof(p_datos -> 'caja') is distinct from 'string' then
    raise exception 'la caja es obligatoria (código)' using errcode = 'P0001';
  end if;
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe < 0.10 then
    raise exception 'el importe mínimo es 0,10: el comprobante no podría escribirlo en letras' using errcode = 'P0001';
  end if;
  v_tc := app.num_json(p_datos -> 'tc', 'tc', 6);
  v_tcr := app.num_json(p_datos -> 'tc_real', 'tc_real', 6);
  v_nom := app.obl_texto(p_datos -> 'a_nombre_de', 'a_nombre_de', 200, false);
  v_glosa := app.obl_texto(p_datos -> 'glosa', 'la glosa', 500, false);
  v_nueva := app.obl_fecha(p_datos -> 'nueva_fecha', 'la nueva fecha');

  v_huella := md5('cobrar_pagar_obligacion:' || p_datos::text);
  v_res := app.obl_clave(v_org, 'pago', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  v_key := 'pago:' || p_clave;

  -- 1) plan (compartido) 2) periodo 3) caja 4) deuda
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_d from app.obligacion d where d.org_id = v_org and d.id = v_idd;
  if not found then
    raise exception 'deuda no encontrada' using errcode = 'P0002';
  end if;
  select * into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_datos ->> 'caja';
  if not found then
    raise exception 'caja % no encontrada', p_datos ->> 'caja' using errcode = 'P0002';
  end if;
  if v_caja.tipo <> 'ingresos' then
    raise exception 'las deudas se mueven con una caja de ingresos' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_caja.id for update;
  perform 1 from app.vehiculo v where v.org_id = v_org and v.id = v_d.vehiculo_id for share;
  perform 1 from app.obligacion d where d.org_id = v_org and d.id = v_idd for update;
  select * into v_s from app.obligacion_saldo(v_org, v_idd);
  if exists (select 1 from app.obligacion_resumen(v_org, array[v_idd]) r where r.anulada) then
    raise exception 'la deuda % está anulada', v_d.codigo using errcode = 'P0001';
  end if;

  -- Monedas (punto 14) e importe aplicado a la deuda, en su moneda.
  if v_d.moneda = v_caja.moneda then
    if v_caja.moneda = 'BOB' and (v_tc is not null or v_tcr is not null) then
      raise exception 'tc y tc_real solo van en una operación en dólares' using errcode = 'P0001';
    end if;
    v_aplic := v_importe;
  elsif v_d.moneda = 'USD' and v_caja.moneda = 'BOB' and v_d.tipo = 'cobrar' then
    if v_tcr is null then
      raise exception 'cobrar una deuda en dólares con una caja en Bs exige la tasa usada (tc_real)' using errcode = 'P0001';
    end if;
    if v_tc is not null then
      raise exception 'con una caja en Bs no se indica tc: usa tc_real' using errcode = 'P0001';
    end if;
    v_aplic := round(v_importe / v_tcr, 2);
    if abs(v_importe - v_s.me * v_tcr) <= 0.005 * v_tcr + 0.01 then
      v_aplic := v_s.me;
    end if;
  else
    raise exception 'combinación de monedas no admitida: la deuda es en % y la caja en %; solo se admite el mismo tipo de moneda, o cobrar en Bs una deuda en dólares',
      v_d.moneda, v_caja.moneda using errcode = 'P0001';
  end if;
  if v_aplic <= 0 then
    raise exception 'el importe es demasiado pequeño para bajar la deuda' using errcode = 'P0001';
  end if;
  if v_aplic > (case v_d.moneda when 'USD' then v_s.me else v_s.bs end) then
    raise exception 'el importe supera el saldo de la deuda %: quedan % %', v_d.codigo, (case v_d.moneda when 'USD' then v_s.me else v_s.bs end), v_d.moneda
      using errcode = 'P0001';
  end if;

  -- Nueva fecha del saldo: solo en pago único y solo si queda saldo.
  if v_nueva is not null then
    if v_nueva < v_hoy then
      raise exception 'la nueva fecha no puede ser anterior a hoy' using errcode = 'P0001';
    end if;
    select count(*) into v_ncuotas from app.obligacion_cuota c where c.org_id = v_org and c.obligacion_id = v_idd;
    if v_ncuotas <> 1 then
      raise exception 'solo se cambia la fecha en una deuda de pago único' using errcode = 'P0001';
    end if;
    if v_aplic >= (case v_d.moneda when 'USD' then v_s.me else v_s.bs end) then
      raise exception 'la deuda se cancela: no lleva nueva fecha' using errcode = 'P0001';
    end if;
  end if;

  -- La tasa del día, solo si la caja es en dólares (cobrar en Bs usa tc_real); su candado va después de los de caja y deuda.
  if v_caja.moneda = 'USD' then
    v_tc := app.obl_tasa(v_org, v_hoy, v_tc);
  end if;

  -- 5) concepto 6) operación sin contabilizar 7) movimiento 8) asiento
  v_sentido := case v_d.tipo when 'cobrar' then 'entrada' else 'salida' end;
  select * into v_conc from app.concepto k where k.org_id = v_org and k.uso = case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end for share;
  if not found then
    raise exception 'falta el concepto con uso %: créalo y asígnale su regla en Configuración', case v_sentido when 'entrada' then 'deuda_entrada' else 'deuda_salida' end
      using errcode = 'P0001';
  end if;
  if not v_conc.activo then
    raise exception 'el concepto % está inactivo', v_conc.codigo using errcode = 'P0001';
  end if;
  if not (app.rol_actual() = any (v_conc.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para el concepto %', v_conc.codigo using errcode = '42501';
  end if;
  v_op := jsonb_build_object('idempotency_key', v_key, 'sentido', v_sentido, 'caja', v_caja.codigo, 'persona_id', v_d.persona_id,
                             'lineas', jsonb_build_array(jsonb_build_object('concepto', v_conc.codigo, 'cantidad', 1, 'importe', v_importe)));
  if v_d.vehiculo_id is not null then
    v_op := v_op || jsonb_build_object('vehiculo_id', v_d.vehiculo_id);
  end if;
  if v_tc is not null then
    v_op := v_op || jsonb_build_object('tc', v_tc);
  end if;
  if v_tcr is not null then
    v_op := v_op || jsonb_build_object('tc_real', v_tcr);
  end if;
  v_opid := app.registrar_operacion(v_op, false);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, operacion_id, importe, clave, huella)
  values (v_org, v_idd, 'aplicacion', v_opid, v_aplic, v_key, v_huella) returning id into v_mov;
  v_asi := app.contabilizar_operacion(v_opid);
  if v_asi is null then
    select m.motivo into v_msg from app.operacion_motivo m where m.org_id = v_org and m.operacion_id = v_opid;
    raise exception 'no se pudo contabilizar: %', coalesce(v_msg, 'sin motivo registrado') using errcode = 'P0001';
  end if;
  insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
  values (v_org, v_opid, coalesce(v_nom, (select p.nombre from app.persona p where p.org_id = v_org and p.id = v_d.persona_id)), coalesce(v_glosa, (case v_d.tipo when 'cobrar' then 'Cobro de ' else 'Pago de ' end) || v_d.codigo), null);
  if v_nueva is not null then
    update app.obligacion_cuota set vencimiento = v_nueva where org_id = v_org and obligacion_id = v_idd and n = 1;
  end if;
  return app.obl_respuesta(v_org, v_mov);
end $$;

revoke execute on function public.cobrar_pagar_obligacion(text, jsonb) from public, anon;
grant execute on function public.cobrar_pagar_obligacion(text, jsonb) to authenticated;
