-- KAR-03 (pantallas): lectura de las hojas previas para la ficha del vehículo. La RLS de app.hoja_previa deja leer solo a ADM y CON de la
-- organización; para AUX la vista sale vacía. La escritura sigue siendo solo guardar_hojas_previas (CON).
create view public.v_hojas_previas with (security_invoker = true) as
  select hp.vehiculo_id, hp.gestion, hp.hojas, hp.exento, hp.motivo, hp.updated_at
  from app.hoja_previa hp;

revoke all on public.v_hojas_previas from public, anon, authenticated;
grant select on public.v_hojas_previas to authenticated;

-- Reimprimir desde «Últimos cobros»: recibos_de_grupo solo devolvía HR y AH, así que la nivelación y las frecuencias fallaban siempre.
-- Ahora devuelve los mismos recibos que imprimir_recibos acepta de un cobro (las series son libres y el uso de un concepto puede cambiar después: manda la fila del kardex),
-- sin anulaciones y con el orden de siempre: hojas por número y lo demás después. El egreso de un mismo grupo sigue fuera.
create or replace function public.recibos_de_grupo(p_grupo uuid) returns uuid[]
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  select array_agg(o.id order by o.serie <> 'HR', o.numero, o.serie, o.id) into v_ids
  from app.operacion o
  where o.org_id = v_org and o.grupo_id = p_grupo and o.revierte_a is null
    and (o.serie in ('HR', 'AH')
         or exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id));
  if v_ids is null then
    raise exception 'cobro no encontrado' using errcode = 'P0002';
  end if;
  return v_ids;
end $$;
