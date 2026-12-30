-- Papel por documento (CTO, 29-dic): lo de cuentas por cobrar sale en rollo con firmas y lo de cuentas por pagar en 1/3 de carta.
-- El recibo dice ahora si mueve una deuda y cuál. La web publicada ignora los dos campos nuevos; permisos y firma no cambian.
do $$
declare
  v_def text := pg_get_functiondef('public.imprimir_recibos(uuid[])'::regprocedure);
  v_viejo text := $a$|| jsonb_build_object('semana_cobro', so.semana, 'gestion_cobro', so.gestion)$a$;
begin
  if (length(v_def) - length(replace(v_def, v_viejo, ''))) / length(v_viejo) <> 1 then
    raise exception 'imprimir_recibos no es la versión esperada';
  end if;
  execute replace(v_def, v_viejo, v_viejo || $b$
      || coalesce((select jsonb_build_object('deuda', b.tipo, 'deuda_codigo', b.codigo) from app.obligacion_movimiento m
                   join app.obligacion b on b.org_id = m.org_id and b.id = m.obligacion_id
                   where m.org_id = o.org_id and m.operacion_id = o.id), '{}'::jsonb)$b$);
end $$;
