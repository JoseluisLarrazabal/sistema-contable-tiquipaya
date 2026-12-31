-- CEO, 31-dic: un concepto nuevo puede nacer con monto fijo, en una sola transacción y solo para quien pone precios (Contabilidad).
begin;
select plan(10);

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$ begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('a');
select public.abrir_gestion(extract(year from app.hoy())::int);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2020-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon, v.act
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB', true), ('11', 'Caja', 'deudora', 'activo', true, false, 'BOB', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB', true), ('41', 'Ingreso varios', 'acreedora', 'ingreso', true, false, 'BOB', true),
  ('42', 'Ingreso apagado', 'acreedora', 'ingreso', true, false, 'BOB', false), ('43', 'Ingreso en dólares', 'acreedora', 'ingreso', true, false, 'USD', true),
  ('44', 'Ingreso por persona', 'acreedora', 'ingreso', true, true, 'BOB', true),
  ('6', 'Gastos', 'deudora', 'gasto', false, false, 'BOB', true), ('61', 'Gasto menor', 'deudora', 'gasto', true, false, 'BOB', true))
  v (codigo, nombre, nat, clase, imp, aux, mon, act);
select public.configurar_serie(s, s, 0) from unnest(array['IN', 'EG']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_centro_costo('F1', 'Fondo uno', '2020-01-01');

grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

select pg_temp.como('a');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'Credencial ficticia', '41', 'F1', 35)$$), '^42501', 'ADM no pone precios: con monto no crea');
select matches(pg_temp.err($$select public.crear_concepto_con_precio('FIJ', 'Fijo', 'ingreso_libre', 'IN', 'F1', false, true, '{ADM,CON}', false, 35)$$), '^42501', 'ni desde Configuración');
select pg_temp.como('c');
select matches(pg_temp.err($$select public.crear_concepto_rapido('egreso', 'Gasto', '61', 'F1', 35)$$), '^P0001: un egreso no lleva monto fijo', 'un egreso no lleva precio');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'Cero', '41', 'F1', 0)$$), '^P0001: tarifa inválida', 'monto cero no');
reset role;
select is((select count(*)::int from app.concepto), 0, 'ningún rechazo dejó un concepto a medias');
set local role authenticated;

select is(public.crear_concepto_rapido('ingreso_libre', 'Credencial ficticia', '41', 'F1', 35), 'OT-0001', 'CON crea con monto fijo');
select is((select concat_ws('|', importe_libre::text, precio_vigente::text, fondo, tiene_regla::text) from public.v_conceptos where codigo = 'OT-0001'),
  'false|35.00|F1|true', 'nace con su precio de hoy, su fondo y su cuenta');
select public.registrar_ingreso('i1', '{"concepto":"OT-0001","importe":35,"pagador":"Persona Ficticia","fondo":"F1"}');
select pg_temp.flush();
reset role;
select is((select string_agg(concat_ws(' ', o.total::text, (select count(*) from app.asiento a where a.operacion_id = o.id)::text), ',')
  from app.operacion o where o.idempotency_key = 'ingreso:i1'), '35.00 1', 'queda listo para cobrarse, con asiento');
set local role authenticated;

select lives_ok($$select public.crear_concepto_con_precio('FIJ', 'Carnet ficticio', 'ingreso_libre', 'IN', null, false, true, '{ADM,CON}', false, 12.5)$$, 'CON crea en Configuración con monto');
select is((select concat_ws('|', importe_libre::text, precio_vigente::text) from public.v_conceptos where codigo = 'FIJ'), 'false|12.50', 'precio fijo vigente');

select * from finish();
rollback;
