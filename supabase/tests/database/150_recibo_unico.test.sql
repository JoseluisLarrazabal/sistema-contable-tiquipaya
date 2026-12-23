begin;
select plan(38);

-- AUX-08: un recibo por cobro y la hoja de ruta aparte. El «hoy» se fija: miércoles 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select date '2027-06-16' $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'), ('VEN', 'a0000000-0000-0000-0000-0000000000e2'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol like '%-B' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, split_part(rol, '-', 1)::app.rol
from quien;

create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table ids (k text primary key, v uuid);
grant all on ids to authenticated;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from ids where k = p $$;
grant execute on function pg_temp.como(text), pg_temp.err(text), pg_temp.v(text) to authenticated;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Caja ingresos', 'deudora', 'activo', true, false), ('12', 'Caja ahorro', 'deudora', 'activo', true, false),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false, false), ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Ingreso hojas', 'acreedora', 'ingreso', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.configurar_serie(s, s, 0) from unnest(array['HR', 'AH', 'NV']) s;
select public.guardar_caja('ING', 'Caja ingresos', 'ingresos', 'BOB', '11');
select public.guardar_caja('AHO', 'Caja ahorro', 'ahorro', 'BOB', '12');
select public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('NIVA', 'Semanas atrasadas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
select public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true);
select pg_temp.como('CON');
select public.guardar_tarifa('HOJA', '2026-01-01', 90);
select public.guardar_tarifa('NIVA', '2026-01-01', 80);
select pg_temp.como('ADM');
select public.fijar_uso_concepto('hoja', 'HOJA'), public.fijar_uso_concepto('nivelacion', 'NIVA'), public.fijar_uso_concepto('ahorro', 'AHORRO');
select public.guardar_regla(c, 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]')
from unnest(array['HOJA', 'NIVA']) c;
select public.guardar_regla('AHORRO', 'entrada', null, '2026-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
insert into ids select 'juan', public.guardar_persona(null, 'S-001', 'Juan Ficticio', '1234567', 'natural');
insert into ids select 'v' || n, public.registrar_vehiculo('V' || n, 'hoja_ruta', null, '100' || n || 'ABC', pg_temp.v('juan'), '2027-01-01')
from generate_series(1, 5) n;
-- Exentos de nivelar (eso lo prueban 104 y 121), menos V3 y V5 en 2026: compraron 40 y deben la nivelación.
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select v.org_id, v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2026, 2027) g
where not (v.codigo in ('V3', 'V5') and g = 2026);
insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
select org_id, id, 2026, 40, false, 'fixture de prueba' from app.vehiculo where codigo in ('V3', 'V5');

create temp table sem as select * from app.semanas_cobrables('aaaaaaaa-0000-0000-0000-000000000001', date '2027-06-16');
-- Dos semanas pasadas (sin hoja), la actual y la siguiente.
create temp table lunes as select array(select lunes from sem where lunes <= (select lunes from sem where actual) + 7 order by lunes desc limit 4) as l;
grant select on sem, lunes to authenticated;

-- Las operaciones de un cobro: se leen como dueño (la app las ve por recibos_de_grupo).
create function pg_temp.grupo(p_k text) returns uuid[] language sql security definer as $$
  select array_agg(o.id order by o.serie <> 'HR', o.serie, o.numero) from app.operacion o where o.grupo_id = pg_temp.v(p_k) and o.revierte_a is null $$;
create function pg_temp.vigente(p_k text) returns numeric language sql security definer as $$
  select sum(o.total) from app.operacion o where o.grupo_id = pg_temp.v(p_k) and o.revierte_a is null
    and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id) $$;
create function pg_temp.op(p_k text, p_serie text) returns uuid language sql security definer as $$
  select o.id from app.operacion o where o.grupo_id = pg_temp.v(p_k) and o.serie = p_serie and o.revierte_a is null order by o.numero limit 1 $$;
-- «serie:copia» de lo que devuelve la impresión, en orden.
create function pg_temp.copias(j jsonb) returns text language sql as $$
  select string_agg((x ->> 'serie') || ':' || (x ->> 'copia'), ' ' order by n) from jsonb_array_elements(j) with ordinality t (x, n) $$;
grant execute on function pg_temp.grupo(text), pg_temp.vigente(text), pg_temp.op(text, text), pg_temp.copias(jsonb) to authenticated;

insert into ids values ('g1', 'c0000000-0000-0000-0000-000000000001'), ('g2', 'c0000000-0000-0000-0000-000000000002'), ('g3', 'c0000000-0000-0000-0000-000000000003'),
  ('g4', 'c0000000-0000-0000-0000-000000000004'), ('g5', 'c0000000-0000-0000-0000-000000000005');
set local role authenticated;
select pg_temp.como('AUX');
select public.cobrar_hojas(pg_temp.v('g1'), pg_temp.v('v1'), (select l from lunes), 10, 2 * 90 + 2 * 80 + 10, 2);
select public.cobrar_hojas(pg_temp.v('g2'), pg_temp.v('v2'), (select l from lunes), null, 2 * 90 + 2 * 80, 2);
select public.nivelar_hojas(pg_temp.v('g3'), pg_temp.v('v3'), 2026, (select (public.cobro_vehiculo(pg_temp.v('v3')) -> 'nivelacion' ->> 'total')::numeric));

-- ============================================================ el interruptor
select is((select imprimir_hoja_ruta from public.v_ajustes), true, 'arranca encendido y AUX lo lee');
select is((select count(*)::int from public.v_ajustes), 1, 'solo se ve el ajuste de la propia organización');
select throws_ok($$select public.guardar_impresion_hoja(false)$$, '42501', 'rol insuficiente', 'AUX no lo cambia');
select pg_temp.como('VEN');
select throws_ok($$select public.guardar_impresion_hoja(false)$$, '42501', 'rol insuficiente', 'VEN tampoco');
select pg_temp.como('FIS');
select throws_ok($$select public.guardar_impresion_hoja(false)$$, '42501', 'rol insuficiente', 'ni FIS');
select pg_temp.como('CON');
select throws_ok($$select public.guardar_impresion_hoja(null)$$, 'P0001', 'indica si se imprime la hoja de ruta', 'nulo: rechazado');

-- ============================================================ recibo y hoja se registran por separado
select pg_temp.como('AUX');
create temp table r1 as select public.imprimir_recibos(pg_temp.grupo('g1')) j;
select is((select pg_temp.copias(j) from r1), 'HR:false HR:false AH:false NV:false', 'primer recibo: ninguno es copia');
select is((select sum((x ->> 'total')::numeric) from r1, jsonb_array_elements(j) x), pg_temp.vigente('g1'), 'los recibos del grupo suman lo cobrado vigente');
select is((select count(*)::int from r1, jsonb_array_elements(j) x where (x ->> 'semana_cobro')::int = (select semana from sem where actual)), 4, 'todos traen la semana del cobro');
select is((select pg_temp.copias(public.imprimir_hojas(pg_temp.grupo('g1')))), 'HR:false HR:false', 'tras el recibo, la primera hoja NO es copia; y solo salen los HR');
select is((select pg_temp.copias(public.imprimir_hojas(pg_temp.grupo('g1')))), 'HR:true HR:true', 'la segunda hoja sí');
select is((select pg_temp.copias(public.imprimir_recibos(pg_temp.grupo('g1')))), 'HR:true HR:true AH:true NV:true', 'el segundo recibo también es copia');
select is((select pg_temp.copias(public.imprimir_hojas(pg_temp.grupo('g2')))), 'HR:false HR:false', 'otro cobro: primero la hoja');
select is((select pg_temp.copias(public.imprimir_recibos(pg_temp.grupo('g2')))), 'HR:false HR:false NV:false', '... y el recibo después NO es copia');

-- ============================================================ nivelación: sin hoja
select is((select x ->> 'frecuencia' from jsonb_array_elements(public.imprimir_recibos(pg_temp.grupo('g3'))) x), 'nivelacion', 'la nivelación es una línea del recibo');
select is((select (x ->> 'gestion') || '/' || jsonb_array_length(x -> 'semanas') from jsonb_array_elements(public.imprimir_recibos(pg_temp.grupo('g3'))) x), '2026/0', '... de la gestión 2026, sin lista de semanas');
select throws_ok($$select public.imprimir_hojas(pg_temp.grupo('g3'))$$, 'P0001', 'Este cobro no tiene hoja de ruta para imprimir.', '... y no tiene hoja');

-- ============================================================ lo impreso antes de la migración (hoja null)
select public.cobrar_hojas(pg_temp.v('g4'), pg_temp.v('v4'), array[(select lunes from sem where actual)], null, 90);
reset role;
insert into app.impresion (org_id, operacion_id) values ('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.op('g4', 'HR'));
set local role authenticated;
select is(pg_temp.copias(public.imprimir_recibos(pg_temp.grupo('g4'))), 'HR:false', 'de un HR impreso antes se imprimió la hoja: su recibo es el primero');
select is(pg_temp.copias(public.imprimir_hojas(pg_temp.grupo('g4'))), 'HR:true', '... y la hoja sale como copia');

-- ============================================================ la nivelación con la serie HR (la serie es libre): tampoco tiene hoja
select pg_temp.como('ADM');
select public.guardar_concepto('NIVA', 'Semanas atrasadas', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
select pg_temp.como('AUX');
select public.nivelar_hojas(pg_temp.v('g5'), pg_temp.v('v5'), 2026, (select (public.cobro_vehiculo(pg_temp.v('v5')) -> 'nivelacion' ->> 'total')::numeric));
select isnt(pg_temp.op('g5', 'HR'), null, 'la nivelación salió con la serie HR');
select throws_ok($$select public.imprimir_hojas(pg_temp.grupo('g5'))$$, 'P0001', 'Este cobro no tiene hoja de ruta para imprimir.', '... y no tiene hoja');
reset role;
insert into app.impresion (org_id, operacion_id) values ('aaaaaaaa-0000-0000-0000-000000000001', pg_temp.op('g5', 'HR'));
set local role authenticated;
select is(pg_temp.copias(public.imprimir_recibos(pg_temp.grupo('g5'))), 'HR:true', '... lo que se imprimió antes de la migración fue su recibo: sale como copia');
select is((select string_agg(k || ':' || con_hoja, ' ' order by k) from public.ultimos_cobros() join ids on v = grupo), 'g1:true g2:true g3:false g4:true g5:false',
  '«Últimos cobros» dice cuáles tienen hoja');

-- ============================================================ parte anulada
reset role;
select app.anular_operacion(pg_temp.op('g1', 'HR'), '2027-06-16', 'hoja equivocada');
set local role authenticated;
select pg_temp.como('AUX');
create temp table r2 as select public.imprimir_recibos(pg_temp.grupo('g1')) j;
select is((select count(*)::int from r2, jsonb_array_elements(j) x where (x ->> 'anulado')::boolean), 1, 'el recibo trae la parte anulada marcada');
select is((select sum((x ->> 'total')::numeric) from r2, jsonb_array_elements(j) x where not (x ->> 'anulado')::boolean), pg_temp.vigente('g1'), 'y sin ella suma lo vigente');
select is(jsonb_array_length(public.imprimir_hojas(pg_temp.grupo('g1'))), 1, 'la hoja anulada ya no se imprime');
select throws_ok($$select public.imprimir_hojas(array[pg_temp.op('g1', 'HR')])$$, 'P0001', 'Este cobro no tiene hoja de ruta para imprimir.', 'ni pidiéndola sola');

select is((select con_hoja from public.ultimos_cobros() where grupo = pg_temp.v('g1')), true, 'queda otra hoja vigente: se sigue ofreciendo');
reset role;
select app.anular_operacion(o, '2027-06-16', 'la otra hoja') from (select x o from unnest(pg_temp.grupo('g1')) x join app.operacion q on q.id = x where q.serie = 'HR'
  and not exists (select 1 from app.operacion a where a.revierte_a = q.id)) t;
set local role authenticated;
select is((select con_hoja || '/' || parcial from public.ultimos_cobros() where grupo = pg_temp.v('g1')), 'false/true', 'anuladas todas las hojas de un cobro que sigue en parte: ya no se ofrece');
select ok(has_function_privilege('authenticated', 'public.ultimos_cobros(int)', 'execute') and not has_function_privilege('anon', 'public.ultimos_cobros(int)', 'execute'),
  'ultimos_cobros recreada con los mismos permisos');
select is((select prosecdef and proconfig = '{"search_path=\"\""}' from pg_proc where oid = 'public.ultimos_cobros(int)'::regprocedure), true, '... y sigue con search_path vacío');

-- ============================================================ permisos de la hoja (los mismos de siempre)
select pg_temp.como('SEC');
select throws_ok($$select public.imprimir_hojas(pg_temp.grupo('g2'))$$, '42501', 'rol insuficiente', 'SEC no imprime hojas');
select pg_temp.como('ADM-B');
select throws_ok($$select public.imprimir_hojas(pg_temp.grupo('g2'))$$, 'P0001', 'Este cobro no tiene hoja de ruta para imprimir.', 'otra organización no imprime las hojas de A');

-- ============================================================ apagado
select pg_temp.como('CON');
select lives_ok($$select public.guardar_impresion_hoja(false)$$, 'CON lo apaga');
select pg_temp.como('AUX');
select throws_ok($$select public.imprimir_hojas(pg_temp.grupo('g2'))$$, 'P0001', 'La impresión de la hoja de ruta está apagada en Configuración.', 'apagado: el servidor no da la hoja');
select lives_ok($$select public.imprimir_recibos(pg_temp.grupo('g2'))$$, '... y el recibo sigue igual');
select pg_temp.como('ADM-B');
select is((select imprimir_hoja_ruta from public.v_ajustes), true, 'la otra organización sigue encendida');
reset role;
select results_eq($$select actor, antes ->> 'imprimir_hoja_ruta', despues ->> 'imprimir_hoja_ruta' from app.audit_log
    where tabla = 'org' and accion = 'UPDATE' and org_id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  $$values ('a0000000-0000-0000-0000-00000000000c'::uuid, 'true', 'false')$$, 'el cambio queda en la bitácora con quién lo hizo');

select * from finish();
rollback;
