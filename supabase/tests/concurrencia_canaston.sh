#!/usr/bin/env bash
# CAN-01: cuota y entrega del Canastón bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos cobros de la misma cuota (dos vehículos del mismo socio): pasa uno solo
#  (b) un marcado de «pagado antes del sistema» espera al cobro en curso y no duplica
#  (c) un cobro espera al marcado en curso y se rechaza
#  (d) dos entregas del mismo vehículo: pasa una sola
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=abababab-0000-0000-0000-0000000000e1
ADM=abababab-0000-0000-0000-0000000000e2
AUX=abababab-0000-0000-0000-0000000000e3
CON=abababab-0000-0000-0000-0000000000e4
P0=abababab-0000-0000-0000-0000000000e5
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
    alter table app.canaston_entrega disable trigger inmutable; alter table app.requisito_previo disable trigger inmutable;
    delete from app.canaston_entrega where org_id = '$ORG'; delete from app.requisito_previo where org_id = '$ORG'; delete from app.hoja_previa where org_id = '$ORG';
    alter table app.canaston_entrega enable always trigger inmutable; alter table app.requisito_previo enable always trigger inmutable;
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
TOPE_DEF=
cleanup() { [ -z "$TOPE_DEF" ] || q -c "$TOPE_DEF" >/dev/null 2>&1; limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar
# La carga del sistema anterior llega hasta la gestión 2026 (233 lo prueba): aquí se abre el tope para armar semanas cumplidas sea cual sea la fecha.
TOPE_DEF=$(q -c "select pg_get_functiondef('app.ultima_gestion_previa()'::regprocedure)")
q -c "create or replace function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as \$\$ select 2200 \$\$" >/dev/null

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
# cobro <clave> <vehículo> <concepto> <gestión> <pausa>: cuota o Pro-Canastón como AUX, con pausa dentro de la transacción.
cobro() {
  echo "begin; set local role authenticated; $(jwt $AUX) select public.registrar_ingreso('$1',
    '{\"concepto\":\"$3\",\"importe\":100,\"fondo\":null,\"vehiculo_id\":\"$2\",\"gestion\":$4}'::jsonb, true)::text;
    select pg_sleep(${5:-0}); commit;"
}
como_con() { echo "begin; set local role authenticated; $(jwt $CON) select $1; select pg_sleep(${2:-0}); commit;"; }
cobros() { q -c "select count(*) from app.operacion o join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id where o.org_id='$ORG' and l.gestion = $1 and o.revierte_a is null"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','can-adm@test.local'), ('$AUX','can-aux@test.local'), ('$CON','can-con@test.local');
      -- «created_at» de mañana: se puede marcar lo anterior al sistema también el día en que empieza la gestión.
      insert into app.org (id, nombre, created_at) values ('$ORG','Concurrencia Canaston', now() + interval '1 day');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX','AUX'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false from (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true)) c (codigo, nombre, nat, clase, imp);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from now())::int + 1) y;
      select public.configurar_serie('IN','Ingresos',0);
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','11');
      select public.guardar_concepto(c, c, 'ingreso_restringido','IN',null,false,true,false,'{ADM,AUX}') from unnest(array['CUOTA','PRO']) c;
      $(jwt $CON) select public.guardar_tarifa(c,'2020-01-01',100) from unnest(array['CUOTA','PRO']) c;
      select public.guardar_regla(c,'entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]') from unnest(array['CUOTA','PRO']) c;
      select public.fijar_requisito_concepto('CUOTA','cuota_sindical');
      select public.fijar_requisito_concepto('PRO','pro_canaston');
      $(jwt $ADM) select public.guardar_concepto('MULTA','Multa','ingreso_libre','IN',null,true,true);
      select public.guardar_regla('MULTA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.fijar_requisito_concepto('MULTA','multa');
      select public.guardar_persona(null,'CI-1','Titular Uno','1111111','natural');" >/dev/null
T1=$(q -c "select id from app.persona where org_id='$ORG' and codigo='CI-1'")
V1=$(q -c "$(jwt $ADM) select public.registrar_vehiculo('CV1','hoja_ruta',null,'7101CCC','$T1','2020-06-01')" | tail -1)
V2=$(q -c "$(jwt $ADM) select public.registrar_vehiculo('CV2','hoja_ruta',null,'7102CCC','$T1','2020-06-01')" | tail -1)
G=$(q -c "select app.gestion_en_curso('$ORG', app.hoy('$ORG'))")

# ---------------------------------------------------------------- (a) la misma cuota, dos veces a la vez
sesion a1 "$(cobro a-1 $V1 CUOTA $G 3)"
esperar_sleep "a-1"
sesion a2 "$(cobro a-2 $V2 CUOTA $G 0)"
esperar_bloqueo "a-2" && ok "(a) el segundo cobro espera" || fallo "(a) el segundo cobro no esperó"
wait
comprobar "(a) pasa el primero y el segundo no" "ok fail" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
grep -q "ya pagó la cuota sindical" "$OUT/a2.err" && ok "(a) el segundo se rechaza porque ya pagó" || fallo "(a) otro error: $(cat "$OUT/a2.err")"
comprobar "(a) un solo cobro" 1 "$(cobros $G)"

# ---------------------------------------------------------------- (b) marcar mientras se cobra (el marcado no toma la caja: solo el candado del socio lo frena)
sesion b1 "$(cobro b-1 $V1 PRO $G 3)"
esperar_sleep "b-1"
sesion b2 "$(como_con "public.marcar_requisito_previo(array['$T1']::uuid[], $G, 'pro_canaston', 'marca b')")"
esperar_bloqueo "marca b" && ok "(b) el marcado espera al cobro" || fallo "(b) el marcado no esperó"
wait
comprobar "(b) ambas terminan bien" "ok ok" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res")"
comprobar "(b) no queda una marca sobre lo ya cobrado" 0 "$(q -c "select count(*) from app.requisito_previo where org_id='$ORG'")"

# ---------------------------------------------------------------- (c) cobrar mientras se marca (gestión anterior)
sesion c1 "$(como_con "public.marcar_requisito_previo(array['$T1']::uuid[], $((G - 1)), 'cuota_sindical', 'marca c')" 3)"
esperar_sleep "marca c"
sesion c2 "$(cobro c-2 $V1 CUOTA $((G - 1)) 0)"
esperar_bloqueo "c-2" && ok "(c) el cobro espera al marcado" || fallo "(c) el cobro no esperó"
wait
comprobar "(c) el marcado pasa y el cobro no" "ok fail" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
grep -q "marcado como pagado antes del sistema" "$OUT/c2.err" && ok "(c) rechazado por la marca" || fallo "(c) otro error: $(cat "$OUT/c2.err")"

# ---------------------------------------------------------------- (d) dos entregas del mismo vehículo
q -c "$(jwt $CON) select public.guardar_hojas_previas('$V1', $G, 52, false, 'sistema anterior')" >/dev/null
entregar() { como_con "public.entregar_canaston('$V1', $G, '$1')::text" "$2"; }
sesion d1 "$(entregar 'entrega uno' 3)"
esperar_sleep "entrega uno"
sesion d2 "$(entregar 'entrega dos' 0)"
esperar_bloqueo "entrega dos" && ok "(d) la segunda entrega espera" || fallo "(d) la segunda entrega no esperó"
wait
comprobar "(d) pasa la primera y la segunda no" "ok fail" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
grep -q "ya se entregó" "$OUT/d2.err" && ok "(d) rechazada porque ya se entregó" || fallo "(d) otro error: $(cat "$OUT/d2.err")"
comprobar "(d) una sola entrega" 1 "$(q -c "select count(*) from app.canaston_entrega where org_id='$ORG'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: Canastón bajo concurrencia"
