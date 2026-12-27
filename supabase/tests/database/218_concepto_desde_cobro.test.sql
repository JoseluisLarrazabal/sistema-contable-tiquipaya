-- «Otro…»: el concepto se crea con su cuenta y su fondo en una sola llamada, solo ADM y CON, y lo cobrado con él tiene asiento.
begin;
select plan(21);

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
select pg_temp.como('d');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'Cosa', '41', 'F1')$$), '^42501', 'AUX no crea conceptos');

select pg_temp.como('c');
select is(public.crear_concepto_rapido('ingreso_libre', '  Rifa ficticia ', '41', 'F1'), 'OT-0001', 'CON crea un ingreso');
select pg_temp.como('a');
select is(public.crear_concepto_rapido('egreso', 'Gasto ficticio', '61', 'F1'), 'OT-0002', 'ADM crea un egreso');
select is((select concat_ws('|', nombre, naturaleza, serie, fondo, importe_libre::text, activo::text, roles_habilitados::text, tiene_regla::text) from public.v_conceptos where codigo = 'OT-0001'),
  'Rifa ficticia|ingreso_libre|IN|F1|true|true|{ADM,CON}|true', 'queda con su serie, su fondo, importe libre y su regla');
select is((select concat_ws('|', naturaleza, serie, fondo, tiene_regla::text) from public.v_conceptos where codigo = 'OT-0002'), 'egreso|EG|F1|true', 'el egreso, serie EG');
reset role;
select is((select string_agg(concat_ws(' ', r.sentido, l.lado, l.cuenta_codigo, l.caja_ref, l.con_fondo::text), ', ' order by r.sentido, l.n)
  from app.regla_contable r join app.regla_linea l on l.regla_id = r.id join app.concepto k on k.id = r.concepto_id where k.codigo in ('OT-0001', 'OT-0002')),
  'entrada debe origen false, entrada haber 41 true, salida debe 61 true, salida haber origen false', 'las reglas son las de Configuración');
set local role authenticated;

-- Nada queda a medias: si la cuenta no sirve, no hay concepto.
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'A', '4', 'F1')$$), '^P0001: la cuenta 4 no es imputable', 'no una cuenta de grupo');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'A', '42', 'F1')$$), '^P0001: la cuenta 42 no es imputable o está desactivada', 'ni apagada');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'A', '61', 'F1')$$), '^P0001: elige una cuenta de ingreso', 'un ingreso no va a un gasto');
select matches(pg_temp.err($$select public.crear_concepto_rapido('egreso', 'A', '41', 'F1')$$), '^P0001: elige una cuenta de gasto', 'ni un egreso a un ingreso');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'A', '43', 'F1')$$), '^P0001: elige una cuenta de ingreso en bolivianos', 'ni en dólares');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', '  ', '41', 'F1')$$), '^P0001: escribe el nombre', 'sin nombre no');
select matches(pg_temp.err($$select public.crear_concepto_rapido('material', 'A', '41', 'F1')$$), '^P0001: aquí solo se crean', 'ni otro tipo');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'A', '41', 'NOHAY')$$), '^P0002', 'ni con un fondo que no existe');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'A', '41', null)$$), '^P0001: elige el fondo', 'sin fondo no');
select matches(pg_temp.err($$select public.crear_concepto_rapido('ingreso_libre', 'RIFA FICTICIA', '41', 'F1')$$), '^P0001: ya hay un concepto con ese nombre', 'ni dos veces el mismo nombre');
reset role;
select is((select count(*)::int from app.concepto), 2, 'ningún rechazo dejó un concepto');
set local role authenticated;

-- Cuenta que exige persona: el concepto la pide al cobrar.
select public.crear_concepto_rapido('ingreso_libre', 'Con persona', '44', 'F1');
select is((select exige_persona from public.v_conceptos where codigo = 'OT-0003'), true, 'la cuenta que exige persona deja el concepto pidiéndola');

-- Listo para cobrar: el recibo tiene asiento.
select public.registrar_ingreso('i1', '{"concepto":"OT-0001","importe":25,"pagador":"Persona Ficticia","fondo":"F1"}');
select pg_temp.flush();
reset role;
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id where o.idempotency_key = 'ingreso:i1'), 1, 'lo cobrado tiene asiento');

set local role authenticated;
select public.registrar_egreso('e1', '{"caja":"ING","concepto":"OT-0002","importe":10,"beneficiario":"Persona Ficticia","glosa":"prueba","respaldo":"sin respaldo","fondo":"F1"}');
select pg_temp.flush();
-- Pasado 9999 el código crece, y uno escrito en minúsculas también cuenta.
select public.guardar_concepto('ot-9999', 'Puesto a mano', 'ingreso_libre', 'IN', null, false, true, true, '{ADM,CON}', false, true);
select is(public.crear_concepto_rapido('ingreso_libre', 'Después del 9999', '41', 'F1'), 'OT-10000', 'OT-10000, sin recortar');
reset role;
select is((select string_agg(concat_ws(' ', c.codigo, l.debe::text, l.haber::text), ', ' order by l.debe desc)
  from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.operacion o on o.id = a.operacion_id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where o.idempotency_key = 'egreso:e1'), '61 10.00 0.00, 11 0.00 10.00', 'el egreso creado con «Otro…» tiene asiento: gasto contra caja');

select * from finish();
rollback;
