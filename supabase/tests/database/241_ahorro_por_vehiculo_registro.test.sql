-- Parte D: registrar, corregir y proponer el ahorro por vehículo; quién puede y qué responde a la web anterior.
begin;
select plan(47);

insert into auth.users (id, email)
select ('a2410000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, rol || '@test.local'
from unnest(array['adm', 'con', 'aux', 'sec', 'ven', 'fis']) with ordinality u (rol, n);
insert into app.org (id, nombre) values ('a2410000-0000-0000-0000-0000000000f0', 'Org');
insert into app.usuario_rol (org_id, user_id, rol)
select 'a2410000-0000-0000-0000-0000000000f0', id, upper(split_part(email, '@', 1))::app.rol from auth.users where id::text like 'a2410000-%';

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, nullif(current_setting('test.hoy', true), '')::date, date '2027-06-16') $$;
create function pg_temp.como(n int) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a2410000-0000-0000-0000-%s","role":"authenticated"}', lpad(n::text, 12, '0')), true) $$;

select pg_temp.como(1);
select public.abrir_gestion(y) from generate_series(2025, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('a2410000-0000-0000-0000-0000000000f0', 'v0', 'Plan 0', '2025-01-01', 'a2410000-0000-0000-0000-000000000001');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'a2410000-0000-0000-0000-0000000000f0';

select public.configurar_serie(s, s, 0) from unnest(array['AH']) s;
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2025-01-01');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '111', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Ficticia', '222', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'juan'), date '2027-06-01');
insert into ids select 'v2', public.registrar_vehiculo('V2', 'hoja_ruta', null, '1002ABC', (select v from ids where k = 'juan'), date '2027-06-01');
insert into ids select 'va', public.registrar_vehiculo('VA', 'hoja_ruta', null, '2000ABC', (select v from ids where k = 'ana'), date '2027-06-01');
insert into ids select 'radio', public.registrar_vehiculo('R1', 'radio_movil', null, '3000RDM', (select v from ids where k = 'juan'), date '2027-06-01');
insert into ids select 'baja', public.registrar_vehiculo('B1', 'hoja_ruta', null, '4000BAJ', (select v from ids where k = 'juan'), date '2027-06-01');
select public.dar_baja_vehiculo((select v from ids where k = 'baja'), null, 'prueba');
create function pg_temp.v(p text) returns uuid language sql security definer as $$ select v from ids where k = p $$;

create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.ahorro(p_clave text, p_persona text, p_veh text, p_importe numeric default 10) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_ahorro(%L, %L)', p_clave,
    jsonb_strip_nulls(jsonb_build_object('persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh), 'importe', p_importe, 'moneda', 'BOB')))) $$;
create function pg_temp.id(p_clave text) returns uuid language sql security definer as $$
  select id from app.operacion where org_id = 'a2410000-0000-0000-0000-0000000000f0' and idempotency_key = 'ahorro:' || p_clave $$;
create function pg_temp.mover(p_clave text, p_veh text, p_persona text default null) returns text language sql as $$
  select pg_temp.err(format('select public.corregir_ahorro(p_operacion => %L, p_persona => %L, p_motivo => ''era de otro'', p_vehiculo => %L)',
    pg_temp.id(p_clave), pg_temp.v(p_persona), pg_temp.v(p_veh))) $$;
create function pg_temp.saldos(p_persona text) returns text language sql as $$
  select coalesce(string_agg(coalesce(placa, 'sin') || ' ' || saldo, ', ' order by placa), '') from public.ahorro_por_vehiculo(pg_temp.v(p_persona)) where saldo <> 0 $$;
grant execute on function pg_temp.como(int), pg_temp.v(text), pg_temp.err(text), pg_temp.ahorro(text, text, text, numeric), pg_temp.id(text),
  pg_temp.mover(text, text, text), pg_temp.saldos(text) to authenticated;
set local role authenticated;

-- ============================================================ registrar
select pg_temp.como(2);
select is(pg_temp.ahorro('s1', 'juan', null), 'P0001: Elige el vehículo que ahorra. Si no lo ves, recarga la página.', 'sin vehículo, no');
select is(pg_temp.ahorro('s2', 'ana', 'v1'), 'P0001: Ese vehículo no es de ese socio.', 'a nombre de quien no es el titular, no');
select matches(pg_temp.ahorro('s3', 'juan', 'radio'), '^P0001: Ese vehículo no ahorra', 'una radiomóvil no ahorra');
select matches(pg_temp.ahorro('s4', 'juan', 'baja'), '^P0001: Ese vehículo no ahorra', 'ni un vehículo dado de baja');
select is(pg_temp.ahorro('a1', 'juan', 'v1'), 'ok', 'Contabilidad registra por separado, con el vehículo');
select is(pg_temp.ahorro('a1', 'juan', 'v1'), 'ok', 'repetir el envío no cobra dos veces');
select matches(pg_temp.ahorro('a1', 'juan', 'v2'), 'ya se usó con otros datos', 'la misma clave para otro vehículo, no');
select is((select placa from public.ahorros_de_hoy()), '1001ABC', 'sale en los ahorros de hoy con su placa');
select pg_temp.como(1);
select is(pg_temp.ahorro('a2', 'juan', 'v2', 20), 'ok', 'Administración también');
select pg_temp.como(6);
select matches(pg_temp.ahorro('s5', 'juan', 'v1'), '^42501: ', 'fiscalización no registra');
select matches(pg_temp.mover('a1', 'v2'), '^42501: ', 'ni corrige');
select pg_temp.como(3);
select is(pg_temp.ahorro('a3', 'juan', 'v2'), 'ok', 'la auxiliar también, en la única caja de ahorro');
select matches(pg_temp.err($$select * from public.ahorro_por_vehiculo()$$), '^P0001: Elige al socio', 'la auxiliar no saca la lista de todos');
select is((select count(*)::int from public.ahorro_por_vehiculo(pg_temp.v('juan'))), 2, 'pero sí consulta a un socio');
select matches(pg_temp.mover('a1', 'v2'), '^42501: ', 'y no corrige');

-- ============================================================ corregir: a otro vehículo, a su titular
select pg_temp.como(2);
select is(pg_temp.err(format('select public.corregir_ahorro(%L, %L, ''era de otra'')', pg_temp.id('a1'), pg_temp.v('ana'))),
  'P0001: Elige el vehículo correcto. Si no lo ves, recarga la página.', 'la web anterior (solo la persona) recibe un error claro');
select is(pg_temp.mover('a1', 'v1'), 'P0001: El depósito ya es de ese vehículo.', 'al mismo vehículo, no');
select is(pg_temp.mover('a1', 'va', 'juan'), 'P0001: Ese vehículo no es de ese socio.', 'ni con un nombre que no es el de su titular');
select is(pg_temp.mover('a1', 'va'), 'ok', 'se pasa a otro vehículo');
select is(pg_temp.saldos('juan') || ' | ' || pg_temp.saldos('ana'), '1002ABC 30.00 | 2000ABC 10.00', 'sale de uno y entra en el otro, a nombre de su titular');
select is(pg_temp.mover('a1', 'va'), 'ok', 'repetir responde lo mismo');
select matches(pg_temp.mover('a1', 'v2'), 'ya se pasó a otro vehículo', 'y no se mueve dos veces');
select is((select count(*)::int from public.ahorro_movimientos(p_vehiculo => pg_temp.v('va')) where not anulado), 1, 'en los movimientos del vehículo');
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], ''mal cargado'')', pg_temp.id('a2'))), 'ok', 'un ahorro registrado por separado se anula solo');

-- ============================================================ ahorro habitual, por vehículo
select is(pg_temp.err(format('select public.guardar_ahorro_habitual(%L, 7)', pg_temp.v('juan'))),
  'P0001: El ahorro habitual va por vehículo: recarga la página y elige cuál.', 'la web anterior con dos vehículos: que elija');
select is(pg_temp.err(format('select public.guardar_ahorro_habitual(%L, 7)', pg_temp.v('ana'))), 'ok', 'con uno solo, se guarda en ese');
select is(pg_temp.err(format('select public.guardar_ahorro_habitual(null, 30, %L)', pg_temp.v('v2'))), 'ok', 'por vehículo');
select results_eq($$select nombre, placas, importe from public.ahorro_habitual_lista()$$,
  $$values ('Ana Ficticia', '2000ABC', 7.00), ('Juan Ficticio', '1002ABC', 30.00)$$, 'un renglón por vehículo');
select matches(pg_temp.err(format('select public.guardar_ahorro_habitual(null, 5, %L)', pg_temp.v('radio'))), '^P0001: Ese vehículo no ahorra', 'no en uno que no ahorra');
select public.transferir_vehiculo(pg_temp.v('v2'), pg_temp.v('ana'), date '2027-06-16', 'venta');
select is((select count(*)::int from public.ahorro_habitual_lista(p_vehiculo => pg_temp.v('v2'))), 0, 'quien lo compra no hereda el monto');

-- ============================================================ corregir: vale el titular del día del depósito, no el de hoy
select set_config('test.hoy', '2027-06-10', true);
select is(pg_temp.ahorro('v1-antes', 'juan', 'v1'), 'ok', 'depósito de antes de las ventas');
select is(pg_temp.ahorro('v1-otro', 'juan', 'v1'), 'ok', 'y otro');
select set_config('test.hoy', '', true);
reset role;
insert into ids select 'v3', public.registrar_vehiculo('V3', 'hoja_ruta', null, '1003ABC', (select v from ids where k = 'ana'), date '2027-06-16');
set local role authenticated;
select results_eq($$select nombre, del_dia from public.ahorro_titular(pg_temp.v('v2'), '2027-06-10')$$, $$values ('Juan Ficticio', true)$$,
  'el titular de ese día, aunque después se vendió');
select results_eq($$select nombre, del_dia from public.ahorro_titular(pg_temp.v('v3'), '2027-06-10')$$, $$values ('Ana Ficticia', false)$$,
  'si ese día no tenía, el de ahora');
select is(public.corregir_ahorro(p_operacion => pg_temp.id('v1-antes'), p_persona => null, p_motivo => 'era de otro', p_vehiculo => pg_temp.v('v2')) ->> 'persona',
  'Juan Ficticio', 'vendido después: queda a nombre de quien era titular, y la respuesta lo dice');
select is(pg_temp.mover('v1-otro', 'v2', 'ana'), 'ok', 'quien es titular hoy también se acepta si se la nombra');
select set_config('test.hoy', '2027-06-10', true);
select is(pg_temp.ahorro('v1-baja', 'juan', 'v1'), 'ok', 'otro depósito');
select set_config('test.hoy', '', true);
select is(pg_temp.mover('v1-baja', 'baja'), 'ok', 'a un vehículo dado de baja después: se corrige igual');

-- ============================================================ talonario: vale la fecha del papel
create function pg_temp.papel(p_fecha date, p_num text, p_persona text, p_veh text) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_contingencia(%L, ''a2410000-0000-0000-0000-000000000002'', %L, ''registrar_ahorro'', %L)', p_fecha, p_num,
    jsonb_build_object('p_clave', gen_random_uuid(), 'p_datos', jsonb_build_object('persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh), 'importe', 5, 'moneda', 'BOB')))) $$;
grant execute on function pg_temp.papel(date, text, text, text) to authenticated;
select is(pg_temp.papel('2027-06-10', '1', 'juan', 'v2'), 'ok', 'vendido después del papel: se registra a nombre del que vendió');
select is(pg_temp.papel('2027-06-10', '2', 'juan', 'baja'), 'ok', 'dado de baja después del papel: se registra');
select matches(pg_temp.papel('2027-06-16', '3', 'juan', 'v2'), 'no es de ese socio', 'con la fecha ya vendida, no');
select matches(pg_temp.papel('2027-06-17', '4', 'juan', 'v1'), '^P0001', 'ni con fecha futura');

-- ============================================================ derecho al trabajo: no se ahorra
reset role;
insert into app.derecho_trabajo (org_id, vehiculo_id, desde, motivo) values ('a2410000-0000-0000-0000-0000000000f0', pg_temp.v('va'), '2027-06-14', 'carta ficticia');
select is(app.cobro_vehiculo_habitual('a2410000-0000-0000-0000-0000000000f0', pg_temp.v('va'), '{"cobra":"hoja"}') -> 'habitual' ->> 'importe', null,
  'Cobrar no propone el habitual');
set local role authenticated;
select matches(pg_temp.ahorro('dt', 'ana', 'va'), 'derecho al trabajo', 'ni por separado');
select matches(pg_temp.err(format('select public.guardar_ahorro_habitual(null, 9, %L)', pg_temp.v('va'))), 'derecho al trabajo', 'ni se pone habitual');
select is(pg_temp.err(format('select public.guardar_ahorro_habitual(null, null, %L)', pg_temp.v('va'))), 'ok', 'quitarlo sí se puede');
select is(pg_temp.papel('2027-06-10', '5', 'ana', 'va'), 'ok', 'un papel de antes de la marca se registra');

select * from finish();
rollback;
