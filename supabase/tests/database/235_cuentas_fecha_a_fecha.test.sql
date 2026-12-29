-- Contadora, punto 15: CxC y CxP de fecha a fecha, por la fecha en que nació la deuda. Los totales salen de lo filtrado.
begin;
select plan(7);

insert into auth.users (id, email) values ('a2350000-0000-0000-0000-000000000001', 'con@test.local'), ('a2350000-0000-0000-0000-000000000002', 'adm@test.local');
insert into app.org (id, nombre) values ('a2350000-0000-0000-0000-0000000000f0', 'Org');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('a2350000-0000-0000-0000-0000000000f0', 'a2350000-0000-0000-0000-000000000001', 'CON'),
  ('a2350000-0000-0000-0000-0000000000f0', 'a2350000-0000-0000-0000-000000000002', 'ADM');
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-03-10' $$;
create function pg_temp.como(n int) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a2350000-0000-0000-0000-%s","role":"authenticated"}', lpad(n::text, 12, '0')), true) $$;

select pg_temp.como(2);
select public.abrir_gestion(y) from generate_series(2025, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('a2350000-0000-0000-0000-0000000000f0', 'v0', 'Plan 0', '2025-01-01', 'a2350000-0000-0000-0000-000000000002');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo', 'deudora', 'activo', false), ('14', 'Cuentas por cobrar', 'deudora', 'activo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false), ('31', 'Capital', 'acreedora', 'patrimonio', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'a2350000-0000-0000-0000-0000000000f0';
select public.marcar_cuenta_deuda('14', 'cobrar');
create temp table ids (v uuid);
insert into ids select public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');

select pg_temp.como(1);
create function pg_temp.deuda(p_k text, p_importe numeric) returns jsonb language sql as $$
  select public.crear_obligacion_sin_efectivo(p_k, jsonb_build_object('tipo', 'cobrar', 'persona_id', (select v from ids), 'cuenta', '14',
    'contrapartida', jsonb_build_object('cuenta', '31'), 'moneda', 'BOB', 'importe', p_importe, 'descripcion', p_k)) $$;
select pg_temp.deuda('marzo', 100);
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;
select pg_temp.deuda('junio', 40);

create function pg_temp.lista(p jsonb) returns text language sql as $$
  select concat((select string_agg(f ->> 'descripcion', ',' order by f ->> 'fecha') from jsonb_array_elements(r -> 'filas') f), ' = ', r -> 'totales' -> 0 ->> 'saldo')
  from public.lista_obligaciones(jsonb_build_object('tipo', 'cobrar') || p) r $$;

select is(pg_temp.lista('{}'), 'marzo,junio = 140.00', 'sin fechas, como siempre');
select is(pg_temp.lista('{"desde":"2027-06-16"}'), 'junio = 40.00', 'desde una fecha, ese día incluido, y el total es el de lo filtrado');
select is(pg_temp.lista('{"hasta":"2027-03-10"}'), 'marzo = 100.00', 'hasta una fecha, ese día incluido');
select is(pg_temp.lista('{"desde":"2027-03-10","hasta":"2027-06-16"}'), 'marzo,junio = 140.00', 'de fecha a fecha');
select is(pg_temp.lista('{"desde":"2027-03-11","hasta":"2027-06-15"}'), ' = ', 'entre las dos no nació ninguna');
select is(pg_temp.lista('{"desde":"2027-06-01","estado":"pagada"}'), ' = ', 'se combina con los demás filtros');
select throws_ok($$select public.lista_obligaciones('{"fecha":"2027-01-01"}')$$, 'P0001', null, 'un filtro que no existe se sigue rechazando');

select * from finish();
rollback;
