#!/usr/bin/env bash
# CTB-02b: operaciones bajo concurrencia real (sesiones psql en paralelo, COMMIT real). Requiere la base local
# (pnpm db:start). Corre en CI (job db). Repetible: limpia sus datos al empezar y al terminar.
#  (a) registrar con rol authenticated y JWT de AUX, con COMMIT real: pasa los triggers diferidos
#  (b) dos egresos simultáneos que juntos superan el saldo: gana uno, el otro recibe «saldo insuficiente»
#  (c) la misma idempotency_key en paralelo: una sola operación; con datos distintos, error
#  (d) dos contabilizar_pendientes en paralelo: sin duplicar asientos ni números
#  (e) registrar mientras se cambia el estado del periodo; contabilizar mientras se cierra
#  (f) doble anulación simultánea   (g) registrar mientras se activa el primer plan
#  (h) asiento sin operación sobre una cuenta de caja mientras otra sesión registra y contabiliza (orden de bloqueos, sin deadlock)
#  (i) anular una pendiente mientras se contabiliza, y contabilizarla mientras se anula (A4: el original se bloquea primero)
#  (j) guardar_tarifa contra registrar (CAT-01): la tarifa pasada espera a la operación y la rechaza; registrar espera a la tarifa y toma la nueva
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=dddddddd-0000-0000-0000-0000000000e1
ADM=dddddddd-0000-0000-0000-0000000000e2
AUX=dddddddd-0000-0000-0000-0000000000e3
CON=dddddddd-0000-0000-0000-0000000000e8 # solo CON guarda tarifas
P0=dddddddd-0000-0000-0000-0000000000e4
ORG2=dddddddd-0000-0000-0000-0000000000f1
ADM2=dddddddd-0000-0000-0000-0000000000f2
P2=dddddddd-0000-0000-0000-0000000000f4
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
# Los registros contables son inmutables: para limpiar se desactivan los triggers dentro de una transacción.
limpiar() {
  q -c "begin;
    alter table app.asiento_linea disable trigger inmutable; alter table app.asiento disable trigger inmutable;
    alter table app.operacion_retencion disable trigger inmutable; alter table app.operacion_linea disable trigger inmutable;
    alter table app.operacion disable trigger inmutable;
    delete from app.asiento_linea where org_id in ('$ORG','$ORG2'); delete from app.asiento where org_id in ('$ORG','$ORG2');
    delete from app.operacion_motivo where org_id in ('$ORG','$ORG2'); delete from app.operacion_retencion where org_id in ('$ORG','$ORG2');
    delete from app.operacion_linea where org_id in ('$ORG','$ORG2'); delete from app.operacion where org_id in ('$ORG','$ORG2');
    alter table app.asiento_linea enable always trigger inmutable; alter table app.asiento enable always trigger inmutable;
    alter table app.operacion_retencion enable always trigger inmutable; alter table app.operacion_linea enable always trigger inmutable;
    alter table app.operacion enable always trigger inmutable;
    delete from app.regla_linea where org_id in ('$ORG','$ORG2'); delete from app.regla_contable where org_id in ('$ORG','$ORG2');
    delete from app.tarifa where org_id in ('$ORG','$ORG2');
    delete from app.concepto where org_id in ('$ORG','$ORG2'); delete from app.caja where org_id in ('$ORG','$ORG2');
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id in ('$ORG','$ORG2');
    delete from app.cuenta where org_id in ('$ORG','$ORG2'); delete from app.plan_cuentas where org_id in ('$ORG','$ORG2');
    delete from app.serie_anio where org_id in ('$ORG','$ORG2'); delete from app.serie where org_id in ('$ORG','$ORG2');
    delete from app.parametro_gestion where org_id in ('$ORG','$ORG2'); delete from app.periodo where org_id in ('$ORG','$ORG2');
    delete from app.gestion where org_id in ('$ORG','$ORG2'); delete from app.usuario_rol where org_id in ('$ORG','$ORG2');
    delete from app.org where id in ('$ORG','$ORG2'); delete from auth.users where id in ('$ADM','$AUX','$ADM2','$CON'); commit;" >/dev/null 2>&1 || true
}
cleanup() { limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar

ok() { echo "OK: $1"; }
fallo() { echo "FALLO: $1"; FALLOS=$((FALLOS + 1)); }
# comprobar <descripción> <esperado> <obtenido>
comprobar() { if [ "$2" = "$3" ]; then ok "$1"; else fallo "$1 (esperado '$2', obtenido '$3')"; fi; }
# Sesión en segundo plano: sesion <nombre> <sql>. Deja .res (ok|fail), .out y .err.
sesion() {
  ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "$2" >"$OUT/$1.out" 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res" ) &
}
# esperar_sleep <texto>: espera (máx. 10 s) a que la sesión con ese texto esté dentro de su pg_sleep (ya tomó sus bloqueos).
esperar_sleep() {
  local m=${1//\'/\'\'}
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%$m%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  fallo "la sesión con '$1' no llegó a su pausa"
}
# esperar_bloqueo <texto>: espera (máx. 10 s) a que una sesión esté bloqueada ejecutando esa consulta.
esperar_bloqueo() {
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where wait_event_type = 'Lock' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  return 1
}
# reg <actor> <clave> <sentido> <concepto> <fecha> <importe> <pausa>: registra una operación en ING y espera dentro de la transacción.
reg() {
  echo "$(jwt "$1") select app.registrar_operacion('{\"idempotency_key\":\"$2\",\"sentido\":\"$3\",\"caja\":\"ING\",\"fecha\":\"$5\",\"lineas\":[{\"concepto\":\"$4\",\"importe\":$6}]}'); select pg_sleep(${7:-0});"
}
# campo <archivo> <clave>: un número del jsonb que devuelve contabilizar_pendientes.
campo() { grep '"procesadas"' "$1" | sed -E "s/.*\"$2\": ([0-9]+).*/\1/"; }
saldo() { q -c "select app.caja_saldo('$ORG', id) from app.caja where org_id='$ORG' and codigo='ING'"; }
n_ops() { q -c "select count(*) from app.operacion where org_id='$ORG' and idempotency_key = '$1'"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','ope-adm@test.local'), ('$AUX','ope-aux@test.local'), ('$ADM2','ope-adm2@test.local'), ('$CON','ope-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia operaciones'), ('$ORG2','Concurrencia operaciones 2');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX','AUX'), ('$ORG','$CON','CON'), ('$ORG2','$ADM2','ADM');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.plan_cuentas (id, org_id, codigo, nombre) values ('$P2','$ORG2','p2','P2');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
        select o, p, c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp
        from (values ('$ORG'::uuid, '$P0'::uuid), ('$ORG2'::uuid, '$P2'::uuid)) pl (o, p) cross join (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true),
          ('5','Gastos','deudora','gasto',false), ('51','Gasto','deudora','gasto',true)) c (codigo, nombre, nat, clase, imp);
      $(jwt $ADM) select public.abrir_gestion(2020);
      select public.configurar_serie('HR','Hojas',0); select public.configurar_serie('EG','Egresos',0); select public.configurar_serie('CB','Cambios',0);
      select public.guardar_caja('ING','Caja ingresos','ingresos','BOB','11');
      select public.guardar_concepto('HOJA','Hoja','ingreso_libre','HR',null,false,true);
      select public.guardar_concepto('SINREGLA','Sin regla','ingreso_libre','HR',null,false,true);
      select public.guardar_concepto('EGRESO','Egreso','egreso','EG',null,false,true);
      select public.guardar_concepto('EGRESO2','Egreso de otra serie','egreso','CB',null,false,true);
      select public.guardar_regla('HOJA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('EGRESO','salida',null,'2020-01-01','[{\"lado\":\"debe\",\"cuenta\":\"51\",\"importe\":\"total\"},{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"}]');
      select public.guardar_concepto('TARIFA','Con tarifa','ingreso_libre','HR',null,false,true,false,'{ADM,CON,AUX}');
      $(jwt $CON) select public.guardar_tarifa('TARIFA','2020-01-01',10); $(jwt $ADM)
      select public.guardar_concepto('NUEVO','Nuevo','ingreso_libre','HR',null,false,true);
      select public.guardar_regla('TARIFA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('EGRESO2','salida',null,'2020-01-01','[{\"lado\":\"debe\",\"cuenta\":\"51\",\"importe\":\"total\"},{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"}]');
      $(jwt $ADM2) select public.abrir_gestion(2020);
      select public.configurar_serie('HR','Hojas',0);
      select public.guardar_caja('ING','Caja ingresos','ingresos','BOB','11');
      select public.guardar_concepto('HOJA','Hoja','ingreso_libre','HR',null,false,true);
      select public.guardar_regla('HOJA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');" >/dev/null
q -c "begin; $(reg $ADM k-fondeo entrada HOJA 2020-06-01 100 0) commit;" >/dev/null
comprobar "fondeo: la caja parte con saldo 100" 100.00 "$(saldo)"

# ---------------------------------------------------------------- (a) COMMIT real con rol authenticated y JWT de AUX
q <<SQL >"$OUT/a.out" 2>"$OUT/a.err" && echo ok >"$OUT/a.res" || echo fail >"$OUT/a.res"
create function pg_temp.w(p_clave text) returns uuid language sql security definer set search_path = ''
as \$\$ select app.registrar_operacion(('{"idempotency_key":"' || p_clave || '","sentido":"entrada","caja":"ING","fecha":"2020-06-15","lineas":[{"concepto":"HOJA","importe":10}]}')::jsonb) \$\$;
grant execute on function pg_temp.w(text) to authenticated;
begin;
set local role authenticated;
$(jwt $AUX)
select 'rol=' || app.rol_actual();
select pg_temp.w('k-aux');
commit;
SQL
comprobar "(a) COMMIT con authenticated y AUX termina bien" ok "$(cat "$OUT/a.res")"
comprobar "(a) el contexto era AUX" "rol=AUX" "$(grep '^rol=' "$OUT/a.out" || true)"
comprobar "(a) la operación quedó con su asiento de 2 líneas, hecha por AUX" "1/2/$AUX" \
  "$(q -c "select count(distinct o.id) || '/' || count(l.n) || '/' || min(o.creado_por::text) from app.operacion o join app.asiento a on a.operacion_id = o.id join app.asiento_linea l on l.asiento_id = a.id where o.org_id='$ORG' and o.idempotency_key = 'k-aux'")"
comprobar "(a) saldo 110" 110.00 "$(saldo)"

# ---------------------------------------------------------------- (b) dos egresos simultáneos que juntos superan el saldo
# Saldo 110: dos egresos de 70 de series distintas (EG y CB: la serie no los serializa). El primero retiene la caja (FOR UPDATE)
# hasta su COMMIT; el segundo espera y, al despertar, ve el saldo real.
sesion b1 "begin; $(reg $ADM k-b1 salida EGRESO 2020-06-16 70 3) commit;"
esperar_sleep "k-b1"
sesion b2 "begin; $(reg $ADM k-b2 salida EGRESO2 2020-06-16 70 0) commit;"
esperar_bloqueo "k-b2" && ok "(b) el segundo egreso quedó esperando a la caja" || fallo "(b) el segundo egreso no esperó"
wait
comprobar "(b) el primero se registra" ok "$(cat "$OUT/b1.res")"
comprobar "(b) el segundo es rechazado" fail "$(cat "$OUT/b2.res")"
grep -q 'saldo insuficiente en la caja ING' "$OUT/b2.err" && ok "(b) con el motivo de VAL-01" || fallo "(b) motivo inesperado: $(cat "$OUT/b2.err")"
comprobar "(b) la caja quedó en 40, nunca negativa" 40.00 "$(saldo)"
comprobar "(b) solo hay una operación de los egresos" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and idempotency_key in ('k-b1','k-b2')")"
# Dos egresos que sí caben (20 + 20) se serializan sin error.
sesion b3 "begin; $(reg $ADM k-b3 salida EGRESO 2020-06-16 20 2) commit;"
esperar_sleep "k-b3"
sesion b4 "begin; $(reg $ADM k-b4 salida EGRESO2 2020-06-16 20 0) commit;"
wait
comprobar "(b) dos egresos que caben terminan bien" "ok ok" "$(cat "$OUT/b3.res") $(cat "$OUT/b4.res")"
comprobar "(b) saldo 0" 0.00 "$(saldo)"
comprobar "(b) números de cada serie consecutivos sin repetir" "CB:1/EG:1,2" "$(q -c "select string_agg(serie || ':' || n, '/' order by serie) from (select serie, string_agg(numero::text, ',' order by numero) n from app.operacion where org_id='$ORG' and serie in ('EG','CB') group by serie) x")"
q -c "begin; $(reg $ADM k-b5 entrada HOJA 2020-06-17 100 0) commit;" >/dev/null

# ---------------------------------------------------------------- (c) la misma idempotency_key en paralelo
HOJA_N=$(q -c "select ultimo from app.serie where org_id='$ORG' and codigo='HR'")
sesion c1 "begin; $(reg $ADM k-c entrada HOJA 2020-06-18 50 3) commit;"
esperar_sleep "k-c"
sesion c2 "begin; $(reg $ADM k-c entrada HOJA 2020-06-18 50 0) commit;"
esperar_bloqueo "k-c" && ok "(c) la segunda sesión espera a la primera (candado de la clave)" || fallo "(c) la segunda sesión no esperó"
wait
comprobar "(c) ambas terminan bien" "ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
comprobar "(c) devuelven la misma operación" "$(grep -E '^[0-9a-f]{8}-' "$OUT/c1.out" | head -1)" "$(grep -E '^[0-9a-f]{8}-' "$OUT/c2.out" | head -1)"
comprobar "(c) una sola operación con esa clave" 1 "$(n_ops k-c)"
comprobar "(c) la serie HR avanzó una sola vez" "$((HOJA_N + 1))" "$(q -c "select ultimo from app.serie where org_id='$ORG' and codigo='HR'")"
comprobar "(c) y hay un solo asiento" 1 "$(q -c "select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.org_id='$ORG' and o.idempotency_key='k-c'")"
# Misma clave con datos distintos en paralelo: la segunda recibe el error.
sesion c3 "begin; $(reg $ADM k-c2 entrada HOJA 2020-06-18 50 3) commit;"
esperar_sleep "k-c2"
sesion c4 "begin; $(reg $ADM k-c2 entrada HOJA 2020-06-18 51 0) commit;"
wait
comprobar "(c) misma clave con otros datos: gana la primera, la otra falla" "ok fail" "$(cat "$OUT/c3.res") $(cat "$OUT/c4.res")"
grep -q 'ya se usó con otros datos' "$OUT/c4.err" && ok "(c) con el motivo de la regla" || fallo "(c) motivo inesperado: $(cat "$OUT/c4.err")"

# ---------------------------------------------------------------- (d) dos contabilizar_pendientes en paralelo
for i in 1 2 3 4 5 6; do q -c "begin; $(reg $ADM k-d$i entrada SINREGLA 2020-07-10 1 0) commit;" >/dev/null; done
comprobar "(d) 6 operaciones quedan pendientes (sin regla)" 6 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
q -c "$(jwt $ADM) select public.guardar_regla('SINREGLA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');" >/dev/null
AS_ANTES=$(q -c "select count(*) from app.asiento where org_id='$ORG'")
# d1: lotes de 3; A retiene sus 3 operaciones; B salta lo bloqueado, toma las otras 3 y espera la serie AS.
sesion d1 "begin; $(jwt $ADM) select public.contabilizar_pendientes(3); select pg_sleep(3); commit;"
esperar_sleep "contabilizar_pendientes(3)"
sesion d2 "begin; $(jwt $ADM) select public.contabilizar_pendientes(3); commit;"
wait
comprobar "(d) ambas terminan bien" "ok ok" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
comprobar "(d) A procesa y contabiliza 3, y ve las otras 3 pendientes" "3/3/3" "$(campo "$OUT/d1.out" procesadas)/$(campo "$OUT/d1.out" contabilizadas)/$(campo "$OUT/d1.out" pendientes)"
comprobar "(d) B salta lo bloqueado y contabiliza las otras 3" 3 "$(campo "$OUT/d2.out" contabilizadas)"
comprobar "(d) seis asientos nuevos, uno por operación" "$((AS_ANTES + 6))/6" \
  "$(q -c "select count(*) from app.asiento where org_id='$ORG'")/$(q -c "select count(distinct operacion_id) from app.asiento a where a.org_id='$ORG' and a.operacion_id in (select id from app.operacion where idempotency_key like 'k-d%')")"
comprobar "(d) números AS sin repetir" 0 "$(q -c "select count(*) from (select numero from app.asiento where org_id='$ORG' group by numero having count(*) > 1) x")"
comprobar "(d) sin pendientes" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
# d2: con el lote por defecto, la segunda sesión no encuentra nada libre.
# Para tener pendientes sin intentar se registra con p_contabilizar = false.
for i in 1 2 3; do q -c "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"k-g$i\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"2020-07-12\",\"lineas\":[{\"concepto\":\"HOJA\",\"importe\":1}]}', false); commit;" >/dev/null; done
comprobar "(d) 3 pendientes sin intentar" 3 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
sesion d3 "begin; $(jwt $ADM) select public.contabilizar_pendientes(); select pg_sleep(3); commit;"
esperar_sleep "contabilizar_pendientes()"
sesion d4 "begin; $(jwt $ADM) select public.contabilizar_pendientes(); commit;"
wait
comprobar "(d) con el lote por defecto A contabiliza las 3" 3 "$(campo "$OUT/d3.out" contabilizadas)"
comprobar "(d) y B no encuentra nada libre" 0 "$(campo "$OUT/d4.out" procesadas)"
comprobar "(d) un asiento por operación" 0 "$(q -c "select count(*) from (select operacion_id from app.asiento where org_id='$ORG' and operacion_id is not null group by operacion_id having count(*) > 1) x")"

# ---------------------------------------------------------------- (e) registrar mientras se cambia el estado del periodo
cambiar() { echo "$(jwt $ADM) select public.cambiar_estado_periodo((select id from app.periodo where org_id='$ORG' and fecha_inicio='$1'), '$2'); select pg_sleep($3);"; }
estado() { q -c "select estado from app.periodo where org_id='$ORG' and fecha_inicio='$1'"; }
# e1: el registro llega primero; el cambio de estado espera (FOR SHARE vs FOR UPDATE) y la operación queda en el periodo.
sesion e1a "begin; $(reg $ADM k-p1 entrada HOJA 2020-09-15 5 3) commit;"
esperar_sleep "k-p1"
sesion e1b "begin; $(cambiar 2020-09-01 en_revision 0) commit;"
esperar_bloqueo "cambiar_estado_periodo" && ok "(e1) el cambio de estado esperó al registro" || fallo "(e1) el cambio de estado no esperó"
wait
comprobar "(e1) registro y cambio terminan bien" "ok ok" "$(cat "$OUT/e1a.res") $(cat "$OUT/e1b.res")"
comprobar "(e1) la operación quedó en el periodo, que pasó a en_revision" "1/en_revision" "$(n_ops k-p1)/$(estado 2020-09-01)"
# e2: el cambio de estado llega primero; el registro espera y, al despertar, ve el periodo en revisión y se rechaza.
sesion e2b "begin; $(cambiar 2020-10-01 en_revision 3) commit;"
esperar_sleep "fecha_inicio='2020-10-01'"
sesion e2a "begin; $(reg $ADM k-p2 entrada HOJA 2020-10-15 5 0) commit;"
esperar_bloqueo "k-p2" && ok "(e2) el registro esperó al cambio de estado" || fallo "(e2) el registro no esperó"
wait
comprobar "(e2) el registro es rechazado" fail "$(cat "$OUT/e2a.res")"
grep -q 'el periodo de la fecha 2020-10-15 está en_revision' "$OUT/e2a.err" && ok "(e2) con el motivo de la regla" || fallo "(e2) motivo inesperado: $(cat "$OUT/e2a.err")"
comprobar "(e2) no quedó operación" 0 "$(n_ops k-p2)"
# e3: contabilizar llega primero (retiene el periodo); el cierre espera y, al despertar, no encuentra pendientes.
q -c "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"k-p3\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"2020-11-15\",\"lineas\":[{\"concepto\":\"HOJA\",\"importe\":5}]}', false); commit;" >/dev/null
comprobar "(e3) una pendiente en noviembre" 1 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG' and fecha = '2020-11-15'")"
sesion e3a "begin; $(jwt $ADM) select public.contabilizar_pendientes(); select pg_sleep(3); commit;"
esperar_sleep "contabilizar_pendientes()"
sesion e3b "begin; $(cambiar 2020-11-01 en_revision 0) $(cambiar 2020-11-01 cerrado 0) commit;"
esperar_bloqueo "cambiar_estado_periodo" && ok "(e3) el cierre esperó a contabilizar" || fallo "(e3) el cierre no esperó"
wait
comprobar "(e3) contabilizar y cierre terminan bien" "ok ok" "$(cat "$OUT/e3a.res") $(cat "$OUT/e3b.res")"
comprobar "(e3) el periodo quedó cerrado y sin pendientes" "cerrado/0" "$(estado 2020-11-01)/$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG' and fecha = '2020-11-15'")"
# e4: el cierre llega primero (periodo en revisión, con una pendiente): contabilizar no puede y la operación queda pendiente; el cierre se rechaza.
q -c "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"k-p4\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"2020-12-15\",\"lineas\":[{\"concepto\":\"HOJA\",\"importe\":5}]}', false); commit;" >/dev/null
sesion e4b "begin; $(cambiar 2020-12-01 en_revision 3) commit;"
esperar_sleep "fecha_inicio='2020-12-01'"
sesion e4a "begin; $(jwt $ADM) select public.contabilizar_pendientes(); commit;"
esperar_bloqueo "contabilizar_pendientes" && ok "(e4) contabilizar esperó al cambio de estado" || fallo "(e4) contabilizar no esperó"
wait
comprobar "(e4) ambas terminan bien" "ok ok" "$(cat "$OUT/e4b.res") $(cat "$OUT/e4a.res")"
comprobar "(e4) la operación sigue pendiente con su motivo" "1/1" \
  "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG' and fecha = '2020-12-15'")/$(q -c "select count(*) from app.operacion_motivo m join app.operacion o on o.id = m.operacion_id where o.org_id='$ORG' and o.fecha = '2020-12-15' and m.motivo like '%en_revision%'")"
if q -c "$(jwt $ADM) select public.cambiar_estado_periodo((select id from app.periodo where org_id='$ORG' and fecha_inicio='2020-12-01'), 'cerrado');" >/dev/null 2>"$OUT/e4c.err"; then
  fallo "(e4) el cierre con una pendiente debió rechazarse"
else
  grep -q 'operaciones pendientes' "$OUT/e4c.err" && ok "(e4) el cierre con pendientes se rechaza" || fallo "(e4) motivo inesperado: $(cat "$OUT/e4c.err")"
fi

# ---------------------------------------------------------------- (f) doble anulación simultánea
ORIG=$(q -c "select id from app.operacion where org_id='$ORG' and idempotency_key='k-b5'")
for i in 1 2; do
  sesion "f$i" "begin; $(jwt $ADM) select app.anular_operacion('$ORIG', '2020-06-20', 'anulación $i'); select pg_sleep(1.5); commit;"
done
wait
comprobar "(f) exactamente una anulación gana" 1 "$(cat "$OUT"/f?.res | grep -c '^ok$' || true)"
comprobar "(f) la otra recibe «ya fue anulada»" 1 "$(cat "$OUT"/f?.err | grep -c 'ya fue anulada' || true)"
comprobar "(f) queda una sola anulación" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and revierte_a='$ORIG'")"

# ---------------------------------------------------------------- (g) registrar mientras se activa el primer plan (org sin plan)
# g1: el registro llega primero (queda pendiente: no hay plan); la activación espera el candado del plan y, al despertar, ve la operación.
sesion g1a "begin; $(jwt $ADM2) select app.registrar_operacion('{\"idempotency_key\":\"k-g1\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"2020-03-10\",\"lineas\":[{\"concepto\":\"HOJA\",\"importe\":5}]}'); select pg_sleep(3); commit;"
esperar_sleep "k-g1"
sesion g1b "begin; $(jwt $ADM2) select public.activar_plan('$P2', '2020-04-01'); commit;"
esperar_bloqueo "activar_plan" && ok "(g1) la activación esperó al registro" || fallo "(g1) la activación no esperó"
wait
comprobar "(g1) el registro termina bien" ok "$(cat "$OUT/g1a.res")"
comprobar "(g1) la activación es rechazada" fail "$(cat "$OUT/g1b.res")"
grep -q 'hay operaciones desde el 2020-03-10' "$OUT/g1b.err" && ok "(g1) con el motivo de la regla" || fallo "(g1) motivo inesperado: $(cat "$OUT/g1b.err")"
# g2: la activación llega primero; el registro espera, ve el plan nuevo y se contabiliza de inmediato.
sesion g2b "begin; $(jwt $ADM2) select public.activar_plan('$P2', '2020-01-01'); select pg_sleep(3); commit;"
esperar_sleep "'2020-01-01'"
sesion g2a "begin; $(jwt $ADM2) select app.registrar_operacion('{\"idempotency_key\":\"k-g2\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"2020-03-11\",\"lineas\":[{\"concepto\":\"HOJA\",\"importe\":6}]}'); commit;"
esperar_bloqueo "k-g2" && ok "(g2) el registro esperó a la activación" || fallo "(g2) el registro no esperó"
wait
comprobar "(g2) activación y registro terminan bien" "ok ok" "$(cat "$OUT/g2b.res") $(cat "$OUT/g2a.res")"
comprobar "(g2) la operación nació contabilizada con el plan recién activado" 1 \
  "$(q -c "select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.org_id='$ORG2' and o.idempotency_key = 'k-g2'")"


# ---------------------------------------------------------------- (h) ajuste sobre una cuenta de caja mientras otra sesión registra y contabiliza
# h1 retiene la caja (registrar, FOR UPDATE) y pide la serie AS después (contabilizar). h2 es un asiento sin operación sobre la cuenta
# de la caja: insertar_asiento toma la caja (FOR SHARE) ANTES de la serie AS. Sin ese orden, h2 tomaría AS y esperaría a la caja mientras
# h1 espera a AS (deadlock); con él, h2 espera a la caja y termina con el error de negocio.
sesion h1 "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"k-bh\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"2020-06-25\",\"lineas\":[{\"concepto\":\"HOJA\",\"importe\":5}]}', false); select pg_sleep(3); select app.contabilizar_operacion((select id from app.operacion where org_id='$ORG' and idempotency_key='k-bh')); commit;"
esperar_sleep "k-bh"
sesion h2 "begin; $(jwt $ADM) select app.crear_asiento('2020-06-25', 'ajuste', 'ajuste sobre la caja', '[{\"cuenta\":\"11\",\"debe\":5},{\"cuenta\":\"41\",\"haber\":5}]'); commit;"
esperar_bloqueo "crear_asiento" && ok "(h) el asiento sin operación esperó a la caja (antes de tomar la serie AS)" || fallo "(h) el asiento no esperó a la caja"
wait
comprobar "(h) registrar y contabilizar termina bien" ok "$(cat "$OUT/h1.res")"
comprobar "(h) el ajuste sobre la caja es rechazado" fail "$(cat "$OUT/h2.res")"
grep -q 'solo recibe líneas de una operación' "$OUT/h2.err" && ok "(h) con el error de negocio" || fallo "(h) motivo inesperado: $(cat "$OUT/h2.err")"
grep -qi 'deadlock' "$OUT/h2.err" "$OUT/h1.err" && fallo "(h) hubo deadlock" || ok "(h) sin deadlock"
comprobar "(h) la operación quedó contabilizada" 1 "$(q -c "select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.org_id='$ORG' and o.idempotency_key='k-bh'")"

# ---------------------------------------------------------------- (i) anular una pendiente y contabilizarla a la vez (A4)
pend() { q -c "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"$1\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"$2\",\"lineas\":[{\"concepto\":\"HOJA\",\"importe\":5}]}', false); commit;" >/dev/null; q -c "select id from app.operacion where org_id='$ORG' and idempotency_key='$1'"; }
# i1: contabilizar llega primero y retiene el original; anular (otro mes) espera, ve el asiento y entonces es válida (nace contabilizada).
ID1=$(pend k-i1 2020-07-20)
sesion i1a "begin; $(jwt $ADM) select app.contabilizar_operacion('$ID1'); select pg_sleep(3); commit;"
esperar_sleep "contabilizar_operacion('$ID1')"
sesion i1b "begin; $(jwt $ADM) select app.anular_operacion('$ID1', '2020-08-03', 'otro mes'); commit;"
esperar_bloqueo "$ID1" && ok "(i1) la anulación esperó al original" || fallo "(i1) la anulación no esperó"
wait
comprobar "(i1) ambas terminan bien" "ok ok" "$(cat "$OUT/i1a.res") $(cat "$OUT/i1b.res")"
comprobar "(i1) original y anulación contabilizadas, la anulación revierte al original" "2/1" \
  "$(q -c "select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.org_id='$ORG' and (o.id = '$ID1' or o.revierte_a = '$ID1')")/$(q -c "select count(*) from app.asiento r join app.asiento o on o.id = r.revierte_a where o.operacion_id = '$ID1'")"
# i2: anular (mismo mes) llega primero; contabilizar el original espera, ve la anulación y no hace nada: el par queda cancelado.
ID2=$(pend k-i2 2020-07-21)
sesion i2a "begin; $(jwt $ADM) select app.anular_operacion('$ID2', '2020-07-25', 'mismo mes'); select pg_sleep(3); commit;"
esperar_sleep "anular_operacion('$ID2'"
sesion i2b "begin; $(jwt $ADM) select app.contabilizar_operacion('$ID2'); commit;"
esperar_bloqueo "$ID2" && ok "(i2) contabilizar esperó a la anulación" || fallo "(i2) contabilizar no esperó"
wait
comprobar "(i2) ambas terminan bien" "ok ok" "$(cat "$OUT/i2a.res") $(cat "$OUT/i2b.res")"
comprobar "(i2) sin asientos y sin pendientes: el par quedó cancelado" "0/0" \
  "$(q -c "select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.org_id='$ORG' and (o.id = '$ID2' or o.revierte_a = '$ID2')")/$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG' and (id = '$ID2' or revierte_a = '$ID2')")"

# ---------------------------------------------------------------- (j) guardar_tarifa contra registrar (concepto FOR UPDATE contra FOR SHARE)
gt() { echo "$(jwt $CON) select public.guardar_tarifa('TARIFA', '$1', $2); select pg_sleep(${3:-0});"; }
rt() { echo "$(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"$1\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"$2\",\"lineas\":[{\"concepto\":\"TARIFA\"}]}'); select pg_sleep(${3:-0});"; }
precio() { q -c "select l.precio from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.org_id='$ORG' and o.idempotency_key='$1'"; }
n_tarifas() { q -c "select count(*) from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.org_id='$ORG' and k.codigo='TARIFA'"; }
# j1: registrar llega primero y retiene el concepto; la tarifa del 1-ago, que cubriría la operación del 10-ago, espera, la ve y se rechaza.
sesion j1a "begin; $(rt k-j1 2020-08-10 3) commit;"
esperar_sleep "k-j1"
sesion j1b "begin; $(gt 2020-08-01 20) commit;"
esperar_bloqueo "guardar_tarifa" && ok "(j1) la tarifa esperó al registro" || fallo "(j1) la tarifa no esperó"
wait
comprobar "(j1) el registro termina bien con la tarifa de 10" ok/10.00 "$(cat "$OUT/j1a.res")/$(precio k-j1)"
comprobar "(j1) la tarifa es rechazada" fail "$(cat "$OUT/j1b.res")"
grep -q 'hay operaciones del concepto TARIFA' "$OUT/j1b.err" && ok "(j1) con el motivo de la regla" || fallo "(j1) motivo inesperado: $(cat "$OUT/j1b.err")"
comprobar "(j1) sigue una sola tarifa" 1 "$(n_tarifas)"
# j2: la tarifa llega primero; registrar espera y, al despertar, toma el precio nuevo.
sesion j2a "begin; $(gt 2020-08-20 15 3) commit;"
esperar_sleep "2020-08-20"
sesion j2b "begin; $(rt k-j2 2020-08-25 0) commit;"
esperar_bloqueo "k-j2" && ok "(j2) el registro esperó a la tarifa" || fallo "(j2) el registro no esperó"
wait
comprobar "(j2) ambas terminan bien" "ok ok" "$(cat "$OUT/j2a.res") $(cat "$OUT/j2b.res")"
comprobar "(j2) la operación tomó la tarifa nueva (15) y hay 2 tarifas" "15.00/2" "$(precio k-j2)/$(n_tarifas)"
# j3: registrar retiene el concepto (sin operaciones aún); cambiar su naturaleza espera, ve la operación al despertar y se rechaza.
sesion j3a "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"k-j3\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"2020-08-30\",\"lineas\":[{\"concepto\":\"NUEVO\",\"importe\":5}]}', false); select pg_sleep(3); commit;"
esperar_sleep "k-j3"
sesion j3b "begin; $(jwt $ADM) select public.guardar_concepto('NUEVO','Nuevo','ingreso_restringido','HR',null,false,true); commit;"
esperar_bloqueo "guardar_concepto" && ok "(j3) editar el concepto esperó al registro" || fallo "(j3) la edición no esperó"
wait
comprobar "(j3) el registro termina bien y la reclasificación es rechazada" "ok/fail" "$(cat "$OUT/j3a.res")/$(cat "$OUT/j3b.res")"
grep -q 'tiene operaciones: su naturaleza no cambia' "$OUT/j3b.err" && ok "(j3) con el motivo de la regla" || fallo "(j3) motivo inesperado: $(cat "$OUT/j3b.err")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: operaciones bajo concurrencia"
