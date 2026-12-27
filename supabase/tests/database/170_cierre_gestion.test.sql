begin;
select no_plan();

-- CTB-09, CTB-05, EF-33 y EF-32: ajustes, revisión, cierre, traslado y emisión. Todo ficticio.
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'), ('AUX', 'a0000000-0000-0000-0000-00000000000d'),
  ('FIS', 'a0000000-0000-0000-0000-00000000000f'), ('OTRA', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol = 'OTRA' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, (case when rol = 'OTRA' then 'ADM' else rol end)::app.rol from quien;
-- Ayudante: con un plan activo, cambiarlo pide el permiso que da el servidor (lo prueba 206).
select public.otorgar_permiso_plan(user_id) from app.usuario_rol where rol in ('ADM', 'CON');
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create temp table reloj (hoy date);
insert into reloj values ('2026-12-30');
grant select on reloj to authenticated;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin
  execute p;
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2026);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values (pg_temp.org(), 'v0', 'Plan 0', '2026-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select p.org_id, p.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, v.imp, v.aux, 'BOB', case when v.imp then v.nombre end
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false, false), ('11', 'Banco', 'deudora', 'activo', true, false), ('12', 'Muebles', 'deudora', 'activo', true, false),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false), ('31', 'Resultado de la gestión', 'acreedora', 'patrimonio', true, false),
  ('32', 'Excedentes acumulados', 'acreedora', 'patrimonio', true, false), ('33', 'Déficits acumulados', 'acreedora', 'patrimonio', true, false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false, false), ('41', 'Hojas', 'acreedora', 'ingreso', true, false), ('42', 'Aportes', 'acreedora', 'ingreso', true, true),
  ('6', 'Gastos', 'deudora', 'gasto', false, false), ('61', 'Sueldos', 'deudora', 'gasto', true, false), ('62', 'Depreciación', 'deudora', 'gasto', true, false)) v (codigo, nombre, nat, clase, imp, aux)
where p.org_id = pg_temp.org();
-- El plan cambia a mitad de año, con los mismos códigos: los ingresos de mayo a julio quedan en el anterior.
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values (pg_temp.org(), 'v1', 'Plan 1', '2026-08-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
select c.org_id, n.id, c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar, c.moneda, c.rubro_eeff
from app.cuenta c join app.plan_cuentas o on o.id = c.plan_id and o.codigo = 'v0' join app.plan_cuentas n on n.org_id = c.org_id and n.codigo = 'v1' where c.org_id = pg_temp.org()
order by c.codigo; -- la cuenta padre entra antes que sus hijas
select public.guardar_centro_costo(c, n, '2026-01-01') from (values ('ADM', 'Administración'), ('BC', 'Bolsa Común')) x (c, n);
insert into app.persona (id, org_id, codigo, nombre, tipo) values ('00000000-0000-0000-0000-0000000000f1', pg_temp.org(), 'F1', 'Persona Ficticia', 'natural');

create function pg_temp.asi(p_fecha date, p_lineas jsonb) returns uuid language sql as $$ select app.crear_asiento(p_fecha, 'ajuste', 'Asiento de prueba', p_lineas) $$;
-- Ingresos 1.000 (700 ADM y 300 BC), aportes 200 de una persona, sueldos 400.
select pg_temp.asi('2026-05-10', '[{"cuenta":"11","debe":1000},{"cuenta":"41","haber":700,"centro_costo":"ADM"},{"cuenta":"41","haber":300,"centro_costo":"BC"}]');
select pg_temp.asi('2026-06-10', '[{"cuenta":"11","debe":200},{"cuenta":"42","haber":200,"centro_costo":"BC","persona_id":"00000000-0000-0000-0000-0000000000f1"}]');
select pg_temp.asi('2026-07-10', '[{"cuenta":"61","debe":400,"centro_costo":"ADM"},{"cuenta":"11","haber":400}]');
create function pg_temp.saldo(p_codigo text, p_corte date) returns numeric language sql as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id join app.cuenta c on c.id = l.cuenta_id
  where l.org_id = pg_temp.org() and c.codigo = p_codigo and a.fecha <= p_corte $$;
create function pg_temp.etapa(p int default 2026) returns text language sql as $$ select etapa from app.gestion where org_id = pg_temp.org() and anio = p $$;
create function pg_temp.mes(p_anio int, p_mes int, p_estado text) returns text language sql as $$
  select pg_temp.err(format('select public.cambiar_estado_periodo(%L, %L, %L)', p.id, p_estado, 'Prueba'))
  from app.periodo p join app.gestion g on g.id = p.gestion_id where g.org_id = pg_temp.org() and g.anio = p_anio and p.mes = p_mes $$;
create function pg_temp.cerrar_meses() returns void language plpgsql as $$
begin
  perform pg_temp.mes(2026, m, 'en_revision'), pg_temp.mes(2026, m, 'cerrado') from generate_series(1, 12) m;
end $$;

-- ============================================================ configuración
select pg_temp.como('CON');
select matches(pg_temp.err($$select public.guardar_cuentas_cierre('31', '32', '11')$$), '^P0001: la cuenta 11 no sirve', 'las cuentas del cierre son de patrimonio');
select matches(pg_temp.err($$select public.guardar_cuentas_cierre('31', '32', '3')$$), '^P0001: la cuenta 3 no sirve', 'no de grupo');
select matches(pg_temp.err($$select public.guardar_cuentas_cierre('31', '31', '33')$$), '^P0001: el resultado', 'el resultado va en una cuenta distinta');
select matches(pg_temp.err($$select public.guardar_cuentas_cierre('31', null, '33')$$), '^P0001: elige las tres', 'van las tres');
select is(pg_temp.err($$select public.guardar_ajuste_tipo('cambio', false, 'No hay dólares')$$), 'ok', 'un tipo de ajuste se apaga');
select is(left(pg_temp.err($$select public.guardar_ajuste_tipo('cambio', true, ' ')$$), 5), 'P0001', 'con motivo');
select is(left(pg_temp.err($$select public.guardar_ajuste_tipo('nada', true, 'x')$$), 5), 'P0001', 'y tiene que existir');
select is((select string_agg(t ->> 'tipo', ' ') from jsonb_array_elements(public.cierre_gestion_configuracion() -> 'tipos') t where not (t ->> 'activo')::boolean),
  'cambio valor inflacion', 'apagados: el que se apagó y, de fábrica, valor e inflación');

-- ============================================================ ajustes
select matches(pg_temp.err('select public.iniciar_ajustes(2026)'), 'empiezan el último día de la gestión', 'antes del 31 no hay ajustes');
update reloj set hoy = '2026-12-31';
select is(pg_temp.err('select public.iniciar_ajustes(2026)'), 'ok', 'el 31 sí');
select matches(pg_temp.err('select public.iniciar_ajustes(2026)'), 'está en ajustes: ese paso ya no corresponde', 'repetir el paso lo dice');
create temp table dep as select pg_temp.asi('2026-12-31', '[{"cuenta":"62","debe":100,"centro_costo":"ADM"},{"cuenta":"12","haber":100}]') as id;
grant select on dep to authenticated;
select matches(pg_temp.err($$select public.marcar_ajuste_cierre((select id from dep), 'inflacion')$$), 'está apagado', 'un tipo apagado no se usa');
select is(pg_temp.err($$select public.marcar_ajuste_cierre((select id from dep), 'depreciacion')$$), 'ok', 'el asiento se marca como ajuste');
create function pg_temp.bal(p_codigo text) returns text language sql as $$
  select concat_ws(' ', x ->> 'preliminar', x ->> 'debe', x ->> 'haber', x ->> 'ajustado') from jsonb_array_elements(public.balance_ajustado(2026)) x where x ->> 'codigo' = p_codigo $$;
select is(pg_temp.bal('62'), '0 100.00 0.00 100.00', 'preliminar sin el ajuste, ajustado con él');
select is(pg_temp.bal('11'), '800.00 0 0 800.00', 'lo demás no cambia');
select is((select concat_ws(' ', sum((x ->> 'preliminar')::numeric), sum((x ->> 'ajustado')::numeric)) from jsonb_array_elements(public.balance_ajustado(2026)) x), '0.00 0.00', 'los dos balances cuadran');
select is(pg_temp.err($$select public.marcar_ajuste_cierre((select id from dep), null)$$), 'ok', 'la marca se quita');
select is(pg_temp.bal('62'), '100.00 0 0 100.00', 'y pasa al preliminar');
select public.marcar_ajuste_cierre((select id from dep), 'depreciacion');
select is(jsonb_array_length(public.cierre_gestion(2026) -> 'ajustes'), 1, 'la pantalla lista los del último día');
select is(pg_temp.err($$select public.guardar_nota_eeff(2026, null, 'general', 'Naturaleza', 'Texto de la nota')$$), 'ok', 'nota de la gestión');

-- ============================================================ a revisión
select matches(pg_temp.err('select public.enviar_a_revision(2026)'), 'Faltan cerrar 12 meses', 'faltan los meses');
select pg_temp.cerrar_meses();
select is(pg_temp.err('select public.enviar_a_revision(2026)'), 'ok', 'con los doce cerrados, pasa');
select matches(pg_temp.mes(2026, 12, 'abierto'), 'está en revisión: sus meses no se reabren', 'desde ahí no se reabre un mes');
select matches(pg_temp.err($$select public.guardar_nota_eeff(2026, null, 'general', 'Otra', 'Texto')$$), 'sus notas no se cambian', 'ni cambian las notas');
select matches(pg_temp.err($$select public.marcar_ajuste_cierre((select id from dep), null)$$), 'ya no corresponde', 'ni las marcas de ajuste');
select matches(pg_temp.err($$select public.renombrar_cuenta((select id from app.cuenta where org_id = pg_temp.org() and codigo = '11' order by id limit 1), 'Banco', 'Muebles')$$), 'Hay una gestión en revisión', 'ni el rubro de una cuenta');
select is(left(pg_temp.err($$select public.observar_eeff(2026, 'x')$$), 5), '42501', 'la contadora no observa');
select is(left(pg_temp.err($$select public.aprobar_eeff(2026, 'A', 'B')$$), 5), '42501', 'ni aprueba');
select is(left(pg_temp.err($$select public.devolver_a_ajustes(2026, 'x')$$), 5), '42501', 'ni devuelve');
select pg_temp.como('ADM');
select is(pg_temp.err($$select public.observar_eeff(2026, 'Falta el respaldo de la depreciación')$$), 'ok', 'el profesional observa');
select matches(pg_temp.err($$select public.aprobar_eeff(2026, 'Profesional Ficticio', 'MAT-1')$$), 'observaciones sin resolver', 'con observaciones no se aprueba');
select pg_temp.como('CON');
select is(pg_temp.err($$select public.responder_observacion((select id from app.eeff_observacion), 'Está en la carpeta 3')$$), 'ok', 'la contadora responde');
select is(left(pg_temp.err($$select public.resolver_observacion((select id from app.eeff_observacion))$$), 5), '42501', 'pero no la da por resuelta');
select pg_temp.como('ADM');
select is(pg_temp.err($$select public.resolver_observacion((select id from app.eeff_observacion))$$), 'ok', 'quien observa la resuelve');
select matches(pg_temp.err($$select public.responder_observacion((select id from app.eeff_observacion), 'Otra')$$), 'ya está resuelta', 'y no cambia más');
select is(left(pg_temp.err($$select public.aprobar_eeff(2026, ' ', 'MAT-1')$$), 5), 'P0001', 'sin nombre de quien firma, no');
select is(pg_temp.err($$select public.aprobar_eeff(2026, 'Profesional Ficticio', 'MAT-1')$$), 'ok', 'aprueba');
select is(pg_temp.etapa(), 'validada', 'queda validada');
select is(left(pg_temp.err($$select public.devolver_a_ajustes(2026, null)$$), 5), 'P0001', 'devolver exige motivo');
select is(pg_temp.err($$select public.devolver_a_ajustes(2026, 'Falta un gasto')$$), 'ok', 'se devuelve ya aprobada');
select is((select anulada_en is not null from app.eeff_version where numero = 1), true, 'y la aprobación queda sin efecto');
select is(pg_temp.mes(2026, 12, 'abierto'), 'ok', 'ahora sí se reabre diciembre');
select pg_temp.asi('2026-12-31', '[{"cuenta":"61","debe":50,"centro_costo":"BC"},{"cuenta":"11","haber":50}]');
select pg_temp.cerrar_meses();
select public.enviar_a_revision(2026);
select is(pg_temp.err($$select public.aprobar_eeff(2026, 'Profesional Ficticio', 'MAT-1')$$), 'ok', 'segunda aprobación');

-- ============================================================ cierre
select pg_temp.como('CON');
select matches(pg_temp.err('select public.cerrar_gestion(2026)'), 'se cierra desde el 01/01/2027', 'el 31 todavía no');
update reloj set hoy = '2027-02-10';
select matches(pg_temp.err('select public.cerrar_gestion(2026)'), 'elige las cuentas del cierre', 'sin cuentas no');
select is(pg_temp.err($$select public.guardar_cuentas_cierre('31', '32', '33')$$), 'ok', 'se eligen');
savepoint sin_cuenta;
update app.org set cierre_resultado = '39' where id = pg_temp.org();
select matches(pg_temp.err('select public.cerrar_gestion(2026)'), 'La cuenta 39 del cierre no está en el plan de cuentas vigente al 31/12/2026', 'una cuenta que no está en el plan se nombra');
rollback to sin_cuenta;
select matches(pg_temp.err($$select public.cambiar_estado_cuenta((select id from app.cuenta where org_id = pg_temp.org() and codigo = '32' and plan_id = app.plan_vigente(pg_temp.org(), '2026-12-31')), false, 'No se usa')$$), 'el cierre de gestión', 'y no se apagan');
select matches(pg_temp.err('select public.cerrar_gestion(2026)'), 'No hay un mes abierto de la gestión 2027', 'sin la gestión siguiente no hay dónde trasladar');
select is(pg_temp.saldo('41', '2026-12-31'), -1000.00, 'y el intento no deja nada a medias');
select public.abrir_gestion(2027);
do $$ begin perform pg_temp.mes(2027, 1, 'en_revision'), pg_temp.mes(2027, 1, 'cerrado'); end $$;
select is(pg_temp.err('select public.cerrar_gestion(2026)'), 'ok', 'cierra');
select is(pg_temp.etapa(), 'cerrada', 'queda cerrada');
create function pg_temp.cierre(p text) returns text language sql as $$
  select string_agg(concat_ws(' ', c.codigo, f.codigo, case when l.persona_id is not null then 'persona' end, l.debe, l.haber), ', ' order by l.n)
  from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id left join app.centro_costo f on f.id = l.centro_costo_id
  where l.asiento_id = (public.cierre_gestion(2026) #>> array['cierre', p, 'id'])::uuid $$;
select is((select string_agg(x, ', ' order by x) from unnest(string_to_array(pg_temp.cierre('asiento'), ', ')) x),
  '31 0.00 650.00, 41 ADM 700.00 0.00, 41 BC 300.00 0.00, 42 BC persona 200.00 0.00, 61 ADM 0.00 400.00, 61 BC 0.00 50.00, 62 ADM 0.00 100.00',
  'salda cada cuenta por fondo y persona, contra el resultado');
select is(pg_temp.saldo('41', '2026-12-31') + pg_temp.saldo('42', '2026-12-31') + abs(pg_temp.saldo('61', '2026-12-31')) + pg_temp.saldo('62', '2026-12-31'), 0.00, 'ingresos y gastos quedan en cero');
select is(public.cierre_gestion(2026) #>> '{cierre,asiento,fecha}', '2026-12-31', 'con fecha 31 de diciembre');
select is(pg_temp.cierre('traslado'), '31 650.00 0.00, 32 0.00 650.00', 'el excedente pasa a los acumulados');
select is(public.cierre_gestion(2026) #>> '{cierre,traslado,fecha}', '2027-02-01', 'en el primer mes abierto, porque enero ya se cerró');
select is(pg_temp.saldo('11', '2027-02-10'), pg_temp.saldo('11', '2026-12-31'), 'los demás saldos pasan solos, sin contarse dos veces');
select is((select concat_ws(' ', r ->> 'cuadra', r #>> '{patrimonio,total}', r ->> 'excedente') from public.estados_financieros('2026-12-31') r), 'true 650.00 650.00', 'los estados de 2026 siguen iguales');
select matches(pg_temp.err('select public.cerrar_gestion(2026)'), 'está cerrada: ese paso ya no corresponde', 'cerrar dos veces no duplica');
select is((select count(*)::int from app.asiento where org_id = pg_temp.org() and tipo = 'cierre'), 1, 'hay un solo cierre');
select matches(pg_temp.err($$select pg_temp.asi('2026-12-31', '[{"cuenta":"61","debe":1,"centro_costo":"BC"},{"cuenta":"11","haber":1}]')$$), 'P0001', 'nada más entra en la gestión cerrada');
select matches(pg_temp.err($$select app.crear_asiento('2026-12-31', 'cierre', 'Otro', '[{"cuenta":"31","debe":1},{"cuenta":"32","haber":1}]')$$), 'P0001', 'ni otro asiento de cierre');

-- ============================================================ emitir
select is(left(pg_temp.err('select public.emitir_eeff(2026)'), 5), '42501', 'la contadora no emite');
select is(left(pg_temp.err($$select public.eeff_emitido((select id from app.eeff_version where numero = 2))$$), 5), '42501', 'ni lee lo definitivo');
select pg_temp.como('ADM');
select is(left(pg_temp.err($$select public.eeff_emitido((select id from app.eeff_version where numero = 2))$$), 5), 'P0002', 'sin emitir, no sale para nadie');
select is(pg_temp.err('select public.emitir_eeff(2026)'), 'ok', 'el profesional emite');
select matches(pg_temp.err('select public.emitir_eeff(2026)'), 'ya se emitió', 'una vez');
create function pg_temp.emi(p int) returns jsonb language sql as $$ select public.eeff_emitido((select id from app.eeff_version where gestion = 2026 and numero = p)) $$;
select is((select concat_ws(' ', e ->> 'numero', e ->> 'firmante', e ->> 'matricula', e #>> '{estados,excedente}', e #>> '{estados,cuadra}', jsonb_array_length(e -> 'notas'), e ->> 'org', e ->> 'reemplazada_por') from pg_temp.emi(2) e),
  '2 Profesional Ficticio MAT-1 650.00 true 1 Org A', 'lo emitido lleva firma, cifras y notas');
select is((select e -> 'estados' from pg_temp.emi(2) e) ? 'activo', true, 'con el detalle');
create temp table foto as select pg_temp.emi(2) as e;
update app.cuenta set rubro_eeff = 'Otro rubro' where org_id = pg_temp.org() and codigo = '61';
select is(pg_temp.emi(2), (select e from foto), 'cambiar el rubro de una cuenta no cambia lo emitido');
select matches(pg_temp.err($$update app.eeff_contenido set contenido = '{}'$$), 'P0001|42501', 'la copia no se edita');

-- ============================================================ reabrir
select pg_temp.como('CON');
select is(left(pg_temp.err($$select public.reabrir_gestion(2026, 'Error')$$), 5), '42501', 'la contadora no reabre');
select pg_temp.como('ADM');
select is(left(pg_temp.err($$select public.reabrir_gestion(2026, '')$$), 5), 'P0001', 'exige motivo');
update app.gestion set etapa = 'en_revision' where org_id = pg_temp.org() and anio = 2027;
select matches(pg_temp.err($$select public.reabrir_gestion(2026, 'Error')$$), 'La gestión siguiente ya está', 'ni con la siguiente en revisión');
update app.gestion set etapa = 'abierta' where org_id = pg_temp.org() and anio = 2027;
select is(pg_temp.err($$select public.reabrir_gestion(2026, 'Faltó un ingreso')$$), 'ok', 'reabre');
select is(pg_temp.etapa(), 'en_ajustes', 'y vuelve a ajustes');
select is(concat_ws(' ', pg_temp.saldo('41', '2026-12-31'), pg_temp.saldo('31', '2027-02-10'), pg_temp.saldo('32', '2027-02-10')), '-1000.00 0.00 0.00', 'cierre y traslado revertidos');
select is(pg_temp.emi(2), (select e from foto), 'lo emitido no cambia');
-- Ahora la gestión termina en déficit: 1.200 de ingresos y 1.350 de gastos.
do $$ begin perform pg_temp.mes(2026, 12, 'abierto'); end $$;
select pg_temp.asi('2026-12-31', '[{"cuenta":"61","debe":800,"centro_costo":"BC"},{"cuenta":"11","haber":800}]');
select pg_temp.cerrar_meses();
select is(pg_temp.err('select public.enviar_a_revision(2026)'), 'ok', 'otra revisión');
select is(pg_temp.err($$select public.aprobar_eeff(2026, 'Profesional Ficticio', 'MAT-1')$$), 'ok', 'otra aprobación');
select is(pg_temp.err('select public.cerrar_gestion(2026)'), 'ok', 'otro cierre');
select is((select string_agg(x, ', ' order by x) from unnest(string_to_array(pg_temp.cierre('traslado'), ', ')) x), '31 0.00 150.00, 33 150.00 0.00', 'el déficit va a su cuenta');
select is(pg_temp.saldo('41', '2026-12-31'), 0.00, 'el ingreso vuelve a cero');
select is(pg_temp.emi(2) ->> 'reemplazada_por', null, 'la anterior sigue vigente hasta emitir la nueva');
select is(pg_temp.err('select public.emitir_eeff(2026)'), 'ok', 'otra emisión');
select is(pg_temp.emi(2) ->> 'reemplazada_por', '3', 'y la anterior queda como reemplazada');

-- Un año después, con los doce meses de 2027 cerrados: el traslado no puede saltar a 2028, o el cierre de 2027 lo repetiría.
select pg_temp.como('ADM');
update reloj set hoy = '2028-01-15';
select public.abrir_gestion(2028);
do $$ begin perform pg_temp.mes(2027, m, 'en_revision'), pg_temp.mes(2027, m, 'cerrado') from generate_series(1, 12) m; end $$;
select matches(pg_temp.err($$select public.reabrir_gestion(2026, 'Tarde')$$), 'No hay un mes abierto de la gestión 2027', 'reabrir exige un mes abierto del año siguiente');
do $$ begin perform pg_temp.mes(2027, 12, 'abierto'); end $$;
select is(pg_temp.err($$select public.reabrir_gestion(2026, 'Tarde')$$), 'ok', 'con diciembre de 2027 abierto, reabre');
select is(pg_temp.saldo('31', '2027-12-31'), 0.00, 'y el resultado de 2026 no queda pendiente en 2027');
-- Anular en 2028 un ajuste de 2026 no lo saca de 2026.
select is(pg_temp.err($$select public.marcar_ajuste_cierre((select a.id from app.asiento a join app.asiento_linea l on l.asiento_id = a.id where a.org_id = pg_temp.org() and a.fecha = '2026-12-31' and a.tipo = 'ajuste' and l.debe = 800), 'otro')$$), 'ok', 'se marca otro ajuste');
do $$ begin perform app.revertir_asiento(c.asiento_id, '2028-01-15', 'Anulado tarde') from app.ajuste_cierre c where c.tipo = 'otro'; end $$;
select is((select x ->> 'anulado' from jsonb_array_elements(public.cierre_gestion(2026) -> 'ajustes') x where x ->> 'tipo' = 'otro'), 'false', 'anulado en otro año, sigue contando en el suyo');
select is((select concat_ws(' ', x ->> 'preliminar', x ->> 'haber') from jsonb_array_elements(public.balance_ajustado(2028)) x where x ->> 'codigo' = '61'), '450.00 0', 'y no aparece como ajuste del año en que se anuló');

-- ============================================================ quién
select pg_temp.como('FIS');
select is(left(pg_temp.err('select public.cierre_gestion(2026)'), 5), '42501', 'quien solo mira no entra');
select pg_temp.como('AUX');
select is(left(pg_temp.err('select public.cerrar_gestion(2026)'), 5), '42501', 'la auxiliar no cierra');
select pg_temp.como('OTRA');
select is(left(pg_temp.err($$select public.eeff_emitido((select id from app.eeff_version where numero = 3))$$), 5), 'P0002', 'otro sindicato no lee lo emitido');
select is(left(pg_temp.err('select public.reabrir_gestion(2026, ''x'')'), 5), 'P0002', 'ni reabre');
grant execute on function pg_temp.como(text), pg_temp.err(text) to authenticated;
select pg_temp.como('CON');
set local role authenticated;
select is(left(pg_temp.err('select contenido from app.eeff_contenido'), 5), '42501', 'la contadora no lee la copia fija');
select is((select count(*)::int from public.v_ajustes), 1, 'v_ajustes sigue leyéndose');
select is(left(pg_temp.err('select public.bitacora()'), 2) <> '42', true, 'la bitácora se lee');
reset role;
select is((select count(*)::int from app.audit_log where antes::text || despues::text like '%estados%patrimonio%'), 0, 'y en la bitácora no queda el detalle de los estados');

select * from finish();
rollback;
