#!/usr/bin/env bash
# OPE-01 / AUX-03: otros ingresos bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos cobros idénticos (mismo vehículo y concepto) con claves distintas: el segundo recibe el aviso de duplicado y no se registra
#  (b) lo mismo con p_aceptar_duplicado: pasan los dos, sin repetir número
#  (c) doble clic: la misma clave en paralelo crea un solo ingreso y devuelve el mismo resultado
#  (d) la pantalla que perdió la respuesta consulta su clave mientras el envío sigue en curso: espera y ve el ingreso
#  (e) una transferencia del vehículo espera al cobro en curso: el recibo sale a nombre del titular de ese momento
#  (f) un cobro espera a una transferencia en curso: el titular se lee con el vehículo ya bloqueado, y es el nuevo
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=eeeeeeee-0000-0000-0000-0000000000e1
ADM=eeeeeeee-0000-0000-0000-0000000000e2
AUX=eeeeeeee-0000-0000-0000-0000000000e3
CON=eeeeeeee-0000-0000-0000-0000000000e4
P0=eeeeeeee-0000-0000-0000-0000000000e5
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  q -c "begin;
    alter table app.asiento_linea disable trigger inmutable; alter table app.asiento disable trigger inmutable;
    alter table app.operacion_detalle disable trigger inmutable; alter table app.operacion_retencion disable trigger inmutable; alter table app.operacion_linea disable trigger inmutable;
    alter table app.operacion disable trigger inmutable; alter table app.kardex_hoja disable trigger kardex_escritura;
    alter table app.kardex_cobro disable trigger kardex_escritura;
    alter table app.vehiculo_placa disable trigger historia; alter table app.titularidad disable trigger historia;
    alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_detalle where org_id = '$ORG'; delete from app.impresion where org_id = '$ORG'; delete from app.operacion_retencion where org_id = '$ORG';
    delete from app.kardex_hoja where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.titularidad where org_id = '$ORG'; delete from app.vehiculo_placa where org_id = '$ORG';
    delete from app.vehiculo where org_id = '$ORG'; delete from app.persona where org_id = '$ORG';
    alter table app.asiento_linea enable always trigger inmutable; alter table app.asiento enable always trigger inmutable;
    alter table app.operacion_detalle enable always trigger inmutable; alter table app.operacion_retencion enable always trigger inmutable; alter table app.operacion_linea enable always trigger inmutable;
    alter table app.operacion enable always trigger inmutable; alter table app.kardex_hoja enable always trigger kardex_escritura;
    alter table app.kardex_cobro enable always trigger kardex_escritura;
    alter table app.vehiculo_placa enable always trigger historia; alter table app.titularidad enable always trigger historia;
    alter table app.persona enable always trigger no_borrar; alter table app.vehiculo enable always trigger no_borrar;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.gestion_hojas where org_id = '$ORG'; delete from app.tarifa where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG'; delete from app.caja where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$AUX','$CON'); commit;" >/dev/null 2>&1 || true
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
# ingreso <clave> <vehículo> <aceptar> <pausa>: reposición como AUX, con pausa dentro de la transacción.
ingreso() {
  echo "begin; set local role authenticated; $(jwt $AUX) select public.registrar_ingreso('$1',
    '{\"concepto\":\"REPO\",\"importe\":25,\"fondo\":null,\"vehiculo_id\":\"$2\"}'::jsonb, $3)::text;
    select pg_sleep(${4:-0}); commit;"
}
n_in() { q -c "select count(*) from app.operacion where org_id='$ORG' and serie = 'MV' and revierte_a is null"; }
ultimo() { q -c "select ultimo from app.serie where org_id='$ORG' and codigo = 'MV'"; }
V1=$(printf 'eeeeeeee-0000-0000-0000-%012d' 101)

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','ing-adm@test.local'), ('$AUX','ing-aux@test.local'), ('$CON','ing-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia ingresos');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX','AUX'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false from (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true)) c (codigo, nombre, nat, clase, imp);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from now())::int + 1) y;
      select public.configurar_serie('MV','Reposiciones',0);
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','11');
      select public.guardar_concepto('REPO','Reposición','ingreso_restringido','MV',null,false,true,false,'{ADM,AUX}');
      $(jwt $CON) select public.guardar_tarifa('REPO','2020-01-01',25);
      select public.guardar_regla('REPO','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_persona(null,'CI-1','Titular Uno','1111111','natural');
      select public.guardar_persona(null,'CI-2','Titular Dos','2222222','natural');" >/dev/null
T1=$(q -c "select id from app.persona where org_id='$ORG' and codigo='CI-1'")
T2=$(q -c "select id from app.persona where org_id='$ORG' and codigo='CI-2'")
V1=$(q -c "$(jwt $ADM) select public.registrar_vehiculo('CV1','hoja_ruta',null,'7001CCC','$T1','2020-06-01')" | tail -1)
V2=$(q -c "$(jwt $ADM) select public.registrar_vehiculo('CV2','hoja_ruta',null,'7002CCC','$T1','2020-06-01')" | tail -1)

# ---------------------------------------------------------------- (a) mismo vehículo y concepto, claves distintas
sesion a1 "$(ingreso a-1 $V1 false 3)"
esperar_sleep "a-1"
sesion a2 "$(ingreso a-2 $V1 false 0)"
esperar_bloqueo "a-2" && ok "(a) el segundo cobro espera a la caja" || fallo "(a) el segundo cobro no esperó"
wait
comprobar "(a) ambas sesiones terminan bien" "ok ok" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
grep -q '"duplicado": false' "$OUT/a1.out" && ok "(a) el primero registra" || fallo "(a) el primero no registró: $(cat "$OUT/a1.out")"
grep -q '"duplicado": true' "$OUT/a2.out" && ok "(a) el segundo recibe el aviso de duplicado" || fallo "(a) el segundo no recibió el aviso: $(cat "$OUT/a2.out")"
grep -q "\"numero\": $(ultimo)" "$OUT/a2.out" && ok "(a) con el número del recibo previo" || fallo "(a) el previo no coincide: $(cat "$OUT/a2.out")"
comprobar "(a) se registró uno solo y MV avanzó una vez" "1/1" "$(n_in)/$(ultimo)"

# ---------------------------------------------------------------- (b) con p_aceptar_duplicado pasan los dos
sesion b1 "$(ingreso b-1 $V1 true 3)"
esperar_sleep "b-1"
sesion b2 "$(ingreso b-2 $V1 true 0)"
esperar_bloqueo "b-2" && ok "(b) el segundo espera a la caja" || fallo "(b) el segundo no esperó"
wait
comprobar "(b) pasan los dos" "ok ok" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res")"
comprobar "(b) tres recibos, MV 3, sin repetir números" "3/3/3" "$(n_in)/$(ultimo)/$(q -c "select count(distinct numero) from app.operacion where org_id='$ORG' and serie = 'MV'")"

# ---------------------------------------------------------------- (c) doble clic: la misma clave en paralelo
sesion c1 "$(ingreso c-1 $V1 true 3)"
esperar_sleep "c-1"
sesion c2 "$(ingreso c-1 $V1 true 0)"
esperar_bloqueo "c-1" && ok "(c) el segundo clic espera al primero" || fallo "(c) el segundo clic no esperó"
wait
comprobar "(c) ambas terminan bien" "ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
comprobar "(c) devuelven el mismo recibo" "$(grep '^{' "$OUT/c1.out")" "$(grep '^{' "$OUT/c2.out")"
comprobar "(c) una sola operación con esa clave" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and idempotency_key = 'ingreso:c-1'")"

# ---------------------------------------------------------------- (d) ingreso_por_clave durante un envío en curso
sesion d1 "$(ingreso d-1 $V1 true 3)"
esperar_sleep "d-1"
sesion d2 "begin; set local role authenticated; $(jwt $AUX) select public.ingreso_por_clave('d-1')::text; commit;"
esperar_bloqueo "ingreso_por_clave" && ok "(d) la consulta espera al envío en curso" || fallo "(d) la consulta no esperó"
wait
comprobar "(d) ambas terminan bien" "ok ok" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
grep -q '"serie": "MV"' "$OUT/d2.out" && ok "(d) la consulta ve el ingreso recién confirmado" || fallo "(d) la consulta no lo vio: $(cat "$OUT/d2.out")"

# ---------------------------------------------------------------- (e) transferencia durante un cobro
sesion e1 "$(ingreso e-1 $V1 true 3)"
esperar_sleep "e-1"
sesion e2 "begin; $(jwt $ADM) set local role authenticated; select public.transferir_vehiculo('$V1', '$T2', null, 'prueba de concurrencia'); commit;"
esperar_bloqueo "transferir_vehiculo" && ok "(e) la transferencia espera al cobro" || fallo "(e) la transferencia no esperó"
wait
comprobar "(e) ambas terminan bien" "ok ok" "$(cat "$OUT/e1.res") $(cat "$OUT/e2.res")"
comprobar "(e) el recibo sale a nombre del titular de ese momento" "$T1" "$(q -c "select persona_id from app.operacion where org_id='$ORG' and idempotency_key = 'ingreso:e-1'")"
sesion e3 "$(ingreso e-1 $V1 true 0)"
wait
comprobar "(e) el reintento tras la transferencia devuelve el mismo recibo, no uno nuevo ni un error" "ok" "$(cat "$OUT/e3.res")"
comprobar "(e) sigue una sola operación con esa clave" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and idempotency_key = 'ingreso:e-1'")"

# ---------------------------------------------------------------- (f) cobro durante una transferencia
# La transferencia retiene el vehículo; el cobro espera ahí y, al despertar, lee el titular nuevo (sin el bloqueo leería el viejo).
sesion f1 "begin; $(jwt $ADM) set local role authenticated; select public.transferir_vehiculo('$V2', '$T2', null, 'prueba f'); select pg_sleep(3); commit;"
esperar_sleep "prueba f"
sesion f2 "$(ingreso f-2 $V2 true 0)"
esperar_bloqueo "f-2" && ok "(f) el cobro espera a la transferencia" || fallo "(f) el cobro no esperó"
wait
comprobar "(f) ambas terminan bien" "ok ok" "$(cat "$OUT/f1.res") $(cat "$OUT/f2.res")"
comprobar "(f) el recibo sale a nombre del titular nuevo" "$T2" "$(q -c "select persona_id from app.operacion where org_id='$ORG' and idempotency_key = 'ingreso:f-2'")"

# ---------------------------------------------------------------- final
cuadre() { q -c "select s.ops || '/' || s.mayor from app.caja k cross join lateral (select
    (select coalesce(sum(case o.sentido when 'entrada' then o.total else -o.total end), 0) from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id) as ops,
    (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = '$ORG'"; }
RES=$(cuadre)
comprobar "(final) caja = mayor" "${RES%%/*}" "${RES##*/}"
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
comprobar "(final) cada ingreso tiene su detalle" "$(n_in)" "$(q -c "select count(*) from app.operacion_detalle where org_id='$ORG'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: ingresos bajo concurrencia"
