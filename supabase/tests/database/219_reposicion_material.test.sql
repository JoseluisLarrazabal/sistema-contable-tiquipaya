begin;
select no_plan();

-- Reposición de material en el mismo recibo de la venta (concepto 10016): total, asiento, inventario, anulación, roles y límites.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select '2027-05-31'::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('AUX2', 'a0000000-0000-0000-0000-00000000000e');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol)
select 'aaaaaaaa-0000-0000-0000-000000000001', id, left(rol, 3)::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo'), ('11', 'Caja general', 'deudora', 'activo'), ('12', 'Inventario panters', 'deudora', 'activo'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio'), ('31', 'Capital', 'acreedora', 'patrimonio'),
  ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Venta de panters', 'acreedora', 'ingreso'), ('43', 'Reposición', 'acreedora', 'ingreso'),
  ('5', 'Costos', 'deudora', 'gasto'), ('51', 'Costo panters', 'deudora', 'gasto')) m (codigo, nombre, nat, clase)
order by length(m.codigo), m.codigo;
select public.configurar_serie(s, s, 0) from unnest(array['MV', 'EG']) s;
select public.guardar_caja('ING', 'Caja general', 'ingresos', 'BOB', '11');
select public.guardar_centro_costo('F1', 'Fondo uno', '2027-01-01');
select public.guardar_concepto('10016', 'Reposición de material', 'ingreso_libre', 'MV', 'F1', false, true, true, '{CON}');
select public.guardar_regla('10016', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"43","importe":"total"}]');
select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANT","nombre":"Panter","precio":30,"cuenta_inventario":"12","cuenta_venta":"41","cuenta_costo":"51"}');
select public.cargar_existencia_inicial('i0', '{"articulo":"PANT","cantidad":10,"valor":200,"cuenta":"31"}');

create temp table res (k text primary key, j jsonb);
grant all on res, quien to authenticated;
create function pg_temp.vende(p_clave text, p_lineas jsonb, p_repo jsonb, p_total numeric) returns jsonb language sql as $$
  insert into res values (p_clave, public.vender(p_clave, jsonb_strip_nulls(jsonb_build_object('lineas', p_lineas, 'reposiciones', p_repo, 'total', p_total)))) returning j $$;
create function pg_temp.op(p text) returns uuid language sql security definer as $$ select (j ->> 'operacion_id')::uuid from res where k = p $$;
create function pg_temp.st() returns text language sql security definer as $$
  select e.cantidad || ' / ' || e.valor from app.existencia e join app.concepto k on k.id = e.concepto_id where k.codigo = 'PANT' $$;
create function pg_temp.saldo(p_cuenta text) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.total(p text) returns text language sql security definer as $$
  select format('%s = %s', o.total, (select sum(l.importe) from app.operacion_linea l where l.operacion_id = o.id)) from app.operacion o where o.id = pg_temp.op(p) $$;
create function pg_temp.glosa(p text) returns text language sql security definer as $$
  select a.glosa from app.asiento a where a.operacion_id = pg_temp.op(p) $$;
create function pg_temp.lineas(p_op uuid) returns text language sql security definer as $$
  select string_agg(format('%s:%s:%s', k.codigo, l.importe, coalesce(l.detalle, '-')), ' | ' order by l.n)
  from app.operacion_linea l join app.concepto k on k.id = l.concepto_id where l.operacion_id = p_op $$;
grant execute on function pg_temp.como(text), pg_temp.flush(), pg_temp.vende(text, jsonb, jsonb, numeric), pg_temp.op(text), pg_temp.st(), pg_temp.saldo(text),
  pg_temp.total(text), pg_temp.glosa(text), pg_temp.lineas(uuid) to authenticated;

set local role authenticated;

-- ============================================================ quién puede
select pg_temp.como('AUX');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":"Tapa","importe":5}]', 5)$$, '42501', 'tu rol no está habilitado para cobrar Reposición de material',
  'AUX no cobra la reposición: el concepto no la habilita');
select pg_temp.como('ADM');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":"Tapa","importe":5}]', 5)$$, '42501', 'tu rol no está habilitado para cobrar Reposición de material',
  'ADM tampoco, si el concepto es solo de Contabilidad');

-- ============================================================ artículos y reposiciones en un recibo
select pg_temp.como('CON');
select throws_ok($$select pg_temp.vende('x', '[{"articulo":"PANT","cantidad":1}]', '[{"detalle":"Llave","importe":12.50}]', 30)$$, 'P0001',
  'el precio cambió: ahora el total es Bs 42.50. Recarga los datos y vuelve a cobrar', 'el total visto incluye las reposiciones');
select lives_ok($$select pg_temp.vende('v1', '[{"articulo":"PANT","cantidad":1}]', '[{"detalle":"Llave de rueda","importe":12.50},{"detalle":"Tapa","importe":7}]', 49.50)$$,
  'venta con dos reposiciones');
select pg_temp.flush();
select is(pg_temp.total('v1'), '49.50 = 49.50', 'recibo = suma de líneas');
select is(pg_temp.saldo('11'), 49.50, 'la caja recibe el mismo total');
select is(pg_temp.saldo('41') + pg_temp.saldo('43'), -49.50, 'el asiento suma lo mismo');
select is(pg_temp.saldo('43'), -19.50, 'las reposiciones van a su cuenta');
select is(pg_temp.st(), '9 / 180.00', 'la reposición no mueve inventario');
select is(pg_temp.lineas(pg_temp.op('v1')), 'PANT:30.00:- | 10016:12.50:Llave de rueda | 10016:7.00:Tapa', 'una línea por reposición, con su detalle');
select alike(pg_temp.glosa('v1'), '%reposición de material: Llave de rueda%', 'el asiento dice qué se repuso');
select is((select public.vender('v1', '{"lineas":[{"articulo":"PANT","cantidad":1}],"reposiciones":[{"detalle":"Llave de rueda","importe":12.50},{"detalle":"Tapa","importe":7}],"total":49.50}') ->> 'operacion_id'),
  pg_temp.op('v1')::text, 'repetir la clave devuelve el mismo recibo');
select throws_like($$select public.vender('v1', '{"lineas":[{"articulo":"PANT","cantidad":1}],"total":30}')$$, '%ya se usó con otros datos%', 'misma clave, otros datos');

-- ============================================================ solo reposiciones
select lives_ok($$select pg_temp.vende('s1', '[]', '[{"detalle":"Credencial","importe":8}]', 8)$$, 'se puede cobrar sin artículos');
select pg_temp.flush();
select is(pg_temp.total('s1'), '8.00 = 8.00', 'su total');
select is(pg_temp.st(), '9 / 180.00', 'sin movimiento de inventario');
select is((select count(*)::int from public.ventas_de_hoy()), 2, 'está en las ventas de hoy');
select is((select string_agg(x ->> 'concepto_nombre', ', ') from jsonb_array_elements(public.imprimir_recibos(array[pg_temp.op('s1')]) -> 0 -> 'lineas') x),
  'Reposición de material: Credencial', 'el recibo la nombra con su detalle');
select is((public.imprimir_recibos(array[pg_temp.op('s1')]) -> 0 -> 'lineas' -> 0 ->> 'precio')::numeric, 8.00, 'y su precio es el importe, no cero');
select is((select count(*)::int from jsonb_array_elements(public.imprimir_recibos(array[pg_temp.op('v1')]) -> 0 -> 'lineas')), 3, 'el recibo mixto lista las tres líneas');

-- ============================================================ límites
select throws_ok($$select pg_temp.vende('x', '[]', null, 0)$$, 'P0001', null, 'sin artículos ni reposiciones no hay venta');
select throws_ok($$select pg_temp.vende('x', '[]', '[]', 0)$$, 'P0001', null, 'una lista vacía tampoco');
select throws_ok($$select pg_temp.vende('x', '[]', (select jsonb_agg(jsonb_build_object('detalle', 'x', 'importe', 1)) from generate_series(1, 11)), 11)$$,
  'P0001', 'las reposiciones son una lista de hasta 10', 'hasta 10');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":"x","importe":0.05}]', 0.05)$$, 'P0001', null, 'menos de 0,10 no');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":"x","importe":1000000}]', 1000000)$$, 'P0001', null, 'más de 999.999,99 no');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":"x","importe":-5}]', -5)$$, 'P0001', null, 'negativo no');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":"  ","importe":5}]', 5)$$, 'P0001', null, 'sin detalle no');
select throws_ok($$select pg_temp.vende('x', '[]', jsonb_build_array(jsonb_build_object('detalle', repeat('a', 201), 'importe', 5)), 5)$$, 'P0001', null, 'detalle de más de 200 no');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":"x","importe":5,"concepto":"PANT"}]', 5)$$, 'P0001', null, 'no se elige el concepto');

-- ============================================================ anulación
select lives_ok($$select public.anular_recibos(array[pg_temp.op('v1')], 'error de registro')$$, 'se anula el recibo mixto');
select pg_temp.flush();
select is(pg_temp.saldo('11'), 8.00, 'la caja devuelve todo');
select is(pg_temp.saldo('41'), 0.00, 'sin venta');
select is(pg_temp.saldo('43'), -8.00, 'ni reposición de ese recibo');
select is(pg_temp.st(), '10 / 200.00', 'y el artículo vuelve');

-- ============================================================ informe de otros ingresos
select is((select format('%s líneas, %s anuladas, Bs %s, %s', j ->> 'lineas', j ->> 'anuladas', (j ->> 'bs')::numeric(18, 2),
    (select string_agg(distinct x ->> 'concepto', ',') from jsonb_array_elements(j -> 'filas') x))
  from public.informe_movimientos('ingresos', '2027-05-31', '2027-05-31') j),
  '3 líneas, 2 anuladas, Bs 8.00, 10016', 'salen las reposiciones, no los artículos de la venta');

-- ============================================================ la auxiliar escribe el importe (CEO 22-dic)
reset role;
update app.concepto set roles_habilitados = '{ADM,CON,AUX}' where codigo = '10016';
select throws_like($$insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, importe_libre, roles_habilitados)
  select org_id, 'OTRO', 'Otro', naturaleza, serie, true, '{ADM,CON,AUX}' from app.concepto where codigo = '10016'$$, '%concepto_aux_solo_venta%', 'ningún otro importe libre admite a la auxiliar');
select throws_like($$update app.concepto set naturaleza = 'garantia' where codigo = '10016'$$, '%concepto_aux_solo_venta%', 'ni 10016 si deja de ser un ingreso');
set local role authenticated;
select pg_temp.como('AUX');
select lives_ok($$select pg_temp.vende('l1', '[]', '[{"detalle":"Tapa","importe":5}]', 5)$$, 'AUX cobra la reposición con el importe que escribe');
select pg_temp.flush();
select is(pg_temp.lineas(pg_temp.op('l1')), '10016:5.00:Tapa', 'queda qué se repuso y cuánto');
select throws_ok($$select pg_temp.vende('x', '[]', '[{"detalle":" ","importe":5}]', 5)$$, 'P0001', null, 'sin detalle tampoco ella');
select lives_ok($$select public.registrar_ingreso('ri', jsonb_build_object('concepto', '10016', 'importe', 5, 'fondo', (select fondo from public.v_conceptos where codigo = '10016'), 'pagador', 'Ana Ficticia', 'glosa', 'Una llave'))$$,
  'y en Otros ingresos, donde la pantalla la ofrece desde el QA del 28-dic');

-- ============================================================ precio fijo y AUX habilitado
reset role;
update app.concepto set importe_libre = false, roles_habilitados = '{ADM,CON,AUX}' where codigo = '10016';
insert into app.tarifa (org_id, concepto_id, vigente_desde, precio)
select org_id, id, '2027-01-01', 15 from app.concepto where codigo = '10016';
set local role authenticated;
select pg_temp.como('AUX');
select throws_like($$select pg_temp.vende('x', '[]', '[{"detalle":"Tapa","importe":5}]', 5)$$, '%ahora son Bs 15.00%', 'con precio fijo no se escribe otro');
select lives_ok($$select pg_temp.vende('a1', '[]', '[{"detalle":"Tapa","importe":15}]', 15)$$, 'AUX habilitado cobra al precio');
select pg_temp.flush();
select lives_ok($$select public.imprimir_recibos(array[pg_temp.op('a1')])$$, 'y reimprime su recibo');
select is((select array_agg(operacion_id order by operacion_id) from public.ventas_de_hoy()), (select array_agg(x order by x) from unnest(array[pg_temp.op('a1'), pg_temp.op('l1')]) x), 'y lo ve en sus ventas');
select throws_ok($$select public.anular_recibos(array[pg_temp.op('a1')], 'no quiero')$$, '42501', null, 'AUX no anula');
select pg_temp.como('AUX2');
select throws_ok($$select public.imprimir_recibos(array[pg_temp.op('a1')])$$, '42501', null, 'otra auxiliar no lo reimprime');
reset role;

select * from finish();
rollback;
