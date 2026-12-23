begin;
select plan(37);

-- CTB-03 cruzado con inventario, deudas y cierres. Todo ficticio.
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'adm-a@test.local');
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM');
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000d', 'aux-a@test.local');
insert into app.usuario_rol (org_id, user_id, rol) values ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX');
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.hoy() returns date language sql as $$ select app.hoy(pg_temp.org()) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; perform pg_temp.flush(); return 'ok'; exception when others then return sqlerrm; end $$;
create function pg_temp.f(p_tipo text, p_codigo text, p_persona text, p_debe text, p_haber text) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('fila', 2, 'tipo', p_tipo, 'codigo', p_codigo, 'persona', p_persona, 'debe', p_debe, 'haber', p_haber)) $$;
create function pg_temp.d(variadic p_filas jsonb[]) returns jsonb language sql as $$
  select jsonb_build_object('fecha', pg_temp.hoy(), 'puente', '31',
    'filas', (select jsonb_agg(x || jsonb_build_object('fila', n + 1) order by n) from unnest(p_filas) with ordinality t (x, n))) $$;
create function pg_temp.msg(p_fila jsonb) returns text language sql as $$
  select coalesce(public.revisar_apertura(pg_temp.d(p_fila)) -> 'errores' -> 0 ->> 'mensaje', 'ok') $$;
create temp table r (k text primary key, j jsonb);
create function pg_temp.reg(p_k text, p_datos jsonb) returns void language plpgsql as $$
begin
  insert into r values (p_k, public.registrar_apertura(p_k, p_datos, public.revisar_apertura(p_datos) ->> 'revision'));
  perform pg_temp.flush();
end $$;
create function pg_temp.anular(p_k text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_apertura(%L, %L)', (select j ->> 'id' from r where k = p_k), 'error de registro')) $$;
create function pg_temp.vender(p_k text) returns void language plpgsql as $$
begin
  insert into r values (p_k, public.vender(p_k, '{"lineas":[{"articulo":"PANTER","cantidad":1}],"total":30}'));
  perform pg_temp.flush();
end $$;
create function pg_temp.anular_venta(p_k text) returns text language sql as $$
  select pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)', (select j ->> 'operacion_id' from r where k = p_k), 'error de registro')) $$;
create function pg_temp.existencias() returns text language sql as $$
  select e.cantidad || ' / ' || e.valor || ' / libro ' || (select sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id
                                                          where l.org_id = e.org_id and c.codigo = e.cuenta_codigo)
  from app.existencia e where e.org_id = pg_temp.org() $$;
create function pg_temp.saldo(p_cuenta text) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.org_id = pg_temp.org() and c.codigo = p_cuenta $$;

select public.abrir_gestion(y) from generate_series(2025, extract(year from pg_temp.hoy())::int + 1) y;
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2025-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, v.codigo = '15', 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo'), ('11', 'Caja Bs', 'deudora', 'activo'), ('12', 'Inventario panters', 'deudora', 'activo'),
  ('14', 'Banco Uno', 'deudora', 'activo'), ('13', 'Banco Dos', 'deudora', 'activo'), ('15', 'Por cobrar', 'deudora', 'activo'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio'), ('31', 'Patrimonio de apertura', 'acreedora', 'patrimonio'),
  ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Venta de panters', 'acreedora', 'ingreso'),
  ('5', 'Gastos', 'deudora', 'gasto'), ('51', 'Costo panters', 'deudora', 'gasto')) v (codigo, nombre, nat, clase)
where p.org_id = pg_temp.org();
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'RC', 'CB', 'MV']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_cuenta_bancaria('BN1', 'Banco Uno', 'Banco Uno', '100-200', 'BOB', '14');
select public.marcar_cuenta_deuda('15', 'cobrar');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{ADM,CON}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.guardar_regla('DEUDAE', 'entrada', null, '2025-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);
select public.guardar_regla('TRASP', 'salida', null, '2025-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select public.guardar_persona(null, 'S-001', 'Juan Pérez', '1234567', 'natural');
-- Crear artículos es solo de Contabilidad.
update app.usuario_rol set rol = 'CON' where org_id = pg_temp.org() and rol = 'ADM';
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":30,"cuenta_inventario":"12","cuenta_venta":"41","cuenta_costo":"51"}');

-- ============================================================ dos cajas que solo difieren en las mayúsculas
select is(pg_temp.msg(pg_temp.f('caja', 'bn1', null, '1', null)), 'ok', 'con una sola, sin distinguir mayúsculas');
select public.guardar_cuenta_bancaria('bn1', 'Banco Dos', 'Banco Dos', '300-400', 'BOB', '13');
create function pg_temp.caja_de(p_cod text) returns text language sql as $$
  select k.codigo from app.caja k
  where k.id = (app.apertura_validar(pg_temp.org(), pg_temp.d(pg_temp.f('caja', p_cod, null, '1', null))) -> 'filas' -> 0 ->> 'caja_id')::uuid $$;
select is(pg_temp.caja_de('BN1'), 'BN1', 'el código exacto va a su caja');
select is(pg_temp.caja_de(' bn1 '), 'bn1', 'y el otro a la suya');
select matches(pg_temp.msg(pg_temp.f('caja', 'Bn1', null, '1', null)), 'varias cajas.*BN1, bn1.*código exacto', 'ambiguo: se rechaza');

-- ============================================================ (a) la apertura no toca inventario ni caja
select matches(pg_temp.msg(pg_temp.f('cuenta', '12', null, '10', null)), 'es de inventario.*Existencia inicial', 'la cuenta de un artículo, aunque no tenga rubro');
select matches(pg_temp.msg(pg_temp.f('cuenta', '11', null, '10', null)), 'usa una fila «caja»', 'la de la caja');
select matches(pg_temp.msg(pg_temp.f('cuenta', '14', null, '10', null)), 'usa una fila «caja»', 'la del banco');
select is(pg_temp.err($$select public.cargar_existencia_inicial('ini', '{"articulo":"PANTER","cantidad":5,"valor":100,"cuenta":"31"}')$$), 'ok',
  'la existencia inicial va por su pantalla contra la puente');
select lives_ok($$select pg_temp.reg('a1', pg_temp.d(pg_temp.f('caja', 'ING', null, '200', null), pg_temp.f('deuda', '15', 'S-001', '80', null)))$$, 'apertura de caja y deuda');
select is(pg_temp.existencias(), '5 / 100.00 / libro 100.00', 'la apertura no movió el inventario');
select is((public.apertura_estado() ->> 'queda')::numeric, 380.00, 'lo que queda en la puente incluye la existencia inicial');

-- ============================================================ un saldo de apertura no tiene recibo
create function pg_temp.imprimir() returns text language sql as $$
  select pg_temp.err(format('select public.imprimir_recibos(array[%L]::uuid[])',
    (select id from app.operacion where org_id = pg_temp.org() and serie = 'AP' and revierte_a is null))) $$;
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000d","role":"authenticated"}', true);
select matches(pg_temp.imprimir(), 'no tiene recibo', 'AUX no lo imprime');
select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
select matches(pg_temp.imprimir(), 'no tiene recibo', 'Contabilidad tampoco');
select is((select count(*) from app.impresion where org_id = pg_temp.org()), 0::bigint, 'no queda ninguna impresión anotada');

-- ============================================================ (b) venta y apertura el mismo día
select lives_ok($$select pg_temp.vender('v1')$$, 'venta después de la apertura');
select is(pg_temp.anular('a1'), 'ok', 'la apertura se anula con una venta viva');
select is(pg_temp.existencias(), '4 / 80.00 / libro 80.00', 'sin tocar el inventario');
select lives_ok($$select pg_temp.reg('a2', pg_temp.d(pg_temp.f('caja', 'ING', null, '200', null), pg_temp.f('deuda', '15', 'S-001', '80', null)))$$, 'se carga otra vez');
select is(pg_temp.anular_venta('v1'), 'ok', 'la venta se anula con una apertura viva');
select is(pg_temp.existencias(), '5 / 100.00 / libro 100.00', 'el artículo vuelve');
select is(pg_temp.saldo('11'), 200.00, 'la caja queda con lo cargado');

-- ============================================================ (c) la deuda inicial se cobra
select is(pg_temp.err(format($$select public.cobrar_pagar_obligacion('c1', '{"obligacion_id":"%s","caja":"ING","importe":30}')$$,
  (select o.id from app.obligacion o join app.obligacion_movimiento m on m.obligacion_id = o.id
   where o.org_id = pg_temp.org() and not exists (select 1 from app.asiento x where x.org_id = o.org_id and x.revierte_a = m.asiento_id)
     and m.clase = 'origen'))), 'ok', 'se cobra una parte');
select is((select string_agg(distinct k.codigo, ',') from app.operacion o join app.operacion_linea l on l.operacion_id = o.id
           join app.concepto k on k.id = l.concepto_id where o.org_id = pg_temp.org() and o.serie = 'RC'), 'DEUDAE', 'con el concepto del uso deuda_entrada');
select is(pg_temp.saldo('15'), 50.00, 'baja lo que debe');
select matches(pg_temp.anular('a2'), 'pagos|movimientos|cobr', 'una deuda cobrada no deja anular la carga');

-- ============================================================ (d) cierre del día y del mes
select public.fijar_destino_cierre('ING', 'BN1');
select is(pg_temp.err(format('select public.anular_recibos(array[%L]::uuid[], %L)',
  (select id from app.operacion where org_id = pg_temp.org() and serie = 'RC' and revierte_a is null), 'error de registro')), 'ok', 'se anula el cobro');
select is(pg_temp.saldo('15') || ' ' || pg_temp.saldo('11'), '80.00 200.00', 'la deuda vuelve entera');
select lives_ok($$select public.precierre_dia('pre', pg_temp.hoy())$$, 'precierre con apertura cargada');
select matches(pg_temp.msg(pg_temp.f('caja', 'ING', null, '1', null)) || public.revisar_apertura(pg_temp.d(pg_temp.f('caja', 'ING', null, '1', null)))::text,
  'precierre', 'en precierre no entra dinero');
select public.registrar_conteo('cnt', (select id from app.caja where org_id = pg_temp.org() and codigo = 'ING'), '{"200":1}', null);
select lives_ok($$select public.cerrar_arqueo((select id from app.arqueo_conteo where org_id = pg_temp.org()), null)$$, 'arqueo de la caja con lo cargado');
select is((select sum(x.importe) from app.cierre_cajas(pg_temp.org(), pg_temp.hoy(), (app.precierre_vigente(pg_temp.org())).id) x), 200.00,
  'al banco pasa lo cargado');
select lives_ok($$select public.cerrar_dia('cie', (app.precierre_vigente(pg_temp.org())).id,
  (select jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', app.fecha_pase(pg_temp.org(), pg_temp.hoy())))
   from app.cierre_cajas(pg_temp.org(), pg_temp.hoy(), (app.precierre_vigente(pg_temp.org())).id) x where x.importe > 0)), pg_temp.flush()$$, 'cierre del día');
select is(pg_temp.saldo('11') || ' ' || pg_temp.saldo('14'), '0.00 200.00', 'la caja queda en cero y el banco con todo');
select matches(pg_temp.anular('a2'), 'precierre|cerrad|negativ|salió', 'con el dinero ya pasado al banco no se anula');
select lives_ok($$select public.cambiar_estado_periodo(id, 'en_revision') from app.periodo where org_id = pg_temp.org() and pg_temp.hoy() between fecha_inicio and fecha_fin$$, 'el mes pasa a revisión');
select lives_ok($$select public.cambiar_estado_periodo(id, 'cerrado') from app.periodo where org_id = pg_temp.org() and pg_temp.hoy() between fecha_inicio and fecha_fin$$, 'y se cierra');
select matches(public.revisar_apertura(pg_temp.d(pg_temp.f('deuda', '15', 'S-001', '1', null)))::text,
  'cerrado', 'en un mes cerrado no se carga');

select * from finish();
rollback;
