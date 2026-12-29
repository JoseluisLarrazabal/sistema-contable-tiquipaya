begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(44);

-- Asientos extraordinarios (docs/plan-asiento-manual.md): (A) con uno dentro, la cuenta no sale del control de saldos; (B) después de un
-- traspaso de plan, la devolución de ahorro y los materiales siguen contando solo lo que no se escribió a mano. Todo ficticio.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-06-01')::date $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.plan_cuentas (org_id, codigo, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja Bs', 'deudora', 'activo', false), ('12', 'Caja de ahorro', 'deudora', 'activo', false),
  ('14', 'Banco Uno', 'deudora', 'activo', false), ('17', 'Inventario panters', 'deudora', 'activo', false),
  ('18', 'Caja sin dar de alta', 'deudora', 'activo', false), ('19', 'Banco sin dar de alta', 'deudora', 'activo', false),
  ('16', 'Cuenta libre', 'deudora', 'activo', false), ('13', 'Por cobrar Bs', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false), ('22', 'Ahorro de socios', 'acreedora', 'pasivo', true), ('23', 'Ahorro dos', 'acreedora', 'pasivo', true),
  ('24', 'Ahorro nuevo', 'acreedora', 'pasivo', true), ('25', 'Ahorro tres', 'acreedora', 'pasivo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false), ('31', 'Saldos de apertura', 'acreedora', 'patrimonio', false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', false),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('52', 'Costo de materiales', 'deudora', 'gasto', false))
  m (codigo, nombre, nat, clase, aux)
order by length(m.codigo), m.codigo;
update app.cuenta set rubro_eeff = 'Disponibilidades' where codigo in ('18', '19');

select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'RC', 'TR', 'HR']) s;
select public.guardar_centro_costo('F1', 'Fondo uno', '2027-01-01');
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '12');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.marcar_cuenta_deuda('13', 'cobrar');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select public.guardar_regla('AHORRO', 'salida', null, '2027-01-01',
  '[{"lado":"debe","cuenta":"22","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('AH2', 'Ahorro dos', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.guardar_regla('AH2', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"23","importe":"total","persona":true}]');
select public.guardar_concepto('AH3', 'Ahorro tres', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.guardar_regla('AH3', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"25","importe":"total","persona":true}]');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');

create temp table ids (k text primary key, v uuid);
create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;
insert into ids select k, public.guardar_persona(null, 'S-' || k, 'Socio ' || k, '100' || n, 'natural')
from unnest(array['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) with ordinality u (k, n);
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(v, pg_temp.id('lin'), date '2027-01-01') from ids where k <> 'lin';
select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":35,"cuenta_inventario":"17","cuenta_venta":"41","cuenta_costo":"52"}');
select public.registrar_ingreso('ing1', '{"concepto":"LIBRE","importe":500,"pagador":"X","glosa":"venta","fondo":null}');
select public.comprar_articulos('co1', '{"forma":"contado","respaldo":"F-1","lineas":[{"articulo":"PANTER","cantidad":10,"importe":200}]}');
create temp table am (k text primary key, id uuid);
create function pg_temp.manual(p_k text, p_cuenta text, p_debe numeric, p_persona text default null) returns text language plpgsql as $$
declare v jsonb; v_l jsonb;
begin
  -- p_debe positivo: la cuenta al Debe; negativo: al Haber. Contra la 31.
  v_l := jsonb_strip_nulls(jsonb_build_object('cuenta', p_cuenta, 'persona_id', pg_temp.id(p_persona),
    'debe', case when p_debe > 0 then p_debe end, 'haber', case when p_debe < 0 then -p_debe end));
  v := public.registrar_asiento_manual(p_k, jsonb_build_object('fecha', app.hoy('aaaaaaaa-0000-0000-0000-000000000001'), 'glosa', 'Extraordinario ' || p_k,
    'respaldo', 'Acta 7', 'lineas', jsonb_build_array(v_l,
      jsonb_strip_nulls(jsonb_build_object('cuenta', '31', 'debe', case when p_debe < 0 then -p_debe end, 'haber', case when p_debe > 0 then p_debe end)))));
  set constraints all immediate; set constraints all deferred;
  insert into am values (p_k, (v ->> 'asiento_id')::uuid);
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.anular(p_k text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_asiento_manual(%L, %L)', (select id from am where k = p_k), 'cargado por error')) $$;
create temp table r (j jsonb);
create function pg_temp.concilia() returns void language sql as $$ delete from r; insert into r select public.conciliacion() $$;
create function pg_temp.estado(p text) returns text language sql as $$
  select c ->> 'estado' from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'cuentas') c where c ->> 'codigo' = p $$;
create function pg_temp.regla(p_concepto text, p_sentido text, p_cuenta text) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_regla(%L, %L, null, %L, %L::jsonb)', p_concepto, p_sentido, '2027-01-01',
    case p_sentido when 'entrada' then format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total","persona":true}]', p_cuenta)
                   else format('[{"lado":"debe","cuenta":"%s","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]', p_cuenta) end)) $$;
create function pg_temp.versiones(p_concepto text) returns text language sql security definer as $$
  select string_agg(q.sentido || ':' || l.cuenta_codigo || case when q.reemplazada_en is null then '' else ' (reemplazada)' end, ', ' order by q.sentido, l.cuenta_codigo, q.reemplazada_en is not null)
  from app.regla_contable q join app.concepto k on k.id = q.concepto_id join app.regla_linea l on l.regla_id = q.id and l.cuenta_codigo is not null
  where k.codigo = p_concepto $$;

select is(pg_temp.manual('b22', '22', -9, 'a'), 'ok', 'caso B: a mano en la cuenta del ahorro, sin depósitos');
select is(array[pg_temp.regla('AHORRO', 'entrada', '24'), pg_temp.regla('AHORRO', 'salida', '24')], array['ok', 'ok'], 'se cambia la cuenta, entrada y salida, con la misma fecha');
select is(pg_temp.versiones('AHORRO'), 'entrada:22 (reemplazada), entrada:24, salida:22 (reemplazada), salida:24', 'las versiones quedan reemplazadas, no borradas');
select pg_temp.concilia();
select is(pg_temp.estado('22'), 'extraordinario', 'la 22 sigue en el control de saldos');
select is(array[pg_temp.regla('AHORRO', 'entrada', '22'), pg_temp.regla('AHORRO', 'salida', '22')], array['ok', 'ok'], 'se vuelve a la 22');
select is(pg_temp.versiones('AHORRO'), 'entrada:22, entrada:22 (reemplazada), salida:22, salida:22 (reemplazada)', 'una viva por sentido; la 24, sin nada a mano, se borró');
select is(pg_temp.anular('b22'), 'ok', 'anulado');
delete from am;

select public.registrar_ahorro('dep-' || k, jsonb_build_object('persona_id', v, 'importe', 100, 'moneda', 'BOB')) from ids where k <> 'lin' order by k;
select pg_temp.flush();

-- ============================================================ (A) la cuenta no sale del control de saldos
select is(array[pg_temp.manual('caja', '11', 10), pg_temp.manual('banco', '14', 20), pg_temp.manual('alta', '18', 5), pg_temp.manual('bnalta', '19', 6),
                pg_temp.manual('deuda', '13', 7, 'a'), pg_temp.manual('ah2', '23', -8, 'a')],
  array['ok', 'ok', 'ok', 'ok', 'ok', 'ok'], 'seis asientos extraordinarios');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '16')$$),
  'de este banco ya tiene líneas', 'el banco no cambia de cuenta con un extraordinario dentro');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '999', 'BOB', '14')$$),
  'el banco y el número de cuenta no se cambian', 'ni de número: como antes');
select is(pg_temp.err($$select public.guardar_cuenta_bancaria('BN1', 'Otro nombre', 'Banco Uno', '100-200', 'BOB', '14')$$), 'ok', 'el nombre sí');
select matches(pg_temp.err($$select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '16')$$), 'la cuenta 11 de la caja ya tiene líneas', 'la caja tampoco');
select is(pg_temp.err($$select public.guardar_caja('NUE', 'Caja nueva', 'ingresos', 'BOB', '18')$$), 'ok', 'la cuenta sin alta sí se asigna a una caja');
select is(pg_temp.err($$select public.guardar_cuenta_bancaria('BN2', 'Banco Dos', 'Banco Dos', '1', 'BOB', '19')$$), 'ok', 'o a un banco');
select matches(pg_temp.err($$select public.guardar_caja('NUE', 'Caja nueva', 'ingresos', 'BOB', '16')$$), 'la cuenta 18 de la caja ya tiene líneas', 'y desde ahí ya no se mueve');
select matches(pg_temp.err($$select public.desmarcar_cuenta_deuda('13')$$), 'no se desmarca', 'la cuenta de deudas no se desmarca');
select matches(pg_temp.err($$select public.guardar_concepto('AH2', 'Ahorro dos', 'pasivo_tercero', 'RC', null, true, true, true, '{ADM,CON}')$$),
  'su naturaleza no cambia', 'ni el concepto deja de ser de ahorro');
select is(pg_temp.regla('AH2', 'entrada', '24'), 'ok', 'caso A: otra cuenta con la misma fecha');
select is(pg_temp.versiones('AH2'), 'entrada:23 (reemplazada), entrada:24', 'la versión con lo escrito a mano queda');
select matches(pg_temp.err($$select public.guardar_concepto('AH2', 'Ahorro dos', 'pasivo_tercero', 'RC', null, true, true, true, '{ADM,CON}')$$),
  'aunque esté anulado', 'tampoco por ese rodeo cambia de naturaleza');
select is(pg_temp.manual('ah3', '25', -4, 'a'), 'ok', 'a mano en el tercer ahorro');
select is(pg_temp.err($$select public.guardar_regla_simple('AH3', '24', true, false, null, '2027-01-01')$$), 'ok', 'con guardar_regla_simple');
select is(pg_temp.versiones('AH3'), 'entrada:24, entrada:25 (reemplazada), salida:24', 'la de la 25 queda reemplazada');
select pg_temp.concilia();
select is(array[pg_temp.estado('11'), pg_temp.estado('14'), pg_temp.estado('18'), pg_temp.estado('19'), pg_temp.estado('13'), pg_temp.estado('23'), pg_temp.estado('25')],
  array['extraordinario', 'extraordinario', 'extraordinario', 'extraordinario', 'extraordinario', 'extraordinario', 'extraordinario'], 'las siete siguen en el control de saldos');
select public.guardar_concepto('AH4', 'Ahorro cuatro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select is(pg_temp.regla('AH4', 'entrada', '23'), 'ok', 'otro concepto de ahorro con la 23');
select is(pg_temp.err($$select public.guardar_concepto('AH2', 'Ahorro dos', 'pasivo_tercero', 'RC', null, true, true, true, '{ADM,CON}')$$), 'ok',
  'con otro concepto de ahorro en la 23, AH2 sí cambia');
select matches(pg_temp.err($$select public.guardar_concepto('AH4', 'Ahorro cuatro', 'pasivo_tercero', 'RC', null, true, true, true, '{ADM,CON}')$$),
  'aunque esté anulado', 'y el último que la tiene, no');
select is((select string_agg(pg_temp.anular(k), ' ' order by k) from am), 'ok ok ok ok ok ok ok', 'anulados');
select matches(pg_temp.err($$select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '16')$$), 'la cuenta 11 de la caja ya tiene líneas', 'anulado también cuenta: es historia del libro');
delete from am;

-- ============================================================ (B) lo escrito a mano y el traspaso de plan
-- a: 60 al Debe. b: faltan 60 de verdad y 60 a mano lo tapan. c, d: como a, anulados antes y después del traspaso. e: como b, anulado después.
-- f: 150 al Debe. g: deja su saldo en cero (no sale en el traspaso). h: sin nada a mano.
reset role;
select app.crear_asiento('2027-06-01', 'ajuste', 'sin detalle ' || k, format('[{"cuenta":"22","debe":60,"persona_id":"%s"},{"cuenta":"31","haber":60}]', v)::jsonb)
from ids where k in ('b', 'e');
select pg_temp.flush();
select pg_temp.como('CON');
select is(array[pg_temp.manual('a', '22', 60, 'a'), pg_temp.manual('b', '22', -60, 'b'), pg_temp.manual('c', '22', 60, 'c'), pg_temp.manual('d', '22', 60, 'd'),
                pg_temp.manual('e', '22', -60, 'e'), pg_temp.manual('f', '22', 150, 'f'), pg_temp.manual('g', '22', 100, 'g'), pg_temp.manual('inv', '17', 50)],
  array['ok', 'ok', 'ok', 'ok', 'ok', 'ok', 'ok', 'ok'], 'los asientos a mano');
select is(pg_temp.anular('c'), 'ok', 'c se anula antes del traspaso');
create function pg_temp.devolver(p text) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_devolucion_ahorro(%L, %L::jsonb)', 'dev-' || p || '-' || app.hoy('aaaaaaaa-0000-0000-0000-000000000001'),
    jsonb_build_object('persona_id', pg_temp.id(p), 'importe', 100, 'moneda', 'BOB', 'tipo', 'anticipada', 'motivo', 'venta_linea', 'carta', 'Carta 1'))) $$;

select pg_temp.como('ADM');
select public.otorgar_permiso_plan(id) from quien where rol = 'ADM';
select public.activar_plan((select id from app.plan_cuentas where codigo = 'v1'), '2027-07-01');
select pg_temp.dia('2027-07-02');
select pg_temp.como('CON');
select matches(pg_temp.devolver('f'), 'no está completo', 'sin pasar los saldos, la cuenta nueva no tiene el ahorro');
select matches(pg_temp.devolver('h'), 'no está completo', 'tampoco sin nada a mano');
select pg_temp.como('ADM');
select is(pg_temp.err($$select public.traspasar_saldos_plan((select id from app.plan_cuentas where codigo = 'v1'))$$), 'ok', 'los saldos pasan al plan nuevo');
select pg_temp.como('CON');
select is(array[pg_temp.anular('d'), pg_temp.anular('e')], array['ok', 'ok'], 'd y e se anulan después');

select is(pg_temp.devolver('a'), 'ok', 'a: tiene sus 100, lo escrito a mano no se los quita');
select matches(pg_temp.devolver('b'), 'no está completo', 'b: faltan 60, lo escrito a mano no los repone');
select is(pg_temp.devolver('c'), 'ok', 'c: anulado antes');
select is(pg_temp.devolver('d'), 'ok', 'd: anulado después');
select matches(pg_temp.devolver('e'), 'no está completo', 'e: anulado después, siguen faltando 60');
select is(array[pg_temp.devolver('f'), pg_temp.devolver('g'), pg_temp.devolver('h')], array['ok', 'ok', 'ok'], 'f, g y h');

-- Materiales con el extraordinario vivo, ya en el plan nuevo.
select pg_temp.como('ADM');
select public.asignar_caja((select id from quien where rol = 'CON'), 'ingresos', 'BOB', 'ING');
select pg_temp.como('CON');
select is(pg_temp.err($$select public.vender('v1', '{"caja":"ING","lineas":[{"articulo":"PANTER","cantidad":2}],"total":70}')$$), 'ok', 'se vende material');
select is(pg_temp.err($$select public.comprar_articulos('co2', '{"caja":"ING","forma":"contado","respaldo":"F-2","lineas":[{"articulo":"PANTER","cantidad":1,"importe":25}]}')$$), 'ok', 'y se compra');
select pg_temp.concilia();
select is(pg_temp.estado('17'), 'extraordinario', 'el inventario solo difiere por lo escrito a mano');

select * from finish();
rollback;
