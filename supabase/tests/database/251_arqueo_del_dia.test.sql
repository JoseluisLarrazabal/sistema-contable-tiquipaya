begin;
select plan(56);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- El arqueo abre en el día de hoy aunque un día anterior haya quedado sin cerrar (lista del 31-dic, punto 7).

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

-- ============================================================ A. quedó un conteo sin cerrar ayer (sin precierre)
select pg_temp.con(); select pg_temp.ing(100, 'ING');
insert into ids select 'a-ayer', pg_temp.contar('ING', pg_temp.hoy(), 90);
select pg_temp.es('2027-06-15');
select pg_temp.con(); select pg_temp.ing(30, 'ING');
select is(pg_temp.ver('ING') - 'caja' - 'cortes' - 'cortes_usd' - 'tasa_usd' - 'ultimo' - 'esperado' - 'hoy' - 'por_ajustar' - 'cerrada' - 'precierre_ajeno',
  '{"dia": "2027-06-15", "atrasados": ["2027-06-14"], "precierre": null, "posterior": null, "pide_motivo": false, "pendiente": null}'::jsonb,
  'el arqueo abre en hoy, vacío y sin motivo; lo de ayer sale como atrasado');
select is((pg_temp.ver('ING') ->> 'esperado')::numeric, 130.00, 'se espera todo lo que hay en la caja');
select is((public.arqueo_datos(pg_temp.caja('ING')) #>> '{pendiente,conteo_id}')::uuid, (select v from ids where k = 'a-ayer'),
  'la web anterior (sin día) sigue viendo el conteo sin cerrar, como antes');
insert into ids select 'a-hoy', pg_temp.contar('ING', '2027-06-15');
select is((pg_temp.det((select v from ids where k = 'a-hoy')) ->> 'esperado')::numeric, 130.00, 'el esperado no cambia');
select is(pg_temp.movido((select v from ids where k = 'a-hoy')), '30.00 | 100.00', 'lo de hoy y lo de ayer sin cerrar van aparte');
select is(pg_temp.det((select v from ids where k = 'a-ayer')) ->> 'estado', 'pendiente', 'el de hoy no reemplaza al de ayer');
select is((pg_temp.ver('ING', '2027-06-14') #>> '{pendiente,conteo_id}')::uuid, (select v from ids where k = 'a-ayer'), 'terminar el 14 lleva a su conteo');
select is((pg_temp.ver('ING') #>> '{pendiente,conteo_id}')::uuid, (select v from ids where k = 'a-hoy'), 'y hoy al suyo');
select is(pg_temp.ver('ING') ->> 'pide_motivo', 'true', 'ya contada hoy: recontar pide motivo');
select matches(pg_temp.err($$select pg_temp.contar('ING', '2027-06-15')$$), '^P0001: Esta caja ya se contó', 'sin motivo no recuenta');
select matches(pg_temp.err($$select pg_temp.contar('ING', '2027-06-14', 100, 'Recuento de ayer')$$),
  '^P0001: El día 14/06/2027 ya no se puede contar', 'un día pasado sin precierre no se cuenta');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'a-hoy')), 'ok', 'cierra hoy');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'a-ayer')), 'ok', 'y después ayer');
select is(pg_temp.ver('ING') -> 'atrasados', '[]'::jsonb, 'no queda nada atrasado');

-- ============================================================ B. precierre general de ayer abierto: hoy primero y después ayer
select pg_temp.es('2027-06-16');
select pg_temp.con(); select pg_temp.ing(200, 'ING');
select is(pg_temp.err($$select public.precierre_dia('g16', '2027-06-16')$$), 'ok', 'precierre general del 16');
select pg_temp.es('2027-06-17');
select pg_temp.con(); select pg_temp.ing(50, 'ING');
select is(pg_temp.ver('ING') - 'caja' - 'cortes' - 'cortes_usd' - 'tasa_usd' - 'ultimo' - 'esperado' - 'hoy' - 'por_ajustar' - 'cerrada' - 'precierre_ajeno',
  '{"dia": "2027-06-17", "atrasados": ["2027-06-16"], "precierre": null, "posterior": null, "pide_motivo": false, "pendiente": null}'::jsonb,
  'con el 16 en precierre, el arqueo abre en el 17 sin motivo');
insert into ids select 'b-hoy', pg_temp.contar('ING', '2027-06-17');
select is(pg_temp.det((select v from ids where k = 'b-hoy')) -> 'dia', 'null'::jsonb, 'el conteo de hoy no es del precierre de ayer');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'b-hoy')), 'ok', 'y se puede cerrar');
select matches(pg_temp.cerrar(pg_temp.cierre_de('g16')), '^P0001: Falta contar Caja general', 'el de hoy no sirve para cerrar el precierre de ayer');
select is((pg_temp.ver('ING', '2027-06-16') ->> 'precierre') || ' ' || (pg_temp.ver('ING', '2027-06-16') ->> 'posterior') || ' ' || (pg_temp.ver('ING', '2027-06-16') ->> 'pide_motivo'),
  '2027-06-16 50.00 false', 'terminar el 16: con su precierre, avisando lo posterior y sin motivo');
insert into ids select 'b-ayer', pg_temp.contar('ING', '2027-06-16');
select is(pg_temp.det((select v from ids where k = 'b-ayer')) ->> 'dia', '2027-06-16', 'ese conteo es del precierre');
select is(pg_temp.movido((select v from ids where k = 'b-ayer')), '200.00 | -', 'con lo movido hasta el 16');
select is(pg_temp.det((select v from ids where k = 'b-hoy')) ->> 'estado', 'cerrado', 'el de hoy sigue cerrado');
select matches(pg_temp.err($$select pg_temp.contar('ING', '2027-06-16')$$), '^P0001: Esta caja ya se contó', 'recontar el precierre pide motivo');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'b-ayer')), 'ok', 'cierra el arqueo de ayer');
select is(pg_temp.ver('ING') -> 'atrasados', '[]'::jsonb, 'con el arqueo cerrado ya no hay aviso');
select is((select count(*)::int || ' ' || min(c ->> 'conteo_id') from jsonb_array_elements(public.arqueos_periodo(pg_temp.caja('ING'), '2027-06-16', '2027-06-16') -> 'conteos') c),
  '1 ' || (select v from ids where k = 'b-ayer'), 'en Reportes, el 16 es solo el conteo del 16');
select is(pg_temp.cerrar(pg_temp.cierre_de('g16')), 'ok', 'y el día 16 se cierra con su conteo');
select matches(pg_temp.err($$select pg_temp.contar('ING', '2027-06-16', 0, 'Otra vez')$$), '^P0001: El día 16/06/2027 ya no se puede contar', 'cerrado, ya no se cuenta');
select pg_temp.es('2027-06-18');
select pg_temp.con();
insert into ids select 'b-luego', pg_temp.contar('ING', '2027-06-18');
select is(coalesce(pg_temp.det((select v from ids where k = 'b-luego')) #>> '{anteriores,entradas}', '0.00'), '0.00',
  'haber terminado el 16 después no hace reaparecer lo del 17, que ya se arqueó');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'b-luego')), 'ok', 'se cierra el del 18');

-- ============================================================ C. precierre parcial de la auxiliar de ayer: ayer primero y después hoy
select pg_temp.aux(); select pg_temp.ing(70, 'IAU');
select is(pg_temp.pre('p18'), 'ok', 'la auxiliar hace su precierre del 18');
select pg_temp.es('2027-06-19');
select pg_temp.aux(); select pg_temp.ing(20, 'IAU');
select is((pg_temp.ver('IAU') ->> 'dia') || ' ' || (pg_temp.ver('IAU') -> 'atrasados') || ' ' || (pg_temp.ver('IAU') ->> 'pide_motivo'),
  '2027-06-19 ["2027-06-18"] false', 'con su parcial del 18 abierto, la auxiliar abre en el 19 sin motivo');
insert into ids select 'c-hoy', pg_temp.contar('IAU', '2027-06-19');
select is(pg_temp.movido((select v from ids where k = 'c-hoy')), '20.00 | 70.00', 'la auxiliar cuenta hoy, con lo de ayer aparte');
select is((pg_temp.ver('IAU', '2027-06-18') ->> 'precierre') || ' ' || (pg_temp.ver('IAU', '2027-06-18') ->> 'esperado'), '2027-06-18 70.00',
  'y termina el 18 contra el saldo del 18');
insert into ids select 'c-ayer', pg_temp.contar('IAU', '2027-06-18');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'c-ayer')), 'ok', 'cierra ayer');
select is(pg_temp.cerrar(pg_temp.cierre_de('p18')), 'ok', 'cierra su precierre');
select is(pg_temp.cerrar_conteo((select v from ids where k = 'c-hoy')), 'ok', 'y después el de hoy');
select is(pg_temp.ver('IAU') -> 'atrasados', '[]'::jsonb, 'nada atrasado');

-- ============================================================ D. las tres cosas a la vez
select pg_temp.es('2027-06-21');
select pg_temp.con(); select pg_temp.ing(40, 'ING');
select pg_temp.aux(); select pg_temp.ing(25, 'IAU');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e2'); select pg_temp.ing(10, 'IDE');
select pg_temp.con();
insert into ids select 'd-control', pg_temp.contar('IDE', '2027-06-21');
select pg_temp.aux(); select is(pg_temp.pre('p21'), 'ok', 'parcial del 21');
select pg_temp.con(); select is(pg_temp.err($$select public.precierre_dia('g21', '2027-06-21')$$), 'ok', 'general del 21');
select pg_temp.es('2027-06-22');
select pg_temp.con(); select pg_temp.ing(5, 'ING');
select pg_temp.aux(); select pg_temp.ing(6, 'IAU');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e2'); select pg_temp.ing(7, 'IDE');
select pg_temp.con();
select is((select string_agg(k || ' ' || (pg_temp.ver(k) ->> 'dia') || ' ' || (pg_temp.ver(k) -> 'atrasados') || ' ' || (pg_temp.ver(k) ->> 'pide_motivo')
             || ' ' || (pg_temp.ver(k) -> 'pendiente') || ' ' || (pg_temp.ver(k) -> 'precierre'), '; ' order by k) from unnest(array['IAU', 'IDE', 'ING']) k),
  (select string_agg(k || ' 2027-06-22 ["2027-06-21"] false null null', '; ' order by k) from unnest(array['IAU', 'IDE', 'ING']) k),
  'las tres cajas abren en hoy y avisan del 21');
insert into ids select 'd-hoy-' || k, pg_temp.contar(k, '2027-06-22') from unnest(array['IAU', 'IDE', 'ING']) k;
-- La web anterior no manda el día: en IDE, con el 21 en precierre, su conteo entra en el precierre, como antes.
insert into ids select 'd-ayer-IDE', (public.registrar_conteo('vieja', pg_temp.caja('IDE'), pg_temp.cortes(10)) ->> 'conteo_id')::uuid;
select is(pg_temp.det((select v from ids where k = 'd-ayer-IDE')) ->> 'dia', '2027-06-21', 'sin día, el precierre decide como antes');
select is(pg_temp.det((select v from ids where k = 'd-control')) ->> 'estado', 'recontado', 'el control del mismo día sí queda reemplazado');
insert into ids select 'd-ayer-' || k, pg_temp.contar(k, '2027-06-21') from unnest(array['IAU', 'ING']) k;
select is((select string_agg(pg_temp.cerrar_conteo(v), ',') from ids where k like 'd-ayer-%'), 'ok,ok,ok', 'se cierran los tres de ayer');
select ok(exists (select 1 from public.cajas_sin_arqueo() where id = pg_temp.caja('ING')), 'cerrar el de ayer no da por arqueado hoy');
select is((select string_agg(pg_temp.cerrar_conteo(v), ',') from ids where k like 'd-hoy-%'), 'ok,ok,ok', 'y los tres de hoy');
select ok(not exists (select 1 from public.cajas_sin_arqueo() where id = pg_temp.caja('ING')), 'con el de hoy cerrado ya no avisa');
select pg_temp.aux(); select is(pg_temp.cerrar(pg_temp.cierre_de('p21')), 'ok', 'la auxiliar cierra el 21');
select pg_temp.con(); select is(pg_temp.cerrar(pg_temp.cierre_de('g21')), 'ok', 'la contadora cierra el 21');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- ============================================================ un precierre reabierto no deja nada atrasado
select pg_temp.es('2027-06-23');
select pg_temp.con(); select pg_temp.ing(9, 'ING');
select is(pg_temp.err($$select public.precierre_dia('g23', '2027-06-23')$$), 'ok', 'precierre del 23');
insert into ids select 'e', pg_temp.contar('ING', '2027-06-23');
select is(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'r23', pg_temp.cierre_de('g23'), 'Faltó un cobro')), 'ok', 'se reabre');
select pg_temp.es('2027-06-24');
select is(pg_temp.ver('ING') -> 'atrasados', '[]'::jsonb, 'su conteo ya no se puede cerrar: no se avisa');

select ok(not has_function_privilege('anon', 'public.arqueo_datos(uuid, text)', 'execute')
  and not has_function_privilege('anon', 'public.registrar_conteo(text, uuid, jsonb, text, jsonb, date)', 'execute'), 'anon no ejecuta ninguna');
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname in ('conteo_dia', 'ajuste_fuera_de_turno',
  'conteo_vigente', 'arqueo_anteriores', 'conteo_pide_motivo') and has_function_privilege('authenticated', p.oid, 'execute')$$, 'las internas no se ejecutan desde fuera');

select * from finish();
rollback;
