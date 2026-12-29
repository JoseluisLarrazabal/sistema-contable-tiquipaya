-- Contadora, puntos 2 y 3: no hay ahorro por separado. Solo entra con la venta de una hoja de ruta, en su propio recibo.
begin;
select plan(20);

insert into auth.users (id, email)
select ('a2340000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, rol || '@test.local'
from unnest(array['adm', 'con', 'aux', 'sec', 'ven']) with ordinality u (rol, n);
insert into app.org (id, nombre) values ('a2340000-0000-0000-0000-0000000000f0', 'Org');
insert into app.usuario_rol (org_id, user_id, rol)
select 'a2340000-0000-0000-0000-0000000000f0', id, upper(split_part(email, '@', 1))::app.rol from auth.users where id::text like 'a2340000-%';

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;
create function pg_temp.como(n int) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a2340000-0000-0000-0000-%s","role":"authenticated"}', lpad(n::text, 12, '0')), true) $$;

select pg_temp.como(1);
select public.abrir_gestion(y) from generate_series(2025, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('a2340000-0000-0000-0000-0000000000f0', 'v0', 'Plan 0', '2025-01-01', 'a2340000-0000-0000-0000-000000000001');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false), ('16', 'Banco', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'a2340000-0000-0000-0000-0000000000f0';

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_cuenta_bancaria('BCO', 'Banco', 'Banco ficticio', '1', 'BOB', '16');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select pg_temp.como(2);
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select pg_temp.como(1);
select public.guardar_regla('HOJA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_delegado_cobro(true, true);

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Rojas', '7654321', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), date '2027-06-01') from generate_series(1, 2) n;
insert into ids select 'va', public.registrar_vehiculo('VA', 'hoja_ruta', null, '2000ABC', (select v from ids where k = 'ana'), date '2027-06-01');
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture' from app.vehiculo v cross join generate_series(2020, 2030) g where v.org_id = 'a2340000-0000-0000-0000-0000000000f0';
create temp table sem as select s.lunes from app.semanas_cobrables('a2340000-0000-0000-0000-0000000000f0', date '2027-06-16') s where s.actual;
grant select on sem to authenticated;

create function pg_temp.suelto(p_k text) returns text language sql as $$
  select format('select public.registrar_ahorro(%L, jsonb_build_object(''persona_id'', %L, ''importe'', 10, ''moneda'', ''BOB''))', p_k, (select v from ids where k = 'juan')) $$;
create function pg_temp.operaciones() returns bigint language sql security definer as $$
  select count(*) from app.operacion where org_id = 'a2340000-0000-0000-0000-0000000000f0' $$;
grant execute on function pg_temp.como(int), pg_temp.suelto(text), pg_temp.operaciones() to authenticated;
set local role authenticated;

-- ============================================================ no hay ahorro suelto, por ninguna vía
select pg_temp.como(1);
select throws_ok(pg_temp.suelto('s-1'), 'P0001', 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.', 'ADM no registra un ahorro suelto');
select pg_temp.como(2);
select throws_ok(pg_temp.suelto('s-2'), 'P0001', 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.', 'CON no registra un ahorro suelto');
select pg_temp.como(3);
select throws_ok(pg_temp.suelto('s-3'), 'P0001', 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.', 'AUX no registra un ahorro suelto');
select pg_temp.como(4);
select throws_ok(pg_temp.suelto('s-4'), 'P0001', 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.', 'SEC no registra un ahorro suelto');
select pg_temp.como(5);
select throws_ok(pg_temp.suelto('s-5'), 'P0001', 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.', 'VEN no registra un ahorro suelto');
select pg_temp.como(2);
select throws_like($$select public.registrar_ingreso('i-1', '{"concepto":"AHORRO","importe":10,"pagador":"X","glosa":"Ahorro"}')$$, '%no se cobra aquí%', 'no entra como otro ingreso');
select throws_like($$select public.registrar_movimiento_banco('b-1', '{"banco":"BCO","concepto":"AHORRO","importe":10,"referencia":"Extracto","depositante":"X"}')$$,
  '%se cobra en ventanilla%', 'no entra como abono del banco');
select throws_ok(format($$select public.registrar_contingencia('2027-06-15', 'a2340000-0000-0000-0000-000000000002', '7', 'registrar_ahorro',
  jsonb_build_object('p_clave', gen_random_uuid(), 'p_datos', jsonb_build_object('persona_id', %L, 'importe', 10, 'moneda', 'BOB')))$$, (select v from ids where k = 'juan')),
  'P0001', 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.', 'ni con un recibo del talonario');
select is(pg_temp.operaciones(), 0::bigint, 'ningún intento dejó un recibo');

-- ============================================================ con la hoja, dos recibos
select pg_temp.como(3);
create temp table cobro as select public.cobrar_hojas('a2340000-1111-0000-0000-000000000001', (select v from ids where k = 'v1'), array(select lunes from sem), 10, 100) as r;
select is((select string_agg(x ->> 'serie', ',' order by x ->> 'serie') from cobro, jsonb_array_elements(r -> 'recibos') x), 'AH,HR', 'la auxiliar cobra hoja y ahorro: dos recibos, cada uno con su serie');
reset role;
select is((select string_agg(k.codigo, ',' order by o.serie) from app.operacion o join app.caja k on k.id = o.caja_id where o.org_id = 'a2340000-0000-0000-0000-0000000000f0'), 'AHO,ING', 'cada uno en su caja');

-- ============================================================ lo anterior a la regla sigue igual
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select pg_temp.como(2);
set local role authenticated;
create temp table viejo as select public.registrar_ahorro('viejo-1', jsonb_build_object('persona_id', (select v from ids where k = 'juan'), 'importe', 25, 'moneda', 'BOB')) as r;
reset role;
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select false $$;
set local role authenticated;
select is(public.registrar_ahorro('viejo-1', jsonb_build_object('persona_id', (select v from ids where k = 'juan'), 'importe', 25, 'moneda', 'BOB')) ->> 'operacion_id',
  (select r ->> 'operacion_id' from viejo), 'el reintento de uno ya registrado devuelve su recibo');
select is((select count(*) from public.ahorros_de_hoy()), 1::bigint, 'y se sigue viendo');
select is((select count(*) from public.ahorro_movimientos((select v from ids where k = 'juan'))), 2::bigint, 'con el de la hoja, en los movimientos del socio');
select lives_ok(format('select public.imprimir_recibos(array[%L]::uuid[])', (select r ->> 'operacion_id' from viejo)), 'se reimprime');
select lives_ok(format('select public.corregir_ahorro(%L, %L, ''era de otra socia'')', (select r ->> 'operacion_id' from viejo), (select v from ids where k = 'ana')), 'se pasa a otra socia');
select lives_ok(format('select public.anular_recibos(array[%L]::uuid[], ''ahorro mal cargado'')',
  (select operacion_id from public.ahorro_movimientos((select v from ids where k = 'ana')) where not anulado and importe > 0)), 'y se anula');
reset role;
select ok(not has_function_privilege('authenticated', 'app.admite_ahorro_suelto()', 'execute'), 'nadie desde la web puede llamar al interruptor');
select ok(not app.admite_ahorro_suelto(), 'que queda cerrado');

-- ============================================================ recepción cerrada
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-12-08' $$;
select pg_temp.como(2);
set local role authenticated;
select throws_ok(format($$select public.cobrar_hojas(gen_random_uuid(), %L, array[date '2027-12-06'], 10, 100)$$,
  (select v from ids where k = 'v2')), 'P0001', 'La recepción de ahorros cerró el 30/11/2027: cobra la hoja sin ahorro.', 'cerrada la recepción, ya no manda a registrarlo aparte');

select * from finish();
rollback;
