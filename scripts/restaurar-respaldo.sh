#!/usr/bin/env bash
# Restaura un respaldo cifrado (el que hace respaldar.sh) en una base con las migraciones ya aplicadas.
# Uso: scripts/restaurar-respaldo.sh [--forzar] RESPALDO.tar.age IDENTIDAD_AGE DB_URL
#   --forzar: vacía antes las tablas de app y todas las de auth menos schema_migrations (sin él, se niega si app.org o app.operacion tienen filas).
#             Muestra usuario@host y las filas que borra, y pide escribir usuario@host (el pooler de Supabase tiene el mismo host para todos
#             los proyectos de la región; el proyecto lo distingue el usuario postgres.<ref>). Sin terminal: CONFIRMAR=<usuario@host>.
set -euo pipefail
FORZAR=0
[ "${1:-}" = "--forzar" ] && { FORZAR=1; shift; }
[ $# -eq 3 ] || { echo "uso: restaurar-respaldo.sh [--forzar] RESPALDO.tar.age IDENTIDAD_AGE DB_URL" >&2; exit 2; }
ARCHIVO="$1"; IDENT="$2"; DB="$3"
AQUI="$(cd "$(dirname "$0")" && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/restaurar.XXXXXX")
trap 'rm -rf "$T"' EXIT
q() { psql "$DB" -v ON_ERROR_STOP=1 -Atq "$@"; }
# el mensaje de psql puede traer el host: la URL no se imprime y los errores van tachados
fallo() { echo "$1" >&2; exit 1; }
if [ "$FORZAR" -eq 1 ]; then
  host="${DB##*@}"; host="${host%%[:/?]*}"
  # usuario = lo que va entre :// y el primer ':' de la parte de acceso (la clave no se toca ni se imprime); puede venir codificado (%2E)
  usr="${DB#*://}"; usr="${usr%@*}"; usr="${usr%%:*}"; usr=$(printf '%b' "${usr//%/\\x}")
  if [ "$DB" = "${DB#*://*@}" ] || [ -z "$usr" ]; then fallo "la URL no trae usuario: --forzar exige usuario@host para saber qué proyecto se borra"; fi
  destino="$usr@$host"
fi

age -d -i "$IDENT" "$ARCHIVO" | tar -C "$T" -xf - || fallo "no se pudo descifrar o abrir el respaldo"
for f in datos.sql migraciones.txt; do [ -s "$T/$f" ] || fallo "al respaldo le falta $f"; done

q -c "select 1" >/dev/null 2>&1 || fallo "no se pudo conectar al destino"
q -c "select version from supabase_migrations.schema_migrations order by 1" >"$T/destino.txt" 2>/dev/null || fallo "el destino no tiene supabase_migrations.schema_migrations: aplique las migraciones primero (supabase db push)"
if ! diff -q "$T/migraciones.txt" "$T/destino.txt" >/dev/null; then
  echo "las migraciones del destino no coinciden con las del respaldo (< respaldo, > destino):" >&2
  diff "$T/migraciones.txt" "$T/destino.txt" >&2 || true
  exit 1
fi

if [ "$FORZAR" -eq 0 ]; then
  n=$(q -c "select (select count(*) from app.org) + (select count(*) from app.operacion)")
  [ "$n" = "0" ] || fallo "el destino ya tiene datos (app.org o app.operacion). Use --forzar solo si es lo que quiere: borra esos datos."
else
  echo "--forzar: se van a BORRAR estas filas en $destino (app y auth.users/identities; el resto de auth se vacía también):" >&2
  q -F'|' -f "$AQUI/conteo-tablas.sql" 2>/dev/null | awk -F'|' '{printf "  %-34s %s\n", $1, $2}' >&2
  if [ -n "${CONFIRMAR:-}" ]; then resp="$CONFIRMAR"
  elif [ -t 0 ]; then read -r -p "Escriba usuario@host para seguir: " resp
  else fallo "--forzar sin terminal: defina CONFIRMAR=$destino"; fi
  [ "$resp" = "$destino" ] || fallo "confirmación distinta de usuario@host: no se borró nada"
fi

# Los triggers de auditoría e inmutabilidad de app son ENABLE ALWAYS: session_replication_role=replica no los apaga y escribirían filas
# nuevas en audit_log al insertar el respaldo (que ya trae su propio audit_log). Se apagan y se reactivan DENTRO de la misma transacción.
cat >"$T/pre.sql" <<'SQL'
create temp table _disp on commit drop as
  select c.oid::regclass::text as t, g.tgname from pg_trigger g join pg_class c on c.oid = g.tgrelid join pg_namespace n on n.oid = c.relnamespace
  where not g.tgisinternal and g.tgenabled = 'A' and n.nspname = 'app';
do $$ declare r record; begin
  for r in select * from _disp loop execute format('alter table %s disable trigger %I', r.t, r.tgname); end loop; end $$;
SQL
if [ "$FORZAR" -eq 1 ]; then cat >>"$T/pre.sql" <<'SQL'
set session_replication_role = replica;
do $$ declare r record; begin
  for r in select format('%I.%I', schemaname, tablename) t from pg_tables
    where (schemaname = 'app' or (schemaname = 'auth' and tablename <> 'schema_migrations'))
      and has_table_privilege(current_user, format('%I.%I', schemaname, tablename), 'TRUNCATE') loop
    execute 'truncate table ' || r.t || ' cascade'; end loop; end $$;
SQL
fi
cat >"$T/post.sql" <<'SQL'
reset session_replication_role;
do $$ declare r record; begin
  for r in select * from _disp loop execute format('alter table %s enable always trigger %I', r.t, r.tgname); end loop; end $$;
SQL

# una sola transacción: o entra todo o no entra nada
psql "$DB" -v ON_ERROR_STOP=1 -q --single-transaction -f "$T/pre.sql" -f "$T/datos.sql" -f "$T/post.sql" >/dev/null 2>"$T/err" || {
  e=$(<"$T/err"); e="${e//"$DB"/<url>}"; echo "la restauración falló y se revirtió:" >&2; echo "$e" | tail -5 >&2; exit 1; }

echo "restaurado. filas por tabla:"
psql "$DB" -v ON_ERROR_STOP=1 -Atq -f "$AQUI/conteo-tablas.sql" | awk -F'|' '{printf "  %-34s %s\n", $1, $2}'
