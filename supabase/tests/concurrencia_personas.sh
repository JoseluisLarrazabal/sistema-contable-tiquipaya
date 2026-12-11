#!/usr/bin/env bash
# ID-01/ID-02: sesiones psql reales arrancan a la vez (barrera con advisory lock).
#  1) altas de persona sin código: códigos PER-xxxx todos distintos.
#  2) misma placa en varios registrar_vehiculo / cambiar_placa: una sola queda abierta y ningún error crudo de deadlock.
# Requiere la base local (pnpm db:start). Repetible: limpia lo que crea. Corre en CI (job db).
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=cccccccc-0000-0000-0000-0000000000e1
USR=cccccccc-0000-0000-0000-0000000000e2
KEY=7310001
N=20      # altas de persona
M=8       # sesiones por ronda de placa
RONDAS=3
OUT=$(mktemp -d)
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
cleanup() {
  # historia y no_borrar impiden borrar (también con replica): se desactivan solo para limpiar, en una transacción.
  q -c "begin;
        alter table app.vehiculo_placa disable trigger historia; alter table app.titularidad disable trigger historia;
        alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
        delete from app.titularidad where org_id='$ORG'; delete from app.vehiculo_placa where org_id='$ORG';
        delete from app.vehiculo where org_id='$ORG'; delete from app.persona where org_id='$ORG';
        alter table app.vehiculo_placa enable always trigger historia; alter table app.titularidad enable always trigger historia;
        alter table app.persona enable always trigger no_borrar; alter table app.vehiculo enable always trigger no_borrar;
        delete from app.usuario_rol where org_id='$ORG'; delete from app.org where id='$ORG';
        delete from auth.users where id='$USR';
        commit;" >/dev/null || echo "AVISO: la limpieza falló; quedan datos de la org $ORG" >&2
  rm -rf "$OUT"
}
trap cleanup EXIT
q -c "insert into auth.users (id, email) values ('$USR','concurrencia-personas@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia personas');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$USR','ADM');" >/dev/null
TIT=$(q -c "begin; select set_config('request.jwt.claims','{\"sub\":\"$USR\"}',true);
            select public.guardar_persona(null,'T-1','Titular','','natural'); commit;" | grep -E '^[0-9a-f-]{36}$')

# Lanza N sesiones que esperan la barrera y ejecutan $2 a la vez. $1 = prefijo de los archivos de salida.
correr() {
  local pref=$1 sql=$2 n=$3 i
  psql "$DB" -qAt -c "select pg_advisory_lock($KEY); select pg_sleep(2);" >/dev/null &
  local holder=$!
  sleep 0.5
  for i in $(seq 1 "$n"); do
    ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "begin;
        select pg_advisory_xact_lock_shared($KEY);
        select set_config('request.jwt.claims','{\"sub\":\"$USR\"}',true);
        ${sql//@I@/$i}; commit;" >"$OUT/$pref$i.out" 2>"$OUT/$pref$i.err" \
      && echo ok >"$OUT/$pref$i.res" || echo fail >"$OUT/$pref$i.res" ) &
  done
  wait
  wait "$holder" 2>/dev/null || true
}
fallo() { echo "FALLO: $1"; cat "$OUT"/*.err 2>/dev/null; exit 1; }
# Cada sesión perdedora debe recibir el rechazo legible: nunca un error crudo de deadlock ni de otro tipo.
REINTENTE=0
solo_errores_legibles() {
  local pref=$1 f
  for f in "$OUT/$pref"*.err; do
    [ -s "$f" ] || continue
    grep -q "deadlock detected" "$f" && fallo "error crudo de deadlock en $f"
    grep -qE "esa placa ya pertenece a otro vehículo en ese periodo|el vehículo ya tiene una placa en ese periodo|otro usuario está registrando los mismos datos; reintente" "$f" \
      || fallo "error inesperado en $f"
    ! grep -q "reintente" "$f" || REINTENTE=$((REINTENTE + 1))
  done
}

# 1) altas simultáneas de persona sin código
correr alta "select public.guardar_persona(null, null, 'Concurrente @I@', null, 'natural')" "$N"
[ "$(cat "$OUT"/alta*.res | grep -c '^ok$')" = "$N" ] || fallo "alguna alta falló"
distintos=$(q -c "select count(distinct codigo) from app.persona where org_id='$ORG' and nombre like 'Concurrente %' and codigo ~ '^PER-[0-9]+\$'")
[ "$distintos" = "$N" ] || fallo "códigos distintos: $distintos de $N"

# 2) misma placa: registrar_vehiculo
for r in $(seq 1 "$RONDAS"); do
  correr "reg$r-" "select public.registrar_vehiculo(null, 'camioneta', null, 'CONC$r', '$TIT', '2020-01-01')" "$M"
  ok=$(cat "$OUT"/reg$r-*.res | grep -c '^ok$' || true)
  abiertas=$(q -c "select count(*) from app.vehiculo_placa where org_id='$ORG' and placa='CONC$r' and vigente_hasta is null")
  [ "$ok" = 1 ] && [ "$abiertas" = 1 ] || fallo "registrar ronda $r: exitosas=$ok placas abiertas=$abiertas"
  solo_errores_legibles "reg$r-"
done

# 3) misma placa: cambiar_placa desde varios vehículos (cada ronda con vehículos propios)
for r in $(seq 1 "$RONDAS"); do
  for i in $(seq 1 "$M"); do
    q -c "begin; select set_config('request.jwt.claims','{\"sub\":\"$USR\"}',true);
          select public.registrar_vehiculo('CV$r-$i', 'camioneta', null, 'ORIG$r$i', '$TIT', '2020-01-01'); commit;" >/dev/null
  done
  correr "cam$r-" "select public.cambiar_placa((select id from app.vehiculo where org_id='$ORG' and codigo='CV$r-@I@'), 'NUEVA$r', '2021-01-01', 'concurrencia')" "$M"
  ok=$(cat "$OUT"/cam$r-*.res | grep -c '^ok$' || true)
  abiertas=$(q -c "select count(*) from app.vehiculo_placa where org_id='$ORG' and placa='NUEVA$r' and vigente_hasta is null")
  [ "$ok" = 1 ] && [ "$abiertas" = 1 ] || fallo "cambiar ronda $r: exitosas=$ok placas abiertas=$abiertas"
  solo_errores_legibles "cam$r-"
done
echo "OK: $N altas simultáneas -> $N códigos distintos; $RONDAS rondas de placa repetida -> una sola abierta, sin deadlock crudo ($REINTENTE sesiones recibieron el aviso de reintentar)"
