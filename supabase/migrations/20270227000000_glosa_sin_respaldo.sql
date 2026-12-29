-- QA del 29-dic (14): quien escribe «sin respaldo» en el respaldo leía «respaldo sin respaldo» en la glosa.
-- Los asientos ya hechos no se tocan.
create or replace function pg_temp.parchar_glosa(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de la glosa sin respaldo («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- El final de la glosa que habla del respaldo; sin nada escrito, nada.
create function app.respaldo_frase(p_respaldo text) returns text language sql immutable set search_path = '' as $$
  select case
    when coalesce(p_respaldo, '') = '' then ''
    when lower(btrim(regexp_replace(p_respaldo, '\s+', ' ', 'g'), ' .')) = 'sin respaldo' then ', sin respaldo'
    else ', respaldo ' || p_respaldo end
$$;
revoke all on function app.respaldo_frase(text) from public, anon, authenticated;

select pg_temp.parchar_glosa('app.glosa_operacion(app.operacion)', $a$coalesce(', respaldo ' || nullif(v_resp, ''), '')$a$, 'app.respaldo_frase(v_resp)');
select pg_temp.parchar_glosa('public.reclasificar_obligacion(text,jsonb)', $a$', respaldo ' || v_respaldo$a$, 'app.respaldo_frase(v_respaldo)');
select pg_temp.parchar_glosa('public.ajustar_existencia(text,jsonb)', $a$', respaldo ' || v_respaldo$a$, 'app.respaldo_frase(v_respaldo)');
