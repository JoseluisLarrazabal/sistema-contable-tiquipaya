#!/usr/bin/env bash
# CTB-01: dos sesiones reales activan a la vez dos planes distintos con la misma fecha; exactamente una gana
# (el advisory lock de activar_plan serializa). Requiere la base local (pnpm db:start). Corre en CI (job db).
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=cccccccc-0000-0000-0000-0000000000d1
USR=cccccccc-0000-0000-0000-0000000000d2
P1=cccccccc-0000-0000-0000-0000000000d3
P2=cccccccc-0000-0000-0000-0000000000d4
OUT=$(mktemp -d)
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
cleanup() {
  # El plan activo no se vacía: primero vuelve a borrador (permitido al último plan activo).
  q -c "update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id='$ORG';
        delete from app.cuenta where org_id='$ORG'; delete from app.plan_cuentas where org_id='$ORG';
        alter table app.permiso_plan disable trigger no_borrar; delete from app.permiso_plan where org_id='$ORG'; alter table app.permiso_plan enable always trigger no_borrar;
        delete from app.usuario_rol where org_id='$ORG'; delete from app.org where id='$ORG';
        delete from auth.users where id='$USR';" >/dev/null || true
  rm -rf "$OUT"
}
trap cleanup EXIT
q -c "insert into auth.users (id, email) values ('$USR','concurrencia-plan@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia plan');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$USR','ADM');
      -- La que pierde ya encuentra un plan activo: sin el permiso se quedaría en la contraseña y no llegaría a la regla que se prueba.
      select public.otorgar_permiso_plan('$USR');
      insert into app.plan_cuentas (id, org_id, codigo, nombre) values ('$P1','$ORG','a','A'), ('$P2','$ORG','b','B');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
        values ('$ORG','$P1','1','Caja','deudora','activo',true), ('$ORG','$P2','1','Caja','deudora','activo',true);" >/dev/null
for p in $P1 $P2; do
  # pausa dentro de la transacción para forzar solapamiento; el perdedor espera el lock y luego es rechazado
  ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "begin;
      select set_config('request.jwt.claims','{\"sub\":\"$USR\"}',true);
      select public.activar_plan('$p','2031-01-01');
      select pg_sleep(0.5); commit;" >/dev/null 2>"$OUT/$p.err" && echo ok >"$OUT/$p.res" || echo fail >"$OUT/$p.res" ) &
done
wait
ok=$(cat "$OUT"/*.res | grep -c '^ok$' || true)
activos=$(q -c "select count(*) from app.plan_cuentas where org_id='$ORG' and vigente_desde is not null")
# El perdedor debe recibir el rechazo de la regla (con el lock), no un choque del índice único.
regla=$(cat "$OUT"/*.err | grep -c 'la vigencia debe ser posterior' || true)
if [ "$ok" = 1 ] && [ "$activos" = 1 ] && [ "$regla" = 1 ]; then
  echo "OK: dos activaciones simultáneas con la misma fecha -> una gana, una rechazada"
else
  echo "FALLO: exitosas=$ok activos=$activos"; cat "$OUT"/*.err; exit 1
fi
