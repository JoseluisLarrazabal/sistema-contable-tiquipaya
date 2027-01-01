begin;
select plan(218);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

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
  ('10', 'Caja ahorro USD', 'deudora', 'activo', true, false, 'USD', true),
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
select public.guardar_tipo_cambio(pg_temp.hoy() - 1, 6.973, 'BCB', 'comunicado de ayer');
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
select public.guardar_regla('AHORRO', 'salida', null, '2025-01-01',
  '[{"lado":"debe","cuenta":"22","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'HR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_concepto('TRAS', 'Traspaso', 'traspaso', 'CB', null, false, true, true, '{ADM,CON}');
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

select pg_temp.admb();
select public.guardar_persona(null, 'S-999', 'Persona de otra organización', '999', 'natural');
select pg_temp.adm();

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
  v := public.registrar_apertura(p_k, p_datos, public.revisar_apertura(p_datos) ->> 'revision');
  perform pg_temp.flush();
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return v;
end $$;
create function pg_temp.rev(p_datos jsonb) returns text language sql as $$ select public.revisar_apertura(p_datos) ->> 'revision' $$;
-- Registrar con una revisión dada: 'ok' o el primer mensaje.
create function pg_temp.con_rev(p_k text, p_datos jsonb, p_rev text) returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_apertura(p_k, p_datos, p_rev);
  perform pg_temp.flush();
  if v ? 'errores' then return v -> 'errores' -> 0 ->> 'mensaje'; end if;
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return 'ok';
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
select ok(not has_function_privilege('anon', 'public.registrar_apertura(text, jsonb, text)', 'execute')
  and not has_function_privilege('anon', 'public.revisar_apertura(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.anular_apertura(uuid, text)', 'execute')
  and not has_function_privilege('anon', 'public.apertura_estado()', 'execute')
  and not has_function_privilege('anon', 'public.apertura_por_clave(text)', 'execute'), 'las RPC no son de anon');
select ok(not has_table_privilege('authenticated', 'app.apertura', 'insert') and not has_table_privilege('authenticated', 'app.apertura_anulacion', 'insert')
  and not has_function_privilege('authenticated', 'app.apertura_validar(uuid, jsonb)', 'execute'), 'sin escritura directa ni funciones internas');
select pg_temp.aux();
select throws_ok($$select public.revisar_apertura(pg_temp.d('[]'))$$, '42501', null, 'AUX no revisa');
select throws_ok($$select public.registrar_apertura('x', pg_temp.d('[]'), 'x')$$, '42501', null, 'AUX no registra');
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
select matches(pg_temp.general(pg_temp.d((select jsonb_agg(pg_temp.f('cuenta', '17', null, '1', null)) from generate_series(1, 201)))), 'trae 201 filas: una carga admite de 1 a 200', 'tope de filas');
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
select is((select concat_ws(' ', f ->> 'variacion', f ->> 'cuadra', (f ->> 'inicial')::numeric > 0) from public.flujo_efectivo() f), '0 true t', 'el dinero de la apertura es saldo inicial del flujo de efectivo, no una entrada del año');
select is((select concat_ws(' ', f ->> 'otros', f ->> 'inicial' = f ->> 'final') from public.cambios_patrimonio() f), '0 t', 'ni un cambio del patrimonio');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor');
select is(array[pg_temp.caja('ING'), pg_temp.caja('BN1'), pg_temp.caja('IUS'), pg_temp.caja('AHO')], array[1000, 5000, 100, 300]::numeric[], 'saldos de caja, banco y ahorro');
select is(array[pg_temp.mayor('31'), pg_temp.mayor('22'), pg_temp.mayor('13')], array[0, -300, 700]::numeric[], 'la puente en cero; ahorro por pagar; dólares en Bs');
select is((select saldo from public.ahorro_de_persona((select v from ids where k = 'juan'))), 300::numeric, 'el ahorro del socio');
select is((select string_agg(codigo || ' ' || importe || ' ' || moneda, ', ' order by codigo) from app.obligacion),
  'CXC-001 200.00 BOB, CXC-002 50.00 USD, CXP-001 150.00 BOB', 'una deuda por fila');
select is((select count(*) || ' ' || count(x ->> 'comprobante') from jsonb_array_elements(public.libro_diario(p_desde => pg_temp.hoy() - 300, p_hasta => pg_temp.hoy(), p_buscar => 'cxc-002') -> 'asientos') x), '1 0',
  'el Diario encuentra la apertura por el código de una deuda y no le pone el código de ninguna');
select is((select string_agg(m ->> 'comprobante', ',') from app.obligacion d join app.cuenta c on c.org_id = d.org_id and c.codigo = d.cuenta_codigo
  cross join lateral jsonb_array_elements(public.libro_mayor(c.id, pg_temp.hoy() - 300, pg_temp.hoy(), p_persona => d.persona_id) -> 'movimientos') m where d.codigo = 'CXC-002'), 'CXC-002',
  'en el Mayor de una persona sale el código de su deuda, no el de otra');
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
select throws_ok($$select public.registrar_apertura('v', '{}', 'x')$$, '42501', null, 'VEN no registra');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e3');
select is((select jsonb_array_length(public.apertura_estado() -> 'cargas')), 1, 'FIS ve las cargas');
select is((select count(*)::int from app.apertura), 1, 'y la lee por RLS');
reset role;
select pg_temp.con();

-- ============================================================ clave de reintento
select is(pg_temp.reg('uno', pg_temp.completo()) ->> 'id', pg_temp.id('uno')::text, 'repetir la clave devuelve la misma carga');
select is(pg_temp.id('uno')::text, public.apertura_por_clave('uno') ->> 'id', 'por clave');
select is((select count(*)::int from app.apertura), 1, 'sin duplicar');
select throws_ok($$select public.registrar_apertura('uno', pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]'), 'x')$$,
  'P0001', 'La clave uno ya se usó con otros datos.', 'misma clave, otros datos');
select pg_temp.con2();
select throws_ok($$select public.registrar_apertura('uno', pg_temp.completo(), 'x')$$, 'P0001', 'La clave uno ya se usó con otros datos.', 'otra persona, misma clave');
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
select matches(pg_temp.anular('uno'), 'la caja ING habría quedado en negativo', 'con dinero ya gastado no se anula');
select is(pg_temp.cuantos(), (select c from antes3), 'sin cambios');
select lives_ok($$select app.anular_operacion((select id from app.operacion where serie = 'EG' and revierte_a is null), pg_temp.hoy(), 'gasto equivocado'), pg_temp.flush()$$,
  'se devuelve el dinero');

-- ============================================================ cierre y periodo
select lives_ok($$select public.precierre_dia('pre', pg_temp.hoy())$$, 'precierre de hoy');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"1"}]')), 'está en precierre', 'no entra en un día en precierre');
select matches(pg_temp.anular('uno'), 'está en precierre', 'ni se anula');
select lives_ok($$select public.reabrir_dia('rea', (app.precierre_vigente('aaaaaaaa-0000-0000-0000-000000000001')).id, 'prueba de apertura')$$, 'se reabre');
select public.cambiar_estado_periodo(id, 'en_revision') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01';
select public.cambiar_estado_periodo(id, 'cerrado') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha_inicio = '2025-03-01';
select matches(pg_temp.general(pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]', '31', '2025-03-10')), 'está cerrado', 'mes cerrado');

select is(pg_temp.anular('uno'), 'ok', 'devuelto el dinero y el pago, se anula la carga');
select is((select concat_ws(' ', (f ->> 'inicial')::numeric, f ->> 'cuadra') from public.flujo_efectivo() f), '0.00 true', 'anulada, el saldo inicial vuelve a cero');
select is(array[pg_temp.caja('ING'), pg_temp.caja('BN1'), pg_temp.caja('IUS'), pg_temp.caja('AHO'), pg_temp.mayor('31'), pg_temp.mayor('15'),
                pg_temp.mayor('16'), pg_temp.mayor('21'), pg_temp.mayor('22')], array[0, 0, 0, 0, 0, 0, 0, 0, 0]::numeric[], 'todo en cero');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor al final');
select is((select (x ->> 'puente') from public.apertura_estado() x), null, 'sin cargas vigentes la puente se vuelve a elegir');
select pg_temp.adm();
select lives_ok($$select pg_temp.reg('tres', pg_temp.completo())$$, 'QUIVO (ADM) la vuelve a cargar');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor tras recargar');

-- ============================================================ anular lo que ya se usó (se mira el saldo corrido y el ahorro de cada socio)
select is(pg_temp.anular('tres'), 'ok', 'se limpia para los casos siguientes');
create function pg_temp.op(p_k text, p_sentido text, p_caja text, p_concepto text, p_importe numeric, p_persona text default null) returns uuid language sql as $$
  select app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object('idempotency_key', p_k, 'sentido', p_sentido, 'caja', p_caja,
    'persona_id', (select v from ids where k = p_persona), 'lineas', jsonb_build_array(jsonb_build_object('concepto', p_concepto, 'importe', p_importe))))) $$;
create function pg_temp.deshacer(p_op uuid) returns text language sql as $$
  select pg_temp.err(format('select public.anular_recibos(array[%L::uuid], %L)', p_op, 'movimiento de prueba')) $$;

-- a) ING 1.000 de ayer, pase de 1.000 al banco y un cobro nuevo de 1.200: el saldo final alcanza, pero el pase no.
select lives_ok($$select pg_temp.reg('a', pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"1000"}]', '31', pg_temp.hoy() - 1))$$, 'a: 1.000 de ayer');
insert into ids select 'pase', (public.registrar_traspaso('pase-a', '{"origen":"ING","destino":"BN1","importe":1000,"referencia":"dep","glosa":"pase"}', true) ->> 'operacion_id')::uuid;
insert into ids select 'cobro', pg_temp.op('cobro-a', 'entrada', 'ING', 'LIBRE', 1200);
select pg_temp.flush();
create temp table antes4 as select pg_temp.cuantos() c;
select matches(pg_temp.anular('a'), 'la caja ING habría quedado en negativo.*Anula primero', 'a: no se anula, nombra la caja y dice cómo');
select is(pg_temp.cuantos(), (select c from antes4), 'a: sin cambios');
select is(pg_temp.deshacer((select v from ids where k = 'pase')), 'ok', 'a: se anula el pase');
select is(pg_temp.anular('a'), 'ok', 'a: y entonces sí');
select is(pg_temp.caja('ING'), 1200::numeric, 'a: queda el cobro');
select is(pg_temp.deshacer((select v from ids where k = 'cobro')), 'ok', 'a: limpio');

-- b) ahorro 300, salida de 300 y depósito de otro socio de 300.
select lives_ok($$select pg_temp.reg('b', pg_temp.d('[{"tipo":"ahorro","persona":"S-001","haber":"300"}]'))$$, 'b: ahorro de Juan');
insert into ids select 'retiro', pg_temp.op('ret-b', 'salida', 'AHO', 'AHORRO', 300, 'juan');
insert into ids select 'deposito', pg_temp.op('dep-b', 'entrada', 'AHO', 'AHORRO', 300, 'ana');
select pg_temp.flush();
select matches(pg_temp.anular('b'), 'Juan Pérez \(S-001\) quedaría con ahorro negativo', 'b: no se anula y nombra al socio');
select is(pg_temp.deshacer((select v from ids where k = 'retiro')), 'ok', 'b: se anula el retiro');
select is(pg_temp.anular('b'), 'ok', 'b: y entonces sí');
select is(pg_temp.deshacer((select v from ids where k = 'deposito')), 'ok', 'b: limpio');
-- c) con el depósito antes del retiro la caja nunca baja de cero, pero el socio sí.
select lives_ok($$select pg_temp.reg('c', pg_temp.d('[{"tipo":"ahorro","persona":"S-001","haber":"300"}]'))$$, 'c: ahorro de Juan');
insert into ids select 'dep-c', pg_temp.op('dep-c', 'entrada', 'AHO', 'AHORRO', 300, 'ana');
insert into ids select 'ret-c', pg_temp.op('ret-c', 'salida', 'AHO', 'AHORRO', 300, 'juan');
select pg_temp.flush();
select matches(pg_temp.anular('c'), 'Juan Pérez \(S-001\) quedaría con ahorro negativo', 'c: el ahorro del socio se mira aunque la caja alcance');
select is(pg_temp.deshacer((select v from ids where k = 'ret-c')), 'ok', 'c: se anula el retiro');
select is(pg_temp.anular('c'), 'ok', 'c: anulada');
select is(pg_temp.deshacer((select v from ids where k = 'dep-c')), 'ok', 'c: limpio');
select is(pg_temp.cuadre(), '', 'auxiliares = mayor tras los tres casos');

-- d) el traspaso de antes de la carga se cubre con ella cuando se anula el cobro: el saldo de partida ya sería negativo.
insert into ids select 'cobro-d', pg_temp.op('cobro-d', 'entrada', 'ING', 'LIBRE', 500);
insert into ids select 'pase-d', (public.registrar_traspaso('pase-d', '{"origen":"ING","destino":"BN1","importe":500,"referencia":"dep","glosa":"pase"}', true) ->> 'operacion_id')::uuid;
select pg_temp.flush();
select lives_ok($$select pg_temp.reg('d', pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"1000"}]'))$$, 'd: carga de 1.000');
select is(pg_temp.deshacer((select v from ids where k = 'cobro-d')), 'ok', 'd: se anula el cobro, lo cubre la carga');
insert into ids select 'cobro-d2', pg_temp.op('cobro-d2', 'entrada', 'ING', 'LIBRE', 600);
select pg_temp.flush();
select matches(pg_temp.anular('d'), 'la caja ING habría quedado en negativo.*ajustes de arqueo', 'd: se mira el saldo de partida, y el mensaje nombra los ajustes');
select is(pg_temp.deshacer((select v from ids where k = 'pase-d')), 'ok', 'd: se anula el traspaso');
select is(pg_temp.anular('d'), 'ok', 'd: y entonces sí');
select is(pg_temp.deshacer((select v from ids where k = 'cobro-d2')), 'ok', 'd: limpio');

-- e) lo anterior a la carga cuenta por su saldo de partida, no operación por operación: aquí es cero y se anula.
insert into ids select 'cobro-e', pg_temp.op('cobro-e', 'entrada', 'ING', 'LIBRE', 500);
insert into ids select 'pase-e', (public.registrar_traspaso('pase-e', '{"origen":"ING","destino":"BN1","importe":500,"referencia":"dep","glosa":"pase"}', true) ->> 'operacion_id')::uuid;
insert into ids select 'cobro-e2', pg_temp.op('cobro-e2', 'entrada', 'ING', 'LIBRE', 500);
select pg_temp.flush();
select is(pg_temp.deshacer((select v from ids where k = 'cobro-e')), 'ok', 'e: el primer cobro se anula, lo cubre el segundo');
select lives_ok($$select pg_temp.reg('e', pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"100"}]'))$$, 'e: carga posterior');
select is(pg_temp.anular('e'), 'ok', 'e: se anula');
select is(pg_temp.deshacer((select v from ids where k = 'pase-e')), 'ok', 'e: limpio');
select is(pg_temp.deshacer((select v from ids where k = 'cobro-e2')), 'ok', 'e: limpio');

-- ============================================================ arqueo sin terminar
create temp table k (k text primary key, j jsonb);
grant all on k to authenticated;
create function pg_temp.contar(p_k text, p_cortes jsonb) returns void language sql as $$
  insert into k select p_k, public.registrar_conteo(p_k, (select c.id from app.caja c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = 'ING'),
    p_cortes, 'conteo de prueba') $$;
create function pg_temp.cid(p_k text) returns uuid language sql as $$ select (j ->> 'conteo_id')::uuid from k where k = p_k $$;
select pg_temp.contar('k1', '{"100": 1}');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '100', null)), 'la caja ING tiene un arqueo o un ajuste sin terminar', 'con un conteo sin cerrar no se carga');
select is(pg_temp.msg(pg_temp.f('caja', 'BN1', null, '100', null)), 'ok', 'la otra caja sí');
select public.cerrar_arqueo(pg_temp.cid('k1'), 'sobrante de prueba');
select is(pg_temp.msg(pg_temp.f('caja', 'ING', null, '100', null)), 'ok', 'cerrado el arqueo, sí');
select lives_ok($$select pg_temp.reg('arq', pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"100"}]'))$$, 'se carga el saldo que el conteo vio de más');
select matches(pg_temp.err($$select public.preparar_ajuste('aj-k1', pg_temp.cid('k1'), 'Sobrante de prueba', 'Acta ficticia')$$),
  'Después de este conteo entró un saldo de apertura \(AP [0-9]+\): cuenta de nuevo', 'y ya no se ajusta: se contaría dos veces');
select is(pg_temp.anular('arq'), 'ok', 'anulada la carga, el conteo vuelve a valer');
select public.preparar_ajuste('aj-k1', pg_temp.cid('k1'), 'Sobrante de prueba', 'Acta ficticia');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '100', null)), 'sin terminar', 'con un ajuste preparado tampoco');
select pg_temp.contar('k2', '{}');
select public.cerrar_arqueo(pg_temp.cid('k2'), null);
select is(pg_temp.msg(pg_temp.f('caja', 'ING', null, '100', null)), 'ok', 'un conteo nuevo y cerrado deja atrás el anterior y su ajuste');
select public.guardar_cuentas_arqueo('51', '41');
select lives_ok($$select pg_temp.reg('prev', pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"100"}]'))$$, 'una carga anterior al conteo');
select pg_temp.contar('k3', '{"200": 2}');
select public.cerrar_arqueo(pg_temp.cid('k3'), 'sobrante de prueba');
select pg_temp.con();
select public.preparar_ajuste('aj-k3', pg_temp.cid('k3'), 'Sobrante de prueba', 'Acta ficticia');
select pg_temp.adm();
select public.autorizar_ajuste((select id from app.arqueo_ajuste where conteo_id = pg_temp.cid('k3'))), pg_temp.flush();
select pg_temp.con();
select is(pg_temp.anular('prev'), 'ok', 'fuera la carga anterior');
select is(pg_temp.msg(pg_temp.f('caja', 'ING', null, '100', null)), 'ok', 'con la diferencia ya ajustada no hay bloqueo');

-- ============================================================ no suma a los ingresos y no se anula suelta
create function pg_temp.ing(p_grupo text default null) returns numeric language sql as $$
  select case when p_grupo is null then (x -> 'total' ->> 'bs')::numeric
              else coalesce((select (g ->> 'bs')::numeric from jsonb_array_elements(x -> 'grupos') g where g ->> 'grupo' = p_grupo), 0) end
  from public.reporte_ingresos(pg_temp.hoy() - 1, pg_temp.hoy()) x $$;
create temp table ing0 as select pg_temp.ing() t, pg_temp.ing('apertura') a;
select lives_ok($$select pg_temp.reg('i', pg_temp.d('[{"tipo":"caja","codigo":"ING","debe":"100"}]'))$$, 'saldo de ING');
select is(pg_temp.ing(), (select t from ing0), 'el saldo de apertura no suma al total de ingresos');
select is(pg_temp.ing('apertura') - (select a from ing0), 100::numeric, 'sale en su propio renglón');
select is((select g ->> 'nombre' from public.reporte_ingresos() x, jsonb_array_elements(x -> 'grupos') g where g ->> 'grupo' = 'apertura'),
  'Saldos de apertura (no suma al total)', 'con su nombre, que dice que no suma');
select is((select (anulable, motivo_no)::text from public.recibos_anulables((pg_temp.ops('i'))[1])),
  '(f,"Es un saldo de apertura: se anula la carga completa.")', 'ni se ofrece anular el recibo');

-- ============================================================ lo que se confirma es lo que se registra
create function pg_temp.d100(p text default '100', p_fecha date default null) returns jsonb language sql as $$
  select pg_temp.d(jsonb_build_array(pg_temp.f('caja', 'BN1', null, p, null)), '31', p_fecha) $$;
select is((select (x -> 'avisos' -> 'cajas' -> 0) - 'nombre' from public.revisar_apertura(pg_temp.d(jsonb_build_array(pg_temp.f('cuenta', '17', null, '1', null),
    pg_temp.f('caja', 'IUS', null, null, null, '{"dolares":"3"}')))) x),
  '{"codigo":"IUS","moneda":"USD","saldo":0,"resultante":3}'::jsonb, 'avisa lo que hay y lo que quedará, en la moneda de la caja');
select is((select x -> 'avisos' -> 'cuentas' from public.revisar_apertura(pg_temp.d(jsonb_build_array(pg_temp.f('cuenta', '24', 'S-001', null, '5'),
    pg_temp.f('cuenta', '17', null, '1', null)))) x),
  '[{"codigo":"24","nombre":"Sueldos por pagar"}]'::jsonb, 'avisa de la cuenta con persona sin marcar como de deudas');
select is(public.revisar_apertura(pg_temp.d('[{"tipo":"caja","codigo":"ZZ","debe":"1"}]')) ->> 'revision', null, 'con errores no hay revisión');
create temp table v as select pg_temp.rev(pg_temp.d100()) r;
select matches(pg_temp.con_rev('v', pg_temp.d100(), null), 'cambiaron desde la revisión', 'sin revisión no registra');
select matches(pg_temp.con_rev('v', pg_temp.d100('101'), (select r from v)), 'cambiaron desde la revisión', 'ni con otro importe');
select matches(pg_temp.con_rev('v', pg_temp.d100('100', pg_temp.hoy() - 1), (select r from v)), 'cambiaron desde la revisión', 'ni con otra fecha');
insert into ids select 'mov-v', pg_temp.op('mov-v', 'salida', 'ING', 'EGR', 1);
select pg_temp.flush();
select is(pg_temp.con_rev('v', pg_temp.d100(), (select r from v)), 'ok', 'un movimiento en otra caja no la invalida');
select is(pg_temp.con_rev('v', pg_temp.d100(), 'otra'), 'ok', 'la misma clave devuelve lo registrado sin revisar de nuevo');
select is(pg_temp.anular('v'), 'ok', 'fuera');
update v set r = pg_temp.rev(pg_temp.d100());
insert into ids select 'pase-v', (public.registrar_traspaso('pase-v', '{"origen":"ING","destino":"BN1","importe":1,"referencia":"dep","glosa":"pase"}', true) ->> 'operacion_id')::uuid;
select pg_temp.flush();
create temp table antes5 as select pg_temp.cuantos() c;
select matches(pg_temp.con_rev('w', pg_temp.d100(), (select r from v)), 'cambiaron desde la revisión', 'si la caja se movió, hay que revisar de nuevo');
select is(pg_temp.cuantos(), (select c from antes5), 'y no escribe');
-- Lo que queda por cuadrar también es parte de lo confirmado.
update v set r = pg_temp.rev(pg_temp.d('[{"tipo":"cuenta","codigo":"17","debe":"90"}]'));
select lives_ok($$select pg_temp.reg('q', pg_temp.d('[{"tipo":"cuenta","codigo":"32","haber":"40"}]'))$$, 'entra otra carga');
select matches(pg_temp.con_rev('x', pg_temp.d('[{"tipo":"cuenta","codigo":"17","debe":"90"}]'), (select r from v)), 'cambiaron desde la revisión',
  'si cambió lo que queda por cuadrar, hay que revisar de nuevo');
select is(pg_temp.anular('q'), 'ok', 'fuera');
select is(pg_temp.deshacer((select v from ids where k = 'pase-v')), 'ok', 'fuera el pase');
select is(pg_temp.deshacer((select v from ids where k = 'mov-v')), 'ok', 'y el gasto');
select is(pg_temp.anular('i'), 'ok', 'fuera');

-- ============================================================ redondeo y claves de repetido
select is((public.revisar_apertura(pg_temp.d('[{"tipo":"cuenta","codigo":"18","dolares":"10.55"}]', '31', pg_temp.hoy() - 1)) ->> 'debe')::numeric,
  73.57, '10,55 dólares a 6,973 son 73,57: se redondea');
select is(public.revisar_apertura(pg_temp.d('[{"tipo":"cuenta","codigo":"18","debe":"73.57","dolares":"10.55"}]', '31', pg_temp.hoy() - 1)) -> 'errores',
  '[]'::jsonb, 'con los bolivianos redondeados');
select matches(public.revisar_apertura(pg_temp.d('[{"tipo":"cuenta","codigo":"18","debe":"73.56","dolares":"10.55"}]', '31', pg_temp.hoy() - 1))
  -> 'errores' -> 0 ->> 'mensaje', 'son 73.57', 'un centavo de menos no pasa');
select public.guardar_caja('AHU', 'Caja de ahorro USD', 'ahorro', 'USD', '10');
select is(public.revisar_apertura(pg_temp.d('[{"tipo":"ahorro","persona":"S-001","dolares":"5"}]')) -> 'avisos' -> 'cajas', '[]'::jsonb,
  'una caja sin movimientos no se avisa');
select is(public.revisar_apertura(pg_temp.d('[{"tipo":"ahorro","persona":"S-001","haber":"10"},{"tipo":"ahorro","persona":"S-001","dolares":"5"}]')) -> 'errores',
  '[]'::jsonb, 'el ahorro en bolivianos y en dólares del mismo socio no se repiten');
select is(public.revisar_apertura(pg_temp.d('[{"tipo":"deuda","codigo":"15","persona":"S-001","debe":"10","detalle":"a"},{"tipo":"deuda","codigo":"15","persona":"S-001","debe":"10","detalle":"b"}]')) -> 'errores',
  '[]'::jsonb, 'dos deudas iguales con distinto detalle');
select matches(public.revisar_apertura(pg_temp.d('[{"tipo":"deuda","codigo":"15","persona":"S-001","debe":"10","detalle":"a"},{"tipo":"deuda","codigo":"15","persona":"S-001","debe":"10","detalle":"A"}]'))
  -> 'errores' -> 0 ->> 'mensaje', 'distínguelas en «detalle»', 'y con el mismo, repetidas');

-- ============================================================ el cierre del día solo frena lo que mueve dinero
select lives_ok($$select pg_temp.reg('cta', pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"5"}]'))$$, 'carga solo de cuentas');
select lives_ok($$select public.precierre_dia('pre-2', pg_temp.hoy())$$, 'precierre de hoy');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"ahorro","persona":"S-001","haber":"1"}]')), 'está en precierre', 'el ahorro tampoco entra');
select lives_ok($$select pg_temp.reg('cta2', pg_temp.d('[{"tipo":"cuenta","codigo":"32","haber":"1"},{"tipo":"deuda","codigo":"15","persona":"S-001","debe":"1"}]'))$$,
  'una carga de cuentas y deudas entra en precierre');
select is(pg_temp.anular('cta'), 'ok', 'y una carga de cuentas se anula');
select is(pg_temp.anular('cta2'), 'ok', 'con deudas también');
select lives_ok($$select public.reabrir_dia('rea-2', (app.precierre_vigente('aaaaaaaa-0000-0000-0000-000000000001')).id, 'prueba de apertura')$$, 'se reabre');

-- ============================================================ lo que la base resolvió también es parte de lo confirmado
create temp table v2 as select pg_temp.rev(pg_temp.d('[{"tipo":"ahorro","persona":"S-002","haber":"9"}]')) r;
select public.guardar_regla('AHORRO', 'entrada', null, pg_temp.hoy(),
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"24","importe":"total","persona":true}]');
select matches(pg_temp.con_rev('y', pg_temp.d('[{"tipo":"ahorro","persona":"S-002","haber":"9"}]'), (select r from v2)), 'cambiaron desde la revisión',
  'mismos datos, saldos y queda, otra cuenta del ahorro: hay que revisar de nuevo');

-- ============================================================ ahorro en dólares con su pasivo en bolivianos
select lives_ok($$select pg_temp.reg('usd', pg_temp.d('[{"tipo":"ahorro","persona":"S-001","dolares":"5"}]'))$$,
  'la caja es en dólares y la cuenta del ahorro en bolivianos');
select is((select string_agg(c.codigo || ':' || coalesce(l.importe_me::text, '-') || ':' || (l.debe + l.haber), ' ' order by l.n) from app.asiento a
    join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
    where a.operacion_id = (pg_temp.ops('usd'))[1]), '10:5.00:35.00 24:-:35.00', 'los dólares van solo en la línea de la caja');
select is(pg_temp.anular('usd'), 'ok', 'fuera');

-- ============================================================ cambio de plan entre cargas
-- El plan nuevo rige desde el día 1 de este mes: la carga «de antes» es del último día del mes pasado.
create function pg_temp.antes() returns date language sql as $$ select date_trunc('month', pg_temp.hoy())::date - 1 $$;
select lives_ok($$select pg_temp.reg('p', pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"7"}]', '31', pg_temp.antes()))$$, 'carga del mes pasado con el plan 0');
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', date_trunc('month', pg_temp.hoy())::date, 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select c.org_id, n.id, c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar,
  case c.codigo when '14' then 'USD' else c.moneda end, c.activa -- la cuenta del banco cambia de moneda
from app.plan_cuentas n join app.plan_cuentas o on o.org_id = n.org_id and o.codigo = 'v0' join app.cuenta c on c.plan_id = o.id and c.codigo <> '31'
where n.codigo = 'v1' and n.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' order by c.codigo;
select matches(pg_temp.anular('p'), 'El plan de cuentas cambió desde la carga', 'no se anula una carga del plan anterior');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]')), '^La cuenta puente 31, fijada por la carga del .* ya no sirve',
  'la puente fijada ya no sirve: lo dice, sin pedir que se elija otra');
select matches(pg_temp.general(pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"1"}]', '32')), '^La cuenta puente 31, fijada.*asientos manuales', 'tampoco con otra');

select matches((public.revisar_apertura(pg_temp.d('[{"tipo":"caja","codigo":"BN1","debe":"1"}]')) -> 'errores')::text,
  'la cuenta 14 de la caja BN1 no sirve', 'la cuenta de la caja está en otra moneda');

-- ============================================================ anular con el mes cerrado
select lives_ok($$select pg_temp.reg('mes', pg_temp.d('[{"tipo":"cuenta","codigo":"23","haber":"2"}]', '31', pg_temp.antes()))$$, 'una carga más del mes pasado');
select public.cambiar_estado_periodo(id, 'en_revision') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
select public.cambiar_estado_periodo(id, 'cerrado') from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
select matches(pg_temp.anular('mes'), 'está cerrado', 'con el mes de hoy cerrado no se anula');

-- ============================================================ una cuenta reservada por un módulo nuevo (al final: reemplaza la función)
create or replace function app.cuenta_reservada(p_org uuid, p_codigo text) returns text
language sql stable security definer set search_path = '' as $$ select case p_codigo when '17' then 'otro módulo' end $$;
select matches(public.revisar_apertura(pg_temp.d('[{"tipo":"cuenta","codigo":"17","debe":"1"}]', '31', pg_temp.antes())) -> 'errores' -> 0 ->> 'mensaje',
  'la cuenta 17 está reservada', 'cualquier reserva se rechaza');

select * from finish();
rollback;
