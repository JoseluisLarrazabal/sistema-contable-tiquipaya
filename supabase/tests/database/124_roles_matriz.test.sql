begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(68);

-- ROL-04 y ROL-05: los seis roles contra todas las funciones públicas, la lectura por RLS y vistas, y lo propio de AUX, SEC y VEN.
-- El «hoy» se fija: miércoles 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

-- ============================================================ catálogo
-- AL AGREGAR UNA FUNCIÓN PÚBLICA: anótala aquí. 'consulta' = no escribe nada; 'cambio' = escribe (nunca FIS); 'propia' = la clave o las descargas de quien llama.
-- Los roles son los de su app.exigir_rol.
create temp table catalogo (tipo text not null, roles text not null, fns text not null);
insert into catalogo values
  ('consulta', 'ADM CON VEN FIS', 'informe_compras_materiales informe_movimientos informe_ventas_materiales'),
  ('consulta', 'ADM CON VEN FIS', 'reporte_nivelaciones'),
  ('consulta', 'ADM CON VEN FIS', 'anterior_opciones anterior_consultar anterior_resumen anterior_asientos'),
  ('consulta', 'ADM CON VEN FIS', 'arqueos_periodo'),
  ('consulta', 'ADM CON AUX SEC', 'cajas_sin_arqueo'),
  ('consulta', 'ADM CON AUX SEC VEN FIS', 'arqueo_datos arqueo_detalle arqueos_anteriores cajas_arqueo cajas_visibles'),
  ('consulta', 'ADM CON VEN', 'bitacora bitacora_opciones actividad actividad_resumen actividad_opciones'), -- CTO, 30-dic: Fiscalización sin bitácora
  ('consulta', 'ADM CON VEN FIS', 'usuarios_de_caja cierre_configuracion
     elegibilidad_canaston estado_configuracion
     asiento_de_recibo asiento_ficha ficha_obligacion huellas_planes kardex_vehiculo libro_diario libro_mayor libro_opciones libro_subcuentas lista_obligaciones reporte_caja reporte_ingresos
     resumen_ingresos semanas_sin_comprar sin_resolver_plan sumas_y_saldos tipos_cambio'),
  ('consulta', 'ADM CON AUX VEN FIS', 'cierre_estado'), -- la auxiliar, solo sus cajas
  ('consulta', 'ADM CON AUX VEN FIS', 'caja_diaria movimientos_caja cobro_vehiculo frecuencias_pendientes hojas_reporte ingresos_de_hoy recibos_de_grupo semanas_vehiculo ultimos_cobros'),
  ('consulta', 'ADM CON AUX SEC VEN FIS', 'ahorro_de_persona ahorro_movimientos ahorros_de_hoy avisos_plazo buscar_socios mi_contexto tipo_cambio_del_dia'),
  ('consulta', 'ADM CON AUX SEC VEN', 'ahorro_por_clave'),
  ('consulta', 'ADM CON AUX', 'ingreso_por_clave'),
  ('consulta', 'ADM CON', 'ahorro_cobertura ahorro_general egreso_por_clave conciliacion_banco conciliacion_banco_cerrada extracto_movs obligacion_por_clave recibos_anulables traspaso_por_clave'),
  ('consulta', 'ADM', 'errores_sistema listar_usuarios'),
  ('consulta', 'ADM CON VEN FIS', 'activo_categorias activo_historial activos_fijos ajuste_cambio_configuracion ajustes_cambio depreciaciones inventario_movimientos materiales materiales_periodo reporte_activos'),
  ('consulta', 'ADM CON', 'activos_configuracion ajuste_cambio_previo depreciacion_previa'),
  ('consulta', 'ADM CON', 'cambio_plan'),
  ('consulta', 'ADM CON', 'finiquito_ver finiquitos planilla_cuentas planilla_configuracion planilla_ver planillas trabajadores'),
  ('cambio', 'ADM CON', 'guardar_parametro_laboral guardar_planilla_concepto guardar_trabajador_contrato guardar_trabajador_fechas registrar_trabajador registrar_trabajador_nuevo'),
  ('cambio', 'ADM CON', 'abrir_finiquito abrir_planilla anular_finiquito anular_planilla aprobar_finiquito aprobar_planilla guardar_finiquito guardar_aguinaldo_linea guardar_boleta_encabezado guardar_planilla_cuenta guardar_planilla_linea'),
  ('cambio', 'ADM CON', 'guardar_equivalencias_plan traspasar_saldos_plan'),
  ('cambio', 'ADM CON', 'anular_ajuste_cambio anular_baja_activo anular_depreciacion guardar_cuentas_activos guardar_cuentas_cambio registrar_ajuste_cambio registrar_depreciacion'),
  ('cambio', 'ADM CON', 'anular_movimiento_activo comprar_activo reclasificar_activo registrar_deterioro registrar_mejora'),
  ('consulta', 'ADM CON AUX', 'articulos_en_venta inventario_consultar ventas_de_hoy'),
  ('cambio', 'ADM CON AUX', 'vender'),
  ('cambio', 'ADM CON', 'ajustar_existencia anular_existencia_inicial anular_extracto_mov cargar_existencia_inicial cargar_extracto cerrar_conciliacion_banco clasificar_partida_banco comprar_articulos deshacer_relacion_banco relacionar_banco relacionar_banco_auto'),
  ('cambio', 'CON', 'crear_articulo guardar_distribucion registrar_movimiento_banco'),
  ('cambio', 'ADM CON', 'abrir_gestion activar_plan afiliar anular_asiento_obligacion anular_recibos agregar_cuenta_con_uso cambiar_estado_cuenta cambiar_estado_periodo cambiar_placa
     cerrar_centro_costo configurar_gestion_hojas configurar_serie contabilizar_pendientes corregir_placa corregir_titular crear_plan
     dar_baja_activo dar_baja_afiliacion dar_baja_vehiculo desactivar_plan desmarcar_cuenta_deuda fijar_uso_concepto guardar_activo guardar_activo_categoria guardar_caja guardar_centro_costo guardar_concepto
     guardar_cuenta guardar_cuenta_bancaria guardar_linea guardar_persona guardar_regla guardar_regla_simple guardar_tipo_cambio guardar_vehiculo
     importar_plan_cuentas importar_plan_cuentas_si marcar_cuenta_deuda reactivar_vehiculo registrar_egreso registrar_traspaso
     registrar_vehiculo registrar_vehiculo_baja transferir_vehiculo marcar_derecho_trabajo registrar_vehiculo_derecho dar_baja_socio cambiar_categoria deshacer_baja_vehiculo deshacer_baja_socio'),
  ('consulta', 'ADM CON', 'persona_con_nombre'),
  ('consulta', 'ADM CON VEN FIS', 'lista_socios'),
  ('consulta', 'ADM CON', 'bajas_de_hoy'),
  ('cambio', 'ADM CON', 'asignar_caja cambiar_caja_asignada'),
  ('consulta', 'ADM CON AUX SEC VEN', 'cajas_cobro'),
  ('consulta', 'ADM CON AUX', 'bancos_cobro'),
  ('cambio', 'ADM', 'guardar_delegado_cobro reabrir_conciliacion_banco'),
  ('cambio', 'ADM', 'guardar_nombre_usuario'),
  ('cambio', 'ADM CON', 'guardar_delegado_supervisor'),
  ('cambio', 'ADM CON AUX SEC', 'registrar_conteo cerrar_arqueo'),
  ('cambio', 'CON', 'cobrar_pagar_obligacion crear_obligacion_efectivo crear_obligacion_sin_efectivo guardar_hojas_previas guardar_tarifa reclasificar_obligacion rendir_condonar_obligacion'),
  ('cambio', 'CON', 'condonar_hoja'), -- la única condonación: semanas de hoja de ruta
  ('cambio', 'CON', 'guardar_semanas_previas quitar_semana_previa'), -- semanas de 2027 que cobró el sistema anterior
  ('cambio', 'CON', 'bloquear_socio desbloquear_socio'),
  ('consulta', 'ADM CON VEN FIS', 'bloqueos'),
  ('consulta', 'CON', 'ultima_gestion_previa'),
  ('consulta', 'ADM CON AUX VEN FIS', 'frecuencias_reporte'),
  ('cambio', 'ADM CON', 'cambiar_fecha_pase fijar_destino_cierre guardar_cuentas_arqueo guardar_fecha_pase preparar_ajuste autorizar_ajuste registrar_ajuste
     guardar_feriados borrar_feriado'),
  ('cambio', 'ADM CON AUX', 'precierre_dia reabrir_dia cerrar_dia'), -- la auxiliar, solo lo de sus cajas
  ('cambio', 'ADM CON AUX', 'cobrar_derecho cobrar_frecuencia_anual cobrar_frecuencias nivelar_hojas registrar_ingreso'),
  ('cambio', 'ADM CON AUX VEN', 'cobrar_hojas'),
  ('cambio', 'ADM CON AUX SEC VEN', 'imprimir_recibos'), -- deja registro de la impresión
  ('cambio', 'ADM CON AUX VEN', 'imprimir_hojas'), -- ídem, solo la hoja de ruta
  ('cambio', 'ADM CON', 'guardar_impresion_hoja'),
  ('cambio', 'ADM CON', 'anotar_boleta anular_traspaso_fondo corregir_ahorro guardar_minimo registrar_contingencia registrar_traspaso_fondo vincular_correccion'),
  ('consulta', 'ADM CON', 'contingencia_vehiculo contingencia_precios'),
  ('consulta', 'ADM CON VEN FIS', 'contingencias correcciones fondos_saldo informe_bases'),
  ('cambio', 'ADM CON AUX SEC VEN', 'registrar_ahorro'),
  ('cambio', 'ADM CON AUX SEC VEN', 'guardar_ahorro_habitual'),
  ('cambio', 'ADM CON', 'registrar_persona_con_ahorro'),
  ('consulta', 'ADM CON AUX SEC VEN FIS', 'ahorro_desde ahorro_habitual_lista ahorro_por_vehiculo ahorro_responsables'),
  ('consulta', 'ADM CON', 'ahorro_titular'),
  ('cambio', 'ADM CON SEC', 'registrar_devolucion_ahorro'),
  ('cambio', 'ADM CON', 'guardar_campana_ahorro'),
  ('consulta', 'ADM CON SEC VEN FIS', 'devolucion_ahorros kardex_ahorros'),
  ('cambio', 'ADM CON', 'registrar_asiento_manual anular_asiento_manual'),
  ('cambio', 'ADM CON', 'agregar_cuenta renombrar_cuenta'),
  ('consulta', 'ADM CON VEN FIS', 'plan_arbol plan_personas codigos_persona'),
  ('consulta', 'ADM CON', 'permiso_plan'),
  ('cambio', 'ADM CON', 'cerrar_permiso_plan copiar_plan quitar_cuenta'),
  ('consulta', 'ADM CON', 'asiento_manual_por_clave asiento_manual_opciones'),
  ('consulta', 'ADM CON VEN FIS', 'asientos_manuales periodos_cierre'),
  ('cambio', 'ADM CON', 'registrar_apertura anular_apertura'),
  ('consulta', 'ADM CON', 'apertura_por_clave revisar_apertura'),
  ('consulta', 'ADM CON', 'estados_financieros flujo_efectivo cambios_patrimonio notas_eeff conciliacion'),
  ('cambio', 'ADM CON', 'guardar_nota_eeff quitar_nota_eeff'),
  ('consulta', 'ADM CON', 'balance_ajustado cierre_gestion cierre_gestion_configuracion'),
  ('consulta', 'ADM CON', 'resumen_dia'),
  ('consulta', 'ADM', 'eeff_emitido'),
  ('cambio', 'ADM CON', 'cerrar_gestion enviar_a_revision guardar_ajuste_tipo guardar_cuentas_cierre iniciar_ajustes marcar_ajuste_cierre responder_observacion'),
  ('cambio', 'ADM', 'aprobar_eeff devolver_a_ajustes emitir_eeff observar_eeff reabrir_gestion resolver_observacion'),
  ('cambio', 'CON', 'reconocer_deuda_hojas autorizar_compra_hojas retirar_autorizacion_hojas'),
  ('consulta', 'ADM CON VEN FIS', 'apertura_estado'),
  ('cambio', 'ADM CON', 'fijar_requisito_concepto entregar_canaston anular_entrega_canaston marcar_requisito_previo anular_requisito_previo'),
  ('cambio', 'ADM CON', 'crear_concepto_rapido'),
  ('cambio', 'CON', 'crear_concepto_con_precio'),
  ('consulta', 'ADM CON AUX', 'requisitos_del_socio'),
  ('consulta', 'ADM CON VEN FIS', 'socios_sin_requisito'),
  ('cambio', 'ADM', 'asignar_rol desactivar_usuario registrar_clave_usuario'),
  ('propia', 'ADM CON VEN FIS', 'registrar_descarga'), -- anota lo que uno mismo descargó
  ('propia', 'ADM CON AUX SEC VEN FIS', 'registrar_cambio_clave reservar_intento_clave');
create temp view cat as select f as fn, tipo, string_to_array(roles, ' ') as roles from catalogo, regexp_split_to_table(btrim(fns), '\s+') f;
create temp view expuestas as select p.oid, p.proname::text as fn, p.proargtypes, p.proisstrict, p.prosrc from pg_proc p
  where p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute');
grant select on catalogo, cat, expuestas to authenticated;

select is_empty($$select fn from expuestas where fn not in (select fn from cat)$$,
  'función pública sin clasificar: anótala en el catálogo de supabase/tests/database/124_roles_matriz.test.sql como consulta, cambio o propia con los roles de su exigir_rol (un cambio nunca admite FIS)');
select is_empty($$select fn from cat where fn not in (select fn from expuestas)$$, 'el catálogo no lista funciones que no existen o que authenticated ya no ejecuta');
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
  and not exists (select 1 from pg_depend d where d.classid = 'pg_proc'::regclass and d.objid = p.oid and d.deptype = 'e')
  and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('service_role', p.oid, 'execute')$$,
  'función pública que nadie puede ejecutar: le falta su grant execute (la base real no lo da sola)');
select is_empty($$select fn from cat group by fn having count(*) > 1 union select fn from expuestas group by fn having count(*) > 1$$, 'cada función una vez, sin sobrecargas');
select is_empty($$select fn from cat where tipo = 'cambio' and 'FIS' = any (roles)$$, 'ningún cambio admite a FIS');
select is_empty($$select fn from expuestas join cat using (fn) where tipo = 'consulta' and prosrc ~* '\m(insert into|delete from|update +app\.)'$$,
  'lo clasificado como consulta no escribe');
select is_empty($$select fn from expuestas where proisstrict$$, 'ninguna es STRICT (la matriz las llama con nulos)');

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('nadie', 'a0000000-0000-0000-0000-0000000000ff'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b'),
  ('SEC-B', 'b0000000-0000-0000-0000-0000000000e1'), ('VEN-B', 'b0000000-0000-0000-0000-0000000000e2'), ('FIS-B', 'b0000000-0000-0000-0000-0000000000e3');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol
from quien where rol <> 'nadie';

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos', 'deudora', 'activo', true, false), ('12', 'Caja ahorro', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false),
  ('5', 'Gastos', 'deudora', 'gasto', false, false), ('51', 'Gasto', 'deudora', 'gasto', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('ADM', 'Administración', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'NV']) s;
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVA', 'Semanas atrasadas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'NV', null, false, true);
select pg_temp.como('CON');
select public.guardar_tarifa('HOJA', '2026-01-01', 90);
select public.guardar_tarifa('NIVA', '2026-01-01', 80);
select pg_temp.como('ADM');
select public.fijar_uso_concepto('hoja', 'HOJA'), public.fijar_uso_concepto('nivelacion', 'NIVA'), public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla(c, 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'NIVA', 'LIBRE']) c;
select public.guardar_regla('AHORRO', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('EGR', 'salida', null, '2026-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', pg_temp.v('juan'), '2027-01-01')
from generate_series(1, 2) n;
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2026, 2027) g;
-- Un egreso, para que las vistas tengan filas.
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'k-eg', 'sentido', 'entrada', 'caja', 'ING',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 90))), true);
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'k-eg2', 'sentido', 'salida', 'caja', 'ING',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGR', 'importe', 10))), true);
insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
select org_id, id, 'Proveedor ficticio', 'glosa', 'respaldo' from app.operacion where idempotency_key = 'k-eg2';
select pg_temp.flush();

-- Para lo que sigue a la matriz: alguien que no es socio ni cliente, un ingreso de ADM, una deuda, una radiomóvil y una hoja con gestión pasada sin cubrir.
select pg_temp.como('ADM');
insert into ids select 'prov', public.guardar_persona(null, 'P-001', 'Proveedor Rojas', '7654321', 'natural');
select public.registrar_ingreso('i-adm', jsonb_build_object('concepto', 'LIBRE', 'importe', 40, 'fondo', null, 'pagador', 'Pagador Ficticio'));
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('14', 'Cuentas por cobrar', 'deudora', 'activo', true), ('3', 'Patrimonio', 'acreedora', 'patrimonio', false),
  ('31', 'Capital', 'acreedora', 'patrimonio', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.marcar_cuenta_deuda('14', 'cobrar');
select public.guardar_concepto('FREC', 'Frecuencia semanal', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.fijar_uso_concepto('frecuencia_semanal', 'FREC');
insert into ids select 'radio', public.registrar_vehiculo('R1', 'radio_movil', null, '2001RDM', pg_temp.v('juan'), '2027-01-01');
insert into ids select 'atrasado', public.registrar_vehiculo('V3', 'hoja_ruta', null, '1003ABC', pg_temp.v('juan'), '2026-01-01');
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
values ('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('atrasado'), 2026, 0, false, 'fixture de prueba');
select pg_temp.como('CON');
select public.guardar_tarifa('FREC', '2026-01-01', 50);
select public.crear_obligacion_sin_efectivo('ob-1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '14', 'moneda', 'BOB', 'importe', 100,
  'persona_id', pg_temp.v('juan'), 'descripcion', 'Deuda ficticia', 'contrapartida', jsonb_build_object('cuenta', '31')));
insert into ids select 'manual', (public.registrar_asiento_manual('m1', '{"fecha":"2027-06-15","glosa":"Ajuste ficticio","respaldo":"Acta ficticia",
  "lineas":[{"cuenta":"31","debe":5},{"cuenta":"31","haber":5}]}') ->> 'asiento_id')::uuid;
select pg_temp.flush();

-- ============================================================ matriz: cada rol contra cada función
-- Cada llamada va con nulos y se deshace (RB000 = llegó al final). Rechazar por el rol es 42501; cualquier otro resultado significa que lo admitió.
create function pg_temp.admite(p_oid oid, p_fn text, p_args oidvector) returns boolean language plpgsql as $$
declare
  v_args text;
begin
  select coalesce(string_agg('null::' || format_type(t, null), ', ' order by n), '') into v_args from unnest(p_args) with ordinality a (t, n);
  execute format('select * from public.%I(%s)', p_fn, v_args);
  raise exception using errcode = 'RB000';
exception when others then
  return sqlstate <> '42501';
end $$;
create temp table matriz (fn text, rol text, admitido boolean);
grant all on matriz to authenticated;
grant execute on function pg_temp.como(text), pg_temp.err(text), pg_temp.flush(), pg_temp.v(text), pg_temp.admite(oid, text, oidvector) to authenticated;
set local role authenticated;
do $$
declare
  r text;
begin
  foreach r in array array['ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS', 'nadie'] loop
    perform pg_temp.como(r);
    insert into matriz select fn, r, pg_temp.admite(oid, fn, proargtypes) from expuestas;
  end loop;
end $$;
select is_empty($$select m.rol, m.fn, case when m.admitido then 'admitido y no debe' else 'rechazado y debe entrar' end
  from matriz m join cat c using (fn) where m.admitido is distinct from (m.rol = any (c.roles)) order by 1, 2$$,
  'la matriz: cada función admite exactamente a sus roles y rechaza con 42501 a los demás y a quien no tiene acceso');

-- ============================================================ AUX y SEC: consultan e imprimen los ahorros sueltos anteriores a la regla (234)
select pg_temp.como('AUX');
select lives_ok($$select public.registrar_ahorro('a1', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 20, 'moneda', 'BOB'))$$, '(dato anterior a la regla) ahorro suelto de la auxiliar');
select pg_temp.como('SEC');
select lives_ok($$select public.registrar_ahorro('s1', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 30, 'moneda', 'BOB'))$$, '(dato anterior a la regla) ahorro suelto de la secretaria');
select pg_temp.flush();
select results_eq($$select moneda, saldo from public.ahorro_de_persona(pg_temp.v('juan'))$$, $$values ('BOB', 50.00)$$, 'SEC consulta el saldo del socio');
select is((select count(*)::int from public.ahorros_de_hoy()), 2, 'SEC ve los ahorros de hoy');
select results_eq($$select serie, importe, anulado from public.ahorro_movimientos(pg_temp.v('juan')) order by importe$$,
  $$values ('AH', 20.00, false), ('AH', 30.00, false)$$, 'y los movimientos del socio');
select lives_ok($$select public.imprimir_recibos(array(select operacion_id from public.ahorro_movimientos(pg_temp.v('juan'))))$$, 'SEC imprime recibos AH');
select is((select documento_enmascarado from public.buscar_socios('Juan') limit 1), null, 'SEC busca al socio sin ver su documento');
select is_empty($$select 1 from public.buscar_socios('1234')$$, 'ni puede buscar por un documento parcial');
select pg_temp.como('AUX');
select is((select count(*)::int from public.ahorros_de_hoy()), 1, 'AUX ve en «hoy» solo los que registró');
select is((select count(*)::int from public.ahorro_movimientos(pg_temp.v('juan'))), 2, 'pero consulta todos los movimientos del socio');
select lives_ok($$select public.imprimir_recibos(array[(select operacion_id from public.ahorros_de_hoy())])$$, 'AUX imprime su recibo AH');

-- ============================================================ VEN con la venta de hojas habilitada: con sus atrasadas, sin ahorro ni anulación
select pg_temp.como('ADM');
select public.guardar_delegado_cobro(true, false);
select pg_temp.como('VEN');
select matches(pg_temp.err($$select public.cobrar_hojas('c0000000-0000-0000-0000-000000000001', pg_temp.v('v1'), array['2027-06-14']::date[], 10, 100)$$),
  '^P0001: El delegado solo mira: no registra ahorro', 'VEN no mete ahorro en el cobro de hojas');
select lives_ok($$select public.cobrar_hojas('c0000000-0000-0000-0000-000000000002', pg_temp.v('v1'), array['2027-06-07', '2027-06-14']::date[], null, 170, 1)$$,
  'VEN vende la hoja de la semana y cobra la atrasada que va en la misma venta');
select pg_temp.flush();
select is((select string_agg(serie, ' ' order by serie) from app.operacion where grupo_id = 'c0000000-0000-0000-0000-000000000002'), 'HR NV', 'una hoja y su recibo de atrasadas');
select lives_ok($$select public.imprimir_recibos(public.recibos_de_grupo('c0000000-0000-0000-0000-000000000002'))$$, 'VEN imprime la hoja y la nivelación');
select matches(pg_temp.err($$select public.imprimir_recibos(array[(select operacion_id from public.ahorro_movimientos(pg_temp.v('juan')) limit 1)])$$),
  '^42501: tu rol no está habilitado para imprimir', 'VEN no imprime recibos de ahorro');
select matches(pg_temp.err($$select public.imprimir_recibos(array(select id from app.operacion where serie = 'EG'))$$), '^42501: ', 'ni egresos');
select is((public.cobro_vehiculo(pg_temp.v('v2')) -> 'motivo')::text, 'null', 'la ventanilla de VEN ofrece la hoja');
select matches(pg_temp.err($$select public.nivelar_hojas('c0000000-0000-0000-0000-000000000003', pg_temp.v('v2'), 2026, 80)$$), '^42501: ', 'VEN no cobra nivelación suelta');
insert into ids select 'hr', id from app.operacion where serie = 'HR' and grupo_id is not null;
select pg_temp.como('SEC');
select matches(pg_temp.err($$select public.imprimir_recibos(array[pg_temp.v('hr')])$$), '^42501: tu rol no está habilitado para imprimir', 'SEC no imprime hojas');

-- ============================================================ lectura por RLS y por vistas
-- Todas las tablas con RLS y las vistas públicas que authenticated puede leer: cuántas filas ve cada rol.
create function pg_temp.filas(p_rel text) returns text language plpgsql as $$
declare n bigint;
begin execute 'select count(*) from ' || p_rel into n; return n::text; exception when others then return sqlstate; end $$;
grant execute on function pg_temp.filas(text) to authenticated;
create temp view relaciones as select c.oid::regclass::text as rel from pg_class c
  where (c.relnamespace = 'app'::regnamespace and c.relkind = 'r' and c.relrowsecurity or c.relnamespace = 'public'::regnamespace and c.relkind = 'v')
    and has_table_privilege('authenticated', c.oid, 'select');
create temp table lee (rol text, rel text, n text);
grant select on relaciones to authenticated;
grant all on lee to authenticated;
do $$
declare
  r text;
begin
  foreach r in array array['CON', 'SEC', 'VEN', 'FIS', 'VEN-B', 'FIS-B', 'SEC-B'] loop
    perform pg_temp.como(r);
    insert into lee select r, rel, pg_temp.filas(rel) from relaciones;
  end loop;
end $$;
-- AUD-03: la única diferencia es que FIS además lee en la bitácora los cambios de usuarios (aparte, más abajo).
select is_empty($$select l.rol, l.rel, l.n, c.n as con from lee l join lee c on c.rel = l.rel and c.rol = 'CON' where l.rol in ('VEN', 'FIS') and l.n <> c.n
    and not (l.rol = 'FIS' and l.rel in ('app.audit_log', 'v_bitacora'))$$,
  'VEN y FIS leen lo mismo que CON en cada tabla y vista, salvo la bitácora de usuarios para FIS');
select is((select count(*)::int from lee where rol = 'CON' and rel in ('app.persona', 'app.vehiculo', 'app.operacion', 'v_ahorros', 'v_egresos', 'v_vehiculos', 'v_personas', 'v_bitacora', 'app.asiento_manual') and n::int > 0), 9,
  'y la comparación no es en vacío');
select is_empty($$select rel, n from lee where rol = 'SEC' and n <> '0'$$, 'SEC no lee ninguna tabla ni vista: su pantalla solo usa funciones');
select is_empty($$select rol, rel, n from lee where rol in ('VEN-B', 'FIS-B', 'SEC-B') and rel in ('app.persona', 'app.vehiculo', 'app.operacion', 'app.concepto', 'app.caja', 'app.asiento_manual', 'v_ahorros', 'v_egresos', 'v_vehiculos', 'v_personas') and n <> '0'$$,
  'otra organización: no ve nada de A');
select pg_temp.como('FIS-B');
select is((select count(*)::int from public.ahorro_movimientos(pg_temp.v('juan'))), 0, 'ni por los movimientos de ahorro');
select matches(pg_temp.err($$select * from public.ahorro_de_persona(pg_temp.v('juan'))$$), '^P0002: ', 'ni por el saldo');
select is((select count(*)::int from public.ahorros_de_hoy()), 0, 'ni por los ahorros de hoy');

-- usuario_rol y la bitácora: cerradas a Fiscalización.
select pg_temp.como('FIS');
select is((select count(*)::int from app.usuario_rol), 0, 'FIS no ve usuarios ni roles');
select is((select count(*)::int from public.v_bitacora), 0, 'ni la bitácora (CTO, 30-dic)');
select is_empty($$select 1 from public.v_bitacora where tabla in ('trabajador', 'trabajador_contrato', 'planilla', 'planilla_linea', 'finiquito')$$, 'no los de trabajadores y planillas');
select matches(pg_temp.err('select * from public.listar_usuarios()'), '^42501: ', 'ni lista usuarios');
select pg_temp.como('VEN');
select is_empty($$select 1 from public.v_bitacora where tabla = 'usuario_rol'$$, 'VEN no ve esos cambios');
select pg_temp.como('CON');
select is((select count(*)::int from app.usuario_rol), 0, 'CON tampoco ve usuarios ni roles');
select is_empty($$select 1 from public.v_bitacora where tabla = 'usuario_rol'$$, 'ni sus cambios');
select pg_temp.como('ADM');
select ok((select count(*) from public.v_bitacora where tabla = 'usuario_rol') > 0, 'ADM sí');

-- ============================================================ CON gana lo de ADM
select pg_temp.como('CON');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2027 and mes = 1), 'en_revision')$$, 'CON pasa enero a revisión');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2027 and mes = 1), 'cerrado')$$, 'lo cierra');
select lives_ok($$select public.cambiar_estado_periodo((select id from public.v_periodos where anio = 2027 and mes = 1), 'abierto', 'corrección de prueba')$$, 'y lo reabre con motivo');
select lives_ok($$select public.anular_asiento_manual(pg_temp.v('manual'), 'error de carga')$$, 'CON anula un asiento manual de ayer');

-- ============================================================ lo propio de cada rol
select pg_temp.como('ADM');
select is_empty($$select r from unnest(array['VEN', 'SEC', 'FIS']) r
  where pg_temp.err(format('select public.guardar_concepto(''LIBRE'', ''Otro ingreso'', ''ingreso_libre'', ''NV'', null, false, true, false, ''{ADM,%s}'')', r)) !~ '^P0001: .*de ADM, CON o AUX'$$,
  'ningún concepto habilita a VEN, SEC ni FIS');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON}');
select pg_temp.como('VEN');
select matches(pg_temp.err($$select public.cobrar_hojas('c0000000-0000-0000-0000-000000000004', pg_temp.v('v2'), array['2027-06-14']::date[], null, 90)$$),
  '^42501: tu rol no está habilitado para cobrar', 'un concepto de hojas sin AUX tampoco lo vende VEN');
select pg_temp.como('ADM');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');

select pg_temp.como('CON');
select is((select count(*)::int from public.buscar_socios('Rojas')), 1, 'CON encuentra a quien no es socio');
select pg_temp.como('SEC');
select is_empty($$select 1 from public.buscar_socios('Rojas')$$, 'SEC no');

select pg_temp.como('VEN');
select is((select count(*)::int from app.obligacion), 1, 'VEN lee las deudas');
select is((select count(*)::int from public.ingresos_de_hoy() where pagador = 'Pagador Ficticio'), 1, 'y los ingresos de hoy de todos');
select is_empty($$select 1 from public.estado_configuracion() where clave = 'usuarios'$$, 'sin la fila de usuarios de la puesta en marcha');
select is(public.cobro_vehiculo(pg_temp.v('radio')) ->> 'motivo', 'tu rol no está habilitado para este cobro', 'a VEN solo se le ofrecen hojas');
select is(public.cobro_vehiculo(pg_temp.v('atrasado')) -> 'nivelacion' ->> 'motivo', 'tu rol no cobra la nivelación suelta: la cobra la ventanilla',
  'y se le dice por qué no cobra la nivelación');
select pg_temp.como('FIS');
select is((select count(*)::int from app.obligacion), 1, 'FIS lee las deudas');
select is((select count(*)::int from public.ingresos_de_hoy() where pagador = 'Pagador Ficticio'), 1, 'y los ingresos de hoy de todos');
select is_empty($$select 1 from public.estado_configuracion() where clave = 'usuarios'$$, 'sin la fila de usuarios');
select is((select count(*)::int from public.buscar_socios('Rojas')), 1, 'y encuentra a quien no es socio');
select pg_temp.como('CON');
select is((select count(*)::int from public.estado_configuracion() where clave = 'usuarios'), 1, 'CON sí ve la fila de usuarios');

-- Reimprimir sale de lo registrado: mover los usos a otros conceptos no le quita a SEC ni a VEN los recibos ya emitidos.
select pg_temp.como('CON');
select public.guardar_concepto('AHORRO2', 'Ahorro nuevo', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('HOJA2', 'Hoja nueva', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVA2', 'Nivelación nueva', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.fijar_uso_concepto('ahorro', 'AHORRO2'), public.fijar_uso_concepto('hoja', 'HOJA2'), public.fijar_uso_concepto('nivelacion', 'NIVA2');
select pg_temp.como('SEC');
select lives_ok($$select public.imprimir_recibos(array(select operacion_id from public.ahorro_movimientos(pg_temp.v('juan'))))$$,
  'SEC reimprime los ahorros aunque el uso esté en otro concepto');
select pg_temp.como('VEN');
select lives_ok($$select public.imprimir_recibos(public.recibos_de_grupo('c0000000-0000-0000-0000-000000000002'))$$,
  'VEN reimprime su hoja y la nivelación aunque los usos estén en otros conceptos');
select pg_temp.como('CON');
select public.fijar_uso_concepto('ahorro', 'AHORRO'), public.fijar_uso_concepto('hoja', 'HOJA'), public.fijar_uso_concepto('nivelacion', 'NIVA');

select pg_temp.como('ADM');
select public.anular_recibos(array[(select operacion_id from public.ahorro_movimientos(pg_temp.v('juan')) where importe = 20)], 'ahorro repetido');
select pg_temp.flush();
select pg_temp.como('SEC');
select results_eq($$select importe, anulado from public.ahorro_movimientos(pg_temp.v('juan')) order by importe$$,
  $$values (20.00, true), (30.00, false)$$, 'los movimientos marcan el ahorro anulado');

-- ============================================================ datos personales: un solo sitio
reset role;
create or replace function app.ve_datos_personales(p_rol app.rol) returns boolean language sql immutable set search_path = ''
as $$ select p_rol in ('ADM', 'CON') $$;
set local role authenticated;
select pg_temp.como('FIS');
select is((select count(*)::int from app.persona), 0, 'quitar a FIS de ve_datos_personales oculta las personas');
select is((select documento_enmascarado from public.buscar_socios('Juan') limit 1), null, 'el documento de la búsqueda');
select is_empty($$select 1 from public.buscar_socios('Rojas')$$, 'quien no es socio de la búsqueda');
select is_empty($$select 1 from public.v_bitacora where tabla = 'persona'$$, 'y la bitácora de personas');

select * from finish();
rollback;
