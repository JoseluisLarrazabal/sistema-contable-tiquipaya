begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select plan(24);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- SIS-67: consulta de saldo de ahorro, movimientos y cobertura.
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'sec-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e2', 'ven-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e3', 'fis-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000a', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'SEC'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e2', 'VEN'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e3', 'FIS'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000a', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.sec() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.ven() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000e2') $$;
create function pg_temp.fis() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000e3') $$;
grant execute on function pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.sec(), pg_temp.ven(), pg_temp.fis() to authenticated;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Banco general', 'deudora', 'activo', true, false, 'BOB'),
  ('14', 'Banco de ahorros', 'deudora', 'activo', true, false, 'BOB'),
  ('15', 'Cajas USD', 'deudora', 'activo', false, false, 'BOB'),
  ('151', 'Caja ahorro USD', 'deudora', 'activo', true, false, 'USD'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('43', 'Grupo 43', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('431', 'Grupo 431', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('43101', 'Grupo 43101', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('4310103', 'Sobrantes de arqueo', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('6', 'Otros gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('64', 'Grupo 64', 'deudora', 'gasto', false, false, 'BOB'),
  ('641', 'Grupo 641', 'deudora', 'gasto', false, false, 'BOB'),
  ('64101', 'Grupo 64101', 'deudora', 'gasto', false, false, 'BOB'),
  ('6410101', 'Faltantes de caja', 'deudora', 'gasto', true, false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados Bs', 'acreedora', 'pasivo', true, true, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'CB']) s;
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('AHO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.fijar_uso_concepto('ahorro', 'AHO');
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar((select v from ids where k = 'juan'), (select v from ids where k = 'lin'), date '2025-01-01');

-- registrar un ahorro de 100 Bs
select pg_temp.con();
select public.registrar_ahorro('clave-1', jsonb_build_object('persona_id', (select v from ids where k='juan'), 'importe', 100, 'moneda', 'BOB'));

-- un segundo ahorro, que no se anula
select public.registrar_ahorro('clave-2', jsonb_build_object('persona_id', (select v from ids where k='juan'), 'importe', 50, 'moneda', 'BOB'));

reset role;

-- 1. CON puede abrir el reporte general
set local role authenticated;
select pg_temp.con();
select ok((select count(*) from public.ahorro_general()) >= 1, 'CON ve el reporte general');

-- 2. El total del reporte es la suma de los saldos
select is((select coalesce(sum(saldo),0) from public.ahorro_general()), 150::numeric, 'total del reporte = 150');

-- 3. Anulado no suma: anular el primer ahorro y verificar total 50
set local role authenticated;
select pg_temp.con();
select public.anular_recibos(array[(public.ahorro_por_clave('clave-1') ->> 'operacion_id')::uuid], 'anulación de prueba');
select is((select coalesce(sum(saldo),0) from public.ahorro_general()), 50::numeric, 'un ahorro anulado no suma');

-- roles: AUX, SEC, VEN, FIS no pueden abrir
select pg_temp.aux();
select throws_ok($$select * from public.ahorro_general()$$, '42501', null, 'AUX no abre el reporte general');
select pg_temp.sec();
select throws_ok($$select * from public.ahorro_general()$$, '42501', null, 'SEC no abre el reporte general');
select pg_temp.ven();
select throws_ok($$select * from public.ahorro_general()$$, '42501', null, 'VEN no abre el reporte general');
select pg_temp.fis();
select throws_ok($$select * from public.ahorro_general()$$, '42501', null, 'FIS no abre el reporte general');

-- cobertura devuelve filas y montos exactos
select pg_temp.con();
select ok((select count(*) from public.ahorro_cobertura()) >= 1, 'cobertura devuelve filas');
select is((select dinero_ahorro from public.ahorro_cobertura() limit 1), 50::numeric, 'dinero del ahorro = 50');
select is((select deuda_socios from public.ahorro_cobertura() limit 1), 50::numeric, 'deuda a socios = 50');
select is((select cobertura from public.ahorro_cobertura() limit 1), 1.0000::numeric, 'cobertura = 100 %');

-- el banco de ahorros se reconoce por su uso, no por el código de su cuenta; el banco general no cuenta
select ok((select not banco_configurado from public.ahorro_cobertura()), 'avisa que falta el banco de ahorros');
select pg_temp.adm();
select public.guardar_cuenta_bancaria('BG', 'Banco general', 'Banco Ficticio', '100-1', 'BOB', '13');
select ok((select not banco_configurado from public.ahorro_cobertura()), 'el banco general no es el de ahorros');
select public.guardar_cuenta_bancaria('BA', 'Banco de ahorros', 'Banco Ficticio', '200-2', 'BOB', '14', 'ahorro');
reset role;
create temp table cajas as select id, codigo from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
grant select on cajas to authenticated;
set local role authenticated;
select pg_temp.con();
select public.registrar_traspaso('deposito-1', jsonb_build_object('origen', 'AHO', 'destino', 'BA', 'importe', 30, 'glosa', 'prueba', 'referencia', 'boleta ficticia'));
select is((select row(dinero_ahorro, deuda_socios, cobertura, banco_configurado)::text from public.ahorro_cobertura()),
  '(50.00,50.00,1.0000,t)', 'depositar el ahorro en su banco no cambia el dinero, la deuda ni la cobertura');
select is((select sum(saldo) from public.ahorro_general()), 50::numeric, 'el depósito no cambia el saldo del socio');

-- un faltante baja el dinero y no la deuda; 40/60 se trunca a 0.6666
select public.registrar_ahorro('clave-3', jsonb_build_object('persona_id', (select v from ids where k='juan'), 'importe', 10, 'moneda', 'BOB'));
select public.registrar_ajuste('aj-1', (public.registrar_conteo('cuenta-1', (select id from cajas where codigo = 'AHO'), '{"10": 1}') ->> 'conteo_id')::uuid, 'Billete faltante', 'Acta ficticia');
select is((select row(dinero_ahorro, deuda_socios, cobertura)::text from public.ahorro_cobertura()), '(40.00,60.00,0.6666)', 'un faltante baja la cobertura, sin redondear hacia arriba');

-- los dólares van aparte
select pg_temp.adm();
select public.guardar_caja('AHU', 'Caja ahorro USD', 'ahorro', 'USD', '151');
select public.guardar_tipo_cambio((now() at time zone 'America/La_Paz')::date, 6.96, 'BCB', 'boletín ficticio');
select pg_temp.con();
select public.registrar_ahorro('clave-usd', jsonb_build_object('persona_id', (select v from ids where k='juan'), 'importe', 5, 'moneda', 'USD'));
select is((select string_agg(row(moneda, dinero_ahorro, deuda_socios, cobertura, banco_configurado)::text, ' ' order by moneda) from public.ahorro_cobertura()),
  '(BOB,40.00,60.00,0.6666,t) (USD,5.00,5.00,1.0000,f)', 'Bs y USD no se mezclan');

-- quien queda en cero sigue en el reporte: es la entrada a sus movimientos
select public.anular_recibos(array[(public.ahorro_por_clave('clave-usd') ->> 'operacion_id')::uuid], 'anulación de prueba');
select is((select string_agg(moneda || ' ' || saldo, ', ' order by moneda) from public.ahorro_general()), 'BOB 60.00, USD 0.00', 'un socio con saldo cero no desaparece');

-- otra organización no ve nada
select pg_temp.como('b0000000-0000-0000-0000-00000000000a');
select is((select count(*)::int from public.ahorro_general()), 0, 'otra organización no ve los socios');
select is((select count(*)::int from public.ahorro_cobertura()), 0, 'ni el dinero');

-- roles: AUX, SEC, VEN, FIS no pueden abrir la cobertura
select pg_temp.aux();
select throws_ok($$select * from public.ahorro_cobertura()$$, '42501', null, 'AUX no abre la cobertura');
select pg_temp.sec();
select throws_ok($$select * from public.ahorro_cobertura()$$, '42501', null, 'SEC no abre la cobertura');
select pg_temp.ven();
select throws_ok($$select * from public.ahorro_cobertura()$$, '42501', null, 'VEN no abre la cobertura');
select pg_temp.fis();
select throws_ok($$select * from public.ahorro_cobertura()$$, '42501', null, 'FIS no abre la cobertura');

select * from finish();
rollback;
