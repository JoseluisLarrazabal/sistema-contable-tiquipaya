#!/usr/bin/env bash
# KAR-08: deuda de hojas bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) doble envío con la misma clave: una sola deuda y la misma respuesta
#  (b) dos reconocimientos de la misma gestión a la vez: pasa uno
#  (c) nivelar mientras se reconoce: el cobro espera y abona la cuenta por cobrar, sin segundo ingreso
#  (d) reconocer mientras se nivela: espera y se rechaza
#  (e) nivelar mientras Contabilidad cobra una parte: espera y se rechaza, sin cobrar dos veces
#  (f) Cuentas cobra todo con OTRA caja y la ventanilla nivela a la vez: espera en el vehículo, sin interbloqueo ni segundo ingreso
#  (g) nivelar mientras Cuentas salda la deuda sin dinero (rendición): espera y se rechaza
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=bcbcbcbc-0000-0000-0000-0000000000d1
ADM=bcbcbcbc-0000-0000-0000-0000000000d2
AUX=bcbcbcbc-0000-0000-0000-0000000000d3
CON=bcbcbcbc-0000-0000-0000-0000000000d4
P0=bcbcbcbc-0000-0000-0000-0000000000d5
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  local T="deuda_hojas obligacion obligacion_movimiento asiento_linea asiento operacion_detalle operacion_linea operacion"
  q -c "begin;
    $(for t in $T; do echo "alter table app.$t disable trigger inmutable;"; done)
    alter table app.kardex_cobro disable trigger kardex_escritura;
    alter table app.vehiculo_placa disable trigger historia; alter table app.titularidad disable trigger historia;
    alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
    delete from app.deuda_hojas where org_id = '$ORG'; delete from app.hoja_previa where org_id = '$ORG';
    delete from app.obligacion_movimiento where org_id = '$ORG'; delete from app.obligacion_cuota where org_id = '$ORG';
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.obligacion where org_id = '$ORG'; delete from app.operacion_motivo where org_id = '$ORG';
    delete from app.operacion_detalle where org_id = '$ORG'; delete from app.impresion where org_id = '$ORG'; delete from app.kardex_cobro where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.titularidad where org_id = '$ORG'; delete from app.vehiculo_placa where org_id = '$ORG';
    delete from app.vehiculo where org_id = '$ORG'; delete from app.persona where org_id = '$ORG';
    $(for t in $T; do echo "alter table app.$t enable always trigger inmutable;"; done)
    alter table app.kardex_cobro enable always trigger kardex_escritura;
    alter table app.vehiculo_placa enable always trigger historia; alter table app.titularidad enable always trigger historia;
    alter table app.persona enable always trigger no_borrar; alter table app.vehiculo enable always trigger no_borrar;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.tarifa where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG';
    delete from app.caja_usuario where org_id = '$ORG'; delete from app.caja where org_id = '$ORG'; delete from app.centro_costo where org_id = '$ORG';
    delete from app.cuenta_deuda where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$AUX','$CON'); commit;" >/dev/null 2>"$OUT/limpiar.err" \
    || { echo "no se pudo limpiar:"; cat "$OUT/limpiar.err"; exit 1; }
}
cleanup() { [ -z "${REGLA:-}" ] || q -c "$REGLA" || true; limpiar || true; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar

ok() { echo "OK: $1"; }
fallo() { echo "FALLO: $1"; FALLOS=$((FALLOS + 1)); }
comprobar() { if [ "$2" = "$3" ]; then ok "$1"; else fallo "$1 (esperado '$2', obtenido '$3')"; fi; }
sesion() {
  ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "$2" >"$OUT/$1.out" 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res" ) &
}
esperar_sleep() {
  local m=${1//\'/\'\'}
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%$m%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  fallo "la sesión con '$1' no llegó a su pausa"
}
esperar_bloqueo() {
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where wait_event_type = 'Lock' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  return 1
}
res() { echo "$(cat "$OUT/${1}1.res") $(cat "$OUT/${1}2.res")"; }
# como <usuario> <select> <pausa>: la pausa va dentro de la transacción y retiene los candados hasta el COMMIT.
como() { echo "begin; set local role authenticated; $(jwt $1) select $2; select pg_sleep(${3:-0}); commit;"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','dh-adm@test.local'), ('$AUX','dh-aux@test.local'), ('$CON','dh-con@test.local');
      insert into app.org (id, nombre, created_at) values ('$ORG','Concurrencia deuda de hojas', '2020-01-01');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX','AUX'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, c.aux from (values
          ('1','Activo','deudora','activo',false,false), ('11','Activo corriente','deudora','activo',false,false),
          ('111','Disponible','deudora','activo',false,false), ('11101','Cajas','deudora','activo',false,false),
          ('1110101','Caja','deudora','activo',true,false), ('1110102','Caja 2','deudora','activo',true,false), ('112','Exigible','deudora','activo',false,false),
          ('11201','Derechos de cobro','deudora','activo',false,false), ('1120103','Nivelaciones por cobrar','deudora','activo',true,true),
          ('4','Ingresos','acreedora','ingreso',false,false), ('41','Nivelación','acreedora','ingreso',true,false),
          ('5','Gastos','deudora','gasto',false,false), ('51','Condonaciones','deudora','gasto',true,false)) c (codigo, nombre, nat, clase, imp, aux);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from now())::int + 1) y;
      select public.configurar_serie(s,s,0) from unnest(array['NV','RC']) s;
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','1110101');
      select public.guardar_caja('CA2','Caja dos','ingresos','BOB','1110102');
      select public.asignar_caja('$AUX','ingresos','BOB','CAJ'), public.asignar_caja('$CON','ingresos','BOB','CA2');
      select public.guardar_centro_costo('ADM','ADM','2020-01-01');
      select public.marcar_cuenta_deuda('1120103','cobrar');
      select public.guardar_concepto('NIVEL','Nivelación','ingreso_restringido','NV',null,false,true,false,'{ADM,CON,AUX}');
      select public.guardar_concepto('COBRO','Cobro de deudas','cobro_cxc','RC',null,true,true);
      select public.fijar_uso_concepto('nivelacion','NIVEL'), public.fijar_uso_concepto('deuda_entrada','COBRO');
      $(jwt $CON) select public.guardar_tarifa('NIVEL','2020-01-01',80);
      $(jwt $ADM) select public.guardar_regla('NIVEL','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('COBRO','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"importe\":\"obligacion\"}]');
      select public.guardar_persona(null,'DH-1','Titular Uno','1111111','natural');" >/dev/null
T1=$(q -c "select id from app.persona where org_id='$ORG' and codigo='DH-1'")
# Dos gestiones atrás: terminada seguro y sin semana 52 por vender.
G=$(q -c "select app.gestion_en_curso('$ORG', app.hoy('$ORG')) - 2")
FIN=$(q -c "select app.inicio_gestion('$ORG', $G + 1) - 1")
declare -a V
for n in 1 2 3 4 5 6 7; do
  V[$n]=$(q -c "$(jwt $ADM) select public.registrar_vehiculo('DH$n','hoja_ruta',null,'810${n}DDD','$T1','2020-06-01')" | tail -1)
  q -c "$(jwt $CON) select public.guardar_hojas_previas('${V[$n]}', $G, 30, false, null)" >/dev/null
done
reconocer() { como $CON "public.reconocer_deuda_hojas('$1', '$2', $G, '$FIN', 1760)::text" "${3:-0}"; }
nivelar() { como $AUX "public.nivelar_hojas('$1', '$2', $G, 1760)::text" "${3:-0}"; }
deudas() { q -c "select count(*) from app.deuda_hojas where org_id='$ORG' and vehiculo_id='$1'"; }
haber() { q -c "select coalesce(sum(l.haber - l.debe), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.org_id='$ORG' and c.codigo = '$1'"; }

# ---------------------------------------------------------------- (a) doble envío
sesion a1 "$(reconocer doble ${V[1]} 3)"
esperar_sleep "doble"
sesion a2 "$(reconocer doble ${V[1]})"
esperar_bloqueo "doble" && ok "(a) el reenvío espera" || fallo "(a) el reenvío no esperó"
wait
comprobar "(a) las dos responden" "ok ok" "$(res a)"
comprobar "(a) una sola deuda" 1 "$(deudas ${V[1]})"
comprobar "(a) la misma respuesta" "$(grep '"codigo"' "$OUT/a1.out")" "$(grep '"codigo"' "$OUT/a2.out")"

# ---------------------------------------------------------------- (b) dos reconocimientos a la vez
sesion b1 "$(reconocer b-uno ${V[2]} 3)"
esperar_sleep "b-uno"
sesion b2 "$(reconocer b-dos ${V[2]})"
esperar_bloqueo "b-dos" && ok "(b) el segundo espera" || fallo "(b) el segundo no esperó"
wait
comprobar "(b) pasa uno solo" "ok fail" "$(res b)"
grep -q 'ya tiene la deuda' "$OUT/b2.err" && ok "(b) con su motivo" || fallo "(b) otro error: $(cat "$OUT/b2.err")"
comprobar "(b) una sola deuda" 1 "$(deudas ${V[2]})"

# ---------------------------------------------------------------- (c) nivelar mientras se reconoce
ANTES=$(haber 41)
sesion c1 "$(reconocer c-uno ${V[3]} 3)"
esperar_sleep "c-uno"
sesion c2 "$(nivelar cccccccc-0000-0000-0000-000000000001 ${V[3]})"
esperar_bloqueo "nivelar_hojas" && ok "(c) el cobro espera" || fallo "(c) el cobro no esperó"
wait
comprobar "(c) pasan los dos" "ok ok" "$(res c)"
comprobar "(c) el ingreso entra una sola vez" 1760.00 "$(q -c "select ($(haber 41) - $ANTES)::numeric(18,2)")"
comprobar "(c) la deuda queda saldada" 0.00 "$(q -c "select app.deuda_hojas_saldo(org_id, obligacion_id) from app.deuda_hojas where vehiculo_id='${V[3]}'")"

# ---------------------------------------------------------------- (d) reconocer mientras se nivela
sesion d1 "$(nivelar dddddddd-0000-0000-0000-000000000001 ${V[4]} 3)"
esperar_sleep "nivelar_hojas"
sesion d2 "$(reconocer d-dos ${V[4]})"
esperar_bloqueo "d-dos" && ok "(d) el reconocimiento espera" || fallo "(d) el reconocimiento no esperó"
wait
comprobar "(d) pasa el cobro y no la deuda" "ok fail" "$(res d)"
grep -q 'no debe nada' "$OUT/d2.err" && ok "(d) porque ya está al día" || fallo "(d) otro error: $(cat "$OUT/d2.err")"
comprobar "(d) sin deuda" 0 "$(deudas ${V[4]})"

# ---------------------------------------------------------------- (e) pago parcial en Cuentas contra la ventanilla
q -c "$(reconocer e-uno ${V[5]})" >/dev/null
OB=$(q -c "select obligacion_id from app.deuda_hojas where vehiculo_id='${V[5]}'")
sesion e1 "$(como $CON "public.cobrar_pagar_obligacion('e-parte', '{\"obligacion_id\":\"$OB\",\"caja\":\"CA2\",\"importe\":100}')::text" 3)"
esperar_sleep "e-parte"
sesion e2 "$(nivelar eeeeeeee-0000-0000-0000-000000000001 ${V[5]})"
esperar_bloqueo "nivelar_hojas" && ok "(e) el cobro espera" || fallo "(e) el cobro no esperó"
wait
comprobar "(e) pasa la parte y no la ventanilla" "ok fail" "$(res e)"
grep -q 'pagos parciales' "$OUT/e2.err" && ok "(e) con su motivo" || fallo "(e) otro error: $(cat "$OUT/e2.err")"

# ---------------------------------------------------------------- (f) pago total en Cuentas con otra caja contra la ventanilla
ob() { q -c "select obligacion_id from app.deuda_hojas where org_id='$ORG' and vehiculo_id='$1'"; }
q -c "$(reconocer f-uno ${V[6]})" >/dev/null
ANTES=$(haber 41)
# Un tercero retiene el concepto de cobro: Cuentas queda parada con la deuda tomada y antes de registrar su recibo. Sin el candado
# del vehículo, la ventanilla toma el vehículo en esa ventana y las dos se interbloquean.
sesion f0 "begin; select 1 from app.concepto where org_id = '$ORG' and codigo = 'COBRO' for update; select pg_sleep(5); commit;"
esperar_sleep "codigo = 'COBRO' for update"
sesion f1 "$(como $CON "public.cobrar_pagar_obligacion('f-todo', '{\"obligacion_id\":\"$(ob ${V[6]})\",\"caja\":\"CA2\",\"importe\":1760}')::text")"
esperar_bloqueo "f-todo" && ok "(f) Cuentas espera a mitad de camino" || fallo "(f) Cuentas no quedó esperando"
sesion f2 "$(nivelar ffffffff-0000-0000-0000-000000000001 ${V[6]})"
esperar_bloqueo "nivelar_hojas" && ok "(f) la ventanilla espera" || fallo "(f) la ventanilla no esperó"
wait
comprobar "(f) pasa Cuentas y no la ventanilla" "ok fail" "$(res f)"
grep -q 'no le falta ninguna' "$OUT/f2.err" && ok "(f) porque al volver a mirar ya está al día" || fallo "(f) otro error: $(cat "$OUT/f2.err")"
comprobar "(f) sin segundo ingreso" 0.00 "$(q -c "select ($(haber 41) - $ANTES)::numeric(18,2)")"

# ---------------------------------------------------------------- (g) nivelar mientras se salda sin dinero
# Desde el 28-dic una deuda de hojas no se rinde. Se permite solo durante este caso, para probar el candado entre Cuentas y la ventanilla.
REGLA=$(q -c "select pg_get_functiondef('app.obl_se_rinde(uuid,uuid)'::regprocedure)")
q -c "create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as 'select true'"
q -c "$(reconocer g-uno ${V[7]})" >/dev/null
sesion g1 "$(como $CON "public.rendir_condonar_obligacion('g-cond', '{\"obligacion_id\":\"$(ob ${V[7]})\",\"clase\":\"rendicion\",\"lineas\":[{\"cuenta\":\"51\",\"fondo\":\"ADM\",\"importe\":1760,\"comprobante\":\"F-1\"}]}')::text" 3)"
esperar_sleep "g-cond"
sesion g2 "$(nivelar 99999999-0000-0000-0000-000000000001 ${V[7]})"
esperar_bloqueo "nivelar_hojas" && ok "(g) la ventanilla espera" || fallo "(g) la ventanilla no esperó"
wait
q -c "$REGLA"
REGLA=""
comprobar "(g) pasa la rendición y no la ventanilla" "ok fail" "$(res g)"
grep -q 'no le falta ninguna' "$OUT/g2.err" && ok "(g) porque ya está saldada" || fallo "(g) otro error: $(cat "$OUT/g2.err")"

if grep -qiE 'deadlock|40P01' "$OUT"/*.err; then fallo "hubo deadlock"; else ok "sin deadlock"; fi
if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: deuda de hojas bajo concurrencia"
