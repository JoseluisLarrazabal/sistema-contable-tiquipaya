#!/usr/bin/env bash
# CAJ-01: varias cajas bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start). Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos cajeros cobran a la vez, cada uno en su caja
#  (b) los dos cobran la misma semana del mismo vehículo: una sola vez
#  (c) el cobro pide el vehículo en exclusiva: la caja compartida ya no ordena dos cobros del mismo vehículo
#  (d) reasignar durante un cobro espera; el cobro queda en la caja que tenía
#  (e) un cobro durante una reasignación espera y entra en la caja nueva
#  (f) el mismo ingreso desde dos cajas a la vez: el segundo recibe el aviso de duplicado
#  (g) contar una caja frena solo a esa caja
#  (h) dos cajas cierran su arqueo a la vez y dos personas cierran el día a la vez: un solo cierre
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=ca1a0000-0000-0000-0000-0000000000a1
ADM=ca1a0000-0000-0000-0000-0000000000a2
CON=ca1a0000-0000-0000-0000-0000000000a3
AUX=ca1a0000-0000-0000-0000-0000000000a4
P0=ca1a0000-0000-0000-0000-0000000000a5
T1=ca1a0000-0000-0000-0000-0000000000a6
vid() { printf 'ca1a0000-0000-0000-0000-%012d' $((100 + $1)); }
clave() { printf 'ca1a0000-1111-0000-0000-%012d' "$1"; }
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
INMUTABLES="arqueo arqueo_conteo asiento_linea asiento operacion_retencion operacion_linea operacion_detalle operacion cierre_caja precierre_fin precierre_saldo precierre"
limpiar() {
  # Los candados de inmutabilidad se desactivan uno a uno, como en los demás scripts.
  q -c "begin;
    $(for t in $INMUTABLES; do echo "alter table app.$t disable trigger inmutable;"; done)
    alter table app.kardex_hoja disable trigger kardex_escritura; alter table app.vehiculo_placa disable trigger historia;
    alter table app.titularidad disable trigger historia; alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
    delete from app.cierre_caja where org_id = '$ORG'; delete from app.precierre_fin where org_id = '$ORG';
    delete from app.precierre_saldo where org_id = '$ORG';
    delete from app.arqueo where org_id = '$ORG'; delete from app.arqueo_conteo where org_id = '$ORG'; delete from app.precierre where org_id = '$ORG';
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_detalle where org_id = '$ORG';
    delete from app.hoja_previa where org_id = '$ORG'; delete from app.kardex_hoja where org_id = '$ORG';
    delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.titularidad where org_id = '$ORG'; delete from app.vehiculo_placa where org_id = '$ORG';
    delete from app.vehiculo where org_id = '$ORG'; delete from app.persona where org_id = '$ORG';
    $(for t in $INMUTABLES; do echo "alter table app.$t enable always trigger inmutable;"; done)
    alter table app.kardex_hoja enable always trigger kardex_escritura; alter table app.vehiculo_placa enable always trigger historia;
    alter table app.titularidad enable always trigger historia; alter table app.persona enable always trigger no_borrar; alter table app.vehiculo enable always trigger no_borrar;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.gestion_hojas where org_id = '$ORG'; delete from app.tarifa where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG';
    delete from app.caja_usuario where org_id = '$ORG'; update app.caja set destino_id = null where org_id = '$ORG'; delete from app.caja where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$CON','$AUX'); commit;" >/dev/null 2>"$OUT/limpiar.err" || true
}
cleanup() { limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar

ok() { echo "OK: $1"; }
fallo() { echo "FALLO: $1"; FALLOS=$((FALLOS + 1)); }
comprobar() { if [ "$2" = "$3" ]; then ok "$1"; else fallo "$1 (esperado '$2', obtenido '$3')"; fi; }
sesion() {
  ( psql "$DB" -v ON_ERROR_STOP=1 -qAt -c "$2" >"$OUT/$1.out" 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res" ) &
}
esperar_sleep() {
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  fallo "la sesión con '$1' no llegó a su pausa"
}
esperar_bloqueo() {
  for _ in $(seq 1 50); do
    [ "$(q -c "select count(*) from pg_stat_activity where wait_event_type = 'Lock' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  return 1
}
# tx <usuario> <select> <pausa>: como authenticated, con pausa dentro de la transacción.
tx() { echo "begin; set local role authenticated; $(jwt "$1") $2; select pg_sleep(${3:-0}); commit;"; }
hacer() { q -c "$(tx "$1" "$2")" >/dev/null; }
cobro() { echo "select public.cobrar_hojas('$(clave "$1")', '$(vid "$2")', array['$LUNES']::date[], null, 90)::text"; }
ingreso() { echo "select public.registrar_ingreso('$1', '{\"concepto\":\"LIBRE\",\"importe\":$2,\"pagador\":\"$3\",\"glosa\":\"prueba\",\"fondo\":null}')::text"; }
asignar() { echo "select public.asignar_caja('$1', 'ingresos', 'BOB', '$2')"; }
cajas_de() { q -c "select coalesce(string_agg(k.codigo, ',' order by k.codigo), '') from app.operacion o join app.caja k on k.id = o.caja_id where o.org_id = '$ORG' and o.grupo_id = '$(clave "$1")' and o.revierte_a is null"; }
# carrera <n> <quién1> <orden1> <clave1> <quién2> <orden2> <clave2>: la primera se pausa dentro de su transacción y la segunda llega.
carrera() {
  sesion "${1}1" "$(tx "$2" "$3 /* $4 */" 3)"
  esperar_sleep "$4"
  sesion "${1}2" "$(tx "$5" "$6 /* $7 */")"
  esperar_bloqueo "$7" && ok "($1) la segunda espera" || fallo "($1) la segunda no esperó: $(cat "$OUT/${1}2.err" 2>/dev/null)"
  wait
}
resultados() { echo "$(cat "$OUT/${1}1.res") $(cat "$OUT/${1}2.res")"; }

# ---------------------------------------------------------------- fixture: tres cajas de ingresos en Bs
q -c "insert into auth.users (id, email) values ('$ADM','caj-adm@test.local'), ('$CON','caj-con@test.local'), ('$AUX','caj-aux@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia cajas');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON'), ('$ORG','$AUX','AUX');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.codigo, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, length(c.codigo) > 1, false from (values
          ('1','deudora','activo'), ('11','deudora','activo'), ('12','deudora','activo'), ('13','deudora','activo'), ('17','deudora','activo'),
          ('4','acreedora','ingreso'), ('41','acreedora','ingreso')) c (codigo, nat, clase);
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$T1','$ORG','T1','Titular uno','natural');
      insert into app.vehiculo (id, org_id, codigo, modalidad) select ('ca1a0000-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$ORG', 'V' || n, 'hoja_ruta' from generate_series(1, 9) n;
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
        select '$ORG', ('ca1a0000-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '90' || n || 'CCC', current_date - 400 from generate_series(1, 9) n;
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde)
        select '$ORG', ('ca1a0000-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$T1', current_date - 400 from generate_series(1, 9) n;
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
        select '$ORG', ('ca1a0000-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, g, 0, true, 'fixture' from generate_series(1, 9) n cross join generate_series(2020, 2200) g;
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.configurar_serie(s, s, 0) from unnest(array['HR','IN','CB']) s;
      select public.guardar_caja('IC','Caja contadora','ingresos','BOB','11');
      select public.guardar_caja('IA','Caja auxiliar','ingresos','BOB','12');
      select public.guardar_caja('ID','Caja delegado','ingresos','BOB','13');
      select public.guardar_cuenta_bancaria('BG','Banco','Banco Ficticio','100-1','BOB','17');
      select public.fijar_destino_cierre('IC','BG');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','IN',null,false,true,true);
      select public.guardar_concepto('TRASP','Traspaso','traspaso','CB',null,false,true);
      select public.guardar_concepto('HOJA','Hoja','ingreso_restringido','HR',null,false,true,false,'{ADM,CON,AUX}');
      $(jwt $CON) select public.guardar_tarifa('HOJA','2020-01-01',90); $(jwt $ADM)
      select public.guardar_regla(c,'entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]') from unnest(array['HOJA','LIBRE']) c;
      select public.guardar_regla('TRASP','salida',null,'2020-01-01','[{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"caja\":\"destino\",\"importe\":\"destino\"}]');
      select public.fijar_uso_concepto('hoja','HOJA');
      select public.asignar_caja('$CON','ingresos','BOB','IC'); select public.asignar_caja('$AUX','ingresos','BOB','IA');
      select public.asignar_caja('$ADM','ingresos','BOB','ID');" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")
LUNES=$(q -c "select max(lunes) from app.semanas_cobrables('$ORG', '$HOY')")

# (a) dos cajas a la vez
carrera a $AUX "$(cobro 1 1)" "$(clave 1)" $CON "$(cobro 2 2)" "$(clave 2)"
comprobar "(a) pasan las dos" "ok ok" "$(resultados a)"
comprobar "(a) cada una en su caja" "IA IC" "$(cajas_de 1) $(cajas_de 2)"

# (b) misma semana del mismo vehículo
carrera b $AUX "$(cobro 3 3)" "$(clave 3)" $CON "$(cobro 4 3)" "$(clave 4)"
comprobar "(b) pasa una sola" "ok fail" "$(resultados b)"
comprobar "(b) un solo recibo" "IA " "$(cajas_de 3) $(cajas_de 4)"

# (c) con el vehículo compartido por otro, el cobro espera
sesion c1 "begin; select 1 from app.vehiculo where id = '$(vid 4)' for share; select pg_sleep(3) /* ret-c */; commit;"
esperar_sleep ret-c
sesion c2 "$(tx $CON "$(cobro 5 4) /* cobro-c */")"
esperar_bloqueo cobro-c && ok "(c) el cobro pide el vehículo en exclusiva" || fallo "(c) el cobro no esperó al vehículo"
wait
comprobar "(c) y después termina bien" "ok ok" "$(resultados c)"

# (d) reasignar durante un cobro
carrera d $AUX "$(cobro 6 5)" "$(clave 6)" $CON "$(asignar $AUX ID)" reasigna-d
comprobar "(d) pasan las dos" "ok ok" "$(resultados d)"
comprobar "(d) el cobro quedó en la caja que tenía" "IA" "$(cajas_de 6)"

# (e) cobrar durante una reasignación
carrera e $CON "$(asignar $AUX IA)" reasigna-e $AUX "$(cobro 7 6)" "$(clave 7)"
comprobar "(e) pasan las dos" "ok ok" "$(resultados e)"
comprobar "(e) el cobro entró en la caja nueva" "IA" "$(cajas_de 7)"

# (f) el mismo ingreso desde dos cajas
carrera f $CON "$(ingreso f1 25 Repetido)" f1 $ADM "$(ingreso f2 25 Repetido)" f2
comprobar "(f) ambas terminan bien" "ok ok" "$(resultados f)"
grep -q '"duplicado": true' "$OUT/f2.out" && ok "(f) la segunda avisa el posible duplicado" || fallo "(f) no avisó: $(cat "$OUT/f2.out")"

# (g) contar IA frena a IA y no a IC
IA=$(q -c "select id from app.caja where org_id = '$ORG' and codigo = 'IA'")
sesion g1 "$(tx $AUX "select public.registrar_conteo('g-ia', '$IA', '{}') /* g-ia */" 3)"
esperar_sleep g-ia
q -c "set statement_timeout = 2000; $(tx $CON "$(cobro 8 7)")" >/dev/null 2>"$OUT/g.err" && ok "(g) la otra caja sigue cobrando" || fallo "(g) la otra caja se frenó: $(cat "$OUT/g.err")"
sesion g2 "$(tx $AUX "$(cobro 9 8) /* cobro-g */")"
esperar_bloqueo cobro-g && ok "(g) la caja que se cuenta espera" || fallo "(g) no esperó al conteo"
wait
comprobar "(g) y todo termina bien" "ok ok" "$(resultados g)"

# (h) arqueos y cierre a la vez
hacer $CON "select public.precierre_dia('pre-h', '$HOY')"
contar() { # <usuario> <caja> <clave>: cuenta lo que dice el saldo (billetes de 10 y monedas de 5)
  local id saldo
  id=$(q -c "select id from app.caja where org_id = '$ORG' and codigo = '$2'")
  saldo=$(q -c "select coalesce(sum(delta), 0)::int from app.caja_movimiento where caja_id = '$id'")
  hacer "$1" "select public.registrar_conteo('$3', '$id', jsonb_build_object('10', $saldo / 10, '5', $saldo % 10 / 5), 'recuento de prueba')"
  q -c "select id from app.arqueo_conteo where org_id = '$ORG' and clave = '$3'"
}
C_IC=$(contar $CON IC h-ic); C_IA=$(contar $AUX IA h-ia); C_ID=$(contar $CON ID h-id)
sesion h1 "$(tx $CON "select public.cerrar_arqueo('$C_IC', null) /* h-ic */" 3)"
esperar_sleep h-ic
sesion h2 "$(tx $AUX "select public.cerrar_arqueo('$C_IA', null)")"
for _ in $(seq 1 20); do [ -f "$OUT/h2.res" ] && break; sleep 0.1; done
[ -f "$OUT/h2.res" ] && ok "(h) el arqueo de la otra caja no espera" || fallo "(h) el arqueo de la otra caja esperó"
wait
comprobar "(h) los dos arqueos cierran" "ok ok" "$(resultados h)"
[ "$(q -c "select count(*) from app.cierre_cajas('$ORG', '$HOY', (app.precierre_vigente('$ORG')).id) where requerida and caja_id = (select caja_id from app.arqueo_conteo where id = '$C_ID')")" = 1 ] && hacer $CON "select public.cerrar_arqueo('$C_ID', null)"
PRE=$(q -c "select (app.precierre_vigente('$ORG')).id")
PASES=$(q -c "select jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', app.fecha_pase('$ORG', '$HOY'))) from app.cierre_cajas('$ORG', '$HOY', '$PRE') x where x.importe > 0")
carrera p $CON "select public.cerrar_dia('cie-1', '$PRE', '$PASES')" cie-1 $ADM "select public.cerrar_dia('cie-2', '$PRE', '$PASES')" cie-2
comprobar "(h) un solo cierre" "ok fail" "$(resultados p)"
comprobar "(h) un solo pase" 1 "$(q -c "select count(*) from app.operacion where org_id = '$ORG' and origen = 'cierre_pase'")"

comprobar "(final) cada caja = su cuenta en el mayor" "" "$(q -c "select k.codigo from app.caja k where k.org_id = '$ORG' and
  (select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = k.id)
  <> (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.id = l.cuenta_id where l.org_id = k.org_id and c.codigo = k.cuenta_codigo)")"
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id = '$ORG'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: cajas bajo concurrencia"
