begin;
-- Ahorros sueltos anteriores a la regla «solo con la hoja» (234): la prueba los necesita como dato.
create or replace function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select true $$;
select no_plan();

-- CTB-13 e INV-03: ajustes controlados. Después de cada uno, el detalle por persona o artículo suma el saldo de su cuenta.

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
create temp table r (k text primary key, j jsonb);
grant all on r to authenticated;
create function pg_temp.rpc(p_k text, p_f text, p_datos jsonb) returns text language plpgsql as $$
declare v jsonb;
begin
  execute format('select public.%I($1, $2)', p_f) into v using p_k, p_datos;
  set constraints all immediate; set constraints all deferred;
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.id(p_k text, p_c text) returns uuid language sql as $$ select (j ->> p_c)::uuid from r where k = p_k $$;
create function pg_temp.tasas(p date) returns numeric[] language sql security definer as $$ select array_agg(trim_scale(t)) from app.tasas_vivas('aaaaaaaa-0000-0000-0000-000000000001', p) t $$;
create function pg_temp.asiento(p_a uuid) returns text language sql security definer as $$
  select a.tipo || ': ' || string_agg(c.codigo || ' ' || l.debe || '/' || l.haber || coalesce(' ' || p.codigo, '') || coalesce(' ' || f.codigo, ''), ', ' order by l.n)
  from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id
  left join app.persona p on p.id = l.persona_id left join app.centro_costo f on f.id = l.centro_costo_id where a.id = p_a group by a.id, a.tipo $$;
create function pg_temp.glosa(p uuid) returns text language sql security definer as $$ select glosa from app.asiento where id = p or operacion_id = p $$;
create function pg_temp.mayor(p_c text, p_persona text default null) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id left join app.persona p on p.id = l.persona_id
  where c.codigo = p_c and c.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and (p_persona is null or p.codigo = p_persona) $$;
create function pg_temp.stock(p text) returns text language sql as $$ select cantidad || ' / ' || valor from public.materiales() where codigo = p $$;
create function pg_temp.saldo(p text) returns numeric language sql as $$ select coalesce((select saldo from public.ahorro_de_persona(pg_temp.v(p)) where moneda = 'BOB'), 0) $$;
create function pg_temp.caja(p text) returns numeric language sql security definer as $$
  select app.caja_saldo(k.org_id, k.id) from app.caja k where k.codigo = p and k.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' $$;
create function pg_temp.deudas(p_tipo text, p_cuenta text) returns numeric language sql as $$
  select coalesce((public.lista_obligaciones(jsonb_build_object('tipo', p_tipo, 'cuenta', p_cuenta)) -> 'totales' -> 0 ->> 'saldo')::numeric, 0) $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, v.aux, v.mon
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, 'BOB'), ('11', 'Caja', 'deudora', 'activo', false, 'BOB'), ('12', 'Caja ahorro', 'deudora', 'activo', false, 'BOB'),
  ('13', 'Inventario', 'deudora', 'activo', false, 'BOB'), ('14', 'Préstamos por cobrar', 'deudora', 'activo', true, 'BOB'), ('15', 'Anticipos por cobrar', 'deudora', 'activo', true, 'BOB'),
  ('16', 'Préstamos en dólares', 'deudora', 'activo', true, 'USD'), ('17', 'Otros en dólares', 'deudora', 'activo', true, 'USD'),
  ('18', 'Ahorro en dólares', 'deudora', 'activo', false, 'USD'),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, 'BOB'), ('21', 'Ahorro', 'acreedora', 'pasivo', true, 'BOB'), ('22', 'Proveedores', 'acreedora', 'pasivo', true, 'BOB'),
  ('23', 'Garantías', 'acreedora', 'pasivo', true, 'BOB'), ('24', 'Ahorro de socios en dólares', 'acreedora', 'pasivo', true, 'USD'), ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB'), ('31', 'Saldos', 'acreedora', 'patrimonio', false, 'BOB'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, 'BOB'), ('41', 'Ventas', 'acreedora', 'ingreso', false, 'BOB'), ('43', 'Sobrantes', 'acreedora', 'ingreso', false, 'BOB'),
  ('6', 'Gastos', 'deudora', 'gasto', false, 'BOB'), ('61', 'Costo', 'deudora', 'gasto', false, 'BOB'), ('64', 'Mermas', 'deudora', 'gasto', false, 'BOB')) v (codigo, nombre, nat, clase, aux, mon)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.guardar_centro_costo('BC', 'Bolsa Común', '2026-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['EG', 'RC', 'MV', 'AH']) s;
select public.guardar_caja('ING', 'Caja principal', 'ingresos', 'BOB', '11'), public.guardar_caja('AHO', 'Caja ahorro', 'ahorro', 'BOB', '12'), public.guardar_caja('AHU', 'Ahorro en dólares', 'ahorro', 'USD', '18');
select public.guardar_concepto('DEUDAE', 'Cobro de deuda', 'cobro_cxc', 'RC', null, true, true, true, '{CON}'), public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select public.fijar_uso_concepto('deuda_entrada', 'DEUDAE'), public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla('DEUDAE', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},
  {"lado":"haber","cuenta":"43","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"64","importe":"diferencia_cambio"}]');
select public.guardar_regla('AHORRO', 'entrada', 'BOB', '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]'),
  public.guardar_regla('AHORRO', 'entrada', 'USD', '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"24","importe":"total","persona":true}]'),
  public.guardar_regla('AHORRO', 'salida', 'BOB', '2026-01-01', '[{"lado":"debe","cuenta":"21","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.marcar_cuenta_deuda(c, 'cobrar') from unnest(array['14', '15', '16', '17']) c;
select public.marcar_cuenta_deuda('22', 'pagar'), public.marcar_cuenta_deuda('23', 'pagar');
insert into ids select 'ana', public.guardar_persona(null, 'P-1', 'Ana Ficticia', '111', 'natural');
insert into ids select 'beto', public.guardar_persona(null, 'P-2', 'Beto Ficticio', '222', 'natural');
insert into ids select 'cata', public.guardar_persona(null, 'P-3', 'Cata Ficticia', '333', 'natural'); -- no es socia
insert into ids select 'lin', public.guardar_linea('L1', 'Línea uno');
select public.afiliar(pg_temp.v('ana'), pg_temp.v('lin'), date '2026-01-01'), public.afiliar(pg_temp.v('beto'), pg_temp.v('lin'), date '2026-01-01');
grant execute on all functions in schema pg_temp to authenticated;

set local role authenticated;
select pg_temp.como('CON');
select public.guardar_tipo_cambio('2027-06-16', 6.96, 'BCB', 'Ficticio');

-- ============================================================ inventario
select public.crear_articulo('{"codigo":"PANTER","nombre":"Panters","precio":35,"cuenta_inventario":"13","cuenta_venta":"41","cuenta_costo":"61","fondo":"BC"}');
create function pg_temp.contar(p_k text, p_contadas int, p_quedan int, p_mas jsonb default '{}') returns text language sql as $$
  select pg_temp.rpc(p_k, 'ajustar_existencia', jsonb_build_object('articulo', 'PANTER', 'contadas', p_contadas, 'quedan', p_quedan, 'motivo', 'Conteo de junio', 'respaldo', 'Acta 4')
    || case when p_contadas < p_quedan then '{"cuenta":"64","fondo":"BC"}'::jsonb else '{"cuenta":"43","fondo":"BC"}'::jsonb end || p_mas) $$;
select is(pg_temp.contar('c0', 2, 0), 'P0001: no quedaba ninguna unidad con valor: escribe cuánto valen las que encontraste', 'sin existencia, el valor de lo encontrado lo escribe la contadora');
select is(pg_temp.rpc('ini', 'cargar_existencia_inicial', '{"articulo":"PANTER","cantidad":3,"valor":100,"cuenta":"31"}'), 'ok', 'tres panters por Bs 100');
select is(pg_temp.contar('c1', 2, 3), 'ok', 'falta uno');
select is(pg_temp.stock('PANTER'), '2 / 66.67', 'sale a su costo promedio');
select is(pg_temp.asiento(pg_temp.id('c1', 'asiento_id')), 'ajuste: 64 33.33/0.00 BC, 13 0.00/33.33', 'Debe merma, Haber inventario, como asiento de ajuste');
select is(pg_temp.glosa(pg_temp.id('c1', 'asiento_id')), 'Ajuste de inventario, faltan 1 de Panters: Conteo de junio, respaldo Acta 4', 'la glosa dice qué, por qué y con qué respaldo');
select is(pg_temp.contar('c1', 2, 3), 'ok', 'repetir el envío no ajusta dos veces');
select is(pg_temp.stock('PANTER'), '2 / 66.67', 'sigue igual');
select is(pg_temp.contar('c1', 1, 3), 'P0001: la clave c1 ya se usó con otros datos', 'la misma clave con otro conteo se rechaza');
select is(pg_temp.contar('c2', 1, 3), 'P0001: mientras contabas cambió la existencia de Panters: ahora quedan 2. Revisa el conteo', 'si la existencia cambió mientras contaba, avisa');
select is(pg_temp.contar('c2', 2, 2), 'P0001: el conteo coincide con el sistema: no hay nada que ajustar', 'sin diferencia no hay asiento');
select is(pg_temp.contar('c2', 4, 2, '{"valor":5}'), 'P0001: el valor lo calcula el sistema con el costo promedio', 'con existencia, el valor no se inventa');
select is(pg_temp.contar('c2', -1, 2), 'P0001: unidades contadas fuera de rango', 'no se cuentan unidades negativas');
select is(pg_temp.contar('c2', 1, 2, '{"respaldo":""}') like 'P0001: %respaldo%', true, 'sin respaldo no');
select is(pg_temp.contar('c2', 1, 2, '{"motivo":" "}') like 'P0001: %motivo%', true, 'sin motivo no');
select is(pg_temp.contar('c2', 1, 2, '{"fondo":null}') like 'P0001: %exige fondo%', true, 'un gasto lleva fondo');
select is(pg_temp.contar('c2', 1, 2, '{"cuenta":"11","fondo":null}') like 'P0001: %de cajas y bancos%', true, 'no contra una caja');
select is(pg_temp.contar('c2', 4, 2), 'ok', 'sobran dos');
select is(pg_temp.stock('PANTER'), '4 / 133.34', 'entran al costo promedio');
select is(pg_temp.err(format('select public.anular_existencia_inicial(%L, %L)', pg_temp.id('c1', 'asiento_id'), 'conteo mal hecho')),
  'P0001: hay movimientos posteriores del artículo: anúlalos antes, o vuelve a contar', 'un ajuste viejo no se anula');
select is((select string_agg(clase || ' ' || coalesce(anulable_como, '-'), ', ' order by saldo_cantidad desc) from public.inventario_movimientos('PANTER')), 'ajuste inicial, inicial -, ajuste -', 'solo el último se ofrece para anular');
select is(pg_temp.err(format('select public.anular_existencia_inicial(%L, %L)', pg_temp.id('c2', 'asiento_id'), 'conteo mal hecho')), 'ok', 'el último sí');
select is(pg_temp.stock('PANTER'), '2 / 66.67', 'y vuelve a lo de antes');
select is(pg_temp.contar('c3', 0, 2), 'ok', 'no queda ninguno');
select is(pg_temp.stock('PANTER'), '0 / 0.00', 'cero unidades, cero valor');
select is(pg_temp.contar('c4', 1, 0, '{"valor":30}'), 'ok', 'aparece uno, con su valor');
select is(pg_temp.mayor('13'), (select sum(valor) from public.materiales()), 'el inventario suma el saldo de su cuenta');
select is(pg_temp.err($$select public.guardar_minimo('PANTER', 5)$$), 'ok', 'mínimo');
select is((select cantidad < minimo from public.materiales()), true, 'la lista dice que está por debajo');
select is(pg_temp.err($$select public.guardar_minimo('PANTER', 0)$$) like 'P0001: El mínimo va%', true, 'el mínimo es de uno en adelante');
select is(pg_temp.err($$select public.guardar_minimo('PANTER', null)$$), 'ok', 'y se puede quitar');
select is(pg_temp.err($$select public.guardar_minimo('NADA', 1)$$), 'P0002: Artículo no encontrado.', 'artículo que no existe');
select is((select unidad from public.materiales()), 'Unidad', 'sin elegirla, se cuenta por unidad');
select is(pg_temp.err($$select public.guardar_minimo('PANTER', 5, 'Par')$$), 'ok', 'la unidad se cambia');
select is(pg_temp.err($$select public.guardar_minimo('PANTER', 6)$$), 'ok', 'cambiar solo el mínimo');
select is((select unidad || ' ' || minimo from public.materiales()), 'Par 6', 'no toca la unidad');
select is(pg_temp.err($$select public.guardar_minimo('PANTER', 6, 'Costal')$$), 'P0001: Elige la unidad de la lista.', 'una unidad fuera de la lista se rechaza');
select is(pg_temp.err($$select public.crear_articulo('{"codigo":"LOGO","nombre":"Logos","precio":10,"cuenta_inventario":"13","cuenta_venta":"41","cuenta_costo":"61","unidad":"Juego","minimo":4}')$$), 'ok', 'el alta admite unidad y stock mínimo');
select is((select unidad || ' ' || minimo || ' ' || cantidad from public.materiales() where codigo = 'LOGO'), 'Juego 4 0', 'y quedan puestos, con stock cero');
select is((select unidad from public.articulos_en_venta() where codigo = 'LOGO'), 'Juego', 'quien vende también ve la unidad');

-- ============================================================ deudas
create function pg_temp.reclas(p_k text, p_deuda text, p_mas jsonb) returns text language sql as $$
  select pg_temp.rpc(p_k, 'reclasificar_obligacion', jsonb_build_object('obligacion_id', pg_temp.id(p_deuda, 'obligacion_id'), 'motivo', 'Mal cargada', 'respaldo', 'Nota 7') || p_mas) $$;
select is(pg_temp.rpc('d1', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.v('ana'), 'cuenta', '14', 'contrapartida', '{"cuenta":"31"}'::jsonb,
  'moneda', 'BOB', 'importe', 300, 'fecha', '2027-06-01', 'descripcion', 'Préstamo', 'cuotas',
  '[{"vencimiento":"2027-07-01","importe":100},{"vencimiento":"2027-08-01","importe":100},{"vencimiento":"2027-09-01","importe":100}]'::jsonb)), 'ok', 'préstamo en tres cuotas');
select is(pg_temp.rpc('p1', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.id('d1', 'obligacion_id'), 'caja', 'ING', 'importe', 150)), 'ok', 'paga una cuota y media');
select is(pg_temp.reclas('x', 'd1', '{}'), 'P0001: elige otra cuenta u otra persona: así queda igual', 'algo tiene que cambiar');
select is(pg_temp.reclas('x', 'd1', '{"cuenta":"22"}') like 'P0001: la cuenta 22 es de deudas por pagar%', true, 'una deuda por cobrar no pasa a una cuenta por pagar');
select is(pg_temp.reclas('x', 'd1', '{"cuenta":"31"}') like 'P0001: la cuenta 31 no está marcada%', true, 'ni a una cuenta sin deudas');
select is(pg_temp.reclas('x', 'd1', '{"cuenta":"16"}') like 'P0001: la cuenta 16 es en USD%', true, 'ni a una de otra moneda');
select is(pg_temp.reclas('x', 'd1', '{"cuenta":"15","motivo":""}') like 'P0001: %motivo%', true, 'sin motivo no');
select is(pg_temp.reclas('rc', 'd1', jsonb_build_object('cuenta', '15', 'persona_id', pg_temp.v('beto'))), 'ok', 'pasa a otra cuenta y a otra persona');
select is(pg_temp.asiento(pg_temp.id('rc', 'asiento_id')), 'ajuste: 15 150.00/0.00 P-2, 14 0.00/150.00 P-1', 'en un solo asiento de ajuste, con sus dos personas');
select is(pg_temp.glosa(pg_temp.id('rc', 'asiento_id')), 'Reclasificación de CXC-001 a CXC-002: Mal cargada, respaldo Nota 7', 'la glosa no lleva nombres');
select is((public.ficha_obligacion(pg_temp.id('d1', 'obligacion_id')) ->> 'saldo')::numeric, 0::numeric, 'la vieja queda en cero, con su pago');
select is((select string_agg((c ->> 'vencimiento') || ' ' || (c ->> 'importe'), ', ') from jsonb_array_elements(public.ficha_obligacion(pg_temp.id('rc', 'obligacion_id')) -> 'cuotas') c),
  '2027-08-01 50.00, 2027-09-01 100.00', 'la nueva hereda las cuotas que faltaban');
select is(public.ficha_obligacion(pg_temp.id('rc', 'obligacion_id')) ->> 'descripcion', 'Préstamo (viene de CXC-001, del 01/06/2027)', 'y dice de dónde viene');
select is(pg_temp.mayor('14'), pg_temp.deudas('cobrar', '14'), 'la cuenta 14 suma sus deudas');
select is(pg_temp.mayor('15'), pg_temp.deudas('cobrar', '15'), 'la cuenta 15 también');
select is(pg_temp.mayor('15', 'P-2'), 150.00, 'y en el mayor de la persona correcta');
select is(pg_temp.reclas('rc', 'd1', jsonb_build_object('cuenta', '15', 'persona_id', pg_temp.v('beto'))), 'ok', 'repetir el envío no la mueve otra vez');
select is(pg_temp.mayor('15'), 150.00, 'sigue en 150');
select is(pg_temp.reclas('x', 'd1', '{"cuenta":"15"}'), 'P0001: la deuda CXC-001 no tiene saldo que pasar', 'sin saldo no hay qué pasar');
select is(pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', pg_temp.id('rc', 'asiento_id'), 'estuvo mal')), 'ok', 'sin movimientos en la nueva, el traslado se anula');
select is(array[pg_temp.mayor('14', 'P-1'), pg_temp.mayor('15')], array[150.00, 0.00], 'la vieja recupera su saldo');
select is(public.ficha_obligacion(pg_temp.id('rc', 'obligacion_id')) ->> 'estado', 'anulada', 'y la nueva queda anulada');
select is(pg_temp.reclas('rc3', 'd1', jsonb_build_object('cuenta', '15', 'persona_id', pg_temp.v('beto'))), 'ok', 'se puede pasar otra vez');
select is(pg_temp.reclas('rv', 'rc3', jsonb_build_object('cuenta', '14', 'persona_id', pg_temp.v('ana'))), 'ok', 'se pasa de vuelta');
select is(pg_temp.mayor('14', 'P-1'), 150.00, 'y vuelve a su sitio');
select is(pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', pg_temp.id('rc3', 'asiento_id'), 'estuvo mal')) like 'P0001: %tiene pagos o movimientos vigentes%', true, 'con la nueva ya movida, ese traslado no se anula');
select is(pg_temp.rpc('p2', 'cobrar_pagar_obligacion', jsonb_build_object('obligacion_id', pg_temp.id('rv', 'obligacion_id'), 'caja', 'ING', 'importe', 150)), 'ok', 'la deuda nueva se cobra como cualquiera');

select is(pg_temp.rpc('g1', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'pagar', 'persona_id', pg_temp.v('ana'), 'cuenta', '22', 'contrapartida', '{"cuenta":"31"}'::jsonb,
  'moneda', 'BOB', 'importe', 80, 'descripcion', 'Garantía mal puesta')), 'ok', 'por pagar');
select is(pg_temp.reclas('rg', 'g1', '{"cuenta":"23"}'), 'ok', 'una deuda por pagar también se reclasifica');
select is(pg_temp.asiento(pg_temp.id('rg', 'asiento_id')), 'ajuste: 22 80.00/0.00 P-1, 23 0.00/80.00 P-1', 'del lado contrario');

select is(pg_temp.rpc('u1', 'crear_obligacion_sin_efectivo', jsonb_build_object('tipo', 'cobrar', 'persona_id', pg_temp.v('ana'), 'cuenta', '16', 'contrapartida', '{"cuenta":"31"}'::jsonb,
  'moneda', 'USD', 'importe', 100, 'tc', 6.96, 'tasa_pactada', 6.96, 'descripcion', 'Préstamo en dólares')), 'ok', 'en dólares');
select is(pg_temp.reclas('ru', 'u1', '{"cuenta":"17"}'), 'ok', 'pasa con sus dólares y su valor en libros');
select is((select (f ->> 'saldo') || ' ' || (f ->> 'saldo_bs') from (select public.ficha_obligacion(pg_temp.id('ru', 'obligacion_id')) f) x), '100.00 696.00', 'sin ganar ni perder cambio');

select is(pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', pg_temp.id('u1', 'asiento_id'), 'estuvo mal')) like 'P0001: %tiene pagos o movimientos vigentes%', true, 'el origen no se anula con el saldo trasladado');
select is(pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', pg_temp.id('ru', 'asiento_id'), 'estuvo mal')), 'ok', 'anulado el traslado en dólares');
select is(pg_temp.err(format('select public.anular_asiento_obligacion(%L, %L)', pg_temp.id('u1', 'asiento_id'), 'estuvo mal')), 'ok', 'el origen también se puede anular');

-- ============================================================ ahorro
insert into r select 'a1', public.registrar_ahorro('a1', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 20, 'moneda', 'BOB'));
create function pg_temp.pasar(p_k text, p_op uuid, p_a text, p_motivo text default 'Era de otro socio') returns text language plpgsql as $$
declare v jsonb;
begin
  v := public.corregir_ahorro(p_op, pg_temp.v(p_a), p_motivo);
  set constraints all immediate; set constraints all deferred;
  insert into r values (p_k, v) on conflict (k) do update set j = excluded.j;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to authenticated;
select is(pg_temp.pasar('x', pg_temp.id('a1', 'operacion_id'), 'ana'), 'P0001: El depósito ya es de ese socio.', 'el mismo socio');
select is(pg_temp.pasar('x', pg_temp.id('a1', 'operacion_id'), 'cata') like 'P0001: Esa persona no es socia%', true, 'a quien no es socio no');
select is(pg_temp.pasar('x', pg_temp.id('a1', 'operacion_id'), 'beto', ' '), 'P0001: el campo el motivo es obligatorio', 'sin motivo no');
select is(pg_temp.pasar('x', pg_temp.id('p1', 'operacion_id'), 'beto'), 'P0002: Depósito de ahorro no encontrado.', 'un cobro no es un ahorro');
select is(pg_temp.pasar('ac', pg_temp.id('a1', 'operacion_id'), 'beto'), 'ok', 'el depósito pasa al socio correcto');
select is(array[pg_temp.saldo('ana'), pg_temp.saldo('beto')], array[0.00, 20.00], 'cada socio con lo suyo');
select is(array[-pg_temp.mayor('21', 'P-1'), -pg_temp.mayor('21', 'P-2')], array[0.00, 20.00], 'y el libro dice lo mismo');
select is(pg_temp.caja('AHO'), 20.00, 'el efectivo no cambia');
select is(pg_temp.glosa(pg_temp.id('ac', 'operacion_id')) like '%corrige el recibo AH-2027-000001, cargado a otro socio%', true, 'la glosa dice qué corrige, sin nombres');
select is(pg_temp.pasar('ac2', pg_temp.id('a1', 'operacion_id'), 'beto'), 'ok', 'repetir el envío no duplica');
select is(pg_temp.saldo('beto'), 20.00, 'sigue en 20');
select is(pg_temp.pasar('x', pg_temp.id('a1', 'operacion_id'), 'ana') like 'P0001: %', true, 'ese recibo ya no se corrige de nuevo');
select is((select c -> 'correcto' ->> 'recibo' from jsonb_array_elements(public.correcciones()) c limit 1) is not null, true, 'queda en «Correcciones» con su recibo correcto');
select is(pg_temp.pasar('av', pg_temp.id('ac', 'operacion_id'), 'ana'), 'ok', 'si estuvo mal, se pasa de vuelta');
select is(array[pg_temp.saldo('ana'), pg_temp.saldo('beto')], array[20.00, 0.00], 'y vuelve');

-- Ya devuelto: el dinero salió, no se puede quitar.
select public.guardar_campana_ahorro('2027-06-10', '2027-06-20', 'Comunicado');
select public.registrar_devolucion_ahorro('dv', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 20, 'moneda', 'BOB', 'tipo', 'ordinaria')) is not null;
insert into r select 'a2', public.registrar_ahorro('a2', jsonb_build_object('persona_id', pg_temp.v('beto'), 'importe', 5, 'moneda', 'BOB'));
select is(pg_temp.pasar('x', pg_temp.id('av', 'operacion_id'), 'beto'), 'P0001: Ese ahorro ya se devolvió al socio: anula primero la devolución.', 'lo ya devuelto no se mueve');
select is(array[pg_temp.saldo('ana'), pg_temp.saldo('beto'), pg_temp.caja('AHO')], array[0.00, 5.00, 5.00], 'y el intento no deja nada a medias');

-- En dólares y al día siguiente: vale la tasa del depósito, y la corrección no fija la de hoy.
insert into r select 'au', public.registrar_ahorro('au', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 10, 'moneda', 'USD'));
reset role;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-17'::date $$;
set local role authenticated;
select is(pg_temp.pasar('au1', pg_temp.id('au', 'operacion_id'), 'beto'), 'ok', 'sin la tasa de hoy registrada, se corrige');
select is(pg_temp.err($$select public.guardar_tipo_cambio('2027-06-17', 7.10, 'BCB', 'Ficticio', 'Subió', true)$$), 'ok', 'y la tasa de hoy se puede registrar después');
select is(pg_temp.pasar('au2', pg_temp.id('au1', 'operacion_id'), 'ana'), 'ok', 'con otra tasa registrada, también');
select is(array[pg_temp.mayor('24', 'P-1'), pg_temp.mayor('24', 'P-2'), pg_temp.mayor('18')], array[-69.60, 0.00, 69.60], 'sin diferencia en bolivianos');
insert into r select 'av1', public.registrar_ahorro('av1', jsonb_build_object('persona_id', pg_temp.v('ana'), 'importe', 1, 'moneda', 'USD'));
select is(pg_temp.pasar('av2', pg_temp.id('av1', 'operacion_id'), 'beto'), 'ok', 'el mismo día también se corrige');
select is(pg_temp.tasas('2027-06-17'), array[7.10], 'corregido el mismo día, el depósito sigue usando la tasa de ese día; los de otro día no la usan');
select is(pg_temp.err($$select public.guardar_tipo_cambio('2027-06-17', 7.20, 'BCB', 'Ficticio', 'Subió', true)$$) like 'P0001: %', true, 'así que ya no se cambia');
select is(pg_temp.pasar('x', pg_temp.id('au', 'operacion_id'), 'beto') like 'P0001: Esa corrección ya se anuló%', true, 'un reintento viejo no dice que quedó bien');

-- ============================================================ roles
select pg_temp.como('AUX');
select is(pg_temp.contar('z', 0, 1), '42501: rol insuficiente', 'la auxiliar no ajusta inventario');
select is(pg_temp.reclas('z', 'rg', '{"cuenta":"22"}'), '42501: rol insuficiente', 'ni reclasifica deudas');
select is(pg_temp.pasar('z', pg_temp.id('a2', 'operacion_id'), 'ana'), '42501: rol insuficiente', 'ni corrige ahorros');

-- ============================================================ el asiento manual acepta esas cuentas, como extraordinario
-- El «por dónde se ajusta» pasó del rechazo de la base al aviso de la pantalla (28-dic-2026). Se prueba y se deshace.
create function pg_temp.probar(p_cuenta text) returns text language plpgsql as $$
declare v text;
begin
  v := pg_temp.rpc('m' || p_cuenta, 'registrar_asiento_manual', jsonb_build_object('fecha', '2027-06-16', 'glosa', 'x', 'respaldo', 'x', 'lineas',
    jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('cuenta', p_cuenta, 'debe', 1, 'persona_id', case when p_cuenta <> '13' then pg_temp.v('ana') end)),
      jsonb_build_object('cuenta', '31', 'haber', 1))));
  raise exception using errcode = 'ZZ999', message = v;
exception when sqlstate 'ZZ999' then return sqlerrm;
end $$;
select pg_temp.como('CON');
select is(pg_temp.probar(c), 'ok', c || ': se acepta a mano')
from unnest(array['14', '13', '21']) c;

select * from finish();
rollback;
