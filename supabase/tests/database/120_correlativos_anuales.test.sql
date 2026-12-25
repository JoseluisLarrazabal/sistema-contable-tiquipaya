-- NUM-01 / RF-02.03: los correlativos empiezan en 1 cada 1 de enero; la identidad de un comprobante es serie + año + número.
-- Las fechas salen de app.hoy(): «Y» es el año en curso y «Y-1» el anterior, así la prueba no depende del día en que corre.
begin;
select plan(73);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
select pg_temp.adm();

create function pg_temp.hoy() returns date language sql as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
create function pg_temp.y() returns int language sql as $$ select extract(year from pg_temp.hoy())::int $$;
create function pg_temp.dic() returns date language sql as $$ select make_date(pg_temp.y() - 1, 12, 31) $$; -- 31-dic de Y-1

select public.abrir_gestion(pg_temp.y() - 1);
select public.abrir_gestion(pg_temp.y());
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', make_date(pg_temp.y() - 1, 1, 1), 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Hojas', 'acreedora', 'ingreso', true), ('42', 'Otros', 'acreedora', 'ingreso', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'MV']) s;
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '11');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_libre', 'HR', null, false, true);
select public.guardar_regla('HOJA', 'entrada', null, make_date(pg_temp.y() - 1, 1, 1),
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');

create temp table k (k text primary key, id uuid not null);
create function pg_temp.id(p text) returns uuid language sql as $$ select id from k where k = p $$;
create function pg_temp.vender(p_k text, p_fecha date) returns void language sql as $$
  insert into k select p_k, app.registrar_operacion(jsonb_build_object('idempotency_key', p_k, 'sentido', 'entrada', 'caja', 'ING',
    'fecha', p_fecha, 'lineas', '[{"concepto":"HOJA","importe":90}]'::jsonb)) $$;
create function pg_temp.asentar(p_fecha date) returns bigint language plpgsql as $$
declare v uuid;
begin
  v := app.crear_asiento(p_fecha, 'ajuste', 'manual', '[{"cuenta":"42","debe":1},{"cuenta":"41","haber":1}]');
  return (select numero from app.asiento where id = v);
end $$;
create function pg_temp.num(p text) returns bigint language sql as $$ select numero from app.operacion where id = pg_temp.id(p) $$;
create function pg_temp.as_de(p text) returns bigint language sql as $$ select numero from app.asiento where operacion_id = pg_temp.id(p) $$;
-- Contador de una serie como «año:último»; el archivado, igual, por año.
create function pg_temp.serie(p text) returns text language sql as $$
  select anio || ':' || ultimo from app.serie where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
create function pg_temp.pasados(p text) returns text language sql as $$
  select coalesce(string_agg(anio || ':' || ultimo, ',' order by anio), '') from app.serie_anio where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = p $$;
create function pg_temp.auditadas(p_tabla text, p_accion text) returns int language sql as $$
  select count(*)::int from app.audit_log where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and tabla = p_tabla and accion = p_accion $$;

-- ============================================================ fin de año e inicio del siguiente
select pg_temp.vender('d1', pg_temp.dic());
select pg_temp.vender('d2', pg_temp.dic());
select is(pg_temp.num('d1') || ',' || pg_temp.num('d2'), '1,2', 'diciembre de Y-1: HR 1 y 2');
select is(pg_temp.serie('HR'), (pg_temp.y() - 1) || ':2', 'una serie sin números toma el año de su primer documento');
select is(pg_temp.serie('AS'), (pg_temp.y() - 1) || ':2', 'y la serie AS nace en el año de su primer asiento');

create temp table au as select pg_temp.auditadas('serie', 'UPDATE') as serie, pg_temp.auditadas('serie_anio', 'INSERT') as anio;
select pg_temp.vender('e1', pg_temp.hoy());
select is(pg_temp.num('e1'), 1::bigint, 'el primer recibo de Y vuelve a ser el 1');
select is(pg_temp.as_de('e1'), 1::bigint, 'y el primer asiento de Y también');
select is(pg_temp.serie('HR'), pg_temp.y() || ':1', 'app.serie pasa a Y');
select is(pg_temp.pasados('HR'), (pg_temp.y() - 1) || ':2', 'y el contador de Y-1 queda archivado');
select is(pg_temp.auditadas('serie', 'UPDATE') - (select serie from au), 0, 'el cambio de año no audita app.serie');
select is(pg_temp.auditadas('serie_anio', 'INSERT') - (select anio from au), 2, 'deja una fila por serie: el contador archivado (HR y AS)');

-- ============================================================ documento de diciembre hecho en enero
select pg_temp.vender('d3', pg_temp.dic());
select is(pg_temp.num('d3'), 3::bigint, 'un recibo fechado en Y-1 sigue la numeración de Y-1');
select is(pg_temp.as_de('d3'), 3::bigint, 'su asiento también');
select is(pg_temp.asentar(pg_temp.dic()), 4::bigint, 'un asiento de diciembre hecho después sigue la de Y-1');
select is(pg_temp.asentar(pg_temp.hoy()), 2::bigint, 'y el de hoy sigue la de Y, sin huecos');
select is(pg_temp.serie('HR') || ' ' || pg_temp.pasados('HR'), pg_temp.y() || ':1 ' || (pg_temp.y() - 1) || ':3', 'cada año con su contador');
select is((select count(*)::int from app.audit_log where tabla = 'serie_anio' and accion = 'UPDATE'), 0, 'el avance de un año pasado no se audita');

-- ============================================================ anulación en enero de un recibo de diciembre
insert into k select 'x1', app.anular_operacion(pg_temp.id('d1'), pg_temp.hoy(), 'error');
select is(pg_temp.num('x1'), 2::bigint, 'la anulación lleva número de Y, el año de SU fecha');
select is(pg_temp.num('d1'), 1::bigint, 'el original conserva el suyo');
select is((select glosa from app.asiento where operacion_id = pg_temp.id('x1')),
  'Anulación de HR-' || (pg_temp.y() - 1) || '-000001: error', 'la glosa dice de qué año es el recibo anulado');
select is((select anula from public.movimientos_caja((select id from app.caja where codigo = 'ING' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001')) where operacion_id = pg_temp.id('x1')),
  'HR 000001 (' || (pg_temp.y() - 1) || ')', 'movimientos de caja: «anula» con año');
select is(jsonb_path_query_first(public.libro_diario(pg_temp.hoy(), pg_temp.hoy()), '$.asientos[*].revierte ? (@ != null)') #>> '{}',
  '1 de ' || (pg_temp.y() - 1), 'libro diario: «anula el asiento 1 de Y-1»');
select is(app.bitacora_nombre('aaaaaaaa-0000-0000-0000-000000000001', 'operacion_id', pg_temp.id('d1')::text),
  'HR 000001 (' || (pg_temp.y() - 1) || ')', 'bitácora: el recibo con su año');
select is(jsonb_path_query_first(public.libro_diario(pg_temp.dic(), pg_temp.dic()), '$.asientos[*].revertido_por ? (@ != null)') #>> '{}',
  (select numero || ' de ' || pg_temp.y() from app.asiento where operacion_id = pg_temp.id('x1')), 'libro diario: «revertido por el asiento N de Y»');
select is(jsonb_path_query_first(public.libro_mayor((select id from app.cuenta where codigo = '41' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), pg_temp.hoy(), pg_temp.hoy()),
    '$.movimientos[*].revierte ? (@ != null)') #>> '{}', '1 de ' || (pg_temp.y() - 1), 'libro mayor: «anula el asiento 1 de Y-1»');
select is(app.recibo_ref('HR', 7, pg_temp.hoy(), pg_temp.hoy()), 'HR 000007', 'del mismo año no se agrega el año');

-- ============================================================ unicidad: serie + año + número
create function pg_temp.copia(p_fecha date, p_numero bigint) returns void language sql as $$
  insert into app.operacion (org_id, fecha, sentido, caja_id, moneda, total, serie, numero)
  select org_id, p_fecha, sentido, caja_id, moneda, total, serie, p_numero from app.operacion where id = pg_temp.id('e1') $$;
select throws_matching($$select pg_temp.copia(pg_temp.hoy(), 1)$$, 'operacion_numero_unico', 'mismo año y número: no');
select throws_matching($$select pg_temp.copia(pg_temp.dic(), 1)$$, 'operacion_numero_unico', 'tampoco en un año pasado');
select lives_ok($$select pg_temp.copia(pg_temp.hoy(), 3)$$, 'HR 3 de Y convive con HR 3 de Y-1');
select throws_matching($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', 1, pg_temp.hoy(), 'ajuste', 'x')$$,
  'asiento_numero_unico', 'asiento: mismo año y número, no');
select lives_ok($$insert into app.asiento (org_id, numero, fecha, tipo, glosa) values ('aaaaaaaa-0000-0000-0000-000000000001', 4, pg_temp.hoy(), 'ajuste', 'x')$$,
  'asiento 4 de Y convive con el 4 de Y-1');

-- ============================================================ año sin uso previo
select is(app.siguiente_numero('HR', make_date(pg_temp.y() - 2, 6, 1)), 1::bigint, 'un año sin números empieza en 1');
select is(app.siguiente_numero('HR', make_date(pg_temp.y() - 2, 6, 1)), 2::bigint, 'y sigue');
select throws_ok($$select app.siguiente_numero('HR')$$, 'P0001', 'la serie HR se reinicia cada año: falta la fecha del documento', 'sin fecha no hay número');
select lives_ok($$do $t$ begin
    perform app.siguiente_numero('HR', make_date(pg_temp.y() + 5, 1, 1));
    raise exception 'deshacer' using errcode = 'P0099';
  exception when sqlstate 'P0099' then null; end $t$ $$, 'un cambio de año que se deshace');
select is(pg_temp.serie('HR') || ' ' || pg_temp.pasados('HR'), pg_temp.y() || ':2 ' || (pg_temp.y() - 2) || ':2,' || (pg_temp.y() - 1) || ':3',
  'el rollback devuelve el contador y el archivo');

-- ============================================================ CXC y CXP no se reinician
select app.obl_serie('aaaaaaaa-0000-0000-0000-000000000001', 'cobrar');
select is(app.siguiente_numero('CXC', pg_temp.dic()), 1::bigint, 'CXC 1');
select is(app.siguiente_numero('CXC', pg_temp.hoy()), 2::bigint, 'CXC sigue en el año siguiente');
select is(app.siguiente_numero('CXC'), 3::bigint, 'y no necesita fecha');
select is(pg_temp.pasados('CXC'), '', 'CXC no archiva años');
select is((select anio from public.v_series where codigo = 'CXC'), null::int, 'v_series: CXC no muestra año');

-- ============================================================ número inicial
select public.configurar_serie('IN', 'Ingresos', 18705);
select is(app.siguiente_numero('IN', make_date(pg_temp.y() + 1, 1, 2)), 1::bigint, 'fijado este año y sin usar: el año siguiente empieza en 1');
select is(app.siguiente_numero('IN', pg_temp.hoy()), 18706::bigint, 'y vale para el año en que se fijó');

-- MV fijado «el año pasado» y sin usar.
update app.serie set anio = pg_temp.y() - 1, ultimo = 500 where codigo = 'MV' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is((select anio || ':' || ultimo from public.v_series where codigo = 'MV'), pg_temp.y() || ':0', 'v_series muestra el año en curso y su último número');
select is((select detalle from public.estado_configuracion() where clave = 'serie_mv'), 'El próximo recibo será el N.º 1.', 'estado_configuracion dice el próximo real');
select public.configurar_serie('MV', 'Materiales', 7);
select is(pg_temp.serie('MV') || ' ' || pg_temp.pasados('MV'), pg_temp.y() || ':7 ' || (pg_temp.y() - 1) || ':500',
  'volver a fijarlo vale para el año en curso y conserva el del año anterior');
select is(app.siguiente_numero('MV', pg_temp.dic()), 501::bigint, 'un documento de diciembre sigue el inicial de ese año');

-- Lo mismo fijando 0 en el año nuevo (FR): no puede volver a empezar en 1 el año anterior.
select public.configurar_serie('FR', 'Frecuencias', 500);
update app.serie set anio = pg_temp.y() - 1 where codigo = 'FR' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie('FR', 'Frecuencias', 0);
select is(app.siguiente_numero('FR', pg_temp.dic()), 501::bigint, 'inicial 500 del año anterior y 0 en este: diciembre da 501');
select is(app.siguiente_numero('FR', pg_temp.hoy()), 1::bigint, 'y este año empieza en 1');

-- Primer número de una serie por un documento de un año ya pasado: queda usada.
select public.configurar_serie('NV', 'Nivelación', 5);
select is(app.siguiente_numero('NV', pg_temp.dic()), 1::bigint, 'primer uso en un año pasado');
select is((select usada from app.serie where codigo = 'NV' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), true, 'la serie queda usada');
select throws_ok($$select public.configurar_serie('NV', 'Nivelación', 0)$$, 'P0001', 'serie en uso: el correlativo no se modifica', 'y ya no se vuelve a fijar');

-- El año confirmado en el formulario.
select throws_ok($$select public.configurar_serie('TR', 'Traspasos', 9, pg_temp.y() - 1)$$, 'P0001',
  'Cambió el año mientras tenías el formulario abierto. Recarga la página y vuelve a confirmar.', 'confirmado otro año: no se guarda');
select lives_ok($$select public.configurar_serie('TR', 'Traspasos', 9, pg_temp.y())$$, 'confirmado el año en curso: se guarda');

-- Serie dada de alta «el año pasado» sin número: su primer uso no es un cambio de configuración.
select public.configurar_serie('EG', 'Egresos', 0);
update app.serie set anio = pg_temp.y() - 1 where codigo = 'EG' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
create temp table au3 as select pg_temp.auditadas('serie', 'UPDATE') as serie;
select is(app.siguiente_numero('EG', pg_temp.hoy()), 1::bigint, 'primer recibo de una serie creada el año anterior');
select is(pg_temp.auditadas('serie', 'UPDATE') - (select serie from au3), 0, 'no deja «Modificó Serie de recibos» a nombre de quien cobró');
select public.configurar_serie('AH', 'Ahorro', 0);
select public.configurar_serie('AH', 'Ahorro', 1);
select is(pg_temp.auditadas('serie', 'UPDATE') - (select serie from au3), 1, 'fijar el 1 a mano sí queda auditado');

-- HR usada y sin números «este año» (se simula): el número inicial no se toca, así que no se puede repetir ninguno.
update app.serie set anio = pg_temp.y() - 1, ultimo = 40 where codigo = 'HR' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select throws_ok($$select public.configurar_serie('HR', 'Hojas', 0)$$, 'P0001', 'serie en uso: el correlativo no se modifica', 'una serie usada no se vuelve a fijar en año nuevo');
select lives_ok($$select public.configurar_serie('HR', 'Hojas de ruta', 40)$$, 'con su mismo contador solo cambia el nombre');
select is(pg_temp.serie('HR'), (pg_temp.y() - 1) || ':40', 'sin mover contador ni año');

-- ============================================================ bitácora: un cambio a mano sí queda
create temp table au2 as select pg_temp.auditadas('serie', 'UPDATE') as serie, pg_temp.auditadas('serie_anio', 'UPDATE') as anio;
update app.serie set anio = anio + 1, ultimo = 1 where codigo = 'HR' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.auditadas('serie', 'UPDATE') - (select serie from au2), 1, 'reiniciar a mano sin archivar el contador queda auditado');
update app.serie_anio set ultimo = ultimo - 1 where codigo = 'HR' and anio = pg_temp.y() - 1 and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.auditadas('serie_anio', 'UPDATE') - (select anio from au2), 1, 'retroceder el contador de un año pasado queda auditado');
-- Serie sin usar con un contador archivado: llevarla a mano a otro año haría repetir números, y se parece a un primer cobro.
insert into app.serie (org_id, codigo, nombre, ultimo, anio) values ('aaaaaaaa-0000-0000-0000-000000000001', 'ZZ', 'Prueba', 0, pg_temp.y());
insert into app.serie_anio (org_id, codigo, anio, ultimo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'ZZ', pg_temp.y() - 1, 500);
create temp table au_zz as select pg_temp.auditadas('serie', 'UPDATE') as n;
update app.serie set anio = pg_temp.y() - 2, ultimo = 1, usada = true where codigo = 'ZZ' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select is(pg_temp.auditadas('serie', 'UPDATE') - (select n from au_zz), 1, 'cambiar a mano el año de una serie sin usar con contador archivado queda auditado');

-- ============================================================ permisos
select ok(has_function_privilege('authenticated', 'public.configurar_serie(text, text, bigint, int)', 'execute')
  and not has_function_privilege('anon', 'public.configurar_serie(text, text, bigint, int)', 'execute'), 'configurar_serie: authenticated sí, anon no');
select is((select count(*)::int from pg_trigger where tgrelid = 'app.serie_anio'::regclass and tgname like 'auditar%' and tgenabled = 'A'), 3, 'auditoría ENABLE ALWAYS');
select is_empty($$select f::text from unnest(array['app.siguiente_numero(text, date)', 'app.serie_archivada(app.serie)', 'app.serie_con_archivo(app.serie)', 'app.recibo_ref(text, bigint, date, date)']::regprocedure[]) f
  where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')$$, 'funciones internas cerradas');
set local role authenticated;
select ok((select count(*) from app.serie_anio) > 0, 'ADM lee los contadores de su organización');
select throws_ok($$insert into app.serie_anio (org_id, codigo, anio, ultimo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'HR', 2000, 1)$$, '42501', null, 'sin INSERT directo');
select throws_ok($$update app.serie_anio set ultimo = 0$$, '42501', null, 'sin UPDATE directo');
select throws_ok($$delete from app.serie_anio$$, '42501', null, 'sin DELETE directo');
set local request.jwt.claims = '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is_empty($$select 1 from app.serie_anio$$, 'otra organización no los ve');
set local role anon;
select throws_ok($$select 1 from app.serie_anio$$, '42501', null, 'anon no los lee');

reset role;

-- ============================================================ anular_recibos: el anulado y la anulación con el mismo número
select pg_temp.adm();
-- Contadores de HR y AS en ambos años por delante de lo ya emitido, para que los dos recibos salgan con el 60.
update app.serie set ultimo = 59 where codigo in ('HR', 'AS') and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
update app.serie_anio set ultimo = 59 where codigo in ('HR', 'AS') and anio = pg_temp.y() - 1 and org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select pg_temp.vender('d4', pg_temp.dic());
create temp table an as select public.anular_recibos(array[pg_temp.id('d4')], 'error') -> 0 as r;
select is((select (r ->> 'recibo') || ' anulado con ' || (r ->> 'anulacion_recibo') from an),
  'HR 000060 (' || (pg_temp.y() - 1) || ') anulado con HR 000060', 'anular_recibos dice el año del recibo anulado');
select throws_ok($$select public.anular_recibos(array[pg_temp.id('d4')], 'error')$$, 'P0001',
  'El recibo HR 000060 (' || (pg_temp.y() - 1) || ') ya está anulado.', 'y sus errores también');

-- Guarda contra una redefinición posterior hecha sobre la versión anterior: se perdería el año al citar un recibo.
select is_empty($$select f::regprocedure::text from unnest(array['public.cobro_vehiculo', 'app.kardex_hoja_registrar',
    'public.reporte_caja', 'public.movimientos_caja', 'app.filas_ingresos', 'public.anular_recibos']::regproc[]) f
  where pg_get_functiondef(f) !~ 'app\.recibo_ref\('$$, 'quien cita un recibo de otro año sigue usando recibo_ref');


select * from finish();
rollback;
