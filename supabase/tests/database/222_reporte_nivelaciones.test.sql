-- REP-05 «Nivelaciones por periodo» y el aviso de arqueo de la barra. Gestión 2027: la semana 1 empieza el lunes 28-dic-2026.
begin;
select plan(29);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-06-10', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'), ('a0000000-0000-0000-0000-0000000000e2', 'ven-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e2', 'VEN'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.ven() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000e2') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on all functions in schema pg_temp to authenticated;
select pg_temp.adm();
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie('HR', 'HR', 0), public.configurar_serie('NV', 'NV', 0), public.configurar_serie('FR', 'FR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.asignar_caja(u.user_id, 'ingresos', 'BOB', 'ING') from app.usuario_rol u where u.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and u.rol in ('CON', 'AUX');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2024-01-01', 90);
select public.guardar_tarifa('NIVEL', '2024-01-01', 90);
select public.guardar_tarifa('FRSEM', '2024-01-01', 50);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIVEL', 'FRSEM']) c;
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');

insert into ids select 'socio', public.guardar_persona(null, 'S-001', 'Persona Ficticia', '1234567', 'natural');
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), x.modalidad, null, x.placa, (select v from ids where k = 'socio'), date '2020-01-01')
from (values ('uno', 'hoja_ruta', '1001AAA'), ('dos', 'hoja_ruta', '1002AAA'), ('atr', 'hoja_ruta', '1003AAA'), ('radio', 'radio_movil', '1004AAA')) x (k, modalidad, placa);
update app.vehiculo set created_at = '2026-01-15' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.con();
-- uno y dos deben 4 y 2 semanas de 2026; atr está al día; radio debe la 52 de 2026, que es frecuencia atrasada y no nivelación.
select public.guardar_hojas_previas(pg_temp.v(x.k), 2026, x.n, false, null) from (values ('uno', 44), ('dos', 46), ('atr', 52), ('radio', 51)) x (k, n);

select public.guardar_hojas_previas(pg_temp.v('radio'), 2025, 0, true, 'fixture');
-- 10-jun: nivelación de «uno» (se anulará el 15) y la semana atrasada de la radiomóvil.
select public.nivelar_hojas(pg_temp.k(1), pg_temp.v('uno'), 2026, 360);
select pg_temp.flush();
select public.cobrar_frecuencias(pg_temp.k(2), pg_temp.v('radio'), array[app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2026, 52)], 50);
select pg_temp.flush();
-- 15-jun: se anula la de «uno»; «dos» nivela y se anula el mismo día; «atr» paga 3 semanas atrasadas y la 25 con hoja.
select set_config('test.hoy', '2027-06-15', true);
select app.anular_operacion((select o.id from app.operacion o where o.grupo_id = pg_temp.k(1)), '2027-06-15', 'prueba');
select pg_temp.flush();
select public.nivelar_hojas(pg_temp.k(3), pg_temp.v('dos'), 2026, 180);
select pg_temp.flush();
select app.anular_operacion((select o.id from app.operacion o where o.grupo_id = pg_temp.k(3) and o.revierte_a is null), '2027-06-15', 'prueba');
select pg_temp.flush();
select public.cobrar_hojas(pg_temp.k(4), pg_temp.v('atr'),
  (select array_agg(app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', 2027, n) order by n) from unnest(array[1, 2, 3, 25]) n), null, 360, 3);
select pg_temp.flush();

-- ============================================================ el reporte
create temp table r (k text primary key, j jsonb);
grant all on r to authenticated;
set local role authenticated;
select pg_temp.con();
insert into r values ('todo', public.reporte_nivelaciones('2027-06-01', '2027-06-15')), ('solo10', public.reporte_nivelaciones('2027-06-10', '2027-06-10')),
  ('solo15', public.reporte_nivelaciones('2027-06-15', '2027-06-15')), ('ing', public.reporte_ingresos('2027-06-01', '2027-06-15')),
  ('ing10', public.reporte_ingresos('2027-06-10', '2027-06-10')), ('ing15', public.reporte_ingresos('2027-06-15', '2027-06-15'));
reset role;

create function pg_temp.filas(p text) returns setof text language sql as $$
  select concat_ws('|', f ->> 'fecha', f ->> 'placa', f ->> 'cantidad', f ->> 'bs', f ->> 'anulado', (f ->> 'anula' is not null)::text)
  from r, jsonb_array_elements(r.j -> 'filas') f where r.k = p $$;
create function pg_temp.concepto(p text, p_cod text) returns numeric language sql as $$
  select coalesce(sum((c ->> 'bs')::numeric), 0) from r, jsonb_array_elements(r.j -> 'grupos') g, jsonb_array_elements(g -> 'conceptos') c
  where r.k = p and c ->> 'codigo' = p_cod $$;
create function pg_temp.total(p text) returns numeric language sql as $$ select (j -> 'total' ->> 'bs')::numeric from r where k = p $$;

select results_eq($$select pg_temp.filas('todo') order by 1$$, $$values
  ('2027-06-10|1001AAA|4.0000|360.00|true|false'),
  ('2027-06-15|1002AAA|2.0000|180.00|true|false'), ('2027-06-15|1003AAA|3.0000|270.00|false|false')$$,
  'periodo completo: las anuladas dentro salen marcadas una vez; no salen la hoja ni la anulación');
select is(pg_temp.total('todo'), 270.00, 'las anuladas no suman');
select is((select (j -> 'total' ->> 'cantidad')::numeric from r where k = 'todo'), 3::numeric, 'ni sus semanas');
select is((select string_agg(concat_ws('|', r.k, coalesce(x ->> 'gestion', 'actual'), x ->> 'frecuencia', x ->> 'cantidad', x ->> 'bs'), ' ' order by r.k)
  from r, jsonb_array_elements(r.j -> 'resumen') x where r.k in ('todo', 'solo10')),
  'solo10|2026|false|4.0000|360.00 todo|actual|false|3.0000|270.00', 'el resumen separa la gestión actual de cada gestión pasada');
select results_eq($$select pg_temp.filas('solo10') order by 1$$, $$values
  ('2027-06-10|1001AAA|4.0000|360.00|false|false')$$, 'anulada después del periodo: en su periodo cuenta');
select results_eq($$select pg_temp.filas('solo15') order by 1$$, $$values
  ('2027-06-15|1001AAA|-4.0000|-360.00|false|true'), ('2027-06-15|1002AAA|2.0000|180.00|true|false'), ('2027-06-15|1003AAA|3.0000|270.00|false|false')$$,
  'la anulación de un recibo de antes sale en negativo, con el recibo que anula');
select is((select f -> 'semanas' from r, jsonb_array_elements(j -> 'filas') f where k = 'todo' and f ->> 'placa' = '1003AAA'),
  '[{"gestion": 2027, "semana": 1}, {"gestion": 2027, "semana": 2}, {"gestion": 2027, "semana": 3}]'::jsonb, 'semanas atrasadas: constan cuáles');
select is((select concat_ws('|', f ->> 'gestiones', f ->> 'semanas', f ->> 'titular', f ->> 'concepto', f ->> 'recibo') from r, jsonb_array_elements(j -> 'filas') f
  where k = 'solo10' and f ->> 'placa' = '1001AAA'), '[2026]|Persona Ficticia|Nivelación de hojas|NV 000001', 'por cantidad: gestión nivelada, sin semanas');
select is((select f -> 'gestiones' from r, jsonb_array_elements(j -> 'filas') f where k = 'solo15' and f ->> 'placa' = '1001AAA'), '[2026]'::jsonb,
  'la fila negativa toma la gestión de su original');

-- ============================================================ cuadra con «Ingresos por documento»
select is((select sum((f ->> 'bs')::numeric) filter (where not (f ->> 'anulado')::boolean) from r, jsonb_array_elements(j -> 'filas') f where k = 'todo' and f ->> 'concepto' = 'Nivelación de hojas'),
  pg_temp.concepto('ing', 'NIVEL'), 'periodo completo: mismo total del concepto de nivelación');
select is(pg_temp.total('solo10'), pg_temp.concepto('ing10', 'NIVEL'), 'el 10-jun también');
select is(pg_temp.total('solo15'), pg_temp.concepto('ing15', 'NIVEL'), 'y el 15-jun, con la anulación en negativo');
select is(pg_temp.concepto('ing10', 'FRSEM'), 50.00, 'la semana atrasada de la radiomóvil está en el concepto de su frecuencia');

-- ============================================================ quién y qué periodo
set local role authenticated;
select pg_temp.admb();
select is(public.reporte_nivelaciones('2027-06-01', '2027-06-15') -> 'filas', '[]'::jsonb, 'otra organización no ve nada');
select pg_temp.ven();
select is(jsonb_array_length(public.reporte_nivelaciones('2027-06-01', '2027-06-15') -> 'filas'), 3, 'el delegado lo mira, como los demás reportes de ingresos');
select pg_temp.aux();
select is(pg_temp.err($$select public.reporte_nivelaciones()$$), '42501', 'AUX no');
select pg_temp.con();
select is(pg_temp.err($$select public.reporte_nivelaciones('2027-06-16', '2027-06-16')$$), 'P0001', 'no admite fechas futuras');
select is(pg_temp.err($$select public.reporte_nivelaciones('2026-01-01', '2027-06-15')$$), 'P0001', 'ni más de 366 días');

-- ============================================================ la campana
select is((select string_agg(nombre, ',') from public.cajas_sin_arqueo()), 'Caja ingresos Bs', 'movimientos hoy y sin arqueo: avisa');
select is((select count(*) from (select pg_temp.admb()) x, lateral public.cajas_sin_arqueo()), 0::bigint, 'otra organización: nada');
select pg_temp.ven();
select is(pg_temp.err($$select * from public.cajas_sin_arqueo()$$), '42501', 'quien no cuenta no tiene aviso');
select pg_temp.aux();
select is((select count(*) from public.cajas_sin_arqueo()), 1::bigint, 'AUX: su caja asignada');
select pg_temp.con();
select public.cerrar_arqueo((public.registrar_conteo('arq-1', (select id from public.cajas_arqueo()), '{}'::jsonb) ->> 'conteo_id')::uuid, 'prueba');
select is((select count(*) from public.cajas_sin_arqueo()), 0::bigint, 'con el arqueo de hoy cerrado no avisa');
reset role;
select set_config('test.hoy', '2027-06-16', true);
set local role authenticated;
select is((select count(*) from public.cajas_sin_arqueo()), 0::bigint, 'un día sin movimientos tampoco');
-- El martes se cuenta y se cierra el lunes: ese arqueo no vale por el martes.
select lives_ok($$select public.cerrar_arqueo((public.registrar_conteo('arq-2', (select id from public.cajas_arqueo()), '{}'::jsonb, 'Conteo del día anterior') ->> 'conteo_id')::uuid, 'prueba')
  from public.precierre_dia('pre-1', '2027-06-15')$$, 'precierre y arqueo del día anterior');
select public.nivelar_hojas(pg_temp.k(5), pg_temp.v('dos'), 2026, 180);
select is((select count(*) from public.cajas_sin_arqueo()), 1::bigint, 'con cobros de hoy, avisa aunque hoy se haya cerrado el arqueo de ayer');
-- Se cierra el arqueo de hoy en un precierre y se reabre el día: ese conteo ya no sirve.
select public.reabrir_dia('rea-1', (select p.id from app.precierre p where p.fecha = '2027-06-15'), 'prueba');
create temp table hoy_pre as select (public.precierre_dia('pre-2', '2027-06-16') ->> 'id') as id;
select public.cerrar_arqueo((public.registrar_conteo('arq-3', (select id from public.cajas_arqueo()), '{}'::jsonb, 'Conteo de hoy') ->> 'conteo_id')::uuid, 'prueba');
select is((select count(*) from public.cajas_sin_arqueo()), 0::bigint, 'arqueado en el precierre de hoy: no avisa');
reset role;
select public.reabrir_dia('rea-2', (select p.id from app.precierre p where p.fecha = '2027-06-16'), 'falta un recibo');
select is((select count(*) from public.cajas_sin_arqueo()), 1::bigint, 'reabierto el día, hay que contar de nuevo');
select pg_temp.flush();
alter table app.operacion disable trigger user; -- solo en la prueba: un pase verdadero pide configurar el cierre entero
update app.operacion set origen = 'cierre_pase' where grupo_id = pg_temp.k(5);
alter table app.operacion enable trigger user;
select is((select count(*) from public.cajas_sin_arqueo()), 0::bigint, 'el pase a banco del cierre no pide arqueo');

select * from finish();
rollback;
