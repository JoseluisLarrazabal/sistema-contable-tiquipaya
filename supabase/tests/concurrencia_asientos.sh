#!/usr/bin/env bash
# CTB-04: asiento manual bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) registrar contra el cierre del mes, en los dos órdenes: con el asiento antes, entra; con el cierre antes, se rechaza
#  (b) registrar contra una caja o banco sobre la misma cuenta: con el asiento antes, no hay caja; con la caja antes, entra como extraordinario
#  (c) registrar contra la regla de ahorro sobre la misma cuenta: con el asiento antes, no hay regla; con la regla antes, entra como extraordinario
#  (d) doble envío con la misma clave: un solo asiento y las dos respuestas iguales; preguntar por la clave mientras se registra, espera
#  (e) dos anulaciones a la vez: pasa una
#  (f) registrar mientras se cobra (y al revés): pasan los dos, sin deadlock
#  (g) registrar contra precierre_dia y cerrar_dia, en los dos órdenes: uno espera al otro en el candado del cierre, sin deadlock
#  (h) pasar el mes a revisión contra el precierre de un día de ese mes, en los dos órdenes: gana el primero y el otro se rechaza
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=dddddddd-0000-0000-0000-0000000000e1
ADM=dddddddd-0000-0000-0000-0000000000e2
CON=dddddddd-0000-0000-0000-0000000000e3
P0=dddddddd-0000-0000-0000-0000000000e4
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  local T="arqueo arqueo_conteo asiento_manual asiento_linea asiento operacion_linea operacion_detalle operacion cierre_caja precierre_fin precierre_saldo precierre"
  q -c "begin;
    $(for t in $T; do echo "alter table app.$t disable trigger inmutable;"; done)
    delete from app.cierre_caja where org_id = '$ORG'; delete from app.arqueo where org_id = '$ORG'; delete from app.arqueo_conteo where org_id = '$ORG';
    delete from app.precierre_fin where org_id = '$ORG'; delete from app.precierre_saldo where org_id = '$ORG'; delete from app.precierre where org_id = '$ORG';
    delete from app.asiento_manual where org_id = '$ORG'; delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_detalle where org_id = '$ORG';
    delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    $(for t in $T; do echo "alter table app.$t enable always trigger inmutable;"; done)
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.concepto where org_id = '$ORG'; update app.caja set destino_id = null where org_id = '$ORG';
    delete from app.caja where org_id = '$ORG'; delete from app.centro_costo where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$CON'); commit;" >/dev/null 2>"$OUT/limpiar.err" || true
}
cleanup() { limpiar; rm -rf "$OUT"; }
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
q -c "insert into auth.users (id, email) values ('$ADM','asm-adm@test.local'), ('$CON','asm-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia asientos');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false, 'BOB' from (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true), ('14','Futura caja','deudora','activo',true),
          ('19','Banco del cierre','deudora','activo',true), ('15','Activo A','deudora','activo',true), ('16','Activo B','deudora','activo',true), ('17','Otra futura caja','deudora','activo',true),
          ('2','Pasivo','acreedora','pasivo',false), ('21','Pasivo A','acreedora','pasivo',true), ('22','Futuro ahorro','acreedora','pasivo',true),
          ('23','Otro futuro ahorro','acreedora','pasivo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true)
        ) c (codigo, nombre, nat, clase, imp);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.guardar_centro_costo('ADM','Administración','2020-01-01');
      select public.configurar_serie(s, s, 0) from unnest(array['HR','AH','CB']) s;
      select public.guardar_caja('ING','Caja','ingresos','BOB','11');
      select public.guardar_cuenta_bancaria('BN1','Banco del cierre','Banco','1-2','BOB','19');
      select public.fijar_destino_cierre('ING','BN1');
      select public.guardar_concepto('TRASP','Traspaso','traspaso','CB',null,false,true);
      select public.guardar_regla('TRASP','salida',null,'2020-01-01','[{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"caja\":\"destino\",\"importe\":\"destino\"}]');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,false,true);
      select public.guardar_concepto('AHORRO','Ahorro','ahorro','AH',null,true,true,true,'{CON}');
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")
periodo() { q -c "select id from app.periodo where org_id = '$ORG' and '$1'::date between fecha_inicio and fecha_fin"; }

# Órdenes de CON o ADM (RPC reales, una transacción por llamada). La pausa va dentro de la transacción: retiene los candados hasta el COMMIT.
como() { echo "begin; set local role authenticated; $(jwt $1) $2 select pg_sleep(${3:-0}); commit;"; }
# registrar <clave> <fecha> <cuenta debe> <cuenta haber> [pausa]
registrar() {
  como $CON "select public.registrar_asiento_manual('$1', jsonb_build_object('fecha','$2','glosa','$1','respaldo','acta','lineas',
    jsonb_build_array(jsonb_build_object('cuenta','$3','debe',10), jsonb_build_object('cuenta','$4','haber',10))))::text;" "${5:-0}"
}
hay() { q -c "select count(*) from app.asiento_manual where org_id = '$ORG' and clave = '$1'"; }
# Un banco reserva la cuenta igual que una caja, y puede haber varios en la misma moneda.
caja() { como $ADM "select public.guardar_cuenta_bancaria('$1','$1','Banco','$1','BOB','$2')::text;" "${3:-0}"; }
ahorro() { como $ADM "select public.guardar_regla('AHORRO','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"$1\",\"importe\":\"total\",\"persona\":true}]')::text;" "${2:-0}"; }
cerrar() { como $ADM "select public.cambiar_estado_periodo('$1', '$2')::text;" "${3:-0}"; }

# ---------------------------------------------------------------- (a) contra el cierre del mes
MARZO=$(periodo 2020-03-01); ABRIL=$(periodo 2020-04-01)
sesion a1 "$(registrar a-1 2020-03-10 15 21 3)"
esperar_sleep "a-1"
sesion a2 "$(cerrar "$MARZO" en_revision)"
esperar_bloqueo "cambiar_estado_periodo" && ok "(a1) el cierre espera al asiento" || fallo "(a1) el cierre no esperó"
wait
comprobar "(a1) pasan los dos" "ok ok" "$(dos a)"
comprobar "(a1) el asiento quedó" 1 "$(hay a-1)"
sin_deadlock "(a1)" a
sesion b1 "$(cerrar "$ABRIL" en_revision 3)"
esperar_sleep "$ABRIL"
sesion b2 "$(registrar b-2 2020-04-10 15 21)"
esperar_bloqueo "registrar_asiento_manual" && ok "(a2) el asiento espera al cierre" || fallo "(a2) el asiento no esperó"
wait
comprobar "(a2) se cierra y el asiento se rechaza" "ok fail" "$(dos b)"
grep -q 'está en_revision' "$OUT/b2.err" && ok "(a2) con el motivo del mes" || fallo "(a2) mensaje inesperado: $(cat "$OUT/b2.err")"
sin_deadlock "(a2)" b

# ---------------------------------------------------------------- (b) contra una caja o banco
sesion c1 "$(registrar c-1 "$HOY" 14 21 3)"
esperar_sleep "c-1"
sesion c2 "$(caja C14 14)"
esperar_bloqueo "guardar_cuenta_bancaria" && ok "(b1) la caja espera al asiento" || fallo "(b1) la caja no esperó"
wait
comprobar "(b1) queda el asiento y no la caja" "ok fail" "$(dos c)"
grep -q 'ya tiene líneas' "$OUT/c2.err" && ok "(b1) con su motivo" || fallo "(b1) mensaje inesperado: $(cat "$OUT/c2.err")"
sin_deadlock "(b1)" c
sesion d1 "$(caja C17 17 3)"
esperar_sleep "C17"
sesion d2 "$(registrar d-2 "$HOY" 17 21)"
esperar_bloqueo "registrar_asiento_manual" && ok "(b2) el asiento espera a la caja" || fallo "(b2) el asiento no esperó"
wait
comprobar "(b2) quedan la caja y el asiento" "ok ok" "$(dos d)"
[ "$(q -c "select app.asiento_extraordinario('$ORG', asiento_id) from app.asiento_manual where org_id = '$ORG' and clave = 'd-2'")" = t ] \
  && ok "(b2) el asiento vio la caja: es extraordinario" || fallo "(b2) no quedó como extraordinario"
sin_deadlock "(b2)" d

# ---------------------------------------------------------------- (c) contra la regla de ahorro
sesion e1 "$(registrar e-1 "$HOY" 15 22 3)"
esperar_sleep "e-1"
sesion e2 "$(ahorro 22)"
esperar_bloqueo "guardar_regla" && ok "(c1) la regla espera al asiento" || fallo "(c1) la regla no esperó"
wait
comprobar "(c1) queda el asiento y no la regla" "ok fail" "$(dos e)"
grep -q 'ya tiene asientos manuales' "$OUT/e2.err" && ok "(c1) con su motivo" || fallo "(c1) mensaje inesperado: $(cat "$OUT/e2.err")"
sin_deadlock "(c1)" e
sesion f1 "$(ahorro 23 3)"
esperar_sleep "\"cuenta\":\"23\""
sesion f2 "$(registrar f-2 "$HOY" 15 23)"
esperar_bloqueo "registrar_asiento_manual" && ok "(c2) el asiento espera a la regla" || fallo "(c2) el asiento no esperó"
wait
comprobar "(c2) quedan la regla y el asiento" "ok ok" "$(dos f)"
[ "$(q -c "select app.asiento_extraordinario('$ORG', asiento_id) from app.asiento_manual where org_id = '$ORG' and clave = 'f-2'")" = t ] \
  && ok "(c2) el asiento vio la regla: es extraordinario" || fallo "(c2) no quedó como extraordinario"
sin_deadlock "(c2)" f

# ---------------------------------------------------------------- (d) doble envío
sesion g1 "$(registrar g-1 "$HOY" 15 21 3)"
esperar_sleep "g-1"
sesion g2 "$(registrar g-1 "$HOY" 15 21)"
esperar_bloqueo "registrar_asiento_manual" && ok "(d) el reenvío espera" || fallo "(d) el reenvío no esperó"
wait
comprobar "(d) las dos responden" "ok ok" "$(dos g)"
comprobar "(d) un solo asiento" 1 "$(hay g-1)"
comprobar "(d) la misma respuesta" "$(grep asiento_id "$OUT/g1.out")" "$(grep asiento_id "$OUT/g2.out")"

sesion m1 "$(registrar m-1 "$HOY" 15 21 3)"
esperar_sleep "m-1"
sesion m2 "$(como $CON "select public.asiento_manual_por_clave('m-1')::text;")"
esperar_bloqueo "asiento_manual_por_clave" && ok "(d) la consulta por clave espera al envío" || fallo "(d) la consulta por clave no esperó"
wait
comprobar "(d) las dos responden" "ok ok" "$(dos m)"
comprobar "(d) la consulta devuelve el asiento" "$(grep asiento_id "$OUT/m1.out")" "$(grep asiento_id "$OUT/m2.out")"

# ---------------------------------------------------------------- (e) dos anulaciones
ID=$(q -c "select asiento_id from app.asiento_manual where org_id = '$ORG' and clave = 'g-1'")
anular() { como $ADM "select public.anular_asiento_manual('$ID', 'prueba de concurrencia')::text;" "${1:-0}"; }
sesion h1 "$(anular 3)"
esperar_sleep "anular_asiento_manual"
sesion h2 "$(anular)"
esperar_bloqueo "anular_asiento_manual" && ok "(e) la segunda anulación espera" || fallo "(e) la segunda no esperó"
wait
comprobar "(e) pasa una sola" "ok fail" "$(dos h)"
grep -q 'ya fue revertido' "$OUT/h2.err" && ok "(e) con su motivo" || fallo "(e) mensaje inesperado: $(cat "$OUT/h2.err")"
sin_deadlock "(e)" h

# ---------------------------------------------------------------- (f) contra un cobro
cobro() { echo "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"$1\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":50}]}'::jsonb); select pg_sleep(${2:-0}); commit;"; }
sesion i1 "$(cobro i-op 3)"
esperar_sleep "i-op"
sesion i2 "$(registrar i-2 "$HOY" 15 21)"
wait
comprobar "(f1) cobro primero: pasan los dos" "ok ok" "$(dos i)"
sin_deadlock "(f1)" i
sesion j1 "$(registrar j-1 "$HOY" 15 21 3)"
esperar_sleep "j-1"
sesion j2 "$(cobro j-op)"
wait
comprobar "(f2) asiento primero: pasan los dos" "ok ok" "$(dos j)"
sin_deadlock "(f2)" j
comprobar "(f) los números de asiento no se repiten" 0 "$(q -c "select count(*) from (select 1 from app.asiento where org_id='$ORG' group by extract(year from fecha), numero having count(*) > 1) x")"

# ---------------------------------------------------------------- (g) contra el precierre y el cierre del día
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

sesion k1 "$(precierre pre-k 3)"
esperar_sleep "pre-k"
sesion k2 "$(registrar k-2 "$HOY" 15 21)"
espera_cierre && ok "(g1) el asiento espera al precierre" || fallo "(g1) el asiento no esperó al precierre"
wait
comprobar "(g1) pasan los dos" "ok ok" "$(dos k)"
sin_deadlock "(g1)" k
reabrir re-g1
sesion l1 "$(registrar l-1 "$HOY" 15 21 3)"
esperar_sleep "l-1"
sesion l2 "$(precierre pre-l)"
espera_cierre && ok "(g2) el precierre espera al asiento" || fallo "(g2) el precierre no esperó al asiento"
wait
comprobar "(g2) pasan los dos" "ok ok" "$(dos l)"
sin_deadlock "(g2)" l
reabrir re-g2

# ---------------------------------------------------------------- (h) el mes a revisión contra el precierre
MES=$(periodo "$HOY")
sesion n1 "$(precierre pre-n 3)"
esperar_sleep "pre-n"
sesion n2 "$(cerrar "$MES" en_revision)"
esperar_bloqueo "cambiar_estado_periodo" && ok "(h1) la revisión espera al precierre" || fallo "(h1) la revisión no esperó"
wait
comprobar "(h1) queda el precierre y el mes sigue abierto" "ok fail" "$(dos n)"
grep -q 'está en precierre' "$OUT/n2.err" && ok "(h1) con su motivo" || fallo "(h1) mensaje inesperado: $(cat "$OUT/n2.err")"
sin_deadlock "(h1)" n
reabrir re-h1
sesion o1 "$(cerrar "$MES" en_revision 3)"
esperar_sleep "$MES"
sesion o2 "$(precierre pre-o)"
esperar_bloqueo "precierre_dia" && ok "(h2) el precierre espera a la revisión" || fallo "(h2) el precierre no esperó"
wait
comprobar "(h2) queda el mes en revisión y no el precierre" "ok fail" "$(dos o)"
grep -q 'está en_revision' "$OUT/o2.err" && ok "(h2) con el motivo del mes" || fallo "(h2) mensaje inesperado: $(cat "$OUT/o2.err")"
sin_deadlock "(h2)" o
q -c "$(cerrar "$MES" abierto)" >/dev/null

# ---------------------------------------------------------------- (g) contra cerrar_dia
# Día listo para cerrar: precierre, conteo (en piezas de Bs 1, lo que dice el libro) y arqueo cerrado. Los cobros de (f) pasan a banco.
q -c "$(precierre pre-g)" >/dev/null
CAJA=$(q -c "select id from app.caja where org_id = '$ORG' and codigo = 'ING'")
q -c "begin; $(jwt $CON)
  select public.registrar_conteo('cnt-g', '$CAJA', jsonb_build_object('1', (select sum(delta)::int from app.caja_movimiento where caja_id = '$CAJA')), 'Recuento');
  select public.cerrar_arqueo((select id from app.arqueo_conteo where org_id = '$ORG' and clave = 'cnt-g'), null); commit;" >/dev/null
PRE=$(vigente)
PASES=$(q -c "select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', app.fecha_pase('$ORG', '$HOY'))), '{}')
  from app.cierre_cajas('$ORG', '$HOY', '$PRE') x where x.importe > 0")
# cerrar_el_dia <clave> <pausa> <commit|rollback>
cerrar_el_dia() { echo "begin; set local role authenticated; $(jwt $CON) select public.cerrar_dia('$1', '$PRE', '$PASES')::text; select pg_sleep($2); $3;"; }
sesion r1 "$(registrar r-1 "$HOY" 15 21 3)"
esperar_sleep "r-1"
sesion r2 "$(cerrar_el_dia dia-r 0 rollback)" # sin confirmar: el día tiene que seguir abierto para el otro orden
espera_cierre && ok "(g3) el cierre del día espera al asiento" || fallo "(g3) el cierre del día no esperó al asiento"
wait
comprobar "(g3) pasan los dos" "ok ok" "$(dos r)"
sin_deadlock "(g3)" r
sesion s1 "$(cerrar_el_dia dia-s 3 commit)"
esperar_sleep "dia-s"
sesion s2 "$(registrar s-2 "$HOY" 15 21)"
espera_cierre && ok "(g4) el asiento espera al cierre del día" || fallo "(g4) el asiento no esperó al cierre del día"
wait
comprobar "(g4) pasan los dos: un asiento manual entra en un día cerrado con el mes abierto" "ok ok" "$(dos s)"
sin_deadlock "(g4)" s
comprobar "(g4) el pase a banco quedó" 1 "$(q -c "select count(*) from app.operacion where org_id = '$ORG' and origen = 'cierre_pase'")"

# ---------------------------------------------------------------- final
comprobar "(final) caja = mayor" "$(q -c "select coalesce(sum(case sentido when 'entrada' then total else -total end), 0) from app.operacion where org_id='$ORG'")" \
  "$(q -c "select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.org_id='$ORG' and c.codigo = '11'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: asientos manuales bajo concurrencia"
