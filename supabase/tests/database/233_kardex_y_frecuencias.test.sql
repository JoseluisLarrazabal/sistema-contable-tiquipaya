-- Correcciones de la contadora, parte 5: la única condonación (semanas de hoja de ruta), el número de móvil «00»/S y las frecuencias
-- que cada uno debe o pagó. Hoy, en la prueba: 10-jun-2027, semana 24 de la gestión 2027.
begin;
select plan(92);

-- Como la real: en una contingencia manda la fecha del papel.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$
  select coalesce((app.contingencia() ->> 'fecha')::date, current_setting('test.hoy')::date) $$;
select set_config('test.hoy', '2027-06-10', true);

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'), ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000b', 'aux-a@test.local'), ('a0000000-0000-0000-0000-00000000000e', 'sec-a@test.local');
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000b', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000e', 'SEC');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('b') $$;
create function pg_temp.sec() returns void language sql as $$ select pg_temp.como('e') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.lun(n int, g int default 2027) returns date language sql as $$ select app.lunes_de(pg_temp.org(), g, n) $$;

select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(2025, 2028) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2024-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Disponible y exigible', 'deudora', 'activo', false), ('111', 'Disponible', 'deudora', 'activo', false),
  ('11101', 'Cajas', 'deudora', 'activo', false), ('1110101', 'Caja ingresos Bs', 'deudora', 'activo', true),
  ('11102', 'Bancos', 'deudora', 'activo', false), ('1110201', 'Banco Bs', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos operativos', 'acreedora', 'ingreso', false), ('411', 'Ingresos del sindicato', 'acreedora', 'ingreso', false),
  ('41101', 'Hojas', 'acreedora', 'ingreso', false), ('41102', 'Frecuencias', 'acreedora', 'ingreso', false), ('4110101', 'Venta semanal', 'acreedora', 'ingreso', true),
  ('4110102', 'Nivelación actual', 'acreedora', 'ingreso', true), ('4110103', 'Derecho de trabajo', 'acreedora', 'ingreso', true),
  ('4110104', 'Nivelación pasadas', 'acreedora', 'ingreso', true), ('4110201', 'Frecuencia radiomóvil', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo(c, c, '2024-01-01') from unnest(array['ADM', 'FAS']) c;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR', 'OI']) s;
select public.guardar_caja('ING', 'Caja ingresos Bs', 'ingresos', 'BOB', '1110101');
insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta, uso) values
  (pg_temp.org(), 'BCO', 'Banco Bs', 'banco', 'BOB', '1110201', 'Banco ficticio', '0001', 'general');
select public.guardar_concepto(c, c, 'ingreso_restringido', s, null, false, true, false, '{ADM,CON}')
from (values ('HOJA', 'HR'), ('NIVEL', 'NV'), ('FRSEM', 'FR'), ('FRANU', 'FR')) c (c, s);
select public.guardar_concepto('DERECHO', 'Derecho de trabajo', 'ingreso_libre', 'OI', null, false, true, true);
select pg_temp.con();
select public.guardar_tarifa(c, f::date, p) from (values ('HOJA', '2024-01-01', 90), ('NIVEL', '2024-01-01', 90),
  ('FRSEM', '2025-01-01', 40), ('FRSEM', '2026-12-28', 50), ('FRANU', '2025-01-01', 600)) t (c, f, p);
select pg_temp.adm();
select public.guardar_regla(c, 'entrada', null, '2024-01-01', format(
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total","fondos":[{"fondo":"ADM","importe":60},{"fondo":"FAS","importe":30}]}]', a)::jsonb)
from (values ('HOJA', '4110101'), ('NIVEL', '4110102')) x (c, a);
select public.guardar_regla(c, 'entrada', null, '2024-01-01',
  format('[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"%s","importe":"total"}]', a)::jsonb)
from (values ('FRSEM', '4110201'), ('FRANU', '4110201'), ('DERECHO', '4110103')) x (c, a);
select public.fijar_uso_concepto(u, c) from (values ('hoja', 'HOJA'), ('nivelacion', 'NIVEL'), ('frecuencia_semanal', 'FRSEM'), ('frecuencia_anual', 'FRANU')) x (u, c);

insert into ids select 'socio', public.guardar_persona(null, 'S-001', 'Persona Ficticia', '1234567', 'natural');
create function pg_temp.veh(p_k text, p_modalidad text, p_placa text, p_2025 int, p_2026 int) returns void language plpgsql as $$
begin
  perform pg_temp.adm();
  insert into ids select p_k, public.registrar_vehiculo(upper(p_k), p_modalidad, null, p_placa, pg_temp.v('socio'), date '2020-01-01');
  update app.vehiculo set created_at = '2025-01-15' where id = pg_temp.v(p_k);
  perform pg_temp.con();
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2025, p_2025, false, null);
  perform public.guardar_hojas_previas(pg_temp.v(p_k), 2026, p_2026, false, null);
end $$;

-- «cuenta D|H importe» de los asientos de un cobro, sumados por cuenta.
create function pg_temp.asientos(p_k int) returns text language sql as $$
  select string_agg(x.codigo || case when x.n > 0 then ' D ' || x.n else ' H ' || -x.n end, ' | ' order by x.codigo)
  from (select c.codigo, sum(l.debe - l.haber) as n from app.operacion o join app.asiento s on s.operacion_id = o.id
        join app.asiento_linea l on l.asiento_id = s.id join app.cuenta c on c.id = l.cuenta_id
        where o.grupo_id = pg_temp.k(p_k) group by c.codigo having sum(l.debe - l.haber) <> 0) x $$;
create function pg_temp.haber(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.falta(p_k text, p_g int) returns text language sql as $$
  select estado || ' ' || faltante from app.faltante_hojas(pg_temp.org(), pg_temp.v(p_k), p_g) $$;
create function pg_temp.ops() returns int language sql as $$ select count(*)::int from app.operacion $$;

-- Hoja de ruta: a debe 1 hoja de 2026 (47 de 48), b no debe nada anterior. r radiomóvil, v volqueta.
select pg_temp.veh('a', 'hoja_ruta', '1001AAA', 52, 47), pg_temp.veh('b', 'hoja_ruta', '1002AAA', 52, 52),
  pg_temp.veh('r', 'radio_movil', '2001RAD', 52, 52), pg_temp.veh('s', 'radio_movil', '2002RAD', 52, 52), pg_temp.veh('v', 'volqueta', '3001VOL', 52, 0);

create function pg_temp.cond(p_k text, p_n int, p_si boolean default true, p_motivo text default 'Enfermedad certificada', p_g int default 2027) returns text language sql as $$
  select pg_temp.err(format('select public.condonar_hoja(%L, %s, %s, %L, %L)', pg_temp.v(p_k), p_g, p_n, p_si, p_motivo)) $$;
create function pg_temp.hoja(p_k int, p_veh text, p_semana int, p_total numeric default 90) returns text language sql as $$
  select pg_temp.err(format('select public.cobrar_hojas(%L, %L, array[%L]::date[], null, %s, %s)', pg_temp.k(p_k), pg_temp.v(p_veh), pg_temp.lun(p_semana), p_total, (p_semana < 24)::int)) $$;
create function pg_temp.kdx(p_veh text, p_g int default 2027) returns jsonb language sql as $$ select public.kardex_vehiculo(pg_temp.v(p_veh), p_g) $$;
create function pg_temp.sem(p_veh text, p_n int) returns jsonb language sql as $$ select x from jsonb_array_elements(pg_temp.kdx(p_veh) -> 'semanas') x where (x ->> 'semana')::int = p_n $$;
create function pg_temp.sin_comprar(p_veh text) returns text language sql as $$
  select concat_ws(' ', x ->> 'sin_comprar', x ->> 'condonadas', (x -> 'semanas' ->> 0)) from jsonb_array_elements(public.semanas_sin_comprar(2027) -> 'vehiculos') x
  where x ->> 'vehiculo_id' = pg_temp.v(p_veh)::text $$;
create function pg_temp.contable() returns text language sql as $$
  select (select count(*) from app.asiento) || ' ' || (select count(*) from app.obligacion) || ' ' || pg_temp.ops() || ' ' || (select coalesce(sum(ultimo), 0) from app.serie) $$;

-- ============================================================ quién puede
select ok(not has_function_privilege('anon', f, 'execute') and has_function_privilege('authenticated', f, 'execute'), f || ': solo authenticated')
from unnest(array['public.condonar_hoja(uuid, int, int, boolean, text)', 'public.ultima_gestion_previa()', 'public.frecuencias_reporte(date, date)', 'public.buscar_socios(text)']) f;
select ok(not has_table_privilege('authenticated', 'app.hoja_condonada', 'insert') and not has_table_privilege('authenticated', 'app.hoja_condonada', 'update'),
  'la tabla no se escribe por fuera de la función');
select pg_temp.adm();
select matches(pg_temp.cond('b', 5), '^42501: ', 'ADM no condona');
select pg_temp.aux();
select matches(pg_temp.cond('b', 5), '^42501: ', 'AUX no condona');
select pg_temp.con();

-- ============================================================ qué se condona
select matches(pg_temp.cond('b', 5, true, '   '), '^P0001: escribe el motivo', 'sin motivo no');
select matches(pg_temp.cond('b', 5, true, repeat('x', 301)), '^P0001: escribe el motivo', 'ni un motivo de 301 letras');
select matches(pg_temp.cond('b', 53), '^P0001: indica el vehículo', 'semana 53 no existe');
select matches(pg_temp.cond('b', 25, true, 'x', 2028), '^P0001: la semana 25 de 2028 es de una gestión que no empezó', 'una semana de la gestión que viene no se condona');
select matches(pg_temp.cond('r', 5), '^P0001: solo se condonan semanas de hoja de ruta', 'la frecuencia no se condona');
select matches(pg_temp.cond('v', 5), '^P0001: solo se condonan semanas de hoja de ruta', 'ni la de la volqueta');
select matches(pg_temp.cond('b', 5, false), '^P0001: la semana 5 de 2027 no está condonada', 'no se quita lo que no está');
select pg_temp.adm();
select is(pg_temp.hoja(1, 'b', 3), 'ok', 'b compra la semana 3');
select pg_temp.con();
select matches(pg_temp.cond('b', 3), '^P0001: la semana 3 de 2027 está pagada \((HR|NV) ', 'una pagada no se condona');

-- ============================================================ condonar la semana 5
create temp table antes as select pg_temp.contable() as c, pg_temp.sin_comprar('b') as s;
select is(pg_temp.cond('b', 5), 'ok', 'CON condona la semana 5 con su motivo');
select is(pg_temp.contable(), (select c from antes), 'sin asiento, sin cuenta por cobrar, sin operación y sin número de recibo');
select is((select motivo || ' · ' || (creado_por = 'a0000000-0000-0000-0000-00000000000c')::text || ' · ' || (created_at is not null)::text from app.hoja_condonada),
  'Enfermedad certificada · true · true', 'queda quién, cuándo y por qué');
select ok(exists (select 1 from app.audit_log where tabla ~ 'hoja_condonada' and actor = 'a0000000-0000-0000-0000-00000000000c' and motivo = 'Enfermedad certificada'),
  'y en la bitácora');
select matches(pg_temp.cond('b', 5), '^P0001: la semana 5 de 2027 ya está condonada', 'dos veces no');
select matches(pg_temp.err($$delete from app.hoja_condonada$$), 'no se edita ni se borra', 'no se borra');
select matches(pg_temp.err($$update app.hoja_condonada set motivo = 'otro'$$), 'no se edita ni se borra', 'ni se edita');
select is((pg_temp.sem('b', 5) ->> 'estado') || ' · ' || (pg_temp.sem('b', 5) -> 'condonacion' ->> 'motivo'), 'condonada · Enfermedad certificada', 'el kardex lo dice');
select is(pg_temp.kdx('b') -> 'resumen' ->> 'condonadas', '1', 'y la cuenta');
select is(pg_temp.sin_comprar('b'), (select (split_part(s, ' ', 1)::int - 1) || ' 1 ' || split_part(s, ' ', 3) from antes), 'sale de «sin comprar»');
select ok(exists (select 1 from jsonb_array_elements(public.cobro_vehiculo(pg_temp.v('b')) -> 'semanas') x where x ->> 'semana' = '5' and (x ->> 'condonada')::boolean),
  'en la ventanilla viene marcada');
select pg_temp.adm();
select matches(pg_temp.hoja(2, 'b', 5), '^P0001: la semana 5 de 2027 está condonada', 'y no se cobra');

-- ============================================================ volver a «Sin pagar»
select pg_temp.con();
select matches(pg_temp.cond('b', 5, false, ''), '^P0001: escribe el motivo', 'volver también pide motivo');
select is(pg_temp.cond('b', 5, false, 'Se presentó a pagar'), 'ok', 'vuelve a sin pagar');
select is((select count(*) || ' ' || count(anulado_at) || ' ' || max(anulado_motivo) || ' ' || max(motivo) from app.hoja_condonada),
  '1 1 Se presentó a pagar Enfermedad certificada', 'sin borrar nada: queda la condonación y quién la quitó');
select is(pg_temp.sem('b', 5) ->> 'estado', 'sin_comprar', 'vuelve a deberse');
select pg_temp.adm();
select is(pg_temp.hoja(3, 'b', 5), 'ok', 'y ahora sí se cobra');

-- ============================================================ descuenta de lo que falta y libera la gestión siguiente
select is(pg_temp.falta('a', 2026), 'falta 1', 'a debe 1 hoja de 2026');
select matches(pg_temp.hoja(4, 'a', 24), '^P0001: .*faltan? 1 hoja', 'sin ella no compra la 2027');
create temp table canasta as select estado || ' ' || faltante as f
  from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('a'), 2026, 0, app.hoy(pg_temp.org()), app.hoy(pg_temp.org()));
select pg_temp.con();
select is(pg_temp.cond('a', 40, true, 'Paro del transporte', 2026), 'ok', 'se condona una semana de 2026');
select is(pg_temp.falta('a', 2026), 'al_dia 0', 'ya no le falta');
select is((select estado || ' ' || faltante from app.faltante_hojas_a(pg_temp.org(), pg_temp.v('a'), 2026, 0, app.hoy(pg_temp.org()), app.hoy(pg_temp.org()))),
  (select f from canasta), 'para el Canastón (con fecha límite) no cuenta como pagada');
select is(pg_temp.kdx('a', 2026) -> 'nivelacion' ->> 'condonadas', '1', 'el kardex la muestra aparte');
select is((select x ->> 'condonadas' from jsonb_array_elements(public.elegibilidad_canaston(2026) -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v('a')::text), '1',
  'y la lista del Canastón');
select pg_temp.adm();
select is(pg_temp.hoja(5, 'a', 24), 'ok', 'y compra la 2027');

-- Si el vehículo deja de comprar hojas, lo condonado no toca sus frecuencias.
select pg_temp.con();
select is(pg_temp.cond('b', 7), 'ok', 'b: condonada la semana 7');
update app.vehiculo set modalidad = 'camioneta' where id = pg_temp.v('b');
select is((select count(*)::int from app.semana_condonada where vehiculo_id = pg_temp.v('b')), 0, 'como camioneta, no vale');
update app.vehiculo set modalidad = 'hoja_ruta' where id = pg_temp.v('b');
select is((select count(*)::int from app.semana_condonada where vehiculo_id = pg_temp.v('b')), 1, 'vuelve a hoja de ruta: vale');

-- ============================================================ lo del sistema anterior: solo datos de arranque
select is(public.ultima_gestion_previa(), 2026, 'hasta 2026');
select is(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2026, 30, false, null)$$, pg_temp.v('s'))), 'ok', '2026 se carga');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2027, 0, true, 'perdonado')$$, pg_temp.v('s'))),
  '^P0001: lo del sistema anterior se carga solo hasta la gestión 2026', '2027 ya no se exime');
select matches(pg_temp.err(format($$select public.guardar_hojas_previas(%L, 2027, 10, false, null)$$, pg_temp.v('b'))),
  '^P0001: lo del sistema anterior se carga solo hasta', 'ni se anotan semanas como pagadas');

-- ============================================================ número de móvil
select is((select string_agg(app.nro_movil(x), ' ' order by n) from unnest(array['777', '00', 'S11', ' s 11 ', 'S-11']) with ordinality t (x, n)), '777 00 S11 S11 S11', 'las formas que valen');
select is(app.nro_movil('  '), null, 'vacío es sin móvil');
select matches(pg_temp.err(format('select app.nro_movil(%L)', x)), '^P0001: el número de móvil va solo en números', 'no vale ' || x)
from unnest(array['0777', '000', '0', 'S0', 'S011', 'T1']) x;
select pg_temp.adm();
select is(pg_temp.err(format($$select public.guardar_vehiculo(%L, null, null, 'radio_movil', p_nro_movil => 's-11')$$, pg_temp.v('r'))), 'ok', 'r es el móvil S11');
select is((select nro_movil from app.vehiculo where id = pg_temp.v('r')), 'S11', 'se guarda en una sola forma');
select isnt(pg_temp.err(format($$select public.guardar_vehiculo(%L, null, null, 'radio_movil', p_nro_movil => 'S 11')$$, pg_temp.v('s'))), 'ok', 'único entre los activos');
select is(pg_temp.err(format($$select public.guardar_vehiculo(%L, null, null, 'radio_movil', p_nro_movil => '00')$$, pg_temp.v('s'))), 'ok', 's es el móvil 00');
select is((select string_agg(q || '=' || (select string_agg(b.nro_movil, ',') from public.buscar_socios(q) b where b.coincidencia = 'movil'), ' ' order by n)
  from unnest(array['00', 's11', 'S-11', 'móvil s 11']) with ordinality t (q, n)), '00=00 s11=S11 S-11=S11 móvil s 11=S11', 'se busca por el móvil');
select is((select distinct x.kardex from (select public.kardex_vehiculo(pg_temp.v('r'), 2027) -> 'vehiculo' ->> 'movil' as kardex) x), 'S11', 'sale en el kardex');

-- ============================================================ frecuencias: cuáles debe y cuáles pagó
select is(pg_temp.err(format($$select public.cobrar_frecuencias(%L, %L, array[%L, %L, %L]::date[], 150)$$,
  pg_temp.k(10), pg_temp.v('r'), pg_temp.lun(1), pg_temp.lun(2), pg_temp.lun(3))), 'ok', 'r paga las semanas 1 a 3');
create function pg_temp.rep(p_veh text, p_desde date default null, p_hasta date default null) returns jsonb language sql as $$
  select x from jsonb_array_elements(public.frecuencias_reporte(p_desde, p_hasta) -> 'vehiculos') x where x ->> 'vehiculo_id' = pg_temp.v(p_veh)::text $$;
create function pg_temp.debe(p jsonb) returns text language sql as $$
  select string_agg(coalesce(x ->> 'gestion', '') || '/' || coalesce(x ->> 'semana', 'año'), ' ' order by n) from jsonb_array_elements(p -> 'debe') with ordinality t (x, n) $$;
select is(pg_temp.debe(pg_temp.rep('r', pg_temp.lun(4), pg_temp.lun(6))), '2027/4 2027/5 2027/6', 'las que debe entre dos fechas');
select is((pg_temp.rep('r') -> 'pagadas' -> 0 ->> 'semanas') || ' ' || ((pg_temp.rep('r') -> 'pagadas' -> 0 ->> 'recibo') like 'FR %')::text || ' ' || (pg_temp.rep('r') -> 'pagadas' -> 0 ->> 'fecha'),
  '[1, 2, 3] true 2027-06-10', 'las que pagó, con su recibo y la fecha del cobro');
select is(pg_temp.rep('r', '2027-06-10', '2027-06-10') -> 'pagadas' -> 0 ->> 'semanas', '[1, 2, 3]', 'lo pagado se filtra por la fecha del cobro, no por la semana');
select is(pg_temp.rep('r', pg_temp.lun(2), pg_temp.lun(2)) ->> 'debe', '[]', 'en ese rango no debe');
select is(pg_temp.rep('r') ->> 'movil', 'S11', 'con su móvil');

-- q debe dos semanas de 2026: las paga y, al repetir una, el rechazo también dice «ya pagada»
select pg_temp.veh('q', 'radio_movil', '2005RAD', 52, 50);
select pg_temp.adm();
select is(pg_temp.err(format('select public.cobrar_frecuencias(%L, %L, array[%L, %L]::date[], 80)', pg_temp.k(30), pg_temp.v('q'), pg_temp.lun(51, 2026), pg_temp.lun(52, 2026))),
  'ok', 'q paga las dos que debe de 2026');
select matches(pg_temp.err(format('select public.cobrar_frecuencias(%L, %L, array[%L]::date[], 40)', pg_temp.k(31), pg_temp.v('q'), pg_temp.lun(52, 2026))),
  'no se debe \(ya pagada, anterior a su alta', 'repetir una pagada de la gestión pasada lo dice');
select is(pg_temp.debe(pg_temp.rep('v')), '2026/año 2027/año', 'la volqueta debe años');
select is(pg_temp.rep('a'), null, 'la hoja de ruta no paga frecuencias');
select is(public.frecuencias_reporte() ->> 'hasta', '2027-06-10', 'sin «hasta», hoy');
select matches(pg_temp.err($$select public.frecuencias_reporte('2027-02-01', '2027-01-01')$$), '^P0001: la fecha inicial es posterior', 'fechas al revés no');
select pg_temp.aux();
select lives_ok($$select public.frecuencias_reporte()$$, 'AUX la ve');
select pg_temp.sec();
select matches(pg_temp.err($$select public.frecuencias_reporte()$$), '^42501: ', 'SEC no');

-- ============================================================ el recibo de un radiomóvil lleva su móvil
select pg_temp.adm();
select is((select string_agg(distinct x ->> 'movil', ',') from jsonb_array_elements(public.imprimir_recibos(array(select id from app.operacion where grupo_id = pg_temp.k(10)))) x), 'S11',
  'en el recibo impreso');

-- ============================================================ cambio de modalidad: lo condonado no toca las frecuencias
select pg_temp.veh('h', 'hoja_ruta', '1003AAA', 52, 52), pg_temp.veh('p', 'radio_movil', '2003RAD', 52, 52);
select set_config('test.hoy', '2027-12-20', true); -- semana 52 de 2027
select pg_temp.adm();
select is(pg_temp.err(format('select public.cobrar_frecuencias(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 50) n), 2500)', pg_temp.k(20), pg_temp.v('p'))),
  'ok', 'p paga 50 semanas de 2027 como radiomóvil');
select is(pg_temp.err(format('select public.cobrar_hojas(%L, %L, array(select pg_temp.lun(n) from generate_series(1, 47) n), null, 4230, 47)', pg_temp.k(21), pg_temp.v('h'))),
  'ok', 'h compra 47 hojas de 2027');
select set_config('test.hoy', '2028-01-10', true);
update app.vehiculo set modalidad = 'hoja_ruta' where id = pg_temp.v('p');
select pg_temp.con();
select matches(pg_temp.cond('p', 51), '^P0001: a este vehículo se le cambió la modalidad desde que empezó la gestión 2027', 'tras pagar frecuencias y volver a hoja no se condona');
-- aunque la condonación ya estuviera escrita, no baja lo que falta de la frecuencia
insert into app.hoja_condonada (org_id, vehiculo_id, gestion, semana, motivo) select pg_temp.org(), pg_temp.v('p'), 2027, n, 'de antes' from generate_series(51, 52) n;
select is(pg_temp.falta('p', 2027), 'revisar 2', 'las dos frecuencias no se perdonan');
update app.vehiculo set modalidad = 'radio_movil' where id = pg_temp.v('h');
select is(pg_temp.falta('h', 2027), 'revisar 5', 'h como radiomóvil: la gestión queda por revisar');
select is(pg_temp.rep('h') ->> 'revisar', '[{"estado": "revisar", "gestion": 2027}]', 'y el reporte de frecuencias lo dice');
update app.vehiculo set modalidad = 'hoja_ruta' where id = pg_temp.v('h');
select matches(pg_temp.cond('h', 48), '^P0001: a este vehículo se le cambió la modalidad desde que empezó la gestión 2027', 'ida y vuelta de modalidad: ya no se condona (236)');
insert into app.hoja_condonada (org_id, vehiculo_id, gestion, semana, motivo) values (pg_temp.org(), pg_temp.v('h'), 2027, 48, 'de antes');
update app.vehiculo set modalidad = 'radio_movil' where id = pg_temp.v('h');
select is(pg_temp.falta('h', 2027), 'al_dia 0', 'como radiomóvil, la condonada sigue contando para la gestión de hoja de ruta');
select is(pg_temp.rep('h') ->> 'revisar', '[]', 'y ya no está por revisar');

-- ============================================================ una gestión pasada completa no tiene nada que condonar
select matches(pg_temp.cond('b', 10, true, 'x', 2026), '^P0001: a este vehículo se le cambió la modalidad desde que empezó la gestión 2026', 'b cambió de modalidad y volvió');
select matches(pg_temp.cond('a', 41, true, 'x', 2026), '^P0001: a la gestión 2026 de este vehículo no le falta', 'a ya la completó con la condonada');

-- ============================================================ registrado tarde: después del sistema anterior no hay «sin datos»
select pg_temp.adm();
insert into ids select 'n', public.registrar_vehiculo('N', 'hoja_ruta', null, '1004AAA', pg_temp.v('socio'), date '2020-01-01');
insert into ids select 'm', public.registrar_vehiculo('M', 'radio_movil', null, '2004RAD', pg_temp.v('socio'), date '2027-07-05');
update app.vehiculo set created_at = '2028-01-05' where id in (pg_temp.v('n'), pg_temp.v('m'));
select is(pg_temp.falta('n', 2026), 'sin_datos 0', 'hasta 2026 se cargan los datos');
select is(pg_temp.falta('n', 2027), 'falta 52', 'desde 2027 cuenta como 0 compradas');
select is((select min(semana) || ' ' || max(semana) from app.frecuencias_atrasadas(pg_temp.org(), pg_temp.v('m'), app.hoy(pg_temp.org())) where gestion = 2027),
  '28 52', 'a una frecuencia no se le exigen semanas anteriores a su alta');
select pg_temp.con();
select is(pg_temp.cond('n', 5), 'ok', 'y en hoja de ruta se puede condonar');

select * from finish();
rollback;
