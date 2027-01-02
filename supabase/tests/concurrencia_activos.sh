#!/usr/bin/env bash
# ACT-02/03: depreciación y baja de activos fijos bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos personas registran la misma depreciación: pasa una
#  (b) anular el recibo de la venta mientras se da de baja el activo con él: espera y se rechaza
#  (c) dar de baja con un recibo mientras se anula: espera y se rechaza
#  (d) dos personas deterioran el mismo activo con el mismo valor en pantalla: pasa una
#  (e) la misma compra enviada dos veces a la vez: un solo activo y un solo egreso
#  (f) anular una compra mientras se registra otra: espera y pasan las dos
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=acacacac-0000-0000-0000-0000000000d1
ADM=acacacac-0000-0000-0000-0000000000d2
CON=acacacac-0000-0000-0000-0000000000d4
P0=acacacac-0000-0000-0000-0000000000d5
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  local T="asiento_linea asiento operacion_detalle operacion_linea operacion" B="depreciacion_linea depreciacion activo_movimiento activo_fijo"
  q -c "begin;
    $(for t in $T; do echo "alter table app.$t disable trigger inmutable;"; done)
    delete from app.asiento_linea where org_id = '$ORG';
    $(for t in $B; do echo "alter table app.$t disable trigger no_borrar; delete from app.$t where org_id = '$ORG'; alter table app.$t enable trigger no_borrar;"; done)
    delete from app.activo_categoria where org_id = '$ORG'; delete from app.ajuste_cierre where org_id = '$ORG'; -- en enero, el mes pasado es de la gestión anterior y deja ajustes
    delete from app.asiento where org_id = '$ORG'; delete from app.operacion_motivo where org_id = '$ORG';
    delete from app.operacion_detalle where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    $(for t in $T; do echo "alter table app.$t enable always trigger inmutable;"; done)
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG';
    delete from app.caja where org_id = '$ORG'; delete from app.centro_costo where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$CON'); commit;" >/dev/null 2>"$OUT/limpiar.err" \
    || { echo "no se pudo limpiar:"; cat "$OUT/limpiar.err"; exit 1; }
}
cleanup() { limpiar || true; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar

ok() { echo "OK: $1"; }
fallo() { echo "FALLO: $1"; FALLOS=$((FALLOS + 1)); }
comprobar() { if [ "$2" = "$3" ]; then ok "$1"; else fallo "$1 (esperado '$2', obtenido '$3')"; fi; }
sesion() {
  ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "$2" >"$OUT/$1.out" 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res" ) &
}
esperar_sleep() {
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  fallo "la sesión con '$1' no llegó a su pausa"
}
esperar_bloqueo() {
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where wait_event_type = 'Lock' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  return 1
}
res() { echo "$(cat "$OUT/${1}1.res") $(cat "$OUT/${1}2.res")"; }
# como <usuario> <select> <pausa>: la pausa va dentro de la transacción y retiene los candados hasta el COMMIT.
como() { echo "begin; set local role authenticated; $(jwt $1) select $2; select pg_sleep(${3:-0}); commit;"; }

# ---------------------------------------------------------------- fixture: dos equipos comprados el mes pasado y dos cobros en la cuenta de ganancia
q -c "insert into auth.users (id, email) values ('$ADM','ca-adm@test.local'), ('$CON','ca-con@test.local');
      insert into app.org (id, nombre, created_at) values ('$ORG','Concurrencia activos', '2020-01-01');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false from (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true), ('12','Equipos','deudora','activo',true), ('13','Dep. acumulada','acreedora','activo',true), ('14','Deterioro acumulado','acreedora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Aportes','acreedora','ingreso',true),
          ('5','Gastos','deudora','gasto',false), ('51','Depreciación','deudora','gasto',true), ('52','Pérdida','deudora','gasto',true), ('53','Deterioro','deudora','gasto',true)) c (codigo, nombre, nat, clase, imp);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(extract(year from now())::int - 1, extract(year from now())::int + 1) y;
      select public.configurar_serie(s,s,0) from unnest(array['RC']) s;
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','11');
      select public.guardar_centro_costo('ADM','ADM','2020-01-01');
      select public.guardar_concepto('APORTE','Aporte','ingreso_libre','RC',null,false,true,true,'{CON}');
      select public.guardar_regla_simple('APORTE','41',false,true,null,'2020-01-01');
      select public.guardar_cuentas_activos('41','52','53','14');
      select public.guardar_activo_categoria('{\"codigo\":\"EQ\",\"nombre\":\"Equipos\",\"deprecia\":true,\"vida_util_anios\":4,\"cuenta_activo\":\"12\",\"cuenta_gasto\":\"51\",\"cuenta_acumulada\":\"13\",\"fondo\":\"ADM\"}');" >/dev/null
MES=$(q -c "select date_trunc('month', app.hoy('$ORG'))::date - 1") # último día del mes pasado
HOY=$(q -c "select app.hoy('$ORG')")
activo() { q -c "$(jwt $CON) select public.guardar_activo(null, '{\"categoria\":\"EQ\",\"nombre\":\"$1\",\"fecha_compra\":\"$MES\",\"costo\":4800,\"asiento_numero\":\"$COMPRA\",\"asiento_anio\":\"${MES:0:4}\"}')" | tail -1; }
cobro() { q -c "$(jwt $CON) select public.registrar_ingreso('$1', '{\"concepto\":\"APORTE\",\"importe\":$2,\"fondo\":\"ADM\",\"pagador\":\"$1\"}') ->> 'operacion_id'" | tail -1; }
baja() { echo "public.dar_baja_activo('$1', '{\"fecha\":\"$HOY\",\"motivo\":\"$3\",\"recibo\":\"$2\"}')"; }
q -c "$(jwt $CON) select app.crear_asiento('$MES', 'ingreso', 'Compra de los dos', '[{\"cuenta\":\"12\",\"debe\":9600},{\"cuenta\":\"14\",\"haber\":9600}]')" >/dev/null # sin su compra en los libros no se dan de baja
COMPRA=$(q -c "select numero from app.asiento where org_id='$ORG' and glosa='Compra de los dos'")
A1=$(activo uno); A2=$(activo dos); R1=$(cobro ca-r1 100); R2=$(cobro ca-r2 120)

# ---------------------------------------------------------------- (a) dos depreciaciones del mismo mes
sesion a1 "$(como $CON "public.registrar_depreciacion('$MES', 200), 'a-uno'" 3)"
esperar_sleep "a-uno"
sesion a2 "$(como $ADM "public.registrar_depreciacion('$MES', 200), 'a-dos'")"
esperar_bloqueo "a-dos" && ok "(a) la segunda espera" || fallo "(a) la segunda no esperó"
wait
comprobar "(a) pasa una sola" "ok fail" "$(res a)"
grep -q 'No queda nada por depreciar' "$OUT/a2.err" && ok "(a) con su motivo" || fallo "(a) otro error: $(cat "$OUT/a2.err")"
comprobar "(a) un solo asiento" 1 "$(q -c "select count(*) from app.asiento where org_id='$ORG' and tipo='ajuste'")"

# ---------------------------------------------------------------- (b) anular el recibo mientras se da de baja con él
sesion b1 "$(como $CON "$(baja $A1 $R1 b-uno)" 3)"
esperar_sleep "b-uno"
sesion b2 "$(como $ADM "public.anular_recibos(array['$R1']::uuid[], 'b-dos')")"
esperar_bloqueo "b-dos" && ok "(b) la anulación espera" || fallo "(b) la anulación no esperó"
wait
comprobar "(b) pasa la venta y no la anulación" "ok fail" "$(res b)"
grep -q 'es la venta del activo' "$OUT/b2.err" && ok "(b) con su motivo" || fallo "(b) otro error: $(cat "$OUT/b2.err")"

# ---------------------------------------------------------------- (c) dar de baja con un recibo que se está anulando
sesion c1 "$(como $ADM "public.anular_recibos(array['$R2']::uuid[], 'c-uno')" 3)"
esperar_sleep "c-uno"
sesion c2 "$(como $CON "$(baja $A2 $R2 c-dos)")"
esperar_bloqueo "c-dos" && ok "(c) la baja espera" || fallo "(c) la baja no esperó"
wait
comprobar "(c) pasa la anulación y no la venta" "ok fail" "$(res c)"
grep -q 'no es de la venta de un activo' "$OUT/c2.err" && ok "(c) con su motivo" || fallo "(c) otro error: $(cat "$OUT/c2.err")"

# ---------------------------------------------------------------- (d) dos deterioros a la vez: A2 sigue en uso, vale 4800 - 100
det() { echo "public.registrar_deterioro('$A2', '{\"fecha\":\"$HOY\",\"importe\":500,\"motivo\":\"$1\",\"neto\":4700}')"; }
sesion d1 "$(como $CON "$(det d-uno)" 3)"
esperar_sleep "d-uno"
sesion d2 "$(como $ADM "$(det d-dos)")"
esperar_bloqueo "d-dos" && ok "(d) el segundo espera" || fallo "(d) el segundo no esperó"
wait
comprobar "(d) pasa uno solo" "ok fail" "$(res d)"
grep -q 'El activo cambió' "$OUT/d2.err" && ok "(d) con su motivo" || fallo "(d) otro error: $(cat "$OUT/d2.err")"
comprobar "(d) un solo deterioro" 1 "$(q -c "select count(*) from app.activo_movimiento where org_id='$ORG'")"

# ---------------------------------------------------------------- (e) doble envío de una compra
compra() { echo "public.comprar_activo('$1', '{\"categoria\":\"EQ\",\"nombre\":\"$1\",\"fecha_compra\":\"$HOY\",\"costo\":10,\"caja\":\"CAJ\",\"beneficiario\":\"Proveedor\",\"glosa\":\"$1\",\"respaldo\":\"1\"}') ->> 'operacion_id'"; }
sesion e1 "$(como $CON "$(compra e-uno)" 3)"
esperar_sleep "e-uno"
sesion e2 "$(como $CON "$(compra e-uno), 'e-dos'")"
esperar_bloqueo "e-dos" && ok "(e) el segundo envío espera" || fallo "(e) el segundo envío no esperó"
wait
comprobar "(e) los dos responden" "ok ok" "$(res e)"
comprobar "(e) un solo activo" 1 "$(q -c "select count(*) from app.activo_fijo where org_id='$ORG' and compra_operacion_id is not null")"
comprobar "(e) un solo egreso" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and serie='EG'")"

# ---------------------------------------------------------------- (f) anular una compra mientras entra otra
OP=$(q -c "select compra_operacion_id from app.activo_fijo where org_id='$ORG' and compra_operacion_id is not null")
sesion f1 "$(como $CON "public.anular_recibos(array['$OP']::uuid[], 'f-uno')" 3)"
esperar_sleep "f-uno"
sesion f2 "$(como $CON "$(compra f-dos)")"
esperar_bloqueo "f-dos" && ok "(f) la segunda compra espera" || fallo "(f) la segunda compra no esperó"
wait
comprobar "(f) pasan las dos" "ok ok" "$(res f)"
comprobar "(f) queda una compra vigente y una anulada" "baja en_uso" "$(q -c "select string_agg(estado, ' ' order by codigo) from app.activo_fijo where org_id='$ORG' and compra_operacion_id is not null")"

if grep -qiE 'deadlock|40P01' "$OUT"/*.err; then fallo "hubo deadlock"; else ok "sin deadlock"; fi
if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: activos fijos bajo concurrencia"
