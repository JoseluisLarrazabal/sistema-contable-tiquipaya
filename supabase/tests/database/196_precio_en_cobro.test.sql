begin;
select no_plan();

-- Otro precio en la ventanilla (CTO, 25-dic-2026): se cobra lo escrito, la tarifa no cambia y queda la huella en la línea y en el asiento.
create or replace function app.hoy(p_org uuid) returns date language sql stable set search_path = '' as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, '2027-06-16'::date) $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2026-01-01'); -- antes de la gestión que se cobra
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.codigo = '21', 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos', 'deudora', 'activo', true), ('12', 'Caja ahorro', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false), ('21', 'Ahorro', 'acreedora', 'pasivo', true), ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Cobros', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR', 'AH']) s;
select public.guardar_caja('ING', 'Ingresos', 'ingresos', 'BOB', '11'), public.guardar_caja('AHO', 'Ahorro', 'ahorro', 'BOB', '12');
insert into app.centro_costo (org_id, codigo, nombre, vigente_desde)
select 'aaaaaaaa-0000-0000-0000-000000000001', f, f, '2026-01-01' from unnest(array['ADM', 'PCA', 'PDE', 'PFE', 'FAS']) f;
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON,AUX}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV'), ('RADIO', 'FR'), ('ANUAL', 'FR')) x (c, s);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM}');
select public.fijar_uso_concepto('hoja', 'HOJA'), public.fijar_uso_concepto('nivelacion', 'NIVEL'), public.fijar_uso_concepto('frecuencia_semanal', 'RADIO'),
  public.fijar_uso_concepto('frecuencia_anual', 'ANUAL'), public.fijar_uso_concepto('ahorro', 'AHORRO');
select pg_temp.como('CON');
select public.guardar_tarifa(c, '2026-01-01', p) from (values ('HOJA', 90), ('NIVEL', 80), ('RADIO', 54), ('ANUAL', 2000)) x (c, p);
select pg_temp.como('ADM');
select public.guardar_regla(c, 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['RADIO', 'ANUAL']) c;
select public.guardar_regla('HOJA', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total",
  "fondos":[{"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]}]');
select public.guardar_regla('NIVEL', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total",
  "fondos":[{"fondo":"ADM","importe":50},{"fondo":"PCA","importe":30}]}]');
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2026-01-01');
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Ana Ficticia', '1234567', 'natural');
insert into ids select k, public.registrar_vehiculo(upper(k), m, null, pl, pg_temp.v('ana'), '2027-01-01')
from (values ('v1', 'hoja_ruta', '1001ABC'), ('v2', 'hoja_ruta', '1002ABC'), ('v3', 'hoja_ruta', '1003ABC'), ('r1', 'radio_movil', '2001RDM'), ('q1', 'volqueta', '3001VOL')) x (k, m, pl);
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, 2026, 0, true, 'fixture de prueba' from app.vehiculo v;
-- La frecuencia se paga en orden: el radiomóvil trae del sistema anterior las 23 semanas de 2027 ya transcurridas.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, motivo)
select v.org_id, v.id, 2027, 23, 'fixture de prueba' from app.vehiculo v where v.codigo = 'R1';
grant execute on all functions in schema pg_temp to authenticated;
-- Lo que quedó: «precio/tarifa/importe» de cada línea del cobro y «fondo importe» del Haber de sus asientos.
create function pg_temp.lineas(int) returns text language sql security definer as $$
  select string_agg(l.precio || '/' || coalesce(l.precio_tarifa::text, '-') || '/' || l.importe, ', ' order by o.numero, o.serie)
  from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.grupo_id = pg_temp.k($1) and o.revierte_a is null and o.serie <> 'AH' $$;
create function pg_temp.haber(int) returns text language sql security definer as $$
  select string_agg(coalesce(c.codigo, '-') || ' ' || l.haber, ', ' order by o.numero, o.serie, c.codigo)
  from app.operacion o join app.asiento a on a.operacion_id = o.id join app.asiento_linea l on l.asiento_id = a.id left join app.centro_costo c on c.id = l.centro_costo_id
  where o.grupo_id = pg_temp.k($1) and o.revierte_a is null and l.haber > 0 and o.serie <> 'AH' $$;
create function pg_temp.glosas(int) returns text language sql security definer as $$
  select string_agg(a.glosa, ' | ' order by o.numero) from app.operacion o join app.asiento a on a.operacion_id = o.id where o.grupo_id = pg_temp.k($1) and o.revierte_a is null and o.serie <> 'AH' $$;
set local role authenticated;

-- ============================================================ el reparto llevado a otro precio
reset role;
create function pg_temp.rep(p numeric) returns text language sql as $$
  select string_agg(x.fondo || ' ' || x.importe, ', ' order by x.fondo) || ' = ' || sum(x.importe) from jsonb_to_recordset(app.reparto_a_precio(
    '[{"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]', p)) x (fondo text, importe numeric) $$;
select is(pg_temp.rep(45), 'ADM 28.50, FAS 3.00, PCA 9.00, PDE 1.50, PFE 3.00 = 45.00', 'la mitad del precio, la mitad a cada fondo');
select is(pg_temp.rep(100), 'ADM 63.33, FAS 6.67, PCA 20.00, PDE 3.33, PFE 6.67 = 100.00', 'los centavos que sobran van a los restos mayores');
select is(pg_temp.rep(0.03), 'ADM 0.02, PCA 0.01 = 0.03', 'a quien no le toca ni un centavo no lleva línea');
select is((select count(*)::int from generate_series(1, 20000) c where (select sum(x.importe) from jsonb_to_recordset(app.reparto_a_precio(
    '[{"fondo":"ADM","importe":57},{"fondo":"PCA","importe":18},{"fondo":"PDE","importe":3},{"fondo":"PFE","importe":6},{"fondo":"FAS","importe":6}]', c / 100.0)) x (importe numeric)) <> c / 100.0),
  0, 'de 0,01 a 200,00 siempre suma el precio exacto');
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

-- ============================================================ cobrar
select pg_temp.como('AUX');
select is(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(1), pg_temp.v('r1'), array['2027-06-07', '2027-06-14']::date[], 80, 40)$$), 'ok', 'la auxiliar cobra dos semanas de radiomóvil a Bs 40');
select is(pg_temp.lineas(1), '40.00/54.00/80.00', 'la línea guarda el precio cobrado y la tarifa');
select is(pg_temp.haber(1), '- 80.00', 'el asiento va por lo cobrado');
select matches(pg_temp.glosas(1), 'precio cambiado a Bs 40,00 \(tarifa Bs 54,00\)', 'y lo dice');
select is(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(1), pg_temp.v('r1'), array['2027-06-07', '2027-06-14']::date[], 80, 40)$$), 'ok', 'repetir el envío devuelve lo mismo');
select is((select count(*)::int from public.ultimos_cobros(10)), 1, 'sin cobrar dos veces');

select is(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(2), pg_temp.v('v1'), array['2027-06-07', '2027-06-14', '2027-06-21']::date[], 10, 310, 1, 100)$$), 'ok',
  'hojas a Bs 100 con una semana atrasada y ahorro: el precio vale para las tres');
select is(pg_temp.lineas(2), '100.00/90.00/100.00, 100.00/80.00/100.00, 100.00/90.00/100.00', 'cada línea con su tarifa: la atrasada, la de nivelación');
select matches(pg_temp.haber(2), 'ADM 63.33, FAS 6.67, PCA 20.00, PDE 3.33, PFE 6.67', 'el reparto por fondo, en proporción');
select matches(pg_temp.haber(2), 'ADM 62.50, PCA 37.50', 'también el de las semanas atrasadas');

select is(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(3), pg_temp.v('v2'), array['2027-06-14']::date[], null, 90)$$), 'ok', 'sin escribir precio, la tarifa: no cambió');
select is(pg_temp.lineas(3) || ' ' || pg_temp.haber(3), '90.00/-/90.00 ADM 57.00, FAS 6.00, PCA 18.00, PDE 3.00, PFE 6.00', 'como siempre');
select unalike(pg_temp.glosas(3), '%precio cambiado%', 'y sin aviso en el asiento');
select is(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(4), pg_temp.v('v2'), array['2027-06-21']::date[], null, 90, 0, 90)$$), 'ok', 'escribir la misma tarifa');
select is(pg_temp.lineas(4), '90.00/-/90.00', 'no cuenta como cambio');
select is(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(5), pg_temp.v('q1'), 2027, 1500, 1500)$$), 'ok', 'la volqueta también');
select is(pg_temp.lineas(5), '1500.00/2000.00/1500.00', 'con su tarifa guardada');

-- ============================================================ lo que se rechaza
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(10), pg_temp.v('v3'), array['2027-06-14']::date[], null, 90, 0, 70)$$), '^P0001: el total cambió: ahora es Bs 70', 'el total tiene que ser el del precio escrito');
select matches(pg_temp.err(format($$select public.cobrar_hojas(pg_temp.k(10), pg_temp.v('v3'), array['2027-06-14']::date[], null, 90, 0, %L)$$, p)), '^P0001: el precio va de', 'precio inválido: ' || p)
from unnest(array['0', '-5', '0.05', '10.005', 'NaN', '1000000']) p;
select matches(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(10), pg_temp.v('r1'), array['2027-05-31', '2027-06-21']::date[], 1200000, 600000)$$), '^P0001: el cobro no puede pasar', 'un recibo que no se podría imprimir');
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(1), pg_temp.v('r1'), array['2027-06-07']::date[], null, 40, 1, 40)$$), 'ya se usó con otros datos', 'la misma clave con otra cosa');
reset role;
select pg_temp.como('ADM');
select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = 'VEN')), true);
set local role authenticated;
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(11), pg_temp.v('v3'), array['2027-06-14']::date[], null, 70, 0, 70)$$), '^42501: ', 'el delegado no cambia el precio');
reset role;
select is((select count(*)::int from app.operacion where grupo_id in (pg_temp.k(10), pg_temp.k(11))), 0, 'nada de eso quedó registrado');
select is((select string_agg(t.precio::text, ',' order by t.precio) from app.tarifa t), '54.00,80.00,90.00,2000.00', 'las tarifas no cambiaron');
-- Por debajo de la ventanilla: otro precio exige decir la tarifa verdadera.
select pg_temp.como('ADM');
select matches(pg_temp.err(format($$select app.registrar_operacion('{"idempotency_key":"x%s","sentido":"entrada","caja":"ING","persona_id":"%s","vehiculo_id":"%s","lineas":[{"concepto":"RADIO","cantidad":1,"precio":40%s,"semana":24,"gestion":2027}]}')$$,
  n, pg_temp.v('ana'), pg_temp.v('r1'), t)), m, d)
from (values (1, '', 'cobra por tarifa', 'sin la tarifa se rechaza'), (2, ',"tarifa":50', 'la tarifa del concepto RADIO cambió', 'con una tarifa que no es la vigente también')) x (n, t, m, d);

-- ============================================================ anular y talonario
select is(pg_temp.err(format('select app.anular_operacion(%L, %L, %L)', (select id from app.operacion where grupo_id = pg_temp.k(2) and serie = 'HR' order by numero desc limit 1), '2027-06-16', 'prueba')), 'ok',
  'un cobro con otro precio se anula como cualquiera');
select is((select sum(l.debe - l.haber) from app.asiento_linea l), 0::numeric, 'los asientos cuadran');
select is((select count(*)::int from app.operacion o where not exists (select 1 from app.asiento a where a.operacion_id = o.id)), 0, 'ninguna operación sin asiento');
select pg_temp.como('CON');
set local role authenticated;
select is(pg_temp.err($$select public.registrar_contingencia('2027-06-15', (select id from quien where rol = 'AUX'), '77', 'cobrar_hojas',
  jsonb_build_object('p_clave', pg_temp.k(20), 'p_vehiculo', pg_temp.v('v3'), 'p_lunes', array['2027-06-14'], 'p_ahorro', null, 'p_total_esperado', 70, 'p_atrasadas', 0, 'p_precio', 70))$$), 'ok', 'el recibo del talonario con otro precio');
select is(pg_temp.lineas(20), '70.00/90.00/70.00', 'queda igual que en la ventanilla');
reset role;

select * from finish();
rollback;
