begin;
select plan(32);

-- Respuestas de la contadora del 24-dic. CXC-08: al cobrar o pagar una parte de una deuda de una sola fecha se puede pactar otra para el saldo; queda en la
-- bitácora y no cambia si el cobro se anula. CXC-06: plan de pagos en cuotas. El fondo de los egresos (OPE-04) está en 100_egresos.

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
create function pg_temp.hoy() returns date language sql stable security definer as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;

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


-- ============================================================ CXC-08: nueva fecha del saldo
select pg_temp.adm();
select public.marcar_cuenta_deuda('14', 'cobrar');

select pg_temp.con();
select pg_temp.o('d1', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 100, 'descripcion', 'Nivelación de hojas',
  'vencimiento', (pg_temp.hoy() + 10)::text));
select pg_temp.o('d2', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('ana'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 50, 'descripcion', 'Multa',
  'vencimiento', (pg_temp.hoy() + 5)::text));
select pg_temp.o('dc', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 100, 'descripcion', 'Dos cuotas',
  'cuotas', jsonb_build_array(jsonb_build_object('vencimiento', (pg_temp.hoy() + 15)::text, 'importe', 50),
    jsonb_build_object('vencimiento', (pg_temp.hoy() + 45)::text, 'importe', 50))));

create function pg_temp.vence(p_k text) returns text language sql as $$
  select c.vencimiento::text from app.obligacion_cuota c where c.obligacion_id = pg_temp.oid(p_k) and c.n = 1 $$;
grant execute on function pg_temp.vence(text) to authenticated;

-- Pago parcial con nueva fecha.
select pg_temp.o('p1', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('d1'), 'caja', 'ING', 'importe', 40,
  'nueva_fecha', (pg_temp.hoy() + 20)::text));
select is(pg_temp.sb('d1'), 60.00, 'el pago parcial de Bs 40 deja Bs 60');
select is(pg_temp.vence('d1'), (pg_temp.hoy() + 20)::text, 'la cuota única queda con la nueva fecha');
select ok(exists (select 1 from app.audit_log b where b.tabla = 'obligacion_cuota' and (b.antes ->> 'vencimiento') = (pg_temp.hoy() + 10)::text
  and (b.despues ->> 'vencimiento') = (pg_temp.hoy() + 20)::text), 'la bitácora guarda la fecha anterior y la nueva');
select ok(exists (select 1 from app.audit_log b where b.tabla = 'obligacion_cuota' and b.actor = 'a0000000-0000-0000-0000-00000000000c'::uuid
  and (b.despues ->> 'vencimiento') = (pg_temp.hoy() + 20)::text), 'la bitácora guarda quién cambió la fecha');

-- Rechazos.
select matches(pg_temp.err(format($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', %L, 'caja', 'ING', 'importe', 10, 'nueva_fecha', %L))$$,
  pg_temp.oid('d2'), (pg_temp.hoy() - 1)::text)), 'anterior a hoy', 'la nueva fecha no puede ser anterior a hoy');
select is(pg_temp.vence('d2'), (pg_temp.hoy() + 5)::text, 'el rechazo no toca la fecha');
select matches(pg_temp.err(format($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', %L, 'caja', 'ING', 'importe', 60, 'nueva_fecha', %L))$$,
  pg_temp.oid('d1'), (pg_temp.hoy() + 25)::text)), 'queda saldada', 'si el pago salda la deuda no lleva nueva fecha');
select is(pg_temp.vence('d1'), (pg_temp.hoy() + 20)::text, 'el rechazo no toca la fecha');
select matches(pg_temp.err(format($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', %L, 'caja', 'ING', 'importe', 20, 'nueva_fecha', %L))$$,
  pg_temp.oid('dc'), (pg_temp.hoy() + 25)::text)), 'conserva sus fechas', 'una deuda en cuotas no cambia de fecha');
select is(pg_temp.vence('dc'), (pg_temp.hoy() + 15)::text, 'el rechazo no toca la fecha');

-- Sin nueva fecha el cobro parcial sigue igual.
select pg_temp.o('p2', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('d2'), 'caja', 'ING', 'importe', 10));
select is(pg_temp.sb('d2'), 40.00, 'cobro parcial sin nueva fecha: quedan Bs 40');
select is(pg_temp.vence('d2'), (pg_temp.hoy() + 5)::text, 'sin nueva fecha la cuota no cambia');

-- Si se anula el cobro, la fecha pactada se mantiene (acuerdo aparte).
select lives_ok(format($$select public.anular_recibos(array[%L]::uuid[], 'cobro mal registrado'); select pg_temp.flush()$$, pg_temp.opid('p1')),
  'se anula el cobro parcial');
select is(pg_temp.sb('d1'), 100.00, 'la deuda vuelve a Bs 100');
select is(pg_temp.vence('d1'), (pg_temp.hoy() + 20)::text, 'anular el cobro mantiene la nueva fecha');

select pg_temp.adm();
select public.marcar_cuenta_deuda('24', 'pagar');
select pg_temp.con();
select pg_temp.o('g', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'pagar', 'persona_id', pg_temp.p('ana'), 'cuenta', '24',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 1000, 'descripcion', 'Garantía de alquiler'));
select is(pg_temp.vence('g'), null, 'la garantía no tiene fecha');

-- Con retención: cuenta lo entregado más lo retenido.
select matches(pg_temp.err(format($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', %L, 'caja', 'ING', 'importe', 700,
  'retencion', jsonb_build_object('importe', 300, 'cuenta', '41', 'fondo', 'ADM', 'motivo', 'Daños'), 'nueva_fecha', %L))$$, pg_temp.oid('g'), (pg_temp.hoy() + 9)::text)),
  'queda saldada', 'lo entregado y lo retenido saldan la garantía: no lleva nueva fecha');
select is(pg_temp.sb('g'), 1000.00, 'y no se registra nada');
select pg_temp.o('g1', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('g'), 'caja', 'ING', 'importe', 500,
  'retencion', jsonb_build_object('importe', 300, 'cuenta', '41', 'fondo', 'ADM', 'motivo', 'Daños'), 'nueva_fecha', (pg_temp.hoy() + 9)::text));
select is(pg_temp.sb('g') || ' ' || pg_temp.vence('g'), '200.00 ' || (pg_temp.hoy() + 9)::text, 'devolución parcial con retención: queda Bs 200 con su fecha');

-- El reintento devuelve lo mismo; con otra fecha, es otro pedido.
select is(pg_temp.o('g1b', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('g'), 'caja', 'ING', 'importe', 50, 'nueva_fecha', (pg_temp.hoy() + 12)::text), 'rep') ->> 'movimiento_id',
  pg_temp.o('g1c', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('g'), 'caja', 'ING', 'importe', 50, 'nueva_fecha', (pg_temp.hoy() + 12)::text), 'rep') ->> 'movimiento_id',
  'el reintento con la misma clave devuelve el mismo pago');
select is(pg_temp.sb('g'), 150.00, '... y paga una sola vez');
select matches(pg_temp.err(format($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', %L, 'caja', 'ING', 'importe', 50, 'nueva_fecha', %L), 'rep')$$,
  pg_temp.oid('g'), (pg_temp.hoy() + 13)::text)), '^P0001', 'la misma clave con otra fecha se rechaza');
select matches(pg_temp.err(format($$select pg_temp.o('x', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', %L, 'caja', 'ING', 'importe', 5, 'nueva_fecha', 'infinity'))$$,
  pg_temp.oid('g'))), '^P0001: la nueva fecha inválida', 'una fecha sin fin no vale');

-- ============================================================ CXC-06: plan de pagos (amortización)
select pg_temp.o('plan', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '41', 'fondo', 'ADM'), 'moneda', 'BOB', 'importe', 300, 'descripcion', 'Multa en cuotas', 'fecha', pg_temp.hoy()::text,
  'cuotas', jsonb_build_array(jsonb_build_object('vencimiento', (pg_temp.hoy() + 30)::text, 'importe', 100),
    jsonb_build_object('vencimiento', (pg_temp.hoy() + 60)::text, 'importe', 100), jsonb_build_object('vencimiento', (pg_temp.hoy() + 90)::text, 'importe', 100))));
select is(pg_temp.j('plan', 'operacion_id'), null, 'el plan no mueve caja ni da recibo');
select is((select string_agg(c.codigo || ' ' || l.debe || '/' || l.haber, ', ' order by l.n) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.asiento_id = pg_temp.asid('plan')),
  '14 300.00/0.00, 41 0.00/300.00', 'el Debe es la deuda y el Haber el ingreso de su origen');
select pg_temp.o('plan1', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('plan'), 'caja', 'ING', 'importe', 100));
select is((select r.vence from app.obligacion_resumen('aaaaaaaa-0000-0000-0000-000000000001', array[pg_temp.oid('plan')]) r), pg_temp.hoy() + 60, 'cobrada la primera cuota, la próxima es la segunda');
select is(pg_temp.sb('plan'), 200.00, 'quedan Bs 200');
select isnt(pg_temp.j('plan1', 'operacion_id'), null, 'cada cuota se cobra con recibo');
select is(pg_temp.cuadre() || pg_temp.cuadre_deudas(), '', 'las cajas y las deudas cuadran con el Mayor');

-- ============================================================ pasar una deuda: con el saldo que se vio
select pg_temp.o('mv', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.p('juan'), 'cuenta', '14',
  'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', 300, 'descripcion', 'Cargada a otro'));
select pg_temp.o('mvp', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.oid('mv'), 'caja', 'ING', 'importe', 100));
create function pg_temp.mover(p_saldo numeric) returns text language sql as $$
  select pg_temp.err(format($f$select pg_temp.o('mv2', 'reclasificar_obligacion', jsonb_build_object('obligacion_id', %L, 'persona_id', %L, 'motivo', 'Era de otro', 'respaldo', 'Nota 1', 'saldo', %s))$f$,
    pg_temp.oid('mv'), pg_temp.p('ana'), p_saldo)) $$;
select matches(pg_temp.mover(300), '^P0001: el saldo de la deuda .* cambió: ahora es 200.00', 'cobraron Bs 100 entre medio: no pasa un importe distinto del que se vio');
select is(pg_temp.mover(200), 'ok', 'con el saldo al día, pasa');
select is(pg_temp.sb('mv') || ' ' || pg_temp.sb('mv2'), '0.00 200.00', 'la vieja queda en cero y la nueva con el saldo');

select * from finish();
rollback;
