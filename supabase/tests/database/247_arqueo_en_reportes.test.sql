-- Arqueo en Reportes: public.arqueos_periodo. Quién la puede llamar, solo su organización, solo cajas de efectivo,
-- el periodo, los nombres para las firmas y que no escribe nada.
begin;
select plan(22);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-03-20')::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('nadie', 'a0000000-0000-0000-0000-0000000000ff'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol, nombre)
select case when rol = 'ADM-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol,
       case rol when 'CON' then 'Contadora Ficticia' when 'VEN' then 'Delegado Ficticio' end
from quien where rol <> 'nadie';
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', (select id from quien where rol = 'ADM'));
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, 'deudora', 'activo', v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo', false), ('11', 'Caja ingresos', true), ('12', 'Caja del delegado', true), ('15', 'Banco', true)) v (codigo, nombre, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '11');
select public.guardar_caja('IDE', 'Caja del delegado', 'ingresos', 'BOB', '12');
select public.guardar_cuenta_bancaria('BCO', 'Banco ficticio', 'Banco inventado', '1-000', 'BOB', '15');
select public.asignar_caja((select id from quien where rol = 'VEN'), 'ingresos', 'BOB', 'IDE');
select public.guardar_delegado_supervisor('Supervisor Ficticio');
create temp table caja as select codigo, id from app.caja where org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
grant select on caja to authenticated;

-- Un conteo de febrero y uno de marzo en la caja de ingresos.
select pg_temp.como('CON');
select set_config('test.hoy', '2027-02-10', true);
select public.registrar_conteo('c-feb', (select id from caja where codigo = 'ING'), '{}');
select set_config('test.hoy', '2027-03-20', true);
select public.registrar_conteo('c-mar', (select id from caja where codigo = 'ING'), '{"10": 1}');
-- El día 25 se precierra y se cuenta recién el 26.
select set_config('test.hoy', '2027-03-25', true);
select public.precierre_dia('p-25', '2027-03-25');
select set_config('test.hoy', '2027-03-26', true);
select public.registrar_conteo('c-25', (select id from caja where codigo = 'ING'), '{"10": 2}', 'conteo del cierre');
select set_config('test.hoy', '2027-03-20', true);

create function pg_temp.r(p_caja text, p_desde date default null, p_hasta date default null) returns jsonb language sql as $$
  select public.arqueos_periodo((select id from caja where codigo = p_caja), p_desde, p_hasta) $$;
create function pg_temp.fechas(p jsonb) returns text language sql as $$
  select coalesce(string_agg(x ->> 'fecha', ',' order by x ->> 'fecha'), '') from jsonb_array_elements(p -> 'conteos') x $$;

select ok(has_function_privilege('authenticated', 'public.arqueos_periodo(uuid,date,date)', 'execute')
  and not has_function_privilege('anon', 'public.arqueos_periodo(uuid,date,date)', 'execute'), 'solo authenticated');
select is((select provolatile::text from pg_proc where oid = 'public.arqueos_periodo(uuid,date,date)'::regprocedure), 's', 'estable: no escribe');

grant select on quien to authenticated;
grant execute on function pg_temp.como(text), pg_temp.err(text), pg_temp.r(text, date, date), pg_temp.fechas(jsonb) to authenticated;
set local role authenticated;
select pg_temp.como('CON');
select is(pg_temp.fechas(pg_temp.r('ING')), '2027-03-20', 'sin fechas, hoy');
select is(pg_temp.fechas(pg_temp.r('ING', '2027-02-10', '2027-02-10')), '2027-02-10', 'un periodo viejo trae sus conteos');
select is(pg_temp.fechas(pg_temp.r('ING', '2027-03-01', '2027-03-19')), '', 'sin conteos en el periodo');
select is(pg_temp.r('ING') -> 'conteos' -> 0 ->> 'contado', '10.00', 'lo contado');
select is(pg_temp.r('ING', '2027-03-01', '2027-03-19') ->> 'supervisor_nombre', 'Supervisor Ficticio', 'firma el supervisor aunque no se haya contado');
select is(pg_temp.r('IDE') ->> 'del_delegado' || ' ' || (pg_temp.r('IDE') ->> 'supervisor_nombre'), 'true Delegado Ficticio', 'en la caja del delegado firma el delegado');
select matches(pg_temp.err($$select pg_temp.r('BCO')$$), '^P0002', 'un banco no se arquea');
select matches(pg_temp.err($$select pg_temp.r('ING', '2027-01-01', '2027-02-01')$$), '^P0001: el periodo supera 31', 'hasta 31 días');
select matches(pg_temp.err($$select pg_temp.r('ING', '2027-03-21', '2027-03-21')$$), '^P0001: la fecha', 'no hay futuro');

select pg_temp.como('ADM');
select is(pg_temp.fechas(pg_temp.r('ING')), '2027-03-20', 'ADM entra');
select pg_temp.como('VEN');
select is(pg_temp.fechas(pg_temp.r('ING')), '2027-03-20', 'VEN entra');
select pg_temp.como('FIS');
select is(pg_temp.fechas(pg_temp.r('ING')), '2027-03-20', 'FIS entra');
select pg_temp.como('AUX');
select matches(pg_temp.err($$select pg_temp.r('ING')$$), '^42501', 'AUX no entra a Reportes');
select pg_temp.como('SEC');
select matches(pg_temp.err($$select pg_temp.r('ING')$$), '^42501', 'SEC tampoco');
select pg_temp.como('nadie');
select matches(pg_temp.err($$select pg_temp.r('ING')$$), '^42501', 'sin rol, nada');
select pg_temp.como('ADM-B');
select matches(pg_temp.err($$select pg_temp.r('ING')$$), '^P0002', 'otra organización no ve la caja');
select matches(pg_temp.err($$select public.arqueos_periodo(null)$$), '^P0002', 'sin caja');

select pg_temp.como('CON');
select set_config('test.hoy', '2027-03-26', true);
select is(pg_temp.fechas(pg_temp.r('ING', '2027-03-25', '2027-03-25')), '2027-03-26', 'el conteo del día siguiente sale en el día que se contó, con su fecha real');
select is(pg_temp.r('ING', '2027-03-25', '2027-03-25') -> 'conteos' -> 0 ->> 'dia', '2027-03-25', 'y dice de qué día es');
select is(pg_temp.fechas(pg_temp.r('ING', '2027-03-26', '2027-03-26')), '', 'no se repite en el día en que se hizo');

select * from finish();
rollback;
