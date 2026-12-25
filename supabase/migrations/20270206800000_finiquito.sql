-- PLA-04: finiquito de quien se retira, con los rubros del formulario del Ministerio de Trabajo (docs/plan-planillas.md).
-- El sistema calcula y muestra; al aprobar queda congelado, con su asiento y la deuda por pagar. El pago va en Cuentas.
-- Los mínimos y los meses de desahucio son parámetros con vigencia: AGUINALDO_DIAS, INDEMNIZACION_DIAS y DESAHUCIO_MESES.

create table app.finiquito (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  trabajador_id uuid not null,
  estado text not null default 'borrador' check (estado in ('borrador', 'aprobado', 'anulado')),
  datos jsonb not null default '{}' check (jsonb_typeof(datos) = 'object'), -- lo que escribe la contadora
  resultado jsonb, -- lo aprobado, congelado
  fecha date, -- la del asiento
  total numeric(18, 2),
  asiento_id uuid,
  obligacion_id uuid, -- la deuda por el líquido
  aprobado_por uuid references auth.users (id),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulacion_id uuid,
  anulado_motivo text check (char_length(btrim(anulado_motivo)) between 1 and 200),
  constraint finiquito_estado_datos check (
    (asiento_id is null) = (fecha is null) and (asiento_id is null) = (total is null) and (asiento_id is null) = (aprobado_por is null) and (asiento_id is null) = (resultado is null)
    and (estado <> 'borrador' or asiento_id is null) and (estado <> 'aprobado' or asiento_id is not null)
    and (estado = 'anulado') = (anulado_motivo is not null) and (anulacion_id is not null) = (estado = 'anulado' and asiento_id is not null)),
  unique (org_id, id),
  unique (org_id, asiento_id),
  unique (org_id, obligacion_id),
  foreign key (org_id, trabajador_id) references app.trabajador (org_id, id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, anulacion_id) references app.asiento (org_id, id),
  foreign key (org_id, obligacion_id) references app.obligacion (org_id, id)
);
create unique index finiquito_trabajador on app.finiquito (org_id, trabajador_id) where estado <> 'anulado';
alter table app.finiquito enable row level security;
revoke all on app.finiquito from public, anon, authenticated;
create trigger no_borrar before delete on app.finiquito for each row execute function app.no_borrar();
select app.auditar_tabla('app.finiquito');
comment on table app.finiquito is 'bitacora:{"modulo":"Contabilidad","nombre":"finiquito","registro":["trabajador_id"]}';

-- ---------------------------------------------------------------- cálculo
-- Meses y días de una cantidad de días, por su parte del promedio, como los suma el formulario.
create function app.finiquito_parte(p_promedio numeric, p_dias numeric, p_base int) returns numeric language sql immutable set search_path = '' as $$
  select round(p_promedio * 30 / p_base * floor(p_dias / 30), 2) + round(p_promedio / p_base * (p_dias - 30 * floor(p_dias / 30)), 2)
$$;

create function app.finiquito_calculo(p_org uuid, p_id uuid) returns jsonb language plpgsql stable set search_path = '' as $$
declare
  v_d jsonb;
  v_t record;
  v_k app.trabajador_contrato;
  v_p jsonb;
  v_prom numeric;
  v_error text;
  v_aviso text;
  v_forzoso boolean;
  v_total int;
  v_anios int;
  v_resto int;
  v_ini date;
  v_dias int;
  v_min_i numeric;
  v_min_a numeric;
  v_mes_d numeric;
  v_vac numeric;
  v_ind numeric := 0;
  v_des numeric := 0;
  v_agu numeric := 0;
  v_pva numeric;
  v_otros numeric;
  v_menos numeric;
  v_suma numeric;
begin
  select t.id, t.persona_id, t.fecha_ingreso, t.fecha_retiro, p.nombre, p.documento, p.direccion, f.datos into v_t
  from app.finiquito f join app.trabajador t on t.org_id = f.org_id and t.id = f.trabajador_id join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
  where f.org_id = p_org and f.id = p_id;
  v_d := v_t.datos;
  if v_t.fecha_retiro is null then
    return jsonb_build_object('error', 'Falta su fecha de retiro: se pone en su ficha de trabajador.', 'resultado', jsonb_build_object('nombre', v_t.nombre, 'documento', v_t.documento, 'ingreso', v_t.fecha_ingreso, 'liquido', 0));
  end if;
  v_k := app.trabajador_contrato_al(p_org, v_t.id, v_t.fecha_retiro);
  -- El mes del retiro entra al promedio solo si lo trabajó hasta el último día.
  v_p := app.planilla_promedio(p_org, v_t.id, date_trunc('month', v_t.fecha_retiro + 1)::date);
  v_prom := coalesce((v_d ->> 'promedio')::numeric, (v_p ->> 'promedio')::numeric);
  v_forzoso := (v_d ->> 'forzoso')::boolean;
  v_total := app.dias_360(v_t.fecha_ingreso, v_t.fecha_retiro);
  v_anios := v_total / 360;
  v_resto := v_total % 360;
  v_ini := greatest(date_trunc('year', v_t.fecha_retiro)::date, v_t.fecha_ingreso);
  v_dias := app.dias_360(v_ini, v_t.fecha_retiro);
  v_min_i := app.parametro_laboral_al(p_org, 'INDEMNIZACION_DIAS', v_t.fecha_retiro);
  v_min_a := app.parametro_laboral_al(p_org, 'AGUINALDO_DIAS', v_t.fecha_retiro);
  v_mes_d := app.parametro_laboral_al(p_org, 'DESAHUCIO_MESES', v_t.fecha_retiro);
  v_vac := coalesce((v_d ->> 'vacacion_dias')::numeric, 0);

  if v_d ->> 'motivo' is null or v_forzoso is null then
    v_error := 'Falta el motivo del retiro y si fue forzoso.';
  elsif v_min_i is null or v_min_a is null or v_forzoso and v_mes_d is null then
    v_error := 'Faltan parámetros: ' || concat_ws(', ', case when v_min_i is null then 'INDEMNIZACION_DIAS' end, case when v_min_a is null then 'AGUINALDO_DIAS' end,
                                                 case when v_forzoso and v_mes_d is null then 'DESAHUCIO_MESES' end) || '.';
  elsif v_prom is null then
    v_error := 'No hay tres meses completos aprobados antes del retiro: escribe el promedio y de dónde sale.';
  end if;
  if v_prom is not null then
    if v_total > v_min_i then
      v_ind := round(v_prom * v_anios, 2) + app.finiquito_parte(v_prom, v_resto, 360);
    else
      v_aviso := concat_ws(' ', v_aviso, format('Trabajó %s días: no llega al mínimo para la indemnización.', v_total));
    end if;
    if v_forzoso then
      v_des := round(v_prom * v_mes_d, 2);
    end if;
    if exists (select 1 from app.planilla_linea l join app.planilla p on p.org_id = l.org_id and p.id = l.planilla_id
               where l.org_id = p_org and l.trabajador_id = v_t.id and p.clase = 'aguinaldo' and p.estado = 'aprobada' and date_trunc('year', p.mes) = date_trunc('year', v_t.fecha_retiro)
                 and (l.resultado ->> 'liquido')::numeric > 0) then
      v_aviso := concat_ws(' ', v_aviso, 'Su aguinaldo de este año ya está en la planilla de aguinaldos.');
    elsif v_dias >= v_min_a then
      v_agu := app.finiquito_parte(v_prom, v_dias, 360);
    else
      v_aviso := concat_ws(' ', v_aviso, format('Trabajó %s días en el año: no llega al mínimo para el aguinaldo.', v_dias));
    end if;
  end if;
  v_pva := coalesce(app.finiquito_parte(v_prom, v_vac, 30), 0);
  select coalesce(sum((x ->> 'importe')::numeric), 0) into v_otros from jsonb_array_elements(coalesce(v_d -> 'otros', '[]')) x;
  select coalesce(sum((x ->> 'importe')::numeric), 0) into v_menos from jsonb_array_elements(coalesce(v_d -> 'descuentos', '[]')) x;
  v_suma := coalesce(v_ind, 0) + coalesce(v_des, 0) + coalesce(v_agu, 0) + v_pva + v_otros;
  if v_menos > v_suma then
    v_error := coalesce(v_error, 'Los descuentos superan los beneficios.');
  end if;
  return jsonb_build_object('error', v_error, 'aviso', v_aviso, 'persona_id', v_t.persona_id, 'resultado', jsonb_build_object(
    'nombre', v_t.nombre, 'documento', v_t.documento, 'cargo', v_k.cargo, 'haber_basico', v_k.haber_basico, 'ingreso', v_t.fecha_ingreso, 'retiro', v_t.fecha_retiro,
    'motivo', v_d ->> 'motivo', 'forzoso', v_forzoso, 'estado_civil', v_d ->> 'estado_civil', 'edad', v_d -> 'edad', 'domicilio', coalesce(v_d ->> 'domicilio', v_t.direccion), 'forma_pago', v_d ->> 'forma_pago',
    'anios', v_anios, 'meses', v_resto / 30, 'dias', v_resto % 30, 'planillas', case when v_d ? 'promedio' then '[]' else v_p -> 'meses' end, 'promedio', v_prom, 'promedio_motivo', v_d ->> 'promedio_motivo',
    'desahucio', v_des, 'indemnizacion', v_ind, 'aguinaldo', v_agu, 'aguinaldo_dias', v_dias, 'vacacion', v_pva, 'vacacion_dias', v_vac,
    'otros', coalesce(v_d -> 'otros', '[]'), 'beneficios', v_suma, 'total_descuentos', v_menos, 'liquido', v_suma - v_menos,
    'descuentos', (select coalesce(jsonb_agg(x || jsonb_build_object('deuda', (select o.codigo from app.obligacion o where o.org_id = p_org and o.id = (x ->> 'obligacion_id')::uuid)) order by n), '[]')
                   from jsonb_array_elements(coalesce(v_d -> 'descuentos', '[]')) with ordinality y (x, n))));
end $$;

-- Lo que va al Debe, por rubro, y los descuentos sin deuda: con esto se ve qué cuenta falta y se arma el asiento.
create function app.finiquito_rubros(p_r jsonb) returns table (lado text, rubro text, nombre text, importe numeric) language sql immutable set search_path = '' as $$
  select * from (values ('debe', 'indemnizacion', 'indemnizaciones', (p_r ->> 'indemnizacion')::numeric), ('debe', 'desahucio', 'desahucios', (p_r ->> 'desahucio')::numeric),
    ('debe', 'aguinaldo', 'aguinaldos', (p_r ->> 'aguinaldo')::numeric), ('debe', 'vacacion', 'vacaciones pagadas', (p_r ->> 'vacacion')::numeric),
    ('debe', 'finiquito_otros', 'otros pagos del finiquito', (select sum((x ->> 'importe')::numeric) from jsonb_array_elements(p_r -> 'otros') x)),
    ('haber', 'finiquito_descuentos', 'otros descuentos del finiquito', (select sum((x ->> 'importe')::numeric) from jsonb_array_elements(p_r -> 'descuentos') x where not x ? 'obligacion_id'))) v (lado, rubro, nombre, importe)
  where v.importe > 0
$$;

create function app.finiquito_sin_cuenta(p_org uuid, p_r jsonb) returns text language sql stable set search_path = '' as $$
  select string_agg(u.nombre, ', ' order by u.nombre) from (
    select r.rubro, r.nombre from app.finiquito_rubros(p_r) r
    union all select 'beneficios', 'beneficios por pagar' where (p_r ->> 'liquido')::numeric > 0) u
  where not exists (select 1 from app.planilla_cuenta c where c.org_id = p_org and c.rubro = u.rubro)
$$;
revoke all on function app.finiquito_parte(numeric, numeric, int), app.finiquito_calculo(uuid, uuid), app.finiquito_rubros(jsonb), app.finiquito_sin_cuenta(uuid, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------- borrador
create function public.abrir_finiquito(p_trabajador uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  if not exists (select 1 from app.trabajador t where t.org_id = v_org and t.id = p_trabajador and t.fecha_retiro is not null) then
    raise exception 'El finiquito es de un trabajador con fecha de retiro.' using errcode = 'P0001';
  end if;
  select f.id into v_id from app.finiquito f where f.org_id = v_org and f.trabajador_id = p_trabajador and f.estado <> 'anulado';
  if v_id is null then
    insert into app.finiquito (org_id, trabajador_id) values (v_org, p_trabajador) returning id into v_id;
  end if;
  return v_id;
end $$;

create function public.guardar_finiquito(p_id uuid, p_datos jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_f app.finiquito;
  v_persona uuid;
  v_out jsonb;
  v_lista jsonb;
  v_x jsonb;
  v_k text;
  v_imp numeric;
  v_prom numeric;
  v_vac numeric;
  v_edad numeric;
  v_deuda uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  select * into v_f from app.finiquito f where f.org_id = v_org and f.id = p_id;
  if not found then
    raise exception 'el finiquito no existe' using errcode = 'P0002';
  end if;
  if v_f.estado <> 'borrador' then
    raise exception 'Este finiquito ya no se puede cambiar: está %.', v_f.estado using errcode = 'P0001', hint = 'recargar';
  end if;
  if jsonb_typeof(p_datos) is distinct from 'object' then
    raise exception 'los datos del finiquito son un objeto' using errcode = 'P0001';
  end if;
  perform app.obl_claves(p_datos, array['motivo', 'forzoso', 'estado_civil', 'edad', 'domicilio', 'forma_pago', 'promedio', 'promedio_motivo', 'vacacion_dias', 'otros', 'descuentos'], 'el finiquito');
  if jsonb_typeof(p_datos -> 'forzoso') is distinct from 'boolean' then
    raise exception 'indica si el retiro fue forzoso' using errcode = 'P0001';
  end if;
  v_prom := app.num_json(p_datos -> 'promedio', 'promedio', 2);
  v_vac := app.num_json(p_datos -> 'vacacion_dias', 'días de vacación', 1);
  v_edad := app.num_json(p_datos -> 'edad', 'edad', 0);
  if v_prom = 0 or v_prom > 1000000 then
    raise exception 'el promedio debe ser mayor que cero' using errcode = 'P0001';
  end if;
  if v_vac > 360 then
    raise exception 'los días de vacación van hasta 360' using errcode = 'P0001';
  end if;
  if v_edad not between 14 and 100 then
    raise exception 'revisa la edad' using errcode = 'P0001';
  end if;
  v_out := jsonb_strip_nulls(jsonb_build_object('motivo', app.obl_texto(p_datos -> 'motivo', 'el motivo del retiro', 100, true), 'forzoso', p_datos -> 'forzoso',
    'estado_civil', app.obl_texto(p_datos -> 'estado_civil', 'el estado civil', 30, false), 'edad', v_edad, 'domicilio', app.obl_texto(p_datos -> 'domicilio', 'el domicilio', 200, false),
    'forma_pago', app.obl_texto(p_datos -> 'forma_pago', 'la forma de pago', 100, false), 'promedio', v_prom,
    'promedio_motivo', case when v_prom is not null then app.obl_texto(p_datos -> 'promedio_motivo', 'de dónde sale el promedio', 200, true) end, 'vacacion_dias', nullif(v_vac, 0)));
  select t.persona_id into v_persona from app.trabajador t where t.org_id = v_org and t.id = v_f.trabajador_id;
  foreach v_k in array array['otros', 'descuentos'] loop
    if jsonb_typeof(coalesce(p_datos -> v_k, '[]')) <> 'array' or jsonb_array_length(coalesce(p_datos -> v_k, '[]')) > 6 then
      raise exception 'los % son una lista de hasta 6', v_k using errcode = 'P0001';
    end if;
    v_lista := '[]'::jsonb;
    for v_x in select value from jsonb_array_elements(coalesce(p_datos -> v_k, '[]')) loop
      perform app.obl_claves(v_x, case v_k when 'otros' then array['nombre', 'importe'] else array['nombre', 'importe', 'obligacion_id'] end, 'cada importe');
      v_imp := app.num_json(v_x -> 'importe', 'importe', 2);
      if v_imp is null or v_imp <= 0 or v_imp > 1000000 then
        raise exception 'cada importe debe ser mayor que cero' using errcode = 'P0001';
      end if;
      v_deuda := app.obl_uuid(v_x -> 'obligacion_id', 'obligacion_id', false);
      if v_deuda is not null and (not exists (select 1 from app.obligacion d where d.org_id = v_org and d.id = v_deuda and d.persona_id = v_persona and d.tipo = 'cobrar' and d.moneda = 'BOB')
                                  or exists (select 1 from app.deuda_hojas h where h.org_id = v_org and h.obligacion_id = v_deuda)) then
        raise exception 'se descuenta una deuda en bolivianos de la misma persona, que no sea de hojas' using errcode = 'P0001';
      end if;
      if exists (select 1 from jsonb_array_elements(v_lista) y where y ->> 'obligacion_id' = v_deuda::text) then
        raise exception 'la misma deuda está dos veces' using errcode = 'P0001';
      end if;
      v_lista := v_lista || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('nombre', app.obl_texto(v_x -> 'nombre', 'el detalle', 80, true), 'importe', v_imp, 'obligacion_id', v_deuda)));
    end loop;
    v_out := v_out || jsonb_build_object(v_k, v_lista);
  end loop;
  update app.finiquito f set datos = v_out where f.org_id = v_org and f.id = p_id;
end $$;

-- ---------------------------------------------------------------- consulta
create function public.finiquitos() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return jsonb_build_object(
    'lista', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'nombre', coalesce(f.resultado ->> 'nombre', p.nombre), 'retiro', coalesce((f.resultado ->> 'retiro')::date, t.fecha_retiro), 'estado', f.estado,
        'total', f.total, 'anulado_motivo', f.anulado_motivo, 'por_pagar', case when f.estado = 'aprobado' then coalesce((select s.bs from app.obligacion_saldo(v_org, f.obligacion_id) s), 0) end) order by f.created_at desc), '[]')
      from app.finiquito f join app.trabajador t on t.org_id = f.org_id and t.id = f.trabajador_id join app.persona p on p.org_id = t.org_id and p.id = t.persona_id where f.org_id = v_org),
    'pendientes', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'nombre', p.nombre, 'retiro', t.fecha_retiro) order by t.fecha_retiro desc, p.nombre), '[]')
      from app.trabajador t join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
      where t.org_id = v_org and t.fecha_retiro is not null and not exists (select 1 from app.finiquito f where f.org_id = v_org and f.trabajador_id = t.id and f.estado <> 'anulado')));
end $$;

create function public.finiquito_ver(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_f app.finiquito;
  v_c jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_f from app.finiquito f where f.org_id = v_org and f.id = p_id;
  if not found then
    return null;
  end if;
  v_c := case when v_f.resultado is null then app.finiquito_calculo(v_org, p_id) else jsonb_build_object('resultado', v_f.resultado) end;
  return jsonb_build_object('id', v_f.id, 'estado', v_f.estado, 'datos', v_f.datos, 'resultado', v_c -> 'resultado', 'error', v_c ->> 'error', 'aviso', v_c ->> 'aviso',
    'fecha', v_f.fecha, 'asiento_id', v_f.asiento_id, 'asiento_numero', (select a.numero from app.asiento a where a.org_id = v_org and a.id = v_f.asiento_id),
    'aprobado_por', (select u.email from auth.users u where u.id = v_f.aprobado_por), 'anulado_motivo', v_f.anulado_motivo, 'encabezado', (select o.boleta_encabezado from app.org o where o.id = v_org),
    'obligacion_id', v_f.obligacion_id, 'por_pagar', (select s.bs from app.obligacion_saldo(v_org, v_f.obligacion_id) s where v_f.obligacion_id is not null),
    'sin_cuenta', case when v_f.estado = 'borrador' and v_c ->> 'error' is null then app.finiquito_sin_cuenta(v_org, v_c -> 'resultado') end,
    'deudas', case when v_f.estado = 'borrador' then (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'codigo', d.codigo, 'descripcion', d.descripcion, 'saldo', r.saldo) order by d.codigo), '[]')
        from app.trabajador t join app.obligacion d on d.org_id = t.org_id and d.persona_id = t.persona_id cross join lateral app.obligacion_resumen(v_org, array[d.id]) r
        where t.org_id = v_org and t.id = v_f.trabajador_id and d.tipo = 'cobrar' and d.moneda = 'BOB' and r.saldo > 0 and not r.anulada
          and not exists (select 1 from app.deuda_hojas h where h.org_id = v_org and h.obligacion_id = d.id)) end);
end $$;

-- ---------------------------------------------------------------- aprobar y anular
-- La fecha del asiento va entre el retiro y hoy: normalmente la del retiro; otra si ese mes ya está cerrado.
create function public.aprobar_finiquito(p_id uuid, p_total numeric, p_fecha date) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_f app.finiquito;
  v_c jsonb;
  v_r jsonb;
  v_x jsonb;
  v_persona uuid;
  v_que text;
  v_txt text;
  v_lin jsonb;
  v_debe jsonb;
  v_haber jsonb := '[]'::jsonb;
  v_movs jsonb := '[]'::jsonb;
  v_deuda uuid;
  v_asi uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  select * into v_f from app.finiquito f where f.org_id = v_org and f.id = p_id;
  if not found then
    raise exception 'el finiquito no existe' using errcode = 'P0002';
  end if;
  if v_f.estado <> 'borrador' then
    raise exception 'Este finiquito ya está %.', v_f.estado using errcode = 'P0001', hint = 'recargar';
  end if;
  v_c := app.finiquito_calculo(v_org, p_id);
  v_r := v_c -> 'resultado';
  if v_c ->> 'error' is not null then
    raise exception '%', v_c ->> 'error' using errcode = 'P0001', hint = 'recargar';
  end if;
  if p_fecha is null or not p_fecha between (v_r ->> 'retiro')::date and app.hoy(v_org) then
    raise exception 'La fecha del asiento va entre el retiro (%) y hoy.', to_char((v_r ->> 'retiro')::date, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, p_fecha);
  if (v_r ->> 'beneficios')::numeric = 0 then
    raise exception 'El finiquito no tiene nada que pagar.' using errcode = 'P0001';
  end if;
  if (v_r ->> 'liquido')::numeric is distinct from p_total then
    raise exception 'El cálculo cambió desde que abriste la página: recárgala y revisa los importes.' using errcode = 'P0001', hint = 'recargar';
  end if;
  v_txt := app.finiquito_sin_cuenta(v_org, v_r);
  if v_txt is not null then
    raise exception 'Falta elegir la cuenta de: %. Se eligen en Configuración, Planillas.', v_txt using errcode = 'P0001';
  end if;
  v_persona := (v_c ->> 'persona_id')::uuid;
  v_que := 'Finiquito, retiro del ' || to_char((v_r ->> 'retiro')::date, 'DD/MM/YYYY');

  perform 1 from app.obligacion d where d.org_id = v_org and d.id in (select (x ->> 'obligacion_id')::uuid from jsonb_array_elements(v_r -> 'descuentos') x) order by d.id for update;
  for v_x in select value from jsonb_array_elements(v_r -> 'descuentos') where value ? 'obligacion_id' loop
    v_haber := v_haber || jsonb_build_array(app.planilla_descuento(v_org, v_persona, (v_x ->> 'obligacion_id')::uuid, (v_x ->> 'importe')::numeric, p_fecha, v_r ->> 'nombre'));
    v_movs := v_movs || jsonb_build_array(jsonb_build_object('id', v_x -> 'obligacion_id', 'clase', 'aplicacion', 'importe', v_x -> 'importe'));
  end loop;
  if (v_r ->> 'liquido')::numeric > 0 then
    v_lin := app.planilla_deuda(v_org, v_persona, (select c.cuenta_codigo from app.planilla_cuenta c where c.org_id = v_org and c.rubro = 'beneficios'), (v_r ->> 'liquido')::numeric, p_fecha, v_que);
    v_deuda := (v_lin ->> 'obligacion_id')::uuid;
    v_haber := v_haber || jsonb_build_array(v_lin);
    v_movs := v_movs || jsonb_build_array(jsonb_build_object('id', v_deuda, 'clase', 'origen', 'importe', v_r -> 'liquido'));
  end if;
  with s as (select r.lado, c.cuenta_codigo, c.fondo, sum(r.importe) as importe from app.finiquito_rubros(v_r) r join app.planilla_cuenta c on c.org_id = v_org and c.rubro = r.rubro group by 1, 2, 3)
  select coalesce(jsonb_agg(app.obl_contrapartida(v_org, s.cuenta_codigo, s.fondo, p_fecha) || jsonb_build_object(s.lado, s.importe) order by s.cuenta_codigo) filter (where s.lado = 'debe'), '[]'),
         v_haber || coalesce(jsonb_agg(app.obl_contrapartida(v_org, s.cuenta_codigo, s.fondo, p_fecha) || jsonb_build_object(s.lado, s.importe) order by s.cuenta_codigo) filter (where s.lado = 'haber'), '[]')
  into v_debe, v_haber from s;
  v_asi := app.crear_asiento(p_fecha, 'ajuste', v_que, v_debe || v_haber);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  select v_org, (m ->> 'id')::uuid, m ->> 'clase', v_asi, (m ->> 'importe')::numeric, 'finiquito:' || p_id || ':' || (m ->> 'id'), md5(m::text) from jsonb_array_elements(v_movs) m;
  update app.finiquito f set estado = 'aprobado', resultado = v_r, fecha = p_fecha, total = (v_r ->> 'liquido')::numeric, asiento_id = v_asi, obligacion_id = v_deuda, aprobado_por = auth.uid()
  where f.org_id = v_org and f.id = p_id;
  return jsonb_build_object('asiento_id', v_asi, 'numero', (select a.numero from app.asiento a where a.org_id = v_org and a.id = v_asi), 'fecha', p_fecha);
end $$;

create function public.anular_finiquito(p_id uuid, p_motivo text) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_f app.finiquito;
  v_rev uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  perform app.planilla_candado(v_org);
  select * into v_f from app.finiquito f where f.org_id = v_org and f.id = p_id;
  if not found then
    raise exception 'el finiquito no existe' using errcode = 'P0002';
  end if;
  if v_f.estado = 'anulado' then
    raise exception 'Este finiquito ya está anulado.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_f.asiento_id is not null then
    perform app.exigir_periodo_abierto(v_org, v_f.fecha);
    perform 1 from app.obligacion d where d.org_id = v_org and d.id in (select m.obligacion_id from app.obligacion_movimiento m where m.org_id = v_org and m.asiento_id = v_f.asiento_id)
    order by d.id for update;
    perform app.planilla_sin_pagos(v_org, array[v_f.obligacion_id]);
    v_rev := app.revertir_asiento(v_f.asiento_id, v_f.fecha, 'Anulación: ' || v_motivo);
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.finiquito f set estado = 'anulado', anulado_motivo = v_motivo, anulacion_id = v_rev where f.org_id = v_org and f.id = p_id;
end $$;

revoke all on function public.abrir_finiquito(uuid), public.guardar_finiquito(uuid, jsonb), public.finiquitos(), public.finiquito_ver(uuid), public.aprobar_finiquito(uuid, numeric, date),
  public.anular_finiquito(uuid, text) from public, anon;
grant execute on function public.abrir_finiquito(uuid), public.guardar_finiquito(uuid, jsonb), public.finiquitos(), public.finiquito_ver(uuid), public.aprobar_finiquito(uuid, numeric, date),
  public.anular_finiquito(uuid, text) to authenticated;

-- ---------------------------------------------------------------- lo que ya existía
do $$
declare
  v_def text;
begin
  create or replace function pg_temp.parchar(p_def text, p_antes text, p_despues text) returns text language plpgsql as $f$
  begin
    if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> 1 then
      raise exception 'cambió una función que el finiquito ajusta: revisar esta migración (%)', left(p_antes, 60);
    end if;
    return replace(p_def, p_antes, p_despues);
  end $f$;
  v_def := pg_get_functiondef('public.anular_asiento_obligacion(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '  if v_a.tipo <> ''ajuste'' then', '  if exists (select 1 from app.finiquito f where f.org_id = v_org and f.asiento_id = p_asiento_id) then
    raise exception ''Este asiento es de un finiquito: se anula en Contabilidad, Planillas.'' using errcode = ''P0001'';
  end if;
  if v_a.tipo <> ''ajuste'' then');
  execute v_def;
  v_def := pg_get_functiondef('app.bitacora_ocultas(app.rol)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '''planilla_linea''', '''planilla_linea'', ''finiquito''');
  execute v_def;
end $$;
