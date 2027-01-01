begin;
-- Fecha fija: en las primeras semanas de un año, «hoy - 40» caía en la gestión anterior y los correlativos se repetían.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-03-01' $$;
select plan(43);

-- ROL-03: el recibo correcto queda vinculado al anulado. 900 mal cobrados, anulados y vueltos a cobrar por 200.

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'sec-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'SEC'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;

select pg_temp.admb();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Gasto', 'deudora', 'gasto', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Otros ingresos', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('ADM', 'Administración', '2025-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['CB', 'EG']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'CB', null, false, true);
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('EGR', 'salida', null, '2025-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');

create temp table op (k text primary key, id uuid);
create function pg_temp.id(p text) returns uuid language sql as $$ select id from op where k = p $$;
create function pg_temp.n(p text) returns text language sql as $$ select app.recibo_texto(o.serie, o.numero) from app.operacion o where o.id = pg_temp.id(p) $$;
create function pg_temp.reg(p_k text, p_sentido text, p_concepto text, p_imp numeric, p_dias int default 0) returns void language plpgsql as $$
begin
  insert into op values (p_k, app.registrar_operacion(jsonb_build_object('idempotency_key', 'k-' || p_k, 'sentido', p_sentido, 'caja', 'ING', 'fecha', (pg_temp.hoy() - p_dias)::text,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', p_concepto, 'importe', p_imp))), true));
  set constraints all immediate; set constraints all deferred;
end $$;
create function pg_temp.fila(p text) returns jsonb language sql as $$
  select f from jsonb_array_elements(public.correcciones()) f where f -> 'original' ->> 'id' = pg_temp.id(p)::text $$;
create function pg_temp.saldo(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_cuenta $$;

-- ============================================================ 900 − 900 + 200
select pg_temp.reg('previo', 'entrada', 'LIBRE', 10, 41);
select pg_temp.reg('mal', 'entrada', 'LIBRE', 900, 40);
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('previo'))$$, 'P0001', 'El recibo CB 000002 no es un recibo anulado: primero hay que anularlo.', 'sin anular no hay corrección');
select pg_temp.con();
select lives_ok($$select public.anular_recibos(array[pg_temp.id('mal')], 'eran 200')$$, 'se anula un recibo de otro mes');
select is((select fecha from app.operacion where revierte_a = pg_temp.id('mal')), pg_temp.hoy(), 'el inverso va con fecha de hoy: el mes del original no cambia');
select throws_ok($$select public.anular_recibos(array[pg_temp.id('mal')], 'otra vez')$$, 'P0001', null, 'no se revierte dos veces');
select pg_temp.adm();
select pg_temp.reg('bien', 'entrada', 'LIBRE', 200);
select pg_temp.reg('gasto', 'salida', 'EGR', 5);
select pg_temp.con();
select is(pg_temp.fila('mal') -> 'correcto', 'null'::jsonb, 'sin vincular: todavía no tiene correcto');
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), '123')$$, 'P0001', 'Escribe el recibo con sus letras y su número, como sale impreso: HR-2027-000123.', 'el número va con sus letras');
select lives_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('bien'))$$, 'la contadora vincula el correcto');
select is((pg_temp.fila('mal') #>> '{original,total}')::numeric - 900 + (pg_temp.fila('mal') #>> '{correcto,total}')::numeric, 200::numeric, '900 − 900 + 200');
select is(pg_temp.saldo('41'), -210::numeric, 'en el libro: 10 de antes y 200 del correcto');
select is((select count(*)::int from app.asiento a where a.operacion_id in (pg_temp.id('mal'), pg_temp.id('bien')) or a.operacion_id = (select id from app.operacion where revierte_a = pg_temp.id('mal'))), 3,
  'tres asientos: original, inverso y correcto');
select lives_ok($$select public.vincular_correccion(pg_temp.id('mal'), ' cb-' || (select numero from app.operacion where id = pg_temp.id('bien')))$$, 'vale en minúsculas, con guion y sin ceros');
select is((select f ->> 'registro' from jsonb_array_elements(public.bitacora('Cajas y recibos', null, null, null, null, 50) -> 'filas') f where f ->> 'objeto' = 'Recibo correcto de uno anulado' limit 1),
  'CB 000002 (' || extract(year from pg_temp.hoy() - 40) || ')', 'queda en la bitácora con el número del recibo');

-- ============================================================ rechazos
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('previo'))$$, 'P0001', 'El recibo CB 000001 se registró antes que el anulado: no puede ser su corrección.', 'uno anterior no corrige');
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('gasto'))$$, 'P0001', 'Uno es una entrada de dinero y el otro una salida: no se corrigen entre sí.', 'un gasto no corrige un cobro');
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), (select app.recibo_texto(serie, numero) from app.operacion where revierte_a = pg_temp.id('mal')))$$, 'P0001', null, 'la anulación no es el correcto');
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), 'CB 999')$$, 'P0001', 'No hay un recibo CB-000999.', 'el correcto existe');
select lives_ok($$select public.vincular_correccion(pg_temp.id('mal'), (select app.comprobante(serie, numero, fecha) from app.operacion where id = pg_temp.id('bien')))$$, 'vale con el año, como sale impreso');
select is(pg_temp.fila('mal') -> 'correcto' ->> 'id', pg_temp.id('bien')::text, 'y encuentra el mismo recibo');
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), 'CB-2001-000003')$$, 'P0001', 'No hay un recibo CB-2001-000003.', 'el mismo número de otro año no vale');
select throws_ok($$select public.vincular_correccion(null, pg_temp.n('bien'))$$, 'P0002', 'Recibo no encontrado.', 'el anulado existe');

-- ============================================================ el correcto también se anula, y se quita el vínculo
select public.anular_recibos(array[pg_temp.id('bien')], 'eran 250');
select is(pg_temp.fila('mal') #>> '{correcto,anulado}', 'true', 'si el correcto se anula, se ve');
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('bien'))$$, 'P0001', null, 'uno anulado no sirve como correcto');
select pg_temp.adm();
select pg_temp.reg('final', 'entrada', 'LIBRE', 250);
-- La anulación de un saldo de apertura no es la corrección de un recibo: no ocupa la lista.
insert into op values ('ap', app.registrar_operacion(jsonb_build_object('idempotency_key', 'k-ap', 'sentido', 'entrada', 'caja', 'ING', 'fecha', pg_temp.hoy()::text,
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 1))), true));
set constraints all immediate; set constraints all deferred;
alter table app.operacion disable trigger user;
update app.operacion set origen = 'arqueo_ajuste' where id = pg_temp.id('ap');
alter table app.operacion enable trigger user;
select app.anular_operacion(pg_temp.id('ap'), pg_temp.hoy(), 'prueba');
select is(pg_temp.fila('ap'), null, 'la anulación de un ajuste no sale en la lista');
select lives_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('final')), public.vincular_correccion(pg_temp.id('bien'), pg_temp.n('final'))$$, 'un correcto reemplaza a varios anulados');
select public.vincular_correccion(pg_temp.id('bien'), null);
select is(pg_temp.fila('bien') -> 'correcto', 'null'::jsonb, 'el vínculo se puede quitar');

-- ============================================================ periodo cerrado y permisos
alter table app.periodo disable trigger periodo_sin_adelantar;
update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
select throws_ok($$select public.anular_recibos(array[pg_temp.id('final')], 'mes cerrado')$$, 'P0001', null, 'con el mes cerrado hay que reabrirlo para anular');
select pg_temp.aux();
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('final'))$$, '42501', null, 'la auxiliar no vincula');
select throws_ok($$select public.correcciones()$$, '42501', null, 'ni las ve');
select pg_temp.admb();
select is(public.correcciones(), '[]'::jsonb, 'otro sindicato no ve nada');
select throws_ok($$select public.vincular_correccion(pg_temp.id('mal'), pg_temp.n('final'))$$, 'P0002', 'Recibo no encontrado.', 'ni toca recibos ajenos');

-- ============================================================ COM-02: del recibo a su asiento
reset role;
create function pg_temp.asi(p text) returns uuid language sql as $$ select a.id from app.asiento a where a.operacion_id = pg_temp.id(p) $$;
create function pg_temp.comp(p text) returns text language sql as $$ select app.comprobante(o.serie, o.numero, o.fecha) from app.operacion o where o.id = pg_temp.id(p) $$;
select pg_temp.con();
select is(public.asiento_de_recibo(pg_temp.id('previo')::text), pg_temp.asi('previo'), 'desde una lista, con el id de la operación');
select is(public.asiento_de_recibo(pg_temp.comp('previo')), pg_temp.asi('previo'), 'con el número impreso');
select is(public.asiento_de_recibo('  ' || lower(pg_temp.n('previo')) || ' '), pg_temp.asi('previo'), 'sin el año, en minúsculas y con espacios');
select is(public.asiento_de_recibo(pg_temp.comp('mal')), pg_temp.asi('mal'), 'un recibo anulado también se encuentra');
select is(public.asiento_ficha(public.asiento_de_recibo(pg_temp.comp('mal'))) -> 'revertido_por' ->> 'id',
  (select a.id::text from app.asiento a where a.revierte_a = pg_temp.asi('mal')), 'y su asiento lleva al de la anulación');
select throws_ok($$select public.asiento_de_recibo('CB-2024-000002')$$, 'P0002', 'No hay un recibo CB-2024-000002.', 'el mismo número de otro año no vale');
select throws_ok($$select public.asiento_de_recibo('hola')$$, 'P0001', null, 'lo que no es un recibo se explica');
select throws_ok($$select public.asiento_de_recibo(null)$$, 'P0001', null, 'vacío también');
select pg_temp.aux();
select throws_ok($$select public.asiento_de_recibo('CB-2027-000001')$$, '42501', null, 'la auxiliar no entra a los asientos');
select pg_temp.admb();
select throws_ok($$select public.asiento_de_recibo(pg_temp.id('previo')::text)$$, 'P0002', 'Recibo no encontrado.', 'otra organización no lo encuentra');
select pg_temp.adm();
update app.periodo set estado = 'abierto' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and pg_temp.hoy() between fecha_inicio and fecha_fin;
select public.guardar_concepto('SINREG', 'Sin asiento todavía', 'ingreso_libre', 'CB', null, false, true);
select pg_temp.reg('sinasi', 'entrada', 'SINREG', 5);
select throws_like(format('select public.asiento_de_recibo(%L)', pg_temp.id('sinasi')), '%todavía no tiene asiento%', 'un recibo sin contabilizar lo dice');
select public.anular_recibos(array[pg_temp.id('sinasi')], 'no iba');
set constraints all immediate; set constraints all deferred;
select throws_like(format('select public.asiento_de_recibo(%L)', pg_temp.id('sinasi')), '%se anuló antes de contabilizarse%', 'anulado sin contabilizar: no manda a contabilizar algo que ya no se contabiliza');
select pg_temp.reg('viejo', 'entrada', 'LIBRE', 1, 400);
select cmp_ok((select a.fecha from app.asiento a where a.id = public.asiento_de_recibo(pg_temp.n('viejo'))), '>', pg_temp.hoy() - 365,
  'con el mismo número en dos años, sin el año vale el de fecha más reciente aunque el otro se registró después');

select * from finish();
rollback;
