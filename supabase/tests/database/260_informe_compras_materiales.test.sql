begin;
select plan(29);

-- Informe «Compras de materiales por periodo» y la compra al contado con número de egreso y comprobante (31-dic, puntos 5 a 7).
-- Informe: solo compras (al contado y por pagar), anuladas de las dos formas, bordes de fecha,
-- filtro, páginas, roles y que el total cuadre con lo que entró al stock. El «hoy» se fija paso a paso.
create function pg_temp.dia(p date) returns void language plpgsql as $$
begin execute format('create or replace function app.hoy(p_org uuid) returns date language sql stable as %L', format('select %L::date', p)); end $$;

create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.dia('2027-05-28');
select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo'), ('11', 'Caja Bs', 'deudora', 'activo'), ('12', 'Inventario panters', 'deudora', 'activo'),
  ('13', 'Inventario letreros', 'deudora', 'activo'), ('2', 'Pasivo', 'acreedora', 'pasivo'), ('21', 'Proveedores', 'acreedora', 'pasivo'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio'), ('31', 'Saldos iniciales', 'acreedora', 'patrimonio'),
  ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Venta de panters', 'acreedora', 'ingreso'), ('42', 'Venta de letreros', 'acreedora', 'ingreso'),
  ('43', 'Sobrantes', 'acreedora', 'ingreso'), ('5', 'Gastos', 'deudora', 'gasto'), ('51', 'Costo panters', 'deudora', 'gasto'),
  ('52', 'Costo letreros', 'deudora', 'gasto')) v (codigo, nombre, nat, clase)
order by length(v.codigo), v.codigo;
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'EG', 'MV']) s;
select public.guardar_caja('CAJ', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.guardar_centro_costo('BC', 'Bolsa Común', '2027-01-01');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.guardar_concepto('SALDO', 'Saldo inicial de caja', 'aporte_patrimonial', 'MV', null, false, true);
select public.guardar_regla('SALDO', 'entrada', null, '2027-01-01',
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"31","importe":"total"}]');
select public.registrar_ingreso('saldo', '{"concepto":"SALDO","importe":5000,"pagador":"Apertura","glosa":"saldo inicial","fondo":null}');

create temp table ids (k text primary key, v uuid);
create temp table res (k text primary key, j jsonb);
insert into ids select 'prov', public.guardar_persona(null, 'P-001', 'Proveedora Ficticia', '1234567', 'natural');
select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":60,"cuenta_inventario":"12","cuenta_venta":"41","cuenta_costo":"51"}');
select public.crear_articulo('{"codigo":"LETRERO","nombre":"Letrero","precio":60,"cuenta_inventario":"13","cuenta_venta":"42","cuenta_costo":"52"}');
select public.cargar_existencia_inicial('ini', '{"articulo":"PANTER","cantidad":10,"valor":200,"cuenta":"31"}');

create function pg_temp.comprar(p_k text, p_forma text, p_lineas jsonb, p_mas jsonb default '{}') returns void language sql as $$
  insert into res values (p_k, public.comprar_articulos(p_k, jsonb_build_object('forma', p_forma, 'lineas', p_lineas) || p_mas
    || case when p_forma = 'credito' then jsonb_build_object('cuenta', '21', 'persona_id', (select v from ids where k = 'prov')) else '{}'::jsonb end)) $$;
create function pg_temp.lin(p_art text, p_cant int, p_importe numeric) returns jsonb language sql as $$
  select jsonb_build_object('articulo', p_art, 'cantidad', p_cant, 'importe', p_importe) $$;
create function pg_temp.id(p_k text, p_campo text) returns uuid language sql as $$ select (j ->> p_campo)::uuid from res where k = p_k $$;

-- Del mes anterior: se anula el 10.
select pg_temp.dia('2027-05-31');
select pg_temp.comprar('vieja', 'contado', jsonb_build_array(pg_temp.lin('PANTER', 2, 40)));
select pg_temp.dia('2027-06-10');
select pg_temp.como('ADM');
select pg_temp.comprar('c1', 'contado', jsonb_build_array(pg_temp.lin('PANTER', 3, 100), pg_temp.lin('LETRERO', 2, 50)),
  jsonb_build_object('persona_id', (select v from ids where k = 'prov'), 'respaldo', 'Factura 15'));
select pg_temp.comprar('c2', 'contado', jsonb_build_array(pg_temp.lin('LETRERO', 1, 30))); -- sin proveedor ni respaldo
select pg_temp.comprar('cr1', 'credito', jsonb_build_array(pg_temp.lin('PANTER', 5, 150)), '{"respaldo":"Nota 9"}');
select pg_temp.comprar('anc', 'contado', jsonb_build_array(pg_temp.lin('PANTER', 1, 99)));
select pg_temp.comprar('anr', 'credito', jsonb_build_array(pg_temp.lin('LETRERO', 4, 77)));
select public.anular_recibos(array[pg_temp.id('anc', 'operacion_id')], 'error de registro');
select public.anular_asiento_obligacion(pg_temp.id('anr', 'asiento_id'), 'error de registro');
select public.anular_recibos(array[pg_temp.id('vieja', 'operacion_id')], 'error de registro');
-- Comprada el 11 y anulada el 12.
select pg_temp.dia('2027-06-11');
select pg_temp.comprar('cr2', 'credito', jsonb_build_array(pg_temp.lin('PANTER', 1, 45)));
select pg_temp.dia('2027-06-12');
select public.anular_asiento_obligacion(pg_temp.id('cr2', 'asiento_id'), 'error de registro');
-- El 15: una venta y un conteo, que no son compras.
select pg_temp.dia('2027-06-15');
select pg_temp.como('CON');
select public.vender('v1', '{"lineas":[{"articulo":"PANTER","cantidad":2}],"total":120}');
select public.ajustar_existencia('aj', jsonb_build_object('articulo', 'PANTER', 'contadas', e.cantidad + 1, 'quedan', e.cantidad,
  'motivo', 'Conteo de junio', 'respaldo', 'Acta 4', 'cuenta', '43', 'fondo', 'BC'))
from app.existencia e join app.concepto k on k.id = e.concepto_id where k.codigo = 'PANTER';
select pg_temp.flush();

create function pg_temp.inf(p_desde date, p_hasta date, p_art text default null, p_pagina int default 1, p_por int default 1000) returns jsonb
language sql as $$ select public.informe_compras_materiales(p_desde, p_hasta, p_art, p_pagina, p_por) $$;
create function pg_temp.cifras(j jsonb) returns text language sql as $$
  select concat_ws(' ', j ->> 'lineas', j ->> 'anuladas', (j ->> 'cantidad')::int, (j ->> 'bs')::numeric(18, 2)) $$;
create function pg_temp.filas(j jsonb) returns text language sql as $$
  select string_agg(concat_ws(' ', x ->> 'articulo', x ->> 'forma', x ->> 'cantidad', (x ->> 'costo')::numeric(18, 2), (x ->> 'unitario')::numeric(18, 2),
    coalesce(x ->> 'persona', '—'), coalesce(x ->> 'respaldo', '—'), case when (x ->> 'anulado')::boolean then 'ANULADA' end,
    case when x ->> 'anula' is not null then 'resta' end), '; ' order by n)
  from jsonb_array_elements(j -> 'filas') with ordinality t (x, n) $$;
-- Lo que entró y lo que salió del stock en el periodo, según la hoja de stock.
create function pg_temp.stock(p_desde date, p_hasta date) returns text language sql as $$
  select concat_ws(' ', sum(entro_valor)::numeric(18, 2), sum(salio_valor)::numeric(18, 2)) from public.materiales_periodo(p_desde, p_hasta) $$;

grant execute on all functions in schema pg_temp to authenticated;
grant select on quien, ids, res to authenticated;
set local role authenticated;
select pg_temp.como('ADM');

select is(pg_temp.filas(pg_temp.inf('2027-06-10', '2027-06-10')),
  'LETRERO contado 2 50.00 25.00 Proveedora Ficticia Factura 15; LETRERO contado 1 30.00 30.00 — —; '
  || 'LETRERO credito 4 77.00 19.25 Proveedora Ficticia — ANULADA; PANTER contado -2 -40.00 20.00 — — resta; '
  || 'PANTER contado 3 100.00 33.33 Proveedora Ficticia Factura 15; PANTER credito 5 150.00 30.00 Proveedora Ficticia Nota 9; '
  || 'PANTER contado 1 99.00 99.00 — — ANULADA',
  'una línea por artículo comprado; la anulada del día sale una sola vez y la de una compra anterior, en negativo');
select is(pg_temp.cifras(pg_temp.inf('2027-06-10', '2027-06-10')), '7 2 9 290.00', 'las anuladas no suman');
select is((select string_agg(format('%s %s %s', x ->> 'nombre', x ->> 'cantidad', (x ->> 'bs')::numeric(18, 2)), '; ')
  from jsonb_array_elements(pg_temp.inf('2027-06-10', '2027-06-10') -> 'grupos') x), 'Letrero 3 80.00; Panter 6 210.00', 'subtotal por artículo');
select is((select string_agg(x ->> 'recibo', ',' order by x ->> 'recibo') from jsonb_array_elements(pg_temp.inf('2027-06-10', '2027-06-10', 'PANTER') -> 'filas') x
  where x ->> 'forma' = 'credito'), (select (j ->> 'referencia') from res where k = 'cr1'), 'la compra por pagar lleva el código de la deuda');
select is((select count(*)::int from jsonb_array_elements(pg_temp.inf('2027-06-10', '2027-06-10') -> 'filas') x where x ->> 'recibo' like 'EG %' or x ->> 'recibo' like 'MV %'),
  5, 'al contado, el número del recibo de caja');

-- El total cuadra con las entradas por compra del stock: 330 entraron y 40 salieron al anular la compra de mayo.
select is(pg_temp.stock('2027-06-10', '2027-06-10'), '330.00 40.00', 'lo que dice la hoja de stock');
select is(pg_temp.cifras(pg_temp.inf('2027-05-31', '2027-06-10')), '7 3 11 330.00', 'con la compra de mayo dentro: tachada, sin línea negativa');
select is(split_part(pg_temp.stock('2027-05-31', '2027-06-10'), ' ', 1), '330.00', 'igual que las entradas del stock en ese periodo');

-- Bordes de fecha: comprada el 11, anulada el 12.
select is(pg_temp.cifras(pg_temp.inf('2027-06-11', '2027-06-11')), '1 0 1 45.00', 'al 11 todavía no estaba anulada');
select is(pg_temp.cifras(pg_temp.inf('2027-06-11', '2027-06-12')), '1 1 0 0.00', 'con el 12 dentro, tachada');
select is(pg_temp.cifras(pg_temp.inf('2027-06-12', '2027-06-12')), '1 0 -1 -45.00', 'solo el 12, resta en su fecha');

-- Ni la existencia inicial, ni la venta, ni el conteo.
select is(pg_temp.cifras(pg_temp.inf('2027-05-28', '2027-05-28')) || ' / ' || pg_temp.cifras(pg_temp.inf('2027-06-15', '2027-06-15')),
  '0 0 0 0.00 / 0 0 0 0.00', 'solo compras');

select is(pg_temp.cifras(pg_temp.inf('2027-06-10', '2027-06-10', 'LETRERO')) || ' ' || jsonb_array_length(pg_temp.inf('2027-06-10', '2027-06-10', 'LETRERO') -> 'articulos'),
  '3 1 3 80.00 2', 'filtro por artículo; las opciones no se achican');
select is(pg_temp.cifras(pg_temp.inf('2027-06-10', '2027-06-10', null, 2, 5)) || ' ' || jsonb_array_length(pg_temp.inf('2027-06-10', '2027-06-10', null, 2, 5) -> 'filas'),
  '7 2 9 290.00 2', 'los totales son de todo el periodo aunque se pida una página');

-- Roles: los mismos que ven el costo.
select pg_temp.como('VEN');
select is(pg_temp.cifras(pg_temp.inf('2027-06-10', '2027-06-10')), '7 2 9 290.00', 'VEN lo ve');
select pg_temp.como('AUX');
select throws_ok($$select public.informe_compras_materiales('2027-06-01', '2027-06-15')$$, '42501', null, 'AUX no');
select pg_temp.como('ADM-B');
select is(pg_temp.cifras(pg_temp.inf('2027-05-01', '2027-06-15')), '0 0 0 0.00', 'otra organización no ve nada');

-- ============================================================ la compra al contado es un egreso con comprobante
reset role;
select pg_temp.como('ADM');
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.imp(p uuid) returns jsonb language sql as $$ select public.imprimir_recibos(array[p]) -> 0 $$;

select is((select string_agg(distinct o.serie, ',') || ' ' || count(*) from app.operacion o join app.inventario_envio e on e.org_id = o.org_id and e.operacion_id = o.id
  where o.org_id = pg_temp.org() and o.sentido = 'salida' and o.revierte_a is null), 'EG 4', 'las compras al contado toman la serie de egresos');
select is((select o.serie from app.operacion o join res r on o.id = (r.j ->> 'operacion_id')::uuid where r.k = 'c1'), 'EG', 'con su número EG');
select is((select string_agg(distinct o.serie, ',') from app.operacion o where o.org_id = pg_temp.org() and o.sentido = 'entrada' and app.es_venta(o.org_id, o.id)), 'MV',
  'la venta sigue en MV');
select is(concat_ws(' / ', pg_temp.imp(pg_temp.id('c1', 'operacion_id')) ->> 'egreso', pg_temp.imp(pg_temp.id('c1', 'operacion_id')) ->> 'beneficiario',
    pg_temp.imp(pg_temp.id('c1', 'operacion_id')) ->> 'glosa', jsonb_array_length(pg_temp.imp(pg_temp.id('c1', 'operacion_id')) -> 'lineas')),
  'true / Proveedora Ficticia / Compra de materiales / 2',
  'el comprobante dice a quién y trae todos los artículos; con varios, la glosa impresa no los repite');
select is((select string_agg((x ->> 'cantidad')::float8 || ' × ' || (x ->> 'precio')::float8 || ' = ' || (x ->> 'importe')::float8, '; ' order by x ->> 'concepto_codigo')
  from jsonb_array_elements(pg_temp.imp(pg_temp.id('c1', 'operacion_id')) -> 'lineas') x),
  (select string_agg(l.cantidad::float8 || ' × ' || round(l.importe / l.cantidad, 2)::float8 || ' = ' || l.importe::float8, '; ' order by k.codigo)
  from app.operacion_linea l join app.concepto k on k.id = l.concepto_id where l.operacion_id = pg_temp.id('c1', 'operacion_id')),
  'con el precio de cada unidad, no el total de la línea');
select is((select count(*)::int from jsonb_array_elements(public.informe_movimientos('egresos', '2027-06-10', '2027-06-10') -> 'filas') x
  where x ->> 'concepto' in ('PANTER', 'LETRERO')), 5, 'y salen en el informe de egresos, con la anulada');
select is((select string_agg(x, ', ' order by x) from app.operacion_detalle d, regexp_split_to_table(replace(d.glosa, 'Compra de ', ''), ', ') x
  where d.operacion_id = pg_temp.id('c1', 'operacion_id')), -- el orden de las líneas lo pone la compra (por id de artículo): se comparan ordenadas
  '2 × Letrero, 3 × Panter', 'la glosa guardada (informes y asiento) sí dice qué se compró');

-- Una compra anterior al cambio: serie MV y sin detalle. Se imprime como comprobante de egreso.
create or replace function app.serie_compra(p_org uuid, p_sentido text, p_con_destino boolean, p_conceptos uuid[], p_serie text) returns text
language sql stable as $$ select p_serie $$;
insert into ids select 'mv', app.registrar_operacion('{"idempotency_key":"antigua","sentido":"salida","caja":"CAJ","numero_externo":"Nota vieja","lineas":[{"concepto":"PANTER","cantidad":1,"importe":20}]}', false);
select app.contabilizar_operacion((select v from ids where k = 'mv'));
insert into app.inventario_envio (org_id, clave, huella, operacion_id, importe) select pg_temp.org(), 'antigua', 'x', v, 20 from ids where k = 'mv';
select pg_temp.flush();
select is(concat_ws(' / ', (select serie from app.operacion where id = (select v from ids where k = 'mv')),
    pg_temp.imp((select v from ids where k = 'mv')) ->> 'egreso', pg_temp.imp((select v from ids where k = 'mv')) ->> 'glosa',
    pg_temp.imp((select v from ids where k = 'mv')) ->> 'respaldo'),
  'MV / true / Compra de 1 × Panter / Nota vieja', 'la compra antigua se reimprime como egreso');

-- El botón del asiento: se ofrece, a cada rol que ve asientos, exactamente lo que imprimir_recibos le acepta.
create function pg_temp.imprime(p uuid) returns boolean language plpgsql as $$
begin perform public.imprimir_recibos(array[p]); return true; exception when others then return false; end $$;
create function pg_temp.difiere() returns setof text language plpgsql as $$
declare r text; o app.operacion;
begin
  foreach r in array array['ADM', 'CON', 'VEN', 'FIS'] loop
    perform pg_temp.como(r);
    for o in select * from app.operacion where org_id = pg_temp.org() loop
      if (app.recibo_del_asiento(o.org_id, o.id) is not null) <> pg_temp.imprime(o.id) then return next r || ' ' || o.serie || ' ' || o.numero; end if;
    end loop;
  end loop;
  perform pg_temp.como('ADM');
end $$;
select is_empty('select pg_temp.difiere()', 'el botón del asiento = lo que cada rol puede imprimir');
select ok((select count(*) filter (where app.recibo_del_asiento(o.org_id, o.id) is not null) > 0
       and count(*) filter (where app.recibo_del_asiento(o.org_id, o.id) is null) > 0
  from app.operacion o where o.org_id = pg_temp.org()), 'y hay de las dos clases');
select is((select public.asiento_ficha(a.id) -> 'recibo' ->> 'egreso' from app.asiento a where a.org_id = pg_temp.org()
  and a.operacion_id = pg_temp.id('c1', 'operacion_id')), 'true', 'el asiento de la compra ofrece el comprobante');
select is((select count(*)::int from app.asiento a where a.org_id = pg_temp.org() and a.operacion_id is null and public.asiento_ficha(a.id) ? 'recibo'), 0,
  'un asiento sin operación no ofrece nada');

select * from finish();
rollback;
