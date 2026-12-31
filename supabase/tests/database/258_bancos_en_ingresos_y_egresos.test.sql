-- CEO, 31-dic: los bancos generales entran en «Ingresos y egresos».
begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(8);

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
create temp table h as select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') as d;
grant select on h to authenticated;
create function pg_temp.hoy() returns date language sql as $$ select d from h $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.hint(p text) returns text language plpgsql as $$
declare h text;
begin execute p; return 'ok'; exception when others then get stacked diagnostics h = pg_exception_hint; return h; end $$;
grant execute on function pg_temp.err(text), pg_temp.hint(text), pg_temp.hoy(), pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.admb() to authenticated;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Bancos', 'deudora', 'activo', false, false, 'BOB'),
  ('131', 'Banco Uno Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('132', 'Banco Dos Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('133', 'Banco Uno USD', 'deudora', 'activo', true, false, 'USD'),
  ('14', 'Caja USD', 'deudora', 'activo', true, false, 'USD'),
  ('16', 'Caja libre', 'deudora', 'activo', true, false, 'BOB'),
  ('17', 'Activo con auxiliar', 'deudora', 'activo', true, true, 'BOB'),
  ('15', 'Caja ahorro USD', 'deudora', 'activo', true, false, 'USD'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados Bs', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('22', 'Ahorro de afiliados USD', 'acreedora', 'pasivo', true, true, 'USD'),
  ('23', 'Pasivo con socios sin uso', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('42', 'Ingreso sin uso', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('52', 'Diferencia de cambio', 'deudora', 'gasto', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'TR', 'EG']) s;
select public.guardar_caja('CAJ', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');

select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'TR', null, false, true);
select public.guardar_regla('TRASP', 'salida', null, '2025-01-01',
  '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"52","importe":"diferencia_cambio"}]');
select public.guardar_concepto('EGRESO', 'Egreso', 'egreso', 'EG', null, false, true);
select public.configurar_serie('IN', 'IN', 0);
select public.guardar_concepto('VARIOS', 'Ingreso vario', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_regla('VARIOS', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('EGRESO', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"52","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select app.registrar_operacion('{"idempotency_key":"fondeo","sentido":"entrada","caja":"CAJ","lineas":[{"concepto":"LIBRE","importe":1000}]}');
select pg_temp.con();
select public.guardar_cuenta_bancaria('BN1', 'Banco general', 'Banco Uno', '100', 'BOB', '131');
select public.guardar_cuenta_bancaria('BNA', 'Banco de ahorro', 'Banco Dos', '200', 'BOB', '132', 'ahorro');
set local role authenticated;
select pg_temp.con();
select public.registrar_traspaso('t1', '{"origen":"CAJ","destino":"BN1","importe":500,"referencia":"Boleta 1","glosa":"Depósito"}');
select public.registrar_ingreso('i1', '{"concepto":"VARIOS","importe":30,"pagador":"Persona Ficticia","caja":"BN1","respaldo":"Boleta 2"}');
select public.registrar_egreso('e1', '{"caja":"BN1","concepto":"EGRESO","importe":20,"beneficiario":"Persona Ficticia","glosa":"Comisión","respaldo":"Cheque 3"}');

create temp table r as select public.reporte_caja('ingresos_bancos') as con, public.reporte_caja('ingresos') as sin;
create temp view cj as select c ->> 'codigo' as codigo, c from r, jsonb_array_elements(con -> 'cajas') c;
select results_eq($$select codigo, (c ->> 'banco')::boolean from cj$$, $$values ('CAJ', false), ('BN1', true)$$,
  'con bancos: la caja y el banco general, al final; ni las cajas de ahorro ni el banco de ahorro');
select is((select con ->> 'tipo' from r), 'ingresos', 'la pantalla lo lee como el de ingresos');
select results_eq($$select codigo, (c ->> 'saldo_inicial')::numeric, (c ->> 'ingresos')::numeric, (c ->> 'egresos')::numeric,
    (c ->> 'entregas_recibidas')::numeric, (c ->> 'entregas_hechas')::numeric, (c ->> 'saldo_final')::numeric from cj$$,
  $$values ('CAJ', 0::numeric, 1000::numeric, 500::numeric, 0::numeric, 500::numeric, 500::numeric), ('BN1', 0, 530, 20, 500, 0, 510)$$,
  'lo depositado queda marcado como entregado y recibido: no es ingreso del banco');
select is((select count(*)::int from r, jsonb_array_elements(con -> 'movimientos') m where m ->> 'caja' = 'BN1'), 3, 'los movimientos del banco vienen');
select is((select concat_ws('|', jsonb_array_length(sin -> 'cajas')::text, sin -> 'cajas' -> 0 ->> 'codigo', sin -> 'cajas' -> 0 ->> 'entregas_hechas') from r),
  '1|CAJ|0', 'el de «ingresos» no cambia: sin bancos, y lo depositado es un egreso de la caja');
select is((public.resumen_ingresos(pg_temp.hoy(), pg_temp.hoy()) -> 'total' ->> 'bs')::numeric, 1030::numeric, 'el ingreso del sindicato no cuenta el depósito');
-- cambiar de moneda: dólares de la caja al banco en bolivianos
reset role;
select pg_temp.adm();
select public.guardar_caja('CJU', 'Caja USD', 'ingresos', 'USD', '14');
select pg_temp.con();
select public.guardar_tipo_cambio(pg_temp.hoy(), 6.96, 'BCB', 'ficticia');
select app.registrar_operacion('{"idempotency_key":"fondeo-usd","sentido":"entrada","caja":"CJU","tc":6.96,"lineas":[{"concepto":"LIBRE","importe":10}]}');
set local role authenticated;
select public.registrar_traspaso('t2', '{"origen":"CJU","destino":"BN1","importe":5,"recibido":34.8,"referencia":"Boleta 4","glosa":"Venta de dólares"}');
select is((select string_agg(concat_ws(':', c ->> 'codigo', c ->> 'entregas_recibidas', c ->> 'entregas_hechas'), ' ' order by c ->> 'codigo')
    from jsonb_array_elements(public.reporte_caja('ingresos_bancos') -> 'cajas') c),
  'BN1:534.80:0 CAJ:0:500.00 CJU:0:5.00', 'cada lado queda como traspaso en su moneda');

select pg_temp.aux();
select matches(pg_temp.err($$select public.reporte_caja('ingresos_bancos')$$), '^42501', 'la auxiliar no lo ve');

select * from finish();
rollback;
