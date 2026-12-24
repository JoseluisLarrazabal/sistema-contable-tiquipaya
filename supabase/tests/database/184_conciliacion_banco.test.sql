begin;
select no_plan();

-- BAN-03, BAN-04 y BAN-05: relacionar el extracto con los libros, explicar lo que falta y cerrar la conciliación. Incluye T11 (docs/entrega/qa/QA-01-trazabilidad.md).
create temp table dia (d date);
insert into dia values ('2027-06-16');
grant select on dia to authenticated;
create function app.hoy_prueba() returns date language sql stable security definer set search_path = '' as $$ select d from pg_temp.dia $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select app.hoy_prueba() $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('CON-B', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja', 'deudora', 'activo', true), ('12', 'Banco general', 'deudora', 'activo', true), ('13', 'Banco dos', 'deudora', 'activo', true),
  ('14', 'Banco tres', 'deudora', 'activo', true), ('15', 'Banco cuatro', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Aportes', 'acreedora', 'ingreso', true),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Limpieza', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC', 'TR']) s;
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
insert into ids select 'ing', id from app.caja where codigo = 'ING';
insert into ids select 'bco', public.guardar_cuenta_bancaria('BCO', 'Banco Uno', 'Banco Ficticio', '100-1', 'BOB', '12');
insert into ids select 'bc3', public.guardar_cuenta_bancaria('BC3', 'Banco Tres', 'Banco Ficticio', '100-3', 'BOB', '14');
insert into ids select 'bc4', public.guardar_cuenta_bancaria('BC4', 'Banco Cuatro', 'Banco Ficticio', '100-4', 'BOB', '15');
insert into ids select 'bc2', public.guardar_cuenta_bancaria('BC2', 'Banco Dos', 'Banco Ficticio', '100-2', 'BOB', '13');
select public.guardar_concepto('APORTE', 'Aporte', 'ingreso_libre', 'RC', null, false, true, true, '{CON}');
select public.guardar_concepto('LIMP', 'Limpieza', 'egreso', 'EG', null, false, true, true, '{ADM,CON}');
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('APORTE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('LIMP', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, '2027-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","cuenta":"51","importe":"diferencia_cambio"}]');

-- Los libros: depósitos al banco y un pago por transferencia. Guardan su id con su clave y devuelven el reloj al 21-jul.
create function pg_temp.dep(p_k text, p_dia date, p_importe numeric, p_de text default 'ING', p_a text default 'BCO') returns void language plpgsql as $$
begin
  update dia set d = p_dia;
  insert into ids values (p_k, (public.registrar_traspaso(p_k, jsonb_build_object('origen', p_de, 'destino', p_a, 'importe', p_importe, 'referencia', 'Boleta ' || p_k, 'glosa', 'Depósito'), true) ->> 'operacion_id')::uuid);
  update dia set d = '2027-07-21';
end $$;
create function pg_temp.pago(p_k text, p_dia date, p_importe numeric) returns void language plpgsql as $$
begin
  update dia set d = p_dia;
  insert into ids values (p_k, (public.registrar_egreso(p_k, jsonb_build_object('caja', 'BCO', 'concepto', 'LIMP', 'importe', p_importe, 'fondo', null, 'beneficiario', 'Empresa ' || p_k,
    'glosa', 'Limpieza', 'respaldo', 'Cheque ' || p_k), true) ->> 'operacion_id')::uuid);
  update dia set d = '2027-07-21';
end $$;
-- El banco: una fila del extracto, con el nombre de su número de operación.
create function pg_temp.ext(p_k text, p_dia date, p_importe numeric, p_saldo numeric default null, p_caja text default 'bco') returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.cargar_extracto(pg_temp.v(p_caja), 'prueba ' || p_k, jsonb_build_array(jsonb_build_object('fecha', p_dia, 'descripcion', 'Mov ' || p_k, 'numero_operacion', p_k, 'importe', p_importe, 'saldo', p_saldo)), true, md5(p_k));
  if not (v ->> 'aplicado')::boolean then return v ->> 'errores'; end if;
  insert into ids select 'e-' || p_k, m.id from app.extracto_mov m where m.numero_operacion = p_k and m.caja_id = pg_temp.v(p_caja) and m.anulada_por is null;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.e(p_corte date, p_caja text default 'bco') returns jsonb language sql as $$ select public.conciliacion_banco(pg_temp.v(p_caja), p_corte) $$;
create function pg_temp.rel(p_movs text[], p_ops text[]) returns text language plpgsql as $$
begin
  insert into ids select 'g-' || p_movs[1] || p_ops[1], public.relacionar_banco(pg_temp.v('bco'), array(select pg_temp.v(x) from unnest(p_movs) x), array(select pg_temp.v(x) from unnest(p_ops) x));
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;

select pg_temp.como('CON');
update dia set d = '2027-06-01';
select public.registrar_ingreso('i1', '{"concepto":"APORTE","importe":50000,"fondo":null,"pagador":"Aporte inicial"}');

-- ============================================================ T11: libros 15.000, extracto 14.500, 500 en tránsito
select pg_temp.dep('d1', '2027-06-01', 10000), pg_temp.dep('d2', '2027-06-05', 4500), pg_temp.dep('d3', '2027-06-30', 500);
select is(pg_temp.ext('1', '2027-06-01', 10000, 10000), 'ok', 'el banco abona el primer depósito');
select is(pg_temp.ext('2', '2027-06-07', 4500, 14500), 'ok', 'y el segundo, dos días después');
select is((pg_temp.e('2027-06-30') ->> 'saldo_libros')::numeric, 15000.00, 'los libros dicen 15.000');
select is((pg_temp.e('2027-06-30') ->> 'saldo_banco')::numeric, 14500.00, 'el banco dice 14.500');
select matches(pg_temp.err($$select public.cerrar_conciliacion_banco(pg_temp.v('bco'), '2027-06-30', 14500)$$), '^P0001: Faltan explicar 4 movimientos', 'sin relacionar no se cierra: dos del banco y dos depósitos de hace más de una semana');
select is(public.relacionar_banco_auto(pg_temp.v('bco'), '2027-06-30'), 2, 'relaciona solo los dos que coinciden');
select is(public.relacionar_banco_auto(pg_temp.v('bco'), '2027-06-30'), 0, 'y repetirlo no hace nada');
select results_eq($$select l ->> 'comprobante', (l ->> 'importe')::numeric, l ->> 'tipo' from jsonb_array_elements(pg_temp.e('2027-06-30') -> 'libros') l$$,
  $$values ('TR-2027-000003', 500.00, 'transito')$$, 'queda el depósito de 500, propuesto como en tránsito');
select is(pg_temp.e('2027-06-30') -> 'banco', '[]'::jsonb, 'del banco no queda nada');
select matches(pg_temp.err($$select public.cerrar_conciliacion_banco(pg_temp.v('bco'), '2027-06-30', 14600)$$), '^P0001: Queda una diferencia de 100,00 sin explicar', 'con otro saldo del banco hay diferencia');
select is(pg_temp.err($$insert into ids select 'c1', public.cerrar_conciliacion_banco(pg_temp.v('bco'), '2027-06-30', 14500)$$), 'ok', 'T11: con los 500 en tránsito la diferencia es cero y se cierra');
select is((public.conciliacion_banco_cerrada(pg_temp.v('c1')) ->> 'total_libros')::numeric, 500.00, 'la conciliación cerrada guarda la partida');
select is((select sum(debe) from app.asiento_linea where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 65000.00, 'conciliar no crea ningún asiento');

-- ============================================================ con la conciliación cerrada
update dia set d = '2027-07-21';
select matches(pg_temp.ext('3', '2027-06-30', 77), 'está cerrada hasta el 30/06/2027', 'no se carga el extracto de esas fechas');
select matches(pg_temp.err($$select public.anular_extracto_mov(pg_temp.v('e-2'), 'error')$$), '^P0001: La conciliación de esta cuenta está cerrada', 'ni se anula');
select matches(pg_temp.err($$select public.deshacer_relacion_banco((select id from app.banco_grupo order by created_at limit 1), 'error')$$), '^P0001: La conciliación de esta cuenta está cerrada', 'ni se deshace una relación');
select matches(pg_temp.err($$select public.cerrar_conciliacion_banco(pg_temp.v('bco'), '2027-06-30', 14500)$$), '^P0001: Esta cuenta ya está conciliada hasta el 30/06/2027', 'ni se cierra dos veces');
select is(pg_temp.ext('4', '2027-07-02', 500, 15000), 'ok', 'lo de julio sí entra');
select is(pg_temp.rel(array['e-4'], array['d3']), 'ok', 'y el depósito en tránsito se relaciona con el abono de julio');
select results_eq($$select l ->> 'tipo' from jsonb_array_elements(pg_temp.e('2027-06-30') -> 'libros') l$$, $$values ('despues')$$, 'a junio sigue pendiente: el banco lo registró después');
select is(pg_temp.e('2027-07-20') -> 'libros', '[]'::jsonb, 'a julio ya no');

-- ============================================================ BAN-03: uno con varios y varios con uno
select pg_temp.dep('d5', '2027-07-05', 300), pg_temp.dep('d6', '2027-07-05', 200), pg_temp.pago('p1', '2027-07-06', 80);
select is(pg_temp.ext('5', '2027-07-05', 500), 'ok', 'el banco abona dos depósitos juntos');
select is(pg_temp.ext('6', '2027-07-06', -50), 'ok', 'y parte un pago');
select is(pg_temp.ext('7', '2027-07-07', -30), 'ok', 'en dos cargos');
select matches(pg_temp.rel(array['e-5'], array['d5']), '^P0001: Las sumas no coinciden: 500,00 en el banco y 300,00 en los libros', 'si las sumas no coinciden no se relaciona');
select is(pg_temp.rel(array['e-5'], array['d5', 'd6']), 'ok', 'uno del banco con dos de los libros');
select is(pg_temp.rel(array['e-6', 'e-7'], array['p1']), 'ok', 'dos del banco con uno de los libros');
select matches(pg_temp.rel(array['e-6', 'e-7'], array['p1']), '^P0001: Alguno de los movimientos ya está relacionado', 'nada se relaciona dos veces');
select matches(pg_temp.rel(array['e-5'], array[]::text[]), '^P0001: Marca al menos dos', 'uno solo no es una relación');
select matches(pg_temp.err($$select public.anular_extracto_mov(pg_temp.v('e-5'), 'error')$$), '^P0001: Este movimiento ya está relacionado', 'lo relacionado no se anula sin deshacer');
select matches(pg_temp.err($$select public.deshacer_relacion_banco(pg_temp.v('g-e-5d5'), '')$$), '^P0001: el campo el motivo es obligatorio', 'deshacer pide el motivo');
select is(pg_temp.err($$select public.deshacer_relacion_banco(pg_temp.v('g-e-5d5'), 'Me equivoqué')$$), 'ok', 'se deshace con motivo');
select matches(pg_temp.err($$select public.deshacer_relacion_banco(pg_temp.v('g-e-5d5'), 'Otra vez')$$), '^P0001: Esta relación ya se deshizo', 'una sola vez');
select is(jsonb_array_length(pg_temp.e('2027-07-20') -> 'libros'), 2, 'y los dos depósitos vuelven a quedar pendientes');
delete from ids where k = 'g-e-5d5';
select is(pg_temp.rel(array['e-5'], array['d5', 'd6']), 'ok', 'y se pueden relacionar de nuevo');
select matches(pg_temp.err($$select public.relacionar_banco(pg_temp.v('ing'), array[pg_temp.v('e-5')], array[pg_temp.v('d5')])$$), '^P0001: Caja principal no es una cuenta de banco', 'una caja de efectivo no se concilia');
select matches(pg_temp.err($$select public.relacionar_banco(pg_temp.v('bc2'), array[pg_temp.v('e-5')], array[pg_temp.v('d5')])$$), '^P0002: Alguno de los movimientos ya no está en esta cuenta', 'ni con movimientos de otra cuenta');

-- Una anulación se relaciona con su original; dos importes iguales no se adivinan.
select pg_temp.dep('d7', '2027-07-08', 60);
select public.anular_recibos(array[pg_temp.v('d7')], 'Depósito que no se hizo') is not null;
select is(public.relacionar_banco_auto(pg_temp.v('bco'), '2027-07-20'), 1, 'el depósito anulado se cancela con su anulación');
select pg_temp.dep('da', '2027-07-09', 90), pg_temp.dep('db', '2027-07-09', 90);
select is(pg_temp.ext('8', '2027-07-09', 90), 'ok', 'el banco abona uno de dos iguales');
select is(public.relacionar_banco_auto(pg_temp.v('bco'), '2027-07-20'), 0, 'con dos candidatos no elige');
select is(pg_temp.rel(array['e-8'], array['da']), 'ok', 'lo elige la persona');
-- Un traspaso entre dos bancos se concilia una vez en cada cuenta.
select pg_temp.dep('dd', '2027-07-10', 1000, 'BCO', 'BC2');
select is(pg_temp.ext('9', '2027-07-10', -1000), 'ok', 'sale de un banco');
select is(pg_temp.ext('10', '2027-07-10', 1000, 1000, 'bc2'), 'ok', 'y entra al otro');
select is(public.relacionar_banco_auto(pg_temp.v('bco'), '2027-07-20') + public.relacionar_banco_auto(pg_temp.v('bc2'), '2027-07-20'), 2, 'se relaciona en las dos cuentas');

-- ============================================================ BAN-04: partidas
select is(pg_temp.ext('11', '2027-07-12', -12), 'ok', 'una comisión que falta en los libros');
select matches(pg_temp.err($$select public.clasificar_partida_banco(pg_temp.v('bco'), pg_temp.v('e-11'), null, 'transito')$$), '^P0001: elige qué es el movimiento', 'en tránsito es de los libros, no del banco');
select matches(pg_temp.err($$select public.clasificar_partida_banco(pg_temp.v('bco'), pg_temp.v('e-11'), null, 'error_banco')$$), '^P0001: Explica en la nota', 'un error se explica');
select matches(pg_temp.err($$select public.clasificar_partida_banco(pg_temp.v('bco'), pg_temp.v('e-9'), null, 'comision')$$), '^P0001: Ese movimiento ya está relacionado', 'lo relacionado no se clasifica');
select is(pg_temp.err($$select public.clasificar_partida_banco(pg_temp.v('bco'), pg_temp.v('e-11'), null, 'otro', 'No sé')$$), 'ok', 'se clasifica');
select is(pg_temp.err($$select public.clasificar_partida_banco(pg_temp.v('bco'), pg_temp.v('e-11'), null, 'comision')$$), 'ok', 'y se corrige');
select is((select count(*)::int from app.banco_partida), 1, 'sobre la misma fila');
select results_eq($$select b ->> 'tipo', b ->> 'nota' from jsonb_array_elements(pg_temp.e('2027-07-20') -> 'banco') b$$, $$values ('comision', null)$$, 'queda como comisión');
select is(pg_temp.err($$select public.clasificar_partida_banco(pg_temp.v('bco'), null, pg_temp.v('db'), 'error_libro', 'Se registró dos veces')$$), 'ok', 'y el depósito repetido, como error de los libros');

-- ============================================================ BAN-05: segundo cierre, reapertura y aviso
-- libros 15.000 + 500 - 80 + 60 (anulado el 21) + 180 - 1.000 = 14.660; banco 15.000 + 500 - 80 + 90 - 1.000 - 12 = 14.498
select is((pg_temp.e('2027-07-20') ->> 'saldo_libros')::numeric, 14660.00, 'libros de julio');
select is(pg_temp.err($$insert into ids select 'c2', public.cerrar_conciliacion_banco(pg_temp.v('bco'), '2027-07-20', 14498)$$), 'ok', 'julio se cierra: 14.498 + 90 + 60 = 14.660 - 12');
select matches(pg_temp.err($$select public.reabrir_conciliacion_banco(pg_temp.v('c2'), 'Error')$$), '^42501', 'Contabilidad no reabre');
select pg_temp.como('ADM');
select matches(pg_temp.err($$select public.reabrir_conciliacion_banco(pg_temp.v('c1'), 'Error')$$), '^P0001: Reabre primero la conciliación más reciente', 'solo se reabre la última');
select is(pg_temp.err($$select public.reabrir_conciliacion_banco(pg_temp.v('c2'), 'Faltó una comisión')$$), 'ok', 'Administración reabre con motivo');
select matches(pg_temp.err($$select public.reabrir_conciliacion_banco(pg_temp.v('c2'), 'Otra vez')$$), '^P0001: Esta conciliación ya se reabrió', 'una vez');
select pg_temp.como('CON');
select is(pg_temp.err($$insert into ids select 'c3', public.cerrar_conciliacion_banco(pg_temp.v('bco'), '2027-07-20', 14498)$$), 'ok', 'y se vuelve a cerrar');
select results_eq($$select version, reabierto_at is null from app.banco_cierre where corte = '2027-07-20' order by version$$, $$values (1, false), (2, true)$$, 'la primera versión se conserva');
select is((pg_temp.e('2027-07-20') ->> 'libros_cambiaron')::boolean, false, 'nada cambió desde el cierre');
set local session_replication_role = replica; -- las reglas de tesorería no dejan crearla así; aquí solo importa la fecha
insert into app.operacion (org_id, caja_id, sentido, serie, numero, total, moneda, fecha, creado_por, txid)
  select org_id, caja_destino_id, 'entrada', 'RC', 999, 5, moneda, '2027-07-19', creado_por, txid from app.operacion where id = pg_temp.v('d1');
set local session_replication_role = origin;
select is((pg_temp.e('2027-07-20') ->> 'libros_cambiaron')::boolean, true, 'una operación con fecha anterior al cierre se avisa');
select is((public.conciliacion_banco_cerrada(pg_temp.v('c3')) ->> 'saldo_libros')::numeric, 14660.00, 'y la conciliación cerrada no cambia');
select is(jsonb_array_length(public.conciliacion_banco_cerrada(pg_temp.v('c3')) -> 'extracto'), 7, 'trae el extracto de su periodo');
select matches(pg_temp.err($$select public.cerrar_conciliacion_banco(pg_temp.v('bc2'), '2027-07-21', 0)$$), '^P0001: Se concilia hasta un día ya terminado', 'el día en curso no se cierra');
select matches(pg_temp.err($$select public.conciliacion_banco(pg_temp.v('bco'), '2027-08-01')$$), '^P0001: la fecha de corte no puede ser posterior a hoy', 'no hay conciliación a futuro');
select matches(pg_temp.err($$select public.cerrar_conciliacion_banco(pg_temp.v('bc2'), '2027-07-20', 'NaN')$$), '^P0001: escribe el saldo', 'el saldo es un número');

-- La reabierta conserva también el extracto que tenía.
select is(jsonb_array_length(public.conciliacion_banco_cerrada(pg_temp.v('c2')) -> 'extracto'), 7, 'la versión reabierta guarda su extracto');

-- ============================================================ lo que el automático no junta (cuenta tres)
create function pg_temp.auto(p_corte date) returns int language sql as $$ select public.relacionar_banco_auto(pg_temp.v('bc3'), p_corte) $$;
select pg_temp.dep('t111', '2027-06-10', 500, 'ING', 'BC3');
select is(pg_temp.ext('222', '2027-06-12', 500, null, 'bc3'), 'ok', 'el banco abona lo mismo con otro número');
select is(pg_temp.auto('2027-06-30'), 0, 'con boletas que se contradicen no los junta');
select is(pg_temp.ext('00111', '2027-06-20', 500, null, 'bc3'), 'ok', 'llega el abono de esa boleta, diez días después');
select is(pg_temp.auto('2027-06-30'), 1, 'y se juntan por el número, aunque venga con ceros');
select pg_temp.dep('tx', '2027-06-27', 70, 'ING', 'BC3'), pg_temp.dep('ty', '2027-07-01', 70, 'ING', 'BC3');
select is(pg_temp.ext('333', '2027-06-29', 70, null, 'bc3'), 'ok', 'un abono de 70 entre dos depósitos de 70');
select is(pg_temp.auto('2027-06-30'), 0, 'el corte no esconde al otro candidato');
select pg_temp.dep('tz', '2027-06-29', 45, 'ING', 'BC3');
select public.anular_recibos(array[pg_temp.v('tz')], 'No se hizo') is not null;
select is(pg_temp.ext('444', '2027-06-30', 45, null, 'bc3'), 'ok', 'un abono ajeno de 45');
select is(pg_temp.auto('2027-06-30'), 1, 'el depósito anulado después se junta con su anulación');
select is((select b ->> 'tipo' from jsonb_array_elements(pg_temp.e('2027-06-30', 'bc3') -> 'banco') b where b ->> 'numero' = '444'), null, 'y no con el abono, que queda por explicar');

-- La referencia de una comisión registrada en «Movimientos del banco» es el número del banco: vale aunque hayan pasado diez días.
update app.concepto set uso = 'banco_comision' where codigo = 'LIMP';
select is(pg_temp.ext('8080', '2027-06-14', -7, null, 'bc3'), 'ok', 'el banco cobra una comisión');
select isnt(public.registrar_movimiento_banco('com', '{"banco":"BC3","concepto":"LIMP","importe":7,"fecha":"2027-06-24","referencia":"Op. 8080","fondo":"F1"}') ->> 'operacion_id', null, 'se registra después');
select is(pg_temp.auto('2027-06-30'), 1, 'y se juntan por el número');

-- Anular en los libros algo ya relacionado: la anulación no es un depósito en tránsito.
select public.anular_recibos(array[pg_temp.v('t111')], 'Duplicado') is not null;
select results_eq($$select l ->> 'tipo', l ->> 'anula' is not null from jsonb_array_elements(pg_temp.e('2027-07-21', 'bc3') -> 'libros') l where (l ->> 'importe')::numeric = -500$$,
  $$values (null::text, true)$$, 'queda por explicar y dice a quién anula');
select is(jsonb_array_length(pg_temp.e('2027-06-15', 'bc3') -> 'grupos'), 0, 'las relaciones se listan hasta la fecha elegida');
select is(jsonb_array_length(pg_temp.e('2027-06-20', 'bc3') -> 'grupos'), 1, 'y aparecen al llegar a la suya');
select is(public.conciliacion_banco(pg_temp.v('bc3'), null) ->> 'corte', '2027-06-30', 'sin fecha, la del último movimiento del extracto');

-- ============================================================ cuenta cuatro: saldo sugerido, mes sin movimientos y cambios que suman cero
select pg_temp.dep('u1', '2027-06-28', 1000, 'ING', 'BC4'), pg_temp.dep('u2', '2027-06-28', 300, 'ING', 'BC4');
select is((public.cargar_extracto(pg_temp.v('bc4'), 'al revés', '[{"fecha":"2027-06-28","descripcion":"Segundo","numero_operacion":"2","importe":300,"saldo":1300},
  {"fecha":"2027-06-28","descripcion":"Primero","numero_operacion":"1","importe":1000,"saldo":1000}]', true, md5('bc4')) ->> 'aplicado')::boolean, true, 'un extracto con lo último primero');
select is((pg_temp.e('2027-06-30', 'bc4') ->> 'saldo_banco')::numeric, 1300.00, 'sugiere el saldo final del día');
select is(public.relacionar_banco_auto(pg_temp.v('bc4'), '2027-06-30'), 2, 'todo coincide');
select is(pg_temp.err($$insert into ids select 'k1', public.cerrar_conciliacion_banco(pg_temp.v('bc4'), '2027-06-30', 1300)$$), 'ok', 'se cierra junio');
select is(public.cargar_extracto(pg_temp.v('bc4'), 'tarde', '[{"fecha":"2027-06-29","descripcion":"Tarde","numero_operacion":"9","importe":5,"saldo":null}]', false, md5('bc4b')) -> 'errores' -> 0 ->> 'mensaje',
  'la conciliación de esta cuenta está cerrada hasta el 30/06/2027: Administración puede reabrirla', 'revisar avisa lo mismo que guardar');
select is(public.cargar_extracto(pg_temp.v('bc4'), 'otra vez', '[{"fecha":"2027-06-28","descripcion":"Primero","numero_operacion":"1","importe":1000,"saldo":1000}]', false, md5('bc4c')) ->> 'ya_estaban', '1', 'lo que ya estaba no molesta');
select is(pg_temp.err($$insert into ids select 'k2', public.cerrar_conciliacion_banco(pg_temp.v('bc4'), '2027-07-10', 1300)$$), 'ok', 'un periodo sin movimientos del banco se cierra con el mismo saldo');
select is(public.conciliacion_banco_cerrada(pg_temp.v('k2')) -> 'extracto', '[]'::jsonb, 'con el extracto vacío');
select is((pg_temp.e('2027-07-21', 'bc4') ->> 'libros_cambiaron')::boolean, false, 'nada cambió');
set local session_replication_role = replica;
insert into app.operacion (org_id, caja_id, sentido, serie, numero, total, moneda, fecha, creado_por, txid, created_at)
  select org_id, caja_destino_id, x.s, 'RC', x.n, 300, moneda, '2027-06-29', creado_por, txid, now() + interval '1 hour' from app.operacion, (values ('entrada', 997), ('salida', 998)) x (s, n) where id = pg_temp.v('u1');
set local session_replication_role = origin;
select is((pg_temp.e('2027-07-21', 'bc4') ->> 'libros_cambiaron')::boolean, true, 'dos movimientos que suman cero también se avisan');

-- ============================================================ quién y qué
select pg_temp.como('CON-B');
select matches(pg_temp.err($$select public.conciliacion_banco(pg_temp.v('bco'), '2027-07-20')$$), '^P0002', 'otra organización no la ve');
select matches(pg_temp.err($$select public.conciliacion_banco_cerrada(pg_temp.v('c3'))$$), '^P0002', 'ni la cerrada');
select matches(pg_temp.err($$select public.deshacer_relacion_banco((select id from app.banco_grupo where deshecho_at is null limit 1), 'x')$$), '^P0002', 'ni deshace sus relaciones');
select pg_temp.como('AUX');
select matches(pg_temp.err($$select public.conciliacion_banco(pg_temp.v('bco'), '2027-07-20')$$), '^42501', 'la auxiliar no concilia');
select matches(pg_temp.err($$delete from app.banco_partida$$), '^(P0001|42501)', 'nada de esto se borra');
select ok(exists (select 1 from app.audit_log where tabla = 'banco_cierre' and accion = 'UPDATE' and motivo = 'Faltó una comisión'), 'la reapertura queda en la bitácora con su motivo');
grant execute on function pg_temp.err(text) to authenticated;
set local role authenticated;
select matches(pg_temp.err($$select * from app.banco_grupo$$), '^42501', 'las tablas no se leen directamente');
reset role;

select * from finish();
rollback;
