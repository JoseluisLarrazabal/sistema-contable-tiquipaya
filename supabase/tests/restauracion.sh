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
    if config_para "sc-respaldo-$n" 6000 true 2>/dev/null; then "$SB" stop --no-backup >/dev/null 2>&1 || true; fi
  done
  git checkout -- supabase/config.jsonc; rm -f supabase/config.jsonc.orig
  rm -rf "$WORK"
}
cp supabase/config.jsonc supabase/config.jsonc.orig
trap limpiar EXIT
# config_para en limpiar usa el prefijo A para ambos nombres: stop solo necesita el project_id

arrancar() { config_para "$1" "$2" "$3"; "$SB" start -x "$EXCLUIDOS" >"$WORK/start-$1.log" 2>&1 || { tail -20 "$WORK/start-$1.log" >&2; exit 1; }; }

# Inicia sesión con el primer usuario de demostración de la pila que esté arriba (deja filas en auth.audit_log_entries, sessions y refresh_tokens)
login_demo() { # puerto_api
  local anon email
  anon=$("$SB" status -o env 2>/dev/null | sed -n 's/^ANON_KEY="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p')
  email=$(psql "$2" -Atq -c "select email from auth.users order by email limit 1")
  [ -n "$anon" ] || { echo "no se obtuvo la llave anon" >&2; return 1; }
  [ -n "$email" ] || { echo "no hay usuarios" >&2; return 1; }
  API="http://127.0.0.1:$1" ANON="$anon" EMAIL="$email" node --input-type=module -e '
import { createClient } from "@supabase/supabase-js";
const c = createClient(process.env.API, process.env.ANON, { auth: { persistSession: false } });
const { data, error } = await c.auth.signInWithPassword({ email: process.env.EMAIL, password: "Demo-smtt-2026" });
if (error || !data.session) { console.error("login falló:", error?.message); process.exit(1); }
console.log("login ok:", process.env.EMAIL);'
}

# Consultas de comparación (idénticas en A y B)
comparar_sql() { cat <<'SQL'
select 'asientos_descuadrados', count(*)::text from (select asiento_id from app.asiento_linea group by 1 having sum(debe) <> sum(haber)) x
union all select 'asientos_debe_haber_md5', md5(coalesce(string_agg(asiento_id || ':' || d || ':' || h, ',' order by asiento_id), '-')) from (select asiento_id, sum(debe) d, sum(haber) h from app.asiento_linea group by 1) x
union all select 'caja_saldos', coalesce(string_agg(c.id || '=' || app.caja_saldo(c.org_id, c.id)::text, ',' order by c.id), '-') from app.caja c
union all select 'caja_movimiento_md5', md5(coalesce(string_agg(m::text, '|' order by m::text), '-')) from app.caja_movimiento m
union all select 'operacion_pendiente_md5', md5(coalesce(string_agg(m::text, '|' order by m::text), '-')) from app.operacion_pendiente m
union all select 'obligacion_saldos_md5', md5(coalesce(string_agg(d.id || ':' || s.bs || ':' || s.me, ',' order by d.id), '-')) from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s
union all select 'auth_audit_log_entries', count(*)::text from auth.audit_log_entries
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
echo "== Login en A antes del respaldo (deja filas en auth.audit_log_entries)"
login_demo ${A_PREFIJO}1 "$A" || fallo "el login en A falló"
psql "$A" -Atq -F'|' -f scripts/conteo-tablas.sql >"$WORK/conteo_a.txt"
comparar_sql | psql "$A" -v ON_ERROR_STOP=1 -Atq -F'|' >"$WORK/chk_a.txt"
[ "$(psql "$A" -Atq -c "select count(*) from auth.audit_log_entries")" -gt 0 ] || fallo "A no tiene filas en auth.audit_log_entries: la prueba no probaría --forzar con login"
[ "$(awk -F'|' '$1=="app.operacion"{print $2}' "$WORK/conteo_a.txt")" -gt 0 ] || fallo "A no tiene operaciones: la prueba no probaría nada"
[ "$(awk -F'|' '$1=="app.obligacion"{print $2}' "$WORK/conteo_a.txt")" -gt 0 ] || fallo "A no tiene deudas: la prueba no probaría las tablas de CXC/CXP"

echo "== respaldar.sh rechaza una URL con más de una @ sin imprimirla"
if SUPABASE_DB_URL='postgresql://u:claveSECRETA@x@host:5432/db' AGE_RECIPIENT="$PUB" SUPABASE="$SB" scripts/respaldar.sh "$WORK/x.tar.age" >"$WORK/arroba.out" 2>&1; then fallo "respaldar.sh aceptó una URL con dos @"; fi
! grep -q claveSECRETA "$WORK/arroba.out" || fallo "respaldar.sh imprimió la clave"
echo "== respaldar.sh no pone la clave en los argumentos de psql ni de la CLI"
mkdir "$WORK/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/args"\nprintf "%%s\\n" "$PGPASSWORD" >>"%s/claves"\n' "$WORK" "$WORK" | tee "$WORK/bin/psql" >"$WORK/bin/supabase"
chmod +x "$WORK/bin/psql" "$WORK/bin/supabase"
# los dobles no vuelcan nada, así que el script termina en error después de llamar a todos los comandos
PATH="$WORK/bin:$PATH" SUPABASE_DB_URL='postgresql://u.ref:cl%40ve%5C1@host:5432/db' AGE_RECIPIENT="$PUB" SUPABASE="$WORK/bin/supabase" scripts/respaldar.sh "$WORK/x.tar.age" >/dev/null 2>&1 || true
[ "$(grep -c 'postgresql://u.ref@host:5432/db' "$WORK/args")" = 7 ] || fallo "respaldar.sh no llamó a los 7 comandos con la URL sin clave"
! grep -qF -e 'cl%40ve' -e 'cl@ve' "$WORK/args" || fallo "respaldar.sh puso la clave en los argumentos"
[ "$(sort -u "$WORK/claves")" = 'cl@ve\1' ] || fallo "PGPASSWORD no llegó decodificada a todos los comandos"
echo "== respaldar.sh tacha la URL y la clave si un comando las repite en su error, y rechaza un % mal codificado"
printf '#!/bin/sh\nprintf "%%s\\n" "error con $PGPASSWORD en $1" >&2\nexit 1\n' >"$WORK/bin/psql"
con_clave() { PATH="$WORK/bin:$PATH" SUPABASE_DB_URL="postgresql://u.ref:$1@host:5432/db" AGE_RECIPIENT="$PUB" SUPABASE="$WORK/bin/supabase" scripts/respaldar.sh "$WORK/x.tar.age" 2>&1 || true; }
[ "$(con_clave 'cl%40ve%5C1' | tail -1)" = 'error con <clave> en <url>' ] || fallo "respaldar.sh no tachó la clave decodificada o la URL"
con_clave 'cl%zzve' >"$WORK/mal.out"
{ grep -q 'mal codificado' "$WORK/mal.out" && ! grep -q 'cl%zzve' "$WORK/mal.out"; } || fallo "respaldar.sh aceptó o imprimió una clave mal codificada"
echo "== Respaldo de A (mismo script que el workflow)"
SUPABASE_DB_URL="$A" AGE_RECIPIENT="$PUB" SUPABASE="$SB" scripts/respaldar.sh "$WORK/respaldo.tar.age"
tar -tf <(age -d -i "$WORK/id.txt" "$WORK/respaldo.tar.age") | sort | tr '\n' ' ' | grep -q 'migraciones.sql' || fallo "el respaldo no trae migraciones.sql"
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
# 3b) migraciones.sql se carga tal cual en una base vacía: mismas versiones y SQL de cada migración presente
psql "$B" -Atq -c "create database mig_vacia" >/dev/null
BV="${B%/postgres}/mig_vacia"
age -d -i "$WORK/id.txt" "$WORK/respaldo.tar.age" | tar -xOf - migraciones.sql >"$WORK/migraciones.sql"
psql "$BV" -v ON_ERROR_STOP=1 -q -f "$WORK/migraciones.sql" >/dev/null 2>&1 || fallo "migraciones.sql no carga en una base vacía"
[ "$(psql "$BV" -Atq -c "select version from supabase_migrations.schema_migrations order by 1" | md5sum)" = "$(psql "$B" -Atq -c "select version from supabase_migrations.schema_migrations order by 1" | md5sum)" ] || fallo "las versiones de migraciones.sql no coinciden con las del destino"
[ "$(psql "$BV" -Atq -c "select count(*) from supabase_migrations.schema_migrations where coalesce(array_length(statements,1),0) = 0")" = 0 ] || fallo "migraciones.sql trae migraciones con statements vacío"
psql "$B" -Atq -c "drop database mig_vacia" >/dev/null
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

echo "== Login en B (ensucia auth.audit_log_entries) y segunda restauración con --forzar (debe dejar B igual)"
login_demo ${B_PREFIJO}1 "$B" || fallo "el login en B falló"
# sin confirmación y sin terminal, con solo el host, o con el mismo host y otro usuario, no borra nada
if scripts/restaurar-respaldo.sh --forzar "$WORK/respaldo.tar.age" "$WORK/id.txt" "$B" </dev/null >/dev/null 2>&1; then fallo "--forzar corrió sin confirmación"; fi
if CONFIRMAR=127.0.0.1 scripts/restaurar-respaldo.sh --forzar "$WORK/respaldo.tar.age" "$WORK/id.txt" "$B" >/dev/null 2>&1; then fallo "--forzar corrió confirmando solo el host"; fi
if CONFIRMAR=postgres.otroproyecto@127.0.0.1 scripts/restaurar-respaldo.sh --forzar "$WORK/respaldo.tar.age" "$WORK/id.txt" "$B" >/dev/null 2>&1; then fallo "--forzar corrió con el mismo host y otro usuario"; fi
CONFIRMAR=postgres@127.0.0.1 scripts/restaurar-respaldo.sh --forzar "$WORK/respaldo.tar.age" "$WORK/id.txt" "${B/postgres:postgres@/:postgres@}" >"$WORK/sinusuario.out" 2>&1 && fallo "--forzar corrió con una URL sin usuario"
grep -q "no trae usuario" "$WORK/sinusuario.out" || fallo "--forzar no abortó por falta de usuario"
psql "$B" -Atq -c "select count(*) from app.org" | grep -qv '^0$' || fallo "una confirmación fallida borró datos"
CONFIRMAR=postgres@127.0.0.1 scripts/restaurar-respaldo.sh --forzar "$WORK/respaldo.tar.age" "$WORK/id.txt" "${B/postgres:/%70ostgres:}" >"$WORK/forzar.out" 2>&1 || { tail -5 "$WORK/forzar.out" >&2; fallo "--forzar falló"; }
grep -q "BORRAR" "$WORK/forzar.out" || fallo "--forzar no mostró qué iba a borrar"
psql "$B" -Atq -F'|' -f scripts/conteo-tablas.sql | diff -q "$WORK/conteo_a.txt" - >/dev/null || fallo "tras --forzar B difiere de A"
comparar_sql | psql "$B" -v ON_ERROR_STOP=1 -Atq -F'|' | diff -q "$WORK/chk_a.txt" - >/dev/null || fallo "tras --forzar los chequeos de B difieren de A"

echo "== Cierre de sesiones tras restaurar: postgres puede borrar auth.sessions y auth.refresh_tokens"
[ "$(psql "$B" -Atq -c "select count(*) from auth.sessions")" -gt 0 ] || fallo "B no tiene sesiones: la prueba no probaría nada"
psql "$B" -v ON_ERROR_STOP=1 -Atq -c "delete from auth.sessions; delete from auth.refresh_tokens" >/dev/null || fallo "no se pudieron borrar las sesiones"
[ "$(psql "$B" -Atq -c "select (select count(*) from auth.sessions) + (select count(*) from auth.refresh_tokens) + (select count(*) from auth.mfa_amr_claims)")" = 0 ] || fallo "quedaron sesiones o tokens"
echo "== Login en B con un usuario de demostración"
login_demo ${B_PREFIJO}1 "$B" || fallo "el login en B falló"

echo
if [ "$FALLOS" -eq 0 ]; then echo "SIMULACRO OK: A y B coinciden"; else echo "SIMULACRO FALLÓ: $FALLOS problema(s)"; exit 1; fi
