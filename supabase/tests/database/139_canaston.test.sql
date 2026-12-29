-- CAN-01: requisitos y entrega del Canastón. El reloj se simula con app.hoy(uuid): 1-dic-2027, gestión 2027.
begin;
select plan(103);
-- Estas pruebas arman semanas ya cumplidas con la carga del sistema anterior en gestiones 2027+: aquí se abre su tope (233 lo prueba).
create or replace function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as $$ select 2200 $$;

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-12-01', true);

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
-- Org A empezó a usar el sistema a mitad de la gestión 2027: se puede marcar lo de antes hasta 2027, no 2028.
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2027-06-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol)
select case rol when 'ADM-B' then 'bbbbbbbb-0000-0000-0000-000000000001'::uuid else 'aaaaaaaa-0000-0000-0000-000000000001' end, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p_rol text) returns void language sql security definer as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from pg_temp.quien where rol = p_rol)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql security definer as $$ select v from pg_temp.ids where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(g) from generate_series(2025, 2028) g;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true), ('13', 'Cuentas por cobrar', 'deudora', 'activo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false), ('31', 'Capital', 'acreedora', 'patrimonio', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', true), ('44', 'Cuotas', 'acreedora', 'ingreso', true),
  ('45', 'Multas nuevas', 'acreedora', 'ingreso', true), ('42', 'Ganancia cambio', 'acreedora', 'ingreso', true),
  ('43', 'Multas', 'acreedora', 'ingreso', true), ('6', 'Gastos', 'deudora', 'gasto', false), ('62', 'Perdida cambio', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'IN', 'EG', 'RC']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_centro_costo('F1', 'Fondo uno', '2025-01-01');
select public.marcar_cuenta_deuda('13', 'cobrar');
select public.guardar_concepto(c, c, 'ingreso_restringido', 'IN', null, false, true, false, '{ADM,CON,AUX}') from unnest(array['CUOTA', 'PRO', 'OTRO']) c;
select public.guardar_concepto(c, c, 'ingreso_libre', 'IN', null, false, true) from unnest(array['CUOTA2', 'MULTA']) c;
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('GASTO', 'Gasto', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('hoja', 'HOJA');
select pg_temp.como('CON');
select public.guardar_tarifa('CUOTA', '2025-01-01', 100), public.guardar_tarifa('PRO', '2025-01-01', 150), public.guardar_tarifa('OTRO', '2025-01-01', 10),
  public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.como('ADM');
select public.guardar_regla(c, 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['OTRO', 'HOJA']) c;
select public.guardar_regla(c, 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"44","importe":"total"}]')
from unnest(array['CUOTA', 'CUOTA2', 'PRO']) c;
select public.guardar_regla('MULTA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"43","importe":"total"}]');
select public.guardar_regla('DEUDAE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');

insert into ids select 'L1', public.guardar_linea('L1', 'Línea uno');
insert into ids select x.k, public.guardar_persona(null, x.cod, x.nom, x.doc, 'natural')
from (values ('juan', 'S-1', 'Juan', '1111'), ('maria', 'S-2', 'María', '2222'), ('pedro', 'S-3', 'Pedro', '3333'), ('ana', 'S-4', 'Ana', '4444'),
             ('luis', 'S-5', 'Luis', '5555')) x (k, cod, nom, doc);
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), x.modo, case when x.modo = 'hoja_ruta' then pg_temp.v('L1') end, x.placa, pg_temp.v(x.p), date '2020-01-01')
from (values ('v1', 'hoja_ruta', '1001AAA', 'juan'), ('v2', 'hoja_ruta', '1002AAA', 'juan'), ('v4', 'hoja_ruta', '1004AAA', 'maria'),
             ('rad', 'radio_movil', '2001RAD', 'maria'), ('cam', 'camioneta', '3002CAM', 'pedro'), ('vol', 'volqueta', '3001VOL', 'pedro')) x (k, modo, placa, p);
select public.afiliar(pg_temp.v('ana'), pg_temp.v('L1'), date '2027-01-01');
select pg_temp.como('CON');
select public.guardar_hojas_previas(pg_temp.v(x.v), 2027, x.n, false, 'Sistema anterior') from (values ('v1', 52), ('v2', 52), ('rad', 52), ('v4', 10)) x (v, n);

create function pg_temp.pagar(p_clave text, p_concepto text, p_quien jsonb, p_gestion int, p_importe numeric, p_cant int default 1) returns text language plpgsql as $$
declare r text;
begin
  r := pg_temp.err(format('select public.registrar_ingreso(%L, %L::jsonb, true)', p_clave,
    jsonb_build_object('concepto', p_concepto, 'importe', p_importe, 'cantidad', p_cant, 'gestion', p_gestion) || p_quien));
  perform pg_temp.flush();
  return r;
end $$;
create function pg_temp.deveh(p text) returns jsonb language sql as $$ select jsonb_build_object('vehiculo_id', pg_temp.v(p)) $$;
create function pg_temp.desocio(p text) returns jsonb language sql as $$ select jsonb_build_object('persona_id', pg_temp.v(p)) $$;
create function pg_temp.fila(p text) returns jsonb language sql as $$
  select e from jsonb_array_elements(public.elegibilidad_canaston(2027) -> 'vehiculos') e where e ->> 'vehiculo_id' = pg_temp.v(p)::text $$;
create function pg_temp.req(p text) returns text language sql as $$
  select concat_ws(' ', f ->> 'cuota_pagada', f ->> 'pro_pagado', trim_scale((f ->> 'multas')::numeric)) from (select pg_temp.fila(p) as f) x $$;
create function pg_temp.entregar(p text, p_g int default 2027, p_obs text default null) returns text language sql as $$
  select pg_temp.err(format('select public.entregar_canaston(%L, %s, %L)', pg_temp.v(p), p_g, p_obs)) $$;
create function pg_temp.op(p_clave text) returns uuid language sql security definer as $$
  select id from app.operacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and idempotency_key = 'ingreso:' || p_clave $$;
create function pg_temp.deuda(p_clave text, p_socio text, p_importe numeric, p_contra text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  r := public.crear_obligacion_sin_efectivo(p_clave, jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'moneda', 'BOB', 'importe', p_importe,
    'persona_id', pg_temp.v(p_socio), 'descripcion', 'Deuda ficticia',
    'contrapartida', jsonb_build_object('cuenta', p_contra) || case when p_contra like '4%' then jsonb_build_object('fondo', 'F1') else '{}' end));
  perform pg_temp.flush();
  return r;
end $$;
grant execute on all functions in schema pg_temp to authenticated;
grant select on quien, ids to authenticated;
set local role authenticated;

-- ============================================================ el requisito del concepto
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.fijar_requisito_concepto('CUOTA', 'cuota_sindical')$$), '^42501', 'AUX no fija requisitos');
select pg_temp.como('CON');
select matches(pg_temp.err($$select public.fijar_requisito_concepto('HOJA', 'cuota_sindical')$$), '^P0001: el concepto HOJA es un requisito', 'no en un concepto con uso');
select matches(pg_temp.err($$select public.fijar_requisito_concepto('GASTO', 'multa')$$), '^P0001: el concepto GASTO es un requisito', 'ni en un egreso');
select matches(pg_temp.err($$select public.fijar_requisito_concepto('OTRO', 'x')$$), '^P0001: requisito inválido', 'valor inválido');
select matches(pg_temp.err($$select public.fijar_requisito_concepto('NADA', null)$$), '^P0002', 'concepto que no existe');
select lives_ok($$select public.fijar_requisito_concepto('CUOTA', 'cuota_sindical'), public.fijar_requisito_concepto('CUOTA2', 'cuota_sindical'),
  public.fijar_requisito_concepto('PRO', 'pro_canaston'), public.fijar_requisito_concepto('MULTA', 'multa')$$, 'CON fija los requisitos; dos conceptos pueden compartir uno');
select is((select requisito from public.v_conceptos where codigo = 'CUOTA2'), 'cuota_sindical', 'v_conceptos lo muestra');

-- ============================================================ sin nada pagado
select is(pg_temp.req('v1'), 'false false 0', 'v1: ni cuota ni Pro-Canastón, sin multas');
select matches(pg_temp.entregar('v4'), '^P0001: no se puede entregar el Canastón 2027: falta \d+ hoja\(s\), la cuota sindical, el Pro-Canastón$', 'dice todo lo que falta');
select matches(pg_temp.entregar('cam'), '^P0001: camionetas y volquetas no reciben', 'camioneta no');
select matches(pg_temp.entregar('vol'), '^P0001: camionetas y volquetas no reciben', 'volqueta no');
select ok(not pg_temp.fila('cam') ? 'cuota_pagada', 'la camioneta no lleva requisitos en la lista');

-- ============================================================ cobrar: la gestión
select pg_temp.como('AUX');
select matches(pg_temp.pagar('p0', 'CUOTA', pg_temp.deveh('v1'), null, 100), '^P0001: el concepto CUOTA pide la gestión', 'sin gestión no');
select matches(pg_temp.pagar('p0', 'OTRO', pg_temp.deveh('v1'), 2027, 10), '^P0001: el concepto OTRO no lleva gestión', 'un concepto sin requisito no lleva gestión');
select is(pg_temp.pagar('otro', 'OTRO', pg_temp.deveh('v1'), null, 10), 'ok', 'y sin gestión se cobra como antes');
select matches(pg_temp.pagar('p0', 'CUOTA', pg_temp.deveh('v1'), 2025, 100), '^P0001: la gestión debe ser 2026, 2027 o 2028', 'ni muy atrás');
select matches(pg_temp.pagar('p0', 'CUOTA', pg_temp.deveh('v1'), 2029, 100), '^P0001: la gestión debe ser', 'ni muy adelante');
select matches(pg_temp.pagar('p0', 'CUOTA', pg_temp.deveh('v1'), 2027, 200, 2), '^P0001: se cobra una gestión por recibo', 'una por recibo');
select matches(pg_temp.pagar('p0', 'CUOTA', '{"pagador":"Alguien"}', 2027, 100), '^P0001: la cuota sindical se cobra a un socio', 'no a un nombre suelto');
select is(pg_temp.pagar('c1', 'CUOTA', pg_temp.deveh('v1'), 2027, 100), 'ok', 'AUX cobra la cuota por la placa');
reset role;
select is((select l.gestion from app.operacion_linea l where l.operacion_id = pg_temp.op('c1')), 2027, 'la gestión queda en la línea');
set local role authenticated;
select is(pg_temp.pagar('c1', 'CUOTA', pg_temp.deveh('v1'), 2027, 100), 'ok', 'el reintento con la misma clave devuelve el recibo');
select matches(pg_temp.pagar('c1', 'CUOTA', pg_temp.deveh('v1'), 2028, 100), '^P0001: la clave c1 ya se usó con otros datos', 'otra gestión no es el mismo pedido');
select matches(pg_temp.pagar('c2', 'CUOTA', pg_temp.deveh('v2'), 2027, 100), '^P0001: este socio ya pagó la cuota sindical de la gestión 2027 \(recibo ', 'por su otro vehículo tampoco');
select pg_temp.como('CON');
select matches(pg_temp.pagar('c2', 'CUOTA2', pg_temp.desocio('juan'), 2027, 80), '^P0001: este socio ya pagó la cuota sindical', 'ni con otro concepto del mismo requisito');
select pg_temp.como('AUX');
select is(public.registrar_ingreso('c3', jsonb_build_object('concepto', 'CUOTA', 'importe', 100, 'gestion', 2028) || pg_temp.deveh('v1'), false) ->> 'duplicado', 'false',
  'la siguiente gestión sí, y el mismo día no parece un cobro duplicado');
reset role;
select pg_temp.flush();
set local role authenticated;
select is((select jsonb_array_length(public.requisitos_del_socio(pg_temp.v('v1')) -> 'pagados')), 2, 'la ventanilla ve lo que ya pagó el titular');
select is(public.requisitos_del_socio(null, pg_temp.v('maria')) - 'anterior_en_sistema', '{"gestion": 2027, "pagados": [], "multas": 0, "sin_canaston": false}'::jsonb, 'y lo de un socio por persona');
select matches(pg_temp.entregar('v1'), '^42501', 'AUX no entrega');

select pg_temp.como('CON');
select is(pg_temp.req('v1'), 'true false 0', 'cuota pagada, falta el Pro-Canastón');
select is(pg_temp.req('v2'), 'true false 0', 'la cuota es del socio: vale para sus dos vehículos');
select matches(pg_temp.entregar('v1'), 'falta el Pro-Canastón$', 'solo falta eso');
select lives_ok(format($$select public.anular_recibos(array[%L]::uuid[], 'cobro equivocado')$$, pg_temp.op('c1')), 'se anula el recibo de la cuota');
select is(pg_temp.req('v1'), 'false false 0', 'anulado, vuelve a faltar');
select is(pg_temp.pagar('c4', 'CUOTA', pg_temp.deveh('v1'), 2027, 100), 'ok', 'y se puede volver a cobrar');
select is(pg_temp.pagar('p1', 'PRO', pg_temp.deveh('v1'), 2027, 150), 'ok', 'Pro-Canastón pagado');
select is(pg_temp.req('v1'), 'true true 0', 'todo en orden');

-- ============================================================ con cobros vigentes no se cambia el requisito
select matches(pg_temp.err($$select public.fijar_requisito_concepto('CUOTA', null)$$), '^P0001: el concepto CUOTA ya tiene cobros vigentes', 'no se quita');
select matches(pg_temp.err($$select public.fijar_requisito_concepto('PRO', 'multa')$$), '^P0001: el concepto PRO ya tiene cobros vigentes', 'ni se cambia');
select matches(pg_temp.err($$select public.fijar_requisito_concepto('OTRO', 'cuota_sindical')$$), '^P0001: el concepto OTRO ya tiene 1 cobro\(s\) vigente\(s\) sin gestión',
  'lo cobrado sin gestión no contaría como pagado');

-- ============================================================ multas
select matches(pg_temp.err($$select pg_temp.deuda('q1', 'juan', 100, '44')$$), '^P0001: la cuenta 44 es de la cuota sindical o del Pro-Canastón: se cobra en Otros ingresos',
  'la cuota no se registra como deuda');
create temp table d as select pg_temp.deuda('m1', 'juan', 50, '43') as j;
select pg_temp.deuda('o1', 'juan', 70, '41'), pg_temp.deuda('o2', 'juan', 30, '31');
select is(pg_temp.req('v1'), 'true true 50', 'solo cuenta la deuda contra la cuenta de multas');
select pg_temp.como('AUX');
select is(concat_ws(' ', public.requisitos_del_socio(pg_temp.v('v1')) ->> 'multas', public.requisitos_del_socio(pg_temp.v('v1')) ->> 'sin_canaston',
    public.requisitos_del_socio(null, pg_temp.v('pedro')) ->> 'sin_canaston'), '50.00 false true', 'la ventanilla ve las multas y quién solo tiene camioneta o volqueta');
select pg_temp.como('CON');
select matches(pg_temp.entregar('v1'), 'falta multas por Bs 50.00$', 'con multa no se entrega');
select lives_ok($$select public.cobrar_pagar_obligacion('pg1', jsonb_build_object('obligacion_id', (select j ->> 'obligacion_id' from d), 'caja', 'ING', 'importe', 20))$$, 'pago parcial');
select is(pg_temp.req('v1'), 'true true 30', 'cuenta el saldo');
select lives_ok($$select public.cobrar_pagar_obligacion('pg2', jsonb_build_object('obligacion_id', (select j ->> 'obligacion_id' from d), 'caja', 'ING', 'importe', 30))$$, 'pago total');
select is(pg_temp.req('v1'), 'true true 0', 'pagada, ya no cuenta');
create temp table d2 as select pg_temp.deuda('m2', 'juan', 25, '43') as j;
select is(pg_temp.req('v1'), 'true true 25', 'otra multa');
select lives_ok($$select public.anular_asiento_obligacion((select (j ->> 'asiento_id')::uuid from d2), 'multa mal puesta')$$, 'se anula');
select is(pg_temp.req('v1'), 'true true 0', 'anulada, no cuenta');
create temp table mt3 as select pg_temp.deuda('mt3', 'juan', 25, '43') as j;
create function pg_temp.pasar_a(p_clave text, p_deuda text, p_a text) returns text language sql as $$
  select public.reclasificar_obligacion(p_clave, jsonb_build_object('obligacion_id', p_deuda, 'persona_id', pg_temp.v(p_a), 'motivo', 'Era de otro', 'respaldo', 'Nota 1')) ->> 'obligacion_id' $$;
create temp table mt4 as select pg_temp.pasar_a('t1', (select j ->> 'obligacion_id' from mt3), 'maria') as id;
select is(pg_temp.req('v1') || ' · ' || (public.requisitos_del_socio(null, pg_temp.v('maria')) ->> 'multas'), 'true true 0 · 25.00', 'una multa pasada a otra persona la debe esa persona');
create temp table mt5 as select pg_temp.pasar_a('t2', (select id from mt4), 'juan') as id;
select is(pg_temp.req('v1'), 'true true 25', 'y si vuelve, sigue siendo multa');
select matches(pg_temp.entregar('v1'), 'falta multas por Bs 25.00$', 'y sigue bloqueando la entrega');
select lives_ok($$select public.cobrar_pagar_obligacion('pg3', jsonb_build_object('obligacion_id', (select id from mt5), 'caja', 'ING', 'importe', 25))$$, 'se cobra');

-- ============================================================ pago anterior al sistema
select pg_temp.como('AUX');
select matches(pg_temp.err(format($$select public.marcar_requisito_previo(array[%L]::uuid[], 2027, 'cuota_sindical', 'x')$$, pg_temp.v('maria'))), '^42501', 'AUX no marca');
select pg_temp.como('CON');
select matches(pg_temp.err(format($$select public.marcar_requisito_previo(array[%L]::uuid[], 2027, 'cuota_sindical', '  ')$$, pg_temp.v('maria'))), '^P0001: escribe el motivo', 'pide motivo');
reset role;
create temp table antes as select count(*) as n from app.operacion;
grant select on antes to authenticated;
set local role authenticated;
select matches(pg_temp.err(format($$select public.marcar_requisito_previo(array[%L]::uuid[], 2028, 'cuota_sindical', 'x')$$, pg_temp.v('maria'))),
  '^P0001: el sistema ya se usaba cuando empezó la gestión 2028', 'de una gestión que ya transcurre en el sistema no hay nada anterior');
select is(concat_ws(' ', public.socios_sin_requisito('cuota_sindical', 2027) ->> 'se_marca', public.socios_sin_requisito('cuota_sindical', 2028) ->> 'se_marca'),
  'true false', 'y la lista no lo ofrece');
select is(public.marcar_requisito_previo(array[pg_temp.v('maria'), pg_temp.v('juan'), pg_temp.v('maria')], 2027, 'cuota_sindical', 'Cobrado en Contabilidad Visual'), 1,
  'de a varios: marca a quien falta, salta al que ya pagó');
select is(public.marcar_requisito_previo(array[pg_temp.v('maria')], 2027, 'cuota_sindical', 'otra vez'), 0, 'marcar dos veces no duplica');
select is(public.marcar_requisito_previo(array[pg_temp.v('maria')], 2027, 'pro_canaston', 'Cobrado antes'), 1, 'el Pro-Canastón también');
reset role;
select is((select count(*) from app.operacion), (select n from antes), 'marcar no crea dinero ni asiento');
set local role authenticated;
select is(pg_temp.req('rad'), 'true true 0', 'cuenta como pagado');
select matches(pg_temp.pagar('p2', 'CUOTA', pg_temp.deveh('rad'), 2027, 100), 'ya pagó la cuota sindical de la gestión 2027 \(marcado como pagado antes del sistema\)', 'y no se vuelve a cobrar');
create temp table marcas as select (e ->> 'id')::uuid as id, e ->> 'nombre' as nombre from jsonb_array_elements(public.socios_sin_requisito('cuota_sindical') -> 'marcados') e;
select is((select string_agg(nombre, ',') from marcas), 'María', 'la lista muestra los marcados');
select is((select string_agg(e ->> 'nombre', ',' order by e ->> 'nombre') from jsonb_array_elements(public.socios_sin_requisito('cuota_sindical') -> 'socios') e), 'Ana,Pedro',
  'sin cuota: afiliados y titulares que no pagaron ni están marcados (Luis no es socio)');
select is((select string_agg(e ->> 'nombre', ',' order by e ->> 'nombre') from jsonb_array_elements(public.socios_sin_requisito('pro_canaston', 2028) -> 'socios') e), 'Juan,María',
  'Pro-Canastón: solo titulares de hoja de ruta y radiomóvil');
select lives_ok($$select public.anular_requisito_previo(id, 'me equivoqué de socia') from marcas$$, 'la marca se anula con motivo');
select is(pg_temp.req('rad'), 'false true 0', 'y vuelve a faltar');
select matches(pg_temp.err($$select public.anular_requisito_previo(id, 'otra vez') from marcas$$), '^P0002', 'una sola vez');

-- ============================================================ la entrega
select public.fijar_requisito_concepto('MULTA', null);
select matches(pg_temp.entregar('v1'), '^P0001: configura los conceptos de multa antes de entregar', 'sin conceptos de multa no se entrega');
select is(public.elegibilidad_canaston(2027) ->> 'multas_configuradas', 'false', 'y la lista lo avisa');
select public.fijar_requisito_concepto('MULTA', 'multa');
select is(public.elegibilidad_canaston(2027) ->> 'multas_configuradas', 'true', 'configurado');
select is(pg_temp.entregar('v1', 2027, '  Entregado a   su hijo '), 'ok', 'CON entrega');
select is(pg_temp.fila('v1') -> 'entrega' ->> 'persona_id', pg_temp.v('juan')::text, 'la entrega dice a qué socio, para saber si después se le anuló un pago');
select matches(pg_temp.entregar('v1'), '^P0001: el Canastón 2027 de este vehículo ya se entregó el 01/12/2027', 'no dos veces');
select is(concat_ws('|', pg_temp.fila('v1') -> 'entrega' ->> 'titular', pg_temp.fila('v1') -> 'entrega' ->> 'observacion', pg_temp.fila('v1') -> 'entrega' ->> 'usuario'),
  'Juan|Entregado a su hijo|con@test.local', 'la lista dice a quién, quién y la observación');
select pg_temp.como('ADM');
select is(pg_temp.entregar('v2'), 'ok', 'ADM entrega el otro vehículo del mismo socio: no paga dos veces');
select lives_ok(format($$select public.transferir_vehiculo(%L, %L, '2027-12-01', 'venta')$$, pg_temp.v('v1'), pg_temp.v('luis')), 'v1 cambia de dueño');
select is(pg_temp.fila('v1') -> 'entrega' ->> 'titular', 'Juan', 'el Canastón sigue entregado a quien lo recibió');
select matches(pg_temp.entregar('v1'), 'ya se entregó', 'el dueño nuevo no lo vuelve a recibir');
select matches(pg_temp.err(format($$select public.anular_entrega_canaston(%L, '')$$, pg_temp.fila('v1') -> 'entrega' ->> 'id')), '^P0001: escribe el motivo', 'anular pide motivo');
select lives_ok(format($$select public.anular_entrega_canaston(%L, 'se entregó al vehículo equivocado')$$, pg_temp.fila('v1') -> 'entrega' ->> 'id'), 'ADM anula');
select matches(pg_temp.entregar('v1'), 'falta la cuota sindical, el Pro-Canastón$', 'después del cambio manda el titular de hoy');
select is(pg_temp.pagar('c5', 'CUOTA', pg_temp.deveh('v1'), 2027, 100) || pg_temp.pagar('p5', 'PRO', pg_temp.deveh('v1'), 2027, 150), 'okok', 'el dueño nuevo paga lo suyo');
select is(pg_temp.entregar('v1'), 'ok', 'y se vuelve a entregar');
reset role;
select matches(pg_temp.err($$update app.canaston_entrega set observacion = 'x'$$), '^P0001: esto no se edita ni se borra', 'la entrega no se edita');
select matches(pg_temp.err($$delete from app.requisito_previo$$), '^P0001: esto no se edita ni se borra', 'la marca no se borra');

-- ============================================================ modalidad cambiada dentro de la gestión
reset role;
alter table app.kardex_hoja disable trigger user;
insert into app.kardex_hoja (org_id, operacion_id, vehiculo_id, gestion, semana)
values ('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.op('otro'), pg_temp.v('rad'), 2027, 5);
alter table app.kardex_hoja enable trigger user;
set local role authenticated;
select pg_temp.como('CON');
select is(pg_temp.fila('rad') ->> 'estado', 'revisar', 'radiomóvil con una hoja comprada en la gestión: por revisar');
select matches(pg_temp.fila('rad') ->> 'motivo', 'otra modalidad', 'con el motivo');
select matches(pg_temp.entregar('rad'), 'falta revisar la gestión', 'y no se entrega');
select is((public.elegibilidad_canaston(2027) -> 'resumen' ->> 'revisar')::int, 1, 'el resumen la cuenta por revisar');
select public.guardar_hojas_previas(pg_temp.v('rad'), 2027, 0, true, 'Revisado por Contabilidad');
select is(pg_temp.fila('rad') ->> 'estado', 'exento', 'revisado y exento, vuelve a poder recibirlo');

-- ============================================================ reglas de multa reemplazadas
select is(pg_temp.pagar('mu1', 'MULTA', pg_temp.deveh('v1'), null, 5), 'ok', 'la regla de multa queda usada');
create temp table d3 as select pg_temp.deuda('m3', 'luis', 40, '43') as j;
select is(pg_temp.req('v1'), 'true true 40', 'multa del titular de hoy');
select pg_temp.como('ADM');
select public.guardar_regla('MULTA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"45","importe":"total"}]');
select pg_temp.como('CON');
select is(pg_temp.req('v1'), 'true true 0', 'la cuenta de una regla reemplazada ya no es de multas');

-- ============================================================ la lista de una gestión pasada
reset role;
insert into ids select 'rosa', public.guardar_persona(null, 'S-6', 'Rosa', '6666', 'natural');
insert into app.afiliacion (org_id, persona_id, linea_id, vigente_desde, vigente_hasta)
values ('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('rosa'), pg_temp.v('L1'), '2026-02-01', '2026-06-01');
set local role authenticated;
create function pg_temp.sin(p_g int) returns text language sql as $$
  select string_agg(e ->> 'nombre', ',' order by e ->> 'nombre') from jsonb_array_elements(public.socios_sin_requisito('cuota_sindical', p_g) -> 'socios') e $$;
select is(pg_temp.sin(2026), 'Juan,María,Pedro,Rosa', '2026: quien tuvo afiliación o vehículo entonces (ni Ana ni Luis, que llegaron en 2027)');
select ok(pg_temp.sin(2027) !~ 'Rosa', '2027: quien se fue en 2026 ya no está');

-- ============================================================ del 28 al 31 de diciembre
select set_config('test.hoy', '2027-12-29', true);
select is(concat_ws(' ', public.elegibilidad_canaston() ->> 'gestion', public.socios_sin_requisito('cuota_sindical') ->> 'gestion',
  public.requisitos_del_socio(null, pg_temp.v('ana')) ->> 'gestion', public.requisitos_del_socio(null, pg_temp.v('ana')) ->> 'anterior_en_sistema'),
  '2027 2027 2028 true', 'el Kardex abre en la gestión que termina; la ventanilla ya cobra la siguiente');
select set_config('test.hoy', '2027-12-01', true);
reset role;
select has_index('app', 'operacion', 'operacion_persona', 'los pagos de un socio se buscan por índice');
select matches(pg_get_functiondef('public.socios_sin_requisito(text,int)'::regprocedure), 'pagados as materialized', 'y la lista calcula los pagados una sola vez');
set local role authenticated;

-- ============================================================ otra organización
set local role authenticated;
select pg_temp.como('ADM-B');
select matches(pg_temp.entregar('v2'), '^P0002', 'otra organización no entrega ese vehículo');

select * from finish();
rollback;
