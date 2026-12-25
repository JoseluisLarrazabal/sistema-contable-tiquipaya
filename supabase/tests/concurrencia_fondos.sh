#!/usr/bin/env bash
# CC-01: reparto por fondo bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local. Repetible: limpia sus datos al empezar y al terminar. DB_URL apunta al stack que se prueba (por defecto, 54522).
#  (a) guardar_regla con un fondo contra cerrar_centro_costo de ese fondo, en los dos órdenes: el que llega segundo ve lo que el primero confirmó
#  (b) tres cobros a la vez con la regla equivocada (reparto 100, tarifa 90): quedan pendientes, sin deadlock, y una sola
#      corrección de la regla (sin uso: se reemplaza) los contabiliza con una llamada
#  (c) revisión de una regla ya usada contra un cobro en curso, en los dos órdenes: el cobro usa una versión u otra, nunca ninguna ni las
#      dos, y nada queda pendiente
#  (d) CFG-02: el cambio de fondo contra el cierre de ese fondo, contra un cobro en curso, y dos cambios de los mismos conceptos en orden inverso
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=ffffffff-0000-0000-0000-0000000000e1
ADM=ffffffff-0000-0000-0000-0000000000e2
AUX1=ffffffff-0000-0000-0000-0000000000e3
AUX2=ffffffff-0000-0000-0000-0000000000e4
CON=ffffffff-0000-0000-0000-0000000000e8 # solo CON guarda tarifas y repartos
P0=ffffffff-0000-0000-0000-0000000000e5
T1=ffffffff-0000-0000-0000-0000000000e6
vid() { printf 'ffffffff-0000-0000-0000-%012d' $((100 + $1)); }
clave() { printf 'ffffffff-1111-0000-0000-%012d' "$1"; }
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
    alter table app.operacion_detalle disable trigger inmutable; delete from app.operacion_detalle where org_id = '$ORG'; alter table app.operacion_detalle enable always trigger inmutable;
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
    delete from app.tarifa where org_id = '$ORG'; delete from app.concepto_fondo where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG'; delete from app.caja where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG'; delete from app.centro_costo where org_id = '$ORG';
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
  for _ in $(seq 1 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where state = 'active' and wait_event = 'PgSleep' and query like '%$1%'")" -gt 0 ] && return 0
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
# en <tag> <actor> <sql> <pausa>: como authenticated con el JWT del actor; la pausa va dentro de la transacción, con los bloqueos tomados.
en() { echo "/* $1 */ begin; set local role authenticated; $(jwt "$2") $3 select pg_sleep(${4:-0}); commit;"; }
REGLA() { echo "select public.guardar_regla('FIJO','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\",\"fondos\":[{\"fondo\":\"$1\",\"importe\":60},{\"fondo\":\"$2\",\"importe\":40}]}]');"; }
cerrar() { echo "select public.cerrar_centro_costo((select id from app.centro_costo where org_id = '$ORG' and codigo = '$1'), '$HOY'::date - 1, 'prueba');"; }
n_fondo() { q -c "select count(*) from app.regla_linea_fondo f join app.centro_costo c on c.id = f.centro_costo_id where f.org_id = '$ORG' and c.codigo = '$1'"; }
hasta() { q -c "select coalesce(vigente_hasta::text, 'abierto') from app.centro_costo where org_id = '$ORG' and codigo = '$1'"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','fon-adm@test.local'), ('$AUX1','fon-aux1@test.local'), ('$AUX2','fon-aux2@test.local'), ('$CON','fon-con@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia fondos');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX1','AUX'), ('$ORG','$AUX2','AUX'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, c.aux from (values
          ('1','Activo','deudora','activo',false,false), ('11','Caja ingresos','deudora','activo',true,false),
          ('4','Ingresos','acreedora','ingreso',false,false), ('41','Ingreso','acreedora','ingreso',true,false)) c (codigo, nombre, nat, clase, imp, aux);
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$T1','$ORG','T1','Titular uno','natural');
      insert into app.vehiculo (id, org_id, codigo, modalidad) select ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$ORG', 'V' || n, 'hoja_ruta' from generate_series(1, 4) n;
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '90' || n || 'FFF', current_date - 400 from generate_series(1, 4) n;
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$T1', current_date - 400 from generate_series(1, 4) n;
      -- KAR-03: vehículos exentos de la nivelación (se prueba en concurrencia_frecuencias.sh).
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, g, 0, true, 'fixture' from generate_series(1, 4) n cross join generate_series(2020, 2200) g;
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from now())::int + 1) y;
      select public.guardar_centro_costo(f, f, '2020-01-01') from unnest(array['FA','FB','FC','FD','FE','FF']) f;
      select public.configurar_serie('HR','Hojas',0); select public.configurar_serie('AH','Ahorro',0);
      select public.guardar_caja('ING','Caja ingresos','ingresos','BOB','11');
      select public.guardar_concepto('FIJO','Con tarifa','ingreso_libre','HR',null,false,true,false); $(jwt $CON) select public.guardar_tarifa('FIJO','2020-01-01',100); $(jwt $ADM)
      select public.guardar_concepto('HOJA','Hoja','ingreso_restringido','HR',null,false,true,false,'{ADM,CON,AUX}');
      $(jwt $CON) select public.guardar_tarifa('HOJA','2020-01-01',90); $(jwt $ADM)
      select public.fijar_uso_concepto('hoja','HOJA');" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")
CUR=$(q -c "select max(lunes) from app.semanas_cobrables('$ORG', '$HOY')") # la última semana ofrecida: existe aunque hoy caiga entre dos gestiones

# ---------------------------------------------------------------- (a1) guardar_regla llega primero, después el cierre del mismo fondo
sesion a1 "$(en a1 $CON "$(REGLA FA FB)" 3)"
esperar_sleep "/* a1 */"
sesion a2 "$(en a2 $ADM "$(cerrar FA)" 0)"
esperar_bloqueo "/* a2 */" && ok "(a1) el cierre espera a la regla (FOR SHARE contra FOR UPDATE)" || fallo "(a1) el cierre no esperó"
wait
comprobar "(a1) la regla pasa y el cierre se rechaza" "ok fail" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
grep -q 'una regla contable reparte a este fondo' "$OUT/a2.err" && ok "(a1) con el motivo claro" || fallo "(a1) mensaje inesperado: $(cat "$OUT/a2.err")"
comprobar "(a1) el fondo sigue abierto y la regla lo reparte" "abierto/1" "$(hasta FA)/$(n_fondo FA)"

# ---------------------------------------------------------------- (a2) el cierre llega primero, después la regla con ese fondo
sesion a3 "$(en a3 $ADM "$(cerrar FC)" 3)"
esperar_sleep "/* a3 */"
sesion a4 "$(en a4 $CON "$(REGLA FC FD)" 0)"
esperar_bloqueo "/* a4 */" && ok "(a2) la regla espera al cierre" || fallo "(a2) la regla no esperó"
wait
comprobar "(a2) el cierre pasa y la regla con el fondo cerrado se rechaza" "ok fail" "$(cat "$OUT/a3.res") $(cat "$OUT/a4.res")"
grep -q 'el fondo FC cierra el' "$OUT/a4.err" && ok "(a2) con el motivo claro" || fallo "(a2) mensaje inesperado: $(cat "$OUT/a4.err")"
comprobar "(a2) el fondo quedó cerrado y ninguna regla lo reparte (la anterior sigue)" "0/1" "$(n_fondo FC)/$(n_fondo FA)"

# ---------------------------------------------------------------- (b) dos cobros a la vez con la regla equivocada
# Regla de HOJA con reparto de 100 y tarifa de 90: los dos cobros se registran y quedan pendientes.
q -c "begin; $(jwt $CON) select public.guardar_regla('HOJA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\",\"fondos\":[{\"fondo\":\"FE\",\"importe\":60},{\"fondo\":\"FF\",\"importe\":40}]}]'); commit;" >/dev/null
cobro() { echo "/* $1 */ begin; set local role authenticated; $(jwt "$2") select public.cobrar_hojas('$(clave "$3")', '$(vid "$4")', array['$CUR']::date[], null, 90)::text; select pg_sleep(${5:-0}); commit;"; }
sesion b1 "$(cobro b1 $AUX1 1 1 3)"
esperar_sleep "/* b1 */"
sesion b2 "$(cobro b2 $AUX2 2 2 0)"
sesion b3 "$(cobro b3 $AUX1 3 3 0)"
wait
comprobar "(b) los tres cobros terminan bien: la regla equivocada no frena la ventanilla" "ok ok ok" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res") $(cat "$OUT/b3.res")"
cat "$OUT"/b?.err | grep -qi 'deadlock' && fallo "(b) hubo deadlock" || ok "(b) sin deadlock"
comprobar "(b) tres recibos y tres pendientes, sin asientos" "3/3/0" "$(q -c "select count(*) from app.operacion where org_id='$ORG' and serie='HR'")/$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")/$(q -c "select count(*) from app.asiento where org_id='$ORG'")"
comprobar "(b) todos con el motivo de la suma" "3" "$(q -c "select count(*) from app.operacion_motivo where org_id='$ORG' and motivo like 'el reparto por fondo suma Bs 100.00 por unidad y el precio cobrado es Bs 90.00%'")"
# Una sola corrección (la regla no se usó) y una sola llamada los contabiliza.
q -c "begin; $(jwt $CON) select public.guardar_regla('HOJA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\",\"fondos\":[{\"fondo\":\"FE\",\"importe\":50},{\"fondo\":\"FF\",\"importe\":40}]}]'); commit;" >/dev/null
comprobar "(b) una llamada a contabilizar_pendientes los resuelve" "3" "$(q -c "begin; $(jwt $ADM) select public.contabilizar_pendientes(200) ->> 'contabilizadas'; commit;" | tail -1)"
comprobar "(b) cada fondo recibió 3 × su parte" "FE 150.00,FF 120.00" "$(q -c "select string_agg(c.codigo || ' ' || s.t, ',' order by c.codigo) from app.centro_costo c cross join lateral (select sum(l.haber) t from app.asiento_linea l where l.centro_costo_id = c.id) s where c.org_id='$ORG' and s.t is not null and c.codigo in ('FE','FF')")"

# ---------------------------------------------------------------- (c) revisar una regla usada mientras corre un cobro
# La regla de HOJA ya la usan tres asientos: cada guardar_regla es una revisión (la versión queda reemplazada, se crea otra con la misma fecha).
CUR2=$(q -c "select lunes from app.semanas_cobrables('$ORG', '$HOY') order by lunes desc offset 1 limit 1")
repart() { echo "'[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\",\"fondos\":[{\"fondo\":\"FE\",\"importe\":$1},{\"fondo\":\"FF\",\"importe\":$2}]}]'"; }
revisar() { echo "select public.guardar_regla('HOJA','entrada',null,'2020-01-01',$(repart "$1" "$2"));"; }
cobro2() { echo "/* $1 */ begin; set local role authenticated; $(jwt "$2") select public.cobrar_hojas('$(clave "$3")', '$(vid "$4")', array['$5']::date[], null, 90)::text; select pg_sleep(${6:-0}); commit;"; }
repfondos() { q -c "select string_agg(c.codigo || ' ' || l.haber, ',' order by c.codigo) from app.asiento_linea l join app.asiento a on a.id = l.asiento_id
  join app.operacion o on o.id = a.operacion_id join app.centro_costo c on c.id = l.centro_costo_id where o.org_id = '$ORG' and o.grupo_id = '$(clave "$1")' and o.serie = 'HR'"; }
# (c1) el cobro llega primero (con la pausa dentro de su transacción), la revisión espera y el cobro usa la versión que había
sesion c1 "$(cobro2 c1 $AUX1 4 4 "$CUR" 3)"
esperar_sleep "/* c1 */"
sesion c2 "$(en c2 $CON "$(revisar 70 20)" 0)"
esperar_bloqueo "/* c2 */" && ok "(c1) la revisión espera al cobro en curso" || fallo "(c1) la revisión no esperó"
wait
comprobar "(c1) cobro y revisión terminan bien" "ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
comprobar "(c1) el cobro usó la versión anterior (50/40)" "FE 50.00,FF 40.00" "$(repfondos 4)"
# (c2) la revisión llega primero (con pausa), el cobro espera y usa la versión nueva
sesion c3 "$(en c3 $CON "$(revisar 55 35)" 3)"
esperar_sleep "/* c3 */"
sesion c4 "$(cobro2 c4 $AUX2 5 1 "$CUR2" 0)"
esperar_bloqueo "/* c4 */" && ok "(c2) el cobro espera a la revisión" || fallo "(c2) el cobro no esperó"
wait
comprobar "(c2) revisión y cobro terminan bien" "ok ok" "$(cat "$OUT/c3.res") $(cat "$OUT/c4.res")"
comprobar "(c2) el cobro usó la versión nueva (55/35)" "FE 55.00,FF 35.00" "$(repfondos 5)"
comprobar "(c) cada asiento de hoja usa una sola versión de la regla y no queda nada pendiente" "1 1 1 1 1 0" "$(q -c "select string_agg(n::text, ' ' order by o) || ' ' || (select count(*) from app.operacion_pendiente where org_id = '$ORG') from (
  select o.id o, count(distinct r.id) n from app.asiento a join app.operacion o on o.id = a.operacion_id join app.asiento_linea l on l.asiento_id = a.id
  join app.regla_linea rl on rl.id = l.regla_linea_id join app.regla_contable r on r.id = rl.regla_id where o.org_id = '$ORG' and o.serie = 'HR' group by o.id) x")"
comprobar "(c) una versión reemplazada (la usada por los tres de (b) y c1) y una vigente; la revisión sin uso se reemplazó borrándola" "1/1" "$(q -c "select count(*) filter (where reemplazada_en is not null) || '/' || count(*) filter (where reemplazada_en is null) from app.regla_contable r join app.concepto k on k.id = r.concepto_id where r.org_id = '$ORG' and k.codigo = 'HOJA'")"

# ---------------------------------------------------------------- (d) distribución por fondo (guardar_distribucion)
q -c "begin; $(jwt $ADM) select public.configurar_serie('IN','Ingresos',0); select public.guardar_concepto(c, c, 'ingreso_libre', 'IN', 'FB', false, true, false, '{ADM,CON,AUX}') from unnest(array['UNO','DOS']) c;
  $(jwt $CON) select public.guardar_tarifa(c, '2020-01-01', 10), public.guardar_regla_simple(c, '41', false, true, null, '2020-01-01') from unnest(array['UNO','DOS']) c; commit;" >/dev/null
dist() { echo "select public.guardar_distribucion('{$1}', '$2', null, '$HOY');"; }
uno() { echo "/* $1 */ begin; set local role authenticated; $(jwt $CON) select public.registrar_ingreso('$1', '{\"concepto\":\"UNO\",\"importe\":10,\"fondo\":\"$2\",\"pagador\":\"Prueba\"}', true)::text; select pg_sleep(${3:-0}); commit;"; }
fondos_uno() { q -c "select coalesce(string_agg(f.codigo, ' ' order by o.numero), '') from app.operacion o join app.operacion_linea l on l.operacion_id = o.id join app.concepto k on k.id = l.concepto_id join app.centro_costo f on f.id = l.centro_costo_id where o.org_id = '$ORG' and k.codigo = 'UNO'"; }
# (d1) el cambio llega primero, el cierre del fondo nuevo espera y se rechaza
sesion d1 "$(en d1 $CON "$(dist UNO,DOS FD)" 3)"
esperar_sleep "/* d1 */"
sesion d2 "$(en d2 $ADM "$(cerrar FD)" 0)"
esperar_bloqueo "/* d2 */" && ok "(d1) el cierre espera al cambio" || fallo "(d1) el cierre no esperó"
wait
comprobar "(d1) el cambio pasa y el cierre se rechaza" "ok fail" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
grep -q 'va a este fondo después' "$OUT/d2.err" && ok "(d1) con el motivo claro" || fallo "(d1) mensaje inesperado: $(cat "$OUT/d2.err")"
# (d2) dos cambios de los mismos conceptos escritos en orden inverso: el segundo espera, sin deadlock, y manda el último
sesion d3 "$(en d3 $CON "$(dist UNO,DOS FE)" 3)"
esperar_sleep "/* d3 */"
sesion d4 "$(en d4 $CON "$(dist DOS,UNO FF)" 0)"
esperar_bloqueo "/* d4 */" && ok "(d2) el segundo cambio espera" || fallo "(d2) el segundo cambio no esperó"
wait
comprobar "(d2) los dos terminan bien y queda el último en los dos conceptos" "ok ok FF FF" "$(cat "$OUT/d3.res") $(cat "$OUT/d4.res") $(q -c "select string_agg(f.codigo, ' ') from app.concepto k join app.centro_costo f on f.id = app.fondo_de('$ORG', k.id, '$HOY') where k.org_id = '$ORG' and k.codigo in ('UNO','DOS')")"
# (d3) un cobro en curso termina con el fondo que mostró; el cambio espera. Al revés, el cobro ve el fondo nuevo y pide recargar
sesion d5 "$(uno d5 FF 3)"
esperar_sleep "/* d5 */"
sesion d6 "$(en d6 $CON "$(dist UNO FE)" 0)"
esperar_bloqueo "/* d6 */" && ok "(d3) el cambio espera al cobro en curso" || fallo "(d3) el cambio no esperó: $(cat "$OUT/d5.err")"
wait
comprobar "(d3) los dos terminan bien; el cobro fue al fondo anterior" "ok ok FF" "$(cat "$OUT/d5.res") $(cat "$OUT/d6.res") $(fondos_uno)"
sesion d7 "$(en d7 $CON "$(dist UNO FF)" 3)"
esperar_sleep "/* d7 */"
sesion d8 "$(uno d8 FE 0)"
esperar_bloqueo "/* d8 */" && ok "(d3) el cobro espera al cambio" || fallo "(d3) el cobro no esperó"
wait
comprobar "(d3) el cobro con el fondo viejo se rechaza y no registra nada" "ok fail FF" "$(cat "$OUT/d7.res") $(cat "$OUT/d8.res") $(fondos_uno)"
grep -q 'el fondo del concepto UNO cambió' "$OUT/d8.err" && ok "(d3) y pide recargar" || fallo "(d3) mensaje inesperado: $(cat "$OUT/d8.err")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: reparto por fondo bajo concurrencia"
