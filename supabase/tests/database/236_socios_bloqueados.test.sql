-- Socios bloqueados (no se les vende desde la semana actual; lo atrasado sí), y los dos huecos de la revisión del Kardex: condonar tras un
-- cambio de modalidad y la baja con alta de la misma placa. Hoy, en la prueba: 10-jun-2027, semana 24 de la gestión 2027.
begin;
select plan(94);

-- Como la real: en una contingencia manda la fecha del papel.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, current_setting('test.hoy')::date) $$;
select set_config('test.hoy', '2027-06-10', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000b', 'aux-a@test.local'), ('a0000000-0000-0000-0000-00000000000e', 'sec-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000b', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'SEC');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('b') $$;
create function pg_temp.sec() returns void language sql as $$ select pg_temp.como('e') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.lun(n int, g int default 2027) returns date language sql as $$ select app.lunes_de(pg_temp.org(), g, n) $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2024-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Disponible y exigible', 'deudora', 'activo', false), ('111', 'Disponible', 'deudora', 'activo', false),
  ('11101', 'Cajas', 'deudora', 'activo', false), ('1110101', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('11102', 'Bancos', 'deudora', 'activo', false), ('1110201', 'Banco Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false), ('411', 'Ingresos del sindicato', 'acreedora', 'ingreso', false),
  ('41101', 'Hojas', 'acreedora', 'ingreso', false), ('41102', 'Frecuencias', 'acreedora', 'ingreso', false), ('4110101', 'Venta semanal', 'acreedora', 'ingreso', true),
  ('4110102', 'Nivelación actual', 'acreedora', 'ingreso', true), ('4110103', 'Derecho de trabajo', 'acreedora', 'ingreso', true),
  ('4110104', 'Nivelación pasadas', 'acreedora', 'ingreso', true), ('4110201', 'Frecuencia radiomóvil', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo(c, c, '2024-01-01') from unnest(array['ADM', 'FAS']) c;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR', 'OI']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '1110101');
insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta, uso) values
  (pg_temp.org(), 'BCO', 'Banco Bs', 'banco', 'BOB', '1110201', 'Banco ficticio', '0001', 'general');
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV'), ('FRSEM', 'FR'), ('FRANU', 'FR')) c (c, s);
select public.guardar_concepto('DERECHO', 'Derecho de trabajo', 'ingreso_libre', 'OI', null, false, true, true);
select pg_temp.con();
select public.guardar_tarifa(c, f::date, p) from (values ('HOJA', '2024-01-01', 90), ('NIVEL', '2024-01-01', 90),
  ('FRSEM', '2025-01-01', 40), ('FRSEM', '2026-12-28', 50), ('FRANU', '2025-01-01', 600)) t (c, f, p);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2024-01-01', format(
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":30}]}]', a)::jsonb)
from (values ('HOJA', '4110101'), ('NIVEL', '4110102')) x (c, a);
select public.guardar_regla(c, 'entrada', null, '2024-01-01',
  format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total"}]', a)::jsonb)
from (values ('FRSEM', '4110201'), ('FRANU', '4110201'), ('DERECHO', '4110103')) x (c, a);
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL'), ('frecuencia_semanal', 'FRSEM'), ('frecuencia_anual', 'FRANU')) x (u, c);

insert into ids select 'socio', public.guardar_persona(null, 'S-001', 'Persona Ficticia', '1234567', 'natural');
create function pg_temp.veh(p_k text, p_modalidad text, p_placa text, p_2025 int, p_2026 int) returns void language plpgsql as $$
begin
  perform pg_temp.adm();
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('socio'), date '2020-01-01');
  update app.vehiculo set created_at = '2025-01-15' where id = pg_temp.v(p_k);
  perform pg_temp.con();
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2025, p_2025, false, null);
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2026, p_2026, false, null);
end $$;

create function pg_temp.ops() returns int language sql as $$ select count(*)::int from app.operacion $$;
create function pg_temp.hoja(p_k int, p_veh text, p_desde int, p_hasta int default null) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_hojas(%L, %L, %L::date[], null, %s, %s)', pg_temp.k(p_k), pg_temp.v(p_veh),
    array(select pg_temp.lun(n) from generate_series(p_desde, coalesce(p_hasta, p_desde)) n),
    90 * (coalesce(p_hasta, p_desde) - p_desde + 1),
    (select count(*) from generate_series(p_desde, coalesce(p_hasta, p_desde)) n where pg_temp.lun(n) < date_trunc('week', current_setting('test.hoy')::date)::date))) $$;
create function pg_temp.frec(p_k int, p_veh text, p_total numeric, variadic p_lunes date[]) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_frecuencias(%L, %L, %L::date[], %s)', pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, p_total)) $$;
create function pg_temp.bloquear(p_veh text, p_motivo text default 'Deuda de prueba', p_persona text default 'socio') returns text language sql as $$
  select pg_temp.err(format('select public.bloquear_socio(%L, %L, %L)', pg_temp.v(p_persona), pg_temp.v(p_veh), p_motivo)) $$;
create function pg_temp.bloqueado(p_veh text) returns text language sql as $$ select app.bloqueo_de(pg_temp.org(), pg_temp.v(p_veh)) $$;
create function pg_temp.id_bloqueo(p_motivo text) returns uuid language sql as $$ select id from app.bloqueo where motivo = p_motivo and anulado_at is null $$;

-- a y b compran hojas, r es radiomóvil, v volqueta (debe la anual de 2027); x es de otra persona.
insert into ids select 'otro', public.guardar_persona(null, 'S-002', 'Otra Persona', '7654321', 'natural');
select pg_temp.veh('a', 'hoja_ruta', '1001AAA', 52, 52), pg_temp.veh('b', 'hoja_ruta', '1002AAA', 52, 52),
  pg_temp.veh('r', 'radio_movil', '2001RAD', 52, 52), pg_temp.veh('v', 'volqueta', '3001VOL', 52, 0);

-- ============================================================ quién bloquea
select ok(not has_function_privilege('anon', f, 'execute') and has_function_privilege('authenticated', f, 'execute'), f || ': solo authenticated')
from unnest(array['public.bloquear_socio(uuid, uuid, text)', 'public.desbloquear_socio(uuid, text)', 'public.bloqueos(uuid, uuid)']) f;
select ok(not has_table_privilege('authenticated', 'app.bloqueo', 'insert') and not has_table_privilege('authenticated', 'app.bloqueo', 'update'),
  'la tabla no se escribe por fuera de las funciones');
select pg_temp.adm();
select matches(pg_temp.bloquear('a'), '^42501: ', 'ADM no bloquea');
select pg_temp.aux();
select matches(pg_temp.bloquear('a'), '^42501: ', 'AUX no bloquea');
select matches(pg_temp.err('select public.bloqueos()'), '^42501: ', 'ni ve el historial de las fichas');
select pg_temp.con();
select matches(pg_temp.bloquear('a', '  '), '^P0001: escribe el motivo', 'sin motivo no');
select matches(pg_temp.bloquear('a', 'x', 'otro'), '^P0001: ese vehículo no es de esta persona', 'el vehículo tiene que ser suyo');
select is(pg_temp.bloquear('a', 'Debe una multa'), 'ok', 'CON bloquea el vehículo a');
select matches(pg_temp.bloquear('a', 'otra'), '^P0001: ya está bloqueado', 'no se bloquea dos veces');
select is(pg_temp.bloqueado('a') || ' / ' || coalesce(pg_temp.bloqueado('b'), 'libre'), 'Debe una multa / libre', 'solo ese vehículo');

-- ============================================================ hoja de ruta
select pg_temp.adm();
select matches(pg_temp.hoja(1, 'a', 24), '^P0001: vehículo bloqueado \(Debe una multa\)', 'la semana actual no se vende');
select matches(pg_temp.hoja(2, 'a', 25), '^P0001: vehículo bloqueado', 'ni la siguiente');
select matches(pg_temp.hoja(3, 'a', 23, 24), '^P0001: vehículo bloqueado', 'ni mezclada con una atrasada');
select is(pg_temp.ops(), 0, 'nada de eso quedó escrito');
select is(pg_temp.hoja(4, 'a', 1, 3), 'ok', 'las atrasadas sí se cobran');
select is(pg_temp.hoja(5, 'b', 24), 'ok', 'b, de la misma persona, compra la actual');
select pg_temp.con();
create function pg_temp.papel(p_k int, p_fecha date, p_numero text, p_semana int) returns text language sql as $$
  select pg_temp.err(format($f$select public.registrar_contingencia(%L, 'a0000000-0000-0000-0000-00000000000b', %L, 'cobrar_hojas',
    jsonb_build_object('p_clave', %L, 'p_vehiculo', %L, 'p_lunes', array[%L::date], 'p_total_esperado', 90, 'p_atrasadas', 0))$f$,
    p_fecha, p_numero, pg_temp.k(p_k), pg_temp.v('a'), pg_temp.lun(p_semana))) $$;
select matches(pg_temp.papel(6, '2027-06-10', '1', 24), '^P0001: vehículo bloqueado', 'en papel con la fecha del bloqueo, no');
select is(pg_temp.papel(7, '2027-06-09', '2', 24), 'ok', 'vendida en papel antes del bloqueo: se registra');

-- ============================================================ lo que ve la ventanilla y la búsqueda
select pg_temp.adm();
select is(public.cobro_vehiculo(pg_temp.v('a')) ->> 'bloqueo', 'Debe una multa', 'la ventanilla recibe el motivo');
select is((select string_agg((s ->> 'semana') || case when s ? 'bloqueada' then '*' else '' end, ' ' order by (s ->> 'semana')::int)
  from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('a')) -> 'semanas') s where (s ->> 'semana')::int between 22 and 25), '22 23 24* 25*', 'desde la actual, marcadas');
select ok(not public.cobro_vehiculo(pg_temp.v('b')) ? 'bloqueo', 'b no lleva nada');
select is((select string_agg(placa_actual || ' ' || bloqueado, ', ' order by placa_actual) from public.buscar_socios('Persona Ficticia') where placa_actual in ('1001AAA', '1002AAA')),
  '1001AAA true, 1002AAA false', 'la búsqueda marca al bloqueado');

-- ============================================================ frecuencias y anual
select pg_temp.con();
select is(pg_temp.bloquear('r', 'Sanción'), 'ok', 'bloquea el radiomóvil');
select is(pg_temp.bloquear('v', 'Plan de pagos'), 'ok', 'y la volqueta');
select pg_temp.adm();
select is(pg_temp.frec(10, 'r', 100, pg_temp.lun(1), pg_temp.lun(2)), 'ok', 'radiomóvil: las atrasadas sí');
select matches(pg_temp.frec(11, 'r', 1100, variadic array(select pg_temp.lun(n) from generate_series(3, 24) n)), '^P0001: vehículo bloqueado \(Sanción\)', 'hasta la actual, no');
select is(pg_temp.frec(12, 'r', 1050, variadic array(select pg_temp.lun(n) from generate_series(3, 23) n)), 'ok', 'hasta la anterior, sí');
select is(pg_temp.err(format('select public.cobrar_frecuencia_anual(%L, %L, 2026, 600)', pg_temp.k(14), pg_temp.v('v'))), 'ok', 'la anual atrasada sí');
select matches(pg_temp.err(format('select public.cobrar_frecuencia_anual(%L, %L, 2027, 600)', pg_temp.k(13), pg_temp.v('v'))), '^P0001: vehículo bloqueado', 'la anual en curso no');
select matches(public.cobro_vehiculo(pg_temp.v('v')) #>> '{anual,debidas,0,motivo}', '^vehículo bloqueado', 'y la ventanilla dice por qué');

-- ============================================================ baja y alta con la misma placa no levanta el bloqueo
select pg_temp.adm();
select public.dar_baja_vehiculo(pg_temp.v('a'), '2027-06-09', 'prueba');
insert into ids select 'a2', public.registrar_vehiculo('A2', 'hoja_ruta', null, '1001AAA', pg_temp.v('socio'), date '2027-06-10');
select is(pg_temp.bloqueado('a2'), 'Debe una multa', 'el alta con la misma placa sigue bloqueada');

-- ============================================================ persona sin vehículo
insert into ids select 'p', public.registrar_vehiculo('P', 'hoja_ruta', null, '4001PPP', pg_temp.v('otro'), date '2020-01-01');
select pg_temp.con();
select is(pg_temp.err(format($$select public.bloquear_socio(%L, null, 'Cambio de herramienta')$$, pg_temp.v('otro'))), 'ok', 'se bloquea a la persona');
select is(pg_temp.bloqueado('p'), null, 'el que ya tenía no se bloquea');
select pg_temp.adm();
insert into ids select 'q', public.registrar_vehiculo('Q', 'hoja_ruta', null, '4002PPP', pg_temp.v('otro'), date '2020-01-01');
-- en la prueba todo es una sola transacción: el alta posterior se fecha a mano
alter table app.titularidad disable trigger historia;
update app.titularidad set created_at = now() + interval '1 minute' where vehiculo_id = pg_temp.v('q');
alter table app.titularidad enable trigger historia;
select is(pg_temp.bloqueado('q'), 'Cambio de herramienta', 'el que registra después, sí, aunque la fecha escrita sea anterior');
select is(pg_temp.bloqueado('b'), null, 'y no alcanza a otra persona');

-- ============================================================ desbloquear: queda el historial
select pg_temp.con();
select matches(pg_temp.err(format($$select public.desbloquear_socio(%L, ' ')$$, pg_temp.id_bloqueo('Debe una multa'))), '^P0001: escribe el motivo', 'desbloquear también lleva motivo');
select pg_temp.adm();
select matches(pg_temp.err(format($$select public.desbloquear_socio(%L, 'x')$$, pg_temp.id_bloqueo('Debe una multa'))), '^42501: ', 'ADM no desbloquea');
select pg_temp.con();
select is(pg_temp.err(format($$select public.desbloquear_socio(%L, 'Pagó la multa')$$, pg_temp.id_bloqueo('Debe una multa'))), 'ok', 'CON desbloquea');
select is(pg_temp.bloqueado('a2'), null, 'ya no está bloqueado');
select public.guardar_hojas_previas(pg_temp.v('a2'), 2026, 52, false, null);
select pg_temp.adm();
select is(pg_temp.hoja(20, 'a2', 24), 'ok', 'y compra la semana actual');
select pg_temp.adm();
select is((select motivo || ' | ' || levantado_motivo || ' | ' || (levantado_el is not null and persona = 'Persona Ficticia')::text
  from public.bloqueos(p_vehiculo => pg_temp.v('a'))), 'Debe una multa | Pagó la multa | true', 'el historial dice por qué se levantó');
select matches(pg_temp.err($$delete from app.bloqueo$$), '^P0001: ', 'no se borra');
select matches(pg_temp.err($$update app.bloqueo set motivo = 'otro'$$), '^P0001: ', 'ni se edita');
select is((select count(*)::int from app.audit_log where org_id = pg_temp.org() and tabla = 'bloqueo' and accion = 'INSERT'), 5, 'cada bloqueo en la bitácora, también el heredado');

-- ============================================================ no se condona si cambió de modalidad en la gestión
select pg_temp.veh('c', 'hoja_ruta', '1003AAA', 52, 52);
select pg_temp.adm();
update app.vehiculo set modalidad = 'radio_movil' where id = pg_temp.v('c');
update app.vehiculo set modalidad = 'hoja_ruta' where id = pg_temp.v('c');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.condonar_hoja(%L, 2027, 5, true, 'x')$$, pg_temp.v('c'))),
  '^P0001: a este vehículo se le cambió la modalidad desde que empezó la gestión 2027', 'con un cambio en medio no se condona');
select is(pg_temp.err(format($$select public.condonar_hoja(%L, 2027, 5, true, 'x')$$, pg_temp.v('b'))), 'ok', 'sin cambios, sí');

-- ============================================================ baja y alta con la misma placa: lo pagado no se vuelve a deber
select pg_temp.veh('d', 'hoja_ruta', '1004AAA', 52, 52), pg_temp.veh('e', 'hoja_ruta', '1005AAA', 52, 52);
select set_config('test.hoy', '2027-12-20', true); -- semana 52
select pg_temp.adm();
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 52) n), null, 4680, 51)', pg_temp.k(30), pg_temp.v('d'))),
  'ok', 'd compra las 52 de 2027');
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 20) n), null, 1800, 20)', pg_temp.k(31), pg_temp.v('e'))),
  'ok', 'e compra 20');
select set_config('test.hoy', '2028-01-10', true);
select pg_temp.adm();
select public.dar_baja_vehiculo(pg_temp.v('d'), '2028-01-05', 'prueba');
select public.dar_baja_vehiculo(pg_temp.v('e'), '2028-01-05', 'prueba');
insert into ids select 'd2', public.registrar_vehiculo('D2', 'hoja_ruta', null, '1004AAA', pg_temp.v('socio'), date '2028-01-06');
insert into ids select 'e2', public.registrar_vehiculo('E2', 'hoja_ruta', null, '1005AAA', pg_temp.v('socio'), date '2028-01-06');
update app.vehiculo set created_at = '2028-01-06' where id in (pg_temp.v('d2'), pg_temp.v('e2'));
select is((select estado || ' ' || faltante from app.faltante_hojas(pg_temp.org(), pg_temp.v('d2'), 2027)), 'al_dia 0', '2027 la pagó la placa');
select is((select estado || ' ' || faltante from app.faltante_hojas(pg_temp.org(), pg_temp.v('e2'), 2027)), 'falta 32', 'lo que le faltaba al anterior, no las 52');
select pg_temp.adm();
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array[%L::date], null, 90, 0)', pg_temp.k(32), pg_temp.v('d2'), pg_temp.lun(3, 2028))), 'ok', 'd2 compra 2028');
select matches(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array[%L::date], null, 90, 0)', pg_temp.k(33), pg_temp.v('e2'), pg_temp.lun(3, 2028))),
  'faltan 32 hojas de la gestión 2027', 'e2 debe nivelar lo que faltaba');


-- ============================================================ revisión: volqueta que debe el año, baja, y la placa vuelve como hoja de ruta
select set_config('test.hoy', '2027-06-10', true);
create function pg_temp.realta(p_viejo text, p_nuevo text, p_modalidad text, p_placa text) returns text language plpgsql as $$
begin
  perform pg_temp.adm();
  perform set_config('test.hoy', '2028-01-10', true);
  perform public.dar_baja_vehiculo(pg_temp.v(p_viejo), '2028-01-05', 'prueba');
  insert into ids select p_nuevo, public.registrar_vehiculo(upper(p_nuevo), p_modalidad, null, p_placa, pg_temp.v('socio'), date '2028-01-06');
  update app.vehiculo set created_at = '2028-01-06' where id = pg_temp.v(p_nuevo);
  perform set_config('test.hoy', '2027-06-10', true);
  return (select estado || ' ' || faltante from app.faltante_hojas(pg_temp.org(), pg_temp.v(p_nuevo), 2027));
end $$;
create function pg_temp.falta(p_veh text) returns text language sql as $$
  select estado || ' ' || faltante from app.faltante_hojas(pg_temp.org(), pg_temp.v(p_veh), 2027) $$;
select pg_temp.veh('vq', 'volqueta', '3002VOL', 52, 52), pg_temp.veh('hr', 'hoja_ruta', '1006AAA', 52, 52),
  pg_temp.veh('cm', 'camioneta', '4001CAM', 52, 52), pg_temp.veh('rm', 'radio_movil', '2002RAD', 52, 52),
  pg_temp.veh('h3', 'hoja_ruta', '1007AAA', 52, 52);
select is(pg_temp.falta('vq'), 'falta 1', 'la volqueta debe el año');
select is(pg_temp.realta('vq', 'vq2', 'hoja_ruta', '3002VOL'), 'falta 52', 'un año sin pagar no se vuelve una sola semana');
select is(pg_temp.realta('hr', 'hr2', 'volqueta', '1006AAA'), 'falta 1', 'de hojas a volqueta: el año');
select is(pg_temp.realta('cm', 'cm2', 'hoja_ruta', '4001CAM'), 'falta 52', 'camioneta que vuelve a hojas: 52');
select is(pg_temp.realta('rm', 'rm2', 'camioneta', '2002RAD'), 'falta 52', 'radiomóvil que vuelve como camioneta: 52');
select is(pg_temp.realta('h3', 'h4', 'radio_movil', '1007AAA'), 'falta 52', 'hojas que vuelve como radiomóvil: 52');

-- ============================================================ revisión: la placa de otro no perdona deudas
-- A: o1 pagó, cambia de placa y sigue circulando; otra persona se registra con la que dejó y debe 52, también cuando o1 se da de baja.
select pg_temp.veh('o1', 'hoja_ruta', '1008AAA', 52, 52), pg_temp.veh('pg', 'hoja_ruta', '1009AAA', 52, 52), pg_temp.veh('mo', 'hoja_ruta', '1010AAA', 52, 52);
select set_config('test.hoy', '2027-12-20', true); -- semana 52
select pg_temp.adm();
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 52) n), null, 4680, 51)', pg_temp.k(40), pg_temp.v('o1'))),
  'ok', 'o1 paga las 52 de 2027');
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 52) n), null, 4680, 51)', pg_temp.k(41), pg_temp.v('pg'))),
  'ok', 'pg también');
select public.cambiar_placa(pg_temp.v('o1'), '1011AAA', date '2027-06-10', 'prueba');
insert into ids select 'n1', public.registrar_vehiculo('N1', 'hoja_ruta', null, '1008AAA', pg_temp.v('otro'), date '2027-06-11');
update app.vehiculo set created_at = clock_timestamp() where id = pg_temp.v('n1');
select set_config('test.hoy', '2028-01-10', true);
select pg_temp.adm();
select public.dar_baja_vehiculo(pg_temp.v('o1'), '2028-01-05', 'prueba');
select is(pg_temp.falta('n1'), 'falta 52', 'A: la baja de quien cambió de placa no perdona al que usa la que dejó');
-- B: a un deudor se le pone la placa de un vehículo de baja ya pagado: sigue debiendo.
select public.dar_baja_vehiculo(pg_temp.v('pg'), '2028-01-05', 'prueba');
select is(pg_temp.falta('mo'), 'falta 52', 'mo debe 2027');
select public.cambiar_placa(pg_temp.v('mo'), '1009AAA', date '2028-01-10', 'prueba');
select is(pg_temp.falta('mo'), 'falta 52', 'B: cambiarle la placa no le baja la deuda');
-- baja y alta el mismo día: la base no lo deja, no hay caso legítimo que se pierda
select pg_temp.veh('md', 'hoja_ruta', '1012AAA', 52, 52);
select pg_temp.adm();
select public.dar_baja_vehiculo(pg_temp.v('md'), '2028-01-05', 'prueba');
select matches(pg_temp.err(format('select public.registrar_vehiculo(%L, %L, null, %L, %L, %L)', 'MD2', 'hoja_ruta', '1012AAA', pg_temp.v('socio'), '2028-01-05')),
  'ya pertenece a otro vehículo', 'la misma placa no entra el día de la baja');

-- ============================================================ el bloqueo sigue a la placa aunque cambie el titular
select set_config('test.hoy', '2027-06-12', true);
select pg_temp.veh('bp', 'hoja_ruta', '1013AAA', 52, 52);
select pg_temp.con();
select is(pg_temp.bloquear('bp', 'Deuda de la placa'), 'ok', 'bloquea');
select pg_temp.adm();
select public.dar_baja_vehiculo(pg_temp.v('bp'), '2027-06-10', 'prueba');
insert into ids select 'bp2', public.registrar_vehiculo('BP2', 'hoja_ruta', null, '1013AAA', pg_temp.v('otro'), date '2027-06-11');
select is(pg_temp.bloqueado('bp2'), 'Deuda de la placa', 'alta a nombre de otra persona: sigue bloqueada');
select pg_temp.con();
select is((select count(*)::int from public.bloqueos(null, pg_temp.v('bp2')) where levantado_el is null), 1, 'con su propio bloqueo, una sola vez');
select pg_temp.adm();
select public.cambiar_placa(pg_temp.v('bp2'), '1017AAA', date '2027-06-12', 'prueba');
select is(pg_temp.bloqueado('bp2'), 'Deuda de la placa', 'cambiar la placa después no lo suelta');
select pg_temp.con();
select is(pg_temp.err(format('select public.desbloquear_socio(%L, %L)', (select id from app.bloqueo where vehiculo_id = pg_temp.v('bp2') and anulado_at is null), 'pagó')),
  'ok', 'Contabilidad lo levanta');
select is(pg_temp.bloqueado('bp2'), null, 'y queda libre');

-- ============================================================ corregir el titular hacia una persona bloqueada sin vehículo
insert into ids select 'castigado', public.guardar_persona(null, 'S-003', 'Persona Castigada', '1111111', 'natural');
select pg_temp.veh('ct', 'hoja_ruta', '1014AAA', 52, 52);
select pg_temp.con();
select is(pg_temp.err(format('select public.bloquear_socio(%L, null, %L)', pg_temp.v('castigado'), 'Expulsión')), 'ok', 'bloquea a la persona');
select is(pg_temp.bloqueado('ct'), null, 'el vehículo de otro no está bloqueado');
select is(pg_temp.err(format('select public.corregir_titular(%L, %L, null, %L)', pg_temp.v('ct'), pg_temp.v('castigado'), 'mal cargado')), 'ok', 'corrige el titular');
select is(pg_temp.bloqueado('ct'), 'Expulsión', 'el vehículo queda bloqueado');
select is(pg_temp.err(format('select public.desbloquear_socio((select id from app.bloqueo where persona_id = %L and vehiculo_id is null and anulado_at is null), %L)', pg_temp.v('castigado'), 'Regularizó')), 'ok', 'levanta el bloqueo de la persona');
select is(pg_temp.bloqueado('ct'), null, 'y con él, el que se copió al vehículo');

-- ============================================================ semana 52 de un bloqueado: el mensaje no pide venderla
select pg_temp.veh('s5', 'hoja_ruta', '1015AAA', 52, 52);
select pg_temp.con();
select is(pg_temp.bloquear('s5', 'Semana final'), 'ok', 'bloquea s5');
select set_config('test.hoy', '2027-12-20', true);
select pg_temp.adm();
select matches(public.cobro_vehiculo(pg_temp.v('s5'))::text, 'está bloqueado: la semana 52 de 2027 no se vende', 'la ventanilla no pide venderla');
select matches(pg_temp.err(format('select public.nivelar_hojas(%L, %L, 2027, 4590)', pg_temp.k(42), pg_temp.v('s5'))),
  'está bloqueado: la semana 52 de 2027 no se vende', 'ni el cobro');
select set_config('test.hoy', '2027-06-10', true);

-- ============================================================ derecho al trabajo: desde la semana actual no; lo atrasado sí
select public.guardar_centro_costo('FON-BC', 'Bolsa Común', '2024-01-01');
select is(app.configurar_derecho_trabajo(), 1, 'configura el derecho al trabajo');
select set_config('test.hoy', '2027-05-10', true); -- semana 20
select pg_temp.veh('dt', 'hoja_ruta', '1016AAA', 52, 52);
select pg_temp.con();
select public.marcar_derecho_trabajo(pg_temp.v('dt'), true, null, 'carta de prueba');
select set_config('test.hoy', '2027-06-10', true);
select pg_temp.con();
select is(pg_temp.bloquear('dt', 'Sin derecho'), 'ok', 'bloquea al que paga derecho al trabajo');
select pg_temp.adm();
select matches(pg_temp.err(format('select public.cobrar_derecho(%L, %L, array(select pg_temp.lun(n) from generate_series(20, 24) n), 300)', pg_temp.k(50), pg_temp.v('dt'))),
  '^P0001: vehículo bloqueado \(Sin derecho\)', 'con la semana actual no');
select is(pg_temp.err(format('select public.cobrar_derecho(%L, %L, array(select pg_temp.lun(n) from generate_series(20, 23) n), 240)', pg_temp.k(51), pg_temp.v('dt'))),
  'ok', 'las atrasadas sí');
select matches(pg_temp.err(format('select public.cobrar_derecho(%L, %L, array[pg_temp.lun(24)], 60)', pg_temp.k(52), pg_temp.v('dt'))),
  '^P0001: vehículo bloqueado', 'ni sola');

-- ============================================================ lo que hereda la placa sabe del derecho al trabajo
create function pg_temp.marca(p_veh text) returns void language plpgsql as $$
begin
  perform pg_temp.con();
  perform public.marcar_derecho_trabajo(pg_temp.v(p_veh), true, null, 'carta de prueba');
end $$;
create function pg_temp.alta(p_k text, p_modalidad text, p_placa text, p_desde date) returns void language plpgsql as $$
begin
  perform pg_temp.adm();
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('socio'), p_desde);
  update app.vehiculo set created_at = clock_timestamp() + interval '1 second' where id = pg_temp.v(p_k);
end $$;
select set_config('test.hoy', pg_temp.lun(1)::text, true);
select pg_temp.veh('ta', 'hoja_ruta', '1021AAA', 52, 52), pg_temp.veh('tb', 'hoja_ruta', '1022AAA', 52, 52),
  pg_temp.veh('tc', 'hoja_ruta', '1023AAA', 52, 52), pg_temp.veh('td', 'hoja_ruta', '1024AAA', 52, 52), pg_temp.veh('te', 'hoja_ruta', '1025AAA', 52, 52);
select pg_temp.marca(k) from unnest(array['ta', 'tb', 'tc', 'te']) k;
select set_config('test.hoy', '2027-06-10', true); -- semana 24
select pg_temp.adm();
select is(pg_temp.err(format('select public.cobrar_derecho(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 23) n), 1380)', pg_temp.k(60), pg_temp.v('tc'))),
  'ok', 'tc paga derecho 1 a 23');
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 23) n), null, 2070, 23)', pg_temp.k(61), pg_temp.v('td'))),
  'ok', 'td compra hojas 1 a 23');
select public.dar_baja_vehiculo(pg_temp.v('tc'), '2027-06-08', 'prueba');
select public.dar_baja_vehiculo(pg_temp.v('td'), '2027-06-08', 'prueba');
select pg_temp.alta('tc2', 'hoja_ruta', '1023AAA', '2027-06-09'), pg_temp.alta('td2', 'hoja_ruta', '1024AAA', '2027-06-09');
select pg_temp.marca('td2');
select set_config('test.hoy', '2027-12-20', true); -- semana 52
select pg_temp.adm();
select is(pg_temp.err(format('select public.cobrar_derecho(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 52) n), 3120)', pg_temp.k(62), pg_temp.v('te'))),
  'ok', 'te paga derecho todo el año');
select is(pg_temp.realta('ta', 'ta2', 'hoja_ruta', '1021AAA'), 'falta 52', 'derecho sin pagar, vuelve como hoja: debe 52');
select is(pg_temp.realta('tb', 'tb2', 'volqueta', '1022AAA'), 'falta 1', 'como volqueta: el año');
select is(pg_temp.realta('te', 'te2', 'hoja_ruta', '1025AAA'), 'al_dia 0', 'derecho pagado entero: nada');
select set_config('test.hoy', '2028-01-10', true);
select is(pg_temp.falta('tc2'), 'falta 29', 'derecho pagado hasta la 23: debe 29 como hoja');
select is(pg_temp.falta('td2'), 'al_dia 0', 'hojas pagadas hasta la 23 y derecho desde la 24: nada');

select * from finish();
rollback;
