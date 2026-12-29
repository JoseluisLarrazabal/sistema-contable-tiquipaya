begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- La caja en el cobro (docs/plan-modulo-plan-cuentas.md, parte 4): varias cajas por persona, una habitual, y la elegida viaja con cada cobro.
-- El «hoy» es miércoles 16-jun-2027; con un papel del talonario manda la fecha del papel. Todo con datos ficticios.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select coalesce((app.contingencia() ->> 'fecha')::date, '2027-06-16'::date) $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-000000000002'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A', '2026-01-01'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B', '2026-01-01'); -- antes de la gestión que se cobra
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.u(p text) returns uuid language sql as $$ select id from quien where rol = p $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create function pg_temp.k(n int) returns uuid language sql as $$ select ('c0000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;

select pg_temp.como('ADM-B');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('bbbbbbbb-0000-0000-0000-000000000001', 'v0', 'Plan B', '2026-01-01', 'b0000000-0000-0000-0000-00000000000b');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, 'deudora', 'activo', v.imp, false, 'BOB'
from app.plan_cuentas p cross join (values ('1', 'Activo', false), ('11', 'Caja B', true)) v (codigo, nombre, imp) where p.org_id = 'bbbbbbbb-0000-0000-0000-000000000001';
select public.guardar_caja('BX', 'Caja de otra organización', 'ingresos', 'BOB', '11');

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2026-01-01', pg_temp.u('ADM'));
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false, 'BOB'),
  ('11', 'Caja IC', 'deudora', 'activo', true, false, 'BOB'), ('12', 'Caja IA', 'deudora', 'activo', true, false, 'BOB'), ('13', 'Caja IB', 'deudora', 'activo', true, false, 'BOB'),
  ('14', 'Ahorro AC', 'deudora', 'activo', true, false, 'BOB'), ('15', 'Ahorro AA', 'deudora', 'activo', true, false, 'BOB'), ('16', 'Ahorro AB', 'deudora', 'activo', true, false, 'BOB'),
  ('17', 'Caja IUS', 'deudora', 'activo', true, false, 'USD'), ('18', 'Caja IU2', 'deudora', 'activo', true, false, 'USD'),
  ('19', 'Ahorro AUS', 'deudora', 'activo', true, false, 'USD'), ('10', 'Ahorro AU2', 'deudora', 'activo', true, false, 'USD'),
  ('7', 'Inventario', 'deudora', 'activo', true, false, 'BOB'), ('8', 'Banco general', 'deudora', 'activo', true, false, 'BOB'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false, 'BOB'), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true, 'BOB'), ('22', 'Ahorro de afiliados USD', 'acreedora', 'pasivo', true, true, 'USD'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false, 'BOB'), ('41', 'Ingresos varios', 'acreedora', 'ingreso', true, false, 'BOB'),
  ('5', 'Gastos', 'deudora', 'gasto', false, false, 'BOB'), ('51', 'Costo', 'deudora', 'gasto', true, false, 'BOB')) v (codigo, nombre, nat, clase, imp, aux, mon)
where p.org_id = pg_temp.org();

select public.configurar_serie(s, s, 0) from unnest(array['HR', 'NV', 'FR', 'FA', 'AH', 'IN', 'MV', 'EG', 'CB', 'RC']) s;
-- Una sola caja de cada tipo y moneda al empezar: así trabaja hoy una organización.
select public.guardar_caja('IC', 'Caja de la contadora', 'ingresos', 'BOB', '11');
select public.guardar_caja('AC', 'Ahorro de la contadora', 'ahorro', 'BOB', '14');
select public.guardar_caja('IUS', 'Caja en dólares', 'ingresos', 'USD', '17');
select public.guardar_caja('AUS', 'Ahorro en dólares', 'ahorro', 'USD', '19');
select public.guardar_cuenta_bancaria('BG', 'Banco general', 'Banco Ficticio', '100-1', 'BOB', '8');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVEL', 'Nivelación', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('FRANU', 'Frecuencia anual', 'ingreso_restringido', 'FA', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('LIBRE', 'Otro ingreso', 'ingreso_libre', 'IN', null, false, true, true);
select public.guardar_concepto('AFIL', 'Afiliación', 'ingreso_restringido', 'IN', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'CB', null, false, true);
select pg_temp.como('CON');
select public.guardar_tarifa('HOJA', '2026-01-01', 90);
select public.guardar_tarifa('NIVEL', '2026-01-01', 90);
select public.guardar_tarifa('FRSEM', '2026-01-01', 50);
select public.guardar_tarifa('FRANU', '2026-01-01', 600);
select public.guardar_tarifa('AFIL', '2026-01-01', 40);
select public.guardar_tipo_cambio('2027-06-13', 6.96, 'BCB', 'Ficticio');
select public.guardar_tipo_cambio('2027-06-16', 6.96, 'BCB', 'Ficticio');
select pg_temp.como('ADM');
select public.fijar_uso_concepto('hoja', 'HOJA'), public.fijar_uso_concepto('nivelacion', 'NIVEL'), public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM'),
       public.fijar_uso_concepto('frecuencia_anual', 'FRANU'), public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla(c, 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'NIVEL', 'FRSEM', 'FRANU', 'LIBRE', 'AFIL']) c;
select public.guardar_regla('LIBRE', 'entrada', 'USD', '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select public.guardar_regla_simple('AHORRO', '21', true, false, null, '2026-01-01');
select public.guardar_regla('TRASP', 'salida', null, '2026-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","caja":"destino","importe":"destino"}]');
select public.guardar_regla('AHORRO', s.sentido, 'USD', '2026-01-01', s.l::jsonb) from (values
  ('entrada', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"22","importe":"total","persona":true}]'),
  ('salida', '[{"lado":"debe","cuenta":"22","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]')) s (sentido, l);

select pg_temp.como('CON');
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panter","precio":30,"cuenta_inventario":"7","cuenta_venta":"41","cuenta_costo":"51"}');
select pg_temp.como('ADM');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'ana', public.guardar_persona(null, 'S-002', 'Ana Ficticia', '7654321', 'natural');
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(pg_temp.v('juan'), pg_temp.v('lin'), date '2026-01-01'), public.afiliar(pg_temp.v('ana'), pg_temp.v('lin'), date '2026-01-01');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', pg_temp.v('juan'), '2027-01-01') from generate_series(1, 6) n;
insert into ids select 'n' || n, public.registrar_vehiculo('N' || n, 'hoja_ruta', null, '200' || n || 'NIV', pg_temp.v('juan'), '2027-01-01') from generate_series(1, 2) n;
insert into ids select 'r' || n, public.registrar_vehiculo('R' || n, 'radio_movil', null, '300' || n || 'RAD', pg_temp.v('juan'), '2027-01-01') from generate_series(1, 2) n;
insert into ids select 'q' || n, public.registrar_vehiculo('Q' || n, 'volqueta', null, '400' || n || 'VOL', pg_temp.v('juan'), '2027-01-01') from generate_series(1, 2) n;
update app.vehiculo set created_at = '2026-01-15' where org_id = pg_temp.org();
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2026, 2027) g
where v.org_id = pg_temp.org() and not (v.codigo like 'N%' and g = 2026) and not (v.codigo like 'Q%' and g = 2027);
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, 2026, 46, false, 'fixture de prueba' from app.vehiculo v where v.org_id = pg_temp.org() and v.codigo like 'N%';

create function pg_temp.caja_de_op(p uuid) returns text language sql security definer as $$
  select k.codigo from app.operacion o join app.caja k on k.id = o.caja_id where o.id = p $$;
create function pg_temp.cajas_de_grupo(p uuid) returns text language sql security definer as $$
  select string_agg(k.codigo || ':' || o.total, ' ' order by k.codigo, o.total) from app.operacion o join app.caja k on k.id = o.caja_id
  where o.grupo_id = p and o.revierte_a is null $$;
create function pg_temp.ops() returns bigint language sql security definer as $$ select count(*) from app.operacion where org_id = pg_temp.org() $$;
create function pg_temp.saldo(p text) returns numeric language sql security definer as $$
  select coalesce(sum(m.delta), 0) from app.caja k join app.caja_movimiento m on m.caja_id = k.id where k.org_id = pg_temp.org() and k.codigo = p $$;
-- Cajas cuyo saldo no coincide con su cuenta en el Mayor (en dólares, por el importe en moneda extranjera).
create function pg_temp.cuadre() returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || ' ' || pg_temp.saldo(k.codigo) || ' vs ' || x.mayor, '; '), '')
  from app.caja k cross join lateral (
    select coalesce(sum(case when k.moneda = 'USD' then sign(l.debe - l.haber) * l.importe_me else l.debe - l.haber end), 0) as mayor
    from app.cuenta c join app.asiento_linea l on l.org_id = c.org_id and l.cuenta_id = c.id where c.org_id = k.org_id and c.codigo = k.cuenta_codigo) x
  where k.org_id = pg_temp.org() and pg_temp.saldo(k.codigo) <> x.mayor $$;
create function pg_temp.asignadas(p text) returns text language sql security definer as $$
  select coalesce(string_agg(k.codigo || case when a.habitual then '*' else '' end, ' ' order by k.codigo), '')
  from app.caja_usuario a join app.caja k on k.id = a.caja_id where a.org_id = pg_temp.org() and a.user_id = pg_temp.u(p) $$;

-- Cada función de cobro con la caja como parámetro (nulo: no se envía), y con otra clave/vehículo según n.
create function pg_temp.cobra(p_que text, n int, p_caja text default null, p_caja_ahorro text default null) returns jsonb language plpgsql as $$
declare v jsonb; v_caja jsonb := jsonb_strip_nulls(jsonb_build_object('caja', p_caja));
begin
  v := case p_que
    when 'hojas' then public.cobrar_hojas(pg_temp.k(n), pg_temp.v('v' || n % 10), array['2027-06-14']::date[], 10, 100, p_caja => p_caja, p_caja_ahorro => p_caja_ahorro)
    when 'nivelar' then public.nivelar_hojas(pg_temp.k(300 + n), pg_temp.v('n' || n % 10), 2026, 180, p_caja => p_caja)
    when 'frecuencia' then public.cobrar_frecuencias(pg_temp.k(100 + n), pg_temp.v('r' || n % 10), array['2027-06-14']::date[], 50, p_caja => p_caja)
    when 'anual' then public.cobrar_frecuencia_anual(pg_temp.k(200 + n), pg_temp.v('q' || n % 10), 2027, 600, p_caja => p_caja)
    when 'ingreso' then public.registrar_ingreso('i' || n, jsonb_build_object('concepto', 'AFIL', 'importe', 40, 'fondo', null, 'pagador', 'Pagador ' || n) || v_caja)
    when 'ingreso_usd' then public.registrar_ingreso('u' || n, jsonb_build_object('concepto', 'LIBRE', 'importe', 7, 'moneda', 'USD', 'fondo', null, 'pagador', 'Pagador ' || n) || v_caja)
    when 'ahorro' then public.registrar_ahorro('a' || n, jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 20, 'moneda', 'BOB') || v_caja)
    when 'ahorro_usd' then public.registrar_ahorro('d' || n, jsonb_build_object('persona_id', pg_temp.v('juan'), 'importe', 3, 'moneda', 'USD') || v_caja)
    when 'devolucion' then public.registrar_devolucion_ahorro('dv' || n, jsonb_build_object('persona_id', pg_temp.v('juan'), 'vehiculo_id', null, 'importe', 1, 'moneda', 'BOB',
      'tipo', 'anticipada', 'motivo', 'salud', 'carta', 'Carta ficticia') || v_caja)
    when 'compra' then public.comprar_articulos('co' || n, jsonb_build_object('forma', 'contado', 'respaldo', 'F-' || n, 'lineas', '[{"articulo":"PANTER","cantidad":1,"importe":20}]'::jsonb) || v_caja)
    when 'venta' then public.vender('ve' || n, jsonb_build_object('lineas', '[{"articulo":"PANTER","cantidad":1}]'::jsonb, 'total', 30) || v_caja)
  end;
  perform pg_temp.flush();
  return v;
end $$;
-- Los errores distintos que da una función de cobro al pedirle cada una de esas cajas.
create function pg_temp.rechazos(p_que text, n int, p_cajas text[]) returns text language plpgsql as $$
declare v text; v_c text; v_e text;
begin
  foreach v_c in array p_cajas loop
    v_e := pg_temp.err(format('select pg_temp.cobra(%L, %s, %L)', p_que, n, v_c));
    v_e := case when v_e like 'P0001: La caja ' || v_c || ' no es una caja %' then 'no es'
                when v_e like 'P0001: La caja ' || v_c || ' no está asignada a quien cobra%' then 'ajena'
                when v_e like 'P0001: La caja ' || v_c || ' está inactiva%' then 'inactiva'
                else v_c || ' → ' || v_e end;
    v := concat_ws(', ', v, v_e);
  end loop;
  return v;
end $$;
create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where org_id = pg_temp.org() and codigo = p $$;
create function pg_temp.cortes(p_moneda text, p_monto numeric) returns jsonb language plpgsql security definer as $$
declare v_c numeric; v_r numeric := p_monto; v_n int; v_j jsonb := '{}'::jsonb;
begin
  foreach v_c in array app.cortes_arqueo(p_moneda) loop
    v_n := floor(v_r / v_c);
    if v_n > 0 then v_j := v_j || jsonb_build_object(trim_scale(v_c)::text, v_n); v_r := v_r - v_n * v_c; end if;
  end loop;
  return v_j;
end $$;
create function pg_temp.arquear(p_caja text, p_moneda text default 'BOB') returns numeric language plpgsql as $$
declare v jsonb;
begin
  v := public.registrar_conteo('arq-' || p_caja, pg_temp.caja(p_caja), pg_temp.cortes(p_moneda, pg_temp.saldo(p_caja)), 'recuento de prueba');
  perform public.cerrar_arqueo((v ->> 'conteo_id')::uuid, null);
  return (v ->> 'diferencia')::numeric;
end $$;
create function pg_temp.pre() returns uuid language sql security definer as $$ select (app.precierre_vigente(pg_temp.org())).id $$;
create function pg_temp.pases() returns jsonb language sql security definer as $$
  select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id,
    'fecha', app.fecha_pase(pg_temp.org(), (app.precierre_vigente(pg_temp.org())).fecha))), '{}')
  from app.cierre_cajas(pg_temp.org(), (app.precierre_vigente(pg_temp.org())).fecha, pg_temp.pre()) x where x.importe > 0 $$;
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;

-- ============================================================ una sola caja: igual que hoy, sin asignar nada
select pg_temp.como('AUX');
select is(pg_temp.cajas_de_grupo((pg_temp.cobra('hojas', 1) ->> 'grupo')::uuid), 'AC:10.00 IC:90.00', 'con una caja por tipo se cobra sin elegir ni asignar');
select is(pg_temp.cajas_de_grupo(pg_temp.k(1)), 'AC:10.00 IC:90.00', 'y un reintento devuelve lo mismo');
select is((pg_temp.cobra('hojas', 1, 'IC', 'AC') ->> 'grupo')::uuid, pg_temp.k(1), 'también si la pantalla dice cuál era');
select is((select string_agg(codigo || case when habitual then '*' else '' end, ' ' order by codigo) from public.cajas_cobro()), 'AC* AUS* IC* IUS*', 'la única de cada una se muestra como habitual');

-- ============================================================ varias cajas por persona, una habitual
select pg_temp.como('ADM');
select public.guardar_caja('IA', 'Caja de la auxiliar', 'ingresos', 'BOB', '12');
select public.guardar_caja('IB', 'Segunda caja de la auxiliar', 'ingresos', 'BOB', '13');
select public.guardar_caja('AA', 'Ahorro de la auxiliar', 'ahorro', 'BOB', '15');
select public.guardar_caja('AB', 'Segundo ahorro', 'ahorro', 'BOB', '16');
select public.guardar_caja('IU2', 'Segunda en dólares', 'ingresos', 'USD', '18');
select public.guardar_caja('AU2', 'Segundo ahorro en dólares', 'ahorro', 'USD', '10');

select pg_temp.como('AUX');
select is(pg_temp.err($$select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IA', 'agregar')$$), '42501: rol insuficiente', 'la auxiliar no se asigna cajas');
select pg_temp.como('CON');
select public.cambiar_caja_asignada(pg_temp.u(x.u), x.c, 'agregar') from (values
  ('AUX', 'IA'), ('AUX', 'IB'), ('AUX', 'AA'), ('AUX', 'AB'), ('AUX', 'IUS'), ('AUX', 'IU2'),
  ('CON', 'IC'), ('CON', 'IA'), ('CON', 'AC'), ('CON', 'AA'), ('CON', 'IUS'), ('CON', 'IU2'), ('CON', 'AUS'), ('CON', 'AU2'),
  ('SEC', 'AC'), ('SEC', 'AA'), ('SEC', 'AUS')) x (u, c);
select is(pg_temp.asignadas('AUX'), 'AA* AB IA* IB IU2 IUS*', 'la primera de cada tipo y moneda queda habitual');
select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IB', 'agregar');
select is(pg_temp.asignadas('AUX'), 'AA* AB IA* IB IU2 IUS*', 'repetir no duplica ni cambia la habitual');
select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IB', 'habitual');
select is(pg_temp.asignadas('AUX'), 'AA* AB IA IB* IU2 IUS*', 'cambia la habitual, una sola');
select is(public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IB', 'quitar'), 'Caja de la auxiliar', 'al quitar la habitual dice cuál quedó');
select is(pg_temp.asignadas('AUX'), 'AA* AB IA* IU2 IUS*', 'al quitar la habitual, queda habitual otra');
select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IB', 'agregar');
select is(public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IB', 'quitar'), null, 'quitar otra no cambia la habitual y no dice nada');
select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IB', 'agregar');
select is(pg_temp.err($$select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'AC', 'habitual')$$), 'P0001: Esa caja no está asignada a ese usuario. Recarga la página.', 'habitual solo de lo asignado');
select is(pg_temp.err($$select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'BX', 'agregar')$$), 'P0001: Elige una caja: la cuenta de banco no se asigna.', 'no la de otra organización');
select is(pg_temp.err($$select public.cambiar_caja_asignada(pg_temp.u('ADM-B'), 'IA', 'agregar')$$), 'P0001: Solo se asigna una caja a un usuario activo de la organización.', 'ni a alguien de otra');
-- asignar_caja (lo que usa la web anterior) sigue significando «usa esta»: queda como única.
select public.asignar_caja(pg_temp.u('SEC'), 'ahorro', 'BOB', 'AA');
select is(pg_temp.asignadas('SEC'), 'AA* AUS*', 'asignar_caja deja solo esa');
select public.asignar_caja(pg_temp.u('SEC'), 'ahorro', 'BOB', 'AC');
select is(pg_temp.asignadas('SEC'), 'AC* AUS*', 'o la cambia por otra');
select public.cambiar_caja_asignada(pg_temp.u('SEC'), 'AA', 'agregar');

select pg_temp.como('AUX');
select is((select string_agg(codigo || case when habitual then '*' else '' end, ' ' order by codigo) from public.cajas_cobro()), 'AA* AB IA* IB IU2 IUS*', 'cada quien ve las suyas y cuál es la habitual');
select matches(pg_temp.err($$select * from public.cajas_cobro(pg_temp.u('CON'))$$), '^42501', 'no las de otra persona');
select pg_temp.como('CON');
select is((select count(*)::int from public.cajas_cobro(pg_temp.u('AUX'))), 6, 'Contabilidad sí, para el talonario');
select is((select caja_ingresos || ' / ' || caja_ahorro from public.ahorro_responsables() where email = 'aux@test.local'),
  'Caja de la auxiliar, Segunda caja de la auxiliar / Ahorro de la auxiliar, Segundo ahorro', 'quién recibe el ahorro, con todas sus cajas');

-- ============================================================ lo que no se acepta, en cada función de cobro
-- Ajena (IC es de la contadora), de otro tipo, de otra moneda, de otra organización e inexistente.
select pg_temp.como('AUX');
select is(pg_temp.rechazos('hojas', 2, '{IC,AA,IUS,BX,NO}'), 'ajena, no es, no es, no es, no es', 'hojas');
select is(pg_temp.err($$select pg_temp.cobra('hojas', 2, 'IA', 'AC')$$), 'P0001: La caja AC no está asignada a quien cobra. Recarga la página y vuelve a intentar.', 'el ahorro de la hoja, en una caja de ahorro ajena no');
select matches(pg_temp.err($$select pg_temp.cobra('hojas', 2, 'IA', 'IB')$$), '^P0001: La caja IB no es una caja de ahorro en bolivianos', 'ni en una general');
select is(pg_temp.rechazos('nivelar', 1, '{IC,AA,IUS,BX}'), 'ajena, no es, no es, no es', 'nivelación');
select is(pg_temp.rechazos('frecuencia', 1, '{IC,AA,IUS,BX}'), 'ajena, no es, no es, no es', 'frecuencia semanal');
select is(pg_temp.rechazos('anual', 1, '{IC,AA,IUS,BX}'), 'ajena, no es, no es, no es', 'frecuencia anual');
select is(pg_temp.rechazos('ingreso', 2, '{IC,AA,IUS,BX}'), 'ajena, no es, no es, no es', 'otros ingresos');
select is(pg_temp.rechazos('ingreso_usd', 2, '{IA,AUS,BX}'), 'no es, no es, no es', 'otros ingresos en dólares');
select is(pg_temp.rechazos('ahorro', 2, '{AC,IA,AUS,BX}'), 'ajena, no es, no es, no es', 'ahorro');
select is(pg_temp.rechazos('venta', 2, '{IC,AA,IUS,BX}'), 'ajena, no es, no es, no es', 'venta de material');
select pg_temp.como('CON');
select is(pg_temp.rechazos('compra', 2, '{IB,AC,IUS,BX}'), 'ajena, no es, no es, no es', 'compra al contado');
select is(pg_temp.rechazos('ahorro_usd', 2, '{IUS,AC,BX}'), 'no es, no es, no es', 'ahorro en dólares');
select is(pg_temp.rechazos('devolucion', 2, '{AB,IA,AUS,BX}'), 'ajena, no es, no es, no es', 'devolución de ahorro');
select matches(pg_temp.err($$select public.comprar_articulos('cred', '{"forma":"credito","caja":"IC","cuenta":"2","persona_id":null,"lineas":[{"articulo":"PANTER","cantidad":1,"importe":1}]}')$$),
  '^P0001: al crédito no sale dinero', 'al crédito no se elige caja');

-- Inactiva: la cuenta de la caja apagada en el plan (la pantalla del plan no lo deja; aquí se fuerza).
reset role;
update app.cuenta set activa = false where org_id = pg_temp.org() and codigo in ('13', '16', '18', '10');
set local role authenticated;
select pg_temp.como('AUX');
select is((select string_agg(codigo, ' ' order by codigo) from public.cajas_cobro()), 'AA IA IUS', 'la caja inactiva no se ofrece');
select is(concat_ws('; ', pg_temp.rechazos('hojas', 2, '{IB}'), pg_temp.rechazos('nivelar', 1, '{IB}'), pg_temp.rechazos('frecuencia', 1, '{IB}'), pg_temp.rechazos('anual', 1, '{IB}'),
    pg_temp.rechazos('ingreso', 2, '{IB}'), pg_temp.rechazos('ingreso_usd', 2, '{IU2}'), pg_temp.rechazos('ahorro', 2, '{AB}'), pg_temp.rechazos('venta', 2, '{IB}')),
  'inactiva; inactiva; inactiva; inactiva; inactiva; inactiva; inactiva; inactiva', 'inactiva: rechazada en cada función');
select matches(pg_temp.err($$select pg_temp.cobra('hojas', 2, 'IA', 'AB')$$), '^P0001: La caja AB está inactiva', 'y la del ahorro de la hoja');
reset role;
update app.cuenta set activa = true where org_id = pg_temp.org() and codigo in ('13', '16', '18', '10');
select is((select count(*)::int from app.operacion where org_id = pg_temp.org()), 2, 'ningún rechazo dejó nada: siguen los dos recibos del primer cobro');
set local role authenticated;

-- ============================================================ cada cobro en la caja elegida; sin elegir, en la habitual
select pg_temp.como('AUX');
select is(pg_temp.cajas_de_grupo((pg_temp.cobra('hojas', 2, 'IB', 'AB') ->> 'grupo')::uuid), 'AB:10.00 IB:90.00', 'hoja y ahorro, cada uno en la elegida');
select is(pg_temp.cajas_de_grupo((pg_temp.cobra('hojas', 3) ->> 'grupo')::uuid), 'AA:10.00 IA:90.00', 'sin elegir, en las habituales');
select is(pg_temp.cajas_de_grupo((pg_temp.cobra('nivelar', 1, 'IB') ->> 'grupo')::uuid), 'IB:180.00', 'nivelación');
select is(pg_temp.cajas_de_grupo((pg_temp.cobra('frecuencia', 1, 'IB') ->> 'grupo')::uuid), 'IB:50.00', 'frecuencia semanal');
select is(pg_temp.cajas_de_grupo((pg_temp.cobra('anual', 1, 'IB') ->> 'grupo')::uuid), 'IB:600.00', 'frecuencia anual');
select is(pg_temp.caja_de_op((pg_temp.cobra('ingreso', 1, 'IB') ->> 'operacion_id')::uuid), 'IB', 'otros ingresos');
select is(pg_temp.caja_de_op((pg_temp.cobra('ingreso', 2) ->> 'operacion_id')::uuid), 'IA', 'otros ingresos, habitual');
select is(pg_temp.caja_de_op((pg_temp.cobra('ahorro', 1, 'AB') ->> 'operacion_id')::uuid), 'AB', 'ahorro');
select is(pg_temp.caja_de_op((pg_temp.cobra('ahorro', 2) ->> 'operacion_id')::uuid), 'AA', 'ahorro, habitual');
select pg_temp.como('CON');
select is(pg_temp.caja_de_op((pg_temp.cobra('ahorro_usd', 1, 'AU2') ->> 'operacion_id')::uuid), 'AU2', 'ahorro en dólares');
select lives_ok($$select pg_temp.cobra('ingreso', 7, 'IA')$$, 'la contadora cobra en la segunda suya');
select is(pg_temp.caja_de_op((pg_temp.cobra('ingreso_usd', 1, 'IU2') ->> 'operacion_id')::uuid), 'IU2', 'en dólares');
select lives_ok($$select pg_temp.cobra('compra', 1, 'IA')$$, 'compra al contado de la caja elegida');
reset role;
select is((select k.codigo from app.operacion o join app.caja k on k.id = o.caja_id where o.idempotency_key = 'compra:co1'), 'IA', 'salió de esa');
set local role authenticated;
select pg_temp.como('AUX');
select lives_ok($$select pg_temp.cobra('venta', 1, 'IA')$$, 'venta');
reset role;
select is((select k.codigo from app.operacion o join app.caja k on k.id = o.caja_id where o.idempotency_key = 'venta:ve1'), 'IA', 'entró en la elegida');
set local role authenticated;
select pg_temp.como('CON');
select is(pg_temp.caja_de_op((pg_temp.cobra('devolucion', 1, 'AA') ->> 'operacion_id')::uuid), 'AA', 'la devolución sale de la caja elegida');

-- ============================================================ reintentos: ni cambian de caja ni duplican
reset role;
create temp table antes as select pg_temp.ops() as n;
grant select on antes to authenticated;
set local role authenticated;
select pg_temp.como('AUX');
select is(pg_temp.err($$select pg_temp.cobra('hojas', 2, 'IA', 'AB')$$), 'P0001: la clave ' || pg_temp.k(2) || ' ya se usó con otros datos', 'hojas con otra caja: otros datos');
select is(pg_temp.err($$select pg_temp.cobra('hojas', 2, 'IB', 'AA')$$), 'P0001: la clave ' || pg_temp.k(2) || ' ya se usó con otros datos', 'o con otra de ahorro');
select is(pg_temp.err($$select pg_temp.cobra('nivelar', 1, 'IA')$$), 'P0001: la clave ' || pg_temp.k(301) || ' ya se usó con otros datos', 'nivelación');
select is(pg_temp.err($$select pg_temp.cobra('frecuencia', 1, 'IA')$$), 'P0001: la clave ' || pg_temp.k(101) || ' ya se usó con otros datos', 'frecuencia');
select is(pg_temp.err($$select pg_temp.cobra('anual', 1, 'IA')$$), 'P0001: la clave ' || pg_temp.k(201) || ' ya se usó con otros datos', 'anual');
select is(pg_temp.err($$select pg_temp.cobra('ingreso', 1, 'IA')$$), 'P0001: la clave i1 ya se usó con otros datos', 'ingreso');
select is(pg_temp.err($$select pg_temp.cobra('ahorro', 1, 'AA')$$), 'P0001: La clave a1 ya se usó con otros datos.', 'ahorro');
select is(pg_temp.err($$select pg_temp.cobra('venta', 1, 'IB')$$), 'P0001: la clave ve1 ya se usó con otros datos', 'venta');
select lives_ok($$select pg_temp.cobra('hojas', 2, 'IB', 'AB'), pg_temp.cobra('hojas', 2), pg_temp.cobra('nivelar', 1, 'IB'), pg_temp.cobra('frecuencia', 1),
  pg_temp.cobra('anual', 1, 'IB'), pg_temp.cobra('ingreso', 1, 'IB'), pg_temp.cobra('ingreso', 1), pg_temp.cobra('ahorro', 1), pg_temp.cobra('venta', 1, 'IA')$$,
  'con la misma caja, o sin decirla, devuelven lo registrado');
select pg_temp.como('CON');
select is(pg_temp.err($$select pg_temp.cobra('devolucion', 1, 'AC')$$), 'P0001: La clave dv1 ya se usó con otros datos.', 'devolución');
select is(pg_temp.err($$select pg_temp.cobra('compra', 1, 'IC')$$), 'P0001: la clave co1 ya se usó con otros datos', 'compra');
select is(pg_temp.ops(), (select n from antes), 'ni un movimiento de más');
-- Cambiar la habitual después no mueve el reintento.
select public.cambiar_caja_asignada(pg_temp.u('AUX'), 'IB', 'habitual');
select pg_temp.como('AUX');
select is(pg_temp.caja_de_op((pg_temp.cobra('ingreso', 2) ->> 'operacion_id')::uuid), 'IA', 'el reintento devuelve el recibo de la caja donde entró');
select is(pg_temp.caja_de_op((pg_temp.cobra('ingreso', 3) ->> 'operacion_id')::uuid), 'IB', 'y lo nuevo entra en la habitual de ahora');

-- ============================================================ anular y corregir: vuelve a la caja original
select pg_temp.como('CON');
select lives_ok($$select public.anular_recibos(array(select o.id from app.operacion o where o.grupo_id = pg_temp.k(2) and o.revierte_a is null), 'cobrado por error'), pg_temp.flush()$$, 'se anula la hoja con ahorro');
reset role;
select is((select string_agg(k.codigo || ':' || o.total, ' ' order by k.codigo) from app.operacion o join app.caja k on k.id = o.caja_id
  where o.revierte_a in (select x.id from app.operacion x where x.grupo_id = pg_temp.k(2))), 'AB:10.00 IB:90.00', 'cada anulación sale de la caja del cobro');
set local role authenticated;
select lives_ok($$select public.corregir_ahorro((select o.id from app.operacion o where o.idempotency_key = 'ahorro:a1'), pg_temp.v('ana'), 'era de otra socia'), pg_temp.flush()$$, 'se corrige un ahorro');
reset role;
select is((select string_agg(distinct k.codigo, ' ') from app.operacion o join app.caja k on k.id = o.caja_id, app.operacion x
  where x.idempotency_key = 'ahorro:a1' and (o.idempotency_key = 'ahorro-corrige:' || x.id or o.revierte_a = x.id)), 'AB', 'entra y sale de la caja original');

-- ============================================================ talonario: la caja es de quien cobró
set local role authenticated;
select pg_temp.como('CON');
create function pg_temp.papel(p_num text, n int, p_caja text) returns jsonb language sql as $$
  select public.registrar_contingencia('2027-06-13', pg_temp.u('AUX'), p_num, 'registrar_ingreso', jsonb_build_object('p_clave', pg_temp.k(n),
    'p_aceptar_duplicado', false, 'p_datos', jsonb_strip_nulls(jsonb_build_object('concepto', 'AFIL', 'importe', 40, 'fondo', null, 'pagador', 'Papel ' || n, 'caja', p_caja)))) $$;
create function pg_temp.papel_hoja(p_num text, n int, p_caja text, p_ahorro text) returns jsonb language sql as $$
  select public.registrar_contingencia('2027-06-13', pg_temp.u('AUX'), p_num, 'cobrar_hojas', jsonb_build_object('p_clave', pg_temp.k(n), 'p_vehiculo', pg_temp.v('v4'),
    'p_lunes', array['2027-06-07'], 'p_ahorro', 10, 'p_total_esperado', 100, 'p_atrasadas', 0, 'p_caja', p_caja, 'p_caja_ahorro', p_ahorro)) $$;
grant execute on function pg_temp.papel(text, int, text), pg_temp.papel_hoja(text, int, text, text) to authenticated;
select matches(pg_temp.err($$select pg_temp.papel('11', 91, 'IC')$$), '^P0001: La caja IC no está asignada a quien cobra', 'no la de quien registra');
select lives_ok($$select pg_temp.papel('11', 91, 'IA'), pg_temp.flush()$$, 'la de quien cobró');
select lives_ok($$select pg_temp.papel_hoja('12', 92, 'IA', 'AB'), pg_temp.flush()$$, 'y en la hoja del papel');
select matches(pg_temp.err($$select pg_temp.papel('11', 91, 'IB')$$), '^P0001: la clave .* ya se usó con otros datos', 'el reintento no cambia de caja');
reset role;
select is((select string_agg(k.codigo, ' ' order by k.codigo) from app.operacion o join app.caja k on k.id = o.caja_id where o.org_id = pg_temp.org() and o.numero_externo in ('11', '12')),
  'AB IA IA', 'cada papel en su caja');

-- Un papel anterior a un cambio de plan entra en su caja aunque hoy esa cuenta no sirva; el cobro normal sigue rechazando.
update app.cuenta set activa = false where org_id = pg_temp.org() and codigo = '13';
set local role authenticated;
select pg_temp.como('CON');
select lives_ok($$select pg_temp.papel('13', 93, 'IB'), pg_temp.flush()$$, 'el papel no exige que la cuenta de la caja siga activa');
select pg_temp.como('AUX');
select is(pg_temp.rechazos('ingreso', 9, '{IB}'), 'inactiva', 'el cobro de hoy sí');
reset role;
select is((select k.codigo from app.operacion o join app.caja k on k.id = o.caja_id where o.org_id = pg_temp.org() and o.numero_externo = '13'), 'IB', 'y quedó en esa caja');
-- Con la cuenta apagada el asiento queda pendiente con su motivo (como cualquier otro); al corregir el plan, Contabilidad lo contabiliza.
select is((select count(*)::int from app.operacion_pendiente where org_id = pg_temp.org()), 1, 'su asiento queda pendiente');
update app.cuenta set activa = true where org_id = pg_temp.org() and codigo = '13';
set local role authenticated;
select pg_temp.como('CON');
select is((public.contabilizar_pendientes(10) ->> 'pendientes')::int, 0, 'y se contabiliza al corregir el plan');
reset role;

-- ============================================================ arqueo: cada responsable todas las suyas, y cuadra con el Mayor
set local role authenticated;
select pg_temp.como('AUX');
select is((select string_agg(codigo, ' ' order by codigo) from public.cajas_arqueo()), 'AA AB IA IB IU2 IUS', 'la auxiliar cuenta todas sus cajas');
select is((select count(*)::int from unnest(array['IA', 'IB']) c where pg_temp.err(format($q$select public.arqueo_datos((select id from public.cajas_arqueo() where codigo = %L))$q$, c)) = 'ok'), 2,
  'y abre el arqueo de las dos generales');

-- ============================================================ cierre del día con varias cajas por persona
select pg_temp.como('CON');
select public.fijar_destino_cierre(x, 'BG') from unnest(array['IC', 'IA', 'IB']) x;
select lives_ok($$select public.precierre_dia('p-hoy', '2027-06-16')$$, 'precierre');
select matches(pg_temp.err($$select public.cerrar_dia('c-0', pg_temp.pre(), pg_temp.pases())$$), '^P0001: Falta contar', 'sin contar todas las cajas generales no se cierra');
select pg_temp.como('AUX');
select is(pg_temp.arquear('IA') + pg_temp.arquear('IB'), 0.00, 'la auxiliar cuenta sus dos cajas y cuadran');
select is(pg_temp.arquear('IUS', 'USD') + pg_temp.arquear('IU2', 'USD'), 0.00, 'y las de dólares');
select pg_temp.como('CON');
select is(pg_temp.arquear('IC'), 0.00, 'la contadora, la suya');
select lives_ok($$select public.cerrar_dia('c-1', pg_temp.pre(), pg_temp.pases()), pg_temp.flush()$$, 'cierra');
reset role;
select is((select string_agg(k.codigo, ' ' order by k.codigo) from app.operacion o join app.caja k on k.id = o.caja_id
  where o.org_id = pg_temp.org() and o.origen = 'cierre_pase'), 'IA IB IC', 'cada caja general pasa lo suyo al banco');
select is(pg_temp.cuadre(), '', 'cada caja y el banco: su saldo es el de su cuenta en el Mayor');

select * from finish();
rollback;
