-- ROL-04 y ROL-05: qué puede cada uno de los seis roles. ADM y CON escriben (usuarios, roles y claves: solo ADM); AUX cobra y registra ahorro;
-- SEC solo ahorro; VEN vende hojas y ve todo; FIS ve todo y no cambia nada. La matriz está probada en tests/database/124_roles_matriz.test.sql.
-- Las funciones no se copian: se reescribe el texto exacto que cambia sobre su definición vigente (así no se pisa lo que agreguen otras migraciones),
-- y si el texto no aparece las veces esperadas la migración falla. `create or replace` conserva dueño, permisos y search_path.

-- Va después del cierre del día y del asiento manual: con el orden cambiado, pisarían las reescrituras y sus lecturas quedarían sin VEN y FIS.
do $do$
declare
  f text;
begin
  foreach f in array array['public.cierre_estado()', 'public.cierre_configuracion()', 'public.anular_asiento_manual(uuid,text)',
                           'public.asientos_manuales(date)', 'public.periodos_cierre(integer)'] loop
    if to_regprocedure(f) is null then
      raise exception 'roles: falta %; las migraciones 20270106100000_cierre_dia.sql y 20270107100000_asiento_manual.sql tienen que aplicarse antes que esta', f;
    end if;
  end loop;
end $do$;

create function pg_temp.reescribir(p_fn regprocedure, p_viejo text, p_nuevo text, p_veces int default 1)
returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_fn);
  v_n int := (length(v_def) - length(replace(v_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> p_veces then
    raise exception 'en % el texto «%» aparece % veces y se esperaban %', p_fn, p_viejo, v_n, p_veces;
  end if;
  execute replace(v_def, p_viejo, p_nuevo);
end $f$;

-- Cambia la lista de roles de la llamada a exigir_rol de cada función (nombres sin sobrecargas).
create function pg_temp.roles(p_fns text[], p_antes text, p_despues text)
returns void language plpgsql as $f$
declare
  f text;
begin
  foreach f in array p_fns loop
    perform pg_temp.reescribir(f::regproc::regprocedure, 'app.exigir_rol(' || p_antes || ')', 'app.exigir_rol(' || p_despues || ')');
  end loop;
end $f$;

-- ---- Quién ve qué ---------------------------------------------------------------------------------------------------------------------------------
-- Datos personales (documento, teléfono, fichas de personas y su bitácora). VEN y FIS los ven por el «ver todo» del CEO, pendiente de
-- confirmación: este es el único sitio que hay que cambiar (quitar 'VEN' y 'FIS' de la lista).
create function app.ve_datos_personales(p_rol app.rol) returns boolean language sql immutable set search_path = '' as
$f$ select p_rol in ('ADM', 'CON', 'VEN', 'FIS') $f$;

-- El delegado vende lo que la ventanilla: cuenta como AUX en los roles habilitados de un concepto (no abre ningún otro concepto).
create function app.rol_habilitado(p_roles app.rol[], p_rol app.rol) returns boolean language sql immutable set search_path = '' as
$f$ select p_rol = any (p_roles) or (p_rol = 'VEN' and 'AUX' = any (p_roles)) $f$;

revoke execute on function app.ve_datos_personales(app.rol), app.rol_habilitado(app.rol[], app.rol) from public, anon, authenticated;
grant execute on function app.ve_datos_personales(app.rol) to authenticated; -- la usan la política de personas y la de la bitácora

-- Ningún concepto habilita a SEC, VEN ni FIS: lo de ellos sale de la matriz, no del catálogo.
create or replace function app.roles_validos(p app.rol[]) returns boolean language sql immutable set search_path = '' as
$f$ select cardinality(p) >= 1 and count(r) = cardinality(p) and count(distinct r) = cardinality(p) and p <@ array['ADM', 'CON', 'AUX']::app.rol[] from unnest(p) r $f$;

-- Bitácora: solo ADM ve usuarios y roles; las filas de personas siguen a los datos personales.
create or replace function app.bitacora_ocultas(p_rol app.rol) returns text[] language sql immutable set search_path = '' as
$f$ select case when p_rol = 'ADM' then array[]::text[]
                when app.ve_datos_personales(p_rol) then array['usuario_rol']
                else array['usuario_rol', 'persona'] end $f$;

select pg_temp.reescribir('app.bitacora_texto'::regproc::regprocedure, $a$('AUX', 'Auxiliar de ventanilla'), $a$,
  $b$('AUX', 'Auxiliar de ventanilla'), ('SEC', 'Secretaría de ahorro'), ('VEN', 'Delegado'), ('FIS', 'Fiscalización'), $b$);

-- ---- Políticas y vistas de lectura: donde decía ADM o CON, ahora también VEN y FIS --------------------------------------------------------------
do $do$
declare
  c_patron constant text := $re$\((\( SELECT app\.rol_actual\(\) AS rol_actual\)|app\.rol_actual\(\)) = ANY \(ARRAY\['(ADM|CON)'::app\.rol, '(ADM|CON)'::app\.rol\]\)\)$re$;
  -- Misma forma que antes (solo crece la lista): así el planificador sigue evaluando primero la organización y un usuario sin acceso recibe 42501.
  c_nuevo constant text := $re$(\1 = ANY (ARRAY['ADM'::app.rol, 'CON'::app.rol, 'VEN'::app.rol, 'FIS'::app.rol]))$re$;
  r record;
begin
  for r in select tablename, policyname, qual from pg_policies where schemaname = 'app' and cmd = 'SELECT' and qual ~ c_patron loop
    execute format('alter policy %I on app.%I using (%s)', r.policyname, r.tablename,
                   regexp_replace(r.qual, c_patron, c_nuevo, 'g'));
  end loop;
  for r in select relname as viewname, pg_get_viewdef(oid) as def from pg_class
           where relnamespace = 'public'::regnamespace and relkind = 'v' and pg_get_viewdef(oid) ~ c_patron loop
    execute format('create or replace view public.%I with (security_invoker = true) as %s', r.viewname,
                   regexp_replace(r.def, c_patron, c_nuevo, 'g'));
  end loop;
end $do$;

-- Las personas van por el interruptor de datos personales.
alter policy persona_select on app.persona
  using (org_id = (select app.org_actual()) and (select app.ve_datos_personales((select app.rol_actual()))));

-- Lo que cualquiera de la organización leía: SEC no (su pantalla solo usa funciones).
do $do$
declare
  t text;
begin
  foreach t in array array['centro_costo', 'concepto', 'gestion', 'parametro_gestion', 'periodo', 'serie', 'serie_anio', 'tarifa'] loop
    execute format('alter policy %I on app.%I using (org_id = (select app.org_actual()) and (select app.rol_actual()) <> ''SEC'')', t || '_select', t);
  end loop;
end $do$;
alter policy org_select on app.org using (id = (select app.org_actual()) and (select app.rol_actual()) <> 'SEC');

-- ---- Consultas: también VEN y FIS --------------------------------------------------------------------------------------------------------------
select pg_temp.roles(array[
  'public.arqueo_datos', 'public.arqueo_detalle', 'public.arqueos_anteriores', 'public.bitacora', 'public.bitacora_opciones', 'public.caja_diaria',
  'public.cierre_configuracion', 'public.cierre_estado',
  'public.asientos_manuales', 'public.periodos_cierre', 'public.elegibilidad_canaston', 'public.estado_configuracion', 'public.ficha_obligacion', 'public.huellas_planes', 'public.kardex_vehiculo',
  'public.libro_diario', 'public.libro_mayor', 'public.libro_opciones', 'public.lista_obligaciones', 'public.movimientos_caja',
  'public.reporte_caja', 'public.reporte_ingresos', 'public.resumen_ingresos', 'public.semanas_sin_comprar', 'public.sin_resolver_plan',
  'public.sumas_y_saldos'], $a$'ADM', 'CON'$a$, $b$'ADM', 'CON', 'VEN', 'FIS'$b$);
select pg_temp.roles(array['public.tipos_cambio'], $a$'CON', 'ADM'$a$, $b$'CON', 'ADM', 'VEN', 'FIS'$b$);
select pg_temp.roles(array['public.tipo_cambio_del_dia'], $a$'CON', 'ADM'$a$, $b$'CON', 'ADM', 'AUX', 'SEC', 'VEN', 'FIS'$b$);
select pg_temp.roles(array['public.frecuencias_pendientes', 'public.ingresos_de_hoy', 'public.recibos_de_grupo', 'public.semanas_vehiculo',
  'public.ultimos_cobros'], $a$'ADM', 'CON', 'AUX'$a$, $b$'ADM', 'CON', 'AUX', 'VEN', 'FIS'$b$);
select pg_temp.reescribir('public.ingresos_de_hoy'::regproc::regprocedure, $a$v_rol in ('ADM', 'CON') or$a$, $b$v_rol in ('ADM', 'CON', 'VEN', 'FIS') or$b$);
-- La fila de usuarios de la puesta en marcha no es para quien solo mira (es el último `return next` antes de las deudas).
select pg_temp.reescribir('public.estado_configuracion'::regproc::regprocedure, $a$  return next;

  -- Deudas (opcional):$a$, $b$  if app.rol_actual() in ('ADM', 'CON') then return next; end if;

  -- Deudas (opcional):$b$);

-- Cambiar la clave propia: todos.
select pg_temp.roles(array['public.reservar_intento_clave', 'public.registrar_cambio_clave'], $a$'ADM', 'CON', 'AUX'$a$,
  $b$'ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS'$b$);

-- ---- CON gana lo que era solo de ADM, salvo usuarios, roles y claves -------------------------------------------------------------------------------
-- Series.
select pg_temp.roles(array['public.configurar_serie'], $a$'ADM'$a$, $b$'ADM', 'CON'$b$);
-- Reabrir un mes (el motivo sigue siendo obligatorio).
select pg_temp.reescribir('public.cambiar_estado_periodo'::regproc::regprocedure, $a$perform app.exigir_rol('ADM');$a$, '');
select pg_temp.reescribir('public.estado_configuracion'::regproc::regprocedure,
  'Administración debe reabrirlo', 'Contabilidad o Administración debe reabrirlo');
-- Anular recibos y asientos de otros días.
select pg_temp.reescribir('public.anular_recibos'::regproc::regprocedure, $a$    if v_rol = 'CON' and v_o.fecha <> v_hoy then
      raise exception 'El recibo % es del %: solo el administrador anula recibos de otros días.',
        app.recibo_ref(v_o.serie, v_o.numero, v_o.fecha, v_hoy), to_char(v_o.fecha, 'DD/MM/YYYY') using errcode = '42501';
    end if;
$a$, '');
select pg_temp.reescribir('public.recibos_anulables'::regproc::regprocedure, $a$ and (v_rol = 'ADM' or o.fecha = v_hoy)$a$, '');
select pg_temp.reescribir('public.recibos_anulables'::regproc::regprocedure,
  $a$when v_rol = 'CON' and o.fecha <> v_hoy then 'Es del ' || to_char(o.fecha, 'DD/MM/YYYY') || ': solo el administrador anula recibos de otros días.' end$a$,
  'end');
-- Ya nadie lee v_rol: primero la asignación y después la declaración, o la función intermedia no compila.
select pg_temp.reescribir('public.recibos_anulables'::regproc::regprocedure, E'  v_rol := app.rol_actual();\n', '');
select pg_temp.reescribir('public.recibos_anulables'::regproc::regprocedure, E'  v_rol app.rol;\n', '');
select pg_temp.reescribir(f, $a$  if app.rol_actual() = 'CON' and v_a.fecha <> v_hoy then
    raise exception 'solo el administrador anula un asiento de otro día' using errcode = '42501';
  end if;
$a$, '') from unnest(array['public.anular_asiento_obligacion', 'public.anular_asiento_manual']::regproc[]::regprocedure[]) f;
-- Corregir placa o titular cargados otro día.
select pg_temp.reescribir('public.corregir_placa'::regproc::regprocedure, 'perform app.exigir_correccion(p.created_at);', '');
select pg_temp.reescribir('public.corregir_titular'::regproc::regprocedure, 'perform app.exigir_correccion(t.created_at);', '');
drop function app.exigir_correccion(timestamptz);

-- ---- Delegado: vende hojas (con sus semanas atrasadas), sin ahorro, frecuencias ni nivelación suelta --------------------------------------------------
select pg_temp.roles(array['public.cobrar_hojas', 'app.cobrar'], $a$'ADM', 'CON', 'AUX'$a$, $b$'ADM', 'CON', 'AUX', 'VEN'$b$);
-- El ahorro dentro del cobro no cambia: exige que el concepto de ahorro habilite al rol (salvo AUX) y ningún concepto puede habilitar a VEN.
select pg_temp.reescribir('app.cobrar'::regproc::regprocedure, 'v_rol = any (v_con.roles_habilitados)', 'app.rol_habilitado(v_con.roles_habilitados, v_rol)');
select pg_temp.reescribir('app.cobrar'::regproc::regprocedure, 'v_rol = any (v_atr.roles_habilitados)', 'app.rol_habilitado(v_atr.roles_habilitados, v_rol)');

-- La pantalla de cobro. FIS la lee (no puede cobrar); al delegado solo le ofrece hojas.
select pg_temp.roles(array['public.cobro_vehiculo'], $a$'ADM', 'CON', 'AUX'$a$, $b$'ADM', 'CON', 'AUX', 'VEN', 'FIS'$b$);
select pg_temp.reescribir('public.cobro_vehiculo'::regproc::regprocedure,
  $a$when not (v_rol = any (k.roles_habilitados)) then 'tu rol no está habilitado para este cobro' end$a$,
  $b$when not app.rol_habilitado(k.roles_habilitados, v_rol) or (v_rol = 'VEN' and k.uso <> 'hoja') then 'tu rol no está habilitado para este cobro' end$b$);
select pg_temp.reescribir('public.cobro_vehiculo'::regproc::regprocedure,
  $a$when not (v_rol = any (k.roles_habilitados)) then 'tu rol no está habilitado para la nivelación' end$a$,
  $b$when not app.rol_habilitado(k.roles_habilitados, v_rol) then 'tu rol no está habilitado para la nivelación' end$b$);

select pg_temp.reescribir('public.cobro_vehiculo'::regproc::regprocedure, $a$'motivo', case when v_f.estado = 'falta' then v_n.motivo end));$a$,
  $b$'motivo', case when v_f.estado = 'falta' then coalesce(v_n.motivo, case when v_rol = 'VEN' then 'tu rol no cobra la nivelación suelta: la cobra la ventanilla' end) end));$b$);

-- Imprimir: el delegado, hojas y nivelación; la secretaria de ahorro, ahorros. FIS no (imprimir deja registro).
select pg_temp.roles(array['public.imprimir_recibos'], $a$'ADM', 'CON', 'AUX'$a$, $b$'ADM', 'CON', 'AUX', 'SEC', 'VEN'$b$);
select pg_temp.reescribir('public.imprimir_recibos'::regproc::regprocedure,
  $a$  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.sentido = 'salida') then$a$,
  $b$  if app.rol_actual() in ('SEC', 'VEN') and exists (
       -- Por lo que quedó registrado, no por el uso que hoy tiene el concepto (Contabilidad puede moverlo): el kardex para hojas y nivelación,
       -- la serie y la caja para el ahorro.
       select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and (o.sentido <> 'entrada' or not case app.rol_actual()
         when 'SEC' then o.serie = 'AH' and exists (select 1 from app.caja k where k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro')
         else exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
              or exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and c.tipo = 'nivelacion')
         end)) then
    raise exception 'tu rol no está habilitado para imprimir ese recibo' using errcode = '42501';
  end if;
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.sentido = 'salida') then$b$);

-- ---- Búsqueda de la ventanilla: quién ve personas no socias y documentos lo dice ve_datos_personales (SEC busca como AUX) ------------------------
select pg_temp.roles(array['public.buscar_socios'], $a$'ADM', 'CON', 'AUX'$a$, $b$'ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS'$b$);
select pg_temp.reescribir('public.buscar_socios'::regproc::regprocedure, $a$v_rol <> 'AUX' or pe.es_cliente$a$, $b$app.ve_datos_personales(v_rol) or pe.es_cliente$b$);
select pg_temp.reescribir('public.buscar_socios'::regproc::regprocedure, $a$v_rol <> 'AUX' and length(v_doc) >= 3$a$,
  'app.ve_datos_personales(v_rol) and length(v_doc) >= 3');
select pg_temp.reescribir('public.buscar_socios'::regproc::regprocedure, $a$case when v_rol = 'AUX' or pe.documento is null$a$,
  'case when not app.ve_datos_personales(v_rol) or pe.documento is null');

-- ---- Ahorro sin hoja: también AUX y SEC (sin devolución ni anulación) --------------------------------------------------------------------------
select pg_temp.roles(array['public.registrar_ahorro', 'public.ahorro_por_clave'], $a$'CON', 'ADM'$a$, $b$'CON', 'ADM', 'AUX', 'SEC'$b$);
select pg_temp.roles(array['public.ahorro_de_persona'], $a$'CON', 'ADM'$a$, $b$'CON', 'ADM', 'AUX', 'SEC', 'VEN', 'FIS'$b$);
-- Como en el cobro de hojas, AUX no necesita que el concepto de ahorro lo habilite (el constraint concepto_aux_solo_venta lo prohíbe).
select pg_temp.reescribir('public.registrar_ahorro'::regproc::regprocedure, 'if not (v_rol = any (v_conc.roles_habilitados)) then',
  $b$if v_rol not in ('AUX', 'SEC') and not (v_rol = any (v_conc.roles_habilitados)) then$b$);

-- Los ahorros de hoy sin hoja, como v_ahorros. AUX ve los que registró; los demás, todos.
create function public.ahorros_de_hoy()
returns table (operacion_id uuid, serie text, numero bigint, persona text, persona_codigo text, placa text, moneda text, total numeric,
               anulado boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $f$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  return query
  select o.id, o.serie, o.numero, p.nombre, p.codigo,
         (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
            and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
         o.moneda, o.total,
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id), o.created_at
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
  left join app.persona p on p.org_id = o.org_id and p.id = o.persona_id
  where o.org_id = v_org and o.sentido = 'entrada' and o.revierte_a is null and o.caja_destino_id is null and o.grupo_id is null
    and o.fecha = app.hoy(v_org) and (app.rol_actual() <> 'AUX' or o.creado_por = auth.uid())
  order by o.created_at desc, o.numero desc
  limit 50;
end $f$;

-- Los movimientos de ahorro de un socio (con y sin hoja). Lo anulado sale marcado; el saldo lo da ahorro_de_persona.
create function public.ahorro_movimientos(p_persona uuid)
returns table (operacion_id uuid, fecha date, serie text, numero bigint, moneda text, importe numeric, anulado boolean)
language plpgsql stable security definer set search_path = '' as $f$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN', 'FIS');
  return query
  select o.id, o.fecha, o.serie, o.numero, k.moneda, m.delta::numeric(18, 2),
         exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.tipo = 'ahorro'
  join app.caja_movimiento m on m.org_id = o.org_id and m.caja_id = k.id and m.operacion_id = o.id
  where o.org_id = v_org and o.persona_id = p_persona and o.revierte_a is null
  order by o.created_at desc, o.numero desc
  limit 200; -- shortcut: los 200 últimos (unos 4 años de ahorro semanal); paginar si alguien necesita más
end $f$;

revoke execute on function public.ahorros_de_hoy(), public.ahorro_movimientos(uuid) from public, anon;
grant execute on function public.ahorros_de_hoy(), public.ahorro_movimientos(uuid) to authenticated;

select pg_temp.reescribir('public.guardar_concepto'::regproc::regprocedure, 'sin nulos ni repetidos', 'sin nulos ni repetidos, de ADM, CON o AUX');

drop function pg_temp.reescribir(regprocedure, text, text, int), pg_temp.roles(text[], text, text);
