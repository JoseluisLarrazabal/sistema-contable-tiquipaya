-- Pedidos del CTO, 31-dic-2026. Solo en producción; en cualquier otra base no hace nada.
-- 1. El fondo que paga la depreciación de cada categoría (el CTO delegó la elección; Contabilidad lo cambia en Configuración, Activos fijos):
--    lo que da alquileres o frecuencias va a Bolsa Común, donde entran esos ingresos; lo demás, a Administración. No pisa un fondo ya elegido.
-- 2. Borra el trabajador de prueba y su contrato. La persona es un socio y no se toca. «no_borrar» se apaga y se enciende en esta transacción.
do $$
declare
  v_org constant uuid := 'fa43debd-70eb-4f39-8340-0942c2e6241b';
  v_creado constant timestamptz := '2026-12-31 09:16:25.791519+00'; -- cuándo se cargó el de prueba
  v_adm uuid;
  v_trab uuid;
  v_n int;
begin
  if not exists (select 1 from app.org where id = v_org) then
    return;
  end if;
  select user_id into strict v_adm from app.usuario_rol where org_id = v_org and rol = 'ADM' and activo;

  perform app.fijar_contexto_auditoria('Fondo que paga la depreciación: elección delegada por el CTO, 31-dic-2026', v_adm);
  update app.activo_categoria c set fondo = case when c.codigo in ('1230201', '1230202', '1230203', '1230301', '1230302', '1230803') then 'FON-BC' else 'FON-ADM' end
  where c.org_id = v_org and c.fondo is null
    and c.codigo in ('1230201', '1230202', '1230203', '1230301', '1230302', '1230803',
                     '1230801', '1230802', '1230804', '1230805', '1230806', '1250101', '1250102');
  if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.fondo is not null
               and not exists (select 1 from app.centro_costo f where f.org_id = v_org and f.codigo = c.fondo)) then
    raise exception 'una categoría quedó con un fondo que no existe';
  end if;

  perform app.fijar_contexto_auditoria('Trabajador de prueba: borrado confirmado por el CTO, 31-dic-2026', v_adm);
  select id into v_trab from app.trabajador where org_id = v_org and created_at = v_creado;
  if v_trab is null then -- un respaldo anterior a esa carga no lo tiene
    perform app.fijar_contexto_auditoria(null);
    return;
  end if;
  alter table app.trabajador_contrato disable trigger no_borrar;
  alter table app.trabajador disable trigger no_borrar;
  delete from app.trabajador_contrato where org_id = v_org and trabajador_id = v_trab;
  get diagnostics v_n = row_count;
  if v_n <> 1 then
    raise exception 'el trabajador de prueba tiene % contratos y se esperaba uno', v_n;
  end if;
  delete from app.trabajador where org_id = v_org and id = v_trab; -- con planilla o finiquito, la base lo rechaza y no cambia nada
  alter table app.trabajador enable trigger no_borrar;
  alter table app.trabajador_contrato enable trigger no_borrar;
  perform app.fijar_contexto_auditoria(null);
end $$;
