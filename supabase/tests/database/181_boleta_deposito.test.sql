begin;
select no_plan();

-- CTB-08: el número de boleta del depósito que nace al cerrar el día. Mismo montaje que la 162.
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
create function pg_temp.anotar(p_boleta text, p_id uuid) returns text language sql as $$ select pg_temp.err(format('select public.anotar_boleta(%L, %L)', p_id, p_boleta)) $$;
create temp table orig as select operacion_id as id from public.v_depositos;
reset role;
grant select on orig to authenticated;
grant execute on all functions in schema pg_temp to authenticated;
select pg_temp.como('CON');
set local role authenticated;

select is((select caja || '/' || banco || '/' || total || '/' || pendiente from public.v_depositos), 'Caja principal/Banco Uno/1000.00/true', 'el pase sale sin boleta');
select is(pg_temp.anotar('  B-123  ', (select id from orig)), 'ok', 'la contadora la anota');
select is((select boleta || '/' || pendiente from public.v_depositos), 'B-123/false', 'sin espacios, y ya no está pendiente');
select is(pg_temp.anotar('B-124', (select id from orig)), 'ok', 'y la corrige');
select is((select boleta from public.v_depositos), 'B-124', 'queda la última');
select matches(pg_temp.anotar(' ', (select id from orig)), '^P0001', 'vacía no');
select matches(pg_temp.anotar(repeat('9', 61), (select id from orig)), '^P0001', 'ni de más de 60 letras');
select matches(pg_temp.anotar('B-1', gen_random_uuid()), '^P0002', 'un pase que no existe');
select matches(pg_temp.anotar('B-1', (select operacion_id from public.registrar_ingreso('i9', '{"concepto":"APORTE","importe":10,"fondo":"F1","pagador":"Ficticio"}') r, jsonb_to_record(r) as x(operacion_id uuid))), '^P0002', 'un ingreso no es un depósito');
select throws_ok($$insert into app.deposito_boleta (org_id, operacion_id, boleta) select 'aaaaaaaa-0000-0000-0000-000000000001', id, 'x' from orig$$, '42501', null, 'solo por la función');

reset role;
select ok((select count(*) >= 2 from app.audit_log l where l::text like '%B-123%'), 'la bitácora guarda la anterior');
select pg_temp.como('AUX');
set local role authenticated;
select matches(pg_temp.anotar('B-1', (select id from orig)), '^42501', 'la auxiliar no');
select is((select count(*)::int from public.v_depositos), 0, 'ni ve los depósitos');
reset role;
select pg_temp.como('VEN');
set local role authenticated;
select matches(pg_temp.anotar('B-1', (select id from orig)), '^42501', 'el delegado tampoco');
select is((select boleta from public.v_depositos), 'B-124', 'pero la ve');
reset role;
select pg_temp.como('CON-B');
set local role authenticated;
select matches(pg_temp.anotar('B-1', (select id from orig)), '^P0002', 'ni otra organización');
select is((select count(*)::int from public.v_depositos), 0, 'que no ve nada');
reset role;

-- ============================================================ el pase cambia de fecha
select pg_temp.como('ADM');
set local role authenticated;
select is(pg_temp.mover('2027-06-21', 'Se depositó el lunes', (select id from orig)), 'ok', 'el pase se mueve');
select is((select fecha || '/' || boleta from public.v_depositos), '2027-06-21/B-124', 'sale solo el nuevo, con la misma boleta');
select matches(pg_temp.anotar('B-9', (select id from orig)), '^P0001: Ese pase se anuló', 'en el anulado ya no se anota');
reset role;
select is((select split_part(u.email, '@', 1) from app.deposito_boleta b join auth.users u on u.id = b.anotada_por where b.operacion_id = (pg_temp.pase() ->> 'id')::uuid),
  (select split_part(u.email, '@', 1) from app.deposito_boleta b join auth.users u on u.id = b.anotada_por where b.operacion_id = (select id from orig)), 'y conserva quién la anotó, aunque lo mueva otra persona');

select * from finish();
rollback;
