#!/usr/bin/env bash
# AUX-01: cobro de hojas y ahorro bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT de AUX).
# Requiere la base local (pnpm db:start). Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) doble clic: la misma clave en paralelo crea un solo cobro y devuelve los mismos recibos
#  (b) dos cajeros cobran la misma semana del mismo vehículo: uno gana y el otro recibe «la semana N de G ya está pagada»
#  (c) grupos con y sin ahorro a la vez: sin deadlock, sin números repetidos, caja = mayor
#  (d) cobro contra guardar_tarifa: el total esperado protege (y si el cobro llega primero, cobra lo que vio)
#  (e) cobro contra transferencia y baja del vehículo, en los dos órdenes
#  (f) cobro con ahorro contra un registro agrupado que toma AHO y luego ING (id ascendente): sin el bloqueo temprano de todas las
#      cajas, el cobro (ING y luego AHO) lo abrazaría en un deadlock
#  (g) configurar el calendario espera a un cobro en curso
#  (h) el orden inverso (corre primero, antes de las ventas): configurar la gestión que se cobra va primero y el cobro espera y relee el calendario nuevo
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=eeeeeeee-0000-0000-0000-0000000000e1
ADM=eeeeeeee-0000-0000-0000-0000000000e2
AUX1=eeeeeeee-0000-0000-0000-0000000000e3
AUX2=eeeeeeee-0000-0000-0000-0000000000e4
CON=eeeeeeee-0000-0000-0000-0000000000e8 # solo CON guarda tarifas
P0=eeeeeeee-0000-0000-0000-0000000000e5
T1=eeeeeeee-0000-0000-0000-0000000000e6
T2=eeeeeeee-0000-0000-0000-0000000000e7
vid() { printf 'eeeeeeee-0000-0000-0000-%012d' $((100 + $1)); }
clave() { printf 'eeeeeeee-1111-0000-0000-%012d' "$1"; }
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  q -c "begin;
    alter table app.asiento_linea disable trigger inmutable; alter table app.asiento disable trigger inmutable;
    alter table app.operacion_retencion disable trigger inmutable; alter table app.operacion_linea disable trigger inmutable;
    alter table app.operacion disable trigger inmutable; alter table app.kardex_hoja disable trigger kardex_escritura;
    alter table app.vehiculo_placa disable trigger historia; alter table app.titularidad disable trigger historia;
    alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_retencion where org_id = '$ORG';
    delete from app.hoja_previa where org_id = '$ORG'; delete from app.kardex_hoja where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.titularidad where org_id = '$ORG'; delete from app.vehiculo_placa where org_id = '$ORG';
    delete from app.vehiculo where org_id = '$ORG'; delete from app.persona where org_id = '$ORG';
    alter table app.asiento_linea enable always trigger inmutable; alter table app.asiento enable always trigger inmutable;
    alter table app.operacion_retencion enable always trigger inmutable; alter table app.operacion_linea enable always trigger inmutable;
    alter table app.operacion enable always trigger inmutable; alter table app.kardex_hoja enable always trigger kardex_escritura;
    alter table app.vehiculo_placa enable always trigger historia; alter table app.titularidad enable always trigger historia;
    alter table app.persona enable always trigger no_borrar; alter table app.vehiculo enable always trigger no_borrar;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    delete from app.gestion_hojas where org_id = '$ORG'; delete from app.tarifa where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG'; delete from app.caja where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$AUX1','$AUX2','$CON'); commit;" >/dev/null 2>&1 || true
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
# cobro <actor> <clave n> <vehículo n> <lunes> <ahorro|null> <total> <pausa>: como authenticated con el JWT del actor, con pausa dentro de la transacción.
cobro() {
  echo "begin; set local role authenticated; $(jwt "$1") select public.cobrar_hojas('$(clave "$2")', '$(vid "$3")', array['$4']::date[], $5, $6)::text; select pg_sleep(${7:-0}); commit;"
}
n_ops() { q -c "select count(*) from app.operacion where org_id='$ORG' and revierte_a is null and grupo_id = '$(clave "$1")'"; }
ultimo() { q -c "select ultimo from app.serie where org_id='$ORG' and codigo='$1'"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','cob-adm@test.local'), ('$AUX1','cob-aux1@test.local'), ('$AUX2','cob-aux2@test.local'), ('$CON','cob-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia cobro');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX1','AUX'), ('$ORG','$AUX2','AUX'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, c.aux from (values
          ('1','Activo','deudora','activo',false,false), ('11','Caja ingresos','deudora','activo',true,false), ('12','Caja ahorro','deudora','activo',true,false),
          ('2','Pasivo','acreedora','pasivo',false,false), ('21','Ahorro','acreedora','pasivo',true,true),
          ('4','Ingresos','acreedora','ingreso',false,false), ('41','Ingreso','acreedora','ingreso',true,false)) c (codigo, nombre, nat, clase, imp, aux);
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$T1','$ORG','T1','Titular uno','natural'), ('$T2','$ORG','T2','Titular dos','natural');
      insert into app.vehiculo (id, org_id, codigo, modalidad) select ('eeeeeeee-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$ORG', 'V' || n, 'hoja_ruta' from generate_series(1, 13) n;
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
        select '$ORG', ('eeeeeeee-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '90' || n || 'EEE', current_date - 400 from generate_series(1, 13) n;
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde)
        select '$ORG', ('eeeeeeee-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$T1', current_date - 400 from generate_series(1, 13) n;
      -- KAR-03: estos vehículos están exentos de la nivelación (eso se prueba en concurrencia_frecuencias.sh).
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
        select '$ORG', ('eeeeeeee-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, g, 0, true, 'fixture' from generate_series(1, 13) n cross join generate_series(2020, 2200) g;
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.configurar_serie('HR','Hojas',0); select public.configurar_serie('AH','Ahorro',0);
      select public.guardar_caja('ING','Caja ingresos','ingresos','BOB','11'); select public.guardar_caja('AHO','Caja ahorro','ahorro','BOB','12');
      update app.caja set id = '00000000-0000-0000-0000-00000000a040' where org_id = '$ORG' and codigo = 'AHO'; -- AHO antes que ING en el orden por id (caso f)
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,true,true);
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_concepto('HOJA','Hoja','ingreso_restringido','HR',null,false,true,false,'{ADM,CON,AUX}');
      select public.guardar_concepto('AHORRO','Ahorro','ahorro','AH',null,true,true);
      $(jwt $CON) select public.guardar_tarifa('HOJA','2020-01-01',90); $(jwt $ADM)
      select public.guardar_regla('HOJA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_regla('AHORRO','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"21\",\"importe\":\"total\",\"persona\":true}]');
      select public.fijar_uso_concepto('hoja','HOJA'); select public.fijar_uso_concepto('ahorro','AHORRO');" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")
# Semanas cobrables de hoy: la última es la siguiente (siempre existe) y la penúltima es la actual o, en un día sin semana, la 52 de la gestión que terminó.
semanas() { q -c "select lunes from (select lunes from app.semanas_cobrables('$ORG', '$HOY') order by lunes desc limit 2) x order by lunes $1 limit 1"; }

# ---------------------------------------------------------------- (h) orden inverso: la configuración llega primero y el cobro relee el calendario nuevo
# Va antes de las ventas: configurar_gestion_hojas rechaza una gestión con hojas vendidas. h1 corre 7 días la gestión que se cobra (y las siguientes
# hasta el primer hueco, para no solaparlas) y se pausa con el candado del calendario; h2 cobra con el lunes que vio y espera; al seguir, relee el calendario.
CUR0=$(semanas asc)
ANTES=$(q -c "select gestion || '/' || semana from app.semana_operativa('$ORG', '$CUR0')")
G=${ANTES%/*}
sesion h1 "begin; $(jwt $ADM) /* h1-config */ do \$d\$ declare k int := 0; begin
  while app.inicio_gestion('$ORG', $G + k + 1) - app.inicio_gestion('$ORG', $G + k) < 371 and k < 12 loop k := k + 1; end loop;
  for i in reverse k..0 loop perform public.configurar_gestion_hojas($G + i, app.inicio_gestion('$ORG', $G + i) + 7); end loop;
end \$d\$; select pg_sleep(3); commit;"
esperar_sleep "h1-config"
sesion h2 "$(cobro $AUX1 41 13 $CUR0 null 90 0)"
esperar_bloqueo "$(clave 41)" && ok "(h) el cobro espera a la configuración" || fallo "(h) el cobro no esperó"
wait
DESPUES=$(q -c "select coalesce(gestion || '/' || semana, 'ninguna') from app.semana_operativa('$ORG', '$CUR0')")
comprobar "(h) la configuración movió la semana de ese lunes ($ANTES -> $DESPUES)" 1 "$([ "$ANTES" != "$DESPUES" ] && echo 1 || echo 0)"
comprobar "(h) la configuración termina bien" ok "$(cat "$OUT/h1.res")"
if [ "$DESPUES" = ninguna ]; then
  comprobar "(h) el lunes quedó sin semana: el cobro se rechaza y no cobra nada" "fail/0" "$(cat "$OUT/h2.res")/$(n_ops 41)"
  q -c "delete from app.gestion_hojas where org_id = '$ORG'" # vuelve al calendario por defecto: sin semana en curso, lo que sigue no tendría hoja que cobrar
else
  comprobar "(h) el cobro relee el calendario: queda con la semana nueva" "ok/$DESPUES" "$(cat "$OUT/h2.res")/$(q -c "select h.gestion || '/' || h.semana from app.kardex_hoja h join app.operacion o on o.id = h.operacion_id where o.org_id = '$ORG' and o.grupo_id = '$(clave 41)'")"
fi
CUR=$(semanas asc)
SIG=$(semanas desc)
HR0=$(ultimo HR) # (h) gasta un número solo si su cobro prosperó (depende del día): lo demás cuenta desde aquí

# ---------------------------------------------------------------- (a) doble clic: la misma clave en paralelo
sesion a1 "$(cobro $AUX1 1 1 $CUR null 90 3)"
esperar_sleep "$(clave 1)"
sesion a2 "$(cobro $AUX1 1 1 $CUR null 90 0)"
esperar_bloqueo "$(clave 1)" && ok "(a) el segundo clic espera al primero (candado de la clave)" || fallo "(a) el segundo clic no esperó"
wait
comprobar "(a) ambas terminan bien" "ok ok" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
comprobar "(a) devuelven los mismos recibos" "$(grep '^{' "$OUT/a1.out")" "$(grep '^{' "$OUT/a2.out")"
comprobar "(a) una sola operación y HR avanzó una vez" "1/$((HR0 + 1))" "$(n_ops 1)/$(ultimo HR)"
comprobar "(a) y un solo asiento" 1 "$(q -c "select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.org_id='$ORG' and o.grupo_id = '$(clave 1)'")"
# Misma clave con datos distintos en paralelo: la segunda recibe el error.
sesion a3 "$(cobro $AUX1 2 2 $CUR null 90 3)"
esperar_sleep "$(clave 2)"
sesion a4 "$(cobro $AUX1 2 3 $CUR null 90 0)"
esperar_bloqueo "$(clave 2)" || fallo "(a) la sesión con otros datos no esperó"
wait
comprobar "(a) con otros datos: la primera pasa y la segunda falla" "ok fail" "$(cat "$OUT/a3.res") $(cat "$OUT/a4.res")"
grep -q 'ya se usó con otros datos' "$OUT/a4.err" && ok "(a) con el motivo claro" || fallo "(a) motivo inesperado: $(cat "$OUT/a4.err")"

# ---------------------------------------------------------------- (b) dos cajeros, la misma semana del mismo vehículo
sesion b1 "$(cobro $AUX1 3 4 $CUR null 90 3)"
esperar_sleep "$(clave 3)"
sesion b2 "$(cobro $AUX2 4 4 $CUR null 90 0)"
esperar_bloqueo "$(clave 4)" && ok "(b) el segundo cajero espera al primero" || fallo "(b) el segundo cajero no esperó"
wait
comprobar "(b) uno gana y el otro falla" "ok fail" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res")"
grep -qE 'la semana [0-9]+ de [0-9]{4} ya está pagada \(HR 0000[0-9]+\)' "$OUT/b2.err" && ok "(b) el perdedor recibe «la semana N de G ya está pagada (HR …)»" || fallo "(b) mensaje inesperado: $(cat "$OUT/b2.err")"
comprobar "(b) una sola hoja de esa semana, y el perdedor no gastó número" "1/0" "$(n_ops 3)/$(n_ops 4)"
comprobar "(b) HR sigue consecutivo" "$((HR0 + 3))" "$(ultimo HR)"

# ---------------------------------------------------------------- (c) grupos con y sin ahorro a la vez: sin deadlock
sesion c1 "$(cobro $AUX1 5 5 $CUR 5 95 2)"
esperar_sleep "$(clave 5)"
sesion c2 "$(cobro $AUX2 6 6 $CUR 7 97 0)"
sesion c3 "$(cobro $AUX1 7 7 $CUR null 90 0)"
sesion c4 "$(cobro $AUX2 8 8 $CUR 3 93 0)"
wait
comprobar "(c) los cuatro cobros terminan bien" "ok ok ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res") $(cat "$OUT/c3.res") $(cat "$OUT/c4.res")"
cat "$OUT"/c?.err | grep -qi 'deadlock' && fallo "(c) hubo deadlock" || ok "(c) sin deadlock"
comprobar "(c) 4 hojas más y 3 ahorros: HR +7 y AH 3, sin repetir números" "$((HR0 + 7))/3/$((HR0 + 7))/3" \
  "$(ultimo HR)/$(ultimo AH)/$(q -c "select count(distinct numero) from app.operacion where org_id='$ORG' and serie='HR'")/$(q -c "select count(distinct numero) from app.operacion where org_id='$ORG' and serie='AH'")"
comprobar "(c) todo contabilizado: sin pendientes" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
cuadre() { q -c "select string_agg(k.codigo || ':' || s.ops || '/' || s.mayor, ',') from app.caja k cross join lateral (select
    (select coalesce(sum(case o.sentido when 'entrada' then o.total else -o.total end * case when o.revierte_a is null then 1 else -1 end), 0) from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id) as ops,
    (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = '$ORG' and s.ops <> s.mayor"; }
comprobar "(c) caja = mayor en las dos cajas" "" "$(cuadre)"

# ---------------------------------------------------------------- (d) cobro contra guardar_tarifa
# guardar_tarifa rechaza cambiar el precio de hoy con ventas vivas de hoy (CAT-01); aquí se toma el mismo candado del concepto y se escribe la tarifa directo.
gt() { echo "/* guardar_tarifa */ begin; select 1 from app.concepto where org_id = '$ORG' and codigo = 'HOJA' for update;
  insert into app.tarifa (org_id, concepto_id, vigente_desde, precio) select org_id, id, '$HOY', $1 from app.concepto where org_id = '$ORG' and codigo = 'HOJA'
    on conflict (org_id, concepto_id, vigente_desde) do update set precio = excluded.precio; select pg_sleep(${2:-0}); commit;"; }
# d1: la tarifa llega primero y sube a 100; el cobro que el cajero vio a 90 espera, ve 100 y se rechaza.
sesion d1 "$(gt 100 3)"
esperar_sleep "guardar_tarifa"
sesion d2 "$(cobro $AUX1 9 9 $CUR null 90 0)"
esperar_bloqueo "$(clave 9)" && ok "(d1) el cobro espera a la tarifa" || fallo "(d1) el cobro no esperó"
wait
comprobar "(d1) la tarifa pasa y el cobro con el total viejo falla" "ok fail" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
grep -q 'el total cambió: ahora es Bs 100.00 y esperabas Bs 90' "$OUT/d2.err" && ok "(d1) con el total actual en el mensaje" || fallo "(d1) mensaje inesperado: $(cat "$OUT/d2.err")"
comprobar "(d1) no se cobró nada ni se gastó número" "0/$((HR0 + 7))" "$(n_ops 9)/$(ultimo HR)"
q -c "begin; set local role authenticated; $(jwt $AUX1) select public.cobrar_hojas('$(clave 9)', '$(vid 9)', array['$CUR']::date[], null, 100); commit;" >/dev/null
comprobar "(d1) con el total nuevo sí, a Bs 100" "100.00" "$(q -c "select l.precio from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.org_id='$ORG' and o.grupo_id = '$(clave 9)'")"
# d2: el cobro llega primero (retiene el concepto); la tarifa espera y el cobro termina con lo que vio (100). Después la tarifa vuelve a 90.
sesion d3 "$(cobro $AUX1 10 10 $CUR null 100 3)"
esperar_sleep "$(clave 10)"
sesion d4 "$(gt 90 0)"
esperar_bloqueo "guardar_tarifa" && ok "(d2) la tarifa espera al cobro" || fallo "(d2) la tarifa no esperó"
wait
comprobar "(d2) ambos terminan bien" "ok ok" "$(cat "$OUT/d3.res") $(cat "$OUT/d4.res")"
comprobar "(d2) el cobro quedó a 100 y la tarifa de hoy en 90" "100.00/90.00" \
  "$(q -c "select l.precio from app.operacion o join app.operacion_linea l on l.operacion_id = o.id where o.org_id='$ORG' and o.grupo_id = '$(clave 10)'")/$(q -c "select t.precio from app.tarifa t join app.concepto k on k.id = t.concepto_id where k.org_id='$ORG' and k.codigo='HOJA' and t.vigente_desde = '$HOY'")"

# ---------------------------------------------------------------- (e) cobro contra transferencia y baja
tr() { echo "begin; $(jwt $ADM) select public.transferir_vehiculo('$(vid $1)', '$T2', '$HOY'); select pg_sleep(${2:-0}); commit;"; }
bj() { echo "begin; $(jwt $ADM) select public.dar_baja_vehiculo('$(vid $1)', '$HOY', 'prueba'); select pg_sleep(${2:-0}); commit;"; }
persona() { q -c "select persona_id from app.operacion where org_id='$ORG' and revierte_a is null and grupo_id = '$(clave "$1")' limit 1"; }
# e1: la transferencia llega primero; el cobro espera y se hace al nuevo titular.
sesion e1 "$(tr 11 3)"
esperar_sleep "$(vid 11)"
sesion e2 "$(cobro $AUX1 11 11 $CUR null 90 0)"
esperar_bloqueo "$(clave 11)" && ok "(e1) el cobro espera a la transferencia" || fallo "(e1) el cobro no esperó"
wait
comprobar "(e1) ambas terminan bien" "ok ok" "$(cat "$OUT/e1.res") $(cat "$OUT/e2.res")"
comprobar "(e1) el cobro es del nuevo titular" "$T2" "$(persona 11)"
# e2: el cobro llega primero; la transferencia espera y el cobro queda a nombre del titular de entonces.
sesion e3 "$(cobro $AUX1 12 12 $CUR null 90 3)"
esperar_sleep "$(clave 12)"
sesion e4 "$(tr 12 0)"
esperar_bloqueo "$(vid 12)" && ok "(e2) la transferencia espera al cobro" || fallo "(e2) la transferencia no esperó"
wait
comprobar "(e2) ambas terminan bien" "ok ok" "$(cat "$OUT/e3.res") $(cat "$OUT/e4.res")"
comprobar "(e2) el cobro es del titular anterior" "$T1" "$(persona 12)"
# e3: la baja llega primero; el cobro espera y se rechaza.
sesion e5 "$(bj 1 3)"
esperar_sleep "$(vid 1)"
sesion e6 "$(cobro $AUX1 13 1 $SIG null 90 0)"
esperar_bloqueo "$(clave 13)" && ok "(e3) el cobro espera a la baja" || fallo "(e3) el cobro no esperó"
wait
comprobar "(e3) la baja pasa y el cobro falla" "ok fail" "$(cat "$OUT/e5.res") $(cat "$OUT/e6.res")"
grep -q 'el vehículo está dado de baja' "$OUT/e6.err" && ok "(e3) con el motivo claro" || fallo "(e3) mensaje inesperado: $(cat "$OUT/e6.err")"
# e4: el cobro llega primero; la baja espera y ambos terminan.
sesion e7 "$(cobro $AUX1 14 2 $SIG null 90 3)"
esperar_sleep "$(clave 14)"
sesion e8 "$(bj 2 0)"
esperar_bloqueo "$(vid 2)" && ok "(e4) la baja espera al cobro" || fallo "(e4) la baja no esperó"
wait
comprobar "(e4) ambas terminan bien" "ok ok" "$(cat "$OUT/e7.res") $(cat "$OUT/e8.res")"
comprobar "(e4) el cobro existe y el vehículo quedó de baja" "1/$HOY" "$(n_ops 14)/$(q -c "select baja_fecha from app.vehiculo where id = '$(vid 2)'")"
# ---------------------------------------------------------------- (f) cobro con ahorro contra un registro agrupado AHO -> ING
# f1 (ADM) registra primero el ahorro (retiene AHO) y, tras la pausa, la entrada a ING; todo con p_contabilizar = false y se contabiliza al final.
# f2 (AUX) cobra con ahorro: como AHO.id < ING.id, toma ambas cajas en ese orden desde el principio y espera a f1 sin retener ING.
reg() { echo "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"f1-aho\",\"sentido\":\"entrada\",\"caja\":\"AHO\",\"persona_id\":\"$T1\",\"grupo_id\":\"$(clave 31)\",\"lineas\":[{\"concepto\":\"AHORRO\",\"cantidad\":1,\"importe\":5}]}'::jsonb, false);
  select pg_sleep(3);
  select app.registrar_operacion('{\"idempotency_key\":\"f1-ing\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"persona_id\":\"$T1\",\"grupo_id\":\"$(clave 31)\",\"lineas\":[{\"concepto\":\"LIBRE\",\"cantidad\":1,\"importe\":7}]}'::jsonb, false);
  select app.contabilizar_operacion(o.id) from app.operacion o where o.org_id = '$ORG' and o.grupo_id = '$(clave 31)'; commit;"; }
sesion f1 "$(reg)"
esperar_sleep "f1-ing"
sesion f2 "$(cobro $AUX1 30 3 $CUR 4 94 0)"
esperar_bloqueo "$(clave 30)" && ok "(f) el cobro espera al registro agrupado" || fallo "(f) el cobro no esperó"
wait
comprobar "(f) ambos terminan bien" "ok ok" "$(cat "$OUT/f1.res") $(cat "$OUT/f2.res")"
cat "$OUT"/f?.err | grep -qi 'deadlock' && fallo "(f) hubo deadlock" || ok "(f) sin deadlock"
comprobar "(f) el cobro tiene su hoja y su ahorro, y el registro agrupado sus dos operaciones" "2/2" "$(n_ops 30)/$(n_ops 31)"
# ---------------------------------------------------------------- (g) calendario operativo: configurar la gestión espera a un cobro en curso
# g1 cobra (retiene el candado compartido del calendario durante la pausa); g2 (ADM) configura una gestión lejana con su inicio por defecto y espera.
sesion g1 "$(cobro $AUX1 40 6 $SIG null 90 3)"
esperar_sleep "$(clave 40)"
sesion g2 "begin; set local role authenticated; $(jwt $ADM) select public.configurar_gestion_hojas(2150, '$(q -c "select app.inicio_gestion('$ORG', 2150)")'); commit;"
esperar_bloqueo "configurar_gestion_hojas" && ok "(g) configurar el calendario espera al cobro en curso" || fallo "(g) configurar no esperó"
wait
comprobar "(g) ambos terminan bien" "ok ok" "$(cat "$OUT/g1.res") $(cat "$OUT/g2.res")"
comprobar "(g) el cobro existe y la gestión quedó configurada" "1/1" "$(n_ops 40)/$(q -c "select count(*) from app.gestion_hojas where org_id = '$ORG' and gestion = 2150")"
comprobar "(final) caja = mayor" "" "$(cuadre)"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: cobro de hojas bajo concurrencia"
