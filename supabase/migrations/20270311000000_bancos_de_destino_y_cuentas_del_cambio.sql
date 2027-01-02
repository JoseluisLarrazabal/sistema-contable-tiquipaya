-- Configuración que ya habían respondido el CEO y la contadora (CTO, 1-ene-2027: «aplica lo ya respondido»).
-- Solo en producción; en cualquier otra base no hace nada. No pisa lo que ya esté elegido en la pantalla.
-- 1. Al cerrar el día, la caja general de la Contadora y la de la Auxiliar pasan al banco general (22-dic), y sus cajas de ahorro, al banco de ahorros (23-dic).
--    La de dólares no se deposita (22-dic). Las del Delegado y de Secretaria están en cero y sin responsable, y la respuesta no las nombra: siguen sin destino.
-- 2. Cuentas del ajuste por tipo de cambio (lineamiento del CEO, 22-dic). El fondo no está respondido: sin él, el ajuste sigue sin poder registrarse.
do $$
declare
  v_org constant uuid := 'fa43debd-70eb-4f39-8340-0942c2e6241b';
  v_adm uuid;
  v_n int;
begin
  if not exists (select 1 from app.org where id = v_org) then
    return;
  end if;
  select user_id into strict v_adm from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo;
  perform app.bloquear_cierre(v_org); -- no cambia el destino a mitad de un cierre; va primero, como en cerrar_dia
  perform app.cambio_candado(v_org);

  perform app.fijar_contexto_auditoria('Banco de destino de cada caja: respuestas del 22 y 23-dic-2026, aplicadas por pedido del CTO', v_adm);
  update app.caja c set destino_id = b.id
  from (values ('ING', 'BCO-General'), ('ING-AUX', 'BCO-General'), ('AHO', 'BCO-Ahorros'), ('AHO-AUX', 'BCO-Ahorros')) x (caja, banco)
  join app.caja b on b.org_id = v_org and b.codigo = x.banco
  where c.org_id = v_org and c.codigo = x.caja and c.destino_id is null;
  select count(*) into v_n from app.caja c where c.org_id = v_org and c.codigo in ('ING', 'ING-AUX', 'AHO', 'AHO-AUX') and c.destino_id is not null;
  if v_n <> 4 then
    raise exception 'quedaron % cajas con banco de destino y se esperaban 4', v_n;
  end if;

  perform app.fijar_contexto_auditoria('Cuentas del ajuste por tipo de cambio: lineamiento del CEO del 22-dic-2026, aplicadas por pedido del CTO', v_adm);
  update app.org set cambio_ganancia = app.activo_cuenta(v_org, '4210202', 'ingreso', 'acreedora', 'la ganancia por diferencia de cambio'),
                     cambio_perdida = app.activo_cuenta(v_org, '6310202', 'gasto', 'deudora', 'la pérdida por diferencia de cambio')
  where id = v_org and cambio_ganancia is null and cambio_perdida is null;
  perform app.fijar_contexto_auditoria(null);
end $$;
