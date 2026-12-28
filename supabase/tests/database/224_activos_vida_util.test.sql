begin;
select no_plan();

-- Vidas útiles del D.S. 24051 (docs/fuentes/vidas-utiles-activos-2026-12-28.md): solo llenan lo vacío de las cuentas del plan modelo.
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios, cuenta_activo)
select 'aaaaaaaa-0000-0000-0000-000000000001', c, 'Categoría ' || c, c not in ('1230101', '1230303'), null, c
from unnest(array['1230101', '1230201', '1230202', '1230203', '1230301', '1230302', '1230303', '1230801', '1230802', '1230803', '1230804', '1230805', '1230806']) c;
insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios, cuenta_activo) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'PC', 'Computadoras', true, 6, '1230802'),    -- ya la escribió alguien
  ('bbbbbbbb-0000-0000-0000-000000000001', '1230805', 'Sin cuenta', true, null, null);   -- decide la cuenta, no el código

select is(app.activos_vida_inicial(), 8, 'llena ocho categorías');
select results_eq($$select codigo, vida_util_anios from app.activo_categoria where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' order by codigo$$,
  $$values ('1230101', null::int), ('1230201', 40), ('1230202', 40), ('1230203', 40), ('1230301', null), ('1230302', null), ('1230303', null),
           ('1230801', 10), ('1230802', 4), ('1230803', 8), ('1230804', 8), ('1230805', 5), ('1230806', null)$$, 'cada una con su vida; lo que la tabla no nombra queda vacío');
select results_eq($$select codigo, vida_util_anios from app.activo_categoria where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' order by codigo$$,
  $$values ('1230805', null::int), ('PC', 6)$$, 'una vida ya escrita no se cambia');
select is(app.activos_vida_inicial(), 0, 'repetirla no cambia nada');
select is(has_function_privilege('authenticated', 'app.activos_vida_inicial()', 'execute'), false, 'no se llama desde la aplicación');

-- ============================================================ amortización, y cuentas de venta, baja y deterioro
insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000c', 'con-a@test.local');
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
select o, 'P1', 'Plan', '2026-01-01', 'a0000000-0000-0000-0000-00000000000c' from unnest(array['aaaaaaaa-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001']::uuid[]) o;
create temp table modelo (codigo text, activa boolean);
insert into modelo select c, false from unnest(array['125', '12501', '12502', '1250101', '1250102', '1250201', '1250202', '1250203', '6210107', '6110103']) c
union all select c, true from unnest(array['1', '12', '124', '12402', '4', '43', '431', '43101', '6', '61', '611', '61101', '62', '621', '62101', '64', '641', '64101', '1240201', '4310102', '6410105', '6410106']) c;
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, m.codigo, 'Cuenta ' || m.codigo,
       (case when m.codigo ~ '^(124|12502|4)' then 'acreedora' else 'deudora' end)::app.naturaleza_cuenta,
       (case left(m.codigo, 1) when '1' then 'activo' when '4' then 'ingreso' else 'gasto' end)::app.clase_cuenta, length(m.codigo) = 7, false, 'BOB', m.activa
from app.plan_cuentas p cross join modelo m
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' or m.codigo !~ '^125' -- el plan de B no tiene intangibles
order by p.org_id, length(m.codigo), m.codigo;

select lives_ok($$select app.activos_intangibles()$$, 'se activa la amortización');
select results_eq($$select codigo from app.cuenta where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and not activa$$, $$values ('6110103')$$,
  'enciende las cuentas de intangibles con sus grupos, y ninguna otra');
select results_eq($$select codigo, deprecia, vida_util_anios, cuenta_activo, cuenta_gasto, cuenta_acumulada, fondo from app.activo_categoria
    where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and codigo like '125%' order by codigo$$,
  $$values ('1250101', true, null::int, '1250101', '6210107', '1250201', null::text), ('1250102', true, null, '1250102', '6210107', '1250202', null)$$,
  'una categoría por cuenta, sin vida ni fondo inventados');
select results_eq($$select activo_ganancia, activo_perdida, activo_deterioro, activo_deterioro_acumulado from app.org where id = 'aaaaaaaa-0000-0000-0000-000000000001'$$,
  $$values ('4310102', '6410106', '6410105', '1240201')$$, 'y las cuentas de venta, baja y deterioro');
select is((select count(*)::int from app.cuenta where org_id = 'bbbbbbbb-0000-0000-0000-000000000001' and not activa)
  + (select num_nonnulls(activo_ganancia, activo_perdida, activo_deterioro, activo_deterioro_acumulado) from app.org where id = 'bbbbbbbb-0000-0000-0000-000000000001'), 2,
  'otro plan, sin esas cuentas, queda igual');
update app.org set activo_ganancia = '4310102', activo_perdida = '6410105', activo_deterioro = null, activo_deterioro_acumulado = null where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select lives_ok($$select app.activos_intangibles()$$, 'se puede repetir');
select is((select concat_ws('|', activo_perdida, coalesce(activo_deterioro, '-')) from app.org where id = 'aaaaaaaa-0000-0000-0000-000000000001'), '6410105|-', 'lo ya elegido no se pisa');

select * from finish();
rollback;
