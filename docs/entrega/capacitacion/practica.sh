#!/usr/bin/env bash
# Sistema de práctica con datos ficticios, en esta computadora. No toca producción: usa la base local de Supabase de esta carpeta.
#   practica.sh encender    lo levanta (también después de reiniciar la computadora)
#   practica.sh reiniciar   borra lo practicado y vuelve a los datos del principio
#   practica.sh estado      dice si funciona y en qué dirección
#   practica.sh apagar      lo apaga; los datos quedan guardados
set -euo pipefail
cd "$(dirname "$0")/../../.."
RAIZ=$PWD PUERTO=3400 SEGURO=3443 DATOS="$HOME/.local/share/smtt-practica"
SB="$RAIZ/node_modules/.bin/supabase"

direccion() { ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.*src \([0-9.]*\).*/\1/p' | head -1; }
servicio() { systemctl --user stop "$1" 2>/dev/null || true; systemctl --user reset-failed "$1" 2>/dev/null || true
  systemd-run --user --quiet --unit="$1" --working-directory="$RAIZ" -p Restart=on-failure --setenv=PATH="$PATH" "${@:2}"; }

sembrar() {
  "$SB" db reset >/dev/null 2>&1 || { echo "No se pudo reiniciar la base."; exit 1; }
  pnpm -s db:demo >/dev/null 2>&1 || { echo "No se pudieron cargar los datos ficticios."; exit 1; }
  # El plan de la demostración no trae rubros; sin ellos, Estados financieros avisa por cada cuenta.
  docker exec "supabase_db_$PROYECTO" psql -U postgres -qc "update app.cuenta set rubro_eeff = nombre where imputable and rubro_eeff is null"
}

estado() {
  curl -fs -o /dev/null "http://127.0.0.1:$PUERTO/entrar" || { echo "No está encendido. Usa: practica.sh encender"; return 1; }
  echo "Funciona."
  echo "  En esta computadora:   http://localhost:$PUERTO"
  echo "  En otra de la red:     https://$(direccion):$SEGURO  (el navegador avisa que el certificado es propio: Avanzado, Continuar)"
  echo "  Usuario con@smtt.example, contraseña Demo-smtt-2026"
}

PROYECTO=$(sed -n 's/^ *"project_id": *"\([^"]*\)".*/\1/p' supabase/config.jsonc)
case "${1:-}" in
  encender)
    nueva=; docker volume inspect "supabase_db_$PROYECTO" >/dev/null 2>&1 || nueva=si
    "$SB" start -x studio,logflare,vector,realtime,edge-runtime,imgproxy,mailpit,postgres-meta,storage-api,supavisor >/dev/null 2>&1
    if [ ! -f .env.local ]; then
      eval "$("$SB" status -o env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY)=')"
      printf 'NEXT_PUBLIC_SUPABASE_URL=%s\nNEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=%s\n' "$API_URL" "$PUBLISHABLE_KEY" > .env.local
    fi
    [ -z "$nueva" ] || sembrar
    [ -f .next/BUILD_ID ] || pnpm build
    mkdir -p "$DATOS"
    [ -f "$DATOS/cert.pem" ] || openssl req -x509 -newkey rsa:2048 -nodes -days 60 -subj "/CN=Practica SMTT" -keyout "$DATOS/clave.pem" -out "$DATOS/cert.pem" 2>/dev/null
    chmod 600 "$DATOS/clave.pem"
    servicio smtt-practica-web "$(command -v node)" node_modules/next/dist/bin/next start -H 127.0.0.1 -p "$PUERTO"
    servicio smtt-practica-red "$(command -v node)" docs/entrega/capacitacion/puente-https.mjs "$SEGURO" "$PUERTO" "$DATOS"
    for _ in $(seq 30); do curl -fs -o /dev/null "http://127.0.0.1:$PUERTO/entrar" && break; sleep 1; done
    estado ;;
  reiniciar) sembrar; estado ;;
  estado) estado ;;
  apagar) systemctl --user stop smtt-practica-web smtt-practica-red 2>/dev/null || true; "$SB" stop ;;
  *) sed -n '2,6p' "$0"; exit 1 ;;
esac
