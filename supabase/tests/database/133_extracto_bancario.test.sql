begin;
select plan(59);

-- BAN-02: movimientos del extracto bancario. Prueba: carga, archivo repetido, fila con error, anulación y roles rechazados.
-- Guarda lo que dice el extracto: no mueve dinero, no crea asientos y no cambia ningún saldo.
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
-- Cada escenario llama a la RPC una sola vez y guarda su resultado: se hacen todas las comprobaciones sobre ese mismo resultado.
create temp table res (n text primary key, v jsonb);
grant all on res to authenticated;
create function pg_temp.g(p text) returns jsonb language sql as $$ select v from res where n = p $$;
grant execute on function pg_temp.g(text) to authenticated;
create function pg_temp.fila(f date, d text, n text, i numeric, s numeric) returns jsonb language sql as $$
  select jsonb_build_object('fecha', f, 'descripcion', d, 'numero_operacion', n, 'importe', i, 'saldo', s) $$;

-- Una cuenta de banco y una caja de ingresos (para probar que solo el banco acepta extracto).
select pg_temp.adm();
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false),
  ('11', 'Banco general', 'deudora', 'activo', true),
  ('12', 'Caja ingresos', 'deudora', 'activo', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '12');
insert into ids select 'banco', public.guardar_cuenta_bancaria('BAN', 'Banco general', 'Banco Ficticio', '123456', 'BOB', '11', 'general');

-- Desde aquí trabaja la contadora: ADM y CON son los únicos que registran.
select pg_temp.con();

-- ============================================================ la revisión no guarda nada
insert into res values ('rev', public.cargar_extracto(pg_temp.v('banco'), 'extracto junio', jsonb_build_array(
  pg_temp.fila('2027-06-01', 'Depósito de socio', 'OP-1', 1500, 1500),
  pg_temp.fila('2027-06-05', 'Pago de servicio', 'OP-2', -300, 1200),
  pg_temp.fila('2027-06-10', 'Depósito de socio', 'OP-3', 900, 2100)), false, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'));
select is((pg_temp.g('rev') ->> 'aplicado')::boolean, false, 'revisar no aplica nada');
select is((select count(*)::int from app.extracto_mov), 0, 'y nada quedó guardado');
select is((jsonb_array_length(pg_temp.g('rev') -> 'errores')), 0, 'los tres movimientos de la revisión son válidos');

-- ============================================================ la carga
insert into res values ('carga', public.cargar_extracto(pg_temp.v('banco'), 'extracto junio', jsonb_build_array(
  pg_temp.fila('2027-06-01', 'Depósito de socio', 'OP-1', 1500, 1500),
  pg_temp.fila('2027-06-05', 'Pago de servicio', 'OP-2', -300, 1200),
  pg_temp.fila('2027-06-10', 'Depósito de socio', 'OP-3', 900, 2100)), true, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'));
select is((pg_temp.g('carga') ->> 'aplicado')::boolean, true, 'CON carga los movimientos del extracto');
select is((pg_temp.g('carga') ->> 'guardadas'), '3', 'quedaron tres guardados');
select is((select count(*)::int from app.extracto_mov), 3, 'y tres movimientos en la tabla');
select is((select count(*)::int from app.extracto_envio), 1, 'una sola carga');
select is((select filas from app.extracto_envio), 3, 'con las tres filas que trajo');
select is((pg_temp.g('carga') ->> 'caja'), 'BAN', 'de la cuenta de banco que se eligió');

-- ============================================================ totales de entradas y salidas
insert into res values ('junio', public.extracto_movs(pg_temp.v('banco'), '2027-06-01', '2027-06-30'));
select is((pg_temp.g('junio') ->> 'entradas'), '2400.00', 'el total de entradas del mes');
select is((pg_temp.g('junio') ->> 'salidas'), '300.00', 'y el de salidas');
select is((pg_temp.g('junio') ->> 'cantidad'), '3', 'tres movimientos en el rango');
select is((jsonb_array_length(pg_temp.g('junio') -> 'filas')), 3, 'y los tres salen en la lista');
select is((jsonb_array_length(public.extracto_movs(pg_temp.v('banco'), '2027-07-01', '2027-07-31') -> 'filas')), 0,
  'un mes sin movimientos sale vacío');
select matches(pg_temp.err($$select public.extracto_movs(pg_temp.v('banco'), '2027-06-30', '2027-06-01')$$),
  '^P0001: la fecha inicial 30/06/2027 es posterior a la final 01/06/2027', 'el rango al revés se rechaza');

-- ============================================================ el archivo repetido no repite nada
insert into res values ('repetido', public.cargar_extracto(pg_temp.v('banco'), 'extracto junio', jsonb_build_array(
  pg_temp.fila('2027-06-01', 'Depósito de socio', 'OP-1', 1500, 1500),
  pg_temp.fila('2027-06-05', 'Pago de servicio', 'OP-2', -300, 1200),
  pg_temp.fila('2027-06-10', 'Depósito de socio', 'OP-3', 900, 2100)), true, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'));
select is((pg_temp.g('repetido') ->> 'ya_estaban'), '3', 'cargar dos veces el mismo archivo dice cuántas ya estaban');
select is((pg_temp.g('repetido') ->> 'aplicado')::boolean, false, 'y no aplica nada');
select is((pg_temp.g('repetido') ->> 'guardadas'), '0', 'ni guarda una fila');
select is((select count(*)::int from app.extracto_mov), 3, 'el extracto sigue con tres movimientos');

-- ============================================================ fila con error: no se guarda nada
insert into res values ('mala', public.cargar_extracto(pg_temp.v('banco'), 'extracto junio (2)', jsonb_build_array(
  pg_temp.fila('2027-06-12', 'Depósito', 'OP-9', 100, 2200),
  pg_temp.fila('2027-06-13', 'Giro', 'OP-10', 0, 2200)), true, 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'));
select is((jsonb_array_length(pg_temp.g('mala') -> 'errores')), 1, 'una fila con importe cero es un error');
select is((pg_temp.g('mala') -> 'errores' -> 0 ->> 'fila'), '2', 'y dice en qué fila está');
select is((pg_temp.g('mala') ->> 'guardadas'), '0', 'con un error de forma no se guarda nada');
select is((select count(*)::int from app.extracto_mov), 3, 'el extracto sigue con tres movimientos');
select is((select count(*)::int from app.extracto_envio), 1, 'y no se registró esa carga');
select matches(pg_temp.err($$select public.cargar_extracto(pg_temp.v('banco'), 'x',
  jsonb_build_array(pg_temp.fila('2027-07-02', 'Depósito', 'OP-9', 100, 2200)), true, 'no-es-una-huella')$$),
  '^P0001: recarga la página e intenta de nuevo', 'sin la huella de la página no se acepta');

-- ============================================================ duplicados: con número se descarta, sin número se avisa
insert into res values ('dup', public.cargar_extracto(pg_temp.v('banco'), 'otro archivo', jsonb_build_array(
  pg_temp.fila('2027-06-01', 'Depósito de socio', 'OP-1', 1500, 1500)), true, 'cccccccccccccccccccccccccccccccc'));
select is((pg_temp.g('dup') ->> 'ya_estaban'), '1', 'un movimiento con el mismo número de operación ya estaba');
select is((pg_temp.g('dup') ->> 'guardadas'), '0', 'y no se guarda dos veces');
select is((select count(*)::int from app.extracto_mov), 3, 'el extracto sigue con tres movimientos');
insert into res values ('sinn', public.cargar_extracto(pg_temp.v('banco'), 'sin numero', jsonb_build_array(
  pg_temp.fila('2027-06-05', 'Pago de servicio', null, -300, 1200)), true, 'dddddddddddddddddddddddddddddddd'));
select is((jsonb_array_length(pg_temp.g('sinn') -> 'avisos')), 1, 'un movimiento igual sin número de operación se avisa, no se descarta');
select is((pg_temp.g('sinn') ->> 'guardadas'), '1', 'y se guarda igual: dos iguales del mismo día sí pueden existir');
select is((select count(*)::int from app.extracto_mov), 4, 'ahora son cuatro movimientos');

-- ============================================================ anulación: no se borra, se anula con motivo
select lives_ok($$select public.anular_extracto_mov((select id from app.extracto_mov where fila = 2), 'cargado dos veces')$$,
  'CON anula un movimiento mal cargado');
select is((select anulada_motivo from app.extracto_mov where fila = 2), 'cargado dos veces', 'con el motivo que se le dio');
select is((select anulada_por is not null from app.extracto_mov where fila = 2), true, 'y queda marcado como anulado');
select is((select count(*)::int from app.extracto_mov), 4, 'el movimiento no se borra');
select matches(pg_temp.err($$select public.anular_extracto_mov((select id from app.extracto_mov where fila = 2), 'otra vez')$$),
  '^P0001: este movimiento del extracto ya está anulado', 'ni se anula dos veces');
select matches(pg_temp.err($$delete from app.extracto_mov where fila = 2$$), '^P0001: no se borran registros',
  'y no se borra: queda el registro y el motivo');
insert into res values ('julio', public.extracto_movs(pg_temp.v('banco'), '2027-06-01', '2027-06-30'));
select is((pg_temp.g('julio') ->> 'salidas'), '300.00', 'la salida anulada se quita del total: queda la otra igual que se guardó con aviso');
select is((pg_temp.g('julio') ->> 'anuladas'), '1', 'la anulada se cuenta aparte');
select is((pg_temp.g('julio') ->> 'cantidad'), '3', 'y los tres que siguen vivos sí');

-- ============================================================ hallazgos de la revisión
insert into res values ('dos', public.cargar_extracto(pg_temp.v('banco'), 'dos iguales', jsonb_build_array(
  pg_temp.fila('2027-06-01', 'Depósito de socio', 'OP-77', 1500, 3000),
  pg_temp.fila('2027-06-14', 'Comisión', null, -5, 2995),
  pg_temp.fila('2027-06-14', 'Comisión', null, -5, 2990)), true, '11111111111111111111111111111111'));
select is(pg_temp.g('dos') ->> 'guardadas', '3', 'igual a otro pero con otro número de operación es otro movimiento; y dos iguales del mismo archivo son dos');
select is(jsonb_array_length(pg_temp.g('dos') -> 'avisos'), 0, 'sin avisos: nada de eso es dudoso');
select public.anular_extracto_mov((select id from app.extracto_mov where numero_operacion = 'OP-77'), 'anulado por error');
insert into res select n, public.cargar_extracto(pg_temp.v('banco'), 'dos iguales', jsonb_build_array(
  pg_temp.fila('2027-06-01', 'Depósito de socio', 'OP-77', 1500, 3000),
  pg_temp.fila('2027-06-14', 'Comisión', null, -5, 2995),
  pg_temp.fila('2027-06-14', 'Comisión', null, -5, 2990)), n = 'recupera', '11111111111111111111111111111111') from (values ('mira'), ('recupera')) x (n) order by n;
select is(pg_temp.g('mira') ->> 'ya_estaban', '2', 'al revisar el mismo archivo, dos siguen y uno se había anulado');
select is(pg_temp.g('recupera') ->> 'guardadas', '1', 'cargarlo de nuevo recupera solo el anulado por error');
select is((select count(*)::int from app.extracto_mov where numero_operacion = 'OP-77' and anulada_por is null), 1, 'y queda vivo una vez');
select is((select count(*)::int from app.extracto_mov where descripcion = 'Comisión'), 2, 'las comisiones no se repiten');
select matches(public.cargar_extracto(pg_temp.v('banco'), 'x', jsonb_build_array(pg_temp.fila('2027-06-14', 'Saldo enorme', null, 1, 1e17)), true,
  '22222222222222222222222222222222') -> 'errores' -> 0 ->> 'mensaje', 'saldo está fuera de rango', 'un saldo imposible es un error de la fila');

-- ============================================================ solo una cuenta de banco
select matches(pg_temp.err($$select public.cargar_extracto((select id from app.caja where codigo = 'ING'), 'x',
  jsonb_build_array(pg_temp.fila('2027-07-02', 'Depósito', 'OP-9', 100, 2200)), true, 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee')$$),
  '^P0001: Caja ingresos no es una cuenta de banco', 'una caja de ingresos no recibe extracto');
select matches(pg_temp.err($$select public.cargar_extracto('00000000-0000-0000-0000-000000000000', 'x',
  jsonb_build_array(pg_temp.fila('2027-07-02', 'Depósito', 'OP-9', 100, 2200)), true, 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee')$$),
  '^P0002: la cuenta de banco no existe', 'y una cuenta que no existe también');
select matches(pg_temp.err($$select public.cargar_extracto(pg_temp.v('banco'), 'x', '[]'::jsonb, true,
  'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee')$$), '^P0001: se cargan entre 1 y 500 movimientos por vez', 'y una lista vacía también');

-- ============================================================ roles sin permiso
select pg_temp.aux();
select matches(pg_temp.err($$select public.cargar_extracto(pg_temp.v('banco'), 'x',
  jsonb_build_array(pg_temp.fila('2027-07-02', 'Depósito', 'OP-9', 100, 2200)), true, 'ffffffffffffffffffffffffffffffff')$$),
  '^42501', 'AUX no carga extractos');
select pg_temp.sec();
select matches(pg_temp.err($$select public.anular_extracto_mov((select id from app.extracto_mov where numero_operacion = 'OP-3'), 'x')$$),
  '^42501', 'SEC no anula movimientos del extracto');
select pg_temp.ven();
select matches(pg_temp.err($$select public.extracto_movs(pg_temp.v('banco'), '2027-06-01', '2027-06-30')$$),
  '^42501', 'VEN no consulta el extracto bancario');
select pg_temp.fis();
select matches(pg_temp.err($$select public.extracto_movs(pg_temp.v('banco'), '2027-06-01', '2027-06-30')$$),
  '^42501', 'FIS tampoco');
select matches(pg_temp.err($$select public.cargar_extracto(pg_temp.v('banco'), 'x', '[]'::jsonb, true,
  'ffffffffffffffffffffffffffffffff')$$), '^42501', 'FIS no carga');
select pg_temp.nadie();
select matches(pg_temp.err($$select public.extracto_movs(pg_temp.v('banco'), '2027-06-01', '2027-06-30')$$),
  '^42501', 'quien no tiene rol no entra');

-- ============================================================ cada organización ve lo suyo
select pg_temp.conb();
select matches(pg_temp.err($$select public.extracto_movs(pg_temp.v('banco'), '2027-06-01', '2027-06-30')$$),
  '^P0002: la cuenta de banco no existe', 'otra organización no ve el extracto de A: ni siquiera ve su cuenta');

-- ============================================================ bitácora
select ok((select count(*) from app.audit_log where tabla = 'extracto_mov' and accion = 'INSERT') > 0, 'la carga queda en la bitácora');
select is((select count(*)::int from app.audit_log where tabla = 'extracto_mov' and accion = 'UPDATE' and motivo = 'cargado dos veces'), 1,
  'y la anulación guarda el motivo con el que se anuló');

select * from finish();
rollback;
