begin;
select no_plan();

-- CFG-02: a qué fondo va cada concepto, con fecha; varios a la vez; solo Contabilidad.

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'),
  ('FIS', 'a0000000-0000-0000-0000-00000000000f'), ('OTRA', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol = 'OTRA' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, (case when rol = 'OTRA' then 'CON' else rol end)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create temp table reloj (hoy date);
insert into reloj values ('2027-06-16');
grant select on reloj to authenticated;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin
  execute p; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
-- Lo que hace pg_temp.dist: el cambio, con el resultado o el error en texto.
create function pg_temp.dist(p_conceptos text[], p_fondo text, p_fondos jsonb, p_desde date, p_confirmar boolean default false) returns text language plpgsql as $$
begin
  return public.guardar_distribucion(p_conceptos, p_fondo, p_fondos, p_desde, p_confirmar)::text;
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.fondo(p_concepto text, p_fecha date) returns text language sql security definer as $$
  select f.codigo from app.centro_costo f where f.id = app.fondo_de(pg_temp.org(), (select k.id from app.concepto k where k.org_id = pg_temp.org() and k.codigo = p_concepto), p_fecha) $$;
create temp table op (k text primary key, id uuid);
create function pg_temp.op(p_k text, p_concepto text, p_importe numeric, p_fecha date default null) returns void language plpgsql as $$
begin
  insert into op values (p_k, app.registrar_operacion(jsonb_strip_nulls(jsonb_build_object('idempotency_key', p_k, 'fecha', p_fecha,
    'sentido', case when p_concepto = 'LUZ' then 'salida' else 'entrada' end, 'caja', 'ING', 'lineas', jsonb_build_array(jsonb_build_object('concepto', p_concepto, 'importe', p_importe))))));
  set constraints all immediate; set constraints all deferred;
end $$;
-- Fondos del asiento de una operación, sin la línea de la caja.
create function pg_temp.fondos(p_k text) returns text language sql as $$
  select coalesce(string_agg(coalesce(f.codigo, '-') || ' ' || (l.debe + l.haber), ', ' order by f.codigo), 'pendiente')
  from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id and c.codigo not in ('11', '12') left join app.centro_costo f on f.id = l.centro_costo_id
  where a.operacion_id = (select id from op where k = p_k) $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values (pg_temp.org(), 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja', 'deudora', 'activo', true), ('12', 'Banco', 'deudora', 'activo', true), ('4', 'Ingresos', 'acreedora', 'ingreso', false),
  ('41', 'Hojas', 'acreedora', 'ingreso', true), ('42', 'Multas', 'acreedora', 'ingreso', true), ('6', 'Gastos', 'deudora', 'gasto', false), ('61', 'Luz', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo(f, f, '2027-01-01') from unnest(array['ADM', 'BC', 'FAS', 'LIBRE']) f;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'IN', 'EG', 'AH']) s;
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_cuenta_bancaria('BCO', 'Banco Uno', 'Banco Ficticio', '100-1', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja', 'ingreso_restringido', 'HR', null, false, true, false);
select public.guardar_concepto('CERT', 'Certificación', 'ingreso_libre', 'IN', 'ADM', false, true, false);
select public.guardar_concepto('MULTA', 'Multa', 'ingreso_libre', 'IN', 'ADM', false, true);
select public.guardar_concepto('OTRO', 'Otro ingreso', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_concepto('NUEVO', 'Sin cuenta', 'ingreso_libre', 'IN', 'ADM', false, true, false);
select public.guardar_concepto('LUZ', 'Luz', 'egreso', 'EG', 'ADM', false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select pg_temp.como('CON');
select public.guardar_tarifa('HOJA', '2027-01-01', 90), public.guardar_tarifa('CERT', '2027-01-01', 100), public.guardar_tarifa('NUEVO', '2027-01-01', 100);
select public.guardar_regla_simple('HOJA', '41', false, false, '[{"fondo":"ADM","importe":80},{"fondo":"FAS","importe":10}]', '2027-01-01');
select public.guardar_regla_simple(c, a, false, f, null, '2027-01-01') from (values ('CERT', '41', true), ('MULTA', '42', true), ('OTRO', '42', false), ('LUZ', '61', true)) x (c, a, f);
select pg_temp.op('m0', 'MULTA', 50);
select is(pg_temp.fondos('m0'), 'ADM 50.00', 'antes del cambio, la multa va a Administración');

-- ============================================================ cambio programado, de varios a la vez
select is(pg_temp.dist('{MULTA,CERT,LUZ}', 'BC', null, '2027-07-01'), '3', 'tres conceptos pasan a la Bolsa Común desde el 1 de julio');
select is((select string_agg(c || ' ' || pg_temp.fondo(c, '2027-06-30') || ' ' || pg_temp.fondo(c, '2027-07-01'), ', ' order by c) from unnest(array['MULTA', 'CERT', 'LUZ']) c),
  'CERT ADM BC, LUZ ADM BC, MULTA ADM BC', 'hasta el día anterior rige el de antes');
select is((select fondo from public.v_conceptos where codigo = 'MULTA'), 'ADM', 'el catálogo muestra el de hoy');
select is((select string_agg(concepto || ' ' || vigente_desde || ' ' || fondo, ', ' order by concepto) from public.v_concepto_fondos), 'CERT 2027-07-01 BC, LUZ 2027-07-01 BC, MULTA 2027-07-01 BC', 'y los cambios con su fecha');
select pg_temp.op('m1', 'MULTA', 50);
select is(pg_temp.fondos('m1'), 'ADM 50.00', 'lo de hoy sigue yendo al fondo de hoy');
update reloj set hoy = '2027-07-02';
select pg_temp.op('m2', 'MULTA', 50), pg_temp.op('c2', 'CERT', 100), pg_temp.op('l2', 'LUZ', 20);
select is(pg_temp.fondos('m2') || ' | ' || pg_temp.fondos('c2') || ' | ' || pg_temp.fondos('l2'), 'BC 50.00 | BC 100.00 | BC 20.00', 'lo nuevo va a la Bolsa Común: ingreso libre, con precio y egreso');
select pg_temp.op('m3', 'MULTA', 50, '2027-06-20');
select is(pg_temp.fondos('m3'), 'ADM 50.00', 'algo de junio registrado en julio va al fondo que regía en junio');
select is(pg_temp.fondos('m0') || ' ' || pg_temp.fondos('m1'), 'ADM 50.00 ADM 50.00', 'lo ya registrado no cambia');
select is((public.registrar_ingreso('i1', '{"concepto":"CERT","importe":100,"fondo":"BC","pagador":"Público"}') ->> 'numero') is not null, true, 'la ventanilla cobra con el fondo nuevo');
select matches(pg_temp.err($$select public.registrar_ingreso('i2', '{"concepto":"CERT","importe":100,"fondo":"ADM","pagador":"Público"}')$$), '^P0001: el fondo del concepto CERT cambió', 'y rechaza el que mostraba antes');

-- ============================================================ de reparto a un fondo, y al revés
select is(pg_temp.dist('{HOJA}', 'BC', null, '2027-07-05'), '1', 'la hoja deja de repartirse');
select is(pg_temp.dist('{CERT,NUEVO}', null, '[{"fondo":"ADM","importe":60},{"fondo":"BC","importe":40}]', '2027-07-05'), 'P0001: concepto NUEVO: todavía no tiene cuenta contable: ponla antes de repartir',
  'repartir pide que el concepto tenga cuenta');
select is(pg_temp.fondo('CERT', '2027-07-05'), 'BC', 'y como uno falló, no cambió ninguno');
select is(pg_temp.dist('{CERT}', null, '[{"fondo":"BC","importe":40},{"fondo":"ADM","importe":60}]', '2027-07-05'), '1', 'la certificación pasa a repartirse');
select pg_temp.op('h1', 'HOJA', 90);
select is(pg_temp.fondos('h1'), 'ADM 80.00, FAS 10.00', 'antes de la fecha, la hoja se reparte');
update reloj set hoy = '2027-07-06';
select pg_temp.op('h2', 'HOJA', 90), pg_temp.op('c3', 'CERT', 100);
select is(pg_temp.fondos('h2') || ' | ' || pg_temp.fondos('c3'), 'BC 90.00 | ADM 60.00, BC 40.00', 'desde la fecha, cada una con lo suyo');
select is((select count(*)::int from app.operacion_pendiente where org_id = pg_temp.org()), 0, 'ningún cobro queda sin asiento');
select is((select string_agg(distinct cuenta_codigo, ' ') from public.v_reglas where concepto = 'HOJA' and cuenta_codigo is not null), '41', 'la cuenta contable no se toca');
select is(pg_temp.dist('{CERT}', null, '[{"fondo":"ADM","importe":60},{"fondo":"BC","importe":40}]', '2027-07-06') || (select ' ' || count(distinct vigente_desde) from public.v_reglas where concepto = 'CERT'),
  '1 3', 'repetir hoy el mismo reparto no crea otra versión');
select is(pg_temp.dist('{HOJA}', null, '[{"fondo":"ADM","importe":50},{"fondo":"BC","importe":40}]', '2027-07-06'),
  'P0001: concepto HOJA: ya tiene movimientos ese día o después: elige una fecha posterior', 'con cobros de hoy, el reparto empieza mañana');
-- Un concepto cuyo asiento no llevaba fondo empieza a llevarlo.
select is(pg_temp.dist('{OTRO}', 'BC', null, '2027-07-06'), '1', 'un concepto sin fondo pasa a tener uno');
select pg_temp.op('o1', 'OTRO', 7);
select is(pg_temp.fondos('o1'), 'BC 7.00', '... y su asiento lo lleva');
select is(pg_temp.dist('{OTRO}', null, null, '2027-07-06'), '1', 'y se le puede quitar');
select is(pg_temp.fondo('OTRO', '2027-07-06'), null, '... el mismo día: manda lo último');

-- ============================================================ cambio con otro ya programado
select is(pg_temp.dist('{MULTA}', 'ADM', null, '2027-08-01'), '1', 'se programa la vuelta a Administración');
select is(pg_temp.dist('{MULTA}', 'FAS', null, '2027-07-15'), 'P0001: el concepto MULTA ya tiene un cambio programado para el 01/08/2027, y desde ese día vuelve a mandar ese. Confirma para guardar de todos modos', 'avisa antes de guardar uno anterior');
select is(pg_temp.dist('{MULTA}', 'FAS', null, '2027-07-15', true), '1', 'confirmado, pasa');
select is(pg_temp.fondo('MULTA', '2027-07-31') || ' ' || pg_temp.fondo('MULTA', '2027-08-01'), 'FAS ADM', 'cada uno en sus fechas');

-- Lo programado se guarda aunque ese día ya fuera igual: al poner algo antes, avisa y ese día vuelve.
select public.guardar_concepto(c, c, 'ingreso_libre', 'IN', 'ADM', false, true, false) from unnest(array['IDA', 'IDB', 'IDC', 'IDD', 'IDE']) c;
select public.guardar_tarifa(c, '2027-01-01', 100), public.guardar_regla_simple(c, '41', false, true, null, '2027-01-01') from unnest(array['IDA', 'IDB', 'IDC', 'IDD', 'IDE']) c;
select public.guardar_concepto('BAN', 'Depósitos', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_regla_simple('BAN', '42', false, true, null, '2027-01-01');
select is(pg_temp.dist('{BAN}', 'ADM', null, '2027-07-10') || pg_temp.dist('{BAN}', 'BC', null, '2027-07-18'), '11', 'lo que entra al banco: ADM desde el 10 y BC desde el 18');
select is(pg_temp.dist('{IDA,IDB}', 'ADM', null, '2027-08-01'), '2', 'se programa el mismo fondo que ya tiene');
select matches(pg_temp.dist('{IDA}', 'BC', null, '2027-07-15'), 'ya tiene un cambio programado para el 01/08/2027', 'y el anterior avisa');
select is(pg_temp.dist('{IDA}', 'BC', null, '2027-07-15', true) || pg_temp.dist('{IDB}', null, '[{"fondo":"ADM","importe":60},{"fondo":"BC","importe":40}]', '2027-07-15', true), '11', 'confirmados, uno a otro fondo y otro repartido');
-- Administración programa otra cuenta; después Contabilidad reparte antes de esa fecha: ese día vuelve el fondo con la cuenta nueva.
select pg_temp.como('ADM');
select public.guardar_regla_simple('IDC', '42', false, true, null, '2027-08-01');
select pg_temp.como('CON');
select is(pg_temp.dist('{IDC}', null, '[{"fondo":"ADM","importe":60},{"fondo":"BC","importe":40}]', '2027-07-15', true), '1', 'reparto antes de una cuenta ya programada');
-- El reparto puesto desde la ficha del concepto tampoco borra el fondo programado.
select is(pg_temp.dist('{IDD}', 'BC', null, '2027-08-01'), '1', 'fondo programado');
select public.guardar_regla_simple('IDD', '41', false, false, '[{"fondo":"ADM","importe":60},{"fondo":"BC","importe":40}]', '2027-07-15');
update reloj set hoy = '2027-07-20';
select pg_temp.op('ia1', 'IDA', 100), pg_temp.op('ib1', 'IDB', 100), pg_temp.op('id1', 'IDD', 100);
select is(pg_temp.fondos('id1'), 'ADM 60.00, BC 40.00', 'el reparto rige mientras tanto');
insert into op select 'b1', (public.registrar_movimiento_banco('b1', '{"banco":"BCO","concepto":"BAN","importe":30,"fecha":"2027-07-12","referencia":"Extracto","depositante":"Público"}') ->> 'operacion_id')::uuid;
select is(pg_temp.fondos('b1'), 'ADM 30.00', 'un movimiento del banco va al fondo de su fecha, sin pedirlo');
select is((select string_agg(x ->> 'centro_costo', ' ') from jsonb_array_elements(app.deuda_hojas_haber(pg_temp.org(), (select id from app.concepto where codigo = 'IDA' and org_id = pg_temp.org()), 1, 100, null, '2027-07-20', '2027-07-20', '2027-07-20')) x),
  'BC', 'la deuda de hojas usa el fondo que rige al registrarla');
update reloj set hoy = '2027-08-01';
select pg_temp.op('ia2', 'IDA', 100), pg_temp.op('ib2', 'IDB', 100), pg_temp.op('ic2', 'IDC', 100), pg_temp.op('id2', 'IDD', 100);
select is(pg_temp.fondos('ic2') || ' | ' || pg_temp.fondos('id2'), 'ADM 100.00 | BC 100.00', 'cada programado conserva su fondo');
select is(pg_temp.fondos('ia1') || ' | ' || pg_temp.fondos('ib1') || ' | ' || pg_temp.fondos('ia2') || ' | ' || pg_temp.fondos('ib2'),
  'BC 100.00 | ADM 60.00, BC 40.00 | ADM 100.00 | ADM 100.00', 'cada uno en sus fechas, y el 1 de agosto los dos vuelven');
-- Cobro sin asiento: guardó su fondo según la forma de entonces.
select is(pg_temp.dist('{IDE}', null, '[{"fondo":"ADM","importe":60},{"fondo":"BC","importe":40}]', '2027-08-01'), '1', 'IDE se reparte');
select app.registrar_operacion('{"idempotency_key":"pend","sentido":"entrada","caja":"ING","lineas":[{"concepto":"IDE","importe":100}]}', false);
select is(pg_temp.dist('{IDE}', 'BC', null, '2027-08-01'), 'P0001: el concepto IDE tiene movimientos sin contabilizar desde esa fecha: contabilízalos antes o elige una fecha posterior', 'con un cobro sin asiento no se cambia la forma ese día');
select is(pg_temp.dist('{IDE}', 'BC', null, '2027-08-02'), '1', '... y desde mañana sí');
update reloj set hoy = '2027-07-06';
select is((public.contingencia_precios('2027-06-30') -> 'fondos' ->> 'MULTA') || ' ' || (public.contingencia_precios('2027-07-02') -> 'fondos' ->> 'MULTA'), 'ADM BC', 'un papel de contingencia usa el fondo de su día');

-- ============================================================ rechazos
select is(pg_temp.dist('{MULTA}', 'BC', null, '2027-07-05'), 'P0001: el cambio rige desde hoy o desde una fecha posterior: lo ya registrado no cambia de fondo', 'con fecha pasada');
select is(pg_temp.dist('{}', 'BC', null, '2027-07-06'), 'P0001: elige al menos un concepto, cada uno una sola vez', 'sin conceptos');
select is(pg_temp.dist('{LUZ,LUZ}', 'BC', null, '2027-07-06'), 'P0001: elige al menos un concepto, cada uno una sola vez', 'repetidos');
select is(pg_temp.dist('{LUZ,NADA}', 'ADM', null, '2027-07-06'), 'P0002: concepto no encontrado: NADA', 'un concepto que no existe');
select is(pg_temp.dist('{LUZ}', 'NADA', null, '2027-07-06'), 'P0002: fondo NADA no encontrado', 'un fondo que no existe');
select is(pg_temp.dist('{AHORRO}', 'ADM', null, '2027-07-06'), 'P0001: los ahorros y los traspasos entre cajas no van a un fondo: quita AHORRO', 'el ahorro no va a un fondo');
select is(pg_temp.dist('{LUZ}', 'ADM', '[{"fondo":"ADM","importe":1}]', '2027-07-06'), 'P0001: elige una cosa: un solo fondo o un reparto entre varios', 'las dos cosas');
select is(pg_temp.dist('{HOJA,MULTA,CERT}', null, '[{"fondo":"ADM","importe":50},{"fondo":"BC","importe":50}]', '2027-07-06'),
  'P0001: el reparto suma Bs 100.00 y tiene que ser igual al precio de cada concepto. No cuadra con: HOJA (Bs 90.00), MULTA (importe libre)', 'el reparto dice con cuáles no cuadra');
select is(left(pg_temp.dist('{CERT}', null, '[{"fondo":"ADM","importe":100}]', '2027-07-06', true), 5), 'P0001', 'un reparto lleva al menos dos fondos');
select is(left(pg_temp.dist('{CERT}', null, '[{"fondo":"ADM","importe":50},{"fondo":"ADM","importe":50}]', '2027-07-06', true), 5), 'P0001', 'sin repetir');

-- ============================================================ cierre de un fondo
select throws_like($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'FAS'), '2027-07-06', 'prueba')$$, 'el concepto MULTA va a este fondo después del 2027-07-06%', 'no se cierra un fondo con un cambio programado hacia él');
select public.guardar_concepto('REAC', 'Se reactiva', 'ingreso_libre', 'IN', 'LIBRE', false, true), public.guardar_concepto('USOH', 'Hoja del ítem', 'ingreso_restringido', 'HR', 'LIBRE', false, true, false, '{ADM,CON,AUX}');
select throws_like($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'LIBRE'), '2027-07-06', 'prueba')$$, 'el concepto REAC va a este fondo después del 2027-07-06%', 'ni el que un concepto usa hoy');
select public.guardar_concepto('REAC', 'Se reactiva', 'ingreso_libre', 'IN', 'LIBRE', false, false);
select public.guardar_tarifa('USOH', '2027-01-01', 90), public.guardar_regla_simple('USOH', '41', false, true, null, '2027-01-01');
select is(pg_temp.dist('{USOH}', 'BC', null, '2027-07-06'), '1', 'USOH deja el fondo que se va a cerrar');
select lives_ok($$select public.cerrar_centro_costo((select id from public.v_centros_costo where codigo = 'LIBRE'), '2027-07-06', 'prueba')$$, 'uno que nadie usa, sí');
select is(pg_temp.dist('{LUZ}', 'LIBRE', null, '2027-07-06'), 'P0001: el fondo LIBRE no está vigente al 06/07/2027 o tiene fecha de cierre: elige otro', 'y ya no se puede elegir');

select matches(pg_temp.err($$select public.guardar_concepto('REAC', 'Se reactiva', 'ingreso_libre', 'IN', 'LIBRE', false, true)$$), '^P0001: el fondo LIBRE del concepto REAC está cerrado: antes de activarlo', 'un concepto no se reactiva hacia un fondo cerrado');
select matches(pg_temp.err($$select public.guardar_concepto('OTROX', 'Nuevo', 'ingreso_libre', 'IN', 'LIBRE', false, true)$$), '^P0001: el fondo LIBRE del concepto OTROX está cerrado: elige otro', 'ni se crea');
select is(pg_temp.err($$select public.guardar_concepto('REAC', 'Otro nombre', 'ingreso_libre', 'IN', 'LIBRE', false, false)$$), 'ok', '... pero inactivo se le cambia el nombre');

-- ============================================================ quién
select pg_temp.como('ADM');
select public.fijar_uso_concepto('hoja', 'USOH');
update reloj set hoy = '2027-07-07';
select is((select ok from public.estado_configuracion() where clave = 'uso_hoja'), true, 'la lista de requisitos mira el fondo de hoy, no el de nacimiento');
update reloj set hoy = '2027-07-06';
select is(left(pg_temp.dist('{LUZ}', 'ADM', null, '2027-07-06'), 5), '42501', 'Administración no cambia la distribución');
select matches(pg_temp.err($$select public.guardar_concepto('LUZ', 'Luz', 'egreso', 'EG', 'ADM', false, true)$$), '^P0001: el fondo del concepto LUZ se cambia en Configuración', '... ni desde los datos del concepto');
select is(pg_temp.err($$select public.guardar_concepto('LUZ', 'Energía eléctrica', 'egreso', 'EG', 'BC', false, true)$$), 'ok', '... pero sí el nombre, con su fondo de hoy');
select is(pg_temp.fondo('LUZ', '2027-06-01'), 'ADM', '... y eso no reescribe el fondo de antes');
select matches(pg_temp.err($$select public.guardar_regla_simple('CERT', '41', false, true, null, '2027-07-08')$$), '^P0001: solo Contabilidad cambia el fondo o el reparto del concepto CERT', '... ni quita el reparto con la cuenta');
select matches(pg_temp.err($$select public.guardar_regla_simple('CERT', '42', false, false, '[{"fondo":"ADM","importe":50},{"fondo":"BC","importe":50}]', '2027-07-08')$$), '^P0001: solo Contabilidad', '... ni lo cambia');
select matches(pg_temp.err($$select public.guardar_regla('CERT', 'entrada', 'BOB', '2027-07-08', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$), '^P0001: solo Contabilidad',
  '... ni con una regla en bolivianos que tape a la general');
select matches(pg_temp.err($$select public.guardar_regla('CERT', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')$$), '^P0001: ', '... ni con una de antes de la primera');
select is(pg_temp.err($$select public.guardar_regla_simple('CERT', '42', false, false, '[{"fondo":"BC","importe":40},{"fondo":"ADM","importe":60}]', '2027-07-08')$$), 'ok', '... y sí la cuenta, con el mismo reparto');
select pg_temp.como('CON');
select matches(pg_temp.err($$select public.guardar_concepto('LUZ', 'Luz', 'egreso', 'EG', 'ADM', false, true)$$), '^P0001: el fondo del concepto LUZ se cambia en Configuración', 'Contabilidad tampoco lo cambia sin fecha en un concepto ya usado');
select is(pg_temp.err($$select public.guardar_concepto('NUEVO', 'Sin cuenta', 'ingreso_libre', 'IN', 'BC', false, true, false)$$), 'ok', 'en uno que nunca se usó, sí');
select is(pg_temp.fondo('NUEVO', '2027-07-06'), 'BC', '... y queda');
select pg_temp.como('OTRA');
select is(pg_temp.dist('{LUZ}', null, null, '2027-07-06'), 'P0002: concepto no encontrado: LUZ', 'otro sindicato no alcanza estos conceptos');

grant execute on function pg_temp.como(text), pg_temp.err(text) to authenticated;
set local role authenticated;
select is((select count(*)::int from public.v_concepto_fondos), 0, '... ni ve sus cambios');
select pg_temp.como('FIS');
select isnt((select count(*)::int from public.v_concepto_fondos), 0, 'quien solo mira los ve');
select is(left(pg_temp.err($$insert into app.concepto_fondo (org_id, concepto_id, vigente_desde) select org_id, id, '2027-08-08' from app.concepto limit 1$$), 5), '42501', 'nadie escribe la tabla directamente');
reset role;
-- El catálogo usa la fecha real: un cambio ya en vigor manda sobre el fondo con el que nació.
insert into app.concepto_fondo (org_id, concepto_id, vigente_desde, centro_costo_id)
select k.org_id, k.id, '2026-01-01', f.id from app.concepto k join app.centro_costo f on f.org_id = k.org_id and f.codigo = 'BC' where k.codigo = 'MULTA' and k.org_id = pg_temp.org();
select is((select fondo from public.v_conceptos where codigo = 'MULTA'), 'BC', 'llegada la fecha, el catálogo muestra el nuevo');

select * from finish();
rollback;
