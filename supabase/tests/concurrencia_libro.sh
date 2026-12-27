#!/usr/bin/env bash
# CTB-02a: el libro bajo concurrencia real (sesiones psql en paralelo, COMMIT real). Requiere la base local
# (pnpm db:start). Corre en CI (job db). Repetible: limpia sus datos al empezar y al terminar.
#  (a) COMMIT con rol authenticated y JWT de AUX: el asiento pasa los triggers diferidos
#  (e) 20 asientos simultáneos desde una org sin serie AS: números 1..20 sin repetir
#  (b) contabilizar mientras se activa otro plan   (c) ... se cierra el periodo   (d) ... se cierra el fondo
#  (f) doble reversión simultánea
#  (g) fuera de READ COMMITTED se rechaza; el UPDATE directo de la vigencia de un plan espera a los asientos en curso
#  (h) doble envío del paso de saldos a un plan nuevo
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=cccccccc-0000-0000-0000-0000000000e1
ADM=cccccccc-0000-0000-0000-0000000000e2
AUX=cccccccc-0000-0000-0000-0000000000e3
P0=cccccccc-0000-0000-0000-0000000000e4
P1=cccccccc-0000-0000-0000-0000000000e5
P2=cccccccc-0000-0000-0000-0000000000e6
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
# El libro es inmutable: para limpiar se desactiva el trigger dentro de una transacción y se restaura ALWAYS.
limpiar() {
  q -c "begin;
    alter table app.asiento_linea disable trigger inmutable; alter table app.asiento disable trigger inmutable;
    delete from app.asiento_linea where org_id='$ORG'; delete from app.asiento where org_id='$ORG';
    alter table app.asiento_linea enable always trigger inmutable; alter table app.asiento enable always trigger inmutable;
    update app.plan_cuentas set vigente_desde = null, activado_por = null where id = '$P1';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where id = '$P0';
    delete from app.cuenta where org_id='$ORG'; delete from app.plan_cuentas where org_id='$ORG';
    delete from app.centro_costo where org_id='$ORG'; delete from app.serie_anio where org_id='$ORG'; delete from app.serie where org_id='$ORG';
    delete from app.parametro_gestion where org_id='$ORG'; delete from app.periodo where org_id='$ORG';
    alter table app.permiso_plan disable trigger no_borrar; delete from app.permiso_plan where org_id='$ORG'; alter table app.permiso_plan enable always trigger no_borrar;
    delete from app.gestion where org_id='$ORG'; delete from app.usuario_rol where org_id='$ORG';
    delete from app.org where id='$ORG'; delete from auth.users where id in ('$ADM','$AUX'); commit;" >/dev/null 2>&1 || true
}
cleanup() { limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar

ok() { echo "OK: $1"; }
fallo() { echo "FALLO: $1"; FALLOS=$((FALLOS + 1)); }
# comprobar <descripción> <esperado> <obtenido>
comprobar() { if [ "$2" = "$3" ]; then ok "$1"; else fallo "$1 (esperado '$2', obtenido '$3')"; fi; }
# Sesión en segundo plano: sesion <nombre> <sql>. Deja .res (ok|fail), .out y .err.
sesion() {
  ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "$2" >"$OUT/$1.out" 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res" ) &
}
LIN='[{"cuenta":"11","debe":10},{"cuenta":"41","haber":10}]'
# crear <glosa> <pausa en segundos> [fecha] [líneas]: crea un asiento como ADM y espera dentro de la transacción.
crear() { echo "$(jwt $ADM) select app.crear_asiento('${3:-2020-06-15}','ingreso','$1','${4:-$LIN}'::jsonb); select pg_sleep($2);"; }
LINF='[{"cuenta":"11","debe":10,"centro_costo":"%s"},{"cuenta":"41","haber":10}]'
# esperar_sleep <texto>: espera (máx. 10 s) a que la sesión que contiene ese texto esté dentro de su pg_sleep,
# es decir, que ya tomó sus bloqueos: así el orden entre sesiones no depende de la carga de la máquina.
esperar_sleep() {
  local m=${1//\'/\'\'}
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%$m%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  fallo "la sesión con '$1' no llegó a su pausa"
}
# esperar_bloqueo <texto de la consulta>: espera (máx. 10 s) a que una sesión esté bloqueada ejecutando esa consulta.
esperar_bloqueo() {
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where wait_event_type = 'Lock' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  return 1
}

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','libro-adm@test.local'), ('$AUX','libro-aux@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia libro');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX','AUX');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.plan_cuentas (id, org_id, codigo, nombre) values ('$P1','$ORG','p1','P1'), ('$P2','$ORG','p2','P2');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable)
        select '$ORG', p, c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp
        from unnest(array['$P0','$P1']::uuid[]) p cross join (values
          ('1','Activo','deudora','activo',false), ('11','Caja','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true)) c (codigo, nombre, nat, clase, imp);
      insert into app.centro_costo (org_id, codigo, nombre, vigente_desde) values ('$ORG','F1','F1','2020-01-01'), ('$ORG','F2','F2','2020-01-01');
      -- (b), (g) y (h) cambian de plan con uno activo: la base pide el permiso que da el servidor.
      select public.otorgar_permiso_plan('$ADM');
      $(jwt $ADM) select public.abrir_gestion(2020);" >/dev/null
SERIE_AS=$(q -c "select count(*) from app.serie where org_id='$ORG' and codigo='AS'")
comprobar "(e) la org parte sin serie AS" 0 "$SERIE_AS"

# ---------------------------------------------------------------- (e) 20 asientos simultáneos
for i in $(seq 1 20); do sesion "e$i" "begin; $(crear "e$i" 0.05) commit;"; done
wait
fallidas=$(cat "$OUT"/e*.res | grep -c '^fail$' || true)
comprobar "(e) las 20 sesiones terminan bien" 0 "$fallidas"
comprobar "(e) números AS consecutivos 1..20 sin repetir" "$(seq -s, 1 20)" "$(q -c "select string_agg(numero::text, ',' order by numero) from app.asiento where org_id='$ORG'")"
comprobar "(e) una sola serie AS, con ultimo = 20" "1/20" "$(q -c "select count(*) || '/' || max(ultimo) from app.serie where org_id='$ORG' and codigo='AS'")"

# ---------------------------------------------------------------- (a) COMMIT real con rol authenticated y JWT de AUX
q <<SQL >"$OUT/a.out" 2>"$OUT/a.err" && echo ok >"$OUT/a.res" || echo fail >"$OUT/a.res"
create function pg_temp.w(p_glosa text) returns uuid language sql security definer set search_path = ''
as \$\$ select app.crear_asiento('2020-06-15', 'ingreso', p_glosa, '$LIN'::jsonb) \$\$;
grant execute on function pg_temp.w(text) to authenticated;
begin;
set local role authenticated;
$(jwt $AUX)
select 'rol=' || app.rol_actual();
select pg_temp.w('commit real AUX');
commit;
SQL
comprobar "(a) COMMIT con authenticated y AUX termina bien" ok "$(cat "$OUT/a.res")"
comprobar "(a) el contexto era AUX" "rol=AUX" "$(grep '^rol=' "$OUT/a.out" || true)"
comprobar "(a) el asiento quedó con sus 2 líneas" 2 "$(q -c "select count(*) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id where a.org_id='$ORG' and a.glosa='commit real AUX'")"
# Una línea nueva sobre un asiento ya confirmado (otra transacción) se rechaza.
if q -c "insert into app.asiento_linea (org_id, asiento_id, n, cuenta_id, debe, haber)
         select a.org_id, a.id, 9, (select id from app.cuenta where plan_id='$P0' and codigo='11'), 5, 0 from app.asiento a where a.org_id='$ORG' and a.glosa='commit real AUX'" 2>"$OUT/a2.err"; then
  fallo "(a) una línea en otra transacción debió rechazarse"
else
  grep -q 'las líneas solo se agregan' "$OUT/a2.err" && ok "(a) línea añadida desde otra transacción: rechazada" || fallo "(a) rechazo con otro mensaje: $(cat "$OUT/a2.err")"
fi

# ---------------------------------------------------------------- (b) contabilizar mientras se activa otro plan
# b1: el asiento llega primero; la activación espera y, al despertar, ve el asiento y se rechaza.
sesion b1a "begin; $(crear b1 3 2020-07-10) commit;"
esperar_sleep "'b1','"
sesion b1b "begin; $(jwt $ADM) select public.activar_plan('$P1','2020-07-01'); commit;"
esperar_bloqueo "activar_plan" && ok "(b1) la activación quedó esperando al asiento" || fallo "(b1) la activación no esperó"
wait
comprobar "(b1) el asiento se contabiliza" ok "$(cat "$OUT/b1a.res")"
comprobar "(b1) la activación es rechazada" fail "$(cat "$OUT/b1b.res")"
grep -q 'ya hay asientos con fecha igual o posterior' "$OUT/b1b.err" && ok "(b1) con el motivo de la regla" || fallo "(b1) motivo inesperado: $(cat "$OUT/b1b.err")"
comprobar "(b1) el plan nuevo sigue en borrador" 0 "$(q -c "select count(*) from app.plan_cuentas where id='$P1' and vigente_desde is not null")"
# b2: la activación llega primero; el asiento espera y, al despertar, resuelve el plan NUEVO.
sesion b2b "begin; $(jwt $ADM) select public.activar_plan('$P1','2020-08-01'); select pg_sleep(3); commit;"
esperar_sleep "2020-08-01"
sesion b2a "begin; $(crear b2 0 2020-08-10) commit;"
esperar_bloqueo "crear_asiento" && ok "(b2) el asiento quedó esperando a la activación" || fallo "(b2) el asiento no esperó"
wait
comprobar "(b2) activación y asiento terminan bien" "ok ok" "$(cat "$OUT/b2b.res") $(cat "$OUT/b2a.res")"
comprobar "(b2) el asiento usa las cuentas del plan nuevo" "$P1" "$(q -c "select distinct c.plan_id from app.asiento a join app.asiento_linea l on l.asiento_id = a.id join app.cuenta c on c.id = l.cuenta_id where a.org_id='$ORG' and a.glosa='b2'")"

# ---------------------------------------------------------------- (c) contabilizar mientras se cierra el periodo
cambiar() { echo "$(jwt $ADM) select public.cambiar_estado_periodo((select id from app.periodo where org_id='$ORG' and fecha_inicio='$1'), '$2'); select pg_sleep($3);"; }
estado() { q -c "select estado from app.periodo where org_id='$ORG' and fecha_inicio='$1'"; }
# c1: el asiento llega primero; el cambio de estado espera (FOR SHARE vs FOR UPDATE) y el asiento queda en el periodo.
sesion c1a "begin; $(crear c1 3 2020-09-15) commit;"
esperar_sleep "'c1','"
sesion c1b "begin; $(cambiar 2020-09-01 en_revision 0) commit;"
esperar_bloqueo "cambiar_estado_periodo" && ok "(c1) el cambio de estado esperó al asiento" || fallo "(c1) el cambio de estado no esperó"
wait
comprobar "(c1) asiento y cambio de estado terminan bien" "ok ok" "$(cat "$OUT/c1a.res") $(cat "$OUT/c1b.res")"
comprobar "(c1) el asiento está en el periodo y este quedó en_revision" "1/en_revision" "$(q -c "select count(*) from app.asiento where org_id='$ORG' and glosa='c1'")/$(estado 2020-09-01)"
# c2: el cambio de estado llega primero; el asiento espera y, al despertar, ve el periodo cerrado y se rechaza.
sesion c2b "begin; $(cambiar 2020-10-01 en_revision 3) commit;"
esperar_sleep "fecha_inicio='2020-10-01'"
sesion c2a "begin; $(crear c2 0 2020-10-15) commit;"
esperar_bloqueo "crear_asiento" && ok "(c2) el asiento esperó el cambio de estado" || fallo "(c2) el asiento no esperó"
wait
comprobar "(c2) el asiento es rechazado" fail "$(cat "$OUT/c2a.res")"
grep -q 'el periodo de la fecha 2020-10-15 está en_revision' "$OUT/c2a.err" && ok "(c2) con el motivo de la regla" || fallo "(c2) motivo inesperado: $(cat "$OUT/c2a.err")"
comprobar "(c2) no quedó asiento en el periodo" 0 "$(q -c "select count(*) from app.asiento where org_id='$ORG' and glosa='c2'")"

# ---------------------------------------------------------------- (d) contabilizar mientras se cierra el fondo
cerrar() { echo "$(jwt $ADM) select public.cerrar_centro_costo((select id from app.centro_costo where org_id='$ORG' and codigo='$1'), '2020-10-31', 'prueba'); select pg_sleep($2);"; }
# d1: el asiento llega primero; el cierre espera (FOR SHARE vs FOR UPDATE) y, al despertar, ve la línea y se rechaza.
sesion d1a "begin; $(crear d1 3 2020-11-15 "$(printf "$LINF" F1)") commit;"
esperar_sleep "'d1','"
sesion d1b "begin; $(cerrar F1 0) commit;"
esperar_bloqueo "cerrar_centro_costo" && ok "(d1) el cierre del fondo esperó al asiento" || fallo "(d1) el cierre no esperó"
wait
comprobar "(d1) el asiento se contabiliza" ok "$(cat "$OUT/d1a.res")"
comprobar "(d1) el cierre es rechazado" fail "$(cat "$OUT/d1b.res")"
grep -q 'el fondo tiene asientos posteriores' "$OUT/d1b.err" && ok "(d1) con el motivo de la regla" || fallo "(d1) motivo inesperado: $(cat "$OUT/d1b.err")"
# d2: el cierre llega primero; el asiento espera y, al despertar, ve el fondo cerrado y se rechaza.
sesion d2b "begin; $(cerrar F2 3) commit;"
esperar_sleep "codigo='F2'"
sesion d2a "begin; $(crear d2 0 2020-11-20 "$(printf "$LINF" F2)") commit;"
esperar_bloqueo "crear_asiento" && ok "(d2) el asiento esperó el cierre del fondo" || fallo "(d2) el asiento no esperó"
wait
comprobar "(d2) el cierre se confirma" ok "$(cat "$OUT/d2b.res")"
comprobar "(d2) el asiento es rechazado" fail "$(cat "$OUT/d2a.res")"
grep -q 'el fondo F2 no está vigente' "$OUT/d2a.err" && ok "(d2) con el motivo de la regla" || fallo "(d2) motivo inesperado: $(cat "$OUT/d2a.err")"
comprobar "(d2) ninguna línea usa el fondo cerrado" 0 "$(q -c "select count(*) from app.asiento_linea l join app.centro_costo f on f.id = l.centro_costo_id where f.org_id='$ORG' and f.codigo='F2'")"

# ---------------------------------------------------------------- (f) doble reversión simultánea
ORIG=$(q -c "select id from app.asiento where org_id='$ORG' and glosa='e1'")
for i in 1 2; do
  sesion "f$i" "begin; $(jwt $ADM) select app.revertir_asiento('$ORIG','2020-12-01','reversión $i'); select pg_sleep(1.5); commit;"
done
wait
comprobar "(f) exactamente una reversión gana" 1 "$(cat "$OUT"/f?.res | grep -c '^ok$' || true)"
comprobar "(f) la otra recibe P0001 legible" 1 "$(cat "$OUT"/f?.err | grep -c 'ya fue revertido' || true)"
comprobar "(f) queda una sola reversión" 1 "$(q -c "select count(*) from app.asiento where org_id='$ORG' and revierte_a='$ORIG'")"

# ---------------------------------------------------------------- (g) aislamiento y UPDATE directo de la vigencia
for nivel in "repeatable read" "serializable"; do
  sesion "g1" "begin isolation level $nivel; $(crear g1 0 2020-06-15) commit;"
  wait
  comprobar "(g) crear_asiento en $nivel es rechazado" fail "$(cat "$OUT/g1.res")"
  grep -q 'READ COMMITTED' "$OUT/g1.err" && ok "(g) con el motivo de la regla" || fallo "(g) motivo inesperado: $(cat "$OUT/g1.err")"
  sesion "g2" "begin isolation level $nivel; update app.plan_cuentas set vigente_desde = '2021-01-01', activado_por = '$ADM' where id = '$P2'; commit;"
  wait
  comprobar "(g) activar un plan en $nivel es rechazado" fail "$(cat "$OUT/g2.res")"
  grep -q 'READ COMMITTED' "$OUT/g2.err" && ok "(g) con el motivo de la regla" || fallo "(g) motivo inesperado: $(cat "$OUT/g2.err")"
done
# g3: el asiento llega primero; el UPDATE directo (sin activar_plan) espera su candado y, al despertar, ve el asiento.
sesion g3a "begin; $(crear g3 3 2020-12-15) commit;"
esperar_sleep "'g3','"
sesion g3b "begin; update app.plan_cuentas set vigente_desde = '2020-12-01', activado_por = '$ADM' where id = '$P2'; commit;"
esperar_bloqueo "update app.plan_cuentas" && ok "(g3) el UPDATE directo esperó al asiento" || fallo "(g3) el UPDATE directo no esperó"
wait
comprobar "(g3) el asiento se contabiliza" ok "$(cat "$OUT/g3a.res")"
comprobar "(g3) el UPDATE directo es rechazado" fail "$(cat "$OUT/g3b.res")"
grep -q 'ya hay asientos con fecha igual o posterior' "$OUT/g3b.err" && ok "(g3) con el motivo de la regla" || fallo "(g3) motivo inesperado: $(cat "$OUT/g3b.err")"

# ---------------------------------------------------------------- (h) CTB-07: doble envío del paso de saldos al plan nuevo, con un asiento del plan viejo en curso
viejos() { q -c "select count(*) from (select 1 from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where c.plan_id = '$P0' group by c.id, l.centro_costo_id having sum(l.debe - l.haber) <> 0) x"; }
sesion h0 "begin; $(crear h0 3 2020-07-20) commit;"
esperar_sleep "'h0','"
for i in 1 2; do sesion "h$i" "begin; $(jwt $ADM) select public.traspasar_saldos_plan('$P1'); select pg_sleep(1); commit;"; done
esperar_bloqueo "traspasar_saldos_plan" && ok "(h) el paso de saldos espera al asiento en curso" || fallo "(h) el paso de saldos no esperó"
wait
comprobar "(h) el asiento en curso se confirma y un solo envío pasa los saldos" "ok 1" "$(cat "$OUT/h0.res") $(cat "$OUT"/h[12].res | grep -c '^ok$' || true)"
comprobar "(h) el otro recibe su motivo" 1 "$(cat "$OUT"/h[12].err | grep -c 'No queda ningún saldo' || true)"
comprobar "(h) el plan viejo queda en cero, con el asiento en curso incluido" 0 "$(viejos)"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: libro contable bajo concurrencia"
