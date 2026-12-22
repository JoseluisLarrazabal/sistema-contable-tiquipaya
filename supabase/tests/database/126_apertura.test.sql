begin;
select plan(124);

-- CTB-03: saldos de apertura (docs/plan-apertura.md). Todo ficticio. Las fechas salen de app.hoy().

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'con2-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e2', 'ven-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e3', 'fis-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e2', 'VEN'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e3', 'FIS'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.con2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'b0000000-0000-0000-0000-00000000000b');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon, v.activa
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB', true),
  ('11', 'Caja Bs', 'deudora', 'activo', true, false, 'BOB', true),
  ('12', 'Caja ahorro', 'deudora', 'activo', true, false, 'BOB', true),
  ('13', 'Caja USD', 'deudora', 'activo', true, false, 'USD', true),
  ('14', 'Banco Uno', 'deudora', 'activo', true, false, 'BOB', true),
  ('15', 'Por cobrar Bs', 'deudora', 'activo', true, true, 'BOB', true),
  ('16', 'Por cobrar USD', 'deudora', 'activo', true, true, 'USD', true),
  ('17', 'Equipos', 'deudora', 'activo', true, false, 'BOB', true),
  ('18', 'Anticipos USD', 'deudora', 'activo', true, false, 'USD', true),
  ('19', 'Mercadería', 'deudora', 'activo', true, false, 'BOB', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB', true),
  ('21', 'Proveedores', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('22', 'Ahorros por devolver', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('23', 'Impuestos por pagar', 'acreedora', 'pasivo', true, false, 'BOB', true),
  ('24', 'Sueldos por pagar', 'acreedora', 'pasivo', true, true, 'BOB', true),
  ('25', 'Cuenta vieja', 'acreedora', 'pasivo', true, false, 'BOB', false),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false, 'BOB', true),
  ('31', 'Patrimonio de apertura', 'acreedora', 'patrimonio', true, false, 'BOB', true),
  ('32', 'Reservas', 'acreedora', 'patrimonio', true, false, 'BOB', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB', true),
  ('41', 'Otros ingresos', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB', true),
  ('51', 'Gasto menor', 'deudora', 'gasto', true, false, 'BOB', true)) v (codigo, nombre, nat, clase, imp, aux, mon, activa);
update app.cuenta set rubro_eeff = 'Inventarios' where codigo = '19';

select public.guardar_centro_costo('ADM', 'Administración', '2025-01-01');
select public.guardar_tipo_cambio(pg_temp.hoy(), 7, 'BCB', 'comunicado de prueba');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'RC', 'CB']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.marcar_cuenta_deuda('15', 'cobrar');
select public.marcar_cuenta_deuda('16', 'cobrar');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('AHORRO', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.guardar_regla('DEUDAE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('EGR', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Quispe', '7654321', 'natural');

create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; perform pg_temp.flush(); return 'ok'; exception when others then return sqlerrm; end $$;

-- Una fila del archivo: tipo, codigo, persona, debe, haber y el resto.
create function pg_temp.f(p_tipo text, p_codigo text, p_persona text, p_debe text, p_haber text, p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('tipo', p_tipo, 'codigo', p_codigo, 'persona', p_persona, 'debe', p_debe, 'haber', p_haber)) || p_mas $$;
-- La carga: las filas se numeran como en la hoja (la 1 es el encabezado).
create function pg_temp.d(p_filas jsonb, p_puente text default '31', p_fecha date default null) returns jsonb language sql as $$
  select jsonb_build_object('fecha', coalesce(p_fecha, pg_temp.hoy()), 'puente', p_puente,
    'filas', (select coalesce(jsonb_agg(x.value || jsonb_build_object('fila', x.ordinality + 1) order by x.ordinality), '[]')
              from jsonb_array_elements(p_filas) with ordinality x)) $$;
-- El primer mensaje de revisar una sola fila.
create function pg_temp.msg(p_fila jsonb) returns text language sql as $$
  select coalesce(public.revisar_apertura(pg_temp.d(jsonb_build_array(p_fila))) -> 'errores' -> 0 ->> 'mensaje', 'ok') $$;
-- Mensajes de toda la carga (fila null).
create function pg_temp.general(p_datos jsonb) returns text language sql as $$
  select coalesce(string_agg(e ->> 'mensaje', ' | '), 'ok') from jsonb_array_elements(public.revisar_apertura(p_datos) -> 'errores') e
  where e -> 'fila' = 'null'::jsonb $$;

create temp table r (k text primary key, j jsonb);
grant all on r to authenticated;
-- Registrar como la RPC real: los triggers diferidos se fuerzan como en el COMMIT.
create function pg_temp.reg(p_k text, p_datos jsonb) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_apertura(p_k, p_datos);
  perform pg_temp.flush();
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return v;
end $$;
create function pg_temp.id(p_k text) returns uuid language sql as $$ select (j ->> 'id')::uuid from r where k = p_k $$;
create function pg_temp.anular(p_k text) returns text language sql as $$
  select pg_temp.err(format($q$select public.anular_apertura(%L, 'error de carga')$q$, pg_temp.id(p_k))) $$;

create function pg_temp.mayor(p_cuenta text) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_cuenta $$;
create function pg_temp.caja(p text) returns numeric language sql security definer as $$
  select app.caja_saldo(k.org_id, k.id) from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = p $$;
-- Auxiliares = mayor: cada caja (en dólares, por importe_me) y cada deuda contra su cuenta. Vacío = todo cuadra.
create function pg_temp.cuadre() returns text language sql security definer as $$
  select concat_ws('; ',
    (select string_agg(k.codigo || ': caja ' || app.caja_saldo(k.org_id, k.id) || ' mayor ' || s.m, '; ' order by k.codigo)
     from app.caja k cross join lateral (
       select coalesce(sum(case when k.moneda = 'USD' then l.importe_me * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0) as m
       from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
       where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) s
     where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and app.caja_saldo(k.org_id, k.id) <> s.m),
    (select string_agg(cd.cuenta_codigo || ': deudas <> mayor', '; ') from app.cuenta_deuda cd
     where cd.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
       and abs(pg_temp.mayor(cd.cuenta_codigo)) <> (select coalesce(sum(s.bs), 0) from app.obligacion d
            cross join lateral app.obligacion_saldo(d.org_id, d.id) s where d.org_id = cd.org_id and d.cuenta_codigo = cd.cuenta_codigo))) $$;
create function pg_temp.cuantos() returns text language sql security definer as $$
  select concat_ws('/', (select count(*) from app.apertura), (select count(*) from app.operacion), (select count(*) from app.asiento),
                   (select count(*) from app.obligacion), (select count(*) from app.concepto where serie = 'AP')) $$;

-- ============================================================ permisos
select ok(not has_function_privilege('anon', 'public.registrar_apertura(text, jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.revisar_apertura(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.anular_apertura(uuid, text)', 'execute')
  and not has_function_privilege('anon', 'public.apertura_estado()', 'execute')
  and not has_function_privilege('anon', 'public.apertura_por_clave(text)', 'execute'), 'las RPC no son de anon');
select ok(not has_table_privilege('authenticated', 'app.apertura', 'insert') and not has_table_privilege('authenticated', 'app.apertura_anulacion', 'insert')
  and not has_function_privilege('authenticated', 'app.apertura_validar(uuid, jsonb)', 'execute'), 'sin escritura directa ni funciones internas');
select pg_temp.aux();
select throws_ok($$select public.revisar_apertura(pg_temp.d('[]'))$$, '42501', null, 'AUX no revisa');
select throws_ok($$select public.registrar_apertura('x', pg_temp.d('[]'))$$, '42501', null, 'AUX no registra');
select throws_ok($$select public.apertura_estado()$$, '42501', null, 'AUX no lee las cargas');
select throws_ok($$select public.anular_apertura(gen_random_uuid(), 'error de carga')$$, '42501', null, 'AUX no anula');
select throws_ok($$select public.apertura_por_clave('x')$$, '42501', null, 'AUX no consulta por clave');

-- ============================================================ errores de fila
select pg_temp.con();
select matches(pg_temp.msg(pg_temp.f('banco', '14', null, '10', null)), 'el tipo «banco» no existe', 'tipo desconocido');
select matches(pg_temp.msg(pg_temp.f('caja', 'ZZ', null, '10', null)), 'no existe la caja o banco «ZZ» \(hay: BN1, ING, IUS\)', 'caja inexistente');
select matches(pg_temp.msg(pg_temp.f('caja', 'AHO', null, '10', null)), 'usa filas «ahorro»', 'la caja de ahorro no es una fila caja');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, null, '10')), 'va en «debe»', 'caja en el haber');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', 'S-001', '10', null)), 'no lleva persona', 'caja con persona');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, null, null)), 'falta el importe', 'caja sin importe');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '0', null)), 'falta el importe', 'cero es sin importe');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '-10', null)), 'importe no válido', 'negativo');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '10.005', null)), 'importe no válido', 'tres decimales');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '10', '10')), 'no los dos', 'debe y haber');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '10', null, '{"vencimiento":"2027-01-01"}')), 'solo va en las filas «deuda»', 'vencimiento fuera de deuda');
select matches(pg_temp.msg(pg_temp.f('ahorro', '22', 'S-001', null, '10')), '«codigo» va vacía', 'ahorro con código');
select matches(pg_temp.msg(pg_temp.f('ahorro', null, null, null, '10')), 'falta el código del socio', 'ahorro sin socio');
select matches(pg_temp.msg(pg_temp.f('ahorro', null, 'S-999', null, '10')), 'no hay ninguna persona con el código «S-999»', 'socio inexistente');
select matches(pg_temp.msg(pg_temp.f('ahorro', null, 'S-001', '10', null)), 'va en «haber»', 'ahorro en el debe');
select matches(pg_temp.msg(pg_temp.f('ahorro', null, 'S-001', null, null, '{"dolares":"5"}')), 'falta la caja de ahorro en dólares', 'sin caja de ahorro en dólares');
select matches(pg_temp.msg(pg_temp.f('deuda', '17', 'S-001', '10', null)), 'no es una cuenta de deudas', 'deuda en una cuenta común');
select matches(pg_temp.msg(pg_temp.f('deuda', '15', 'S-001', null, '10')), 'es por cobrar: el importe va en «debe»', 'por cobrar en el haber');
select matches(pg_temp.msg(pg_temp.f('deuda', '21', 'S-001', '10', null)), 'es por pagar: el importe va en «haber»', 'por pagar en el debe');
select matches(pg_temp.msg(pg_temp.f('deuda', '15', null, '10', null)), 'falta el código de la persona', 'deuda sin persona');
select matches(pg_temp.msg(pg_temp.f('deuda', '15', 'S-001', '10', null, '{"vencimiento":"31/12/2027"}')), 'no es una fecha', 'vencimiento ilegible');
select matches(pg_temp.msg(pg_temp.f('cuenta', '99', null, '10', null)), 'no está en el plan vigente', 'cuenta inexistente');
select matches(pg_temp.msg(pg_temp.f('cuenta', '31', null, null, '10')), 'la cuenta puente no se carga', 'la puente');
select matches(pg_temp.msg(pg_temp.f('cuenta', '11', null, '10', null)), 'usa una fila «caja»', 'cuenta de caja');
select matches(pg_temp.msg(pg_temp.f('cuenta', '14', null, '10', null)), 'usa una fila «caja»', 'cuenta de banco');
select matches(pg_temp.msg(pg_temp.f('cuenta', '15', 'S-001', '10', null)), 'usa una fila «deuda»', 'cuenta de deudas');
select matches(pg_temp.msg(pg_temp.f('cuenta', '22', 'S-001', null, '10')), 'usa una fila «ahorro»', 'cuenta del ahorro');
select matches(pg_temp.msg(pg_temp.f('cuenta', '19', null, '10', null)), 'es de inventario', 'inventario');
select matches(pg_temp.msg(pg_temp.f('cuenta', '41', null, null, '10')), 'es de ingreso', 'ingreso');
select matches(pg_temp.msg(pg_temp.f('cuenta', '51', null, '10', null)), 'es de gasto', 'gasto');
select matches(pg_temp.msg(pg_temp.f('cuenta', '1', null, '10', null)), 'no recibe saldos|usa una fila', 'no imputable');
select matches(pg_temp.msg(pg_temp.f('cuenta', '25', null, null, '10')), 'no recibe saldos', 'inactiva');
select matches(pg_temp.msg(pg_temp.f('cuenta', '24', null, null, '10')), 'lleva el saldo por persona', 'falta la persona');
select matches(pg_temp.msg(pg_temp.f('cuenta', '17', 'S-001', '10', null)), 'no lleva persona', 'sobra la persona');
select matches(pg_temp.msg(pg_temp.f('cuenta', '17', null, null, null)), 'falta el importe en «debe» o en «haber»', 'cuenta sin importe');
select matches(pg_temp.msg(pg_temp.f('cuenta', '17', null, '10', null, '{"dolares":"5"}')), 'deja vacía la columna «dolares»', 'dólares en cuenta en bolivianos');
select matches(pg_temp.msg(pg_temp.f('cuenta', '18', null, '70', null)), 'llena la columna «dolares»', 'cuenta en dólares sin dólares');
select matches(pg_temp.msg(pg_temp.f('cuenta', '18', null, '71', null, '{"dolares":"10"}')), 'no coinciden con 10.* dólares a 7.*son 70', 'bolivianos que no coinciden');
select is(pg_temp.msg(pg_temp.f('cuenta', '18', null, '70', null, '{"dolares":"10"}')), 'ok', 'bolivianos que coinciden');

select is(public.revisar_apertura(pg_temp.d(jsonb_build_array(
    pg_temp.f('caja', 'ING', null, '10', null), pg_temp.f('caja', 'ZZ', null, '10', null), pg_temp.f('caja', 'ing', null, '5', null),
    pg_temp.f('cuenta', '99', null, '1', null)))) -> 'errores' @> '[{"fila":3},{"fila":4},{"fila":5}]', true, 'todos los errores, por número de fila');
select matches((public.revisar_apertura(pg_temp.d(jsonb_build_array(pg_temp.f('caja', 'ING', null, '10', null), pg_temp.f('caja', 'ing', null, '5', null))))
  -> 'errores' -> 0 ->> 'mensaje'), 'repite lo de la fila 2', 'fila repetida');

-- errores de toda la carga
select matches(pg_temp.general(pg_temp.d('[]')), 'una carga admite de 1 a', 'archivo vacío');
select matches(pg_temp.general(pg_temp.d((select jsonb_agg(pg_temp.f('cuenta', '17', null, '1', null)) from generate_series(1, 501)))), 'trae 501 filas: una carga admite de 1 a 500', 'tope de filas');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"1"}]', '32', pg_temp.hoy() + 1)), 'no puede ser futura', 'fecha futura');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"1"}]', '31', '2024-06-01')), 'No hay un plan de cuentas activo', 'sin plan');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"1"}]', '17')), 'Elige la cuenta puente', 'la puente es de patrimonio');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"1"}]', '')), 'Elige la cuenta puente', 'sin puente');

-- ============================================================ todo o nada
create temp table antes as select pg_temp.cuantos() c;
select is(jsonb_array_length(pg_temp.reg('malo', pg_temp.d(jsonb_build_array(
    pg_temp.f('caja', 'ING', null, '1000', null), pg_temp.f('deuda', '15', 'S-001', '200', null), pg_temp.f('ahorro', null, 'S-999', null, '5')))) -> 'errores'),
  1, 'registrar con un error devuelve los errores');
select is(pg_temp.cuantos(), (select c from antes), 'y no escribe nada');

-- ============================================================ archivo completo: la puente queda en cero
create function pg_temp.completo() returns jsonb language sql as $$
  select pg_temp.d(jsonb_build_array(
    pg_temp.f('caja', 'ING', null, '1000', null),
    pg_temp.f('caja', 'BN1', null, '5000', null),
    pg_temp.f('caja', 'IUS', null, null, null, '{"dolares":"100"}'),
    pg_temp.f('ahorro', null, 'S-001', null, '300'),
    pg_temp.f('deuda', '15', 'S-001', '200', null, jsonb_build_object('vencimiento', pg_temp.hoy() + 100, 'detalle', 'préstamo de prueba')),
    pg_temp.f('deuda', '16', 'S-001', null, null, '{"dolares":"50"}'),
    pg_temp.f('deuda', '21', 'S-002', null, '150'),
    pg_temp.f('cuenta', '17', null, '4000', null),
    pg_temp.f('cuenta', '18', null, null, null, '{"dolares":"10"}'),
    pg_temp.f('cuenta', '32', null, null, '11170'))) $$;
select is((select jsonb_build_object('errores', x -> 'errores', 'debe', (x ->> 'debe')::numeric, 'haber', (x ->> 'haber')::numeric,
    'queda', (x ->> 'queda')::numeric, 'filas', x -> 'filas') from public.revisar_apertura(pg_temp.completo()) x),
  '{"errores": [], "debe": 11620, "haber": 11620, "queda": 0, "filas": 10}'::jsonb, 'revisar da los totales');
select is(pg_temp.cuantos(), (select c from antes), 'revisar no escribe');
select is((public.revisar_apertura(pg_temp.d('[{"tipo":"cuenta","codigo":"17","debe":"90"}]')) ->> 'queda')::numeric, 90::numeric,
  'revisar dice lo que quedaría por cuadrar, con su signo');
select lives_ok($$select pg_temp.reg('uno', pg_temp.completo())$$, 'se registra la carga completa');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor');
select is(array[pg_temp.caja('ING'), pg_temp.caja('BN1'), pg_temp.caja('IUS'), pg_temp.caja('AHO')], array[1000, 5000, 100, 300]::numeric[], 'saldos de caja, banco y ahorro');
select is(array[pg_temp.mayor('31'), pg_temp.mayor('22'), pg_temp.mayor('13')], array[0, -300, 700]::numeric[], 'la puente en cero; ahorro por pagar; dólares en Bs');
select is((select saldo from public.ahorro_de_persona((select v from ids where k = 'juan'))), 300::numeric, 'el ahorro del socio');
select is((select string_agg(codigo || ' ' || importe || ' ' || moneda, ', ' order by codigo) from app.obligacion),
  'CXC-001 200.00 BOB, CXC-002 50.00 USD, CXP-001 150.00 BOB', 'una deuda por fila');
select is((select count(*)::int from app.asiento where tipo = 'apertura'), 1, 'un solo asiento de apertura para cuentas y deudas');
select is((select count(*)::int from app.operacion where serie = 'AP' and origen = 'apertura'), 4, 'una operación por caja y ahorro');
select is((select coalesce(sum(ultimo), 0)::int from app.serie where codigo in ('HR', 'AH', 'EG', 'RC', 'CB')), 0, 'no gasta números de recibo');
select is((select count(*)::int from public.v_ahorros), 0, 'no sale en los ahorros de ventanilla');
select is((select count(*)::int from app.concepto where serie = 'AP' and not activo), 2, 'conceptos propios, inactivos');
select is((select (x ->> 'queda')::numeric from public.apertura_estado() x), 0::numeric, 'queda por cuadrar 0');

-- El delegado y la fiscalización ven las cargas (por la función y por RLS) y no registran.
grant execute on function pg_temp.como(text) to authenticated;
set local role authenticated;
select pg_temp.como('a0000000-0000-0000-0000-0000000000e2');
select is((select count(*)::int from app.apertura), 1, 'VEN lee la carga');
select throws_ok($$select public.registrar_apertura('v', '{}')$$, '42501', null, 'VEN no registra');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e3');
select is((select jsonb_array_length(public.apertura_estado() -> 'cargas')), 1, 'FIS ve las cargas');
select is((select count(*)::int from app.apertura), 1, 'y la lee por RLS');
reset role;
select pg_temp.con();

-- ============================================================ clave de reintento
select is(pg_temp.reg('uno', pg_temp.completo()) ->> 'id', pg_temp.id('uno')::text, 'repetir la clave devuelve la misma carga');
select is(pg_temp.id('uno')::text, public.apertura_por_clave('uno') ->> 'id', 'por clave');
select is((select count(*)::int from app.apertura), 1, 'sin duplicar');
select throws_ok($$select public.registrar_apertura('uno', pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]'))$$,
  'P0001', 'La clave uno ya se usó con otros datos.', 'misma clave, otros datos');
select pg_temp.con2();
select throws_ok($$select public.registrar_apertura('uno', pg_temp.completo())$$, 'P0001', 'La clave uno ya se usó con otros datos.', 'otra persona, misma clave');
select is(public.apertura_por_clave('uno'), null, 'la clave es de quien la usó');
select pg_temp.con();

-- ============================================================ por partes
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '1', null)), 'ya está en la carga del', 'la caja ya cargada');
select matches(pg_temp.msg(pg_temp.f('cuenta', '17', null, '1', null)), 'ya está en la carga del', 'la cuenta ya cargada');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]', '32')), 'La cuenta puente es la 31', 'la primera carga fija la puente');
select lives_ok($$select pg_temp.reg('dos', pg_temp.d(jsonb_build_array(pg_temp.f('ahorro', null, 'S-002', null, '80'), pg_temp.f('cuenta', '23', null, null, '100'),
  pg_temp.f('cuenta', '24', 'S-002', null, '40'))))$$, 'segunda parte');
select is((select (x ->> 'queda')::numeric from public.apertura_estado() x), -140::numeric, 'queda por cuadrar: lo que falta en la puente');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor tras la segunda');

-- ============================================================ conceptos y anulación por otras vías
select matches(pg_temp.err($$select public.guardar_concepto('AP-SALDO', 'Otro', 'aporte_patrimonial', 'AP', null, false, true)$$), 'saldos de apertura', 'el concepto no se cambia');
select matches(pg_temp.err($$select public.guardar_concepto('MIO', 'Mío', 'ingreso_libre', 'AP', null, false, true)$$), 'concepto_apertura', 'la serie AP es reservada');
-- Las dos restricciones, sin pasar por las RPC (org B no tiene conceptos).
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, activo) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'MIO', 'Mío', 'aporte_patrimonial', 'AP', false)$$), 'concepto_apertura_reservado', 'en la serie AP no entra otro código');
select matches(pg_temp.err($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, activo) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'AP-SALDO', 'Saldo', 'aporte_patrimonial', 'AP', true)$$), 'concepto_apertura_inactivo', 'ni nace activo');
select matches(pg_temp.err($$select public.fijar_uso_concepto('ahorro', 'AP-AHORRO')$$), 'saldos de apertura|ahorro', 'no toma un uso');
select matches(pg_temp.err($$select public.registrar_ingreso('i1', jsonb_build_object('concepto', 'AP-SALDO', 'importe', 10, 'pagador', 'X'))$$),
  '.', 'no se cobra en otros ingresos');
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"t-concepto","sentido":"entrada","caja":"ING","lineas":[{"concepto":"AP-SALDO","importe":5}]}')$$),
  'inactivo', 'ninguna operación usa el concepto');
create function pg_temp.ops(p_k text) returns uuid[] language sql as $$ select array_agg(id) from app.operacion where grupo_id = pg_temp.id(p_k) and revierte_a is null $$;
select matches(pg_temp.err($$select public.anular_recibos((pg_temp.ops('uno'))[1:1], 'error de carga')$$), 'se anula la carga completa', 'no se anula un recibo suelto');
select matches(pg_temp.err($$select public.anular_asiento_obligacion((select asiento_id from app.apertura where id = pg_temp.id('uno')), 'error de carga')$$),
  'no se anula', 'ni su asiento desde las deudas');
select matches(pg_temp.err($$select app.revertir_asiento((select asiento_id from app.apertura where id = pg_temp.id('dos')), pg_temp.hoy(), 'x')$$),
  'se anula la carga completa', 'ni revirtiendo el asiento');

-- ============================================================ anular antes de usar
select matches(pg_temp.err($$select public.anular_apertura(pg_temp.id('dos'), 'mal')$$), 'mínimo 5', 'exige motivo');
select pg_temp.admb();
select matches(pg_temp.anular('dos'), 'Carga no encontrada', 'otra organización no la anula');
select is((select (x -> 'cargas', x ->> 'puente')::text from public.apertura_estado() x), '([],)', 'ni la ve');
select pg_temp.con();
select is(pg_temp.anular('dos'), 'ok', 'se anula la segunda carga');
select is(array[pg_temp.mayor('31'), pg_temp.mayor('23'), pg_temp.mayor('22'), pg_temp.caja('AHO')], array[0, 0, -300, 300]::numeric[], 'vuelve a como estaba');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor tras anular');
select matches(pg_temp.anular('dos'), 'ya está anulada', 'una sola vez');
select is(pg_temp.msg(pg_temp.f('cuenta', '23', null, null, '100')), 'ok', 'lo anulado se puede volver a cargar');

-- ============================================================ anular después de usar
select lives_ok($$select public.cobrar_pagar_obligacion('pago1', jsonb_build_object('obligacion_id', (select id from app.obligacion where codigo = 'CXC-001'),
  'caja', 'ING', 'importe', 50)), pg_temp.flush()$$, 'se cobra parte de una deuda de apertura');
create temp table antes2 as select pg_temp.cuantos() c;
select matches(pg_temp.anular('uno'), 'ya hay pagos de CXC-001 de Juan Pérez', 'con pagos no se anula y dice cuál');
select is(pg_temp.cuantos(), (select c from antes2), 'sin cambios');
select lives_ok($$select public.anular_recibos(array[(select operacion_id from app.obligacion_movimiento where clase = 'aplicacion')], 'pago equivocado'), pg_temp.flush()$$,
  'se anula el pago');
select lives_ok($$select app.registrar_operacion('{"idempotency_key":"t-gasto","sentido":"salida","caja":"ING","lineas":[{"concepto":"EGR","importe":400}]}'), pg_temp.flush()$$, 'sale dinero de la caja');
create temp table antes3 as select pg_temp.cuantos() c;
select matches(pg_temp.anular('uno'), 'saldo insuficiente en la caja ING', 'con dinero ya gastado no se anula');
select is(pg_temp.cuantos(), (select c from antes3), 'sin cambios');
select lives_ok($$select app.anular_operacion((select id from app.operacion where serie = 'EG' and revierte_a is null), pg_temp.hoy(), 'gasto equivocado'), pg_temp.flush()$$,
  'se devuelve el dinero');

-- ============================================================ cierre y periodo
select lives_ok($$select public.precierre_dia('pre', pg_temp.hoy())$$, 'precierre de hoy');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]')), 'está en precierre', 'no entra en un día en precierre');
select matches(pg_temp.anular('uno'), 'está en precierre', 'ni se anula');
select lives_ok($$select public.reabrir_dia('rea', (app.precierre_vigente('aaaaaaaa-0000-0000-0000-000000000001')).id, 'prueba de apertura')$$, 'se reabre');
select public.cambiar_estado_periodo(id, 'en_revision') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01';
select public.cambiar_estado_periodo(id, 'cerrado') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01';
select matches(pg_temp.general(pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]', '31', '2025-03-10')), 'está cerrado', 'mes cerrado');

select is(pg_temp.anular('uno'), 'ok', 'devuelto el dinero y el pago, se anula la carga');
select is(array[pg_temp.caja('ING'), pg_temp.caja('BN1'), pg_temp.caja('IUS'), pg_temp.caja('AHO'), pg_temp.mayor('31'), pg_temp.mayor('15'),
                pg_temp.mayor('16'), pg_temp.mayor('21'), pg_temp.mayor('22')], array[0, 0, 0, 0, 0, 0, 0, 0, 0]::numeric[], 'todo en cero');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor al final');
select is((select (x ->> 'puente') from public.apertura_estado() x), null, 'sin cargas vigentes la puente se vuelve a elegir');
select pg_temp.adm();
select lives_ok($$select pg_temp.reg('tres', pg_temp.completo())$$, 'QUIVO (ADM) la vuelve a cargar');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor tras recargar');

select * from finish();
rollback;
