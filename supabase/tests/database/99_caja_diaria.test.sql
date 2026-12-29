begin;
select plan(53);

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
  ('14', 'Caja ahorro USD', 'deudora', 'activo', true, 'USD')) v (codigo, nombre, nat, clase, imp, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'CB']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_caja('AUS', 'Caja ahorro USD', 'ahorro', 'USD', '14');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('EXTRA', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro del afiliado', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('CAMBIO', 'Cambio entre cajas', 'traspaso', 'CB', null, false, true);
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
-- Una fila de caja_diaria como texto: inicial|entradas|salidas|anulaciones_previas|final
create function pg_temp.dia(p_caja text, p_dias int default 0) returns text language sql as $$
  select concat_ws('|', saldo_inicial, entradas, salidas, anulaciones_previas, saldo_final) from public.caja_diaria(pg_temp.hoy() - p_dias) where codigo = p_caja $$;
-- Lo mismo calculado a mano sobre app.operacion, sin la vista: efecto ef de cada operación sobre la caja (+total, -total, +importe_destino).
-- entradas/salidas: originales del día no anuladas ese mismo día; previas: efecto contrario al original de las anulaciones de hoy sobre días anteriores.
create function pg_temp.ind(p_caja text, p_dias int default 0) returns text language sql as $$
  with k as (select id from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p_caja),
  e as (select o.id, o.fecha, o.revierte_a,
               case when o.caja_destino_id = k.id then o.importe_destino when o.sentido = 'entrada' then o.total else -o.total end as ef
        from app.operacion o, k where o.caja_id = k.id or o.caja_destino_id = k.id),
  d as (select pg_temp.hoy() - p_dias as f)
  select concat_ws('|',
    (select coalesce(sum(case when e.revierte_a is null then e.ef else -e.ef end), 0) from e, d where e.fecha < d.f)::numeric(18, 2),
    (select coalesce(sum(e.ef), 0) from e, d where e.revierte_a is null and e.fecha = d.f and e.ef > 0
       and not exists (select 1 from app.operacion a where a.revierte_a = e.id and a.fecha = d.f))::numeric(18, 2),
    (select coalesce(-sum(e.ef), 0) from e, d where e.revierte_a is null and e.fecha = d.f and e.ef < 0
       and not exists (select 1 from app.operacion a where a.revierte_a = e.id and a.fecha = d.f))::numeric(18, 2),
    (select coalesce(-sum(o.ef), 0) from e a join e o on o.id = a.revierte_a, d where a.fecha = d.f and o.fecha < d.f)::numeric(18, 2),
    (select coalesce(sum(case when e.revierte_a is null then e.ef else -e.ef end), 0) from e, d where e.fecha <= d.f)::numeric(18, 2)) $$;
create function pg_temp.caja(p text) returns uuid language sql as $$
  select id from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;

select pg_temp.con();
insert into op select 'veh', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1000ABC', (select id from app.persona where codigo = 'P1'), pg_temp.hoy() - 10);
-- Día -2
select pg_temp.ins('a', 2, 'entrada', 'ING', 100, 'HOJA', 'HR');
-- El reporte se prueba con traspasos entre ingresos y ahorro, que desde CAJ-01 ya no se pueden registrar (115 y 136 prueban el rechazo).
alter table app.operacion disable trigger operacion_validar_tesoreria;
select pg_temp.ins('b', 2, 'entrada', 'IUS', 50, 'HOJA', 'HR', p_tc => 6.96);
select pg_temp.ins('c', 2, 'entrada', 'AHO', 40, 'AHORRO', 'AH', p_persona => 'P1');
select pg_temp.ins('veh1', 2, 'entrada', 'AUS', 8, 'HOJA', 'HR', p_tc => 6.96, p_veh => (select id from op where k = 'veh'));
-- ING 12 con dos líneas
insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
select k.org_id, pg_temp.hoy() - 2, 'entrada', k.id, 'BOB', 12, 'HR', nextval('sq') from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'ING';
insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
select o.org_id, o.id, v.n, c.id, v.imp from app.operacion o cross join (values (1, 'HOJA', 7), (2, 'EXTRA', 5)) v (n, cod, imp)
join app.concepto c on c.org_id = o.org_id and c.codigo = v.cod where o.total = 12 and o.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.flush();
insert into op select 'multi', id from app.operacion where total = 12 and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
-- Día -1
select pg_temp.ins('d', 1, 'entrada', 'ING', 30, 'HOJA', 'HR');
select pg_temp.ins('e', 1, 'salida', 'ING', 20, 'EGRESO', 'EG');
select pg_temp.ins('k', 1, 'salida', 'AHO', 8, 'EGRESO', 'EG');
select pg_temp.ins('tp', 1, 'salida', 'ING', 5, 'CAMBIO', 'CB', 'AHO', 5);
-- Hoy
select pg_temp.ins('f', 0, 'entrada', 'ING', 90, 'HOJA', 'HR');
select pg_temp.ins('g', 0, 'entrada', 'AHO', 10, 'AHORRO', 'AH', p_persona => 'P1');
select pg_temp.ins('h', 0, 'entrada', 'ING', 25, 'HOJA', 'HR');
select pg_temp.an('h', 0);
select pg_temp.ins('t1', 0, 'salida', 'ING', 15, 'CAMBIO', 'CB', 'AHO', 15);
select pg_temp.ins('t2', 0, 'salida', 'IUS', 10, 'CAMBIO', 'CB', 'ING', 69.60, 6.96);
select pg_temp.ins('tp2', 0, 'salida', 'ING', 3, 'CAMBIO', 'CB', 'AHO', 3);
select pg_temp.an('tp2', 0);
select pg_temp.an('d', 0);
select pg_temp.flush();
alter table app.operacion enable trigger operacion_validar_tesoreria;
select pg_temp.an('k', 0);
select pg_temp.an('tp', 0);
-- Traspaso USD→Bs de hace 5 días, anulado 4 días atrás (día posterior): neto cero hoy, pero pesa en la fila de ese día.
select pg_temp.ins('fz', 6, 'entrada', 'IUS', 100, 'HOJA', 'HR', p_tc => 6.96);
select pg_temp.ins('tu', 5, 'salida', 'IUS', 10, 'CAMBIO', 'CB', 'ING', 69.60, 6.96);
select pg_temp.an('tu', 4);

-- ============================================================ cuatro cajas separadas
-- Literales: inicial|entradas|salidas|anulaciones_previas|final. Hoy ING: 117 de antes; entra 90 + 69,60 (traspaso USD recibido), sale 15;
-- la «h» (25) y el traspaso «tp2» (3) se anulan hoy mismo y no cuentan; anular hoy «d» (+30) y «tp» (-5) de ayer pesa -30 + 5 = -25.
select is((select count(*)::int from public.caja_diaria()), 4, 'cuatro cajas');
select is((select string_agg(codigo, ',' order by ord) from (select codigo, row_number() over () ord from public.caja_diaria()) x), 'ING,IUS,AHO,AUS',
  'orden: ingresos Bs, ingresos USD, ahorro Bs, ahorro USD');
select is(pg_temp.dia('ING'), '117.00|159.60|15.00|-25.00|236.60', 'ING hoy');
select is(pg_temp.dia('AHO'), '37.00|25.00|0.00|3.00|65.00', 'AHO hoy: ahorro 10 y traspaso recibido 15; anular la salida k (+8) y el traspaso tp (-5) de ayer = +3');
select is(pg_temp.dia('IUS'), '150.00|0.00|10.00|0.00|140.00', 'IUS: en USD, el traspaso a Bs resta el total en USD');
select is(pg_temp.dia('AUS'), '8.00|0.00|0.00|0.00|8.00', 'AUS: solo el cobro con vehículo de hace dos días');
select is((select string_agg(moneda, ',' order by codigo) from public.caja_diaria()), 'BOB,USD,BOB,USD', 'cada caja en su moneda');
select is(pg_temp.dia('ING', 1), '112.00|30.00|25.00|0.00|117.00', 'día anterior: ING con entrada 30 y salidas 20 + 5 (las anulaciones son de hoy)');
select is(pg_temp.dia('AHO', 1), '40.00|5.00|8.00|0.00|37.00', 'día anterior: AHO recibe 5 y paga 8');
select is(pg_temp.dia('ING', 2), '0.00|112.00|0.00|0.00|112.00', 'hace dos días: ING parte de cero');
select is(pg_temp.dia('ING', 3), '0.00|0.00|0.00|0.00|0.00', 'antes de todo: saldo cero');
select is((select count(*)::int from (values ('ING'), ('IUS'), ('AHO'), ('AUS')) c (k), generate_series(0, 3) d (n)
           where pg_temp.dia(c.k, d.n) is distinct from pg_temp.ind(c.k, d.n)), 0,
  'las cuatro cajas, cuatro días: caja_diaria coincide con el cálculo directo sobre app.operacion');
select is(pg_temp.ind('ING'), '117.00|159.60|15.00|-25.00|236.60', 'el cálculo directo da los mismos literales (ING)');
select is((select count(*)::int from public.caja_diaria(pg_temp.hoy()) c where c.saldo_final <> app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', c.caja_id)), 0,
  'el saldo final de hoy es app.caja_saldo, que tiene su propio literal en la prueba de rol authenticated');
select is(app.caja_dia_negativo('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.caja('ING'), pg_temp.hoy() - 5), null, 'caja_dia_negativo: ninguna caja pasa a negativo');

-- Anulación en un día posterior de un traspaso USD→Bs: el destino Bs pierde importe_destino, el origen USD recupera el total.
select is(pg_temp.dia('ING', 4), '69.60|0.00|0.00|-69.60|0.00', 'día de la anulación: la caja Bs destino recibe -importe_destino (-69,60)');
select is(pg_temp.dia('IUS', 4), '90.00|0.00|0.00|10.00|100.00', 'día de la anulación: la caja USD origen recibe +total (+10)');
select is((select count(*)::int from (values ('ING'), ('IUS')) c (k), generate_series(4, 5) d (n)
           where pg_temp.dia(c.k, d.n) is distinct from pg_temp.ind(c.k, d.n)), 0, 'traspaso anulado otro día: caja_diaria coincide con el cálculo directo');
select ok((select prosecdef from pg_proc where oid = 'app.caja_dia_negativo(uuid,uuid,date)'::regprocedure), 'caja_dia_negativo es security definer');

-- ============================================================ detalle
select is((select count(*)::int from public.movimientos_caja(pg_temp.caja('ING'))), 7, 'ING hoy: 7 filas (f, h, t1, t2, tp2 y las anulaciones de d y tp; la de h y tp2 no se lista aparte)');
select is((select anulada from public.movimientos_caja(pg_temp.caja('ING')) where recibo = (select app.recibo_texto(serie, numero) from app.operacion where id = (select id from op where k = 'h'))),
  true, 'la venta anulada el mismo día sale marcada');
select is((select coalesce(sum(entrada), 0) || '|' || coalesce(sum(salida), 0) from public.movimientos_caja(pg_temp.caja('ING')) where not anulada and not es_anulacion), '159.60|15.00',
  'sin anuladas ni anulaciones, el detalle suma las entradas y salidas de la caja diaria');
select is((select coalesce(sum(entrada), 0) - coalesce(sum(salida), 0) from public.movimientos_caja(pg_temp.caja('ING')) where es_anulacion), -25.00,
  'las anulaciones del detalle suman anulaciones_previas');
select is((select entrada from public.movimientos_caja(pg_temp.caja('ING')) where es_anulacion and entrada is not null), -30.00, 'la anulación de una entrada de ayer sale con signo opuesto');
select is((select anula from public.movimientos_caja(pg_temp.caja('ING')) where es_anulacion and entrada is not null), (select app.recibo_ref(o.serie, o.numero, o.fecha, a.fecha) from app.operacion o join app.operacion a on a.revierte_a = o.id where o.id = (select id from op where k = 'd')),
  'y apunta al recibo original');
select is((select contraparte from public.movimientos_caja(pg_temp.caja('ING')) where salida = 15), 'AHO', 'el traspaso muestra la otra caja');
select is((select entrada from public.movimientos_caja(pg_temp.caja('ING')) where contraparte = 'IUS'), 69.60, 'el traspaso USD a Bs entra con el importe destino');
select is((select titular from public.movimientos_caja(pg_temp.caja('AHO')) where concepto = 'Ahorro del afiliado'), 'Persona 1', 'titular de la operación');
select is((select concepto from public.movimientos_caja(pg_temp.caja('ING'), pg_temp.hoy() - 2) where entrada = 12), 'Hoja de ruta (+1)', 'varias líneas: primera y cuántas más');
select is((select string_agg(distinct usuario, ',') from public.movimientos_caja(pg_temp.caja('AHO'))), 'con-a@test.local',
  'usuario: el correo, no el nombre de los metadatos que el usuario edita');
select is((select count(*)::int from public.movimientos_caja(pg_temp.caja('AHO')) where hora !~ '^\d\d:\d\d$'), 0, 'hora HH:MM');
select is((select count(*)::int from public.movimientos_caja(pg_temp.caja('ING'), pg_temp.hoy() - 1)), 3, 'ING ayer: d, e y el traspaso tp');
-- anulación de una salida y de un traspaso, en las dos cajas
select is((select salida from public.movimientos_caja(pg_temp.caja('AHO')) where es_anulacion and salida is not null), -8.00, 'anular una salida de ayer: sale con signo opuesto');
select is((select anula from public.movimientos_caja(pg_temp.caja('AHO')) where es_anulacion and salida is not null), (select app.recibo_ref(o.serie, o.numero, o.fecha, a.fecha) from app.operacion o join app.operacion a on a.revierte_a = o.id where o.id = (select id from op where k = 'k')),
  'y apunta a la salida original');
select is((select salida || '|' || contraparte from public.movimientos_caja(pg_temp.caja('ING')) where es_anulacion and contraparte = 'AHO'), '-5.00|AHO',
  'traspaso de ayer anulado hoy, visto en la caja de origen');
select is((select entrada || '|' || contraparte from public.movimientos_caja(pg_temp.caja('AHO')) where es_anulacion and contraparte = 'ING'), '-5.00|ING',
  'y en la caja de destino');
select is((select count(*)::int from public.movimientos_caja(pg_temp.caja('ING')) where anulada and contraparte = 'AHO')
  + (select count(*)::int from public.movimientos_caja(pg_temp.caja('AHO')) where anulada and contraparte = 'ING'), 2, 'traspaso anulado el mismo día: marcado en las dos cajas');
select is((select count(*)::int from public.movimientos_caja(pg_temp.caja('AHO'))), 5, 'AHO hoy: g, t1, tp2 y las anulaciones de k y tp');
select is((select placa from public.movimientos_caja(pg_temp.caja('AUS'), pg_temp.hoy() - 2)), '1000ABC', 'placa vigente del vehículo');
-- las HR de un mismo cobro comparten created_at (aquí, toda la transacción): desempata la serie y el número
select is((with m as (select row_number() over () rn, recibo from public.movimientos_caja(pg_temp.caja('ING')))
  select (select rn from m where recibo = (select app.recibo_texto(serie, numero) from app.operacion where id = (select id from op where k = 'f')))
       < (select rn from m where recibo = (select app.recibo_texto(serie, numero) from app.operacion where id = (select id from op where k = 'h')))), true,
  'dos HR con el mismo created_at salen por número');

-- ============================================================ camino invoker (rol authenticated, RLS de operacion)
create temp table cj as select codigo k, id from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
grant select on cj to authenticated;
select pg_temp.con();
set local role authenticated;
select is(app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', (select id from cj where k = 'ING')), 236.60, 'caja_saldo como CON: ING');
select is(app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', (select id from cj where k = 'AHO')), 65.00, 'caja_saldo como CON: AHO');
select is((select string_agg(saldo_final::text, ',' order by codigo) from public.caja_diaria()), '65.00,8.00,236.60,140.00', 'caja_diaria como CON authenticated (por código: AHO, AUS, ING, IUS)');
reset role;
-- AUX con una salida propia de 5 en ING: ve solo lo suyo (-5), mientras que el camino definer ve la caja entera (236,60 - 5) y no la da por negativa.
select pg_temp.aux();
select pg_temp.ins('x', 0, 'salida', 'ING', 5, 'EGRESO', 'EG');
grant execute on function app.caja_dia_negativo(uuid, uuid, date) to authenticated; -- solo en esta prueba: el rollback lo deshace
set local role authenticated;
select is(app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', (select id from cj where k = 'ING')), -5.00, 'caja_saldo como AUX: la RLS de operacion deja solo su salida propia');
select is(app.caja_dia_negativo('aaaaaaaa-0000-0000-0000-000000000001', (select id from cj where k = 'ING'), pg_temp.hoy() - 10), null,
  'caja_dia_negativo como AUX: el definer ve todas las filas, la caja no es negativa aunque lo propio sí');
reset role;

-- ============================================================ roles, fechas y otra org
select pg_temp.adm();
select is((select count(*)::int from public.caja_diaria()), 4, 'ADM puede');
select pg_temp.aux();
select is((select count(*) from public.caja_diaria()), 0::bigint, 'AUX sin caja asignada no ve ninguna en la caja diaria');
select is(pg_temp.err(format('select * from public.movimientos_caja(%L)', pg_temp.caja('ING'))), '42501', 'AUX no ve movimientos de una caja que no es suya');
select pg_temp.con();
select is(pg_temp.err('select * from public.caja_diaria(pg_temp.hoy() + 400)'), 'P0001', 'fecha futura rechazada');
select is(pg_temp.err(format('select * from public.movimientos_caja(%L, pg_temp.hoy() + 400)', pg_temp.caja('ING'))), 'P0001', 'fecha futura rechazada en movimientos');
select pg_temp.admb();
select is_empty($$select * from public.caja_diaria()$$, 'otra org: sin cajas, ve nada de A');
select is(pg_temp.err(format('select * from public.movimientos_caja(%L)', pg_temp.caja('ING'))), 'P0002', 'caja de otra org: no encontrada');
select ok(has_function_privilege('authenticated', 'public.caja_diaria(date, date)', 'execute') and not has_function_privilege('anon', 'public.caja_diaria(date, date)', 'execute')
  and has_function_privilege('authenticated', 'public.movimientos_caja(uuid, date, date)', 'execute') and not has_function_privilege('anon', 'public.movimientos_caja(uuid, date, date)', 'execute')
  and has_table_privilege('authenticated', 'app.caja_movimiento', 'select') and not has_table_privilege('anon', 'app.caja_movimiento', 'select')
  and not has_table_privilege('authenticated', 'app.caja_movimiento', 'insert'), 'permisos: solo authenticated, la vista solo lee');

select * from finish();
rollback;
