#!/usr/bin/env bash
# CTB-05: dos cierres de la misma gestión a la vez dejan uno solo, y reabrir un mes mientras se envía a revisión no deja un mes abierto en una gestión en revisión.
# Requiere la base local (pnpm db:start). Corre en CI (job db).
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=cccccccc-0000-0000-0000-0000000000e1
USR=cccccccc-0000-0000-0000-0000000000e2
OUT=$(mktemp -d)
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
limpiar() {
  local T="asiento_linea asiento eeff_contenido" t
  q -c "begin;
    $(for t in $T; do echo "alter table app.$t disable trigger inmutable;"; done)
    $(for t in gestion_cierre eeff_contenido eeff_version asiento_linea asiento serie_anio serie; do echo "delete from app.$t where org_id = '$ORG';"; done)
    $(for t in $T; do echo "alter table app.$t enable always trigger inmutable;"; done)
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    $(for t in centro_costo cuenta plan_cuentas parametro_gestion periodo gestion usuario_rol; do echo "delete from app.$t where org_id = '$ORG';"; done)
    delete from app.org where id = '$ORG'; delete from auth.users where id = '$USR'; commit;" >/dev/null 2>"$OUT/limpiar.err" || cat "$OUT/limpiar.err"
}
cleanup() { limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar
YO="select set_config('request.jwt.claims','{\"sub\":\"$USR\"}',true);"
q -c "insert into auth.users (id, email) values ('$USR','concurrencia-gestion@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia gestion');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$USR','ADM');
      insert into app.plan_cuentas (org_id, codigo, nombre, vigente_desde, activado_por) values ('$ORG','a','A','2025-01-01','$USR');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
        select '$ORG', p.id, v.c, v.c, v.n::app.naturaleza_cuenta, v.k::app.clase_cuenta, length(v.c) > 1 from app.plan_cuentas p,
          (values ('1','deudora','activo'),('11','deudora','activo'),('3','acreedora','patrimonio'),('31','acreedora','patrimonio'),('32','acreedora','patrimonio'),('4','acreedora','ingreso'),('41','acreedora','ingreso')) v (c, n, k)
        where p.org_id = '$ORG';" >/dev/null
q -c "begin; $YO select public.abrir_gestion(2025), public.abrir_gestion(2026); select public.guardar_cuentas_cierre('31','32','32');
      select public.guardar_centro_costo('F','Fondo','2025-01-01');
      select app.crear_asiento('2025-03-01','ajuste','Ingreso','[{\"cuenta\":\"11\",\"debe\":100},{\"cuenta\":\"41\",\"haber\":100,\"centro_costo\":\"F\"}]');
      select public.iniciar_ajustes(2025);
      do \$\$ declare v uuid; begin
        for v in select p.id from app.periodo p join app.gestion g on g.id = p.gestion_id where p.org_id = '$ORG' and g.anio = 2025 loop
          perform public.cambiar_estado_periodo(v, 'en_revision'); perform public.cambiar_estado_periodo(v, 'cerrado');
        end loop; end \$\$; commit;" >/dev/null
MES=$(q -c "select id from app.periodo where org_id='$ORG' and fecha_inicio='2025-12-01'")
corre() { # nombre, sentencia: la pausa dentro de la transacción fuerza el solapamiento
  psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "begin; $YO $2; select pg_sleep(0.5); commit;" >/dev/null 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res"
}
corre mes "select public.cambiar_estado_periodo('$MES','abierto','Prueba')" & corre envio "select public.enviar_a_revision(2025)" & wait
E1=$(q -c "select g.etapa || ' ' || p.estado from app.gestion g join app.periodo p on p.gestion_id = g.id where p.id='$MES'")
if grep -q 'deadlock' "$OUT"/*.err || { [ "$E1" != "en_revision cerrado" ] && [ "$E1" != "en_ajustes abierto" ]; }; then echo "FALLO: envío y mes: $E1"; cat "$OUT"/*.err; exit 1; fi
if [ "$E1" = "en_ajustes abierto" ]; then
  q -c "begin; $YO select public.cambiar_estado_periodo('$MES','en_revision'); select public.cambiar_estado_periodo('$MES','cerrado'); select public.enviar_a_revision(2025); commit;" >/dev/null
fi
q -c "begin; $YO select public.aprobar_eeff(2025,'Persona Ficticia','M-1'); commit;" >/dev/null
corre c1 "select public.cerrar_gestion(2025)" & corre c2 "select public.cerrar_gestion(2025)" & wait
ok=$(cat "$OUT"/c?.res | grep -c '^ok$' || true)
regla=$(cat "$OUT"/c?.err | grep -c 'está cerrada: ese paso ya no corresponde' || true)
n=$(q -c "select count(*) from app.asiento where org_id='$ORG' and tipo in ('cierre','apertura')")
if [ "$ok" = 1 ] && [ "$regla" = 1 ] && [ "$n" = 2 ]; then
  echo "OK: envío y reapertura de un mes a la vez ($E1); dos cierres simultáneos -> uno solo, con su traslado"
else
  echo "FALLO: exitosos=$ok asientos=$n"; cat "$OUT"/c?.err; exit 1
fi
