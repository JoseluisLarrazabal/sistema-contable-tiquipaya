#!/usr/bin/env bash
# KAR-03 / AUX-02: frecuencias, nivelación y hojas previas bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start) o DB_URL. Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos cobros de la misma frecuencia semanal (dos cajeros): uno gana, el otro recibe «ya está pagada»
#  (b) doble clic: la misma clave en paralelo crea un solo cobro y devuelve lo mismo
#  (c) nivelar y vender a la vez: la primera hoja espera a la nivelación y, al terminar, pasa (las dos usan la misma caja: lo ordena el candado de la caja)
#  (d) dos nivelaciones a la vez: una sola cobra; la otra ve que ya no falta nada (también las ordena la caja, no el candado del vehículo)
#  (e) corregir las hojas previas mientras se vende, en los dos órdenes: la venta primero impide la corrección; la corrección primero bloquea la venta
#  (f) dos cajeros cobran varias semanas de volqueta que se solapan: un recibo gana entero y el otro no cobra ninguna
#  (g) la contadora corrige las hojas previas y, a la vez, se nivela: la nivelación espera, lee el dato corregido y no cobra con el viejo (lo ordena el for update del vehículo en nivelar)
#  (h) lo mismo en el otro orden: la nivelación llega primero y la corrección se rechaza (aquí también ayuda la clave foránea del kardex, así que no prueba el candado por sí sola)
#  (i) cobrar las semanas atrasadas de una frecuencia y la de ahora a la vez: la segunda caja espera y, al terminar, pasa
#  (j) dos cajas a la vez con un vehículo que vuelve de no comprar nada: una cobra lo transcurrido entero y la otra no cobra nada
#  (k) dos cajas cobran a la vez el pago anual de la misma gestión de una volqueta: una sola cobra
#  (m) condonar una semana de hoja de ruta y cobrarla a la vez, en los dos órdenes: gana el primero y el otro se rechaza
#  (n) bloquear a un socio y cobrarle la semana a la vez, en los dos órdenes: el bloqueo primero rechaza la venta; la venta primero termina y la siguiente ya no pasa
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=ffffffff-0000-0000-0000-0000000000f1
ADM=ffffffff-0000-0000-0000-0000000000f2
AUX1=ffffffff-0000-0000-0000-0000000000f3
AUX2=ffffffff-0000-0000-0000-0000000000f4
CON=ffffffff-0000-0000-0000-0000000000f5
P0=ffffffff-0000-0000-0000-0000000000f6
T1=ffffffff-0000-0000-0000-0000000000f7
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
    alter table app.kardex_cobro disable trigger kardex_escritura;
    alter table app.vehiculo_placa disable trigger historia; alter table app.titularidad disable trigger historia;
    alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_retencion where org_id = '$ORG';
    delete from app.kardex_cobro where org_id = '$ORG'; delete from app.hoja_previa where org_id = '$ORG';
    alter table app.bloqueo disable trigger inmutable; alter table app.bloqueo disable trigger no_borrar; delete from app.bloqueo where org_id = '$ORG';
    alter table app.bloqueo enable always trigger inmutable; alter table app.bloqueo enable always trigger no_borrar;
    alter table app.hoja_condonada disable trigger inmutable; delete from app.hoja_condonada where org_id = '$ORG'; alter table app.hoja_condonada enable always trigger inmutable;
    delete from app.kardex_hoja where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.titularidad where org_id = '$ORG'; delete from app.vehiculo_placa where org_id = '$ORG';
    delete from app.vehiculo where org_id = '$ORG'; delete from app.persona where org_id = '$ORG';
    alter table app.asiento_linea enable always trigger inmutable; alter table app.asiento enable always trigger inmutable;
    alter table app.operacion_retencion enable always trigger inmutable; alter table app.operacion_linea enable always trigger inmutable;
    alter table app.operacion enable always trigger inmutable; alter table app.kardex_hoja enable always trigger kardex_escritura;
    alter table app.kardex_cobro enable always trigger kardex_escritura;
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
# (l) cambia app.hoy: se restaura pase lo que pase.
HOY_DEF=
TOPE_DEF=
cleanup() { [ -z "$HOY_DEF" ] || q -c "$HOY_DEF" >/dev/null 2>&1; [ -z "$TOPE_DEF" ] || q -c "$TOPE_DEF" >/dev/null 2>&1; limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar
# La carga del sistema anterior llega hasta la gestión 2026 (233 lo prueba): aquí se abre el tope para armar semanas cumplidas sea cual sea la fecha.
TOPE_DEF=$(q -c "select pg_get_functiondef('app.ultima_gestion_previa()'::regprocedure)")
q -c "create or replace function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as \$\$ select 2200 \$\$" >/dev/null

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
# rpc <actor> <llamada SQL> <pausa>: como authenticated con el JWT del actor, con pausa dentro de la transacción (el candado se retiene hasta el commit).
rpc() { echo "begin; set local role authenticated; $(jwt "$1") select $2::text; select pg_sleep(${3:-0}); commit;"; }
ops() { q -c "select count(*) from app.operacion where org_id='$ORG' and revierte_a is null and grupo_id = '$(clave "$1")'"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','frec-adm@test.local'), ('$AUX1','frec-aux1@test.local'), ('$AUX2','frec-aux2@test.local'), ('$CON','frec-con@test.local');
      insert into app.org (id, nombre, created_at) values ('$ORG','Concurrencia frecuencias', '2020-01-01');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$AUX1','AUX'), ('$ORG','$AUX2','AUX'), ('$ORG','$CON','CON');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, c.aux from (values
          ('1','Activo','deudora','activo',false,false), ('11','Caja ingresos','deudora','activo',true,false),
          ('4','Ingresos','acreedora','ingreso',false,false), ('41','Ingreso','acreedora','ingreso',true,false)) c (codigo, nombre, nat, clase, imp, aux);
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$T1','$ORG','T1','Titular uno','natural');
      -- 1 a 3 radiomóviles, 4 camioneta, 5 a 10 hojas de ruta
      insert into app.vehiculo (id, org_id, codigo, modalidad)
        select ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$ORG', 'V' || n,
               case when n <= 3 then 'radio_movil' when n = 4 then 'camioneta' else 'hoja_ruta' end from generate_series(1, 10) n;
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '80' || n || 'FFF', current_date - 400 from generate_series(1, 10) n;
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$T1', current_date - 400 from generate_series(1, 10) n;
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.configurar_serie('HR','Hojas',0); select public.configurar_serie('NV','Nivelación',0); select public.configurar_serie('FR','Frecuencias',0);
      select public.guardar_caja('ING','Caja ingresos','ingresos','BOB','11');
      select public.guardar_concepto('HOJA','Hoja','ingreso_restringido','HR',null,false,true,false,'{ADM,CON,AUX}');
      select public.guardar_concepto('NIVEL','Nivelación','ingreso_restringido','NV',null,false,true,false,'{ADM,CON,AUX}');
      select public.guardar_concepto('FRSEM','Frecuencia semanal','ingreso_restringido','FR',null,false,true,false,'{ADM,CON,AUX}');
      select public.guardar_concepto('FRVOL','Frecuencia de camionetas','ingreso_restringido','FR',null,false,true,false,'{ADM,CON,AUX}');
      $(jwt $CON) select public.guardar_tarifa('HOJA','2020-01-01',90); select public.guardar_tarifa('NIVEL','2020-01-01',90);
      select public.guardar_tarifa('FRSEM','2020-01-01',54); select public.guardar_tarifa('FRVOL','2020-01-01',60); $(jwt $ADM)
      select public.guardar_regla(c,'entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]')
        from unnest(array['HOJA','NIVEL','FRSEM','FRVOL']) c;
      select public.fijar_uso_concepto('hoja','HOJA'); select public.fijar_uso_concepto('nivelacion','NIVEL');
      select public.fijar_uso_concepto('frecuencia_semanal','FRSEM'); select public.fijar_uso_concepto('frecuencia_camioneta','FRVOL');" >/dev/null
HOY=$(q -c "select app.hoy('$ORG')")
# Se venden semanas de la gestión en curso (GM) y se nivela la anterior (GA), ya cerrada: la que está en curso no se nivela
# mientras su semana 52 siga por vender, así que en esa semana no sirve la «siguiente» (ya es de otra gestión).
GM=$(q -c "select gestion from app.semanas_cobrables('$ORG', '$HOY') order by lunes desc offset 1 limit 1")
GA=$((GM - 1))
# SIG: la última semana cobrable de GM (la siguiente; en la semana 52, la de hoy). L2: la cobrable anterior a SIG (puede ser de GA).
SIG=$(q -c "select max(lunes) from app.semanas_cobrables('$ORG', '$HOY') where gestion = $GM")
L2=$(q -c "select max(lunes) from app.semanas_cobrables('$ORG', '$HOY') where lunes < '$SIG'")
# Hojas previas de GA (como CON): V5 y V6 con 44 (faltan 4), V7 y V8 con 50 (al día).
q -c "$(jwt $CON) select public.guardar_hojas_previas('$(vid 5)', $GA, 44, false, null), public.guardar_hojas_previas('$(vid 6)', $GA, 44, false, null),
        public.guardar_hojas_previas('$(vid 7)', $GA, 50, false, null), public.guardar_hojas_previas('$(vid 8)', $GA, 50, false, null), public.guardar_hojas_previas('$(vid 9)', $GA, 44, false, null), public.guardar_hojas_previas('$(vid 10)', $GA, 44, false, null);" >/dev/null
# Radiomóviles y camioneta piden las 52: V1, V2 y V4 exentos (así queda libre la semana de hoy, que puede ser de la gestión GA), a V3 le faltan 4.
q -c "$(jwt $CON) select public.guardar_hojas_previas('$(vid 1)', $GA, 0, true, 'fixture'), public.guardar_hojas_previas('$(vid 2)', $GA, 0, true, 'fixture'),
        public.guardar_hojas_previas('$(vid 3)', $GA, 48, false, null), public.guardar_hojas_previas('$(vid 4)', $GA, 0, true, 'fixture');" >/dev/null
# De GA-1 todos exentos: la primera hoja de GA no se prueba aquí.
q -c "insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
      select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, $GA - 1, 0, true, 'fixture' from generate_series(1, 10) n;" >/dev/null
# La frecuencia se paga en orden: las semanas de GM de V1 a V4 hasta la de hoy vienen pagadas del sistema anterior (la siguiente no salta la de hoy).
YA=$(q -c "select count(*) from generate_series(1, 52) n where app.lunes_de('$ORG', $GM, n) <= date_trunc('week', '$HOY'::date)")
if [ "$YA" -gt 0 ]; then
  q -c "insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, $GM, $YA, false, 'fixture' from generate_series(1, 4) n;" >/dev/null
fi
comprobar "fixture: V5 con 44 hojas previas: faltan 4" "falta:4" "$(q -c "select estado || ':' || faltante from app.faltante_hojas('$ORG', '$(vid 5)', $GA)")"

# ---------------------------------------------------------------- (a) dos cobros de la misma frecuencia
sesion a1 "$(rpc $AUX1 "public.cobrar_frecuencias('$(clave 1)', '$(vid 1)', array['$SIG']::date[], 54)" 3)"
esperar_sleep "$(clave 1)"
sesion a2 "$(rpc $AUX2 "public.cobrar_frecuencias('$(clave 2)', '$(vid 1)', array['$SIG']::date[], 54)" 0)"
esperar_bloqueo "$(clave 2)" && ok "(a) el segundo cajero espera al primero" || fallo "(a) el segundo cajero no esperó"
wait
comprobar "(a) uno gana y el otro falla" "ok fail" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
grep -qE 'la frecuencia de la semana [0-9]+ de [0-9]{4} ya está pagada \(FR [0-9]+\)' "$OUT/a2.err" && ok "(a) el perdedor recibe «ya está pagada (FR …)»" || fallo "(a) mensaje inesperado: $(cat "$OUT/a2.err")"
comprobar "(a) una sola frecuencia viva de esa semana, y el perdedor no gastó número" "1/0/1" "$(ops 1)/$(ops 2)/$(q -c "select ultimo from app.serie where org_id='$ORG' and codigo='FR'")"

# ---------------------------------------------------------------- (b) doble clic
sesion b1 "$(rpc $AUX1 "public.cobrar_frecuencias('$(clave 3)', '$(vid 2)', array['$SIG']::date[], 54)" 3)"
esperar_sleep "$(clave 3)"
sesion b2 "$(rpc $AUX1 "public.cobrar_frecuencias('$(clave 3)', '$(vid 2)', array['$SIG']::date[], 54)" 0)"
esperar_bloqueo "$(clave 3)" && ok "(b) el segundo clic espera al primero" || fallo "(b) el segundo clic no esperó"
wait
comprobar "(b) ambas terminan bien" "ok ok" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res")"
comprobar "(b) devuelven lo mismo" "$(grep '^{' "$OUT/b1.out")" "$(grep '^{' "$OUT/b2.out")"
comprobar "(b) una operación y un asiento" "1/1" "$(ops 3)/$(q -c "select count(*) from app.asiento a join app.operacion o on o.id = a.operacion_id where o.org_id='$ORG' and o.grupo_id = '$(clave 3)'")"

# ---------------------------------------------------------------- (c) nivelar y vender a la vez
# c1 nivela a V5 (Bs 360) y se pausa con el vehículo bloqueado; c2 vende la primera hoja de la gestión siguiente y espera: al terminar la nivelación, pasa.
sesion c1 "$(rpc $AUX1 "public.nivelar_hojas('$(clave 4)', '$(vid 5)', $GA, 360)" 3)"
esperar_sleep "$(clave 4)"
sesion c2 "$(rpc $AUX2 "public.cobrar_hojas('$(clave 5)', '$(vid 5)', array['$SIG']::date[], null, 90)" 0)"
esperar_bloqueo "$(clave 5)" && ok "(c) la venta espera a la nivelación" || fallo "(c) la venta no esperó"
wait
comprobar "(c) ambas terminan bien: la venta ve la nivelación" "ok ok" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
comprobar "(c) una nivelación de 4 hojas y una hoja" "4/1" "$(q -c "select (select sum(cantidad) from app.kardex_cobro where org_id='$ORG' and vehiculo_id='$(vid 5)' and tipo='nivelacion' and anulada_por is null)
  || '/' || (select count(*) from app.kardex_hoja where org_id='$ORG' and vehiculo_id='$(vid 5)' and anulada_por is null)")"

# ---------------------------------------------------------------- (d) dos nivelaciones a la vez
sesion d1 "$(rpc $AUX1 "public.nivelar_hojas('$(clave 6)', '$(vid 6)', $GA, 360)" 3)"
esperar_sleep "$(clave 6)"
sesion d2 "$(rpc $AUX2 "public.nivelar_hojas('$(clave 7)', '$(vid 6)', $GA, 360)" 0)"
esperar_bloqueo "$(clave 7)" && ok "(d) la segunda nivelación espera a la primera" || fallo "(d) la segunda nivelación no esperó"
wait
comprobar "(d) una cobra y la otra falla" "ok fail" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
grep -q 'no le falta ninguna hoja' "$OUT/d2.err" && ok "(d) la segunda ve que ya no falta nada" || fallo "(d) mensaje inesperado: $(cat "$OUT/d2.err")"
comprobar "(d) una sola nivelación viva, de 4 hojas" "1/4" "$(q -c "select count(*) || '/' || coalesce(sum(cantidad), 0) from app.kardex_cobro where org_id='$ORG' and vehiculo_id='$(vid 6)' and tipo='nivelacion' and anulada_por is null")"

# ---------------------------------------------------------------- (e) corregir las hojas previas mientras se vende
# e1: la venta llega primero (retiene el vehículo): la corrección espera y, con una hoja viva de la gestión siguiente, se rechaza.
sesion e1 "$(rpc $AUX1 "public.cobrar_hojas('$(clave 8)', '$(vid 7)', array['$SIG']::date[], null, 90)" 3)"
esperar_sleep "$(clave 8)"
sesion e2 "$(rpc $CON "public.guardar_hojas_previas('$(vid 7)', $GA, 40, false, null)" 0)"
esperar_bloqueo "guardar_hojas_previas" && ok "(e1) la corrección espera a la venta" || fallo "(e1) la corrección no esperó"
wait
comprobar "(e1) la venta pasa y la corrección se rechaza" "ok fail" "$(cat "$OUT/e1.res") $(cat "$OUT/e2.res")"
grep -q "ya compró hojas de la gestión $GM" "$OUT/e2.err" && ok "(e1) con el motivo claro" || fallo "(e1) mensaje inesperado: $(cat "$OUT/e2.err")"
comprobar "(e1) las hojas previas siguen en 50" "50" "$(q -c "select hojas from app.hoja_previa where org_id='$ORG' and vehiculo_id='$(vid 7)' and gestion = $GA")"
# e2: la corrección llega primero (retiene el vehículo): la venta espera, ve las 40 hojas y se bloquea.
sesion e3 "$(rpc $CON "public.guardar_hojas_previas('$(vid 8)', $GA, 40, false, null)" 3)"
esperar_sleep "guardar_hojas_previas"
sesion e4 "$(rpc $AUX2 "public.cobrar_hojas('$(clave 9)', '$(vid 8)', array['$SIG']::date[], null, 90)" 0)"
esperar_bloqueo "$(clave 9)" && ok "(e2) la venta espera a la corrección" || fallo "(e2) la venta no esperó"
wait
comprobar "(e2) la corrección pasa y la venta se rechaza" "ok fail" "$(cat "$OUT/e3.res") $(cat "$OUT/e4.res")"
grep -q "le faltan 8 hojas de la gestión $GA: primero hay que nivelar" "$OUT/e4.err" && ok "(e2) la venta ve el dato corregido" || fallo "(e2) mensaje inesperado: $(cat "$OUT/e4.err")"
comprobar "(e2) no se vendió nada" "0" "$(ops 9)"

# ---------------------------------------------------------------- (f) dos cajeros con semanas que se solapan (un recibo por varias semanas)
sesion f1 "$(rpc $AUX1 "public.cobrar_frecuencias('$(clave 10)', '$(vid 4)', array['$L2', '$SIG']::date[], 120)" 3)"
esperar_sleep "$(clave 10)"
sesion f2 "$(rpc $AUX2 "public.cobrar_frecuencias('$(clave 11)', '$(vid 4)', array['$SIG']::date[], 60)" 0)"
esperar_bloqueo "$(clave 11)" && ok "(f) el segundo cajero espera al primero" || fallo "(f) el segundo cajero no esperó"
wait
comprobar "(f) uno gana y el otro falla" "ok fail" "$(cat "$OUT/f1.res") $(cat "$OUT/f2.res")"
grep -qE 'la frecuencia de la semana [0-9]+ de [0-9]{4} ya está pagada \(FR [0-9]+\)' "$OUT/f2.err" && ok "(f) con el motivo claro" || fallo "(f) mensaje inesperado: $(cat "$OUT/f2.err")"
comprobar "(f) un recibo con dos semanas en el kardex y nada del perdedor" "1/2/0" "$(ops 10)/$(q -c "select count(*) from app.kardex_cobro where org_id='$ORG' and vehiculo_id='$(vid 4)' and semana is not null and anulada_por is null")/$(ops 11)"
# El solape en el otro sentido: el que pide las dos semanas llega tarde y no cobra ni la libre.
sesion f3 "$(rpc $AUX1 "public.cobrar_frecuencias('$(clave 14)', '$(vid 2)', array['$L2']::date[], 54)" 3)"
esperar_sleep "$(clave 14)"
sesion f4 "$(rpc $AUX2 "public.cobrar_frecuencias('$(clave 15)', '$(vid 2)', array['$L2', '$SIG']::date[], 108)" 0)"
esperar_bloqueo "$(clave 15)" && ok "(f2) el cobro de dos semanas espera" || fallo "(f2) no esperó"
wait
comprobar "(f2) se rechaza entero" "ok fail/0" "$(cat "$OUT/f3.res") $(cat "$OUT/f4.res")/$(ops 15)"

# ---------------------------------------------------------------- (i) las atrasadas y la de ahora a la vez
# V3 debe las 4 últimas semanas de GA: se cobran como frecuencia, no como nivelación.
ATRASO=$(q -c "select string_agg(quote_literal(app.lunes_de('$ORG', $GA, n)), ',' order by n) from generate_series(49, 52) n")
sesion i1 "$(rpc $AUX1 "public.cobrar_frecuencias('$(clave 16)', '$(vid 3)', array[$ATRASO]::date[], 216)" 3)"
esperar_sleep "$(clave 16)"
sesion i2 "$(rpc $AUX2 "public.cobrar_frecuencias('$(clave 17)', '$(vid 3)', array['$SIG']::date[], 54)" 0)"
esperar_bloqueo "$(clave 17)" && ok "(i) la segunda caja espera a la de las atrasadas" || fallo "(i) la segunda caja no esperó"
wait
comprobar "(i) ambas terminan bien" "ok ok" "$(cat "$OUT/i1.res") $(cat "$OUT/i2.res")"
comprobar "(i) cuatro atrasadas y una semana, todas con su número" "5" "$(q -c "select count(*) from app.kardex_cobro where org_id='$ORG' and vehiculo_id='$(vid 3)' and semana is not null and anulada_por is null")"

# ---------------------------------------------------------------- (g) corregir las hojas previas y nivelar a la vez (corrección primero)
# g1 (CON) corrige a V9 de 44 a 30 y se pausa con el vehículo bloqueado; g2 nivela esperando 4 hojas (Bs 360): espera, lee las 30 y se rechaza por el total.
sesion g1 "$(rpc $CON "public.guardar_hojas_previas('$(vid 9)', $GA, 30, false, null)" 3)"
esperar_sleep "guardar_hojas_previas"
sesion g2 "$(rpc $AUX1 "public.nivelar_hojas('$(clave 12)', '$(vid 9)', $GA, 360)" 0)"
esperar_bloqueo "$(clave 12)" && ok "(g) la nivelación espera a la corrección" || fallo "(g) la nivelación no esperó"
wait
comprobar "(g) la corrección pasa y la nivelación se rechaza" "ok fail" "$(cat "$OUT/g1.res") $(cat "$OUT/g2.res")"
grep -q "el total cambió" "$OUT/g2.err" && ok "(g) la nivelación vio las 30 hojas (el total cambió)" || fallo "(g) mensaje inesperado: $(cat "$OUT/g2.err")"
comprobar "(g) no se niveló nada" "0" "$(ops 12)"

# ---------------------------------------------------------------- (h) nivelar y corregir las hojas previas a la vez (nivelación primero)
# h1 nivela a V9 (faltan 4) y se pausa con el vehículo bloqueado; h2 (CON, otra caja libre) quiere corregir las previas de esa gestión: espera y, al terminar, ve la nivelación y se rechaza.
sesion h1 "$(rpc $AUX1 "public.nivelar_hojas('$(clave 13)', '$(vid 10)', $GA, 360)" 3)"
esperar_sleep "$(clave 13)"
sesion h2 "$(rpc $CON "public.guardar_hojas_previas('$(vid 10)', $GA, 30, false, null)" 0)"
esperar_bloqueo "guardar_hojas_previas" && ok "(h) la corrección espera a la nivelación" || fallo "(h) la corrección no esperó"
wait
comprobar "(h) la nivelación pasa y la corrección se rechaza" "ok fail" "$(cat "$OUT/h1.res") $(cat "$OUT/h2.res")"
grep -q "tiene una nivelación vigente de la gestión $GA" "$OUT/h2.err" && ok "(h) con el motivo claro" || fallo "(h) mensaje inesperado: $(cat "$OUT/h2.err")"
comprobar "(h) las hojas previas siguen en 44" "44" "$(q -c "select hojas from app.hoja_previa where org_id='$ORG' and vehiculo_id='$(vid 10)' and gestion = $GA")"
# ---------------------------------------------------------------- (j) dos cajas con el mismo vehículo que vuelve
GH=$(q -c "select gestion from app.semana_operativa('$ORG', '$HOY')")
q -c "insert into app.vehiculo (id, org_id, codigo, modalidad) values ('$(vid 11)', '$ORG', 'V11', 'hoja_ruta');
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values ('$ORG', '$(vid 11)', '8011FFF', current_date - 400);
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values ('$ORG', '$(vid 11)', '$T1', current_date - 400);
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo) values ('$ORG', '$(vid 11)', $GH - 2, 0, true, 'fixture'), ('$ORG', '$(vid 11)', $GH - 1, 0, false, 'fixture');" >/dev/null
q -c "begin; set local role authenticated; $(jwt $AUX1) select public.nivelar_hojas('$(clave 18)', '$(vid 11)', $GH - 1, 4680); commit;" >/dev/null
# Lo exigido más la semana actual. En la semana 1 no hay nada exigido y la carrera es por una sola hoja.
LISTA=$(q -c "select string_agg(quote_literal(lunes), ',' order by lunes) || ' ' || count(*) from (
  select app.lunes_de('$ORG', $GH, r.semana) as lunes from app.semanas_retorno('$ORG', '$(vid 11)', $GH, '$HOY') r
  union select lunes from app.semana_operativa('$ORG', '$HOY')) x")
N=${LISTA##* }; LISTA=${LISTA% *}
sesion j1 "$(rpc $AUX1 "public.cobrar_hojas('$(clave 19)', '$(vid 11)', array[$LISTA]::date[], null, $((90 * N)), $((N - 1)))" 3)"
esperar_sleep "$(clave 19)"
sesion j2 "$(rpc $AUX2 "public.cobrar_hojas('$(clave 20)', '$(vid 11)', array[$LISTA]::date[], null, $((90 * N)), $((N - 1)))" 0)"
esperar_bloqueo "$(clave 20)" && ok "(j) la segunda caja espera a la primera" || fallo "(j) la segunda caja no esperó"
wait
comprobar "(j) una cobra y la otra falla" "ok fail" "$(cat "$OUT/j1.res") $(cat "$OUT/j2.res")"
grep -qE 'la semana [0-9]+ de [0-9]{4} ya está pagada \((HR|NV) [0-9]+\)' "$OUT/j2.err" && ok "(j) con el motivo claro" || fallo "(j) mensaje inesperado: $(cat "$OUT/j2.err")"
# Las transcurridas van en un solo recibo sin hoja y la actual con la suya: 2 operaciones (1 si no hay nada transcurrido).
comprobar "(j) las semanas quedan pagadas una sola vez y nada del perdedor" "$((N > 1 ? 2 : 1))/$N/1/0" "$(ops 19)/$(q -c "select count(*) from app.semana_pagada where org_id='$ORG' and vehiculo_id='$(vid 11)'")/$(q -c "select count(*) from app.kardex_hoja where org_id='$ORG' and vehiculo_id='$(vid 11)' and anulada_por is null")/$(ops 20)"

# ---------------------------------------------------------------- (k) dos pagos anuales de la misma gestión a la vez
q -c "$(jwt $ADM) select public.guardar_concepto('FRANU','Frecuencia anual','ingreso_restringido','FR',null,false,true,false,'{ADM,CON,AUX}');
      $(jwt $CON) select public.guardar_tarifa('FRANU','2020-01-01',600); $(jwt $ADM)
      select public.guardar_regla('FRANU','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.fijar_uso_concepto('frecuencia_anual','FRANU');
      insert into app.vehiculo (id, org_id, codigo, modalidad) values ('$(vid 12)', '$ORG', 'V12', 'volqueta');
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values ('$ORG', '$(vid 12)', '8012FFF', current_date - 400);
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values ('$ORG', '$(vid 12)', '$T1', current_date - 400);
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo) values ('$ORG', '$(vid 12)', $GH - 2, 0, true, 'fixture'), ('$ORG', '$(vid 12)', $GH - 1, 0, false, 'fixture');" >/dev/null
sesion k1 "$(rpc $AUX1 "public.cobrar_frecuencia_anual('$(clave 21)', '$(vid 12)', $((GH - 1)), 600)" 3)"
esperar_sleep "$(clave 21)"
sesion k2 "$(rpc $AUX2 "public.cobrar_frecuencia_anual('$(clave 22)', '$(vid 12)', $((GH - 1)), 600)" 0)"
esperar_bloqueo "$(clave 22)" && ok "(k) la segunda caja espera a la primera" || fallo "(k) la segunda caja no esperó"
wait
comprobar "(k) una cobra y la otra falla" "ok fail" "$(cat "$OUT/k1.res") $(cat "$OUT/k2.res")"
grep -qE 'la frecuencia anual de la gestión [0-9]{4} ya está pagada \(FR [0-9]+\)' "$OUT/k2.err" && ok "(k) con el motivo claro" || fallo "(k) mensaje inesperado: $(cat "$OUT/k2.err")"
comprobar "(k) un solo pago vivo" "1/1/0" "$(ops 21)/$(q -c "select count(*) from app.kardex_cobro where org_id='$ORG' and vehiculo_id='$(vid 12)' and tipo='frecuencia_anual' and anulada_por is null")/$(ops 22)"

# ---------------------------------------------------------------- (m) condonar y cobrar la misma semana a la vez
# La semana que corre (o, en los días sin gestión, la última que empezó): es la única que se puede condonar y vender en cualquier fecha.
read -r GC NC LC <<<"$(q -F ' ' -c "select gestion, semana, app.lunes_de('$ORG', gestion, semana) from app.semanas_cobrables('$ORG', '$HOY')
  where lunes <= '$HOY'::date order by lunes desc limit 1")"
for n in 14 15; do
  q -c "insert into app.vehiculo (id, org_id, codigo, modalidad) values ('$(vid $n)', '$ORG', 'V$n', 'hoja_ruta');
        insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values ('$ORG', '$(vid $n)', '80${n}FFF', current_date - 400);
        insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values ('$ORG', '$(vid $n)', '$T1', current_date - 400);
        insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
          select '$ORG', '$(vid $n)', g, 0, true, 'fixture' from generate_series($GC - 3, $GC - 1) g;" >/dev/null
done
condonar() { echo "public.condonar_hoja('$(vid "$1")', $GC, $NC, true, 'concurrencia')"; }
condonadas() { q -c "select count(*) from app.semana_condonada where org_id='$ORG' and vehiculo_id='$(vid "$1")'"; }
# m1: la condonación llega primero (retiene el vehículo): la venta espera, la ve y se rechaza.
sesion m1 "$(rpc $CON "$(condonar 14)" 3)"
esperar_sleep "condonar_hoja"
sesion m2 "$(rpc $AUX1 "public.cobrar_hojas('$(clave 24)', '$(vid 14)', array['$LC']::date[], null, 90)" 0)"
esperar_bloqueo "$(clave 24)" && ok "(m1) la venta espera a la condonación" || fallo "(m1) la venta no esperó"
wait
comprobar "(m1) se condona y la venta se rechaza" "ok fail" "$(cat "$OUT/m1.res") $(cat "$OUT/m2.res")"
grep -q 'está condonada' "$OUT/m2.err" && ok "(m1) con el motivo claro" || fallo "(m1) mensaje inesperado: $(cat "$OUT/m2.err")"
comprobar "(m1) condonada y sin recibo" "1/0" "$(condonadas 14)/$(ops 24)"
# m2: la venta llega primero: la condonación espera y ve la semana pagada.
sesion m3 "$(rpc $AUX1 "public.cobrar_hojas('$(clave 25)', '$(vid 15)', array['$LC']::date[], null, 90)" 3)"
esperar_sleep "$(clave 25)"
sesion m4 "$(rpc $CON "$(condonar 15)" 0)"
esperar_bloqueo "condonar_hoja" && ok "(m2) la condonación espera a la venta" || fallo "(m2) la condonación no esperó"
wait
comprobar "(m2) se vende y la condonación se rechaza" "ok fail" "$(cat "$OUT/m3.res") $(cat "$OUT/m4.res")"
grep -qE 'está pagada \((HR|NV) [0-9]+\)' "$OUT/m4.err" && ok "(m2) con el motivo claro" || fallo "(m2) mensaje inesperado: $(cat "$OUT/m4.err")"
comprobar "(m2) pagada y sin condonación" "1/0" "$(ops 25)/$(condonadas 15)"

# ---------------------------------------------------------------- (n) bloquear y cobrar a la vez
for n in 16 17; do
  q -c "insert into app.vehiculo (id, org_id, codigo, modalidad) values ('$(vid $n)', '$ORG', 'V$n', 'hoja_ruta');
        insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values ('$ORG', '$(vid $n)', '80${n}FFF', current_date - 400);
        insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values ('$ORG', '$(vid $n)', '$T1', current_date - 400);
        insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
          select '$ORG', '$(vid $n)', g, 0, true, 'fixture' from generate_series($GC - 3, $GC - 1) g;" >/dev/null
done
bloquear() { echo "public.bloquear_socio('$T1', '$(vid "$1")', 'concurrencia')"; }
bloqueos() { q -c "select count(*) from app.bloqueo where org_id='$ORG' and vehiculo_id='$(vid "$1")' and anulado_at is null"; }
# n1: el bloqueo llega primero (retiene el vehículo): la venta espera, lo ve y se rechaza.
sesion n1 "$(rpc $CON "$(bloquear 16)" 3)"
esperar_sleep "bloquear_socio"
sesion n2 "$(rpc $AUX1 "public.cobrar_hojas('$(clave 26)', '$(vid 16)', array['$LC']::date[], null, 90)" 0)"
esperar_bloqueo "$(clave 26)" && ok "(n1) la venta espera al bloqueo" || fallo "(n1) la venta no esperó"
wait
comprobar "(n1) se bloquea y la venta se rechaza" "ok fail" "$(cat "$OUT/n1.res") $(cat "$OUT/n2.res")"
grep -q 'vehículo bloqueado (concurrencia)' "$OUT/n2.err" && ok "(n1) con el motivo claro" || fallo "(n1) mensaje inesperado: $(cat "$OUT/n2.err")"
comprobar "(n1) bloqueado y sin recibo" "1/0" "$(bloqueos 16)/$(ops 26)"
# n2: la venta llega primero: el bloqueo espera a que termine y queda puesto.
sesion n3 "$(rpc $AUX1 "public.cobrar_hojas('$(clave 27)', '$(vid 17)', array['$LC']::date[], null, 90)" 3)"
esperar_sleep "$(clave 27)"
sesion n4 "$(rpc $CON "$(bloquear 17)" 0)"
esperar_bloqueo "bloquear_socio" && ok "(n2) el bloqueo espera a la venta" || fallo "(n2) el bloqueo no esperó"
wait
comprobar "(n2) se vende y después queda bloqueado" "ok ok" "$(cat "$OUT/n3.res") $(cat "$OUT/n4.res")"
comprobar "(n2) pagada y bloqueado" "1/1" "$(ops 27)/$(bloqueos 17)"

# ---------------------------------------------------------------- (l) cambiar la modalidad mientras se vende el adelanto de una camioneta
# El adelanto depende del día (a fin de diciembre no hay): se fija el 1-jun del año siguiente.
HOY_DEF=$(q -c "select pg_get_functiondef('app.hoy(uuid)'::regprocedure)")
FUTURO="$((${HOY%%-*} + 1))-06-01"
q -c "create or replace function app.hoy(p_org uuid) returns date language sql stable set search_path = '' as \$\$ select date '$FUTURO' \$\$;
      insert into app.vehiculo (id, org_id, codigo, modalidad) values ('$(vid 13)', '$ORG', 'V13', 'camioneta');
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde) values ('$ORG', '$(vid 13)', '8013FFF', current_date - 400);
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde) values ('$ORG', '$(vid 13)', '$T1', current_date - 400);
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
        select '$ORG', '$(vid 13)', g, 0, true, 'fixture' from generate_series($GA, ${HOY%%-*}) g;" >/dev/null
# Al día hasta la semana anterior de la gestión que corre en esa fecha: sin eso el adelanto no sale.
GF=$(q -c "select app.gestion_en_curso('$ORG', '$FUTURO')")
q -c "insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
      select '$ORG', '$(vid 13)', $GF, count(*), false, 'fixture' from generate_series(1, 52) n where app.lunes_de('$ORG', $GF, n) < date_trunc('week', '$FUTURO'::date)
      on conflict (org_id, vehiculo_id, gestion) do update set hojas = excluded.hojas, exento = false;" >/dev/null
# Para llegar a la última hay que pagar la de ese día y todas las intermedias.
LEJOS=$(q -c "select string_agg(quote_literal(lunes), ',' order by lunes) || ' ' || count(*) from app.semanas_vendibles('$ORG', 'frecuencia_camioneta', '$FUTURO') where lunes >= date_trunc('week', '$FUTURO'::date)")
N=${LEJOS##* }; LEJOS=${LEJOS% *}
sesion l1 "$(rpc $AUX1 "public.cobrar_frecuencias('$(clave 23)', '$(vid 13)', array[$LEJOS]::date[], $((60 * N)))" 3)"
esperar_sleep "$(clave 23)"
sesion l2 "$(rpc $ADM "public.guardar_vehiculo('$(vid 13)', null, null, 'radio_movil')" 0)"
esperar_bloqueo "guardar_vehiculo" && ok "(l) el cambio de modalidad espera al cobro" || fallo "(l) el cambio no esperó"
wait
comprobar "(l) se cobra y el cambio se rechaza" "ok fail" "$(cat "$OUT/l1.res") $(cat "$OUT/l2.res")"
grep -q 'pagó por adelantado hasta la semana' "$OUT/l2.err" && ok "(l) con el motivo claro" || fallo "(l) mensaje inesperado: $(cat "$OUT/l2.err")"
comprobar "(l) sigue siendo camioneta" camioneta "$(q -c "select modalidad from app.vehiculo where id = '$(vid 13)'")"

comprobar "(final) todo contabilizado" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
comprobar "(final) caja = mayor" "$(q -c "select coalesce(sum(total), 0) from app.operacion where org_id='$ORG' and revierte_a is null")" \
  "$(q -c "select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id='$ORG' and c.codigo = '11'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: frecuencias, nivelación y hojas previas bajo concurrencia"
