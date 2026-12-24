-- CAJ-02: cambiar la fecha del pase a banco por fuerza mayor (SIS-211).
-- Una sola acción anula el pase original (asiento inverso) y registra otro con la fecha nueva, enlazados.
-- Solo Contabilidad y Administración. Queda en la bitácora (auditoría de app.operacion).

-- 1) anular_operacion deja de rechazar fechas futuras: el periodo abierto (exigir_periodo_abierto) ya valida.
create or replace function app.anular_operacion(p_id uuid, p_fecha date, p_motivo text, p_contabilizar boolean default true) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_id uuid;
begin
  if p_fecha is null or not isfinite(p_fecha) or coalesce(btrim(p_motivo), '') = '' then
    raise exception 'la fecha y el motivo son obligatorios' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, p_fecha);
  -- Una sola vez: el bloqueo del original serializa a dos anulaciones simultáneas (la segunda ve la primera al despertar).
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = p_id for update;
  if not found then
    raise exception 'operación no encontrada' using errcode = 'P0002';
  end if;
  if v_o.revierte_a is not null then
    raise exception 'una anulación no se anula' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_o.id) then
    raise exception 'la operación % ya fue anulada', v_o.numero using errcode = 'P0001';
  end if;
  if p_fecha < v_o.fecha then
    raise exception 'la anulación no puede ser anterior a la operación original' using errcode = 'P0001';
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_o.caja_id, v_o.caja_destino_id) order by k.id for update;

  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, tc_real,
                             persona_id, vehiculo_id, serie, numero, revierte_a, motivo, grupo_id)
  values (v_org, p_fecha, v_o.sentido, v_o.caja_id, v_o.caja_destino_id, v_o.moneda, v_o.total, v_o.importe_destino, v_o.tc, v_o.tc_real,
          v_o.persona_id, v_o.vehiculo_id, v_o.serie, app.siguiente_numero(v_o.serie, p_fecha), v_o.id, btrim(p_motivo), v_o.grupo_id)
  returning id into v_id;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion)
  select org_id, v_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion
  from app.operacion_linea where org_id = v_org and operacion_id = v_o.id order by n;
  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo)
  select org_id, v_id, n, cuenta_codigo, base, importe, respaldo
  from app.operacion_retencion where org_id = v_org and operacion_id = v_o.id order by n;
  perform app.operacion_verificar_id(v_org, v_id);

  if p_contabilizar then
    perform app.contabilizar_operacion(v_id);
  end if;
  return v_id;
end $$;
revoke execute on function app.anular_operacion(uuid, date, text, boolean) from public, anon, authenticated;

-- 2) Cambiar la fecha del pase a banco por fuerza mayor.
create function public.cambiar_fecha_pase(p_operacion uuid, p_fecha_nueva date, p_motivo text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol := app.rol_actual();
  v_motivo text := btrim(p_motivo);
  v_o app.operacion;
  v_cierre date;
  v_key text;
  v_existente uuid;
  v_anulacion uuid;
  v_nuevo uuid;
  v_tc numeric;
  v_banco_saldo numeric;
  v_id uuid;
begin
  if v_rol is distinct from 'ADM' and v_rol is distinct from 'CON' then
    raise exception 'Tu rol no puede cambiar la fecha del pase. Pídelo a la contadora o al administrador.' using errcode = '42501';
  end if;
  if p_operacion is null then
    raise exception 'Falta el pase a cambiar.' using errcode = 'P0001';
  end if;
  if p_fecha_nueva is null or not isfinite(p_fecha_nueva) then
    raise exception 'La fecha nueva es obligatoria.' using errcode = 'P0001';
  end if;
  if v_motivo is null or length(v_motivo) < 3 then
    raise exception 'Escribe el motivo (al menos 3 letras).' using errcode = 'P0001';
  end if;
  if length(v_motivo) > 300 then
    raise exception 'El motivo admite hasta 300 caracteres.' using errcode = 'P0001';
  end if;

  -- Idempotencia: si ya se hizo este mismo cambio, no duplicar.
  v_key := 'cambiar_fecha_pase:' || p_operacion::text || ':' || p_fecha_nueva::text;
  select o.id into v_existente from app.operacion o
    where o.org_id = v_org and o.idempotency_key = v_key;
  if v_existente is not null then
    return jsonb_build_object('operacion_id', p_operacion, 'nuevo_id', v_existente, 'repetido', true);
  end if;

  perform app.bloquear_plan_compartido(v_org);
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = p_operacion for update;
  if not found then
    raise exception 'Pase no encontrado.' using errcode = 'P0002';
  end if;
  if v_o.origen is distinct from 'cierre_pase' then
    raise exception 'Esa operación no es un pase a banco.' using errcode = 'P0001';
  end if;
  if v_o.revierte_a is not null then
    raise exception 'Esa operación es una anulación: no se cambia.' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v_o.id) then
    raise exception 'Ese pase ya fue anulado.' using errcode = 'P0001';
  end if;
  -- Debe ser el pase activo del cierre.
  if not exists (select 1 from app.cierre_caja cc where cc.org_id = v_org and cc.operacion_id = p_operacion) then
    raise exception 'Ese pase ya se cambió o no pertenece a un cierre.' using errcode = 'P0001';
  end if;

  -- Fecha del día cerrado (para validar la ventana).
  select pr.fecha into v_cierre
  from app.cierre_caja cc
  join app.precierre_fin pf on pf.org_id = cc.org_id and pf.id = cc.fin_id
  join app.precierre pr on pr.org_id = pf.org_id and pr.id = pf.precierre_id
  where cc.org_id = v_org and cc.operacion_id = p_operacion;
  if v_cierre is null then
    raise exception 'No se encontró el cierre del pase.' using errcode = 'P0002';
  end if;

  -- Hábil: no sábado ni domingo (feriados cargados, si existen, también se evitan).
  if extract(isodow from p_fecha_nueva) in (6, 7) then
    raise exception 'La fecha nueva no puede ser sábado ni domingo.' using errcode = 'P0001';
  end if;
  if to_regclass('app.feriado') is not null then
    if exists (select 1 from app.feriado f where f.org_id = v_org and f.fecha = p_fecha_nueva) then
      raise exception 'La fecha nueva es feriado.' using errcode = 'P0001';
    end if;
  end if;
  if p_fecha_nueva <= v_cierre then
    raise exception 'La fecha nueva tiene que ser posterior al día cerrado (%).', to_char(v_cierre, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if p_fecha_nueva > v_cierre + 30 then
    raise exception 'La fecha nueva no puede pasar de 30 días después del cierre.' using errcode = 'P0001';
  end if;
  if p_fecha_nueva < v_o.fecha then
    raise exception 'La fecha nueva no puede ser anterior a la fecha actual del pase (%).', to_char(v_o.fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;

  perform app.exigir_periodo_abierto(v_org, p_fecha_nueva);

  -- El banco no debe haber usado el dinero.
  v_banco_saldo := app.caja_saldo(v_org, v_o.caja_destino_id);
  if v_banco_saldo is null then
    raise exception 'No se encontró la caja de destino.' using errcode = 'P0002';
  end if;
  if v_banco_saldo < v_o.total then
    raise exception 'El banco ya usó ese dinero: no se puede cambiar la fecha.' using errcode = 'P0001';
  end if;

  -- Bloqueo de cajas.
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_o.caja_id, v_o.caja_destino_id) order by k.id for update;

  -- Anular el pase original (asiento inverso) con la fecha nueva.
  v_anulacion := app.anular_operacion(v_o.id, p_fecha_nueva, v_motivo, false);
  perform app.contabilizar_operacion(v_anulacion);

  -- Nuevo pase con la fecha nueva.
  if v_o.moneda = 'USD' then
    select t.valor into v_tc from app.tipo_cambio t where t.org_id = v_org and t.fecha = p_fecha_nueva;
    v_tc := coalesce(v_tc, app.tc_del_dia(v_org, p_fecha_nueva));
  end if;
  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, tc_real,
                             persona_id, vehiculo_id, serie, numero, revierte_a, motivo, grupo_id, origen, idempotency_key)
  values (v_org, p_fecha_nueva, v_o.sentido, v_o.caja_id, v_o.caja_destino_id, v_o.moneda, v_o.total, v_o.importe_destino, v_tc, v_o.tc_real,
          v_o.persona_id, v_o.vehiculo_id, v_o.serie, app.siguiente_numero(v_o.serie, p_fecha_nueva), null, v_motivo, v_o.grupo_id,
          NULL, v_key)
  returning id into v_nuevo;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion)
  select org_id, v_nuevo, n, concepto_id, cantidad, precio, importe, costo_unitario, centro_costo_id, semana, gestion
  from app.operacion_linea where org_id = v_org and operacion_id = v_o.id order by n;
  insert into app.operacion_retencion (org_id, operacion_id, n, cuenta_codigo, base, importe, respaldo)
  select org_id, v_nuevo, n, cuenta_codigo, base, importe, respaldo
  from app.operacion_retencion where org_id = v_org and operacion_id = v_o.id order by n;
  insert into app.operacion_detalle (org_id, operacion_id, glosa)
  values (v_org, v_nuevo, 'Pase del cierre del día ' || to_char(v_cierre, 'DD/MM/YYYY') || ' (fecha cambiada: ' || to_char(p_fecha_nueva, 'DD/MM/YYYY') || ')');
  perform app.operacion_verificar_id(v_org, v_nuevo);
  perform app.contabilizar_operacion(v_nuevo);

  return jsonb_build_object(
    'operacion_id', v_o.id,
    'anulacion_id', v_anulacion,
    'nuevo_id', v_nuevo,
    'recibo', app.recibo_texto(v_o.serie, (select numero from app.operacion where id = v_nuevo)),
    'fecha_nueva', p_fecha_nueva
  );
end $$;

revoke execute on function public.cambiar_fecha_pase(uuid, date, text) from public, anon;
grant execute on function public.cambiar_fecha_pase(uuid, date, text) to authenticated;

-- Permitir que el rol CON/ADM ejecute (la función valida el rol internamente).
-- (grant ya está arriba)
