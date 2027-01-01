-- Punto 4 del 31-dic (docs/plan-correcciones-31-dic.md): sin precierre no hay arqueo. Ya no se guardan conteos «de control».
-- Los que ya están guardados sin precierre se conservan y se pueden cerrar (cerrar_arqueo no cambia): es su única salida.
-- La web anterior puede seguir publicada: al guardar recibe el mensaje.

create function pg_temp.parchar_31dic(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del arqueo sin precierre («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- La auxiliar cuenta también la caja de quien vende, pero su precierre no la cubre: la del delegado la precierra Contabilidad.
create function app.precierre_ajeno(p_org uuid, p_caja uuid) returns boolean
language sql stable security definer set search_path = ''
as $$ select app.rol_actual() = 'AUX' and not p_caja = any (app.cajas_propias(p_org, auth.uid())) $$;
revoke execute on function app.precierre_ajeno(uuid, uuid) from public, anon, authenticated;

create function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_precierre is null then
    raise exception '%', case
      when app.rol_actual() = 'SEC' or app.precierre_ajeno(app.org_actual(), p_caja) then 'Sin precierre no hay arqueo: Contabilidad tiene que hacer primero el precierre del día.'
      when app.rol_actual() = 'AUX' then 'Sin precierre no hay arqueo: haz primero el precierre de tus cajas en «Cerrar mis cajas».'
      else 'Sin precierre no hay arqueo: haz primero el precierre del día en «Cierre del día».' end
      using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.exigir_precierre(uuid, uuid) from public, anon, authenticated;

-- Después del día que mostraba la pantalla: uno que ya no se puede contar sigue diciendo lo suyo. Antes del motivo: sin precierre no se pide.
select pg_temp.parchar_31dic('public.registrar_conteo(text,uuid,jsonb,text,jsonb,date)',
  'if v_motivo is null and app.conteo_pide_motivo(v_org, p_caja, v_pre.id) then',
  'if v_k.tipo <> ''banco'' then -- un banco no se arquea: lo dice el control de siempre
    perform app.exigir_precierre(v_pre.id, p_caja);
  end if;
  if v_motivo is null and app.conteo_pide_motivo(v_org, p_caja, v_pre.id) then');

-- Con la caja ya cerrada hoy no hay precierre que hacer: la pantalla lo dice en vez de mandar a hacerlo.
select pg_temp.parchar_31dic('public.arqueo_datos(uuid,text)', '''hoy'', v_hoy,',
  '''hoy'', v_hoy,
    ''cerrada'', app.caja_ya_cerrada(v_org, p_caja, v_hoy),
    ''precierre_ajeno'', app.precierre_ajeno(v_org, p_caja),');

drop function pg_temp.parchar_31dic(regprocedure, text, text);
