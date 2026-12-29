begin;
select plan(18);

-- Se rinde solo lo que salió de caja o viene de la apertura (226); aquí se prueba el resto de la rendición con deudas sin efectivo.
create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as 'select true';

-- obligacion_por_clave: la pantalla pregunta por la clave de un envío sin respuesta.

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'con2-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;

select pg_temp.como('a0000000-0000-0000-0000-00000000000a');
select public.abrir_gestion(extract(year from app.hoy('aaaaaaaa-0000-0000-0000-000000000001'))::int);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false),
  ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('14', 'Cuentas por cobrar', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false),
  ('22', 'Cuentas por pagar', 'acreedora', 'pasivo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false),
  ('31', 'Capital', 'acreedora', 'patrimonio', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false),
  ('42', 'Ganancia cambio', 'acreedora', 'ingreso', true),
  ('6', 'Gastos', 'deudora', 'gasto', false),
  ('62', 'Perdida cambio', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.marcar_cuenta_deuda('14', 'cobrar');
select public.marcar_cuenta_deuda('22', 'pagar');
-- Lo mínimo para mover caja: series, caja y los dos conceptos de deudas con su regla.
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAE', 'entrada', null, app.hoy('aaaaaaaa-0000-0000-0000-000000000001'),
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
select public.guardar_regla('DEUDAS', 'salida', null, app.hoy('aaaaaaaa-0000-0000-0000-000000000001'),
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
insert into app.persona (org_id, codigo, nombre, documento, tipo, es_cliente)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'P1', 'Persona Ficticia', '1000001', 'natural', true);

select pg_temp.como('a0000000-0000-0000-0000-00000000000c');
set local role authenticated;
create temp table t as
select public.crear_obligacion_sin_efectivo('k1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '14', 'moneda', 'BOB', 'importe', 100,
  'persona_id', (select id from public.v_personas where codigo = 'P1'), 'descripcion', 'Deuda ficticia', 'contrapartida', jsonb_build_object('cuenta', '31'))) as r;
create temp table u as
select public.rendir_condonar_obligacion('k2', jsonb_build_object('obligacion_id', (select r ->> 'obligacion_id' from t), 'clase', 'rendicion',
  'lineas', jsonb_build_array(jsonb_build_object('cuenta', '31', 'importe', 10, 'comprobante', 'Acta ficticia')))) as r;

-- Con dinero: un préstamo recibido (clase deuda) y un pago de él (clase pago).
create temp table v as
select public.crear_obligacion_efectivo('k3', jsonb_build_object('tipo', 'pagar', 'cuenta', '22', 'caja', 'ING', 'importe', 80,
  'persona_id', (select id from public.v_personas where codigo = 'P1'), 'descripcion', 'Préstamo ficticio')) as r;
create temp table w as
select public.cobrar_pagar_obligacion('k4', jsonb_build_object('obligacion_id', (select r ->> 'obligacion_id' from v), 'caja', 'ING', 'importe', 30)) as r;

select is(public.obligacion_por_clave('deuda', 'k3'), (select r from v), 'encuentra la deuda con dinero');
select is(public.obligacion_por_clave('pago', 'k4'), (select r from w), 'encuentra el pago');
select is(public.obligacion_por_clave('deuda-sin', 'k1'), (select r from t), 'encuentra la deuda con la misma respuesta del envío');
select is(public.obligacion_por_clave('rend', 'k2'), (select r from u), 'encuentra la rendición');
select is(public.obligacion_por_clave('deuda', 'k1'), null, 'la clave de otra clase no cuenta');
select is(public.obligacion_por_clave('pago', 'k1'), null, 'ni como pago');
select is(public.obligacion_por_clave('deuda-sin', 'no-existe'), null, 'null si no se registró');
select throws_ok($$select public.obligacion_por_clave('otra', 'k1')$$, 'P0001', 'Clase inválida: deuda, deuda-sin, pago o rend.', 'clase inválida');
select throws_ok($$select public.obligacion_por_clave(null, 'k1')$$, 'P0001', 'Clase inválida: deuda, deuda-sin, pago o rend.', 'clase nula');
select throws_ok($$select public.obligacion_por_clave('pago', '  ')$$, 'P0001', 'La clave es obligatoria (texto de hasta 80 caracteres).', 'clave vacía');
select throws_ok($$select public.obligacion_por_clave('pago', repeat('x', 81))$$, 'P0001', 'La clave es obligatoria (texto de hasta 80 caracteres).', 'clave larga');

reset role;
select pg_temp.como('a0000000-0000-0000-0000-00000000000e');
select is(public.obligacion_por_clave('deuda-sin', 'k1'), null, 'otra persona de Contabilidad no ve la clave ajena');
select pg_temp.como('a0000000-0000-0000-0000-00000000000a');
select is(public.obligacion_por_clave('deuda-sin', 'k1'), null, 'ADM puede preguntar, pero solo por lo suyo');
select pg_temp.como('b0000000-0000-0000-0000-00000000000c');
select is(public.obligacion_por_clave('deuda-sin', 'k1'), null, 'otra organización no la encuentra');
-- La misma persona, ahora activa en otra organización: el filtro de creado_por ya no la frena, solo el de la organización.
update app.usuario_rol set activo = false, desactivado_at = now() where user_id = 'a0000000-0000-0000-0000-00000000000c';
insert into app.usuario_rol (org_id, user_id, rol) values ('bbbbbbbb-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
select pg_temp.como('a0000000-0000-0000-0000-00000000000c');
select is(public.obligacion_por_clave('deuda-sin', 'k1'), null, 'quien la creó, desde otra organización, tampoco');
select pg_temp.como('a0000000-0000-0000-0000-00000000000d');
select throws_ok($$select public.obligacion_por_clave('deuda-sin', 'k1')$$, '42501', null, 'AUX no entra');

reset role;
set local role anon;
select throws_ok($$select public.obligacion_por_clave('deuda-sin', 'k1')$$, '42501', 'permission denied for function obligacion_por_clave', 'anon no puede ejecutarla');
reset role;
select ok(not has_function_privilege('anon', 'public.obligacion_por_clave(text,text)', 'execute')
  and has_function_privilege('authenticated', 'public.obligacion_por_clave(text,text)', 'execute'), 'permisos de ejecución: solo authenticated');

select * from finish();
rollback;
