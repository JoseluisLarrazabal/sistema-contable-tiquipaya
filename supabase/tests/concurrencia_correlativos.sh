#!/usr/bin/env bash
# NUM-01: 50 sesiones psql en paralelo piden número de la misma serie; deben salir 50 números
# distintos y consecutivos. Requiere la base local (pnpm db:start). No forma parte de CI.
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
N=50
ORG=cccccccc-0000-0000-0000-0000000000c1
USR=cccccccc-0000-0000-0000-0000000000c2
OUT=$(mktemp -d)
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
cleanup() {
  q -c "delete from app.serie where org_id='$ORG'; delete from app.usuario_rol where org_id='$ORG';
        delete from app.org where id='$ORG'; delete from auth.users where id='$USR';" >/dev/null || true
  rm -rf "$OUT"
}
trap cleanup EXIT
q -c "insert into auth.users (id, email) values ('$USR','concurrencia@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$USR','ADM');
      insert into app.serie (org_id, codigo, nombre, ultimo) values ('$ORG','HR','HR',18705);" >/dev/null
pids=()
for i in $(seq 1 $N); do
  # transacción con pausa para forzar solapamiento entre sesiones
  psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "begin;
    select set_config('request.jwt.claims','{\"sub\":\"$USR\"}',true);
    select app.siguiente_numero('HR');
    select pg_sleep(0.05); commit;" | grep -E '^[0-9]+$' > "$OUT/$i" &
  pids+=($!)
done
fail=0
for pid in "${pids[@]}"; do wait "$pid" || fail=1; done
[ "$fail" = 0 ] || { echo "FALLO: una sesión terminó con error"; exit 1; }
sort -n "$OUT"/* > "$OUT/all"
expected=$(seq 18706 $((18705 + N)))
if [ "$(cat "$OUT/all")" = "$expected" ]; then
  echo "OK: $N sesiones concurrentes -> $(head -1 "$OUT/all")..$(tail -1 "$OUT/all"), distintos y consecutivos"
else
  echo "FALLO: números obtenidos:"; cat "$OUT/all"; exit 1
fi
