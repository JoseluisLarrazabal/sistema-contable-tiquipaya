-- Mínimo de 27 hojas (desde 2027) para quien entró después del 1 de julio, 52 con 12 o más por completar, y medio Canastón.
-- El reloj se simula con app.hoy(uuid): 1-dic-2027.
begin;
select plan(23);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-12-01', true);

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'); -- antigua: 2026 también se calcula
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('c') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.flush() returns void language plpgsql as $$ begin set constraints all immediate; set constraints all deferred; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.adm();
select public.abrir_gestion(g) from generate_series(2026, 2028) g;
select is((select string_agg(concat_ws(' ', g.anio, p.margen_hojas, coalesce(p.minimo_hojas_nuevo::text, '-')), ', ' order by g.anio)
  from app.parametro_gestion p join app.gestion g on g.id = p.gestion_id), '2026 12 -, 2027 11 27, 2028 11 27',
  'las reglas nuevas rigen desde 2027; 2026 sigue igual');

-- ---------------------------------------------------------------- lo mínimo para entregar un Canastón
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values (pg_temp.org(), 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Multas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp);
select public.configurar_serie('IN', 'IN', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('MULTA', 'Multa', 'ingreso_libre', 'IN', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('MULTA', 'entrada', null, '2025-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select pg_temp.con();
select public.fijar_requisito_concepto('MULTA', 'multa');
insert into ids select 'juan', public.guardar_persona(null, 'S-1', 'Juan Prueba', '1111', 'natural');

-- Un vehículo: cargado al sistema el 15-ene-2027 (created_at), y en el sindicato desde p_desde (su primera placa y titular).
create function pg_temp.veh(p_k text, p_desde date, p_modalidad text default 'hoja_ruta', p_placa text default null) returns void language plpgsql as $$
begin
  insert into ids select p_k, public.registrar_vehiculo('V' || upper(p_k), p_modalidad, null, coalesce(p_placa, upper(replace(p_k, '_', ''))), pg_temp.v('juan'), p_desde);
  update app.vehiculo set created_at = '2027-01-15' where id = pg_temp.v(p_k);
end $$;
create function pg_temp.prev(p_k text, p_n int, p_g int default 2027) returns void language sql as $$
  select public.guardar_hojas_previas(pg_temp.v(p_k), p_g, p_n, false, 'fixture') $$;

-- ---------------------------------------------------------------- 30-jun, 1-jul y 2-jul con 0, 10, 26, 27, 40, 41, 47, 48 y 52 compradas
create temp table ns (i int primary key, n int);
insert into ns select row_number() over (order by n), n from unnest(array[0, 10, 26, 27, 40, 41, 47, 48, 52]) n;
create temp table dias (d text primary key, fecha date);
insert into dias values ('a', '2027-06-30'), ('b', '2027-07-01'), ('c', '2027-07-02');
select pg_temp.veh(d || ns.i, fecha) from dias cross join ns;
select pg_temp.prev(d || ns.i, ns.n) from dias cross join ns;
create function pg_temp.fila(p_d text, p_col text) returns int[] language sql as $$
  select array_agg(case p_col when 'faltante' then f.faltante else f.minimo end order by ns.i)
  from ns cross join lateral app.faltante_hojas_a(pg_temp.org(), pg_temp.v(p_d || ns.i), 2027) f $$;
select is(pg_temp.fila('a', 'faltante'), '{52,42,26,25,12,7,1,0,0}', '30-jun: con 40 faltan 12, completa 52; con 41, 48');
select is(pg_temp.fila('b', 'faltante'), '{52,42,26,25,12,7,1,0,0}', '1-jul: igual, la regla es «después del 1 de julio»');
select is(pg_temp.fila('c', 'faltante'), '{27,17,1,0,0,0,0,0,0}', '2-jul: mínimo 27');
select is(pg_temp.fila('c', 'minimo'), '{27,27,27,27,27,27,27,48,48}', '2-jul: quien llega al mínimo normal cumple con ese, no con 27');

-- ---------------------------------------------------------------- cuándo entró: la fecha real, no la de carga
select pg_temp.veh('tarde', '2020-01-01');
update app.vehiculo set created_at = '2027-09-01' where id = pg_temp.v('tarde');
select pg_temp.prev('tarde', 10);
select is((select faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('tarde'), 2027)), 42, 'cargado en septiembre pero antiguo: debe 42, no 17');

-- Baja y alta con la misma placa. La placa vieja circuló en la gestión: no es nuevo. Si salió antes de la gestión, sí.
select pg_temp.veh('viejo1', '2020-01-01', 'hoja_ruta', 'MISMA1');
select pg_temp.veh('viejo2', '2020-01-01', 'hoja_ruta', 'MISMA2');
update app.vehiculo_placa set vigente_hasta = case when vehiculo_id = pg_temp.v('viejo1') then date '2027-03-01' else date '2026-06-01' end
  where vehiculo_id in (pg_temp.v('viejo1'), pg_temp.v('viejo2'));
update app.titularidad set vigente_hasta = case when vehiculo_id = pg_temp.v('viejo1') then date '2027-03-01' else date '2026-06-01' end
  where vehiculo_id in (pg_temp.v('viejo1'), pg_temp.v('viejo2'));
select pg_temp.veh('alta1', '2027-08-01', 'hoja_ruta', 'MISMA1');
select pg_temp.veh('alta2', '2027-08-01', 'hoja_ruta', 'MISMA2');
select is((select array[faltante, minimo] from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('alta1'), 2027)), '{52,52}', 'baja y alta con la misma placa: no es un vehículo nuevo');
select is((select array[faltante, minimo] from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('alta2'), 2027)), '{27,27}', 'la placa salió antes de la gestión: entra como nuevo');

-- ---------------------------------------------------------------- 2026 sin cambios, y las otras modalidades
select pg_temp.veh('g26a', '2020-01-01');
select pg_temp.veh('g26n', '2026-08-01');
select pg_temp.prev('g26a', 40, 2026), pg_temp.prev('g26n', 10, 2026);
update app.vehiculo set created_at = '2026-01-15' where id in (pg_temp.v('g26a'), pg_temp.v('g26n'));
select is((select array[faltante, minimo] from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('g26a'), 2026)), '{8,48}', '2026: con 40 sigue debiendo 8');
select is((select array[faltante, minimo] from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('g26n'), 2026)), '{42,52}', '2026: no hay mínimo de vehículo nuevo');
select pg_temp.veh('rad', '2027-08-01', 'radio_movil'), pg_temp.veh('cam', '2027-08-01', 'camioneta');
select pg_temp.prev('rad', 10), pg_temp.prev('cam', 40);
select is((select array[faltante, minimo] from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('rad'), 2027)), '{42,52}', 'radiomóvil: sin cambios');
select is((select array[faltante, minimo] from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('cam'), 2027)), '{12,52}', 'camioneta: sin cambios');

-- ---------------------------------------------------------------- con las hojas condonadas al ingreso a medio año (KAR-09: hojas previas)
select pg_temp.veh('k', '2027-08-01');
select pg_temp.prev('k', 4);
select pg_temp.con();
select public.registrar_ingreso('op' || n, jsonb_build_object('concepto', 'MULTA', 'importe', 1, 'pagador', 'Ficticio ' || n), true) from generate_series(1, 3) n;
select pg_temp.flush();
create function pg_temp.niv(p_k text, p_n int, p_op int) returns void language sql as $$
  insert into app.kardex_cobro (org_id, operacion_id, vehiculo_id, tipo, gestion, cantidad)
  select pg_temp.org(), o.id, pg_temp.v(p_k), 'nivelacion', 2027, p_n from app.operacion o where o.idempotency_key = 'ingreso:op' || p_op $$;
alter table app.kardex_cobro disable trigger user;
select pg_temp.niv('k', 22, 1);
select is((select array[faltante, base, nivelado, minimo] from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('k'), 2027)), '{1,4,22,27}',
  '4 condonadas y 22 pagadas: falta 1. Las condonadas cuentan una sola vez');
select pg_temp.niv('k', 1, 2);
select is((select faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('k'), 2027)), 0, 'con la 23.ª cumple los 27');

-- Pagada como hoja de ruta y hoy camioneta: la otra modalidad se juzga con el mismo mínimo de hoja (27 si es nuevo).
select pg_temp.veh('mn', '2027-08-01', 'camioneta');
select pg_temp.niv('mn', 27, 3);
select is((select estado from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('mn'), 2027)), 'al_dia', 'nuevo con 27 hojas que pasó a camioneta: al día');
alter table app.kardex_cobro enable trigger user;

-- ---------------------------------------------------------------- el Canastón: medio o entero
select pg_temp.adm();
insert into app.requisito_previo (org_id, persona_id, gestion, requisito, motivo)
select pg_temp.org(), pg_temp.v('juan'), 2027, r, 'fixture' from unnest(array['cuota_sindical', 'pro_canaston']) r;
create function pg_temp.can(p_k text) returns text language sql as $$
  select concat_ws(' ', e ->> 'estado', e ->> 'medio') from jsonb_array_elements(public.elegibilidad_canaston(2027) -> 'vehiculos') e where e ->> 'vehiculo_id' = pg_temp.v(p_k)::text $$;
select is(array[pg_temp.can('c4'), pg_temp.can('c5'), pg_temp.can('c7'), pg_temp.can('c8'), pg_temp.can('a8'), pg_temp.can('c3')],
  array['elegible true', 'elegible true', 'elegible true', 'elegible false', 'elegible false', 'no_elegible false'],
  'nuevo con 27, 40 y 47: medio; nuevo con 48: entero; antiguo con 48: entero; 26: no cumple');
select is(public.elegibilidad_canaston(2027) ->> 'minimo_nuevo', '27', 'la lista dice el mínimo del vehículo nuevo');
select is(public.entregar_canaston(pg_temp.v('c4'), 2027) ->> 'medio', 'true', 'entrega: medio Canastón');
select is(public.entregar_canaston(pg_temp.v('c8'), 2027) ->> 'medio', 'false', 'entrega: entero');
select is((select string_agg(e.medio::text, ',' order by e.medio) from app.canaston_entrega e), 'false,true', 'queda guardado cuál fue');
select is((select (e -> 'entrega' ->> 'medio') from jsonb_array_elements(public.elegibilidad_canaston(2027) -> 'vehiculos') e where e ->> 'vehiculo_id' = pg_temp.v('c4')::text),
  'true', 'y la lista lo muestra después de entregado');

-- ---------------------------------------------------------------- el número sale de la gestión
update app.parametro_gestion p set minimo_hojas_nuevo = 30 from app.gestion g where g.id = p.gestion_id and g.anio = 2027;
select is((select faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('c4'), 2027)), 3, 'con el mínimo en 30, al de 27 le faltan 3');
update app.parametro_gestion p set minimo_hojas_nuevo = null from app.gestion g where g.id = p.gestion_id and g.anio = 2027;
select is((select faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('c4'), 2027)), 25, 'sin mínimo de vehículo nuevo, la regla normal');

select * from finish();
rollback;
