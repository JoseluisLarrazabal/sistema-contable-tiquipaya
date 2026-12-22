#!/usr/bin/env bash
# BAN-01 y FX-01: traspasos y tipo de cambio bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT de CON).
# Requiere la base local (pnpm db:start). Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos traspasos simultáneos por más del saldo de la caja: uno pasa y el otro recibe «saldo insuficiente»; ni la caja ni el banco quedan en negativo
#  (b) traspasos cruzados caja→banco y banco→caja lanzados a la vez, varias rondas: sin interbloqueo y todos pasan
#  (c) doble clic: la misma clave en paralelo crea un solo traspaso y devuelve el mismo resultado
#  (d) corregir la tasa mientras un traspaso en dólares espera a leerla: el traspaso ve la tasa corregida, nunca la vieja
#  (e) usar la tasa mientras otro intenta corregirla: la corrección espera y después se rechaza («ya se usó»); la tasa de la tabla no cambia
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=eeeeeeee-0000-0000-0000-0000000000e1
ADM=eeeeeeee-0000-0000-0000-0000000000e2
CON=eeeeeeee-0000-0000-0000-0000000000e3
P0=eeeeeeee-0000-0000-0000-0000000000e5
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
    delete from app.tipo_cambio where org_id = '$ORG';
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
# traspaso <clave> <origen> <destino> <importe> <recibido|null> <pausa>: como CON, con pausa dentro de la transacción.
traspaso() {
  local rec=""; [ "$5" != "null" ] && rec=",\"recibido\":$5"
  echo "begin; set local role authenticated; $(jwt $CON) select public.registrar_traspaso('$1',
    '{\"origen\":\"$2\",\"destino\":\"$3\",\"importe\":$4$rec,\"referencia\":\"Boleta $1\",\"glosa\":\"Prueba de concurrencia\"}'::jsonb, true)::text;
    select pg_sleep(${6:-0}); commit;"
}
saldo() { q -c "select app.caja_saldo('$ORG', id) from app.caja where org_id='$ORG' and codigo = '$1'"; }
n_tr() { q -c "select count(*) from app.operacion where org_id='$ORG' and serie = 'TR' and revierte_a is null"; }
HOY=$(q -c "select app.hoy('$ORG')" 2>/dev/null || true)

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','tr-adm@test.local'), ('$CON','tr-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia traspasos');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false, c.mon from (values
          ('1','Activo','deudora','activo',false,'BOB'), ('11','Caja','deudora','activo',true,'BOB'), ('13','Bancos','deudora','activo',false,'BOB'),
          ('131','Banco Uno','deudora','activo',true,'BOB'), ('14','Caja USD','deudora','activo',true,'USD'),
          ('4','Ingresos','acreedora','ingreso',false,'BOB'), ('41','Ingreso','acreedora','ingreso',true,'BOB'),
          ('5','Gastos','deudora','gasto',false,'BOB'), ('52','Diferencia de cambio','deudora','gasto',true,'BOB')) c (codigo, nombre, nat, clase, imp, mon);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from now())::int + 1) y;
      select public.configurar_serie('HR','Libre',0); select public.configurar_serie('TR','Traspasos',0);
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','11');
      select public.guardar_caja('CJU','Caja USD','ingresos','USD','14');
      select public.guardar_cuenta_bancaria('BN1','Banco Uno','Banco Uno','100-1','BOB','131');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,false,true);
      select public.guardar_concepto('TRASP','Traspaso','traspaso','TR',null,false,true);
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('TRASP','salida',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"destino\",\"importe\":\"destino\"},{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"cuenta\":\"52\",\"importe\":\"diferencia_cambio\"}]');" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")
# Los dólares entran con la tasa de ayer: la de hoy queda sin usar para (d) y (e).
q -c "begin; $(jwt $ADM)
  select public.guardar_tipo_cambio(date '$HOY' - 1, 6.90, 'BCB', 'Ayer');
  select public.guardar_tipo_cambio(date '$HOY', 6.96, 'BCB', 'Hoy');
  select app.registrar_operacion('{\"idempotency_key\":\"fondeo-bs\",\"sentido\":\"entrada\",\"caja\":\"CAJ\",\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":5000}]}'::jsonb);
  select app.registrar_operacion(jsonb_build_object('idempotency_key','fondeo-usd','sentido','entrada','caja','CJU','tc',6.90,'fecha',date '$HOY' - 1,
    'lineas',jsonb_build_array(jsonb_build_object('concepto','LIBRE','importe',1000))));
  commit;" >/dev/null
comprobar "(fixture) CAJ 5000 y CJU 1000" "5000.00/1000.00" "$(saldo CAJ)/$(saldo CJU)"

# ---------------------------------------------------------------- (a) dos traspasos por más del saldo
q -c "begin; $(jwt $CON) set local role authenticated; select public.registrar_traspaso('a-0', '{\"origen\":\"CAJ\",\"destino\":\"BN1\",\"importe\":100,\"referencia\":\"R\",\"glosa\":\"Fondo\"}'::jsonb, false); commit;" >/dev/null
comprobar "(a) el banco arranca con 100" "100.00" "$(saldo BN1)"
sesion a1 "$(traspaso a-1 BN1 CAJ 70 null 3)"
esperar_sleep "a-1"
sesion a2 "$(traspaso a-2 BN1 CAJ 70 null 0)"
esperar_bloqueo "a-2" && ok "(a) el segundo traspaso espera a las cajas" || fallo "(a) el segundo no esperó"
wait
comprobar "(a) uno pasa y el otro falla" "ok fail" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
grep -q 'saldo insuficiente en la caja BN1' "$OUT/a2.err" && ok "(a) el perdedor recibe «saldo insuficiente»" || fallo "(a) mensaje inesperado: $(cat "$OUT/a2.err")"
comprobar "(a) el banco queda en 30 y la caja en 4970" "30.00/4970.00" "$(saldo BN1)/$(saldo CAJ)"

# ---------------------------------------------------------------- (b) traspasos cruzados
for ronda in 1 2 3 4 5 6; do
  sesion b${ronda}x "$(traspaso b-$ronda-x CAJ BN1 10 null 0)"
  sesion b${ronda}y "$(traspaso b-$ronda-y BN1 CAJ 5 null 0)"
  sesion b${ronda}z "$(traspaso b-$ronda-z CAJ BN1 1 null 0)"
done
wait
RESB=""; for f in "$OUT"/b*.res; do RESB="$RESB $(cat "$f")"; done
comprobar "(b) 18 traspasos cruzados, todos pasan" "18" "$(echo "$RESB" | tr ' ' '\n' | grep -c '^ok$')"
cat "$OUT"/b*.err | grep -qi 'deadlock' && fallo "(b) hubo interbloqueo" || ok "(b) sin interbloqueo"
# 6 x (10 + 1) a favor del banco, 6 x 5 a favor de la caja: banco 30 + 66 - 30 = 66
comprobar "(b) saldos exactos" "66.00/4934.00" "$(saldo BN1)/$(saldo CAJ)"

# ---------------------------------------------------------------- (c) doble clic con la misma clave
sesion c1 "$(traspaso c-1 CAJ BN1 20 null 3)"
esperar_sleep "c-1"
sesion c2 "$(traspaso c-1 CAJ BN1 20 null 0)"
esperar_bloqueo "c-1" && ok "(c) el segundo clic espera al primero" || fallo "(c) el segundo clic no esperó"
wait
comprobar "(c) ambas terminan bien" "ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
comprobar "(c) devuelven el mismo traspaso" "$(grep '^{' "$OUT/c1.out")" "$(grep '^{' "$OUT/c2.out")"
comprobar "(c) una sola operación con esa clave" 1 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and idempotency_key = 'traspaso:c-1'")"

# ---------------------------------------------------------------- (d) corregir la tasa mientras un traspaso espera a leerla
sesion d1 "begin; set local role authenticated; $(jwt $CON) select public.guardar_tipo_cambio(date '$HOY', 7.00, 'BCB', 'Hoy corregida', 'Prueba de corrección')::text; select pg_sleep(3); commit;"
esperar_sleep "Prueba de corrección"
sesion d2 "$(traspaso d-1 CJU CAJ 100 700 0)"
esperar_bloqueo "d-1" && ok "(d) el traspaso en dólares espera a la corrección" || fallo "(d) el traspaso no esperó"
wait
comprobar "(d) ambas terminan bien" "ok ok" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
comprobar "(d) el traspaso usó la tasa corregida (7,00), no la vieja" "7.000000" "$(q -c "select tc from app.operacion where org_id='$ORG' and idempotency_key = 'traspaso:d-1'")"

# ---------------------------------------------------------------- (e) usar la tasa mientras otro intenta corregirla
sesion e1 "$(traspaso e-1 CJU CAJ 100 700 3)"
esperar_sleep "e-1"
sesion e2 "begin; set local role authenticated; $(jwt $CON) select public.guardar_tipo_cambio(date '$HOY', 7.50, 'BCB', 'Intento tardío', 'Intento de corrección')::text; commit;"
esperar_bloqueo "Intento de corrección" && ok "(e) la corrección espera al traspaso en curso" || fallo "(e) la corrección no esperó"
wait
comprobar "(e) el traspaso pasa y la corrección falla" "ok fail" "$(cat "$OUT/e1.res") $(cat "$OUT/e2.res")"
grep -q 'ya se usó' "$OUT/e2.err" && ok "(e) la corrección dice que la tasa ya se usó" || fallo "(e) mensaje inesperado: $(cat "$OUT/e2.err")"
comprobar "(e) la tasa de la tabla no cambió" "7.000000" "$(q -c "select valor from app.tipo_cambio where org_id='$ORG' and fecha = date '$HOY'")"

# ---------------------------------------------------------------- final
comprobar "(final) ninguna operación con una tasa distinta de la tabla" 0 \
  "$(q -c "select count(*) from app.operacion o join app.tipo_cambio t on t.org_id = o.org_id and t.fecha = o.fecha where o.org_id='$ORG' and o.tc is not null and o.tc <> t.valor")"
cuadre() { q -c "select coalesce(string_agg(k.codigo || ':' || s.ops || '/' || s.mayor, ','), '') from app.caja k cross join lateral (select
    (select coalesce(sum((case when o.caja_id = k.id then (case o.sentido when 'entrada' then o.total else -o.total end) else o.importe_destino end)
        * (case when o.revierte_a is null then 1 else -1 end)), 0) from app.operacion o where o.org_id = k.org_id and (o.caja_id = k.id or o.caja_destino_id = k.id)) as ops,
    (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = '$ORG' and k.moneda = 'BOB' and s.ops <> s.mayor"; }
comprobar "(final) cada caja en Bs coincide con su cuenta del mayor" "" "$(cuadre)"
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
comprobar "(final) los números de TR no se repiten ni saltan" "$(n_tr)/$(n_tr)" "$(q -c "select max(numero) from app.operacion where org_id='$ORG' and serie='TR'")/$(q -c "select count(distinct numero) from app.operacion where org_id='$ORG' and serie='TR'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: traspasos y tipo de cambio bajo concurrencia"
