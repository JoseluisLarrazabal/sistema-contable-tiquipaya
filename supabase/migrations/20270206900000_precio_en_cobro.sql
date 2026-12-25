-- Precio cambiado en la ventanilla (CTO, 25-dic-2026): Cobrar sigue proponiendo la tarifa, pero quien cobra puede escribir otro precio para ese
-- cobro. La tarifa no cambia. La línea guarda la tarifa que regía, el reparto por fondo se ajusta en proporción y la glosa dice los dos precios.
alter table app.operacion_linea add column precio_tarifa numeric(18, 2)
  constraint operacion_linea_precio_tarifa_check check (precio_tarifa is null or (precio_tarifa > 0 and precio > 0 and precio <> precio_tarifa));
comment on column app.operacion_linea.precio_tarifa is 'La tarifa que regía cuando se cobró otro precio; nulo si se cobró la tarifa';

-- El reparto por unidad de la tarifa llevado al precio cobrado, en proporción y al centavo: los centavos que sobran van a los restos mayores
-- (a igualdad, por código de fondo). Un fondo al que no le toca ni un centavo no lleva línea.
create function app.reparto_a_precio(p_rep jsonb, p_precio numeric) returns jsonb
language sql immutable set search_path = '' as $$
  with x as (select r.fondo, p_precio * r.importe / sum(r.importe) over () as exacto from jsonb_to_recordset(p_rep) r (fondo text, importe numeric)),
  b as (select x.fondo, trunc(x.exacto, 2) as base, x.exacto - trunc(x.exacto, 2) as resto from x),
  c as (select b.fondo, b.base + case when row_number() over (order by b.resto desc, b.fondo) <= (p_precio - sum(b.base) over ()) * 100 then 0.01 else 0 end as importe from b)
  select jsonb_agg(jsonb_build_object('fondo', c.fondo, 'importe', c.importe) order by c.fondo) from c where c.importe > 0
$$;
revoke all on function app.reparto_a_precio(jsonb, numeric) from public, anon, authenticated;

create function pg_temp.parche_precio(p_def text, p_antes text, p_despues text) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception 'la función cambió: revisar la migración del precio en el cobro (%)', left(p_antes, 80);
  end if;
  return replace(p_def, p_antes, p_despues);
end $$;

do $mig$
declare
  d text;
begin
  -- El asiento: la regla se comprueba contra la tarifa, como siempre, y después se lleva al precio cobrado.
  d := pg_get_functiondef('app.generar_asiento(app.operacion)'::regprocedure);
  d := pg_temp.parche_precio(d, 'v_rl, v_ol.cantidad, v_ol.importe, p_o.fecha, v_ol.fecha_precio);',
    'v_rl, v_ol.cantidad, coalesce(v_ol.precio_tarifa * v_ol.cantidad, v_ol.importe), p_o.fecha, v_ol.fecha_precio);
        if v_ol.precio_tarifa is not null then
          v_rep := app.reparto_a_precio(v_rep, v_ol.precio);
        end if;');
  execute d;

  d := pg_get_functiondef('app.glosa_operacion(app.operacion)'::regprocedure);
  d := pg_temp.parche_precio(d, $a$|| coalesce(', placa ' || v_placa, '')$a$,
    $b$|| coalesce(', placa ' || v_placa, '')
    || coalesce((select ', precio cambiado a Bs ' || replace(l.precio::text, '.', ',') || ' (tarifa Bs ' || replace(l.precio_tarifa::text, '.', ',') || ')'
                 from app.operacion_linea l where l.org_id = v_org and l.operacion_id = p_o.id and l.precio_tarifa is not null order by l.n limit 1), '')$b$);
  execute d;

  -- La línea con otro precio trae la tarifa que vio app.cobrar: si ya no es la vigente, se rechaza.
  d := pg_get_functiondef('app.registrar_operacion(jsonb, boolean)'::regprocedure);
  d := pg_temp.parche_precio(d, $a$'costo_unitario', 'fondo', 'semana', 'gestion'];$a$, $b$'costo_unitario', 'fondo', 'semana', 'gestion', 'tarifa'];$b$);
  d := pg_temp.parche_precio(d, $a$'gestion', (v_l ->> 'gestion')::int);$a$, $b$'gestion', (v_l ->> 'gestion')::int, 'tarifa', app.num_json(v_l -> 'tarifa', 'tarifa', 2));$b$);
  d := pg_temp.parche_precio(d, $a$      if ((v_l ->> 'precio') is not null and (v_l ->> 'precio')::numeric <> v_prec)$a$,
    $b$      if v_l ->> 'tarifa' is not null then
        if (v_l ->> 'tarifa')::numeric <> v_prec then
          raise exception 'la tarifa del concepto % cambió: ahora es Bs %', v_cod, v_prec using errcode = 'P0001';
        end if;
        if (v_l ->> 'precio')::numeric is distinct from v_prec then
          v_l := v_l || jsonb_build_object('precio_tarifa', v_prec);
          v_prec := (v_l ->> 'precio')::numeric;
        end if;
      end if;
      if ((v_l ->> 'precio') is not null and (v_l ->> 'precio')::numeric <> v_prec)$b$);
  d := pg_temp.parche_precio(d, $a$costo_unitario, centro_costo_id, semana, gestion)
  select v_org$a$, $b$costo_unitario, centro_costo_id, semana, gestion, precio_tarifa)
  select v_org$b$);
  d := pg_temp.parche_precio(d, $a$coalesce(f.id, app.fondo_de(v_org, k.id, v_fecha)), x.semana, x.gestion$a$, $b$coalesce(f.id, app.fondo_de(v_org, k.id, v_fecha)), x.semana, x.gestion, x.precio_tarifa$b$);
  d := pg_temp.parche_precio(d, $a$fondo text, semana int, gestion int)$a$, $b$fondo text, semana int, gestion int, precio_tarifa numeric)$b$);
  execute d;

  d := pg_get_functiondef('app.operacion_hija_validar()'::regprocedure);
  d := pg_temp.parche_precio(d, 'if new.precio is distinct from v_precio then',
    'if coalesce(new.precio_tarifa, new.precio) is distinct from v_precio
           or (new.precio_tarifa is not null and coalesce(v_k.uso, '''') not in (''hoja'', ''nivelacion'', ''frecuencia_semanal'', ''frecuencia_anual'', ''frecuencia_camioneta'')) then');
  execute d;

  -- La ventanilla. p_precio nulo: la tarifa. Cambia la firma, así que la versión anterior se quita.
  d := pg_get_functiondef('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)'::regprocedure);
  d := pg_temp.parche_precio(d, 'p_atrasadas integer DEFAULT 0)', 'p_atrasadas integer DEFAULT 0, p_precio numeric DEFAULT NULL)');
  d := pg_temp.parche_precio(d, '  v_patr numeric;', '  v_patr numeric;
  v_tarifa numeric;  -- la vigente, cuando se cobra otro precio
  v_tatr numeric;');
  d := pg_temp.parche_precio(d, '  -- 0) Clave del grupo:', $b$  if p_precio is not null then
    if v_rol = 'VEN' then
      raise exception 'tu rol no está habilitado para cambiar el precio' using errcode = '42501';
    end if;
    -- Los límites del recibo impreso. NaN e infinito quedan fuera del rango.
    if not (p_precio between 0.10 and 999999.99) or p_precio <> round(p_precio, 2) then
      raise exception 'el precio va de 0,10 a 999.999,99, con hasta 2 decimales' using errcode = 'P0001';
    end if;
    if p_total_esperado - coalesce(p_ahorro, 0) > 999999.99 then
      raise exception 'el cobro no puede pasar de Bs 999.999,99: revisa el precio' using errcode = 'P0001';
    end if;
  end if;

  -- 0) Clave del grupo:$b$);
  d := pg_temp.parche_precio(d, '  -- 4b) vehículo y titular.', '  v_tarifa := v_precio;
  v_tatr := v_patr;
  if p_precio is not null then
    v_precio := p_precio;
    v_patr := case when v_np > 0 then p_precio end;
  end if;

  -- 4b) vehículo y titular.');
  d := pg_temp.parche_precio(d, 'p_gestion, v_precio * v_cant, v_cant);', $b$p_gestion, v_tarifa * v_cant, v_cant);
    if v_deuda.id is not null and v_precio <> v_tarifa then
      raise exception 'la gestión % ya está registrada como deuda (%): se cobra completa, Bs %', p_gestion, v_deuda.codigo, v_tarifa * v_cant using errcode = 'P0001';
    end if;$b$);
  d := pg_temp.parche_precio(d, $a$'gestion', case when v_k <> v_junto or v_junto = 1 then v_gs[v_k] end))), false);$a$,
    $b$'gestion', case when v_k <> v_junto or v_junto = 1 then v_gs[v_k] end)
        || case when p_precio is null then '{}'::jsonb
                else jsonb_build_object('precio', p_precio, 'tarifa', case when v_k = v_junto and v_np > 0 then v_tatr else v_tarifa end) end)), false);$b$);
  execute d;

  -- El recibo del talonario también pudo cobrarse a otro precio.
  d := pg_get_functiondef('public.registrar_contingencia(date, uuid, text, text, jsonb)'::regprocedure);
  d := pg_temp.parche_precio(d, $a$(p_args ->> 'p_atrasadas')::int)$a$, $b$(p_args ->> 'p_atrasadas')::int, (p_args ->> 'p_precio')::numeric)$b$);
  d := pg_temp.parche_precio(d, $a$jsonb_array_elements_text(p_args -> 'p_lunes') x),
      (p_args ->> 'p_total_esperado')::numeric)$a$, $b$jsonb_array_elements_text(p_args -> 'p_lunes') x),
      (p_args ->> 'p_total_esperado')::numeric, (p_args ->> 'p_precio')::numeric)$b$);
  d := pg_temp.parche_precio(d, $a$public.cobrar_frecuencia_anual(v_clave, (p_args ->> 'p_vehiculo')::uuid, (p_args ->> 'p_gestion')::int, (p_args ->> 'p_total_esperado')::numeric$a$,
    $b$public.cobrar_frecuencia_anual(v_clave, (p_args ->> 'p_vehiculo')::uuid, (p_args ->> 'p_gestion')::int, (p_args ->> 'p_total_esperado')::numeric, (p_args ->> 'p_precio')::numeric$b$);
  d := pg_temp.parche_precio(d, $a$public.nivelar_hojas(v_clave, (p_args ->> 'p_vehiculo')::uuid, (p_args ->> 'p_gestion')::int, (p_args ->> 'p_total_esperado')::numeric$a$,
    $b$public.nivelar_hojas(v_clave, (p_args ->> 'p_vehiculo')::uuid, (p_args ->> 'p_gestion')::int, (p_args ->> 'p_total_esperado')::numeric, (p_args ->> 'p_precio')::numeric$b$);
  execute d;
end $mig$;
drop function pg_temp.parche_precio(text, text, text);
drop function app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer);
revoke all on function app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer, numeric) from public, anon, authenticated;

drop function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int);
create function public.cobrar_hojas(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_ahorro numeric, p_total_esperado numeric, p_atrasadas int default 0, p_precio numeric default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN');
  return app.cobrar('hoja', p_clave, p_vehiculo, p_lunes, null, p_ahorro, p_total_esperado, p_atrasadas, p_precio);
end $$;
drop function public.cobrar_frecuencias(uuid, uuid, date[], numeric);
create function public.cobrar_frecuencias(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_total_esperado numeric, p_precio numeric default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('frecuencia_semanal', p_clave, p_vehiculo, p_lunes, null, null, p_total_esperado, p_precio => p_precio);
end $$;
drop function public.cobrar_frecuencia_anual(uuid, uuid, int, numeric);
create function public.cobrar_frecuencia_anual(p_clave uuid, p_vehiculo uuid, p_gestion int, p_total_esperado numeric, p_precio numeric default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('frecuencia_anual', p_clave, p_vehiculo, null, p_gestion, null, p_total_esperado, p_precio => p_precio);
end $$;
drop function public.nivelar_hojas(uuid, uuid, int, numeric);
create function public.nivelar_hojas(p_clave uuid, p_vehiculo uuid, p_gestion int, p_total_esperado numeric, p_precio numeric default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('nivelacion', p_clave, p_vehiculo, null, p_gestion, null, p_total_esperado, p_precio => p_precio);
end $$;
revoke all on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int, numeric), public.cobrar_frecuencias(uuid, uuid, date[], numeric, numeric),
  public.cobrar_frecuencia_anual(uuid, uuid, int, numeric, numeric), public.nivelar_hojas(uuid, uuid, int, numeric, numeric) from public, anon;
grant execute on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int, numeric), public.cobrar_frecuencias(uuid, uuid, date[], numeric, numeric),
  public.cobrar_frecuencia_anual(uuid, uuid, int, numeric, numeric), public.nivelar_hojas(uuid, uuid, int, numeric, numeric) to authenticated;
