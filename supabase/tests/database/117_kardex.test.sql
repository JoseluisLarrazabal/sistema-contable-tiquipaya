-- KAR-01 y KAR-02: kardex por vehículo, semanas sin comprar y elegibilidad del Canastón. Solo lectura sobre lo que ya registra la ventanilla.
-- El reloj se simula con app.hoy(uuid). Gestión 2027: la semana 1 empieza el lunes 28-dic-2026 y la 52 el lunes 20-dic-2027; la 2028 empieza el 27-dic-2027.
begin;
select plan(214);
-- Estas pruebas arman semanas ya cumplidas con la carga del sistema anterior en gestiones 2027+: aquí se abre su tope (233 lo prueba).
create or replace function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as $$ select 2200 $$;

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2027-06-01', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000e', 'sinrol-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.sinrol() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000e') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
-- Lunes de la semana n de la gestión 2027, y compra de las semanas a..b a la tarifa de hoy (una operación por semana).
create function pg_temp.lun(n int, g int default 2027) returns date language sql as $$ select app.lunes_de('aaaaaaaa-0000-0000-0000-000000000001', g, n) $$;
-- Operaciones HR directas (no cobrar_hojas, que hoy cobra las semanas ya transcurridas sin hoja): el kardex se prueba con hojas por semana.
create function pg_temp.comprar(p_k int, p_veh text, a int, b int, g int default 2027) returns void language plpgsql security definer as $$
declare v_titular uuid; v_id uuid;
begin
  select t.persona_id into v_titular from app.titularidad t where t.vehiculo_id = pg_temp.v(p_veh) and t.vigente_hasta is null;
  for n in a .. b loop
    v_id := app.registrar_operacion(jsonb_build_object('idempotency_key', 'cobro:' || pg_temp.k(p_k) || ':' || (n - a + 1), 'sentido', 'entrada', 'caja', 'ING',
      'persona_id', v_titular, 'vehiculo_id', pg_temp.v(p_veh), 'grupo_id', pg_temp.k(p_k),
      'lineas', jsonb_build_array(jsonb_build_object('concepto', 'HOJA', 'cantidad', 1, 'semana', n, 'gestion', g))), false);
    perform app.contabilizar_operacion(v_id);
  end loop;
  perform pg_temp.flush();
end $$;
create function pg_temp.niv(p_k int, p_veh text, p_g int, p_total numeric) returns void language plpgsql as $$
begin perform public.nivelar_hojas(pg_temp.k(p_k), pg_temp.v(p_veh), p_g, p_total); perform pg_temp.flush(); end $$;
create function pg_temp.frec(p_k int, p_veh text, a int, b int) returns void language plpgsql as $$
declare v_l date[];
begin
  select array_agg(pg_temp.lun(n) order by n) into v_l from generate_series(a, b) n;
  perform public.cobrar_frecuencias(pg_temp.k(p_k), pg_temp.v(p_veh), v_l, cardinality(v_l) * app.precio_uso('aaaaaaaa-0000-0000-0000-000000000001',
    (select app.cobra_modalidad(x.modalidad) from app.vehiculo x where x.id = pg_temp.v(p_veh)), current_setting('test.hoy')::date));
  perform pg_temp.flush();
end $$;
create function pg_temp.kv(p_veh text, p_g int default 2027) returns jsonb language sql as $$ select public.kardex_vehiculo(pg_temp.v(p_veh), p_g) $$;
-- Semana n del kardex, y una fila de la lista o de la elegibilidad por el código del vehículo.
create function pg_temp.sem(j jsonb, n int) returns jsonb language sql as $$ select (j -> 'semanas') -> (n - 1) $$;
create function pg_temp.fila(j jsonb, p_cod text) returns jsonb language sql as $$ select e from jsonb_array_elements(j -> 'vehiculos') e where e ->> 'codigo' = p_cod $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.adm();
select public.abrir_gestion(2025), public.abrir_gestion(2026), public.abrir_gestion(2027), public.abrir_gestion(2028), public.abrir_gestion(2029);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos Bs', 'deudora', 'activo', true, false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie('HR', 'HR', 0), public.configurar_serie('NV', 'NV', 0), public.configurar_serie('FR', 'FR', 0);
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '11');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRVOL', 'Frecuencia de camionetas', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2025-01-01', 90);
select public.guardar_tarifa('NIVEL', '2025-01-01', 90);
select public.guardar_tarifa('FRVOL', '2025-01-01', 60);
select public.guardar_tarifa('FRSEM', '2025-01-01', 50);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]') from unnest(array['HOJA', 'NIVEL', 'FRSEM', 'FRVOL']) c;
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.fijar_uso_concepto('nivelacion', 'NIVEL');
select public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
select public.fijar_uso_concepto('frecuencia_camioneta', 'FRVOL');
insert into ids select 'L1', public.guardar_linea('L1', 'Línea uno');
insert into ids select 'L2', public.guardar_linea('L2', 'Línea dos');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
insert into ids select 'maria', public.guardar_persona(null, 'S-002', 'María Quispe', '7654321', 'natural');
-- Hojas de ruta de Juan (dos vehículos del mismo socio: v45 y v48) y de María; v52 cambia de placa y de titular al final.
insert into ids select x.k, public.registrar_vehiculo(upper(x.k), 'hoja_ruta', (select v from ids where k = 'L1'), x.placa, (select v from ids where k = x.p), date '2020-01-01')
from (values ('v45', '1001AAA', 'juan'), ('v48', '1002AAA', 'juan'), ('v52', '1003AAA', 'maria'), ('vniv', '1004AAA', 'maria'), ('vtarde', '1005AAA', 'maria'),
             ('vprev', '1006AAA', 'maria'), ('vexe', '1007AAA', 'maria'), ('vsin', '1008AAA', 'maria'), ('vcorte', '1010AAA', 'maria'), ('vanul', '1011AAA', 'maria'),
             ('vprecio', '1012AAA', 'maria'), ('vbaja', '1013AAA', 'maria')) x (k, placa, p);
insert into ids select 'vnue', public.registrar_vehiculo('VNUE', 'hoja_ruta', (select v from ids where k = 'L1'), '1009AAA', (select v from ids where k = 'maria'), date '2027-03-01');
insert into ids select 'vcam', public.registrar_vehiculo('VCAM', 'hoja_ruta', (select v from ids where k = 'L2'), '1014AAA', (select v from ids where k = 'maria'), date '2020-01-01');
insert into ids select 'vrad', public.registrar_vehiculo('VRAD', 'radio_movil', (select v from ids where k = 'L2'), '2001RAD', (select v from ids where k = 'maria'), date '2020-01-01');
insert into ids select 'vvol', public.registrar_vehiculo('VVOL', 'camioneta', null, '3001VOL', (select v from ids where k = 'maria'), date '2020-01-01');
-- Todos existían en 2026 salvo vnue (se cargó en marzo de 2027); vsin se cargó después de terminar 2027 con una placa que ya circulaba: sin datos.
-- Registrados en 2026 con placa desde 2020: de 2021 a 2025 «sin datos» (no se inventa deuda), así que solo manda 2026.
update app.vehiculo set created_at = '2026-01-15' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo not in ('VNUE', 'VSIN');
update app.vehiculo set created_at = '2027-03-01' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'VNUE';
update app.vehiculo set created_at = '2028-02-01' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = 'VSIN';
select pg_temp.admb();
select public.configurar_serie('HR', 'HR', 0);
insert into ids select 'pb', public.guardar_persona(null, 'B-001', 'Pedro de B', '9999999', 'natural');
insert into ids select 'vb', public.registrar_vehiculo('VB1', 'hoja_ruta', null, '9000BBB', (select v from ids where k = 'pb'), date '2020-01-01');
select pg_temp.con();
-- Las semanas de 2026 de todos (radiomóvil y volqueta incluidos), para que puedan vender 2027 (52: al día); vexe y vprev traen lo suyo de 2027.
select public.guardar_hojas_previas(pg_temp.v(x), 2026, 52, false, null) from unnest(array['v45', 'v48', 'v52', 'vniv', 'vtarde', 'vprev', 'vexe', 'vcorte', 'vanul', 'vprecio', 'vbaja', 'vcam', 'vrad', 'vvol']) x;
select public.guardar_hojas_previas(pg_temp.v('vexe'), 2027, 0, true, 'Vehículo nuevo');
select public.guardar_hojas_previas(pg_temp.v('vprev'), 2027, 40, false, 'Contabilidad Visual');
select pg_temp.adm();

-- Primeras compras (1-jun-2027): lo que se compró antes del corte de junio y al precio de entonces (Bs 90).
select pg_temp.comprar(101, 'vcorte', 1, 20);
select pg_temp.comprar(102, 'vprecio', 1, 10);
select pg_temp.comprar(103, 'vbaja', 1, 20);
select pg_temp.con();
select public.guardar_tarifa('HOJA', '2027-06-02', 100); -- el precio sube mañana: lo que se compre desde entonces cuesta Bs 100
select pg_temp.adm();
-- Compras de la semana 52 (20-dic-2027) al precio nuevo.
select set_config('test.hoy', '2027-12-20', true);
select pg_temp.comprar(111, 'v45', 1, 45);
select pg_temp.comprar(112, 'v48', 1, 48);
select pg_temp.comprar(113, 'v52', 1, 52);
-- La 52 ya comprada: con ella por vender no se nivela la gestión en curso.
select pg_temp.comprar(114, 'vniv', 1, 44);
select pg_temp.comprar(1141, 'vniv', 52, 52);
select pg_temp.comprar(115, 'vtarde', 1, 44);
select pg_temp.comprar(1151, 'vtarde', 52, 52);
select pg_temp.comprar(116, 'vprev', 1, 8);
select pg_temp.comprar(117, 'vcorte', 21, 48);
select pg_temp.comprar(118, 'vanul', 1, 48);
select pg_temp.comprar(119, 'vprecio', 11, 48);
select pg_temp.comprar(120, 'vnue', 10, 52);
select pg_temp.comprar(121, 'vcam', 1, 48);
select pg_temp.frec(122, 'vrad', 1, 30);
select pg_temp.frec(123, 'vvol', 1, 47);
select public.dar_baja_vehiculo(pg_temp.v('vbaja'), '2027-07-01', 'Venta del vehículo');
-- Fecha límite de regularización de 2027: el 21-dic-2027. vniv nivela a tiempo (20-dic); vtarde después (22-dic).
update app.parametro_gestion set fecha_limite_regularizacion = '2027-12-21'
where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2027);
select pg_temp.niv(131, 'vniv', 2027, 270);
select set_config('test.hoy', '2027-12-22', true);
select pg_temp.niv(132, 'vtarde', 2027, 270);
-- vanul: se anula la hoja de la semana 7.
select app.anular_operacion((select h.operacion_id from app.kardex_hoja h where h.vehiculo_id = pg_temp.v('vanul') and h.gestion = 2027 and h.semana = 7), '2027-12-22', 'Se cobró por error');
select pg_temp.flush();

-- ============================================================ estructura y permisos
select ok((select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')) from unnest(array[
  'public.kardex_vehiculo(uuid, int)', 'public.semanas_sin_comprar(int, uuid, text)', 'public.elegibilidad_canaston(int, date, uuid)']) f), 'las tres consultas: solo authenticated');
select is_empty($$select f from unnest(array['app.faltante_hojas_a(uuid, uuid, int, int, date, date)', 'app.faltante_hojas(uuid, uuid, int, int)', 'app.gestion_en_curso(uuid, date)',
    'app.vehiculo_alta(uuid, uuid)', 'app.vehiculo_datos(uuid, uuid)', 'app.precio_uso(uuid, text, date)', 'app.kardex_detalle(uuid, uuid, text)', 'app.kardex_anulacion(uuid, uuid, text)',
    'app.semanas_en_servicio(uuid, int, uuid)', 'app.gestiones_para_elegir(uuid, int)']) f
  where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')$$, 'las ayudas internas no las ejecuta authenticated ni anon');
select pg_temp.aux();
select matches(pg_temp.err(format($$select public.kardex_vehiculo(%L)$$, pg_temp.v('v45'))), '^42501: ', 'AUX no ve el kardex');
select matches(pg_temp.err($$select public.semanas_sin_comprar()$$), '^42501: ', 'AUX no ve las semanas sin comprar');
select matches(pg_temp.err($$select public.elegibilidad_canaston()$$), '^42501: ', 'AUX no ve el Canastón');
select pg_temp.sinrol();
select matches(pg_temp.err(format($$select public.kardex_vehiculo(%L)$$, pg_temp.v('v45'))), '^42501: ', 'quien no tiene rol, tampoco');
select pg_temp.admb();
select matches(pg_temp.err(format($$select public.kardex_vehiculo(%L)$$, pg_temp.v('v45'))), '^P0002: vehículo no encontrado', 'el vehículo de otra organización no existe');
select is((public.semanas_sin_comprar(2027) -> 'total' ->> 'vehiculos')::int, 1, 'otra organización: solo ve su vehículo (sin compras: todas sus semanas)');
select is((public.semanas_sin_comprar(2027) -> 'vehiculos' -> 0 ->> 'codigo'), 'VB1', 'y es el suyo');
select is((public.elegibilidad_canaston(2027) -> 'resumen' ->> 'total')::int, 1, 'el Canastón de otra organización: solo su vehículo');
select pg_temp.con();
select matches(pg_temp.err(format($$select public.kardex_vehiculo(%L, 1999)$$, pg_temp.v('v45'))), '^P0001: la gestión va de 2000 a 2200', 'gestión inválida');
select matches(pg_temp.err(format($$select public.kardex_vehiculo(%L)$$, null::uuid)), '^P0002: vehículo no encontrado', 'sin vehículo');
select matches(pg_temp.err($$select public.semanas_sin_comprar(2027, null, 'taxi')$$), '^P0001: la modalidad debe ser', 'una modalidad sin cobro no tiene semanas');
select matches(pg_temp.err($$select public.semanas_sin_comprar(2027, gen_random_uuid())$$), '^P0002: categoría no encontrada', 'línea inexistente');
select matches(pg_temp.err($$select public.elegibilidad_canaston(2027, '2027-12-23')$$), '^P0001: la fecha de corte no puede ser futura: hoy es 22/12/2027', 'corte futuro');
select pg_temp.adm();

-- ============================================================ la gestión en curso
select is(app.gestion_en_curso('aaaaaaaa-0000-0000-0000-000000000001', '2027-12-20'), 2027, 'lunes de la semana 52: 2027');
select is(app.gestion_en_curso('aaaaaaaa-0000-0000-0000-000000000001', '2027-12-26'), 2027, 'domingo de la semana 52: todavía 2027');
select is(app.gestion_en_curso('aaaaaaaa-0000-0000-0000-000000000001', '2027-12-27'), 2028, 'lunes siguiente: 2028');
select is(app.gestion_en_curso('aaaaaaaa-0000-0000-0000-000000000001', '2027-01-03'), 2027, 'enero: la gestión que empezó el 28-dic');
select is((public.kardex_vehiculo(pg_temp.v('v45')) ->> 'gestion')::int, 2027, 'sin gestión pedida: la en curso');

-- ============================================================ kardex: semanas
select is(pg_temp.kv('v45') -> 'resumen', '{"fuera": 0, "anuladas": 0, "compradas": 45, "por_venir": 0, "sin_comprar": 7, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, '45 compradas y 7 sin comprar (hoy es la semana 52)');
select is(jsonb_array_length(pg_temp.kv('v45') -> 'semanas'), 52, 'siempre las 52 semanas');
select is(pg_temp.sem(pg_temp.kv('v45'), 1) ->> 'estado', 'comprada', 'la semana 1 está comprada');
select is(pg_temp.sem(pg_temp.kv('v45'), 1) ->> 'lunes', '2026-12-28', 'con su lunes');
select is(pg_temp.sem(pg_temp.kv('v45'), 46) ->> 'estado', 'sin_comprar', 'la 46 no');
select is(pg_temp.sem(pg_temp.kv('v45'), 52) ->> 'estado', 'sin_comprar', 'ni la semana actual');
select is(pg_temp.sem(pg_temp.kv('v45'), 1) -> 'compra' ->> 'recibo', (select app.recibo_texto(o.serie, o.numero) from app.kardex_hoja h join app.operacion o on o.id = h.operacion_id
  where h.vehiculo_id = pg_temp.v('v45') and h.gestion = 2027 and h.semana = 1), 'la compra trae el recibo');
select is(pg_temp.sem(pg_temp.kv('v45'), 1) -> 'compra' ->> 'fecha', '2027-12-20', 'la fecha contable');
select is(pg_temp.sem(pg_temp.kv('v45'), 1) -> 'compra' ->> 'usuario', 'adm-a@test.local', 'el usuario que la cobró');
select matches(pg_temp.sem(pg_temp.kv('v45'), 1) -> 'compra' ->> 'hora', '^\d\d:\d\d$', 'y la hora');
select is((pg_temp.sem(pg_temp.kv('v45'), 1) -> 'compra' ->> 'precio')::numeric, 100.00, 'el precio de la línea');
select is(pg_temp.kv('v45') -> 'vehiculo' ->> 'titular', 'Juan Pérez', 'el titular');
select is(pg_temp.kv('v45') -> 'vehiculo' ->> 'placa', '1001AAA', 'la placa');
select is(pg_temp.kv('v45') ->> 'cobra', 'hoja', 'cobra hojas');
select is(pg_temp.kv('v45', 2028) -> 'resumen' ->> 'por_venir', '52', 'la gestión 2028 todavía no empezó: todas por venir');
select is(pg_temp.kv('v45', 2026) -> 'resumen' ->> 'sin_comprar', '52', 'la gestión 2026 no tiene hojas en el sistema: 52 sin comprar (lo previo se ve aparte)');
select is(pg_temp.kv('v52') -> 'resumen' ->> 'sin_comprar', '0', 'v52 compró las 52');
select is(pg_temp.kv('v48') -> 'resumen' ->> 'compradas', '48', 'v48: 48');
-- Precio histórico: cada semana conserva el suyo.
select is((pg_temp.sem(pg_temp.kv('vprecio'), 5) -> 'compra' ->> 'precio')::numeric, 90.00, 'vprecio: la semana 5 se compró a Bs 90');
select is((pg_temp.sem(pg_temp.kv('vprecio'), 20) -> 'compra' ->> 'precio')::numeric, 100.00, 'la 20, a Bs 100');
select is(pg_temp.sem(pg_temp.kv('vprecio'), 5) -> 'compra' ->> 'fecha', '2027-06-01', 'con su fecha');
-- Anuladas: se ven y no cuentan.
select is(pg_temp.kv('vanul') -> 'resumen', '{"fuera": 0, "anuladas": 1, "compradas": 47, "por_venir": 0, "sin_comprar": 5, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, 'vanul: 47 compradas, 1 anulada, 5 sin comprar');
select is(pg_temp.sem(pg_temp.kv('vanul'), 7) ->> 'estado', 'sin_comprar', 'la semana anulada vuelve a estar sin comprar');
select is(pg_temp.sem(pg_temp.kv('vanul'), 7) -> 'compra', 'null'::jsonb, 'sin compra vigente');
select is(jsonb_array_length(pg_temp.sem(pg_temp.kv('vanul'), 7) -> 'anuladas'), 1, 'pero muestra la compra anulada');
select is(pg_temp.sem(pg_temp.kv('vanul'), 7) -> 'anuladas' -> 0 -> 'anulacion' ->> 'motivo', 'Se cobró por error', 'con el motivo de la anulación');
select is(pg_temp.sem(pg_temp.kv('vanul'), 7) -> 'anuladas' -> 0 -> 'anulacion' ->> 'fecha', '2027-12-22', 'su fecha');
select matches(pg_temp.sem(pg_temp.kv('vanul'), 7) -> 'anuladas' -> 0 -> 'anulacion' ->> 'recibo', '^HR \d{6}$', 'y el recibo de la anulación');
select is(pg_temp.sem(pg_temp.kv('vanul'), 7) -> 'anuladas' -> 0 ->> 'usuario', 'adm-a@test.local', 'la compra anulada conserva su usuario');
-- Alta a mitad de gestión y baja.
select is(pg_temp.kv('vnue') -> 'resumen', '{"fuera": 9, "anuladas": 0, "compradas": 43, "por_venir": 0, "sin_comprar": 0, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, 'vnue entró el 1-mar: las 9 semanas anteriores están «fuera», no «sin comprar»');
select is(pg_temp.kv('vnue') -> 'vehiculo' ->> 'alta', '2027-03-01', 'y dice su alta');
select is(pg_temp.sem(pg_temp.kv('vnue'), 9) ->> 'estado', 'fuera', 'la semana 9 terminó el 28-feb');
select is(pg_temp.sem(pg_temp.kv('vnue'), 10) ->> 'estado', 'comprada', 'la 10 empieza el 1-mar');
select is(pg_temp.kv('vbaja') -> 'resumen', '{"fuera": 25, "anuladas": 0, "compradas": 20, "por_venir": 0, "sin_comprar": 7, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, 'vbaja (baja el 1-jul): 7 sin comprar (21 a 27) y 25 fuera');
select is(pg_temp.kv('vbaja') -> 'vehiculo' ->> 'baja_fecha', '2027-07-01', 'con su fecha de baja');
select is(pg_temp.kv('vbaja') -> 'vehiculo' ->> 'titular', 'María Quispe', 'de baja se muestra el último titular');
-- Lo previo y lo nivelado se muestran como cantidades, aparte.
select is(pg_temp.kv('vprev') -> 'previas', '{"hojas": 40, "exento": false, "motivo": "Contabilidad Visual"}'::jsonb, 'vprev: 40 hojas del sistema anterior, aparte');
select is(pg_temp.kv('vprev') -> 'resumen' ->> 'compradas', '8', 'y 8 semanas compradas');
select is(pg_temp.kv('vexe') -> 'previas', '{"hojas": 0, "exento": true, "motivo": "Vehículo nuevo"}'::jsonb, 'vexe: exención con su motivo');
select is(jsonb_array_length(pg_temp.kv('vniv') -> 'nivelaciones'), 1, 'vniv: una nivelación');
select is((pg_temp.kv('vniv') -> 'nivelaciones' -> 0 ->> 'cantidad')::numeric, 3::numeric, 'de 3 hojas');
select is((pg_temp.kv('vniv') -> 'nivelaciones' -> 0 ->> 'importe')::numeric, 270.00, 'por Bs 270');
select is(pg_temp.kv('vniv') -> 'nivelaciones' -> 0 ->> 'fecha', '2027-12-20', 'con su fecha');
select is(pg_temp.kv('vniv') -> 'nivelaciones' -> 0 ->> 'anulada', 'false', 'vigente');
select is(pg_temp.kv('v45') -> 'nivelaciones', '[]'::jsonb, 'v45 no nivela: lista vacía');
-- Las frecuencias usan el mismo kardex.
select is(pg_temp.kv('vrad') ->> 'cobra', 'frecuencia_semanal', 'radiomóvil: frecuencia semanal');
select is(pg_temp.kv('vrad') -> 'resumen', '{"fuera": 0, "anuladas": 0, "compradas": 30, "por_venir": 0, "sin_comprar": 22, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, 'vrad: 30 semanas pagadas y 22 sin pagar');
select is(pg_temp.sem(pg_temp.kv('vrad'), 3) -> 'compra' ->> 'recibo', (select app.recibo_texto(o.serie, o.numero) from app.kardex_cobro c join app.operacion o on o.id = c.operacion_id
  where c.vehiculo_id = pg_temp.v('vrad') and c.tipo = 'frecuencia_semanal' and c.gestion = 2027 and c.semana = 3), 'con el recibo de la frecuencia');
select is((pg_temp.kv('vrad') -> 'nivelacion' ->> 'faltante') || ' ' || (pg_temp.kv('vrad') -> 'nivelacion' ->> 'total'), '22 1100.00', 'el radiomóvil no tiene el 48: 30 de 52, faltan 22 a su tarifa');
select is(pg_temp.kv('vvol') ->> 'cobra', 'frecuencia_camioneta', 'volqueta: su frecuencia, por semana');
select matches(pg_temp.sem(pg_temp.kv('vvol'), 47) -> 'compra' ->> 'recibo', '^FR \d{6}$', 'la semana 47 de la volqueta, con su recibo');
select is((pg_temp.sem(pg_temp.kv('vvol'), 47) -> 'compra' ->> 'importe')::numeric, 60.00, 'cada semana de un recibo de varias, con su precio unitario');
select is(pg_temp.kv('vvol') -> 'anual', 'null'::jsonb, 'sin pagos anuales');
select is(pg_temp.kv('vvol') -> 'resumen' ->> 'compradas', '47', '47 semanas pagadas en un recibo');
select is((select count(distinct operacion_id) || ' ' || count(*) from app.kardex_cobro where vehiculo_id = pg_temp.v('vvol')), '1 47', 'un recibo, 47 filas en el kardex');

-- ============================================================ el faltante del kardex es el de la ventanilla
select is((pg_temp.kv('v45') -> 'nivelacion' ->> 'faltante')::int, 3, 'v45: 45 de 48, faltan 3');
select is((pg_temp.kv('v45') -> 'nivelacion' ->> 'total')::numeric, 270.00, 'Bs 270 con la tarifa vigente');
select is((pg_temp.kv('v45') -> 'nivelacion' ->> 'precio')::numeric, 90.00, 'a Bs 90 la hoja');
select is(pg_temp.kv('v45') -> 'nivelacion' ->> 'estado', 'falta', 'estado: falta');
select is(pg_temp.kv('v48') -> 'nivelacion' ->> 'estado', 'al_dia', 'v48 al día');
select is(pg_temp.kv('vsin') -> 'nivelacion' ->> 'estado', 'sin_datos', 'vsin: sin datos');
select is(pg_temp.kv('vexe') -> 'nivelacion' ->> 'estado', 'al_dia', 'vexe: al día');
-- La ventanilla muestra la gestión que bloquea (la 2026 si no hay datos o falta, si no la 2027): el kardex de esa gestión dice lo mismo.
select is_empty($$select k.codigo from app.vehiculo k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.modalidad in ('hoja_ruta', 'hoja_ruta') and
  ((public.cobro_vehiculo(k.id) -> 'nivelacion' ->> 'faltante')::int is distinct from (public.kardex_vehiculo(k.id, (public.cobro_vehiculo(k.id) -> 'nivelacion' ->> 'gestion')::int) -> 'nivelacion' ->> 'faltante')::int
   or (public.cobro_vehiculo(k.id) -> 'nivelacion' ->> 'estado') is distinct from (public.kardex_vehiculo(k.id, (public.cobro_vehiculo(k.id) -> 'nivelacion' ->> 'gestion')::int) -> 'nivelacion' ->> 'estado'))$$,
  'para todos los vehículos de la demostración, el faltante y el estado del kardex son los que muestra la ventanilla (cobro_vehiculo)');
select is((select count(*)::int from app.vehiculo k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.modalidad in ('hoja_ruta', 'hoja_ruta')
           and (public.cobro_vehiculo(k.id) -> 'nivelacion' ->> 'gestion')::int = 2027), 13, 'y la ventanilla mira la gestión 2027 en 13 de los 14 (vsin, sin datos de 2026, mira esa)');
select is_empty($$select k.codigo from app.vehiculo k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.modalidad in ('hoja_ruta', 'hoja_ruta') and
  (public.kardex_vehiculo(k.id, 2027) -> 'nivelacion' ->> 'faltante')::int is distinct from (select f.faltante from app.faltante_hojas(k.org_id, k.id, 2027) f)$$,
  'y es el de app.faltante_hojas, la regla única');

-- ============================================================ lista de semanas sin comprar
select is((public.semanas_sin_comprar(2027) -> 'total' ->> 'vehiculos')::int, 14, 'lista: 14 vehículos con semanas sin comprar');
select is((public.semanas_sin_comprar(2027) -> 'total' ->> 'semanas')::int, 224, 'y 224 semanas en total');
select is((public.semanas_sin_comprar(2027) ->> 'transcurridas')::int, 52, 'transcurridas: las 52');
select is((public.semanas_sin_comprar(2027) ->> 'gestion')::int, 2027, 'gestión');
select is((public.semanas_sin_comprar() ->> 'gestion')::int, 2027, 'sin gestión pedida: la en curso');
select is((pg_temp.fila(public.semanas_sin_comprar(2027), 'V45') ->> 'sin_comprar')::int, 7, 'v45: 7 (no se suma con el otro vehículo de Juan)');
select is((pg_temp.fila(public.semanas_sin_comprar(2027), 'V48') ->> 'sin_comprar')::int, 4, 'v48: 4, en su propia fila');
select is((select count(*)::int from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') e where e ->> 'titular' = 'Juan Pérez'), 2, 'los dos vehículos de Juan salen por separado');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'V45') -> 'semanas', '[46, 47, 48, 49, 50, 51, 52]'::jsonb, 'con las semanas que faltan');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'V52'), null, 'v52 no tiene semanas sin comprar: no sale');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'VNUE'), null, 'vnue (alta en marzo) tampoco: lo anterior a su alta no cuenta');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'VANUL') -> 'semanas', '[7, 49, 50, 51, 52]'::jsonb, 'vanul: la anulada cuenta como sin comprar');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'VBAJA') -> 'semanas', '[21, 22, 23, 24, 25, 26, 27]'::jsonb, 'vbaja: hasta su baja');
select is((pg_temp.fila(public.semanas_sin_comprar(2027), 'VPREV') ->> 'previas')::int, 40, 'vprev: sus 40 previas, aparte');
select is((pg_temp.fila(public.semanas_sin_comprar(2027), 'VNIV') ->> 'niveladas')::int, 3, 'vniv: sus 3 niveladas, aparte');
select is((pg_temp.fila(public.semanas_sin_comprar(2027), 'VRAD') ->> 'sin_comprar')::int, 22, 'el radiomóvil también');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'VVOL') -> 'semanas', '[48, 49, 50, 51, 52]'::jsonb, 'la volqueta también');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'VB1'), null, 'ni el vehículo de otra organización');
select is(public.semanas_sin_comprar(2027) -> 'vehiculos' -> 0 ->> 'codigo', 'VEXE', 'primero los que más deben (52, por placa)');
select is((public.semanas_sin_comprar(2027, null, 'radio_movil') -> 'total' ->> 'vehiculos')::int, 1, 'filtro por modalidad: radiomóvil');
select is((public.semanas_sin_comprar(2027, null, 'camioneta') -> 'vehiculos' -> 0 ->> 'codigo'), 'VVOL', 'camioneta');
select is((public.semanas_sin_comprar(2027, pg_temp.v('L2')) -> 'total' ->> 'vehiculos')::int, 2, 'filtro por línea: la línea 2 tiene 2');
select is((public.semanas_sin_comprar(2027, pg_temp.v('L2')) -> 'total' ->> 'semanas')::int, 26, 'con 26 semanas');
select is((public.semanas_sin_comprar(2027, pg_temp.v('L2'), 'hoja_ruta') -> 'total' ->> 'vehiculos')::int, 1, 'línea y modalidad juntas');
select is((public.semanas_sin_comprar(2028) -> 'total' ->> 'vehiculos')::int, 0, '2028 todavía no empezó: ninguna semana sin comprar');
select is((public.semanas_sin_comprar(2027) -> 'gestiones'), '[2029, 2028, 2027, 2026, 2025]'::jsonb, 'las gestiones para elegir');
select is_empty($$select (e ->> 'codigo') from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') e
  where (e ->> 'sin_comprar')::int <> (public.kardex_vehiculo((e ->> 'vehiculo_id')::uuid, 2027) -> 'resumen' ->> 'sin_comprar')::int
     or (e ->> 'compradas')::int <> (public.kardex_vehiculo((e ->> 'vehiculo_id')::uuid, 2027) -> 'resumen' ->> 'compradas')::int$$,
  'la lista y el kardex de cada vehículo dicen lo mismo');

-- ============================================================ elegibilidad del Canastón
select is(public.elegibilidad_canaston(2027) -> 'resumen',
  '{"total": 16, "exentos": 1, "revisar": 0, "faltante": 66, "monto": 5060.00, "elegibles": 7, "sin_datos": 1, "no_elegibles": 6, "no_corresponde": 1}'::jsonb, 'resumen: 7 elegibles, 6 no elegibles (44 hojas a Bs 90 y 22 semanas de radiomóvil a Bs 50), 1 exento, 1 sin datos, la camioneta sin Canastón');
select is((public.elegibilidad_canaston(2027) ->> 'precio')::numeric, 90.00, 'precio de la hoja de nivelación');
select is(public.elegibilidad_canaston(2027) ->> 'limite', '2027-12-21', 'fecha límite de regularización');
select is(public.elegibilidad_canaston(2027) ->> 'corte', '2027-12-22', 'corte por defecto: hoy');
select is((public.elegibilidad_canaston() ->> 'gestion')::int, 2027, 'sin gestión: la en curso');
select is(public.elegibilidad_canaston(2027) -> 'vehiculos' -> 0 ->> 'codigo', 'VBAJA', 'primero los que más faltan');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V45') ->> 'estado'), 'no_elegible', '45 de 48: no elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V45') ->> 'faltante')::int, 3, 'faltan 3');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V45') ->> 'monto')::numeric, 270.00, 'Bs 270');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V45') ->> 'compradas')::int, 45, 'con 45 compradas');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V45') ->> 'minimo')::int, 48, 'mínimo 48');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V48') ->> 'estado'), 'elegible', '48: elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V48') ->> 'faltante'), null, 'sin faltante');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V52') ->> 'estado'), 'elegible', '52: elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNIV') ->> 'estado'), 'elegible', '45 compradas + 3 niveladas a tiempo: elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNIV') ->> 'niveladas')::int, 3, 'con 3 niveladas');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNIV') ->> 'niveladas_tarde')::int, 0, 'ninguna tarde');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VTARDE') ->> 'estado'), 'no_elegible', 'niveladas tarde: no elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VTARDE') ->> 'faltante')::int, 3, 'le faltan las 3');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VTARDE') ->> 'niveladas_tarde')::int, 3, 'y se ve que nivelo 3 tarde');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VTARDE') ->> 'niveladas')::int, 0, 'que no cuentan');
select is((select f.estado || ':' || f.faltante from app.faltante_hojas('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.v('vtarde'), 2027) f), 'al_dia:0',
  'pero la ventanilla lo da por nivelado: la venta de hojas queda libre');
select pg_temp.con();
select lives_ok(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 100)$$, pg_temp.k(140), pg_temp.v('vtarde'), pg_temp.lun(1, 2028)),
  'vtarde puede comprar la primera hoja de 2028 aunque no sea elegible para el Canastón');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 100)$$, pg_temp.k(141), pg_temp.v('v45'), pg_temp.lun(1, 2028))),
  '^P0001: al vehículo 1001AAA le faltan 3 hojas de la gestión 2027: primero hay que nivelar', 'v45, en cambio, sigue bloqueado: le faltan 3');
select pg_temp.adm();
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VPREV') ->> 'estado'), 'elegible', '40 previas + 8 compradas: elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VPREV') ->> 'previas')::int, 40, 'previas aparte');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VPREV') ->> 'compradas')::int, 8, 'compradas aparte');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VEXE') ->> 'estado'), 'exento', 'exento con motivo');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VEXE') ->> 'motivo'), 'Vehículo nuevo', 'y se ve el motivo');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VEXE') ->> 'faltante'), null, 'sin faltante');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VSIN') ->> 'estado'), 'sin_datos', 'sin datos: ni elegible ni no elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VSIN') ->> 'faltante'), null, 'sin faltante inventado');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VSIN') ->> 'compradas'), null, 'ni compradas inventadas');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNUE') ->> 'alta_mitad'), 'true', 'vnue entró a mitad de gestión: se marca');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNUE') ->> 'alta'), '2027-03-01', 'con su fecha de alta');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNUE') ->> 'estado'), 'no_elegible', 'y sigue sujeto al mínimo (43 de 48) hasta que se le dé la exención');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V45') ->> 'alta_mitad'), 'false', 'los demás no');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VANUL') ->> 'estado'), 'no_elegible', 'anular una hoja la saca del cumplimiento: 47 de 48');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VANUL') ->> 'faltante')::int, 1, 'falta 1');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VPRECIO') ->> 'estado'), 'elegible', 'el cambio de precio no cambia lo comprado: 48');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VCAM') ->> 'estado'), 'elegible', 'VCAM cobra hojas y entra');
select is((select concat_ws(' ', e ->> 'estado', e ->> 'compradas', e ->> 'faltante', e ->> 'monto', e ->> 'cobra') from (select pg_temp.fila(public.elegibilidad_canaston(2027), 'VRAD') e) x),
  'no_elegible 30 22 1100.00 frecuencia_semanal', 'el radiomóvil entra con mínimo 52 y su tarifa');
select is((select concat_ws(' ', e ->> 'estado', e ->> 'compradas', e ->> 'faltante', e ->> 'monto', e ->> 'cobra') from (select pg_temp.fila(public.elegibilidad_canaston(2027), 'VVOL') e) x),
  'no_corresponde frecuencia_camioneta', 'la camioneta no tiene Canastón');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VBAJA') ->> 'estado'), 'no_elegible', 'el vehículo de baja a mitad de gestión: 20 compradas, no elegible');
-- Fecha de corte: lo comprado y nivelado hasta ese día.
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-06-15'), 'VCORTE') ->> 'compradas')::int, 20, 'al 15-jun, vcorte había comprado 20');
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-06-15'), 'VCORTE') ->> 'estado'), 'no_elegible', 'y no era elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-06-15'), 'VCORTE') ->> 'faltante')::int, 32, 'le faltaban 32: con 20 compradas tiene que llegar a 52');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VCORTE') ->> 'estado'), 'elegible', 'hoy tiene 48: elegible');
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-12-20'), 'VNIV') ->> 'estado'), 'elegible', 'vniv ya había nivelado el 20-dic');
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-12-19'), 'VNIV') ->> 'estado'), 'no_elegible', 'el 19-dic todavía no (lo nivelado después del corte no cuenta)');
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-12-19'), 'VNIV') ->> 'niveladas')::int, 0, 'sin niveladas');
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-06-15'), 'V45') ->> 'estado'), 'no_elegible', 'v45 compró todo el 20-dic: el 15-jun no tenía nada');
select is((pg_temp.fila(public.elegibilidad_canaston(2027, '2027-06-15'), 'V45') ->> 'faltante')::int, 52, 'sin compras, el mínimo es 52');
select is((public.elegibilidad_canaston(2027, '2027-06-15') ->> 'corte'), '2027-06-15', 'el corte pedido');
-- Sin fecha límite, lo nivelado cuenta aunque sea tarde.
update app.parametro_gestion set fecha_limite_regularizacion = null where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
  and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2027);
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VTARDE') ->> 'estado'), 'elegible', 'sin fecha límite, la nivelación de vtarde cuenta');
select is(public.elegibilidad_canaston(2027) ->> 'limite', '2027-12-25', 'sin fecha configurada: el último sábado de la semana 52');
update app.parametro_gestion set fecha_limite_regularizacion = '2027-12-21' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
  and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2027);
-- Los mínimos salen de la gestión.
update app.parametro_gestion set minimo_hojas = 45 where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
  and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2027);
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V45') ->> 'estado'), 'elegible', 'con mínimo 45, v45 cumple');
select is((public.elegibilidad_canaston(2027) ->> 'minimo')::int, 45, 'y la respuesta dice el mínimo');
update app.parametro_gestion set minimo_hojas = 48 where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'
  and gestion_id = (select id from app.gestion where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and anio = 2027);
-- Línea.
select is((public.elegibilidad_canaston(2027, null, pg_temp.v('L2')) -> 'resumen' ->> 'total')::int, 2, 'filtro por línea: la camioneta y el radiomóvil de la línea 2');
-- La exención resuelve al de alta a mitad de gestión.
select pg_temp.con();
select public.guardar_hojas_previas(pg_temp.v('vnue'), 2027, 0, true, 'Entró en marzo: mínimo proporcional');
select pg_temp.adm();
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNUE') ->> 'estado'), 'exento', 'con la exención con motivo que ya existe, vnue queda exento');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'VNUE') ->> 'alta_mitad'), 'true', 'y sigue marcado con su alta');

-- ============================================================ cambio de placa y de titular: el kardex sigue al vehículo
select lives_ok(format($$select public.cambiar_placa(%L, 'NUEVA1', '2027-12-21', 'cambio de placa')$$, pg_temp.v('v52')), 'v52 cambia de placa');
select lives_ok(format($$select public.transferir_vehiculo(%L, %L, '2027-12-21', 'venta')$$, pg_temp.v('v52'), pg_temp.v('juan')), 'y de titular');
select is(pg_temp.kv('v52') -> 'vehiculo' ->> 'placa', 'NUEVA1', 'el kardex muestra la placa nueva');
select is(pg_temp.kv('v52') -> 'vehiculo' ->> 'titular', 'Juan Pérez', 'y el titular nuevo');
select is(pg_temp.kv('v52') -> 'resumen' ->> 'compradas', '52', 'con las 52 compras de antes');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V52') ->> 'estado'), 'elegible', 'el Canastón también sigue al vehículo');
select is((pg_temp.fila(public.elegibilidad_canaston(2027), 'V52') ->> 'placa'), 'NUEVA1', 'con la placa nueva');

-- ============================================================ solo lectura: no escribe nada y repetir da lo mismo
create function pg_temp.conteo() returns text language sql as $$
  select concat_ws(',', (select count(*) from app.audit_log), (select count(*) from app.operacion), (select count(*) from app.kardex_hoja), (select count(*) from app.kardex_cobro),
                        (select count(*) from app.asiento), (select count(*) from app.hoja_previa), (select count(*) from app.operacion_motivo), (select count(*) from app.serie where usada)) $$;
create temp table snap (c text);
insert into snap select pg_temp.conteo();
select is((select md5(public.kardex_vehiculo(pg_temp.v('v45'))::text)), (select md5(public.kardex_vehiculo(pg_temp.v('v45'))::text)), 'el kardex repetido es idéntico');
select is((select md5(public.semanas_sin_comprar(2027)::text)), (select md5(public.semanas_sin_comprar(2027)::text)), 'la lista repetida es idéntica');
select is((select md5(public.elegibilidad_canaston(2027)::text)), (select md5(public.elegibilidad_canaston(2027)::text)), 'el Canastón repetido es idéntico');
select lives_ok($$select count(public.kardex_vehiculo(v.id, g.g)) from app.vehiculo v cross join (values (2026), (2027), (2028)) g (g) where v.org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  'el kardex de todos los vehículos, en tres gestiones, se lee sin errores');
select ok(jsonb_array_length(public.semanas_sin_comprar(2027) -> 'vehiculos') > 0 and (public.elegibilidad_canaston(2027) -> 'resumen' ->> 'total')::int > 0, 'las otras dos, también');
select is(pg_temp.conteo(), (select c from snap), 'ejecutar las consultas no escribe nada: ni bitácora, ni operaciones, ni kardex, ni asientos, ni series');
select is_empty($$select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
  and p.proname in ('kardex_vehiculo', 'semanas_sin_comprar', 'elegibilidad_canaston', 'bitacora', 'bitacora_opciones') and p.provolatile <> 's'$$,
  'las cinco consultas están declaradas STABLE: la base misma no las deja escribir');

-- ============================================================ nivelación tardía: el kardex lo dice, no contradice al Canastón
select is((pg_temp.kv('vtarde') -> 'nivelacion' ->> 'niveladas_tarde')::int, 3, 'vtarde: 3 hojas niveladas después de la fecha límite');
select is((pg_temp.kv('vniv') -> 'nivelacion' ->> 'niveladas_tarde')::int, 0, 'vniv niveló a tiempo');

-- ============================================================ Canastón: gestión sin empezar y gestión en curso
select matches(pg_temp.err($$select public.elegibilidad_canaston(2028)$$), '^P0001: la gestión 2028 empieza el 27/12/2027', 'gestión que no empezó: se rechaza');
select matches(pg_temp.err($$select public.elegibilidad_canaston(2027, '2026-12-27')$$), '^P0001: la gestión 2027 empieza el 28/12/2026', 'corte anterior al inicio: se rechaza');
select lives_ok($$select public.elegibilidad_canaston(2027, '2026-12-28')$$, 'el primer día sí');
select is((public.elegibilidad_canaston(2027) ->> 'semanas_restantes')::int, 0, 'en la semana 52: en curso, sin semanas por empezar');
select is(public.elegibilidad_canaston(2026) ->> 'semanas_restantes', null, 'una gestión terminada no tiene semanas restantes');
select set_config('test.hoy', '2027-06-01', true);
select is((public.elegibilidad_canaston(2027) ->> 'semanas_restantes')::int, 29, 'al 1-jun quedan las semanas 24 a 52');
select set_config('test.hoy', '2027-12-22', true);

-- ============================================================ reactivado: el tiempo de baja no cuenta como sin comprar
select lives_ok(format($$select public.reactivar_vehiculo(%L, '1013AAA', %L, '2027-10-01', 'vuelve a la línea')$$, pg_temp.v('vbaja'), pg_temp.v('maria')), 'vbaja se reactiva el 1-oct');
select is(pg_temp.kv('vbaja') -> 'resumen', '{"fuera": 12, "anuladas": 0, "compradas": 20, "por_venir": 0, "sin_comprar": 20, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, 'las semanas 28 a 39 (de baja) están fuera');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'VBAJA') -> 'semanas', '[21, 22, 23, 24, 25, 26, 27, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52]'::jsonb, 'y la lista dice lo mismo');
-- Corregir el «desde» del titular deja un hueco sin titular; la placa sigue: el vehículo estuvo en servicio.
select public.transferir_vehiculo(pg_temp.v('vexe'), pg_temp.v('juan'), '2027-03-01', 'venta');
select public.corregir_titular(pg_temp.v('vexe'), null, '2027-05-01', 'fecha mal tecleada');
select is(pg_temp.kv('vexe') -> 'resumen' ->> 'fuera', '0', 'un hueco de titular con placa vigente no saca semanas');

-- ============================================================ cambio de modalidad: los recibos no desaparecen
select public.guardar_vehiculo(pg_temp.v(x), null, null, 'radio_movil') from unnest(array['v45', 'v48', 'vniv']) x;
select is(pg_temp.kv('v45') -> 'resumen' ->> 'compradas', '45', 'v45 pasa a radiomóvil: sus 45 hojas compradas siguen');
select matches(pg_temp.sem(pg_temp.kv('v45'), 1) -> 'compra' ->> 'recibo', '^HR \d{6}$', 'con su recibo');
select is(jsonb_array_length(pg_temp.kv('vniv') -> 'nivelaciones'), 1, 'y las nivelaciones también se ven');
select matches(pg_temp.err($$select pg_temp.frec(150, 'v48', 1, 1)$$), '^P0001: la frecuencia de la semana 1 de 2027 ya está pagada \(HR ', 'una semana comprada como hoja no se vuelve a cobrar como frecuencia');
select is(pg_temp.kv('v48') -> 'resumen' ->> 'compradas', '48', 'sus 48 cuentan igual con la modalidad nueva');
select is(jsonb_array_length(pg_temp.kv('v48') -> 'semanas'), 52, 'y una sola fila por semana');
select matches(pg_temp.sem(pg_temp.kv('v48'), 1) -> 'compra' ->> 'recibo', '^HR \d{6}$', 'con el recibo que la pagó');
select is(pg_temp.fila(public.semanas_sin_comprar(2027), 'V48') ->> 'compradas', '48', 'la lista igual');
select public.guardar_vehiculo(pg_temp.v('v45'), null, null, 'camioneta');
select is(pg_temp.kv('v45') -> 'resumen', '{"fuera": 0, "anuladas": 0, "compradas": 45, "por_venir": 0, "sin_comprar": 7, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, 'como camioneta: sus 45 semanas compradas cuentan y le faltan las mismas');
select is((pg_temp.kv('v45') -> 'nivelacion' ->> 'estado') || ' ' || (pg_temp.kv('v45') -> 'nivelacion' ->> 'faltante'), 'revisar 7', 'la camioneta pide 52 y esta gestión se pagó como hoja sin completarla: se revisa');
select public.guardar_vehiculo(pg_temp.v('vanul'), null, null, 'camioneta');
select is(pg_temp.kv('vanul') -> 'resumen', '{"fuera": 0, "anuladas": 1, "compradas": 47, "por_venir": 0, "sin_comprar": 5, "regularizadas": 0, "cubiertas": 0, "condonadas": 0}'::jsonb, 'la anulada sigue pendiente para la volqueta, que paga por semana');
select public.guardar_vehiculo(pg_temp.v('vvol'), null, null, 'hoja_ruta');
select is(pg_temp.kv('vvol') -> 'resumen' ->> 'compradas', '47', 'la volqueta que pasa a hoja de ruta conserva sus semanas pagadas');
select matches(pg_temp.sem(pg_temp.kv('vvol'), 1) -> 'compra' ->> 'recibo', '^FR \d{6}$', 'con su recibo de frecuencia');
select matches(pg_temp.err(format($$select public.cobrar_hojas(%L, %L, array[%L]::date[], null, 90, 1)$$, pg_temp.k(151), pg_temp.v('vvol'), pg_temp.lun(47))),
  '^P0001: la semana 47 de 2027 ya está pagada \(FR ', 'y no la puede comprar otra vez como hoja');

-- ============================================================ rendimiento: las hojas, con un calendario para todos; la frecuencia va por vehículo (como la
-- cobra la ventanilla), con un costo fijo por cada uno
alter function app.lunes_de(uuid, int, int) rename to lunes_de_real;
create sequence pg_temp.llamadas;
create function app.lunes_de(p_org uuid, p_gestion int, p_semana int) returns date language plpgsql stable set search_path = '' as $$
begin perform nextval('pg_temp.llamadas'); return app.lunes_de_real(p_org, p_gestion, p_semana); end $$;
select public.semanas_sin_comprar(2027) is not null;
select ok((select last_value from pg_temp.llamadas) <= 104 + 200 * (select count(*) from app.vehiculo where modalidad <> 'hoja_ruta'),
  'semanas_sin_comprar no recalcula el calendario por cada vehículo de hoja y semana');

select * from finish();
rollback;
