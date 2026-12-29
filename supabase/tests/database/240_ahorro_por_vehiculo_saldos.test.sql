-- Parte D: el saldo del ahorro es de (vehículo, persona, moneda). Nada se devuelve de más, ni de un vehículo ni de la persona,
-- y el total por persona es el del auxiliar de la cuenta del ahorro.
begin;
select plan(30);

insert into auth.users (id, email)
select ('a2400000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, rol || '@test.local'
from unnest(array['adm', 'con', 'aux', 'sec']) with ordinality u (rol, n);
insert into app.org (id, nombre) values ('a2400000-0000-0000-0000-0000000000f0', 'Org');
insert into app.usuario_rol (org_id, user_id, rol)
select 'a2400000-0000-0000-0000-0000000000f0', id, upper(split_part(email, '@', 1))::app.rol from auth.users where id::text like 'a2400000-%';

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;
create function pg_temp.como(n int) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a2400000-0000-0000-0000-%s","role":"authenticated"}', lpad(n::text, 12, '0')), true) $$;

select pg_temp.como(1);
select public.abrir_gestion(y) from generate_series(2025, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('a2400000-0000-0000-0000-0000000000f0', 'v0', 'Plan 0', '2025-01-01', 'a2400000-0000-0000-0000-000000000001');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false), ('31', 'Capital', 'acreedora', 'patrimonio', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'a2400000-0000-0000-0000-0000000000f0';

select public.configurar_serie(s, s, 0) from unnest(array['AH']) s;
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2025-01-01');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '111', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Ficticia', '222', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), date '2027-06-01') from generate_series(1, 2) n;
create function pg_temp.v(p text) returns uuid language sql security definer as $$ select v from ids where k = p $$;

-- Ahorrar, devolver (p_veh: clave del vehículo, 'sin' = «Sin vehículo», null = como la web anterior, que no lo manda).
create function pg_temp.ahorra(p_clave text, p_persona text, p_veh text, p_importe numeric) returns jsonb language sql as $$
  select public.registrar_ahorro(p_clave, jsonb_build_object('persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh), 'importe', p_importe, 'moneda', 'BOB')) $$;
create function pg_temp.datos(p_persona text, p_veh text, p_importe numeric) returns jsonb language sql as $$
  select jsonb_build_object('persona_id', pg_temp.v(p_persona), 'importe', p_importe, 'moneda', 'BOB', 'tipo', 'ordinaria')
    || case when p_veh is null then '{}'::jsonb else jsonb_build_object('vehiculo_id', pg_temp.v(p_veh)) end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlerrm; end $$;
create function pg_temp.devuelve(p_clave text, p_persona text, p_veh text, p_importe numeric) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_devolucion_ahorro(%L, %L)', p_clave, pg_temp.datos(p_persona, p_veh, p_importe))) $$;
create function pg_temp.saldo(p_persona text, p_veh text) returns numeric language sql as $$
  select coalesce((select saldo from public.ahorro_por_vehiculo(pg_temp.v(p_persona)) where vehiculo_id is not distinct from pg_temp.v(p_veh)), 0) $$;
-- El auxiliar de la cuenta del ahorro contra lo que dicen las pantallas, por persona.
create function pg_temp.auxiliar(p_persona uuid) returns numeric language sql security definer as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id and c.codigo = '21'
  where l.org_id = 'a2400000-0000-0000-0000-0000000000f0' and l.persona_id = p_persona $$;
create function pg_temp.cuadra() returns boolean language sql as $$
  select bool_and(pg_temp.auxiliar(pg_temp.v(k)) = coalesce((select sum(saldo) from public.ahorro_por_vehiculo(pg_temp.v(k))), 0)
              and pg_temp.auxiliar(pg_temp.v(k)) = coalesce((select sum(saldo) from public.ahorro_de_persona(pg_temp.v(k))), 0))
  from unnest(array['juan', 'ana']) k $$;
grant execute on function pg_temp.como(int), pg_temp.v(text), pg_temp.ahorra(text, text, text, numeric), pg_temp.datos(text, text, numeric), pg_temp.err(text),
  pg_temp.devuelve(text, text, text, numeric), pg_temp.saldo(text, text), pg_temp.auxiliar(uuid), pg_temp.cuadra() to authenticated;

-- ============================================================ apertura (sin vehículo) y ahorros de cada vehículo
select pg_temp.como(2);
set local role authenticated;
create temp table ape as select jsonb_build_object('fecha', date '2027-06-16', 'puente', '31', 'filas',
  '[{"fila":2,"tipo":"ahorro","persona":"S-001","haber":"20"}]'::jsonb) as d;
select lives_ok($$select public.registrar_apertura('ape-1', (select d from ape), public.revisar_apertura((select d from ape)) ->> 'revision')$$, 'la apertura carga un saldo sin vehículo');
select public.guardar_campana_ahorro('2027-06-10', '2027-06-20', 'Comunicado ficticio');
select pg_temp.ahorra('a1', 'juan', 'v1', 50);
select pg_temp.ahorra('a2', 'juan', 'v2', 30);
select results_eq($$select placa, saldo, anterior from public.ahorro_por_vehiculo(pg_temp.v('juan'))$$,
  $$values ('1001ABC', 50.00, false), ('1002ABC', 30.00, false), (null, 20.00, false)$$, 'un saldo por vehículo y uno «Sin vehículo»');
select is((select count(*)::int from jsonb_array_elements(public.devolucion_ahorros() -> 'socios') s where s ->> 'persona_id' = pg_temp.v('juan')::text), 3,
  'la devolución lista un renglón por vehículo');
select ok(pg_temp.cuadra(), 'el total por persona es el del auxiliar contable');

select is(pg_temp.devuelve('d1', 'juan', 'v1', 60), 'El socio tiene ahorrado Bs 50.00 por la placa 1001ABC y no se le puede devolver más.',
  'no sale más de lo de ese vehículo, aunque el total (100) alcance');
select matches(pg_temp.devuelve('d2', 'juan', null, 100), 'repartido en varios vehículos', 'sin decir el vehículo y con varios, no se adivina');
select is(pg_temp.devuelve('d3', 'juan', 'sin', 21), 'El socio tiene ahorrado Bs 20.00 y no se le puede devolver más.', '«Sin vehículo» tiene su propio tope');
select is(pg_temp.devuelve('d3', 'juan', 'sin', 20), 'ok', 'y se devuelve');
select is(pg_temp.devuelve('d4', 'juan', 'v1', 50), 'ok', 'lo del primer vehículo se devuelve completo');
select is((select vehiculo_id from app.operacion where idempotency_key = 'ahorro:d4'), pg_temp.v('v1'), 'la devolución guarda su vehículo');
select is((select public.imprimir_recibos(array[id]) -> 0 ->> 'placa' from app.operacion where idempotency_key = 'ahorro:d4'), '1001ABC', 'y el recibo lleva la placa');
select is(pg_temp.devuelve('d4', 'juan', 'v1', 50), 'ok', 'repetir el mismo envío no devuelve dos veces');
select matches(pg_temp.devuelve('d4', 'juan', 'v2', 50), 'ya se usó con otros datos', 'la misma clave con otro vehículo, no');
select is(pg_temp.saldo('juan', 'v2'), 30.00, 'lo del otro vehículo no se toca');
select ok(pg_temp.cuadra(), 'sigue cuadrando con el auxiliar');

-- ============================================================ anular lo ya devuelto
select is(pg_temp.err($$select public.anular_recibos(array[(select id from app.operacion where idempotency_key = 'ahorro:a1')], 'mal cargado')$$),
  'El ahorro de la placa 1001ABC ya se devolvió al socio: anula primero la devolución.', 'el depósito devuelto no se anula y dice de qué placa es');
select is(pg_temp.err($$select public.anular_apertura((select id from app.apertura where clave = 'ape-1'), 'carga equivocada')$$)
  like 'No se puede anular: sin esta carga, Juan Ficticio (S-001) quedaría con ahorro negativo%', true, 'ni la apertura ya devuelta, aunque tenga ahorro en sus vehículos');
select is(pg_temp.err($$select public.anular_recibos(array[(select id from app.operacion where idempotency_key = 'ahorro:d4')], 'no vino')$$), 'ok', 'se anula la devolución');
select is(pg_temp.err($$select public.anular_recibos(array[(select id from app.operacion where idempotency_key = 'ahorro:a1')], 'mal cargado')$$), 'ok', 'y entonces el depósito');

-- ============================================================ el vehículo cambia de titular
select public.transferir_vehiculo(pg_temp.v('v2'), pg_temp.v('ana'), date '2027-06-16', 'venta');
select results_eq($$select placa, saldo, anterior from public.ahorro_por_vehiculo(p_vehiculo => pg_temp.v('v2'))$$,
  $$values ('1002ABC', 30.00, true)$$, 'lo que ahorró el anterior queda a su nombre, marcado');
select matches(pg_temp.err(format('select pg_temp.ahorra(%L, %L, %L, 5)', 'a3', 'juan', 'v2')), 'no es de ese socio', 'el anterior ya no ahorra en ese vehículo');
select pg_temp.ahorra('a4', 'ana', 'v2', 10);
select is(pg_temp.devuelve('d5', 'ana', 'v2', 40), 'El socio tiene ahorrado Bs 10.00 por la placa 1002ABC y no se le puede devolver más.', 'la nueva titular no cobra lo del anterior');
select pg_temp.como(4);
select matches(pg_temp.devuelve('d6', 'juan', 'v2', 10), 'se devuelve completo', 'la secretaria devuelve completo lo de ese vehículo');
select is(pg_temp.devuelve('d7', 'juan', 'v2', 30), 'ok', 'y al anterior se le devuelve lo suyo');
select pg_temp.como(2);
select is(pg_temp.saldo('ana', 'v2'), 10.00, 'lo de la nueva titular sigue');
select ok(pg_temp.cuadra(), 'y todo sigue cuadrando');

-- ============================================================ la web anterior, con un solo saldo
select is(pg_temp.devuelve('d8', 'ana', null, 10), 'ok', 'sin mandar el vehículo y con un solo saldo, se usa ese');
select is((select vehiculo_id from app.operacion where idempotency_key = 'ahorro:d8'), pg_temp.v('v2'), 'y queda anotado el vehículo');

-- ============================================================ devoluciones anteriores a la regla (sin vehículo, contra ahorros de un vehículo)
select pg_temp.ahorra('a5', 'juan', 'v1', 100);
reset role;
set constraints all immediate;
set constraints all deferred;
alter table app.operacion disable trigger operacion_ahorro_saldo;
insert into ids values ('vieja', app.registrar_operacion(jsonb_build_object('idempotency_key', 'ahorro:vieja', 'sentido', 'salida', 'caja', 'AHO',
  'persona_id', (select v from ids where k = 'juan'), 'lineas', '[{"concepto":"AHORRO","cantidad":1,"importe":40}]'::jsonb)));
set constraints all immediate;
set constraints all deferred;
alter table app.operacion enable always trigger operacion_ahorro_saldo;
set local role authenticated;
select results_eq($$select placa, saldo from public.ahorro_por_vehiculo(pg_temp.v('juan')) where saldo <> 0$$, $$values ('1001ABC', 60.00)$$,
  'lo devuelto antes sin vehículo se descuenta: las filas suman lo que la persona tiene');
select is(pg_temp.devuelve('d9', 'juan', 'v1', 100), 'El socio tiene ahorrado Bs 60.00 por la placa 1001ABC y no se le puede devolver más.', 'y el tope es ese');

select * from finish();
rollback;
