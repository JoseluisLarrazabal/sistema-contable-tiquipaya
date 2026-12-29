#!/usr/bin/env bash
# BAN-01 / ARQ: cierre del día bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start). Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) dos cierres a la vez: uno pasa, el otro recibe «ya está cerrado», un solo pase; la misma clave dos veces devuelve lo mismo
#  (b) reapertura contra cierre, en los dos órdenes: gana el primero
#  (c) cierre mientras alguien edita la regla de traspaso (concepto bloqueado): pasan los dos, sin deadlock
#  (d) traspaso a mano en curso contra cierre: el cierre espera y pasan los dos
#  (e) cobro en curso contra precierre: el precierre espera y lo incluye en el saldo congelado
#  (f) precierre en curso contra cobro: el cobro espera y se rechaza
#  (g) cierre en curso contra traspaso a mano del día: espera y se rechaza
#  (h) alta de una cuenta de gasto con su uso, detenida a la mitad, contra precierre: el precierre espera y pasan los dos, sin deadlock
# Cierre por caja (parciales de la auxiliar):
#  (i) dos cierres parciales de cajas distintas a la vez: pasan los dos; el mismo parcial cerrado dos veces a la vez, uno solo
#  (j) cobro en curso contra precierre parcial: el precierre espera y lo incluye
#  (k) precierre parcial en curso contra cobros: el de su caja se rechaza y el de la caja general pasa
#  (l) precierre parcial y general a la vez, en los dos órdenes: pasan los dos y la caja queda solo en el parcial
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=ffffffff-0000-0000-0000-0000000000e1
ADM=ffffffff-0000-0000-0000-0000000000e2
CON=ffffffff-0000-0000-0000-0000000000e3
AUX=ffffffff-0000-0000-0000-0000000000e4
AU2=ffffffff-0000-0000-0000-0000000000e7
P0=ffffffff-0000-0000-0000-0000000000e5
T1=ffffffff-0000-0000-0000-0000000000e6
vid() { printf 'ffffffff-0000-0000-0000-%012d' $((200 + $1)); }
clave() { printf 'ffffffff-2222-0000-0000-%012d' "$1"; }
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  # Los candados de inmutabilidad se desactivan uno a uno, como en los demás scripts.
  q -c "begin;
    $(for t in arqueo arqueo_conteo asiento_linea asiento operacion_retencion operacion_linea operacion_detalle operacion cierre_caja precierre_fin precierre_saldo precierre; do echo "alter table app.$t disable trigger inmutable;"; done)
    alter table app.kardex_hoja disable trigger kardex_escritura;
    alter table app.vehiculo_placa disable trigger historia; alter table app.titularidad disable trigger historia;
    alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
    delete from app.cierre_caja where org_id = '$ORG'; delete from app.arqueo where org_id = '$ORG'; delete from app.arqueo_conteo where org_id = '$ORG';
    delete from app.precierre_fin where org_id = '$ORG'; delete from app.precierre_saldo where org_id = '$ORG'; delete from app.precierre where org_id = '$ORG';
    delete from app.caja_usuario where org_id = '$ORG';
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_detalle where org_id = '$ORG';
    delete from app.hoja_previa where org_id = '$ORG'; delete from app.kardex_hoja where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.titularidad where org_id = '$ORG'; delete from app.vehiculo_placa where org_id = '$ORG';
    delete from app.vehiculo where org_id = '$ORG'; delete from app.persona where org_id = '$ORG';
    $(for t in arqueo arqueo_conteo asiento_linea asiento operacion_retencion operacion_linea operacion_detalle operacion cierre_caja precierre_fin precierre_saldo precierre; do echo "alter table app.$t enable always trigger inmutable;"; done)
    alter table app.kardex_hoja enable always trigger kardex_escritura;
    alter table app.vehiculo_placa enable always trigger historia; alter table app.titularidad enable always trigger historia;
    alter table app.persona enable always trigger no_borrar; alter table app.vehiculo enable always trigger no_borrar;
    delete from app.regla_linea where org_id = '$ORG'; delete from app.regla_contable where org_id = '$ORG';
    alter table app.permiso_plan disable trigger no_borrar; delete from app.permiso_plan where org_id='$ORG'; alter table app.permiso_plan enable always trigger no_borrar;
    delete from app.cierre_config where org_id = '$ORG'; delete from app.gestion_hojas where org_id = '$ORG'; delete from app.tarifa where org_id = '$ORG'; delete from app.concepto where org_id = '$ORG';
    update app.caja set destino_id = null where org_id = '$ORG'; delete from app.caja where org_id = '$ORG';
    update app.plan_cuentas set vigente_desde = null, activado_por = null where org_id = '$ORG';
    delete from app.cuenta where org_id = '$ORG'; delete from app.plan_cuentas where org_id = '$ORG';
    delete from app.serie_anio where org_id = '$ORG'; delete from app.serie where org_id = '$ORG';
    delete from app.parametro_gestion where org_id = '$ORG'; delete from app.periodo where org_id = '$ORG';
    delete from app.gestion where org_id = '$ORG'; delete from app.usuario_rol where org_id = '$ORG';
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$CON','$AUX','$AU2'); commit;" >/dev/null 2>"$OUT/limpiar.err" || true
}
cleanup() { limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar

ok() { echo "OK: $1"; }
fallo() { echo "FALLO: $1"; FALLOS=$((FALLOS + 1)); }
comprobar() { if [ "$2" = "$3" ]; then ok "$1"; else fallo "$1 (esperado '$2', obtenido '$3')"; fi; }
sesion() {
  ( psql "$DB" -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -qAt -c "$2" >"$OUT/$1.out" 2>"$OUT/$1.err" && echo ok >"$OUT/$1.res" || echo fail >"$OUT/$1.res" ) &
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
  for _ in $(seq 1 50); do
    [ "$(q -c "select count(*) from pg_stat_activity where wait_event_type = 'Lock' and query like '%$1%'")" -gt 0 ] && return 0
    sleep 0.1
  done
  return 1
}
espera() { esperar_bloqueo "$1" && ok "$2" || fallo "$2"; }
par() { echo "$(cat "$OUT/$1.res") $(cat "$OUT/$2.res")"; }
dice() { grep -q "$2" "$OUT/$1.err" && ok "$3" || fallo "$3: $(cat "$OUT/$1.err")"; }
como() { echo "set local role authenticated; $(jwt "$1")"; }
# transacción con pausa: como <usuario> <consulta> <segundos>
tx() { echo "begin; $(como "$1") $2; select pg_sleep(${3:-0}); commit;"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','cie-adm@test.local'), ('$CON','cie-con@test.local'), ('$AUX','cie-aux@test.local'), ('$AU2','cie-aux2@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia cierre');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON'), ('$ORG','$AUX','AUX'), ('$ORG','$AU2','AUX');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false from (values
          ('1','Activo','deudora','activo',false), ('11','Caja ingresos','deudora','activo',true), ('12','Caja auxiliar 1','deudora','activo',true), ('13','Caja auxiliar 2','deudora','activo',true), ('15','Banco','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true),
          ('6','Gastos','deudora','gasto',false), ('61','Gastos','deudora','gasto',false), ('611','Gastos','deudora','gasto',false), ('61101','Gastos','deudora','gasto',false)) c (codigo, nombre, nat, clase, imp);
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$T1','$ORG','T1','Titular ficticio','natural');
      insert into app.vehiculo (id, org_id, codigo, modalidad) select ('ffffffff-0000-0000-0000-' || lpad((200 + n)::text, 12, '0'))::uuid, '$ORG', 'V' || n, 'hoja_ruta' from generate_series(1, 4) n;
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((200 + n)::text, 12, '0'))::uuid, '80' || n || 'EEE', current_date - 400 from generate_series(1, 4) n;
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((200 + n)::text, 12, '0'))::uuid, '$T1', current_date - 400 from generate_series(1, 4) n;
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
        select '$ORG', v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2200) g where v.org_id = '$ORG';
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.configurar_serie('HR','Hojas',0), public.configurar_serie('CB','Traspasos',0), public.configurar_serie('EG','Egresos',0);
      select public.guardar_caja('ING','Caja ingresos','ingresos','BOB','11');
      select public.guardar_cuenta_bancaria('BN1','Banco ficticio','Banco','1-2','BOB','15');
      select public.fijar_destino_cierre('ING','BN1');
      select public.guardar_caja('IA1','Caja auxiliar 1','ingresos','BOB','12');
      select public.guardar_caja('IA2','Caja auxiliar 2','ingresos','BOB','13');
      select public.fijar_destino_cierre('IA1','BN1'); select public.fijar_destino_cierre('IA2','BN1');
      select public.guardar_fecha_pase(false);
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,false,true);
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_concepto('TRASP','Traspaso','traspaso','CB',null,false,true);
      select public.guardar_regla('TRASP','salida',null,'2020-01-01','[{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"caja\":\"destino\",\"importe\":\"destino\"}]');
      select public.guardar_concepto('HOJA','Hoja','ingreso_restringido','HR',null,false,true,false,'{ADM,CON,AUX}');
      $(jwt $CON) select public.guardar_tarifa('HOJA','2020-01-01',90);
      $(jwt $ADM)
      select public.guardar_regla('HOJA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.fijar_uso_concepto('hoja','HOJA');" >/dev/null
CAJA=$(q -c "select id from app.caja where org_id='$ORG' and codigo = 'ING'")
HOY=$(q -c "select app.hoy('$ORG')")
SEM=$(q -c "select lunes from app.semanas_cobrables('$ORG', '$HOY') order by lunes desc limit 1")
dia() { q -c "select date '$HOY' - $1"; }
ingreso() { q -c "begin; $(jwt $ADM) select app.registrar_operacion(jsonb_build_object('idempotency_key','ing-$1','sentido','entrada','caja','ING','fecha','$3','lineas',jsonb_build_array(jsonb_build_object('concepto','LIBRE','importe',$2)))); commit;" >/dev/null; }
precierre() { echo "select public.precierre_dia('$1', '$2')"; }
prid() { q -c "select (app.precierre_vigente('$ORG')).id"; }
# Cuenta lo que dice el libro hasta el día del precierre (en piezas de Bs 1) y cierra el arqueo.
arquear() { q -c "begin; $(jwt $CON)
  select public.registrar_conteo('$1', '$CAJA', jsonb_build_object('1', (select sum(delta)::int from app.caja_movimiento where caja_id = '$CAJA' and fecha <= (app.precierre_vigente('$ORG')).fecha)), 'Recuento');
  select public.cerrar_arqueo((select id from app.arqueo_conteo where org_id='$ORG' and clave = '$1'), null); commit;" >/dev/null; }
pases() { q -c "select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', app.fecha_pase('$ORG', (app.precierre_vigente('$ORG')).fecha))), '{}') from app.cierre_cajas('$ORG', (app.precierre_vigente('$ORG')).fecha, (app.precierre_vigente('$ORG')).id) x where x.importe > 0"; }
# Deja un día listo para cerrar: ventas, precierre, conteo y arqueo. Imprime «precierre|pases».
listo() { ingreso "$1" 100 "$2"; q -c "begin; $(jwt $CON) $(precierre "pre-$1" "$2"); commit;" >/dev/null; arquear "cnt-$1"; echo "$(prid)|$(pases)"; }
cerrar() { echo "select public.cerrar_dia('$1', '$2', '$3')::text"; }
n_pases() { q -c "select count(*) from app.operacion where org_id='$ORG' and origen = 'cierre_pase' and fecha = app.fecha_pase('$ORG', date '$1')"; }

# ---------------------------------------------------------------- parciales de la auxiliar (antes de tocar los días de arriba)
caja_de() { q -c "select id from app.caja where org_id='$ORG' and codigo = '$1'"; }
IA1=$(caja_de IA1); IA2=$(caja_de IA2)
asignar() { q -c "begin; $(jwt $ADM) select public.asignar_caja('$AUX','ingresos','BOB',$1); select public.asignar_caja('$AU2','ingresos','BOB',$2); commit;" >/dev/null; }
asignar "'IA1'" "'IA2'"
ppid() { q -c "select p.id from app.precierre p where p.org_id='$ORG' and p.parcial and p.creado_por='$1' and not exists (select 1 from app.precierre_fin f where f.precierre_id = p.id)"; }
ppases() { q -c "select coalesce(jsonb_object_agg(x.caja_id, jsonb_build_object('importe', x.importe, 'destino', x.destino_id, 'fecha', app.fecha_pase_de('$ORG', p.id))), '{}')
  from app.precierre p cross join lateral app.cierre_cajas(p.org_id, p.fecha, p.id) x where p.id = '$1' and x.importe > 0"; }
# plisto <usuario> <clave> <caja> <día>: venta, precierre propio, conteo y arqueo. Imprime «precierre|pases».
plisto() {
  q -c "begin; $(jwt $ADM) select app.registrar_operacion(jsonb_build_object('idempotency_key','ing-$2','sentido','entrada','caja','$3','fecha','$4','lineas',jsonb_build_array(jsonb_build_object('concepto','LIBRE','importe',20)))); commit;" >/dev/null
  q -c "begin; $(jwt $1) $(precierre "pre-$2" "$4"); commit;" >/dev/null
  q -c "begin; $(jwt $1) select public.registrar_conteo('cnt-$2', (select id from app.caja where org_id='$ORG' and codigo='$3'), '{\"20\":1}', 'Recuento');
    select public.cerrar_arqueo((select id from app.arqueo_conteo where org_id='$ORG' and clave = 'cnt-$2'), null); commit;" >/dev/null
  echo "$(ppid $1)|$(ppases "$(ppid $1)")"
}
reabrir() { q -c "begin; $(jwt $1) select public.reabrir_dia('$2', '$3', 'prueba de concurrencia'); commit;" >/dev/null; }

# ---------------------------------------------------------------- (i) dos cierres parciales a la vez
D=$(dia 9)
IFS='|' read -r P1 PAS1 <<<"$(plisto $AUX i1 IA1 "$D")"; IFS='|' read -r P2 PAS2 <<<"$(plisto $AU2 i2 IA2 "$D")"
sesion i1 "$(tx $AUX "$(cerrar cie-i1 "$P1" "$PAS1")" 3)"
esperar_sleep "cie-i1"
sesion i2 "$(tx $AU2 "$(cerrar cie-i2 "$P2" "$PAS2")")"
sesion i3 "$(tx $CON "$(cerrar cie-i3 "$P1" "$PAS1")")"
espera "cie-i2" "(i) el segundo cierre parcial espera al primero"
wait
comprobar "(i) pasan los dos parciales; el mismo cerrado otra vez, no" "ok ok fail" "$(par i1 i2) $(cat "$OUT/i3.res")"
dice i3 'ya está cerrado' "(i) el repetido recibe «ya está cerrado»"
comprobar "(i) un pase por caja" 2 "$(n_pases "$D")"

# ---------------------------------------------------------------- (h) alta de un gasto con su uso contra precierre
# La compuerta detiene el alta al crear el concepto, con el candado del plan tomado; después su regla pide el del cierre.
D=$(dia 7); ingreso h 100 "$D"
q -c "select public.otorgar_permiso_plan('$ADM')" >/dev/null
sesion h0 "begin; lock table app.concepto in exclusive mode; select pg_sleep(4) /* compuerta-alta */; commit;"
esperar_sleep "compuerta-alta"
sesion h1 "$(tx $ADM "select public.agregar_cuenta_con_uso('$P0', '6110101', 'Gasto de prueba', 'deudora', 'gasto', false, 'BOB', null, '{\"tipo\":\"gasto\",\"fondo\":null}')::text")"
espera "agregar_cuenta_con_uso" "(h) el alta queda detenida a la mitad"
sesion h2 "$(tx $CON "$(precierre pre-h "$D")")"
espera "pre-h" "(h) el precierre espera al alta"
wait
comprobar "(h) pasan los dos" "ok ok" "$(par h1 h2)"
[ "$(par h1 h2)" = "ok ok" ] || cat "$OUT"/h[12].err
comprobar "(h) la cuenta quedó con su concepto" 1 "$(q -c "select count(*) from app.concepto where org_id='$ORG' and codigo = 'PC-6110101'")"
q -c "begin; $(jwt $ADM) select public.reabrir_dia('re-h', '$(prid)', 'prueba de concurrencia'); commit;" >/dev/null

# ---------------------------------------------------------------- (a) dos cierres a la vez
D=$(dia 6); IFS='|' read -r PRE PAS <<<"$(listo a "$D")"
sesion a1 "$(tx $CON "$(cerrar cie-a1 "$PRE" "$PAS")" 3)"
esperar_sleep "cie-a1"
sesion a2 "$(tx $ADM "$(cerrar cie-a2 "$PRE" "$PAS")")"
sesion a3 "$(tx $CON "$(cerrar cie-a1 "$PRE" "$PAS")")"
espera "cie-a2" "(a) el segundo cierre espera al primero"
wait
comprobar "(a) uno cierra y el otro no; la misma clave devuelve lo mismo" "ok fail ok" "$(par a1 a2) $(cat "$OUT/a3.res")"
dice a2 'ya está cerrado' "(a) la perdedora recibe «ya está cerrado»"
comprobar "(a) un solo pase" 1 "$(n_pases "$D")"

# ---------------------------------------------------------------- (b) reapertura contra cierre, en los dos órdenes
D=$(dia 5); IFS='|' read -r PRE PAS <<<"$(listo b "$D")"
sesion b1 "$(tx $ADM "select public.reabrir_dia('re-b1', '$PRE', 'prueba de concurrencia')::text" 3)"
esperar_sleep "re-b1"
sesion b2 "$(tx $CON "$(cerrar cie-b2 "$PRE" "$PAS")")"
espera "cie-b2" "(b) el cierre espera a la reapertura"
wait
comprobar "(b) la reapertura gana" "ok fail" "$(par b1 b2)"
dice b2 'se reabrió' "(b) el cierre dice que se reabrió"
comprobar "(b) sin pases" 0 "$(n_pases "$D")"
q -c "begin; $(jwt $CON) $(precierre pre-b2 "$D"); commit;" >/dev/null; arquear cnt-b2; PRE=$(prid); PAS=$(pases)
sesion b3 "$(tx $CON "$(cerrar cie-b3 "$PRE" "$PAS")" 3)"
esperar_sleep "cie-b3"
sesion b4 "$(tx $ADM "select public.reabrir_dia('re-b4', '$PRE', 'prueba de concurrencia')::text")"
espera "re-b4" "(b) la reapertura espera al cierre"
wait
comprobar "(b) el cierre gana" "ok fail" "$(par b3 b4)"
dice b4 'no se reabre' "(b) la reapertura dice que ya está cerrado"

# ---------------------------------------------------------------- (c) cierre mientras se edita la regla del traspaso
D=$(dia 4); IFS='|' read -r PRE PAS <<<"$(listo c "$D")"
sesion c1 "begin; select 1 from app.concepto where org_id = '$ORG' and codigo = 'TRASP' for update; select pg_sleep(3) /* edita-regla */; $(como $ADM)
  select public.guardar_regla('TRASP','salida',null,date '$HOY' + 30,'[{\"lado\":\"haber\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"debe\",\"caja\":\"destino\",\"importe\":\"destino\"}]'); commit;"
esperar_sleep "edita-regla"
sesion c2 "$(tx $CON "$(cerrar cie-c "$PRE" "$PAS")")"
espera "cie-c" "(c) el cierre espera al concepto"
wait
comprobar "(c) pasan los dos" "ok ok" "$(par c1 c2)"
[ "$(par c1 c2)" = "ok ok" ] || cat "$OUT"/c[12].err

# ---------------------------------------------------------------- (d) traspaso a mano en curso contra cierre
D=$(dia 1); IFS='|' read -r PRE PAS <<<"$(listo d "$D")"
ingreso hoy-d 50 "$HOY"
traspaso() { echo "select public.registrar_traspaso('$1', '{\"origen\":\"ING\",\"destino\":\"BN1\",\"importe\":10,\"referencia\":\"boleta\",\"glosa\":\"prueba\"}', true)::text"; }
sesion d1 "$(tx $CON "$(traspaso tr-d1)" 3)"
esperar_sleep "tr-d1"
sesion d2 "$(tx $CON "$(cerrar cie-d "$PRE" "$PAS")")"
espera "cie-d" "(d) el cierre espera al traspaso en curso"
wait
comprobar "(d) pasan los dos" "ok ok" "$(par d1 d2)"
comprobar "(d) el pase saca solo lo del día cerrado" 100.00 "$(q -c "select total from app.operacion where org_id='$ORG' and origen = 'cierre_pase' and fecha = '$HOY'")"
comprobar "(d) queda lo de hoy menos el traspaso" 40.00 "$(q -c "select app.caja_saldo('$ORG','$CAJA')")"

# ---------------------------------------------------------------- (j) cobro en curso contra precierre parcial
cobro() { echo "select public.cobrar_hojas('$(clave "$1")', '$(vid "$1")', array['$SEM']::date[], null, 90)::text"; }
sesion j1 "$(tx $AUX "$(cobro 3)" 3)"
esperar_sleep "$(clave 3)"
sesion j2 "$(tx $AUX "$(precierre pre-j "$HOY")")"
espera "pre-j" "(j) el precierre parcial espera al cobro en curso"
wait
comprobar "(j) pasan los dos" "ok ok" "$(par j1 j2)"
[ "$(par j1 j2)" = "ok ok" ] || cat "$OUT"/j[12].err
comprobar "(j) el saldo congelado incluye el cobro" 90.00 "$(q -c "select saldo from app.precierre_saldo where precierre_id = '$(ppid $AUX)' and caja_id = '$IA1'")"
reabrir $AUX re-j "$(ppid $AUX)"

# ---------------------------------------------------------------- (k) precierre parcial en curso contra cobros
sesion k1 "$(tx $AUX "$(precierre pre-k "$HOY")" 3)"
esperar_sleep "pre-k"
sesion k2 "$(tx $AUX "$(cobro 4)")"
# Sin COMMIT: solo importa que no lo frene el parcial, y así no cambia los saldos de (e).
sesion k3 "begin; $(jwt $CON) select app.registrar_operacion('{\"idempotency_key\":\"ing-k\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"fecha\":\"$HOY\",\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":5}]}'); rollback;"
espera "$(clave 4)" "(k) el cobro espera al precierre parcial en curso"
wait
comprobar "(k) su caja se rechaza y la general pasa" "ok fail ok" "$(par k1 k2) $(cat "$OUT/k3.res")"
[ "$(cat "$OUT/k3.res")" = ok ] || cat "$OUT/k3.err"
dice k2 'está en precierre' "(k) con el mensaje del precierre"
reabrir $AUX re-k "$(ppid $AUX)"

# ---------------------------------------------------------------- (l) parcial y general a la vez
en_general() { q -c "select count(*) from app.cierre_cajas('$ORG', '$HOY', (app.precierre_vigente('$ORG')).id) x where x.caja_id = '$IA1'"; }
sesion l1 "$(tx $CON "$(precierre pre-l1 "$HOY")" 3)"
esperar_sleep "pre-l1"
sesion l2 "$(tx $AUX "$(precierre pre-l2 "$HOY")")"
espera "pre-l2" "(l) el parcial espera al general en curso"
wait
comprobar "(l) general y después parcial: pasan los dos" "ok ok" "$(par l1 l2)"
[ "$(par l1 l2)" = "ok ok" ] || cat "$OUT"/l[12].err
comprobar "(l) la caja salió del general" 0 "$(en_general)"
reabrir $AUX re-l2 "$(ppid $AUX)"; reabrir $ADM re-l1 "$(prid)"
sesion l3 "$(tx $AUX "$(precierre pre-l3 "$HOY")" 3)"
esperar_sleep "pre-l3"
sesion l4 "$(tx $CON "$(precierre pre-l4 "$HOY")")"
espera "pre-l4" "(l) el general espera al parcial en curso"
wait
comprobar "(l) parcial y después general: pasan los dos" "ok ok" "$(par l3 l4)"
comprobar "(l) el general nace sin esa caja" 0 "$(en_general)"
reabrir $AUX re-l3 "$(ppid $AUX)"; reabrir $ADM re-l4 "$(prid)"
# Lo de abajo usa la caja general: la auxiliar pasa a tener esa.
q -c "begin; $(jwt $ADM) select public.cambiar_caja_asignada('$AUX','IA1','quitar'); select public.cambiar_caja_asignada('$AU2','IA2','quitar'); select public.asignar_caja('$AUX','ingresos','BOB','ING'); commit;" >/dev/null

# ---------------------------------------------------------------- (e) cobro en curso contra precierre
sesion e1 "$(tx $AUX "$(cobro 1)" 3)"
esperar_sleep "$(clave 1)"
sesion e2 "$(tx $CON "$(precierre pre-e "$HOY")")"
espera "pre-e" "(e) el precierre espera al cobro en curso"
wait
comprobar "(e) pasan los dos" "ok ok" "$(par e1 e2)"
comprobar "(e) el saldo congelado incluye el cobro (40 + 90)" 130.00 "$(q -c "select saldo from app.precierre_saldo where precierre_id = '$(prid)' and caja_id = '$CAJA'")"
q -c "begin; $(jwt $ADM) select public.reabrir_dia('re-e', '$(prid)', 'prueba de concurrencia'); commit;" >/dev/null

# ---------------------------------------------------------------- (f) precierre en curso contra cobro
sesion f1 "$(tx $CON "$(precierre pre-f "$HOY")" 3)"
esperar_sleep "pre-f"
sesion f2 "$(tx $AUX "$(cobro 2)")"
espera "$(clave 2)" "(f) el cobro espera al precierre en curso"
wait
comprobar "(f) el precierre pasa y el cobro se rechaza" "ok fail" "$(par f1 f2)"
dice f2 'está en precierre' "(f) con el mensaje del precierre"
comprobar "(f) el cobro no quedó" 0 "$(q -c "select count(*) from app.operacion where org_id='$ORG' and grupo_id = '$(clave 2)'")"

# ---------------------------------------------------------------- (g) cierre en curso contra traspaso a mano del día
arquear cnt-g
q -c "begin; $(jwt $CON) select public.registrar_conteo('cnt-g1', '$IA1', '{\"1\":90}', 'Recuento'); select public.cerrar_arqueo((select id from app.arqueo_conteo where org_id='$ORG' and clave = 'cnt-g1'), null); commit;" >/dev/null
PRE=$(prid); PAS=$(pases)
sesion g1 "$(tx $CON "$(cerrar cie-g "$PRE" "$PAS")" 3)"
esperar_sleep "cie-g"
sesion g2 "$(tx $CON "$(traspaso tr-g2)")"
espera "tr-g2" "(g) el traspaso espera al cierre"
wait
comprobar "(g) el cierre pasa y el traspaso se rechaza" "ok fail" "$(par g1 g2)"
dice g2 'ya está cerrado' "(g) con el mensaje del cierre"

# ---------------------------------------------------------------- final
grep -Eqi 'deadlock|40P01' "$OUT"/*.err && fallo "(final) hubo un interbloqueo: $(grep -Ei 'deadlock|40P01' "$OUT"/*.err)" || ok "(final) ningún interbloqueo (40P01)"
RES=$(q -c "select (select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = '$CAJA') || '/' ||
  (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = '$ORG' and c.codigo = '11')")
comprobar "(final) caja = mayor" "${RES%%/*}" "${RES##*/}"
for k in "IA1 12" "IA2 13"; do set -- $k
  comprobar "(final) caja $1 = mayor" "$(q -c "select coalesce(sum(delta), 0) from app.caja_movimiento where caja_id = '$(caja_de $1)'")" \
    "$(q -c "select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = '$ORG' and c.codigo = '$2'")"
done
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: cierre del día bajo concurrencia"
