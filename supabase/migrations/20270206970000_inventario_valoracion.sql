-- INV-04: corregir cuánto valen las unidades cuando la cantidad está bien (costo mal cargado, pérdida de valor). Es otro caso de
-- ajustar_existencia: llega «valen» (el valor total que se veía en pantalla) y «valor» pasa a ser el total correcto.
alter table app.inventario_movimiento drop constraint inventario_movimiento_clase_check, drop constraint inventario_movimiento_cantidad_check;
alter table app.inventario_movimiento
  add constraint inventario_movimiento_clase_check check (clase in ('inicial', 'compra', 'venta', 'ajuste', 'valoracion', 'anulacion')),
  -- Sin unidades solo se mueve el valor: la valoración y su anulación.
  add constraint inventario_movimiento_cantidad_check check (case clase when 'valoracion' then cantidad = 0 and valor <> 0
    when 'anulacion' then cantidad <> 0 or valor <> 0 else cantidad <> 0 end);

create or replace function public.ajustar_existencia(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_huella text := md5(p_datos::text);
  v_res jsonb;
  v_contadas numeric;
  v_quedan numeric;
  v_valen numeric; -- solo al corregir el valor
  v_valor numeric;
  v_cambio numeric; -- lo que se mueve en el inventario, con su signo
  v_motivo text;
  v_respaldo text;
  v_nombre text;
  v_e app.existencia;
  v_dif int;
  v_contra jsonb;
  v_asi uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.obl_claves(p_datos, array['articulo', 'contadas', 'quedan', 'valen', 'valor', 'cuenta', 'fondo', 'motivo', 'respaldo'], 'el ajuste');
  v_contadas := app.num_json(p_datos -> 'contadas', 'unidades contadas', 0);
  v_quedan := app.num_json(p_datos -> 'quedan', 'quedan', 0);
  if v_contadas is null or v_contadas not between 0 and 1000000 or v_quedan is null then
    raise exception 'escribe cuántas unidades contaste' using errcode = 'P0001';
  end if;
  v_valen := app.num_json(p_datos -> 'valen', 'el valor actual', 2);
  v_valor := app.num_json(p_datos -> 'valor', 'valor', 2);
  if v_valor <= 0 or v_valor > 999999999.99 then
    raise exception 'el valor debe ser mayor que cero' using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo', 200, true);
  v_respaldo := app.obl_texto(p_datos -> 'respaldo', 'el respaldo', 200, true);
  v_res := app.inventario_repetida(v_org, 'ajuste', p_clave, v_huella);
  if v_res is not null then
    return v_res;
  end if;
  perform app.bloquear_plan_compartido(v_org);
  v_hoy := app.hoy(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select k.nombre into v_nombre from app.existencia e join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  where e.org_id = v_org and k.codigo = p_datos ->> 'articulo';
  if not found then
    raise exception 'artículo % no encontrado', p_datos ->> 'articulo' using errcode = 'P0002';
  end if;
  select e.* into v_e from app.existencia e join app.concepto k on k.org_id = e.org_id and k.id = e.concepto_id
  where e.org_id = v_org and k.codigo = p_datos ->> 'articulo' for update of e;
  if v_e.cantidad <> v_quedan then
    raise exception 'mientras contabas cambió la existencia de %: ahora quedan %. Revisa el conteo', v_nombre, v_e.cantidad using errcode = 'P0001', hint = 'recargar';
  end if;
  v_dif := v_contadas::int - v_e.cantidad;

  if v_valen is not null then
    if v_dif <> 0 then
      raise exception 'al corregir el valor las unidades no cambian' using errcode = 'P0001';
    end if;
    if v_e.cantidad = 0 then
      raise exception 'no queda ninguna unidad de %: no hay nada que valorar', v_nombre using errcode = 'P0001';
    end if;
    if v_e.valor <> v_valen then
      raise exception 'mientras revisabas cambió el valor de %: ahora valen Bs %. Revisa el valor', v_nombre, v_e.valor using errcode = 'P0001', hint = 'recargar';
    end if;
    if v_valor is null then
      raise exception 'escribe cuánto valen en total' using errcode = 'P0001';
    end if;
    v_cambio := v_valor - v_e.valor;
    if v_cambio = 0 then
      raise exception 'ese es el valor que ya tienen: no hay nada que ajustar' using errcode = 'P0001';
    end if;
  else
    if v_dif = 0 then
      raise exception 'el conteo coincide con el sistema: no hay nada que ajustar' using errcode = 'P0001';
    end if;
    -- Lo que falta sale a su costo promedio, como una venta. Lo que sobra entra al mismo promedio; si no quedaba ninguna, hay que decir cuánto vale.
    if v_dif < 0 or v_e.valor > 0 then
      if v_valor is not null then
        raise exception 'el valor lo calcula el sistema con el costo promedio' using errcode = 'P0001';
      end if;
      v_valor := round(v_e.valor * abs(v_dif) / v_e.cantidad, 2);
      if v_valor = 0 then
        raise exception 'el costo de esas unidades es menor que un centavo: no hay importe que asentar. Corrige antes el valor y vuelve a contar' using errcode = 'P0001';
      end if;
    elsif v_valor is null then
      raise exception 'no quedaba ninguna unidad con valor: escribe cuánto valen las que encontraste' using errcode = 'P0001';
    end if;
    v_cambio := case when v_dif < 0 then -v_valor else v_valor end;
  end if;

  v_contra := app.obl_contrapartida(v_org, app.obl_texto(p_datos -> 'cuenta', 'la cuenta', 20, true),
                                    app.obl_texto(p_datos -> 'fondo', 'el fondo', 50, false), v_hoy);
  v_asi := app.crear_asiento(v_hoy, 'ajuste',
    left('Ajuste de inventario, ' || case when v_dif < 0 then 'faltan ' || -v_dif when v_dif > 0 then 'sobran ' || v_dif
           else case when v_cambio < 0 then 'baja' else 'sube' end || ' el valor de ' || v_e.cantidad end
         || ' de ' || v_nombre || ': ' || v_motivo || ', respaldo ' || v_respaldo, 500),
    case when v_cambio < 0 then jsonb_build_array(v_contra || jsonb_build_object('debe', -v_cambio), jsonb_build_object('cuenta', v_e.cuenta_codigo, 'haber', -v_cambio))
         else jsonb_build_array(jsonb_build_object('cuenta', v_e.cuenta_codigo, 'debe', v_cambio), v_contra || jsonb_build_object('haber', v_cambio)) end);
  perform app.inventario_mover(v_e, case when v_valen is null then 'ajuste' else 'valoracion' end, v_dif, v_cambio, null, null, v_asi);
  insert into app.inventario_envio (org_id, clave, huella, asiento_id, importe) values (v_org, 'ajuste:' || p_clave, v_huella, v_asi, abs(v_cambio));
  return app.inventario_respuesta(v_org, 'ajuste:' || p_clave);
end $$;

create or replace function pg_temp.parche_valoracion(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de la valoración («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
-- Si es lo último del artículo, se anula como un ajuste por conteo.
select pg_temp.parche_valoracion('public.anular_existencia_inicial(uuid,text)', 'm.clase in (''inicial'', ''ajuste'')', 'm.clase in (''inicial'', ''ajuste'', ''valoracion'')');
-- Anular una compra anterior a un cambio de valor repartiría ese valor entre las unidades que quedan. Las dos rutas pasan por aquí.
-- La venta sí se anula: hay dinero de por medio y las unidades vuelven con el costo con que salieron.
select pg_temp.parche_valoracion('app.inventario_mover(app.existencia,text,int,numeric,uuid,int,uuid)', '-- Solo una compra que se anula puede llegar aquí',
$nuevo$if p_clase = 'anulacion' and exists (
    select 1 from app.inventario_movimiento c join app.inventario_movimiento m on m.org_id = c.org_id and m.existencia_id = c.existencia_id and m.orden > c.orden
    where c.org_id = p_e.org_id and c.existencia_id = p_e.id and c.clase = 'compra' and m.clase = 'valoracion' and app.inventario_vivo(m)
      and (c.asiento_id = (select a.revierte_a from app.asiento a where a.org_id = p_e.org_id and a.id = p_asiento)
        or c.n = p_n and c.operacion_id = (select o.revierte_a from app.operacion o where o.org_id = p_e.org_id and o.id = p_operacion))) then
    raise exception 'no se puede anular: el valor de % se corrigió después de esta compra. Anula antes ese ajuste de valor o, si ya hubo movimientos después, corrige con un conteo',
      (select k.nombre from app.concepto k where k.org_id = p_e.org_id and k.id = p_e.concepto_id) using errcode = 'P0001';
  end if;
  -- Solo una compra que se anula puede llegar aquí$nuevo$);
select pg_temp.parche_valoracion('app.bitacora_texto(text)', '(''cerrado'', ''Cerrado''),', '(''cerrado'', ''Cerrado''), (''valoracion'', ''Ajuste de valor''),');
drop function pg_temp.parche_valoracion(regprocedure, text, text);
