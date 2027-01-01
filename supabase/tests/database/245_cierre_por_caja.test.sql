begin;
select plan(180);

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- Cierre por caja (docs/plan-cierre-por-caja.md, parte 2): la auxiliar hace precierre, arqueo y cierre de sus cajas sin frenar ni
-- esperar a la contadora. El «hoy» se fija y avanza día por día desde el lunes 14-jun-2027.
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
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10);
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2026, 2027) g where v.org_id = pg_temp.org();
create temp table sem as select s.lunes from app.semanas_cobrables(pg_temp.org(), pg_temp.hoy()) s order by s.lunes desc;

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
grant execute on all functions in schema pg_temp to authenticated;

select ok((select not parcial from (values (false)) v (parcial))
  and (select column_default = 'false' and is_nullable = 'NO' from information_schema.columns where table_schema = 'app' and table_name = 'precierre' and column_name = 'parcial'),
  'los precierres que ya había quedan generales');
select is_empty($$select p.proname from pg_proc p where p.pronamespace = 'app'::regnamespace and p.proname in ('caja_cerrada_parcial', 'caja_fuera_del_general',
  'precierre_de_caja', 'cajas_propias', 'fecha_pase_de', 'precierre_json', 'cierre_hecho_json') and has_function_privilege('authenticated', p.oid, 'execute')$$,
  'las funciones internas nuevas no se ejecutan desde fuera');

-- ============================================================ lunes 14: parcial de la auxiliar; la contadora sigue
select pg_temp.con(); select pg_temp.ing(100, 'ING');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e2'); select pg_temp.ing(10, 'IDE');
select pg_temp.aux();
insert into ids select 'r-aux', pg_temp.ing(50, 'IAU');
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array[%L]::date[], 10, 100)', gen_random_uuid(), (select v from ids where k = 'v1'), (select lunes from sem limit 1))),
  'ok', 'la auxiliar cobra una hoja con ahorro: efectivo en sus dos cajas');
select is(pg_temp.pre('p14'), 'ok', 'la auxiliar hace el precierre de sus cajas');
select is(pg_temp.pre('p14'), 'ok', 'repetir la clave no hace otro');
select matches(pg_temp.pre('p14b'), '^P0001: Ya hiciste el precierre del día 14/06/2027', 'ni con otra clave');
select is(pg_temp.cajas_de(pg_temp.mio()), 'AAU,IAU', 'solo sus cajas: ni la general ni la del delegado');
select is((select count(*)::int from app.precierre_saldo where precierre_id = pg_temp.mio()), 2, 'con el saldo congelado de las dos');
select is((public.cierre_estado() ->> 'alcance') || ' ' || jsonb_array_length(public.cierre_estado() -> 'parciales') || ' ' || jsonb_array_length(public.cierre_estado() -> 'cajas'),
  'parcial 0 2', 'la auxiliar recibe solo lo suyo');

-- La barrera es por caja.
select pg_temp.con();
select lives_ok($$select pg_temp.ing(20, 'ING')$$, 'la contadora cobra en su caja con esa fecha');
select matches(pg_temp.err($$select pg_temp.ing(1, 'IAU')$$),
  '^P0001: La caja «Caja de la auxiliar» está en precierre del día 14/06/2027 \(lo hizo aux@test.local .*La reabre quien lo hizo o Contabilidad',
  'en la de la auxiliar no, y dice quién y qué hacer');
select matches(pg_temp.err($$select pg_temp.ing(1, 'IAU', '2027-06-11')$$), '^P0001: La caja «Caja de la auxiliar» está en precierre', 'ni con fecha anterior');
select matches(pg_temp.err($$select public.registrar_traspaso('t-1', '{"origen":"ING","destino":"IAU","importe":5,"glosa":"Prueba"}')$$),
  '^P0001: La caja «Caja de la auxiliar» está en precierre', 'un traspaso entre las dos se rechaza');
select matches(pg_temp.err($$select public.registrar_traspaso('t-2', '{"origen":"IAU","destino":"ING","importe":5,"glosa":"Prueba"}')$$),
  '^P0001: La caja «Caja de la auxiliar» está en precierre', 'en los dos sentidos');
select matches(pg_temp.err($$select pg_temp.egr(1, 'IAU')$$), '^P0001: La caja «Caja de la auxiliar» está en precierre', 'ni un egreso');
select matches(pg_temp.err($$select public.anular_recibos(array[(select v from ids where k = 'r-aux')], 'Prueba')$$),
  'La caja «Caja de la auxiliar» está en precierre', 'ni se anula un recibo suyo');
select is((select anulable::text || ' ' || (motivo_no like '%está en precierre%')::text from public.recibos_anulables((select v from ids where k = 'r-aux'))),
  'false true', 'y la ventana de anulación lo dice antes');
select lives_ok($$select pg_temp.egr(2, 'ING')$$, 'el egreso de la caja general sigue');
select pg_temp.aux();
select matches(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array[%L]::date[], 10, 100)', gen_random_uuid(), (select v from ids where k = 'v1'), (select lunes from sem offset 1 limit 1))),
  'está en precierre', 'un cobro con efectivo y ahorro se rechaza entero');
select matches(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'x', gen_random_uuid(), 'no es mío')), '^P0002', 'no reabre lo que no es suyo');

-- (b) Parcial abierto y general el mismo día.
select pg_temp.con();
select is(pg_temp.pre('g14'), 'ok', 'la contadora hace el general aunque haya un parcial abierto');
select is(pg_temp.cajas_de(pg_temp.general()), 'AHO,IDE,ING', 'el general deja fuera las cajas del parcial');
select is(public.cierre_estado() -> 'fuera', '["Ahorro de la auxiliar", "Caja de la auxiliar"]'::jsonb, 'y lo dice');
select is(jsonb_array_length(public.cierre_estado() #> '{parciales,0,cajas}'), 2, 'Contabilidad ve el parcial abierto y sus cajas');
select matches(pg_temp.err($$select pg_temp.ing(1, 'ING')$$), '^P0001: El día 14/06/2027 está en precierre', 'el general frena todas, como siempre');
select pg_temp.arquear('ING'); select pg_temp.arquear('IDE');
select is(pg_temp.cerrar(pg_temp.general()), 'ok', 'el general no pide contar las cajas del parcial');
select is(pg_temp.pases_de('IAU'), '', 'ni las pasa al banco');
-- La contadora cuenta la de la auxiliar: entra en el precierre de la auxiliar.
select is(pg_temp.arquear('IAU', 135), 140.00, 'se compara con lo de sus cajas');
select is((select precierre_id = pg_temp.mio() from app.arqueo_conteo order by n desc limit 1), true, 'y el conteo es de su precierre');
select pg_temp.aux();
select matches(pg_temp.err($$select public.preparar_ajuste('a1', (select id from app.arqueo_conteo order by n desc limit 1), 'Billete', 'Acta 1')$$), '^42501', 'la auxiliar no ajusta');
select pg_temp.con();
select is(pg_temp.err($$select public.registrar_ajuste('a1', (select id from app.arqueo_conteo order by n desc limit 1), 'Billete faltante', 'Acta ficticia 1')$$),
  'ok', 'Contabilidad registra el ajuste dentro del precierre de la auxiliar');
select pg_temp.aux();
select pg_temp.arquear('IAU'); select pg_temp.arquear('AAU');
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'y la auxiliar cierra las suyas después del general');
select is(pg_temp.pases_de('IAU'), '2027-06-15 135.00', 'un solo pase por caja');
select is(pg_temp.pases_de('AAU'), '2027-06-15 10.00', 'el ahorro a su banco');
select is(pg_temp.pases_de('ING'), '2027-06-15 118.00', 'y la general con el suyo');
select is(pg_temp.cuadre(), '', 'caja = mayor');
select matches(pg_temp.err($$select pg_temp.ing(1, 'IAU')$$), '^P0001: El día 14/06/2027 ya está cerrado', 'cerrado el general, manda su mensaje');

-- ============================================================ martes 15: parcial cerrado y después general
select pg_temp.es('2027-06-15');
select pg_temp.aux(); select pg_temp.ing(70, 'IAU');
select pg_temp.con(); select pg_temp.ing(30, 'ING');
select pg_temp.aux();
select is(pg_temp.pre('p15'), 'ok', 'precierre del martes');
select is(pg_temp.arquear('IAU'), 70.00, 'cuenta lo del martes');
select matches(pg_temp.err(format('select public.cerrar_dia(%L, %L, %L)', 'x', gen_random_uuid(), '{}')), '^P0002: Precierre no encontrado', 'no cierra un precierre ajeno');
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'cierra sus cajas sin contar la de ahorro, que está en cero');
select matches(pg_temp.err($$select public.reabrir_dia('r15', (select id from app.precierre where parcial and fecha = '2027-06-15'), 'me equivoqué')$$),
  '^P0001: El día ya está cerrado', 'lo cerrado no se reabre');
select matches(pg_temp.err($$select pg_temp.ing(1, 'IAU')$$), '^P0001: La caja «Caja de la auxiliar» ya está cerrada hasta el 15/06/2027 \(la cerró aux@', 'su caja quedó cerrada');
select is(public.cierre_estado() -> 'fechas', '[]'::jsonb, 'y no le queda día por precerrar');
select pg_temp.con();
select lives_ok($$select pg_temp.ing(5, 'ING')$$, 'la general sigue abierta');
select is(pg_temp.pre('g15'), 'ok', 'general del martes');
select is(pg_temp.cajas_de(pg_temp.general()), 'AHO,IDE,ING', 'sin las ya cerradas');
select pg_temp.arquear('ING');
select is(pg_temp.cerrar(pg_temp.general()), 'ok', 'sin ningún conteo de más');
select is((select count(*)::int from app.arqueo_conteo where caja_id = pg_temp.caja('IAU') and fecha = '2027-06-15'), 1, 'la de la auxiliar se contó una vez');
select is(pg_temp.pases_de('IAU'), '2027-06-15 135.00, 2027-06-16 70.00', 'y pasó una vez');
select is(pg_temp.cuadre(), '', 'caja = mayor');
select is(jsonb_array_length(public.cierre_estado() -> 'cierres_parciales'), 1, 'el cierre de la auxiliar de ese día queda a la vista de Contabilidad');

-- ============================================================ (a) general del miércoles abierto y la contadora ausente
select pg_temp.es('2027-06-16');
select pg_temp.con(); select pg_temp.ing(25, 'ING');
select is(pg_temp.pre('g16'), 'ok', 'la contadora hace el precierre y no vuelve');
select pg_temp.es('2027-06-17');
select pg_temp.aux();
select lives_ok($$select pg_temp.ing(40, 'IAU')$$, 'al día siguiente la auxiliar cobra');
select is((public.registrar_conteo('ctl', pg_temp.caja('IAU'), pg_temp.cortes(40)) ->> 'esperado')::numeric, 40.00,
  'su arqueo se compara con el saldo de hoy, no con el del general abierto');
select is((select precierre_id from app.arqueo_conteo order by n desc limit 1), null, 'y ese conteo no es del general');
select is(public.cierre_estado() ->> 'general', '2027-06-16', 'sabe que hay un general abierto');
select is(pg_temp.pre('p17'), 'ok', 'y hace su precierre igual');
select is(pg_temp.cajas_de(pg_temp.general()), 'AHO,IDE,ING', 'sus cajas salen del general');
select is(pg_temp.arquear('IAU'), 40.00, 'cuenta');
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'y cierra sin esperar a nadie');
select is(pg_temp.pases_de('IAU'), '2027-06-15 135.00, 2027-06-16 70.00, 2027-06-18 40.00', 'pasa al día siguiente del suyo');
select pg_temp.es('2027-06-18');
select pg_temp.con();
select pg_temp.arquear('ING');
select is(pg_temp.cerrar(pg_temp.general()), 'ok', 'la contadora vuelve y cierra el miércoles sin error');
select is((select count(*)::int from app.arqueo_conteo where caja_id = pg_temp.caja('IAU') and fecha = '2027-06-18'), 0, 'sin contar dos veces');
select is(pg_temp.pases_de('ING'), '2027-06-15 118.00, 2027-06-16 35.00, 2027-06-17 25.00', 'y sin pasar dos veces');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- ============================================================ (c) la auxiliar reabre su parcial y sigue cobrando
select pg_temp.aux(); select pg_temp.ing(20, 'IAU');
select is(pg_temp.pre('p18'), 'ok', 'precierre');
select pg_temp.arquear('IAU');
insert into ids select 'p18', pg_temp.mio();
select matches(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'r18', (select v from ids where k = 'p18'), ' ')), '^P0001: Escribe el motivo', 'con motivo');
select is(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'r18', (select v from ids where k = 'p18'), 'Llegó un socio')), 'ok', 'reabre su precierre');
select is((select motivo from app.precierre_fin where precierre_id = (select v from ids where k = 'p18')), 'Llegó un socio', 'queda el motivo');
select ok(exists (select 1 from app.audit_log where tabla like '%precierre_fin' and despues ->> 'motivo' = 'Llegó un socio'), 'y en la bitácora');
select lives_ok($$select pg_temp.ing(5, 'IAU')$$, 'sigue cobrando');
select is(pg_temp.pre('p18b'), 'ok', 'precierre otra vez');
select matches(pg_temp.cerrar(pg_temp.mio()), '^P0001: Falta contar Caja de la auxiliar', 'el conteo anterior ya no sirve');
select is(pg_temp.arquear('IAU'), 25.00, 'cuenta con lo nuevo');

-- Una caja compartida: en un solo precierre, y lo ajeno no se toca.
select pg_temp.adm();
select public.asignar_caja('a0000000-0000-0000-0000-0000000000d2', 'ingresos', 'BOB', 'IAU');
select pg_temp.aux2();
select matches(pg_temp.pre('q18'), '^P0001: aux@test.local ya tiene en precierre la caja «Caja de la auxiliar»', 'la otra persona no la precierra a la vez');
select matches(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'x', pg_temp.mio(), 'ajeno')), '^P0002', 'ni reabre el ajeno');
select matches(pg_temp.cerrar(pg_temp.mio()), '^P0002', 'ni lo cierra');
select is(jsonb_array_length(public.cierre_estado() -> 'parciales') || ' ' || coalesce(public.cierre_estado() ->> 'precierre', 'nada'), '0 nada', 'ni lo ve');
select pg_temp.adm();
select public.cambiar_caja_asignada('a0000000-0000-0000-0000-0000000000d2', 'IAU', 'quitar');
select pg_temp.aux();
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'cierra las suyas');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- Reabrir con un general abierto: las cajas vuelven al general.
select pg_temp.es('2027-06-21');
select pg_temp.con();
select is(pg_temp.pre('g21'), 'ok', 'general del lunes');
select pg_temp.aux();
select is(pg_temp.pre('p21'), 'ok', 'la auxiliar hace el suyo con el general abierto de la misma fecha');
select is(pg_temp.cajas_de(pg_temp.general()), 'AHO,IDE,ING', 'sus cajas salen');
select is(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'r21', pg_temp.mio(), 'Me equivoqué')), 'ok', 'reabre');
select is(pg_temp.cajas_de(pg_temp.general()), 'AAU,AHO,IAU,IDE,ING', 'y vuelven al general');
select matches(pg_temp.err($$select pg_temp.ing(1, 'IAU')$$), '^P0001: El día 21/06/2027 está en precierre', 'que las frena como a todas');
select pg_temp.con();
select lives_ok($$select public.reabrir_dia('r21g', pg_temp.general(), 'Prueba')$$, 'se reabre el general');

-- ============================================================ (d) auxiliar ausente: el general incluye sus cajas
select pg_temp.es('2027-06-22');
select pg_temp.aux(); select pg_temp.ing(15, 'IAU');
select pg_temp.es('2027-06-23');
select pg_temp.con();
select is(pg_temp.pre('g23'), 'ok', 'general sin que la auxiliar haya hecho nada');
select matches(pg_temp.cerrar(pg_temp.general()), '^P0001: Falta contar', 'pide contar');
select pg_temp.arquear('IAU'); select pg_temp.arquear('ING'); select pg_temp.arquear('IDE');
select is(pg_temp.cerrar(pg_temp.general()), 'ok', 'y cierra todo, como siempre');
select matches(pg_temp.pases_de('IAU'), '2027-06-24 15\.00$', 'también pasa lo de la auxiliar');

-- Un parcial que quedó abierto de ayer no frena el general de hoy; y se cierra después sin escribir en ese día.
select pg_temp.es('2027-06-24');
select pg_temp.aux(); select pg_temp.ing(12, 'IAU');
select is(pg_temp.pre('p24'), 'ok', 'precierre que no se cierra ese día');
select pg_temp.es('2027-06-25');
select lives_ok($$select pg_temp.ing(8, 'IAU')$$, 'al día siguiente cobra igual');
select pg_temp.con();
select is(pg_temp.pre('g25'), 'ok', 'general con el parcial de ayer abierto');
select is(pg_temp.cajas_de(pg_temp.general()), 'AHO,IDE,ING', 'sin las del parcial');
select is(pg_temp.cerrar(pg_temp.general()), 'ok', 'cierra');
select pg_temp.aux();
select is(pg_temp.arquear('IAU'), 12.00, 'el arqueo de ayer compara con lo de ayer');
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'y se cierra aunque el general ya llegó a hoy');
select matches(pg_temp.pases_de('IAU'), '2027-06-28 12\.00$', 'el pase va después del día que cerró Contabilidad (lunes)');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- ============================================================ (e) varios días sin contadora
create function pg_temp.dia_solo(p date, p_imp numeric) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.es(p); perform pg_temp.aux(); perform pg_temp.ing(p_imp, 'IAU');
  v := pg_temp.pre('e-' || p);
  perform pg_temp.arquear('IAU');
  return v || ' ' || pg_temp.cerrar(pg_temp.mio());
end $$;
select is(pg_temp.dia_solo('2027-06-28', 11) || pg_temp.dia_solo('2027-06-29', 22), 'ok okok ok', 'un día tras otro, sola');
select pg_temp.con();
select is(public.cierre_estado() ->> 'sin_cerrar_desde', null, 'lo que cerró la auxiliar no queda como día sin cerrar');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- ============================================================ fin de mes: un parcial abierto cuenta como día sin cerrar
select pg_temp.es('2027-06-30');
select pg_temp.aux(); select pg_temp.ing(9, 'IAU');
select is(pg_temp.pre('p30'), 'ok', 'precierre del 30');
select matches(pg_temp.err($$update app.periodo set estado = 'en_revision' where org_id = pg_temp.org() and '2027-06-30' between fecha_inicio and fecha_fin$$),
  '^P0001: No se puede pasar a revisión ni cerrar este mes: aux@test.local tiene sus cajas en precierre del día 30/06/2027. Primero cierra ese precierre o reábrelo',
  'el mes no pasa a revisión');

-- ============================================================ correcciones de la revisión: julio, desde un general limpio
create function pg_temp.ven() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000e2') $$;
create function pg_temp.ahorro(p_imp numeric) returns uuid language sql as $$
  select pg_temp.op(jsonb_build_object('sentido', 'entrada', 'caja', 'AAU', 'fecha', pg_temp.hoy()::text, 'persona_id', (select v from ids where k = 'juan'),
    'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'importe', p_imp)))) $$;
-- El general entero: precierre, contar lo que tiene dinero y cerrar.
create function pg_temp.todo(p_clave text) returns text language plpgsql as $$
declare v text; k record;
begin
  perform pg_temp.con();
  v := pg_temp.pre(p_clave);
  for k in select c.codigo from app.cierre_cajas(pg_temp.org(), pg_temp.hoy(), pg_temp.general()) x join app.caja c on c.id = x.caja_id where x.saldo <> 0 loop
    perform pg_temp.arquear(k.codigo);
  end loop;
  return v || ' ' || pg_temp.cerrar(pg_temp.general());
end $$;
create function pg_temp.conteo(p_caja text, p_monto numeric) returns jsonb language sql as $$
  select public.registrar_conteo('m-' || nextval('sq'), pg_temp.caja(p_caja), pg_temp.cortes(p_monto), 'Conteo de prueba') $$;
grant execute on all functions in schema pg_temp to authenticated;
select pg_temp.aux();
select public.reabrir_dia('r30', pg_temp.mio(), 'Fin de la prueba de fin de mes');
select pg_temp.es('2027-07-05');
select is(pg_temp.todo('g0705'), 'ok ok', 'julio empieza con un general limpio');

-- (1) Conteos con un general abierto de ayer.
select pg_temp.es('2027-07-06');
select pg_temp.aux(); select pg_temp.ing(30, 'IAU');
select pg_temp.con(); select pg_temp.ahorro(10); select pg_temp.ing(5, 'ING');
select pg_temp.ven(); select pg_temp.ing(10, 'IDE');
select pg_temp.con();
select is(pg_temp.pre('g0706'), 'ok', 'general del 6 con las cajas de la auxiliar');
insert into ids select 'primero', (pg_temp.conteo('IAU', 28) ->> 'conteo_id')::uuid;
insert into ids select 'segundo', (pg_temp.conteo('IAU', 29) ->> 'conteo_id')::uuid;
select matches(pg_temp.err(format('select public.cerrar_arqueo(%L, %L)', (select v from ids where k = 'primero'), 'Falta')), '^P0001: Hay un conteo más reciente',
  'recontar en el mismo precierre sigue reemplazando al anterior');
select pg_temp.arquear('ING'); select pg_temp.arquear('AAU'); select pg_temp.arquear('IDE');
select pg_temp.es('2027-07-07');
select pg_temp.aux(); select pg_temp.ing(40, 'IAU');
select pg_temp.con(); select pg_temp.ahorro(3);
select pg_temp.ven(); select pg_temp.ing(7, 'IDE');
select pg_temp.aux();
select is(pg_temp.arquear('IDE'), 10.00, 'la caja del delegado que cuenta la auxiliar sigue atada al general abierto');
select is((pg_temp.conteo('AAU', 13) ->> 'esperado')::numeric, 13.00, 'su caja de ahorro la controla con el saldo de hoy');
select public.cerrar_arqueo((select id from app.arqueo_conteo order by n desc limit 1), null);
select is((pg_temp.conteo('IAU', 70) ->> 'esperado')::numeric, 70.00, 'y la de ingresos igual');
select pg_temp.con();
select is(pg_temp.err(format('select public.cerrar_arqueo(%L, %L)', (select v from ids where k = 'segundo'), 'Falta un billete')), 'ok',
  'el control de la auxiliar no anula el conteo que Contabilidad hizo para el general');
select is((select string_agg((x ->> 'diferencia') || ' ' || (x ->> 'dia') || ' ' || coalesce(x ->> 'razon', 'ajustable'), ',')
    from jsonb_array_elements(public.cierre_estado() -> 'diferencias') x where x ->> 'caja_id' = pg_temp.caja('IAU')::text),
  '-1.00 2027-07-06 ajustable', 'su diferencia sigue a la vista');
select is(pg_temp.err(format('select public.preparar_ajuste(%L, %L, %L, %L)', 'aj-0706', (select v from ids where k = 'segundo'), 'Billete faltante', 'Acta ficticia 2')),
  'ok', 'y se puede preparar su ajuste');
select is(pg_temp.cerrar(pg_temp.general()), 'ok', 'el general se cierra con los conteos de Contabilidad');
select matches(pg_temp.pases_de('AAU'), '2027-07-07 10\.00$', 'y el ahorro pasa al banco, no se queda callado');
select matches(pg_temp.pases_de('IAU'), '2027-07-07 29\.00$', 'igual que ingresos');

-- (3) y (5) Un parcial que se cierra después de un general posterior.
select pg_temp.es('2027-07-08');
select pg_temp.aux();
select is(pg_temp.pre('p0708'), 'ok', 'precierre del 8');
select pg_temp.arquear('IAU'); select pg_temp.arquear('AAU');
select pg_temp.es('2027-07-09');
select is(pg_temp.todo('g0709'), 'ok ok', 'general del 9 sin las cajas del parcial');
select pg_temp.aux();
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'el parcial del 8 se cierra después');
select pg_temp.con();
select is((select count(*)::int from jsonb_array_elements(public.cierre_estado() -> 'cierres_parciales') x where x ->> 'fecha' = '2027-07-08'), 1,
  'Contabilidad lo ve aunque sea anterior al último general');
select is((select count(*)::int from jsonb_array_elements(public.cierre_estado() -> 'cierres_parciales') x where x ->> 'fecha' < '2027-07-08'), 0,
  'los cerrados antes de ese general ya no se listan');
select is(app.aviso_pase(pg_temp.org(), array['2027-07-09'::date]), null, 'no avisa de un pase que ya salió con la fecha que le toca');
select matches(public.guardar_feriados('[{"fecha":"2027-07-12","nombre":"Feriado de prueba"}]'),
  'el cierre del 08/07/2027 pasó el dinero a banco con fecha 12/07/2027 y con este cambio le tocaría el 13/07/2027', 'un feriado en la fecha del pase sí avisa');
select public.borrar_feriado('2027-07-12');

-- (2) y (9) Cierra el viernes y cobra el sábado.
select pg_temp.es('2027-07-12');
select is(pg_temp.todo('g0712'), 'ok ok', 'general del lunes');
select pg_temp.es('2027-07-16');
select pg_temp.aux(); select pg_temp.ing(12, 'IAU');
select pg_temp.con(); select pg_temp.ahorro(1);
select pg_temp.aux();
select is(pg_temp.pre('p0716'), 'ok', 'precierre del viernes');
select pg_temp.arquear('IAU'); select pg_temp.arquear('AAU');
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'cierra el viernes con pase al lunes');
select is(public.cierre_estado() ->> 'pase_pendiente', null, 'el mismo día lo que pasa es que sus cajas ya están cerradas');
select pg_temp.es('2027-07-17');
select pg_temp.aux(); select pg_temp.ing(6, 'IAU');
select is(public.cierre_estado() -> 'fechas', '[]'::jsonb, 'el sábado no tiene día por precerrar');
select is((public.cierre_estado() #>> '{pase_pendiente,fecha}') || ' ' || (public.cierre_estado() #>> '{pase_pendiente,cajas}'), '2027-07-19 Ahorro de la auxiliar, Caja de la auxiliar', 'y la pantalla sabe que es por el pase del lunes');
select is(jsonb_array_length(public.cierre_estado() -> 'cajas'), 2, 'sigue viendo sus cajas con su saldo');
select pg_temp.con();
select is(pg_temp.pre('g0717'), 'ok', 'general del sábado');
select is(pg_temp.cajas_de(pg_temp.general()), 'AHO,IDE,ING', 'sin las cajas cuyo pase salió con fecha posterior');
select public.reabrir_dia('r0717', pg_temp.general(), 'Prueba');

-- (4) Días sin cerrar, caja por caja.
select pg_temp.es('2027-07-19');
select is(pg_temp.todo('g0719'), 'ok ok', 'general del lunes');
select pg_temp.es('2027-07-20');
select pg_temp.con();
select lives_ok($$select public.registrar_traspaso('t-0720', '{"origen":"BNU","destino":"IAU","importe":5,"glosa":"Cambio para la caja","referencia":"BOL-0720"}')$$, 'del banco a la caja de la auxiliar');
select pg_temp.aux();
select is(pg_temp.pre('p0720'), 'ok', 'precierre del 20');
select pg_temp.arquear('IAU');
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'la auxiliar cierra');
select pg_temp.es('2027-07-21');
select pg_temp.con();
select is(public.cierre_estado() ->> 'sin_cerrar_desde', null, 'el lado banco de un traspaso no deja el día sin cerrar');
select pg_temp.aux(); select pg_temp.ing(8, 'IAU');
select is(pg_temp.pre('p0721'), 'ok', 'precierre del 21');
select is(pg_temp.todo('g0721'), 'ok ok', 'general del 21 sin sus cajas');
select pg_temp.es('2027-07-22');
select pg_temp.con();
select is(public.cierre_estado() ->> 'sin_cerrar_desde', null, 'con el parcial abierto ya se ve en «parciales»');
select pg_temp.aux();
select is(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'r0721', pg_temp.mio(), 'Me equivoqué')), 'ok', 'reabre el parcial');
select is(public.cierre_estado() ->> 'barrera', '2027-07-21', 'y sabe que el general sigue frenando hasta ese día');
select pg_temp.con();
select is(public.cierre_estado() ->> 'sin_cerrar_desde', '2027-07-21', 'esa plata no entró en ningún cierre y se avisa');
select is(pg_temp.todo('g0722'), 'ok ok', 'el general siguiente la recoge');
select pg_temp.es('2027-07-23');
select pg_temp.con();
select is(public.cierre_estado() ->> 'sin_cerrar_desde', null, 'y el aviso se va');

-- (6) Una caja compartida que ya cerró otra persona.
select pg_temp.adm();
select public.asignar_caja('a0000000-0000-0000-0000-0000000000d2', 'ingresos', 'BOB', 'IAU');
select pg_temp.aux2(); select pg_temp.ing(4, 'IAU');
select pg_temp.con(); select pg_temp.ahorro(2);
select pg_temp.aux2();
select is(pg_temp.pre('q0723'), 'ok', 'la otra persona precierra la compartida');
select pg_temp.arquear('IAU');
select is(pg_temp.cerrar(pg_temp.mio('a0000000-0000-0000-0000-0000000000d2')), 'ok', 'y la cierra');
select pg_temp.aux();
select is(public.cierre_estado() -> 'fechas', '["2027-07-23"]'::jsonb, 'a la auxiliar le queda el día por su otra caja');
select is(pg_temp.pre('p0723'), 'ok', 'y puede precerrar');
select is(pg_temp.cajas_de(pg_temp.mio()), 'AAU', 'solo la que no está cerrada');
select pg_temp.arquear('AAU');
select is(pg_temp.cerrar(pg_temp.mio()), 'ok', 'y cierra');
select pg_temp.aux2();
select matches(pg_temp.pre('q0723b'), '^P0001: Tus cajas ya están cerradas con esa fecha', 'si no queda ninguna, lo dice');
select pg_temp.adm();
select public.cambiar_caja_asignada('a0000000-0000-0000-0000-0000000000d2', 'IAU', 'quitar');

-- (3) Sin tope: once cierres seguidos de la auxiliar se ven los once.
select is((select string_agg(distinct pg_temp.dia_solo(d::date, 1), ',') from unnest(array['2027-07-26', '2027-07-27', '2027-07-28', '2027-07-29', '2027-07-30',
  '2027-08-02', '2027-08-03', '2027-08-04', '2027-08-05', '2027-08-06', '2027-08-09']) d), 'ok ok', 'once días sola');
select pg_temp.con();
select is((select count(*)::int from jsonb_array_elements(public.cierre_estado() -> 'cierres_parciales') x where x ->> 'fecha' >= '2027-07-26'), 11, 'y se listan todos');
select is(pg_temp.cuadre(), '', 'caja = mayor');

-- ============================================================ segunda revisión: un faltante no se ajusta dos veces
create function pg_temp.ultimo() returns uuid language sql security definer as $$ select id from app.arqueo_conteo order by n desc limit 1 $$;
create function pg_temp.contar_resto() returns void language plpgsql as $$
declare k record;
begin
  for k in select c.codigo from app.cierre_cajas(pg_temp.org(), pg_temp.hoy(), pg_temp.general()) x join app.caja c on c.id = x.caja_id
      where x.saldo <> 0 and c.codigo <> 'IAU' loop
    perform pg_temp.arquear(k.codigo);
  end loop;
end $$;
create function pg_temp.ajustar(p_clave text, p_conteo text) returns text language sql as $$
  select pg_temp.err(format('select public.registrar_ajuste(%L, %L, %L, %L)', p_clave, (select v from ids where k = p_conteo), 'Billete faltante', 'Acta ficticia')) $$;
grant execute on all functions in schema pg_temp to authenticated;
select pg_temp.es('2027-08-10');
select is(pg_temp.todo('g0810'), 'ok ok', 'general limpio antes de los ajustes');

-- Primero el conteo de Contabilidad y después el control de la auxiliar.
select pg_temp.es('2027-08-11');
select pg_temp.aux(); select pg_temp.ing(30, 'IAU');
select pg_temp.con();
select is(pg_temp.pre('g0811'), 'ok', 'general del 11');
select pg_temp.arquear('IAU', 29);
insert into ids select 'contab', pg_temp.ultimo();
select pg_temp.contar_resto();
select pg_temp.es('2027-08-12');
select pg_temp.aux(); select pg_temp.ing(40, 'IAU');
select pg_temp.arquear('IAU', 69);
insert into ids select 'control', pg_temp.ultimo();
select pg_temp.con();
select is(pg_temp.ajustar('doble-1', 'contab'), 'ok', 'un ajuste normal se registra');
select is(pg_temp.cerrar(pg_temp.general()), 'ok', 'y el general se cierra');
select matches(pg_temp.ajustar('doble-2', 'control'), '^P0001: Después de este conteo se registró el ajuste AJ .+: cuenta de nuevo la caja',
  'el mismo billete no se ajusta otra vez desde el control');
select matches((select string_agg((x ->> 'ajustable') || ' ' || (x ->> 'razon'), ',') from jsonb_array_elements(public.cierre_estado() -> 'diferencias') x
    where x ->> 'caja_id' = pg_temp.caja('IAU')::text), '^false Después de este conteo se registró el ajuste AJ', '«Diferencias» ya no lo ofrece');
select is(pg_temp.saldo('IAU'), 40.00, 'el libro es lo que hay');
-- Anulado ese ajuste, el control vuelve a valer.
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)',
  (select id from app.operacion where origen = 'arqueo_ajuste' and revierte_a is null order by seq desc limit 1), 'Apareció el billete')), 'ok', 'se anula el ajuste');
select is(pg_temp.ajustar('doble-3', 'control'), 'ok', 'un ajuste anulado no cuenta');
select is(pg_temp.saldo('IAU'), 40.00, 'y el libro vuelve a ser lo que hay');

-- Al revés: primero se ajusta el de la auxiliar (en su parcial) y después se intenta el de Contabilidad.
select pg_temp.es('2027-08-16');
select is(pg_temp.todo('g0816'), 'ok ok', 'general limpio');
select pg_temp.es('2027-08-17');
select pg_temp.aux(); select pg_temp.ing(30, 'IAU');
select pg_temp.con();
select is(pg_temp.pre('g0817'), 'ok', 'general del 17');
select pg_temp.arquear('IAU', 29);
insert into ids select 'contab2', pg_temp.ultimo();
select is(pg_temp.err(format('select public.preparar_ajuste(%L, %L, %L, %L)', 'doble-4', (select v from ids where k = 'contab2'), 'Billete faltante', 'Acta ficticia')),
  'ok', 'Contabilidad deja preparado su ajuste');
select pg_temp.es('2027-08-18');
select pg_temp.aux(); select pg_temp.ing(40, 'IAU');
select is(pg_temp.pre('p0818'), 'ok', 'la auxiliar hace su precierre');
select pg_temp.arquear('IAU', 69);
insert into ids select 'parcial', pg_temp.ultimo();
select pg_temp.con();
select is(pg_temp.ajustar('doble-5', 'parcial'), 'ok', 'el ajuste dentro de un parcial sigue funcionando');
select pg_temp.aux();
select is(pg_temp.err(format('select public.reabrir_dia(%L, %L, %L)', 'r0818', pg_temp.mio(), 'Falta algo')), 'ok', 'reabre su parcial');
select pg_temp.con();
select matches(pg_temp.err(format('select public.autorizar_ajuste(%L)', (select id from app.arqueo_ajuste where clave = 'doble-4'))),
  '^P0001: Después de este conteo se registró el ajuste AJ', 'el preparado antes ya no se autoriza, aunque el otro ajuste lleve fecha posterior');
select public.reabrir_dia('r0817', pg_temp.general(), 'Prueba');

-- ============================================================ segunda revisión: la pantalla y el precierre miran las mismas cajas
select pg_temp.es('2027-08-23');
select is(pg_temp.todo('g0823'), 'ok ok', 'general limpio');
select pg_temp.es('2027-08-24');
select pg_temp.con(); select pg_temp.ahorro(3);
select pg_temp.es('2027-08-25');
select pg_temp.adm();
select public.asignar_caja('a0000000-0000-0000-0000-0000000000d2', 'ingresos', 'BOB', 'IAU');
select pg_temp.aux2(); select pg_temp.ing(4, 'IAU');
select is(pg_temp.pre('q0825'), 'ok', 'la otra persona precierra la compartida');
select pg_temp.arquear('IAU');
select is(pg_temp.cerrar(pg_temp.mio('a0000000-0000-0000-0000-0000000000d2')), 'ok', 'y la cierra');
select pg_temp.es('2027-08-26');
select pg_temp.aux();
select is(public.cierre_estado() -> 'fechas', '["2027-08-26", "2027-08-25"]'::jsonb, 'a la auxiliar se le proponen los dos días');
select is(pg_temp.err($$select public.precierre_dia('p0825', '2027-08-25')$$), 'ok', 'y el que se propone se puede precerrar');
select is(pg_temp.cajas_de(pg_temp.mio()), 'AAU', 'con la caja que sigue abierta');

select * from finish();
rollback;
