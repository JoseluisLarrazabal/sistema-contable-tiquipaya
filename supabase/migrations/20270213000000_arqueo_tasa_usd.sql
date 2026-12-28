alter table app.arqueo_conteo add column if not exists tasa_usd numeric(18,6);

do $$
declare
  v_def text := pg_get_functiondef('public.registrar_conteo(text, uuid, jsonb, text, jsonb)'::regprocedure);
  v_old_sig text := 'public.registrar_conteo(p_clave text, p_caja uuid, p_cortes jsonb, p_motivo text DEFAULT NULL::text, p_cortes_usd jsonb DEFAULT ''{}''::jsonb)';
  v_new_sig text := 'public.registrar_conteo(p_clave text, p_caja uuid, p_cortes jsonb, p_motivo text DEFAULT NULL::text, p_cortes_usd jsonb DEFAULT ''{}''::jsonb, p_tasa_usd numeric DEFAULT NULL::numeric)';
  v_old_ins text := 'detalle_usd, contado_usd)';
  v_new_ins text := 'detalle_usd, contado_usd, tasa_usd)';
  v_old_val text := 'v_det_usd, v_contado_usd)';
  v_new_val text := 'v_det_usd, v_contado_usd, p_tasa_usd)';
begin
  if position(v_old_sig in v_def) = 0 then raise exception 'signature not found'; end if;
  if position(v_old_ins in v_def) = 0 then raise exception 'insert cols not found'; end if;
  if position(v_old_val in v_def) = 0 then raise exception 'insert vals not found'; end if;
  v_def := replace(v_def, v_old_sig, v_new_sig);
  v_def := replace(v_def, v_old_ins, v_new_ins);
  v_def := replace(v_def, v_old_val, v_new_val);
  -- rename function name in def (create or replace) stays same; execute
  execute v_def;
end $$;

-- arqueo_conteo_json: incluir tasa_usd
do $$
declare
  v_def text := pg_get_functiondef('app.arqueo_conteo_json(uuid, uuid)'::regprocedure);
  v_old text := '''contado_usd'', c.contado_usd, ''esperado'', c.esperado';
  v_new text := '''contado_usd'', c.contado_usd, ''tasa_usd'', c.tasa_usd, ''esperado'', c.esperado';
begin
  if position(v_old in v_def) = 0 then raise exception 'json cols not found'; end if;
  execute replace(v_def, v_old, v_new);
end $$;

revoke execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb, numeric) from public, anon;
grant execute on function public.registrar_conteo(text, uuid, jsonb, text, jsonb, numeric) to authenticated;
