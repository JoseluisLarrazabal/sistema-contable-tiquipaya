begin;
select no_plan();

-- EF-03, EF-04, EF-05: flujo de efectivo, cambios en el patrimonio y notas. Todo ficticio. «Hoy» es el 16-jun-2027.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date $$;
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'), ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'), ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;
grant select on quien to authenticated;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, rubro_eeff)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.rubro
from app.plan_cuentas p cross join (values
  ('1', 'ACTIVO', 'deudora', 'activo', false, null), ('11', 'Corriente', 'deudora', 'activo', false, null), ('111', 'Disponible', 'deudora', 'activo', false, null),
  ('11101', 'Caja', 'deudora', 'activo', true, 'Disponibilidades'), ('11102', 'Banco', 'deudora', 'activo', true, 'Disponibilidades'),
  ('112', 'Otros', 'deudora', 'activo', false, null), ('11201', 'Por cobrar', 'deudora', 'activo', true, 'Derechos de cobro'), ('11301', 'Materiales', 'deudora', 'activo', true, 'Inventarios'),
  ('113', 'Almacén', 'deudora', 'activo', false, null),
  ('12', 'No corriente', 'deudora', 'activo', false, null), ('122', 'Largo plazo', 'deudora', 'activo', false, null), ('12201', 'Por cobrar largo plazo', 'deudora', 'activo', true, null),
  ('123', 'Bienes', 'deudora', 'activo', false, null), ('12301', 'Muebles', 'deudora', 'activo', true, 'Bienes de uso'),
  ('2', 'PASIVO', 'acreedora', 'pasivo', false, null), ('21', 'Corriente', 'acreedora', 'pasivo', false, null), ('212', 'Préstamos', 'acreedora', 'pasivo', false, null),
  ('21201', 'Préstamo', 'acreedora', 'pasivo', true, 'Préstamos'), ('21202', 'Intereses por pagar', 'acreedora', 'pasivo', true, 'Préstamos'), ('213', 'Laborales', 'acreedora', 'pasivo', false, null), ('21301', 'Aportes por pagar', 'acreedora', 'pasivo', true, 'Laborales'),
  ('214', 'Socios', 'acreedora', 'pasivo', false, null), ('21401', 'Ahorro de socios', 'acreedora', 'pasivo', true, 'Ahorros'), ('21402', 'Garantías', 'acreedora', 'pasivo', true, 'Ahorros'),
  ('3', 'PATRIMONIO', 'acreedora', 'patrimonio', false, null), ('31', 'Patrimonio', 'acreedora', 'patrimonio', false, null), ('311', 'Capital', 'acreedora', 'patrimonio', false, null),
  ('31101', 'Capital', 'acreedora', 'patrimonio', true, 'Capital'), ('31102', 'Excedentes acumulados', 'acreedora', 'patrimonio', true, 'Acumulados'),
  ('4', 'INGRESOS', 'acreedora', 'ingreso', false, null), ('41', 'Ingresos', 'acreedora', 'ingreso', false, null), ('411', 'Ingresos', 'acreedora', 'ingreso', false, null),
  ('41101', 'Hojas', 'acreedora', 'ingreso', true, 'Transporte'), ('41102', 'Ventas', 'acreedora', 'ingreso', true, 'Ventas'), ('41103', 'Ganancia de cambio', 'acreedora', 'ingreso', true, 'Cambio'),
  ('5', 'COSTOS', 'deudora', 'gasto', false, null), ('51', 'Costos', 'deudora', 'gasto', false, null), ('511', 'Costos', 'deudora', 'gasto', false, null), ('51101', 'Costo de ventas', 'deudora', 'gasto', true, 'Costo'),
  ('6', 'GASTOS', 'deudora', 'gasto', false, null), ('61', 'Gastos', 'deudora', 'gasto', false, null), ('611', 'Gastos', 'deudora', 'gasto', false, null),
  ('61101', 'Sueldos', 'deudora', 'gasto', true, 'Personal')) v (codigo, nombre, nat, clase, imp, rubro)
where p.org_id = 'aaaaaaaa-0000-0000-0000-000000000001' order by length(v.codigo), v.codigo;
insert into app.caja (org_id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta, uso) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'ING', 'Caja', 'ingresos', 'BOB', '11101', null, null, null),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'BCO', 'Banco', 'banco', 'BOB', '11102', 'Banco ficticio', '0001', 'general');
-- Una regla vieja del ahorro apuntó por error a un ingreso: no lo convierte en ahorro. De las reglas se usa qué cuentas son de costo, de diferencia de cambio y del ahorro.
set local session_replication_role = replica;
insert into app.concepto (id, org_id, codigo, nombre, naturaleza, serie, uso) values
  ('00000000-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-000000000001', 'AHORRO', 'Ahorro', 'ahorro', 'AH', 'ahorro'),
  ('00000000-0000-0000-0000-00000000c002', 'aaaaaaaa-0000-0000-0000-000000000001', 'PANTER', 'Panter', 'ingreso_libre', 'MV', null);
insert into app.regla_contable (id, org_id, concepto_id, sentido, vigente_desde) values
  ('00000000-0000-0000-0000-00000000d001', 'aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000c001', 'entrada', '2026-01-01'),
  ('00000000-0000-0000-0000-00000000d002', 'aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000c002', 'entrada', '2026-01-01');
insert into app.regla_linea (org_id, regla_id, n, lado, cuenta_codigo, importe) values
  ('aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000d001', 2, 'haber', '21401', 'total'),
  ('aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000d001', 3, 'haber', '41101', 'total'),
  ('aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000d002', 2, 'haber', '41102', 'total'),
  ('aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000d002', 3, 'debe', '51101', 'costo'),
  ('aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000d002', 4, 'haber', '11301', 'costo'),
  ('aaaaaaaa-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000d002', 5, 'haber', '41103', 'diferencia_cambio');
set local session_replication_role = origin;

create temp table ase (k text primary key, id uuid);
-- El libro no deja asentar sin operación contra la cuenta de una caja: mientras se arma el dato, las cajas apuntan a otro código.
create function pg_temp.cajas(p_ver boolean) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  update app.caja set cuenta_codigo = case when p_ver then '1' else '9' end || substr(cuenta_codigo, 2);
  set local session_replication_role = origin;
end $$;
-- «cuenta importe» separados por coma: positivo al Debe, negativo al Haber.
create function pg_temp.asi(p_k text, p_fecha date, p_tipo text, p_lineas text) returns void language plpgsql as $$
begin
  perform pg_temp.cajas(false);
  insert into ase values (p_k, app.crear_asiento(p_fecha, p_tipo::app.tipo_asiento, p_k, (select jsonb_agg(jsonb_build_object('cuenta', split_part(btrim(x), ' ', 1),
    case when split_part(btrim(x), ' ', 2)::numeric > 0 then 'debe' else 'haber' end, abs(split_part(btrim(x), ' ', 2)::numeric)) order by o) from unnest(string_to_array(p_lineas, ',')) with ordinality u (x, o))));
  set constraints all immediate; set constraints all deferred;
  perform pg_temp.cajas(true);
end $$;
create function pg_temp.f(p text, p_corte date default null) returns text language sql as $$
  select (r -> p ->> 'entradas') || ' / ' || (r -> p ->> 'salidas') from public.flujo_efectivo(p_corte) r $$;
create function pg_temp.cta(p text, p_codigo text) returns text language sql as $$
  select (c ->> 'entradas') || ' / ' || (c ->> 'salidas') from public.flujo_efectivo() r, jsonb_array_elements(r -> p -> 'cuentas') c where c ->> 'codigo' = p_codigo $$;
create function pg_temp.r() returns text language sql as $$ select concat_ws(' ', r ->> 'inicial', r ->> 'variacion', r ->> 'final', r ->> 'cuadra') from public.flujo_efectivo() r $$;

-- ============================================================ flujo de efectivo
select pg_temp.asi('ap', '2026-01-01', 'apertura', '11101 1000, 31101 -1000');
select pg_temp.asi('i26', '2026-05-01', 'ingreso', '11101 500, 41101 -500');
select is(pg_temp.r(), '1500.00 0 1500.00 true', 'el año empieza con lo que quedó del anterior');
select pg_temp.asi('ap27', '2027-01-01', 'apertura', '11102 200, 31101 -200');
select pg_temp.asi('i1', '2027-01-05', 'ingreso', '11101 900, 41101 -900');
select pg_temp.asi('tr', '2027-01-06', 'traspaso', '11102 700, 11101 -700');
select pg_temp.asi('mueble', '2027-01-07', 'egreso', '12301 300, 11101 -300');
select pg_temp.asi('prest', '2027-01-08', 'ingreso', '11102 1000, 21201 -1000');
select pg_temp.asi('aho', '2027-01-09', 'ingreso', '11101 50, 21401 -50');
select pg_temp.asi('lp', '2027-01-10', 'egreso', '12201 40, 11101 -40');
select pg_temp.asi('deveng', '2027-01-11', 'ajuste', '11201 80, 41101 -80');
select is(pg_temp.r(), '1700.00 1610.00 3310.00 true', 'la apertura del año es saldo inicial y todo cuadra con las cajas y bancos');
select is(pg_temp.f('operacion'), '900.00 / 40.00', 'operación: el traspaso a banco y lo devengado no aparecen');
select is(pg_temp.f('inversion'), '0 / 300.00', 'inversión: el mueble');
select is(pg_temp.f('financiamiento'), '1050.00 / 0', 'financiamiento: el préstamo y el ahorro de los socios');
select is((public.flujo_efectivo('2027-01-05') ->> 'final'), '2600.00', 'a otra fecha de corte');

-- Lo que no movió dinero no entra.
select pg_temp.asi('compra', '2027-02-01', 'egreso', '11301 100, 11101 -100');
select pg_temp.asi('venta', '2027-02-02', 'ingreso', '11101 35, 41102 -35, 51101 20, 11301 -20');
select is(pg_temp.cta('operacion', '41102') || ' · ' || pg_temp.cta('operacion', '11301'), '35.00 / 0 · 0 / 100.00', 'la venta entra por lo cobrado, sin su costo; la compra de material, sí');
select pg_temp.asi('gar', '2027-02-03', 'egreso', '21402 1000, 11102 -800, 41101 -200');
select is(pg_temp.cta('operacion', '21402'), '0 / 800.00', 'garantía devuelta con retención: solo lo entregado');
select is(pg_temp.cta('operacion', '41101'), '900.00 / 0', 'y lo retenido no se cuenta como cobrado');
select pg_temp.asi('sueldo', '2027-02-04', 'egreso', '61101 100, 12301 100.01, 11101 -150, 21301 -50.01');
select is(pg_temp.cta('operacion', '61101') || ' · ' || pg_temp.cta('inversion', '12301'), '0 / 75.00 · 0 / 375.00', 'un pago de dos cosas con descuento se reparte a prorrata');
select is(pg_temp.r(), '1700.00 595.00 2295.00 true', 'sin perder centavos');

-- Anular resta de lo cobrado; no es un pago.
select pg_temp.cajas(false);
select app.revertir_asiento((select id from ase where k = 'i1'), '2027-03-01', 'Anulación');
set constraints all immediate; set constraints all deferred;
select pg_temp.cajas(true);
select is(pg_temp.cta('operacion', '41101'), null, 'un cobro anulado desaparece del flujo');
select pg_temp.asi('fx', '2027-03-02', 'ajuste', '11102 7, 41103 -7');
select is(pg_temp.f('cambio'), '7.00 / 0', 'la diferencia de cambio del efectivo va aparte');
select is(pg_temp.r(), '1700.00 -298.00 1402.00 true', 'y sigue cuadrando');


-- Pagar capital en dólares con pérdida de cambio: todo es préstamo. El interés es de operación.
select pg_temp.asi('capital', '2027-03-04', 'egreso', '21201 350, 41103 5, 11102 -355');
select is(pg_temp.cta('financiamiento', '21201') || ' · ' || pg_temp.f('operacion'), '1000.00 / 355.00 · 35.00 / 1015.00', 'la pérdida de cambio va con el préstamo que se paga');
select pg_temp.asi('interes', '2027-03-04', 'egreso', '21202 10, 11102 -10');
select is(pg_temp.cta('operacion', '21202'), '0 / 10.00', 'el interés devengado se paga en operación');
-- Anular un cobro del año anterior: ese dinero sale este año.
select pg_temp.cajas(false);
select app.revertir_asiento((select id from ase where k = 'i26'), '2027-03-05', 'Anulación');
set constraints all immediate; set constraints all deferred;
select pg_temp.cajas(true);
select is(pg_temp.cta('operacion', '41101'), '0.00 / 500.00', 'anular un cobro de otro año es una salida, no una entrada negativa');
select is((pg_temp.r() like '%true'), true, 'todo sigue cuadrando');
select pg_temp.asi('i26b', '2027-03-06', 'ingreso', '11101 500, 41101 -500');
select pg_temp.asi('devuelve', '2027-03-06', 'ingreso', '11102 365, 21201 -355, 21202 -10');

-- ============================================================ cambios en el patrimonio
create function pg_temp.p(p_corte date default null) returns text language sql as $$
  select concat_ws(' ', t ->> 'inicial', t ->> 'resultado', t ->> 'cierre', t ->> 'otros', t ->> 'final') from (select public.cambios_patrimonio(p_corte) as t) x $$;
create function pg_temp.igual(p_corte date) returns boolean language sql as $$
  select public.cambios_patrimonio(p_corte) ->> 'final' = public.estados_financieros(p_corte) #>> '{patrimonio,total}'
     and (public.cambios_patrimonio(p_corte) ->> 'resultado')::numeric = (public.estados_financieros(p_corte) ->> 'excedente')::numeric $$;
select pg_temp.asi('aporte', '2027-03-03', 'ajuste', '11201 60, 31101 -60');
select is(pg_temp.p(), '1700.00 197.00 0 60.00 1957.00', 'inicial + resultado + cierre + otros = final');
select ok(pg_temp.igual('2027-06-16') and pg_temp.igual('2027-01-31') and pg_temp.igual('2026-12-31'), 'el final es el patrimonio del balance y el resultado, el del Estado de Resultados');
select pg_temp.asi('c26', '2026-12-31', 'cierre', '41101 500, 31102 -500');
select is(pg_temp.p('2026-12-31'), '1000.00 500.00 0.00 0 1500.00', 'el cierre traslada el resultado sin cambiar el total');
select is((select string_agg(coalesce(f ->> 'codigo', 'sin cerrar') || ' ' || (f ->> 'final'), ', ') from jsonb_array_elements(public.cambios_patrimonio('2026-12-31') -> 'cuentas') f),
  '31101 1000.00, 31102 500.00, sin cerrar 0.00', 'cada cuenta con su saldo');
select ok(pg_temp.igual('2027-06-16') and pg_temp.igual('2026-12-31'), 'con el cierre también coincide');

-- ============================================================ quién ve qué
select pg_temp.como('CON');
grant execute on all functions in schema pg_temp to authenticated;
set local role authenticated;
select ok(not (public.flujo_efectivo() -> 'operacion' ? 'cuentas'), 'la contadora ve los totales del flujo, sin cuentas');
select is(public.cambios_patrimonio() - array['corte', 'desde'], '{"inicial": 1700.00, "resultado": 197.00, "cierre": 0, "otros": 60.00, "final": 1957.00}'::jsonb, 'y los del patrimonio, igual');
select matches(pg_temp.err($$select public.flujo_efectivo('2027-06-17')$$), 'posterior a hoy', 'no a futuro');
select matches(pg_temp.err($$select public.cambios_patrimonio('infinity')$$), '^P0001', 'ni con una fecha inválida');

-- ============================================================ notas
select is(pg_temp.err($$select public.guardar_nota_eeff(2027, null, 'general', ' Bases  de presentación ', E'Primer párrafo.\r\n\r\nSegundo.\n')$$), 'ok', 'crear una nota');
select is(pg_temp.err($$select public.guardar_nota_eeff(2027, null, 'balance', 'Disponibilidades', 'Caja y bancos.')$$), 'ok', 'y otra');
select is((select string_agg((n ->> 'numero') || ' ' || (n ->> 'estado') || ' ' || (n ->> 'titulo'), ', ') from jsonb_array_elements(public.notas_eeff(2027)) n), '1 general Bases de presentación, 2 balance Disponibilidades', 'numeradas en orden');
select is(public.notas_eeff(2027) -> 0 ->> 'texto', E'Primer párrafo.\n\nSegundo.', 'con sus párrafos');
select is(public.notas_eeff(2026), '[]'::jsonb, 'cada gestión tiene las suyas');
select is(pg_temp.err(format('select public.guardar_nota_eeff(2027, %L, ''flujo'', ''Efectivo'', ''Otro texto'')', public.notas_eeff(2027) -> 1 ->> 'id')), 'ok', 'cambiar');
select is(public.notas_eeff(2027) -> 1 ->> 'titulo', 'Efectivo', 'queda cambiada');
select matches(pg_temp.err($$select public.guardar_nota_eeff(2027, null, 'balance', ' ', 'x')$$), 'el título', 'sin título no');
select matches(pg_temp.err($$select public.guardar_nota_eeff(2027, null, 'balance', 'x', ' ')$$), 'Escribe el texto', 'sin texto no');
select matches(pg_temp.err(format('select public.guardar_nota_eeff(2027, null, ''balance'', ''x'', %L)', 'a' || chr(8238) || 'b')), 'no permitidos', 'ni con caracteres invisibles');
select matches(pg_temp.err($$select public.guardar_nota_eeff(2027, null, 'otro', 'x', 'x')$$), 'a qué estado', 'ni de otro estado');
select matches(pg_temp.err($$select public.guardar_nota_eeff(2030, null, 'balance', 'x', 'x')$$), '2030', 'ni de una gestión que no existe');
select is(pg_temp.err(format('select public.quitar_nota_eeff(%L)', public.notas_eeff(2027) -> 0 ->> 'id')), 'ok', 'quitar la primera');
select is(public.notas_eeff(2027) -> 0 ->> 'numero', '1', 'las demás se numeran de nuevo');

select pg_temp.como('ADM-B');
select is(public.notas_eeff(2027), '[]'::jsonb, 'otra organización no ve las notas');
select is(public.flujo_efectivo() ->> 'final', '0', 'ni el efectivo');
select pg_temp.como('FIS');
select matches(pg_temp.err('select public.flujo_efectivo()') || pg_temp.err('select public.cambios_patrimonio()') || pg_temp.err('select public.notas_eeff(2027)'), '^42501.*42501.*42501', 'los fiscalizadores no ven los preliminares');
reset role;

select * from finish();
rollback;
