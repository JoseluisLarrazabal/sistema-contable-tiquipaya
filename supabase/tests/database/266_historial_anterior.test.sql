-- Historial anterior (solo consulta): filtros, totales con lo anulado fuera, roles, otra organización y que nadie escriba por la API.
begin;
select plan(38);

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol = 'ADM-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol
from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;

insert into app.persona (id, org_id, codigo, nombre, tipo, subcuenta)
values ('cccccccc-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'S-1', 'María Peñaranda Ficticia', 'natural', 1);
insert into app.vehiculo (id, org_id, codigo, modalidad, subcuenta)
values ('dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'V-1', 'hoja_ruta', 1);

-- base, tipo, origen, línea, fecha, número, anulado, nombre, placa, concepto, importe, enlazado
insert into app.anterior_movimiento (org_id, base, tipo, origen_id, linea, fecha, numero, anulado, nombre, placa, concepto, importe, persona_id, vehiculo_id)
select 'aaaaaaaa-0000-0000-0000-000000000001', x.base, x.tipo, x.origen, x.linea, x.fecha::date, x.numero, x.anulado, x.nombre, x.placa, x.concepto, x.importe,
       case when x.enlazado then 'cccccccc-0000-0000-0000-000000000001'::uuid end, case when x.enlazado then 'dddddddd-0000-0000-0000-000000000001'::uuid end
from (values
  (1, 'cobro', 10, 1, '2022-03-01', '000123', false, 'PEÑARANDA FICTICIA MARIA', '1234-ABC', 'HOJA DE RUTA', 20.00, true),
  (1, 'cobro', 10, 2, '2022-03-01', '000123', false, 'PEÑARANDA FICTICIA MARIA', '1234-ABC', 'AHORRO', 5.00, true),
  (2, 'cobro', 10, 1, '2023-05-02', '123', false, 'Gutiérrez Inventado Juan', '999XYZ', 'HOJA DE RUTA', 30.00, false),
  (1, 'cobro', 11, 1, '2023-05-03', '124', true, 'Gutiérrez Inventado Juan', '999XYZ', 'HOJA DE RUTA', 1000.00, false),
  (1, 'cobro', 12, 1, '2023-05-04', '125', false, 'Gutiérrez Inventado Juan', '999XYZ', 'CHALECO', 0.00, false), -- venta a crédito
  (1, 'egreso', 10, 1, '2024-01-10', '7', false, 'Proveedor Supuesto', null, 'SERVICIOS', 12.50, false),
  (3, 'devolucion_ahorro', 10, 1, '2024-02-01', '8', false, 'PEÑARANDA FICTICIA MARIA', '1234-ABC', 'DEVOLUCIÓN', 3.00, true))
  x (base, tipo, origen, linea, fecha, numero, anulado, nombre, placa, concepto, importe, enlazado);
insert into app.anterior_movimiento (org_id, base, tipo, origen_id, linea, fecha, concepto, importe)
values ('bbbbbbbb-0000-0000-0000-000000000001', 1, 'cobro', 1, 1, '2022-01-01', 'DE LA OTRA', 500);
insert into app.anterior_asiento (org_id, base, origen_id, fecha, tipo, numero, glosa, debe, haber, lineas)
values ('aaaaaaaa-0000-0000-0000-000000000001', 1, 1, '2022-03-01', 'INGRESO', '45', 'Cobro del día', 25, 25,
        '[{"cuenta":"1.1","nombre":"CAJA","glosa":null,"debe":25,"haber":0},{"cuenta":"4.1","nombre":"PRÉSTAMOS","glosa":null,"debe":0,"haber":25}]'),
       ('aaaaaaaa-0000-0000-0000-000000000001', 2, 1, '2023-01-01', 'EGRESO', '46', 'Pago ficticio', 10, 10, '[]'),
       ('bbbbbbbb-0000-0000-0000-000000000001', 1, 1, '2022-01-01', 'INGRESO', '1', 'De la otra', 1, 1, '[]');

update app.anterior_movimiento set serie = 'HR' where numero = '000123';
create function pg_temp.c(p_texto text default null, p_anulados boolean default false, p_tipo text default null, p_concepto text default null,
                          p_desde date default null, p_hasta date default null, p_vehiculo uuid default null, p_persona uuid default null) returns jsonb language sql as $$
  select public.anterior_consultar(p_desde, p_hasta, p_tipo, p_concepto, p_texto, p_anulados, p_vehiculo, p_persona) $$;
grant execute on function pg_temp.como(text), pg_temp.c(text, boolean, text, text, date, date, uuid, uuid) to authenticated;

set local role authenticated;
select pg_temp.como('CON');

select is(pg_temp.c() - 'filas', '{"total": 6, "anulados": 1, "ingresos": 55.00, "egresos": 12.50, "devoluciones": 3.00}'::jsonb,
  'totales: lo anulado no suma ni se lista, y la devolución va aparte');
select is(jsonb_array_length(pg_temp.c() -> 'filas'), 6, 'seis filas sin lo anulado');
select is(pg_temp.c(p_anulados => true) - 'filas', '{"total": 7, "anulados": 1, "ingresos": 55.00, "egresos": 12.50, "devoluciones": 3.00}'::jsonb,
  'con anulados se listan, pero los importes no cambian');
select is((select array_agg(f ->> 'fecha') from jsonb_array_elements(pg_temp.c() -> 'filas') f),
  array['2024-02-01', '2024-01-10', '2023-05-04', '2023-05-02', '2022-03-01', '2022-03-01'], 'de lo más nuevo a lo más viejo');
select is((select array_agg((f ->> 'origen_id') || '.' || (f ->> 'linea')) from jsonb_array_elements(public.anterior_consultar(p_pagina => 3, p_limite => 2) -> 'filas') f),
  array['10.1', '10.2'], 'paginación');
select ok(not (pg_temp.c() -> 'filas' -> 0) ? 'org_id', 'la fila no lleva la organización');
select is((pg_temp.c(p_desde => '2023-01-01', p_hasta => '2023-12-31') ->> 'total')::int, 2, 'por fechas');
select is((pg_temp.c(p_tipo => 'egreso') ->> 'total')::int, 1, 'por tipo');
select is((pg_temp.c(p_concepto => 'HOJA DE RUTA') ->> 'ingresos')::numeric, 50.00, 'por concepto');
select is((pg_temp.c('maria penaranda') ->> 'total')::int, 3, 'por nombre, sin tildes ni orden');
select is((pg_temp.c('GUTIÉRREZ') ->> 'total')::int, 2, 'por nombre, con tilde y mayúsculas');
select is((pg_temp.c('1234 abc') ->> 'total')::int, 3, 'por placa, escrita de otra forma');
select is((pg_temp.c('123') ->> 'total')::int, 4, 'un número: el recibo 123 (con y sin ceros, de dos bases) y las placas que lo contienen');
select is((pg_temp.c('hr-123') ->> 'total')::int, 2, 'el recibo con su serie, como lo muestran las pantallas');
select is((pg_temp.c('NR 123') ->> 'total')::int, 0, 'la serie tiene que ser la del recibo');
select is((pg_temp.c('7') ->> 'total')::int, 1, 'un número corto es solo el recibo, no las placas');
select is((pg_temp.c('100%') ->> 'total')::int, 0, 'el comodín se busca como letra');
select is((pg_temp.c(p_vehiculo => 'dddddddd-0000-0000-0000-000000000001') ->> 'total')::int, 3, 'por vehículo');
select is((pg_temp.c(p_persona => 'cccccccc-0000-0000-0000-000000000001', p_tipo => 'cobro') ->> 'total')::int, 2, 'por persona y tipo');
select throws_ok($$select pg_temp.c(p_desde => '2024-01-01', p_hasta => '2023-01-01')$$, 'P0001', null, 'fechas al revés');
select throws_ok($$select pg_temp.c(p_tipo => 'otro')$$, 'P0001', null, 'tipo desconocido');
select throws_ok($$select public.anterior_consultar(p_limite => 5001)$$, 'P0001', null, 'página demasiado grande');

select is((select jsonb_agg(r) from jsonb_array_elements(public.anterior_resumen(p_desde => '2023-01-01', p_hasta => '2023-12-31')) r),
  '[{"anio": 2023, "tipo": "cobro", "concepto": "CHALECO", "lineas": 1, "importe": 0.00},
    {"anio": 2023, "tipo": "cobro", "concepto": "HOJA DE RUTA", "lineas": 1, "importe": 30.00}]'::jsonb, 'resumen por año y concepto, sin lo anulado');
select is(public.anterior_opciones(), '{"conceptos": ["AHORRO", "CHALECO", "DEVOLUCIÓN", "HOJA DE RUTA", "SERVICIOS"], "primera": "2022-03-01", "ultima": "2024-02-01"}'::jsonb,
  'opciones: solo lo de la organización');

select is(public.anterior_asientos() - 'filas', '{"total": 2, "debe": 35.00, "haber": 35.00}'::jsonb, 'asientos y sus totales');
select is(public.anterior_asientos(p_texto => 'prestamos') -> 'filas' -> 0 ->> 'numero', '45', 'busca en las líneas, sin tildes');
select is((public.anterior_asientos(p_texto => '46') ->> 'total')::int, 1, 'busca por número');
select is((public.anterior_asientos(p_desde => '2023-01-01') ->> 'total')::int, 1, 'asientos por fecha');

-- Roles.
select is((select count(*)::int from app.anterior_movimiento), 7, 'CON lee la tabla de su organización');
select pg_temp.como('VEN');
select is((pg_temp.c() ->> 'total')::int, 6, 'el delegado consulta');
select pg_temp.como('FIS');
select is((public.anterior_asientos() ->> 'total')::int, 2, 'Fiscalización consulta');
select pg_temp.como('AUX');
select throws_ok($$select public.anterior_consultar()$$, '42501', null, 'la auxiliar no consulta');
select is_empty($$select 1 from app.anterior_movimiento union all select 1 from app.anterior_asiento$$, 'ni lee las tablas');
select pg_temp.como('SEC');
select throws_ok($$select public.anterior_resumen()$$, '42501', null, 'la secretaria no consulta');

-- Otra organización.
select pg_temp.como('ADM-B');
select is((pg_temp.c(p_vehiculo => 'dddddddd-0000-0000-0000-000000000001') ->> 'total')::int, 0, 'B no ve lo de A ni pidiendo su vehículo');
select is((select array_agg(concepto) from app.anterior_movimiento), array['DE LA OTRA'], 'B lee solo lo suyo');

-- Nadie escribe.
select pg_temp.como('ADM');
select throws_ok($$update app.anterior_movimiento set importe = 1$$, '42501', null, 'ADM no cambia movimientos');
select throws_ok($$delete from app.anterior_asiento$$, '42501', null, 'ADM no borra asientos');

select * from finish();
rollback;
