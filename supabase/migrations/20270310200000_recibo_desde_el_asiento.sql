-- Punto 5 del 31-dic: el asiento que viene de un recibo o comprobante se imprime desde su ficha.

-- Qué puede imprimir quien mira el asiento: 'hoja' (la hoja de ruta, como en Cobrar), 'recibo' o nada. Son las condiciones de rol y
-- formato de imprimir_recibos e imprimir_hojas (la prueba 248 las compara operación por operación), para no ofrecer un botón que falla.
create function app.recibo_del_asiento(p_org uuid, p_operacion uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select case when not h.hoja then 'recibo'
              when not exists (select 1 from app.operacion a where a.org_id = p_org and a.revierte_a = o.id) then 'hoja' end
  from app.operacion o
  cross join lateral (select o.serie = 'HR' and (select g.imprimir_hoja_ruta from app.org g where g.id = p_org)
                        and exists (select 1 from app.kardex_hoja k where k.org_id = p_org and k.operacion_id = o.id) as hoja) h
  where o.org_id = p_org and o.id = p_operacion and o.revierte_a is null and o.serie <> 'AP'
    and (app.rol_actual() in ('ADM', 'CON')
         or app.rol_actual() = 'VEN' and o.sentido = 'entrada' and (
              app.delegado_cobra('ingresos') and (exists (select 1 from app.kardex_hoja k where k.org_id = p_org and k.operacion_id = o.id)
                or exists (select 1 from app.kardex_cobro c where c.org_id = p_org and c.operacion_id = o.id and c.tipo = 'nivelacion'))
              or app.delegado_cobra('ahorro') and o.serie = 'AH' and exists (select 1 from app.caja k where k.org_id = p_org and k.id = o.caja_id and k.tipo = 'ahorro')))
    and (o.serie in ('HR', 'AH') or app.es_venta(o.org_id, o.id)
         or (o.serie = 'EG' and exists (select 1 from app.operacion_detalle d where d.org_id = o.org_id and d.operacion_id = o.id))
         or (o.serie <> 'EG' and o.sentido = 'entrada' and o.caja_destino_id is null and (
               exists (select 1 from app.obligacion_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id)
               or exists (select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
                          where l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
                            and (k.uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_anual', 'frecuencia_camioneta', 'derecho_trabajo', 'banco_interes')
                                 or (k.uso is null and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia', 'aporte_patrimonial')))))))
    and (app.es_venta(o.org_id, o.id) or (select count(*) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id) = 1)
    and not (o.serie = 'AH' and o.sentido = 'salida' and not exists (select 1 from app.operacion_detalle d where d.org_id = o.org_id and d.operacion_id = o.id))
    and (o.serie = 'HR' or o.total between 0.10 and 999999.99)
$$;
revoke execute on function app.recibo_del_asiento(uuid, uuid) from public, anon, authenticated;

create function pg_temp.parchar_31dic(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del recibo desde el asiento («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parchar_31dic('public.asiento_ficha(uuid)', '''persona'', pe.nombre,',
  $n$'persona', pe.nombre,
    'recibo', (select jsonb_build_object('operacion_id', o.id, 'texto', o.serie || '-' || lpad(o.numero::text, 6, '0'), 'egreso', o.sentido = 'salida')
                 || case when q.que = 'hoja' then jsonb_build_object('hoja', true) else '{}'::jsonb end
               from (select app.recibo_del_asiento(v_org, o.id) as que) q where q.que is not null),$n$);

drop function pg_temp.parchar_31dic(regprocedure, text, text);
