begin;
select plan(35);

-- La tasa oficial del BCB se registra sola (registrar_tasa_bcb, solo el servidor). Lo que registre una persona manda.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-06-16'::date from app.org where id = p_org $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001'),
  ('ADM-C', 'c0000000-0000-0000-0000-00000000000c', 'cccccccc-0000-0000-0000-000000000002');
grant select on quien to authenticated;
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B'),
  ('cccccccc-0000-0000-0000-000000000002', 'Org C'), ('dddddddd-0000-0000-0000-000000000001', 'Org D');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
-- La llamada del servidor: clave de servicio, sin usuario.
create function pg_temp.servidor() returns void language sql as $$ select set_config('request.jwt.claims', '{"role":"service_role"}', true) $$;
create function pg_temp.bcb(p_valor numeric, p_fecha date default '2027-06-16', p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001') returns numeric language sql as $$
  select public.registrar_tasa_bcb(p_org, p_fecha, p_valor, 'Página del BCB') $$;
create function pg_temp.fila(p_fecha date default '2027-06-16', p_org uuid default 'aaaaaaaa-0000-0000-0000-000000000001') returns text language sql as $$
  select concat_ws(' ', t.valor::float8, t.fuente, t.evidencia, coalesce(t.creado_por::text, 'sin usuario')) from app.tipo_cambio t where t.org_id = p_org and t.fecha = p_fecha $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, false, m.moneda
from app.plan_cuentas p cross join (values ('1', 'Activo', 'deudora', 'activo', 'BOB'), ('13', 'Caja USD', 'deudora', 'activo', 'USD'),
  ('4', 'Ingresos', 'acreedora', 'ingreso', 'BOB'), ('41', 'Ingresos varios', 'acreedora', 'ingreso', 'BOB')) m (codigo, nombre, nat, clase, moneda)
order by length(m.codigo), m.codigo;
select public.configurar_serie('MV', 'MV', 0);
select public.guardar_caja('IUS', 'Caja USD', 'ingresos', 'USD', '13');
select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
create function pg_temp.cobrar(p_clave text) returns text language plpgsql as $$
declare h text;
begin
  perform public.registrar_ingreso(p_clave, '{"concepto":"LIBRE","fondo":null,"importe":10,"moneda":"USD","pagador":"Taller"}'::jsonb, true);
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then get stacked diagnostics h = pg_exception_hint; return coalesce(nullif(h, ''), sqlerrm);
end $$;

-- ============================================================ quién puede
select ok(not has_function_privilege('anon', 'public.registrar_tasa_bcb(uuid,date,numeric,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.registrar_tasa_bcb(uuid,date,numeric,text)', 'execute')
  and has_function_privilege('service_role', 'public.registrar_tasa_bcb(uuid,date,numeric,text)', 'execute'), 'solo la clave de servicio la ejecuta');
select pg_temp.como('ADM');
set local role authenticated;
select throws_ok($$select public.registrar_tasa_bcb('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-16', 11.68, 'x')$$, '42501', null, 'ni Administración la llama');
set local role anon;
select throws_ok($$select public.registrar_tasa_bcb('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-16', 11.68, 'x')$$, '42501', null, 'ni quien no entró');
reset role;

-- ============================================================ registra una vez
select pg_temp.como('CON');
select is(pg_temp.cobrar('u0'), 'sin_tasa', 'sin tasa no se cobra en dólares');
select pg_temp.servidor();
set local role service_role;
select is(public.registrar_tasa_bcb('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-16', 11.68, 'Página del BCB'), 11.68::numeric, 'con la clave de servicio registra');
reset role;
select is(pg_temp.fila(), '11.68 BCB Página del BCB sin usuario', 'fuente BCB y sin usuario');
select is((select concat_ws(' ', l.accion, coalesce(l.actor::text, 'sin usuario'), coalesce(l.rol::text, 'sin rol')) from app.audit_log l where l.tabla = 'tipo_cambio'),
  'INSERT sin usuario sin rol', 'queda en la bitácora sin usuario');
select is(pg_temp.bcb(11.70), 11.68::numeric, 'una segunda lectura no pisa la registrada: devuelve la vigente');
select is(pg_temp.fila(), '11.68 BCB Página del BCB sin usuario', 'y la fila no cambia');
select pg_temp.como('ADM');
select is((select x ->> 'usuario' from jsonb_array_elements(public.bitacora() -> 'filas') x where x ->> 'objeto' = 'Tipo de cambio'), null::text,
  'la bitácora la muestra sin usuario (la pantalla dice «El sistema»)');
select is((select concat_ws(' ', fuente, coalesce(registrado_por, 'automático'), usada) from public.tipos_cambio() where fecha = '2027-06-16'), 'BCB automático f',
  'en el historial no la registró nadie');

-- ============================================================ la contadora manda
select pg_temp.como('CON');
select is(public.guardar_tipo_cambio('2027-06-16', 11.75, 'manual', 'acordada', 'la del banco') ->> 'corregida', 'true', 'la cambia con motivo si no se usó');
select is(pg_temp.bcb(11.68), 11.75::numeric, 'y el servidor no pisa la suya');
select is(pg_temp.fila(), '11.75 manual acordada a0000000-0000-0000-0000-00000000000c', 'sigue la manual');
select is(pg_temp.cobrar('u1'), 'ok', 'con la tasa puesta, la operación en dólares pasa');
select throws_ok($$select public.guardar_tipo_cambio('2027-06-16', 11.80, 'manual', 'otra', 'de nuevo')$$, 'P0001', null, 'ya usada, no la cambia');

-- ============================================================ frenos
select is(pg_temp.bcb(14.11, '2027-06-15'), null::numeric, 'más de 20 % sobre la registrada más cercana no se registra');
select is(pg_temp.bcb(9.39, '2027-06-15'), null::numeric, 'tampoco por abajo');
select is(pg_temp.fila('2027-06-15'), null::text, 'no queda nada: se registra a mano');
select is(pg_temp.bcb(14.10, '2027-06-15'), 14.10::numeric, 'justo 20 % sí');
select is(pg_temp.bcb(11.68, '2027-06-16', 'bbbbbbbb-0000-0000-0000-000000000001'), 11.68::numeric, 'cada organización registra la suya');
select is(pg_temp.fila(), '11.75 manual acordada a0000000-0000-0000-0000-00000000000c', 'sin tocar la de la otra');
select throws_ok($$select pg_temp.bcb(11.68, '2027-06-17')$$, 'P0001', null, 'un día que todavía no llegó, no');
select throws_ok($$select pg_temp.bcb(0, '2027-06-14')$$, 'P0001', null, 'cero, no');
select throws_ok($$select public.registrar_tasa_bcb('aaaaaaaa-0000-0000-0000-000000000001', '2027-06-14', 11.68, ' ')$$, 'P0001', null, 'sin evidencia, no');
select throws_ok($$select pg_temp.bcb(11.68, '2027-06-14', 'cccccccc-0000-0000-0000-000000000001')$$, 'P0001', null, 'organización inexistente, no');

-- Algo vivo usó otra tasa ese día y la fila ya no está (una operación anterior a la tabla): no se registra una distinta.
delete from app.tipo_cambio where org_id = 'aaaaaaaa-0000-0000-0000-000000000001' and fecha = '2027-06-16';
select is(pg_temp.bcb(11.68), null::numeric, 'con algo vivo a otra tasa, no registra');
select is(pg_temp.bcb(11.75), 11.75::numeric, 'la misma tasa que se usó, sí');
select is((select count(*)::int from app.tipo_cambio where org_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 2, 'una por fecha');

-- ============================================================ con qué se compara
-- Org C: el sistema registró hace días 6,96 y después 11,68; la contadora pone 9,70 a mano.
insert into app.tipo_cambio (org_id, fecha, valor, fuente, evidencia, creado_por) values
  ('cccccccc-0000-0000-0000-000000000002', '2027-06-01', 6.96, 'BCB', 'vieja del sistema', null),
  ('cccccccc-0000-0000-0000-000000000002', '2027-06-10', 11.68, 'BCB', 'del sistema', null);
select pg_temp.como('ADM-C');
select is(public.guardar_tipo_cambio('2027-06-11', 9.70, 'manual', 'acordada', null, true) ->> 'requiere_confirmar', 'false', 'una tasa a mano muy distinta');
select is(pg_temp.bcb(11.68, '2027-06-12', 'cccccccc-0000-0000-0000-000000000002'), 11.68::numeric,
  'al día siguiente la del BCB vuelve sola: está cerca de la última que registró el sistema');
select public.guardar_tipo_cambio('2027-06-13', 9.70, 'manual', 'acordada', null, true);
select is(pg_temp.bcb(14.50, '2027-06-14', 'cccccccc-0000-0000-0000-000000000002'), null::numeric, 'lejos de la más cercana y de la del sistema, no se registra');
select is(pg_temp.fila('2027-06-14', 'cccccccc-0000-0000-0000-000000000002'), null::text, 'no queda nada');

-- Org D, solo a mano: manda la más cercana en fecha, no la más vieja.
insert into app.tipo_cambio (org_id, fecha, valor, fuente, evidencia, creado_por) values
  ('dddddddd-0000-0000-0000-000000000001', '2027-06-01', 6.96, 'manual', 'vieja', 'a0000000-0000-0000-0000-00000000000a'),
  ('dddddddd-0000-0000-0000-000000000001', '2027-06-14', 11.68, 'manual', 'cercana', 'a0000000-0000-0000-0000-00000000000a');
select is(pg_temp.bcb(8.00, '2027-06-15', 'dddddddd-0000-0000-0000-000000000001'), null::numeric, 'cerca solo de la vieja, no');
select is(pg_temp.bcb(11.70, '2027-06-15', 'dddddddd-0000-0000-0000-000000000001'), 11.70::numeric, 'cerca de la más cercana en fecha, sí');

select * from finish();
rollback;
