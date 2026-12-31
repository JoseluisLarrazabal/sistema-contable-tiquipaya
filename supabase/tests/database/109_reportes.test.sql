begin;
select plan(99);

-- ============================================================ fixture
insert into auth.users (id, email, raw_user_meta_data) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local', '{}'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local', '{"nombre": "Nombre falsificado"}'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local', '{}'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local', '{}');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

-- Fecha fija a mitad de mes: las operaciones se insertan por SQL directo (sin asiento) y anularlas con otro mes que el suyo se rechaza a propósito
-- (operacion_validar), así que la prueba no puede correr un día 1 ni con fechas relativas que crucen el mes. Tampoco mezcla el reloj real con app.hoy.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.hoy() returns date language sql security definer as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
grant execute on function pg_temp.hoy() to authenticated;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(extract(year from pg_temp.hoy() - 5)::int, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2020-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, 'BOB'),
  ('13', 'Caja ingresos USD', 'deudora', 'activo', true, 'USD'),
  ('14', 'Caja ahorro USD', 'deudora', 'activo', true, 'USD'),
  ('15', 'Caja ingresos Bs 2', 'deudora', 'activo', true, 'BOB')) v (codigo, nombre, nat, clase, imp, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'CB']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_caja('AUS', 'Caja ahorro USD', 'ahorro', 'USD', '14');
select public.guardar_caja('IN2', 'Caja ingresos Bs 2', 'ingresos', 'BOB', '15');
select public.asignar_caja('a0000000-0000-0000-0000-00000000000c', 'ingresos', 'BOB', 'ING');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('EXTRA', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro del afiliado', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('CAMBIO', 'Cambio entre cajas', 'traspaso', 'CB', null, false, true);
select public.guardar_concepto('GARANT', 'Garantía', 'garantia', 'HR', null, false, true);
select public.guardar_concepto('MATER', 'Material de venta', 'material', 'HR', null, false, true);
insert into app.persona (org_id, codigo, nombre, tipo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'P1', 'Persona 1', 'natural');

create temp sequence sq start 90000;
create temp table op (k text primary key, id uuid);
-- Operación por SQL directo de una línea. p_dest/p_imp: traspaso a otra caja.
create function pg_temp.ins(p_k text, p_dias int, p_sentido text, p_caja text, p_total numeric, p_concepto text, p_serie text,
  p_dest text default null, p_imp numeric default null, p_tc numeric default null, p_persona text default null, p_veh uuid default null) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, persona_id, vehiculo_id, serie, numero)
  select k.org_id, pg_temp.hoy() - p_dias, p_sentido, k.id, d.id, k.moneda, p_total, p_imp, p_tc, pe.id, p_veh, p_serie, nextval('sq')
  from app.caja k left join app.caja d on d.org_id = k.org_id and d.codigo = p_dest
  left join app.persona pe on pe.org_id = k.org_id and pe.codigo = p_persona
  where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = p_caja returning id into v;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
  select c.org_id, v, 1, c.id, p_total from app.concepto c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_concepto;
  perform pg_temp.flush();
  insert into op values (p_k, v);
  return v;
end $$;
create function pg_temp.an(p_k text, p_dias int) returns uuid language plpgsql as $$
declare v uuid;
begin v := app.anular_operacion((select id from op where k = p_k), pg_temp.hoy() - p_dias, 'error de cobro'); perform pg_temp.flush(); return v; end $$;
create function pg_temp.caja(p text) returns uuid language sql as $$
  select id from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
-- Recibo de una operación como lo muestran los reportes.
create function pg_temp.rec(p_k text) returns text language sql as $$
  select app.recibo_texto(serie, numero) from app.operacion where id = (select id from op where k = p_k) $$;
-- El recibo tal como lo nombra su anulación: con el año si es de otro.
create function pg_temp.anulado(p_k text) returns text language sql as $$
  select app.recibo_ref(o.serie, o.numero, o.fecha, a.fecha) from app.operacion o join app.operacion a on a.revierte_a = o.id
  where o.id = (select id from op where k = p_k) $$;
-- Documento de un concepto en un reporte (por recibo).
create function pg_temp.doc(r jsonb, p_concepto text, p_recibo text) returns jsonb language sql as $$
  select d from jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c, jsonb_array_elements(c -> 'documentos') d
  where c ->> 'codigo' = p_concepto and d ->> 'recibo' = p_recibo $$;
create function pg_temp.conc(r jsonb, p_concepto text) returns text language sql as $$
  select concat_ws('|', c ->> 'cantidad', c ->> 'bs', c ->> 'usd') from jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c
  where c ->> 'codigo' = p_concepto $$;
create function pg_temp.grp(r jsonb, p_grupo text) returns text language sql as $$
  select concat_ws('|', g ->> 'cantidad', g ->> 'bs', g ->> 'usd') from jsonb_array_elements(r -> 'grupos') g where g ->> 'grupo' = p_grupo $$;
create function pg_temp.cj(r jsonb, p_caja text) returns text language sql as $$
  select concat_ws('|', c ->> 'saldo_inicial', c ->> 'ingresos', c ->> 'egresos', c ->> 'neto', c ->> 'saldo_final') from jsonb_array_elements(r -> 'cajas') c where c ->> 'codigo' = p_caja $$;
create function pg_temp.mv(r jsonb, p_caja text, p_k text) returns jsonb language sql as $$
  select m from jsonb_array_elements(r -> 'movimientos') m where m ->> 'caja' = p_caja and m ->> 'recibo' = pg_temp.rec(p_k) $$;

select pg_temp.con();
-- Antes del periodo (día -5 y -4): saldos iniciales
select pg_temp.ins('o1', 5, 'entrada', 'ING', 200, 'HOJA', 'HR');
select pg_temp.ins('o2', 4, 'entrada', 'AHO', 50, 'AHORRO', 'AH', p_persona => 'P1');
select pg_temp.ins('o3', 4, 'entrada', 'IUS', 100, 'HOJA', 'HR', p_tc => 6.96);
select pg_temp.ins('a', 3, 'entrada', 'ING', 100, 'HOJA', 'HR');
-- Día -2
select pg_temp.ins('b', 2, 'entrada', 'ING', 50, 'HOJA', 'HR');
select pg_temp.an('b', 2); -- anulada el mismo día
select pg_temp.ins('c', 2, 'entrada', 'ING', 30, 'HOJA', 'HR');
-- Día -1
select pg_temp.an('a', 1); -- el original es de antes del periodo
select pg_temp.ins('d', 1, 'entrada', 'ING', 40, 'HOJA', 'HR');
insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero, persona_id)
select k.org_id, pg_temp.hoy() - 1, 'entrada', k.id, 'BOB', 12, 'HR', nextval('sq'), (select id from app.persona where codigo = 'P1')
from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'ING';
insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
select o.org_id, o.id, v.n, c.id, v.imp from app.operacion o cross join (values (1, 'HOJA', 7), (2, 'EXTRA', 5)) v (n, cod, imp)
join app.concepto c on c.org_id = o.org_id and c.codigo = v.cod where o.total = 12 and o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.flush();
insert into op select 'e', id from app.operacion where total = 12 and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.ins('g', 1, 'entrada', 'ING', 60, 'GARANT', 'HR');
select pg_temp.ins('e1', 1, 'salida', 'ING', 20, 'EGRESO', 'EG');
select pg_temp.ins('k', 1, 'salida', 'AHO', 8, 'EGRESO', 'EG');
-- Hoy
select pg_temp.ins('h', 0, 'entrada', 'ING', 90, 'HOJA', 'HR');
select pg_temp.ins('m', 0, 'entrada', 'ING', 20, 'MATER', 'HR');
select pg_temp.ins('u', 0, 'entrada', 'IUS', 25, 'HOJA', 'HR', p_tc => 6.96);
select pg_temp.ins('x', 0, 'entrada', 'AHO', 10, 'AHORRO', 'AH', p_persona => 'P1');
select pg_temp.ins('tp', 0, 'salida', 'ING', 15, 'CAMBIO', 'CB', 'IN2', 15);
select pg_temp.ins('t2', 0, 'salida', 'IUS', 10, 'CAMBIO', 'CB', 'ING', 69.60, 6.96);
select pg_temp.an('c', 0); -- anulada otro día, dentro del periodo
select pg_temp.an('d', 0); -- anulada hoy: fuera de un periodo que termina ayer
select pg_temp.an('k', 0); -- una salida anulada

-- ============================================================ REP-01: ingresos por documento (periodo día -2 a hoy)
create temp table r1 as select public.reporte_ingresos(pg_temp.hoy() - 2, pg_temp.hoy()) r;
select is(pg_temp.grp((select r from r1), 'servicios'), '3.0000|2.00|25.00', 'servicios: cantidad, Bs y $us (las anuladas no suman)');
select is(pg_temp.grp((select r from r1), 'materiales'), '1.0000|20.00|0', 'materiales: grupo propio');
select is(pg_temp.grp((select r from r1), 'otras'), '1.0000|60.00|0', 'la garantía va en Otras entradas, con subtotal propio');
select is((select concat_ws('|', r -> 'total' ->> 'cantidad', r -> 'total' ->> 'bs', r -> 'total' ->> 'usd') from r1), '5.0000|82.00|25.00', 'total general; Bs y $us nunca se suman entre sí');
select is(pg_temp.conc((select r from r1), 'HOJA'), '2.0000|-3.00|25.00', 'concepto: -100 (anula una de antes) + 7 + 90 en Bs; 25 en $us');
select is(pg_temp.conc((select r from r1), 'EXTRA'), '1.0000|5.00|0', 'segundo concepto de una operación de dos líneas');
select is((select jsonb_array_length(c -> 'documentos') from r1, jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c where c ->> 'codigo' = 'HOJA'), 7,
  'HOJA lista 7 documentos: la anulación de a, b, c, d, e, h y u (las anulaciones de b, c y d no salen aparte)');
select is(pg_temp.doc((select r from r1), 'HOJA', pg_temp.rec('b')) ->> 'anulado', 'true', 'anulada el mismo día: una sola fila marcada');
select is(pg_temp.doc((select r from r1), 'HOJA', pg_temp.rec('b')) ->> 'bs', '50.00', 'la fila anulada conserva su importe (no suma)');
select is(pg_temp.doc((select r from r1), 'HOJA', pg_temp.rec('c')) ->> 'anulado', 'true', 'anulada otro día dentro del periodo: una sola fila marcada');
select is((select count(*)::int from r1, jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c, jsonb_array_elements(c -> 'documentos') d
           where (d ->> 'anulado')::boolean), 3, 'tres filas anuladas: b, c y d');
select is((select d ->> 'bs' || '|' || (d ->> 'anula') from r1, jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c, jsonb_array_elements(c -> 'documentos') d
           where d ->> 'anula' is not null), '-100.00|' || pg_temp.anulado('a'), 'anulación de un original anterior al periodo: sale en negativo con el recibo que anula');
select is(pg_temp.doc((select r from r1), 'HOJA', pg_temp.rec('e')) ->> 'cliente', 'Persona 1', 'cliente del documento');
-- Anulación fuera del periodo: ayer, d (anulada hoy) cuenta normal; c (anulada hoy) también; la anulación de a sale negativa.
create temp table r2 as select public.reporte_ingresos(pg_temp.hoy() - 2, pg_temp.hoy() - 1) r;
select is(pg_temp.conc((select r from r2), 'HOJA'), '2.0000|-23.00|0', 'periodo que termina ayer: c y d cuentan (su anulación es de hoy) y b no; -100 + 30 + 40 + 7 = -23');
select is(pg_temp.doc((select r from r2), 'HOJA', pg_temp.rec('d')) ->> 'anulado', 'false', 'anulada después del periodo: cuenta normal, sin marca');
select is((select r -> 'total' ->> 'bs' from r2), '42.00', 'total del periodo que termina ayer: HOJA -23, EXTRA 5 y la garantía 60');
-- Traspasos y ahorro no son ingresos
select is((select count(*)::int from r1, jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c where c ->> 'codigo' in ('CAMBIO', 'AHORRO', 'EGRESO')),
  0, 'ni traspasos, ni ahorro, ni egresos aparecen como ingreso');
-- Cuadra con las cajas, calculado aparte sobre app.caja_movimiento
select is((select sum(m.delta) from app.caja_movimiento m join app.operacion o on o.id = m.operacion_id
           where m.caja_id = pg_temp.caja('ING') and m.fecha between pg_temp.hoy() - 2 and pg_temp.hoy() and o.sentido = 'entrada'), 82.00,
  'las entradas de ING menos el traspaso recibido son el total en Bs de REP-01');
select is((select sum(c.entradas + c.anulaciones_previas) from generate_series(0, 2) d (n), public.caja_diaria(pg_temp.hoy() - d.n) c where c.codigo = 'ING') - 69.60,
  82.00, 'la suma de los días de caja_diaria (entradas + anulaciones de días anteriores) menos el traspaso recibido da lo mismo');

-- ============================================================ REP-02: resumen
create temp table s1 as select public.resumen_ingresos(pg_temp.hoy() - 2, pg_temp.hoy()) r;
select is((select r -> 'total' from s1), (select r -> 'total' from r1), 'REP-02 y REP-01: mismo total general');
select is((select jsonb_agg(jsonb_build_object('c', c ->> 'codigo', 'q', c -> 'cantidad', 'b', c -> 'bs', 'u', c -> 'usd') order by c ->> 'codigo')
           from s1, jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c),
          (select jsonb_agg(jsonb_build_object('c', c ->> 'codigo', 'q', c -> 'cantidad', 'b', c -> 'bs', 'u', c -> 'usd') order by c ->> 'codigo')
           from r1, jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c), 'REP-02 es la suma de REP-01, concepto por concepto');
select is((select count(*)::int from s1, jsonb_array_elements(r -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c where c ? 'documentos'), 0, 'el resumen no lleva documentos');
select is((select string_agg(g ->> 'nombre', ',' order by ord) from s1, jsonb_array_elements(r -> 'grupos') with ordinality g (g, ord)), 'Servicios,Materiales,Otras entradas', 'orden y nombre de los grupos');
select is(public.resumen_ingresos(pg_temp.hoy() - 400, pg_temp.hoy() - 399) -> 'grupos', '[]'::jsonb, 'un periodo sin operaciones: sin grupos y total cero');
select is(public.resumen_ingresos(pg_temp.hoy() - 400, pg_temp.hoy() - 399) -> 'total' ->> 'bs', '0', 'total cero');

-- ============================================================ REP-04 (cajas de ingresos) y REP-03 (ahorro)
create temp table c4 as select public.reporte_caja('ingresos', pg_temp.hoy() - 2, pg_temp.hoy()) r;
create temp table c3 as select public.reporte_caja('ahorro', pg_temp.hoy() - 2, pg_temp.hoy()) r;
select is(pg_temp.cj((select r from c4), 'ING'), '300.00|251.60|35.00|116.60|416.60', 'ING: inicial 300; ingresos 12+60+20+90+69,60; egresos 20+15; la anulación de a (-100) va aparte');
select is(pg_temp.cj((select r from c4), 'IUS'), '100.00|25.00|10.00|15.00|115.00', 'IUS en dólares, aparte');
select is((select string_agg(c ->> 'codigo', ',' order by ord) from c4, jsonb_array_elements(r -> 'cajas') with ordinality c (c, ord)), 'IN2,ING,IUS', 'REP-04 solo trae las cajas de ingresos');
select is((select string_agg(c ->> 'codigo', ',' order by ord) from c3, jsonb_array_elements(r -> 'cajas') with ordinality c (c, ord)), 'AHO,AUS', 'REP-03 solo trae las cajas de ahorro');
select is(pg_temp.cj((select r from c3), 'AHO'), '50.00|10.00|0|10.00|60.00', 'AHO: inicial 50; ingresos 10; la salida anulada no suma');
select is((select string_agg(concat_ws(':', c ->> 'codigo', c ->> 'entregas_recibidas', c ->> 'entregas_hechas'), ' ' order by c ->> 'codigo') from c4, jsonb_array_elements(r -> 'cajas') c),
  'IN2:15.00:0 ING:69.60:15.00 IUS:0:10.00', 'lo entregado de una caja general a otra se informa aparte, también si cambia de moneda: cada lado en la suya');
select is(pg_temp.cj((select r from c3), 'AUS'), '0|0|0|0|0', 'caja sin movimientos: todo en cero');
select is((select jsonb_array_length(r -> 'movimientos') from c4), 14, 'REP-04: 1 de IN2, 11 filas de ING y 2 de IUS (la anulación de b, c y d no salen aparte)');
select is((select jsonb_array_length(r -> 'movimientos') from c3), 2, 'REP-03: x y la salida anulada');
-- Mismo resultado que caja_diaria, caja por caja
select is((select c ->> 'saldo_inicial' from c4, jsonb_array_elements(r -> 'cajas') c where c ->> 'codigo' = 'ING')::numeric,
          (select saldo_inicial from public.caja_diaria(pg_temp.hoy() - 2) where codigo = 'ING'), 'el saldo inicial del periodo es el de caja_diaria del primer día');
select is((select c ->> 'saldo_final' from c4, jsonb_array_elements(r -> 'cajas') c where c ->> 'codigo' = 'ING')::numeric,
          (select saldo_final from public.caja_diaria(pg_temp.hoy()) where codigo = 'ING'), 'el saldo final del periodo es el de caja_diaria del último día (ING)');
select is((select string_agg(x.f::text, ',' order by x.cod) from (select cd.codigo cod, cd.saldo_final f from public.caja_diaria(pg_temp.hoy()) cd) x),
          (select string_agg((c ->> 'saldo_final')::numeric(18, 2)::text, ',' order by c ->> 'codigo') from (select * from c4 union all select * from c3) q, jsonb_array_elements(q.r -> 'cajas') c),
          'las cinco cajas: saldo final del reporte = caja_diaria de hoy');
select is((select (c ->> 'neto')::numeric from c3, jsonb_array_elements(r -> 'cajas') c where c ->> 'codigo' = 'AHO'),
          (select sum(entradas - salidas + anulaciones_previas) from generate_series(0, 2) d (n), public.caja_diaria(pg_temp.hoy() - d.n) where codigo = 'AHO'),
          'el neto del periodo es la suma de los días de caja_diaria');
-- Detalle de los movimientos
select is(pg_temp.mv((select r from c4), 'ING', 'b') ->> 'anulado', 'true', 'anulada dentro del periodo: una fila marcada');
select is(pg_temp.mv((select r from c4), 'ING', 'b') ->> 'ingreso', '50.00', 'con su importe, sin sumarlo');
select is(pg_temp.mv((select r from c4), 'ING', 'b') ->> 'egreso', null, 'y sin egreso');
select is((select m ->> 'ingreso' || '|' || (m ->> 'anula') from c4, jsonb_array_elements(r -> 'movimientos') m where m ->> 'anula' is not null and m ->> 'caja' = 'ING'),
          '-100.00|' || pg_temp.anulado('a'), 'anulación de una operación anterior: ingreso en negativo y el recibo que anula');
select is(pg_temp.mv((select r from c4), 'ING', 'e1') ->> 'egreso', '20.00', 'egreso');
select is(pg_temp.mv((select r from c4), 'ING', 'e1') ->> 'operacion', 'Egreso', 'operación = concepto');
select is(pg_temp.mv((select r from c4), 'ING', 'e') ->> 'operacion', 'Hoja de ruta (+1)', 'varias líneas: la primera y cuántas más');
select is(pg_temp.mv((select r from c4), 'ING', 'e') -> 'conceptos', '["Hoja de ruta", "Otro ingreso"]'::jsonb, 'varias líneas: todos sus conceptos');
select is(pg_temp.mv((select r from c4), 'ING', 'e1') -> 'conceptos', '["Egreso"]'::jsonb, 'una línea: su concepto');
select is((select m -> 'conceptos' from c4, jsonb_array_elements(r -> 'movimientos') m where m ->> 'anula' is not null), '["Hoja de ruta"]'::jsonb, 'la anulación lleva los conceptos de lo que anula');
select is(pg_temp.mv((select r from c4), 'ING', 'e') ->> 'cliente', 'Persona 1', 'cliente');
select is(pg_temp.mv((select r from c4), 'ING', 'tp') ->> 'detalle', 'Traspaso a IN2', 'traspaso: a qué caja');
select is(pg_temp.mv((select r from c4), 'IN2', 'tp') ->> 'detalle', 'Traspaso desde ING', 'y desde cuál');
select is(pg_temp.mv((select r from c4), 'ING', 't2') ->> 'ingreso', '69.60', 'traspaso de USD recibido en Bs: el importe destino');
select is(pg_temp.mv((select r from c4), 'IUS', 't2') ->> 'egreso', '10.00', 'y sale de la caja en dólares con su total');
select is(pg_temp.mv((select r from c4), 'IUS', 'u') ->> 'moneda', 'USD', 'cada movimiento lleva la moneda de su caja');
select is(pg_temp.mv((select r from c3), 'AHO', 'k') ->> 'anulado', 'true', 'salida anulada dentro del periodo: marcada');
select is(pg_temp.mv((select r from c3), 'AHO', 'k') ->> 'egreso', '8.00', 'con su importe');
select is((select m ->> 'hora' from c4, jsonb_array_elements(r -> 'movimientos') m limit 1) ~ '^\d\d:\d\d$', true, 'hora HH:MM');
select is((select string_agg(m ->> 'recibo', ',' order by ord) from c4, jsonb_array_elements(r -> 'movimientos') with ordinality m (m, ord) where m ->> 'fecha' = (pg_temp.hoy() - 2)::text),
          pg_temp.rec('b') || ',' || pg_temp.rec('c'), 'orden cronológico dentro del día');

-- ============================================================ periodo y argumentos
select pg_temp.con();
select is(public.reporte_ingresos() ->> 'desde', pg_temp.hoy()::text, 'sin fechas: hoy');
select is(public.reporte_ingresos(pg_temp.hoy() - 1) ->> 'hasta', (pg_temp.hoy() - 1)::text, 'solo la inicial: ese día');
select is(public.reporte_ingresos(null, pg_temp.hoy() - 1) ->> 'desde', (pg_temp.hoy() - 1)::text, 'solo la final: ese día');
select is(pg_temp.err('select public.reporte_ingresos(pg_temp.hoy() - 31, pg_temp.hoy())'), 'P0001', 'REP-01: más de 31 días');
select is(pg_temp.err('select public.reporte_ingresos(pg_temp.hoy() - 30, pg_temp.hoy())'), 'ok', 'REP-01: 31 días justos');
select is(pg_temp.err('select public.reporte_caja(''ingresos'', pg_temp.hoy() - 31, pg_temp.hoy())'), 'P0001', 'REP-03/04: más de 31 días');
select is(pg_temp.err('select public.resumen_ingresos(pg_temp.hoy() - 366, pg_temp.hoy())'), 'P0001', 'REP-02: más de 366 días');
select is(pg_temp.err('select public.resumen_ingresos(pg_temp.hoy() - 365, pg_temp.hoy())'), 'ok', 'REP-02: 366 días justos');
select is(pg_temp.err('select public.reporte_ingresos(pg_temp.hoy(), pg_temp.hoy() - 1)'), 'P0001', 'periodo invertido');
select is(pg_temp.err('select public.reporte_ingresos(pg_temp.hoy(), pg_temp.hoy() + 1)'), 'P0001', 'REP-01: fecha futura');
select is(pg_temp.err('select public.resumen_ingresos(pg_temp.hoy(), pg_temp.hoy() + 1)'), 'P0001', 'REP-02: fecha futura');
select is(pg_temp.err('select public.reporte_caja(''ingresos'', pg_temp.hoy(), pg_temp.hoy() + 1)'), 'P0001', 'REP-03/04: fecha futura');
select is(pg_temp.err('select public.reporte_ingresos(''-infinity'', pg_temp.hoy())'), 'P0001', 'fecha infinita');
select is(pg_temp.err('select public.reporte_caja(''otra'', pg_temp.hoy(), pg_temp.hoy())'), 'P0001', 'tipo de caja inválido');
select is(pg_temp.err('select public.reporte_caja(null, pg_temp.hoy(), pg_temp.hoy())'), 'P0001', 'tipo de caja nulo');

-- ============================================================ REP-03/04 contra /caja (caja_diaria), con anulaciones de días anteriores
-- Un día suelto: sin operaciones anuladas dentro del periodo por una anulación de otro día, ingresos, egresos y anulaciones previas son los de /caja.
create function pg_temp.caja_rep(p_tipo text, p_dias int) returns text language sql as $$
  select string_agg(concat_ws('|', c ->> 'codigo', trim_scale((c ->> 'ingresos')::numeric), trim_scale((c ->> 'egresos')::numeric), trim_scale((c ->> 'anulaciones_previas')::numeric), trim_scale((c ->> 'saldo_final')::numeric)), ';' order by c ->> 'codigo')
  from jsonb_array_elements(public.reporte_caja(p_tipo, pg_temp.hoy() - p_dias, pg_temp.hoy() - p_dias) -> 'cajas') c $$;
create function pg_temp.caja_dia(p_tipo text, p_dias int) returns text language sql as $$
  select string_agg(concat_ws('|', d.codigo, trim_scale(d.entradas), trim_scale(d.salidas), trim_scale(d.anulaciones_previas), trim_scale(d.saldo_final)), ';' order by d.codigo)
  from public.caja_diaria(pg_temp.hoy() - p_dias) d where d.tipo = p_tipo $$;
select is(pg_temp.caja_rep('ingresos', 1), pg_temp.caja_dia('ingresos', 1), 'REP-04 un día con la anulación de a (de antes): ingresos, egresos, anulaciones previas y saldo = /caja');
select is(pg_temp.caja_rep('ingresos', 0), pg_temp.caja_dia('ingresos', 0), 'REP-04 hoy con las anulaciones de c y d (de antes): = /caja');
select is(pg_temp.caja_rep('ahorro', 1), pg_temp.caja_dia('ahorro', 1), 'REP-03 un día: = /caja');
select is(pg_temp.caja_rep('ahorro', 0), pg_temp.caja_dia('ahorro', 0), 'REP-03 hoy: = /caja');
select is((select (c ->> 'anulaciones_previas')::numeric from jsonb_array_elements(public.reporte_caja('ingresos', pg_temp.hoy() - 1, pg_temp.hoy() - 1) -> 'cajas') c where c ->> 'codigo' = 'ING'),
  -100.00, 'la anulación de a (Bs 100 de antes) es una línea aparte, no resta de los ingresos');

-- ============================================================ anulación por la vía pública (public.anular_recibos, de la anulación de recibos)
select pg_temp.con();
create temp table ya as select pg_temp.conc(public.reporte_ingresos(pg_temp.hoy(), pg_temp.hoy()), 'HOJA') antes;
select pg_temp.ins('y', 0, 'entrada', 'ING', 33, 'HOJA', 'HR');
select public.anular_recibos(array[(select id from op where k = 'y')], 'prueba de reportes');
select pg_temp.flush();
select is(pg_temp.conc(public.reporte_ingresos(pg_temp.hoy(), pg_temp.hoy()), 'HOJA'), (select antes from ya), 'anular_recibos: el recibo anulado hoy no suma en REP-01');
select is(pg_temp.doc(public.reporte_ingresos(pg_temp.hoy(), pg_temp.hoy()), 'HOJA', pg_temp.rec('y')) ->> 'anulado', 'true', 'anular_recibos: sale una sola fila, marcada «Anulado»');
select is(pg_temp.mv(public.reporte_caja('ingresos', pg_temp.hoy(), pg_temp.hoy()), 'ING', 'y') ->> 'anulado', 'true', 'anular_recibos: REP-04 también lo marca');

-- ============================================================ otros ingresos (serie IN) y reposiciones (serie MV) por public.registrar_ingreso
select pg_temp.adm();
select public.configurar_serie(s, s, 0) from unnest(array['IN', 'MV']) s;
select public.guardar_concepto('AFIL', 'Afiliación', 'ingreso_restringido', 'IN', null, false, true);
select public.guardar_concepto('REPO', 'Reposición de hoja', 'ingreso_restringido', 'MV', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('REPO', date '2025-01-01', 25);
create temp table ri as select pg_temp.grp(r, 'servicios') serv, pg_temp.grp(r, 'materiales') mat, (select concat_ws('|', c ->> 'ingresos') from jsonb_array_elements(public.reporte_caja('ingresos', pg_temp.hoy(), pg_temp.hoy()) -> 'cajas') c where c ->> 'codigo' = 'ING') ing
  from (select public.resumen_ingresos(pg_temp.hoy(), pg_temp.hoy()) r) x;
select public.registrar_ingreso('rep-in', '{"concepto":"AFIL","importe":40,"pagador":"Taller Uno"}'::jsonb);
select public.registrar_ingreso('rep-mv1', '{"concepto":"REPO","importe":25,"pagador":"Taller Uno"}'::jsonb);
select public.registrar_ingreso('rep-mv2', '{"concepto":"REPO","importe":25,"pagador":"Taller Dos"}'::jsonb);
select pg_temp.flush();
create temp table r5 as select public.resumen_ingresos(pg_temp.hoy(), pg_temp.hoy()) r;
select is(pg_temp.conc((select r from r5), 'AFIL'), '1.0000|40.00|0', 'REP-02: el otro ingreso (serie IN) sale con su concepto');
select is(pg_temp.conc((select r from r5), 'REPO'), '2.0000|50.00|0', 'REP-02: las reposiciones (serie MV) salen agrupadas por concepto');
select is(pg_temp.grp((select r from r5), 'materiales'), (select mat from ri), 'REP-02: las reposiciones no van en «Materiales»');
select is((select (split_part(pg_temp.grp(r, 'servicios'), '|', 2)::numeric - split_part(serv, '|', 2)::numeric) from r5, ri), 90.00, 'REP-02: van en Servicios (40 + 25 + 25)');
select is((select count(*)::int from jsonb_array_elements(public.reporte_ingresos(pg_temp.hoy(), pg_temp.hoy()) -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c, jsonb_array_elements(c -> 'documentos') d
           where c ->> 'codigo' in ('AFIL', 'REPO')), 3, 'REP-01: los tres recibos salen como documentos');
select is((select count(*)::int from jsonb_array_elements(public.reporte_caja('ingresos', pg_temp.hoy(), pg_temp.hoy()) -> 'movimientos') m where m ->> 'operacion' in ('Afiliación', 'Reposición de hoja')),
  3, 'REP-04: los tres recibos salen en los movimientos de la caja');
select is((select (c ->> 'ingresos')::numeric from jsonb_array_elements(public.reporte_caja('ingresos', pg_temp.hoy(), pg_temp.hoy()) -> 'cajas') c where c ->> 'codigo' = 'ING') - (select ing::numeric from ri),
  90.00, 'REP-04: los ingresos de la caja suben 90');

-- ============================================================ roles, otra org y permisos
select pg_temp.adm();
select is(pg_temp.err('select public.reporte_ingresos()'), 'ok', 'ADM puede REP-01');
select is(pg_temp.err('select public.resumen_ingresos()'), 'ok', 'ADM puede REP-02');
select is(pg_temp.err('select public.reporte_caja(''ahorro'')'), 'ok', 'ADM puede REP-03');
select pg_temp.aux();
select is(pg_temp.err('select public.reporte_ingresos()'), '42501', 'AUX no ve REP-01');
select is(pg_temp.err('select public.resumen_ingresos()'), '42501', 'AUX no ve REP-02');
select is(pg_temp.err('select public.reporte_caja(''ingresos'')'), '42501', 'AUX no ve REP-04');
select pg_temp.admb();
select is(public.reporte_ingresos(pg_temp.hoy() - 5, pg_temp.hoy()) -> 'grupos', '[]'::jsonb, 'otra org: REP-01 sin nada de A');
select is(public.resumen_ingresos(pg_temp.hoy() - 5, pg_temp.hoy()) -> 'total' ->> 'bs', '0', 'otra org: REP-02 en cero');
select is(public.reporte_caja('ingresos', pg_temp.hoy() - 5, pg_temp.hoy()), jsonb_build_object('tipo', 'ingresos', 'desde', pg_temp.hoy() - 5, 'hasta', pg_temp.hoy(),
  'cajas', '[]'::jsonb, 'movimientos', '[]'::jsonb), 'otra org: REP-04 sin cajas ni movimientos');
select ok(has_function_privilege('authenticated', 'public.reporte_ingresos(date, date, text)', 'execute') and not has_function_privilege('anon', 'public.reporte_ingresos(date, date, text)', 'execute')
  and has_function_privilege('authenticated', 'public.resumen_ingresos(date, date, text)', 'execute') and not has_function_privilege('anon', 'public.resumen_ingresos(date, date, text)', 'execute')
  and has_function_privilege('authenticated', 'public.reporte_caja(text, date, date)', 'execute') and not has_function_privilege('anon', 'public.reporte_caja(text, date, date)', 'execute'),
  'permisos: solo authenticated');
select ok(not has_function_privilege('authenticated', 'app.filas_ingresos(uuid, date, date)', 'execute') and not has_function_privilege('authenticated', 'app.ingresos_json(uuid, date, date, boolean)', 'execute')
  and not has_function_privilege('authenticated', 'app.periodo_reporte(uuid, date, date, int)', 'execute'), 'los ayudantes de app no se pueden llamar desde fuera');

select * from finish();
rollback;
