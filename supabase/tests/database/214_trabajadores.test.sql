begin;
select plan(45);

-- PLA-01: trabajadores, contratos por fecha, conceptos y parámetros. Personas e importes inventados.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-03-15'::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'),
  ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.probar(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
insert into app.persona (id, org_id, codigo, nombre, documento, tipo) values
  ('c0000000-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'T1', 'Ana Prueba', '1001', 'natural'),
  ('c0000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001', 'E1', 'Empresa Prueba', '1002', 'juridica');

create function pg_temp.alta(p_persona int, p_ingreso date, p_haber numeric) returns text language sql as $$
  select pg_temp.probar(format('select public.registrar_trabajador(%L, %L, %L, %L)', 'c0000000-0000-0000-0000-00000000000' || p_persona, p_ingreso, 'Portería', p_haber)) $$;
create function pg_temp.t(p_campo text) returns jsonb language sql as $$ select public.trabajadores() -> 0 -> p_campo $$;
create function pg_temp.id() returns uuid language sql as $$ select id from app.trabajador order by fecha_ingreso limit 1 $$;
create function pg_temp.contrato(p_desde date, p_cargo text, p_haber numeric) returns text language sql as $$
  select pg_temp.probar(format('select public.guardar_trabajador_contrato(%L, %L, %L, %L)', pg_temp.id(), p_desde, p_cargo, p_haber)) $$;
create function pg_temp.fechas(p_ingreso date, p_retiro date, p_quitar boolean default false) returns text language sql as $$
  select pg_temp.probar(format('select public.guardar_trabajador_fechas(%L, %L, %L, %L)', pg_temp.id(), p_ingreso, p_retiro, p_quitar)) $$;

-- ============================================================ quién
create function pg_temp.entra(p_rol text) returns text language plpgsql as $$
begin
  perform pg_temp.como(p_rol);
  return concat_ws(' ', left(pg_temp.probar('select public.trabajadores()'), 5), left(pg_temp.probar('select public.planilla_configuracion()'), 5),
    left(pg_temp.alta(1, '2027-01-01', 100), 5), left(pg_temp.probar($q$select public.guardar_parametro_laboral('SMN', '2027-01-01', 1)$q$), 5));
end $$;
select is(pg_temp.entra(q.rol), '42501 42501 42501 42501', q.rol || ' no ve ni registra trabajadores') from quien q where q.rol in ('AUX', 'SEC', 'VEN', 'FIS') order by q.rol;
select ok(not has_table_privilege('authenticated', t, 'select, insert, update, delete'), t || ': sin acceso directo')
from unnest(array['app.trabajador', 'app.trabajador_contrato', 'app.planilla_concepto', 'app.parametro_laboral']) t;

-- ============================================================ alta
select pg_temp.como('CON');
select matches(pg_temp.alta(2, '2027-01-01', 100), 'persona natural', 'una empresa no es trabajadora');
select matches(pg_temp.alta(1, '2027-01-01', -1), 'haber básico', 'sin haber negativo');
select is(pg_temp.alta(1, '2024-02-10', 3000), 'ok', 'alta: el ingreso puede ser anterior al sistema, cuenta la antigüedad');
select matches(pg_temp.alta(1, '2027-01-01', 3000), 'ya está registrada', 'no dos veces a la vez');

-- ============================================================ cargo y haber con historia
select is(pg_temp.contrato('2027-04-01', 'Secretaría', 3600), 'ok', 'un aumento desde abril');
select is(jsonb_array_length(pg_temp.t('contratos')), 2, 'el contrato anterior se conserva');
select is(pg_temp.t('haber'), '3000.00'::jsonb, 'hoy rige el de antes');
select is((app.trabajador_contrato_al('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.id(), '2027-04-30')).haber_basico, 3600.00, 'en abril, el nuevo');
select is(pg_temp.contrato('2027-04-01', 'Secretaría', 3700), 'ok', 'la misma fecha');
select is((select count(*) || ' ' || max(haber_basico) from app.trabajador_contrato), '2 3700.00', 'corrige ese contrato, sin agregar otro');
select matches(pg_temp.contrato('2024-02-09', 'X', 1), 'desde su ingreso', 'no antes del ingreso');

-- ============================================================ retiro y fechas
select matches(pg_temp.fechas(null, '2026-12-31'), 'de 2027 en adelante', 'sin retiros anteriores al sistema');
select is(pg_temp.fechas(null, '2027-05-31'), 'ok', 'se retira');
select is(pg_temp.fechas(null, null), 'ok', 'guardar sin fecha de retiro');
select is(pg_temp.t('retiro') #>> '{}', '2027-05-31', 'no la borra');
select is(pg_temp.fechas(null, null, true), 'ok', 'quitarla se pide aparte');
select is(pg_temp.t('retiro'), 'null'::jsonb, 'y queda sin retiro');
select matches(pg_temp.fechas('2027-04-01', null), 'antes de ese ingreso', 'el ingreso no salta un cambio de haber');
select is(pg_temp.fechas('2024-03-01', null), 'ok', 'se corrige el ingreso');
select is((select min(desde) from app.trabajador_contrato), '2024-03-01'::date, 'el primer contrato se mueve con el ingreso');
select is(pg_temp.fechas(null, '2027-05-31'), 'ok', 'se retira otra vez');
select matches(pg_temp.alta(1, '2027-05-31', 4000), 'ya está registrada', 'no vuelve a entrar el día en que todavía trabaja');
select is(pg_temp.alta(1, '2027-07-01', 4000), 'ok', 'y puede volver a entrar después');
select matches(pg_temp.fechas(null, null, true), 'se cruza con otro periodo', 'quitar el primer retiro cruzaría los dos periodos');

-- ============================================================ conceptos y parámetros
create function pg_temp.concepto(p_codigo text, p_nombre text, p_clase text, p_modo text, p_nuevo boolean) returns text language sql as $$
  select pg_temp.probar(format('select public.guardar_planilla_concepto(%L, %L, %L, %L, true, %L)', p_codigo, p_nombre, p_clase, p_modo, p_nuevo)) $$;
create function pg_temp.parametro(p_codigo text, p_desde date, p_valor numeric) returns text language sql as $$
  select pg_temp.probar(format('select public.guardar_parametro_laboral(%L, %L, %L)', p_codigo, p_desde, p_valor)) $$;
select is((select count(*)::int from app.parametro_laboral) + (select count(*)::int from app.planilla_concepto), 0, 'ningún parámetro ni concepto viene puesto');
select is(pg_temp.concepto('aporte', 'Aporte inventado', 'descuento', 'porcentaje', true), 'ok', 'un concepto en porcentaje; el código queda en mayúsculas');
select matches(pg_temp.concepto('APORTE', 'Otro', 'descuento', 'fijo', true), 'Ya hay un concepto con el código', 'uno nuevo no pisa a otro');
select matches(pg_temp.concepto('APORTE', 'Aporte inventado', 'ingreso', 'porcentaje', false), 'no pasa de sumar a descontar', 'no cambia de signo');
select matches(pg_temp.concepto('SMN', 'Mínimo', 'ingreso', 'fijo', true), 'parámetro fijo', 'ni usa el código de un parámetro');
select matches(pg_temp.parametro('INVENTADO', '2027-01-01', 5), 'de la lista', 'solo parámetros conocidos o conceptos en porcentaje');
select matches(pg_temp.parametro('APORTE', '2027-01-01', 101), 'porcentaje va de 0 a 100', 'un porcentaje no pasa de 100');
select matches(pg_temp.parametro('SMN', '2026-12-01', 2500), 'de 2027 en adelante', 'nada anterior a 2027');
select is(pg_temp.parametro('APORTE', '2027-01-01', 10) || pg_temp.parametro('APORTE', '2027-03-01', 12), 'okok', 'dos vigencias');
select is(app.parametro_laboral_al('aaaaaaaa-0000-0000-0000-000000000001', 'APORTE', '2027-02-28') || ' ' || app.parametro_laboral_al('aaaaaaaa-0000-0000-0000-000000000001', 'APORTE', '2027-03-01'),
  '10.000000 12.000000', 'cada fecha toma su valor');

-- ============================================================ bitácora y otra organización
create function pg_temp.en_bitacora(p_rol text) returns int language plpgsql as $$
begin
  perform pg_temp.como(p_rol);
  return (select count(*) from jsonb_array_elements(public.bitacora(p_limite => 200) -> 'filas') f where f ->> 'objeto' in ('trabajador', 'contrato de trabajador'));
end $$;
select is(pg_temp.en_bitacora('VEN') + pg_temp.en_bitacora('FIS'), 0, 'el delegado y fiscalización no ven sueldos en la bitácora');
select pg_temp.como('CON');
select ok(exists (select 1 from jsonb_array_elements(public.bitacora(p_limite => 200) -> 'filas') f where f ->> 'objeto' = 'contrato de trabajador' and f ->> 'registro' like 'Ana Prueba · %'),
  'Contabilidad ve el cambio con el nombre de la persona');
select pg_temp.como('ADM-B');
select is(public.trabajadores(), '[]'::jsonb, 'otra organización no ve nada');

select * from finish();
rollback;
