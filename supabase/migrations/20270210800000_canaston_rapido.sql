-- La lista del Canastón se cortaba a los 8 s cuando varias personas la abrían a la vez (producción, 28-dic, 08:20). Dos causas:
-- 1. `veredicto` se usa unas veinte veces y la base deshacía la subconsulta y lo recalculaba en cada una. Con «materialized» se calcula una vez.
-- 2. app.vehiculo_alta, en lenguaje sql, se planificaba en cada llamada (como app.multas_pendientes, 20270206990000). En plpgsql guarda su plan.
-- El resultado no cambia.
create or replace function app.vehiculo_alta(p_org uuid, p_vehiculo uuid) returns date
language plpgsql stable set search_path = ''
as $$
begin
  return least((select min(x.vigente_desde) from app.vehiculo_placa x where x.org_id = p_org and x.vehiculo_id = p_vehiculo),
               (select min(x.vigente_desde) from app.titularidad x where x.org_id = p_org and x.vehiculo_id = p_vehiculo));
end $$;

do $$
declare
  v_def text := pg_get_functiondef('public.elegibilidad_canaston(integer, date, uuid)'::regprocedure);
  v_de text[] := array['  with veh as (', '  calc as ('];
  v_a text[] := array['  with veh as materialized (', '  calc as materialized ('];
begin
  for i in 1..2 loop
    if (length(v_def) - length(replace(v_def, v_de[i], ''))) <> length(v_de[i]) then
      raise exception 'elegibilidad_canaston cambió: revisar «%»', v_de[i];
    end if;
    v_def := replace(v_def, v_de[i], v_a[i]);
  end loop;
  execute v_def;
end $$;
