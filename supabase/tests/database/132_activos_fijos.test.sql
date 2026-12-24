begin;
select plan(64);

-- ACT-01: registro de activos fijos. Prueba: alta, corrección, baja, terreno sin depreciación, asiento inexistente rechazado y
-- roles sin permiso rechazados. El registro no mueve dinero ni crea asientos: el asiento de la compra se hace aparte.
-- El «hoy» se fija: miércoles 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e1', 'sec-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e2', 'ven-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000e3', 'fis-a@test.local'),
  ('a0000000-0000-0000-0000-0000000000ff', 'nadie@test.local'),
  ('b0000000-0000-0000-0000-00000000000c', 'con-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e1', 'SEC'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e2', 'VEN'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-0000000000e3', 'FIS'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000c', 'CON');

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.sec() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000e1') $$;
create function pg_temp.ven() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000e2') $$;
create function pg_temp.fis() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000e3') $$;
create function pg_temp.nadie() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-0000000000ff') $$;
create function pg_temp.conb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

-- Un asiento de compra, para el campo opcional con su número. El libro lo lleva el sistema: aquí solo se consulta su número.
select pg_temp.adm();
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false),
  ('31', 'Capital', 'acreedora', 'patrimonio', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into ids select 'asiento', (public.registrar_asiento_manual('m1', '{"fecha":"2027-06-15","glosa":"Compra ficticia","respaldo":"Factura ficticia",
  "lineas":[{"cuenta":"31","debe":5000},{"cuenta":"31","haber":5000}]}'::jsonb) ->> 'asiento_id')::uuid;

-- ============================================================ categorías: la vida útil vive en Configuración
select is_empty($$select 1 from public.activos_fijos()$$, 'no hay activos al empezar');
select lives_ok($$select public.guardar_activo_categoria('{"codigo":"TERRENO","nombre":"Terreno","deprecia":false}'::jsonb)$$,
  'se crea la categoría Terreno, sin depreciación');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"TERRENO","nombre":"Terreno","deprecia":true,"vida_util_anios":50}'::jsonb)$$),
  '^P0001: un terreno no se deprecia', 'un terreno no se deprecia');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"MAQ","nombre":"Maquinaria","deprecia":true}'::jsonb)$$),
  '^P0001: una categoría que se deprecia necesita la vida útil', 'una categoría que se deprecia exige la vida útil en años');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"MUE","nombre":"Muebles","deprecia":false,"vida_util_anios":10}'::jsonb)$$),
  '^P0001: una categoría que no se deprecia va sin vida útil', 'y una que no se deprecia va sin vida útil');
select lives_ok($$select public.guardar_activo_categoria('{"codigo":"MAQ","nombre":"Maquinaria","deprecia":true,"vida_util_anios":10}'::jsonb)$$,
  'se crea la categoría Maquinaria con su vida útil de 10 años');
select is((select count(*)::int from public.activo_categorias()), 2, 'quedan dos categorías');
select is((select vida_util_anios from public.activo_categorias() where codigo = 'MAQ'), 10, 'Maquinaria: 10 años de vida útil');
select is((select deprecia from public.activo_categorias() where codigo = 'TERRENO'), false, 'Terreno: no se deprecia');
select is((select vida_util_anios from public.activo_categorias() where codigo = 'TERRENO'), null::int, 'y por eso va sin vida útil');

-- ============================================================ alta: el código se numera solo
select lives_ok($$insert into ids select 'a1', public.guardar_activo(null, jsonb_build_object('categoria', 'MAQ', 'nombre', 'Torno',
  'fecha_compra', '2027-01-10', 'costo', 12000.50, 'ubicacion', 'Taller', 'responsable', 'Juan Ficticio',
  'asiento_numero', (select numero::text from app.asiento where id = pg_temp.v('asiento'))))$$, 'CON da de alta un activo con su asiento');
select is((select count(*)::int from public.activos_fijos()), 1, 'el activo quedó registrado');
select is((select codigo from public.activos_fijos()), 'AF-0001', 'el código se numera solo');
select is((select categoria_nombre from public.activos_fijos()), 'Maquinaria', 'con la categoría de Configuración');
select is((select asiento_numero::int from public.activos_fijos()), (select numero::int from app.asiento where id = pg_temp.v('asiento')),
  'y queda el asiento de la compra');
select is((select estado from public.activos_fijos()), 'en_uso', 'arranca en uso');

-- ============================================================ el asiento se comprueba contra los que existen
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"Otra","fecha_compra":"2027-01-10","costo":100,"asiento_numero":"999"}'::jsonb)$$),
  '^P0002: el asiento 999 no existe', 'un asiento inexistente se rechaza');
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"Otra","fecha_compra":"2027-01-10","costo":100,"asiento_numero":"abc"}'::jsonb)$$),
  '^P0001: el número de asiento debe ser un número entero', 'y un número que no es número también');
-- La numeración empieza de nuevo cada año: con el mismo número en 2026 hay que decir el año.
insert into ids select 'asiento26', (public.registrar_asiento_manual('m2', '{"fecha":"2026-12-30","glosa":"Compra ficticia","respaldo":"Factura ficticia",
  "lineas":[{"cuenta":"31","debe":700},{"cuenta":"31","haber":700}]}'::jsonb) ->> 'asiento_id')::uuid;
select is((select count(distinct numero)::int from app.asiento where id in (pg_temp.v('asiento'), pg_temp.v('asiento26'))), 1, 'el número se repite en 2026 y 2027');
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"Otra","fecha_compra":"2027-01-10","costo":100,"asiento_numero":"1"}'::jsonb)$$),
  'más de un año: indica el año', 'sin el año no se guarda');
select lives_ok($$select public.guardar_activo(pg_temp.v('a1'), '{"categoria":"MAQ","nombre":"Torno","fecha_compra":"2027-01-10","costo":12000.50,"asiento_numero":"1","asiento_anio":"2026"}'::jsonb)$$,
  'con el año, se guarda');
select is((select asiento_fecha from public.activos_fijos() where id = pg_temp.v('a1')), date '2026-12-30', 'y queda el de ese año');
select lives_ok($$select public.anular_asiento_manual(pg_temp.v('asiento26'), 'mal hecho')$$, 'se anula el de 2026');
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"Otra","fecha_compra":"2027-01-10","costo":100,"asiento_numero":"1","asiento_anio":"2026"}'::jsonb)$$),
  'está anulado', 'un asiento anulado no vale para otro activo');
select is((select asiento_anulado from public.activos_fijos() where id = pg_temp.v('a1')), true, 'la consulta avisa que el enlazado se anuló');
select lives_ok($$select public.guardar_activo(pg_temp.v('a1'), '{"categoria":"MAQ","nombre":"Torno","fecha_compra":"2027-01-10","costo":12000.50,"ubicacion":"Taller","asiento_numero":"1","asiento_anio":"2026"}'::jsonb)$$,
  'y ese activo se puede seguir corrigiendo sin tocar el número');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"terreno","nombre":"Terreno","deprecia":true,"vida_util_anios":50}'::jsonb)$$),
  'un terreno no se deprecia', 'tampoco escrito en minúsculas');
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"INVENTADA","nombre":"Otra","fecha_compra":"2027-01-10","costo":100}'::jsonb)$$),
  '^P0002: la categoría INVENTADA no existe', 'una categoría inventada se rechaza');
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"Otra","fecha_compra":"2028-01-01","costo":100}'::jsonb)$$),
  '^P0001: la fecha de compra no puede ser futura', 'y una fecha de compra futura también');

-- ============================================================ segundo activo: el código sigue solo
select lives_ok($$insert into ids select 'a2', public.guardar_activo(null, '{"categoria":"TERRENO","nombre":"Terreno de prueba",
  "fecha_compra":"2027-02-01","costo":200000}'::jsonb)$$, 'CON da de alta un segundo activo');
select is((select codigo from public.activos_fijos() where id = pg_temp.v('a2')), 'AF-0002', 'el segundo activo sigue la numeración');
select is((select asiento_numero from public.activos_fijos() where id = pg_temp.v('a2')), null::bigint, 'y el asiento es opcional');

-- ============================================================ corrección
select lives_ok($$select public.guardar_activo(pg_temp.v('a1'), '{"categoria":"MAQ","nombre":"Torno corregido","fecha_compra":"2027-01-10","costo":13000,"estado":"en_reparacion"}'::jsonb)$$,
  'CON corrige el activo');
select is((select nombre from public.activos_fijos() where id = pg_temp.v('a1')), 'Torno corregido', 'el nombre quedó corregido');
select is((select costo::text from public.activos_fijos() where id = pg_temp.v('a1')), '13000.00', 'y el costo');
select is((select codigo from public.activos_fijos() where id = pg_temp.v('a1')), 'AF-0001', 'el código no cambia al corregir');
select is((select estado from public.activos_fijos() where id = pg_temp.v('a1')), 'en_reparacion', 'y el estado pasa a en reparación');
select matches(pg_temp.err($$select public.guardar_activo(pg_temp.v('a2'), '{"categoria":"TERRENO","nombre":"Terreno de prueba","fecha_compra":"2027-02-01","costo":200000,"estado":"baja"}'::jsonb)$$),
  '^P0001: el estado solo puede ser en uso o en reparación', 'dar de baja no es una corrección: se hace aparte, con su motivo');

-- ============================================================ baja: no se borra, se da de baja con motivo
select lives_ok($$select public.dar_baja_activo(pg_temp.v('a1'), '{"fecha":"2027-06-16","motivo":"se rompió","sin_asiento":true}')$$, 'CON da de baja el activo');
select is((select estado from public.activos_fijos() where id = pg_temp.v('a1')), 'baja', 'queda dado de baja');
select is((select baja_motivo from public.activos_fijos() where id = pg_temp.v('a1')), 'se rompió', 'con el motivo que se le dio');
select matches(pg_temp.err($$select public.guardar_activo(pg_temp.v('a1'), '{"categoria":"MAQ","nombre":"Torno otra vez","fecha_compra":"2027-01-10","costo":13000}'::jsonb)$$),
  '^P0001: un activo dado de baja ya no se corrige', 'un activo dado de baja ya no se corrige');
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('a1'), '{"fecha":"2027-06-16","motivo":"otra vez"}')$$), '^P0001: este activo ya está dado de baja',
  'ni se da de baja dos veces');
select matches(pg_temp.err($$delete from app.activo_fijo where id = pg_temp.v('a1')$$), '^P0001: no se borran registros',
  'y no se borra: la baja deja el registro y el motivo');

-- ============================================================ la bitácora
select ok((select count(*) from app.audit_log where tabla = 'activo_fijo' and accion = 'INSERT') > 0, 'el alta queda en la bitácora');
select ok((select count(*) from app.audit_log where tabla = 'activo_fijo' and accion = 'UPDATE') > 0, 'la corrección y la baja también');
select is((select count(*)::int from app.audit_log where tabla = 'activo_fijo' and accion = 'UPDATE' and motivo = 'se rompió'), 1,
  'y la baja guarda en la bitácora el motivo con el que se dio');

-- ============================================================ roles sin permiso
select pg_temp.aux();
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"X","fecha_compra":"2027-01-10","costo":1}'::jsonb)$$),
  '^42501', 'AUX no da de alta activos');
select pg_temp.sec();
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"X","fecha_compra":"2027-01-10","costo":1}'::jsonb)$$),
  '^42501', 'SEC tampoco');
select pg_temp.ven();
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"X","fecha_compra":"2027-01-10","costo":1}'::jsonb)$$),
  '^42501', 'VEN tampoco');
select pg_temp.fis();
select matches(pg_temp.err($$select public.guardar_activo(null, '{"categoria":"MAQ","nombre":"X","fecha_compra":"2027-01-10","costo":1}'::jsonb)$$),
  '^42501', 'FIS tampoco');
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('a2'), '{"fecha":"2027-06-16","motivo":"sin permiso"}')$$), '^42501', 'FIS no da de baja');
select pg_temp.aux();
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('a2'), '{"fecha":"2027-06-16","motivo":"sin permiso"}')$$), '^42501', 'AUX no da de baja');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"X","nombre":"X","deprecia":false}'::jsonb)$$),
  '^42501', 'AUX no toca la vida útil de las categorías');
select pg_temp.ven();
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"X","nombre":"X","deprecia":false}'::jsonb)$$),
  '^42501', 'VEN tampoco');
select pg_temp.nadie();
select matches(pg_temp.err($$select public.activos_fijos()$$), '^42501', 'quien no tiene rol no entra ni a consultar');

-- ============================================================ lectura: los que ven Contabilidad consultan
select pg_temp.ven();
select is((select count(*)::int from public.activos_fijos()), 2, 'VEN consulta los activos');
select is((select count(*)::int from public.activo_categorias()), 2, 'y las categorías');
select pg_temp.fis();
select is((select count(*)::int from public.activos_fijos()), 2, 'FIS consulta los activos');
select pg_temp.aux();
select matches(pg_temp.err($$select public.activos_fijos()$$), '^42501', 'AUX no consulta activos fijos');
select matches(pg_temp.err($$select public.activo_categorias()$$), '^42501', 'ni sus categorías');
select pg_temp.sec();
select matches(pg_temp.err($$select public.activos_fijos()$$), '^42501', 'SEC tampoco');

-- ============================================================ cada organización ve lo suyo
select pg_temp.conb();
select is((select count(*)::int from public.activos_fijos()), 0, 'otra organización no ve los activos de A');
select is((select count(*)::int from public.activo_categorias()), 0, 'ni sus categorías');

select * from finish();
rollback;
