-- Semanas de 2027 que el sistema anterior ya cobró (28 al 31-dic-2026): cuentan como pagadas, sin operación de caja ni recibo de aquí.
-- El reloj se simula con app.hoy(uuid). Gestión 2027: la semana 1 empieza el lunes 28-dic-2026 y la 2 el 4-ene-2027.
begin;
select plan(72);

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-01-06', true);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'), ('a0000000-0000-0000-0000-0000000000e1', 'sec-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e2', 'ven-a@test.local'), ('a0000000-0000-0000-0000-0000000000e3', 'fis-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol)
select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid, x.id::uuid, x.rol::app.rol from (values
  ('a0000000-0000-0000-0000-00000000000a', 'ADM'), ('a0000000-0000-0000-0000-00000000000c', 'CON'), ('a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('a0000000-0000-0000-0000-0000000000e1', 'SEC'), ('a0000000-0000-0000-0000-0000000000e2', 'VEN'), ('a0000000-0000-0000-0000-0000000000e3', 'FIS')) x (id, rol)
union all select 'bbbbbbbb-0000-0000-0000-000000000001'::uuid, 'b0000000-0000-0000-0000-00000000000c'::uuid, 'CON';
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.lun(n int, g int default 2027) returns date language sql as $$ select app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', g, n) $$;
create function pg_temp.cargar(p_veh text, p_semanas int[], p_recibo text default '900123', p_g int default 2027) returns void language sql as $$
  select public.guardar_semanas_previas(pg_temp.v(p_veh), p_g, p_semanas, date '2026-12-30', p_recibo, 'Sistema anterior') $$;
create function pg_temp.falta(p_veh text, p_corte date default null) returns text language sql as $$
  select base || ' ' || faltante from app.faltante_hojas_a('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v(p_veh), 2027, 0, p_corte) $$;
create function pg_temp.semana(p_veh text, n int) returns jsonb language sql as $$
  select e from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v(p_veh)) -> 'semanas') e where (e ->> 'gestion')::int = 2027 and (e ->> 'semana')::int = n $$;
create function pg_temp.sin_comprar(p_veh text) returns jsonb language sql as $$
  select e -> 'semanas' from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') e where (e ->> 'vehiculo_id')::uuid = pg_temp.v(p_veh) $$;
grant execute on all functions in schema pg_temp to authenticated;

-- ============================================================ fixture
select pg_temp.adm();
select public.abrir_gestion(2026), public.abrir_gestion(2027), public.abrir_gestion(2028);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie('HR', 'HR', 0), public.configurar_serie('NV', 'NV', 0), public.configurar_serie('FR', 'FR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90), public.guardar_tarifa('NIVEL', '2025-01-01', 90), public.guardar_tarifa('FRSEM', '2025-01-01', 50);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIVEL', 'FRSEM']) c;
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
select public.guardar_concepto('DER', 'Derecho al trabajo', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.fijar_uso_concepto('derecho_trabajo', 'DER');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
-- dia: al día en 2026; debe: 30 de 2026; vuelve: sin nada en 2026; todo: toda la 2027 en el sistema anterior.
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), x.m, null, x.placa, pg_temp.v('juan'), date '2020-01-01')
from (values ('dia', 'hoja_ruta', '1001AAA'), ('debe', 'hoja_ruta', '1002AAA'), ('vuelve', 'hoja_ruta', '1003AAA'), ('todo', 'hoja_ruta', '1004AAA'),
             ('radio', 'radio_movil', '2001RAD'), ('volq', 'volqueta', '3001VOL')) x (k, m, placa);
update app.vehiculo set created_at = '2026-01-15' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v(x.k), 2026, x.n, false, null)
from (values ('dia', 52), ('debe', 30), ('vuelve', 0), ('todo', 52), ('radio', 52)) x (k, n);
select pg_temp.adm();
select is((select count(*)::int from app.semanas_retorno('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('vuelve'), 2027, '2027-01-13')), 2,
  'sin semana previa, quien no compró nada en 2026 debe las transcurridas');

-- ============================================================ quién carga
select pg_temp.como('a0000000-0000-0000-0000-00000000000a');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}')$$), '^42501: ', 'ADM no carga semanas previas');
select pg_temp.como('a0000000-0000-0000-0000-00000000000d');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}')$$), '^42501: ', 'AUX no carga semanas previas');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e1');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}')$$), '^42501: ', 'SEC no carga semanas previas');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e2');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}')$$), '^42501: ', 'VEN no carga semanas previas');
select pg_temp.como('a0000000-0000-0000-0000-0000000000e3');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}')$$), '^42501: ', 'FIS no carga semanas previas');
select pg_temp.como('b0000000-0000-0000-0000-00000000000c');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}')$$), '^P0002: vehículo no encontrado', 'otra organización no carga en un vehículo ajeno');
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}', '1', 2026)$$), 'en las hojas previas', 'hasta 2026 va por cantidad');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{53}')$$), 'de 1 a 52', 'solo semanas 1 a 52');
select matches(pg_temp.err($$select pg_temp.cargar('volq', '{1}')$$), 'paga por semana', 'la volqueta paga por año');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}', '1', 2028)$$), 'solo llegó a cobrar semanas de la gestión 2027', 'después de 2027 no hay nada del sistema anterior');
select matches(pg_temp.err($$select public.guardar_semanas_previas(pg_temp.v('dia'), 2027, '{1}', '2027-01-04', '1', 'Prueba')$$), 'hasta el 31/12/2026', 'ni cobrado después del 31-dic-2026');
select lives_ok($$select pg_temp.cargar(x, '{1}') from unnest(array['dia', 'debe', 'vuelve']) x$$, 'CON carga la semana 1');
select lives_ok($$select pg_temp.cargar('radio', '{1,2,3,4}', '900200')$$, 'y las frecuencias de un radiomóvil');
select is(pg_temp.err(format('select public.guardar_hojas_previas(%L, 2026, 35, false, %L)', pg_temp.v('debe'), 'Corrección')), 'ok', '2026 se puede corregir con semanas previas de 2027');
select lives_ok(format('select public.guardar_hojas_previas(%L, 2026, 30, false, %L)', pg_temp.v('debe'), 'Corrección'), 'y volver a como estaba');
select lives_ok($$select pg_temp.cargar('dia', '{1,1}')$$, 'repetir la carga no falla');
select is((select count(*)::int from app.semana_previa where vehiculo_id = pg_temp.v('dia')), 1, 'ni duplica');
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{1}', '777')$$), 'ya está cargada con el recibo 900123', 'otro recibo no se pisa en silencio');
select is((select count(*)::int from app.operacion), 0, 'sin operaciones de caja');
select is((public.reporte_ingresos('2026-12-28', '2027-01-06') #>> '{total,bs}')::numeric, 0::numeric, 'no aparece en los ingresos');
select is((select count(*)::int from jsonb_array_elements(public.frecuencias_reporte('2026-12-28', '2027-01-06') -> 'vehiculos') e, jsonb_array_elements(e -> 'pagadas') p),
  0, 'ni como recibo de frecuencias');

-- ============================================================ cuenta como pagada
select is(pg_temp.falta('dia'), '1 51', 'cuenta en el faltante');
select is(pg_temp.falta('dia', '2026-12-29') || ' / ' || pg_temp.falta('dia', '2026-12-30'), '0 52 / 1 51', 'con corte (Canastón) cuenta desde su fecha');
select is((select (e ->> 'compradas')::int from jsonb_array_elements(public.elegibilidad_canaston(2027) -> 'vehiculos') e where e ->> 'codigo' = 'DIA'), 1,
  'y en la elegibilidad del Canastón');
select is((public.kardex_vehiculo(pg_temp.v('dia'), 2027) -> 'semanas' -> 0) #>> '{estado}', 'comprada', 'el Kardex la da por comprada');
select is((public.kardex_vehiculo(pg_temp.v('dia'), 2027) -> 'semanas' -> 0 -> 'compra'),
  '{"previa": true, "recibo": "900123", "fecha": "2026-12-30"}'::jsonb, 'con el recibo anterior y su fecha');
select is(pg_temp.sin_comprar('dia'), '[2]'::jsonb, '«Sin comprar» no la lista');
select is(pg_temp.semana('dia', 1) - 'lunes' - 'actual', '{"gestion": 2027, "semana": 1, "previa": true, "recibo": "900123", "pagada_el": "2026-12-30",
  "operacion_id": null, "exigida": false, "atrasada": true}'::jsonb, 'Cobrar la muestra pagada');
select is((select recibo from public.semanas_vehiculo(pg_temp.v('dia')) where gestion = 2027 and semana = 1), '900123', 'semanas_vehiculo también');
select is((select count(*)::int from app.semanas_retorno('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('vuelve'), 2027, '2027-01-13')), 0,
  'quien compró en el sistema anterior no «vuelve»');

-- ============================================================ no se cobra otra vez; la siguiente sí
select pg_temp.adm();
select matches(pg_temp.err($$select app.registrar_operacion(jsonb_build_object('idempotency_key', 'x1', 'sentido', 'entrada', 'caja', 'ING', 'persona_id', pg_temp.v('juan'),
  'vehiculo_id', pg_temp.v('dia'), 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'HOJA', 'cantidad', 1, 'semana', 1, 'gestion', 2027))), false)$$),
  'ya está pagada \(recibo 900123 del sistema anterior\)', 'no se vende otra hoja de esa semana');
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(1), pg_temp.v('dia'), array[pg_temp.lun(1)], null, 90, 1)$$),
  'ya está pagada \(recibo 900123 del sistema anterior\)', 'ni se cobra como atrasada');
select matches(pg_temp.err($$select public.cobrar_frecuencias(pg_temp.k(2), pg_temp.v('radio'), array[pg_temp.lun(1)], 50)$$), 'ya está pagada|no se debe', 'ni la frecuencia');
select lives_ok($$select public.cobrar_hojas(pg_temp.k(3), pg_temp.v('dia'), array[pg_temp.lun(2)], null, 90)$$, 'la semana siguiente sí se cobra');
select pg_temp.flush();
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.cargar('dia', '{2}')$$), 'ya está pagada en este sistema', 'no se carga una semana con recibo vigente');
select matches(pg_temp.err($$select public.condonar_hoja(pg_temp.v('todo'), 2027, 1, true, 'x') from (select pg_temp.cargar('todo', '{1}')) x$$),
  'recibo 900123 del sistema anterior', 'una semana previa no se condona');
select matches(pg_temp.err($$select public.configurar_gestion_hojas(2027, '2026-12-28')$$), 'ya hay (hojas vendidas|semanas cobradas)', 'el calendario ya no se cambia');

-- ============================================================ quien debe 2026 sigue bloqueado
select pg_temp.adm();
select is((public.cobro_vehiculo(pg_temp.v('debe')) -> 'nivelacion') ->> 'bloquea', 'true', 'la previa no levanta el bloqueo');
select matches(pg_temp.err($$select public.cobrar_hojas(pg_temp.k(4), pg_temp.v('debe'), array[pg_temp.lun(2)], null, 90)$$), 'primero hay que nivelar',
  'debe 2026: no compra otra de 2027');
select public.nivelar_hojas(pg_temp.k(5), pg_temp.v('debe'), 2026, 22 * 90);
select pg_temp.flush();
select lives_ok($$select public.anular_recibos(array(select id from app.operacion where grupo_id = pg_temp.k(5)), 'Prueba')$$,
  'una semana previa de 2027 no impide anular la nivelación de 2026');
select pg_temp.flush();
select public.nivelar_hojas(pg_temp.k(6), pg_temp.v('debe'), 2026, 22 * 90);
select lives_ok($$select public.cobrar_hojas(pg_temp.k(7), pg_temp.v('debe'), array[pg_temp.lun(2)], null, 90)$$, 'nivelado, compra la siguiente');
select pg_temp.flush();

-- ============================================================ adelantos, modalidad y derecho al trabajo
select matches(pg_temp.err($$select app.exigir_sin_adelanto('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('radio'), 'camioneta')$$),
  'semana 4 de 2027 \(recibo 900200 del sistema anterior\).*quitar primero', 'pagado por adelantado: no cambia de modalidad');
select pg_temp.con();
select pg_temp.cargar('todo', '{3}');
select matches(pg_temp.err($$select public.marcar_derecho_trabajo(pg_temp.v('todo'), true, null, 'Carta ficticia')$$),
  'semana 3 de 2027 ya está pagada', 'lo pagado no pasa a derecho al trabajo');

-- ============================================================ lectura y quitar
set local role authenticated;
select pg_temp.como('a0000000-0000-0000-0000-0000000000e2');
select ok((select count(*) from app.semana_previa) > 0, 'VEN la lee');
select pg_temp.como('a0000000-0000-0000-0000-00000000000d');
select is((select count(*)::int from app.semana_previa), 0, 'AUX no');
select pg_temp.como('b0000000-0000-0000-0000-00000000000c');
select is((select count(*)::int from app.semana_previa), 0, 'otra organización no');
reset role;
select pg_temp.adm();
select matches(pg_temp.err($$select public.quitar_semana_previa(pg_temp.v('dia'), 2027, 1, 'Error')$$), '^42501: ', 'ADM no quita');
select pg_temp.con();
select matches(pg_temp.err($$select public.quitar_semana_previa(pg_temp.v('dia'), 2027, 1, ' ')$$), 'escribe el motivo', 'quitar pide motivo');
select lives_ok($$select public.quitar_semana_previa(pg_temp.v('dia'), 2027, 1, 'Cargada por error')$$, 'CON la quita');
select is((pg_temp.semana('dia', 1)) ->> 'recibo', null, 'y vuelve a ofrecerse');

-- Con una gestión posterior pagada, la anterior no puede quedar sin completar. Toda la 2027 fue del sistema anterior y ya pagó una de 2028.
select pg_temp.cargar('todo', array(select generate_series(1, 52)));
select set_config('test.hoy', '2028-01-05', true);
select pg_temp.adm();
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'x2', 'sentido', 'entrada', 'caja', 'ING', 'persona_id', pg_temp.v('juan'),
  'vehiculo_id', pg_temp.v('todo'), 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'HOJA', 'cantidad', 1, 'semana', 2, 'gestion', 2028))), false);
select pg_temp.flush();
select pg_temp.con();
select lives_ok($$select public.quitar_semana_previa(pg_temp.v('todo'), 2027, n, 'Prueba') from generate_series(49, 52) n$$, 'se quitan mientras queden 48');
select matches(pg_temp.err($$select public.quitar_semana_previa(pg_temp.v('todo'), 2027, 48, 'Prueba')$$), 'quedaría sin completar y ya pagó la 2028',
  'no si rompe el orden de pagos');

-- ============================================================ volqueta: el año 2027 cobrado por el sistema anterior
select set_config('test.hoy', '2027-01-06', true);
select pg_temp.adm();
insert into ids select 'volq2', public.registrar_vehiculo('VOLQ2', 'volqueta', null, '3002VOL', pg_temp.v('juan'), date '2020-01-01');
update app.vehiculo set created_at = '2026-01-15' where id = pg_temp.v('volq2');
select public.guardar_concepto('FRVOLQ', 'Frecuencia anual', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.fijar_uso_concepto('frecuencia_anual', 'FRVOLQ');
select pg_temp.con();
select public.guardar_tarifa('FRVOLQ', '2025-01-01', 600);
select public.guardar_hojas_previas(pg_temp.v(x), 2026, 52, false, null) from unnest(array['volq', 'volq2']) x;
create function pg_temp.anual(p_veh text, p_hojas int, p_motivo text default 'Recibo 900300', p_exento boolean default false, p_g int default 2027) returns text language sql as $$
  select pg_temp.err(format('select public.guardar_hojas_previas(%L, %s, %s, %L, %L)', pg_temp.v(p_veh), p_g, p_hojas, p_exento, p_motivo)) $$;
create function pg_temp.debidas(p_veh text) returns jsonb language sql as $$ select public.cobro_vehiculo(pg_temp.v(p_veh)) #> '{anual,debidas}' $$;
create function pg_temp.pendientes(p_veh text) returns jsonb language sql as $$
  select e -> 'debe' from jsonb_array_elements(public.frecuencias_reporte() -> 'vehiculos') e where (e ->> 'vehiculo_id')::uuid = pg_temp.v(p_veh) $$;

select matches(pg_temp.anual('dia', 52), 'se carga solo hasta la gestión 2026', 'una hoja de ruta sigue sin cargar 2027 por cantidad');
select matches(pg_temp.anual('radio', 52), 'se carga solo hasta la gestión 2026', 'tampoco un radiomóvil');
select matches(pg_temp.anual('volq', 30), 'se carga solo hasta la gestión 2026', 'la volqueta, solo el año entero');
select matches(pg_temp.anual('volq', 52, ' '), 'se carga solo hasta la gestión 2026', 'y con motivo');
select matches(pg_temp.anual('volq', 0, 'x', true), 'se carga solo hasta la gestión 2026', 'una exención de 2027 no');
select matches(pg_temp.anual('volq', 0), 'se carga solo hasta la gestión 2026', 'ni un 0 sin nada cargado');
select matches(pg_temp.anual('volq', 52, p_g => 2028), 'se carga solo hasta la gestión 2026', 'ni un año posterior a 2027');
select pg_temp.adm();
select matches(pg_temp.anual('volq', 52), '^42501: ', 'solo CON');
select is(pg_temp.debidas('volq') #>> '{0,gestion}', '2027', 'antes de cargar se ofrece la anual 2027');
select pg_temp.con();
select is(pg_temp.anual('volq', 52), 'ok', 'CON anota la volqueta que pagó 2027');
select pg_temp.adm();
select is(pg_temp.debidas('volq'), '[]'::jsonb, 'la ventanilla ya no la ofrece');
select matches(pg_temp.err($$select public.cobrar_frecuencia_anual(pg_temp.k(20), pg_temp.v('volq'), 2027, 600)$$), 'no debe la frecuencia anual de la gestión 2027', 'ni la cobra');
select is(public.kardex_vehiculo(pg_temp.v('volq'), 2027) #>> '{nivelacion,estado}' || ' ' || (public.kardex_vehiculo(pg_temp.v('volq'), 2027) #>> '{nivelacion,faltante}'), 'al_dia 0',
  'el Kardex la da por pagada');
select is(pg_temp.pendientes('volq'), '[]'::jsonb, 'no está entre las frecuencias pendientes');
select is(pg_temp.pendientes('volq2') #>> '{0,gestion}', '2027', 'la que no pagó sí');
select pg_temp.con();
select is(pg_temp.anual('volq', 0, 'Cargada por error'), 'ok', 'se deshace con 0');
select pg_temp.adm();
select is(pg_temp.debidas('volq') #>> '{0,gestion}', '2027', 'y vuelve a deberse');
select lives_ok($$select public.cobrar_frecuencia_anual(pg_temp.k(21), pg_temp.v('volq'), 2027, 600)$$, 'y se cobra');
select pg_temp.flush();
select pg_temp.con();
select matches(pg_temp.anual('volq', 52), 'anúlala antes', 'con la anual cobrada aquí no se anota además la anterior');

select * from finish();
rollback;
