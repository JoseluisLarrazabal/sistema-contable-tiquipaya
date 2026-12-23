begin;
select plan(34);

-- CNT-01: recibos del talonario de contingencia. Se fija el reloj (miércoles 16-jun-2027), no app.hoy: su fecha de contingencia es lo que se prueba.
do $$ declare v_def text := pg_get_functiondef('app.hoy(uuid)'::regprocedure);
begin
  if position('now()' in v_def) = 0 then raise exception 'app.hoy ya no usa now(): ajusta el reloj de esta prueba'; end if;
  execute replace(v_def, 'now()', 'timestamptz ''2027-06-16 12:00-04''');
end $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol
from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on function pg_temp.como(text), pg_temp.err(text), pg_temp.v(text) to authenticated;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos', 'deudora', 'activo', true, false), ('13', 'Caja ingresos auxiliar', 'deudora', 'activo', true, false), ('12', 'Caja ahorro', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'NV', 'OT']) s;
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '11');
select public.guardar_caja('IA', 'Caja auxiliar', 'ingresos', 'BOB', '13');
select public.guardar_caja('AHO', 'Caja ahorro', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVA', 'Semanas atrasadas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'OT', null, false, true, true, '{ADM,CON}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select pg_temp.como('CON');
select public.guardar_tarifa('HOJA', '2026-01-01', 90);
select public.guardar_tarifa('NIVA', '2026-01-01', 80);
select public.guardar_tarifa('HOJA', '2027-06-15', 100); -- subió dos días después del corte
select pg_temp.como('ADM');
select public.fijar_uso_concepto('hoja', 'HOJA'), public.fijar_uso_concepto('nivelacion', 'NIVA'), public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla(c, 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'NIVA', 'LIBRE']) c;
select public.guardar_regla('AHORRO', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', pg_temp.v('juan'), '2027-01-01')
from generate_series(1, 5) n;
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2026, 2027) g;
select public.asignar_caja((select id from quien where rol = 'AUX'), 'ingresos', 'BOB', 'IA'), public.asignar_caja((select id from quien where rol = 'CON'), 'ingresos', 'BOB', 'ING');

-- El corte fue el domingo 13-jun: la semana del 7-jun era la de ese día; hoy (miércoles 16) ya pasó y no llevaría hoja.
create function pg_temp.hojas(p_clave uuid, p_veh text, p_numero text, p_total numeric, p_fecha date default '2027-06-13', p_lunes date default '2027-06-07',
                              p_ahorro numeric default null, p_quien text default 'AUX') returns jsonb language sql as $$
  select public.registrar_contingencia(p_fecha, (select id from quien where rol = p_quien), p_numero, 'cobrar_hojas',
    jsonb_build_object('p_clave', p_clave, 'p_vehiculo', pg_temp.v(p_veh), 'p_lunes', array[p_lunes], 'p_ahorro', p_ahorro, 'p_total_esperado', p_total, 'p_atrasadas', 0)) $$;
create function pg_temp.libre(p_clave uuid, p_numero text, p_acepta boolean default false) returns jsonb language sql as $$
  select public.registrar_contingencia('2027-06-13', (select id from quien where rol = 'AUX'), p_numero, 'registrar_ingreso', jsonb_build_object('p_clave', p_clave,
    'p_datos', jsonb_build_object('concepto', 'LIBRE', 'importe', 40, 'fondo', null, 'pagador', 'Pagador Ficticio'), 'p_aceptar_duplicado', p_acepta)) $$;
create function pg_temp.ops(p_num text) returns table (fecha date, serie text, total numeric, caja text, contingencia boolean, autor uuid) language sql security definer as $$
  select o.fecha, o.serie, o.total, k.codigo, o.contingencia, o.creado_por from app.operacion o join app.caja k on k.id = o.caja_id
  where o.numero_externo = p_num and o.revierte_a is null order by o.seq $$;
grant execute on function pg_temp.hojas(uuid, text, text, numeric, date, date, numeric, text), pg_temp.libre(uuid, text, boolean), pg_temp.ops(text) to authenticated;
set local role authenticated;

-- ============================================================ permisos y entrada
select pg_temp.como('AUX');
select throws_ok($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', '12', 90)$$, '42501', 'rol insuficiente', 'AUX no registra contingencias');
select throws_ok($$select public.contingencia_vehiculo('2027-06-13', pg_temp.v('v1'))$$, '42501', 'rol insuficiente', 'ni lee con otra fecha');
select pg_temp.como('FIS');
select throws_ok($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', '12', 90)$$, '42501', 'rol insuficiente', 'FIS tampoco');
select pg_temp.como('CON');
select matches(pg_temp.err($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', '12', 90, '2027-06-17')$$), 'no puede ser futura', 'fecha futura: rechazada');
select matches(pg_temp.err($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', '12', 90, null)$$), 'no puede ser futura', 'sin fecha: rechazada');
select matches(pg_temp.err($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', ' ', 90)$$), 'número del recibo', 'sin número: rechazada');
select matches(pg_temp.err($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', '12', 90, p_quien => 'ADM-B')$$), 'usuario activo', 'quien cobró debe ser de la organización');
select matches(pg_temp.err($$select pg_temp.hojas(null, 'v1', '12', 90)$$), 'la clave es obligatoria', 'sin clave: rechazada');
select matches(pg_temp.err($$select public.registrar_contingencia('2027-06-13', (select id from quien where rol = 'AUX'), '12', 'registrar_egreso', '{"p_clave":"c0000000-0000-0000-0000-000000000001"}')$$),
  'no se registra como contingencia', 'solo los cobros de la lista');

-- ============================================================ el cobro sale como si fuera ese día
select is((select x ->> 'atrasada' from jsonb_array_elements(public.contingencia_vehiculo('2027-06-13', pg_temp.v('v1')) -> 'semanas') x where x ->> 'lunes' = '2027-06-07'), 'false',
  'el 13-jun la semana del 7 era la de ese día');
select is(public.contingencia_vehiculo('2027-06-13', pg_temp.v('v1')) ->> 'precio', '90.00', 'con el precio de ese día');
select is(public.cobro_vehiculo(pg_temp.v('v1')) ->> 'precio', '100.00', 'y la lectura normal sigue en hoy');
select lives_ok($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', ' 0012 ', 100, p_ahorro => 10)$$, 'registra la hoja y el ahorro del recibo 12');
select results_eq($$select * from pg_temp.ops('12')$$,
  $$values (date '2027-06-13', 'HR', 90.00, 'IA', true, 'a0000000-0000-0000-0000-00000000000c'::uuid), (date '2027-06-13', 'AH', 10.00, 'AHO', true, 'a0000000-0000-0000-0000-00000000000c'::uuid)$$,
  'fecha original, hoja de ruta, precio de ese día, caja de quien cobró y autora la contadora; 0012 queda como 12');
select pg_temp.como('CON');
reset role;
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id where o.numero_externo = '12' and a.fecha = date '2027-06-13'), 2, 'los asientos llevan la fecha original');
select is(app.hoy('aaaaaaaa-0000-0000-0000-000000000001'), date '2027-06-16', 'al terminar, hoy vuelve a ser hoy');
select is((select count(*)::int from app.audit_log where accion = 'CONTINGENCIA' and motivo like 'Talonario 12 del 13/06/2027: %cobró aux@test.local'), 1, 'queda en la bitácora');
set local role authenticated;

-- ============================================================ repeticiones
select lives_ok($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', '12', 100, p_ahorro => 10)$$, 'el mismo envío repetido devuelve lo ya registrado');
select is((select count(*)::int from pg_temp.ops('12')), 2, 'sin duplicarlo');
select matches(pg_temp.err($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000001', 'v1', '13', 100, p_ahorro => 10)$$), 'ya se usó con otros datos', 'la misma clave con otro número: rechazada');
select matches(pg_temp.err($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000002', 'v2', '012', 90)$$), 'El recibo 12 del talonario ya está registrado', 'el mismo número en otro cobro: rechazado');
select matches(pg_temp.err($$select pg_temp.libre('c0000000-0000-0000-0000-000000000003', '12')$$), 'El recibo 12 del talonario ya está registrado', 'tampoco en otro tipo de cobro');
select lives_ok($$select public.anular_recibos(array(select o.id from app.operacion o where o.numero_externo = '12' and o.revierte_a is null), 'era de otro vehículo')$$, 'se anula');
select lives_ok($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000002', 'v2', '12', 90)$$, 'y el número anulado se puede volver a registrar bien');

-- ============================================================ otros ingresos
select lives_ok($$select pg_temp.libre('c0000000-0000-0000-0000-000000000004', '14')$$, 'registra un ingreso');
select is(pg_temp.libre('c0000000-0000-0000-0000-000000000005', '15') ->> 'duplicado', 'true', 'uno igual ese día: pregunta antes');
select is((select count(*)::int from pg_temp.ops('15')), 0, 'y no registra nada');
select lives_ok($$select pg_temp.libre('c0000000-0000-0000-0000-000000000005', '15', true)$$, 'confirmado: lo registra');
select is((select count(*)::int from public.contingencias()), 4, 'la lista muestra cada recibo del talonario, también el anulado');
select is((select count(*)::int from public.contingencias() where anulado), 1, 'y lo marca');
-- Un cobro normal después de todo lo anterior no hereda nada.
select lives_ok($$select public.registrar_ingreso('normal-1', jsonb_build_object('concepto', 'LIBRE', 'importe', 5, 'fondo', null, 'pagador', 'Otro Ficticio'))$$, 'un ingreso normal');
select results_eq($$select fecha, contingencia, numero_externo from app.operacion where idempotency_key = 'ingreso:normal-1'$$, $$values (date '2027-06-16', false, null::text)$$, 'es de hoy y sin marca');

-- ============================================================ un día cerrado no se toca
reset role;
create or replace function app.rechazo_cierre(p_org uuid, p_fecha date) returns text language sql stable as $$ select case when p_fecha <= '2027-06-13' then 'El día ya está cerrado' end $$;
set local role authenticated;
select matches(pg_temp.err($$select pg_temp.hojas('c0000000-0000-0000-0000-000000000006', 'v3', '16', 90)$$), 'ya está cerrado', 'no registra en un día cerrado');
select matches(pg_temp.err($$select public.contingencia_vehiculo('2027-06-13', pg_temp.v('v3'))$$), 'ya está cerrado', 'y lo dice al cargar el vehículo');

select * from finish();
rollback;
