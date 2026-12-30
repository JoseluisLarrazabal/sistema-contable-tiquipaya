-- AUD-02: bitácora para quien audita (public.actividad, actividad_resumen y actividad_opciones). Las tres saltan la RLS (security definer):
-- aquí se prueba cada fuente, cada filtro, los roles, otra organización, el día de Bolivia, la paginación con la misma hora, que lo oculto no salga
-- ni por la búsqueda ni por el resumen, y que los totales sean los de «Cajas y arqueo».
begin;
select plan(75);

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('nadie', 'a0000000-0000-0000-0000-0000000000ff'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol, nombre)
select case when rol = 'ADM-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol,
       case rol when 'CON' then 'Contadora Ficticia' end
from quien where rol <> 'nadie';

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.hoy() returns date language sql security definer as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
-- Las filas de hoy de una consulta; las claves de una respuesta.
create function pg_temp.filas(p_tipo text default null, p_texto text default null, p_usuario uuid default null) returns setof jsonb language sql as $$
  select f from jsonb_array_elements(public.actividad(pg_temp.hoy(), pg_temp.hoy(), p_usuario, p_tipo, p_texto, null, 1000) -> 'filas') f $$;
create function pg_temp.n(p_tipo text default null, p_texto text default null, p_usuario uuid default null) returns int language sql as $$
  select count(*)::int from pg_temp.filas(p_tipo, p_texto, p_usuario) $$;

select pg_temp.como('ADM');
select public.abrir_gestion(y) from generate_series(extract(year from pg_temp.hoy())::int - 1, extract(year from pg_temp.hoy())::int + 1) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2020-01-01', (select id from quien where rol = 'ADM'));
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja ingresos', 'deudora', 'activo', true), ('12', 'Caja ahorro', 'deudora', 'activo', true), ('13', 'Caja chica', 'deudora', 'activo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false), ('31', 'Capital', 'acreedora', 'patrimonio', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', true),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Gasto', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['IN', 'EG', 'TR']) s;
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '11');
select public.guardar_caja('CHI', 'Caja chica', 'ingresos', 'BOB', '13');
select public.guardar_concepto('LIBRE', 'Cuota de prueba', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('CAMBIO', 'Entre cajas', 'traspaso', 'TR', null, false, true);
select public.guardar_regla('LIBRE', 'entrada', null, '2020-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('EGR', 'salida', null, '2020-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Peñaranda Ficticio', '1234567', 'natural');
insert into ids select 'veh', public.registrar_vehiculo('V-77', 'hoja_ruta', null, '4821KTR', pg_temp.v('juan'), pg_temp.hoy() - 30);

-- El dinero: un cobro de cada usuario, un egreso con beneficiario, un cobro anulado.
select pg_temp.como('CON');
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'k-con', 'sentido', 'entrada', 'caja', 'ING', 'persona_id', pg_temp.v('juan'), 'vehiculo_id', pg_temp.v('veh'),
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 90))), true);
select pg_temp.como('ADM');
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'k-adm', 'sentido', 'entrada', 'caja', 'ING',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'LIBRE', 'importe', 40))), true);
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'k-eg', 'sentido', 'salida', 'caja', 'ING',
  'lineas', jsonb_build_array(jsonb_build_object('concepto', 'EGR', 'importe', 10))), true);
insert into app.operacion_detalle (org_id, operacion_id, beneficiario, glosa, respaldo)
select org_id, id, 'Ferretería Ficticia', 'compra', 'factura' from app.operacion where idempotency_key = 'k-eg';
select pg_temp.flush();
insert into ids select k.k, o.id from (values ('con', 'k-con'), ('adm', 'k-adm'), ('eg', 'k-eg')) k (k, c) join app.operacion o on o.idempotency_key = k.c;
select pg_temp.como('CON');
select public.anular_recibos(array[pg_temp.v('adm')], 'Cobrado por error');
select pg_temp.flush();

-- Un traspaso entre cajas y un cobro del talonario fechado ayer, por SQL directo (sin asiento).
create function pg_temp.ins(p_k text, p_fecha date, p_total numeric, p_concepto text, p_serie text, p_dest text default null, p_talonario boolean default false) returns void language plpgsql as $$
declare v uuid;
begin
  insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, serie, numero, contingencia, numero_externo)
  select k.org_id, p_fecha, case when p_dest is null then 'entrada' else 'salida' end, k.id, d.id, 'BOB', p_total, case when p_dest is not null then p_total end, p_serie, 900, p_talonario,
         case when p_talonario then 'T-1' end
  from app.caja k left join app.caja d on d.org_id = k.org_id and d.codigo = p_dest
  where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = 'ING' returning id into v;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, importe)
  select c.org_id, v, 1, c.id, p_total from app.concepto c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and c.codigo = p_concepto;
  perform pg_temp.flush();
  insert into ids values (p_k, v);
end $$;
select pg_temp.ins('tr', pg_temp.hoy(), 15, 'CAMBIO', 'TR', 'CHI');
select pg_temp.ins('ayer', pg_temp.hoy() - 1, 25, 'LIBRE', 'IN', null, true);

-- Asientos sin operación: uno que queda y otro anulado.
select pg_temp.como('CON');
insert into ids select 'manual', (public.registrar_asiento_manual('m1', jsonb_build_object('fecha', pg_temp.hoy(), 'glosa', 'Ajuste que queda', 'respaldo', 'Acta ficticia',
  'lineas', '[{"cuenta":"31","debe":5},{"cuenta":"31","haber":5}]'::jsonb)) ->> 'asiento_id')::uuid;
insert into ids select 'manual2', (public.registrar_asiento_manual('m2', jsonb_build_object('fecha', pg_temp.hoy(), 'glosa', 'Ajuste equivocado', 'respaldo', 'Acta ficticia',
  'lineas', '[{"cuenta":"31","debe":7},{"cuenta":"31","haber":7}]'::jsonb)) ->> 'asiento_id')::uuid;
select public.anular_asiento_manual(pg_temp.v('manual2'), 'Estaba equivocado');
select pg_temp.flush();
-- Original y copia del mismo recibo.
select public.imprimir_recibos(array[pg_temp.v('con')]);
select public.imprimir_recibos(array[pg_temp.v('con')]);

-- Cambios de datos puestos a mano: lo oculto, una eliminación y el borde del día.
insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, antes, despues)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'usuario_rol', gen_random_uuid()::text, 'INSERT', (select id from quien where rol = 'ADM'), 'ADM', null, '{"nombre": "SecretoRol"}'),
       ('aaaaaaaa-0000-0000-0000-000000000001', 'planilla', gen_random_uuid()::text, 'INSERT', (select id from quien where rol = 'ADM'), 'ADM', null, '{"clase": "SecretoPlanilla"}'),
       ('aaaaaaaa-0000-0000-0000-000000000001', 'persona', pg_temp.v('juan')::text, 'UPDATE', (select id from quien where rol = 'CON'), 'CON',
        '{"fecha_nacimiento": "1971-02-03"}', '{"fecha_nacimiento": "1972-04-05"}'),
       ('aaaaaaaa-0000-0000-0000-000000000001', 'linea', gen_random_uuid()::text, 'DELETE', (select id from quien where rol = 'ADM'), 'ADM',
        '{"nombre": "Línea borrada", "huella": "SecretoHuella", "clave": "SecretoClave", "detalle": {"x": "SecretoAnidado"}, "nota": "dice \"entre comillas\""}', null);
insert into app.audit_log (org_id, tabla, registro_id, accion, actor, rol, antes, despues, created_at)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'linea', 'noche', 'UPDATE', (select id from quien where rol = 'CON'), 'CON', '{"nombre": "a"}', '{"nombre": "b"}', '2024-03-10 03:59:59.999999+00'),
       ('aaaaaaaa-0000-0000-0000-000000000001', 'linea', 'alba', 'UPDATE', (select id from quien where rol = 'CON'), 'CON', '{"nombre": "b"}', '{"nombre": "c"}', '2024-03-10 04:00:00+00');

-- ============================================================ acceso
select ok((select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')) from unnest(array[
  'public.actividad(date,date,uuid,text,text,text,int)', 'public.actividad_resumen(date,date,uuid,text,text)', 'public.actividad_opciones()']) f), 'las tres consultas: solo authenticated');
select is_empty($$select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'app'::regnamespace and (p.proname like 'actividad%' or p.proname = 'bitacora_campos_ocultos')
  and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))$$, 'las ayudas internas no las ejecuta nadie de fuera');
grant execute on all functions in schema pg_temp to authenticated;
create function pg_temp.con_rol(p_rol text, p_sql text) returns text language plpgsql as $$
begin perform pg_temp.como(p_rol); return pg_temp.err(p_sql); end $$;
select matches(pg_temp.con_rol(r, q), '^42501: ', r || ' no consulta: ' || q)
from unnest(array['AUX', 'SEC', 'nadie']) r cross join unnest(array['select public.actividad()', 'select public.actividad_resumen()', 'select public.actividad_opciones()']) q;
select is(pg_temp.con_rol(r, 'select public.actividad(), public.actividad_resumen(), public.actividad_opciones()'), 'ok', r || ' consulta') from unnest(array['ADM', 'CON', 'VEN', 'FIS']) r;

-- ============================================================ otra organización
select pg_temp.como('ADM-B');
select is_empty($$select 1 from pg_temp.filas() f where f ->> 'tipo' <> 'cambio' or f ->> 'usuario' like '%@test.local' and f ->> 'usuario' <> 'adm-b@test.local' or f::text like '%Ficti%'$$,
  'el ADM de otra organización no ve nada de la A');
select is((public.actividad_resumen() ->> 'total')::int, pg_temp.n(), 'ni la cuenta');
select is(public.actividad_opciones() -> 'personas', '[]'::jsonb, 'ni sus personas');

-- ============================================================ cada fuente
select pg_temp.como('ADM');
set local role authenticated;
select is((select count(*)::int from pg_temp.filas('dinero')), 5, 'dinero: tres cobros (uno anulado), el egreso y el traspaso');
select results_eq($$select f ->> 'que', (f ->> 'importe')::numeric from pg_temp.filas('dinero') f order by 1, 2$$,
  $$values ('cobro', 25.00), ('cobro', 40.00), ('cobro', 90.00), ('egreso', 10.00), ('traspaso', 15.00)$$, 'qué fue y por cuánto');
select is((select count(*)::int from pg_temp.filas('dinero') f where (f ->> 'anulado')::boolean), 1, 'el cobro anulado queda marcado');
select is((select f ->> 'persona' || '|' || (f ->> 'placa') || '|' || (f ->> 'caja') || '|' || (f ->> 'usuario') from pg_temp.filas('dinero') f where (f ->> 'importe')::numeric = 90),
  'Juan Peñaranda Ficticio|4821KTR|Caja ingresos|Contadora Ficticia', 'persona, placa, caja y quién (su nombre para firmar)');
select matches((select f ->> 'recibo' from pg_temp.filas('dinero') f where (f ->> 'importe')::numeric = 90), '^IN-\d{4}-000001$', 'el recibo como sale impreso');
select ok((select f ->> 'asiento_id' is not null from pg_temp.filas('dinero') f where (f ->> 'importe')::numeric = 90), 'con el asiento para el enlace');
select is((select f ->> 'usuario' from pg_temp.filas('dinero') f where (f ->> 'importe')::numeric = 10), 'adm@test.local', 'sin nombre, el correo');
select is((select (f ->> 'talonario') || '|' || (f ->> 'fecha_contable') from pg_temp.filas('dinero') f where (f ->> 'importe')::numeric = 25),
  'true|' || (pg_temp.hoy() - 1), 'del talonario y con su otra fecha contable');
select results_eq($$select f ->> 'que', (f ->> 'importe')::numeric, f ->> 'motivo' from pg_temp.filas('anulaciones') f order by 1$$,
  $$values ('asiento', 7.00, null), ('cobro', 40.00, 'Cobrado por error')$$, 'las dos anulaciones: de un recibo (con su motivo) y de un asiento');
select matches((select f ->> 'concepto' from pg_temp.filas('anulaciones') f where f ->> 'que' = 'asiento'), 'Estaba equivocado', 'la del asiento dice por qué en su glosa');
select is((select count(*)::int from pg_temp.filas('asientos')), 2, 'asientos sin operación: los dos manuales (su anulación va aparte; los de recibos no se repiten)');
select results_eq($$select f ->> 'que', (f ->> 'copia')::boolean from pg_temp.filas('impresiones') f order by 2$$,
  $$values ('recibo', false), ('recibo', true)$$, 'la primera impresión y la copia');
select is((select count(*)::int from pg_temp.filas() f where f ->> 'tipo' = 'cambio'),
  (select count(*)::int from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and created_at >= pg_temp.hoy()::timestamp at time zone 'America/La_Paz'),
  'los cambios de datos de hoy, todos (ADM)');
select is(pg_temp.n(), 5 + 2 + 2 + 2 + (select count(*)::int from pg_temp.filas() f where f ->> 'tipo' = 'cambio'), 'sin filtro, las cinco fuentes juntas');

-- ============================================================ cada filtro
select results_eq($$select f ->> 'accion', f ->> 'objeto' from pg_temp.filas('eliminados') f$$, $$values ('Eliminó', 'Línea de transporte')$$, 'eliminados');
select is_empty($$select 1 from pg_temp.filas('m:Socios y vehículos') f where f ->> 'modulo' is distinct from 'Socios y vehículos'$$, 'un módulo: solo sus cambios');
select ok(pg_temp.n('m:Socios y vehículos') > 3, 'y los tiene');
select matches(pg_temp.err($$select public.actividad(p_tipo => 'm:Inventado')$$), '^P0001: tipo de actividad desconocido', 'módulo desconocido');
select matches(pg_temp.err($$select public.actividad_resumen(p_tipo => 'otro')$$), '^P0001: tipo de actividad desconocido', 'tipo desconocido, también en el resumen');
select is_empty($$select 1 from pg_temp.filas(p_usuario => (select id from quien where rol = 'CON')) f where f ->> 'usuario' is distinct from 'Contadora Ficticia'$$, 'por persona: solo lo suyo');
select is(pg_temp.n('dinero', p_usuario => (select id from quien where rol = 'CON')), 3, 'el CON: su cobro, el traspaso y el del talonario');

-- ============================================================ búsqueda
select is(pg_temp.n('dinero', '4821 ktr'), 1, 'placa con espacio y en minúsculas');
select is(pg_temp.n('dinero', 'penaranda'), 1, 'nombre sin eñe ni tildes');
select is(pg_temp.n('dinero', '1234567'), 1, 'documento');
select is(pg_temp.n('dinero', 'V-77'), 1, 'código del vehículo');
select is(pg_temp.n('impresiones', 'S-001'), 2, 'las impresiones de lo suyo, por su código');
select ok(pg_temp.n('m:Socios y vehículos', 'Juan Peñaranda') >= 3, 'y los cambios de datos que lo nombran (persona, vehículo, titular)');
select is((select count(*)::int from pg_temp.filas(p_texto => (select f ->> 'recibo' from pg_temp.filas('dinero') f where (f ->> 'importe')::numeric = 90)) f
  where f ->> 'tipo' in ('dinero', 'impresion')), 3, 'número de recibo como sale impreso: el cobro y sus dos impresiones');
select is(pg_temp.n('anulaciones', 'IN 2'), 1, 'la anulación se encuentra por el recibo anulado, escrito corto');
select is(pg_temp.n('dinero', 'ferretería'), 1, 'beneficiario de un egreso');
select is(pg_temp.n('eliminados', 'entre comillas'), 1, 'un valor de los datos eliminados');
select is(pg_temp.n('eliminados', '"entre'), 1, 'también con comillas');
select is(pg_temp.n(p_texto => '%%%'), 0, 'los comodines se buscan tal cual');
select is(pg_temp.n(p_texto => 'nombre'), 0, 'se busca en los valores, no en los nombres de los campos');
select matches(pg_temp.err($$select public.actividad(p_texto => ' ab ')$$), '^P0001: escribe de 3 a 80', 'menos de 3 letras');
select matches(pg_temp.err($$select public.actividad_resumen(p_texto => repeat('a', 81))$$), '^P0001: escribe de 3 a 80', 'más de 80');

-- ============================================================ lo oculto no se delata
select is_empty($$select t from unnest(array['SecretoHuella', 'SecretoClave', 'SecretoAnidado']) t where pg_temp.n(p_texto => t) <> 0$$, 'ni ADM busca en lo que no se muestra');
select is((select sum(pg_temp.n(p_texto => t))::int from unnest(array['SecretoRol', 'SecretoPlanilla', '1972-04-05']) t), 3, 'ADM sí encuentra roles, planillas y la fecha de nacimiento');
select pg_temp.como('FIS');
select is_empty($$select t from unnest(array['SecretoRol', 'SecretoPlanilla', '1972-04-05', '1971-02-03']) t
  where pg_temp.n(p_texto => t) <> 0 or (public.actividad_resumen(p_texto => t) ->> 'total')::int <> 0 or (public.actividad(p_texto => t, p_limite => 1) ->> 'hay_mas')::boolean$$,
  'FIS no los delata: ni filas, ni cuenta, ni «hay más»');
select is((select f -> 'cambios' from pg_temp.filas('m:Socios y vehículos') f where f ->> 'accion' = 'Modificó' and f ->> 'objeto' = 'Persona' limit 1), '[]'::jsonb,
  'y la fecha de nacimiento sigue sin mostrarse');
select is(public.actividad_opciones() -> 'oculto', '["usuarios y roles", "trabajadores y planillas", "fechas de nacimiento"]'::jsonb, 'FIS sabe qué se le oculta');
select ok(not (public.actividad_opciones() -> 'modulos') ? 'Inventado' and (public.actividad_opciones() -> 'modulos') ? 'Socios y vehículos', 'módulos con algo que ver');
select pg_temp.como('CON');
select is(pg_temp.n(p_texto => '1972-04-05'), 1, 'CON sí ve la fecha de nacimiento');
select is(public.actividad_opciones() -> 'oculto', '["usuarios y roles"]'::jsonb, 'CON: solo usuarios y roles');
select pg_temp.como('ADM');
select is(public.actividad_opciones() -> 'oculto', '[]'::jsonb, 'ADM: nada');
select is((select jsonb_agg(p ->> 'correo' order by p ->> 'correo') from jsonb_array_elements(public.actividad_opciones() -> 'personas') p),
  '["adm@test.local", "con@test.local"]'::jsonb, 'las personas que hicieron algo');
select is(public.actividad_opciones() ->> 'primera', '2024-03-09', 'la fecha del primer registro, en hora de Bolivia');

-- ============================================================ el día de Bolivia
select results_eq($$select f ->> 'fecha', f ->> 'hora' from jsonb_array_elements(public.actividad('2024-03-09', '2024-03-09') -> 'filas') f$$,
  $$values ('2024-03-09', '23:59:59')$$, 'las 03:59 UTC del 10 son del 9 en Bolivia; las 04:00, ya no');

-- ============================================================ paginación: casi todo tiene la misma hora (una sola transacción)
create temp table paginas (n int, clave text);
do $$
declare
  v jsonb;
  v_c text;
  v_n int := 0;
begin
  loop
    v := public.actividad(null, null, null, null, null, v_c, 1 + v_n % 3);
    insert into paginas select v_n * 1000 + o, f ->> 'clave' from jsonb_array_elements(v -> 'filas') with ordinality x (f, o);
    v_c := v ->> 'siguiente';
    exit when v_c is null or v_n > 500;
    v_n := v_n + 1;
  end loop;
end $$;
select results_eq($$select clave from paginas order by n$$,
  $$select f ->> 'clave' from jsonb_array_elements(public.actividad(p_limite => 1000) -> 'filas') with ordinality x (f, o) order by o$$,
  'de a una, dos o tres filas salen todas, en el mismo orden, sin repetir ni perder');
select is((select count(*)::int from paginas), (public.actividad_resumen() ->> 'total')::int, 'tantas como cuenta el resumen');
select is(public.actividad(p_limite => 1000) ->> 'hay_mas', 'false', 'la última dice que no hay más');
select is_empty($$select c from unnest(array['abc', '1.7.1', '1.6.x', '1.3.12', '999999999999999999999.6.1', '1.3.00000000-0000-0000-0000-00000000000g']) c
  where pg_temp.err(format('select public.actividad(p_cursor => %L)', c)) !~ '^P0001: El enlace'$$, 'un cursor mal escrito da un error claro');
select matches(pg_temp.err($$select public.actividad(p_limite => 1001)$$), '^P0001: pide entre 1 y 1000', 'límite fuera de rango');
select matches(pg_temp.err($$select public.actividad_resumen('2024-03-10', '2024-03-09')$$), '^P0001: la fecha inicial', 'rango al revés');

-- ============================================================ totales: los de «Cajas y arqueo»
select is(public.actividad_resumen(pg_temp.hoy(), pg_temp.hoy()) -> 'monedas',
  '[{"moneda": "BOB", "entro": 115.00, "salio": 10.00, "anulado": 40.00, "traspasado": 15.00}]'::jsonb,
  'entró (sin lo anulado), salió, anulado y traspasado aparte');
-- caja_diaria suma el traspaso como salida de una caja y entrada de otra; el cobro del talonario está fechado ayer.
select is((select (sum(c.entradas) - 15)::text || '|' || (sum(c.salidas) - 15) from public.caja_diaria(pg_temp.hoy(), pg_temp.hoy() - 1) c), '115.00|10.00',
  'iguales a los de «Cajas y arqueo» sin contar el traspaso');
select is((public.actividad_resumen(pg_temp.hoy(), pg_temp.hoy()) ->> 'otra_fecha')::int, 1, 'un movimiento lleva otra fecha contable');

select * from finish();
rollback;
