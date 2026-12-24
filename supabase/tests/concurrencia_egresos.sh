#!/usr/bin/env bash
# OPE-02: egresos bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT de CON).
# Requiere la base local (pnpm db:start). Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos egresos simultáneos cuya suma supera el saldo: uno pasa y el otro recibe «saldo insuficiente»; la caja no queda en negativo
#  (b) dos egresos idénticos (mismo beneficiario) con claves distintas: el segundo recibe el aviso de duplicado y no se registra
#  (c) lo mismo con p_aceptar_duplicado: pasan los dos, sin repetir número
#  (d) doble clic: la misma clave en paralelo crea un solo egreso y devuelve el mismo resultado
#  (e) la pantalla que perdió la respuesta consulta su clave mientras el envío sigue en curso: espera y ve el egreso
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=dddddddd-0000-0000-0000-0000000000d1
ADM=dddddddd-0000-0000-0000-0000000000d2
CON=dddddddd-0000-0000-0000-0000000000d3
P0=dddddddd-0000-0000-0000-0000000000d5
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  q -c "begin;
    alter table app.asiento_linea disable trigger inmutable; alter table app.asiento disable trigger inmutable;
    alter table app.operacion_detalle disable trigger inmutable;
    alter table app.operacion_retencion disable trigger inmutable; alter table app.operacion_linea disable trigger inmutable;
    alter table app.operacion disable trigger inmutable;
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_detalle where org_id = '$ORG';
    delete from app.operacion_retencion where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    alter table app.asiento_linea enable always trigger inmutable; alter table app.asiento enable always trigger inmutable;
    alter table app.operacion_detalle enable always trigger inmutable;
    alter table app.operacion_retencion enable always trigger inmutable; alter table app.operacion_linea enable always trigger inmutable;
    alter table app.operacion enable always trigger inmutable;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.concepto where org_id = '$ORG'; delete from app.caja where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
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
# egreso <clave> <beneficiario> <importe> <aceptar> <pausa>: como CON, con pausa dentro de la transacción.
egreso() {
  echo "begin; set local role authenticated; $(jwt $CON) select public.registrar_egreso('$1',
    '{\"caja\":\"CAJ\",\"concepto\":\"MATER\",\"importe\":$3,\"beneficiario\":\"$2\",\"glosa\":\"Prueba de concurrencia\",\"respaldo\":\"Factura 1\"}'::jsonb, $4)::text;
    select pg_sleep(${5:-0}); commit;"
}
n_eg() { q -c "select count(*) from app.operacion where org_id='$ORG' and serie = 'EG' and revierte_a is null"; }
ultimo() { q -c "select ultimo from app.serie where org_id='$ORG' and codigo = 'EG'"; }
saldo() { q -c "select app.caja_saldo('$ORG', id) from app.caja where org_id='$ORG' and codigo = 'CAJ'"; }
# Reinicia el saldo de CAJ a 100 con una entrada libre (las operaciones son inmutables: se suma lo que falte).
fondear() { q -c "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"fondeo-$1\",\"sentido\":\"entrada\",\"caja\":\"CAJ\",\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":$2}]}'::jsonb); commit;" >/dev/null; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','egr-adm@test.local'), ('$CON','egr-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia egresos');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false from (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true),
          ('5','Gastos','deudora','gasto',false), ('51','Gasto','deudora','gasto',true)) c (codigo, nombre, nat, clase, imp);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from now())::int + 1) y;
      select public.configurar_serie('HR','Libre',0); select public.configurar_serie('EG','Egresos',0);
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','11');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,false,true);
      select public.guardar_concepto('MATER','Material','egreso','EG',null,false,true);
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('MATER','salida',null,'2020-01-01','[{\"lado\":\"debe\",\"cuenta\":\"51\",\"importe\":\"total\"},{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"}]');" >/dev/null
fondear a 100
comprobar "(fixture) la caja arranca con 100" "100.00" "$(saldo)"

# ---------------------------------------------------------------- (a) dos egresos cuya suma supera el saldo
sesion a1 "$(egreso a-1 'Proveedor Uno' 70 false 3)"
esperar_sleep "a-1"
sesion a2 "$(egreso a-2 'Proveedor Dos' 70 false 0)"
esperar_bloqueo "a-2" && ok "(a) el segundo egreso espera a la caja" || fallo "(a) el segundo egreso no esperó"
wait
comprobar "(a) uno pasa y el otro falla" "ok fail" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
grep -q 'saldo insuficiente en la caja CAJ' "$OUT/a2.err" && ok "(a) el perdedor recibe «saldo insuficiente»" || fallo "(a) mensaje inesperado: $(cat "$OUT/a2.err")"
comprobar "(a) un solo egreso, la caja en 30 y EG avanzó una vez" "1/30.00/1" "$(n_eg)/$(saldo)/$(ultimo)"

# ---------------------------------------------------------------- (b) mismo beneficiario, claves distintas
fondear b 1000
sesion b1 "$(egreso b-1 'Servicio Tiqueo' 10 false 3)"
esperar_sleep "b-1"
sesion b2 "$(egreso b-2 ' SERVICIO tiqueo ' 10 false 0)"
esperar_bloqueo "b-2" && ok "(b) el segundo envío espera a la caja" || fallo "(b) el segundo envío no esperó"
wait
comprobar "(b) ambas sesiones terminan bien" "ok ok" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res")"
grep -q '"duplicado": false' "$OUT/b1.out" && ok "(b) el primero registra" || fallo "(b) el primero no registró: $(cat "$OUT/b1.out")"
grep -q '"duplicado": true' "$OUT/b2.out" && ok "(b) el segundo recibe el aviso de duplicado" || fallo "(b) el segundo no recibió el aviso: $(cat "$OUT/b2.out")"
grep -q "\"numero\": $(( $(ultimo) ))" "$OUT/b2.out" && ok "(b) con el número del egreso previo" || fallo "(b) el previo no coincide: $(cat "$OUT/b2.out")"
comprobar "(b) solo se registró uno más (2 en total) y EG avanzó una vez" "2/2" "$(n_eg)/$(ultimo)"

# ---------------------------------------------------------------- (c) con p_aceptar_duplicado pasan los dos
sesion c1 "$(egreso c-1 'Otro Servicio' 10 true 3)"
esperar_sleep "c-1"
sesion c2 "$(egreso c-2 'Otro Servicio' 10 true 0)"
esperar_bloqueo "c-2" && ok "(c) el segundo espera a la caja" || fallo "(c) el segundo no esperó"
wait
comprobar "(c) pasan los dos" "ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
comprobar "(c) cuatro egresos y EG 4 sin repetir números" "4/4/4" "$(n_eg)/$(ultimo)/$(q -c "select count(distinct numero) from app.operacion where org_id='$ORG' and serie = 'EG'")"

# ---------------------------------------------------------------- (d) doble clic: la misma clave en paralelo
sesion d1 "$(egreso d-1 'Doble Clic' 5 false 3)"
esperar_sleep "d-1"
sesion d2 "$(egreso d-1 'Doble Clic' 5 false 0)"
esperar_bloqueo "d-1" && ok "(d) el segundo clic espera al primero" || fallo "(d) el segundo clic no esperó"
wait
comprobar "(d) ambas terminan bien" "ok ok" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
comprobar "(d) devuelven el mismo egreso" "$(grep '^{' "$OUT/d1.out")" "$(grep '^{' "$OUT/d2.out")"
comprobar "(d) una sola operación con esa clave" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and idempotency_key = 'egreso:d-1'")"

# ---------------------------------------------------------------- (e) egreso_por_clave durante un envío en curso
sesion e1 "$(egreso e-1 'Consulta Clave' 5 false 3)"
esperar_sleep "e-1"
sesion e2 "begin; set local role authenticated; $(jwt $CON) select public.egreso_por_clave('e-1')::text; commit;"
esperar_bloqueo "egreso_por_clave" && ok "(e) la consulta espera al envío en curso" || fallo "(e) la consulta no esperó"
wait
comprobar "(e) ambas terminan bien" "ok ok" "$(cat "$OUT/e1.res") $(cat "$OUT/e2.res")"
grep -q '"serie": "EG"' "$OUT/e2.out" && ok "(e) la consulta ve el egreso recién confirmado" || fallo "(e) la consulta no lo vio: $(cat "$OUT/e2.out")"
comprobar "(e) una sola operación con esa clave" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and idempotency_key = 'egreso:e-1'")"

# ---------------------------------------------------------------- final
cuadre() { q -c "select s.ops || '/' || s.mayor from app.caja k cross join lateral (select
    (select coalesce(sum(case o.sentido when 'entrada' then o.total else -o.total end), 0) from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id) as ops,
    (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = '$ORG'"; }
RES=$(cuadre)
comprobar "(final) caja = mayor" "${RES%%/*}" "${RES##*/}"
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
comprobar "(final) cada egreso tiene su detalle" "$(n_eg)" "$(q -c "select count(*) from app.operacion_detalle where org_id='$ORG'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: egresos bajo concurrencia"
