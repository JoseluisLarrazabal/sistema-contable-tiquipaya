begin;
select plan(73);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- Ajuste de arqueo con un día anterior sin cerrar: una diferencia se ajusta una sola vez (lista del 31-dic, puntos 6 a 8).

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('t.hoy')::date $$;
select set_config('t.hoy', '2027-06-14', true);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux@test.local'),
  ('a0000000-0000-0000-0000-0000000000d2', 'aux2@test.local'),
  ('a0000000-0000-0000-0000-0000000000e2', 'ven@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id::uuid, rol::app.rol from (values
  ('a0000000-0000-0000-0000-00000000000a', 'ADM'), ('a0000000-0000-0000-0000-00000000000c', 'CON'), ('a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('a0000000-0000-0000-0000-0000000000d2', 'AUX'), ('a0000000-0000-0000-0000-0000000000e2', 'VEN')) v (id, rol);

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.aux2() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000d2') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.hoy() returns date language sql as $$ select current_setting('t.hoy')::date $$;
create function pg_temp.es(p date) returns void language sql as $$ select set_config('t.hoy', p::text, true); $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2026, 2027) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos', 'deudora', 'activo', true, false), ('12', 'Caja ahorro', 'deudora', 'activo', true, false),
  ('15', 'Banco general', 'deudora', 'activo', true, false), ('16', 'Banco de ahorro', 'deudora', 'activo', true, false),
  ('13', 'Caja auxiliar', 'deudora', 'activo', true, false), ('14', 'Caja delegado', 'deudora', 'activo', true, false), ('17', 'Ahorro auxiliar', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false),
  ('5', 'Gastos', 'deudora', 'gasto', false, false), ('51', 'Gasto', 'deudora', 'gasto', true, false),
  ('52', 'Faltantes de caja', 'deudora', 'gasto', true, false), ('42', 'Sobrantes de arqueo', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo('ADM', 'Administración', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'CB']) s;
select public.guardar_caja('ING', 'Caja general', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Ahorro general', 'ahorro', 'BOB', '12');
select public.guardar_caja('IAU', 'Caja de la auxiliar', 'ingresos', 'BOB', '13');
select public.guardar_caja('IDE', 'Caja del delegado', 'ingresos', 'BOB', '14');
select public.guardar_caja('AAU', 'Ahorro de la auxiliar', 'ahorro', 'BOB', '17');
select public.guardar_cuenta_bancaria('BNU', 'Banco general', 'Banco Uno', '100-200', 'BOB', '15');
select public.guardar_cuenta_bancaria('BNA', 'Banco de ahorro', 'Banco Dos', '300-400', 'BOB', '16', 'ahorro');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Venta suelta', 'ingreso_libre', 'HR', null, false, true, false, '{ADM,CON,AUX}'); -- a 1 Bs: la cantidad es el monto
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2026-01-01', 90);
select public.guardar_tarifa('LIBRE', '2026-01-01', 1);
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.guardar_regla(c, 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'LIBRE']) c;
select public.guardar_regla('EGR', 'salida', null, '2026-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, '2026-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2026-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');

select public.guardar_cuentas_arqueo('52', '42');
select public.fijar_destino_cierre(k, 'BNU') from unnest(array['ING', 'IAU', 'IDE']) k;
select public.fijar_destino_cierre(k, 'BNA') from unnest(array['AHO', 'AAU']) k;
select public.asignar_caja(u::uuid, t, 'BOB', c) from (values
  ('a0000000-0000-0000-0000-00000000000c', 'ingresos', 'ING'), ('a0000000-0000-0000-0000-00000000000c', 'ahorro', 'AHO'),
  ('a0000000-0000-0000-0000-00000000000d', 'ingresos', 'IAU'), ('a0000000-0000-0000-0000-00000000000d', 'ahorro', 'AAU'),
  ('a0000000-0000-0000-0000-0000000000e2', 'ingresos', 'IDE')) a (u, t, c);

create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where org_id = pg_temp.org() and codigo = p $$;
create temp sequence sq start 1;
create function pg_temp.op(p jsonb) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := app.registrar_operacion(p || jsonb_build_object('idempotency_key', 'k-' || nextval('sq')), true);
  set constraints all immediate; set constraints all deferred;
  return v;
end $$;
create function pg_temp.ing(p_imp numeric, p_caja text, p_fecha date default null) returns uuid language sql as $$
  select pg_temp.op(jsonb_build_object('sentido', 'entrada', 'caja', p_caja, 'fecha', coalesce(p_fecha, pg_temp.hoy())::text,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'cantidad', p_imp)))) $$;
create function pg_temp.egr(p_imp numeric, p_caja text) returns uuid language sql as $$
  select pg_temp.op(jsonb_build_object('sentido', 'salida', 'caja', p_caja, 'fecha', pg_temp.hoy()::text,
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGR', 'importe', p_imp)))) $$;
create function pg_temp.cortes(p_monto numeric) returns jsonb language plpgsql as $$
declare v_c numeric; v_r numeric := p_monto; v_n int; v_j jsonb := '{}'::jsonb;
begin
  foreach v_c in array app.cortes_arqueo('BOB') loop
    v_n := floor(v_r / v_c);
    if v_n > 0 then v_j := v_j || jsonb_build_object(trim_scale(v_c)::text, v_n); v_r := v_r - v_n * v_c; end if;
  end loop;
  return v_j;
end $$;
create function pg_temp.saldo(p text, p_hasta date default 'infinity') returns numeric language sql security definer as $$
  select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = pg_temp.caja(p) and fecha <= p_hasta $$;
-- Cuenta y cierra el arqueo de una caja con lo que hay según libros al día que le toca (o con el monto dado). Devuelve el esperado.
create function pg_temp.arquear(p_caja text, p_monto numeric default null) returns numeric language plpgsql as $$
declare v jsonb; v_hasta date;
begin
  v_hasta := coalesce((app.precierre_de_caja(pg_temp.org(), pg_temp.caja(p_caja))).fecha, pg_temp.hoy());
  v := public.registrar_conteo('c-' || nextval('sq'), pg_temp.caja(p_caja), pg_temp.cortes(coalesce(p_monto, pg_temp.saldo(p_caja, v_hasta))), 'Conteo de prueba');
  perform public.cerrar_arqueo((v ->> 'conteo_id')::uuid, case when (v ->> 'diferencia')::numeric <> 0 then 'Faltante en investigación' end);
  return (v ->> 'esperado')::numeric;
end $$;
create function pg_temp.general() returns uuid language sql security definer as $$ select (app.precierre_vigente(pg_temp.org())).id $$;
create function pg_temp.mio(p_user text default 'a0000000-0000-0000-0000-00000000000d') returns uuid language sql security definer as $$
  select p.id from app.precierre p where p.parcial and p.creado_por = p_user::uuid
    and not exists (select 1 from app.precierre_fin f where f.precierre_id = p.id) $$;
create function pg_temp.pre(p_clave text) returns text language sql as $$
  select pg_temp.err(format('select public.precierre_dia(%L, %L)', p_clave, pg_temp.hoy())) $$;
create function pg_temp.pases(p_id uuid) returns jsonb language sql security definer as $$
  select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', app.fecha_pase_de(pg_temp.org(), p_id))), '{}')
  from app.precierre p cross join lateral app.cierre_cajas(p.org_id, p.fecha, p.id) x where p.id = p_id and x.importe > 0 $$;
create function pg_temp.cerrar(p_id uuid) returns text language sql as $$
  select pg_temp.err(format('select public.cerrar_dia(%L, %L, %L)', 'f-' || nextval('sq'), p_id, pg_temp.pases(p_id))) $$;
-- Las cajas de un precierre, y los pases de una caja (cuántos y por cuánto).
create function pg_temp.cajas_de(p_id uuid) returns text language sql security definer as $$
  select string_agg(k.codigo, ',' order by k.codigo) from app.precierre p cross join lateral app.cierre_cajas(p.org_id, p.fecha, p.id) x
  join app.caja k on k.id = x.caja_id where p.id = p_id $$;
create function pg_temp.pases_de(p_caja text) returns text language sql security definer as $$
  select coalesce(string_agg(o.fecha || ' ' || o.total, ', ' order by o.seq), '') from app.operacion o
  where o.caja_id = pg_temp.caja(p_caja) and o.origen = 'cierre_pase' $$;
create function pg_temp.pase_de(p_dia date) returns date language sql security definer as $$ select app.fecha_pase(pg_temp.org(), p_dia) $$;
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ': operaciones ' || s.ops || ' vs mayor ' || s.mayor, '; ' order by k.codigo), '')
  from app.caja k cross join lateral (select
    (select coalesce(sum(m.delta), 0) from app.caja_movimiento m where m.org_id = k.org_id and m.caja_id = k.id) as ops,
    (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
     where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = pg_temp.org() and s.ops <> s.mayor $$;
-- Cuenta con lo que hay según libros hasta ese día (o con el monto dado), mandando el día como la web. Devuelve el id del conteo.
create function pg_temp.contar(p_caja text, p_dia date, p_monto numeric default null, p_motivo text default null) returns uuid language sql as $$
  select (public.registrar_conteo('c-' || nextval('sq'), pg_temp.caja(p_caja), pg_temp.cortes(coalesce(p_monto, pg_temp.saldo(p_caja, p_dia))), p_motivo, null, p_dia) ->> 'conteo_id')::uuid $$;
create function pg_temp.cerrar_conteo(p uuid) returns text language sql as $$
  select pg_temp.err(format('select public.cerrar_arqueo(%L, %L)', p, 'Diferencia en investigación')) $$;
create function pg_temp.ver(p_caja text, p_dia text default 'hoy') returns jsonb language sql as $$ select public.arqueo_datos(pg_temp.caja(p_caja), p_dia) $$;
create function pg_temp.det(p uuid) returns jsonb language sql as $$ select public.arqueo_detalle(p) $$;
-- Lo del día en «movido» y lo de días anteriores, como «hoy | anteriores».
create function pg_temp.movido(p uuid) returns text language sql as $$
  select coalesce((select sum((u ->> 'entradas')::numeric) from jsonb_array_elements(d -> 'usuarios') u), 0) || ' | ' ||
         coalesce(d #>> '{anteriores,entradas}', '-') from pg_temp.det(p) d $$;
create function pg_temp.cierre_de(p_clave text) returns uuid language sql security definer as $$
  select p.id from app.precierre p where p.org_id = pg_temp.org() and p.clave = p_clave $$;
grant execute on all functions in schema pg_temp to authenticated;

create function pg_temp.ajustar(p uuid) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_ajuste(%L, %L, %L, %L)', 'aj-' || nextval('sq'), p, 'Billete faltante', 'Acta ficticia')) $$;
create function pg_temp.fecha_ajuste(p uuid) returns date language sql security definer as $$
  select o.fecha from app.arqueo_ajuste j join app.arqueo_ajuste_hecho h on h.ajuste_id = j.id join app.operacion o on o.id = h.operacion_id where j.conteo_id = p $$;
create function pg_temp.ajustes() returns int language sql security definer as $$
  select count(*)::int from app.operacion where org_id = pg_temp.org() and origen = 'arqueo_ajuste' $$;
create function pg_temp.sin_regularizar(p_caja text) returns text language sql as $$
  select coalesce(string_agg((d ->> 'conteo_id') || ' ' || (d ->> 'ajustable'), ','), '') from jsonb_array_elements(public.cierre_estado() -> 'diferencias') d
  where (d ->> 'caja_id')::uuid = pg_temp.caja(p_caja) $$;
-- Cuenta con Bs 10 menos de lo que hay hasta ese día.
create function pg_temp.faltando(p_caja text, p_dia date) returns uuid language sql as $$
  select pg_temp.contar(p_caja, p_dia, pg_temp.saldo(p_caja, p_dia) - 10) $$;
grant execute on all functions in schema pg_temp to authenticated;

-- ============================================================ A. conteo de ayer sin cerrar (sin precierre)
select pg_temp.con(); select pg_temp.ing(100, 'ING');
insert into ids select 'a-ayer', pg_temp.faltando('ING', pg_temp.hoy());
select pg_temp.es('2027-06-15');
select pg_temp.con(); select pg_temp.ing(30, 'ING');
insert into ids select 'a-hoy', pg_temp.faltando('ING', pg_temp.hoy());
select is(pg_temp.sin_regularizar('ING'), (select v from ids where k = 'a-hoy') || ' true', 'la diferencia que se ofrece es la de hoy');
select matches(pg_temp.ajustar((select v from ids where k = 'a-ayer')), '^P0001: Un conteo posterior', 'el de ayer no se ajusta: manda el de hoy');
select is(pg_temp.ajustar((select v from ids where k = 'a-hoy')), 'ok', 'se ajusta el de hoy');
select matches(pg_temp.ajustar((select v from ids where k = 'a-ayer')), '^P0001: Después de este conteo se registró el ajuste', 'el de ayer ya no: se contó antes');
select is(pg_temp.ajustes(), 1, 'un solo ajuste por el mismo faltante');

-- ============================================================ B. precierre general de ayer: se ajusta ayer, en su fecha
select pg_temp.es('2027-06-16');
select pg_temp.con(); select pg_temp.ing(200, 'ING');
select is(pg_temp.err($$select public.precierre_dia('g16', '2027-06-16')$$), 'ok', 'precierre general del 16');
select pg_temp.es('2027-06-17');
select pg_temp.con(); select pg_temp.ing(50, 'ING');
insert into ids select 'b-hoy', pg_temp.faltando('ING', '2027-06-17');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'b-hoy')), 'ok', 'se cierra el de hoy con diferencia');
select matches(pg_temp.ajustar((select v from ids where k = 'b-hoy')), '^P0001: Primero termina el día 16/06/2027', 'con ayer en precierre, hoy no se ajusta');
select matches(pg_temp.sin_regularizar('ING'), ' false$', 'y la lista lo dice');
insert into ids select 'b-ayer', pg_temp.faltando('ING', '2027-06-16');
select is(pg_temp.sin_regularizar('ING'), (select v from ids where k = 'b-ayer') || ' true', 'con ayer contado, se ofrece el de ayer');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'b-ayer')), 'ok', 'cierra ayer');
select is(pg_temp.ajustar((select v from ids where k = 'b-ayer')), 'ok', 'se ajusta el de ayer');
select is(pg_temp.fecha_ajuste((select v from ids where k = 'b-ayer')), '2027-06-16'::date, 'con la fecha del día que se cierra');
select matches(pg_temp.ajustar((select v from ids where k = 'b-hoy')), '^P0001: ', 'el de hoy no lo ajusta otra vez');
select is(pg_temp.ajustes(), 2, 'sigue habiendo uno por faltante');
select is(pg_temp.cerrar(pg_temp.cierre_de('g16')), 'ok', 'el 16 se cierra con el conteo del 16');
select matches(pg_temp.ajustar((select v from ids where k = 'b-hoy')), '^P0001: Después de este conteo se registró el ajuste', 'cerrado ayer, el de hoy pide contar de nuevo');
insert into ids select 'b-nuevo', pg_temp.contar('ING', '2027-06-17', null, 'Después del ajuste');
select is((pg_temp.det((select v from ids where k = 'b-nuevo')) ->> 'diferencia')::numeric, 0.00, 'y al contar de nuevo la caja cuadra');

-- ============================================================ C. parcial de la auxiliar de ayer
select pg_temp.es('2027-06-18');
select pg_temp.aux(); select pg_temp.ing(70, 'IAU');
select is(pg_temp.pre('p18'), 'ok', 'precierre parcial del 18');
select pg_temp.es('2027-06-19');
select pg_temp.aux(); select pg_temp.ing(20, 'IAU');
insert into ids select 'c-hoy', pg_temp.faltando('IAU', '2027-06-19');
insert into ids select 'c-ayer', pg_temp.faltando('IAU', '2027-06-18');
select matches(pg_temp.ajustar((select v from ids where k = 'c-ayer')), '^42501', 'la auxiliar no ajusta');
select pg_temp.con();
select matches(pg_temp.ajustar((select v from ids where k = 'c-hoy')), '^P0001: Primero termina el día 18/06/2027', 'primero ayer');
select is(pg_temp.ajustar((select v from ids where k = 'c-ayer')), 'ok', 'Contabilidad ajusta el de ayer');
select is(pg_temp.fecha_ajuste((select v from ids where k = 'c-ayer')), '2027-06-18'::date, 'en su fecha');
select matches(pg_temp.ajustar((select v from ids where k = 'c-hoy')), '^P0001: ', 'el de hoy ya no');
select is(pg_temp.ajustes(), 3, 'uno solo');

-- ============================================================ D. ayer cerrado sin ajustar; terminado después de contar hoy
select pg_temp.es('2027-06-21');
select pg_temp.con(); select pg_temp.ing(40, 'IDE');
select is(pg_temp.err($$select public.precierre_dia('g21', '2027-06-21')$$), 'ok', 'precierre del 21');
select pg_temp.es('2027-06-22');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e2'); select pg_temp.ing(5, 'IDE');
select pg_temp.con();
insert into ids select 'd-hoy', pg_temp.faltando('IDE', '2027-06-22');
insert into ids select 'd-ayer', pg_temp.faltando('IDE', '2027-06-21');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'd-ayer')), 'ok', 'cierra el arqueo de ayer');
insert into ids select 'd-ing', pg_temp.contar('ING', '2027-06-21');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'd-ing')), 'ok', 'se cierra la otra caja del precierre');
select is(pg_temp.cerrar(pg_temp.cierre_de('g21')), 'ok', 'y el día, sin ajustar');
select is(pg_temp.sin_regularizar('IDE'), (select v from ids where k = 'd-hoy') || ' true', 'lo que queda por regularizar es lo de hoy, no el conteo hecho después');
select is(pg_temp.ajustar((select v from ids where k = 'd-hoy')), 'ok', 'se ajusta el de hoy');
select matches(pg_temp.ajustar((select v from ids where k = 'd-ayer')), '^P0001: Después de este conteo se registró el ajuste', 'y el de ayer ya no');
select is(pg_temp.ajustes(), 4, 'uno solo');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- ============================================================ ayer con diferencia, hoy cuadra: la de ayer ya no se ajusta
-- En una sola transacción now() no avanza y «el último arqueo cerrado» quedaría al azar.
alter table app.arqueo alter column created_at set default clock_timestamp();
create function pg_temp.ajuste_de(p uuid) returns uuid language sql security definer as $$ select id from app.arqueo_ajuste where conteo_id = p $$;
-- Cuenta y cierra las cajas que el precierre todavía pide.
create function pg_temp.resto(p_clave text) returns void language plpgsql security definer as $$
declare v record;
begin
  for v in select x.caja_id, x.saldo from app.precierre p cross join lateral app.cierre_cajas(p.org_id, p.fecha, p.id) x
           where p.org_id = pg_temp.org() and p.clave = p_clave and x.requerida and not (x.sirve and x.cerrado) loop
    perform public.cerrar_arqueo((public.registrar_conteo('resto-' || nextval('sq'), v.caja_id, pg_temp.cortes(v.saldo), 'Recuento') ->> 'conteo_id')::uuid, null);
  end loop;
end $$;
create function pg_temp.por_ajustar(p_caja text) returns text language sql as $$
  select coalesce((d ->> 'conteo_id') || ' ' || coalesce(d ->> 'razon', 'se puede'), 'nada') from (select pg_temp.ver(p_caja) -> 'por_ajustar' as v) x
  cross join lateral (select case when jsonb_typeof(v) = 'object' then v end as d) y $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.es('2027-06-23');
select pg_temp.con(); select pg_temp.ing(100, 'ING');
insert into ids select 'e-ayer', pg_temp.faltando('ING', '2027-06-23');
select pg_temp.es('2027-06-24');
select pg_temp.con();
select is((select public.preparar_ajuste('pre-e', (select v from ids where k = 'e-ayer'), 'Billete faltante', 'Acta ficticia') ->> 'conteo_id')::uuid,
  (select v from ids where k = 'e-ayer'), 'antes de volver a contar se puede preparar');
insert into ids select 'e-hoy', pg_temp.contar('ING', '2027-06-24');
select matches(pg_temp.err(format('select public.autorizar_ajuste(%L)', pg_temp.ajuste_de((select v from ids where k = 'e-ayer')))),
  '^P0001: Un conteo posterior', 'hoy cuadra: el preparado de ayer ya no se autoriza');
select matches(pg_temp.ajustar((select v from ids where k = 'e-ayer')), '^P0001: ', 'ni se registra');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'e-ayer')), 'ok', 'cerrarlo sí se puede');
select is(pg_temp.por_ajustar('ING'), (select v from ids where k = 'e-ayer') || ' Un conteo posterior de esta caja es el que vale: cuenta de nuevo la caja.',
  'y la pantalla del arqueo lo sabe antes de enviar');
select is(pg_temp.sin_regularizar('ING'), '', 'no queda en «Diferencias sin regularizar»');

-- Ayer con sobrante (un cobro sin registrar) y hoy, ya registrado, cuadra.
select pg_temp.es('2027-06-25');
select pg_temp.con();
insert into ids select 'f-ayer', pg_temp.contar('ING', '2027-06-25', pg_temp.saldo('ING', '2027-06-25') + 50);
select pg_temp.es('2027-06-26');
select pg_temp.con(); select pg_temp.ing(50, 'ING');
insert into ids select 'f-hoy', pg_temp.contar('ING', '2027-06-26');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'f-ayer')), 'ok', 'se cierra el de ayer');
select matches(pg_temp.ajustar((select v from ids where k = 'f-ayer')), '^P0001: Un conteo posterior', 'el sobrante falso no se ajusta');

-- Lo mismo con el día en precierre.
select pg_temp.es('2027-06-28');
select pg_temp.con(); select pg_temp.ing(30, 'ING');
select is(pg_temp.err($$select public.precierre_dia('g28', '2027-06-28')$$), 'ok', 'precierre del 28');
insert into ids select 'g-ayer', pg_temp.faltando('ING', '2027-06-28');
select pg_temp.es('2027-06-29');
select pg_temp.con();
insert into ids select 'g-hoy', pg_temp.contar('ING', '2027-06-29');
select matches(pg_temp.ajustar((select v from ids where k = 'g-ayer')), '^P0001: Un conteo posterior .*cuenta de nuevo ese día \(28/06/2027\)', 'hoy cuadra: la del día en precierre tampoco');
select is(pg_temp.sin_regularizar('ING'), '', 'ni se lista');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'g-ayer')), 'ok', 'su arqueo se cierra igual');
select pg_temp.resto('g28');
select is(pg_temp.cerrar(pg_temp.cierre_de('g28')), 'ok', 'y el día');

-- ============================================================ hoy cuadra y DESPUÉS se cuenta ayer: esa diferencia sí está en pie
select pg_temp.es('2027-06-30');
select pg_temp.con(); select pg_temp.ing(30, 'ING');
select is(pg_temp.err($$select public.precierre_dia('g30', '2027-06-30')$$), 'ok', 'precierre del 30');
select pg_temp.es('2027-07-01');
select pg_temp.con();
insert into ids select 'h-hoy', pg_temp.contar('ING', '2027-07-01');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'h-hoy')), 'ok', 'hoy cuadra y se cierra');
insert into ids select 'h-ayer', pg_temp.faltando('ING', '2027-06-30');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'h-ayer')), 'ok', 'después ayer, con faltante');
select pg_temp.resto('g30');
select is(pg_temp.cerrar(pg_temp.cierre_de('g30')), 'ok', 'y el día, sin ajustar');
select is(pg_temp.sin_regularizar('ING'), (select v from ids where k = 'h-ayer') || ' true', 'queda en «Diferencias sin regularizar»');
select is(pg_temp.por_ajustar('ING'), (select v from ids where k = 'h-ayer') || ' se puede', 'y el arqueo la ofrece');
select pg_temp.aux(); select ok(jsonb_typeof(pg_temp.ver('IAU') -> 'por_ajustar') = 'null', 'a la auxiliar no');
select pg_temp.con();
select is(pg_temp.ajustar((select v from ids where k = 'h-ayer')), 'ok', 'se ajusta');
select is(pg_temp.por_ajustar('ING'), 'nada', 'ajustada, ya no se ofrece');

-- ============================================================ con un día en precierre, el arqueo de hoy dice por qué antes de enviar
select pg_temp.es('2027-07-02');
select pg_temp.con(); select pg_temp.ing(30, 'ING');
select is(pg_temp.err($$select public.precierre_dia('g0702', '2027-07-02')$$), 'ok', 'precierre del 2 de julio');
select pg_temp.es('2027-07-05');
select pg_temp.con();
insert into ids select 'i-hoy', pg_temp.faltando('ING', '2027-07-05');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'i-hoy')), 'ok', 'se cierra el de hoy con faltante');
select is(pg_temp.por_ajustar('ING'), (select v from ids where k = 'i-hoy') || ' Primero termina el día 02/07/2027, que sigue en precierre.', 'con la razón');
select pg_temp.resto('g0702');
select is(pg_temp.cerrar(pg_temp.cierre_de('g0702')), 'ok', 'y se cierra el 2');

-- ============================================================ el de hoy queda superado (cobro anulado): la diferencia vieja no revive
create function pg_temp.despues(p_caja text) returns text language sql as $$
  select coalesce(string_agg(coalesce(x ->> 'despues', 'nadie') || case when (x ->> 'ajustable')::boolean then ' ajustable' else '' end, ','), '')
  from jsonb_array_elements(public.cierre_estado() -> 'diferencias') x where x ->> 'caja_id' = pg_temp.caja(p_caja)::text $$;
grant execute on function pg_temp.despues(text) to authenticated;
select pg_temp.es('2027-07-06');
select pg_temp.con(); select pg_temp.ing(30, 'ING');
select is(pg_temp.err($$select public.precierre_dia('j06', '2027-07-06')$$), 'ok', 'precierre del 6');
insert into ids select 'j-dia', pg_temp.faltando('ING', '2027-07-06');
select pg_temp.es('2027-07-07');
select pg_temp.con();
insert into ids select 'j-cobro', pg_temp.ing(20, 'ING');
insert into ids select 'j-hoy', pg_temp.contar('ING', '2027-07-07');
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', (select v from ids where k = 'j-cobro'), 'Cobro mal registrado')), 'ok', 'se anula el cobro de hoy');
select matches(pg_temp.ajustar((select v from ids where k = 'j-dia')), '^P0001: Un conteo posterior', 'el faltante del 6 no revive');
select is(pg_temp.sin_regularizar('ING'), '', 'ni se lista');
insert into ids select 'j-otra', pg_temp.contar('ING', '2027-07-06', pg_temp.saldo('ING', '2027-07-06') - 10, 'Recuento de prueba');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'j-otra')), 'ok', 'se cuenta otra vez ese día, como dice el mensaje');
select is(pg_temp.ajustar((select v from ids where k = 'j-otra')), 'ok', 'y entonces sí se ajusta');
select pg_temp.resto('j06');
select is(pg_temp.cerrar(pg_temp.cierre_de('j06')), 'ok', 'se cierra el 6');

-- ============================================================ la auxiliar cuenta después y le cuadra: se ajusta, pero se avisa
select pg_temp.es('2027-07-08');
select pg_temp.aux();
select is(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'r-aux', pg_temp.mio(), 'Fin de la prueba de la auxiliar')), 'ok', 'su precierre parcial de junio se reabre');
select pg_temp.ing(30, 'IAU');
select pg_temp.con();
select is(pg_temp.err($$select public.precierre_dia('k08', '2027-07-08')$$), 'ok', 'precierre del 8');
insert into ids select 'k-dia', pg_temp.faltando('IAU', '2027-07-08');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'k-dia')), 'ok', 'Contabilidad cierra con faltante');
select is(pg_temp.despues('IAU'), 'nadie ajustable', 'todavía nadie contó después');
select pg_temp.es('2027-07-09');
select pg_temp.aux();
insert into ids select 'k-aux', pg_temp.contar('IAU', '2027-07-09', null, 'Control de mi caja');
select pg_temp.con();
select is(pg_temp.despues('IAU'), 'aux@test.local ajustable', 'con el nombre de quien la contó y le cuadró');
select is(pg_temp.cuadre(), '', 'caja = mayor al final');

select * from finish();
rollback;
