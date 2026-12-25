begin;
select no_plan();

-- CAJ-02: cambiar la fecha del pase a banco. «Hoy» se mueve con un ajuste de sesión; empieza el jueves 17-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select coalesce(nullif(current_setting('x.hoy', true), ''), '2027-06-17')::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('CON-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja', 'deudora', 'activo', true), ('12', 'Banco', 'deudora', 'activo', true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Aportes', 'acreedora', 'ingreso', true),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Limpieza', 'deudora', 'gasto', true)) v (codigo, nombre, nat, clase, imp)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC', 'TR']) s;
select public.guardar_centro_costo('F1', 'Fondo Uno', '2027-01-01');
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11');
select public.guardar_cuenta_bancaria('BCO', 'Banco Uno', 'Banco Ficticio', '100-1', 'BOB', '12');
select public.guardar_concepto('APORTE', 'Aporte', 'ingreso_libre', 'RC', 'F1', false, true, true, '{CON}');
select public.guardar_concepto('LIMP', 'Limpieza', 'egreso', 'EG', 'F1', false, true, true, '{CON}');
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('APORTE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('LIMP', 'salida', null, '2027-01-01', '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, '2027-01-01', '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.fijar_destino_cierre('ING', 'BCO');

create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where codigo = p and org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.saldo(p text, p_hasta date default 'infinity') returns numeric language sql security definer as $$
  select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = pg_temp.caja(p) and fecha <= p_hasta $$;
create function pg_temp.mayor(p text, p_hasta date default 'infinity') returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
  join app.caja k on k.org_id = c.org_id and k.cuenta_codigo = c.codigo where k.id = pg_temp.caja(p) and a.fecha <= p_hasta $$;
create function pg_temp.pase() returns jsonb language sql as $$ select public.cierre_estado() -> 'ultimo_cierre' -> 'pases' -> 0 $$;
create function pg_temp.mover(p_fecha text, p_motivo text default 'Bloqueo de caminos', p_id uuid default null) returns text language sql as $$
  select pg_temp.err(format('select public.cambiar_fecha_pase(%L, %L, %L)', coalesce(p_id, (pg_temp.pase() ->> 'id')::uuid), p_fecha, p_motivo)) $$;
-- Contar lo que dice el libro, cerrar el arqueo y cerrar el día.
create function pg_temp.cerrar(p_dia date) returns text language plpgsql as $$
declare v jsonb; v_c jsonb; v_id uuid;
begin
  v := public.precierre_dia('p' || p_dia, p_dia);
  v_c := v -> 'cajas' -> 0;
  if (v_c ->> 'requerida')::boolean then
    v_id := (public.registrar_conteo('c' || p_dia, pg_temp.caja('ING'), jsonb_build_object('10', ((v_c ->> 'saldo')::numeric / 10)::int), null) ->> 'conteo_id')::uuid;
    perform public.cerrar_arqueo(v_id, null);
  end if;
  v := public.cierre_estado();
  perform public.cerrar_dia('d' || p_dia, (v -> 'precierre' ->> 'id')::uuid, coalesce((select jsonb_object_agg(x ->> 'caja_id', jsonb_build_object('importe', x -> 'importe', 'destino', x ->> 'destino_id', 'fecha', v ->> 'manana'))
    from jsonb_array_elements(v -> 'cajas') x where (x ->> 'importe')::numeric > 0), '{}'));
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.como('CON');
set local role authenticated;
select public.registrar_ingreso('i1', '{"concepto":"APORTE","importe":1000,"fondo":"F1","pagador":"Ficticio"}');
select is(pg_temp.cerrar('2027-06-17'), 'ok', 'se cierra el jueves 17');
select is(pg_temp.pase() ->> 'fecha', '2027-06-18', 'el pase lleva fecha del viernes');
select is(pg_temp.pase() ->> 'sugerida', '2027-06-21', 'y se propone el siguiente día hábil: el lunes');

-- ============================================================ lo que se rechaza
select matches(pg_temp.mover('2027-06-18'), 'ya lleva esa fecha', 'la misma fecha no');
select matches(pg_temp.mover('2027-06-17'), 'después del día que se cerró', 'antes del cierre no');
select matches(pg_temp.mover('2027-06-20'), 'el banco no atiende. El siguiente día hábil es el 21/06/2027', 'un domingo no');
select matches(pg_temp.mover('2027-08-20'), 'más de 30 días', 'una fecha muy lejana no');
select matches(pg_temp.mover('2027-06-21', ' '), 'motivo', 'el motivo es obligatorio');
select matches(pg_temp.mover('2027-06-21', 'x', gen_random_uuid()), 'motivo', 'un motivo de una letra no');
select matches(pg_temp.mover('2027-06-21', 'Motivo', gen_random_uuid()), '^P0002', 'un pase que no existe');
create temp table orig as select (pg_temp.pase() ->> 'id')::uuid as id;
reset role;
grant select on orig to authenticated;
select pg_temp.como('AUX');
set local role authenticated;
select matches(pg_temp.mover('2027-06-21', 'Motivo', (select id from orig)), '^42501', 'la auxiliar no');
reset role;
select pg_temp.como('VEN');
set local role authenticated;
select matches(pg_temp.mover('2027-06-21', 'Motivo', (select id from orig)), '^42501', 'el delegado tampoco');
reset role;
select pg_temp.como('CON-B');
set local role authenticated;
select matches(pg_temp.mover('2027-06-21', 'Motivo', (select id from orig)), '^P0002', 'ni otra organización');
reset role;

-- ============================================================ el cambio
select pg_temp.como('CON');
set local role authenticated;
select matches(public.guardar_feriados('[{"fecha":"2027-06-18","nombre":"Paro cívico"}]'), 'hazlo en Cajas y arqueo', 'el feriado sobre el pase dice dónde moverlo');
select is(pg_temp.mover('2027-06-21'), 'ok', 'se mueve al lunes, el mismo jueves, con fecha futura');
select is(pg_temp.pase() ->> 'fecha', '2027-06-21', 'el último cierre muestra el pase con su nueva fecha');
select is(pg_temp.pase() ->> 'motivo', 'Bloqueo de caminos', 'con el motivo');
select is((pg_temp.pase() ->> 'anulado')::boolean, false, 'y vigente');
select is(pg_temp.mover('2027-06-21', 'Bloqueo de caminos', (select id from orig)), 'ok', 'repetir el envío no falla');
select matches(pg_temp.mover('2027-06-22', 'Bloqueo de caminos', (select id from orig)), 'ya se cambió al 21/06/2027', 'con otra fecha dice que ya se movió');
reset role;
select is((select count(*)::int from app.operacion where origen = 'cierre_pase'), 3, 'el original, su anulación y el nuevo: no se duplica');
select is((select x.fecha from app.operacion x, orig where x.revierte_a = orig.id), '2027-06-18'::date, 'la anulación lleva la fecha del original');
select is((select correcta_id from app.correccion c, orig where c.operacion_id = orig.id), (select id from app.operacion where idempotency_key like 'pase:%'), 'quedan enlazados');
select is((select count(*)::int from app.asiento a join app.operacion o on o.id = a.operacion_id where o.origen = 'cierre_pase'), 3, 'cada uno con su asiento');
select matches((select a.glosa from app.asiento a join app.operacion o on o.id = a.operacion_id where o.idempotency_key like 'pase:%'),
  'Pase del cierre del día 17/06/2027, antes con fecha 18/06/2027 \(Bloqueo de caminos\)', 'la glosa dice de qué cierre es y por qué cambió');
select is(array[pg_temp.saldo('BCO', '2027-06-18'), pg_temp.saldo('ING', '2027-06-18'), pg_temp.saldo('BCO', '2027-06-21'), pg_temp.saldo('ING', '2027-06-21')],
  array[0, 1000, 1000, 0]::numeric[], 'el dinero está en la caja hasta el lunes');
select is(array[pg_temp.mayor('BCO', '2027-06-18'), pg_temp.mayor('ING', '2027-06-18'), pg_temp.mayor('BCO', '2027-06-21'), pg_temp.mayor('ING', '2027-06-21')],
  array[0, 1000, 1000, 0]::numeric[], 'y el Mayor dice lo mismo');
select ok(exists (select 1 from app.audit_log l where l::text like '%Bloqueo de caminos%'), 'la bitácora guarda el motivo');

-- ============================================================ segundo cambio, feriado posterior y cierre siguiente
select set_config('x.hoy', '2027-06-21', true);
set local role authenticated;
select matches(public.guardar_feriados('[{"fecha":"2027-06-21","nombre":"Año nuevo andino"}]'), 'con fecha 21/06/2027', 'un feriado sobre el pase ya movido también avisa');
select is(pg_temp.mover('2027-06-22', 'Feriado nacional'), 'ok', 'se mueve otra vez');
select is(pg_temp.pase() ->> 'antes', '2027-06-21', 'dice la fecha que tenía justo antes, no la primera');
select is(public.guardar_feriados('[{"fecha":"2027-06-24","nombre":"San Juan"}]'), null, 'un feriado de otro día no avisa');
select set_config('x.hoy', '2027-06-22', true);
select public.registrar_ingreso('i2', '{"concepto":"APORTE","importe":50,"fondo":"F1","pagador":"Ficticio"}');
select is(pg_temp.cerrar('2027-06-22'), 'ok', 'el martes se cierra: los pases anulados no lo impiden');
select is((pg_temp.pase() ->> 'importe')::numeric, 50.00, 'y pasa solo lo del martes: los 1.000 no van dos veces');
reset role;
create temp table ult as select app.pase_actual('aaaaaaaa-0000-0000-0000-000000000001', (select id from orig)) as id;
grant select on ult to authenticated;
set local role authenticated;
select matches(pg_temp.mover('2027-06-25', 'Tarde', (select id from ult)), 'ya está cerrado', 'con el día de su fecha cerrado ya no se mueve');
select is(pg_temp.pase() ->> 'fecha', '2027-06-23', 'el pase del martes va el miércoles');

-- ============================================================ el banco ya usó el dinero; mes cerrado
select set_config('x.hoy', '2027-06-28', true);
select public.registrar_egreso('e1', '{"caja":"BCO","concepto":"LIMP","importe":1040,"fondo":"F1","beneficiario":"Limpieza","glosa":"Limpieza de la sede","respaldo":"Cheque 1"}');
select is(pg_temp.mover('2027-06-25'), 'ok', 'el banco usó el dinero después de la nueva fecha: se mueve');
select matches(pg_temp.mover('2027-06-29'), 'el banco ya usó ese dinero el 28/06/2027', 'no se deja el banco en negativo');
reset role;
alter table app.periodo disable trigger user;
update app.periodo set estado = 'cerrado' where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and '2027-07-01' between fecha_inicio and fecha_fin;
alter table app.periodo enable trigger user;
set local role authenticated;
select matches(pg_temp.mover('2027-07-01'), 'cerrado', 'un mes cerrado no lo recibe');
reset role;
select is(array[pg_temp.saldo('BCO'), pg_temp.saldo('ING')], array[pg_temp.mayor('BCO'), pg_temp.mayor('ING')], 'al final, caja y Mayor coinciden');
select throws_ok($$insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, serie, numero, origen, idempotency_key)
  select o.org_id, '2027-06-25', 'salida', o.caja_id, o.caja_destino_id, 'BOB', 1000, 1000, 'TR', 900, 'cierre_pase', 'pase:' || o.id from app.operacion o, ult where o.id = ult.id$$,
  'P0001', 'el cambio de fecha no corresponde a un pase recién anulado', 'nadie rehace un pase fuera de esta función');

select * from finish();
rollback;
