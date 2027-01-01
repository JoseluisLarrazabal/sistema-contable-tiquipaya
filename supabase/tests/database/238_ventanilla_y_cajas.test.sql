begin;
select no_plan();

-- Los conteos de esta prueba son de antes de «sin precierre no hay arqueo» (31-dic; lo prueba 262): aquí se apaga esa exigencia.
create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$;

-- QA del 28-dic, parte B: cobrar en banco (Otros ingresos y Vender), reposición en Otros ingresos, cajas a la vista de cada quien,
-- banco de ahorros por completar y conceptos de egreso. Datos ficticios.
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select '2027-05-31'::date $$;

create temp table quien (rol text primary key, id uuid);
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('CON', 'a0000000-0000-0000-0000-00000000000c'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d'), ('SEC', 'a0000000-0000-0000-0000-0000000000e1'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2'), ('FIS', 'a0000000-0000-0000-0000-0000000000e3');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A');
insert into app.usuario_rol (org_id, user_id, rol) select 'aaaaaaaa-0000-0000-0000-000000000001', id, rol::app.rol from quien;

create function pg_temp.org() returns uuid language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::uuid $$;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin execute p; set constraints all immediate; set constraints all deferred; return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create temp table res (k text primary key, j jsonb);
grant all on res, quien to authenticated;
create function pg_temp.op(p text) returns uuid language sql as $$ select (j ->> 'operacion_id')::uuid from res where k = p $$;
create function pg_temp.cobra(p_clave text, p_datos jsonb) returns void language sql as $$
  insert into res values (p_clave, public.registrar_ingreso(p_clave, p_datos)); select pg_temp.flush() $$;
create function pg_temp.vende(p_clave text, p_datos jsonb) returns void language sql as $$
  insert into res values (p_clave, public.vender(p_clave, p_datos)); select pg_temp.flush() $$;
create function pg_temp.ing(p_concepto text, p_importe numeric, p_caja text, p_resp text) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('concepto', p_concepto, 'importe', p_importe, 'fondo', 'F1', 'pagador', 'Persona Ficticia',
    'caja', p_caja, 'respaldo', p_resp, 'moneda', 'BOB', 'glosa', case when p_concepto = '10016' then 'Una llave ficticia' end)) $$;
create function pg_temp.saldo(p_cuenta text) returns numeric language sql security definer as $$
  select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where c.codigo = p_cuenta $$;
create function pg_temp.visibles() returns text language sql security definer as $$
  select string_agg(k.codigo, ' ' order by k.codigo) from public.cajas_visibles() v join app.caja k on k.id = v $$;
create function pg_temp.arqueables() returns text language sql as $$ select string_agg(codigo, ' ' order by codigo) from public.cajas_arqueo() $$;
create function pg_temp.caja(p text) returns uuid language sql security definer as $$ select id from app.caja where codigo = p $$;
grant execute on all functions in schema pg_temp to authenticated;

insert into app.persona (id, org_id, codigo, nombre, tipo) values ('d0000000-0000-0000-0000-000000000001', pg_temp.org(), 'S-001', 'Socio Ficticio', 'natural');
select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
values (pg_temp.org(), 'v0', 'Plan 0', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, activa)
select p.org_id, p.id, m.codigo, 'Cuenta ' || m.codigo,
       (case when m.codigo ~ '^[156]' then 'deudora' else 'acreedora' end)::app.naturaleza_cuenta,
       (case left(m.codigo, 1) when '1' then 'activo' when '3' then 'patrimonio' when '4' then 'ingreso' else 'gasto' end)::app.clase_cuenta,
       length(m.codigo) = 7, false, m.moneda, m.codigo <> '6110103'
from app.plan_cuentas p cross join (
  select c as codigo, case when c in ('1110106', '1110108') then 'USD' else 'BOB' end as moneda from unnest(array[
    '1','11','111','11101','1110101','1110102','1110105','1110106','1110107','1110108','11103','1110301','1110302','1110303','113','11301','1130106',
    '3','31','311','31101','3110101', '4','41','413','41301','4130105','4130106','414','41401','4140101',
    '5','51','511','51101','5110101', '6','61','611','61101','6110103','6110111','61108','6110801','612','61201','6120101','61202','6120203']) c) m
order by length(m.codigo), m.codigo;
select public.configurar_serie(s, s, 0) from unnest(array['MV', 'EG']) s;
select public.guardar_caja('ING', 'Caja de Contabilidad', 'ingresos', 'BOB', '1110101');
select public.guardar_caja('ING-AUX', 'Caja de la auxiliar', 'ingresos', 'BOB', '1110102');
select public.guardar_caja('ING-X', 'Caja sin usar', 'ingresos', 'BOB', '1110107');
select public.guardar_caja('USD', 'Caja en dólares', 'ingresos', 'USD', '1110106');
select public.guardar_caja('AHO', 'Caja de ahorro', 'ahorro', 'BOB', '1110105');
select public.guardar_cuenta_bancaria('BANCO', 'Banco general', 'Banco Ficticio', '000-1', 'BOB', '1110301', 'general');
select public.asignar_caja((select id from quien where rol = 'CON'), 'ingresos', 'BOB', 'ING');
select public.asignar_caja((select id from quien where rol = 'AUX'), 'ingresos', 'BOB', 'ING-AUX');
select public.asignar_caja((select id from quien where rol = 'SEC'), 'ahorro', 'BOB', 'AHO');
select public.guardar_centro_costo(c, 'Fondo ' || c, '2027-01-01') from unnest(array['F1', 'FON-PCA', 'FON-PFE']) c;
select public.guardar_concepto('10016', 'Reposición de material', 'ingreso_libre', 'MV', 'F1', false, true, true, '{ADM,CON,AUX}', false, true);
select public.guardar_concepto('LIBRE', 'Otro servicio', 'ingreso_libre', 'MV', 'F1', false, true, true, '{ADM,CON}', false, true);
select public.guardar_concepto('SINREGLA', 'Sin cuenta todavía', 'ingreso_libre', 'MV', 'F1', false, true, true, '{ADM,CON}', false, true);
select public.guardar_concepto('YA', 'Letreros propios', 'egreso', 'EG', null, false, true, true, '{ADM,CON}', false, true);
select pg_temp.como('CON');
select public.guardar_regla(c, 'entrada', null, '2027-01-01',
  jsonb_build_array(jsonb_build_object('lado', 'debe', 'caja', 'origen', 'importe', 'total'),
                    jsonb_build_object('lado', 'haber', 'cuenta', cta, 'importe', 'total')))
from (values ('10016', '4130106'), ('LIBRE', '4130105')) v (c, cta);
select public.guardar_regla('YA', 'salida', null, '2027-01-01',
  '[{"lado":"debe","cuenta":"6110801","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
select public.crear_articulo('{"codigo":"PANT","nombre":"Panter","precio":30,"cuenta_inventario":"1130106","cuenta_venta":"4140101","cuenta_costo":"5110101"}');
select public.cargar_existencia_inicial('i0', '{"articulo":"PANT","cantidad":10,"valor":200,"cuenta":"3110101"}');
select pg_temp.flush();

-- ============================================================ los datos de las organizaciones que ya existen
select is(app.configurar_ventanilla_qa(), '{"cajas": 1, "bancos": 1, "conceptos": 3}'::jsonb, 'crea lo que falta');
select is(app.configurar_ventanilla_qa(), '{"cajas": 0, "bancos": 0, "conceptos": 0}'::jsonb, 'repetirlo no crea nada');
select is((select string_agg(u.rol || ' ' || a.habitual, ',') from app.caja_usuario a join app.caja k on k.id = a.caja_id
  join app.usuario_rol u on u.user_id = a.user_id where k.codigo = 'USD'), 'CON true', 'la caja en dólares queda habitual de Contabilidad');
select is((select format('%s|%s|%s|%s|%s|%s', nombre, tipo, uso, cuenta_codigo, banco, destino_id is null) from app.caja where codigo = 'BCO-Ahorros'),
  'Banco cuenta Otros Ingresos M/N|banco|ahorro|1110302|Por completar|t', 'banco de ahorros por completar');
select is((select count(*)::int from app.caja where destino_id is not null), 0, 'ninguna caja queda con destino de cierre');
select is((select string_agg(k.codigo || ':' || coalesce(f.codigo, '-'), ' ' order by k.codigo) from app.concepto k
  left join app.centro_costo f on f.id = k.centro_costo_id where k.codigo like 'EG-%'),
  'EG-6110111:- EG-6120101:FON-PCA EG-6120203:FON-PFE', 'solo cuentas activas y sin concepto, cada una con su fondo');
select is((select string_agg(distinct format('%s|%s|%s|%s|%s', naturaleza, serie, activo, importe_libre, roles_habilitados), ',') from app.concepto where codigo like 'EG-%'),
  'egreso|EG|t|t|{ADM,CON}', 'como los demás egresos');
select is((select string_agg(codigo, ' ') from app.concepto where codigo like 'EG-%' and exige_persona), 'EG-6110111', 'el pago a una persona la pide');

-- ============================================================ Otros ingresos en banco
set local role authenticated;
select pg_temp.como('AUX');
select is((select string_agg(codigo || ' ' || tipo, ',') from public.bancos_cobro()), 'BANCO banco', 'la auxiliar cobra en el banco general, nunca en el de ahorros');
select is((select count(*)::int from public.cajas_cobro() where tipo = 'banco'), 0, 'las demás pantallas siguen sin bancos');
select matches(pg_temp.err($$select public.registrar_ingreso('x1', pg_temp.ing('10016', 50, 'BANCO', null))$$),
  '^P0001: Escribe el número de boleta', 'en banco, la boleta es obligatoria');
select matches(pg_temp.err($$select public.registrar_ingreso('x2', pg_temp.ing('10016', 50, 'BCO-Ahorros', 'B-0'))$$),
  '^P0001: La cuenta .* es del ahorro', 'al banco de ahorros, nunca');
select matches(pg_temp.err($$select public.registrar_ingreso('x3', pg_temp.ing('10016', 50, 'BANCO', 'B-0') || '{"moneda":"USD"}')$$),
  '^P0001: La cuenta .* no es en dólares', 'la moneda es la de la cuenta');
select matches(pg_temp.err($$select public.registrar_ingreso('x4', pg_temp.ing('LIBRE', 50, 'BANCO', 'B-0'))$$),
  '^42501: tu rol no está habilitado', 'los demás de importe libre siguen siendo de Contabilidad');
select lives_ok($$select pg_temp.cobra('rep-banco', pg_temp.ing('10016', 50, 'BANCO', 'B-1'))$$, 'la auxiliar cobra la reposición en banco');
select lives_ok($$select pg_temp.cobra('rep-caja', pg_temp.ing('10016', 20, 'ING-AUX', null) || '{"pagador":"Otra Ficticia"}')$$, 'y en su caja');
select is(pg_temp.saldo('1110301'), 50.00, 'el asiento debita la cuenta del banco');
select is(pg_temp.saldo('1110102'), 20.00, 'y la caja solo lo que entró en efectivo');
select is((public.registrar_ingreso('rep-banco', pg_temp.ing('10016', 50, 'BANCO', 'B-1')) ->> 'operacion_id')::uuid, pg_temp.op('rep-banco'), 'el reintento no cobra dos veces');
reset role;
select is((select respaldo from app.operacion_detalle where operacion_id = pg_temp.op('rep-banco')), 'B-1', 'la boleta queda donde la lee la conciliación');
set local role authenticated;

-- ============================================================ Vender en banco
select lives_ok($$select pg_temp.vende('v-banco', '{"lineas":[{"articulo":"PANT","cantidad":2}],"total":60,"caja":"BANCO","respaldo":"B-2"}')$$, 'venta en banco');
select matches(pg_temp.err($$select public.vender('v-x1', '{"lineas":[{"articulo":"PANT","cantidad":1}],"total":30,"caja":"BANCO"}')$$),
  '^P0001: Escribe el número de boleta', 'la venta en banco pide boleta');
select matches(pg_temp.err($$select public.vender('v-x2', '{"lineas":[{"articulo":"PANT","cantidad":1}],"total":30,"caja":"ING-AUX","respaldo":"B-9"}')$$),
  '^P0001: El número de boleta solo va con un banco', 'en caja no se pierde una boleta en silencio');
select is(pg_temp.saldo('1110301'), 110.00, 'la venta debita el banco');
reset role;
select pg_temp.como('CON');
create temp table glosas as select x #>> '{}' as g from jsonb_path_query(public.informe_bases('2027-05-31', '2027-05-31', true), 'strict $.**.glosa') x;
select ok(exists (select 1 from glosas where g ilike '%venta de panter%') and not exists (select 1 from glosas where g = 'Cobrado en banco'),
  'el informe de bases dice lo vendido, no «Cobrado en banco»');
select is(public.asiento_ficha((select id from app.asiento where operacion_id = pg_temp.op('v-banco'))) ->> 'origen', 'Cobro en banco', 'la ficha no dice caja');
set local role authenticated;
select pg_temp.como('AUX');
select is((select string_agg(total::text, ',') from public.ingresos_de_hoy()), '20.00,50.00', 'la venta en banco no pasa por «otro ingreso»');
select pg_temp.como('CON');
select is((select string_agg(distinct x ->> 'concepto', ',') from jsonb_array_elements(public.informe_movimientos('ingresos', '2027-05-31', '2027-05-31') -> 'filas') x),
  '10016', 'ni sale en el informe de otros ingresos');
select is((select string_agg(referencia || ' ' || total, ',' order by referencia) from public.v_banco_movimientos), 'B-1 50.00,B-2 60.00', 'las dos se ven en Banco con su boleta');

-- ============================================================ conciliación: la boleta casa sola
create temp table banco as select id from app.caja where false;
reset role;
insert into banco select id from app.caja where codigo = 'BANCO';
grant select on banco to authenticated;
set local role authenticated;
select public.cargar_extracto((select id from banco), 'extracto ficticio', '[
  {"fecha":"2027-05-31","descripcion":"Deposito","numero_operacion":"B-1","importe":50,"saldo":50},
  {"fecha":"2027-05-31","descripcion":"Deposito","numero_operacion":"B-2","importe":60,"saldo":110}]', true, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
select is(public.relacionar_banco_auto((select id from banco), '2027-05-31'), 2, 'la boleta casa los dos cobros con el extracto');

-- ============================================================ anular y talonario
select pg_temp.como('CON');
select lives_ok($$select public.anular_recibos(array[pg_temp.op('rep-banco'), pg_temp.op('v-banco')], 'cobrado por error'), pg_temp.flush()$$, 'lo cobrado en banco se anula');
select is(pg_temp.saldo('1110301'), 0.00, 'y el banco vuelve a cero');
reset role;
select is((select cantidad::int from app.existencia), 10, 'el material vuelve al inventario');
select set_config('app.contingencia', '{"fecha":"2027-05-31"}', true);
select matches(pg_temp.err($$select app.caja_ingreso(pg_temp.org(), 'BOB', 'BANCO', 'B-3')$$), '^P0001: Un recibo del talonario', 'con talonario, solo caja');
select set_config('app.contingencia', '', true);

-- ============================================================ completar el banco que se creó sin datos
set local role authenticated;
select public.guardar_cuenta_bancaria('B2', 'Segundo banco', 'Por completar', 'Por completar', 'BOB', '1110303', 'general');
select pg_temp.cobra('b2', pg_temp.ing('10016', 15, 'B2', 'B-4') || '{"pagador":"Tercera Ficticia"}');
select lives_ok($$select public.guardar_cuenta_bancaria('B2', 'Segundo banco', 'Banco Ficticio', '000-2', 'BOB', '1110303')$$,
  'con movimientos todavía se completan los datos que faltaban');
select matches(pg_temp.err($$select public.guardar_cuenta_bancaria('B2', 'Segundo banco', 'Otro', '000-3', 'BOB', '1110303')$$),
  '^P0001: La cuenta B2 ya tiene movimientos', 'ya completos, no se cambian');

-- ============================================================ cada quien ve sus cajas
select is(pg_temp.visibles(), 'B2 BANCO BCO-Ahorros ING USD', 'Contabilidad: las suyas y todos los bancos; la única de ahorro es de la secretaria');
select is(pg_temp.arqueables(), 'ING USD', 'y cuenta solo las suyas');
select is((select string_agg(nombre, ',') from public.cajas_sin_arqueo()), 'Caja de la auxiliar', 'el aviso del cierre sigue mirando todas');
select lives_ok($$select public.registrar_conteo('ajena', (select k.id from public.cajas_sin_arqueo() k), '{}')$$, 'y puede contar una ajena desde el cierre');
select pg_temp.como('ADM');
select is(pg_temp.visibles(), 'AHO B2 BANCO BCO-Ahorros ING ING-AUX USD', 'ADM: las usadas o con movimientos, y los bancos');
select is(pg_temp.arqueables(), 'AHO ING ING-AUX USD', 'en el arqueo, esas sin bancos');
select pg_temp.como('FIS');
select is(pg_temp.visibles(), 'AHO B2 BANCO BCO-Ahorros ING ING-AUX USD', 'fiscalización igual');
select pg_temp.como('VEN');
select is(pg_temp.visibles(), 'AHO B2 BANCO BCO-Ahorros ING ING-AUX USD', 'y el delegado');
select pg_temp.como('AUX');
select is(pg_temp.visibles(), 'ING-AUX', 'la auxiliar: solo las suyas, sin bancos ni la caja en dólares de otra persona');
select is((select string_agg(codigo, ' ' order by codigo) from public.cajas_cobro()), 'ING-AUX', 'ni cobra en ella');
select matches(pg_temp.err($$select public.registrar_ingreso('usd', pg_temp.ing('10016', 5, null, null) || '{"moneda":"USD","pagador":"Cuarta Ficticia"}')$$),
  '^P0001: No tienes una caja general en dólares asignada', 'con un mensaje claro');
select matches(pg_temp.err($$select public.arqueo_datos(pg_temp.caja('USD'))$$), '^42501', 'ni la cuenta');
select matches(pg_temp.err($$select public.movimientos_caja((select id from banco))$$), '^42501', 'y no abre los movimientos de otra');
select is((select string_agg(codigo || ' ' || saldo_final, ',') from public.caja_diaria()),
  (select 'ING-AUX ' || pg_temp.saldo('1110102')), 'en Cajas y arqueo sale solo la suya, con el saldo del libro');
select isnt_empty($$select 1 from public.movimientos_caja(pg_temp.caja('ING-AUX'), '2027-05-31', '2027-05-01')$$, 'y ve sus movimientos');
select matches(pg_temp.err(format('select * from public.movimientos_caja(%L)', pg_temp.caja('ING'))), '^42501', 'los de la caja de Contabilidad, no');
select is(public.cierre_estado() ->> 'alcance', 'parcial', 'y del cierre del día, solo el de sus cajas');
-- La caja del delegado la cuenta la auxiliar, pero no es suya: no sale en Cajas. Se quita al terminar.
select pg_temp.como('ADM');
select public.asignar_caja((select id from quien where rol = 'VEN'), 'ingresos', 'BOB', 'ING-X');
select pg_temp.como('AUX');
select is((select string_agg(codigo, ' ' order by codigo) from public.caja_diaria()), 'ING-AUX', 'la del delegado no sale');
select matches(pg_temp.err(format('select * from public.movimientos_caja(%L)', pg_temp.caja('ING-X'))), '^42501', 'ni sus movimientos');
select is(pg_temp.arqueables(), 'ING-AUX ING-X', 'aunque la sigue contando');
select pg_temp.como('ADM');
select public.asignar_caja((select id from quien where rol = 'VEN'), 'ingresos', 'BOB', null);
select pg_temp.como('SEC');
select is(pg_temp.visibles(), 'AHO', 'la secretaria, la suya');
select matches(pg_temp.err($$select public.bancos_cobro()$$), '^42501', 'y no cobra en banco');

-- ============================================================ el concepto de egreso nuevo asienta
reset role;
select pg_temp.como('CON');
select lives_ok($$select app.registrar_operacion('{"idempotency_key":"eg1","sentido":"salida","caja":"ING-AUX","lineas":[{"concepto":"EG-6110111","importe":5,"fondo":"F1"}],"persona_id":"d0000000-0000-0000-0000-000000000001"}', true), pg_temp.flush()$$,
  'se registra un viático');
select is(pg_temp.saldo('6110111'), 5.00, 'al Debe de su cuenta de gasto');

-- ============================================================ la única de su tipo y moneda que no es de nadie
select public.guardar_caja('AHO-USD', 'Caja de ahorro en dólares', 'ahorro', 'USD', '1110108');
set local role authenticated;
select is(pg_temp.visibles(), 'AHO-USD B2 BANCO BCO-Ahorros ING USD', 'es de Contabilidad');
select pg_temp.como('AUX');
select is(pg_temp.visibles(), 'ING-AUX', 'la auxiliar no la ve ni la cuenta');
select is((select string_agg(codigo, ' ' order by codigo) from public.cajas_cobro()), 'AHO-USD ING-AUX', 'pero puede cobrar ahí, como siempre');

-- ============================================================ revisión: glosa, boleta, asiento, avisos de caja
reset role;
select pg_temp.como('CON');
set local role authenticated;
select matches(pg_temp.err($$select public.registrar_ingreso('g0', pg_temp.ing('10016', 5, 'ING', null) - 'glosa')$$),
  '^P0001: Escribe qué se repuso', 'la reposición dice qué se repuso');
select matches(pg_temp.err($$select public.registrar_ingreso('d0', pg_temp.ing('LIBRE', 5, 'BANCO', 'transferencia'))$$),
  '^P0001: Escribe el número de boleta', 'la boleta lleva algún número');
select matches(pg_temp.err($$select public.vender('v-d0', '{"lineas":[{"articulo":"PANT","cantidad":1}],"total":30,"caja":"BANCO","respaldo":"sin dato"}')$$),
  '^P0001: Escribe el número de boleta', 'en la venta también');
select matches(pg_temp.err($$select public.registrar_ingreso('s1', pg_temp.ing('SINREGLA', 9, 'BANCO', '901'))$$),
  '^P0001: No se pudo contabilizar', 'en banco no queda un cobro sin asiento');
select lives_ok($$select pg_temp.cobra('s2', pg_temp.ing('SINREGLA', 9, 'ING', null))$$, 'en caja sigue como antes');
-- El mismo número en la misma cuenta, escrito de otra forma: avisa con el comprobante anterior y se puede confirmar.
select is((select format('%s|%s|%s', r ->> 'duplicado', r -> 'previo' ->> 'boleta', (r -> 'previo' ->> 'numero')::int = (select numero from app.operacion where id = pg_temp.op('b2')))
  from public.registrar_ingreso('r1', pg_temp.ing('10016', 7, 'B2', 'Boleta 004') || '{"pagador":"Quinta Ficticia"}') r), 'true|true|t', 'la boleta repetida se avisa');
select is(public.registrar_ingreso('r1', pg_temp.ing('10016', 7, 'B2', 'Boleta 004') || '{"pagador":"Quinta Ficticia"}', true) ->> 'duplicado', 'false', 'y se confirma');
select is(public.registrar_ingreso('r2', pg_temp.ing('10016', 7, 'BANCO', 'B-4') || '{"pagador":"Sexta Ficticia"}') ->> 'duplicado', 'false', 'en otra cuenta no es repetida');
select is(public.registrar_ingreso('r3', pg_temp.ing('10016', 7, 'BANCO', 'B-1') || '{"pagador":"Séptima Ficticia"}') ->> 'duplicado', 'false', 'la de un cobro anulado se puede usar');
select matches(pg_temp.err($$select public.vender('v-r1', '{"lineas":[{"articulo":"PANT","cantidad":1}],"total":30,"caja":"B2","respaldo":"4"}')$$),
  '^P0001: Esa boleta ya está en el comprobante ', 'en la venta también avisa');
select lives_ok($$select public.vender('v-r1', '{"lineas":[{"articulo":"PANT","cantidad":1}],"total":30,"caja":"B2","respaldo":"4","boleta_repetida":true}'), pg_temp.flush()$$, 'y se confirma');
reset role;

-- «Sin caja asignada»: con una sola caja que es de otra persona también avisa; la que no es de nadie, no.
select ok(app.sin_caja(pg_temp.org()) like '%aux@test.local (ahorro Bs)%', 'la única de ahorro es de la secretaria: la auxiliar no tiene');
select ok(app.sin_caja(pg_temp.org()) not like '%(ahorro $us)%', 'la única en dólares no es de nadie: no se avisa');
-- Al crear otra caja, la de otra persona no se reparte.
select public.otorgar_permiso_plan((select id from quien where rol = 'CON'));
select pg_temp.como('CON');
select lives_ok(format('select public.agregar_cuenta_con_uso(%L, ''1110109'', ''Segunda caja en dólares'', ''deudora'', ''activo'', false, ''USD'', null, %L)',
  (select id from app.plan_cuentas where codigo = 'v0'), jsonb_build_object('tipo', 'caja', 'caja', 'ingresos', 'usuarios', jsonb_build_array(jsonb_build_object('id', (select id from quien where rol = 'CON'))))),
  'se crea la segunda caja en dólares');
select is((select string_agg(distinct r.rol::text, ',') from app.caja_usuario a join app.usuario_rol r on r.user_id = a.user_id where a.tipo = 'ingresos' and a.moneda = 'USD'),
  'CON', 'la de Contabilidad no se le asigna a la auxiliar ni al delegado');

select * from finish();
rollback;
