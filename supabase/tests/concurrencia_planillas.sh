#!/usr/bin/env bash
# PLA-02 a PLA-04: planillas y finiquito bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos «abrir» del mismo mes: una sola planilla
#  (b) aprobar lo que se vio mientras otro puesto cambia la planilla: espera y se rechaza
#  (c) dos «aprobar»: pasa uno, el otro recibe «ya está aprobada»; un solo asiento y el anticipo descontado una vez
#  (d) pagar un sueldo contra anular la planilla, en los dos órdenes, y dos pagos del mismo sueldo
#  (e) aprobar contra el cierre del mes, en los dos órdenes
#  (f) dos «aprobar» del mismo finiquito: un solo asiento y una sola deuda
#  (g) doble envío del alta de un trabajador nuevo: una persona y un trabajador
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=eeeeeeee-0000-0000-0000-0000000000f1
ADM=eeeeeeee-0000-0000-0000-0000000000f2
CON=eeeeeeee-0000-0000-0000-0000000000f3
PA=eeeeeeee-0000-0000-0000-0000000000f4
PB=eeeeeeee-0000-0000-0000-0000000000f5
P0=eeeeeeee-0000-0000-0000-0000000000f6
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
# El sistema empieza en 2027: el «hoy» de esta organización se fija mientras dura el guion y se restaura al salir.
HOY_ORIGINAL=$(q -c "select pg_get_functiondef('app.hoy(uuid)'::regprocedure)")
limpiar() {
  local t inm="obligacion obligacion_movimiento asiento asiento_linea operacion operacion_detalle operacion_linea operacion_retencion"
  local nb="persona trabajador trabajador_contrato planilla planilla_linea planilla_cuenta planilla_concepto parametro_laboral finiquito"
  q -c "begin;
    $(for t in $inm; do echo "alter table app.$t disable trigger inmutable;"; done)
    $(for t in $nb; do echo "alter table app.$t disable trigger no_borrar;"; done)
    $(for t in planilla_linea finiquito planilla obligacion_movimiento obligacion_cuota asiento_linea asiento obligacion operacion_motivo operacion_detalle operacion_retencion operacion_linea operacion \
               cuenta_deuda planilla_cuenta parametro_laboral planilla_concepto trabajador_contrato trabajador persona regla_linea regla_contable concepto caja centro_costo; do echo "delete from app.$t where org_id = '$ORG';"; done)
    $(for t in $inm; do echo "alter table app.$t enable always trigger inmutable;"; done)
    $(for t in $nb; do echo "alter table app.$t enable trigger no_borrar;"; done)
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    $(for t in cuenta plan_cuentas serie_anio serie parametro_gestion periodo gestion usuario_rol; do echo "delete from app.$t where org_id = '$ORG';"; done)
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$CON'); commit;" >/dev/null 2>"$OUT/limpiar.err" || cat "$OUT/limpiar.err"
}
cleanup() { limpiar; q -c "$HOY_ORIGINAL" >/dev/null || true; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar

ok() { echo "OK: $1"; }
fallo() { echo "FALLO: $1"; FALLOS=$((FALLOS + 1)); }
comprobar() { if [ "$2" = "$3" ]; then ok "$1"; else fallo "$1 (esperado '$2', obtenido '$3')"; fi; }
contiene() { grep -q "$2" "$OUT/$1.err" && ok "$3" || fallo "$3 (mensaje: $(cat "$OUT/$1.err"))"; }
sesion() {
  ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "$2" >"$OUT/$1.out" 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res" ) &
}
esperar_sleep() {
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and datname = current_database()")" -gt 0 ] && return 0
    sleep 0.1
  done
  fallo "ninguna sesión llegó a su pausa"
}
# Órdenes de CON (RPC reales, una transacción por llamada). La pausa va dentro de la transacción: retiene los candados hasta el COMMIT.
sql_con() { echo "begin; set local role authenticated; $(jwt $CON) $1 select pg_sleep(${2:-0}); commit;"; }
# dos <nombre> <orden 1> <orden 2>: la primera se queda con sus candados 2 segundos y la segunda llega mientras tanto.
dos() {
  sesion "$1-1" "$(sql_con "$2" 2)"; esperar_sleep
  sesion "$1-2" "$(sql_con "$3")"
  wait
}
res() { echo "$(cat "$OUT/$1-1.res") $(cat "$OUT/$1-2.res")"; }
con() { q -c "begin; set local role authenticated; $(jwt $CON) $1 commit;" | tail -1; }

# ---------------------------------------------------------------- fixture
q -c "create or replace function app.hoy(p_org uuid) returns date language sql stable security definer set search_path = '' as
  \$\$ select case when p_org = '$ORG' then date '2027-03-10' else (now() at time zone o.zona_horaria)::date end from app.org o where o.id = p_org \$\$" >/dev/null
q -c "insert into auth.users (id, email) values ('$ADM','pla-adm@test.local'), ('$CON','pla-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia planillas');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2027-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, length(c.codigo) > 1, c.aux, 'BOB' from (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',false), ('15','Anticipos','deudora','activo',true),
          ('2','Pasivo','acreedora','pasivo',false), ('21','Sueldos por pagar','acreedora','pasivo',true), ('23','Beneficios por pagar','acreedora','pasivo',true),
          ('3','Patrimonio','acreedora','patrimonio',false), ('31','Apertura','acreedora','patrimonio',false), ('4','Ingresos','acreedora','ingreso',false), ('41','Ingresos varios','acreedora','ingreso',false),
          ('5','Gastos','deudora','gasto',false), ('51','Sueldos','deudora','gasto',false), ('54','Indemnizaciones','deudora','gasto',false)
        ) c (codigo, nombre, nat, clase, aux) order by length(c.codigo), c.codigo;
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$PA','$ORG','T1','Ana Concurrente','natural'), ('$PB','$ORG','T2','Beto Concurrente','natural');
      $(jwt $ADM)
      select public.abrir_gestion(2027);
      select public.guardar_centro_costo('ADM','Administración','2027-01-01');
      select public.configurar_serie(s, s, 0) from unnest(array['MV','EG','CXC','CXP']) s;
      select public.guardar_caja('ING','Caja','ingresos','BOB','11');
      select public.marcar_cuenta_deuda('15','cobrar'); select public.marcar_cuenta_deuda('21','pagar'); select public.marcar_cuenta_deuda('23','pagar');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','MV',null,false,true,true,'{ADM,CON}');
      select public.guardar_concepto('DEUDAS','Pago de deuda','egreso','EG',null,true,true,true,'{CON}');
      select public.fijar_uso_concepto('deuda_salida','DEUDAS');
      select public.guardar_regla('LIBRE','entrada',null,'2027-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('DEUDAS','salida',null,'2027-01-01','[{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"importe\":\"obligacion\"}]');" >/dev/null
q -c "begin; $(jwt $ADM) select app.contabilizar_operacion(app.registrar_operacion('{\"idempotency_key\":\"pla-fondo\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"lineas\":[{\"concepto\":\"LIBRE\",\"cantidad\":1,\"importe\":20000}]}', false)); commit;" >/dev/null
con "select public.guardar_planilla_concepto('ANTIC','Anticipo','descuento','fijo',true,true);
  select public.guardar_planilla_cuenta('liquido','21',null), public.guardar_planilla_cuenta('haber','51','ADM'), public.guardar_planilla_cuenta('indemnizacion','54','ADM'), public.guardar_planilla_cuenta('beneficios','23',null);
  select public.guardar_parametro_laboral(c,'2027-01-01',v) from (values ('AGUINALDO_DIAS',90),('INDEMNIZACION_DIAS',90),('DESAHUCIO_MESES',3)) z(c,v);" >/dev/null
TA=$(con "select public.registrar_trabajador('$PA','2023-05-01','Secretaría',3000);")
TB=$(con "select public.registrar_trabajador('$PB','2023-05-01','Portería',2500);")
ANT=$(con "select public.crear_obligacion_sin_efectivo('pla-antic', '{\"tipo\":\"cobrar\",\"persona_id\":\"$PA\",\"cuenta\":\"15\",\"contrapartida\":{\"cuenta\":\"31\"},\"moneda\":\"BOB\",\"importe\":400,\"fecha\":\"2027-01-20\",\"descripcion\":\"Anticipo\"}') ->> 'obligacion_id';")

huella() { con "select public.planilla_ver('$1') ->> 'huella';"; }
linea() { echo "select public.guardar_planilla_linea('$1','$TA',null,'[{\"concepto\":\"ANTIC\",\"importe\":$2,\"obligacion_id\":\"$ANT\"}]');"; }
aprobar() { echo "select public.aprobar_planilla('$1','$2');"; }
sueldo_beto() { q -c "select obligacion_id from app.planilla_linea where planilla_id = '$1' and trabajador_id = '$TB'"; }
pago() { echo "select public.cobrar_pagar_obligacion('$1', jsonb_build_object('obligacion_id','$2','caja','ING','importe',2500));"; }
anular() { echo "select public.anular_planilla('$1','prueba de concurrencia');"; }
saldo() { q -c "select s.bs from app.obligacion_saldo('$ORG', '$1') s"; }

# ---------------------------------------------------------------- (a) abrir
dos a "select public.abrir_planilla('2027-01-01');" "select public.abrir_planilla('2027-01-01');"
comprobar "(a) pasan los dos" "ok ok" "$(res a)"
comprobar "(a) hay una sola planilla" 1 "$(q -c "select count(*) from app.planilla where org_id = '$ORG'")"
P=$(q -c "select id from app.planilla where org_id = '$ORG'")

# ---------------------------------------------------------------- (b) cambiar mientras se aprueba
VISTA=$(huella "$P")
dos b "$(linea "$P" 400)" "$(aprobar "$P" "$VISTA")"
comprobar "(b) se guarda el cambio y no se aprueba lo visto antes" "ok fail" "$(res b)"
contiene b-2 'El cálculo cambió' "(b) con «el cálculo cambió»"

# ---------------------------------------------------------------- (c) dos «aprobar»
VISTA=$(huella "$P")
dos c "$(aprobar "$P" "$VISTA")" "$(aprobar "$P" "$VISTA")"
comprobar "(c) pasa uno" "ok fail" "$(res c)"
contiene c-2 'ya está aprobada' "(c) el otro recibe «ya está aprobada»"
comprobar "(c) un solo asiento" 1 "$(q -c "select count(*) from app.asiento where org_id = '$ORG' and glosa like 'Planilla%'")"
comprobar "(c) el anticipo se descontó una vez" "0.00" "$(saldo "$ANT")"

# ---------------------------------------------------------------- (d) pagar contra anular
S=$(sueldo_beto "$P")
dos d "$(pago pla-p1 "$S")" "$(anular "$P")"
comprobar "(d1) el pago pasa y la planilla no se anula" "ok fail" "$(res d)"
contiene d-2 'Ya hay pagos' "(d1) con «ya hay pagos»"
REC=$(q -c "select id from app.operacion where org_id = '$ORG' and idempotency_key = 'pago:pla-p1'")
con "select public.anular_recibos(array['$REC']::uuid[], 'para anular la planilla');" >/dev/null
dos f "$(pago pla-p4 "$S")" "$(pago pla-p5 "$S")"
comprobar "(d2) dos pagos a la vez: pasa uno" "ok fail" "$(res f)"
REC=$(q -c "select id from app.operacion where org_id = '$ORG' and idempotency_key = 'pago:pla-p4'")
con "select public.anular_recibos(array['$REC']::uuid[], 'para anular la planilla');" >/dev/null
dos g "$(anular "$P")" "$(pago pla-p6 "$S")"
comprobar "(d3) la anulación pasa y el pago se rechaza" "ok fail" "$(res g)"
comprobar "(d3) no quedan sueldos por pagar ni pagados" "0.00" "$(saldo "$S")"
comprobar "(d3) el anticipo vuelve entero" "400.00" "$(saldo "$ANT")"

# ---------------------------------------------------------------- (e) aprobar contra el cierre del mes
P=$(con "select public.abrir_planilla('2027-01-01');")
PER=$(q -c "select id from app.periodo where org_id = '$ORG' and fecha_inicio = '2027-01-01'")
dos h "$(aprobar "$P" "$(huella "$P")")" "select public.cambiar_estado_periodo('$PER','en_revision');"
comprobar "(e1) el cierre espera a la aprobación y pasan los dos" "ok ok" "$(res h)"
P=$(con "select public.abrir_planilla('2027-02-01');")
PER=$(q -c "select id from app.periodo where org_id = '$ORG' and fecha_inicio = '2027-02-01'")
dos i "select public.cambiar_estado_periodo('$PER','en_revision');" "$(aprobar "$P" "$(huella "$P")")"
comprobar "(e2) con el mes ya en revisión no se aprueba" "ok fail" "$(res i)"
comprobar "(e2) la planilla sigue en borrador" borrador "$(q -c "select estado from app.planilla where id = '$P'")"

# ---------------------------------------------------------------- (f) dos «aprobar» del mismo finiquito
con "select public.guardar_trabajador_fechas('$TB', null, '2027-03-05');" >/dev/null
F=$(con "select public.abrir_finiquito('$TB');")
con "select public.guardar_finiquito('$F', '{\"motivo\":\"Renuncia\",\"forzoso\":false,\"promedio\":2500,\"promedio_motivo\":\"Contrato\"}');" >/dev/null
VISTA=$(con "select public.finiquito_ver('$F') ->> 'huella';")
dos j "select public.aprobar_finiquito('$F','$VISTA','2027-03-05');" "select public.aprobar_finiquito('$F','$VISTA','2027-03-05');"
comprobar "(f) pasa uno" "ok fail" "$(res j)"
contiene j-2 'ya está aprobado' "(f) el otro recibe «ya está aprobado»"
comprobar "(f) un asiento y una deuda" "1/1" "$(q -c "select (select count(*) from app.asiento where org_id = '$ORG' and glosa like 'Finiquito%') || '/' || (select count(*) from app.obligacion where org_id = '$ORG' and descripcion like 'Finiquito%')")"

# ---------------------------------------------------------------- (g) doble envío del alta de un trabajador nuevo
ALTA="select public.registrar_trabajador_nuevo('Nuevo Inventado', '5550001', null, '2027-03-01', 'Portería', 3000);"
dos k "$ALTA" "$ALTA"
comprobar "(g) responden los dos" "ok ok" "$(res k)"
grep -q '"existe"' "$OUT/k-2.out" && ok "(g) el segundo recibe que el C.I. ya existe" || fallo "(g) el segundo (respuesta: $(cat "$OUT/k-2.out"))"
comprobar "(g) una persona y un trabajador" "1/1" "$(q -c "select count(distinct p.id) || '/' || count(t.id) from app.persona p left join app.trabajador t on t.org_id = p.org_id and t.persona_id = p.id where p.org_id = '$ORG' and p.documento = '5550001'")"

grep -l 'deadlock' "$OUT"/*.err >/dev/null 2>&1 && fallo "hubo deadlock" || ok "sin deadlock"
if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: planillas bajo concurrencia"
