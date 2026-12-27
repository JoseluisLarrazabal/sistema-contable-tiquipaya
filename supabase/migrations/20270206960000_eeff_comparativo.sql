-- EF-34: los estados definitivos llevan la gestión anterior al lado. Se guarda en la misma copia fija de la aprobación, así que nada
-- de lo que cambie después la mueve. Lo ya emitido no cambia: sin «anterior» se ve como antes.

-- Solo cifras emitidas y vigentes: recalcular del libro un año ya cerrado da resultado 0. {} si la gestión anterior no tiene asientos;
-- si los tiene y su última versión no anulada está sin emitir, no se aprueba.
create function app.eeff_anterior(p_org uuid, p_anio int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_version int;
  v_emitida timestamptz;
  v_c jsonb;
begin
  if not exists (select 1 from app.asiento a where a.org_id = p_org and a.fecha between make_date(p_anio - 1, 1, 1) and make_date(p_anio - 1, 12, 31)) then
    return '{}'::jsonb;
  end if;
  select v.numero, v.emitida_en, c.contenido into v_version, v_emitida, v_c
  from app.eeff_version v join app.eeff_contenido c on c.org_id = v.org_id and c.version_id = v.id
  where v.org_id = p_org and v.gestion = p_anio - 1 and v.anulada_en is null
  order by v.numero desc limit 1;
  if v_emitida is null then
    raise exception 'Emite antes los estados financieros de %: van al lado de los de %.', p_anio - 1, p_anio using errcode = 'P0001';
  end if;
  return jsonb_build_object('anterior', jsonb_build_object('estados', v_c -> 'estados', 'flujo', v_c -> 'flujo', 'patrimonio', v_c -> 'patrimonio', 'version', v_version));
end $$;
revoke all on function app.eeff_anterior(uuid, int) from public, anon, authenticated;

do $$
declare
  v_def text := pg_get_functiondef('public.aprobar_eeff(int,text,text)'::regprocedure);
  v_antes text := '(select o.nombre from app.org o where o.id = v_org)));';
begin
  if (length(v_def) - length(replace(v_def, v_antes, ''))) / length(v_antes) <> 1 then
    raise exception 'aprobar_eeff cambió: revisar la migración del comparativo';
  end if;
  execute replace(v_def, v_antes, '(select o.nombre from app.org o where o.id = v_org)) || app.eeff_anterior(v_org, p_anio));');
end $$;
