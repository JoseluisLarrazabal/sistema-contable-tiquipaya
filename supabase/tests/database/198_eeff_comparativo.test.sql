begin;
select no_plan();

-- EF-34: los estados definitivos guardan la gestión anterior. Todo ficticio.
create temp table quien (rol text primary key, id uuid);
grant select on quien to authenticated;
insert into quien values ('ADM', 'a0000000-0000-0000-0000-00000000000a'), ('OTRA', 'b0000000-0000-0000-0000-00000000000b');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol)
select case when rol = 'OTRA' then 'bbbbbbbb-0000-0000-0000-000000000001' else 'aaaaaaaa-0000-0000-0000-000000000001' end::uuid, id, 'ADM' from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.org(p text default 'ADM') returns uuid language sql as $$
  select (case when $1 = 'ADM' then 'aaaaaaaa-0000-0000-0000-000000000001' else 'bbbbbbbb-0000-0000-0000-000000000001' end)::uuid $$;
create temp table reloj (hoy date);
insert into reloj values ('2026-12-31');
grant select on reloj to authenticated;
create or replace function app.hoy(p_org uuid) returns date language sql stable as $$ select hoy from pg_temp.reloj $$;
create function pg_temp.err(p text) returns text language plpgsql as $$
begin
  execute p;
  set constraints all immediate; set constraints all deferred;
  return 'ok';
exception when others then return sqlstate || ': ' || sqlerrm;
end $$;

-- Un plan corto por organización; la B no tiene nada en 2026.
create function pg_temp.preparar(p text) returns void language plpgsql as $$
begin
  perform pg_temp.como(p);
  insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por)
  values (pg_temp.org(p), 'v0', 'Plan 0', '2026-01-01', (select id from quien where rol = p));
  insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff)
  select n.org_id, n.id, v.codigo, v.nombre, v.nat::app.naturaleza_cuenta, v.clase::app.clase_cuenta, length(v.codigo) > 1, false, 'BOB', case when length(v.codigo) > 1 then v.nombre end
  from app.plan_cuentas n cross join (values
    ('1', 'Activo', 'deudora', 'activo'), ('11', 'Banco', 'deudora', 'activo'), ('3', 'Patrimonio', 'acreedora', 'patrimonio'),
    ('31', 'Resultado de la gestión', 'acreedora', 'patrimonio'), ('32', 'Excedentes acumulados', 'acreedora', 'patrimonio'),
    ('33', 'Déficits acumulados', 'acreedora', 'patrimonio'), ('4', 'Ingresos', 'acreedora', 'ingreso'), ('41', 'Hojas', 'acreedora', 'ingreso'),
    ('6', 'Gastos', 'deudora', 'gasto'), ('61', 'Sueldos', 'deudora', 'gasto')) v (codigo, nombre, nat, clase)
  where n.org_id = pg_temp.org(p);
  perform public.guardar_centro_costo('BC', 'Bolsa Común', '2026-01-01');
end $$;
select pg_temp.como('ADM');
select public.abrir_gestion(2026), public.abrir_gestion(2027), public.abrir_gestion(2028);
select pg_temp.preparar('ADM');
select public.guardar_cuentas_cierre('31', '32', '33');
select pg_temp.como('OTRA');
select public.abrir_gestion(2026), public.abrir_gestion(2027);
select pg_temp.preparar('OTRA');

create function pg_temp.asi(p_fecha date, p_importe numeric, p_gasto boolean default false) returns uuid language sql as $$
  select app.crear_asiento($1, 'ajuste', 'Asiento de prueba', case when $3
    then jsonb_build_array(jsonb_build_object('cuenta', '61', 'debe', $2, 'centro_costo', 'BC'), jsonb_build_object('cuenta', '11', 'haber', $2))
    else jsonb_build_array(jsonb_build_object('cuenta', '11', 'debe', $2), jsonb_build_object('cuenta', '41', 'haber', $2, 'centro_costo', 'BC')) end) $$;
create function pg_temp.mes(p_anio int, p_mes int, p_estado text) returns text language sql as $$
  select pg_temp.err(format('select public.cambiar_estado_periodo(%L, %L, %L)', p.id, p_estado, 'Prueba'))
  from app.periodo p join app.gestion g on g.id = p.gestion_id where g.org_id = app.org_actual() and g.anio = p_anio and p.mes = p_mes $$;
-- Cierra los meses abiertos, envía a revisión (si no lo está ya) y aprueba; «ok» o el primer error.
create function pg_temp.aprobar(p_anio int) returns text language plpgsql as $$
declare
  v_etapa text := (select etapa from app.gestion where org_id = app.org_actual() and anio = p_anio);
begin
  if v_etapa <> 'en_revision' then
    if v_etapa = 'abierta' then perform public.iniciar_ajustes(p_anio); end if;
    perform pg_temp.mes(p_anio, p.mes, 'en_revision'), pg_temp.mes(p_anio, p.mes, 'cerrado')
    from app.periodo p join app.gestion g on g.id = p.gestion_id where g.org_id = app.org_actual() and g.anio = p_anio and p.estado <> 'cerrado' order by p.mes;
    perform public.enviar_a_revision(p_anio);
  end if;
  return pg_temp.err(format('select public.aprobar_eeff(%s, %L, %L)', p_anio, 'Profesional Ficticio', 'MAT-1'));
end $$;
-- La última copia guardada de la gestión.
create function pg_temp.copia(p_anio int, p_org text default 'ADM') returns jsonb language sql as $$
  select c.contenido from app.eeff_version v join app.eeff_contenido c on c.version_id = v.id
  where v.org_id = pg_temp.org($2) and v.gestion = $1 order by v.numero desc limit 1 $$;

select pg_temp.como('ADM');
select pg_temp.asi('2026-05-10', 1000);
select pg_temp.asi('2026-07-10', 400, true);

-- ============================================================ sin gestión anterior
select is(pg_temp.aprobar(2026), 'ok', 'aprueba la primera gestión');
select ok(not pg_temp.copia(2026) ? 'anterior', 'sin gestión anterior no hay comparativo');
update reloj set hoy = '2027-12-31';
select is(pg_temp.err('select public.cerrar_gestion(2026)'), 'ok', 'cierra 2026');

create temp table pide (m text);
insert into pide values ('P0001: Emite antes los estados financieros de 2026: van al lado de los de 2027.');
grant select on pide to authenticated;

-- ============================================================ anterior cerrada y sin emitir: no se aprueba
select pg_temp.asi('2027-05-10', 700);
select is(pg_temp.aprobar(2027), (select m from pide), 'sin emitir 2026 no se aprueba 2027');
select ok(pg_temp.copia(2027) is null, 'no queda ninguna versión');
select is((select etapa from app.gestion where org_id = pg_temp.org() and anio = 2027), 'en_revision', 'el envío a revisión sí pasó');

-- ============================================================ anterior emitida: la copia emitida
select public.emitir_eeff(2026) is not null;
select is(pg_temp.aprobar(2027), 'ok', 'aprueba con 2026 emitida');
select is(pg_temp.copia(2027) #>> '{anterior,version}', '1', 'dice de qué versión son las cifras');
select is(pg_temp.copia(2027) #> '{anterior,estados}', (select c.contenido -> 'estados' from app.eeff_version v join app.eeff_contenido c on c.version_id = v.id
  where v.org_id = pg_temp.org() and v.gestion = 2026 and v.numero = 1), 'son las emitidas, tal cual');
select is(pg_temp.copia(2027) #>> '{anterior,estados,corte}', '2026-12-31', 'al 31 de diciembre anterior');
select is((pg_temp.copia(2027) #>> '{anterior,estados,patrimonio,resultado_gestion}')::numeric, 600.00, 'con el resultado de 2026 aunque ya esté cerrada');
select is((pg_temp.copia(2027) #>> '{anterior,estados,pasivo_patrimonio}')::numeric, 600.00, 'que cuadra');
select is((pg_temp.copia(2027) #>> '{anterior,flujo,corte}'), '2026-12-31', 'con su flujo');
select is((pg_temp.copia(2027) #>> '{anterior,patrimonio,final}')::numeric, (pg_temp.copia(2027) #>> '{patrimonio,inicial}')::numeric, 'el patrimonio final de 2026 es el inicial de 2027');
select is((pg_temp.copia(2027) #>> '{estados,excedente}')::numeric, 700.00, 'la gestión corriente no cambia');
select ok(not (pg_temp.copia(2027) -> 'anterior') ? 'notas', 'sin las notas del año anterior');
select is(pg_temp.err($$select public.reabrir_gestion(2026, 'Faltaba un gasto')$$), 'P0001: La gestión siguiente ya está en revisión o cerrada: primero hay que devolverla a ajustes.',
  'con 2027 aprobada no se reabre 2026');

-- ============================================================ segunda versión de 2026 aprobada sin emitir: tampoco
select public.devolver_a_ajustes(2027, 'Se corrige 2026');
select is(pg_temp.mes(2027, 12, 'abierto'), 'ok', 'un mes para el traslado');
select is(pg_temp.err($$select public.reabrir_gestion(2026, 'Faltaba un gasto')$$), 'ok', 'reabre 2026');
select is(pg_temp.mes(2026, 12, 'abierto'), 'ok', 'y su diciembre');
select pg_temp.asi('2026-12-31', 50, true);
select is(pg_temp.aprobar(2026), 'ok', 'segunda versión de 2026');
select is(pg_temp.err('select public.cerrar_gestion(2026)'), 'ok', 'cierra sin emitirla');
select is(pg_temp.aprobar(2027), (select m from pide), 'la 1 emitida ya no es la vigente');
select public.emitir_eeff(2026) is not null;
select is(pg_temp.aprobar(2027), 'ok', 'emitida la 2, aprueba');
select is(pg_temp.copia(2027) #>> '{anterior,version}', '2', 'con la 2');
select is((pg_temp.copia(2027) #>> '{anterior,estados,patrimonio,resultado_gestion}')::numeric, 550.00, 'con el gasto que faltaba');
select is((pg_temp.copia(2027) #>> '{anterior,patrimonio,final}')::numeric, (pg_temp.copia(2027) #>> '{patrimonio,inicial}')::numeric, 'y el patrimonio sigue enlazando');

-- ============================================================ lo emitido no se mueve
update reloj set hoy = '2028-01-15';
select is(pg_temp.err('select public.cerrar_gestion(2027)'), 'ok', 'cierra 2027');
select is(pg_temp.err($$select public.reabrir_gestion(2026, 'Antes de emitir 2027')$$) like 'P0001: La gestión siguiente%', true, 'cerrada y sin emitir, 2026 tampoco se reabre');
create temp table emitido as select public.emitir_eeff(2027) as id;
grant select on emitido to authenticated;
create temp table antes as select public.eeff_emitido((select id from emitido)) as j;
select is(pg_temp.err($$select public.reabrir_gestion(2027, 'Para corregir 2026')$$), 'ok', 'reabre 2027');
select is(pg_temp.mes(2027, 12, 'abierto'), 'ok', 'un mes de 2027 para revertir el traslado');
select is(pg_temp.err($$select public.reabrir_gestion(2026, 'Otro gasto')$$), 'ok', 'y 2026');
select is(pg_temp.mes(2026, 12, 'abierto'), 'ok', 'diciembre de 2026');
select pg_temp.asi('2026-12-31', 25, true);
select is(public.eeff_emitido((select id from emitido)), (select j from antes), 'cambiar el año anterior no toca la copia emitida');
select is((select j #>> '{anterior,estados,excedente}' from antes)::numeric, 550.00, 'que lleva el comparativo');

-- ============================================================ otra organización
select pg_temp.como('OTRA');
update reloj set hoy = '2027-12-31';
select pg_temp.asi('2027-05-10', 90);
-- 2026 sin movimientos: se cierra antes, como exige la revisión, y sin emitir no traba a 2027.
select is(pg_temp.aprobar(2026), 'ok', 'la otra organización aprueba 2026, vacía');
select public.guardar_cuentas_cierre('31', '32', '33');
select is(pg_temp.err('select public.cerrar_gestion(2026)'), 'ok', 'la cierra');
select is(pg_temp.aprobar(2027), 'ok', 'y aprueba 2027');
select ok(not pg_temp.copia(2027, 'OTRA') ? 'anterior', 'los asientos de 2026 de la primera no le dan comparativo');

select * from finish();
rollback;
