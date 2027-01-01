-- «Falta pagar»: la lista de hojas dice lo mismo que la ventanilla. Hoy, en la prueba: 10-jun-2027, semana 24 de la gestión 2027.
begin;
select plan(30);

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

-- La cuenta de la ventanilla y la fila de la lista, en la misma forma.
create function pg_temp.fila(p_veh text) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.hojas_reporte() -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v(p_veh)::text $$;
create function pg_temp.lista(p_veh text) returns text language sql as $$
  select coalesce(string_agg((d ->> 'semana') || case when d ? 'derecho' then 'D' else '' end, ' ' order by (d ->> 'semana')::int), '')
  from jsonb_array_elements(pg_temp.fila(p_veh) -> 'debe') d where d ->> 'gestion' = '2027' $$;
create function pg_temp.cuenta(p_veh text) returns jsonb language sql as $$ select public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'cuenta' $$;
-- Lo que la rejilla muestra atrasado o actual, sin pagar ni condonar ni bloqueado.
create function pg_temp.rejilla(p_veh text, p_desde int default 1) returns text language sql as $$
  select coalesce(string_agg(s ->> 'semana', ' ' order by (s ->> 'semana')::int), '')
  from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'semanas') s
  where s ->> 'gestion' = '2027' and (s ->> 'semana')::int between p_desde and 24 and s ->> 'recibo' is null and not s ? 'condonada' and not s ? 'bloqueada' $$;
create function pg_temp.rango(a int, b int) returns text language sql as $$ select string_agg(n::text, ' ' order by n) from generate_series(a, b) n $$;

select ok(not has_function_privilege('anon', 'public.hojas_reporte(date, date)', 'execute'), 'anónimo no lee la lista');

-- a: al día en 2026, paga 1 a 3 y una condonada; m: entra a mitad de año; e: debe 2026; k: bloqueado; x: de baja; d: derecho al trabajo.
select pg_temp.veh('a', 'hoja_ruta', '1001AAA', 52, 52), pg_temp.veh('e', 'hoja_ruta', '1002AAA', 52, 30),
  pg_temp.veh('k', 'hoja_ruta', '1003AAA', 52, 52), pg_temp.veh('x', 'hoja_ruta', '1004AAA', 52, 52),
  pg_temp.veh('d', 'hoja_ruta', '1005AAA', 52, 52), pg_temp.veh('r', 'radio_movil', '2001RAD', 52, 52);
select pg_temp.adm();
insert into ids select 'm', public.registrar_vehiculo('M', 'hoja_ruta', null, '1006AAA', pg_temp.v('socio'), pg_temp.lun(20));
select is(pg_temp.hoja(1, 'a', 1, 3), 'ok', 'a paga tres');
select pg_temp.con();
select public.condonar_hoja(pg_temp.v('a'), 2027, 5, true, 'prueba');
select public.bloquear_socio(pg_temp.v('socio'), pg_temp.v('k'), 'Debe una multa');
select public.guardar_centro_costo('FON-BC', 'Bolsa Común', '2024-01-01');
select app.configurar_derecho_trabajo();
-- el derecho rige desde la semana en que se marca o después: se marca «en» la semana 11
select set_config('test.hoy', pg_temp.lun(11)::text, true);
select public.marcar_derecho_trabajo(pg_temp.v('d'), true, pg_temp.lun(11), 'carta de prueba');
select set_config('test.hoy', '2027-06-10', true);
select pg_temp.adm();
select public.dar_baja_vehiculo(pg_temp.v('x'), '2027-06-09', 'prueba');

select is(pg_temp.lista('a'), '4 ' || pg_temp.rango(6, 24), 'sin las pagadas ni la condonada, con la semana en curso');
select is(pg_temp.lista('a'), pg_temp.rejilla('a'), 'lo mismo que la rejilla de cobro');
select is((pg_temp.cuenta('a') ->> 'debe')::int, 20, 'y la cuenta de la ventanilla');
select is(concat_ws(' ', pg_temp.cuenta('a') ->> 'minimo', pg_temp.cuenta('a') ->> 'faltan', pg_temp.cuenta('a') #>> '{reducido,margen}', pg_temp.cuenta('a') #>> '{reducido,paga}'),
  '52 48 11 9', 'debe 20: se muestra 52 y cuántas pagar para que baje');
select is(pg_temp.lista('m'), pg_temp.rango(20, 24), 'quien entró a mitad de año debe desde su alta');
select is(concat_ws(' ', pg_temp.cuenta('m') ->> 'debe', pg_temp.cuenta('m') ->> 'desde_semana'), '5 20', 'la ventanilla dice lo mismo y desde cuándo');
select is(pg_temp.lista('k'), pg_temp.rango(1, 23), 'al bloqueado no se le cuenta lo que no se le vende');
select is((pg_temp.cuenta('k') ->> 'debe')::int, 23, 'ni en la ventanilla');
select is(pg_temp.fila('x'), null, 'el dado de baja sin pagos no sale');
select is(pg_temp.lista('d'), pg_temp.rango(1, 10) || ' ' || (select string_agg(n || 'D', ' ' order by n) from generate_series(11, 24) n),
  'derecho al trabajo: cada semana una sola vez, como hoja o como derecho');
select is(concat_ws(' ', pg_temp.cuenta('d') ->> 'debe', pg_temp.cuenta('d') ->> 'derecho', pg_temp.cuenta('d') ->> 'pagadas'), '10 14 0',
  'la tarjeta suma las mismas 24: 10 hojas y 14 de derecho');
select is((pg_temp.cuenta('e') ->> 'anteriores')::int, (pg_temp.fila('e') #>> '{nivelar,0,hojas}')::int, 'la tarjeta dice lo pendiente de gestiones pasadas');
select is(pg_temp.fila('r'), null, 'el radiomóvil no está en hojas');
select is(pg_temp.fila('e') #>> '{nivelar,0,gestion}', '2026', 'la gestión pasada sale por nivelar');
select is(pg_temp.fila('e') #> '{nivelar,0,hojas}', public.cobro_vehiculo(pg_temp.v('e')) #> '{nivelacion,pendientes,0,faltante}', 'con las hojas que pide la ventanilla');
select is(jsonb_array_length(pg_temp.fila('a') -> 'pagadas'), 1, 'con su recibo');
select is((select jsonb_array_length(x -> 'debe') from jsonb_array_elements(public.hojas_reporte(pg_temp.lun(10), pg_temp.lun(12)) -> 'vehiculos') x
  where x ->> 'vehiculo_id' = pg_temp.v('a')::text), 3, 'el filtro de fechas corta por el lunes de la semana');
select pg_temp.como('e');
select matches(pg_temp.err('select public.hojas_reporte()'), '^42501: ', 'SEC no la ve');
select pg_temp.aux();
select matches(pg_temp.err('select public.hojas_reporte(''2027-06-02'', ''2027-06-01'')'), '^P0001: la fecha inicial', 'fechas al revés');


-- El mínimo que se muestra sale de lo que debe hoy; el margen de 2027 es 11.
select pg_temp.veh('n', 'hoja_ruta', '1007AAA', 52, 52);
create function pg_temp.min(p_semana int) returns text language plpgsql as $$
begin
  perform set_config('test.hoy', pg_temp.lun(p_semana)::text, true);
  perform pg_temp.adm();
  return (select concat_ws(' ', c ->> 'debe', c ->> 'minimo', c ->> 'faltan', c #>> '{reducido,paga}') from pg_temp.cuenta('n') c);
end $$;
select is(pg_temp.min(1), '1 48 48', 'sin compras y debe 1: 48');
select is(pg_temp.min(11), '11 48 48', 'debe el margen entero: 48');
select is(pg_temp.min(12), '12 52 52 1', 'una más: 52, y baja si paga 1');
select set_config('test.hoy', pg_temp.lun(30)::text, true);
insert into ids select 'j', public.registrar_vehiculo('J', 'hoja_ruta', null, '1008AAA', pg_temp.v('socio'), pg_temp.lun(30));
select is(concat_ws(' ', pg_temp.cuenta('j') ->> 'minimo', pg_temp.cuenta('j') ->> 'faltan'), '27 27', 'quien entra después del 1 de julio: 27, como lo da la base');

-- derecho al trabajo y bloqueado: la semana en curso no se le cuenta
select set_config('test.hoy', '2027-06-10', true);
select pg_temp.con();
select public.bloquear_socio(pg_temp.v('socio'), pg_temp.v('d'), 'Debe una multa');
select pg_temp.adm();
select is(jsonb_array_length(pg_temp.fila('d') -> 'debe'), 23, 'en la lista, hasta la semana anterior');
select is(concat_ws(' ', pg_temp.cuenta('d') ->> 'debe', pg_temp.cuenta('d') ->> 'derecho'), '10 13', 'y en la tarjeta igual');

-- Lo pagado se filtra por la fecha del cobro, no por la semana (31-dic, punto 16): lo de arriba se cobró hoy.
create function pg_temp.pagadas(p_desde date, p_hasta date) returns int language sql as $$
  select coalesce(sum(jsonb_array_length(x -> 'pagadas')), 0)::int from jsonb_array_elements(public.hojas_reporte(p_desde, p_hasta) -> 'vehiculos') x $$;
select pg_temp.adm();
select is(pg_temp.pagadas('2027-06-10', '2027-06-10'), 1, 'pedir solo hoy trae lo cobrado hoy, aunque sean las semanas 1 a 3');
select is(pg_temp.pagadas(pg_temp.lun(1), pg_temp.lun(3)), 0, 'y no lo cobrado otro día, aunque cubra esas semanas');
select is((select count(*)::int from jsonb_array_elements(public.hojas_reporte('2027-06-10', '2027-06-10') -> 'vehiculos') x,
  jsonb_array_elements(x -> 'debe') d), 0, 'lo que se debe sigue por el lunes de la semana');

select * from finish();
rollback;
