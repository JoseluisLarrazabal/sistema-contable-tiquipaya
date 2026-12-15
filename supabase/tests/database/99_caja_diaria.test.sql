begin;
select plan(32);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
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
  p_dest text default null, p_imp numeric default null, p_tc numeric default null, p_persona text default null) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, persona_id, serie, numero)
  select k.org_id, pg_temp.hoy() - p_dias, p_sentido, k.id, d.id, k.moneda, p_total, p_imp, p_tc, pe.id, p_serie, nextval('sq')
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
-- Una fila de caja_diaria como texto: inicial|entradas|salidas|final|n
create function pg_temp.dia(p_caja text, p_dias int default 0) returns text language sql as $$
  select concat_ws('|', saldo_inicial, entradas, salidas, saldo_final, n_operaciones) from public.caja_diaria(pg_temp.hoy() - p_dias) where codigo = p_caja $$;
create function pg_temp.caja(p text) returns uuid language sql as $$
  select id from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;

select pg_temp.con();
-- Día -2
select pg_temp.ins('a', 2, 'entrada', 'ING', 100, 'HOJA', 'HR');
select pg_temp.ins('b', 2, 'entrada', 'IUS', 50, 'HOJA', 'HR', p_tc => 6.96);
select pg_temp.ins('c', 2, 'entrada', 'AHO', 40, 'AHORRO', 'AH', p_persona => 'P1');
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
-- Hoy
select pg_temp.ins('f', 0, 'entrada', 'ING', 90, 'HOJA', 'HR');
select pg_temp.ins('g', 0, 'entrada', 'AHO', 10, 'AHORRO', 'AH', p_persona => 'P1');
select pg_temp.ins('h', 0, 'entrada', 'ING', 25, 'HOJA', 'HR');
select pg_temp.an('h', 0);
select pg_temp.ins('t1', 0, 'salida', 'ING', 15, 'CAMBIO', 'CB', 'AHO', 15);
select pg_temp.ins('t2', 0, 'salida', 'IUS', 10, 'CAMBIO', 'CB', 'ING', 69.60, 6.96);
select pg_temp.an('d', 0);

-- ============================================================ cuatro cajas separadas
select is((select count(*)::int from public.caja_diaria()), 4, 'cuatro cajas');
select is((select string_agg(codigo, ',' order by ord) from (select codigo, row_number() over () ord from public.caja_diaria()) x), 'ING,IUS,AHO,AUS',
  'orden: ingresos Bs, ingresos USD, ahorro Bs, ahorro USD');
select is(pg_temp.dia('ING'), '122.00|129.60|15.00|236.60|6', 'ING: inicial 122, entradas (90 + 69,60 recibido - 30 anulado + 25 - 25), salida 15 (traspaso)');
select is(pg_temp.dia('AHO'), '40.00|25.00|0.00|65.00|2', 'AHO: el ahorro y el traspaso recibido caen en su caja, no en ING');
select is(pg_temp.dia('IUS'), '50.00|0.00|10.00|40.00|1', 'IUS: en USD, el traspaso a Bs resta el total en USD');
select is(pg_temp.dia('AUS'), '0.00|0.00|0.00|0.00|0', 'AUS: caja sin movimientos');
select is((select string_agg(moneda, ',' order by codigo) from public.caja_diaria()), 'BOB,USD,BOB,USD', 'cada caja en su moneda');
select is((select count(*)::int from public.caja_diaria() where saldo_final <> saldo_inicial + entradas - salidas), 0, 'final = inicial + entradas - salidas');
select is(pg_temp.dia('ING', 1), '112.00|30.00|20.00|122.00|2', 'día anterior: ING con entrada 30 y salida 20 (la anulación es de hoy)');
select is(pg_temp.dia('ING', 2), '0.00|112.00|0.00|112.00|2', 'hace dos días: ING parte de cero');
select is(pg_temp.dia('ING', 3), '0.00|0.00|0.00|0.00|0', 'antes de todo: saldo cero');
select is((select count(*)::int from public.caja_diaria() c where c.saldo_final <> app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', c.caja_id)), 0,
  'invariante: el saldo final de hoy es app.caja_saldo');
select is((select count(*)::int from public.caja_diaria(pg_temp.hoy()) c where c.saldo_final <> app.caja_saldo('aaaaaaaa-0000-0000-0000-000000000001', c.caja_id)), 0,
  'invariante con la fecha explícita');

-- ============================================================ detalle
select is((select count(*)::int from public.movimientos_caja(pg_temp.caja('ING'))), 5, 'ING hoy: 5 filas (la anulación del mismo día no se lista aparte)');
select is((select anulada from public.movimientos_caja(pg_temp.caja('ING')) where recibo = (select app.recibo_texto(serie, numero) from app.operacion where id = (select id from op where k = 'h'))),
  true, 'la venta anulada el mismo día sale marcada');
select is((select coalesce(sum(entrada), 0) || '|' || coalesce(sum(salida), 0) from public.movimientos_caja(pg_temp.caja('ING')) where not anulada), '129.60|15.00',
  'sin las anuladas, el detalle suma lo mismo que la caja diaria');
select is((select entrada from public.movimientos_caja(pg_temp.caja('ING')) where es_anulacion), -30.00, 'la anulación de un día anterior sale con signo opuesto');
select is((select anula from public.movimientos_caja(pg_temp.caja('ING')) where es_anulacion), (select app.recibo_texto(serie, numero) from app.operacion where id = (select id from op where k = 'd')),
  'y apunta al recibo original');
select is((select contraparte from public.movimientos_caja(pg_temp.caja('ING')) where salida = 15), 'AHO', 'el traspaso muestra la otra caja');
select is((select entrada from public.movimientos_caja(pg_temp.caja('ING')) where contraparte = 'IUS'), 69.60, 'el traspaso USD a Bs entra con el importe destino');
select is((select titular from public.movimientos_caja(pg_temp.caja('AHO')) where contraparte is null limit 1), 'Persona 1', 'titular de la operación');
select is((select concepto from public.movimientos_caja(pg_temp.caja('ING'), pg_temp.hoy() - 2) where entrada = 12), 'Hoja de ruta (+1)', 'varias líneas: primera y cuántas más');
select is((select usuario from public.movimientos_caja(pg_temp.caja('AHO')) limit 1), 'con-a@test.local', 'usuario que registró');
select matches((select hora from public.movimientos_caja(pg_temp.caja('AHO')) limit 1), '^\d\d:\d\d$', 'hora HH:MM');
select is((select count(*)::int from public.movimientos_caja(pg_temp.caja('ING'), pg_temp.hoy() - 1)), 2, 'ING ayer: 2 filas');

-- ============================================================ roles, fechas y otra org
select pg_temp.adm();
select is((select count(*)::int from public.caja_diaria()), 4, 'ADM puede');
select pg_temp.aux();
select is(pg_temp.err('select * from public.caja_diaria()'), '42501', 'AUX no ve la caja diaria');
select is(pg_temp.err(format('select * from public.movimientos_caja(%L)', pg_temp.caja('ING'))), '42501', 'AUX no ve movimientos');
select pg_temp.con();
select is(pg_temp.err('select * from public.caja_diaria(current_date + 400)'), 'P0001', 'fecha futura rechazada');
select pg_temp.admb();
select is_empty($$select * from public.caja_diaria()$$, 'otra org: sin cajas, ve nada de A');
select is(pg_temp.err(format('select * from public.movimientos_caja(%L)', pg_temp.caja('ING'))), 'P0002', 'caja de otra org: no encontrada');
select ok(has_function_privilege('authenticated', 'public.caja_diaria(date)', 'execute') and not has_function_privilege('anon', 'public.caja_diaria(date)', 'execute')
  and has_function_privilege('authenticated', 'public.movimientos_caja(uuid, date)', 'execute') and not has_function_privilege('anon', 'public.movimientos_caja(uuid, date)', 'execute')
  and not has_function_privilege('anon', 'app.caja_delta(app.operacion, uuid)', 'execute'), 'permisos: solo authenticated');

select * from finish();
rollback;
