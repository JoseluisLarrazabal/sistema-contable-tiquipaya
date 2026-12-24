-- Subcuentas contables (CTB-11): número fijo por persona y por vehículo, código en los libros y saldos por subcuenta.
begin;
select plan(51);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-02-10', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'), ('a0000000-0000-0000-0000-00000000000e', 'ven-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000f', 'sec-a@test.local'), ('a0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select (o || '-0000-0000-0000-000000000001')::uuid, ('a0000000-0000-0000-0000-00000000000' || u)::uuid, r::app.rol
from (values ('aaaaaaaa', 'a', 'ADM'), ('aaaaaaaa', 'c', 'CON'), ('aaaaaaaa', 'd', 'AUX'), ('aaaaaaaa', 'e', 'VEN'), ('aaaaaaaa', 'f', 'SEC'), ('bbbbbbbb', 'b', 'ADM')) x (o, u, r);
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('a');
select public.abrir_gestion(y) from generate_series(2026, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false), ('12', 'Cuentas por cobrar socios', 'deudora', 'activo', true, true),
  ('13', 'Otras por cobrar, sin la casilla', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('22', 'Proveedores', 'acreedora', 'pasivo', true, true), ('5', 'Gastos', 'deudora', 'gasto', false, false), ('51', 'Gasto', 'deudora', 'gasto', true, false), ('21', 'Garantías recibidas', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = pg_temp.org();
create function pg_temp.cta(p text) returns uuid language sql as $$ select id from app.cuenta where org_id = pg_temp.org() and codigo = p $$;
select public.guardar_centro_costo('ADM', 'Administración', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'IN', 'RC']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.marcar_cuenta_deuda('12', 'cobrar'), public.marcar_cuenta_deuda('13', 'cobrar'), public.marcar_cuenta_deuda('22', 'pagar');
select public.guardar_concepto('GARANTIA', 'Garantía', 'ingreso_libre', 'IN', null, true, true);
select public.guardar_concepto('COBRO', 'Cobro de deudas', 'cobro_cxc', 'RC', null, true, true);
select public.fijar_uso_concepto('deuda_entrada', 'COBRO');
select public.guardar_regla('GARANTIA', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('COBRO', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');

-- ============================================================ el número
insert into ids select 'ana', public.guardar_persona(null, 'S-900', 'Ana Peña Ficticia', '1234567', 'natural');
insert into ids select 'luis', public.guardar_persona(null, null, 'Luis Rojas Ficticio', '7654321', 'natural');
insert into ids select 'a1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1234ABC', pg_temp.v('ana'), '2020-01-01');
insert into ids select 'a2', public.registrar_vehiculo('V2', 'hoja_ruta', null, '5678DEF', pg_temp.v('ana'), '2020-01-01');
insert into ids select 'l1', public.registrar_vehiculo('V3', 'hoja_ruta', null, '9012GHI', pg_temp.v('luis'), '2020-01-01');
select is((select string_agg(nombre || ' ' || subcuenta, ', ' order by subcuenta) from app.persona where org_id = pg_temp.org()), 'Ana Peña Ficticia 1, Luis Rojas Ficticio 2', 'cada persona recibe el siguiente número, tenga el código que tenga');
select is((select string_agg(codigo || ' ' || subcuenta, ', ' order by subcuenta) from app.vehiculo where org_id = pg_temp.org()), 'V1 1, V2 2, V3 3', 'y cada vehículo');
select pg_temp.como('b');
select lives_ok($$select public.guardar_persona(null, null, 'Otra Organización', '111', 'natural')$$, 'otra organización');
select is((select subcuenta from app.persona where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 1, 'empieza de 1 en la suya');
select pg_temp.como('a');
select matches(pg_temp.err(format('update app.persona set subcuenta = 9 where id = %L', pg_temp.v('ana'))), '^P0001: el número de subcuenta no se cambia', 'el número no se cambia');
select matches(pg_temp.err(format('update app.vehiculo set subcuenta = 9 where id = %L', pg_temp.v('a1'))), '^P0001: el número de subcuenta no se cambia', 'el del vehículo tampoco');
select lives_ok(format($$select public.guardar_persona(%L, 'S-901', 'Ana Peña Corregida', '1234567', 'natural')$$, pg_temp.v('ana')), 'corregir el código o el nombre');
select is((select codigo || ' ' || subcuenta from app.persona where id = pg_temp.v('ana')), 'S-901 1', 'no cambia el número');
insert into app.persona (org_id, codigo, nombre, tipo, subcuenta) values (pg_temp.org(), 'S-777', 'Con número puesto', 'natural', 500);
select is((select subcuenta from app.persona where codigo = 'S-777'), 3, 'un número escrito al registrar no vale: lo pone la base');
select is(app.subcuenta('1120103', 7), '1120103-0007', 'código de la persona');
select is(app.subcuenta('1120103', 7, 12), '1120103-0007-0012', 'y de su vehículo');
select is(app.subcuenta('12', 12345, 12345), '12-12345-12345', 'más de cuatro cifras no se cortan');
select is((select subcuenta from public.v_personas where id = pg_temp.v('luis')), 2, 'la ficha de la persona lo muestra');

-- ============================================================ movimientos: enero y febrero
create function pg_temp.deuda(p_k text, p_persona text, p_veh text, p_importe numeric, p_cuenta text default '12', p_tipo text default 'cobrar') returns void language plpgsql as $$
begin
  insert into ids select p_k, (public.crear_obligacion_sin_efectivo(p_k, jsonb_build_object('tipo', p_tipo, 'persona_id', pg_temp.v(p_persona), 'vehiculo_id', pg_temp.v(p_veh),
    'cuenta', p_cuenta, 'moneda', 'BOB', 'contrapartida', jsonb_build_object('cuenta', case p_tipo when 'cobrar' then '41' else '51' end, 'fondo', 'ADM'), 'importe', p_importe, 'descripcion', 'Deuda ' || p_k, 'respaldo', 'Acta 1')) ->> 'obligacion_id')::uuid;
end $$;
select pg_temp.como('c');
select set_config('test.hoy', '2027-01-20', true);
select pg_temp.deuda('d1', 'ana', 'a1', 100);
select pg_temp.deuda('d2', 'ana', 'a2', 40);
select pg_temp.deuda('d3', 'ana', null, 5);
select pg_temp.deuda('d4', 'luis', 'l1', 70);
select pg_temp.flush();
select set_config('test.hoy', '2027-02-10', true);
select public.cobrar_pagar_obligacion('p1', jsonb_build_object('obligacion_id', pg_temp.v('d1'), 'caja', 'ING', 'importe', 30));
select public.cobrar_pagar_obligacion('p2', jsonb_build_object('obligacion_id', pg_temp.v('d4'), 'caja', 'ING', 'importe', 70));
select pg_temp.flush();

create function pg_temp.s(p_desde date, p_hasta date, p_cuenta text default '12') returns jsonb language sql as $$ select public.libro_subcuentas(pg_temp.cta(p_cuenta), p_desde, p_hasta) $$;
create function pg_temp.txt(p jsonb) returns text language sql as $$
  select string_agg(concat_ws(' ', x ->> 'subcuenta', (x ->> 'saldo_anterior')::numeric::int, (x ->> 'debe')::numeric::int, (x ->> 'haber')::numeric::int, (x ->> 'saldo_final')::numeric::int), ' | ' order by o) from jsonb_array_elements(p) with ordinality t (x, o) $$;
create temp table f as select pg_temp.s('2027-02-01', '2027-02-10') r;

-- ============================================================ saldos por subcuenta
select is((select pg_temp.txt(r -> 'personas') from f), '12-0001 145 0 30 115 | 12-0002 70 0 70 0', 'por propietario: anterior, Debe, Haber y saldo');
select is((select pg_temp.txt(r #> '{personas,0,vehiculos}') from f), '12-0001-0000 5 0 0 5 | 12-0001-0001 100 0 30 70 | 12-0001-0002 40 0 0 40', 'y por cada vehículo suyo, con lo que no es de ninguno');
select is((select r #>> '{personas,0,vehiculos,1,placa}' from f), '1234ABC', 'con su placa');
select is((select concat_ws(' ', r #>> '{total,subcuentas}', r #>> '{total,saldo_anterior}', r #>> '{total,debe}', r #>> '{total,haber}', r #>> '{total,saldo_final}') from f), '2 215.00 0.00 100.00 115.00', 'el total');
select is((select concat_ws(' ', r #>> '{total,saldo_anterior}', r #>> '{total,haber}', r #>> '{total,saldo_final}') from f),
  (select concat_ws(' ', m ->> 'saldo_anterior', m #>> '{total,haber}', m ->> 'saldo_final') from public.libro_mayor(pg_temp.cta('12'), '2027-02-01', '2027-02-10') m), 'es el del Mayor de la cuenta');
select is((select count(*)::int from f, jsonb_array_elements(r -> 'personas') p
           where (p ->> 'saldo_final')::numeric <> (public.libro_mayor(pg_temp.cta('12'), '2027-02-01', '2027-02-10', p_persona => (p ->> 'id')::uuid) ->> 'saldo_final')::numeric), 0, 'cada persona tiene en su Mayor el mismo saldo');
select is((select count(*)::int from f, jsonb_array_elements(r #> '{personas,0,vehiculos}') v where (v ->> 'saldo_final')::numeric <> (public.libro_mayor(pg_temp.cta('12'), '2027-02-01', '2027-02-10', p_persona => pg_temp.v('ana'), p_vehiculo => (v ->> 'id')::uuid) ->> 'saldo_final')::numeric), 0, 'y cada vehículo, también lo que no es de ninguno');
select is(pg_temp.txt(pg_temp.s('2027-01-01', '2027-01-19') -> 'personas'), null, 'antes del primer movimiento, ninguna');
select set_config('test.hoy', '2027-03-05', true);
select is(pg_temp.txt(pg_temp.s('2027-03-01', '2027-03-05') -> 'personas'), '12-0001 115 0 0 115', 'la que quedó en cero deja de salir; la que debe sigue aunque no se mueva');

-- ============================================================ garantías: la subcuenta es la persona, aunque el recibo lleve placa
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'g1', 'sentido', 'entrada', 'caja', 'ING', 'persona_id', pg_temp.v('luis'), 'vehiculo_id', pg_temp.v('l1'), 'lineas', '[{"concepto":"GARANTIA","importe":500}]'::jsonb));
select pg_temp.flush();
create temp table g as select pg_temp.s('2027-03-01', '2027-03-05', '21') r;
select is((select pg_temp.txt(r -> 'personas') from g), '21-0002 0 0 500 500', 'saldo acreedor en positivo, según la cuenta');
select is((select r #> '{personas,0,vehiculos}' from g), null, 'sin detalle por vehículo');

-- ============================================================ el código en los libros
select is(public.libro_mayor(pg_temp.cta('12'), '2027-02-01', '2027-02-10', p_persona => pg_temp.v('ana')) ->> 'subcuenta', '12-0001', 'el Mayor de una persona lleva su código');
select is(public.libro_mayor(pg_temp.cta('12'), '2027-02-01', '2027-02-10', p_persona => pg_temp.v('ana'), p_vehiculo => pg_temp.v('a1')) ->> 'subcuenta', '12-0001-0001', 'y el de su vehículo');
select is(public.libro_mayor(pg_temp.cta('12'), '2027-02-01', '2027-02-10') #>> '{movimientos,0,subcuenta}', '12-0001-0001', 'cada movimiento dice de qué subcuenta es');
select is(public.libro_mayor(pg_temp.cta('21'), '2027-03-01', '2027-03-05') #>> '{movimientos,0,subcuenta}', '21-0002', 'en garantías, la persona');
select is(public.libro_mayor(pg_temp.cta('41'), '2027-01-01', '2027-03-05') #> '{movimientos,0,subcuenta}', 'null'::jsonb, 'una cuenta que no lleva subcuentas no muestra código');
select is((select string_agg(coalesce(l ->> 'subcuenta', '-'), ' ' order by (l ->> 'n')::int) from jsonb_array_elements(public.libro_diario('2027-03-05', '2027-03-05') #> '{asientos,0,lineas}') l), '- 21-0002', 'el Diario, solo en la línea que la lleva');
select is((select string_agg(coalesce(l ->> 'subcuenta', '-'), ' ' order by (l ->> 'n')::int) from app.asiento a join app.operacion o on o.id = a.operacion_id and o.serie = 'IN',
           jsonb_array_elements(public.asiento_ficha(a.id) -> 'lineas') l where a.org_id = pg_temp.org()), '- 21-0002', 'la ficha del asiento, igual');

-- ============================================================ el mismo código en todas las pantallas
create temp table dia as select l from jsonb_array_elements(public.libro_diario('2027-01-20', '2027-02-10') -> 'asientos') a, jsonb_array_elements(a -> 'lineas') l where l ->> 'codigo' = '12';
select is((select string_agg((l ->> 'subcuenta') || ' ' || ((l ->> 'debe')::numeric - (l ->> 'haber')::numeric)::int, ' | ' order by l ->> 'subcuenta', (l ->> 'debe')::numeric desc) from dia),
  '12-0001-0000 5 | 12-0001-0001 100 | 12-0001-0001 -30 | 12-0001-0002 40 | 12-0002-0003 70 | 12-0002-0003 -70', 'en el Diario, la deuda lleva el código del vehículo');
select is((select string_agg((m ->> 'subcuenta') || ' ' || ((m ->> 'debe')::numeric - (m ->> 'haber')::numeric)::int, ' | ' order by m ->> 'subcuenta', (m ->> 'debe')::numeric desc)
           from jsonb_array_elements(public.libro_mayor(pg_temp.cta('12'), '2027-01-20', '2027-02-10') -> 'movimientos') m),
  (select string_agg((l ->> 'subcuenta') || ' ' || ((l ->> 'debe')::numeric - (l ->> 'haber')::numeric)::int, ' | ' order by l ->> 'subcuenta', (l ->> 'debe')::numeric desc) from dia), 'en el Mayor, los mismos');
select is((select string_agg(l ->> 'subcuenta', ' ' order by l ->> 'subcuenta') from app.asiento a, jsonb_array_elements(public.asiento_ficha(a.id) -> 'lineas') l
           where a.org_id = pg_temp.org() and l ->> 'codigo' = '12'), '12-0001-0000 12-0001-0001 12-0001-0001 12-0001-0002 12-0002-0003 12-0002-0003', 'y en la ficha del asiento');
create function pg_temp.my(p_cuenta text, p_persona text, p_veh uuid) returns jsonb language sql as $$
  select public.libro_mayor(pg_temp.cta(p_cuenta), '2027-02-01', '2027-03-05', p_persona => pg_temp.v(p_persona), p_vehiculo => p_veh) $$;
select is((select concat_ws(' ', r ->> 'subcuenta', r ->> 'saldo_final', r ->> 'sin_placa') from pg_temp.my('12', 'ana', '00000000-0000-0000-0000-000000000000') r), '12-0001-0000 5.00 true', 'lo que no es de ningún vehículo tiene su Mayor');
select is(pg_temp.my('12', 'ana', null) -> 'sin_vehiculo', 'true'::jsonb, 'y se ofrece para elegir');
select is(pg_temp.my('12', 'luis', pg_temp.v('a1')) ->> 'subcuenta', null, 'una persona con el vehículo de otra no es una subcuenta: sin código');
select is(pg_temp.my('21', 'luis', pg_temp.v('l1')) ->> 'subcuenta', null, 'garantías por placa: es parte de la subcuenta, no lleva su código');

-- ============================================================ deuda trasladada, por pagar y cuenta sin la casilla
select public.reclasificar_obligacion('t1', jsonb_build_object('obligacion_id', pg_temp.v('d2'), 'persona_id', pg_temp.v('luis'), 'cuenta', '12', 'motivo', 'Era de Luis', 'respaldo', 'Acta 2'));
select pg_temp.deuda('d5', 'ana', 'a1', 15, '13');
select pg_temp.deuda('d6', 'luis', null, 60, '22', 'pagar');
select pg_temp.flush();
select is(pg_temp.txt(pg_temp.s('2027-03-05', '2027-03-05') -> 'personas'), '12-0001 115 0 40 75 | 12-0002 0 40 0 40', 'el traslado sale de una persona y entra en la otra');
select is(pg_temp.txt(pg_temp.s('2027-03-05', '2027-03-05', '13') -> 'personas'), '13-0001 0 15 0 15', 'una cuenta de deudas lleva subcuentas aunque no tenga la casilla');
select is(public.libro_mayor(pg_temp.cta('13'), '2027-03-05', '2027-03-05') #>> '{movimientos,0,subcuenta}', '13-0001-0001', 'también en su Mayor');
select is((select string_agg(c ->> 'codigo', ' ' order by c ->> 'codigo') from jsonb_array_elements(public.libro_opciones() #> '{planes,0,cuentas}') c where (c ->> 'auxiliar')::boolean), '12 13 21 22', 'y se ofrece en la lista');
select is((select concat(pg_temp.txt(r -> 'personas'), r #> '{personas,0,vehiculos}') from pg_temp.s('2027-03-05', '2027-03-05', '22') r), '22-0002 0 0 60 60', 'por pagar: la subcuenta es la persona');
select pg_temp.como('e');
select lives_ok($$select pg_temp.s('2027-03-01', '2027-03-05')$$, 'el delegado los ve');
select pg_temp.como('f');
select is(left(pg_temp.err($$select pg_temp.s('2027-03-01', '2027-03-05')$$), 5), '42501', 'la secretaria de ahorro, no');
select pg_temp.como('c');

-- ============================================================ rechazos
select matches(pg_temp.err($$select pg_temp.s('2027-03-01', '2027-03-05', '41')$$), '^P0001: la cuenta 41 no lleva subcuentas', 'una cuenta sin subcuentas se rechaza y dice dónde mirar');
select is(left(pg_temp.err($$select pg_temp.s('2027-03-01', '2027-03-05', '1')$$), 5), 'P0001', 'una no imputable también');
select is(left(pg_temp.err($$select public.libro_subcuentas(gen_random_uuid())$$), 5), 'P0002', 'una que no existe');
select pg_temp.como('d');
select is(left(pg_temp.err($$select pg_temp.s('2027-03-01', '2027-03-05')$$), 5), '42501', 'la auxiliar no ve los saldos por subcuenta');
select pg_temp.como('b');
select is(left(pg_temp.err(format('select public.libro_subcuentas(%L)', pg_temp.cta('12'))), 5), 'P0002', 'otra organización no los ve');
select ok(not has_function_privilege('anon', 'public.libro_subcuentas(uuid,date,date,uuid)', 'execute'), 'sin sesión, tampoco');

select * from finish();
rollback;
