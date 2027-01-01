#!/usr/bin/env bash
# INV-01 / AUX-04/05: inventario bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start). Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos ventas de la última unidad: una pasa, la otra recibe «no quedan»
#  (b) compra al contado en curso contra venta: la venta espera y vende lo que acaba de entrar
#  (c) compra al crédito en curso (no toma la caja) contra venta: la venta espera la existencia y usa el promedio nuevo
#  (d) venta en curso contra compra al crédito: la compra espera
#  (e) venta en curso contra la anulación de la compra: la anulación espera y se rechaza
#  (f) doble clic: la misma clave en paralelo vende una sola vez
#  (g) precierre en curso contra venta: la venta espera y se rechaza
#  (h-k) compra al crédito, anulación de la deuda, existencia inicial y su anulación toman la existencia antes que la serie
#  (l) anular dos ventas toma las existencias por id, como la compra al crédito
#  (m) el alta de un artículo espera a quien está usando el plan de cuentas
#  (n) consultar una venta en vuelo (tras un corte de red) la espera: no responde «no se guardó»
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=1a1a1a1a-0000-0000-0000-0000000000a1
ADM=1a1a1a1a-0000-0000-0000-0000000000a2
CON=1a1a1a1a-0000-0000-0000-0000000000a3
AUX=1a1a1a1a-0000-0000-0000-0000000000a4
P0=1a1a1a1a-0000-0000-0000-0000000000a5
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
INMUTABLES="inventario_movimiento inventario_envio obligacion_movimiento obligacion asiento_linea asiento operacion_retencion operacion_linea operacion_detalle operacion precierre_fin precierre_saldo precierre"
limpiar() {
  # Los candados de inmutabilidad se desactivan uno a uno, como en los demás scripts.
  q -c "begin;
    $(for t in $INMUTABLES; do echo "alter table app.$t disable trigger inmutable;"; done)
    alter table app.persona disable trigger no_borrar;
    delete from app.inventario_envio where org_id = '$ORG'; delete from app.inventario_movimiento where org_id = '$ORG';
    delete from app.existencia where org_id = '$ORG';
    delete from app.precierre_fin where org_id = '$ORG'; delete from app.precierre_saldo where org_id = '$ORG'; delete from app.precierre where org_id = '$ORG';
    delete from app.obligacion_movimiento where org_id = '$ORG'; delete from app.asiento_linea where org_id = '$ORG';
    delete from app.obligacion_cuota where org_id = '$ORG'; delete from app.obligacion where org_id = '$ORG';
    delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_detalle where org_id = '$ORG';
    delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.persona where org_id = '$ORG';
    $(for t in $INMUTABLES; do echo "alter table app.$t enable always trigger inmutable;"; done)
    alter table app.persona enable always trigger no_borrar;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.tarifa where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG';
    delete from app.cuenta_deuda where org_id = '$ORG'; delete from app.caja where org_id = '$ORG';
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
venta() { echo "select public.vender('$1', '{\"lineas\":[{\"articulo\":\"ART\",\"cantidad\":$2}],\"total\":$(($2 * 30))}')::text"; }
contado() { echo "select public.comprar_articulos('$1', '{\"forma\":\"contado\",\"lineas\":[{\"articulo\":\"ART\",\"cantidad\":$2,\"importe\":$3}]}')::text"; }
credito() { echo "select public.comprar_articulos('$1', '{\"forma\":\"credito\",\"cuenta\":\"21\",\"persona_id\":\"$PROV\",\"lineas\":[{\"articulo\":\"ART\",\"cantidad\":$2,\"importe\":$3}]}')::text"; }
hacer() { q -c "$(tx "$1" "$2")" >/dev/null; }
stock() { q -c "select e.cantidad || ' / ' || e.valor from app.existencia e join app.concepto k on k.id = e.concepto_id where e.org_id = '$ORG' and k.codigo = 'ART'"; }
existencia() { q -c "select e.id from app.existencia e join app.concepto k on k.id = e.concepto_id where e.org_id = '$ORG' and k.codigo = '$1'"; }
# retenida <n> <sql que toma un candado> <usuario> <orden> <clave> <fila que debe seguir libre> <qué>: con el candado retenido,
# la orden espera y todavía no ha tomado la fila que va después en el orden de bloqueo.
retenida() {
  sesion "${1}1" "begin; $2; select pg_sleep(3) /* ret-$1 */; commit;"
  esperar_sleep "ret-$1"
  sesion "${1}2" "$(tx "$3" "$4 /* $5 */")"
  esperar_bloqueo "$5" && ok "($1) espera" || fallo "($1) no esperó: $(cat "$OUT/${1}2.err" 2>/dev/null)"
  q -c "select 1 from $6 for update nowait" >/dev/null 2>&1 && ok "($1) $7" || fallo "($1) ya había tomado: $7"
  wait
  comprobar "($1) y después termina bien" "ok ok" "$(resultados "$1")"
}
# carrera <n> <quién1> <orden1> <clave1> <quién2> <orden2> <clave2>: la primera se pausa dentro de su transacción y la segunda llega.
carrera() {
  sesion "${1}1" "$(tx "$2" "$3 /* $4 */" 3)"
  esperar_sleep "$4"
  sesion "${1}2" "$(tx "$5" "$6 /* $7 */")"
  esperar_bloqueo "$7" && ok "($1) la segunda espera" || fallo "($1) la segunda no esperó: $(cat "$OUT/${1}2.err" 2>/dev/null)"
  wait
}
resultados() { echo "$(cat "$OUT/${1}1.res") $(cat "$OUT/${1}2.res")"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','inv-adm@test.local'), ('$CON','inv-con@test.local'), ('$AUX','inv-aux@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia inventario');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON'), ('$ORG','$AUX','AUX');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.codigo, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, length(c.codigo) > 1, false from (values
          ('1','deudora','activo'), ('11','deudora','activo'), ('12','deudora','activo'), ('2','acreedora','pasivo'), ('21','acreedora','pasivo'),
          ('3','acreedora','patrimonio'), ('31','acreedora','patrimonio'), ('4','acreedora','ingreso'), ('41','acreedora','ingreso'),
          ('5','deudora','gasto'), ('51','deudora','gasto'),
          ('13','deudora','activo'), ('14','deudora','activo')) c (codigo, nat, clase);
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from now())::int + 1) y;
      select public.configurar_serie('MV','Materiales',0);
      select public.configurar_serie('EG','Egresos',0);
      select public.guardar_caja('CAJ','Caja','ingresos','BOB','11');
      select public.marcar_cuenta_deuda('21','pagar');
      select public.guardar_concepto('SALDO','Saldo','aporte_patrimonial','MV',null,false,true);
      select public.guardar_regla('SALDO','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"31\",\"importe\":\"total\"}]');
      select public.registrar_ingreso('saldo', '{\"concepto\":\"SALDO\",\"importe\":1000,\"pagador\":\"Apertura\",\"glosa\":\"saldo\",\"fondo\":null}');
      $(jwt $CON) select public.crear_articulo('{\"codigo\":\"ART\",\"nombre\":\"Artículo\",\"precio\":30,\"cuenta_inventario\":\"12\",\"cuenta_venta\":\"41\",\"cuenta_costo\":\"51\"}');
      select public.crear_articulo('{\"codigo\":\"ART2\",\"nombre\":\"Otro\",\"precio\":30,\"cuenta_inventario\":\"13\",\"cuenta_venta\":\"41\",\"cuenta_costo\":\"51\"}');" >/dev/null
PROV=$(q -c "begin; $(jwt $ADM) select public.guardar_persona(null, 'P-1', 'Proveedor Ficticio', '1234567', 'natural'); commit;" | grep -E '^[0-9a-f-]{36}$')

# (a) última unidad
hacer $CON "$(contado k-a0 1 20)"
carrera a $AUX "$(venta v-a1 1)" v-a1 $AUX "$(venta v-a2 1)" v-a2
comprobar "(a) una pasa y la otra no" "ok fail" "$(resultados a)"
grep -q 'no quedan suficientes unidades' "$OUT/a2.err" && ok "(a) con «no quedan suficientes»" || fallo "(a) mensaje inesperado: $(cat "$OUT/a2.err")"
comprobar "(a) existencia en cero" "0 / 0.00" "$(stock)"

# (b) compra al contado en curso
carrera b $CON "$(contado k-b1 2 40)" k-b1 $AUX "$(venta v-b2 2)" v-b2
comprobar "(b) pasan las dos" "ok ok" "$(resultados b)"
comprobar "(b) se vendió lo que entró" "0 / 0.00" "$(stock)"

# (c) compra al crédito en curso: solo la existencia la separa de la venta
hacer $CON "$(contado k-c0 1 10)"
carrera c $CON "$(credito k-c1 1 30)" k-c1 $AUX "$(venta v-c2 1)" v-c2
comprobar "(c) pasan las dos" "ok ok" "$(resultados c)"
comprobar "(c) la venta usó el promedio con la compra" "1 / 20.00" "$(stock)"

# (d) venta en curso, compra al crédito espera
carrera d $AUX "$(venta v-d1 1)" v-d1 $CON "$(credito k-d2 1 30)" k-d2
comprobar "(d) pasan las dos" "ok ok" "$(resultados d)"
comprobar "(d) queda lo comprado" "1 / 30.00" "$(stock)"

# (e) anular una compra cuyas unidades se están vendiendo
hacer $CON "$(contado k-e0 1 50)"
COMPRA=$(q -c "select operacion_id from app.inventario_envio where org_id = '$ORG' and clave = 'compra:k-e0'")
carrera e $AUX "$(venta v-e1 2)" v-e1 $CON "select public.anular_recibos(array['$COMPRA']::uuid[], 'error de registro')" anula-e
comprobar "(e) la venta pasa y la anulación no" "ok fail" "$(resultados e)"
grep -q 'ya salió' "$OUT/e2.err" && ok "(e) porque las unidades ya salieron" || fallo "(e) mensaje inesperado: $(cat "$OUT/e2.err")"
comprobar "(e) existencia en cero" "0 / 0.00" "$(stock)"

# (f) doble clic
hacer $CON "$(contado k-f0 2 40)"
carrera f $AUX "$(venta v-f 1)" v-f $AUX "$(venta v-f 1)" v-f
comprobar "(f) ambas terminan bien" "ok ok" "$(resultados f)"
comprobar "(f) devuelven lo mismo" "$(grep '^{' "$OUT/f1.out")" "$(grep '^{' "$OUT/f2.out")"
comprobar "(f) vendió una sola vez" "1 / 20.00" "$(stock)"

# (h) compra al crédito: con la existencia retenida no ha numerado la deuda
E1=$(existencia ART); E2=$(existencia ART2)
SERIE="app.serie where org_id = '$ORG' and codigo"
retenida h "select 1 from app.existencia where id = '$E1' for update" $CON "$(credito k-h 1 30)" k-h "$SERIE = 'CXP'" "la serie CXP sigue libre"

# (i) anular la compra al crédito: existencia antes que la serie AS
ASIENTO=$(q -c "select asiento_id from app.inventario_envio where org_id = '$ORG' and clave = 'compra:k-h'")
retenida i "select 1 from app.existencia where id = '$E1' for update" $CON "select public.anular_asiento_obligacion('$ASIENTO', 'factura equivocada')" anula-i "$SERIE = 'AS'" "la serie AS sigue libre"

# (j) existencia inicial y (k) su anulación
INICIAL="select public.cargar_existencia_inicial('k-j', '{\"articulo\":\"ART2\",\"cantidad\":3,\"valor\":9,\"cuenta\":\"31\"}')::text"
retenida j "select 1 from app.existencia where id = '$E2' for update" $CON "$INICIAL" k-j "$SERIE = 'AS'" "la serie AS sigue libre"
ASIENTO=$(q -c "select asiento_id from app.inventario_envio where org_id = '$ORG' and clave = 'inicial:k-j'")
retenida k "select 1 from app.existencia where id = '$E2' for update" $CON "select public.anular_existencia_inicial('$ASIENTO', 'cantidad equivocada')" anula-k "$SERIE = 'AS'" "la serie AS sigue libre"

# (l) dos ventas, la más nueva del artículo de id mayor: la anulación toma primero la existencia de id menor
hacer $CON "$(contado k-l0 2 40)"
hacer $CON "select public.comprar_articulos('k-l1', '{\"forma\":\"contado\",\"lineas\":[{\"articulo\":\"ART2\",\"cantidad\":2,\"importe\":40}]}')"
MENOR=$(q -c "select k.codigo from app.existencia e join app.concepto k on k.id = e.concepto_id where e.org_id = '$ORG' order by e.id limit 1")
MAYOR=$([ "$MENOR" = ART ] && echo ART2 || echo ART)
for par in "l-1 $MENOR" "l-2 $MAYOR"; do
  hacer $CON "select public.vender('${par% *}', '{\"lineas\":[{\"articulo\":\"${par#* }\",\"cantidad\":1}],\"total\":30}')"
done
VENTAS=$(q -c "select string_agg(quote_literal(operacion_id), ',') from app.inventario_envio where org_id = '$ORG' and clave in ('venta:l-1', 'venta:l-2')")
retenida l "select 1 from app.existencia where id = '$(existencia $MENOR)' for update" $CON "select public.anular_recibos(array[$VENTAS]::uuid[], 'error de registro')::text" anula-l "app.existencia where id = '$(existencia $MAYOR)'" "la existencia de id mayor sigue libre"

# (m) alta de artículo con el plan en uso (el candado compartido de quien contabiliza)
ALTA="select public.crear_articulo('{\"codigo\":\"ART3\",\"nombre\":\"Tercero\",\"precio\":30,\"cuenta_inventario\":\"14\",\"cuenta_venta\":\"41\",\"cuenta_costo\":\"51\"}')"
sesion m1 "begin; select pg_advisory_xact_lock_shared(hashtextextended('plan_cuentas:$ORG', 0)); select pg_sleep(3) /* ret-m */; commit;"
esperar_sleep ret-m
sesion m2 "$(tx $CON "$ALTA /* alta-m */")"
esperar_bloqueo alta-m && ok "(m) el alta espera" || fallo "(m) el alta no esperó al plan"
wait
comprobar "(m) y después termina bien" "ok ok" "$(resultados m)"

# (n) consulta con la venta en vuelo
hacer $CON "$(contado k-n0 1 20)"
carrera n $AUX "$(venta v-n 1)" v-n $AUX "select public.inventario_consultar('venta','v-n')::text" cons-n
comprobar "(n) ambas terminan bien" "ok ok" "$(resultados n)"
comprobar "(n) la consulta devuelve la venta" "$(grep '^{' "$OUT/n1.out")" "$(grep '^{' "$OUT/n2.out" || true)"

# (g) precierre en curso
HOY=$(q -c "select app.hoy('$ORG')")
ANTES=$(stock)
carrera g $CON "select public.precierre_dia('pre-g', '$HOY')" pre-g $AUX "$(venta v-g2 1)" v-g2
comprobar "(g) el precierre pasa y la venta no" "ok fail" "$(resultados g)"
comprobar "(g) la existencia no se tocó" "$ANTES" "$(stock)"

comprobar "(final) existencias = movimientos = libro" "t" "$(q -c "select e.valor = (select sum(m.valor) from app.inventario_movimiento m where m.existencia_id = e.id)
  and e.cantidad = (select sum(m.cantidad) from app.inventario_movimiento m where m.existencia_id = e.id)
  and e.valor = (select sum(l.debe - l.haber) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = e.org_id and c.codigo = '12')
  from app.existencia e where e.org_id = '$ORG' and e.cuenta_codigo = '12'")"
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id = '$ORG'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: inventario bajo concurrencia"
