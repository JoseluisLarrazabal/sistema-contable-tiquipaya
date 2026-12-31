begin;
select plan(263);

-- Se rinde solo lo que salió de caja o viene de la apertura (226); aquí se prueba el resto de la rendición con deudas sin efectivo.
create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as 'select true';

-- CXC-01/02 y CXP-01/02: cuentas por cobrar y por pagar. Base de datos (PR 1 de docs/plan-obligaciones.md).
-- Las fechas salen de app.hoy(): la prueba no depende del día en que corre.

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'con2-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'CON'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.conb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Caja ingresos USD', 'deudora', 'activo', true, false, 'USD'),
  ('14', 'Cuentas por cobrar Bs', 'deudora', 'activo', true, false, 'BOB'),
  ('15', 'Cuentas por cobrar USD', 'deudora', 'activo', true, false, 'USD'),
  ('16', 'Anticipos a rendir', 'deudora', 'activo', true, false, 'BOB'),
  ('17', 'Inventario de materiales', 'deudora', 'activo', true, false, 'BOB'),
  ('18', 'Cuenta con auxiliar', 'deudora', 'activo', true, true, 'BOB'),
  ('19', 'Activo fijo', 'deudora', 'activo', true, false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('24', 'Cuentas por pagar Bs', 'acreedora', 'pasivo', true, false, 'BOB'),
  ('25', 'Cuentas por pagar USD', 'acreedora', 'pasivo', true, false, 'USD'),
  ('26', 'Otra cuenta en dólares', 'acreedora', 'pasivo', true, false, 'USD'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false, 'BOB'),
  ('31', 'Capital', 'acreedora', 'patrimonio', true, false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('42', 'Ganancia por diferencia de cambio', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('51', 'Gasto', 'deudora', 'gasto', true, false, 'BOB'),
  ('52', 'Gasto de viaje', 'deudora', 'gasto', true, false, 'BOB'),
  ('6', 'Gastos financieros', 'deudora', 'gasto', false, false, 'BOB'),
  ('62', 'Pérdida por diferencia de cambio', 'deudora', 'gasto', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

select public.guardar_centro_costo('ADM', 'Administración', '2025-01-01');
select public.guardar_centro_costo('SOC', 'Social', '2025-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'RC', 'CB']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro Bs', 'ahorro', 'BOB', '12');
select public.guardar_caja('IUS', 'Caja ingresos USD', 'ingresos', 'USD', '13');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda o préstamo recibido', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda o préstamo entregado', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'HR', null, false, true);
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
-- La regla de una deuda: el efectivo, la línea de la deuda y, en los dólares, la ganancia o pérdida por diferencia de cambio.
select public.guardar_regla('DEUDAE', 'entrada', null, '2025-01-01', '[
  {"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},
  {"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, '2025-01-01', '[
  {"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},
  {"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
select public.guardar_regla('EGR', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Quispe', '7654321', 'natural');
insert into ids select 'prov', public.guardar_persona(null, 'P-001', 'Proveedor SRL', '99887766', 'juridica');
select pg_temp.admb();
insert into ids select 'ext', public.guardar_persona(null, 'S-001', 'Persona de B', '1', 'natural');
select pg_temp.adm();

create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.p(p_k text) returns uuid language sql as $$ select v from ids where k = p_k $$;
create temp sequence sq start 1;
create temp table r (k text primary key, j jsonb);
grant all on r to authenticated;
-- Cada orden pasa por aquí: se guarda la respuesta por nombre y se fuerzan los triggers diferidos (el COMMIT de la RPC real).
create function pg_temp.o(p_k text, p_rpc text, p_datos jsonb, p_clave text default null) returns jsonb language plpgsql as $$
declare v jsonb; c text := coalesce(p_clave, p_k || '-' || nextval('sq'));
begin
  execute format('select public.%I($1, $2)', p_rpc) into v using c, p_datos;
  perform pg_temp.flush();
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return v;
end $$;
create function pg_temp.j(p_k text, p_c text) returns text language sql as $$ select j ->> p_c from r where k = p_k $$;
create function pg_temp.oid(p_k text) returns uuid language sql as $$ select (j ->> 'obligacion_id')::uuid from r where k = p_k $$;
create function pg_temp.opid(p_k text) returns uuid language sql as $$ select (j ->> 'operacion_id')::uuid from r where k = p_k $$;
create function pg_temp.asid(p_k text) returns uuid language sql as $$ select (j ->> 'asiento_id')::uuid from r where k = p_k $$;
-- Saldo del libro en la moneda de la deuda y en Bs.
create function pg_temp.saldo(p_k text) returns text language sql as $$
  select s.me || '/' || s.bs from app.obligacion_saldo('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.oid(p_k)) s $$;
create function pg_temp.sb(p_k text) returns numeric language sql as $$
  select s.bs from app.obligacion_saldo('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.oid(p_k)) s $$;
create function pg_temp.sme(p_k text) returns numeric language sql as $$
  select s.me from app.obligacion_saldo('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.oid(p_k)) s $$;
create function pg_temp.estado(p_k text) returns text language sql as $$
  select r.estado from app.obligacion_resumen('aaaaaaaa-0000-0000-0000-000000000001', array[pg_temp.oid(p_k)]) r $$;
-- Mayor de una cuenta (Bs, debe - haber).
create function pg_temp.mayor(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_cuenta $$;
-- Caja = mayor, también en dólares (importe_me con el signo del lado).
create function pg_temp.cuadre() returns text language sql as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum((case o.sentido when 'entrada' then o.total else -o.total end) * (case when o.revierte_a is null then 1 else -1 end)), 0)
     from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id
       and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(case when k.moneda = 'USD' then l.importe_me * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0)
     from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and s.ops <> s.mayor $$;
-- Mayor de cada cuenta de deuda = suma de los saldos de sus deudas (en Bs, con el signo del tipo).
create function pg_temp.cuadre_deudas() returns text language sql as $$
  select coalesce(string_agg(cd.cuenta_codigo || ': mayor ' || x.mayor || ' vs deudas ' || x.deudas, '; '), '')
  from app.cuenta_deuda cd
  cross join lateral (select
    (select coalesce(sum(l.debe - l.haber), 0) * (case cd.tipo when 'cobrar' then 1 else -1 end) from app.asiento_linea l
     join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = cd.org_id and c.codigo = cd.cuenta_codigo) as mayor,
    (select coalesce(sum(s.bs), 0) from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s where d.org_id = cd.org_id and d.cuenta_codigo = cd.cuenta_codigo) as deudas) x
  where x.mayor <> x.deudas $$;
grant execute on function pg_temp.flush(), pg_temp.err(text), pg_temp.p(text), pg_temp.o(text, text, jsonb, text), pg_temp.j(text, text), pg_temp.oid(text),
  pg_temp.opid(text), pg_temp.asid(text), pg_temp.saldo(text), pg_temp.sb(text), pg_temp.sme(text), pg_temp.estado(text), pg_temp.mayor(text),
  pg_temp.cuadre(), pg_temp.cuadre_deudas(), pg_temp.hoy(), pg_temp.como(text), pg_temp.adm(), pg_temp.con(), pg_temp.aux(), pg_temp.admb(), pg_temp.conb() to authenticated;

-- La tasa del día de la Org A (FX-01): la registrada manda. null la borra. La prueba simula días distintos cambiándola en la tabla, porque
-- guardar_tipo_cambio no corrige una tasa ya usada (eso lo prueba 115).
create function pg_temp.tasa(p numeric) returns void language sql security definer as $$
  delete from app.tipo_cambio where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha = pg_temp.hoy();
  insert into app.tipo_cambio (org_id, fecha, valor, evidencia) select 'aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy(), p, 'prueba' where p is not null;
$$;
grant execute on function pg_temp.tasa(numeric) to authenticated;

-- Operaciones de arranque (como 108): fondos en las cajas para poder pagar.
create temp sequence sk start 1000;
create function pg_temp.ro(p_k text, p jsonb) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(p || jsonb_build_object('idempotency_key', 'ro-' || nextval('sk')), true);
  perform pg_temp.flush();
  return v;
end $$;
grant execute on function pg_temp.ro(text, jsonb) to authenticated;
select pg_temp.ro('fondo_bs', jsonb_build_object('sentido', 'entrada', 'caja', 'ING', 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 50000))));
select pg_temp.ro('fondo_usd', jsonb_build_object('sentido', 'entrada', 'caja', 'IUS', 'tc', 6.96, 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 2000))));

-- ============================================================ estructura
select is((select count(*)::int from pg_class c where c.oid in ('app.obligacion'::regclass, 'app.obligacion_movimiento'::regclass, 'app.cuenta_deuda'::regclass,
  'app.obligacion_cuota'::regclass) and c.relrowsecurity), 4, 'las cuatro tablas nuevas con RLS');
select ok(not exists (select 1 from information_schema.role_table_grants g where g.table_schema = 'app'
  and g.table_name in ('obligacion', 'obligacion_movimiento', 'cuenta_deuda', 'obligacion_cuota')
  and (g.grantee = 'anon' or (g.grantee = 'authenticated' and g.privilege_type <> 'SELECT'))), 'authenticated solo lee, anon nada');
select is((select count(*)::int from pg_trigger t where t.tgrelid in ('app.obligacion'::regclass, 'app.obligacion_movimiento'::regclass)
  and t.tgname in ('inmutable', 'inmutable_truncar') and t.tgenabled = 'A'), 4, 'deuda y movimiento inmutables ante UPDATE, DELETE y TRUNCATE (ENABLE ALWAYS)');
select is((select count(distinct t.tgrelid)::int from pg_trigger t where t.tgrelid in ('app.obligacion_cuota'::regclass, 'app.cuenta_deuda'::regclass)
  and t.tgfoid = 'app.auditar'::regproc and t.tgenabled = 'A'), 2, 'las cuotas y las cuentas de deuda se auditan');
select ok(not has_function_privilege('anon', 'public.crear_obligacion_efectivo(text, jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.lista_obligaciones(jsonb)', 'execute')
  and has_function_privilege('authenticated', 'public.cobrar_pagar_obligacion(text, jsonb)', 'execute'), 'las RPC no son de anon');

-- ============================================================ cuentas de deuda
select pg_temp.aux();
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('14', 'cobrar')$$), '^42501', 'AUX no marca cuentas de deuda');
select pg_temp.adm();
select lives_ok($$select public.marcar_cuenta_deuda('14', 'cobrar'), public.marcar_cuenta_deuda('15', 'cobrar'), public.marcar_cuenta_deuda('16', 'cobrar'),
  public.marcar_cuenta_deuda('24', 'pagar'), public.marcar_cuenta_deuda('25', 'pagar')$$, 'ADM marca cuentas por cobrar y por pagar');
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('14', 'cobrar')$$), '^P0001: la cuenta 14 ya está marcada', 'una cuenta no se marca dos veces');
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('11', 'cobrar')$$), 'es de una caja', 'una cuenta de caja no lleva deudas');
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('41', 'cobrar')$$), 'ya tiene líneas en el libro', 'una cuenta con líneas sin deuda no se marca');
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('99', 'cobrar')$$), '^P0002', 'una cuenta que no existe no se marca');
select matches(pg_temp.err($$select public.guardar_caja('X', 'X', 'ingresos', 'BOB', '14')$$), 'lleva deudas', 'una cuenta de deudas no sirve de caja');
select lives_ok($$select public.marcar_cuenta_deuda('19', 'cobrar'), public.desmarcar_cuenta_deuda('19')$$, 'marcar y desmarcar una cuenta sin uso');
set local role authenticated; -- la vista filtra la organización por RLS
select is((select count(*)::int from public.v_cuentas_deuda), 5, 'la vista lista las cuentas marcadas');
reset role;

-- ============================================================ deuda sin efectivo (T08 y T09)
select pg_temp.con();
select lives_ok($$select pg_temp.o('t08', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 270, 'descripcion', 'Deuda de nivelación anterior al sistema',
  'vencimiento', (pg_temp.hoy() + 30)::text))$$, 'T08: una deuda anterior al sistema de Bs 270 contra el capital');
select is(pg_temp.j('t08', 'codigo'), 'CXC-001', 'el código sale de la serie CXC');
select is(pg_temp.sb('t08'), 270.00, 'saldo 270 en el mayor');
select lives_ok($$select pg_temp.o('t08p', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('t08'), 'caja', 'ING', 'importe', 90))$$,
  'T08: se cobra Bs 90');
select is(pg_temp.sb('t08'), 180.00, 'T08: 270 − 90 = 180');
select is(pg_temp.estado('t08'), 'parcial', 'T08: queda parcial');
select is(pg_temp.mayor('14'), 180.00, 'el mayor de la cuenta 14 es el saldo');

select lives_ok($$select pg_temp.o('t09', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'pagar', 'persona_id', pg_temp.p('prov'), 'cuenta', '24',
  'contrapartida', jsonb_build_object('cuenta', '52', 'fondo', 'SOC'), 'moneda', 'BOB', 'importe', 3000, 'descripcion', 'Compra de pasajes a crédito',
  'respaldo', 'Factura 1234'))$$, 'T09: compra a crédito de Bs 3.000');
select is(pg_temp.j('t09', 'codigo'), 'CXP-001', 'las deudas por pagar usan la serie CXP');
select lives_ok($$select pg_temp.o('t09a', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('t09'), 'caja', 'ING', 'importe', 1000)),
  pg_temp.o('t09b', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('t09'), 'caja', 'ING', 'importe', 500))$$, 'T09: pagos de 1.000 y 500');
select is(pg_temp.sb('t09'), 1500.00, 'T09: quedan Bs 1.500');
select is(pg_temp.mayor('52'), 3000.00, 'T09: el gasto no cambia con los pagos');
select is(pg_temp.mayor('24'), -1500.00, 'la cuenta por pagar muestra lo que se debe');
select is((select l.centro_costo_id from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.asiento a on a.id = l.asiento_id
  where c.codigo = '52' and a.id = pg_temp.asid('t09')), (select id from app.centro_costo where codigo = 'SOC'), 'el gasto de la compra sale con su fondo');
select is(pg_temp.cuadre(), '', 'caja = mayor');
select is(pg_temp.cuadre_deudas(), '', 'el mayor de cada cuenta de deuda = la suma de sus deudas');

-- ============================================================ validaciones de la deuda sin efectivo
create function pg_temp.sin(p jsonb) returns jsonb language sql as $$
  select pg_temp.o('x', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '14',
    'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 100, 'descripcion', 'prueba') || p) $$;
grant execute on function pg_temp.sin(jsonb) to authenticated;
select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"11"}}')$$), 'es de cajas y bancos', 'la contrapartida no es una caja');
update app.cuenta set rubro_eeff = 'Disponibilidades' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '19';
select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"19"}}')$$), 'es de cajas y bancos', 'ni una cuenta de dinero que todavía no tiene caja (un banco, el efectivo en tránsito)');
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('19', 'cobrar')$$), 'es de una caja o de un banco', 'ni se marca como cuenta de deudas');
update app.cuenta set rubro_eeff = null where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '19';
insert into app.plan_cuentas (org_id, codigo, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'borr', 'Borrador');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select org_id, id, '1', 'Otro uso', 'deudora', 'activo', false, false, 'BOB', 'Disponibilidades' from app.plan_cuentas where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'borr';
select is(app.es_disponibilidad('aaaaaaaa-0000-0000-0000-000000000001', '1'), false, 'el rubro de un plan en borrador no cuenta');
delete from app.cuenta where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and plan_id = (select id from app.plan_cuentas where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'borr');
delete from app.plan_cuentas where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'borr';
select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"24"}}')$$), 'lleva el saldo por deuda', 'ni una cuenta de deuda');
select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"18"}}')$$), 'exige un auxiliar', 'ni una cuenta con auxiliar');
select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"52"}}')$$), 'exige fondo', 'un gasto sin fondo se rechaza (faltaría en el informe por fondo)');
select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"31","fondo":"SOC"}}')$$), 'no lleva fondo', 'una cuenta de patrimonio no lleva fondo');
select matches(pg_temp.err($$select pg_temp.sin('{"cuenta":"19"}')$$), 'no está marcada como cuenta de deudas', 'la cuenta de la deuda debe estar marcada');
select matches(pg_temp.err($$select pg_temp.sin('{"cuenta":"24"}')$$), 'no sirve para una deuda por cobrar', 'la cuenta es del mismo tipo');
select pg_temp.tasa(6.96);
select matches(pg_temp.err($$select pg_temp.sin('{"moneda":"USD","tc":6.96,"tasa_pactada":6.96}')$$), 'es en BOB y la deuda en USD', 'la cuenta es de la moneda de la deuda');
select matches(pg_temp.err($$select pg_temp.sin('{"fecha":"2999-01-01"}')$$), 'es futura', 'una deuda no es del futuro');
select matches(pg_temp.err($$select pg_temp.sin('{"persona_id":"00000000-0000-0000-0000-000000000009"}')$$), '^P0002', 'la persona debe existir');
select matches(pg_temp.err(format($$select pg_temp.sin(jsonb_build_object('persona_id', %L))$$, pg_temp.p('ext'))), '^P0002', 'una persona de otra organización no existe');
select matches(pg_temp.err($$select pg_temp.sin('{"cuotas":[{"vencimiento":"2999-01-01","importe":40},{"vencimiento":"2999-02-01","importe":50}]}')$$), 'suman 90',
  'las cuotas suman el importe');
select matches(pg_temp.err($$select pg_temp.sin('{"cuotas":[{"vencimiento":"2999-02-01","importe":50},{"vencimiento":"2999-01-01","importe":50}]}')$$), 'no pueden retroceder',
  'los vencimientos no retroceden');
create function pg_temp.iguales(n int) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('vencimiento', '2999-01-01', 'importe', 10)) from generate_series(1, n) $$;
select is(jsonb_array_length(app.obl_cuotas(pg_temp.iguales(100), null, 1000)), 100, 'un plan admite 100 cuotas');
select matches(pg_temp.err($$select app.obl_cuotas(pg_temp.iguales(101), null, 1010)$$), 'una lista de 1 a 100$', 'y no 101');
select matches(pg_temp.err($$select pg_temp.sin('{"cuotas":[{"importe":50},{"vencimiento":"2999-01-01","importe":50}]}')$$), 'cada una lleva su vencimiento', 'con varias cuotas todas llevan vencimiento');
select matches(pg_temp.err($$select pg_temp.sin('{"importe":0}')$$), 'mayor que cero', 'el importe es positivo');
select matches(pg_temp.err($$select pg_temp.sin('{"descripcion":" "}')$$), 'obligatorio', 'la descripción es obligatoria');
select matches(pg_temp.err($$select pg_temp.sin('{"otra":1}')$$), 'clave desconocida otra', 'una clave desconocida se rechaza');
select matches(pg_temp.err($$select pg_temp.sin('{"moneda":"BOB","tasa_pactada":7}')$$), 'solo van en una deuda en dólares', 'la tasa pactada solo en dólares');
select is((select count(*)::int from app.obligacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 2, 'las deudas rechazadas no dejan nada');

-- Contrapartida de inventario: una cuenta que una regla acredita por costo.
select pg_temp.adm();
select public.guardar_concepto('MAT', 'Venta de material', 'material', 'HR', null, false, true, true);
select public.guardar_regla('MAT', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"},
  {"lado":"debe","cuenta":"51","importe":"costo"},{"lado":"haber","cuenta":"17","importe":"costo"}]');
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"17"}}')$$), 'es de inventario', 'ni una cuenta de inventario');

-- ============================================================ deuda con efectivo: préstamo, anticipo a rendir y préstamo recibido
select lives_ok($$select pg_temp.o('prest', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14', 'caja', 'ING',
  'importe', 1000, 'descripcion', 'Préstamo a socia', 'vencimiento', (pg_temp.hoy() + 60)::text))$$, 'un préstamo entregado: sale de la caja');
select is(pg_temp.sb('prest'), 1000.00, 'el préstamo queda por cobrar');
select is((select o.sentido || ' ' || o.total from app.operacion o where o.id = pg_temp.opid('prest')), 'salida 1000.00', 'la operación es una salida de caja');
select is((select count(*)::int from app.asiento a where a.operacion_id = pg_temp.opid('prest')), 1, 'se contabiliza al mismo tiempo');
select lives_ok($$select pg_temp.o('recib', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'pagar', 'persona_id', pg_temp.p('prov'), 'cuenta', '24', 'caja', 'ING',
  'importe', 2000, 'descripcion', 'Préstamo recibido', 'cuotas', jsonb_build_array(jsonb_build_object('vencimiento', (pg_temp.hoy() + 30)::text, 'importe', 1000),
  jsonb_build_object('vencimiento', (pg_temp.hoy() + 60)::text, 'importe', 1000))))$$, 'un préstamo recibido entra a la caja');
select is((select o.sentido || ' ' || o.total from app.operacion o where o.id = pg_temp.opid('recib')), 'entrada 2000.00', 'la operación es una entrada');
select is(pg_temp.mayor('24'), -3500.00, 'se suma a lo que ya se debía');
select is((select count(*)::int from app.obligacion_cuota c where c.obligacion_id = pg_temp.oid('recib')), 2, 'con dos cuotas');
select is(pg_temp.cuadre(), '', 'caja = mayor con los préstamos');
select matches(pg_temp.err($$select pg_temp.o('x', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'caja', 'AHO', 'importe', 10, 'descripcion', 'x'))$$), 'caja general', 'no se mueve la caja de ahorro');
select pg_temp.tasa(null);
select matches(pg_temp.err($$select pg_temp.o('x', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'caja', 'IUS', 'importe', 10, 'descripcion', 'x'))$$), 'Escribe la tasa de la deuda', 'en dólares exige la tasa de la deuda');
select pg_temp.tasa(6.96);
select matches(pg_temp.err($$select pg_temp.o('x', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'caja', 'IUS', 'tc', 6.96, 'tasa_pactada', 6.96, 'importe', 10, 'descripcion', 'x'))$$), 'es en USD y la deuda en|es en BOB y la deuda en USD', 'una deuda en dólares va a una cuenta en dólares');
select is((select count(*)::int from app.obligacion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 4, 'nada quedó de los intentos fallidos');

-- ============================================================ idempotencia
select is(pg_temp.o('idem1', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14', 'caja', 'ING', 'importe', 50,
  'descripcion', 'Adelanto'), 'idem-clave-1'),
  pg_temp.o('idem1b', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14', 'caja', 'ING', 'importe', 50,
  'descripcion', 'Adelanto'), 'idem-clave-1'), 'con efectivo: la misma clave y los mismos datos devuelven lo mismo');
select is((select count(*)::int from app.obligacion where descripcion = 'Adelanto'), 1, 'y no crean otra deuda');
select matches(pg_temp.err($$select pg_temp.o('x', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14', 'caja', 'ING',
  'importe', 51, 'descripcion', 'Adelanto'), 'idem-clave-1')$$), 'ya se usó con otros datos', 'con efectivo: la misma clave con otros datos es un error');
select is(pg_temp.o('idem2', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 60, 'descripcion', 'Multa'), 'idem-clave-2'),
  pg_temp.o('idem2b', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 60, 'descripcion', 'Multa'), 'idem-clave-2'), 'sin efectivo: la misma clave y los mismos datos devuelven lo mismo');
select is((select count(*)::int from app.obligacion where descripcion = 'Multa'), 1, 'y no crean otra deuda');
select matches(pg_temp.err($$select pg_temp.o('x', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 61, 'descripcion', 'Multa'), 'idem-clave-2')$$), 'ya se usó con otros datos',
  'sin efectivo: la misma clave con otros datos es un error');
select is(pg_temp.o('idem3', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('idem1'), 'caja', 'ING', 'importe', 20), 'idem-clave-3'),
  pg_temp.o('idem3b', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('idem1'), 'caja', 'ING', 'importe', 20), 'idem-clave-3'),
  'un cobro repetido devuelve el mismo recibo');
select is(pg_temp.sb('idem1'), 30.00, 'y solo baja la deuda una vez');
select matches(pg_temp.err($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('idem1'), 'caja', 'ING', 'importe', 21), 'idem-clave-3')$$),
  'ya se usó con otros datos', 'y con otros datos es un error');
select is((select count(*)::int from app.operacion where idempotency_key like 'pago:idem-clave-3'), 1, 'una sola operación por clave');

-- ============================================================ rendición: fondo de Bs 1.000, 800 en comprobantes y 200 devueltos
select lives_ok($$select pg_temp.o('fondo', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '16', 'caja', 'ING',
  'importe', 1000, 'descripcion', 'Dinero con cargo a rendir: viaje a La Paz'))$$, 'se entrega dinero con cargo a rendir');
select matches(pg_temp.err($$select pg_temp.o('x', 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('fondo'), 'clase', 'rendicion', 'lineas',
  jsonb_build_array(jsonb_build_object('cuenta', '52', 'fondo', 'SOC', 'importe', 1000.01, 'comprobante', 'F-1'))))$$), 'lo de más es un egreso aparte', 'no se rinde más que el saldo');
select lives_ok($$select pg_temp.o('rend', 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('fondo'), 'clase', 'rendicion', 'glosa', 'viaje a La Paz',
  'lineas', jsonb_build_array(jsonb_build_object('cuenta', '52', 'fondo', 'SOC', 'importe', 500, 'comprobante', 'Factura 11'),
  jsonb_build_object('cuenta', '51', 'fondo', 'ADM', 'importe', 300, 'comprobante', 'Recibo 22'))))$$, 'se rinde con dos comprobantes');
select is(pg_temp.sb('fondo'), 200.00, 'quedan Bs 200 por devolver');
select is((select string_agg(c.codigo || ':' || l.debe || ':' || coalesce(f.codigo, '-'), ' ' order by c.codigo) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
  left join app.centro_costo f on f.id = l.centro_costo_id where l.asiento_id = pg_temp.asid('rend') and l.debe > 0), '51:300.00:ADM 52:500.00:SOC', 'cada gasto sale con su fondo');
select lives_ok($$select pg_temp.o('devol', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('fondo'), 'caja', 'ING', 'importe', 200))$$, 'se devuelven los 200');
select is(pg_temp.sb('fondo'), 0.00, 'el fondo queda en cero');
select is(pg_temp.estado('fondo'), 'pagada', 'y pagada');
select matches(pg_temp.err($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('fondo'), 'caja', 'ING', 'importe', 1))$$),
  'supera el saldo', 'una deuda pagada no admite más cobros');
select matches(pg_temp.err($$select pg_temp.o('condona', 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('idem2'), 'clase', 'condonacion',
  'lineas', jsonb_build_array(jsonb_build_object('cuenta', '51', 'fondo', 'ADM', 'importe', 60, 'comprobante', 'Acta de directorio 5'))))$$), 'Las deudas no se condonan', 'una multa no se condona');
select lives_ok($$select pg_temp.o('rendm', 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('idem2'), 'clase', 'rendicion',
  'lineas', jsonb_build_array(jsonb_build_object('cuenta', '51', 'fondo', 'ADM', 'importe', 60, 'comprobante', 'Recibo 9'))))$$, 'la rendición sigue igual');
select is(pg_temp.estado('idem2'), 'pagada', 'y la deuda rendida queda saldada');
select is(pg_temp.cuadre_deudas(), '', 'el mayor de cada cuenta de deuda = la suma de sus deudas');

-- ============================================================ dólares
create function pg_temp.usd(p_k text, p_tipo text, p_imp numeric, p_tc numeric, p_pers text default 'juan') returns jsonb language sql as $$
  select pg_temp.tasa(p_tc);
  select pg_temp.o(p_k, 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', p_tipo, 'persona_id', pg_temp.p(p_pers), 'cuenta', case p_tipo when 'cobrar' then '15' else '25' end,
    'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'USD', 'importe', p_imp, 'tc', p_tc, 'tasa_pactada', p_tc, 'descripcion', 'Deuda en dólares ' || p_k)) $$;
create function pg_temp.pago(p_k text, p_deuda text, p_caja text, p_imp numeric, p_tc numeric default null, p_tcr numeric default null) returns jsonb language sql as $$
  select pg_temp.tasa(p_tc) where p_tc is not null;
  select pg_temp.o(p_k, 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid(p_deuda), 'caja', p_caja, 'importe', p_imp)
    || case when p_tc is null then '{}'::jsonb else jsonb_build_object('tc', p_tc) end || case when p_tcr is null then '{}'::jsonb else jsonb_build_object('tc_real', p_tcr) end) $$;
create function pg_temp.asi(p_k text) returns text language sql as $$
  select string_agg(c.codigo || ':' || l.debe || '/' || l.haber || coalesce(':' || l.importe_me, ''), ' ' order by c.codigo, l.n)
  from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.asiento_id = pg_temp.asid(p_k) $$;
grant execute on function pg_temp.usd(text, text, numeric, numeric, text), pg_temp.pago(text, text, text, numeric, numeric, numeric), pg_temp.asi(text) to authenticated;

select lives_ok($$select pg_temp.usd('ua', 'cobrar', 100, 6.96)$$, 'una deuda de USD 100 reconocida a 6,96');
select is(pg_temp.saldo('ua'), '100.00/696.00', 'vale Bs 696 en libros');
select lives_ok($$select pg_temp.pago('ua1', 'ua', 'IUS', 33.33, 6.96), pg_temp.pago('ua2', 'ua', 'IUS', 33.33, 6.96), pg_temp.pago('ua3', 'ua', 'IUS', 33.34, 6.96)$$,
  'se cobra 33,33 + 33,33 + 33,34 a la misma tasa');
select is(pg_temp.saldo('ua'), '0.00/0.00', 'cero dólares con cero bolivianos');
select is(pg_temp.mayor('42'), -0.01, 'a la misma tasa solo queda el centavo del redondeo de la caja, a ganancia');

select lives_ok($$select pg_temp.usd('ub', 'cobrar', 100, 10)$$, 'una deuda de USD 100 a tasa 10');
select lives_ok($$select pg_temp.pago('ub1', 'ub', 'IUS', 50, 10), pg_temp.pago('ub2', 'ub', 'IUS', 50, 11)$$, 'se cobra 50 a tasa 10 y 50 a tasa 11');
select is(pg_temp.saldo('ub'), '0.00/0.00', 'queda en cero dólares y cero Bs');
select is(pg_temp.asi('ub2'), '13:550.00/0.00:50.00 15:0.00/500.00:50.00 42:0.00/50.00', 'el segundo cobro: Debe caja 550, Haber deuda 500, Haber ganancia 50') ;

select lives_ok($$select pg_temp.usd('uc', 'cobrar', 100, 6.96)$$, 'el ejemplo del plan: USD 100 reconocidos a 6,96');
select lives_ok($$select pg_temp.pago('uc1', 'uc', 'IUS', 100, 7.5)$$, 'se cobran a 7,50');
select is(pg_temp.asi('uc1'), '13:750.00/0.00:100.00 15:0.00/696.00:100.00 42:0.00/54.00', 'Debe caja 750; Haber CxC 696; Haber ganancia 54');
select is(pg_temp.saldo('uc'), '0.00/0.00', 'y la deuda queda en cero');
select lives_ok($$select pg_temp.usd('ud', 'cobrar', 100, 7)$$, 'otra deuda de USD 100 a 7,00');
select lives_ok($$select pg_temp.pago('ud1', 'ud', 'IUS', 40, 7), pg_temp.pago('ud2', 'ud', 'IUS', 60, 7.5)$$, 'cobros de 40 a 7,00 y 60 a 7,50');
select is(pg_temp.asi('ud2'), '13:450.00/0.00:60.00 15:0.00/420.00:60.00 42:0.00/30.00', 'el último cobro toma todo lo que queda en Bs (420)');
select pg_temp.flush();
select lives_ok(format($$select public.anular_recibos(array[%L]::uuid[], 'cobro mal registrado'); select pg_temp.flush()$$, pg_temp.opid('ud1')), 'se anula el primer cobro después del segundo');
select is(pg_temp.saldo('ud'), '40.00/280.00', 'la deuda vuelve a USD 40 y Bs 280');
select lives_ok($$select pg_temp.usd('ue', 'cobrar', 100, 6.96)$$, 'deuda de USD 100 para cobrar en Bs');
select lives_ok($$select pg_temp.pago('ue1', 'ue', 'ING', 500, null, 7)$$, 'se cobran Bs 500 a 7,00 con una caja en Bs');
select is(pg_temp.saldo('ue'), '28.57/198.85', 'baja USD 71,43 y su valor en libros de Bs 497,15');
select is(pg_temp.asi('ue1'), '11:500.00/0.00 15:0.00/497.15:71.43 42:0.00/2.85', 'Debe caja 500, Haber deuda 497,15 y la ganancia de 2,85');
select lives_ok($$select pg_temp.pago('ue2', 'ue', 'ING', 200, null, 7)$$, 'Bs 200 cubren el saldo dentro del redondeo: se salda');
select is(pg_temp.saldo('ue'), '0.00/0.00', 'saldada: cero dólares y cero Bs');
select matches(pg_temp.err($$select pg_temp.pago('x', 'ue', 'ING', 10, null, 7)$$), 'supera el saldo', 'ya no hay saldo');
select lives_ok($$select pg_temp.usd('uf', 'pagar', 100, 6.96, 'prov')$$, 'deuda por pagar en dólares');
select matches(pg_temp.err($$select pg_temp.pago('x', 'uf', 'ING', 100)$$), 'exige la tasa usada \(tc_real\)', 'pagar en Bs una deuda en USD exige la tasa usada');
select matches(pg_temp.err($$select pg_temp.pago('x', 't08', 'IUS', 10, 6.96)$$), 'combinación de monedas no admitida', 'una deuda en Bs con una caja en USD se rechaza');
select matches(pg_temp.err($$select pg_temp.pago('x', 'ud', 'ING', 100)$$), 'exige la tasa usada \(tc_real\)', 'cobrar en Bs una deuda en USD exige la tasa usada');
select pg_temp.tasa(null);
select matches(pg_temp.err($$select pg_temp.pago('x', 'ud', 'IUS', 10)$$), 'Falta el tipo de cambio', 'con caja en USD exige la tasa del día');
select lives_ok($$select pg_temp.pago('uf1', 'uf', 'IUS', 40, 7)$$, 'se paga una deuda en USD con una caja en USD');
select is(pg_temp.asi('uf1'), '13:0.00/280.00:40.00 25:278.40/0.00:40.00 62:1.60/0.00', 'Debe CxP 278,40, Haber caja 280: pérdida de 1,60');
select pg_temp.tasa(6.96);
select lives_ok($$select pg_temp.o('ug', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '15', 'caja', 'IUS', 'tc', 6.96,
  'tasa_pactada', 6.96, 'importe', 100, 'descripcion', 'Préstamo en dólares'))$$, 'un préstamo en dólares con efectivo');
select is(pg_temp.asi('ug'), '13:0.00/696.00:100.00 15:696.00/0.00:100.00', 'sale de la caja en dólares y nace la deuda');
select is((select count(*)::int from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s where d.moneda = 'USD' and (s.me = 0) <> (s.bs = 0)), 0,
  'ninguna deuda en dólares queda con un lado en cero y el otro no');
select is(pg_temp.cuadre(), '', 'caja = mayor, también la de dólares');
select is(pg_temp.cuadre_deudas(), '', 'el mayor de cada cuenta de deuda = la suma de sus deudas');

-- ============================================================ anular: pagos, origen, lote
create function pg_temp.anul(p_ids uuid[], p_motivo text default 'error de registro') returns jsonb language plpgsql as $$
declare v jsonb;
begin v := public.anular_recibos(p_ids, p_motivo); perform pg_temp.flush(); return v; end $$;
grant execute on function pg_temp.anul(uuid[], text) to authenticated;
select lives_ok($$select pg_temp.pago('pp1', 'prest', 'ING', 300)$$, 'se cobran Bs 300 del préstamo');
select lives_ok($$select pg_temp.anul(array[pg_temp.opid('pp1')])$$, 'se anula ese cobro');
select is(pg_temp.sb('prest'), 1000.00, 'la deuda vuelve a su saldo');
select lives_ok($$select pg_temp.pago('pp2', 'prest', 'ING', 300)$$, 'se cobra otra vez');
select matches(pg_temp.err($$select pg_temp.anul(array[pg_temp.opid('prest')])$$), 'saldo negativo', 'el origen no se anula con pagos vigentes');
select lives_ok($$select pg_temp.anul(array[pg_temp.opid('prest'), pg_temp.opid('pp2')])$$, 'el origen y su pago se anulan en un mismo lote');
select is(pg_temp.estado('prest'), 'anulada', 'la deuda queda anulada');
select matches(pg_temp.err($$select pg_temp.pago('x', 'prest', 'ING', 10)$$), 'está anulada', 'una deuda anulada no se cobra');
select lives_ok($$select pg_temp.o('orig', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14', 'caja', 'ING', 'importe', 100,
  'descripcion', 'Préstamo sin pagos'))$$, 'otro préstamo');
select lives_ok($$select pg_temp.anul(array[pg_temp.opid('orig')])$$, 'el origen sin pagos se anula');
select is(pg_temp.saldo('orig'), '0/0.00', 'y no deja saldo');
select is(pg_temp.cuadre(), '', 'caja = mayor tras las anulaciones');

-- Asientos sin efectivo: CON el mismo día, CON otro día no, ADM sí.
select lives_ok($$select pg_temp.o('sin1', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 80, 'descripcion', 'Cuota de enero'))$$, 'una deuda sin efectivo de hoy');
select lives_ok($$select pg_temp.o('sin2', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 90, 'descripcion', 'Cuota de hace días', 'fecha', (pg_temp.hoy() - 3)::text))$$, 'otra de hace tres días');
create function pg_temp.anas(p_k text, p_m text default 'asiento mal cargado') returns jsonb language plpgsql as $$
declare v jsonb;
begin v := public.anular_asiento_obligacion(pg_temp.asid(p_k), p_m); perform pg_temp.flush(); return v; end $$;
grant execute on function pg_temp.anas(text, text) to authenticated;
select lives_ok($$select pg_temp.anas('sin1')$$, 'CON anula el asiento de hoy');
select is(pg_temp.estado('sin1'), 'anulada', 'la deuda queda anulada');
select is((select count(*)::int from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.revierte_a = pg_temp.asid('sin1') and l.obligacion_id = pg_temp.oid('sin1')), 1,
  'la reversión lleva la deuda de su línea');
select matches(pg_temp.err($$select pg_temp.anas('sin1')$$), 'ya está anulado', 'no se anula dos veces');
select matches(pg_temp.err($$select pg_temp.anas('sin2', 'x')$$), 'mínimo 5 caracteres', 'el motivo explica la anulación');
select lives_ok($$select pg_temp.anas('sin2')$$, 'CON anula el asiento de otro día (ROL-04)');
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.anas('sin2')$$), 'ya está anulado', 'y ADM no lo anula dos veces');
select pg_temp.con();
select lives_ok($$select pg_temp.o('sin3', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 70, 'descripcion', 'Con un pago'))$$, 'una deuda con un pago vigente');
select lives_ok($$select pg_temp.pago('sin3p', 'sin3', 'ING', 10)$$, 'se cobran Bs 10');
select matches(pg_temp.err($$select pg_temp.anas('sin3')$$), 'pagos o movimientos vigentes', 'el origen sin efectivo no se anula con pagos vigentes');
select lives_ok($$select pg_temp.anas('rend')$$, 'una rendición se anula como cualquier asiento sin efectivo');
select is(pg_temp.sb('fondo'), 800.00, 'el fondo vuelve a deber lo rendido');
select matches(pg_temp.err($$select pg_temp.anas('t09a')$$), 'los recibos se anulan con anular_recibos', 'un recibo no se anula por esta vía');

-- Apertura con dos deudas: un asiento puede mover varias; anular una se rechaza.
select pg_temp.adm();
create function pg_temp.apertura() returns uuid language plpgsql as $$
declare
  v_org uuid := 'aaaaaaaa-0000-0000-0000-000000000001';
  d1 uuid; d2 uuid; a uuid;
begin
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, fecha, descripcion)
  values (v_org, 'cobrar', 'CXC', app.siguiente_numero('CXC'), pg_temp.p('juan'), '14', 'BOB', 100, pg_temp.hoy(), 'Apertura 1') returning id into d1;
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, fecha, descripcion)
  values (v_org, 'cobrar', 'CXC', app.siguiente_numero('CXC'), pg_temp.p('ana'), '14', 'BOB', 50, pg_temp.hoy(), 'Apertura 2') returning id into d2;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, importe) values (v_org, d1, 1, 100), (v_org, d2, 1, 50);
  a := app.crear_asiento(pg_temp.hoy(), 'apertura', 'Apertura de deudas', jsonb_build_array(
    jsonb_build_object('cuenta', '14', 'debe', 100, 'persona_id', pg_temp.p('juan'), 'obligacion_id', d1),
    jsonb_build_object('cuenta', '14', 'debe', 50, 'persona_id', pg_temp.p('ana'), 'obligacion_id', d2),
    jsonb_build_object('cuenta', '31', 'haber', 150)));
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  values (v_org, d1, 'origen', a, 100, 'ap-1', 'x'), (v_org, d2, 'origen', a, 50, 'ap-2', 'x');
  perform pg_temp.flush();
  insert into r values ('ap', jsonb_build_object('asiento_id', a, 'obligacion_id', d1));
  return a;
end $$;
grant execute on function pg_temp.apertura() to authenticated;
select lives_ok($$select pg_temp.apertura()$$, 'un asiento de apertura mueve dos deudas');
select matches(pg_temp.err($$select pg_temp.anas('ap')$$), 'apertura no se anula por deuda', 'anular una de las dos se rechaza');
select pg_temp.con();

-- ============================================================ guardas del libro
create function pg_temp.asj(p_lineas jsonb, p_dias int default 0) returns uuid language plpgsql as $$
declare a uuid;
begin a := app.crear_asiento(pg_temp.hoy() - p_dias, 'ajuste', 'prueba', p_lineas); perform pg_temp.flush(); return a; end $$;
grant execute on function pg_temp.asj(jsonb, int) to authenticated;
select pg_temp.adm();
select matches(pg_temp.err($$select pg_temp.asj('[{"cuenta":"14","debe":10},{"cuenta":"31","haber":10}]')$$), 'lleva el saldo por deuda', 'una línea a una cuenta de deuda sin deuda se rechaza');
select matches(pg_temp.err(format($$select pg_temp.asj(jsonb_build_array(jsonb_build_object('cuenta', '31', 'debe', 10, 'obligacion_id', %L), jsonb_build_object('cuenta', '14', 'haber', 10)))$$,
  pg_temp.oid('t08'))), 'no lleva deudas', 'una deuda en una cuenta común se rechaza');
select matches(pg_temp.err(format($$select pg_temp.asj(jsonb_build_array(jsonb_build_object('cuenta', '14', 'debe', 10, 'obligacion_id', %L, 'persona_id', %L), jsonb_build_object('cuenta', '31', 'haber', 10)))$$,
  pg_temp.oid('t08'), pg_temp.p('ana'))), 'a nombre de su persona', 'la línea va a nombre de la persona de la deuda');
select matches(pg_temp.err(format($$select pg_temp.asj(jsonb_build_array(jsonb_build_object('cuenta', '24', 'haber', 10, 'obligacion_id', %L, 'persona_id', %L), jsonb_build_object('cuenta', '31', 'debe', 10)))$$,
  pg_temp.oid('t08'), pg_temp.p('juan'))), 'es de la cuenta 14', 'y de la cuenta de la deuda');
select matches(pg_temp.err(format($$select pg_temp.asj(jsonb_build_array(jsonb_build_object('cuenta', '14', 'debe', 10, 'obligacion_id', %L, 'persona_id', %L), jsonb_build_object('cuenta', '31', 'haber', 10)), 5)$$,
  pg_temp.oid('t08'), pg_temp.p('juan'))), 'no puede ser anterior a su deuda', 'un movimiento no es anterior a su deuda');
select matches(pg_temp.err(format($$select pg_temp.asj(jsonb_build_array(jsonb_build_object('cuenta', '14', 'haber', 1000, 'obligacion_id', %L, 'persona_id', %L), jsonb_build_object('cuenta', '31', 'debe', 1000)))$$,
  pg_temp.oid('t08'), pg_temp.p('juan'))), 'saldo negativo', 'el saldo nunca es negativo (VAL-04)');
-- Espejo: la reversión de una línea de deuda lleva la misma deuda.
select pg_temp.con();
select lives_ok($$select pg_temp.o('esp', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 33, 'descripcion', 'Para el espejo'))$$, 'otra deuda de Juan');
select pg_temp.adm();
select matches(pg_temp.err(format($$select app.insertar_asiento(pg_temp.hoy(), 'ajuste', 'reversión torcida', %L, (
  select jsonb_agg(jsonb_build_object('n', l.n, 'cuenta_id', l.cuenta_id, 'debe', l.haber, 'haber', l.debe, 'importe_me', l.importe_me, 'tc', l.tc, 'centro_costo_id', l.centro_costo_id,
    'persona_id', l.persona_id, 'glosa', l.glosa, 'obligacion_id', case when l.obligacion_id is not null then %L::uuid end) order by l.n)
  from app.asiento_linea l where l.asiento_id = %L)); select pg_temp.flush()$$, pg_temp.asid('esp'), pg_temp.oid('t08'), pg_temp.asid('esp'))),
  'espejo|reversi', 'una reversión con otra deuda no es el espejo');
select pg_temp.con();

-- ============================================================ un egreso común no toca una cuenta de deuda
select pg_temp.adm();
select public.guardar_concepto('EGRD', 'Egreso mal armado', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select matches(pg_temp.err($$select public.guardar_regla('EGRD', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"14","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]')$$),
  'lleva el saldo por deuda', 'una regla no escribe en una cuenta de deudas');
select matches(pg_temp.err($$select public.guardar_regla_simple('EGRD', '14', false, false, null, pg_temp.hoy(), false)$$), 'lleva el saldo por deuda', 'ni la regla simple');
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"ret-14","sentido":"salida","caja":"ING","lineas":[{"concepto":"EGR","importe":10}],"retenciones":[{"cuenta":"14","importe":1,"respaldo":"r"}]}'::jsonb, false)$$),
  'lleva el saldo por deuda', 'ni una retención');
select pg_temp.con();
select is((select count(*)::int from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo in ('14', '15', '16', '24', '25') and l.obligacion_id is null), 0,
  'ninguna línea de una cuenta de deuda queda sin deuda');

-- ============================================================ usos de concepto y reglas
select pg_temp.adm();
select matches(pg_temp.err($$select public.guardar_concepto('SERC', 'Concepto con serie de deudas', 'ingreso_libre', 'CXC', null, false, true)$$), 'CXC', 'ningún concepto usa la serie CXC');
select matches(pg_temp.err($$select public.guardar_concepto('SERP', 'Concepto con serie de deudas', 'egreso', 'CXP', null, false, true)$$), 'CXP', 'ni la CXP');
select matches(pg_temp.err($$select public.fijar_uso_concepto('deuda_entrada', 'LIBRE')$$), 'cobro_cxc', 'deuda_entrada exige un concepto de cobro de deudas de importe libre');
select matches(pg_temp.err($$select public.fijar_uso_concepto('deuda_salida', 'LIBRE')$$), 'egreso', 'deuda_salida exige un egreso');
select matches(pg_temp.err($$select public.guardar_regla('LIBRE', 'entrada', null, (pg_temp.hoy() + 1), '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]')$$),
  'solo va en la regla', 'la línea de deuda solo va en el concepto con uso');
select matches(pg_temp.err($$select public.guardar_regla('DEUDAE', 'salida', null, '2025-02-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]')$$),
  'solo va en la regla', 'ni en el sentido contrario al uso');
select pg_temp.con();
select matches(pg_temp.err($$select public.registrar_egreso('eg-2', jsonb_build_object('caja', 'ING', 'concepto', 'DEUDAS', 'importe', 10, 'beneficiario', 'Alguien', 'glosa', 'g', 'respaldo', 'r'))$$),
  'es de deudas', 'un egreso común no usa el concepto de pagar deudas');
select matches(pg_temp.err($$select public.registrar_ingreso('in-1', jsonb_build_object('concepto', 'DEUDAE', 'importe', 10, 'pagador', 'Alguien'))$$), '.', 'ni un ingreso común el de cobrar deudas');
select is((select count(*)::int from app.operacion where idempotency_key in ('egreso:eg-2', 'ingreso:in-1')), 0, 'y no dejan operación');
select lives_ok($$select public.imprimir_recibos(array[pg_temp.opid('t08p')]), public.imprimir_recibos(array[pg_temp.opid('recib')]), public.imprimir_recibos(array[pg_temp.opid('ug')])$$,
  'se imprimen el cobro, el préstamo recibido y el préstamo entregado');
select is((select jsonb_agg(jsonb_build_array(x -> 'deuda', x -> 'deuda_codigo')) from jsonb_array_elements(public.imprimir_recibos(array[pg_temp.opid('t08p'), pg_temp.opid('recib'), pg_temp.opid('ug')])) x),
  (select jsonb_agg(jsonb_build_array(b.tipo, b.codigo) order by k.n) from (values (1, 't08'), (2, 'recib'), (3, 'ug')) k (n, c) join app.obligacion b on b.id = pg_temp.oid(k.c)),
  'el recibo dice si la deuda es por cobrar o por pagar, y su código: de eso depende el papel');

-- ============================================================ reportes: el cobro de una deuda no es un ingreso
select is((app.ingresos_json('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy() - 1, pg_temp.hoy() + 1, false) -> 'total' ->> 'bs')::numeric, 50000.00,
  'el total de ingresos es solo el de los ingresos');
select ok(jsonb_path_exists(app.ingresos_json('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy() - 1, pg_temp.hoy() + 1, false),
  '$.grupos[*] ? (@.nombre == "Cobros de deudas y préstamos (no suma al total)" && @.bs > 0)'), 'los cobros de deudas y los préstamos recibidos van en su propio renglón');
select is((app.ingresos_json('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy() - 1, pg_temp.hoy() + 1, false) -> 'grupos' -> -1 ->> 'grupo'), 'deudas', 'y es el último');

-- ============================================================ consultas
select lives_ok($$select pg_temp.o('cu', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 300, 'descripcion', 'Tres cuotas',
  'cuotas', jsonb_build_array(jsonb_build_object('vencimiento', (pg_temp.hoy() - 20)::text, 'importe', 100), jsonb_build_object('vencimiento', (pg_temp.hoy() - 10)::text, 'importe', 100),
  jsonb_build_object('vencimiento', (pg_temp.hoy() + 10)::text, 'importe', 100))))$$, 'una deuda en tres cuotas con dos vencidas');
select is(pg_temp.estado('cu'), 'vencida', 'está vencida');
select lives_ok($$select pg_temp.pago('cu1', 'cu', 'ING', 150)$$, 'se cobran Bs 150');
select is((select string_agg((c ->> 'aplicado') || '/' || (c ->> 'pendiente') || '/' || (c ->> 'vencida'), ' ' order by (c ->> 'n')::int) from jsonb_array_elements(public.ficha_obligacion(pg_temp.oid('cu')) -> 'cuotas') c),
  '100.00/0.00/false 50.00/50.00/true 0/100.00/false', 'el pago se reparte desde la cuota más antigua');
select is(pg_temp.estado('cu'), 'vencida', 'sigue vencida por la segunda cuota');
select lives_ok($$select pg_temp.pago('cu2', 'cu', 'ING', 50)$$, 'se cobra lo vencido');
select is(pg_temp.estado('cu'), 'parcial', 'queda parcial: lo que falta no vence');
select is((public.ficha_obligacion(pg_temp.oid('t08')) ->> 'saldo')::numeric, 180.00, 'la ficha trae el saldo');
select is((select string_agg((m ->> 'clase') || ':' || coalesce(m ->> 'serie', 'asiento'), ' ' order by m ->> 'created_at', m ->> 'clase' desc) from jsonb_array_elements(public.ficha_obligacion(pg_temp.oid('t08')) -> 'movimientos') m),
  'origen:asiento aplicacion:RC', 'y sus movimientos, con su recibo o su asiento');
select is((select count(*)::int from jsonb_array_elements(public.lista_obligaciones('{"estado":"anulada"}') -> 'filas')), 4, 'la lista filtra por estado');
select is((select count(*)::int from jsonb_array_elements(public.lista_obligaciones(jsonb_build_object('persona_id', pg_temp.p('prov'))) -> 'filas')), 3, 'y por persona');
select is((select count(*)::int from jsonb_array_elements(public.lista_obligaciones('{"tipo":"pagar"}') -> 'filas') f where f ->> 'tipo' <> 'pagar'), 0, 'y por tipo');
-- Planes de pago (30-dic): solo por cobrar y en más de una cuota, con cuántas van pagadas.
select is((select (f ->> 'cuotas_pagadas') || ' de ' || (f ->> 'cuotas') || ' · ' || (f ->> 'vence') from jsonb_array_elements(public.lista_obligaciones('{"planes":true}') -> 'filas') f
  where (f ->> 'id')::uuid = pg_temp.oid('cu')), '2 de 3 · ' || (pg_temp.hoy() + 10)::text, 'el plan dice cuántas cuotas van y la próxima fecha');
select is((select count(*)::int from jsonb_array_elements(public.lista_obligaciones('{"planes":true}') -> 'filas') f where f ->> 'tipo' <> 'cobrar' or (f ->> 'cuotas')::int < 2), 0,
  'solo por cobrar y en varias cuotas');
select ok(jsonb_array_length(public.lista_obligaciones('{"planes":true}') -> 'filas') < jsonb_array_length(public.lista_obligaciones('{"tipo":"cobrar"}') -> 'filas'), 'las de una sola cuota no salen');
select is((select (t ->> 'saldo_bs')::numeric from jsonb_array_elements(public.lista_obligaciones('{}') -> 'totales') t where t ->> 'tipo' = 'cobrar' and t ->> 'moneda' = 'BOB'),
  pg_temp.mayor('14') + pg_temp.mayor('16'), 'el total por cobrar en Bs es el del mayor');
select is((select count(*)::int from jsonb_array_elements(public.lista_obligaciones('{}') -> 'totales')), 4, 'los totales van por tipo y moneda, sin mezclar');
select matches(pg_temp.err($$select public.lista_obligaciones('{"estado":"rara"}')$$), 'estado inválido', 'un filtro inválido se rechaza');
select matches(pg_temp.err($$select public.lista_obligaciones('{"x":1}')$$), 'clave desconocida', 'y una clave desconocida');

-- ============================================================ permisos y aislamiento
select pg_temp.adm();
select lives_ok($$select public.lista_obligaciones('{}'), public.ficha_obligacion(pg_temp.oid('t08'))$$, 'ADM consulta');
select matches(pg_temp.err($$select pg_temp.pago('x', 't08', 'ING', 10)$$), '^42501', 'ADM no registra cobros');
select matches(pg_temp.err($$select pg_temp.sin('{}')$$), '^42501', 'ni deudas');
select pg_temp.aux();
select matches(pg_temp.err($$select public.lista_obligaciones('{}')$$), '^42501', 'AUX no consulta');
select matches(pg_temp.err($$select public.ficha_obligacion(pg_temp.oid('t08'))$$), '^42501', 'ni abre una ficha');
select matches(pg_temp.err($$select pg_temp.pago('x', 't08', 'ING', 10)$$), '^42501', 'ni cobra');
select matches(pg_temp.err($$select public.anular_asiento_obligacion(pg_temp.asid('t09'), 'sin permiso')$$), '^42501', 'ni anula');
select pg_temp.admb();
select matches(pg_temp.err($$select public.ficha_obligacion(pg_temp.oid('t08'))$$), '^P0002', 'otra organización no ve la deuda');
select is((public.lista_obligaciones('{}') -> 'filas')::text, '[]', 'y su lista está vacía');
select pg_temp.conb();
select matches(pg_temp.err($$select pg_temp.pago('x', 't08', 'ING', 10)$$), '^P0002', 'ni la cobra');
set local role authenticated;
select pg_temp.aux();
select is((select count(*)::int from app.obligacion) + (select count(*)::int from app.obligacion_movimiento) + (select count(*)::int from app.cuenta_deuda)
  + (select count(*)::int from app.obligacion_cuota), 0, 'AUX no lee ninguna tabla de deudas (RLS)');
select pg_temp.conb();
select is((select count(*)::int from app.obligacion) + (select count(*)::int from app.obligacion_movimiento), 0, 'otra organización no lee las deudas ajenas (RLS)');
select pg_temp.con();
select cmp_ok((select count(*)::int from app.obligacion), '>', 10, 'CON lee las de su organización (RLS)');
select is((select count(*)::int from public.v_cuentas_deuda), 5, 'la vista de cuentas de deuda funciona con el rol del usuario (sin funciones internas)');
select is((select count(*)::int from public.v_cuentas_deuda where nombre is not null), 5, 'y trae el nombre de cada cuenta');
reset role;
select pg_temp.con();
select is((select count(*)::int from app.obligacion where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 0, 'ninguna deuda quedó en la otra organización');
select throws_ok($$update app.obligacion set importe = 1$$, null, null, 'una deuda no se modifica');
select throws_ok($$delete from app.obligacion_movimiento$$, null, null, 'ni un movimiento se borra');
select is(pg_temp.cuadre(), '', 'caja = mayor al final');
select is(pg_temp.cuadre_deudas(), '', 'el mayor de cada cuenta de deuda = la suma de sus deudas, al final');

-- ============================================================ si no se puede contabilizar, no se guarda nada
-- Apagarla por la RPC ya no se puede (está marcada y tiene saldo): se apaga como dueño para probar el fallo del asiento.
create function pg_temp.apagar_14() returns void language sql security definer as $$
  update app.cuenta set activa = false where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '14' $$;
grant execute on function pg_temp.apagar_14() to authenticated;
create function pg_temp.sin_cuenta() returns void language plpgsql as $$
begin
  perform pg_temp.apagar_14();
  perform pg_temp.pago('x', 't08', 'ING', 10);
end $$;
grant execute on function pg_temp.sin_cuenta() to authenticated;
select pg_temp.adm();
create temp table antes as select (select count(*) from app.operacion) as ops, (select count(*) from app.obligacion_movimiento) as movs;
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.sin_cuenta()$$), 'no se pudo contabilizar: .*imputable y estar activa', 'sin asiento posible, la orden falla con el motivo');
select is((select count(*) from app.operacion) || '/' || (select count(*) from app.obligacion_movimiento), (select ops || '/' || movs from antes), 'y no deja operación ni movimiento');

-- ============================================================ revisión: cada prueba falla sin su corrección
-- 1. Deuda se reconoce por el movimiento, no por el uso que el concepto tenga hoy.
create function pg_temp.total_ing() returns numeric language sql as $$
  select (app.ingresos_json('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.hoy() - 1, pg_temp.hoy() + 1, false) -> 'total' ->> 'bs')::numeric $$;
create function pg_temp.cfg() returns text language sql as $$ select ok::text || '/' || aviso::text from public.estado_configuracion() where clave = 'deudas' $$;
select pg_temp.adm();
select is(pg_temp.cfg(), 'true/false', 'configuración: deudas completas, sin aviso');
select public.fijar_uso_concepto('deuda_entrada', null);
select is(pg_temp.total_ing(), 50000.00, 'quitar el uso no mete los cobros ni los préstamos recibidos en los ingresos');
select is(pg_temp.cfg(), 'true/true', 'y la configuración avisa que falta un concepto');
select pg_temp.con();
select lives_ok($$select public.imprimir_recibos(array[pg_temp.opid('recib')]), public.imprimir_recibos(array[pg_temp.opid('t08p')])$$, 'los recibos de deudas se siguen imprimiendo');
select pg_temp.adm();
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', null);
select pg_temp.con();
select matches(pg_temp.err($$select public.registrar_egreso('eg-3', jsonb_build_object('caja', 'ING', 'concepto', 'DEUDAS', 'importe', 10, 'beneficiario', 'A', 'glosa', 'g', 'respaldo', 'r'))$$),
  'es de deudas', 'sin el uso, un egreso común tampoco toma el concepto cuya regla pide una deuda');
select pg_temp.adm();
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select pg_temp.admb();
select is((select count(*)::int from public.estado_configuracion() where clave = 'deudas'), 0, 'sin nada de deudas, la fila no aparece');

-- 2. No se marca una cuenta que una regla viva o una retención usan.
select pg_temp.adm();
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('17', 'cobrar')$$), 'la usa una regla', 'una cuenta con regla viva no se marca');
select lives_ok($$select app.registrar_operacion('{"idempotency_key":"ret-19","sentido":"salida","caja":"ING","lineas":[{"concepto":"EGR","importe":10}],"retenciones":[{"cuenta":"19","importe":1,"respaldo":"r"}]}'::jsonb, false)$$,
  'un egreso pendiente con retención a la cuenta 19');
select matches(pg_temp.err($$select public.marcar_cuenta_deuda('19', 'cobrar')$$), 'la usa una retención', 'una cuenta con retención no se marca');

-- 3. Activar un plan avisa las cuentas de deuda que quedan sin servir: la 24 falta, la 15 cambia de moneda y la 16 está inactiva.
insert into app.plan_cuentas (org_id, codigo, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'v9', 'Plan 9');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select c.org_id, p.id, c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar,
       case c.codigo when '15' then 'BOB' else c.moneda end, c.codigo <> '16'
from app.cuenta c join app.plan_cuentas v on v.id = c.plan_id and v.codigo = 'v0'
join app.plan_cuentas p on p.org_id = c.org_id and p.codigo = 'v9'
where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo <> '24'
order by length(c.codigo), c.codigo;
select is((select string_agg(x ->> 'cuenta', ',') from jsonb_array_elements(public.sin_resolver_plan((select id from app.plan_cuentas where codigo = 'v9' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001')) -> 'deudas') x),
  '15,16,24', 'sin_resolver lista las cuentas de deuda que el plan nuevo no atiende');

-- 4. Un préstamo con efectivo es siempre de hoy: no reescribe la caja de un día cerrado.
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.o('x', 'crear_obligacion_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14', 'caja', 'ING',
  'importe', 700, 'descripcion', 'x', 'fecha', (pg_temp.hoy() - 3)::text))$$), 'clave desconocida fecha', 'con efectivo no se elige la fecha');

-- 6. En bolivianos no hay diferencia de cambio: una regla que no balancea no se disfraza de pérdida.
select pg_temp.adm();
select public.guardar_concepto('DEUDAX', 'Cobro con regla mal armada', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAX');
select public.guardar_regla('DEUDAX', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},
  {"lado":"haber","cuenta":"41","importe":"total"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.pago('x', 't08', 'ING', 10)$$), 'no hay diferencia de cambio', 'en Bs, lo que no balancea es un error');
select pg_temp.adm();
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');

-- 7. Solo se rinde dinero entregado.
select pg_temp.con();
create function pg_temp.rc(p_k text, p_deuda text, p_clase text, p_importes numeric[], p_clave text default null) returns jsonb language sql as $$
  select pg_temp.o(p_k, 'rendir_condonar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid(p_deuda), 'clase', p_clase,
    'lineas', (select jsonb_agg(jsonb_build_object('cuenta', '51', 'fondo', 'ADM', 'importe', x, 'comprobante', 'C')) from unnest(p_importes) x)), p_clave) $$;
grant execute on function pg_temp.rc(text, text, text, numeric[], text) to authenticated;
select matches(pg_temp.err($$select pg_temp.rc('x', 't09', 'rendicion', array[1])$$), 'una deuda por pagar se paga', 'una deuda por pagar no se rinde');
select matches(pg_temp.err($$select pg_temp.rc('x', 't09', 'condonacion', array[1])$$), 'Las deudas no se condonan', 'ni se condona');

-- 8. Repetir una clave avisa si aquello ya se anuló.
select lives_ok($$select pg_temp.o('an1', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('t08'), 'caja', 'ING', 'importe', 10), 'clave-anul')$$, 'un cobro');
select is(pg_temp.j('an1', 'anulado'), 'false', 'vigente');
-- 9. «Los de hoy» dice quién pagó.
select is((select string_agg(pagador, ',' order by pagador) from public.ingresos_de_hoy() where operacion_id in (pg_temp.opid('an1'), pg_temp.opid('recib'))),
  'Juan Pérez,Proveedor SRL', 'el pagador de un cobro y de un préstamo recibido es su persona');
select lives_ok($$select pg_temp.anul(array[pg_temp.opid('an1')])$$, 'se anula');
select is(pg_temp.o('an2', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('t08'), 'caja', 'ING', 'importe', 10), 'clave-anul') ->> 'anulado', 'true',
  'la misma clave responde que está anulado');
select lives_ok($$select pg_temp.rc('co1', 't08', 'rendicion', array[5], 'clave-cond')$$, 'una rendición');
select lives_ok($$select pg_temp.anas('co1')$$, 'que se anula');
select is(pg_temp.rc('co2', 't08', 'rendicion', array[5], 'clave-cond') ->> 'anulado', 'true', 'y su clave también lo dice');

-- ============================================================ invariantes y bordes
-- La clave es de quien la usó.
select lives_ok($$select pg_temp.o('au1', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('t08'), 'caja', 'ING', 'importe', 1), 'clave-autor')$$, 'CON cobra con una clave');
select pg_temp.como('a0000000-0000-0000-0000-00000000000e');
select matches(pg_temp.err($$select pg_temp.o('au2', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('t08'), 'caja', 'ING', 'importe', 1), 'clave-autor')$$),
  'ya se usó', 'otro usuario no recibe la respuesta de una clave ajena');

-- Dólares: rendir baja a valor en libros, repartido por mayor resto.
select pg_temp.con();
select pg_temp.usd('usdc', 'cobrar', 100, 6.96);
select lives_ok($$select pg_temp.rc('usr', 'usdc', 'rendicion', array[11.11, 11.11, 11.11])$$, 'se rinden USD 33,33 en tres líneas');
select is(pg_temp.saldo('usdc'), '66.67/464.02', 'baja su valor en libros (Bs 231,98), no una tasa de hoy');
select is((select string_agg(l.debe::text, ',' order by l.n) from app.asiento_linea l where l.asiento_id = pg_temp.asid('usr') and l.debe > 0), '77.33,77.33,77.32',
  'repartidos entre las líneas por mayor resto');

-- «Saldar»: en la franja entre 0,005 × tasa y la tolerancia, el redondeo de la división pediría un centavo de dólar más que el saldo.
select pg_temp.usd('usds', 'cobrar', 100, 6.96);
select lives_ok($$select pg_temp.pago('usds1', 'usds', 'ING', 696.04, null, 6.96)$$, 'Bs 696,04 a 6,96 saldan USD 100');
select is(pg_temp.saldo('usds'), '0.00/0.00', 'saldada');

-- Sin dólares no quedan bolivianos, y con dólares no faltan.
select pg_temp.usd('inv', 'cobrar', 100, 6.96);
select pg_temp.adm();
select matches(pg_temp.err(format($$select pg_temp.asj(jsonb_build_array(jsonb_build_object('cuenta', '15', 'haber', 690, 'importe_me', 100, 'tc', 6.9, 'obligacion_id', %L, 'persona_id', %L),
  jsonb_build_object('cuenta', '31', 'debe', 690)))$$, pg_temp.oid('inv'), pg_temp.p('juan'))), 'sin dólares no deben quedar bolivianos', 'USD 0 con Bs 6 se rechaza');
select matches(pg_temp.err(format($$select pg_temp.asj(jsonb_build_array(jsonb_build_object('cuenta', '15', 'haber', 696, 'importe_me', 90, 'tc', 7.733333, 'obligacion_id', %L, 'persona_id', %L),
  jsonb_build_object('cuenta', '31', 'debe', 696)))$$, pg_temp.oid('inv'), pg_temp.p('juan'))), 'con dólares tampoco pueden faltar', 'USD 10 con Bs 0 se rechaza');

-- Una deuda nace con cuotas que suman su importe y con su movimiento de origen.
select pg_temp.con();
create function pg_temp.directo(p_cuota numeric) returns void language plpgsql as $$
declare d uuid; v_org uuid := 'aaaaaaaa-0000-0000-0000-000000000001';
begin
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, fecha, descripcion)
  values (v_org, 'cobrar', 'CXC', app.siguiente_numero('CXC'), pg_temp.p('juan'), '14', 'BOB', 100, pg_temp.hoy(), 'directa') returning id into d;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, importe) values (v_org, d, 1, p_cuota);
  perform pg_temp.flush();
end $$;
select matches(pg_temp.err($$select pg_temp.directo(90)$$), 'las cuotas de la deuda .* suman 90', 'las cuotas suman el importe (también por SQL directo)');
select matches(pg_temp.err($$select pg_temp.directo(100)$$), 'no tiene su movimiento de origen', 'sin origen no se confirma');

select matches(pg_temp.err($$select pg_temp.sin('{"contrapartida":{"cuenta":"26"}}')$$), 'es en dólares: la contrapartida', 'la contrapartida va en Bs');

-- Con el periodo de hoy cerrado no se anula ni se mira nada más.
select pg_temp.adm();
select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin), 'en_revision');
select matches(pg_temp.err($$select pg_temp.anas('ap')$$), 'en_revision', 'anular exige el periodo de hoy abierto, antes que nada');
select public.cambiar_estado_periodo((select id from app.periodo where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin), 'abierto');
select is(pg_temp.cuadre(), '', 'caja = mayor tras la revisión');
select is(pg_temp.cuadre_deudas(), '', 'y cada cuenta de deuda = sus deudas');

-- ============================================================ CTB-12: la glosa del asiento
select matches((select glosa from app.asiento where operacion_id = pg_temp.opid('prest')), '^Por concepto de préstamo a socia \(CX[A-Z]-[0-9]+\), según comprobante [A-Z]+-[0-9]{4}-[0-9]{6}\.$', 'el préstamo entregado dice qué es y su código');
select matches((select glosa from app.asiento where operacion_id = pg_temp.opid('recib')), '^Por concepto de préstamo recibido \(CX[A-Z]-[0-9]+\), según recibo [A-Z]+-[0-9]{4}-[0-9]{6}\.$', 'el recibido, igual, con su recibo');

select * from finish();
rollback;
