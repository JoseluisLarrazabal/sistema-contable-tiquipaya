begin;
select no_plan();

-- Reglas del CEO para activos fijos, etapa 1 (docs/plan-activos-reglas-ceo.md): cuentas, candados y categorías.
create temp table reloj (hoy date);
insert into reloj values ('2027-06-16');
grant select on reloj to authenticated;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;

-- ============================================================ fixture: el plan modelo como está en producción
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local'), ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"a0000000-0000-0000-0000-00000000000%s","role":"authenticated"}', p), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('c');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'V1-1', 'Plan modelo', '2026-12-01', 'a0000000-0000-0000-0000-00000000000c');
-- código, nombre de antes, encendida
create temp table modelo (codigo text, nombre text, activa boolean);
insert into modelo (codigo, nombre, activa)
select c, 'Grupo ' || c, c not in ('43101') from unnest(array['1', '12', '123', '12301', '12302', '12303', '12308', '124', '12401', '3', '4', '43', '431', '43101', '6', '62', '621', '62101', '64', '641', '64101']) c
union all select c, 'Cuenta ' || c, true from unnest(array['31', '1230101', '1230102', '1230103', '1230201', '1230202', '1230301', '1230302', '1230801', '1230802', '1230803']) c
union all select c, 'Cuenta ' || c, false from unnest(array['1230203', '1230303', '1230804', '1230805', '1230806', '4310102', '6410106']) c
union all select c, 'Dep. vieja ' || c, c not in ('1240103', '1240108', '1240109', '1240110') from unnest(array['1240101', '1240102', '1240103', '1240104', '1240105', '1240106', '1240107', '1240108', '1240109', '1240110']) c
union all select c, 'Gasto viejo ' || c, c not in ('6210106', '6210107') from unnest(array['6210101', '6210102', '6210103', '6210104', '6210105', '6210106', '6210107']) c;
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff, activa)
select p.org_id, p.id, m.codigo, m.nombre,
       (case when m.codigo like '124%' or m.codigo like '3%' or m.codigo like '4%' then 'acreedora' else 'deudora' end)::app.naturaleza_cuenta,
       (case left(m.codigo, 1) when '1' then 'activo' when '3' then 'patrimonio' when '4' then 'ingreso' else 'gasto' end)::app.clase_cuenta,
       length(m.codigo) = 7 or m.codigo = '31', false, 'BOB', case when length(m.codigo) = 7 then 'Rubro ' || left(m.codigo, 3) end, m.activa
from app.plan_cuentas p cross join modelo m order by length(m.codigo), m.codigo;
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.registrar_asiento_manual('saldo', '{"fecha":"2027-01-01","glosa":"Saldo de un edificio","respaldo":"Inventario ficticio","lineas":[{"cuenta":"1230201","debe":1000},{"cuenta":"31","haber":1000}]}') is not null;
create temp view cuentas as select c.* from app.cuenta c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
create temp view categorias as select c.* from app.activo_categoria c where c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';

-- ============================================================ de qué plan salen las categorías (el que rige hoy se prueba abajo)
savepoint por_venir;
update reloj set hoy = '2026-11-01';
select is(pg_temp.err($$select app.activos_plan_ceo()$$), 'ok', 'un plan activado que todavía no rige no rompe');
select is((select count(*)::int from categorias), 15, 'y da las categorías');
rollback to por_venir;
savepoint borrador;
insert into app.org (id, nombre) values ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.plan_cuentas (org_id, codigo, nombre) values ('bbbbbbbb-0000-0000-0000-000000000001', 'B1', 'Borrador');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff, activa)
select p.org_id, p.id, c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar, c.moneda, c.rubro_eeff, c.activa
from app.plan_cuentas p cross join cuentas c where p.codigo = 'B1' order by length(c.codigo), c.codigo;
select is(pg_temp.err($$select app.activos_plan_ceo()$$), 'ok', 'con solo borradores tampoco');
select is((select count(*)::int from app.activo_categoria where org_id = 'bbbbbbbb-0000-0000-0000-000000000001'), 0, 'y ahí no crea categorías');
rollback to borrador;

-- ============================================================ el plan queda como el documento
select is(pg_temp.err($$select app.activos_plan_ceo()$$), 'ok', 'se prepara un plan que ya tiene asientos');
select results_eq($$select codigo, nombre, naturaleza::text, clase::text, moneda, rubro_eeff, activa from cuentas where codigo in ('1240111', '6210108', '6210109') order by codigo$$,
  $$values ('1240111', 'Depreciación acumulada de obras complementarias Edificio Múltiple', 'acreedora', 'activo', 'BOB', 'Rubro 124', true),
           ('6210108', 'Depreciación de vehículos propios del sindicato', 'deudora', 'gasto', 'BOB', 'Rubro 621', true),
           ('6210109', 'Depreciación de otros activos fijos', 'deudora', 'gasto', 'BOB', 'Rubro 621', true)$$, 'las tres nuevas, como sus hermanas');
select results_eq($$select nombre from cuentas where codigo in ('1240101', '1240104', '1240110', '6210101', '6210106') order by codigo$$,
  $$values ('Depreciación acumulada Edificación Lavadero'), ('Depreciación acumulada de obras complementarias Lavadero'), ('Depreciación acumulada de otros activos fijos'),
           ('Depreciación de edificaciones'), ('Depreciación de maquinaria, herramientas y equipos')$$, 'con los nombres del CEO');
select results_eq($$select codigo from cuentas where not activa order by codigo$$, $$values ('6210107')$$, 'todo encendido, con sus grupos, menos intangibles');
select is((select count(*)::int from app.asiento_linea l join cuentas c on c.id = l.cuenta_id where c.codigo = '1230201'), 1, 'el asiento que había no se toca');

-- ============================================================ categorías (criterios 1, 2 y 4)
select is((select count(*)::int from categorias), 15, '11 categorías que se deprecian, 3 terrenos y obras en curso');
select results_eq($$select codigo, cuenta_gasto, cuenta_acumulada from categorias where deprecia order by codigo$$,
  $$values ('1230201', '6210101', '1240101'), ('1230202', '6210101', '1240102'), ('1230203', '6210101', '1240103'), ('1230301', '6210102', '1240104'),
           ('1230302', '6210102', '1240111'), ('1230801', '6210103', '1240105'), ('1230802', '6210104', '1240106'), ('1230803', '6210105', '1240107'),
           ('1230804', '6210106', '1240108'), ('1230805', '6210108', '1240109'), ('1230806', '6210109', '1240110')$$, 'cada cuenta con su acumulada; el gasto se comparte por tipo');
select is((select count(*)::int from categorias where codigo <> cuenta_activo or vida_util_anios is not null or fondo is not null), 0, 'código = cuenta, sin vida útil ni fondo inventados');
select results_eq($$select codigo from categorias where not deprecia order by codigo$$, $$values ('1230101'), ('1230102'), ('1230103'), ('1230303')$$, 'terrenos y obras en curso no se deprecian');

select is(pg_temp.err($$select app.activos_plan_ceo()$$), 'ok', 'se puede repetir');
select is((select count(*)::int from categorias) + (select count(*)::int from cuentas), 15 + (select count(*)::int from modelo) + 3, 'sin duplicar nada');

savepoint otro;
update app.cuenta set nombre = 'Otra cosa' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo = '6210109';
select matches(pg_temp.err($$select app.activos_plan_ceo()$$), '^P0001: En el plan V1-1, la cuenta 6210109 ya existe como «Otra cosa»', 'un código con otro significado no se pisa');
rollback to otro;

-- ============================================================ candados (criterios 2 y 5)
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"PC2","nombre":"Otras computadoras","deprecia":true,"cuenta_activo":"1230802"}')$$),
  '^P0001: La cuenta 1230802 ya es de la categoría «Cuenta 1230802»', 'una categoría por cuenta de activo');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"PC2","nombre":"Otras computadoras","deprecia":true,"cuenta_gasto":"6210104","cuenta_acumulada":"1240106"}')$$),
  '^P0001: La cuenta 1240106 ya es de la categoría', 'y una acumulada por categoría');
select throws_ok($$insert into app.activo_categoria (org_id, codigo, nombre, cuenta_activo) values ('aaaaaaaa-0000-0000-0000-000000000001', 'PC3', 'Otra', '1230802')$$, '23505', null, 'lo exige también la base');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"1230101","nombre":"Terreno Lavadero","deprecia":true,"vida_util_anios":40,"cuenta_activo":"1230101"}')$$),
  '^P0001: un terreno no se deprecia', 'un terreno no se deprecia, se llame como se llame');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"1230303","nombre":"Obras en curso","deprecia":true,"cuenta_activo":"1230303"}')$$),
  '^P0001: una obra en curso no se deprecia', 'ni una obra en curso');

-- ============================================================ sin vida útil no se calcula (criterios 3 y 4)
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create temp table antes as select count(*) as n from cuentas;
insert into ids select 'pc', public.guardar_activo(null, '{"categoria":"1230802","nombre":"Computadora ficticia","fecha_compra":"2027-01-20","costo":4800}');
insert into ids select 'lote', public.guardar_activo(null, '{"categoria":"1230101","nombre":"Terreno ficticio","fecha_compra":"2027-01-20","costo":50000}');
select is((select count(*) from cuentas), (select n from antes), 'la ficha no crea cuentas');
select results_eq($$select activo_id, importe, falta from public.depreciacion_previa('2027-05-31')$$, $$select pg_temp.v('pc'), 0::numeric, 'vida'$$, 'se avisa que falta la vida útil; el terreno ni aparece');
select matches(pg_temp.err($$select public.registrar_depreciacion('2027-05-31', 0)$$), '^P0001: No queda nada por depreciar', 'y no se registra');
select is(public.reporte_activos('2027-05-31') -> 'activos' -> 1 ->> 'deprecia', 'true', 'el reporte distingue «falta» de «no se deprecia»');
select public.guardar_cuentas_activos('4310102', '6410106');
select matches(pg_temp.err($$select public.dar_baja_activo(pg_temp.v('pc'), '{"fecha":"2027-06-16","motivo":"Se rompió"}')$$), '^P0001: A AF-0001 le falta la vida útil', 'la baja espera a la vida útil');

select is(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"1230802","nombre":"Equipos de computación","deprecia":true,"cuenta_activo":"1230802","cuenta_gasto":"6210104","cuenta_acumulada":"1240106","fondo":"F1"}')$$),
  'ok', 'se puede guardar el fondo antes de saber la vida útil');
select is(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"1230802","nombre":"Equipos de computación","deprecia":true,"vida_util_anios":4,"cuenta_activo":"1230802","cuenta_gasto":"6210104","cuenta_acumulada":"1240106","fondo":"F1"}')$$),
  'ok', 'la contadora la confirma');
select results_eq($$select importe, falta from public.depreciacion_previa('2027-05-31')$$, $$values (500.00, null::text)$$, 'completa, calcula: cinco meses de 100');

-- ============================================================ el asiento (criterio 6)
select lives_ok($$insert into ids select 'dep', (public.registrar_depreciacion('2027-05-31', 500) ->> 'asiento_id')::uuid$$, 'se registra');
select results_eq($$select c.codigo, l.debe, l.haber from app.asiento_linea l join cuentas c on c.id = l.cuenta_id where l.asiento_id = pg_temp.v('dep') order by l.n$$,
  $$values ('6210104', 500.00, 0.00), ('1240106', 0.00, 500.00)$$, 'cuadra y solo toca gasto y acumulada: ni caja ni banco');
select matches(pg_temp.err($$select public.registrar_depreciacion('2027-05-31', 500)$$), '^P0001: No queda nada por depreciar', 'el mismo mes no se repite');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"1230802","nombre":"Equipos de computación","deprecia":true,"cuenta_activo":"1230802","cuenta_gasto":"6210104","cuenta_acumulada":"1240106","fondo":"F1"}')$$),
  '^P0001: La categoría 1230802 ya tiene depreciación registrada: la vida útil', 'con depreciación, la vida útil no se vacía');

-- ============================================================ quién y rastro (criterio 9)
select ok((select count(*) from app.audit_log where tabla = 'cuenta' and motivo = 'Reglas de activos fijos del CEO, 26-dic-2026') > 0, 'los cambios al plan quedan en la bitácora con su motivo');
select pg_temp.como('d');
select matches(pg_temp.err($$select public.guardar_activo_categoria('{"codigo":"X","nombre":"X","deprecia":false}')$$), '^42501', 'sin rol no se tocan las categorías');
select ok(not has_function_privilege('authenticated', 'app.activos_plan_ceo()', 'execute'), 'y el cambio del plan no lo ejecuta nadie desde fuera');

select * from finish();
rollback;
