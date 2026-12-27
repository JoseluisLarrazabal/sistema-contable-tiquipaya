begin;
select no_plan();

-- FON-01: traspasos entre fondos, con su asiento y su constancia.

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'),
  ('FIS', 'a0000000-0000-0000-0000-00000000000f'), ('SEC', 'a0000000-0000-0000-0000-00000000000e'), ('OTRA', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol = 'OTRA' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, (case when rol = 'OTRA' then 'CON' else rol end)::app.rol from quien;
-- Ayudante: con un plan activo, cambiarlo pide el permiso que da el servidor (lo prueba 206).
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol in ('ADM', 'CON');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create temp table reloj (hoy date);
insert into reloj values ('2027-06-16');
grant select on reloj to authenticated;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin
  execute p; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.tras(p_k text, p_datos jsonb) returns text language plpgsql as $$
begin
  perform public.registrar_traspaso_fondo(p_k, '{"desde":"ADM","hacia":"BC","importe":100,"fecha":"2027-06-16","motivo":"Refacción de la sede"}'::jsonb || p_datos);
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values (pg_temp.org(), 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja', 'deudora', 'activo', true), ('4', 'Ingresos', 'acreedora', 'ingreso', false),
  ('48', 'Traspasos entre fondos', 'acreedora', 'ingreso', true), ('6', 'Gastos', 'deudora', 'gasto', false), ('68', 'Traspasos', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = pg_temp.org();
select public.guardar_centro_costo(c, n, '2027-01-01') from (values ('ADM', 'Administración'), ('BC', 'Bolsa Común')) x (c, n);

-- ============================================================ las cuentas del asiento
select pg_temp.como('CON');
select is(pg_temp.tras('t0', '{}'), 'P0001: antes del primer traspaso, elige las cuentas de su asiento', 'sin cuentas elegidas no se registra');
select matches(pg_temp.err($$select public.guardar_cuenta_traspaso_fondo('11')$$), '^P0001: la cuenta 11 no sirve', 'una cuenta de caja no sirve');
select matches(pg_temp.err($$select public.guardar_cuenta_traspaso_fondo('4')$$), '^P0001: la cuenta 4 no sirve', 'ni una de grupo');
select matches(pg_temp.err($$select public.guardar_cuenta_traspaso_fondo(null)$$), '^P0001: elige la cuenta', 'ni ninguna');
select is(pg_temp.err($$select public.guardar_cuenta_traspaso_fondo('48')$$), 'ok', 'una de ingreso, sí');
select is((select count(*)::int from app.org where traspaso_fondo_debe is not null), 1, 'y no toca a otro sindicato');

-- ============================================================ el traspaso
select is(pg_temp.tras('t1', '{}'), 'ok', 'se registra');
select is(pg_temp.tras('t1', '{}'), 'ok', 'y repetir el envío no lo duplica');
select is((select count(*)::int from app.traspaso_fondo), 1, 'hay uno solo');
select matches(pg_temp.tras('t1', '{"importe":200}'), '^P0001: el envío anterior sí quedó registrado, con el asiento N.º \d+', 'con otros datos, avisa que el primero quedó');
create function pg_temp.lineas() returns text language sql as $$
  select string_agg(c.codigo || ' ' || f.codigo || ' ' || l.debe || '/' || l.haber, ', ' order by l.n)
  from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id join app.centro_costo f on f.id = l.centro_costo_id
  where l.asiento_id = (select asiento_id from public.v_traspasos_fondo order by numero desc limit 1) $$;
select is(pg_temp.lineas(), '48 ADM 100.00/0.00, 48 BC 0.00/100.00', 'Debe con el fondo del que sale, Haber con el fondo al que va');
select is((select a.glosa from app.asiento a join app.traspaso_fondo t on t.asiento_id = a.id), 'Traspaso entre fondos, de Administración a Bolsa Común: Refacción de la sede', 'la glosa lo cuenta');
select is((select sum(l.haber - l.debe) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id and c.codigo = '48'), 0::numeric, 'con una sola cuenta, el resultado del sindicato no cambia');
select throws_ok($$update app.org set traspaso_fondo_debe = '68', traspaso_fondo_haber = '48' where id = pg_temp.org()$$, '23514', null, 'un gasto contra un ingreso, nunca');
select is(pg_temp.err($$select public.guardar_cuenta_traspaso_fondo('68')$$), 'ok', 'o una de gasto');
select matches(pg_temp.err($$select public.cambiar_estado_cuenta((select id from app.cuenta where org_id = pg_temp.org() and codigo = '68'), false, 'No se usa')$$), 'los traspasos entre fondos', 'una cuenta elegida no se apaga');
select public.guardar_centro_costo('BC', 'Bolsa Común Sindical', '2027-01-01');
select is(pg_temp.tras('t1', '{}'), 'ok', 'repetir el envío vale aunque cambien la cuenta o el nombre del fondo');
select is((select hacia_nombre from public.v_traspasos_fondo), 'Bolsa Común', 'y la constancia conserva el nombre de ese día');
select is(pg_temp.tras('t2', '{"importe":50.5,"fecha":"2027-06-01"}'), 'ok', 'con fecha anterior y centavos');
select is(pg_temp.lineas(), '68 ADM 50.50/0.00, 68 BC 0.00/50.50', 'usa la cuenta nueva en los dos lados; el anterior no cambia');

-- ============================================================ rechazos
select is(pg_temp.tras('r1', '{"hacia":"ADM"}'), 'P0001: el fondo del que sale y el fondo al que va tienen que ser distintos', 'al mismo fondo');
select is(pg_temp.tras('r2', '{"hacia":"NADA"}'), 'P0001: elige el fondo del que sale y el fondo al que va', 'fondo que no existe');
select is(pg_temp.tras('r3', '{"importe":0}'), 'P0001: el importe tiene que ser mayor que cero y menor que mil millones', 'sin importe');
select is(pg_temp.tras('r4', '{"fecha":"2027-06-17"}'), 'P0001: la fecha del traspaso es de hoy o anterior', 'con fecha futura');
select is(left(pg_temp.tras('r5', '{"motivo":" "}'), 5), 'P0001', 'sin motivo');
select is(left(pg_temp.tras('r6', '{"cuenta":"11"}'), 5), 'P0001', 'las cuentas no se mandan desde la pantalla');
select is(pg_temp.err($$select public.guardar_centro_costo('NUE', 'Nuevo', '2027-06-10')$$), 'ok', 'un fondo que empieza el 10');
select matches(pg_temp.tras('r7', '{"hacia":"NUE","fecha":"2027-06-05"}'), '^P0001: el fondo NUE no está vigente', 'no recibe algo del 5');

-- ============================================================ anular: como cualquier asiento manual
select is(pg_temp.err($$select public.anular_asiento_manual((select asiento_id from public.v_traspasos_fondo where importe = 100), 'Se escribió mal')$$), 'ok', 'se anula');
select is((select string_agg(importe || ' ' || anulado, ', ' order by numero) from public.v_traspasos_fondo), '100.00 true, 50.50 false', 'y la lista lo dice');

-- ============================================================ quién
select pg_temp.como('AUX');
select is(left(pg_temp.tras('q1', '{}'), 5), '42501', 'la auxiliar no traspasa');
select pg_temp.como('FIS');
select is(left(pg_temp.err($$select public.guardar_cuenta_traspaso_fondo('48')$$), 5), '42501', 'quien mira no cambia la cuenta');
grant execute on function pg_temp.como(text), pg_temp.err(text) to authenticated;
set local role authenticated;
select is((select count(*)::int from public.v_traspasos_fondo), 2, 'pero ve los traspasos');
select pg_temp.como('SEC');
select is((select count(*)::int from public.v_traspasos_fondo), 0, 'la secretaria no');
select pg_temp.como('OTRA');
select is((select count(*)::int from public.v_traspasos_fondo), 0, 'ni otro sindicato');
select is(left(pg_temp.err($$delete from app.traspaso_fondo$$), 5), '42501', 'nadie toca la tabla');
reset role;

select * from finish();
rollback;
