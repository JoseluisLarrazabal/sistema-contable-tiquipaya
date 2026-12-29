begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- AHO-05 y AHO-04: recepción de ahorros hasta el 30-nov, registro fuera de plazo con motivo y avisos. El «hoy» lo mueve cada parte.
select set_config('prueba.hoy', '2027-11-15', true);
create or replace function app.hoy(p_org uuid) returns date language sql stable set search_path = '' as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, current_setting('prueba.hoy')::date) $$;
create function pg_temp.dia(p text) returns void language sql as $$ select set_config('prueba.hoy', p, true) $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('CON-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027), public.abrir_gestion(2028);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos', 'deudora', 'activo', true, false), ('12', 'Caja ahorro', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH']) s;
select public.guardar_caja('ING', 'Ingresos', 'ingresos', 'BOB', '11'), public.guardar_caja('AHO', 'Ahorro', 'ahorro', 'BOB', '12');
select public.asignar_caja((select id from quien where rol = u.r), u.t, 'BOB', u.c)
from (values ('CON', 'ingresos', 'ING'), ('AUX', 'ingresos', 'ING'), ('ADM', 'ahorro', 'AHO'), ('CON', 'ahorro', 'AHO'), ('AUX', 'ahorro', 'AHO'), ('SEC', 'ahorro', 'AHO')) u (r, t, c);
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIV', 'Nivelación', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIV'), ('ahorro', 'AHORRO')) x (u, c);
select public.guardar_regla(c, 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIV']) c;
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2027-01-01');
select pg_temp.como('CON');
select public.guardar_tarifa(c, '2027-01-01', 90) from unnest(array['HOJA', 'NIV']) c;
select pg_temp.como('ADM');
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
insert into ids select 'ana', public.guardar_persona(null, 'S-001', 'Ana Ficticia', '1234567', 'natural');
insert into ids select 'v1', public.registrar_vehiculo('V1', 'hoja_ruta', null, '1001ABC', (select v from ids where k = 'ana'), '2027-01-01');
insert into ids select 'cam', public.registrar_vehiculo('V2', 'camioneta', null, '1002ABC', (select v from ids where k = 'ana'), '2027-01-01');
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, case when g = 2027 then 44 else 0 end, g <> 2027, case when g <> 2027 then 'ficticio' end from app.vehiculo v cross join generate_series(2025, 2028) g;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.ahorrar(p_k text, p_mas jsonb default '{}') returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_ahorro(p_k, jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 20, 'moneda', 'BOB') || p_mas);
  set constraints all immediate; set constraints all deferred;
  insert into ids values (p_k, (v ->> 'operacion_id')::uuid) on conflict (k) do nothing;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.hoja(p_ahorro numeric) returns text language plpgsql as $$
declare v_l date := current_setting('prueba.hoy')::date - (extract(isodow from current_setting('prueba.hoy')::date)::int - 1);
begin
  perform public.cobrar_hojas(gen_random_uuid(), pg_temp.v('v1'), array[v_l], p_ahorro, 90 + coalesce(p_ahorro, 0));
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

-- ============================================================ hasta el 30 de noviembre, como siempre
select pg_temp.como('AUX');
select is(public.avisos_plazo() -> 'ahorro', '{"limite": "2027-11-30", "cerrado": false, "dias": 15, "reabre": "2027-12-27"}'::jsonb, 'faltan 15 días');
select is(public.avisos_plazo('2027-11-30') -> 'ahorro' ->> 'cerrado', 'false', 'el 30 todavía se recibe');
select pg_temp.dia('2027-11-30');
select is(pg_temp.ahorrar('a1'), 'ok', 'la auxiliar registra el último día');
select ok(not public.cobro_vehiculo(pg_temp.v('v1')) ? 'ahorro_cerrado', 'la ventanilla ofrece el ahorro');
select is(pg_temp.hoja(10), 'ok', 'y con la hoja también');

-- ============================================================ desde el 1 de diciembre
select pg_temp.dia('2027-12-06');
select is(public.avisos_plazo() -> 'ahorro' ->> 'cerrado', 'true', 'cerrado');
select matches(pg_temp.ahorrar('a2'), '^P0001: La recepción de ahorros cerró el 30/11/2027', 'la auxiliar ya no');
select matches(pg_temp.ahorrar('a2', '{"motivo":"Estuvo de viaje"}'), '^P0001: La recepción de ahorros cerró', 'tampoco con motivo');
select is(pg_temp.ahorrar('a1'), 'ok', 'el reintento de uno ya registrado sí responde');
select is((public.cobro_vehiculo(pg_temp.v('v1')) ->> 'ahorro_cerrado')::boolean, true, 'la ventanilla ya no lo ofrece');
select matches(pg_temp.hoja(10), '^P0001: La recepción de ahorros cerró el 30/11/2027: cobra la hoja sin ahorro', 'ni con la hoja');
select is(pg_temp.hoja(null), 'ok', 'la hoja sola se cobra igual');
select pg_temp.como('SEC');
select matches(pg_temp.ahorrar('a3'), '^P0001: La recepción de ahorros cerró', 'la secretaria tampoco');
select pg_temp.como('CON');
select matches(pg_temp.ahorrar('a4'), '^P0001: el campo el motivo', 'Contabilidad necesita el motivo');
select matches(pg_temp.ahorrar('a4', '{"motivo":" x "}'), '^P0001: Escribe el motivo', 'que diga algo');
select matches(pg_temp.hoja(10), '^P0001: La recepción de ahorros cerró', 'con la hoja, ni Contabilidad');
select is(pg_temp.ahorrar('a4', '{"motivo":"Estuvo de viaje"}'), 'ok', 'con motivo sí');
select is(pg_temp.ahorrar('a4', '{"motivo":"Estuvo de viaje"}'), 'ok', 'y el reintento no duplica');
select is((select array_agg(coalesce(fuera_plazo, '-') order by fecha, importe) from public.ahorro_movimientos(pg_temp.v('ana'))), array['-', '-', 'Estuvo de viaje'],
  'el kardex de ahorros dice cuál fue fuera de plazo y por qué');
select pg_temp.como('AUX');
select is((select max(fuera_plazo) from public.ahorro_movimientos(pg_temp.v('ana'))), '', 'la auxiliar ve cuál, no el motivo');
select matches(pg_temp.err(format('select public.imprimir_recibos(array[%L]::uuid[])', pg_temp.v('a4'))), '^42501', 'ni lo imprime');
select pg_temp.como('SEC');
select is((select max(fuera_plazo) from public.ahorro_movimientos(pg_temp.v('ana'))), '', 'la secretaria igual');
reset role;
select ok((select app.glosa_operacion(o) not ilike '%viaje%' from app.operacion o where o.id = pg_temp.v('a4')), 'si el asiento quedara pendiente y se contabilizara después, tampoco lleva el motivo');
select is((select count(*)::int from app.asiento where operacion_id = pg_temp.v('a4')), 1, 'tiene su asiento');
select ok((select glosa not ilike '%viaje%' from app.asiento where operacion_id = pg_temp.v('a4')), 'y la glosa no lleva el motivo');
select ok((select count(*) >= 1 from app.audit_log where tabla = 'operacion_detalle' and actor = 'a0000000-0000-0000-0000-00000000000c' and audit_log::text like '%Estuvo de viaje%'), 'la bitácora dice quién lo autorizó y el motivo');
set local role authenticated;

-- ============================================================ el talonario usa la fecha del papel
select pg_temp.como('CON');
select matches(pg_temp.err(format($$select public.registrar_contingencia('2027-12-06', %L, '15', 'registrar_ahorro', %L)$$, (select id from quien where rol = 'AUX'),
  jsonb_build_object('p_clave', gen_random_uuid(), 'p_datos', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 5, 'moneda', 'BOB')))), '^P0001: el campo el motivo', 'un papel de diciembre pide motivo');
select is(pg_temp.err(format($$select public.registrar_contingencia('2027-12-06', %L, '15', 'registrar_ahorro', %L)$$, (select id from quien where rol = 'AUX'),
  jsonb_build_object('p_clave', gen_random_uuid(), 'p_datos', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 5, 'moneda', 'BOB', 'motivo', 'Corte de luz')))), 'ok', 'y con motivo entra');

-- ============================================================ la semana 1 lo reabre; antes de la gestión 2027 no regía
select pg_temp.como('AUX');
select pg_temp.dia('2027-12-27');
select is(public.avisos_plazo() -> 'ahorro' ->> 'limite', '2028-11-30', 'el 27-dic empieza la gestión 2028');
select is(pg_temp.ahorrar('a5'), 'ok', 'y se recibe otra vez');
select is(jsonb_typeof(public.avisos_plazo('2026-12-10') -> 'ahorro'), 'null', 'en 2026 no rige');
reset role;
insert into app.gestion_hojas (org_id, gestion, inicio) values ('aaaaaaaa-0000-0000-0000-000000000001', 2028, '2028-01-03')
on conflict (org_id, gestion) do update set inicio = excluded.inicio;
select is(app.ahorro_cierre('aaaaaaaa-0000-0000-0000-000000000001', '2027-12-29'), '2027-11-30', 'sin semana entre dos gestiones, sigue cerrado');
delete from app.gestion_hojas where gestion = 2028;
set local role authenticated;

-- ============================================================ el Canastón que está por vencer
select pg_temp.dia('2027-11-24');
select is(jsonb_typeof(public.avisos_plazo() -> 'canaston'), 'null', 'a 31 días todavía no avisa');
select pg_temp.dia('2027-11-25');
select is(public.avisos_plazo() -> 'canaston', '{"gestion": 2027, "limite": "2027-12-25", "dias": 30}'::jsonb, 'a 30 días, sí: el último sábado de la semana 52');
select pg_temp.dia('2027-12-10');
select is(public.cobro_vehiculo(pg_temp.v('v1')) -> 'canaston', '{"gestion": 2027, "limite": "2027-12-25", "dias": 15, "pagadas": 46, "faltan": 2, "minimo": 48}'::jsonb, 'y el vehículo dice lo pagado, lo que falta y el mínimo');
select ok(not public.cobro_vehiculo(pg_temp.v('cam')) ? 'canaston', 'la camioneta no tiene Canastón');
reset role;
select ok(not app.cobro_vehiculo_plazos('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('v1'), '{"cobra": "frecuencia_semanal"}') ? 'canaston', 'con pagos de otra modalidad lo revisa Contabilidad');
update app.vehiculo set baja_fecha = '2026-06-30' where id = pg_temp.v('v1');
select ok(not app.cobro_vehiculo_plazos('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('v1'), '{"cobra": "hoja"}') ? 'canaston', 'ni el dado de baja antes de la gestión');
update app.vehiculo set baja_fecha = null where id = pg_temp.v('v1');
set local role authenticated;
select pg_temp.dia('2027-12-25');
select is((public.avisos_plazo() -> 'canaston' ->> 'dias')::int, 0, 'el último día');
select pg_temp.dia('2027-12-26');
select is(jsonb_typeof(public.avisos_plazo() -> 'canaston'), 'null', 'vencido, ya no');
select pg_temp.como('CON-B');
select is(public.avisos_plazo('2027-12-10') -> 'ahorro' ->> 'cerrado', 'true', 'otra organización tiene los suyos');
select matches(pg_temp.err($$select public.avisos_plazo('infinity')$$), '^P0001', 'una fecha infinita no entra');
reset role;

select * from finish();
rollback;
