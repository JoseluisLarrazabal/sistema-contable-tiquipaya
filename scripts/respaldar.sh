#!/usr/bin/env bash
# Vuelca la base (datos de app y auth, esquema, roles y lista de migraciones), la empaqueta en un tar y la cifra con age.
# Uso: SUPABASE_DB_URL=... AGE_RECIPIENT=age1... scripts/respaldar.sh SALIDA.tar.age
# Lo usan el workflow del repo de respaldos y la prueba supabase/tests/restauracion.sh. Hay una copia idéntica en el repo de respaldos.
# Nunca escribe el volcado sin cifrar fuera de un directorio temporal propio, que borra al salir.
set -euo pipefail
: "${SUPABASE_DB_URL:?falta SUPABASE_DB_URL}"
: "${AGE_RECIPIENT:?falta AGE_RECIPIENT}"
SALIDA="${1:?uso: respaldar.sh SALIDA.tar.age}"
SB="${SUPABASE:-supabase}"
T=$(mktemp -d "${TMPDIR:-/tmp}/respaldo.XXXXXX")
trap 'rm -rf "$T"' EXIT

# La URL no se imprime: la salida de error de cada comando va a un archivo y solo se muestra con la URL, el host y la clave tachados.
pw="${SUPABASE_DB_URL#*://*:}"; pw="${pw%%@*}"
host="${SUPABASE_DB_URL##*@}"; host="${host%%[:/]*}"
ejecutar() {
  local destino="$1"; shift
  if ! "$@" >"$T/$destino" 2>"$T/err"; then
    local e; e=$(<"$T/err")
    e="${e//"$SUPABASE_DB_URL"/<url>}"; [ -n "$pw" ] && e="${e//"$pw"/<clave>}"; [ -n "$host" ] && e="${e//"$host"/<host>}"
    echo "falló: $destino" >&2; echo "$e" >&2; exit 1
  fi
}

# datos de app (negocio) y auth (usuarios, identidades): el CLI antepone session_replication_role=replica y usa el pg_dump de la versión del servidor
ejecutar datos.sql "$SB" db dump --remote="$SUPABASE_DB_URL" --data-only --schema app,auth
# esquema y roles solo como referencia forense: el esquema se reconstruye con las migraciones
ejecutar esquema.sql "$SB" db dump --remote="$SUPABASE_DB_URL" --schema app
ejecutar roles.sql "$SB" db dump --remote="$SUPABASE_DB_URL" --role-only
# migraciones aplicadas: el restaurador exige que el destino tenga las mismas
ejecutar migraciones.txt psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -Atq -c "select version from supabase_migrations.schema_migrations order by 1"

# Un volcado casi vacío o sin las tablas clave se trata como fallo, para que GitHub avise.
[ "$(wc -c <"$T/datos.sql")" -gt 10000 ] || { echo "datos.sql sospechosamente chico" >&2; exit 1; }
grep -q '^INSERT INTO "app"."org"' "$T/datos.sql" || { echo "datos.sql sin filas de app.org" >&2; exit 1; }
grep -q '^INSERT INTO "auth"."users"' "$T/datos.sql" || { echo "datos.sql sin filas de auth.users" >&2; exit 1; }
grep -q '"app"."operacion"' "$T/esquema.sql" || { echo "esquema.sql sin app.operacion" >&2; exit 1; }
[ "$(wc -l <"$T/migraciones.txt")" -ge 1 ] || { echo "migraciones.txt vacío" >&2; exit 1; }

tar -C "$T" -cf - datos.sql esquema.sql roles.sql migraciones.txt | age -r "$AGE_RECIPIENT" -o "$SALIDA"
[ -s "$SALIDA" ] || { echo "el archivo cifrado quedó vacío" >&2; exit 1; }
echo "respaldo cifrado: $(wc -c <"$SALIDA") bytes"
