#!/usr/bin/env bash
# NUM-01: 50 sesiones psql en paralelo piden número de la misma serie; deben salir 50 números
# distintos y consecutivos. Después, sesiones de dos años distintos a la vez (cambio de año): cada año sin huecos ni repetidos. Requiere la base local (pnpm db:start). Corre en CI (job db).
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
N=50
ORG=cccccccc-0000-0000-0000-0000000000c1
USR=cccccccc-0000-0000-0000-0000000000c2
OUT=$(mktemp -d)
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
cleanup() {
  q -c "delete from app.serie_anio where org_id='$ORG'; delete from app.serie where org_id='$ORG'; delete from app.usuario_rol where org_id='$ORG';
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
    select app.siguiente_numero('HR', app.hoy());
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

# Cambio de año: N sesiones alternan un documento del 31-dic de 2030 y uno del 1-ene de 2031, en cualquier orden.
# $1 serie, $2 número inicial fijado en 2030 (0 = serie nueva, sin usar), $3 primer número esperado de 2030.
cruce() {
  q -c "insert into app.serie (org_id, codigo, nombre, ultimo, anio) values ('$ORG','$1','$1',$2,2030);" >/dev/null
  pids=()
  for i in $(seq 1 $N); do
    f=2030-12-31; [ $((i % 2)) = 0 ] || f=2031-01-01
    psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "begin;
      select set_config('request.jwt.claims','{\"sub\":\"$USR\"}',true);
      select '$f ' || app.siguiente_numero('$1', '$f');
      select pg_sleep(0.05); commit;" | grep -E '^20' > "$OUT/$1.$i" &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do wait "$pid" || { echo "FALLO: una sesión de $1 terminó con error"; exit 1; }; done
  local de_2030 de_2031
  de_2030=$(cat "$OUT/$1".* | awk '/^2030/{print $2}' | sort -n)
  de_2031=$(cat "$OUT/$1".* | awk '/^2031/{print $2}' | sort -n)
  [ "$de_2030" = "$(seq $3 $(($3 + N / 2 - 1)))" ] || { echo "FALLO $1 2030: $de_2030"; exit 1; }
  [ "$de_2031" = "$(seq 1 $((N / 2)))" ] || { echo "FALLO $1 2031: $de_2031"; exit 1; }
  local estado
  estado=$(q -c "select s.anio || ':' || s.ultimo || ' ' || a.anio || ':' || a.ultimo from app.serie s
                 join app.serie_anio a on a.org_id = s.org_id and a.codigo = s.codigo where s.org_id='$ORG' and s.codigo='$1'")
  [ "$estado" = "2031:$((N / 2)) 2030:$(($3 + N / 2 - 1))" ] || { echo "FALLO $1 contadores: $estado"; exit 1; }
  echo "OK: cambio de año en $1 -> 2030 $3..$(($3 + N / 2 - 1)), 2031 1..$((N / 2)), sin huecos ni repetidos"
}
cruce AH 18705 18706
cruce EG 0 1
