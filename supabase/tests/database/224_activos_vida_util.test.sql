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

select * from finish();
rollback;
