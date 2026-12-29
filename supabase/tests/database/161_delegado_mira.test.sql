begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- ROL-06: el delegado solo mira. Vender hojas y registrar ahorro están apagados de fábrica y Administración los habilita por separado.

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b'), ('VEN-B', 'b0000000-0000-0000-0000-0000000000e2');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.saldo(p text) returns numeric language sql security definer as $$
  select app.caja_saldo(k.org_id, k.id) from app.caja k where k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and k.codigo = p $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja contadora', 'deudora', 'activo', true, false), ('12', 'Ahorro contadora', 'deudora', 'activo', true, false),
  ('13', 'Caja delegado', 'deudora', 'activo', true, false), ('14', 'Ahorro delegado', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'TR']) s;
select public.guardar_caja(c.cod, c.nom, c.tipo, 'BOB', c.cta) from (values ('ING', 'Caja de la contadora', 'ingresos', '11'), ('AHO', 'Ahorro de la contadora', 'ahorro', '12'),
  ('IDE', 'Caja del delegado', 'ingresos', '13'), ('ADE', 'Ahorro del delegado', 'ahorro', '14')) c (cod, nom, tipo, cta);
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('TRASP', 'Traspaso', 'traspaso', 'TR', null, false, true);
select pg_temp.como('CON');
select public.guardar_tarifa('HOJA', '2026-01-01', 90);
select pg_temp.como('ADM');
select public.fijar_uso_concepto('hoja', 'HOJA'), public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('HOJA', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla('AHORRO', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
select public.guardar_regla('TRASP', 'salida', null, '2026-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', pg_temp.v('juan'), '2027-01-01') from generate_series(1, 4) n;
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2026, 2027) g where v.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.asignar_caja(q.id, t.tipo, 'BOB', t.caja)
from (values ('CON', 'ingresos', 'ING'), ('CON', 'ahorro', 'AHO'), ('AUX', 'ingresos', 'ING'), ('AUX', 'ahorro', 'AHO'), ('VEN', 'ingresos', 'IDE')) t (rol, tipo, caja) join quien q using (rol);
select pg_temp.flush();
create function pg_temp.hoja(p_n int, p_v text, p_ahorro numeric default null) returns void language sql as $$
  select public.cobrar_hojas(('c0000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid, pg_temp.v(p_v), array['2027-06-14']::date[], p_ahorro, 90 + coalesce(p_ahorro, 0)) $$;
create function pg_temp.ahorro(p_clave text) returns jsonb language sql as $$
  select public.registrar_ahorro(p_clave, jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 20, 'moneda', 'BOB')) $$;
-- Un papel del talonario a nombre del delegado: 'ok' o el error.
create function pg_temp.papel(p_numero text, p_funcion text, p_clave text) returns text language plpgsql as $$
begin
  perform public.registrar_contingencia('2027-06-16', (select id from quien where rol = 'VEN'), p_numero, p_funcion,
    jsonb_build_object('p_clave', md5(p_clave)::uuid, 'p_datos', jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 20, 'moneda', 'BOB')));
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

-- ============================================================ de fábrica: solo mira
select pg_temp.como('VEN');
select results_eq('select delegado_hojas, delegado_ahorro from public.v_ajustes', 'values (false, false)', 'apagado de fábrica');
select matches(pg_temp.err($$select pg_temp.hoja(1, 'v1')$$), '^P0001: El delegado solo mira: no vende hojas de ruta', 'no vende hojas');
select matches(pg_temp.err($$select pg_temp.ahorro('a1')$$), '^P0001: El delegado solo mira: no registra ahorro', 'no registra ahorro');
select is(public.cobro_vehiculo(pg_temp.v('v1')) ->> 'motivo', 'tu rol no está habilitado para este cobro', 'consulta el vehículo y ve que no puede cobrarle');
select lives_ok($$select * from public.libro_diario()$$, 'y sigue viendo la contabilidad');
select matches(pg_temp.err('select public.guardar_delegado_cobro(true, true)'), '^42501', 'no se habilita solo');
select pg_temp.como('CON');
select matches(pg_temp.err('select public.guardar_delegado_cobro(true, true)'), '^42501', 'Contabilidad no lo habilita');
select ok(not (select aviso from public.estado_configuracion() where clave = 'cajas'), 'apagado no pide caja de ahorro para el delegado');
select lives_ok($$select pg_temp.hoja(2, 'v2')$$, 'Contabilidad cobra igual que siempre');
select pg_temp.como('VEN');
select matches(pg_temp.err($$select public.imprimir_recibos(public.recibos_de_grupo('c0000000-0000-0000-0000-000000000002'))$$), '^42501: tu rol no está habilitado para imprimir', 'ni reimprime');

-- ============================================================ hojas habilitadas, ahorro no
select pg_temp.como('ADM');
select matches(pg_temp.err('select public.guardar_delegado_cobro(true, null)'), '^P0001: Indica', 'los dos datos son obligatorios');
select lives_ok('select public.guardar_delegado_cobro(true, false)', 'Administración habilita la venta de hojas');
select pg_temp.como('VEN');
select lives_ok($$select pg_temp.hoja(3, 'v1')$$, 'vende una hoja');
select is(pg_temp.saldo('IDE'), 90.00, 'entra en su caja');
select lives_ok($$select public.imprimir_recibos(public.recibos_de_grupo('c0000000-0000-0000-0000-000000000003'))$$, 'y la imprime');
select matches(pg_temp.err($$select pg_temp.hoja(4, 'v3', 10)$$), '^P0001: El delegado solo mira: no registra ahorro', 'el ahorro junto a la hoja sigue apagado');
select matches(pg_temp.err($$select pg_temp.ahorro('a2')$$), '^P0001: El delegado solo mira', 'y el ahorro solo también');

-- ============================================================ ahorro habilitado, con su propia caja
select pg_temp.como('ADM');
select lives_ok('select public.guardar_delegado_cobro(true, true)', 'habilita también el ahorro');
select matches((select detalle from public.estado_configuracion() where clave = 'cajas'), 'ven@test.local \(ahorro Bs\)', 'avisa que le falta la caja de ahorro');
select pg_temp.como('VEN');
select matches(pg_temp.err($$select pg_temp.ahorro('a3')$$), '^P0001: No tienes una caja de ahorro', 'sin caja propia no registra');
select pg_temp.como('CON');
select public.asignar_caja((select id from quien where rol = 'VEN'), 'ahorro', 'BOB', 'ADE');
select pg_temp.como('VEN');
insert into ids select 'aho', (pg_temp.ahorro('a3') ->> 'operacion_id')::uuid;
select is(pg_temp.saldo('ADE'), 20.00, 'el ahorro entra en su caja de ahorro');
select is(public.ahorro_por_clave('a3') ->> 'operacion_id', pg_temp.v('aho')::text, 'recupera su envío');
select lives_ok($$select public.imprimir_recibos(array[pg_temp.v('aho')])$$, 'imprime el recibo de ahorro');
select lives_ok($$select pg_temp.hoja(5, 'v3', 10)$$, 'y cobra ahorro junto a la hoja');
select is(pg_temp.saldo('IDE') || ' ' || pg_temp.saldo('ADE'), '180.00 30.00', 'cada cosa en su caja');
select matches(pg_temp.err($$select public.anular_recibos(array[pg_temp.v('aho')], 'motivo largo')$$), '^42501', 'no anula');
select pg_temp.como('FIS');
select matches(pg_temp.err($$select pg_temp.ahorro('f1')$$), '^42501: rol insuficiente', 'fiscalización sigue sin cobrar');
select pg_temp.como('VEN-B');
select results_eq('select delegado_hojas, delegado_ahorro from public.v_ajustes', 'values (false, false)', 'el interruptor es de cada organización');

-- ============================================================ apagarlo con dinero en su caja
select pg_temp.como('ADM');
select is(pg_temp.err('select public.guardar_delegado_cobro(false, false)'),
  'P0001: El delegado todavía tiene dinero: Ahorro del delegado (Bs 30,00), Caja del delegado (Bs 180,00). Recíbelo con un traspaso a otra caja o al banco y vuelve a intentarlo.',
  'no se apaga hasta que entregue');
select matches(pg_temp.err('select public.guardar_delegado_cobro(true, false)'), 'tiene dinero: Ahorro del delegado \(Bs 30,00\)\. ', 'apagar solo el ahorro mira solo esa caja');
select matches(pg_temp.err($$select public.desactivar_usuario((select id from quien where rol = 'VEN'))$$), 'tiene dinero: Ahorro del delegado', 'ni se da de baja a quien lo tiene');
select matches(pg_temp.err($$select public.asignar_rol((select id from quien where rol = 'VEN'), 'FIS')$$), 'tiene dinero: Ahorro del delegado', 'ni se le cambia el rol');
select matches(pg_temp.err($$select public.asignar_caja((select id from quien where rol = 'VEN'), 'ingresos', 'BOB', null)$$), 'tiene dinero: Caja del delegado', 'ni se le quita la caja');
select matches(pg_temp.err($$select public.asignar_caja((select id from quien where rol = 'VEN'), 'ingresos', 'BOB', 'ING')$$), 'tiene dinero: Caja del delegado', 'ni se le cambia por otra');
select is(pg_temp.err($$select public.asignar_caja((select id from quien where rol = 'VEN'), 'ingresos', 'BOB', 'IDE')$$), 'ok', 'dejarle la misma sí');
select pg_temp.como('CON');
select lives_ok($$select public.registrar_traspaso('t1', '{"origen":"IDE","destino":"ING","importe":180,"glosa":"Entrega del delegado"}')$$, 'entrega lo de las hojas');
select pg_temp.flush();
select pg_temp.como('ADM');
select lives_ok('select public.guardar_delegado_cobro(false, true)', 'ya se puede apagar la venta de hojas');
select pg_temp.como('VEN');
select matches(pg_temp.err($$select pg_temp.hoja(6, 'v4')$$), '^P0001: El delegado solo mira: no vende', 'y deja de vender');
select is(public.cobrar_hojas('c0000000-0000-0000-0000-000000000003', pg_temp.v('v1'), array['2027-06-14']::date[], null, 90) is not null, true, 'reenviar una venta ya hecha devuelve su recibo, no cobra otra vez');
select is(pg_temp.saldo('IDE'), 0.00, 'la caja sigue en cero');
-- Una caja compartida no frena: la entrega quien se queda con ella.
select pg_temp.como('CON');
select public.asignar_caja((select id from quien where rol = 'AUX'), 'ahorro', 'BOB', 'ADE');
select pg_temp.como('ADM');
select lives_ok('select public.guardar_delegado_cobro(false, false)', 'con la caja compartida con la auxiliar sí se apaga');
-- Los papeles del talonario siguen la misma regla: cuenta quien cobró, no quien los registra.
select pg_temp.como('CON');
select is(pg_temp.papel('T-1', 'registrar_ahorro', 'p1'), 'P0001: El delegado solo mira: no registra ahorro. Administración puede habilitarlo en Configuración, Cajas.', 'un papel suyo no entra con el ahorro apagado');
select is(pg_temp.papel('T-1', 'registrar_ingreso', 'p1'), 'P0001: El delegado solo cobra hojas de ruta y ahorro. Elige a quien recibió el dinero.', 'ni un cobro que nunca pudo hacer');
select pg_temp.como('ADM');
select public.guardar_delegado_cobro(false, true);
select pg_temp.como('CON');
select is(pg_temp.papel('T-1', 'registrar_ahorro', 'p1'), 'ok', 'con el ahorro habilitado, sí');
reset role;
select ok(exists (select 1 from app.audit_log where tabla = 'org' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 'cada cambio queda en la bitácora');

select * from finish();
rollback;
