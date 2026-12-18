-- CFG-01a: lista guiada de configuración. Una fila por requisito para cobrar el primer recibo; ninguna regla vive en la interfaz.
-- Lectura pura (ADM, CON): el SECURITY DEFINER lee las tablas de app porque el estado cruza varias (series, reglas, tarifas, usuarios).

-- La pantalla de series necesita saber si una serie ya emitió números (no se puede cambiar). Columna nueva al final.
create or replace view public.v_series with (security_invoker = true) as
  select codigo, nombre, ultimo, usada from app.serie;

-- Lecturas de las pantallas de configuración. v_cajas calcula el saldo por fila con un helper; aquí no hace falta.
create view public.v_cajas_catalogo with (security_invoker = true) as
  select id, codigo, nombre, tipo, moneda, cuenta_codigo from app.caja;
create view public.v_gestiones with (security_invoker = true) as
  select id, anio, fecha_inicio, fecha_fin, estado from app.gestion;
revoke all on public.v_cajas_catalogo, public.v_gestiones from public, anon, authenticated;
grant select on public.v_cajas_catalogo, public.v_gestiones to authenticated;

create function public.estado_configuracion()
returns table (clave text, titulo text, ok boolean, aviso boolean, detalle text, ruta text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_n int;
  v_a int;
  v_b int;
  v_c int;
  v_txt text;
  s record;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy();

  -- Gestión que cubre hoy y está abierta.
  select g.anio::text into v_txt from app.gestion g
  where g.org_id = v_org and g.estado = 'abierto' and v_hoy between g.fecha_inicio and g.fecha_fin;
  clave := 'gestion'; titulo := 'Gestión contable abierta'; ruta := '/configuracion/gestion'; aviso := false;
  ok := v_txt is not null;
  detalle := case when ok then 'Gestión ' || v_txt || ' abierta.' else 'No hay una gestión abierta que cubra hoy.' end;
  return next;

  -- Plan de cuentas que rige hoy.
  select p.codigo into v_txt from app.plan_cuentas p
  where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1;
  clave := 'plan'; titulo := 'Plan de cuentas activo'; ruta := '/configuracion/plan'; aviso := false;
  ok := v_txt is not null;
  detalle := case when ok then 'Plan «' || v_txt || '» vigente.' else 'Ningún plan de cuentas está activo.' end;
  return next;

  -- Series con número inicial confirmado: existir en app.serie ya significa que alguien lo fijó con configurar_serie.
  for s in select * from (values ('HR', 'hojas de ruta'), ('AH', 'ahorro'), ('MV', 'materiales y otros cobros'), ('EG', 'egresos')) t (codigo, uso) loop
    select e.ultimo into v_n from app.serie e where e.org_id = v_org and e.codigo = s.codigo;
    clave := 'serie_' || lower(s.codigo); titulo := 'Serie ' || s.codigo || ' (' || s.uso || ')'; ruta := '/configuracion/series'; aviso := false;
    ok := v_n is not null;
    detalle := case when ok then 'El próximo recibo será el N.º ' || (v_n + 1) || '.' else 'Falta fijar el número inicial.' end;
    return next;
  end loop;

  -- Cajas: ingresos y ahorro en Bs son las que usa la ventanilla. Aviso: una caja cuya cuenta no sirve en el plan vigente.
  select count(*) filter (where c.tipo = 'ingresos' and c.moneda = 'BOB'),
         count(*) filter (where c.tipo = 'ahorro' and c.moneda = 'BOB'),
         count(*)
    into v_a, v_b, v_n from app.caja c where c.org_id = v_org;
  select count(*) into v_c from app.caja c
  where c.org_id = v_org and exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= v_hoy)
    and not exists (select 1 from app.cuenta u where u.org_id = v_org and u.codigo = c.cuenta_codigo and u.imputable and u.activa
                    and u.plan_id = (select p.id from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= v_hoy order by p.vigente_desde desc limit 1));
  clave := 'cajas'; titulo := 'Cajas de ingresos y de ahorro (Bs)'; ruta := '/configuracion/cajas';
  ok := v_a > 0 and v_b > 0;
  aviso := ok and v_c > 0;
  detalle := case when not ok then 'Faltan: ' || concat_ws(' y ', case when v_a = 0 then 'caja de ingresos en Bs' end, case when v_b = 0 then 'caja de ahorro en Bs' end) || '.'
                  when aviso then v_c || ' caja(s) usan una cuenta que no existe o no es imputable en el plan vigente.'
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

  -- Conceptos activos: cada uno necesita regla contable vigente y, si no es de importe libre, tarifa vigente.
  select count(*),
         count(*) filter (where not exists (select 1 from app.regla_contable r where r.org_id = k.org_id and r.concepto_id = k.id and r.vigente_desde <= v_hoy)),
         count(*) filter (where not k.importe_libre and not exists (select 1 from app.tarifa t where t.org_id = k.org_id and t.concepto_id = k.id and t.vigente_desde <= v_hoy))
    into v_n, v_a, v_b from app.concepto k where k.org_id = v_org and k.activo;
  clave := 'conceptos'; titulo := 'Conceptos con regla contable y tarifa'; ruta := '/configuracion/conceptos'; aviso := false;
  ok := v_n > 0 and v_a = 0 and v_b = 0;
  detalle := case when v_n = 0 then 'No hay conceptos activos.'
                  when ok then v_n || ' concepto(s) activos, todos con regla' || (case when exists (select 1 from app.concepto z where z.org_id = v_org and z.activo and not z.importe_libre) then ' y tarifa' else '' end) || '.'
                  else concat_ws(' · ', case when v_a > 0 then v_a || ' sin regla vigente' end, case when v_b > 0 then v_b || ' sin tarifa vigente' end) || '.' end;
  return next;

  for s in select * from (values ('hoja', 'Concepto de la hoja de ruta (uso «hoja»)'), ('ahorro', 'Concepto del ahorro (uso «ahorro»)')) t (uso, tit) loop
    select k.codigo into v_txt from app.concepto k where k.org_id = v_org and k.uso = s.uso and k.activo;
    clave := 'uso_' || s.uso; titulo := s.tit; ruta := '/configuracion/conceptos'; aviso := false;
    ok := v_txt is not null;
    detalle := case when ok then 'Concepto ' || v_txt || '.' else 'Ningún concepto activo tiene este uso.' end;
    return next;
  end loop;

  -- Usuarios: hace falta al menos un ADM y un AUX; sin CON es solo aviso.
  select count(*) filter (where u.rol = 'ADM'), count(*) filter (where u.rol = 'CON'), count(*) filter (where u.rol = 'AUX')
    into v_a, v_b, v_c from app.usuario_rol u where u.org_id = v_org and u.activo;
  clave := 'usuarios'; titulo := 'Usuarios con rol'; ruta := '/configuracion/usuarios';
  ok := v_a > 0 and v_c > 0;
  aviso := ok and v_b = 0;
  detalle := 'ADM ' || v_a || ' · CON ' || v_b || ' · AUX ' || v_c || case when not ok then '. Hace falta al menos un ADM y un AUX.' when aviso then '. Sin usuario de Contabilidad.' else '.' end;
  return next;
end $$;
revoke execute on function public.estado_configuracion() from public, anon;
grant execute on function public.estado_configuracion() to authenticated;
