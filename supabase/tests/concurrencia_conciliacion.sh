#!/usr/bin/env bash
# BAN-03/05: conciliación bancaria bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos personas relacionan el mismo movimiento a la vez: pasa una
#  (b) anular un movimiento del extracto mientras se relaciona: espera y se rechaza
#  (c) cargar extracto mientras se cierra la conciliación: espera y se rechaza
#  (d) dos cierres a la vez: pasa uno
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=babababa-0000-0000-0000-0000000000d1
ADM=babababa-0000-0000-0000-0000000000d2
CON=babababa-0000-0000-0000-0000000000d4
P0=babababa-0000-0000-0000-0000000000d5
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  local T="asiento_linea asiento operacion_detalle operacion_linea operacion" B="banco_grupo_item banco_grupo banco_partida banco_cierre extracto_mov"
  q -c "begin;
    $(for t in $T; do echo "alter table app.$t disable trigger inmutable;"; done)
    $(for t in $B; do echo "alter table app.$t disable trigger no_borrar; delete from app.$t where org_id = '$ORG'; alter table app.$t enable trigger no_borrar;"; done)
    delete from app.extracto_envio where org_id = '$ORG';
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG'; delete from app.operacion_motivo where org_id = '$ORG';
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

# ---------------------------------------------------------------- fixture: un depósito de 500 en los libros y dos abonos de 500 en el extracto
q -c "insert into auth.users (id, email) values ('$ADM','cb-adm@test.local'), ('$CON','cb-con@test.local');
      insert into app.org (id, nombre, created_at) values ('$ORG','Concurrencia conciliación', '2020-01-01');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false from (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true), ('12','Banco','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Aportes','acreedora','ingreso',true),
          ('5','Gastos','deudora','gasto',false), ('51','Varios','deudora','gasto',true)) c (codigo, nombre, nat, clase, imp);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(extract(year from now())::int - 1, extract(year from now())::int + 1) y;
      select public.configurar_serie(s,s,0) from unnest(array['RC','TR']) s;
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','11');
      select public.guardar_cuenta_bancaria('BCO','Banco','Banco Ficticio','100-1','BOB','12');
      select public.guardar_centro_costo('ADM','ADM','2020-01-01');
      select public.guardar_concepto('APORTE','Aporte','ingreso_libre','RC',null,false,true,true,'{CON}');
      select public.guardar_concepto('TRASP','Traspaso','traspaso','TR',null,false,true,true,'{ADM,CON}');
      select public.guardar_regla('APORTE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('TRASP','salida',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"destino\",\"importe\":\"destino\"},{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"cuenta\":\"51\",\"importe\":\"diferencia_cambio\"}]');
      $(jwt $CON) select public.registrar_ingreso('cb-i','{\"concepto\":\"APORTE\",\"importe\":5000,\"fondo\":null,\"pagador\":\"Aporte\"}');" >/dev/null
BCO=$(q -c "select id from app.caja where org_id='$ORG' and codigo='BCO'")
AYER=$(q -c "select app.hoy('$ORG') - 1") # el extracto y los cierres van con un día ya terminado
dep() { q -c "$(jwt $CON) select public.registrar_traspaso('$1', '{\"origen\":\"CAJ\",\"destino\":\"BCO\",\"importe\":$2,\"referencia\":\"$1\",\"glosa\":\"Depósito\"}', true) ->> 'operacion_id'" | tail -1; }
fila() { echo "public.cargar_extracto('$BCO', '$1', '[{\"fecha\":\"$AYER\",\"descripcion\":\"$1\",\"numero_operacion\":\"$1\",\"importe\":$2,\"saldo\":null}]', true, md5('$1'))::text"; }
cargar() { q -c "$(jwt $CON) select $(fila $1 $2)" >/dev/null; q -c "select id from app.extracto_mov where org_id='$ORG' and numero_operacion='$1'"; }
grupos() { q -c "select count(*) from app.banco_grupo where org_id='$ORG' and deshecho_at is null"; }

# ---------------------------------------------------------------- (a) dos relaciones del mismo movimiento
D1=$(dep cb-d1 500); E1=$(cargar cb-e1 500); E2=$(cargar cb-e2 500)
sesion a1 "$(como $CON "public.relacionar_banco('$BCO', array['$E1']::uuid[], array['$D1']::uuid[], 'a-uno')" 3)"
esperar_sleep "a-uno"
sesion a2 "$(como $ADM "public.relacionar_banco('$BCO', array['$E2']::uuid[], array['$D1']::uuid[], 'a-dos')")"
esperar_bloqueo "a-dos" && ok "(a) la segunda espera" || fallo "(a) la segunda no esperó"
wait
comprobar "(a) pasa una sola" "ok fail" "$(res a)"
grep -q 'ya está relacionado' "$OUT/a2.err" && ok "(a) con su motivo" || fallo "(a) otro error: $(cat "$OUT/a2.err")"
comprobar "(a) una sola relación" 1 "$(grupos)"

# ---------------------------------------------------------------- (b) anular el movimiento mientras se relaciona
D2=$(dep cb-d2 500)
sesion b1 "$(como $CON "public.relacionar_banco('$BCO', array['$E2']::uuid[], array['$D2']::uuid[], 'b-uno')" 3)"
esperar_sleep "b-uno"
sesion b2 "$(como $ADM "public.anular_extracto_mov('$E2', 'b-dos')")"
esperar_bloqueo "b-dos" && ok "(b) la anulación espera" || fallo "(b) la anulación no esperó"
wait
comprobar "(b) pasa la relación y no la anulación" "ok fail" "$(res b)"
grep -q 'ya está relacionado' "$OUT/b2.err" && ok "(b) con su motivo" || fallo "(b) otro error: $(cat "$OUT/b2.err")"

# ---------------------------------------------------------------- (c) cargar extracto mientras se cierra
sesion c1 "$(como $CON "public.cerrar_conciliacion_banco('$BCO', '$AYER', 1000)" 3)"
esperar_sleep "cerrar_conciliacion_banco"
sesion c2 "$(como $ADM "$(fila cb-e3 10)")"
esperar_bloqueo "cb-e3" && ok "(c) la carga espera" || fallo "(c) la carga no esperó"
wait
comprobar "(c) se cierra" ok "$(cat "$OUT/c1.res")"
comprobar "(c) y la carga no entra" 0 "$(q -c "select count(*) from app.extracto_mov where org_id='$ORG' and numero_operacion='cb-e3'")"
cat "$OUT/c2.out" "$OUT/c2.err" | grep -q 'está cerrada hasta' && ok "(c) con su motivo" || fallo "(c) otro resultado: $(cat "$OUT/c2.out" "$OUT/c2.err")"

# ---------------------------------------------------------------- (d) dos cierres a la vez
q -c "$(jwt $ADM) select public.reabrir_conciliacion_banco((select id from app.banco_cierre where org_id='$ORG'), 'Otra vez')" >/dev/null
sesion d1 "$(como $CON "public.cerrar_conciliacion_banco('$BCO', '$AYER', 1000), 'd-uno'" 3)"
esperar_sleep "d-uno"
sesion d2 "$(como $ADM "public.cerrar_conciliacion_banco('$BCO', '$AYER', 1000), 'd-dos'")"
esperar_bloqueo "d-dos" && ok "(d) el segundo espera" || fallo "(d) el segundo no esperó"
wait
comprobar "(d) pasa uno solo" "ok fail" "$(res d)"
grep -q 'ya está conciliada' "$OUT/d2.err" && ok "(d) con su motivo" || fallo "(d) otro error: $(cat "$OUT/d2.err")"
comprobar "(d) una sola vigente" 1 "$(q -c "select count(*) from app.banco_cierre where org_id='$ORG' and reabierto_at is null")"

if grep -qiE 'deadlock|40P01' "$OUT"/*.err; then fallo "hubo deadlock"; else ok "sin deadlock"; fi
if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: conciliación bancaria bajo concurrencia"
