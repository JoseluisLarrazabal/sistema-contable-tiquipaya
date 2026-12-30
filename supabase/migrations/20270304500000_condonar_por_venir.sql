-- CTO, 30-dic: el Kardex condona también las semanas «Por venir» (un socio accidentado no compra las que vienen). Sigue siendo la única
-- condonación del sistema: hojas de ruta, solo Contabilidad, con motivo. Una semana que no empezó no puede bajar lo que se debe hoy ni poner
-- al día antes de tiempo: en la cuenta del mínimo entra recién cuando llega su lunes. No toca datos, caja ni asientos.
create or replace function pg_temp.parche(p_def text, p_antes text, p_despues text, p_veces int default 1) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception 'la función cambió: revisar la migración de condonar las semanas por venir («%»)', p_antes;
  end if;
  return replace(p_def, p_antes, p_despues);
end $$;

create or replace function app.hojas_condonadas(p_org uuid, p_vehiculo uuid, p_gestion integer) returns integer
language sql stable set search_path = '' as $$
  select count(*)::int from app.semana_condonada c
  where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and app.lunes_de(c.org_id, c.gestion, c.semana) <= app.hoy(c.org_id)
$$;

do $do$
declare
  v text;
begin
  -- la cuenta de «pagado en parte con otra modalidad» lee la tabla directo
  execute pg_temp.parche(pg_get_functiondef('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)'::regprocedure),
    $a$c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.anulado_at is null$a$,
    $d$c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.anulado_at is null
                                    and app.lunes_de(c.org_id, c.gestion, c.semana) <= app.hoy(c.org_id)$d$);

  v := pg_get_functiondef('public.condonar_hoja(uuid,integer,integer,boolean,text)'::regprocedure);
  v := pg_temp.parche(v, $a$  if app.lunes_de(v_org, p_gestion, p_semana) > v_hoy then
    raise exception 'la semana % de % todavía no empezó: no se condona', p_semana, p_gestion using errcode = 'P0001';
  end if;$a$,
    $d$  -- Por venir: las de la gestión en curso, y las de la siguiente que Cobrar ya ofrece.
  if p_gestion > app.gestion_en_curso(v_org, v_hoy)
     and not exists (select 1 from app.semanas_cobrables(v_org, v_hoy) s where s.gestion = p_gestion and s.semana = p_semana) then
    raise exception 'la semana % de % es de una gestión que no empezó: se condona cuando empiece', p_semana, p_gestion using errcode = 'P0001';
  end if;$d$);
  execute v;

  execute pg_temp.parche(pg_get_functiondef('app.condonada_no_se_cobra()'::regprocedure),
    'Contabilidad la vuelve a «Sin pagar» en el Kardex', 'Contabilidad le quita la condonación en el Kardex');
  execute pg_temp.parche(pg_get_functiondef('public.marcar_derecho_trabajo'::regproc),
    'vuelve a «Sin pagar» en el Kardex', 'quítale la condonación en el Kardex');
end $do$;
