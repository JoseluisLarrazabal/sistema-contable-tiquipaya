-- CTO, 30-dic: kardex de ahorros por periodo y estado. Sin anulados, sin mezclar monedas y con el mismo saldo que «Consulta» y «Devolución».
begin;
select plan(20);

insert into auth.users (id, email)
select ('a2490000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, rol || '@test.local'
from unnest(array['adm', 'con', 'aux', 'sec', 'ven', 'fis', 'otra']) with ordinality u (rol, n);
insert into app.org (id, nombre) values ('a2490000-0000-0000-0000-0000000000f0', 'Org'), ('a2490000-0000-0000-0000-0000000000f1', 'Otra');
insert into app.usuario_rol (org_id, user_id, rol)
select 'a2490000-0000-0000-0000-0000000000f0', id, upper(split_part(email, '@', 1))::app.rol from auth.users where id::text like 'a2490000-%' and email not like 'otra%';
insert into app.usuario_rol (org_id, user_id, rol) values ('a2490000-0000-0000-0000-0000000000f1', 'a2490000-0000-0000-0000-000000000007', 'CON');

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select coalesce(nullif(current_setting('t.hoy', true), '')::date, date '2027-06-16') $$;
create function pg_temp.como(n int) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a2490000-0000-0000-0000-%s","role":"authenticated"}', lpad(n::text, 12, '0')), true) $$;
create function pg_temp.dia(d text) returns void language sql as $$ select set_config('t.hoy', d, true) $$;

select pg_temp.como(1);
select public.abrir_gestion(y) from generate_series(2025, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('a2490000-0000-0000-0000-0000000000f0', 'v0', 'Plan 0', '2025-01-01', 'a2490000-0000-0000-0000-000000000001');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.moneda
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'), ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Caja ahorro USD', 'deudora', 'activo', true, false, 'USD'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, moneda)
where p.org_id = 'a2490000-0000-0000-0000-0000000000f0';
select public.configurar_serie(s, s, 0) from unnest(array['AH']) s;
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('AHU', 'Caja ahorro USD', 'ahorro', 'USD', '13');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2025-01-01');
select public.guardar_delegado_cobro(true, true);

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Rojas', '7654321', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'juan'), date '2025-01-01');
insert into ids select 'v2', public.registrar_vehiculo('V2', 'hoja_ruta', null, '1002ABC', (select v from ids where k = 'juan'), date '2025-01-01');
insert into ids select 'va', public.registrar_vehiculo('VA', 'hoja_ruta', null, '2000ABC', (select v from ids where k = 'ana'), date '2025-01-01');
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.ahorra(p_clave text, p_persona text, p_veh text, p_importe numeric, p_moneda text default 'BOB') returns uuid language sql as $$
  select (public.registrar_ahorro(p_clave, jsonb_build_object('persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh), 'importe', p_importe, 'moneda', p_moneda)) ->> 'operacion_id')::uuid $$;
create function pg_temp.devuelve(p_clave text, p_persona text, p_veh text, p_importe numeric) returns uuid language sql as $$
  select (public.registrar_devolucion_ahorro(p_clave, jsonb_build_object('persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh), 'importe', p_importe, 'moneda', 'BOB', 'tipo', 'ordinaria')) ->> 'operacion_id')::uuid $$;
grant execute on function pg_temp.como(int), pg_temp.dia(text), pg_temp.v(text), pg_temp.ahorra(text, text, text, numeric, text), pg_temp.devuelve(text, text, text, numeric) to authenticated;
set local role authenticated;

select pg_temp.como(2);
select pg_temp.dia('2026-06-16');
select pg_temp.ahorra('249-a', 'juan', 'v1', 100);
select pg_temp.dia('2027-03-01');
select public.guardar_tipo_cambio('2027-03-01', 6.96, 'BCB', 'boletín ficticio');
select pg_temp.ahorra('249-b', 'juan', 'v1', 50);
select pg_temp.ahorra('249-c', 'ana', 'va', 40);
select pg_temp.ahorra('249-d', 'ana', 'va', 5, 'USD');
create temp table anulado as select pg_temp.ahorra('249-e', 'juan', 'v2', 20) as id;
select public.anular_recibos(array[(select id from anulado)], 'se cargó mal');
select pg_temp.dia('2027-06-16');
select public.guardar_campana_ahorro('2027-06-10', '2027-06-20', 'Comunicado 1');
create temp table mala as select pg_temp.devuelve('249-f', 'juan', 'v1', 25) as id;
select public.anular_recibos(array[(select id from mala)], 'no vino a recoger');
create temp table buena as select pg_temp.devuelve('249-g', 'juan', 'v1', 60) as id;
select pg_temp.devuelve('249-h', 'ana', 'va', 40);

create function pg_temp.filas(p_desde date, p_hasta date, p_estado text default null) returns text language sql as $$
  select string_agg(format('%s %s %s +%s -%s =%s', x ->> 'persona', x ->> 'placa', x ->> 'moneda', x ->> 'ahorrado', x ->> 'devuelto', x ->> 'saldo'), ' | ' order by n)
  from jsonb_array_elements(public.kardex_ahorros(p_desde, p_hasta, p_estado) -> 'filas') with ordinality f (x, n) $$;
grant execute on function pg_temp.filas(date, date, text) to authenticated;

select is(pg_temp.filas('2027-01-01', '2027-06-16'),
  'Ana Rojas 2000ABC BOB +40.00 -40.00 =0.00 | Ana Rojas 2000ABC USD +5.00 -0.00 =5.00 | Juan Pérez 1001ABC BOB +50.00 -60.00 =90.00',
  'sin lo anulado: ni el depósito de V2 ni la devolución de Bs 25');
select is(pg_temp.filas('2027-01-01', '2027-06-16', 'por_devolver'), 'Ana Rojas 2000ABC USD +5.00 -0.00 =5.00 | Juan Pérez 1001ABC BOB +50.00 -60.00 =90.00', 'por devolver: con saldo');
select is(pg_temp.filas('2027-01-01', '2027-06-16', 'devuelto'), 'Ana Rojas 2000ABC BOB +40.00 -40.00 =0.00 | Juan Pérez 1001ABC BOB +50.00 -60.00 =90.00', 'devuelto: con devolución en el periodo');
select is(pg_temp.filas('2026-01-01', '2026-12-31'), 'Juan Pérez 1001ABC BOB +100.00 -0.00 =100.00', 'el saldo es al «hasta»');
select is(pg_temp.filas('2026-01-01', '2026-12-31', 'devuelto'), null, 'en 2026 no se devolvió nada');
select results_eq($$select x ->> 'moneda', (x ->> 'cantidad')::int, (x ->> 'ahorrado')::numeric, (x ->> 'devuelto')::numeric, (x ->> 'saldo')::numeric
  from jsonb_array_elements(public.kardex_ahorros('2027-01-01', '2027-06-16') -> 'totales') x$$,
  $$values ('BOB', 2, 90::numeric, 100::numeric, 90::numeric), ('USD', 1, 5, 0, 5)$$, 'un total por moneda');
select is((select x -> 'devoluciones' -> 0 ->> 'operacion_id' from jsonb_array_elements(public.kardex_ahorros('2027-01-01', '2027-06-16') -> 'filas') x
  where x ->> 'persona' = 'Juan Pérez'), (select id::text from buena), 'la devolución con su recibo');
select results_eq($$select x ->> 'persona_id', x ->> 'vehiculo_id', x ->> 'moneda', (x ->> 'saldo')::numeric
  from jsonb_array_elements(public.kardex_ahorros('2027-01-01', '2027-06-16', 'por_devolver') -> 'filas') x order by 1, 2, 3$$,
  $$select persona_id::text, vehiculo_id::text, moneda, saldo from public.ahorro_por_vehiculo() where saldo > 0 order by 1, 2, 3$$, 'el mismo saldo que «Consulta»');
select results_eq($$select x ->> 'persona_id', x ->> 'vehiculo_id', x ->> 'moneda', (x ->> 'saldo')::numeric
  from jsonb_array_elements(public.kardex_ahorros('2027-01-01', '2027-06-16', 'por_devolver') -> 'filas') x order by 1, 2, 3$$,
  $$select y ->> 'persona_id', y ->> 'vehiculo_id', y ->> 'moneda', (y ->> 'saldo')::numeric from jsonb_array_elements(public.devolucion_ahorros() -> 'socios') y order by 1, 2, 3$$,
  'y que «Devolución»');

select throws_ok($$select public.kardex_ahorros('2027-06-16', '2027-01-01')$$, 'P0001', null, 'periodo al revés');
select throws_ok($$select public.kardex_ahorros('2027-01-01', '2027-06-16', 'todos')$$, 'P0001', null, 'estado que no existe');
-- Un depósito de junio se pasa a otro socio en julio: junio, ya impreso, sale igual; hoy manda la corrección.
select pg_temp.como(2);
create temp table junio as select pg_temp.ahorra('249-j', 'juan', 'v2', 30) as id;
create temp table corte as select public.kardex_ahorros('2027-01-01', '2027-06-30') as k;
select pg_temp.dia('2027-07-10');
select lives_ok(format('select public.corregir_ahorro(%L, %L, %L, %L)', (select id from junio), pg_temp.v('ana'), 'era de Ana', pg_temp.v('va')), 'pasado en julio');
select is(public.kardex_ahorros('2027-01-01', '2027-06-30'), (select k from corte), 'junio sale igual antes y después');
select results_eq($$select x ->> 'persona_id', x ->> 'vehiculo_id', x ->> 'moneda', (x ->> 'saldo')::numeric
  from jsonb_array_elements(public.kardex_ahorros('2027-01-01', '2027-07-10', 'por_devolver') -> 'filas') x order by 1, 2, 3$$,
  $$select persona_id::text, vehiculo_id::text, moneda, saldo from public.ahorro_por_vehiculo() where saldo > 0 order by 1, 2, 3$$, 'hoy, el mismo saldo que «Consulta»');
select results_eq($$select x ->> 'persona_id', x ->> 'vehiculo_id', x ->> 'moneda', (x ->> 'saldo')::numeric
  from jsonb_array_elements(public.kardex_ahorros('2027-01-01', '2027-07-10', 'por_devolver') -> 'filas') x order by 1, 2, 3$$,
  $$select y ->> 'persona_id', y ->> 'vehiculo_id', y ->> 'moneda', (y ->> 'saldo')::numeric from jsonb_array_elements(public.devolucion_ahorros() -> 'socios') y order by 1, 2, 3$$,
  'y que «Devolución»');
select pg_temp.dia('2027-06-16');

select pg_temp.como(3);
select throws_ok($$select public.kardex_ahorros('2027-01-01', '2027-06-16')$$, '42501', null, 'Auxiliar no');
select pg_temp.como(4);
select lives_ok($$select public.kardex_ahorros('2027-01-01', '2027-06-16')$$, 'Secretaría sí');
select pg_temp.como(6);
select lives_ok($$select public.kardex_ahorros('2027-01-01', '2027-06-16')$$, 'Fiscalización sí');
select pg_temp.como(7);
select is(public.kardex_ahorros('2025-01-01', '2027-06-16'), '{"filas": [], "totales": []}'::jsonb, 'otra organización no ve nada');
reset role;
select ok(not has_function_privilege('anon', 'public.kardex_ahorros(date,date,text)', 'execute'), 'sin sesión no se llama');

select * from finish();
rollback;
