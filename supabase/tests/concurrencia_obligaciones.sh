#!/usr/bin/env bash
# CXC-01/02 y CXP-01/02: deudas bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos cobros de deudas distintas con la misma caja: se serializan en la caja, pasan los dos
#  (b) dos cobros de la misma deuda que juntos pasan del saldo: pasa uno, el otro recibe «supera el saldo»
#  (c) cobros con cajas y deudas distintas: pasan los dos, sin deadlock y con números distintos
#  (d) un cobro contra la anulación de otro pago de la misma deuda (el interbloqueo del punto 20): pasan los dos, sin deadlock
#  (e) un cobro contra la anulación del origen, en los dos órdenes: con el pago vivo el origen no se anula; con el origen anulado no se cobra
#  (f) dos rendiciones de la misma deuda: pasa una, la otra recibe «lo de más es un egreso aparte»
#  (g) un cobro contra el cierre del periodo, en los dos órdenes
#  (h) un asiento manual con la deuda y la caja (se rechazará) contra quien tiene la caja y va por la deuda, como un cobro: caja antes que deuda, sin deadlock
#  (i) preguntar por la clave de un cobro en curso (obligacion_por_clave): espera y contesta con lo registrado
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=dddddddd-0000-0000-0000-0000000000d1
ADM=dddddddd-0000-0000-0000-0000000000d2
CON=dddddddd-0000-0000-0000-0000000000d3
P0=dddddddd-0000-0000-0000-0000000000d4
PER=dddddddd-0000-0000-0000-0000000000d5
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  q -c "begin;
    alter table app.obligacion disable trigger inmutable; alter table app.obligacion_movimiento disable trigger inmutable;
    alter table app.asiento_linea disable trigger inmutable; alter table app.asiento disable trigger inmutable;
    alter table app.operacion_detalle disable trigger inmutable; alter table app.operacion_retencion disable trigger inmutable; alter table app.operacion_linea disable trigger inmutable;
    alter table app.operacion disable trigger inmutable; alter table app.persona disable trigger no_borrar;
    delete from app.obligacion_movimiento where org_id = '$ORG'; delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_detalle where org_id = '$ORG'; delete from app.operacion_retencion where org_id = '$ORG';
    delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.obligacion_cuota where org_id = '$ORG'; delete from app.obligacion where org_id = '$ORG'; delete from app.cuenta_deuda where org_id = '$ORG';
    delete from app.persona where org_id = '$ORG';
    alter table app.obligacion enable always trigger inmutable; alter table app.obligacion_movimiento enable always trigger inmutable;
    alter table app.asiento_linea enable always trigger inmutable; alter table app.asiento enable always trigger inmutable;
    alter table app.operacion_detalle enable always trigger inmutable; alter table app.operacion_retencion enable always trigger inmutable; alter table app.operacion_linea enable always trigger inmutable;
    alter table app.operacion enable always trigger inmutable; alter table app.persona enable always trigger no_borrar;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.concepto where org_id = '$ORG'; delete from app.caja where org_id = '$ORG'; delete from app.centro_costo where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.tipo_cambio where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$CON'); commit;" >/dev/null 2>&1 || true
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

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','obl-adm@test.local'), ('$CON','obl-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia deudas');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false, c.mon from (values
          ('1','Activo','deudora','activo',false,'BOB'), ('11','Caja ingresos Bs','deudora','activo',true,'BOB'), ('13','Caja ingresos USD','deudora','activo',true,'USD'),
          ('14','Por cobrar Bs','deudora','activo',true,'BOB'), ('15','Por cobrar USD','deudora','activo',true,'USD'),
          ('3','Patrimonio','acreedora','patrimonio',false,'BOB'), ('31','Capital','acreedora','patrimonio',true,'BOB'),
          ('4','Ingresos','acreedora','ingreso',false,'BOB'), ('41','Ingreso','acreedora','ingreso',true,'BOB'), ('42','Ganancia cambio','acreedora','ingreso',true,'BOB'),
          ('5','Gastos','deudora','gasto',false,'BOB'), ('51','Gasto','deudora','gasto',true,'BOB'), ('6','Gastos financieros','deudora','gasto',false,'BOB'), ('62','Pérdida cambio','deudora','gasto',true,'BOB')
        ) c (codigo, nombre, nat, clase, imp, mon);
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$PER','$ORG','P1','Deudor uno','natural');
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.guardar_centro_costo('ADM','Administración','2020-01-01');
      select public.configurar_serie(s, s, 0) from unnest(array['HR','EG','RC']) s;
      select public.guardar_caja('ING','Caja ingresos Bs','ingresos','BOB','11');
      select public.guardar_caja('IUS','Caja ingresos USD','ingresos','USD','13');
      select public.guardar_tipo_cambio(app.hoy('$ORG'), 6.96, 'BCB', 'prueba');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,false,true);
      select public.guardar_concepto('DEUDAE','Cobro de deuda','cobro_cxc','RC',null,true,true,true,'{CON}');
      select public.guardar_concepto('DEUDAS','Pago de deuda','egreso','EG',null,true,true,true,'{CON}');
      select public.fijar_uso_concepto('deuda_entrada','DEUDAE'); select public.fijar_uso_concepto('deuda_salida','DEUDAS');
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('DEUDAE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"importe\":\"obligacion\"},{\"lado\":\"haber\",\"cuenta\":\"42\",\"importe\":\"diferencia_cambio\"},{\"lado\":\"debe\",\"cuenta\":\"62\",\"importe\":\"diferencia_cambio\"}]');
      select public.guardar_regla('DEUDAS','salida',null,'2020-01-01','[{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"importe\":\"obligacion\"},{\"lado\":\"haber\",\"cuenta\":\"42\",\"importe\":\"diferencia_cambio\"},{\"lado\":\"debe\",\"cuenta\":\"62\",\"importe\":\"diferencia_cambio\"}]');
      select public.marcar_cuenta_deuda('14','cobrar',true); select public.marcar_cuenta_deuda('15','cobrar');" >/dev/null
q -c "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"fondo-bs\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":5000}]}'::jsonb);
      select app.registrar_operacion('{\"idempotency_key\":\"fondo-usd\",\"sentido\":\"entrada\",\"caja\":\"IUS\",\"tc\":6.96,\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":1000}]}'::jsonb); commit;" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")

# Órdenes de CON (RPC reales, una transacción por llamada). Las pausas van dentro de la transacción: retienen los candados hasta el COMMIT.
sql_con() { echo "begin; set local role authenticated; $(jwt $CON) $1 select pg_sleep(${2:-0}); commit;"; }
# deuda_sin <importe> <moneda> <descripción> [json extra]: crea una deuda por cobrar sin efectivo y devuelve su id.
deuda_sin() {
  local ex="${4:-}"; [ -n "$ex" ] || ex='{}'
  q -c "begin; $(jwt $CON) select public.crear_obligacion_sin_efectivo('c-$RANDOM-$RANDOM', jsonb_build_object('tipo','cobrar','persona_id','$PER','cuenta','$([ "$2" = USD ] && echo 15 || echo 14)',
    'contrapartida',jsonb_build_object('cuenta','31'),'moneda','$2','importe',$1,'descripcion','$3') || '$ex'::jsonb) ->> 'obligacion_id'; commit;" | grep -E "^[0-9a-f]{8}-" | tail -1
}
deuda_con() {
  q -c "begin; $(jwt $CON) select public.crear_obligacion_efectivo('c-$RANDOM-$RANDOM', jsonb_build_object('tipo','cobrar','persona_id','$PER','cuenta','14','caja','ING','importe',$1,'descripcion','$2')) ->> 'operacion_id'; commit;" | grep -E "^[0-9a-f]{8}-" | tail -1
}
deuda_de_op() { q -c "select obligacion_id from app.obligacion_movimiento where org_id = '$ORG' and operacion_id = '$1'"; }
cobro() { local extra="${6:-}"; [ -n "$extra" ] || extra='{}'; sql_con "select public.cobrar_pagar_obligacion('$1', jsonb_build_object('obligacion_id','$2','caja','$3','importe',$4) || '$extra'::jsonb)::text;" "${5:-0}"; }
anular() { sql_con "select public.anular_recibos(array[$1]::uuid[], 'prueba de concurrencia')::text;" "${2:-0}"; }
rendir() { sql_con "select public.rendir_condonar_obligacion('$1', jsonb_build_object('obligacion_id','$2','clase','rendicion','lineas',jsonb_build_array(jsonb_build_object('cuenta','51','fondo','ADM','importe',$3,'comprobante','F-$1'))))::text;" "${4:-0}"; }
saldo_bs() { q -c "select s.bs from app.obligacion_saldo('$ORG', '$1') s"; }
caja_saldo() { q -c "select app.caja_saldo('$ORG', id) from app.caja where org_id='$ORG' and codigo = '$1'"; }

# ---------------------------------------------------------------- (a) dos cobros con la misma caja
D1=$(deuda_sin 100 BOB "deuda a1" '{}'); D2=$(deuda_sin 100 BOB "deuda a2" '{}')
sesion a1 "$(cobro a-1 "$D1" ING 30 3)"
esperar_sleep "a-1"
sesion a2 "$(cobro a-2 "$D2" ING 40 0)"
esperar_bloqueo "cobrar_pagar_obligacion" && ok "(a) el segundo cobro espera a la caja" || fallo "(a) el segundo cobro no esperó"
wait
comprobar "(a) pasan los dos" "ok ok" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
comprobar "(a) saldos 70 y 60" "70.00/60.00" "$(saldo_bs "$D1")/$(saldo_bs "$D2")"
grep -qi deadlock "$OUT"/a*.err && fallo "(a) hubo deadlock" || ok "(a) sin deadlock"

# ---------------------------------------------------------------- (b) dos cobros de la misma deuda que pasan del saldo
D3=$(deuda_sin 100 BOB "deuda b" '{}')
sesion b1 "$(cobro b-1 "$D3" ING 70 3)"
esperar_sleep "b-1"
sesion b2 "$(cobro b-2 "$D3" ING 70 0)"
esperar_bloqueo "cobrar_pagar_obligacion" && ok "(b) el segundo cobro espera al primero" || fallo "(b) el segundo cobro no esperó"
wait
comprobar "(b) pasa uno y falla el otro" "ok fail" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res")"
grep -q 'supera el saldo' "$OUT/b2.err" && ok "(b) el segundo recibe «supera el saldo»" || fallo "(b) mensaje inesperado: $(cat "$OUT/b2.err")"
comprobar "(b) la deuda queda en 30" "30.00" "$(saldo_bs "$D3")"

# ---------------------------------------------------------------- (c) cajas y deudas distintas
D4=$(deuda_sin 100 BOB "deuda c1" '{}'); D5=$(deuda_sin 100 USD "deuda c2" '{"tc":6.96,"tasa_pactada":6.96}')
sesion c1 "$(cobro c-1 "$D4" ING 10 3)"
esperar_sleep "c-1"
sesion c2 "$(cobro c-2 "$D5" IUS 10 0 '{"tc":6.96}')"
wait
comprobar "(c) pasan los dos" "ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
comprobar "(c) los recibos tienen números distintos" 2 "$(q -c "select count(distinct numero) from app.operacion where org_id='$ORG' and idempotency_key in ('pago:c-1','pago:c-2')")"
grep -qi deadlock "$OUT"/c*.err && fallo "(c) hubo deadlock" || ok "(c) sin deadlock"

# ---------------------------------------------------------------- (d) un cobro contra la anulación de otro pago (punto 20)
# Una deuda en USD con un primer pago en la caja de dólares. Un tercero retiene la serie RC para que los dos candidatos lleguen a ella
# en cola: la anulación primero (con la caja IUS) y el cobro en Bs después. Sin tomar la deuda antes de las series, la anulación
# espera la serie y luego la deuda, y el cobro tiene la deuda y espera la serie: deadlock.
D6=$(deuda_sin 100 USD "deuda d" '{"tc":6.96,"tasa_pactada":6.96}')
q -c "$(sql_con "select public.cobrar_pagar_obligacion('d-p1', jsonb_build_object('obligacion_id','$D6','caja','IUS','importe',40,'tc',6.96))::text;")" >/dev/null
P1=$(q -c "select id from app.operacion where org_id='$ORG' and idempotency_key = 'pago:d-p1'")
sesion dh "begin; select 1 from app.serie where org_id = '$ORG' and codigo = 'RC' for update; select pg_sleep(4); commit;"
esperar_sleep "codigo = 'RC' for update"
sesion d1 "$(anular "'$P1'" 0)"
esperar_bloqueo "anular_recibos" && ok "(d) la anulación espera la serie" || fallo "(d) la anulación no esperó"
sesion d2 "$(cobro d-2 "$D6" ING 100 0 '{"tc_real":7}')"
sleep 0.5
wait
comprobar "(d) pasan los dos" "ok ok" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
grep -qi deadlock "$OUT"/d*.err && fallo "(d) hubo deadlock" || ok "(d) sin deadlock"
comprobar "(d) saldo coherente: dólares y bolivianos a cero o a la vez" "true" "$(q -c "select ((s.me = 0) = (s.bs = 0))::text from app.obligacion_saldo('$ORG', '$D6') s")"

# ---------------------------------------------------------------- (e) un cobro contra la anulación del origen
O1=$(deuda_con 100 "préstamo e1"); DE1=$(deuda_de_op "$O1")
sesion e1 "$(cobro e-1 "$DE1" ING 30 3)"
esperar_sleep "e-1"
sesion e2 "$(anular "'$O1'" 0)"
esperar_bloqueo "anular_recibos" && ok "(e1) la anulación del origen espera al cobro" || fallo "(e1) la anulación no esperó"
wait
comprobar "(e1) el cobro pasa y el origen no se anula con un pago vivo" "ok fail" "$(cat "$OUT/e1.res") $(cat "$OUT/e2.res")"
grep -q 'saldo negativo' "$OUT/e2.err" && ok "(e1) con el motivo del saldo" || fallo "(e1) mensaje inesperado: $(cat "$OUT/e2.err")"
comprobar "(e1) la deuda queda en 70" "70.00" "$(saldo_bs "$DE1")"
O2=$(deuda_con 100 "préstamo e2"); DE2=$(deuda_de_op "$O2")
sesion e3 "$(anular "'$O2'" 3)"
esperar_sleep "prueba de concurrencia"
sesion e4 "$(cobro e-4 "$DE2" ING 10 0)"
esperar_bloqueo "cobrar_pagar_obligacion" && ok "(e2) el cobro espera a la anulación del origen" || fallo "(e2) el cobro no esperó"
wait
comprobar "(e2) la anulación pasa y el cobro se rechaza" "ok fail" "$(cat "$OUT/e3.res") $(cat "$OUT/e4.res")"
grep -q 'está anulada' "$OUT/e4.err" && ok "(e2) con «está anulada»" || fallo "(e2) mensaje inesperado: $(cat "$OUT/e4.err")"
comprobar "(e2) la deuda queda en cero" "0.00" "$(saldo_bs "$DE2")"
grep -qi deadlock "$OUT"/e*.err && fallo "(e) hubo deadlock" || ok "(e) sin deadlock"

# ---------------------------------------------------------------- (f) dos rendiciones de la misma deuda
D7=$(deuda_de_op "$(deuda_con 100 "deuda f")") # solo se rinde lo que salió de caja
sesion f1 "$(rendir f-1 "$D7" 70 3)"
esperar_sleep "f-1"
sesion f2 "$(rendir f-2 "$D7" 70 0)"
esperar_bloqueo "rendir_condonar_obligacion" && ok "(f) la segunda rendición espera a la primera" || fallo "(f) la segunda rendición no esperó"
wait
comprobar "(f) pasa una y falla la otra" "ok fail" "$(cat "$OUT/f1.res") $(cat "$OUT/f2.res")"
grep -q 'egreso aparte' "$OUT/f2.err" && ok "(f) con «lo de más es un egreso aparte»" || fallo "(f) mensaje inesperado: $(cat "$OUT/f2.err")"
comprobar "(f) la deuda queda en 30" "30.00" "$(saldo_bs "$D7")"

# ---------------------------------------------------------------- (g) un cobro contra el cierre del periodo
D8=$(deuda_sin 100 BOB "deuda g" '{}')
cambiar() { echo "begin; $(jwt $ADM) select public.cambiar_estado_periodo((select id from app.periodo where org_id='$ORG' and '$HOY' between fecha_inicio and fecha_fin), '$1'); select pg_sleep($2); commit;"; }
estado() { q -c "select estado from app.periodo where org_id='$ORG' and '$HOY' between fecha_inicio and fecha_fin"; }
sesion g1 "$(cobro g-1 "$D8" ING 10 3)"
esperar_sleep "g-1"
sesion g2 "$(cambiar en_revision 0)"
esperar_bloqueo "cambiar_estado_periodo" && ok "(g1) el cambio de estado espera al cobro" || fallo "(g1) el cambio de estado no esperó"
wait
comprobar "(g1) pasan los dos y el cobro queda dentro del periodo" "ok ok en_revision 90.00" "$(cat "$OUT/g1.res") $(cat "$OUT/g2.res") $(estado) $(saldo_bs "$D8")"
q -c "begin; $(jwt $ADM) select public.cambiar_estado_periodo((select id from app.periodo where org_id='$ORG' and '$HOY' between fecha_inicio and fecha_fin), 'abierto'); commit;" >/dev/null
sesion g3 "$(cambiar en_revision 3)"
esperar_sleep "en_revision"
sesion g4 "$(cobro g-4 "$D8" ING 10 0)"
esperar_bloqueo "cobrar_pagar_obligacion" && ok "(g2) el cobro espera al cambio de estado" || fallo "(g2) el cobro no esperó"
wait
comprobar "(g2) el cobro se rechaza con el periodo cerrado" "ok fail" "$(cat "$OUT/g3.res") $(cat "$OUT/g4.res")"
grep -q 'en_revision' "$OUT/g4.err" && ok "(g2) con el motivo del periodo" || fallo "(g2) mensaje inesperado: $(cat "$OUT/g4.err")"
comprobar "(g2) la deuda sigue en 90" "90.00" "$(saldo_bs "$D8")"

# ---------------------------------------------------------------- (h) asiento manual contra el orden caja -> deuda
# La sesión hh repite el orden de un cobro (caja, pausa, deuda). Si el asiento toma la deuda antes que la caja, se cruzan.
q -c "begin; $(jwt $ADM) select public.cambiar_estado_periodo((select id from app.periodo where org_id='$ORG' and '$HOY' between fecha_inicio and fecha_fin), 'abierto'); commit;" >/dev/null
D9=$(deuda_sin 100 USD "deuda h" '{"tc":6.96,"tasa_pactada":6.96}')
asiento_h="begin; $(jwt $ADM) select app.crear_asiento('$HOY', 'ajuste', 'asiento h', jsonb_build_array(
  jsonb_build_object('cuenta','15','haber',69.60,'importe_me',10,'tc',6.96,'persona_id','$PER','obligacion_id','$D9'),
  jsonb_build_object('cuenta','13','debe',69.60,'importe_me',10,'tc',6.96))); commit;"
sesion hh "begin; select 1 from app.caja where org_id = '$ORG' and codigo = 'IUS' for update; select pg_sleep(3); select 1 from app.obligacion where id = '$D9' for update; commit;"
esperar_sleep "codigo = 'IUS' for update"
sesion h1 "$asiento_h"
esperar_bloqueo "asiento h" && ok "(h) el asiento espera la caja" || fallo "(h) el asiento no esperó"
wait
comprobar "(h) pasa el cobro y el asiento llega hasta la validación" "ok fail" "$(cat "$OUT/hh.res") $(cat "$OUT/h1.res")"
grep -q 'solo recibe líneas de una operación' "$OUT/h1.err" && ok "(h) con el motivo de la caja, no por un cruce de candados" || fallo "(h) mensaje inesperado: $(cat "$OUT/h1.err")"
grep -qi deadlock "$OUT"/h*.err && fallo "(h) hubo deadlock" || ok "(h) sin deadlock"

# ---------------------------------------------------------------- (i) preguntar por la clave de un cobro que sigue en curso
# La pantalla pregunta tras un corte: si contestara «no está» antes del COMMIT, ofrecería descartar algo que sí se va a registrar.
D10=$(deuda_sin 100 BOB "deuda i" '{}')
sesion i1 "$(cobro i-1 "$D10" ING 20 3)"
esperar_sleep "i-1"
sesion i2 "$(sql_con "select public.obligacion_por_clave('pago', 'i-1') ->> 'movimiento_id';")"
esperar_bloqueo "obligacion_por_clave" && ok "(i) la consulta espera al cobro en curso" || fallo "(i) la consulta no esperó"
wait
MOV=$(q -c "select id from app.obligacion_movimiento where org_id = '$ORG' and clave = 'pago:i-1'")
comprobar "(i) y contesta con lo que quedó registrado" "ok ok $MOV" "$(cat "$OUT/i1.res") $(cat "$OUT/i2.res") $(grep -E '^[0-9a-f]{8}-' "$OUT/i2.out" | tail -1)"

# ---------------------------------------------------------------- final
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion o where o.org_id='$ORG' and not exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)")"
RES=$(q -c "select s.ops || '/' || s.mayor from app.caja k cross join lateral (select
    (select coalesce(sum((case o.sentido when 'entrada' then o.total else -o.total end) * (case when o.revierte_a is null then 1 else -1 end)), 0)
       from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(case when k.moneda = 'USD' then l.importe_me * (case when l.debe > 0 then 1 else -1 end) else l.debe - l.haber end), 0)
       from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = '$ORG' and k.codigo = 'ING'")
comprobar "(final) caja Bs = mayor" "${RES%%/*}" "${RES##*/}"
comprobar "(final) el mayor de la cuenta 14 = la suma de las deudas" "$(q -c "select coalesce(sum(s.bs), 0) from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s where d.org_id='$ORG' and d.cuenta_codigo = '14'")" \
  "$(q -c "select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.org_id='$ORG' and c.codigo = '14'")"
comprobar "(final) ninguna deuda con saldo negativo" 0 "$(q -c "select count(*) from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s where d.org_id='$ORG' and (s.bs < 0 or s.me < 0)")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: deudas bajo concurrencia"
