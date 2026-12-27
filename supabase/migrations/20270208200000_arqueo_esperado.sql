-- ARQ-08: al contar se ven el esperado y lo que resta. Lo pidió la contadora el 23-dic y lo aprobó el CTO el 27-dic; reemplaza el
-- conteo a ciegas. El esperado sale con la misma cuenta que usa registrar_conteo (lo movido hasta el día que se cuenta).

create or replace function pg_temp.parche_esperado(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del esperado («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parche_esperado('public.arqueo_datos(uuid)',
  $a$'pide_motivo', app.conteo_pide_motivo(v_org, p_caja),$a$,
  $d$'pide_motivo', app.conteo_pide_motivo(v_org, p_caja),
    'esperado', (select coalesce(sum(m.delta), 0) from app.caja_movimiento m
                 where m.org_id = v_org and m.caja_id = p_caja and m.fecha <= coalesce(v_pre.fecha, app.hoy(v_org))),$d$);

drop function pg_temp.parche_esperado(regprocedure, text, text);
