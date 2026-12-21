-- KAR-03 (pantallas): lectura de las hojas previas para la ficha del vehículo. La RLS de app.hoja_previa deja leer solo a ADM y CON de la
-- organización; para AUX la vista sale vacía. La escritura sigue siendo solo guardar_hojas_previas (CON).
create view public.v_hojas_previas with (security_invoker = true) as
  select hp.vehiculo_id, hp.gestion, hp.hojas, hp.exento, hp.motivo, hp.updated_at
  from app.hoja_previa hp;

revoke all on public.v_hojas_previas from public, anon, authenticated;
grant select on public.v_hojas_previas to authenticated;
