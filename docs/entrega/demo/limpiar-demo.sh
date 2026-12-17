#!/usr/bin/env bash
# DEMO-01: Segundo comando para dejar la base local vacía otra vez.
# Uso: bash docs/entrega/demo/limpiar-demo.sh
# Solo trabaja contra la base local de Supabase; nunca contra producción.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$DIR/../../.." && pwd)"
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"

if [[ -n "${VERCEL:-}" || -n "${CI_PROD:-}" ]]; then
  echo "ERROR: DEMO-01 no puede ejecutarse en producción." >&2
  exit 1
fi
if [[ ! "$DB" =~ ^postgresql://[^@]+@(127\.0\.0\.1|localhost)(:[0-9]+)?/ ]]; then
  echo "ERROR: DB_URL debe apuntar a localhost o 127.0.0.1 (recibido: $DB)." >&2
  exit 1
fi

SUPABASE_BIN="${SUPABASE_BIN:-$ROOT/node_modules/.bin/supabase}"
if [[ ! -x "$SUPABASE_BIN" ]]; then
  echo "ERROR: no se encontró supabase CLI en $SUPABASE_BIN." >&2
  exit 1
fi

echo "Dejando la base local vacía (reset local)..."
cd "$ROOT"
"$SUPABASE_BIN" db reset
echo "Base local vacía otra vez."
