begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- CAJ-01: una caja de efectivo por responsable y el ahorro al banco a mano (docs/plan-cajas-por-responsable.md).
-- Seis cajas como las usará el sindicato, todo con datos ficticios. La historia corre en orden y termina en el cierre del día.

-- ============================================================ fixture
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'adm@test.local'),
  ('a0000000-0000-0000-0000-00000000000c', 'con@test.local'),
  ('a0000000-0000-0000-0000-00000000000d', 'aux@test.local'),
  ('a0000000-0000-0000-0000-000000000001', 'del@test.local'),
  ('a0000000-0000-0000-0000-000000000002', 'sec@test.local'),
  ('a0000000-0000-0000-0000-000000000003', 'baja@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'adm-b@test.local');
insert into app.org (id, nombre) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol, activo, desactivado_at) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'ADM', true, null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000c', 'CON', true, null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000d', 'AUX', true, null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'VEN', true, null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000002', 'SEC', true, null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'AUX', false, now()),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'ADM', true, null);

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', p), true) $$;
create function pg_temp.adm() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000a') $$;
create function pg_temp.con() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000c') $$;
create function pg_temp.aux() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-00000000000d') $$;
create function pg_temp.ven() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-000000000001') $$;
create function pg_temp.sec() returns void language sql as $$ select pg_temp.como('a0000000-0000-0000-0000-000000000002') $$;
create function pg_temp.admb() returns void language sql as $$ select pg_temp.como('b0000000-0000-0000-0000-00000000000b') $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.hoy() returns date language sql security definer as $$ select app.hoy('aaaaaaaa-0000-0000-0000-000000000001') $$;
create function pg_temp.u(p text) returns uuid language sql security definer as $$ select id from auth.users where email = p || '@test.local' $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.admb();
select public.abrir_gestion(extract(year from pg_temp.hoy())::int);
select public.guardar_caja('BING', 'Caja B', 'ingresos', 'BOB', '11');
select pg_temp.adm();
select public.abrir_gestion(y) from generate_series(extract(year from pg_temp.hoy())::int - 1, extract(year from pg_temp.hoy())::int + 1) y;

insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1), 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('6', 'Cajas en dólares', 'deudora', 'activo', false, false, 'BOB'),
  ('61', 'Caja USD', 'deudora', 'activo', true, false, 'USD'),
  ('62', 'Custodia USD', 'deudora', 'activo', true, false, 'USD'),
  ('11', 'Caja ingresos contadora', 'deudora', 'activo', true, false, 'BOB'),
  ('12', 'Caja ahorro contadora', 'deudora', 'activo', true, false, 'BOB'),
  ('13', 'Caja ingresos auxiliar', 'deudora', 'activo', true, false, 'BOB'),
  ('14', 'Caja ahorro auxiliar', 'deudora', 'activo', true, false, 'BOB'),
  ('15', 'Caja ingresos delegado', 'deudora', 'activo', true, false, 'BOB'),
  ('16', 'Caja ahorro secretaria', 'deudora', 'activo', true, false, 'BOB'),
  ('17', 'Banco general', 'deudora', 'activo', true, false, 'BOB'),
  ('18', 'Banco de ahorros', 'deudora', 'activo', true, false, 'BOB'),
  ('19', 'Inventario', 'deudora', 'activo', true, false, 'BOB'),
  ('10', 'Cuentas por cobrar', 'deudora', 'activo', true, false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'),
  ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('22', 'Cuentas por pagar', 'acreedora', 'pasivo', true, true, 'BOB'),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false, 'BOB'),
  ('31', 'Aportes', 'acreedora', 'patrimonio', true, false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'),
  ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'),
  ('51', 'Gasto', 'deudora', 'gasto', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = pg_temp.org();

select public.guardar_delegado_cobro(true, false); -- ROL-06: de fábrica no cobra (prueba 161)
select public.guardar_centro_costo('ADM', 'Administración', make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1));
select public.marcar_cuenta_deuda('10', 'cobrar');
select public.marcar_cuenta_deuda('22', 'pagar');
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'EG', 'CB', 'RC', 'MV', 'IN']) s;
-- Una sola caja por tipo al empezar: así trabaja hoy cualquier organización.
select public.guardar_caja('IC', 'Caja de la contadora', 'ingresos', 'BOB', '11');
select public.guardar_caja('AC', 'Ahorro de la contadora', 'ahorro', 'BOB', '12');
select public.guardar_cuenta_bancaria('BG', 'Banco general', 'Banco Ficticio', '100-1', 'BOB', '17');
select public.guardar_cuenta_bancaria('BA', 'Banco de ahorros', 'Banco Ficticio', '200-2', 'BOB', '18', 'ahorro');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'IN', null, false, true, true);
select public.guardar_concepto('AFIL', 'Afiliación', 'ingreso_restringido', 'IN', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('EGR', 'Gasto menor', 'egreso', 'EG', null, false, true);
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON,ADM}');
select public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON,ADM}');
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select pg_temp.con();
select public.guardar_tarifa('HOJA', make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1), 90);
select public.guardar_tarifa('AFIL', make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1), 40);
select pg_temp.adm();
select public.fijar_uso_concepto('hoja', 'HOJA');
select public.guardar_regla(c, 'entrada', null, make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1), '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'LIBRE', 'AFIL']) c;
select public.guardar_regla('EGR', 'salida', null, make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1), '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.guardar_regla('TRASP', 'salida', null, make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1), '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select public.guardar_regla('AHORRO', 'entrada', null, make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1),
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('DEUDAE', 'entrada', null, make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1),
  '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"}]');
select public.guardar_regla('DEUDAS', 'salida', null, make_date(extract(year from pg_temp.hoy())::int - 1, 1, 1),
  '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');

create temp table ids (k text primary key, v uuid);
create temp table res (k text primary key, j jsonb);
grant all on ids, res to authenticated;
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', (select v from ids where k = 'juan'), pg_temp.hoy() - 10)
from generate_series(1, 4) n;
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v
cross join generate_series(extract(year from pg_temp.hoy())::int - 1, extract(year from pg_temp.hoy())::int + 3) g where v.org_id = pg_temp.org();
create temp table sem as select s.lunes from app.semanas_cobrables(pg_temp.org(), pg_temp.hoy()) s;
grant select on sem to authenticated;

create function pg_temp.id(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where org_id = pg_temp.org() and codigo = p $$;
create function pg_temp.saldo(p text) returns numeric language sql security definer as $$
  select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = pg_temp.caja(p) $$;
create function pg_temp.mayor(p text) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.caja k join app.cuenta c on c.org_id = k.org_id and c.codigo = k.cuenta_codigo
  join app.asiento_linea l on l.org_id = c.org_id and l.cuenta_id = c.id where k.org_id = pg_temp.org() and k.codigo = p $$;
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ' ' || pg_temp.saldo(k.codigo) || ' vs ' || pg_temp.mayor(k.codigo), '; '), '')
  from app.caja k where k.org_id = pg_temp.org() and pg_temp.saldo(k.codigo) <> pg_temp.mayor(k.codigo) $$;
create function pg_temp.caja_de_op(p uuid) returns text language sql security definer as $$
  select k.codigo from app.operacion o join app.caja k on k.id = o.caja_id where o.id = p $$;
-- Cajas donde quedaron los recibos de un cobro.
create function pg_temp.cajas_de_grupo(p uuid) returns text language sql security definer as $$
  select string_agg(k.codigo || ':' || o.total, ' ' order by k.codigo, o.total) from app.operacion o join app.caja k on k.id = o.caja_id
  where o.grupo_id = p and o.revierte_a is null $$;
create function pg_temp.cobrar(p_clave int, p_veh text, p_ahorro numeric, p_total numeric) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  v := public.cobrar_hojas(('c0000000-0000-0000-0000-' || lpad(p_clave::text, 12, '0'))::uuid, pg_temp.id(p_veh),
    array[(select lunes from sem order by lunes desc limit 1)], p_ahorro, p_total);
  perform pg_temp.flush();
  return v;
end $$;
create function pg_temp.grupo(p int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(p::text, 12, '0'))::uuid $$;
create function pg_temp.guarda(p_k text, p_j jsonb) returns jsonb language plpgsql as $$
begin
  perform pg_temp.flush();
  insert into res values (p_k, p_j) on conflict (k) do update set j = excluded.j;
  return p_j;
end $$;
create function pg_temp.r(p text) returns jsonb language sql as $$ select j from res where k = p $$;
create function pg_temp.op(p text) returns uuid language sql as $$ select (pg_temp.r(p) ->> 'operacion_id')::uuid $$;
create function pg_temp.ingreso(p_clave text, p_imp numeric, p_concepto text default 'LIBRE') returns jsonb language sql as $$
  select pg_temp.guarda(p_clave, public.registrar_ingreso(p_clave,
    jsonb_build_object('concepto', p_concepto, 'importe', p_imp, 'pagador', 'Pagador Ficticio', 'glosa', 'prueba', 'fondo', null))) $$;
create function pg_temp.traspaso(p_clave text, p_de text, p_a text, p_imp numeric) returns jsonb language sql as $$
  select pg_temp.guarda(p_clave, public.registrar_traspaso(p_clave,
    jsonb_build_object('origen', p_de, 'destino', p_a, 'importe', p_imp, 'glosa', 'prueba', 'referencia', 'boleta ficticia'))) $$;
create function pg_temp.cortes(p_monto numeric) returns jsonb language plpgsql security definer as $$
declare v_c numeric; v_r numeric := p_monto; v_n int; v_j jsonb := '{}'::jsonb;
begin
  foreach v_c in array app.cortes_arqueo('BOB') loop
    v_n := floor(v_r / v_c);
    if v_n > 0 then v_j := v_j || jsonb_build_object(trim_scale(v_c)::text, v_n); v_r := v_r - v_n * v_c; end if;
  end loop;
  return v_j;
end $$;
-- Contar la caja por lo que dice su saldo y cerrar el arqueo.
create function pg_temp.arquear(p_caja text) returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_conteo('arq-' || p_caja, pg_temp.caja(p_caja), pg_temp.cortes(pg_temp.saldo(p_caja)), 'recuento de prueba');
  perform public.cerrar_arqueo((v ->> 'conteo_id')::uuid, null);
  perform pg_temp.guarda('arq-' || p_caja, v);
  return (v ->> 'diferencia')::numeric::text || ' ' || (v ->> 'del_delegado');
end $$;
create function pg_temp.pre() returns uuid language sql security definer as $$ select (app.precierre_vigente(pg_temp.org())).id $$;
create function pg_temp.pases() returns jsonb language sql security definer as $$
  select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id,
    'fecha', app.fecha_pase(pg_temp.org(), (app.precierre_vigente(pg_temp.org())).fecha))), '{}')
  from app.cierre_cajas(pg_temp.org(), (app.precierre_vigente(pg_temp.org())).fecha, pg_temp.pre()) x where x.importe > 0 $$;
grant execute on all functions in schema pg_temp to authenticated;

set local role authenticated;

-- ============================================================ una caja por tipo: nada cambia y nadie necesita asignación
select pg_temp.aux();
select lives_ok($$select pg_temp.cobrar(1, 'v1', 10, 100)$$, 'con una caja por tipo se cobra sin asignar nada');
select is(pg_temp.cajas_de_grupo(pg_temp.grupo(1)), 'AC:10.00 IC:90.00', 'en la única de cada tipo');

-- ============================================================ seis cajas
select pg_temp.con();
select lives_ok($$select public.guardar_caja('IA', 'Caja de la auxiliar', 'ingresos', 'BOB', '13')$$, 'una segunda caja general en Bs');
select public.guardar_caja('AA', 'Ahorro de la auxiliar', 'ahorro', 'BOB', '14');
select public.guardar_caja('ID', 'Caja del delegado', 'ingresos', 'BOB', '15');
select public.guardar_caja('AS', 'Ahorro de la secretaria', 'ahorro', 'BOB', '16');
select matches(pg_temp.err($$select public.guardar_caja('XX', 'Repetida', 'ingresos', 'BOB', '13')$$), '^P0001: ya existe una caja', 'la cuenta contable de cada caja sigue siendo única');

select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.cobrar(2, 'v2', null, 90)$$), '^P0001: No tienes una caja general en bolivianos asignada. Pídela a Contabilidad en Configuración, Cajas.',
  'con varias cajas y ninguna asignada no se cobra');
select matches(pg_temp.err($$select pg_temp.ingreso('sin', 40, 'AFIL')$$), '^P0001: No tienes una caja general', 'ni un ingreso');
select pg_temp.sec();
select matches(pg_temp.err(format($$select public.registrar_ahorro('sin', jsonb_build_object('persona_id', %L, 'importe', 5, 'moneda', 'BOB'))$$, pg_temp.id('juan'))),
  '^P0001: No tienes una caja de ahorro en bolivianos asignada', 'ni ahorro');
select pg_temp.con();
select ok((select aviso and detalle like '%Sin caja asignada: aux@test.local (ahorro Bs), aux@test.local (ingresos Bs)%sec@test.local (ahorro Bs).'
  and detalle not like '%baja@%' and detalle not like '%adm@%' from public.estado_configuracion() where clave = 'cajas'), 'Configuración avisa quién cobra sin caja');

-- ============================================================ asignar
select pg_temp.aux();
select matches(pg_temp.err($$select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', 'IA')$$), '^42501', 'la auxiliar no se asigna cajas');
select pg_temp.sec();
select matches(pg_temp.err($$select public.asignar_caja(pg_temp.u('sec'), 'ahorro', 'BOB', 'AS')$$), '^42501', 'ni la secretaria');
select throws_ok($$insert into app.caja_usuario (org_id, user_id, caja_id, tipo, moneda) values (pg_temp.org(), pg_temp.u('sec'), pg_temp.caja('AS'), 'ahorro', 'BOB')$$,
  '42501', null, 'la tabla no se escribe directo');
select pg_temp.con();
select matches(pg_temp.err($$select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', 'BG')$$), '^P0001: La caja BG no es de ingresos', 'un banco no se asigna');
select matches(pg_temp.err($$select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', 'AA')$$), '^P0001: La caja AA no es de ingresos', 'ni una caja de otro tipo');
select matches(pg_temp.err($$select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', 'BING')$$), '^P0001: La caja BING no es', 'ni la de otra organización');
select matches(pg_temp.err($$select public.asignar_caja(pg_temp.u('baja'), 'ingresos', 'BOB', 'IA')$$), '^P0001: Solo se asigna una caja a un usuario activo', 'ni a una cuenta inactiva');
select matches(pg_temp.err($$select public.asignar_caja(pg_temp.u('adm-b'), 'ingresos', 'BOB', 'IA')$$), '^P0001: Solo se asigna una caja a un usuario activo', 'ni a alguien de otra organización');
reset role;
-- Aun saltándose la función, la base no deja cruzar organizaciones ni asignar un banco.
select throws_ok($$insert into app.caja_usuario (org_id, user_id, caja_id, tipo, moneda)
  values (pg_temp.org(), pg_temp.u('aux'), (select id from app.caja where codigo = 'BING'), 'ingresos', 'BOB')$$, '23503', null, 'caja de otra organización');
select throws_ok($$insert into app.caja_usuario (org_id, user_id, caja_id, tipo, moneda)
  values (pg_temp.org(), pg_temp.u('aux'), pg_temp.caja('BG'), 'banco', 'BOB')$$, '23514', null, 'un banco');
set local role authenticated;
select pg_temp.con();
select lives_ok($$select public.asignar_caja(pg_temp.u(x.u), x.tipo, 'BOB', x.caja) from (values
  ('con', 'ingresos', 'IC'), ('con', 'ahorro', 'AC'), ('aux', 'ingresos', 'IA'), ('aux', 'ahorro', 'AA'), ('del', 'ingresos', 'ID'), ('sec', 'ahorro', 'AS')) x (u, tipo, caja)$$,
  'CON asigna las seis');
select lives_ok($$select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', 'IA')$$, 'repetir no duplica');
select is((select count(*)::int from public.v_caja_usuarios), 6, 'una por usuario, tipo y moneda');
select ok(not (select aviso from public.estado_configuracion() where clave = 'cajas'), 'sin avisos cuando todos tienen caja');
reset role;
select is((select count(*)::int from app.audit_log where tabla = 'caja_usuario' and org_id = pg_temp.org()), 6, 'cada asignación queda en la bitácora');
set local role authenticated;
select pg_temp.sec();
select is((select count(*)::int from app.caja_usuario), 1, 'quien no administra solo ve su asignación');
select pg_temp.con();
select is((select count(*) filter (where rol is not null)::text || ' de ' || count(*) from public.usuarios_de_caja()), '5 de 5', 'Contabilidad ve a todos, con su rol');
select pg_temp.ven();
select is((select count(*) filter (where rol is not null)::text || ' de ' || count(*) from public.usuarios_de_caja()), '0 de 4', 'el delegado solo ve a quien lleva una caja, sin roles');

-- ============================================================ banco general y banco de ahorros
select pg_temp.con();
select matches(pg_temp.err($$select public.fijar_destino_cierre('AC', 'BG')$$), '^P0001: El ahorro es dinero de los socios', 'el ahorro no pasa al banco general');
select matches(pg_temp.err($$select public.fijar_destino_cierre('IC', 'BA')$$), '^P0001: El ahorro es dinero de los socios', 'los ingresos no pasan al banco de ahorros');
select lives_ok($$select public.fijar_destino_cierre('IC', 'BG')$$, 'al general, sí');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('BG', 'Banco general', 'Banco Ficticio', '100-1', 'BOB', '17', 'ahorro')$$),
  '^P0001: La cuenta BG ya tiene movimientos o recibe el pase', 'el uso de un banco que recibe el pase no cambia');
select lives_ok($$select public.guardar_cuenta_bancaria('BG', 'Banco general 2', 'Banco Ficticio', '100-1', 'BOB', '17')$$, 'editar sin decir el uso lo conserva');
select is((select string_agg(codigo || ':' || uso, ' ' order by codigo) from public.v_cajas_catalogo where tipo = 'banco'), 'BA:ahorro BG:general', 'uso de cada banco');

-- ============================================================ cada quien cobra en su caja
select pg_temp.aux();
select lives_ok($$select pg_temp.cobrar(3, 'v2', 50, 140)$$, 'la auxiliar cobra hoja y ahorro');
select is(pg_temp.cajas_de_grupo(pg_temp.grupo(3)), 'AA:50.00 IA:90.00', 'en sus dos cajas');
select lives_ok($$select pg_temp.ingreso('aux-ing', 40, 'AFIL')$$, 'y un ingreso');
select is(pg_temp.caja_de_op(pg_temp.op('aux-ing')), 'IA', 'en la suya');
select pg_temp.ven();
select lives_ok($$select pg_temp.cobrar(4, 'v3', null, 90)$$, 'el delegado cobra una hoja');
select is(pg_temp.cajas_de_grupo(pg_temp.grupo(4)), 'ID:90.00', 'en la suya');
select pg_temp.con();
select lives_ok($$select pg_temp.cobrar(5, 'v4', 20, 110)$$, 'la contadora cobra');
select is(pg_temp.cajas_de_grupo(pg_temp.grupo(5)), 'AC:20.00 IC:90.00', 'en las suyas');
select lives_ok($$select pg_temp.ingreso('con-ing', 500)$$, 'y recibe un ingreso');
select pg_temp.sec();
select lives_ok($$select pg_temp.guarda('sec-aho', public.registrar_ahorro('sec-aho', jsonb_build_object('persona_id', pg_temp.id('juan'), 'importe', 30, 'moneda', 'BOB')))$$, 'la secretaria registra ahorro');
select is(pg_temp.caja_de_op(pg_temp.op('sec-aho')), 'AS', 'en la suya');
-- Aviso de duplicado aunque el primero haya entrado en otra caja.
select pg_temp.con();
select is((select public.registrar_ingreso('dup', '{"concepto":"AFIL","importe":40,"pagador":"Pagador Ficticio","glosa":"prueba","fondo":null}') ->> 'duplicado'), 'true',
  'el posible duplicado se avisa mirando todas las cajas');

-- ============================================================ material, egreso y deuda
select pg_temp.con();
select lives_ok($$select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":30,"cuenta_inventario":"19","cuenta_venta":"41","cuenta_costo":"51"}')$$, 'artículo');
select lives_ok($$select pg_temp.guarda('compra', public.comprar_articulos('compra', '{"forma":"contado","respaldo":"F-1","lineas":[{"articulo":"PANTER","cantidad":5,"importe":100}]}'))$$, 'la contadora compra');
select is(pg_temp.saldo('IC'), 580.00, 'sale de su caja: 90 del primer cobro + 90 + 500 - 100');
select pg_temp.adm();
select matches(pg_temp.err($$select public.comprar_articulos('sin-caja', '{"forma":"contado","respaldo":"F-2","lineas":[{"articulo":"PANTER","cantidad":1,"importe":20}]}')$$),
  '^P0001: No tienes una caja general', 'al contado hace falta una caja');
select lives_ok($$select public.comprar_articulos('credito', jsonb_build_object('forma', 'credito', 'cuenta', '22', 'persona_id', pg_temp.id('juan'),
  'respaldo', 'F-3', 'lineas', '[{"articulo":"PANTER","cantidad":1,"importe":20}]'::jsonb)), pg_temp.flush()$$, 'al crédito no: no mueve efectivo');
select pg_temp.aux();
select lives_ok($$select pg_temp.guarda('venta', public.vender('venta', jsonb_build_object('lineas', '[{"articulo":"PANTER","cantidad":2}]'::jsonb, 'total', 60)))$$, 'la auxiliar vende material');
select is(pg_temp.caja_de_op(pg_temp.op('venta')), 'IA', 'entra en su caja');
select pg_temp.con();
select lives_ok($$select pg_temp.guarda('egr', public.registrar_egreso('egr', '{"caja":"IC","concepto":"EGR","importe":15,"beneficiario":"Ferretería Ficticia","glosa":"g","respaldo":"r","fondo":null}'))$$, 'egreso');
select lives_ok($$select pg_temp.guarda('prest', public.crear_obligacion_efectivo('prest', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.id('juan'),
  'cuenta', '10', 'caja', 'IC', 'importe', 80, 'descripcion', 'préstamo', 'respaldo', 'r-1')))$$, 'préstamo desde la caja de la contadora');
select lives_ok($$select pg_temp.guarda('cobro-d', public.cobrar_pagar_obligacion('cobro-d', jsonb_build_object('obligacion_id', pg_temp.r('prest') ->> 'obligacion_id', 'caja', 'IC', 'importe', 30)))$$, 'y un cobro');

-- ============================================================ reintentos y reasignación
select lives_ok($$select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', 'ID')$$, 'se reasigna a la auxiliar');
select pg_temp.aux();
select is((pg_temp.ingreso('aux-ing', 40, 'AFIL') ->> 'operacion_id')::uuid, pg_temp.op('aux-ing'), 'repetir la clave devuelve el mismo recibo, aunque la caja asignada haya cambiado');
select lives_ok($$select pg_temp.cobrar(3, 'v2', 50, 140)$$, 'igual el cobro');
select is(pg_temp.cajas_de_grupo(pg_temp.grupo(3)), 'AA:50.00 IA:90.00', 'sin recibos nuevos');
select is(pg_temp.caja_de_op(pg_temp.op('aux-ing')), 'IA', 'y el recibo no se mueve');
select pg_temp.con();
select lives_ok($$select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', null)$$, 'se le quita la caja');
select pg_temp.aux();
select matches(pg_temp.err($$select pg_temp.ingreso('quitada', 40, 'AFIL')$$), '^P0001: No tienes una caja general', 'sin caja no cobra');
select pg_temp.con();
select public.asignar_caja(pg_temp.u('aux'), 'ingresos', 'BOB', 'IA');

-- ============================================================ anular: el dinero vuelve a la caja del cobro
select is(pg_temp.saldo('IA'), 190.00, 'caja de la auxiliar antes de anular');
select lives_ok($$select public.anular_recibos(array[pg_temp.op('aux-ing')], 'cobrado por error'), pg_temp.flush()$$, 'la contadora anula un recibo de la auxiliar');
select is(pg_temp.saldo('IA'), 150.00, 'sale de la caja de la auxiliar');
reset role;
select is((select k.codigo from app.operacion o join app.caja k on k.id = o.caja_id where o.revierte_a = pg_temp.op('aux-ing')), 'IA', 'nunca de la de quien anula');
set local role authenticated;

-- ============================================================ ahorro e ingresos no se cruzan
select pg_temp.con();
select matches(pg_temp.err($$select pg_temp.traspaso('x1', 'AC', 'IC', 1)$$), '^P0001: El ahorro es dinero de los socios en custodia', 'ahorro a ingresos, no');
select matches(pg_temp.err($$select pg_temp.traspaso('x2', 'IC', 'AC', 1)$$), '^P0001: El ahorro', 'ingresos a ahorro, no');
select matches(pg_temp.err($$select pg_temp.traspaso('x3', 'AC', 'BG', 1)$$), '^P0001: El ahorro', 'ahorro al banco general, no');
select matches(pg_temp.err($$select pg_temp.traspaso('x4', 'BA', 'IC', 1)$$), '^P0001: El ahorro', 'del banco de ahorros a ingresos, no');
select matches(pg_temp.err($$select pg_temp.traspaso('x5', 'BG', 'BA', 1)$$), '^P0001: El ahorro', 'de banco general a banco de ahorros, no');
reset role;
select matches(pg_temp.err($$select app.registrar_operacion('{"idempotency_key":"motor","sentido":"salida","caja":"AC","caja_destino":"BG","importe_destino":1,"lineas":[{"concepto":"TRASP","importe":1}]}')$$),
  '^P0001: El ahorro', 'ni por el motor');
set local role authenticated;

-- ============================================================ entrega de efectivo y depósito del ahorro, antes del arqueo del mismo día
reset role;
-- Saldo que ya venía en la caja de la secretaria (como lo dejará la carga de apertura).
select pg_temp.sec();
select app.registrar_operacion(jsonb_build_object('idempotency_key', 'previo', 'sentido', 'entrada', 'caja', 'AS', 'fecha', (pg_temp.hoy() - 1)::text,
  'persona_id', pg_temp.id('juan'), 'lineas', jsonb_build_array(jsonb_build_object('concepto', 'AHORRO', 'importe', 200))), true);
select pg_temp.flush();
set local role authenticated;
select pg_temp.con();
select lives_ok($$select pg_temp.traspaso('e-aux', 'IA', 'IC', 100)$$, 'la auxiliar entrega a la contadora una parte');
select lives_ok($$select pg_temp.traspaso('e-del', 'ID', 'IC', 60)$$, 'el delegado entrega');
select lives_ok($$select pg_temp.traspaso('a-aux', 'AA', 'AC', 50)$$, 'el ahorro de la auxiliar pasa a la caja de ahorro de la contadora');
select lives_ok($$select pg_temp.traspaso('d-con', 'AC', 'BA', 80)$$, 'y la contadora lo deposita');
select lives_ok($$select pg_temp.traspaso('d-sec', 'AS', 'BA', 230)$$, 'el de la secretaria, con el saldo que ya traía, se deposita antes del arqueo');
select lives_ok($$select pg_temp.traspaso('d-ida', 'BA', 'AS', 25)$$, 'y el banco de ahorros devuelve a una caja de ahorro');

-- ============================================================ reportes: todas las cajas o una
select is((select string_agg(concat_ws(':', c ->> 'codigo', c ->> 'entregas_recibidas', c ->> 'entregas_hechas'), ' ' order by c ->> 'codigo')
  from jsonb_array_elements(public.reporte_caja('ingresos') -> 'cajas') c), 'IA:0:100.00 IC:160.00:0 ID:0:60.00', 'las entregas entre cajas se informan aparte');
select is(public.reporte_ingresos(null, null, 'IA') -> 'total' ->> 'bs', '150.00', 'ingresos de una sola caja (90 de hoja y 60 de material)');
select is(public.resumen_ingresos(null, null, 'ID') -> 'total' ->> 'bs', '90.00', 'también el resumen');
select is((public.reporte_ingresos() -> 'total' ->> 'bs')::numeric,
  (select sum((public.reporte_ingresos(null, null, x) -> 'total' ->> 'bs')::numeric) from unnest(array['IC', 'IA', 'ID']) x), 'sin filtro, la suma de las tres');

-- ============================================================ arqueo: cada responsable su caja
select pg_temp.aux();
select is((select string_agg(codigo, ',' order by codigo) from public.cajas_arqueo()), 'AA,IA,ID', 'la auxiliar ve las suyas y la del delegado');
select matches(pg_temp.err($$select public.registrar_conteo('no-1', pg_temp.caja('IC'), '{}')$$), '^42501: Esa caja no está a tu cargo', 'no cuenta la de la contadora');
select matches(pg_temp.err($$select public.arqueo_datos(pg_temp.caja('AS'))$$), '^42501: Esa caja no está a tu cargo', 'ni ve la de la secretaria');
select pg_temp.sec();
select is((select string_agg(codigo, ',') from public.cajas_arqueo()), 'AS', 'la secretaria, solo la suya');
select matches(pg_temp.err($$select public.registrar_conteo('no-2', pg_temp.caja('AA'), '{}')$$), '^42501: Esa caja no está a tu cargo', 'no cuenta la de la auxiliar');
select pg_temp.ven();
select matches(pg_temp.err($$select public.registrar_conteo('no-3', pg_temp.caja('ID'), '{}')$$), '^42501: rol insuficiente', 'el delegado no cuenta');
select pg_temp.con();
select is((select string_agg(codigo, ',' order by codigo) from public.cajas_arqueo()), 'AC,IC', 'la contadora, las suyas');

-- El ahorro cargado como saldo de apertura entra a la caja de quien carga y se deposita ese día, antes del arqueo.
create temp table ape as select jsonb_build_object('fecha', pg_temp.hoy(), 'puente', '31',
  'filas', '[{"fila":2,"tipo":"ahorro","persona":"S-001","haber":"40"}]'::jsonb) d;
select lives_ok($$select public.registrar_apertura('ape', (select d from ape), public.revisar_apertura((select d from ape)) ->> 'revision'), pg_temp.flush()$$,
  'la contadora carga el ahorro de apertura con varias cajas de ahorro');
select is((select string_agg(k.codigo || ' ' || o.total, ',') from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
  where o.org_id = pg_temp.org() and o.origen = 'apertura'), 'AC 40.00', 'entra en su caja de ahorro');
select lives_ok($$select pg_temp.traspaso('ape-dep', 'AC', 'BA', 40), pg_temp.flush()$$, 'y va al banco de ahorros antes de arquear');

select lives_ok($$select public.precierre_dia('p-hoy', pg_temp.hoy())$$, 'precierre');
select matches(pg_temp.err($$select public.cerrar_dia('c-0', pg_temp.pre(), pg_temp.pases())$$), '^P0001: Falta contar', 'sin arquear las cajas de ingresos no se cierra');
select pg_temp.aux();
select is(pg_temp.arquear('IA'), '0.00 false', 'la auxiliar arquea la suya');
select is(pg_temp.arquear('ID'), '0.00 true', 'y la del delegado, que firma como quien entrega');
select is(public.arqueo_detalle((pg_temp.r('arq-ID') ->> 'conteo_id')::uuid) ->> 'estado', 'cerrado', 'y ve su constancia');
select pg_temp.sec();
select is(pg_temp.arquear('AS'), '0.00 false', 'la secretaria arquea la suya');
select matches(pg_temp.err($$select public.arqueo_detalle((pg_temp.r('arq-IA') ->> 'conteo_id')::uuid)$$), '^42501', 'no ve constancias ajenas');
select pg_temp.con();
select matches(pg_temp.err($$select public.cerrar_dia('c-1', pg_temp.pre(), pg_temp.pases())$$), '^P0001: Falta contar Caja de la contadora', 'falta la de la contadora');
select lives_ok($$select pg_temp.guarda('ic-abierto', public.registrar_conteo('ic-abierto', pg_temp.caja('IC'), '{}'))$$, 'la contadora cuenta la suya sin cerrar');
select pg_temp.aux();
select matches(pg_temp.err($$select public.cerrar_arqueo((pg_temp.r('ic-abierto') ->> 'conteo_id')::uuid, 'no es mía')$$), '^42501: Esa caja no está a tu cargo',
  'la auxiliar no cierra el arqueo de la caja de la contadora');
select pg_temp.con();
select is(pg_temp.arquear('IC'), '0.00 false', 'la contadora arquea la suya');
select lives_ok($$select public.cerrar_dia('c-2', pg_temp.pre(), pg_temp.pases()), pg_temp.flush()$$, 'cierra sin contar las cajas de ahorro AC y AA');
reset role;
select is((select string_agg(k.codigo || ' ' || o.total || ' ' || d.codigo, ', ') from app.operacion o join app.caja k on k.id = o.caja_id
  join app.caja d on d.id = o.caja_destino_id where o.org_id = pg_temp.org() and o.origen = 'cierre_pase'), 'IC ' || (select contado::text from app.arqueo_conteo where clave = 'arq-IC') || ' BG',
  'solo la caja general con destino pasa al banco general');

-- ============================================================ caja / saldo / mayor / contado
select is(pg_temp.cuadre(), '', 'cada caja y cada banco: saldo de caja = saldo de su cuenta en el mayor');
select diag(format('%-4s saldo %8s  mayor %8s  contado %8s  pase %8s', k.codigo, pg_temp.saldo(k.codigo), pg_temp.mayor(k.codigo),
    coalesce(c.contado::text, '-'), coalesce(p.total::text, '-')))
from app.caja k
left join app.arqueo_conteo c on c.org_id = k.org_id and c.clave = 'arq-' || k.codigo
left join app.operacion p on p.org_id = k.org_id and p.caja_id = k.id and p.origen = 'cierre_pase'
where k.org_id = pg_temp.org() order by k.tipo desc, k.codigo;
select is((select count(*)::int from app.arqueo_conteo c join app.operacion p on p.org_id = c.org_id and p.caja_id = c.caja_id and p.origen = 'cierre_pase'
  where c.org_id = pg_temp.org() and c.clave like 'arq-%' and c.contado <> p.total), 0, 'lo que pasó al banco es lo contado');

select pg_temp.adm();
select lives_ok($$select public.guardar_caja('IUS', 'Caja $us', 'ingresos', 'USD', '61'); select public.guardar_caja('CUS', 'Custodia $us', 'ingresos', 'USD', '62')$$,
  'una segunda caja en dólares para la custodia');

select * from finish();
rollback;
