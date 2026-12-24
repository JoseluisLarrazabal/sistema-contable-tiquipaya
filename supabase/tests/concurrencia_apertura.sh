#!/usr/bin/env bash
# CTB-03: saldos de apertura bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) doble envío con la misma clave: una sola carga y la misma respuesta
#  (b) dos cargas del mismo saldo a la vez: entra una sola; también solo de cuentas, que no toman ninguna caja
#  (c) carga contra precierre_dia, en los dos órdenes: uno espera al otro, sin deadlock
#  (d) carga contra un cobro, en los dos órdenes, sin deadlock ni números repetidos; con el cobro primero la carga ya revisada se rechaza
#  (e) dos anulaciones a la vez: pasa una
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=dddddddd-0000-0000-0000-0000000000f1
ADM=dddddddd-0000-0000-0000-0000000000f2
CON=dddddddd-0000-0000-0000-0000000000f3
P0=dddddddd-0000-0000-0000-0000000000f4
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  local T="apertura apertura_anulacion obligacion obligacion_movimiento asiento_linea asiento operacion_linea operacion precierre_fin precierre_saldo precierre"
  q -c "begin;
    $(for t in $T; do echo "alter table app.$t disable trigger inmutable;"; done)
    delete from app.precierre_fin where org_id = '$ORG'; delete from app.precierre_saldo where org_id = '$ORG'; delete from app.precierre where org_id = '$ORG';
    delete from app.apertura_anulacion where org_id = '$ORG'; delete from app.apertura where org_id = '$ORG';
    delete from app.obligacion_movimiento where org_id = '$ORG'; delete from app.obligacion_cuota where org_id = '$ORG';
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.obligacion where org_id = '$ORG'; delete from app.operacion_motivo where org_id = '$ORG';
    delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    $(for t in $T; do echo "alter table app.$t enable always trigger inmutable;"; done)
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.concepto where org_id = '$ORG'; delete from app.cuenta_deuda where org_id = '$ORG'; delete from app.centro_costo where org_id = '$ORG';
    delete from app.caja where org_id = '$ORG';
    alter table app.persona disable trigger no_borrar; delete from app.persona where org_id = '$ORG'; alter table app.persona enable always trigger no_borrar;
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
  local m=${1//\'/\'\'}
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%$m%'")" -gt 0 ] && return 0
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
dos() { echo "$(cat "$OUT/${1}1.res") $(cat "$OUT/${1}2.res")"; }
sin_deadlock() { if grep -qiE 'deadlock|40P01' "$OUT/$2"*.err; then fallo "$1 hubo deadlock"; else ok "$1 sin deadlock"; fi; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','apt-adm@test.local'), ('$CON','apt-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia apertura');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, c.aux, 'BOB' from (values
          ('1','Activo','deudora','activo',false,false), ('11','Caja','deudora','activo',true,false), ('15','Por cobrar','deudora','activo',true,true),
          ('17','Equipos','deudora','activo',true,false), ('3','Patrimonio','acreedora','patrimonio',false,false),
          ('31','Puente','acreedora','patrimonio',true,false), ('4','Ingresos','acreedora','ingreso',false,false), ('41','Ingreso','acreedora','ingreso',true,false)
        ) c (codigo, nombre, nat, clase, imp, aux);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.guardar_centro_costo('ADM','Administración','2020-01-01');
      select public.configurar_serie(s, s, 0) from unnest(array['HR']) s;
      select public.guardar_caja('ING','Caja','ingresos','BOB','11');
      select public.marcar_cuenta_deuda('15','cobrar');
      select public.guardar_persona(null, 'S-001', 'Socio de prueba', '1', 'natural');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,false,true);
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")

# Órdenes de CON o ADM (RPC reales, una transacción por llamada). La pausa va dentro de la transacción: retiene los candados hasta el COMMIT.
como() { echo "begin; set local role authenticated; $(jwt $1) $2 select pg_sleep(${3:-0}); commit;"; }
filas_caja='[{"fila":2,"tipo":"caja","codigo":"ING","debe":"100"},{"fila":3,"tipo":"deuda","codigo":"15","persona":"S-001","debe":"20"}]'
# cargar <clave> <filas> [pausa]
# La revisión se toma en la misma sentencia, antes de los candados de registrar (como la pantalla, que revisa y después registra).
cargar() { como $CON "select public.registrar_apertura('$1', x.d, public.revisar_apertura(x.d) ->> 'revision')::text from (select jsonb_build_object('fecha','$HOY','puente','31','filas','$2'::jsonb) as d) x;" "${3:-0}"; }
cargas() { q -c "select count(*) from app.apertura a where a.org_id = '$ORG' and not exists (select 1 from app.apertura_anulacion x where x.apertura_id = a.id)"; }
anular() { como $ADM "select public.anular_apertura('$1', 'prueba de concurrencia')::text;" "${2:-0}"; }
ultima() { q -c "select a.id from app.apertura a where a.org_id = '$ORG' and not exists (select 1 from app.apertura_anulacion x where x.apertura_id = a.id)"; }
deshacer() { q -c "$(anular "$(ultima)")" >/dev/null; }

# ---------------------------------------------------------------- (a) doble envío
sesion a1 "$(cargar doble "$filas_caja" 3)"
esperar_sleep "doble"
sesion a2 "$(cargar doble "$filas_caja")"
esperar_bloqueo "registrar_apertura" && ok "(a) el reenvío espera" || fallo "(a) el reenvío no esperó"
wait
comprobar "(a) las dos responden" "ok ok" "$(dos a)"
comprobar "(a) una sola carga" 1 "$(cargas)"
comprobar "(a) la misma respuesta" "$(grep '"id"' "$OUT/a1.out")" "$(grep '"id"' "$OUT/a2.out")"

# ---------------------------------------------------------------- (e) dos anulaciones
ID=$(ultima)
sesion e1 "$(anular "$ID" 3)"
esperar_sleep "anular_apertura"
sesion e2 "$(anular "$ID")"
esperar_bloqueo "anular_apertura" && ok "(e) la segunda anulación espera" || fallo "(e) la segunda no esperó"
wait
comprobar "(e) pasa una sola" "ok fail" "$(dos e)"
grep -q 'ya está anulada' "$OUT/e2.err" && ok "(e) con su motivo" || fallo "(e) mensaje inesperado: $(cat "$OUT/e2.err")"
sin_deadlock "(e)" e

# ---------------------------------------------------------------- (b) dos cargas del mismo saldo
sesion b1 "$(cargar una "$filas_caja" 3)"
esperar_sleep "una"
sesion b2 "$(cargar otra "$filas_caja")"
esperar_bloqueo "registrar_apertura" && ok "(b) la segunda carga espera" || fallo "(b) la segunda no esperó"
wait
comprobar "(b) las dos responden (la segunda, con errores)" "ok ok" "$(dos b)"
grep -q 'ya está en la carga' "$OUT/b2.out" && ok "(b) la segunda rechaza el saldo repetido" || fallo "(b) respuesta inesperada: $(cat "$OUT/b2.out")"
comprobar "(b) una sola carga" 1 "$(cargas)"
sin_deadlock "(b)" b
deshacer

solo_cuentas='[{"fila":2,"tipo":"cuenta","codigo":"17","debe":"30"}]'
sesion i1 "$(cargar cta-una "$solo_cuentas" 3)"
esperar_sleep "cta-una"
sesion i2 "$(cargar cta-otra "$solo_cuentas")"
esperar_bloqueo "registrar_apertura" && ok "(b2) la segunda carga de cuentas espera" || fallo "(b2) la segunda no esperó"
wait
grep -q 'ya está en la carga' "$OUT/i2.out" && ok "(b2) la segunda rechaza el saldo repetido" || fallo "(b2) respuesta inesperada: $(cat "$OUT/i2.out")"
comprobar "(b2) una sola carga" 1 "$(cargas)"
sin_deadlock "(b2)" i
deshacer

# ---------------------------------------------------------------- (d) contra un cobro
cobro() { echo "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"$1\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":50}]}'::jsonb); select pg_sleep(${2:-0}); commit;"; }
sesion d1 "$(cobro d-op 3)"
esperar_sleep "d-op"
sesion d2 "$(cargar d-carga "$filas_caja")"
esperar_bloqueo "registrar_apertura" && ok "(d1) la carga espera la caja del cobro" || fallo "(d1) la carga no esperó"
wait
comprobar "(d1) cobro primero: responden los dos" "ok ok" "$(dos d)"
grep -q 'cambiaron desde la revisión' "$OUT/d2.out" && ok "(d1) la revisión se recalcula con la caja tomada" || fallo "(d1) respuesta inesperada: $(cat "$OUT/d2.out")"
comprobar "(d1) no quedó carga" 0 "$(cargas)"
sin_deadlock "(d1)" d
sesion f1 "$(cargar f-carga "$filas_caja" 3)"
esperar_sleep "f-carga"
sesion f2 "$(cobro f-op)"
wait
comprobar "(d2) carga primero: pasan los dos" "ok ok" "$(dos f)"
comprobar "(d2) la carga quedó" 1 "$(cargas)"
sin_deadlock "(d2)" f
comprobar "(d) los números de asiento no se repiten" 0 "$(q -c "select count(*) from (select 1 from app.asiento where org_id='$ORG' group by extract(year from fecha), numero having count(*) > 1) x")"
deshacer

# ---------------------------------------------------------------- (c) contra el precierre del día
CIERRE="hashtextextended('cierre:$ORG', 0)"
espera_cierre() {
  for _ in $(seq 1 30); do
    [ "$(q -c "select count(*) from pg_locks where locktype = 'advisory' and not granted and ((classid::bigint << 32) | objid::bigint) = $CIERRE")" -gt 0 ] && return 0
    sleep 0.1
  done
  return 1
}
precierre() { como $CON "select public.precierre_dia('$1', '$HOY')::text;" "${2:-0}"; }
vigente() { q -c "select (app.precierre_vigente('$ORG')).id"; }
reabrir() { q -c "$(como $CON "select public.reabrir_dia('$1', '$(vigente)', 'prueba de concurrencia')::text;")" >/dev/null; }
sesion g1 "$(precierre pre-g 3)"
esperar_sleep "pre-g"
sesion g2 "$(cargar g-carga "$filas_caja")"
espera_cierre && ok "(c1) la carga espera al precierre" || fallo "(c1) la carga no esperó al precierre"
wait
comprobar "(c1) las dos responden" "ok ok" "$(dos g)"
grep -q 'está en precierre' "$OUT/g2.out" && ok "(c1) la carga se rechaza: el día está en precierre" || fallo "(c1) respuesta inesperada: $(cat "$OUT/g2.out")"
comprobar "(c1) no quedó carga" 0 "$(cargas)"
sin_deadlock "(c1)" g
reabrir re-c1
sesion h1 "$(cargar h-carga "$filas_caja" 3)"
esperar_sleep "h-carga"
sesion h2 "$(precierre pre-h)"
espera_cierre && ok "(c2) el precierre espera a la carga" || fallo "(c2) el precierre no esperó"
wait
comprobar "(c2) pasan los dos" "ok ok" "$(dos h)"
comprobar "(c2) la carga quedó" 1 "$(cargas)"
sin_deadlock "(c2)" h

# ---------------------------------------------------------------- final
comprobar "(final) caja = mayor" "$(q -c "select coalesce(sum(case when (sentido = 'entrada') = (revierte_a is null) then total else -total end), 0) from app.operacion where org_id='$ORG'")" \
  "$(q -c "select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.org_id='$ORG' and c.codigo = '11'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: saldos de apertura bajo concurrencia"
