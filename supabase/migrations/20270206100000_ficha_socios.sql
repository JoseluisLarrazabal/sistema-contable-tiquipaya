-- La lista de socios del sindicato trae la dirección de la persona y, de cada vehículo, su año y anotaciones (n.º de móvil, doble herramienta, ahorro
-- acordado): se guardan en su ficha y no cambian ningún cobro. La dirección sigue la regla de los datos personales; las notas, la del vehículo (ADM, CON, VEN y FIS).
alter table app.persona add column direccion text check (btrim(direccion) <> '' and length(direccion) <= 200);
alter table app.vehiculo add column anio int check (anio between 1950 and 2100),
                         add column nota text check (btrim(nota) <> '' and length(nota) <= 500);

drop view if exists public.v_personas;
create view public.v_personas with (security_invoker = true) as
select p.id, p.codigo, p.nombre, p.documento, p.tipo, p.telefono, p.es_proveedor, p.es_trabajador, p.es_cliente,
       exists (select 1 from app.afiliacion a where a.org_id = p.org_id and a.persona_id = p.id and a.vigente_hasta is null) as es_socio, p.subcuenta, p.direccion
from app.persona p;
drop view if exists public.v_vehiculos;
create view public.v_vehiculos with (security_invoker = true) as
select v.id, v.codigo, v.modalidad, v.linea_id, l.nombre as linea_nombre, v.baja_fecha, vp.placa as placa_actual,
       t.persona_id as titular_id, p.codigo as titular_codigo, p.nombre as titular_nombre, v.anio, v.nota
from app.vehiculo v
left join app.linea l on l.org_id = v.org_id and l.id = v.linea_id
left join app.vehiculo_placa vp on vp.org_id = v.org_id and vp.vehiculo_id = v.id and vp.vigente_hasta is null
left join app.titularidad t on t.org_id = v.org_id and t.vehiculo_id = v.id and t.vigente_hasta is null
left join app.persona p on p.org_id = t.org_id and p.id = t.persona_id;

-- Las tres funciones de alta y edición reciben los datos nuevos al final y con valor por omisión: quien las llama como antes no cambia.
-- null deja el dato como está; '' lo borra (en el año, 0).
create function pg_temp.parchar(p_f regprocedure, variadic p text[]) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
begin
  for i in 1 .. array_length(p, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p[i], ''))) <> length(p[i]) then
      raise exception '% cambió: revisar la migración de la ficha de socios (%)', p_f, p[i];
    end if;
    v_def := replace(v_def, p[i], p[i + 1]);
  end loop;
  execute 'drop function ' || p_f;
  execute v_def;
end $$;

