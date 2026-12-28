begin;
select no_plan();

-- Traspasos entre fondos, analíticos: sin asiento. Saldo del fondo = lo cobrado menos lo gastado, más o menos los traspasos.

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'),
  ('FIS', 'a0000000-0000-0000-0000-00000000000f'), ('VEN', 'a0000000-0000-0000-0000-000000000009'), ('SEC', 'a0000000-0000-0000-0000-00000000000e'),
  ('OTRA', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2020-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2020-01-01');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol = 'OTRA' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, (case when rol = 'OTRA' then 'CON' else rol end)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin
  execute p; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.tras(p_k text, p_datos jsonb default '{}') returns text language plpgsql as $$
begin
  return 'ok ' || (public.registrar_traspaso_fondo(p_k, '{"desde":"ADM","hacia":"BC","importe":100,"fecha":"2027-06-16","motivo":"Refacción de la sede"}'::jsonb || p_datos) ->> 'numero');
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.anula(p_numero int, p_motivo text default 'Se escribió mal') returns text language plpgsql as $$
begin
  perform public.anular_traspaso_fondo((select id from app.traspaso_fondo where org_id = pg_temp.org() and numero = p_numero), p_motivo);
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.saldos() returns text language sql as $$
  select string_agg((f ->> 'codigo') || ' ' || (f ->> 'saldo')::numeric(18, 2), ', ' order by f ->> 'codigo' collate "C")
  from jsonb_array_elements(public.fondos_saldo() -> 'fondos') f $$;
create function pg_temp.suma() returns numeric language sql as $$
  select sum((f ->> 'saldo')::numeric) from jsonb_array_elements(public.fondos_saldo() -> 'fondos') f $$;

create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select current_setting('test.hoy')::date $$;
select set_config('test.hoy', '2026-11-10', true);

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values (pg_temp.org(), 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja', 'deudora', 'activo', true), ('13', 'Deudores', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('42', 'Alquileres', 'acreedora', 'ingreso', true),
  ('6', 'Gastos', 'deudora', 'gasto', false), ('61', 'Papelería', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org() order by length(v.codigo);
select public.guardar_centro_costo(c, n, '2026-01-01') from (values ('ADM', 'Administración'), ('BC', 'Bolsa Común'), ('VAC', 'Sin movimiento'), ('VIE', 'Fondo viejo')) x (c, n);
select public.configurar_serie(s, s, 0) from unnest(array['IN', 'EG']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.marcar_cuenta_deuda('13', 'cobrar');
select public.guardar_concepto('ALQ', 'Alquiler', 'ingreso_libre', 'IN', null, false, true);
select public.guardar_concepto('PAPEL', 'Papelería', 'egreso', 'EG', 'ADM', false, true);
select public.guardar_regla('ALQ', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"total","fondo":true}]');
select public.guardar_regla('PAPEL', 'salida', null, '2026-01-01', '[{"lado":"debe","cuenta":"61","importe":"total","fondo":true},{"lado":"haber","caja":"origen","importe":"total"}]');

create temp table ids (k text primary key, id uuid);
grant select on ids to authenticated;
select pg_temp.como('CON');
insert into ids select 'socio', public.guardar_persona(null, 'S-1', 'Nora Vargas', '1234567', 'natural');
create function pg_temp.ingreso(p_k text, p_importe numeric, p_fondo text) returns void language sql as $$
  select public.registrar_ingreso(p_k, jsonb_build_object('concepto', 'ALQ', 'importe', p_importe, 'fondo', p_fondo, 'pagador', 'Club ficticio', 'glosa', p_k, 'respaldo', 'Nota'), true) $$;
create function pg_temp.egreso(p_k text, p_importe numeric, p_fondo text) returns void language sql as $$
  select public.registrar_egreso(p_k, jsonb_build_object('caja', 'ING', 'concepto', 'PAPEL', 'importe', p_importe, 'fondo', p_fondo, 'beneficiario', 'Librería ficticia', 'glosa', 'Papel', 'respaldo', 'Factura')) $$;

select is(public.fondos_saldo(), jsonb_build_object('fondos', (select jsonb_agg(jsonb_build_object('codigo', c, 'nombre', n, 'activo', true, 'saldo', 0) order by c collate "C")
  from (values ('ADM', 'Administración'), ('BC', 'Bolsa Común'), ('VAC', 'Sin movimiento'), ('VIE', 'Fondo viejo')) x (c, n)), 'sin_fondo', 0),
  'sin asientos, todos los fondos salen en cero');

-- Gestión 2026: cobros. Gestión 2027: un cobro, un gasto, uno sin fondo y una deuda que todavía no es dinero.
select pg_temp.ingreso('i1', 1000, 'ADM'), pg_temp.ingreso('i2', 80, 'VIE');
select set_config('test.hoy', '2027-06-16', true);
select pg_temp.ingreso('i3', 200, 'ADM'), pg_temp.ingreso('i4', 33, null), pg_temp.egreso('e1', 45, 'ADM');
select public.crear_obligacion_sin_efectivo('d1', jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'moneda', 'BOB', 'importe', 500,
  'persona_id', (select id from ids where k = 'socio'), 'descripcion', 'Multa ficticia', 'contrapartida', jsonb_build_object('cuenta', '42', 'fondo', 'BC')));
set constraints all immediate;
set constraints all deferred;
select is(pg_temp.saldos(), 'ADM 1155.00, BC 0.00, VAC 0.00, VIE 80.00', 'suma las dos gestiones, resta el gasto y no cuenta lo devengado');
select is((public.fondos_saldo() ->> 'sin_fondo')::numeric, 33::numeric, 'lo que no lleva fondo va aparte');

-- Lo que un traspaso no puede cambiar.
create function pg_temp.libro() returns text language sql as $$
  select md5(concat_ws('|', (select count(*) from app.asiento), (select count(*) from app.asiento_linea), (select count(*) from app.operacion),
    public.informe_bases('2027-01-01', '2027-06-16', true)::text, public.sumas_y_saldos('2027-01-01', '2027-06-16')::text)) $$;
create temp table antes as select pg_temp.libro() as libro, pg_temp.suma() as suma;

-- ============================================================ registrar
select is(pg_temp.tras('t1'), 'ok 1', 'se registra con el número 1');
select is(pg_temp.tras('t1'), 'ok 1', 'repetir el envío devuelve el mismo');
select is((select count(*)::int from app.traspaso_fondo), 1, 'hay uno solo');
select is(pg_temp.tras('t1', '{"importe":200}'),
  'P0001: el envío anterior sí quedó registrado, con el traspaso N.º 1: recarga la página y revísalo antes de registrar otro', 'con otros datos, avisa que el primero quedó');
do $$
declare v_hint text;
begin
  perform public.registrar_traspaso_fondo('t1', '{"desde":"ADM","hacia":"BC","importe":200,"fecha":"2027-06-16","motivo":"Refacción de la sede"}');
exception when others then
  get stacked diagnostics v_hint = pg_exception_hint;
  perform set_config('test.hint', v_hint, true);
end $$;
select is(current_setting('test.hint'), 'recargar', 'y la pantalla sabe que tiene que recargar');
select is(pg_temp.saldos(), 'ADM 1055.00, BC 100.00, VAC 0.00, VIE 80.00', 'sale de uno y entra al otro');
select is(pg_temp.tras('t2', '{"importe":50.5,"fecha":"2026-11-10","desde":"BC","hacia":"VAC"}'), 'ok 2', 'con fecha de otra gestión y centavos');
select is(pg_temp.tras('t3', '{"importe":300,"desde":"VAC","hacia":"ADM"}'), 'ok 3', 'un fondo puede quedar en negativo');
select is(pg_temp.saldos(), 'ADM 1355.00, BC 49.50, VAC -249.50, VIE 80.00', 'los saldos con los tres');
select is(pg_temp.suma(), (select suma from antes), 'la suma de los saldos no cambia');
select is(pg_temp.libro(), (select libro from antes), 'sin asientos ni operaciones: el informe y Sumas y Saldos quedan iguales');

select public.guardar_centro_costo('BC', 'Bolsa Común Sindical', '2026-01-01');
select is(pg_temp.tras('t1'), 'ok 1', 'repetir el envío vale aunque cambie el nombre del fondo');
select ok(exists (select 1 from pg_locks where locktype = 'advisory' and pid = pg_backend_pid() and granted and objsubid = 1
  and (classid::bigint << 32 | objid::bigint) = hashtextextended('traspaso_fondo:' || pg_temp.org(), 0)), 'el número se toma con el candado del sindicato');
select pg_temp.como('ADM');
select is(pg_temp.tras('t1'), 'P0001: el envío anterior sí quedó registrado, con el traspaso N.º 1: recarga la página y revísalo antes de registrar otro',
  'la misma clave enviada por otra persona se rechaza');
select pg_temp.como('CON');
select is((select hacia_nombre from public.v_traspasos_fondo where numero = 1), 'Bolsa Común', 'y la constancia conserva el nombre de ese día');

-- ============================================================ rechazos
select is(pg_temp.tras('r1', '{"hacia":"ADM"}'), 'P0001: el fondo del que sale y el fondo al que va tienen que ser distintos', 'al mismo fondo');
select is(pg_temp.tras('r2', '{"hacia":"NADA"}'), 'P0001: elige el fondo del que sale y el fondo al que va', 'fondo que no existe');
select is(pg_temp.tras('r3', '{"importe":0}'), 'P0001: el importe tiene que ser mayor que cero y menor que mil millones', 'sin importe');
select is(left(pg_temp.tras('r3b', '{"importe":1.005}'), 5), 'P0001', 'con tres decimales');
select is(pg_temp.tras('r4', '{"fecha":"2027-06-17"}'), 'P0001: la fecha del traspaso es de hoy o anterior', 'con fecha futura');
select is(left(pg_temp.tras('r5', '{"motivo":" "}'), 5), 'P0001', 'sin motivo');
select is(left(pg_temp.tras('r6', '{"cuenta":"11"}'), 5), 'P0001', 'ya no hay cuenta que mandar');
select is(left(pg_temp.tras('', '{}'), 5), 'P0001', 'sin clave');
select public.guardar_centro_costo('NUE', 'Nuevo', '2027-06-10');
select is(pg_temp.tras('r7', '{"hacia":"NUE","fecha":"2027-06-05"}'), 'P0001: el fondo NUE no está vigente al 2027-06-05', 'no recibe algo del 5');
select matches(pg_temp.tras('r8', '{"fecha":"2025-06-05"}'), '^P0001: ', 'antes de que rigieran los fondos');
select public.cambiar_estado_periodo((select id from app.periodo where org_id = pg_temp.org() and '2027-03-01' between fecha_inicio and fecha_fin), 'en_revision');
select is(pg_temp.tras('r9', '{"fecha":"2027-03-01"}'), 'P0001: el periodo de la fecha 2027-03-01 está en_revision', 'ni en un mes que no está abierto');
select is((select count(*)::int from app.traspaso_fondo), 3, 'ningún rechazo gastó un número');

-- Un fondo cerrado solo aparece mientras tenga saldo.
select public.cerrar_centro_costo((select id from app.centro_costo where org_id = pg_temp.org() and codigo = 'VIE'), '2027-06-15', 'Ya no se usa');
select public.cerrar_centro_costo((select id from app.centro_costo where org_id = pg_temp.org() and codigo = 'NUE'), '2027-06-15', 'Ya no se usa');
select is((select string_agg((f ->> 'codigo') || ' ' || (f ->> 'activo'), ', ' order by f ->> 'codigo' collate "C") from jsonb_array_elements(public.fondos_saldo() -> 'fondos') f),
  'ADM true, BC true, VAC true, VIE false', 'el cerrado con saldo sale marcado; el cerrado en cero, no');

-- ============================================================ anular
select public.cambiar_estado_periodo((select id from app.periodo where org_id = pg_temp.org() and '2027-06-16' between fecha_inicio and fecha_fin), 'en_revision');
select is(pg_temp.anula(3), 'P0001: el periodo de la fecha 2027-06-16 está en_revision', 'con el mes de hoy en revisión no se anula');
select public.cambiar_estado_periodo((select id from app.periodo where org_id = pg_temp.org() and '2027-06-16' between fecha_inicio and fecha_fin), 'abierto');
select is(left(pg_temp.anula(3, 'no'), 5), 'P0001', 'el motivo se explica');
select is(pg_temp.anula(3), 'ok', 'se anula');
select is(pg_temp.anula(3), 'P0001: el traspaso N.º 3 ya está anulado', 'una sola vez');
select is(pg_temp.saldos(), 'ADM 1055.00, BC 49.50, VAC 50.50, VIE 80.00', 'el anulado deja de contar');
select is((select string_agg(numero || ' ' || anulado || ' ' || coalesce(anulado_motivo, '-'), ', ' order by numero) from public.v_traspasos_fondo),
  '1 false -, 2 false -, 3 true Se escribió mal', 'y la lista lo dice');
select is(pg_temp.libro(), (select libro from antes), 'anular tampoco toca el libro');
select is(pg_temp.tras('t3', '{"importe":300,"desde":"VAC","hacia":"ADM"}'), 'ok 3', 'repetir el envío de un anulado no lo vuelve a registrar');
-- Otra persona anula y quien lo envió reintenta: la respuesta lo dice.
select pg_temp.como('ADM');
select is(pg_temp.anula(2, 'Lo anula otra persona'), 'ok', 'Administración anula el de Contabilidad');
select pg_temp.como('CON');
create function pg_temp.reenvia_t2() returns text language sql as $$
  select public.registrar_traspaso_fondo('t2', '{"desde":"BC","hacia":"VAC","importe":50.5,"fecha":"2026-11-10","motivo":"Refacción de la sede"}') ->> 'anulado' $$;
select is(pg_temp.reenvia_t2(), 'true', 'el reintento avisa que está anulado');
select is(public.registrar_traspaso_fondo('t1', '{"desde":"ADM","hacia":"BC","importe":100,"fecha":"2027-06-16","motivo":"Refacción de la sede"}') ->> 'anulado', 'false', 'y uno vigente, que no');
select is(pg_temp.tras('t4'), 'ok 4', 'el número del anulado no se reutiliza');
select is(left(pg_temp.err($$update app.traspaso_fondo set importe = 1 where numero = 1$$), 5), 'P0001', 'no se edita');
select is(left(pg_temp.err($$update app.traspaso_fondo set anulado_en = null, anulado_por = null, anulado_motivo = null where numero = 3$$), 5), 'P0001', 'ni se des-anula');
select is(left(pg_temp.err($$update app.traspaso_fondo set importe = 1, anulado_en = now(), anulado_por = auth.uid(), anulado_motivo = 'x' where numero = 1$$), 5), 'P0001', 'ni se cambia al anular');
select is(left(pg_temp.err($$delete from app.traspaso_fondo where numero = 1$$), 5), 'P0001', 'ni se borra');
select is(left(pg_temp.err($$update app.traspaso_fondo set anulado_motivo = 'Otro motivo' where numero = 3$$), 5), 'P0001', 'ni se cambia el motivo de un anulado');

select is((select f ->> 'registro' from jsonb_array_elements(public.bitacora('Contabilidad', null, null, null, null, 50) -> 'filas') f
  where f ->> 'objeto' = 'Traspaso entre fondos' and f ->> 'accion' = 'Creó' order by (f ->> 'id')::bigint limit 1),
  'ADM · Administración · BC · Bolsa Común Sindical', 'la bitácora nombra los fondos');
select is((select c ->> 'despues' from app.audit_log a, jsonb_array_elements(app.bitacora_fila(pg_temp.org(), 'America/La_Paz',
    '{"traspaso_fondo":{}}'::jsonb, a) -> 'cambios') c
  where a.tabla = 'traspaso_fondo' and a.accion = 'UPDATE' and a.despues ->> 'numero' = '3' and c ->> 'campo' ilike 'anulado por'), 'con@test.local', 'y quién anuló');

-- ============================================================ quién
select pg_temp.como('AUX');
select is(left(pg_temp.tras('q1'), 5), '42501', 'la auxiliar no traspasa');
select is(left(pg_temp.anula(1), 5), '42501', 'ni anula');
select is(left(pg_temp.err($$select public.fondos_saldo()$$), 5), '42501', 'ni ve los saldos');
select pg_temp.como('FIS');
select is(left(pg_temp.tras('q2'), 5), '42501', 'fiscalización no traspasa');
select pg_temp.como('VEN');
select is(left(pg_temp.anula(1), 5), '42501', 'el delegado no anula');
select pg_temp.como('CON');
select is(pg_temp.tras('t5'), 'ok 5', 'Contabilidad sí registra');
select is(pg_temp.anula(5), 'ok', 'y anula');
select pg_temp.como('ADM');
select is(pg_temp.tras('t6', '{"importe":1}'), 'ok 6', 'Administración también registra');
select is(pg_temp.anula(6), 'ok', 'y anula');

grant execute on function pg_temp.como(text), pg_temp.err(text), pg_temp.saldos() to authenticated;
set local role authenticated;
select pg_temp.como('VEN');
select is((select count(*)::int from public.v_traspasos_fondo), 6, 'el delegado ve los traspasos');
select is(pg_temp.saldos(), 'ADM 955.00, BC 200.00, VAC 0.00, VIE 80.00', 'y los saldos');
select pg_temp.como('FIS');
select is((select count(*)::int from public.v_traspasos_fondo), 6, 'fiscalización también');
select pg_temp.como('SEC');
select is((select count(*)::int from public.v_traspasos_fondo), 0, 'la secretaria no');
select is(left(pg_temp.err($$select public.fondos_saldo()$$), 5), '42501', 'ni sus saldos');
select pg_temp.como('OTRA');
select is((select count(*)::int from public.v_traspasos_fondo), 0, 'otro sindicato no ve nada');
select is(public.fondos_saldo(), '{"fondos":[],"sin_fondo":0}'::jsonb, 'ni saldos ajenos');
select matches(pg_temp.err($$select public.anular_traspaso_fondo('00000000-0000-0000-0000-000000000001', 'Se escribió mal')$$), '^P0', 'sin periodo ni traspaso propio no anula');
select is(left(pg_temp.err($$delete from app.traspaso_fondo$$), 5), '42501', 'nadie toca la tabla');
reset role;

-- ============================================================ otro sindicato, ya con gestión y fondos propios
select pg_temp.como('OTRA');
select public.abrir_gestion(2027);
select public.guardar_centro_costo(c, n, '2026-01-01') from (values ('ADM', 'Administración B'), ('BC', 'Bolsa B')) x (c, n);
select is(pg_temp.err(format($$select public.anular_traspaso_fondo(%L, 'Se escribió mal')$$,
  (select id from app.traspaso_fondo where org_id = pg_temp.org() and numero = 1))), 'P0002: traspaso no encontrado', 'no anula el traspaso de otro ni con su id');
select is(pg_temp.tras('t1'), 'ok 1', 'su numeración y sus claves son propias');

select * from finish();
rollback;
