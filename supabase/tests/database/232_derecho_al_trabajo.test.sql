-- Derecho al trabajo (CTO con la contadora, 28-dic-2026): el vehículo de línea marcado paga Bs 60 por semana a FON-BC (4110103) en lugar
-- de la hoja. La marca rige por fecha, no cuenta para ningún beneficio y todo se paga en orden.
-- Gestión 2027: del lunes 28-dic-2026 (semana 1); la 2028 empieza el 27-dic-2027. El 10-mar-2027 es miércoles de la semana 11.
begin;
select plan(83);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, current_setting('test.hoy')::date) $$;
select set_config('test.hoy', '2027-03-10', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'aux-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'AUX');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('e') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.lun(n int, g int default 2027) returns date language sql as $$ select app.lunes_de(pg_temp.org(), g, n) $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, 2029) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2024-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Disponible y exigible', 'deudora', 'activo', false), ('111', 'Disponible', 'deudora', 'activo', false),
  ('11101', 'Cajas', 'deudora', 'activo', false), ('1110101', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false), ('411', 'Ingresos del sindicato', 'acreedora', 'ingreso', false),
  ('41101', 'Hojas', 'acreedora', 'ingreso', false), ('4110101', 'Venta semanal', 'acreedora', 'ingreso', true),
  ('4110102', 'Nivelación actual', 'acreedora', 'ingreso', true), ('4110103', 'Derecho de trabajo', 'acreedora', 'ingreso', true),
  ('4110104', 'Nivelación pasadas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '1110101');
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON,AUX}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV')) c (c, s);
select pg_temp.con();
select public.guardar_tarifa(c, '2024-01-01', 90) from unnest(array['HOJA', 'NIVEL']) c;
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2024-01-01',
  format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total"}]', a)::jsonb)
from (values ('HOJA', '4110101'), ('NIVEL', '4110102')) x (c, a);
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL')) x (u, c);

-- ============================================================ configuración: la misma función que corre la migración
select is(app.configurar_derecho_trabajo(), 0, 'sin el fondo FON-BC no se crea nada');
select public.guardar_centro_costo('FON-BC', 'Bolsa Común', '2024-01-01');
select is(app.configurar_derecho_trabajo(), 1, 'con la cuenta 4110103 y el fondo, crea el concepto');
select is(app.configurar_derecho_trabajo(), 0, 'y no lo repite');
select is((select concat_ws(' ', k.codigo, k.nombre, k.uso, k.serie, t.precio, f.codigo) from app.concepto k
           join app.tarifa t on t.concepto_id = k.id join app.centro_costo f on f.id = k.centro_costo_id where k.org_id = pg_temp.org() and k.codigo = '20000'),
  '20000 Derecho al trabajo derecho_trabajo DT 60.00 FON-BC', 'concepto, uso, serie, tarifa y fondo');
select pg_temp.con();
select public.guardar_tarifa('20000', '2027-12-27', 70, true);

-- ============================================================ vehículos
select pg_temp.adm();
insert into ids select 'socio', public.guardar_persona(null, 'S-001', 'Persona Ficticia', '1234567', 'natural');
create function pg_temp.veh(p_k text, p_modalidad text, p_placa text) returns void language plpgsql as $$
begin
  perform pg_temp.adm();
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('socio'), date '2020-01-01');
  update app.vehiculo set created_at = '2025-01-15' where id = pg_temp.v(p_k);
  perform pg_temp.con();
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2025, 52, false, null);
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2026, 52, false, null);
end $$;
select pg_temp.veh('a', 'hoja_ruta', '1001AAA'), pg_temp.veh('b', 'hoja_ruta', '1002AAA'), pg_temp.veh('r', 'radio_movil', '2001RAD'),
  pg_temp.veh('n', 'hoja_ruta', '1003AAA');

create function pg_temp.derecho(p_k int, p_veh text, p_total numeric, variadic p_lunes date[]) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_derecho(%L, %L, %L, %s)', pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, p_total)) $$;
create function pg_temp.hoja(p_k int, p_veh text, p_total numeric, p_atrasadas int, variadic p_lunes date[]) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_hojas(%L, %L, %L, null, %s, %s)', pg_temp.k(p_k), pg_temp.v(p_veh), p_lunes, p_total, p_atrasadas)) $$;
create function pg_temp.asientos(p_k int) returns text language sql as $$
  select string_agg(x.codigo || case when x.n > 0 then ' D ' || x.n else ' H ' || -x.n end || coalesce(' ' || x.fondo, ''), ' | ' order by x.codigo)
  from (select c.codigo, f.codigo as fondo, sum(l.debe - l.haber) as n from app.operacion o join app.asiento s on s.operacion_id = o.id
        join app.asiento_linea l on l.asiento_id = s.id join app.cuenta c on c.id = l.cuenta_id left join app.centro_costo f on f.id = l.centro_costo_id
        where o.grupo_id = pg_temp.k(p_k) group by c.codigo, f.codigo having sum(l.debe - l.haber) <> 0) x $$;
create function pg_temp.falta(p_k text, p_g int) returns text language sql as $$
  select estado || ' ' || faltante || ' de ' || minimo from app.faltante_hojas(pg_temp.org(), pg_temp.v(p_k), p_g) $$;
create function pg_temp.marcar(p_veh text, p_activar boolean, p_desde date default null, p_motivo text default 'carta 12') returns text language sql as $$
  select pg_temp.err(format('select public.marcar_derecho_trabajo(%L, %L, %L, %L)', pg_temp.v(p_veh), p_activar, p_desde, p_motivo)) $$;

-- ============================================================ la marca
select is(pg_temp.marcar('r', true), 'el derecho al trabajo es solo para vehículos de línea (hoja de ruta) activos', 'solo vehículos de línea');
select matches(pg_temp.marcar('a', true, null, ' '), 'carta o motivo es obligatorio', 'pide la carta o motivo');
select pg_temp.aux();
select matches(pg_temp.marcar('a', true), 'permis|rol', 'ventanilla no pone la marca');
select pg_temp.adm();
select is(pg_temp.marcar('a', true), 'ok', 'se marca');
select is((select desde from app.derecho_trabajo where vehiculo_id = pg_temp.v('a')), date '2027-03-08', 'rige desde el lunes de la semana en curso');
select matches(pg_temp.marcar('a', true), 'ya paga derecho al trabajo', 'una sola marca abierta');
select is((select motivo from app.audit_log where tabla = 'derecho_trabajo' order by id desc limit 1), 'carta 12', 'queda en la bitácora con el motivo');
select matches(pg_temp.err(format('select public.guardar_vehiculo(%L, null, null, %L)', pg_temp.v('a'), 'radio_movil')), 'derecho al trabajo vigente', 'no cambia de modalidad con la marca puesta');

select matches(pg_temp.derecho(20, 'n', 60, pg_temp.lun(11)), 'la semana 11 de 2027 no paga derecho al trabajo', 'sin la marca no se cobra derecho al trabajo');
select pg_temp.adm();

-- nunca hacia atrás, y solo con el concepto activo
select matches(pg_temp.marcar('n', true, date '2027-03-01'), 'desde el lunes de la semana en curso \(08/03/2027\)', 'no se marca hacia atrás');
select matches(pg_temp.marcar('a', false, date '2027-03-01'), 'desde el lunes de la semana en curso', 'ni se quita hacia atrás');
select matches(pg_temp.err(format('select public.registrar_vehiculo_derecho(%L, %L, null, %L, %L, %L, null, %L)', 'Y0', 'hoja_ruta', '3009DER', pg_temp.v('socio'), 'carta', '2027-03-01')),
  'desde el lunes de la semana en curso', 'tampoco en el alta');
select is(pg_temp.marcar('n', true, date '2027-03-22'), 'ok', 'una marca a futuro');
select is(public.cobro_vehiculo(pg_temp.v('n')) ->> 'cobra', 'hoja', 'hasta que rija sigue comprando hojas');
select is(pg_temp.marcar('n', false), 'ok', 'y se puede cancelar');
select is((select desde = hasta from app.derecho_trabajo where vehiculo_id = pg_temp.v('n')), true, 'cancelada antes de regir');
update app.concepto set activo = false where org_id = pg_temp.org() and codigo = '20000';
select is(pg_temp.marcar('n', true), 'falta configurar el concepto de derecho al trabajo, o está inactivo: sin él no se podría cobrar', 'sin concepto activo no se marca');
select pg_temp.aux();
select is(pg_temp.derecho(21, 'a', 60, pg_temp.lun(11)), 'el concepto de derecho al trabajo 20000 está inactivo', 'y el cobro lo dice sin «de el»');
select pg_temp.adm();
update app.concepto set activo = true where org_id = pg_temp.org() and codigo = '20000';

-- ============================================================ las hojas atrasadas de la gestión en curso no frenan el derecho
select is(pg_temp.falta('a', 2027), 'falta 10 de 10', 'quedan 10 semanas de hoja: las anteriores a la marca, a Bs 90');
select is(public.cobro_vehiculo(pg_temp.v('a')) ->> 'cobra', 'derecho_trabajo', 'la pantalla cobra el derecho aunque deba hojas de esta gestión');
select is(public.cobro_vehiculo(pg_temp.v('a')) -> 'derecho' ->> 'primero', null, 'nada va antes');
select is((public.cobro_vehiculo(pg_temp.v('a')) ->> 'precio')::numeric, 60::numeric, 'al precio configurado');
select pg_temp.aux();
select matches(pg_temp.hoja(2, 'a', 90, 0, pg_temp.lun(11)), 'paga derecho al trabajo, no hoja', 'una semana marcada no lleva hoja');

-- ============================================================ el cobro en orden
select matches(pg_temp.derecho(4, 'a', 60, pg_temp.lun(12)), 'el derecho al trabajo se paga en orden', 'no se salta la semana en curso');
select matches(pg_temp.derecho(5, 'a', 60, pg_temp.lun(13)), 'aún no se puede cobrar', 'solo hasta la semana siguiente');
select is(pg_temp.derecho(6, 'a', 120, pg_temp.lun(11), pg_temp.lun(12)), 'ok', 'la actual y la siguiente, en un recibo');
select matches(pg_temp.derecho(22, 'a', 60, pg_temp.lun(11)), 'la semana 11 de 2027 ya está pagada', 'repetida: «la semana», no «la frecuencia»');
select is(public.cobro_vehiculo(pg_temp.v('a')) ->> 'cobra', 'hoja', 'al día en el derecho, la pantalla ofrece las hojas atrasadas');
select is(pg_temp.hoja(3, 'a', 900, 10, variadic array(select pg_temp.lun(n) from generate_series(1, 10) n)), 'ok', 'paga las 10 atrasadas como hoja');
select pg_temp.flush();
select is(pg_temp.falta('a', 2027), 'al_dia 0 de 10', 'sin deuda de hojas');
select is(public.cobro_vehiculo(pg_temp.v('a')) ->> 'cobra', 'derecho_trabajo', 'sin hojas pendientes, otra vez el derecho');
select pg_temp.flush();
select is(pg_temp.asientos(6), '1110101 D 120.00 | 4110103 H 120.00 FON-BC', 'todo a 4110103 y al fondo Bolsa Común');
select is((select serie from app.operacion where grupo_id = pg_temp.k(6)), 'DT', 'correlativo propio');
select pg_temp.adm();
select is((select string_agg(x ->> 'estado', ' ' order by (x ->> 'semana')::int) from jsonb_array_elements(public.kardex_vehiculo(pg_temp.v('a'), 2027) -> 'semanas') x
           where (x ->> 'semana')::int in (10, 11, 13)), 'regularizada derecho por_venir', 'en el kardex la semana marcada no sale como hoja comprada');
select is((select count(*)::int from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v('a')::text), 0,
  'ni como sin comprar');
select is((select x ->> 'estado' from jsonb_array_elements(public.elegibilidad_canaston(2027) -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v('a')::text),
  'no_corresponde', 'no cuenta para el Canastón');
select is((select jsonb_build_array(r -> 'frecuencia', r -> 'concepto_nombre', r -> 'copia') from jsonb_array_elements(public.imprimir_recibos(
             array(select id from app.operacion where grupo_id = pg_temp.k(6)))) r),
  '["derecho_trabajo", "Derecho al trabajo", false]'::jsonb, 'el recibo dice Derecho al trabajo y no es una hoja');
select is((select (r ->> 'copia') || ' ' || jsonb_array_length(r -> 'semanas') from jsonb_array_elements(public.imprimir_recibos(
             array(select id from app.operacion where grupo_id = pg_temp.k(6)))) r), 'true 2', 'reimpreso: copia, con sus dos semanas');
select matches(pg_temp.marcar('a', false, pg_temp.lun(12)), 'la semana 12 de 2027 ya está pagada', 'lo pagado no cambia de clase');

-- ============================================================ anulación, quitar la marca y el orden entre las dos clases
select pg_temp.adm();
select is(pg_temp.marcar('n', true), 'ok', 'otro que no paga nada: marcado en la semana 11');
select pg_temp.con();
select public.anular_recibos(array(select id from app.operacion where grupo_id = pg_temp.k(6)), 'cobrado por error'), pg_temp.flush();
select set_config('test.hoy', '2027-03-31', true); -- semana 14
select pg_temp.adm();
select matches(pg_temp.marcar('a', false, pg_temp.lun(13)), 'desde el lunes de la semana en curso', 'quitar hacia atrás no perdona el derecho');
select is(pg_temp.marcar('a', false, null, 'carta 30'), 'ok', 'se quita desde la semana en curso');
select is(pg_temp.marcar('n', false), 'ok', 'al otro también');
select pg_temp.aux();
select matches(pg_temp.hoja(7, 'a', 90, 0, pg_temp.lun(14)), 'debe derecho al trabajo desde la semana 11 de 2027', 'la hoja posterior espera');
select matches(pg_temp.hoja(23, 'n', 990, 10, variadic array(select pg_temp.lun(n) from generate_series(1, 10) n) || pg_temp.lun(14)),
  'debe derecho al trabajo desde la semana 11 de 2027', 'pedida junto con las anteriores, tampoco');
select is(pg_temp.hoja(24, 'n', 900, 10, variadic array(select pg_temp.lun(n) from generate_series(1, 10) n)), 'ok',
  'las anteriores al derecho sí se nivelan solas');
select is(pg_temp.derecho(8, 'a', 180, pg_temp.lun(11), pg_temp.lun(12), pg_temp.lun(13)), 'ok', 'paga lo que debe del derecho');
select is(pg_temp.hoja(9, 'a', 180, 0, pg_temp.lun(14), pg_temp.lun(15)), 'ok', 'y vuelve a comprar hojas');
select pg_temp.flush();

-- ============================================================ gestiones: cada una a su precio
select set_config('test.hoy', '2027-12-08', true); -- semana 50
select pg_temp.aux();
select is(pg_temp.hoja(25, 'b', 4410, 49, variadic array(select pg_temp.lun(n) from generate_series(1, 49) n)), 'ok', 'compra las 49 anteriores');
select pg_temp.flush();
select pg_temp.adm();
select is(pg_temp.marcar('b', true), 'ok', 'otro vehículo se marca desde la semana en curso');
select set_config('test.hoy', '2028-01-05', true); -- semana 2 de 2028
select pg_temp.aux();
select is(pg_temp.derecho(10, 'b', 320, pg_temp.lun(50), pg_temp.lun(51), pg_temp.lun(52), pg_temp.lun(1, 2028), pg_temp.lun(2, 2028)), 'ok',
  '3 semanas de 2027 a Bs 60 y 2 de 2028 a Bs 70');
select pg_temp.flush();
select is(pg_temp.asientos(10), '1110101 D 320.00 | 4110103 H 320.00 FON-BC', 'sea del año que sea, a la misma cuenta');

-- ============================================================ alta con la marca
select pg_temp.adm();
insert into ids select 'x', public.registrar_vehiculo_derecho('X', 'hoja_ruta', null, '3001DER', pg_temp.v('socio'), 'solicitud a la contadora');
select is((select desde from app.derecho_trabajo where vehiculo_id = pg_temp.v('x')), date '2028-01-03', 'alta: rige desde la semana en curso');

-- ============================================================ alta a mitad de año: nada de hojas por lo anterior al alta
select set_config('test.hoy', '2027-03-10', true);
insert into ids select 'm', public.registrar_vehiculo_derecho('M', 'hoja_ruta', null, '3002DER', pg_temp.v('socio'), 'carta');
select set_config('test.hoy', '2027-08-11', true);
insert into ids select 'g', public.registrar_vehiculo_derecho('G', 'hoja_ruta', null, '3003DER', pg_temp.v('socio'), 'carta');
select is(pg_temp.falta('m', 2027), 'al_dia 0 de 0', 'alta en marzo con la marca: ninguna hoja debida');
select is(pg_temp.falta('g', 2027), 'al_dia 0 de 0', 'alta en agosto: tampoco');
select set_config('test.hoy', '2028-01-05', true);
select is((select count(*)::int from app.hojas_debidas(pg_temp.org(), pg_temp.v('m'), 2028))
        + (select count(*)::int from app.hojas_debidas(pg_temp.org(), pg_temp.v('g'), 2028)), 0, 'en 2028 se les cobra sin nivelar');

-- una semana de derecho resta una semana, no borra las hojas anteriores al alta
select set_config('test.hoy', '2027-03-10', true);
select pg_temp.veh('v', 'hoja_ruta', '1007AAA'), pg_temp.veh('s', 'hoja_ruta', '1008AAA');
select is(pg_temp.marcar('v', true), 'ok', 'marca de v: true');
select set_config('test.hoy', '2027-03-17', true);
select is(pg_temp.marcar('v', false), 'ok', 'marca de v: false');
select is(pg_temp.falta('v', 2027), 'falta 51 de 51', 'un vehículo antiguo con una semana de derecho debe las otras 51');
select set_config('test.hoy', '2027-08-11', true);
insert into ids select 'ag', public.registrar_vehiculo('AG', 'hoja_ruta', null, '3004DER', pg_temp.v('socio'));
select public.dar_baja_vehiculo(pg_temp.v('s'), date '2027-08-10', 'baja de prueba');
insert into ids select 'z', public.registrar_vehiculo_derecho('Z', 'hoja_ruta', null, '1008AAA', pg_temp.v('socio'), 'carta');
select is(pg_temp.falta('z', 2027) || ' + ' || app.semanas_derecho(pg_temp.org(), pg_temp.v('z'), 2027), 'falta 32 de 32 + 20',
  'la misma placa vuelta a registrar con la marca no es un vehículo nuevo: hojas y derecho suman 52');
select set_config('test.hoy', '2027-10-06', true); -- semana 41
select is(pg_temp.marcar('ag', true), 'ok', 'marca de ag: true');
select is(pg_temp.falta('ag', 2027) || ' + ' || app.semanas_derecho(pg_temp.org(), pg_temp.v('ag'), 2027), 'falta 15 de 15 + 12',
  'alta en agosto marcada en octubre: hojas y derecho suman las 27');
select set_config('test.hoy', '2027-11-03', true); -- semana 45
insert into ids select 'n1', public.registrar_vehiculo('N1', 'hoja_ruta', null, '3005DER', pg_temp.v('socio'));
insert into ids select 'n2', public.registrar_vehiculo_derecho('N2', 'hoja_ruta', null, '3006DER', pg_temp.v('socio'), 'carta');
select is(pg_temp.marcar('n1', true), 'ok', 'marca de n1: true');
select set_config('test.hoy', '2027-11-10', true);
select is(pg_temp.marcar('n1', false), 'ok', 'se quita a n1');
select is(pg_temp.marcar('n2', false), 'ok', 'y a n2');
select is(pg_temp.falta('n1', 2027), 'falta 26 de 26', 'alta en noviembre, marcada una semana: 27 menos 1');
select is(pg_temp.falta('n2', 2027), 'falta 26 de 26', 'y lo mismo si el alta fue con la marca');

-- ============================================================ condonadas, semana 52 y gestiones pasadas
select set_config('test.hoy', '2027-03-10', true);
select pg_temp.veh('d', 'hoja_ruta', '1004AAA');
select pg_temp.con();
select is(pg_temp.err(format('select public.condonar_hoja(%L, 2027, 11, true, %L)', pg_temp.v('d'), 'feriado')), 'ok', 'se condona la semana 11');
select matches(pg_temp.marcar('d', true), 'la semana 11 de 2027 está condonada', 'no se marca encima de una condonada');
select is(pg_temp.marcar('d', true, date '2027-03-15'), 'ok', 'desde la siguiente, sí');
select set_config('test.hoy', '2027-03-17', true);
select matches(pg_temp.err(format('select public.condonar_hoja(%L, 2027, 12, true, %L)', pg_temp.v('d'), 'feriado')), 'paga derecho al trabajo: no se condona',
  'una semana de derecho no se condona');
select set_config('test.hoy', '2027-12-22', true); -- semana 52
select pg_temp.veh('e', 'hoja_ruta', '1005AAA');
select is(app.semana_52_por_vender(pg_temp.org(), pg_temp.v('e'), 2027, date '2027-12-22'), true, 'la 52 sin vender');
select pg_temp.con();
select public.condonar_hoja(pg_temp.v('e'), 2027, 52, true, 'feriado');
select is(app.semana_52_por_vender(pg_temp.org(), pg_temp.v('e'), 2027, date '2027-12-22'), false, 'condonada no está por vender');
select is(app.semana_52_por_vender(pg_temp.org(), pg_temp.v('d'), 2027, date '2027-12-22'), false, 'ni con derecho al trabajo');

select set_config('test.hoy', '2027-03-10', true);
select pg_temp.veh('p', 'hoja_ruta', '1006AAA');
select public.guardar_hojas_previas(pg_temp.v('p'), 2026, 40, false, null);
select pg_temp.adm();
select is(pg_temp.marcar('p', true), 'ok', 'se marca con deuda de 2026');
select is(public.cobro_vehiculo(pg_temp.v('p')) ->> 'cobra', 'hoja', 'la gestión pasada va primero');
select matches(public.cobro_vehiculo(pg_temp.v('p')) -> 'derecho' ->> 'primero', 'hojas de ruta de la gestión 2026', 'y dice por qué');
select pg_temp.aux();
select matches(pg_temp.derecho(26, 'p', 60, pg_temp.lun(11)), 'primero se pagan las hojas de ruta de la gestión 2026', 'no se cobra el derecho antes');

-- al año siguiente, Cobrar no dice «no debe» a quien debe semanas de derecho: 'm' (marcado en la 11) nunca pagó
select set_config('test.hoy', '2028-01-05', true);
select is(public.cobro_vehiculo(pg_temp.v('m')) -> 'anterior', '{"gestion": 2027, "estado": "falta", "faltante": 0, "derecho": 42}'::jsonb,
  'la gestión anterior cuenta las semanas de derecho al trabajo');

select * from finish();
rollback;
