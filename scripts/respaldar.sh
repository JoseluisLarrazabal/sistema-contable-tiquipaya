#!/usr/bin/env bash
# Vuelca la base (datos de app y auth, esquema app y public, roles y migraciones), la empaqueta en un tar y la cifra con age.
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

# Más de una @ = clave sin codificar: el host se leería mal y la clave podría quedar fuera de las tachaduras. No se imprime la URL.
u="${SUPABASE_DB_URL//[^@]/}"
[ "${#u}" -le 1 ] || { echo "SUPABASE_DB_URL tiene más de una @: la clave debe ir codificada (%40)" >&2; exit 1; }

# La URL no se imprime: la salida de error de cada comando va a un archivo y solo se muestra con la URL, el host y la clave tachados.
cred="${SUPABASE_DB_URL#*://}"; cred="${cred%@*}"
pw=""; clave=""; url="$SUPABASE_DB_URL"
if [ -n "$u" ] && [[ "$cred" == *:* ]]; then
  pw="${cred#*:}"
  resto="${pw//%[0-9a-fA-F][0-9a-fA-F]/}"
  if [[ "$resto" == *%* || "$pw" == *%00* ]]; then echo "SUPABASE_DB_URL: la clave tiene un % mal codificado (un % literal se escribe %25)" >&2; exit 1; fi
  # La clave va en PGPASSWORD, sin codificar, y no en la URL: los argumentos de un comando los ve cualquier usuario de la máquina.
  clave="${pw//\\/\\\\}"; printf -v clave '%b' "${clave//%/\\x}"
  url="${SUPABASE_DB_URL%%://*}://${cred%%:*}@${SUPABASE_DB_URL##*@}"
  export PGPASSWORD="$clave"
fi
host="${SUPABASE_DB_URL##*@}"; host="${host%%[:/]*}"
ejecutar() {
  local destino="$1"; shift
  if ! "$@" >"$T/$destino" 2>"$T/err"; then
    local e; e=$(<"$T/err")
    e="${e//"$SUPABASE_DB_URL"/<url>}"; e="${e//"$url"/<url>}"; [ -n "$pw" ] && e="${e//"$pw"/<clave>}"; [ -n "$clave" ] && e="${e//"$clave"/<clave>}"; [ -n "$host" ] && e="${e//"$host"/<host>}"
    echo "falló: $destino" >&2; echo "$e" >&2; exit 1
  fi
}

# lista de versiones antes y después del volcado de datos: si una migración se aplicó a mitad, el respaldo no es coherente
VERSIONES="select version from supabase_migrations.schema_migrations order by 1"
ejecutar migraciones.txt psql "$url" -v ON_ERROR_STOP=1 -Atq -c "$VERSIONES"
# historial completo (la columna statements trae el SQL de cada migración): permite reconstruir sin el repo de código.
# migraciones.sql = DDL del esquema + filas, para cargarlo tal cual en una base vacía (el volcado solo de datos no crea la tabla)
ejecutar migraciones_ddl.sql "$SB" db dump --remote="$url" --schema supabase_migrations
ejecutar migraciones_datos.sql "$SB" db dump --remote="$url" --data-only --schema supabase_migrations
cat "$T/migraciones_ddl.sql" "$T/migraciones_datos.sql" >"$T/migraciones.sql"
# datos de app (negocio) y auth (usuarios, identidades): el CLI antepone session_replication_role=replica y usa el pg_dump de la versión del servidor
ejecutar datos.sql "$SB" db dump --remote="$url" --data-only --schema app,auth
ejecutar migraciones_despues.txt psql "$url" -v ON_ERROR_STOP=1 -Atq -c "$VERSIONES"
# esquema (app y public, las funciones públicas son la API) y roles: referencia forense; el restaurador exige las migraciones ya aplicadas
ejecutar esquema.sql "$SB" db dump --remote="$url" --schema app,public
ejecutar roles.sql "$SB" db dump --remote="$url" --role-only

# Un volcado casi vacío o sin las tablas clave se trata como fallo, para que GitHub avise.
cmp -s "$T/migraciones.txt" "$T/migraciones_despues.txt" || { echo "las migraciones cambiaron durante el volcado: repita el respaldo" >&2; exit 1; }
[ "$(wc -c <"$T/datos.sql")" -gt 10000 ] || { echo "datos.sql sospechosamente chico" >&2; exit 1; }
grep -q '^INSERT INTO "app"."org"' "$T/datos.sql" || { echo "datos.sql sin filas de app.org" >&2; exit 1; }
grep -q '^INSERT INTO "auth"."users"' "$T/datos.sql" || { echo "datos.sql sin filas de auth.users" >&2; exit 1; }
grep -q '"app"."operacion"' "$T/esquema.sql" || { echo "esquema.sql sin app.operacion" >&2; exit 1; }
grep -q 'FUNCTION "public"."abrir_gestion"' "$T/esquema.sql" || { echo "esquema.sql sin la función public.abrir_gestion" >&2; exit 1; }
[ "$(wc -l <"$T/migraciones.txt")" -ge 1 ] || { echo "migraciones.txt vacío" >&2; exit 1; }
grep -q '^CREATE TABLE IF NOT EXISTS "supabase_migrations"."schema_migrations"' "$T/migraciones.sql" || { echo "migraciones.sql sin la tabla" >&2; exit 1; }
grep -q '^INSERT INTO "supabase_migrations"."schema_migrations"' "$T/migraciones.sql" || { echo "migraciones.sql sin filas" >&2; exit 1; }

tar -C "$T" -cf - datos.sql esquema.sql roles.sql migraciones.txt migraciones.sql | age -r "$AGE_RECIPIENT" -o "$SALIDA"
[ -s "$SALIDA" ] || { echo "el archivo cifrado quedó vacío" >&2; exit 1; }
echo "respaldo cifrado: $(wc -c <"$SALIDA") bytes"
