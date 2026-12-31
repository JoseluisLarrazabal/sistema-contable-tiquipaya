-- La «Caja especial de ahorros Secretaria» no es de la auxiliar (CTO, 31-dic): se le quita la asignación, como el botón «Quitar» de Configuración, Cajas.
-- Queda sin responsable hasta que haya una secretaria; Contabilidad la ve y la incluye en su cierre. En cualquier otra base no hace nada.
do $$
declare
  v_org constant uuid := 'fa43debd-70eb-4f39-8340-0942c2e6241b';
  v_caja uuid;
  v_adm uuid;
  v_n int;
begin
  if not exists (select 1 from app.org where id = v_org) then
    return;
  end if;
  select user_id into strict v_adm from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo;
  perform app.fijar_contexto_auditoria('La caja de Secretaria no es de la auxiliar: pedido del CTO, 31-dic-2026', v_adm);
  perform pg_advisory_xact_lock(hashtextextended('caja_usuario:' || v_org::text, 0));
  select id into strict v_caja from app.caja where org_id = v_org and codigo = 'AHO-SEC';
  if exists (select 1 from app.operacion o where o.org_id = v_org and v_caja in (o.caja_id, o.caja_destino_id)) then
    raise exception 'AHO-SEC ya tiene movimientos: revisar antes de quitarla';
  end if;
  delete from app.caja_usuario a using app.usuario_rol r
  where a.org_id = v_org and a.caja_id = v_caja and not a.habitual and r.org_id = v_org and r.user_id = a.user_id and r.activo and r.rol = 'AUX';
  get diagnostics v_n = row_count;
  if v_n > 1 then
    raise exception 'AHO-SEC estaba asignada a % auxiliares y se esperaba una', v_n;
  end if;
  perform app.fijar_contexto_auditoria(null);
end $$;
