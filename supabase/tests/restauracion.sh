#!/usr/bin/env bash
# SEG-03: simulacro de restauración de punta a punta, en local. Sale con código distinto de 0 ante cualquier diferencia.
# Pila A (sc-respaldo-a): migraciones + datos de demostración -> respaldar.sh con una llave age DESECHABLE.
# Pila B (sc-respaldo-b): solo migraciones, sin seed -> restaurar-respaldo.sh. Luego se compara A con B.
# Requiere docker, age, psql, node_modules instalado y los puertos 600xx y 601xx libres. NO corre en CI: se hace a mano cada mes y antes de salir a producción.
# Toca supabase/config.jsonc mientras corre y lo restaura con git checkout al salir.
set -euo pipefail
cd "$(dirname "$0")/../.."
SB="$PWD/node_modules/.bin/supabase"
[ -x "$SB" ] || { echo "falta node_modules (pnpm install)" >&2; exit 2; }
git diff --quiet -- supabase/config.jsonc || { echo "supabase/config.jsonc tiene cambios sin guardar; abortado" >&2; exit 2; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/sc-restauracion.XXXXXX")
EXCLUIDOS=studio,logflare,vector,imgproxy,storage-api,realtime,edge-runtime,mailpit,postgres-meta
A_PREFIJO=6000; B_PREFIJO=6010
FALLOS=0
fallo() { echo "FALLA: $*" >&2; FALLOS=$((FALLOS + 1)); }
db() { echo "postgresql://postgres:postgres@127.0.0.1:${1}2/postgres"; }

config_para() { # nombre prefijo seed(true|false)
  sed -E "s/\"project_id\": \"[^\"]*\"/\"project_id\": \"$1\"/; s/5452([0-9])/${2}\1/g; s/8083/${2}8/" supabase/config.jsonc.orig >supabase/config.jsonc
  [ "$3" = true ] || sed -i '/"seed": *{/,/}/ s/"enabled": true/"enabled": false/' supabase/config.jsonc
}
limpiar() {
  for n in a b; do
    config_para "sc-respaldo-$n" 6000 true 2>/dev/null && "$SB" stop --no-backup >/dev/null 2>&1 || true
  done
  git checkout -- supabase/config.jsonc; rm -f supabase/config.jsonc.orig
  rm -rf "$WORK"
}
cp supabase/config.jsonc supabase/config.jsonc.orig
trap limpiar EXIT
# config_para en limpiar usa el prefijo A para ambos nombres: stop solo necesita el project_id

arrancar() { config_para "$1" "$2" "$3"; "$SB" start -x "$EXCLUIDOS" >"$WORK/start-$1.log" 2>&1 || { tail -20 "$WORK/start-$1.log" >&2; exit 1; }; }

# Consultas de comparación (idénticas en A y B)
comparar_sql() { cat <<'SQL'
select 'asientos_descuadrados', count(*)::text from (select asiento_id from app.asiento_linea group by 1 having sum(debe) <> sum(haber)) x
union all select 'asientos_debe_haber_md5', md5(coalesce(string_agg(asiento_id || ':' || d || ':' || h, ',' order by asiento_id), '-')) from (select asiento_id, sum(debe) d, sum(haber) h from app.asiento_linea group by 1) x
union all select 'caja_saldos', coalesce(string_agg(c.id || '=' || app.caja_saldo(c.org_id, c.id)::text, ',' order by c.id), '-') from app.caja c
union all select 'caja_movimiento_md5', md5(coalesce(string_agg(m::text, '|' order by m::text), '-')) from app.caja_movimiento m
union all select 'operacion_pendiente_md5', md5(coalesce(string_agg(m::text, '|' order by m::text), '-')) from app.operacion_pendiente m
union all select 'triggers_always_reactivados', count(*)::text from pg_trigger g join pg_class c on c.oid = g.tgrelid join pg_namespace n on n.oid = c.relnamespace where not g.tgisinternal and g.tgenabled = 'A' and n.nspname = 'app';
SQL
}

echo "== Llave age desechable"
age-keygen -o "$WORK/id.txt" 2>/dev/null
PUB=$(age-keygen -y "$WORK/id.txt")

echo "== Pila A: migraciones + demo"
arrancar sc-respaldo-a $A_PREFIJO true
A=$(db $A_PREFIJO)
"$SB" db query --file supabase/demo.sql >/dev/null 2>&1 || { echo "falló demo.sql" >&2; exit 1; }
psql "$A" -Atq -F'|' -f scripts/conteo-tablas.sql >"$WORK/conteo_a.txt"
comparar_sql | psql "$A" -v ON_ERROR_STOP=1 -Atq -F'|' >"$WORK/chk_a.txt"
[ "$(awk -F'|' '$1=="app.operacion"{print $2}' "$WORK/conteo_a.txt")" -gt 0 ] || fallo "A no tiene operaciones: la prueba no probaría nada"

echo "== Respaldo de A (mismo script que el workflow)"
SUPABASE_DB_URL="$A" AGE_RECIPIENT="$PUB" SUPABASE="$SB" scripts/respaldar.sh "$WORK/respaldo.tar.age"
"$SB" stop --no-backup >/dev/null 2>&1

echo "== Pila B: solo migraciones, sin seed"
arrancar sc-respaldo-b $B_PREFIJO false
B=$(db $B_PREFIJO)
[ "$(psql "$B" -Atq -c "select count(*) from app.org")" = 0 ] || fallo "B debía arrancar sin filas en app.org"

echo "== Restaurar en B"
# 1) con la llave equivocada debe fallar sin tocar nada
age-keygen -o "$WORK/otra.txt" 2>/dev/null
if scripts/restaurar-respaldo.sh "$WORK/respaldo.tar.age" "$WORK/otra.txt" "$B" >/dev/null 2>&1; then fallo "restauró con una llave equivocada"; fi
# 2) migraciones distintas deben frenar
psql "$B" -Atq -c "insert into supabase_migrations.schema_migrations(version) values ('99999999999999')" >/dev/null
if scripts/restaurar-respaldo.sh "$WORK/respaldo.tar.age" "$WORK/id.txt" "$B" >/dev/null 2>&1; then fallo "restauró con migraciones distintas"; fi
psql "$B" -Atq -c "delete from supabase_migrations.schema_migrations where version='99999999999999'" >/dev/null
# 3) la restauración real
scripts/restaurar-respaldo.sh "$WORK/respaldo.tar.age" "$WORK/id.txt" "$B" || fallo "la restauración devolvió error"
# 4) sobre una base con datos debe negarse sin --forzar
if scripts/restaurar-respaldo.sh "$WORK/respaldo.tar.age" "$WORK/id.txt" "$B" >/dev/null 2>&1; then fallo "restauró sobre una base con datos sin --forzar"; fi

echo "== Comparar A y B"
psql "$B" -Atq -F'|' -f scripts/conteo-tablas.sql >"$WORK/conteo_b.txt"
comparar_sql | psql "$B" -v ON_ERROR_STOP=1 -Atq -F'|' >"$WORK/chk_b.txt"
echo "tabla | filas A | filas B | huella"
join -t'|' <(sort "$WORK/conteo_a.txt") <(sort "$WORK/conteo_b.txt") | awk -F'|' '{printf "%-34s %6s %6s  %s\n", $1, $2, $4, ($2==$4 && $3==$5) ? "igual" : "DIFERENTE"}'
diff -q "$WORK/conteo_a.txt" "$WORK/conteo_b.txt" >/dev/null || fallo "conteos o huellas de tablas distintos entre A y B"
echo "-- chequeos (A | B)"; paste -d'#' "$WORK/chk_a.txt" "$WORK/chk_b.txt" | sed 's/#/   /'
diff -q "$WORK/chk_a.txt" "$WORK/chk_b.txt" >/dev/null || fallo "debe/haber o caja distintos entre A y B"
[ "$(awk -F'|' '$1=="asientos_descuadrados"{print $2}' "$WORK/chk_b.txt")" = 0 ] || fallo "hay asientos descuadrados en B"

echo "== Segunda restauración con --forzar (debe dejar B igual)"
scripts/restaurar-respaldo.sh --forzar "$WORK/respaldo.tar.age" "$WORK/id.txt" "$B" >/dev/null 2>&1 || fallo "--forzar falló"
psql "$B" -Atq -F'|' -f scripts/conteo-tablas.sql | diff -q "$WORK/conteo_a.txt" - >/dev/null || fallo "tras --forzar B difiere de A"

echo "== Login en B con un usuario de demostración"
API="http://127.0.0.1:${B_PREFIJO}1"
ANON=$("$SB" status -o env 2>/dev/null | sed -n 's/^ANON_KEY="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p')
EMAIL=$(psql "$B" -Atq -c "select email from auth.users order by email limit 1")
[ -n "$ANON" ] && [ -n "$EMAIL" ] || fallo "no se obtuvo la llave anon o un usuario de B"
API="$API" ANON="$ANON" EMAIL="$EMAIL" node --input-type=module -e '
import { createClient } from "@supabase/supabase-js";
const c = createClient(process.env.API, process.env.ANON, { auth: { persistSession: false } });
const { data, error } = await c.auth.signInWithPassword({ email: process.env.EMAIL, password: "Demo-smtt-2026" });
if (error || !data.session) { console.error("login falló:", error?.message); process.exit(1); }
console.log("login ok:", process.env.EMAIL);' || fallo "el login en B falló"

echo
if [ "$FALLOS" -eq 0 ]; then echo "SIMULACRO OK: A y B coinciden"; else echo "SIMULACRO FALLÓ: $FALLOS problema(s)"; exit 1; fi
