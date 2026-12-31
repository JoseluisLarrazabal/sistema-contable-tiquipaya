-- CTO, 30-dic: condonar semanas «Por venir». Hoy, en la prueba: 10-jun-2027, semana 24 de la gestión 2027. Fixture de la prueba 233.
begin;
select plan(42);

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

-- «cuenta D|H importe» de los asientos de un cobro, sumados por cuenta.
create function pg_temp.asientos(p_k int) returns text language sql as $$
  select string_agg(x.codigo || case when x.n > 0 then ' D ' || x.n else ' H ' || -x.n end, ' | ' order by x.codigo)
  from (select c.codigo, sum(l.debe - l.haber) as n from app.operacion o join app.asiento s on s.operacion_id = o.id
        join app.asiento_linea l on l.asiento_id = s.id join app.cuenta c on c.id = l.cuenta_id
        where o.grupo_id = pg_temp.k(p_k) group by c.codigo having sum(l.debe - l.haber) <> 0) x $$;
create function pg_temp.haber(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.falta(p_k text, p_g int) returns text language sql as $$
  select estado || ' ' || faltante from app.faltante_hojas(pg_temp.org(), pg_temp.v(p_k), p_g) $$;
create function pg_temp.ops() returns int language sql as $$ select count(*)::int from app.operacion $$;

-- Hoja de ruta: a debe 1 hoja de 2026 (47 de 48), b no debe nada anterior. r radiomóvil, v volqueta.
select pg_temp.veh('a', 'hoja_ruta', '1001AAA', 52, 47), pg_temp.veh('b', 'hoja_ruta', '1002AAA', 52, 52),
  pg_temp.veh('r', 'radio_movil', '2001RAD', 52, 52), pg_temp.veh('s', 'radio_movil', '2002RAD', 52, 52), pg_temp.veh('v', 'volqueta', '3001VOL', 52, 0);

create function pg_temp.cond(p_k text, p_n int, p_si boolean default true, p_motivo text default 'Enfermedad certificada', p_g int default 2027) returns text language sql as $$
  select pg_temp.err(format('select public.condonar_hoja(%L, %s, %s, %L, %L)', pg_temp.v(p_k), p_g, p_n, p_si, p_motivo)) $$;
create function pg_temp.hoja(p_k int, p_veh text, p_semana int, p_total numeric default 90) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_hojas(%L, %L, array[%L]::date[], null, %s, %s)', pg_temp.k(p_k), pg_temp.v(p_veh), pg_temp.lun(p_semana), p_total, (p_semana < 24)::int)) $$;
create function pg_temp.kdx(p_veh text, p_g int default 2027) returns jsonb language sql as $$ select public.kardex_vehiculo(pg_temp.v(p_veh), p_g) $$;
create function pg_temp.sem(p_veh text, p_n int) returns jsonb language sql as $$ select x from jsonb_array_elements(pg_temp.kdx(p_veh) -> 'semanas') x where (x ->> 'semana')::int = p_n $$;
create function pg_temp.sin_comprar(p_veh text) returns text language sql as $$
  select concat_ws(' ', x ->> 'sin_comprar', x ->> 'condonadas', (x -> 'semanas' ->> 0)) from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') x
  where x ->> 'vehiculo_id' = pg_temp.v(p_veh)::text $$;
create function pg_temp.contable() returns text language sql as $$
  select (select count(*) from app.asiento) || ' ' || (select count(*) from app.obligacion) || ' ' || pg_temp.ops() || ' ' || (select coalesce(sum(ultimo), 0) from app.serie) $$;

select pg_temp.veh('f', 'hoja_ruta', '1003AAA', 52, 52), pg_temp.veh('g', 'hoja_ruta', '1004AAA', 52, 52), pg_temp.veh('h', 'hoja_ruta', '1005AAA', 52, 52);
select pg_temp.adm();
select public.guardar_concepto('DT', 'Derecho al trabajo', 'ingreso_restringido', 'OI', null, false, true, false, '{ADM,CON}');
select pg_temp.con();
select public.guardar_tarifa('DT', '2024-01-01', 30);
select pg_temp.adm();
select public.guardar_regla('DT', 'entrada', null, '2024-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"4110103","importe":"total"}]');
select public.fijar_uso_concepto('derecho_trabajo', 'DT');
insert into app.org (id, nombre) values ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into auth.users (id, email) values ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.usuario_rol (org_id, user_id, rol) values ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');

-- Lo que el vehículo debe hoy y lo que le falta para el mínimo de la gestión.
create function pg_temp.hoy_debe(p_veh text) returns text language sql as $$
  select concat_ws(' ', c ->> 'debe', c ->> 'faltan', c ->> 'minimo', pg_temp.falta(p_veh, 2027))
  from app.cobro_hoja_cuenta(pg_temp.org(), pg_temp.v(p_veh), app.hoy(pg_temp.org())) c $$;
create function pg_temp.ofrecida(p_veh text, p_n int) returns text language sql as $$
  select coalesce((select coalesce(x ->> 'condonada', 'libre') from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'semanas') x
    where (x ->> 'semana')::int = p_n and (x ->> 'gestion')::int = 2027), 'no está') $$;
create function pg_temp.cobra(p_k int, p_veh text, p_semanas int[], p_atrasadas int) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_hojas(%L, %L, %L::date[], null, %s, %s)', pg_temp.k(p_k), pg_temp.v(p_veh),
    array(select pg_temp.lun(n) from unnest(p_semanas) n), 90 * cardinality(p_semanas), p_atrasadas)) $$;

-- ============================================================ no baja lo que se debe hoy ni pone al día antes de tiempo
select pg_temp.con();
create temp table antes as select pg_temp.hoy_debe('f') as d, pg_temp.contable() as c, pg_temp.kdx('f') -> 'resumen' as r;
select is(count(*) filter (where pg_temp.cond('f', n) = 'ok'), 28::bigint, 'se condonan las 28 que vienen (25 a 52)') from generate_series(25, 52) n;
select is(pg_temp.hoy_debe('f'), (select d from antes), 'debe y falta lo mismo que antes');
select is(pg_temp.contable(), (select c from antes), 'sin asiento, cuenta por cobrar, operación ni número de recibo');
select is(pg_temp.sem('f', 25) ->> 'estado', 'condonada', 'el kardex la muestra condonada');
select is(pg_temp.sem('f', 25) -> 'condonacion' ->> 'motivo', 'Enfermedad certificada', 'con su motivo');
select is((pg_temp.kdx('f') -> 'resumen' ->> 'por_venir')::int, (select (r ->> 'por_venir')::int - 28 from antes), 'salen de «por venir»');
select is(pg_temp.kdx('f') -> 'nivelacion' ->> 'condonadas', '0', 'la cuenta del mínimo todavía no las suma');
select is((select x ->> 'condonadas' from jsonb_array_elements(public.elegibilidad_canaston(2027) -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v('f')::text), '0',
  'ni la lista del Canastón');
select is(pg_temp.sin_comprar('f'), '24 0 1', '«sin comprar» no cambia');

-- ============================================================ Cobrar no la ofrece ni por adelantado, y el orden no se traba
select pg_temp.adm();
select is(pg_temp.ofrecida('f', 25), 'true', 'la 25 llega marcada como condonada');
select matches(pg_temp.cobra(1, 'f', array[24, 25], 0), '^P0001: la semana 25 de 2027 está condonada', 'no se cobra por adelantado');
select is(pg_temp.cobra(2, 'f', array[24], 0), 'ok', 'la actual se cobra sola');
select pg_temp.con();
select is(pg_temp.cond('g', 10), 'ok', 'g: condonada una pasada en medio');
select is(pg_temp.cond('g', 25), 'ok', 'y la que viene');
select pg_temp.adm();
select is(pg_temp.cobra(3, 'g', array[9, 11, 24], 2), 'ok', 'se cobra a los dos lados y la actual');

-- ============================================================ cuando llega su semana, cuenta
select set_config('test.hoy', '2027-06-24', true); -- semana 26
select is(pg_temp.kdx('f') -> 'nivelacion' ->> 'condonadas', '2', 'la 25 y la 26 ya cuentan');
select is((select count(*)::int from app.hojas_semanas_debidas(pg_temp.org(), app.hoy(pg_temp.org()), pg_temp.v('g')) x where x.semana in (25, 26)), 1, 'g debe la 26 y no la 25');
select is(pg_temp.cobra(4, 'g', array[24 - 1, 26], 1), 'ok', 'la condonada de en medio no traba el cobro');
select set_config('test.hoy', '2027-06-10', true);

-- ============================================================ pagada por adelantado, y volver
select is(pg_temp.cobra(5, 'h', array[24, 25], 0), 'ok', 'h paga la actual y la siguiente');
select pg_temp.con();
select matches(pg_temp.cond('h', 25), '^P0001: la semana 25 de 2027 está pagada', 'una pagada por adelantado no se condona');
select is(pg_temp.cond('h', 30), 'ok', 'h: condonada la 30');
select is(pg_temp.cond('h', 30, false, 'Volvió a trabajar'), 'ok', 'y se quita');
select is(pg_temp.sem('h', 30) ->> 'estado', 'por_venir', 'queda «Por venir», no «Sin comprar»');

-- ============================================================ límites
select matches(pg_temp.cond('f', 3, true, 'x', 2028), '^P0001: la semana 3 de 2028 es de una gestión que no empezó', 'no la gestión que viene');
select lives_ok(format('select public.bloquear_socio(%L, %L, %L)', pg_temp.v('socio'), pg_temp.v('h'), 'prueba'), 'h bloqueado');
select pg_temp.con();
select is(pg_temp.cond('h', 31), 'ok', 'a un bloqueado también se le condona');
select pg_temp.adm();
select lives_ok(format('select public.dar_baja_vehiculo(%L, %L, %L)', pg_temp.v('g'), '2027-06-09', 'prueba'), 'g de baja');
select pg_temp.con();
select matches(pg_temp.cond('g', 40), '^P0001: el vehículo no estaba en servicio la semana 40', 'de baja no se le condona lo que viene');
select matches(pg_temp.err(format('select public.marcar_derecho_trabajo(%L, true, %L, %L)', pg_temp.v('f'), pg_temp.lun(30), 'prueba')),
  '^P0001: la semana 30 de 2027 está condonada: quítale la condonación en el Kardex', 'el derecho al trabajo no pisa lo condonado');
select pg_temp.veh('d', 'hoja_ruta', '1006AAA', 52, 52);
select pg_temp.con();
select is(pg_temp.err(format('select public.marcar_derecho_trabajo(%L, true, %L, %L)', pg_temp.v('d'), pg_temp.lun(24), 'prueba')), 'ok', 'd paga derecho al trabajo');
select matches(pg_temp.cond('d', 30), '^P0001: la semana 30 de 2027 paga derecho al trabajo', 'no se condona');
select pg_temp.adm();
select matches(pg_temp.cond('f', 45, false, 'x'), '^42501: ', 'solo Contabilidad: ADM no');
select set_config('request.jwt.claims', '{"sub":"b0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
select matches(pg_temp.cond('f', 45, false, 'x'), '^P0002: vehículo no encontrado', 'otra organización no');

-- ============================================================ cambiar de titular con semanas condonadas por delante
select set_config('request.jwt.claims', null, true);
select pg_temp.veh('t', 'hoja_ruta', '1007AAA', 52, 52);
select pg_temp.adm();
insert into ids select 'otro', public.guardar_persona(null, 'S-002', 'Otra Persona Ficticia', '7654321', 'natural');
select pg_temp.con();
select is(pg_temp.cond('t', 10) || pg_temp.cond('t', 30) || pg_temp.cond('t', 31), 'okokok', 't: una que ya llegó y dos por venir');
create function pg_temp.transfiere(p_fecha date) returns text language sql as $$
  select pg_temp.err(format('select public.transferir_vehiculo(%L, %L, %L, %L)', pg_temp.v('t'), pg_temp.v('otro'), p_fecha, 'venta')) $$;
select pg_temp.adm();
select matches(pg_temp.transfiere('2027-06-10'), '^P0001: Este vehículo tiene semanas condonadas .*\(semana 30 de 2027, 31 de 2027\)', 'no se transfiere, y dice cuáles');
select matches(pg_temp.err(format('select public.corregir_titular(%L, %L, null, %L)', pg_temp.v('t'), pg_temp.v('otro'), 'estaba mal')),
  '^P0001: Este vehículo tiene semanas condonadas', 'ni corrigiendo el titular');
select is(pg_temp.err(format('select public.corregir_titular(%L, %L, %L, %L)', pg_temp.v('t'), pg_temp.v('socio'), '2020-02-01', 'fecha mal')), 'ok', 'corregir solo la fecha, sí');
select lives_ok(format('select public.dar_baja_vehiculo(%L, %L, %L)', pg_temp.v('t'), '2027-06-09', 'prueba'), 't de baja');
create function pg_temp.reactiva(p_persona text) returns text language sql as $$
  select pg_temp.err(format('select public.reactivar_vehiculo(%L, %L, %L, %L, %L)', pg_temp.v('t'), '1007AAA', pg_temp.v(p_persona), '2027-06-10', 'vuelve')) $$;
select matches(pg_temp.reactiva('otro'), '^P0001: Este vehículo tiene semanas condonadas', 'reactivar a nombre de otro, tampoco');
select is(pg_temp.reactiva('socio'), 'ok', 'al mismo titular, sí');
select pg_temp.con();
select is(pg_temp.cond('t', 30, false, 'cambia de dueño') || pg_temp.cond('t', 31, false, 'cambia de dueño'), 'okok', 'Contabilidad quita las que vienen');
select pg_temp.adm();
select set_config('test.hoy', '2027-06-24', true);
select is(pg_temp.transfiere('2027-06-24'), 'ok', 'con la que ya llegó condonada, se transfiere');
select set_config('test.hoy', '2027-06-10', true);

select * from finish();
rollback;
