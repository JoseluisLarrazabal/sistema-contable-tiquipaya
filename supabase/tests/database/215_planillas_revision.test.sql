begin;
select plan(46);

-- Correcciones de la revisión de planillas (docs/plan-planillas.md): personas, sueldos y porcentajes inventados. El «hoy» lo mueve cada paso.
create or replace function app.hoy(p_org uuid) returns date language sql stable as
  $$ select coalesce(nullif(current_setting('test.hoy', true), ''), '2027-02-28')::date $$;
create function pg_temp.dia(p date) returns void language sql as $$ select set_config('test.hoy', p::text, true) $$;

-- ============================================================ fixture
create temp table quien (rol text primary key, id uuid, org uuid);
insert into quien values
  ('ADM', 'a0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('CON', 'a0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('AUX', 'a0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('SEC', 'a0000000-0000-0000-0000-0000000000e1', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('VEN', 'a0000000-0000-0000-0000-0000000000e2', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('FIS', 'a0000000-0000-0000-0000-0000000000e3', 'aaaaaaaa-0000-0000-0000-000000000001'),
  ('ADM-B', 'b0000000-0000-0000-0000-00000000000b', 'bbbbbbbb-0000-0000-0000-000000000001');
insert into auth.users (id, email) select id, lower(rol) || '@test.local' from quien;
insert into app.org (id, nombre) values ('aaaaaaaa-0000-0000-0000-000000000001', 'Org A'), ('bbbbbbbb-0000-0000-0000-000000000001', 'Org B');
insert into app.usuario_rol (org_id, user_id, rol) select org, id, split_part(rol, '-', 1)::app.rol from quien;
create function pg_temp.como(p text) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', (select id from quien where rol = p)), true) $$;
create function pg_temp.probar(p text) returns text language plpgsql as $$
begin execute p; return 'ok'; exception when others then return sqlstate || ': ' || sqlerrm; end $$;
create function pg_temp.flush() returns void language plpgsql as $$
begin set constraints all immediate; set constraints all deferred; end $$;

select pg_temp.como('ADM');
select public.abrir_gestion(2027);
insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'v1', 'Plan 1', '2027-01-01', 'a0000000-0000-0000-0000-00000000000a');
insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
select p.org_id, p.id, m.codigo, m.nombre, m.nat::app.naturaleza_cuenta, m.clase::app.clase_cuenta, length(m.codigo) > 1, m.aux, 'BOB'
from app.plan_cuentas p cross join (values
  ('1', 'Activo', 'deudora', 'activo', false), ('11', 'Caja Bs', 'deudora', 'activo', false), ('15', 'Anticipos de sueldos', 'deudora', 'activo', true),
  ('2', 'Pasivo', 'acreedora', 'pasivo', false), ('21', 'Sueldos por pagar', 'acreedora', 'pasivo', true), ('22', 'Retenciones por pagar', 'acreedora', 'pasivo', false), ('23', 'Beneficios por pagar', 'acreedora', 'pasivo', true),
  ('3', 'Patrimonio', 'acreedora', 'patrimonio', false), ('31', 'Apertura', 'acreedora', 'patrimonio', false),
  ('4', 'Ingresos', 'acreedora', 'ingreso', false), ('41', 'Ingresos varios', 'acreedora', 'ingreso', false),
  ('5', 'Gastos', 'deudora', 'gasto', false), ('51', 'Sueldos', 'deudora', 'gasto', false), ('52', 'Bonos', 'deudora', 'gasto', false), ('53', 'Aguinaldos', 'deudora', 'gasto', false), ('54', 'Indemnizaciones', 'deudora', 'gasto', false), ('55', 'Desahucios', 'deudora', 'gasto', false), ('56', 'Vacaciones', 'deudora', 'gasto', false), ('57', 'Otros pagos', 'deudora', 'gasto', false)) m (codigo, nombre, nat, clase, aux)
order by length(m.codigo), m.codigo;
insert into app.centro_costo (org_id, codigo, nombre, vigente_desde) values ('aaaaaaaa-0000-0000-0000-000000000001', 'ADMIN', 'Administración', '2027-01-01');
select public.configurar_serie(s, s, 0) from unnest(array['AH', 'EG', 'MV', 'RC', 'TR', 'CXC', 'CXP']) s;
select public.guardar_caja('ING', 'Caja Bs', 'ingresos', 'BOB', '11');
select public.marcar_cuenta_deuda('15', 'cobrar');
select public.marcar_cuenta_deuda('21', 'pagar');
select public.marcar_cuenta_deuda('23', 'pagar');
select public.guardar_concepto('DEUDAS', 'Pago de deuda', 'egreso', 'EG', null, true, true, true, '{CON}');
select public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
select public.guardar_regla('DEUDAS', 'salida', null, '2027-01-01', '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"}]');

select public.guardar_concepto('LIBRE', 'Ingreso libre', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON}');
select public.guardar_regla('LIBRE', 'entrada', null, '2027-01-01', '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total"}]');
select app.contabilizar_operacion(app.registrar_operacion('{"idempotency_key":"fondo","sentido":"entrada","caja":"ING","lineas":[{"concepto":"LIBRE","cantidad":1,"importe":9000}]}', false));

insert into app.persona (id, org_id, codigo, nombre, documento, tipo)
select ('c0000000-0000-0000-0000-00000000000' || n)::uuid, 'aaaaaaaa-0000-0000-0000-000000000001', 'T' || n, x || ' Prueba', '100' || n, 'natural'
from unnest(array['Ana', 'Caro', 'Dora', 'Elio', 'Gabo', 'Dani', 'Tramo']) with ordinality u (x, n);
create temp table r (k text primary key, v text);
grant select on r to authenticated;
grant execute on all functions in schema pg_temp to authenticated;
create function pg_temp.id(p text) returns uuid language sql as $$ select v::uuid from r where k = p $$;
create function pg_temp.ver(p text) returns jsonb language sql as $$ select public.planilla_ver(pg_temp.id(p)) $$;
create function pg_temp.fila(p text, q text) returns jsonb language sql as $$
  select x from jsonb_array_elements(pg_temp.ver(p) -> 'lineas') x where x -> 'resultado' ->> 'nombre' = q || ' Prueba' $$;
create function pg_temp.aprobar(p text, p_huella text default null) returns text language sql as $$
  select pg_temp.probar(format('select public.aprobar_planilla(%L, %L)', pg_temp.id(p), coalesce(p_huella, pg_temp.ver(p) ->> 'huella'))) $$;
create function pg_temp.abrir(p text, p_mes date, p_clase text default 'mensual') returns void language sql as $$
  insert into r values (p, public.abrir_planilla(p_mes, p_clase)::text) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.linea(p text, p_t text, p_dias int, p_nov text) returns text language sql as $$
  select pg_temp.probar(format('select public.guardar_planilla_linea(%L, %L, %L, %L)', pg_temp.id(p), pg_temp.id(p_t), p_dias, p_nov)) $$;
-- Lo que el cierre de un mes dice de planillas.
create function pg_temp.mes_dice(p date) returns text language sql as $$
  select array_to_string(array(select jsonb_array_elements_text(x -> 'planillas')), ' ') from jsonb_array_elements(public.periodos_cierre(2027) -> 'periodos') x where (x ->> 'fecha_inicio')::date = p $$;
create function pg_temp.anio_dice() returns text language sql security definer as $$
  select array_to_string(app.gestion_faltas('aaaaaaaa-0000-0000-0000-000000000001', 2027), ' ') $$;

select pg_temp.dia('2027-03-10');
select pg_temp.como('CON');
select is(pg_temp.mes_dice('2027-01-01'), '', 'sin trabajadores registrados el cierre no dice nada de planillas');

select public.guardar_planilla_concepto('APORTE', 'Aporte inventado', 'descuento', 'porcentaje', true, true),
       public.guardar_planilla_concepto('BONO', 'Bono', 'ingreso', 'fijo', true, true),
       public.guardar_planilla_concepto('MULTA', 'Multa', 'descuento', 'fijo', true, true);
select public.guardar_parametro_laboral(c, '2027-01-01', v) from (values ('APORTE', 10), ('AGUINALDO_DIAS', 90), ('INDEMNIZACION_DIAS', 90), ('DESAHUCIO_MESES', 3)) z (c, v);
select public.guardar_planilla_cuenta('liquido', '21', null), public.guardar_planilla_cuenta('haber', '51', 'ADMIN'), public.guardar_planilla_cuenta('c:BONO', '52', 'ADMIN'),
       public.guardar_planilla_cuenta('c:APORTE', '22', null), public.guardar_planilla_cuenta('c:MULTA', '41', 'ADMIN'), public.guardar_planilla_cuenta('beneficios', '23', null),
       public.guardar_planilla_cuenta('aguinaldo', '53', 'ADMIN'), public.guardar_planilla_cuenta('indemnizacion', '54', 'ADMIN');

insert into r select k, public.registrar_trabajador(('c0000000-0000-0000-0000-00000000000' || n)::uuid, f, 'Cargo', h)::text
from (values ('ana', 1, date '2024-01-01', 3000), ('caro', 2, date '2026-05-01', 3100), ('dora', 3, date '2027-02-10', 3100),
             ('elio', 4, date '2026-05-01', 3100), ('gabo', 5, date '2026-05-01', 3100)) x (k, n, f, h);
select public.guardar_trabajador_contrato(pg_temp.id(k), d, 'Cargo', 3700) from (values ('caro', date '2027-02-16'), ('dora', date '2027-02-16'), ('elio', date '2027-02-16'), ('gabo', date '2027-01-16')) x (k, d);
select public.guardar_trabajador_fechas(pg_temp.id('elio'), null, '2027-02-20');

-- ============================================================ cierre: lo que falta
select is(pg_temp.mes_dice('2027-01-01'), 'Falta aprobar la planilla de sueldos de enero de 2027.', 'un mes con trabajadores y sin planilla se avisa al cerrarlo');
select pg_temp.abrir('ene', '2027-01-01');
select is(pg_temp.mes_dice('2027-01-01'), 'Falta aprobar la planilla de sueldos de enero de 2027 (en borrador).', 'en borrador también');
select is(pg_temp.mes_dice('2027-04-01'), '', 'un mes que no empezó no');

-- ============================================================ haber que cambia a mitad de mes
select is(pg_temp.fila('ene', 'Gabo') -> 'resultado' ->> 'haber', '3400.00', 'mes de 31 días: 15 días a 3.100 y 15 a 3.700');
select pg_temp.abrir('feb', '2027-02-01');
select is((select jsonb_build_array(x -> 'haber', x -> 'ganado', x -> 'descuentos', x -> 'liquido', x -> 'dias') from (select pg_temp.fila('feb', 'Caro') -> 'resultado') y (x)),
  '[3400.00, 3400.00, 340.00, 3060.00, 30]'::jsonb, 'febrero: 3.100 y desde el 16 3.700 son 3.400; el porcentaje sale de eso');
select is(pg_temp.fila('feb', 'Caro') -> 'resultado' -> 'tramos' -> 1 ->> 'dias', '15', 'y guarda los tramos para la boleta');
select is(pg_temp.fila('feb', 'Caro') ->> 'aviso', null, 'ya no dice que se usa el último haber');
select is(pg_temp.fila('feb', 'Dora') -> 'resultado' ->> 'haber', '2470.00', 'entró el 10: 6 días a 3.100 y 15 a 3.700');
select is(pg_temp.fila('feb', 'Elio') -> 'resultado' ->> 'haber', '2166.67', 'se retiró el 20: 15 días a 3.100 y 5 a 3.700, redondeado una vez');
select is(pg_temp.fila('feb', 'Ana') -> 'resultado' -> 'tramos', null, 'sin cambio no hay tramos');
select is(pg_temp.linea('feb', 'caro', 29, '[]'), 'ok', 'días a mano en un mes con cambio');
select matches(pg_temp.fila('feb', 'Caro') ->> 'error', 'días se escribieron a mano', 'no se adivina con cuál haber');
select matches(pg_temp.aprobar('feb'), 'Caro Prueba: Su haber cambió', 'y no se aprueba');
select is(pg_temp.linea('feb', 'caro', null, '[]'), 'ok', 'se quitan los días');

-- ============================================================ descuentos: sin deuda elegida, y deuda posterior al asiento
select is(pg_temp.linea('feb', 'ana', null, '[{"concepto":"MULTA","importe":50}]'), 'ok', 'un descuento suelto');
select is(pg_temp.fila('feb', 'Ana') ->> 'aviso', null, 'sin deudas no se avisa nada');
insert into r select 'antic', public.crear_obligacion_sin_efectivo('antic', '{"tipo":"cobrar","persona_id":"c0000000-0000-0000-0000-000000000001","cuenta":"15","contrapartida":{"cuenta":"31"},"moneda":"BOB","importe":400,"fecha":"2027-03-05","descripcion":"Anticipo"}') ->> 'obligacion_id';
select matches(pg_temp.fila('feb', 'Ana') ->> 'aviso', 'sin deuda elegida', 'con una deuda con saldo, se avisa en la fila');
select is(pg_temp.linea('feb', 'ana', null, format('[{"concepto":"MULTA","importe":50,"obligacion_id":"%s"}]', (select v from r where k = 'antic'))), 'ok', 'se elige la deuda');
select matches(pg_temp.fila('feb', 'Ana') ->> 'error', 'es posterior al 28/02/2027', 'una deuda posterior al fin de mes se ve en la fila, no recién al aprobar');
select is(pg_temp.fila('feb', 'Ana') ->> 'aviso', null, 'y ya no hay aviso de deuda sin elegir');

-- ============================================================ aprobar lo que se vio, no solo el total
select is(pg_temp.linea('feb', 'ana', null, '[{"concepto":"BONO","importe":500}]'), 'ok', 'bono a Ana');
insert into r select 'visto', pg_temp.ver('feb') ->> 'huella';
select is(pg_temp.linea('feb', 'ana', null, '[]') || pg_temp.linea('feb', 'caro', null, '[{"concepto":"BONO","importe":500}]'), 'okok', 'otra persona pasa el bono a Caro');
select matches(pg_temp.aprobar('feb', (select v from r where k = 'visto')), 'El cálculo cambió', 'mismo total y otro reparto: no se aprueba');
select is(pg_temp.linea('feb', 'caro', null, '[]'), 'ok', 'se quita');
select is(pg_temp.aprobar('ene') || pg_temp.aprobar('feb'), 'okok', 'se aprueban enero y febrero');
select is(pg_temp.mes_dice('2027-02-01'), '', 'aprobada, el cierre ya no avisa');
select is(pg_temp.ver('feb') ->> 'faltan', null, 'no falta nadie');
insert into r select 'dani', public.registrar_trabajador('c0000000-0000-0000-0000-000000000006', '2027-02-05', 'Cargo', 2700)::text;
select is(pg_temp.ver('feb') ->> 'faltan', 'Dani Prueba', 'quien se registra después se ve en la planilla aprobada');

-- ============================================================ finiquito: planilla del mes del retiro y promedio
select pg_temp.dia('2027-05-25');
select pg_temp.abrir('mar', '2027-03-01');
select pg_temp.abrir('abr', '2027-04-01');
select is(pg_temp.aprobar('mar') || pg_temp.aprobar('abr'), 'okok', 'marzo y abril');
select is(pg_temp.ver('abr') ->> 'en_promedio', null, 'sin finiquito, el mes no está en ningún promedio');
select public.guardar_trabajador_fechas(pg_temp.id('caro'), null, '2027-05-20');
insert into r select 'fin', public.abrir_finiquito(pg_temp.id('caro'))::text;
select public.guardar_finiquito(pg_temp.id('fin'), '{"motivo":"Renuncia","forzoso":false}');
create function pg_temp.fin() returns jsonb language sql as $$ select public.finiquito_ver(pg_temp.id('fin')) $$;
select matches(pg_temp.fin() ->> 'aviso', 'No hay planilla aprobada de mayo de 2027 con esta persona', 'avisa que el sueldo de mayo no está pagado');
select is(pg_temp.fin() -> 'resultado' ->> 'promedio', '3600.00', 'el promedio usa lo ganado por tramos: (3.400 + 3.700 + 3.700) ÷ 3');
select is(pg_temp.mes_dice('2027-05-01'), 'Falta aprobar la planilla de sueldos de mayo de 2027. Finiquitos en borrador: Caro Prueba.', 'el finiquito en borrador se ve al cerrar el mes del retiro');
select matches(pg_temp.probar(format('select public.aprobar_finiquito(%L, %L, %L)', pg_temp.id('fin'), 'x', '2027-05-20')), 'El cálculo cambió', 'el finiquito también compara lo que se vio');
select is(pg_temp.probar(format('select public.aprobar_finiquito(%L, %L, %L)', pg_temp.id('fin'), pg_temp.fin() ->> 'huella', '2027-05-20')), 'ok', 'se aprueba');
select is(pg_temp.ver('abr') ->> 'en_promedio', 'Caro Prueba', 'abril dice en qué finiquito entró');
select is(pg_temp.probar(format('select public.anular_planilla(%L, %L)', pg_temp.id('abr'), 'mal')), 'ok', 'se puede anular igual');
select is(pg_temp.ver('abr') ->> 'en_promedio', 'Caro Prueba', 'y sigue avisando');

-- ============================================================ la gestión
select pg_temp.dia('2028-01-05');
select pg_temp.abrir('dic', '2027-12-01');
select matches(pg_temp.anio_dice(), 'sueldos de abril de 2027, mayo de 2027, .*diciembre de 2027 \(en borrador\)\.', 'la gestión lista los meses sin planilla aprobada');
select matches(pg_temp.anio_dice(), 'Falta aprobar la planilla de aguinaldos de 2027\.', 'y el aguinaldo');
select pg_temp.abrir('agui', '2027-12-01', 'aguinaldo');
select is(pg_temp.linea('agui', 'ana', null, '[]') like 'P0001%', true, 'el aguinaldo no lleva ingresos');
select public.guardar_aguinaldo_linea(pg_temp.id('agui'), pg_temp.id(k), null, 3000, 'Planillas') from unnest(array['ana', 'dora', 'gabo', 'dani']) k;
select is(pg_temp.aprobar('agui'), 'ok', 'aguinaldo aprobado');
select doesnt_match(pg_temp.anio_dice(), 'aguinaldos', 'ya no falta');
select public.anular_planilla(pg_temp.id('agui'), 'mal');
select public.guardar_parametro_laboral('AGUINALDO_DIAS', '2027-12-31', 361);
select doesnt_match(pg_temp.anio_dice(), 'aguinaldos', 'si a nadie le corresponde, no se pide una planilla vacía');

-- ============================================================ los tramos suman los días del mes, siempre
insert into app.trabajador (id, org_id, persona_id, fecha_ingreso) values ('d0000000-0000-0000-0000-000000000007', 'aaaaaaaa-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000007', '2026-01-01');
insert into app.trabajador_contrato (org_id, trabajador_id, desde, haber_basico) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000007', '2026-01-01', 1000),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000007', '2026-02-01', 2000);
create function pg_temp.descuadres() returns int language plpgsql as $$
declare
  v_m date; v_fin date; v_c date; v_i date; v_r date; v_n int := 0;
begin
  foreach v_m in array array['2027-01-01', '2027-02-01', '2027-04-01', '2028-02-01']::date[] loop
    v_fin := (v_m + interval '1 month - 1 day')::date;
    for v_c in select generate_series(v_m + 1, v_fin::timestamp, interval '1 day')::date loop
      update app.trabajador_contrato set desde = v_c where trabajador_id = 'd0000000-0000-0000-0000-000000000007' and haber_basico = 2000;
      foreach v_i in array array[v_m, v_m + 9, v_fin] loop
        foreach v_r in array array[null, v_m + 19, v_fin - 1, v_fin] loop
          continue when v_r < v_i;
          if (select coalesce(sum((x ->> 'dias')::int), 0) from jsonb_array_elements(app.planilla_tramos('aaaaaaaa-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000007', v_m, v_i, v_r)) x)
             <> app.planilla_dias(v_m, v_i, v_r) then
            v_n := v_n + 1;
          end if;
        end loop;
      end loop;
    end loop;
  end loop;
  return v_n;
end $$;
select is(pg_temp.descuadres(), 0, 'con febrero, meses de 31, ingreso y retiro en el mismo mes');

select * from finish();
rollback;
