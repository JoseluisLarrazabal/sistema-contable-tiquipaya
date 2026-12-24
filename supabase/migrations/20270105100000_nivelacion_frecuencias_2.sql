-- KAR-03 y AUX-02 (docs/plan-nivelacion-frecuencias-2.md):
--   A. se nivelan todas las gestiones que se deben, de la más antigua a la más nueva;
--   B. varias semanas de frecuencia salen en un solo recibo (el kardex guarda una fila por semana);
--   C. radiomóviles y volquetas siguen la misma regla que las hojas (48, o 52 sin ninguna; bloqueo, nivelación, previas y Canastón).
--      El pago anual desaparece: su concepto pasa a ser la frecuencia semanal de volquetas.
-- Las funciones redefinidas parten de su última definición.

-- ---------- kardex de cobros ----------
-- Un recibo de varias semanas tiene una fila por semana: la clave deja de ser la operación.
alter table app.kardex_cobro drop constraint kardex_cobro_pkey;
alter table app.kardex_cobro add column id bigint generated always as identity primary key;
alter table app.kardex_cobro add constraint kardex_cobro_operacion_semana unique nulls not distinct (operacion_id, gestion, semana);
-- tipo: el uso del concepto; 'nivelacion' es la de las hojas. Sin semana = nivelación por cantidad; con semana = semana ya transcurrida de una
-- hoja de ruta, cobrada con la nivelación y sin hoja (cuenta como cualquier semana comprada). 'frecuencia_anual' solo queda para
-- las filas ya cargadas en bases de demostración (producción no tiene pagos anuales): se leen, se anulan y cubren las 52 semanas.
alter table app.kardex_cobro drop constraint kardex_cobro_tipo_check;
alter table app.kardex_cobro drop constraint kardex_cobro_check;
alter table app.kardex_cobro drop constraint kardex_cobro_check1;
alter table app.kardex_cobro add constraint kardex_cobro_tipo_check check (tipo in ('nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta', 'frecuencia_anual'));
alter table app.kardex_cobro add constraint kardex_cobro_semana_tipo check (semana is null or tipo in ('nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta'));
alter table app.kardex_cobro add constraint kardex_cobro_semana_cantidad check (semana is null or cantidad = 1);
-- Una semana se paga una sola vez aunque el vehículo cambie de modalidad.
drop index app.kardex_cobro_semanal;
create unique index kardex_cobro_semanal on app.kardex_cobro (org_id, vehiculo_id, gestion, semana) where semana is not null and anulada_por is null;
drop index app.kardex_cobro_nivelacion;
create index kardex_cobro_nivelacion on app.kardex_cobro (org_id, vehiculo_id, gestion) where semana is null and anulada_por is null;

-- Semanas pagadas y vigentes, con cualquier modalidad: la única lectura de "esta semana ya está pagada".
create view app.semana_pagada with (security_invoker = true) as
  select h.org_id, h.vehiculo_id, h.gestion, h.semana, h.operacion_id from app.kardex_hoja h where h.anulada_por is null
  union all
  select c.org_id, c.vehiculo_id, c.gestion, c.semana, c.operacion_id from app.kardex_cobro c where c.anulada_por is null and c.semana is not null;


alter table app.concepto drop constraint concepto_uso_valor;
alter table app.concepto drop constraint concepto_uso_naturaleza;
CREATE OR REPLACE FUNCTION app.concepto_uso_validar()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.serie in ('CXC', 'CXP') then
    raise exception 'la serie % es de las deudas: elige otra serie para el concepto', new.serie using errcode = 'P0001';
  end if;
  if new.uso is not null and not (
       (new.uso = 'ahorro' and new.naturaleza = 'ahorro' and new.importe_libre)
       or (new.uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta') and new.naturaleza in ('ingreso_libre', 'ingreso_restringido') and not new.importe_libre)
       or (new.uso = 'deuda_entrada' and new.naturaleza = 'cobro_cxc' and new.importe_libre and new.serie not in ('HR', 'AH', 'EG'))
       or (new.uso = 'deuda_salida' and new.naturaleza = 'egreso' and new.importe_libre and new.serie = 'EG')) then
    raise exception 'el uso hoja exige un concepto de ingreso (libre o restringido) con tarifa (importe_libre = false), igual que nivelacion, frecuencia_semanal y '
      'frecuencia_volqueta; el uso ahorro, naturaleza ahorro con importe libre; deuda_entrada, naturaleza cobro_cxc con importe libre y una serie que no sea HR, AH ni EG; '
      'deuda_salida, naturaleza egreso con importe libre y serie EG. Quita o mueve el uso con fijar_uso_concepto' using errcode = 'P0001';
  end if;
  return new;
end $function$;

-- El concepto del pago anual queda sin uso e inactivo (conserva su tarifa y su historial): con ese precio no se puede vender por semana, y activo
-- se podría cobrar en Otros ingresos sin quedar en el kardex. La volqueta se cobra cuando Contabilidad tenga un concepto con el precio semanal y el
-- uso «frecuencia_volqueta».
update app.concepto set uso = null, activo = false where uso = 'frecuencia_anual';
alter table app.concepto add constraint concepto_uso_valor
  check (uso in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta', 'deuda_entrada', 'deuda_salida'));
alter table app.concepto add constraint concepto_uso_naturaleza check (uso is null
  or (uso = 'ahorro' and naturaleza = 'ahorro' and importe_libre)
  or (uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta') and naturaleza in ('ingreso_libre', 'ingreso_restringido') and not importe_libre)
  or (uso = 'deuda_entrada' and naturaleza = 'cobro_cxc' and importe_libre and serie not in ('HR', 'AH', 'EG'))
  or (uso = 'deuda_salida' and naturaleza = 'egreso' and importe_libre and serie = 'EG'));

CREATE OR REPLACE FUNCTION app.cobra_modalidad(p_modalidad text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ select case p_modalidad when 'hoja_ruta' then 'hoja' when 'camioneta' then 'hoja' when 'radio_movil' then 'frecuencia_semanal'
                              when 'volqueta' then 'frecuencia_volqueta' end $function$;

CREATE OR REPLACE FUNCTION public.fijar_uso_concepto(p_uso text, p_concepto text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
  v_otro text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_uso is null or p_uso not in ('hoja', 'ahorro', 'nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta', 'deuda_entrada', 'deuda_salida') then
    raise exception 'uso inválido: hoja, ahorro, nivelacion, frecuencia_semanal, frecuencia_volqueta, deuda_entrada o deuda_salida' using errcode = 'P0001';
  end if;
  -- Dos cambios del mismo uso se serializan: el segundo ve el resultado del primero.
  perform pg_advisory_xact_lock(hashtextextended('concepto_uso:' || v_org::text, 0));
  -- Todos los conceptos afectados (el destino y el que hoy tiene el uso) se bloquean juntos y por id: un solo orden, sin deadlock con el cobro.
  perform 1 from app.concepto k where k.org_id = v_org and (k.codigo = p_concepto or k.uso = p_uso) order by k.id for update;
  if p_concepto is not null then
    select k.id into v_id from app.concepto k where k.org_id = v_org and k.codigo = p_concepto;
    if not found then
      raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
    end if;
  end if;
  if v_id is not null then
    select k.uso into v_otro from app.concepto k where k.id = v_id;
    if v_otro is not null and v_otro <> p_uso then
      raise exception 'el concepto % ya tiene el uso %: quítalo primero con fijar_uso_concepto(''%'', null)', p_concepto, v_otro, v_otro using errcode = 'P0001';
    end if;
  end if;
  update app.concepto set uso = null where org_id = v_org and uso = p_uso and id is distinct from v_id;
  if v_id is not null then
    update app.concepto set uso = p_uso where id = v_id;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.estado_configuracion()
 RETURNS TABLE(clave text, titulo text, ok boolean, aviso boolean, detalle text, ruta text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_n int;
  v_a int;
  v_b int;
  v_c int;
  v_d int;
  v_m int;
  v_txt text;
  v_plan uuid;
  v_pest text;
  v_pmes int;
  v_prob text[];
  v_rep text;
  v_listo boolean;
  v_hay boolean;
  v_nrep int;
  s record;
  kc app.concepto;
  fc app.centro_costo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy();

  -- Gestión abierta que cubre hoy y, dentro de ella, un periodo abierto que contenga hoy (cobrar exige el periodo, no solo la gestión).
  select g.anio::text, p.estado::text, p.mes into v_txt, v_pest, v_pmes
  from app.gestion g left join app.periodo p on p.org_id = g.org_id and p.gestion_id = g.id and v_hoy between p.fecha_inicio and p.fecha_fin
  where g.org_id = v_org and g.estado = 'abierto' and v_hoy between g.fecha_inicio and g.fecha_fin;
  clave := 'gestion'; titulo := 'Gestión contable abierta'; ruta := '/configuracion/gestion'; aviso := false;
  ok := v_txt is not null and v_pest = 'abierto';
  detalle := case when v_txt is null then 'No hay una gestión abierta que cubra hoy.'
                  when v_pest is distinct from 'abierto' then 'El periodo de hoy (' || lpad(coalesce(v_pmes, 0)::text, 2, '0') || '/' || v_txt || ') '
                       || case v_pest when 'cerrado' then 'está cerrado: Administración debe reabrirlo para poder cobrar.'
                                      when 'en_revision' then 'está en revisión: devuélvelo a abierto para poder cobrar.'
                                      else 'no existe: revisa la gestión.' end
                  else 'Gestión ' || v_txt || ' abierta, con el periodo de hoy abierto.' end;
  return next;

  -- Plan de cuentas que rige hoy.
  select p.codigo, p.id into v_txt, v_plan from app.plan_cuentas p
  where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1;
  clave := 'plan'; titulo := 'Plan de cuentas activo'; ruta := '/configuracion/plan'; aviso := false;
  ok := v_txt is not null;
  detalle := case when ok then 'Plan «' || v_txt || '» vigente.' else 'Ningún plan de cuentas está activo.' end;
  return next;

  -- Series con número inicial confirmado: existir en app.serie ya significa que alguien lo fijó con configurar_serie.
  for s in select * from (values ('HR', 'hojas de ruta'), ('AH', 'ahorro'), ('MV', 'materiales y otros cobros'), ('EG', 'egresos')) t (codigo, uso) loop
    select case when e.anual and e.anio < extract(year from v_hoy) then 0 else e.ultimo end into v_n from app.serie e where e.org_id = v_org and e.codigo = s.codigo;
    clave := 'serie_' || lower(s.codigo); titulo := 'Serie ' || s.codigo || ' (' || s.uso || ')'; ruta := '/configuracion/series'; aviso := false;
    ok := v_n is not null;
    detalle := case when ok then 'El próximo recibo será el N.º ' || (v_n + 1) || '.' else 'Falta fijar el número inicial.' end;
    return next;
  end loop;

  -- Cajas: ingresos y ahorro en Bs son las que usa la ventanilla. Aviso: una caja cuya cuenta no sirve en el plan vigente.
  select count(*) filter (where c.tipo = 'ingresos' and c.moneda = 'BOB'),
         count(*) filter (where c.tipo = 'ahorro' and c.moneda = 'BOB'),
         count(*) filter (where c.tipo <> 'banco')
    into v_a, v_b, v_n from app.caja c where c.org_id = v_org;
  -- Cuenta ausente o no imputable en el plan vigente (v_c) y cuenta en otra moneda que la caja (v_m).
  select count(*) filter (where not exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.imputable and u.activa)),
         count(*) filter (where exists (select 1 from app.cuenta u where u.org_id = v_org and u.plan_id = v_plan and u.codigo = c.cuenta_codigo and u.moneda <> c.moneda))
    into v_c, v_m from app.caja c where c.org_id = v_org and c.tipo <> 'banco' and v_plan is not null;
  clave := 'cajas'; titulo := 'Cajas de ingresos y de ahorro (Bs)'; ruta := '/configuracion/cajas';
  ok := v_a > 0 and v_b > 0;
  aviso := ok and (v_c > 0 or v_m > 0);
  detalle := case when not ok then 'Faltan: ' || concat_ws(' y ', case when v_a = 0 then 'caja de ingresos en Bs' end, case when v_b = 0 then 'caja de ahorro en Bs' end) || '.'
                  when aviso then concat_ws(' ', case when v_c > 0 then v_c || ' caja(s) usan una cuenta que no existe o no es imputable en el plan vigente.' end,
                                                 case when v_m > 0 then v_m || ' caja(s) usan una cuenta de otra moneda que la caja.' end)
                  else v_n || ' caja(s) configuradas.' end;
  return next;

  select count(*) into v_n from app.centro_costo f where f.org_id = v_org and f.vigente_desde <= v_hoy and (f.vigente_hasta is null or f.vigente_hasta >= v_hoy);
  clave := 'fondos'; titulo := 'Fondos'; ruta := '/configuracion/fondos'; aviso := false;
  ok := v_n > 0;
  detalle := case when ok then v_n || ' fondo(s) vigentes.' else 'No hay fondos vigentes.' end;
  return next;

  select count(*) into v_n from app.linea l where l.org_id = v_org;
  clave := 'lineas'; titulo := 'Líneas'; ruta := '/configuracion/lineas'; aviso := false;
  ok := v_n > 0;
  detalle := case when ok then v_n || ' línea(s).' else 'No hay líneas registradas.' end;
  return next;

  -- Conceptos activos: cada uno necesita regla contable vigente del sentido que usa (cobros: entrada; egresos: salida)
  -- y, si no es de importe libre, tarifa vigente. El sentido solo se exige a las naturalezas que lo fijan.
  select count(*),
         count(*) filter (where not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy)),
         count(*) filter (where not k.importe_libre and not exists (select 1 from app.tarifa t where t.org_id = k.org_id and t.concepto_id = k.id and t.vigente_desde <= v_hoy)),
         count(*) filter (where exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy)
                            and not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy
                                              and r.sentido = case when k.naturaleza = 'egreso' then 'salida' else 'entrada' end)
                            and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'material', 'cobro_cxc', 'aporte_patrimonial', 'ahorro', 'egreso'))
    into v_n, v_a, v_b, v_d from app.concepto k where k.org_id = v_org and k.activo;
  clave := 'conceptos'; titulo := 'Conceptos con regla contable y tarifa'; ruta := '/configuracion/conceptos'; aviso := false;
  ok := v_n > 0 and v_a = 0 and v_b = 0 and v_d = 0;
  select count(*) into v_nrep from app.concepto k where k.org_id = v_org and k.activo and app.reparto_no_suma(v_org, k.id, v_hoy) is not null;
  aviso := ok and v_nrep > 0;
  detalle := case when v_n = 0 then 'No hay conceptos activos.'
                  when ok then v_n || ' concepto(s) activos, todos con regla' || (case when exists (select 1 from app.concepto z where z.org_id = v_org and z.activo and not z.importe_libre) then ' y tarifa' else '' end) || '.'
                       || case when aviso then ' Aviso: ' || v_nrep || ' con un reparto por fondo que no suma la tarifa vigente (sus cobros quedan pendientes).' else '' end
                  else concat_ws(' · ', case when v_a > 0 then v_a || ' sin regla vigente' end,
                                        case when v_d > 0 then v_d || ' con regla del sentido contrario (los cobros usan «entrada»; los egresos, «salida»)' end,
                                        case when v_b > 0 then v_b || ' sin tarifa vigente' end) || '.' end;
  return next;

  -- Concepto de la hoja y del ahorro: lo que cobrar_hojas exige de ellos. AUX es el rol de la ventanilla: la hoja debe estar habilitada para AUX;
  -- el ahorro no (cobrar_hojas exime a AUX de su habilitación: solo ahorra dentro del cobro, y el constraint concepto_aux_solo_venta lo prohíbe).
  for s in select * from (values ('hoja', 'Concepto de la hoja de ruta (uso «hoja»)', null), ('ahorro', 'Concepto del ahorro (uso «ahorro»)', null),
                                 ('nivelacion', 'Concepto de la nivelación (uso «nivelacion»)', null),
                                 ('frecuencia_semanal', 'Concepto de la frecuencia semanal (uso «frecuencia_semanal»)', 'radio_movil'),
                                 ('frecuencia_volqueta', 'Concepto de la frecuencia de volquetas (uso «frecuencia_volqueta»)', 'volqueta')) t (uso, tit, modalidad) loop
    select * into kc from app.concepto z where z.org_id = v_org and z.uso = s.uso and z.activo;
    clave := 'uso_' || s.uso; titulo := s.tit; ruta := '/configuracion/conceptos'; aviso := false;
    v_prob := array[]::text[];
    if found then
      if s.uso <> 'ahorro' and not ('AUX'::app.rol = any (kc.roles_habilitados)) then
        v_prob := v_prob || 'no está habilitado para la ventanilla (AUX): habilítalo en el concepto'::text;
      end if;
      if kc.centro_costo_id is not null then
        select * into fc from app.centro_costo z where z.org_id = v_org and z.id = kc.centro_costo_id;
        if fc.vigente_desde > v_hoy or fc.vigente_hasta < v_hoy then
          v_prob := v_prob || ('su fondo por defecto ' || fc.codigo || ' no está vigente hoy (rige del ' || to_char(fc.vigente_desde, 'DD/MM/YYYY')
                     || coalesce(' al ' || to_char(fc.vigente_hasta, 'DD/MM/YYYY'), ' en adelante') || '): elige otro fondo en el concepto o crea uno vigente');
        end if;
      end if;
      if s.uso <> 'ahorro' and not exists (select 1 from app.tarifa t where t.org_id = v_org and t.concepto_id = kc.id and t.vigente_desde <= v_hoy) then
        v_prob := v_prob || 'no tiene una tarifa vigente: créala en el concepto'::text;
      end if;
      if not exists (select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = v_org and r.concepto_id = kc.id and r.sentido = 'entrada'
                       and r.vigente_desde <= v_hoy and (r.moneda is null or r.moneda = 'BOB')) then
        v_prob := v_prob || 'no tiene una regla contable de entrada vigente en Bs: créala en el concepto'::text;
      end if;
    end if;
    v_listo := kc.id is not null and cardinality(v_prob) = 0;
    -- Frecuencias: solo hacen falta si hay vehículos de esa modalidad; sin concepto listo es un aviso, no un bloqueo.
    v_hay := s.modalidad is not null and exists (select 1 from app.vehiculo ve where ve.org_id = v_org and ve.modalidad = s.modalidad and ve.baja_fecha is null);
    ok := v_listo or s.modalidad is not null;
    v_rep := case when kc.id is not null then app.reparto_no_suma(v_org, kc.id, v_hoy) end;
    aviso := (v_listo and v_rep is not null) or (not v_listo and v_hay);
    detalle := case when not v_listo and s.modalidad is not null and not v_hay then 'No hay vehículos de esta modalidad: no hace falta.'
                    when not v_listo and s.modalidad is not null and kc.id is null then 'Aviso: hay vehículos de esta modalidad y ningún concepto activo tiene este uso.'
                    when not v_listo and s.modalidad is not null then 'Aviso: hay vehículos de esta modalidad y el concepto ' || kc.codigo || ' ' || array_to_string(v_prob, '; y ') || '.'
                    when kc.id is null then 'Ningún concepto activo tiene este uso.'
                    when aviso then 'Concepto ' || kc.codigo || '. Aviso: ' || v_rep || ' (los cobros quedan pendientes hasta corregir la regla).'
                    when ok then 'Concepto ' || kc.codigo || '.'
                    else 'El concepto ' || kc.codigo || ' ' || array_to_string(v_prob, '; y ') || '.' end;
    return next;
  end loop;

  -- Traspasos y ahorro en dólares (BAN-01): no hacen falta para cobrar, así que solo aparecen si hay con qué usarlos y, sin configurar, avisan.
  if exists (select 1 from app.caja c where c.org_id = v_org and (c.tipo = 'banco' or (c.tipo = 'ingresos' and c.moneda = 'USD'))) then
    select * into kc from app.concepto z where z.org_id = v_org and z.naturaleza = 'traspaso' and z.activo order by z.codigo limit 1;
    v_listo := kc.id is not null
      and (select count(*) from app.concepto z where z.org_id = v_org and z.naturaleza = 'traspaso' and z.activo) = 1
      and exists (select 1 from app.regla_contable r join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.importe = 'diferencia_cambio'
                  where r.org_id = v_org and r.concepto_id = kc.id and r.sentido = 'salida' and r.moneda is null and r.reemplazada_en is null
                    and r.vigente_desde <= v_hoy);
    clave := 'traspasos'; titulo := 'Traspasos entre cajas y bancos'; ruta := '/configuracion/traspasos'; ok := true; aviso := not v_listo;
    detalle := case when v_listo then 'Concepto ' || kc.codigo || '.'
                    else 'Aviso: hay cuentas de banco o cajas en dólares y los traspasos todavía no se pueden registrar: falta su cuenta de diferencia de cambio.' end;
    return next;
  end if;
  if exists (select 1 from app.caja c where c.org_id = v_org and c.tipo = 'ahorro' and c.moneda = 'USD') then
    v_listo := exists (
      select 1 from app.concepto k
      join app.regla_contable r on r.org_id = k.org_id and r.concepto_id = k.id and r.sentido = 'entrada' and r.reemplazada_en is null
        and (r.moneda = 'USD' or r.moneda is null) and r.vigente_desde <= v_hoy
      join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id and l.lado = 'haber'
      join app.cuenta u on u.org_id = k.org_id and u.plan_id = v_plan and u.codigo = l.cuenta_codigo and u.moneda = 'USD'
      where k.org_id = v_org and k.uso = 'ahorro' and k.activo);
    clave := 'ahorro_usd'; titulo := 'Ahorro en dólares'; ruta := '/configuracion/traspasos'; ok := true; aviso := not v_listo;
    detalle := case when v_listo then 'La cuenta del ahorro en dólares está configurada.'
                    else 'Aviso: hay una caja de ahorro en dólares y falta la cuenta donde se registra: esos ahorros quedarían sin asiento.' end;
    return next;
  end if;

  -- Usuarios: hace falta al menos un ADM y un AUX; sin CON es solo aviso.
  select count(*) filter (where u.rol = 'ADM'), count(*) filter (where u.rol = 'CON'), count(*) filter (where u.rol = 'AUX')
    into v_a, v_b, v_c from app.usuario_rol u where u.org_id = v_org and u.activo;
  clave := 'usuarios'; titulo := 'Usuarios con rol'; ruta := '/configuracion/usuarios';
  ok := v_a > 0 and v_c > 0;
  aviso := ok and v_b = 0;
  detalle := 'ADM ' || v_a || ' · CON ' || v_b || ' · AUX ' || v_c || case when not ok then '. Hace falta al menos un ADM y un AUX.' when aviso then '. Sin usuario de Contabilidad.' else '.' end;
  return next;

  -- Deudas (opcional): solo aparece si algo de ellas está configurado; avisa si quedó a medias.
  select count(*) into v_a from app.concepto k where k.org_id = v_org and k.activo and k.uso in ('deuda_entrada', 'deuda_salida');
  select count(*) into v_b from app.cuenta_deuda d where d.org_id = v_org;
  if v_a > 0 or v_b > 0 then
    clave := 'deudas'; titulo := 'Cuentas por cobrar y por pagar'; ruta := case when v_b = 0 then '/configuracion/plan' else '/configuracion/conceptos' end;
    ok := true; aviso := v_a < 2 or v_b = 0;
    detalle := case when v_b = 0 then 'Aviso: hay un concepto de deudas y ninguna cuenta marcada como cuenta de deudas.'
                    when v_a < 2 then 'Aviso: hay cuentas de deudas y falta un concepto activo con uso «deuda_entrada» o «deuda_salida».'
                    else v_b || ' cuenta(s) de deudas y sus dos conceptos.' end;
    return next;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION app.bitacora_texto(p_valor text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(
    (select e.n from (values
      ('ADM', 'Administración'), ('CON', 'Contabilidad'), ('AUX', 'Auxiliar de ventanilla'), ('hoja_ruta', 'Hoja de ruta'), ('camioneta', 'Camioneta'),
      ('radio_movil', 'Radiomóvil'), ('volqueta', 'Volqueta'), ('natural', 'Persona natural'), ('juridica', 'Persona jurídica'), ('deudora', 'Deudora'),
      ('acreedora', 'Acreedora'), ('abierto', 'Abierto'), ('en_revision', 'En revisión'), ('cerrado', 'Cerrado'), ('entrada', 'Entrada'), ('salida', 'Salida'),
      ('ingresos', 'Ingresos'), ('ahorro', 'Ahorro'), ('banco', 'Banco'), ('debe', 'Debe'), ('haber', 'Haber'), ('BOB', 'Bs'), ('USD', 'Dólares'),
      ('ingreso_libre', 'Ingreso libre'), ('ingreso_restringido', 'Ingreso restringido'), ('egreso', 'Egreso'), ('material', 'Material'), ('garantia', 'Garantía'),
      ('aporte_patrimonial', 'Aporte patrimonial'), ('hoja', 'Hoja de ruta'), ('nivelacion', 'Nivelación'), ('frecuencia_semanal', 'Frecuencia semanal'),
      ('frecuencia_volqueta', 'Frecuencia de volquetas'), ('frecuencia_anual', 'Frecuencia anual')) e (k, n) where e.k = p_valor),
    case when p_valor ~ '^[a-z]+(_[a-z]+)+$' then upper(left(replace(p_valor, '_', ' '), 1)) || substr(replace(p_valor, '_', ' '), 2) else p_valor end)
$function$;

CREATE OR REPLACE FUNCTION app.faltante_hojas_a(p_org uuid, p_vehiculo uuid, p_gestion integer, p_extra integer DEFAULT 0, p_corte date DEFAULT NULL::date, p_limite date DEFAULT NULL::date)
 RETURNS TABLE(estado text, base integer, nivelado integer, minimo integer, faltante integer, exento boolean, previas integer, tarde integer, motivo text)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_prev app.hoja_previa;
  v_ini date := app.inicio_gestion(p_org, p_gestion);
  v_min int;
  v_cero int;
begin
  select * into v_prev from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion;
  select coalesce(max(pg.minimo_hojas), 48), coalesce(max(pg.minimo_hojas_cero), 52) into v_min, v_cero
  from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = p_org and g.anio = p_gestion;
  if v_prev.exento then
    return query select 'al_dia', 0, 0, 0, 0, true, 0, 0, v_prev.motivo;
    return;
  end if;
  if v_prev.vehiculo_id is null then
    if (select (o.created_at at time zone o.zona_horaria)::date from app.org o where o.id = p_org) > v_ini then
      return query select 'sin_datos', 0, 0, 0, 0, false, 0, 0, null::text;
      return;
    end if;
    if (select (v.created_at at time zone o.zona_horaria)::date from app.vehiculo v join app.org o on o.id = v.org_id
        where v.org_id = p_org and v.id = p_vehiculo) > v_ini + 363 then
      -- Una baja y un alta con la misma placa no es un vehículo nuevo: si esa placa ya circulaba en la gestión, la contadora carga lo que corresponda.
      -- Cargado tarde: su placa o su titular ya valían antes del fin de G. Y una baja y un alta con la misma placa tampoco es un vehículo nuevo.
      if exists (select 1 from app.vehiculo_placa x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.titularidad x where x.org_id = p_org and x.vehiculo_id = p_vehiculo and x.vigente_desde <= v_ini + 363)
         or exists (select 1 from app.vehiculo_placa mp join app.vehiculo_placa vp on vp.org_id = mp.org_id and vp.placa = mp.placa and vp.vehiculo_id <> mp.vehiculo_id
                 where mp.org_id = p_org and mp.vehiculo_id = p_vehiculo and vp.vigente_desde <= v_ini + 363
                   and (vp.vigente_hasta is null or vp.vigente_hasta >= v_ini)) then
        return query select 'sin_datos', 0, 0, 0, 0, false, 0, 0, null::text;
        return;
      end if;
      return query select 'al_dia', 0, 0, 0, 0, true, 0, 0, 'El vehículo se registró después de terminar la gestión'::text;
      return;
    end if;
  end if;
  return query
  select case when x.faltante > 0 then 'falta' else 'al_dia' end, x.base, x.nivelado, x.minimo, x.faltante, false, coalesce(v_prev.hojas, 0), x.tarde, null::text
  from (select b.base, n.nivelado, n.tarde, m.minimo, greatest(0, m.minimo - b.base - n.nivelado) as faltante
        from (select coalesce(v_prev.hojas, 0) + p_extra
                     + (select count(*)::int from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
                        where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion
                          and (p_corte is null or o.fecha <= p_corte)) as base) b
        cross join (select coalesce(sum(q.n) filter (where p_limite is null or o.fecha <= p_limite), 0)::int as nivelado,
                           coalesce(sum(q.n) filter (where p_limite is not null and o.fecha > p_limite), 0)::int as tarde
                    from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
                    cross join lateral (select case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end as n) q
                    where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana is null and c.anulada_por is null
                      and (p_corte is null or o.fecha <= p_corte)) n
        cross join lateral (select case when b.base = 0 then v_cero else v_min end as minimo) m) x;
end $function$;

-- Lo que un vehículo debe antes de la gestión p_antes, de todas las gestiones con datos (previas cargadas o cubiertas por el sistema).
-- La inmediata anterior sin datos también sale ('sin_datos', bloquea); una más antigua sin datos no: esa deuda no se inventa.
-- p_extra son las semanas de p_antes - 1 que se compran en el mismo cobro.
create function app.hojas_debidas(p_org uuid, p_vehiculo uuid, p_antes int, p_extra int default 0)
returns table (gestion int, estado text, faltante int)
language sql stable set search_path = '' as $function$
  select g.g, f.estado, f.faltante
  from (select hp.gestion as g from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion < p_antes
        union
        select generate_series(extract(year from o.created_at at time zone o.zona_horaria)::int, p_antes - 1) from app.org o where o.id = p_org
        union
        select p_antes - 1) g
  cross join lateral app.faltante_hojas_a(p_org, p_vehiculo, g.g, case when g.g = p_antes - 1 then p_extra else 0 end) f
  where f.estado = 'falta' or (f.estado = 'sin_datos' and g.g = p_antes - 1)
  order by g.g
$function$;
revoke execute on function app.hojas_debidas(uuid, uuid, int, int) from public, anon, authenticated;

-- Vuelta de una inactividad total: quien no compró ninguna semana en p_gestion - 1 (previas incluidas; nivelarla no cuenta) paga también las
-- semanas de p_gestion anteriores a la semana en que vuelve, hayan estado o no vigentes su placa o su titularidad (se paga el tiempo sin trabajar).
-- Volver es comprar una semana en curso o futura el día de la operación: pagar solo atrasadas no cuenta. De esas ventas, sea L la primera vigente
-- (menor seq): la vuelta es la menor fecha entre las vigentes y las anuladas después de L (anular la primera no la mueve, solo vuelve a exigir lo
-- anulado); las que ya estaban anuladas al hacer L no cuentan. Sin ninguna vigente, hoy. Devuelve las que todavía no están pagadas.
create function app.semanas_retorno(p_org uuid, p_vehiculo uuid, p_gestion int, p_hoy date)
returns table (semana int)
language sql stable set search_path = '' as $function$
  with ventas as (
    select o.fecha, o.seq, m.anulada_por
    from (select h.operacion_id, h.semana, h.anulada_por from app.kardex_hoja h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion
          union all
          select c.operacion_id, c.semana, c.anulada_por from app.kardex_cobro c
          where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana is not null) m
    join app.operacion o on o.org_id = p_org and o.id = m.operacion_id
    where app.lunes_de(p_org, p_gestion, m.semana) >= o.fecha - (extract(isodow from o.fecha)::int - 1))
  select s.n
  from (select coalesce((select min(v.fecha) from ventas v left join app.operacion a on a.org_id = p_org and a.id = v.anulada_por
                         where v.anulada_por is null or a.seq > (select min(l.seq) from ventas l where l.anulada_por is null)), p_hoy) as d) f
  cross join generate_series(1, 52) s(n)
  where app.lunes_de(p_org, p_gestion, s.n) < f.d - (extract(isodow from f.d)::int - 1)
    and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = s.n)
    -- exento (también el incorporado después) y sin datos no entran
    and exists (select 1 from app.faltante_hojas_a(p_org, p_vehiculo, p_gestion - 1) g where not g.exento and g.estado <> 'sin_datos' and g.base = 0)
    -- Con semanas de p_gestion del sistema anterior, niveladas o pagadas por año no se sabe cuáles son: no se exige ninguna.
    and not exists (select 1 from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion and (hp.exento or hp.hojas > 0))
    and not exists (select 1 from app.kardex_cobro c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.anulada_por is null and c.semana is null
                    and (c.gestion = p_gestion or (c.gestion = p_gestion - 1 and c.tipo = 'frecuencia_anual')))
  order by s.n
$function$;
revoke execute on function app.semanas_retorno(uuid, uuid, int, date) from public, anon, authenticated;

-- p_atrasadas: cuántas semanas ya transcurridas vio la ventanilla en un cobro de hojas (solo cobrar_hojas lo usa).
drop function app.cobrar(text, uuid, uuid, date[], int, numeric, numeric);
CREATE FUNCTION app.cobrar(p_uso text, p_clave uuid, p_vehiculo uuid, p_lunes date[], p_gestion integer, p_ahorro numeric, p_total_esperado numeric, p_atrasadas integer default 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_semanal boolean := p_uso in ('hoja', 'frecuencia_semanal'); -- p_uso 'frecuencia_semanal': la de radiomóvil o la de volqueta
  v_uso text;  -- el uso del concepto que cobra
  v_mod text;  -- lo que cobra la modalidad del vehículo
  v_et text;
  v_pal text;  -- 'hojas' o 'semanas', para los mensajes
  v_hoy date;
  v_lunes date[];
  v_l date;
  v_i int;
  v_ci app.caja;
  v_ca app.caja;
  v_con app.concepto;
  v_aho app.concepto;
  v_precio numeric;
  v_total numeric;
  v_cant int := 1;
  v_np int := 0;  -- semanas ya transcurridas de un cobro de hojas: no llevan hoja, van en un recibo con el concepto de la nivelación
  v_atr app.concepto;
  v_patr numeric;
  v_junto int;    -- semanas (las más antiguas) que salen en un solo recibo
  v_veh app.vehiculo;
  v_placa text;
  v_corresponde text;
  v_titular uuid;
  v_gs int[];
  v_ss int[];
  v_f record;
  v_g int;
  v_n bigint;
  v_ids uuid[] := array[]::uuid[];
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  if p_uso is null or p_uso not in ('hoja', 'nivelacion', 'frecuencia_semanal') then
    raise exception 'uso de cobro inválido' using errcode = 'P0001';
  end if;
  if p_clave is null or p_vehiculo is null then
    raise exception 'la clave y el vehículo son obligatorios' using errcode = 'P0001';
  end if;
  if p_total_esperado is null or p_total_esperado <= 0 or p_total_esperado <> round(p_total_esperado, 2) then
    raise exception 'indica el total que viste en pantalla (mayor que cero, hasta 2 decimales)' using errcode = 'P0001';
  end if;
  if v_semanal then
    if p_lunes is null or array_ndims(p_lunes) is distinct from 1 or cardinality(p_lunes) not between 1 and 53 then
      raise exception 'las semanas deben ser una lista de 1 a 53 lunes' using errcode = 'P0001';
    end if;
    if exists (select 1 from unnest(p_lunes) l where l is null or not isfinite(l)) then
      raise exception 'las semanas no pueden ser nulas' using errcode = 'P0001';
    end if;
    if (select count(distinct l) from unnest(p_lunes) l) <> cardinality(p_lunes) then
      raise exception 'hay semanas repetidas' using errcode = 'P0001';
    end if;
    if exists (select 1 from unnest(p_lunes) l where extract(isodow from l) <> 1) then
      raise exception 'cada semana se indica por su lunes' using errcode = 'P0001';
    end if;
  elsif p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  if p_ahorro is not null and (p_uso <> 'hoja' or p_ahorro <= 0 or p_ahorro <> round(p_ahorro, 2) or p_ahorro > 9999999999999999.99) then
    raise exception 'el ahorro debe ser mayor que cero, con hasta 2 decimales' using errcode = 'P0001';
  end if;

  -- 0) Clave del grupo: dos llamadas con la misma clave se serializan y la segunda ve los recibos de la primera.
  perform pg_advisory_xact_lock(hashtextextended('cobro_grupo:' || v_org::text || ':' || p_clave::text, 0));
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) then
    -- Repetición: solo vale con los mismos datos y el mismo usuario (el precio de hoy ya no importa: manda lo cobrado).
    if exists (select 1 from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
               and (o.creado_por is distinct from auth.uid() or o.vehiculo_id is distinct from p_vehiculo
                    or o.idempotency_key is null or o.idempotency_key not like 'cobro:' || p_clave::text || ':%'))
       or (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) <> p_total_esperado
       or (select sum(l.importe) from app.operacion o join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
           where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
             and not exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
             and not exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id)) is distinct from p_ahorro
       -- lo cobrado (uso:gestión:semana de cada recibo que no es ahorro) debe ser lo que se pide ahora
       or (select coalesce(array_agg(y.t order by y.t), '{}') from (
             select 'hoja:' || h.gestion || ':' || h.semana as t from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
             where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
             union all
             select case when c.semana is null then 'nivelacion' when c.tipo = 'nivelacion' then 'hoja' else 'frecuencia_semanal' end || ':' || c.gestion || ':' || coalesce(c.semana, 0) from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
             where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) y)
          is distinct from (select coalesce(array_agg(p_uso || ':' || x.gestion || ':' || coalesce(x.semana, 0) order by p_uso || ':' || x.gestion || ':' || coalesce(x.semana, 0)), '{}')
                            from app.cobro_items(v_org, p_uso, p_lunes, p_gestion) x) then
      raise exception 'la clave % ya se usó con otros datos', p_clave using errcode = 'P0001';
    end if;
    return app.cobro_resultado(v_org, p_clave);
  end if;

  -- El calendario no cambia mientras se cobra (configurar_gestion_hojas lo pide exclusivo).
  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  v_hoy := app.hoy(v_org);
  if v_semanal then
    -- Semanas cobrables con la fecha de hoy (zona de la org).
    select array_agg(l order by l) into v_lunes from unnest(p_lunes) l;
    select l into v_l from unnest(v_lunes) l where l not in (select s.lunes from app.semanas_cobrables(v_org, v_hoy) s) order by l limit 1;
    if found then
      if v_l < (select min(s.lunes) from app.semanas_cobrables(v_org, v_hoy) s) then
        raise exception 'la semana del % es de una gestión anterior: se regulariza aparte', v_l using errcode = 'P0001';
      end if;
      raise exception 'la semana del % aún no se puede cobrar: solo hasta la semana siguiente', v_l using errcode = 'P0001';
    end if;
  elsif p_uso = 'nivelacion' then
    -- Se nivela cualquier gestión anterior a alguna de las que se cobran ahora (en la semana 52 también la actual).
    if p_gestion >= (select max(s.gestion) from app.semanas_cobrables(v_org, v_hoy) s) then
      raise exception 'solo se pueden nivelar gestiones anteriores a la %, no la %',
        (select max(s.gestion) from app.semanas_cobrables(v_org, v_hoy) s), p_gestion using errcode = 'P0001';
    end if;
  end if;
  -- El concepto de la frecuencia (y el de su nivelación) es el de la modalidad del vehículo; se confirma con el vehículo ya bloqueado.
  select app.cobra_modalidad(v.modalidad) into v_mod from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  v_uso := case when p_uso <> 'hoja' and v_mod in ('frecuencia_semanal', 'frecuencia_volqueta') then v_mod else p_uso end;
  v_et := case v_uso when 'hoja' then 'hojas de ruta' when 'nivelacion' then 'la nivelación'
                     when 'frecuencia_volqueta' then 'la frecuencia de volquetas' else 'la frecuencia semanal' end;
  v_pal := case when v_mod = 'hoja' then 'hojas' else 'semanas' end;
  select array_agg(x.gestion order by x.gestion, x.semana), array_agg(x.semana order by x.gestion, x.semana) into v_gs, v_ss
  from app.cobro_items(v_org, p_uso, v_lunes, p_gestion) x;
  if p_uso = 'hoja' then
    select count(*) into v_np from unnest(v_lunes) l where l < v_hoy - (extract(isodow from v_hoy)::int - 1);
    -- La pantalla pudo cargarse antes de que cambiara la semana: con las dos tarifas iguales el total no lo delata y saldría sin hoja sin avisar.
    if v_np is distinct from coalesce(p_atrasadas, 0) then
      raise exception 'cambió la semana: %revisa el cobro',
        case when v_np > coalesce(p_atrasadas, 0) and p_atrasadas >= 0
             then format('la semana %s de %s ya transcurrió y no lleva hoja; ', v_ss[p_atrasadas + 1], v_gs[p_atrasadas + 1])
             else 'las semanas sin hoja ya no son las que viste; ' end using errcode = 'P0001';
    end if;
  end if;

  -- 1) plan (compartido) 2) periodo 3) todas las cajas por id, antes de la primera operación
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, v_hoy);
  select * into v_ci from app.caja k where k.org_id = v_org and k.tipo = 'ingresos' and k.moneda = 'BOB';
  if not found then
    raise exception 'falta configurar la caja de ingresos en Bs (guardar_caja)' using errcode = 'P0001';
  end if;
  if p_ahorro is not null then
    select * into v_ca from app.caja k where k.org_id = v_org and k.tipo = 'ahorro' and k.moneda = 'BOB';
    if not found then
      raise exception 'falta configurar la caja de ahorro en Bs (guardar_caja)' using errcode = 'P0001';
    end if;
  end if;
  perform 1 from app.caja k where k.org_id = v_org and k.id in (v_ci.id, v_ca.id) order by k.id for update;

  -- 4) conceptos (por id; con ellos bloqueados, la tarifa leída es la que registrar_operacion aplicará)
  perform 1 from app.concepto k where k.org_id = v_org and (k.uso = v_uso or (v_np > 0 and k.uso = 'nivelacion') or (p_ahorro is not null and k.uso = 'ahorro')) order by k.id for share;
  select * into v_con from app.concepto k where k.org_id = v_org and k.uso = v_uso;
  if not found then
    raise exception 'falta configurar el concepto de % (fijar_uso_concepto)', replace(v_et, 'hojas de ruta', 'hoja de ruta') using errcode = 'P0001';
  end if;
  if p_ahorro is not null then
    select * into v_aho from app.concepto k where k.org_id = v_org and k.uso = 'ahorro';
    if not found then
      raise exception 'falta configurar el concepto de ahorro (fijar_uso_concepto)' using errcode = 'P0001';
    end if;
  end if;
  if not v_con.activo then
    raise exception 'el concepto de % % está inactivo', replace(v_et, 'hojas de ruta', 'hoja de ruta'), v_con.codigo using errcode = 'P0001';
  end if;
  if not (v_rol = any (v_con.roles_habilitados)) then
    raise exception 'tu rol no está habilitado para cobrar %', v_et using errcode = '42501';
  end if;
  if p_ahorro is not null then
    if not v_aho.activo then
      raise exception 'el concepto de ahorro % está inactivo', v_aho.codigo using errcode = 'P0001';
    end if;
    -- AUX registra ahorro solo por aquí (junto a la hoja): no está ni puede estar habilitado en el concepto.
    if v_rol <> 'AUX' and not (v_rol = any (v_aho.roles_habilitados)) then
      raise exception 'tu rol no está habilitado para registrar ahorro' using errcode = '42501';
    end if;
  end if;
  select t.precio into v_precio from app.tarifa t
  where t.org_id = v_org and t.concepto_id = v_con.id and t.vigente_desde <= v_hoy order by t.vigente_desde desc limit 1;
  if not found then
    raise exception 'falta la tarifa vigente del concepto % (guardar_tarifa)', v_con.codigo using errcode = 'P0001';
  end if;
  if v_np > 0 then
    select * into v_atr from app.concepto k where k.org_id = v_org and k.uso = 'nivelacion';
    if not found then
      raise exception 'falta configurar el concepto de nivelación: con él se cobran las semanas ya transcurridas, sin hoja de ruta (fijar_uso_concepto)' using errcode = 'P0001';
    end if;
    if not v_atr.activo then
      raise exception 'el concepto de nivelación % está inactivo: sin él no se cobran las semanas ya transcurridas', v_atr.codigo using errcode = 'P0001';
    end if;
    if not (v_rol = any (v_atr.roles_habilitados)) then
      raise exception 'tu rol no está habilitado para cobrar las semanas ya transcurridas (concepto de nivelación %)', v_atr.codigo using errcode = '42501';
    end if;
    select t.precio into v_patr from app.tarifa t
    where t.org_id = v_org and t.concepto_id = v_atr.id and t.vigente_desde <= v_hoy order by t.vigente_desde desc limit 1;
    if not found then
      raise exception 'falta la tarifa vigente del concepto % (guardar_tarifa): con ella se cobran las semanas ya transcurridas', v_atr.codigo using errcode = 'P0001';
    end if;
  end if;

  -- 4b) vehículo y titular. Compartido en las ventas (la transferencia, la baja y la corrección de hojas previas esperan a este cobro y
  -- viceversa); exclusivo al nivelar. Entre cobros (dos nivelaciones, nivelación y venta) ya serializan las cajas; este candado es el que ordena a la nivelación
  -- frente a guardar_hojas_previas y a la transferencia.
  if p_uso = 'nivelacion' then
    select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  else
    select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for share;
  end if;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if v_veh.baja_fecha is not null then
    raise exception 'el vehículo está dado de baja' using errcode = 'P0001';
  end if;
  select coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = p_vehiculo and vp.vigente_hasta is null limit 1), v_veh.codigo)
    into v_placa;
  v_corresponde := app.cobra_modalidad(v_veh.modalidad);
  if v_corresponde is null or (p_uso = 'hoja' and v_corresponde <> 'hoja') or (p_uso = 'frecuencia_semanal' and v_corresponde = 'hoja') then
    raise exception 'el vehículo % es %: corresponde cobrar %', v_placa, replace(v_veh.modalidad, '_', ' '),
      case v_corresponde when 'hoja' then 'hojas de ruta y su nivelación' when 'frecuencia_semanal' then 'la frecuencia semanal'
           when 'frecuencia_volqueta' then 'la frecuencia de volquetas' else 'nada (esta modalidad aún no tiene cobro)' end using errcode = 'P0001';
  end if;
  if v_corresponde is distinct from v_mod then
    raise exception 'la modalidad del vehículo % acaba de cambiar: vuelve a cargarlo', v_placa using errcode = 'P0001';
  end if;
  select t.persona_id into v_titular from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null;
  if not found then
    raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001';
  end if;
  perform 1 from app.persona p where p.org_id = v_org and p.id = v_titular for share;

  -- Reglas de la nivelación (con el vehículo ya bloqueado: lo que se lee aquí no cambia hasta el commit). Valen para hojas y frecuencias.
  if v_semanal then
    for v_g in select distinct g from unnest(v_gs) g loop
      select coalesce((select hp.hojas from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = p_vehiculo and hp.gestion = v_g), 0)
           + (select count(*) from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = v_g)
           + (select coalesce(sum(case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end), 0) from app.kardex_cobro c
              where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = v_g and c.semana is null and c.anulada_por is null)
           -- las semanas pedidas que ya están pagadas no suman: las rechaza el kardex con el recibo que las tiene
           + (select count(*) from unnest(v_gs, v_ss) x (g, s) where x.g = v_g
              and not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = x.g and h.semana = x.s))
           into v_n;
      if v_n > 52 then
        raise exception 'las % previas, las niveladas y las % de la gestión % pasarían de 52 (%)', v_pal,
          case when v_pal = 'hojas' then 'vendidas' else 'pagadas' end, v_g, v_placa using errcode = 'P0001';
      end if;
      -- Primera semana viva de la gestión: todas las anteriores con datos al día (G-1 con las suyas que se compran en este mismo cobro).
      if not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = v_g) then
        select * into v_f from app.hojas_debidas(v_org, p_vehiculo, v_g, (select count(*)::int from unnest(v_gs) x where x = v_g - 1)) d
        order by d.gestion limit 1;
        if found and v_f.estado = 'falta' then
          raise exception 'al vehículo % le faltan % % de la gestión %: primero hay que nivelar', v_placa, v_f.faltante, v_pal, v_f.gestion using errcode = 'P0001';
        elsif found then
          raise exception 'falta cargar cuántas % % el vehículo % en %: lo carga la contadora', v_pal,
            case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_placa, v_f.gestion using errcode = 'P0001';
        end if;
      end if;
      -- Quien vuelve sin haber comprado nada el año anterior lleva en el mismo cobro las semanas ya transcurridas.
      select count(*), min(r.semana) into v_n, v_i from app.semanas_retorno(v_org, p_vehiculo, v_g, v_hoy) r
      where not exists (select 1 from unnest(v_gs, v_ss) x (g, s) where x.g = v_g and x.s = r.semana);
      if v_n > 0 then
        raise exception 'el vehículo % no % ninguna % en %: para volver paga también las semanas ya transcurridas de % (en este cobro faltan %, desde la semana %)',
          v_placa, case when v_pal = 'hojas' then 'compró' else 'pagó' end, case when v_pal = 'hojas' then 'hoja' else 'semana' end, v_g - 1, v_g, v_n, v_i
          using errcode = 'P0001';
      end if;
    end loop;
  else
    select * into v_f from app.faltante_hojas(v_org, p_vehiculo, p_gestion);
    if v_f.estado = 'sin_datos' then
      raise exception 'falta cargar cuántas % % el vehículo % en %: lo carga la contadora', v_pal,
        case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_placa, p_gestion using errcode = 'P0001';
    elsif v_f.faltante = 0 then
      raise exception 'al vehículo % no le falta ninguna % de la gestión %', v_placa, case when v_pal = 'hojas' then 'hoja' else 'semana' end, p_gestion using errcode = 'P0001';
    end if;
    v_cant := v_f.faltante;
    -- De la más antigua a la más nueva, una gestión por recibo.
    select d.gestion into v_g from app.hojas_debidas(v_org, p_vehiculo, p_gestion) d where d.estado = 'falta' order by d.gestion limit 1;
    if found then
      raise exception 'primero hay que nivelar la gestión % del vehículo %: se nivela de la más antigua a la más nueva', v_g, v_placa using errcode = 'P0001';
    end if;
  end if;

  v_total := v_precio * case when v_semanal then cardinality(v_lunes) - v_np else v_cant end + coalesce(v_patr * v_np, 0) + coalesce(p_ahorro, 0);
  if v_total <> p_total_esperado then
    raise exception 'el total cambió: ahora es Bs % y esperabas Bs %', v_total, p_total_esperado using errcode = 'P0001';
  end if;

  -- Operaciones (sin contabilizar), de la semana más antigua a la más nueva. Una semana ya pagada la rechaza el trigger del kardex
  -- con el recibo que la tiene, y todo el cobro se deshace.
  -- Van en UN recibo las semanas de frecuencia y, de las hojas de ruta, las ya transcurridas; la actual y la siguiente llevan una hoja cada una.
  -- El recibo conjunto lleva cantidad N, sin semana ni gestión en la línea: el trigger del kardex toma las semanas de este ajuste de la
  -- transacción y escribe una fila por semana, que es donde quedan guardadas.
  v_junto := case when p_uso = 'frecuencia_semanal' then cardinality(v_gs) else v_np end;
  if v_junto > 1 then
    perform set_config('app.semanas_recibo',
      (select jsonb_agg(jsonb_build_array(x.g, x.s)) from unnest(v_gs[1:v_junto], v_ss[1:v_junto]) x (g, s))::text, true);
  end if;
  for v_k in greatest(v_junto, 1) .. cardinality(v_gs) loop -- la vuelta v_junto es el recibo conjunto
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':' || v_k, 'sentido', 'entrada', 'caja', v_ci.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', case when v_k = v_junto and v_np > 0 then v_atr.codigo else v_con.codigo end,
        'cantidad', case when v_k = v_junto then v_junto else v_cant end,
        'semana', case when v_k <> v_junto or v_junto = 1 then v_ss[v_k] end, 'gestion', case when v_k <> v_junto or v_junto = 1 then v_gs[v_k] end))), false);
  end loop;
  if p_ahorro is not null then
    -- El recibo de ahorro lleva la semana y la gestión operativas de hoy, guardadas en su línea: imprimirlo (original o copia) no recalcula con el calendario
    -- de ese momento. En un día sin semana (entre dos gestiones) quedan nulas y el recibo las deja en blanco, antes y después.
    select so.gestion, so.semana into v_g, v_i from app.semana_operativa(v_org, v_hoy) so;
    v_ids := v_ids || app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':ahorro', 'sentido', 'entrada', 'caja', v_ca.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_aho.codigo, 'cantidad', 1, 'importe', p_ahorro,
        'semana', v_i, 'gestion', v_g))), false);
  end if;
  -- Defensa barata contra una carrera estrecha (el uso del concepto cambió a mitad de camino y la tarifa se leyó sin bloqueo):
  -- lo registrado debe sumar lo que el cajero vio.
  if (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) is distinct from p_total_esperado then
    raise exception 'el total cambió: ahora es Bs % y esperabas Bs %',
      (select sum(o.total) from app.operacion o where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null), p_total_esperado
      using errcode = 'P0001';
  end if;
  -- Después de todas las operaciones, los asientos. Sin plan o regla quedan pendientes: la ventanilla no se frena.
  foreach v_id in array v_ids loop
    perform app.contabilizar_operacion(v_id);
  end loop;
  return app.cobro_resultado(v_org, p_clave);
end $function$;
revoke execute on function app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int) from public, anon, authenticated;

-- Un parámetro más: las semanas ya transcurridas que vio la ventanilla (van sin hoja). Sin él, ninguna.
drop function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric);
create function public.cobrar_hojas(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_ahorro numeric, p_total_esperado numeric, p_atrasadas int default 0) returns jsonb
language plpgsql security definer set search_path = ''
as $function$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return app.cobrar('hoja', p_clave, p_vehiculo, p_lunes, null, p_ahorro, p_total_esperado, p_atrasadas);
end $function$;
revoke execute on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int) from public, anon;
grant execute on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int) to authenticated;

-- La semana pagada sale de app.semana_pagada: también las atrasadas de hoja de ruta, que no tienen hoja.
create or replace function public.semanas_vehiculo(p_vehiculo uuid)
returns table (lunes date, gestion int, semana int, actual boolean, recibo text, pagada_el timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  if p_vehiculo is null or not exists (select 1 from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo) then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  return query
  select s.lunes, s.gestion, s.semana, s.actual, app.recibo_texto(o.serie, o.numero), o.created_at
  from app.semanas_cobrables(v_org, app.hoy(v_org)) s
  left join app.semana_pagada h on h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = s.gestion and h.semana = s.semana
  left join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  order by s.lunes;
end $function$;

CREATE OR REPLACE FUNCTION app.cobro_resultado(p_org uuid, p_grupo uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object('grupo', p_grupo, 'total', coalesce(sum(r.importe), 0),
    'recibos', coalesce(jsonb_agg(jsonb_build_object('operacion_id', r.id, 'serie', r.serie, 'numero', r.numero, 'uso', r.uso,
                                                      'gestion', r.gestion, 'semana', r.semana, 'cantidad', r.cantidad::int, 'importe', r.importe,
                                                      'anulado', r.anulado, 'semanas', r.semanas, 'unidad', r.unidad)
                                  order by (r.uso = 'ahorro'), (r.uso <> 'atrasadas'), r.numero), '[]'::jsonb))
  from (select o.id, o.serie, o.numero, case when h.operacion_id is not null then 'hoja' when c.tipo is null then 'ahorro' when c.tipo = 'frecuencia_anual' then c.tipo
                    when c.semanas is null then 'nivelacion' when c.tipo = 'nivelacion' then 'atrasadas' else 'frecuencia_semanal' end as uso,
               l.gestion, l.semana, l.cantidad, l.importe, c.semanas,
               case when c.tipo like 'frecuencia%' then 'semanas' else 'hojas' end as unidad,
               exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado
        from app.operacion o
        join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
        left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
        -- una fila por recibo: el de varias semanas tiene una fila de kardex por semana
        left join lateral (select min(k.tipo) as tipo,
                             jsonb_agg(jsonb_build_object('gestion', k.gestion, 'semana', k.semana) order by k.gestion, k.semana) filter (where k.semana is not null) as semanas
                           from app.kardex_cobro k where k.org_id = o.org_id and k.operacion_id = o.id) c on true
        where o.org_id = p_org and o.grupo_id = p_grupo and o.revierte_a is null) r
$function$;

CREATE OR REPLACE FUNCTION app.kardex_hoja_registrar()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_o app.operacion;
  v_uso text;
  v_pagada text;
  v_g int;
  v_f record;
  v_sig int;
  v_pal text;
  v_niv boolean;
  v_semanas jsonb;
  v_s int;
begin
  select * into v_o from app.operacion o where o.org_id = new.org_id and o.id = new.operacion_id;
  if v_o.revierte_a is not null then
    -- Manda la fila del kardex, no el uso actual del concepto (pudo cambiar después de la venta).
    update app.kardex_hoja set anulada_por = v_o.id where org_id = new.org_id and operacion_id = v_o.revierte_a and anulada_por is null;
    update app.kardex_cobro set anulada_por = v_o.id where org_id = new.org_id and operacion_id = v_o.revierte_a and anulada_por is null;
    -- Anular semanas o una nivelación de G puede dejar a G en falta; si el vehículo ya pagó semanas de una gestión posterior, el bloqueo
    -- ya no actuaría: se rechaza. Un recibo de varias semanas puede tocar dos gestiones.
    if v_o.vehiculo_id is not null then
      v_niv := exists (select 1 from app.kardex_cobro k where k.org_id = new.org_id and k.operacion_id = v_o.revierte_a
                       and k.semana is null and k.tipo <> 'frecuencia_anual');
      for v_g in select h.gestion from app.kardex_hoja h where h.org_id = new.org_id and h.operacion_id = v_o.revierte_a
                 union
                 select c.gestion from app.kardex_cobro c where c.org_id = new.org_id and c.operacion_id = v_o.revierte_a loop
        -- Una nivelación no se anula si hay otra viva de una gestión posterior cobrada después: se nivela en orden y se anula al revés.
        if v_niv then
          select c.gestion into v_sig from app.kardex_cobro c
          join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
          join app.operacion orig on orig.org_id = c.org_id and orig.id = v_o.revierte_a
          where c.org_id = new.org_id and c.vehiculo_id = v_o.vehiculo_id and c.semana is null and c.tipo <> 'frecuencia_anual'
            and c.anulada_por is null and c.gestion > v_g and o.seq > orig.seq
          order by c.gestion desc limit 1;
          if found then
            raise exception 'no se puede anular: la nivelación de la gestión % se cobró después; anula primero esa', v_sig using errcode = 'P0001';
          end if;
        end if;
        select min(h.gestion) into v_sig from app.semana_pagada h
        where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion > v_g;
        if v_sig is not null then
          select * into v_f from app.faltante_hojas(new.org_id, v_o.vehiculo_id, v_g);
          if v_f.estado = 'falta' then
            select case when app.cobra_modalidad(v.modalidad) = 'hoja' then 'hojas' else 'semanas' end into v_pal
            from app.vehiculo v where v.org_id = new.org_id and v.id = v_o.vehiculo_id;
            raise exception 'no se puede anular: a la gestión % del vehículo le faltarían % % y ya % % de la gestión %; anula primero esas % de %',
              v_g, v_f.faltante, v_pal, case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_pal, v_sig, v_pal, v_sig using errcode = 'P0001';
          end if;
        end if;
      end loop;
    end if;
    return null;
  end if;
  select k.uso into v_uso from app.concepto k where k.org_id = new.org_id and k.id = new.concepto_id;
  if v_uso is null or v_uso not in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta') then
    select k.uso into v_uso from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    where l.org_id = new.org_id and l.operacion_id = new.operacion_id and k.uso in ('hoja', 'nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta') limit 1;
    if found then
      raise exception '% va sola en su operación', case v_uso when 'hoja' then 'una hoja de ruta' else 'una nivelación o frecuencia' end using errcode = 'P0001';
    end if;
    return null;
  end if;
  if v_o.sentido <> 'entrada' or v_o.vehiculo_id is null or (new.gestion is null and v_uso = 'hoja') or new.cantidad <> trunc(new.cantidad)
     or exists (select 1 from app.operacion_linea l where l.org_id = new.org_id and l.operacion_id = new.operacion_id and l.n <> new.n) then
    raise exception '%', case when v_uso = 'hoja' then 'una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión'
                              else 'un cobro de nivelación o frecuencia es una entrada de una sola línea, con vehículo, gestión y cantidad entera' end using errcode = 'P0001';
  end if;
  if v_uso = 'hoja' then
    if new.semana is null or new.cantidad <> 1 then
      raise exception 'una hoja de ruta es una entrada de una sola línea, cantidad 1, con vehículo, semana y gestión' using errcode = 'P0001';
    end if;
    if new.semana < 1 or new.semana > 52 then
      raise exception 'la gestión % no tiene semana % (una gestión operativa tiene 52 semanas)', new.gestion, new.semana using errcode = 'P0001';
    end if;
    select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
    from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
    where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana;
    if found then -- también la pagada como frecuencia antes de un cambio de modalidad
      raise exception 'la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
    end if;
    begin
      insert into app.kardex_hoja (org_id, operacion_id, vehiculo_id, gestion, semana)
      values (new.org_id, new.operacion_id, v_o.vehiculo_id, new.gestion, new.semana);
    exception when unique_violation then
      select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
      from app.kardex_hoja h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
      where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = new.gestion and h.semana = new.semana and h.anulada_por is null;
      raise exception 'la semana % de % ya está pagada (%)', new.semana, new.gestion, v_pagada using errcode = 'P0001';
    end;
    return null;
  end if;
  if not (new.semana is null and new.gestion is not null) then
    -- Semanas de frecuencia, o ya transcurridas de una hoja de ruta: una (en la línea) o varias en un recibo (las trae app.cobrar y se consumen una sola vez).
    if new.semana is not null and new.gestion is not null and new.cantidad = 1 then
      v_semanas := jsonb_build_array(jsonb_build_array(new.gestion, new.semana));
    elsif new.semana is null and new.gestion is null and new.cantidad between 2 and 53 then
      v_semanas := nullif(current_setting('app.semanas_recibo', true), '')::jsonb;
      perform set_config('app.semanas_recibo', '', true);
    end if;
    if v_semanas is null or jsonb_array_length(v_semanas) <> new.cantidad then
      raise exception 'el recibo por semanas lleva una semana por unidad cobrada' using errcode = 'P0001';
    end if;
    for v_g, v_s in select (x ->> 0)::int, (x ->> 1)::int from jsonb_array_elements(v_semanas) x order by 1, 2 loop
      select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
      from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
      where h.org_id = new.org_id and h.vehiculo_id = v_o.vehiculo_id and h.gestion = v_g and h.semana = v_s;
      if found then
        raise exception '% % de % ya está pagada (%)', case when v_uso = 'nivelacion' then 'la semana' else 'la frecuencia de la semana' end,
          v_s, v_g, v_pagada using errcode = 'P0001';
      end if;
      insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
      values (new.org_id, new.operacion_id, v_o.vehiculo_id, v_uso, v_g, v_s, 1);
    end loop;
    return null;
  end if;
  -- Nivelación por cantidad: la de hojas (uso 'nivelacion') o la de una frecuencia (su mismo concepto, sin semana).
  if new.cantidad not between 1 and 52 then
    raise exception 'la nivelación lleva gestión y cantidad (1 a 52), sin semana' using errcode = 'P0001';
  end if;
  insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, semana, cantidad)
  values (new.org_id, new.operacion_id, v_o.vehiculo_id, v_uso, new.gestion, null, new.cantidad);
  return null;
end $function$;

CREATE OR REPLACE FUNCTION app.kardex_detalle(p_org uuid, p_operacion uuid, p_tz text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object('recibo', app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(p_org)), 'fecha', o.fecha, 'hora', to_char(o.created_at at time zone p_tz, 'HH24:MI'),
           'usuario', u.email::text, 'cantidad', case when f.semanas > 1 then 1 else l.cantidad end, 'precio', l.precio,
           'importe', case when f.semanas > 1 then l.precio else l.importe end)
  from app.operacion o
  left join auth.users u on u.id = o.creado_por
  left join lateral (select ll.cantidad, ll.precio, ll.importe from app.operacion_linea ll where ll.org_id = o.org_id and ll.operacion_id = o.id order by ll.n limit 1) l on true
  left join lateral (select count(c.semana) as semanas from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id) f on true
  where o.org_id = p_org and o.id = p_operacion
$function$;

CREATE OR REPLACE FUNCTION public.cobro_vehiculo(p_vehiculo uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_veh app.vehiculo;
  v_cobra text;
  v_c record;
  v_n record;
  v_f record;
  v_gmax int;
  v_g int;
  v_ng int;
  v_bloquea boolean;
  v_pend jsonb;
  v_primera int;
  v_sin_datos int;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_rol := app.rol_actual();
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  if p_vehiculo is null or not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy(v_org);
  v_cobra := app.cobra_modalidad(v_veh.modalidad);
  select k.codigo, k.nombre, t.precio,
         case when k.id is null then 'falta configurar el concepto'
              when not k.activo then 'el concepto ' || k.codigo || ' está inactivo'
              when t.precio is null then 'falta la tarifa vigente del concepto ' || k.codigo
              when not (v_rol = any (k.roles_habilitados)) then 'tu rol no está habilitado para este cobro' end as motivo
    into v_c
  from (select 1) u left join app.concepto k on k.org_id = v_org and k.uso = v_cobra
  left join lateral (select tt.precio from app.tarifa tt where tt.org_id = v_org and tt.concepto_id = k.id and tt.vigente_desde <= v_hoy
                     order by tt.vigente_desde desc limit 1) t on true;
  v_res := jsonb_build_object(
    'vehiculo', jsonb_build_object('id', v_veh.id, 'codigo', v_veh.codigo, 'modalidad', v_veh.modalidad, 'baja', v_veh.baja_fecha is not null,
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = v_veh.id and vp.vigente_hasta is null limit 1),
      'titular', (select pe.nombre from app.titularidad ti join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
                  where ti.org_id = v_org and ti.vehiculo_id = v_veh.id and ti.vigente_hasta is null)),
    'cobra', v_cobra,
    'concepto', case when v_c.codigo is not null then jsonb_build_object('codigo', v_c.codigo, 'nombre', v_c.nombre) end,
    'precio', v_c.precio,
    'motivo', case when v_cobra is null then 'esta modalidad aún no tiene cobro'
                   when v_veh.baja_fecha is not null then 'el vehículo está dado de baja'
                   when not exists (select 1 from app.titularidad ti where ti.org_id = v_org and ti.vehiculo_id = v_veh.id and ti.vigente_hasta is null)
                     then 'el vehículo no tiene titular vigente'
                   else v_c.motivo end,
    'semanas', '[]'::jsonb);
  if v_cobra is not null then
    -- Una semana pagada lo está con cualquier modalidad.
    v_res := v_res || jsonb_build_object('semanas', (
      with r as materialized (select g.gestion, x.semana from (select distinct c.gestion from app.semanas_cobrables(v_org, v_hoy) c) g
                              cross join lateral app.semanas_retorno(v_org, v_veh.id, g.gestion, v_hoy) x)
      select coalesce(jsonb_agg(jsonb_build_object('lunes', s.lunes, 'gestion', s.gestion, 'semana', s.semana, 'actual', s.actual, 'exigida', r.semana is not null,
               'atrasada', v_cobra = 'hoja' and s.lunes < v_hoy - (extract(isodow from v_hoy)::int - 1),
               'operacion_id', o.id, 'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), 'pagada_el', o.created_at) order by s.lunes), '[]'::jsonb)
      from app.semanas_cobrables(v_org, v_hoy) s
      left join app.semana_pagada h on h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = s.gestion and h.semana = s.semana
      left join app.operacion o on o.org_id = v_org and o.id = h.operacion_id
      left join r on r.gestion = s.gestion and r.semana = s.semana));
    -- La gestión que bloquea de verdad: la más antigua de las que se cobran ahora, sin semana viva, con algo pendiente antes.
    select max(s.gestion) into v_gmax from app.semanas_cobrables(v_org, v_hoy) s;
    v_ng := null;
    for v_g in select distinct s.gestion from app.semanas_cobrables(v_org, v_hoy) s order by 1 loop
      if not exists (select 1 from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = v_g)
         and exists (select 1 from app.hojas_debidas(v_org, v_veh.id, v_g)) then
        v_ng := v_g;
        exit;
      end if;
    end loop;
    v_bloquea := v_ng is not null;
    v_ng := coalesce(v_ng, v_gmax);
    -- Todo lo que se debe antes, de la más antigua a la más nueva; se cobra la primera.
    select min(d.gestion) filter (where d.estado = 'falta'), min(d.gestion) filter (where d.estado = 'sin_datos')
      into v_primera, v_sin_datos from app.hojas_debidas(v_org, v_veh.id, v_ng) d;
    select * into v_f from app.faltante_hojas(v_org, v_veh.id, coalesce(v_primera, v_ng - 1));
    select k.codigo, t.precio,
           case when k.id is null then 'falta configurar el concepto de nivelación'
                when not k.activo then 'el concepto ' || k.codigo || ' está inactivo'
                when t.precio is null then 'falta la tarifa vigente del concepto ' || k.codigo
                when not (v_rol = any (k.roles_habilitados)) then 'tu rol no está habilitado para la nivelación' end as motivo
      into v_n
    from (select 1) u left join app.concepto k on k.org_id = v_org and k.uso = case when v_cobra = 'hoja' then 'nivelacion' else v_cobra end
    left join lateral (select tt.precio from app.tarifa tt where tt.org_id = v_org and tt.concepto_id = k.id and tt.vigente_desde <= v_hoy
                       order by tt.vigente_desde desc limit 1) t on true;
    select coalesce(jsonb_agg(jsonb_build_object('gestion', d.gestion, 'faltante', d.faltante, 'total', v_n.precio * d.faltante) order by d.gestion), '[]'::jsonb)
      into v_pend from app.hojas_debidas(v_org, v_veh.id, v_ng) d where d.estado = 'falta';
    v_res := v_res || jsonb_build_object('nivelacion', jsonb_build_object(
      'gestion', coalesce(v_primera, v_ng - 1), 'pendientes', v_pend,
      'total_pendiente', (select sum((x ->> 'total')::numeric) from jsonb_array_elements(v_pend) x),
      'sin_datos_de', case when v_primera is not null then v_sin_datos end,
      'bloquea_desde', case when v_bloquea then v_ng end, 'estado', v_f.estado, 'exento', v_f.exento, 'base', v_f.base, 'nivelado', v_f.nivelado, 'minimo', v_f.minimo,
      'faltante', v_f.faltante, 'precio', v_n.precio, 'total', v_n.precio * v_f.faltante,
      'bloquea', v_bloquea,
      'motivo', case when v_f.estado = 'falta' then v_n.motivo end));
    -- Las semanas ya transcurridas de una hoja de ruta se cobran con la nivelación, sin hoja.
    if v_cobra = 'hoja' then
      v_res := v_res || jsonb_build_object('atrasadas', jsonb_build_object('precio', v_n.precio, 'motivo', v_n.motivo));
    end if;
  end if;
  return v_res;
end $function$;

CREATE OR REPLACE FUNCTION public.guardar_hojas_previas(p_vehiculo uuid, p_gestion integer, p_hojas integer, p_exento boolean, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_veh app.vehiculo;
  v_placa text;
  v_sig int;
  v_pal text;  -- 'hojas' o 'semanas', para los mensajes
begin
  perform app.exigir_rol('CON');
  v_pal := case when (select app.cobra_modalidad(v.modalidad) from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo) like 'frecuencia%' then 'semanas' else 'hojas' end;
  if p_vehiculo is null or p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica el vehículo y la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  if coalesce(p_exento, false) then
    if coalesce(p_hojas, 0) <> 0 or btrim(coalesce(p_motivo, '')) = '' then
      raise exception 'una exención lleva 0 % y el motivo (por ejemplo, vehículo nuevo)', v_pal using errcode = 'P0001';
    end if;
  elsif p_hojas is null or p_hojas not between 0 and 52 then
    raise exception 'las % previas van de 0 a 52', v_pal using errcode = 'P0001';
  end if;
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  select coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = p_vehiculo and vp.vigente_hasta is null limit 1), v_veh.codigo)
    into v_placa;
  select min(h.gestion) into v_sig from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion > p_gestion;
  if v_sig is not null then
    raise exception 'el vehículo % ya % % de la gestión %: las % previas de % ya no se corrigen (anula esas primero)',
      v_placa, case when v_pal = 'hojas' then 'compró' else 'pagó' end, v_pal, v_sig, v_pal, p_gestion using errcode = 'P0001';
  end if;
  if exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana is null and c.anulada_por is null) then
    raise exception 'el vehículo % tiene una nivelación vigente de la gestión %: anúlala antes de corregir las % previas', v_placa, p_gestion, v_pal using errcode = 'P0001';
  end if;
  if coalesce(p_hojas, 0) + (select count(*) from app.semana_pagada h where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion) > 52 then
    raise exception 'las % previas más las % en el sistema pasarían de 52 en la gestión %', v_pal, case when v_pal = 'hojas' then 'vendidas' else 'pagadas' end, p_gestion using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
  values (v_org, p_vehiculo, p_gestion, coalesce(p_hojas, 0), coalesce(p_exento, false), nullif(btrim(p_motivo), ''))
  on conflict (org_id, vehiculo_id, gestion) do update
    set hojas = excluded.hojas, exento = excluded.exento, motivo = excluded.motivo, actualizado_por = auth.uid(), updated_at = now();
end $function$;

CREATE OR REPLACE FUNCTION public.imprimir_recibos(p_operaciones uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  if p_operaciones is null or array_ndims(p_operaciones) is distinct from 1 or cardinality(p_operaciones) not between 1 and 60 then
    raise exception 'indica de 1 a 60 recibos' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(p_operaciones) x where x is null) then
    raise exception 'los recibos no pueden ser nulos' using errcode = 'P0001';
  end if;
  select array_agg(distinct x order by x) into v_ids from unnest(p_operaciones) x;
  if cardinality(v_ids) <> cardinality(p_operaciones) then
    raise exception 'hay recibos repetidos' using errcode = 'P0001';
  end if;
  if (select count(*) from app.operacion o where o.org_id = v_org and o.id = any (v_ids)) <> cardinality(v_ids) then
    raise exception 'recibo no encontrado' using errcode = 'P0002';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (o.revierte_a is not null or not (o.serie in ('HR', 'AH', 'EG')
                  -- Las series son libres (las fija cada concepto): lo que da formato es el concepto. Cobros de ingreso (los mismos que registrar_ingreso admite) y nivelación o frecuencias.
                  or (o.sentido = 'entrada' and o.caja_destino_id is null and exists (
                        select 1 from app.obligacion_movimiento m where m.org_id = o.org_id and m.operacion_id = o.id))
                  or (o.sentido = 'entrada' and o.caja_destino_id is null and exists (
                        select 1 from app.operacion_linea l join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
                        where l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
                          and (k.uso in ('nivelacion', 'frecuencia_semanal', 'frecuencia_volqueta')
                               or (k.uso is null and k.naturaleza in ('ingreso_libre', 'ingreso_restringido', 'pasivo_tercero', 'garantia', 'aporte_patrimonial')))))))) then
    raise exception 'este recibo aún no tiene formato' using errcode = 'P0001';
  end if;
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.sentido = 'salida') then
    raise exception 'tu rol no imprime comprobantes de egreso' using errcode = '42501';
  end if;
  -- AUX imprime solo lo que registró cuando hay detalle (pagador, glosa): sin él (hojas, ahorros, nivelaciones, frecuencias) no hay nada ajeno que leer.
  if app.rol_actual() = 'AUX' and exists (select 1 from app.operacion o join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
                                          where o.org_id = v_org and o.id = any (v_ids) and o.creado_por is distinct from auth.uid()) then
    raise exception 'solo puedes imprimir los ingresos que registraste tú' using errcode = '42501';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie <> 'HR' and (o.total < 0.10 or o.total > 999999.99)) then
    raise exception 'el monto del recibo no se puede expresar en letras (de 0,10 a 999.999,99)' using errcode = 'P0001';
  end if;
  -- El formato imprime una sola línea por recibo: si no, no se imprime a medias.
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids)
             and (select count(*) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id) <> 1) then
    raise exception 'este recibo no tiene el formato de una sola línea' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion o where o.org_id = v_org and o.id = any (v_ids) and o.serie = 'EG'
             and not exists (select 1 from app.operacion_detalle d where d.org_id = o.org_id and d.operacion_id = o.id)) then
    raise exception 'este egreso no tiene detalle: no se puede imprimir' using errcode = 'P0001';
  end if;
  -- Dos impresiones simultáneas del mismo recibo se serializan: solo una es el original.
  perform pg_advisory_xact_lock(hashtextextended('impresion:' || v_org::text || ':' || x::text, 0)) from unnest(v_ids) x;

  select coalesce(jsonb_agg(r.j order by r.ord), '[]'::jsonb) into v_res
  from (
    select p.ord, jsonb_build_object(
      'operacion_id', o.id, 'serie', o.serie, 'numero', o.numero, 'numero_texto', lpad(o.numero::text, 6, '0'),
      'copia', exists (select 1 from app.impresion i where i.org_id = o.org_id and i.operacion_id = o.id),
      'anulado', exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id),
      'fecha', o.fecha, 'hora', to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
      'titular', pe.nombre,
      'placa', (select vp.placa from app.vehiculo_placa vp where vp.org_id = o.org_id and vp.vehiculo_id = o.vehiculo_id
                  and vp.vigente_desde <= o.fecha and (vp.vigente_hasta is null or vp.vigente_hasta >= o.fecha) limit 1),
      'linea', li.codigo,
      'semana', coalesce(h.semana, l.semana), 'gestion', coalesce(h.gestion, l.gestion), -- solo lo guardado: nunca se recalcula con el calendario de hoy
      'concepto_codigo', k.codigo, 'concepto_nombre', k.nombre,
      'cantidad', l.cantidad, 'precio', coalesce(l.precio, l.importe), 'importe', l.importe, 'total', o.total)
      || case when o.serie = 'EG' then jsonb_build_object(
           'caja_codigo', ca.codigo, 'caja_nombre', ca.nombre, 'moneda', o.moneda,
           'beneficiario', coalesce(d.beneficiario, pe.nombre), 'glosa', d.glosa, 'respaldo', d.respaldo,
           'fondo_codigo', f.codigo, 'fondo_nombre', f.nombre)
         when o.serie not in ('HR', 'AH') then jsonb_build_object(
           'caja_nombre', ca.nombre, 'pagador', coalesce(d.beneficiario, pe.nombre), 'glosa', coalesce(d.glosa, k.nombre), 'respaldo', d.respaldo,
           'fondo_codigo', fa.codigo, 'fondo_nombre', fa.nombre)
         else '{}'::jsonb end
      -- Frecuencia (la decide el kardex): sus semanas y la semana operativa del día del cobro (el calendario de una gestión con ventas no se mueve).
      || case when fr.tipo is not null then jsonb_build_object('frecuencia', fr.tipo, 'semanas', coalesce(fr.semanas, '[]'::jsonb),
           'semana_cobro', so.semana, 'gestion_cobro', so.gestion) else '{}'::jsonb end as j
    from unnest(p_operaciones) with ordinality p (id, ord)
    join app.operacion o on o.org_id = v_org and o.id = p.id
    join app.org g on g.id = o.org_id
    join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id and l.n = 1
    join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
    join app.caja ca on ca.org_id = o.org_id and ca.id = o.caja_id
    left join app.operacion_detalle d on d.org_id = o.org_id and d.operacion_id = o.id
    left join app.centro_costo f on f.org_id = l.org_id and f.id = l.centro_costo_id
    -- Fondo del recibo de ingreso: el que el asiento usó (un solo fondo). Si la regla reparte entre varios o no lleva fondo, no se imprime ninguno.
    left join lateral (select max(c.codigo) as codigo, max(c.nombre) as nombre from app.asiento a
                       join app.asiento_linea al on al.org_id = a.org_id and al.asiento_id = a.id and al.centro_costo_id is not null
                       join app.centro_costo c on c.org_id = al.org_id and c.id = al.centro_costo_id
                       where a.org_id = o.org_id and a.operacion_id = o.id having count(distinct al.centro_costo_id) = 1) fa on true
    left join app.kardex_hoja h on h.org_id = o.org_id and h.operacion_id = o.id
    left join lateral (select min(c.tipo) as tipo,
                         jsonb_agg(jsonb_build_object('gestion', c.gestion, 'semana', c.semana) order by c.gestion, c.semana) filter (where c.semana is not null) as semanas
                       from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and (c.tipo <> 'nivelacion' or c.semana is not null)) fr on true
    left join lateral app.semana_operativa(v_org, o.fecha) so on true
    left join app.persona pe on pe.org_id = o.org_id and pe.id = o.persona_id
    left join app.vehiculo ve on ve.org_id = o.org_id and ve.id = o.vehiculo_id
    left join app.linea li on li.org_id = ve.org_id and li.id = ve.linea_id
  ) r;
  if jsonb_array_length(v_res) <> cardinality(v_ids) then
    raise exception 'no se pudieron preparar todos los recibos' using errcode = 'P0001';
  end if;
  insert into app.impresion (org_id, operacion_id) select v_org, x from unnest(v_ids) x;
  return v_res;
end $function$;

CREATE OR REPLACE FUNCTION public.recibos_anulables(p_operacion uuid DEFAULT NULL::uuid, p_grupo uuid DEFAULT NULL::uuid)
 RETURNS TABLE(operacion_id uuid, recibo text, serie text, concepto text, semana integer, gestion integer, total numeric, moneda text, caja text, fecha date, hora text, usuario text, anulado boolean, anulable boolean, motivo_no text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol;
  v_hoy date;
  v_grupo uuid := p_grupo;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_rol := app.rol_actual();
  v_hoy := app.hoy(v_org);
  if (p_operacion is null) = (p_grupo is null) then
    raise exception 'Indica el recibo o el cobro.' using errcode = 'P0001';
  end if;
  if p_operacion is not null then
    select o.grupo_id into v_grupo from app.operacion o where o.org_id = v_org and o.id = p_operacion;
    if not found then
      raise exception 'Recibo no encontrado.' using errcode = 'P0002';
    end if;
  end if;
  if not exists (select 1 from app.operacion o where o.org_id = v_org and o.revierte_a is null
                 and (o.id = p_operacion or (v_grupo is not null and o.grupo_id = v_grupo))) then
    raise exception 'Cobro no encontrado.' using errcode = 'P0002';
  end if;
  return query
  select o.id, app.recibo_texto(o.serie, o.numero), o.serie,
         (select (array_agg(c.nombre order by l.n))[1] || case when count(*) > 1 then format(' (+%s)', count(*) - 1) else '' end
          from app.operacion_linea l join app.concepto c on c.org_id = l.org_id and c.id = l.concepto_id
          where l.org_id = o.org_id and l.operacion_id = o.id)
         || coalesce((select ' · semanas ' || string_agg(g.lista, '; ' order by g.gestion)
                      from (select c.gestion, string_agg(c.semana::text, ', ' order by c.semana) || ' de ' || c.gestion as lista, count(*) as n
                            from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and c.semana is not null group by c.gestion) g
                      having sum(g.n) > 1), ''),
         (select min(l.semana) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         (select min(l.gestion) from app.operacion_linea l where l.org_id = o.org_id and l.operacion_id = o.id),
         o.total, o.moneda, k.codigo, o.fecha, to_char(o.created_at at time zone g.zona_horaria, 'HH24:MI'),
         (select u.email::text from auth.users u where u.id = o.creado_por),
         x.anulado,
         not x.anulado and not x.sin_asiento and (v_rol = 'ADM' or o.fecha = v_hoy),
         case when x.anulado then 'Ya está anulado.'
              when x.sin_asiento then 'Es de un mes anterior y todavía no tiene asiento: primero hay que contabilizarlo.'
              when v_rol = 'CON' and o.fecha <> v_hoy then 'Es del ' || to_char(o.fecha, 'DD/MM/YYYY') || ': solo el administrador anula recibos de otros días.' end
  from app.operacion o
  join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  join app.org g on g.id = o.org_id
  cross join lateral (select exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) as anulado,
                             (date_trunc('month', o.fecha) < date_trunc('month', v_hoy)
                              and not exists (select 1 from app.asiento s where s.org_id = o.org_id and s.operacion_id = o.id)) as sin_asiento) x
  where o.org_id = v_org and o.revierte_a is null and (o.id = p_operacion or (v_grupo is not null and o.grupo_id = v_grupo))
  order by o.serie <> 'HR', o.numero;
end $function$;

CREATE OR REPLACE FUNCTION public.configurar_gestion_hojas(p_gestion integer, p_inicio date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_ant date;
  v_sig date;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_gestion is null or p_gestion not between 2000 and 2200 or p_inicio is null or not isfinite(p_inicio) then
    raise exception 'calendario inválido: gestión de 2000 a 2200 y lunes de inicio' using errcode = 'P0001';
  end if;
  if extract(isodow from p_inicio) <> 1 then
    raise exception 'el inicio de la gestión % debe ser un lunes (%)', p_gestion, p_inicio using errcode = 'P0001';
  end if;
  -- cobrar_hojas lo toma compartido: nadie cobra mientras se cambia el calendario, y viceversa.
  perform pg_advisory_xact_lock(hashtextextended('calendario_hojas:' || v_org::text, 0));
  if exists (select 1 from app.kardex_hoja h where h.org_id = v_org and h.gestion = p_gestion and h.anulada_por is null)
     or exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.gestion = p_gestion and c.tipo = 'nivelacion' and c.semana is not null and c.anulada_por is null) then
    raise exception 'ya hay hojas vendidas en la gestión %: el calendario no se cambia', p_gestion using errcode = 'P0001';
  end if;
  if exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.gestion = p_gestion and c.semana is not null and c.anulada_por is null) then
    raise exception 'ya hay frecuencias semanales vendidas en la gestión %: el calendario no se cambia', p_gestion using errcode = 'P0001';
  end if;
  v_ant := app.inicio_gestion(v_org, p_gestion - 1);
  if p_inicio < v_ant + 364 then
    raise exception 'la gestión % empieza el % y termina el %: la gestión % no puede empezar antes del %',
      p_gestion - 1, v_ant, v_ant + 363, p_gestion, v_ant + 364 using errcode = 'P0001';
  end if;
  v_sig := app.inicio_gestion(v_org, p_gestion + 1);
  if p_inicio + 364 > v_sig then
    raise exception 'la gestión % empieza el %: la gestión % (52 semanas) no puede empezar después del %; si quieres ese inicio, configura antes la gestión % con un inicio desde el %',
      p_gestion + 1, v_sig, p_gestion, v_sig - 364, p_gestion + 1, p_inicio + 364 using errcode = 'P0001';
  end if;
  insert into app.gestion_hojas (org_id, gestion, inicio) values (v_org, p_gestion, p_inicio)
  on conflict (org_id, gestion) do update set inicio = excluded.inicio, creado_por = auth.uid(), created_at = now()
  returning id into v_id;
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.frecuencias_pendientes()
 RETURNS TABLE(vehiculo_id uuid, codigo text, placa text, titular text, gestion integer, semana integer, debe integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  return query
  select ve.id, ve.codigo, vp.placa, pe.nombre, a.gestion, a.semana, a.semana - p.n::int
  from app.semana_operativa(v_org, app.hoy(v_org)) a
  join app.vehiculo ve on ve.org_id = v_org and ve.modalidad in ('radio_movil', 'volqueta') and ve.baja_fecha is null
  left join app.vehiculo_placa vp on vp.org_id = ve.org_id and vp.vehiculo_id = ve.id and vp.vigente_hasta is null
  left join app.titularidad ti on ti.org_id = ve.org_id and ti.vehiculo_id = ve.id and ti.vigente_hasta is null
  left join app.persona pe on pe.org_id = ti.org_id and pe.id = ti.persona_id
  -- Cuentan las pagadas hasta la semana actual, las niveladas y las previas; un exento no debe ninguna.
  cross join lateral (
    select coalesce((select hp.hojas from app.hoja_previa hp where hp.org_id = ve.org_id and hp.vehiculo_id = ve.id and hp.gestion = a.gestion), 0)
         + (select count(*) from app.semana_pagada h where h.org_id = ve.org_id and h.vehiculo_id = ve.id and h.gestion = a.gestion and h.semana <= a.semana)
         + (select coalesce(sum(case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end), 0) from app.kardex_cobro c
            where c.org_id = ve.org_id and c.vehiculo_id = ve.id and c.gestion = a.gestion and c.semana is null and c.anulada_por is null) as n) p
  where a.gestion is not null and a.semana - p.n > 0
    and not exists (select 1 from app.hoja_previa hp where hp.org_id = ve.org_id and hp.vehiculo_id = ve.id and hp.gestion = a.gestion and hp.exento)
  order by a.semana - p.n desc, vp.placa, ve.codigo;
end $function$;

CREATE OR REPLACE FUNCTION public.semanas_sin_comprar(p_gestion integer DEFAULT NULL::integer, p_linea uuid DEFAULT NULL::uuid, p_modalidad text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_g int;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  if p_modalidad is not null and p_modalidad not in ('hoja_ruta', 'camioneta', 'radio_movil', 'volqueta') then
    raise exception 'la modalidad debe ser hoja de ruta, camioneta, radiomóvil o volqueta' using errcode = 'P0001';
  end if;
  if p_linea is not null and not exists (select 1 from app.linea l where l.org_id = v_org and l.id = p_linea) then
    raise exception 'línea no encontrada' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy();
  v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));

  with sem as (select n, app.lunes_de(v_org, v_g, n) as lunes from generate_series(1, 52) n),
  compras as (select distinct h.vehiculo_id, h.semana from app.semana_pagada h where h.org_id = v_org and h.gestion = v_g),
  veh as (
    select ve.id, ve.codigo, ve.modalidad
    from app.vehiculo ve
    where ve.org_id = v_org and ve.modalidad in ('hoja_ruta', 'camioneta', 'radio_movil', 'volqueta')
      and (p_modalidad is null or ve.modalidad = p_modalidad) and (p_linea is null or ve.linea_id = p_linea)),
  por_veh as (
    select v.id, v.codigo, v.modalidad,
           count(*) filter (where k.semana is not null)::int as compradas,
           count(*) filter (where k.semana is null)::int as sin_comprar,
           array_agg(s.semana order by s.semana) filter (where k.semana is null) as semanas
    from veh v
    join app.semanas_en_servicio(v_org, v_g) s on s.vehiculo_id = v.id and s.lunes <= v_hoy
    left join compras k on k.vehiculo_id = v.id and k.semana = s.semana
    group by v.id, v.codigo, v.modalidad
    having count(*) filter (where k.semana is null) > 0),
  filas as (
    select p.*, d.placa, d.titular, d.linea,
           coalesce((select hp.hojas from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = p.id and hp.gestion = v_g), 0) as previas,
           (select coalesce(sum(case when c.tipo = 'frecuencia_anual' then 52 else c.cantidad end), 0)::int from app.kardex_cobro c
            where c.org_id = v_org and c.vehiculo_id = p.id and c.gestion = v_g and c.semana is null and c.anulada_por is null) as niveladas
    from por_veh p cross join lateral app.vehiculo_datos(v_org, p.id) d)
  select jsonb_build_object(
           'gestion', v_g, 'hoy', v_hoy,
           'gestiones', app.gestiones_para_elegir(v_org, v_g),
           'transcurridas', (select count(*) from sem s where s.lunes <= v_hoy),
           'filtros', jsonb_build_object('linea', p_linea, 'modalidad', p_modalidad),
           'total', jsonb_build_object('vehiculos', count(*), 'semanas', coalesce(sum(f.sin_comprar), 0)),
           'vehiculos', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', f.id, 'codigo', f.codigo, 'placa', f.placa, 'titular', f.titular, 'linea', f.linea,
                                    'modalidad', f.modalidad, 'compradas', f.compradas, 'sin_comprar', f.sin_comprar, 'previas', f.previas, 'niveladas', f.niveladas,
                                    'semanas', to_jsonb(f.semanas)) order by f.sin_comprar desc, f.placa, f.codigo), '[]'::jsonb))
    into v_res
  from filas f;
  return v_res;
end $function$;

CREATE OR REPLACE FUNCTION public.kardex_vehiculo(p_vehiculo uuid, p_gestion integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_tz text;
  v_hoy date;
  v_veh app.vehiculo;
  v_cobra text;
  v_semanal boolean;
  v_limite date;
  v_g int;
  v_alta date;
  v_datos record;
  v_res jsonb;
  v_semanas jsonb;
  v_resumen jsonb;
  v_anual jsonb;
  v_prev app.hoja_previa;
  v_f record;
  v_precio numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo;
  if p_vehiculo is null or not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  v_hoy := app.hoy();
  select o.zona_horaria into v_tz from app.org o where o.id = v_org;
  v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));
  v_cobra := app.cobra_modalidad(v_veh.modalidad);
  v_semanal := v_cobra is not null;
  v_alta := coalesce(app.vehiculo_alta(v_org, v_veh.id), date '0001-01-01');
  select * into v_datos from app.vehiculo_datos(v_org, v_veh.id);

  -- Una fila por semana. Si tras un cambio de modalidad una semana tiene dos recibos vigentes, se muestra el de la modalidad de hoy.
  with mov as (
    select h.semana, h.operacion_id, h.anulada_por, 'hoja' as cobro from app.kardex_hoja h
    where h.org_id = v_org and h.vehiculo_id = v_veh.id and h.gestion = v_g
    union all
    select c.semana, c.operacion_id, c.anulada_por, c.tipo from app.kardex_cobro c
    where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.semana is not null),
  vivas as (
    select distinct on (m.semana) m.semana, m.operacion_id from mov m where m.anulada_por is null order by m.semana, m.cobro is distinct from v_cobra, m.cobro),
  serv as (select e.semana from app.semanas_en_servicio(v_org, v_g, v_veh.id) e),
  filas as (
    select s.n, s.lunes, vivo.operacion_id as vivo,
           case when vivo.operacion_id is not null then 'comprada'
                when not v_semanal or not exists (select 1 from serv where serv.semana = s.n) then 'fuera' -- quien hoy no paga por semana no debe ninguna
                when s.lunes <= v_hoy then 'sin_comprar'
                else 'por_venir' end as estado
    from (select n, app.lunes_de(v_org, v_g, n) as lunes from generate_series(1, 52) n) s
    left join vivas vivo on vivo.semana = s.n
    where v_semanal or exists (select 1 from mov m where m.semana = s.n))
  select coalesce(jsonb_agg(jsonb_build_object('semana', f.n, 'lunes', f.lunes, 'estado', f.estado,
           'compra', case when f.vivo is not null then app.kardex_detalle(v_org, f.vivo, v_tz) end,
           'anuladas', coalesce((select jsonb_agg(app.kardex_detalle(v_org, a.operacion_id, v_tz) || jsonb_build_object('anulacion', app.kardex_anulacion(v_org, a.anulada_por, v_tz))
                                                  order by r.created_at)
                                 from mov a join app.operacion r on r.org_id = v_org and r.id = a.anulada_por where a.semana = f.n and a.anulada_por is not null), '[]'::jsonb))
           order by f.n), '[]'::jsonb),
         jsonb_build_object('compradas', count(*) filter (where f.estado = 'comprada'), 'sin_comprar', count(*) filter (where f.estado = 'sin_comprar'),
                            'por_venir', count(*) filter (where f.estado = 'por_venir'), 'fuera', count(*) filter (where f.estado = 'fuera'),
                            'anuladas', (select count(*) from mov a where a.anulada_por is not null))
    into v_semanas, v_resumen
  from filas f;

  select jsonb_build_object(
           'compra', (select app.kardex_detalle(v_org, c.operacion_id, v_tz) from app.kardex_cobro c
                      where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_anual' and c.anulada_por is null),
           'anuladas', coalesce((select jsonb_agg(app.kardex_detalle(v_org, c.operacion_id, v_tz) || jsonb_build_object('anulacion', app.kardex_anulacion(v_org, c.anulada_por, v_tz))
                                                  order by r.created_at)
                                 from app.kardex_cobro c join app.operacion r on r.org_id = v_org and r.id = c.anulada_por
                                 where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_anual'), '[]'::jsonb))
    into v_anual
  -- Solo pagos anuales ya cargados (antes de la regla por semanas).
  where exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.tipo = 'frecuencia_anual');

  v_res := jsonb_build_object(
    'vehiculo', jsonb_build_object('id', v_veh.id, 'codigo', v_veh.codigo, 'placa', v_datos.placa, 'titular', v_datos.titular, 'linea', v_datos.linea,
                                   'modalidad', v_veh.modalidad, 'baja_fecha', v_veh.baja_fecha, 'alta', nullif(v_alta, date '0001-01-01')),
    'gestion', v_g, 'hoy', v_hoy, 'cobra', v_cobra,
    'gestiones', app.gestiones_para_elegir(v_org, v_g),
    'semanas', v_semanas,
    'resumen', v_resumen,
    'anual', v_anual,
    'previas', null, 'nivelaciones', '[]'::jsonb, 'nivelacion', null);

  select * into v_prev from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = v_veh.id and hp.gestion = v_g;
  v_res := v_res || jsonb_build_object(
    'previas', case when v_prev.vehiculo_id is not null then jsonb_build_object('hojas', v_prev.hojas, 'exento', v_prev.exento, 'motivo', v_prev.motivo) end,
    'nivelaciones', (select coalesce(jsonb_agg(app.kardex_detalle(v_org, c.operacion_id, v_tz)
                                               || jsonb_build_object('anulada', c.anulada_por is not null,
                                                                     'anulacion', case when c.anulada_por is not null then app.kardex_anulacion(v_org, c.anulada_por, v_tz) end)
                                               order by o.created_at), '[]'::jsonb)
                     from app.kardex_cobro c join app.operacion o on o.org_id = c.org_id and o.id = c.operacion_id
                     where c.org_id = v_org and c.vehiculo_id = v_veh.id and c.gestion = v_g and c.semana is null and c.tipo <> 'frecuencia_anual'));
  if v_cobra is not null then
    select * into v_f from app.faltante_hojas_a(v_org, v_veh.id, v_g);
    v_precio := app.precio_uso(v_org, case when v_cobra = 'hoja' then 'nivelacion' else v_cobra end, v_hoy);
    select pg.fecha_limite_regularizacion into v_limite
    from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = v_org and g.anio = v_g;
    v_limite := coalesce(v_limite, app.lunes_de(v_org, v_g, 52) + 5);
    v_res := v_res || jsonb_build_object(
      'nivelacion', jsonb_build_object('estado', v_f.estado, 'exento', v_f.exento, 'motivo', v_f.motivo, 'base', v_f.base, 'previas', v_f.previas, 'nivelado', v_f.nivelado,
                                       'niveladas_tarde', (select t.tarde from app.faltante_hojas_a(v_org, v_veh.id, v_g, 0, null, v_limite) t),
                                       'minimo', v_f.minimo, 'faltante', v_f.faltante, 'precio', v_precio, 'total', v_precio * v_f.faltante));
  end if;
  return v_res;
end $function$;

CREATE OR REPLACE FUNCTION public.elegibilidad_canaston(p_gestion integer DEFAULT NULL::integer, p_corte date DEFAULT NULL::date, p_linea uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_g int;
  v_corte date;
  v_ini date;
  v_limite date;
  v_min int;
  v_cero int;
  v_precio numeric;
  v_semanal numeric;
  v_volqueta numeric;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  if p_linea is not null and not exists (select 1 from app.linea l where l.org_id = v_org and l.id = p_linea) then
    raise exception 'línea no encontrada' using errcode = 'P0002';
  end if;
  v_hoy := app.hoy();
  v_corte := coalesce(p_corte, v_hoy);
  if not isfinite(v_corte) or v_corte > v_hoy then
    raise exception 'la fecha de corte no puede ser futura: hoy es %', to_char(v_hoy, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));
  v_ini := app.inicio_gestion(v_org, v_g);
  if v_corte < v_ini then
    raise exception 'la gestión % empieza el %', v_g, to_char(v_ini, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select pg.fecha_limite_regularizacion, pg.minimo_hojas, pg.minimo_hojas_cero into v_limite, v_min, v_cero
  from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id where g.org_id = v_org and g.anio = v_g;
  v_limite := coalesce(v_limite, app.lunes_de(v_org, v_g, 52) + 5); -- sin fecha configurada: el último sábado de la semana 52
  v_min := coalesce(v_min, 48);
  v_cero := coalesce(v_cero, 52);
  v_precio := app.precio_uso(v_org, 'nivelacion', v_hoy);
  v_semanal := app.precio_uso(v_org, 'frecuencia_semanal', v_hoy);
  v_volqueta := app.precio_uso(v_org, 'frecuencia_volqueta', v_hoy);

  with veh as (
    select ve.id, ve.codigo, ve.modalidad, app.cobra_modalidad(ve.modalidad) as cobra, ve.baja_fecha, coalesce(app.vehiculo_alta(v_org, ve.id), date '0001-01-01') as alta
    from app.vehiculo ve
    where ve.org_id = v_org and app.cobra_modalidad(ve.modalidad) is not null and (p_linea is null or ve.linea_id = p_linea)
      and (ve.baja_fecha is null or ve.baja_fecha >= v_ini)),
  calc as (
    select v.*, d.placa, d.titular, d.linea, f.*,
           case when f.estado = 'sin_datos' then 'sin_datos' when f.exento then 'exento' when f.faltante > 0 then 'no_elegible' else 'elegible' end as veredicto
    from veh v
    cross join lateral app.faltante_hojas_a(v_org, v.id, v_g, 0, v_corte, v_limite) f
    cross join lateral app.vehiculo_datos(v_org, v.id) d
    where v.alta <= v_ini + 363),
  filas as (
    select c.*, case when c.veredicto = 'no_elegible' then c.faltante end as pendiente,
           case c.cobra when 'hoja' then v_precio when 'frecuencia_semanal' then v_semanal else v_volqueta end as precio_fila
    from calc c)
  select jsonb_build_object(
           'gestion', v_g, 'corte', v_corte, 'hoy', v_hoy, 'limite', v_limite,
           'semanas_restantes', case when v_hoy <= v_ini + 363 then (select count(*) from generate_series(1, 52) n where app.lunes_de(v_org, v_g, n) > v_hoy) end, 'minimo', v_min, 'minimo_cero', v_cero, 'precio', v_precio, 'precio_semanal', v_semanal, 'precio_volqueta', v_volqueta,
           'gestiones', app.gestiones_para_elegir(v_org, v_g),
           'resumen', jsonb_build_object('total', count(*), 'elegibles', count(*) filter (where f.veredicto = 'elegible'),
                                         'no_elegibles', count(*) filter (where f.veredicto = 'no_elegible'), 'sin_datos', count(*) filter (where f.veredicto = 'sin_datos'),
                                         'exentos', count(*) filter (where f.veredicto = 'exento'), 'faltante', coalesce(sum(f.pendiente), 0),
                                         'monto', case when coalesce(bool_or(f.pendiente is not null and f.precio_fila is null), false) then null
                                                       else coalesce(sum(f.precio_fila * f.pendiente), 0) end),
           'vehiculos', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', f.id, 'codigo', f.codigo, 'placa', f.placa, 'titular', f.titular, 'linea', f.linea,
                                    'modalidad', f.modalidad, 'cobra', f.cobra, 'baja_fecha', f.baja_fecha, 'alta', nullif(f.alta, date '0001-01-01'),
                                    'alta_mitad', f.alta > v_ini and f.alta <= v_ini + 363, 'estado', f.veredicto,
                                    'compradas', case when f.veredicto in ('elegible', 'no_elegible') then f.base - f.previas end, 'previas', f.previas,
                                    'niveladas', f.nivelado, 'niveladas_tarde', f.tarde, 'minimo', case when f.veredicto in ('elegible', 'no_elegible') then f.minimo end,
                                    'faltante', f.pendiente, 'monto', f.precio_fila * f.pendiente, 'motivo', f.motivo)
                       order by case f.veredicto when 'no_elegible' then 0 when 'sin_datos' then 1 when 'elegible' then 2 else 3 end, f.pendiente desc nulls last, f.placa, f.codigo),
                       '[]'::jsonb))
    into v_res
  from filas f;
  return v_res;
end $function$;


-- Las previas valen para todas las modalidades: la bitácora deja de llamarlas "hojas".
comment on table app.hoja_previa is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Semanas del sistema anterior","registro":["vehiculo_id","gestion"]}';

-- El pago anual ya no existe: quien quiera pagar el año junto elige todas sus semanas en un recibo.
drop function public.cobrar_frecuencia_anual(uuid, uuid, int, numeric);
