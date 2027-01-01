#!/usr/bin/env bash
# ROL-02 y ARQ-01 a 05: anulación de recibos y arqueo bajo concurrencia real (sesiones psql en paralelo, COMMIT real, rol authenticated con JWT).
# Requiere la base local (pnpm db:start). Repetible: limpia sus datos al empezar y al terminar. Corre en CI (job db).
#  (a) un cobro mientras se guarda un conteo: el cobro espera, no entra en el esperado y cae en el corte siguiente, una sola vez
#  (b) un conteo mientras un cobro tiene la caja: el conteo espera y sí lo incluye
#  (c) dos anulaciones a la vez de los mismos recibos en orden inverso: una pasa, la otra recibe «ya está anulado», sin deadlock
#  (d) una anulación y un cobro a la vez, en los dos órdenes: pasan los dos, sin deadlock
#  (e) doble clic: la misma clave de conteo en paralelo crea un solo conteo
set -euo pipefail
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54522/postgres}"
ORG=ffffffff-0000-0000-0000-0000000000f1
ADM=ffffffff-0000-0000-0000-0000000000f2
CON=ffffffff-0000-0000-0000-0000000000f3
AUX=ffffffff-0000-0000-0000-0000000000f4
P0=ffffffff-0000-0000-0000-0000000000f5
T1=ffffffff-0000-0000-0000-0000000000f6
vid() { printf 'ffffffff-0000-0000-0000-%012d' $((100 + $1)); }
clave() { printf 'ffffffff-1111-0000-0000-%012d' "$1"; }
OUT=$(mktemp -d)
FALLOS=0
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
jwt() { echo "select set_config('request.jwt.claims','{\"sub\":\"$1\",\"role\":\"authenticated\"}',true);"; }
limpiar() {
  q -c "begin;
    alter table app.arqueo disable trigger inmutable; alter table app.arqueo_conteo disable trigger inmutable;
    alter table app.asiento_linea disable trigger inmutable; alter table app.asiento disable trigger inmutable;
    alter table app.operacion_retencion disable trigger inmutable; alter table app.operacion_linea disable trigger inmutable;
    alter table app.operacion disable trigger inmutable; alter table app.kardex_hoja disable trigger kardex_escritura;
    alter table app.vehiculo_placa disable trigger historia; alter table app.titularidad disable trigger historia;
    alter table app.persona disable trigger no_borrar; alter table app.vehiculo disable trigger no_borrar;
    delete from app.arqueo where org_id = '$ORG'; delete from app.arqueo_conteo where org_id = '$ORG';
    delete from app.asiento_linea where org_id = '$ORG'; delete from app.asiento where org_id = '$ORG';
    delete from app.operacion_motivo where org_id = '$ORG'; delete from app.operacion_retencion where org_id = '$ORG';
    delete from app.hoja_previa where org_id = '$ORG'; delete from app.kardex_hoja where org_id = '$ORG'; delete from app.operacion_linea where org_id = '$ORG'; delete from app.operacion where org_id = '$ORG';
    delete from app.titularidad where org_id = '$ORG'; delete from app.vehiculo_placa where org_id = '$ORG';
    delete from app.vehiculo where org_id = '$ORG'; delete from app.persona where org_id = '$ORG';
    alter table app.arqueo enable always trigger inmutable; alter table app.arqueo_conteo enable always trigger inmutable;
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
    delete from app.org where id = '$ORG'; delete from auth.users where id in ('$ADM','$CON','$AUX'); commit;" >/dev/null 2>&1 || true
}
# Estos conteos no hacen precierre: se apaga «sin precierre no hay arqueo» (lo prueba pgTAP 262) y se repone al salir.
EXIGIR=$(q -c "select pg_get_functiondef('app.exigir_precierre(uuid, uuid)'::regprocedure)")
cleanup() { q -c "$EXIGIR" >/dev/null; limpiar; rm -rf "$OUT"; }
trap cleanup EXIT
limpiar
q -c 'create or replace function app.exigir_precierre(p_precierre uuid, p_caja uuid) returns void language sql as $$ $$'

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
# cortes: 100 billetes de 100 = Bs 10.000 (el conteo solo necesita ser válido; lo que se mira es el esperado).
conteo() { echo "begin; set local role authenticated; $(jwt $CON) select public.registrar_conteo('$1', '$CAJA', '{\"100\": 1}'::jsonb, 'Recuento')::text; select pg_sleep(${2:-0}); commit;"; }
cobro() { echo "begin; set local role authenticated; $(jwt $AUX) select public.cobrar_hojas('$(clave "$1")', '$(vid "$2")', array['$3']::date[], null, 90)::text; select pg_sleep(${4:-0}); commit;"; }
anular() { echo "begin; set local role authenticated; $(jwt $CON) select public.anular_recibos(array[$1]::uuid[], 'prueba de concurrencia')::text; select pg_sleep(${2:-0}); commit;"; }
ingreso() { q -c "begin; $(jwt $ADM) select app.registrar_operacion('{\"idempotency_key\":\"ing-$1\",\"sentido\":\"entrada\",\"caja\":\"ING\",\"lineas\":[{\"concepto\":\"LIBRE\",\"importe\":$2}]}'::jsonb); commit;" | grep -E "^[0-9a-f]{8}-[0-9a-f-]{27}$" | tail -1; }
saldo() { q -c "select app.caja_saldo('$ORG', id) from app.caja where org_id='$ORG' and codigo = 'ING'"; }
n_anul() { q -c "select count(*) from app.operacion where org_id='$ORG' and revierte_a is not null"; }
op_de() { q -c "select id from app.operacion where org_id='$ORG' and idempotency_key = 'ing-$1'"; }

# ---------------------------------------------------------------- fixture
q -c "insert into auth.users (id, email) values ('$ADM','arq-adm@test.local'), ('$CON','arq-con@test.local'), ('$AUX','arq-aux@test.local');
      insert into app.org (id, nombre) values ('$ORG','Concurrencia arqueo');
      insert into app.usuario_rol (org_id, user_id, rol) values ('$ORG','$ADM','ADM'), ('$ORG','$CON','CON'), ('$ORG','$AUX','AUX');
      insert into app.plan_cuentas (id, org_id, codigo, nombre, vigente_desde, activado_por) values ('$P0','$ORG','p0','P0','2020-01-01','$ADM');
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar)
        select '$ORG', '$P0', c.codigo, c.nombre, c.nat::app.naturaleza_cuenta, c.clase::app.clase_cuenta, c.imp, false from (values
          ('1','Activo','deudora','activo',false), ('11','Caja ingresos','deudora','activo',true),
          ('4','Ingresos','acreedora','ingreso',false), ('41','Ingreso','acreedora','ingreso',true)) c (codigo, nombre, nat, clase, imp);
      insert into app.persona (id, org_id, codigo, nombre, tipo) values ('$T1','$ORG','T1','Titular uno','natural');
      insert into app.vehiculo (id, org_id, codigo, modalidad) select ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$ORG', 'V' || n, 'hoja_ruta' from generate_series(1, 6) n;
      insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '90' || n || 'FFF', current_date - 400 from generate_series(1, 6) n;
      insert into app.titularidad (org_id, vehiculo_id, persona_id, vigente_desde)
        select '$ORG', ('ffffffff-0000-0000-0000-' || lpad((100 + n)::text, 12, '0'))::uuid, '$T1', current_date - 400 from generate_series(1, 6) n;
      insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo) -- KAR-03: sin hojas previas no se vende la primera hoja
        select '$ORG', v.id, g, 0, true, 'fixture de prueba' from app.vehiculo v cross join generate_series(2020, 2200) g where v.org_id = '$ORG';
      $(jwt $ADM) select public.abrir_gestion(y) from generate_series(2020, extract(year from app.hoy('$ORG'))::int + 1) y;
      select public.configurar_serie('HR','Hojas',0);
      select public.guardar_caja('ING','Caja ingresos','ingresos','BOB','11');
      select public.guardar_concepto('LIBRE','Libre','ingreso_libre','HR',null,false,true);
      select public.guardar_regla('LIBRE','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.guardar_concepto('HOJA','Hoja','ingreso_restringido','HR',null,false,true,false,'{ADM,CON,AUX}');
      $(jwt $CON) select public.guardar_tarifa('HOJA','2020-01-01',90); -- solo CON
      $(jwt $ADM)
      select public.guardar_regla('HOJA','entrada',null,'2020-01-01','[{\"lado\":\"debe\",\"caja\":\"origen\",\"importe\":\"total\"},{\"lado\":\"haber\",\"cuenta\":\"41\",\"importe\":\"total\"}]');
      select public.fijar_uso_concepto('hoja','HOJA');" >/dev/null
CAJA=$(q -c "select id from app.caja where org_id='$ORG' and codigo = 'ING'")
HOY=$(q -c "select app.hoy('$ORG')")
# Semana cobrable más reciente de hoy, y la anterior (cada cobro usa un vehículo distinto, así que no chocan).
SEM=$(q -c "select lunes from app.semanas_cobrables('$ORG', '$HOY') order by lunes desc limit 1")
ingreso base 500 >/dev/null
comprobar "(fixture) la caja arranca con 500" "500.00" "$(saldo)"
usuarios_neto() { q -c "select coalesce(sum((u ->> 'neto')::numeric), 0) || '/' || coalesce(sum((u ->> 'operaciones')::int), 0)
  from app.arqueo_conteo c cross join lateral jsonb_array_elements(app.arqueo_usuarios(c.org_id, c.id)) u where c.org_id='$ORG' and c.clave = '$1'"; }

# ---------------------------------------------------------------- (a) un cobro mientras se guarda un conteo
sesion a1 "$(conteo cnt-a 3)"
esperar_sleep "cnt-a"
sesion a2 "$(cobro 1 1 "$SEM" 0)"
esperar_bloqueo "cobrar_hojas" && ok "(a) el cobro espera a la caja mientras se cuenta" || fallo "(a) el cobro no esperó"
wait
comprobar "(a) ambas terminan bien" "ok ok" "$(cat "$OUT/a1.res") $(cat "$OUT/a2.res")"
comprobar "(a) el conteo no incluye el cobro: esperado 500" "500.00" "$(q -c "select esperado from app.arqueo_conteo where org_id='$ORG' and clave = 'cnt-a'")"
comprobar "(a) el cobro quedó después del corte" "t" "$(q -c "select o.seq > c.hasta_seq from app.operacion o, app.arqueo_conteo c where o.org_id='$ORG' and o.grupo_id = '$(clave 1)' and c.clave = 'cnt-a'")"
q -c "begin; $(jwt $CON) select public.cerrar_arqueo((select id from app.arqueo_conteo where org_id='$ORG' and clave = 'cnt-a'), 'prueba de concurrencia'); commit;" >/dev/null
q -c "begin; $(jwt $CON) select public.registrar_conteo('cnt-a2', '$CAJA', '{\"100\": 1}'::jsonb, 'Recuento'); commit;" >/dev/null
comprobar "(a) el corte siguiente trae el cobro, una sola vez (neto 90, 1 operación)" "90.00/1" "$(usuarios_neto cnt-a2)"

# ---------------------------------------------------------------- (b) un conteo mientras un cobro tiene la caja
sesion b1 "$(cobro 2 2 "$SEM" 3)"
esperar_sleep "$(clave 2)"
sesion b2 "$(conteo cnt-b 0)"
esperar_bloqueo "registrar_conteo" && ok "(b) el conteo espera al cobro en curso" || fallo "(b) el conteo no esperó"
wait
comprobar "(b) ambas terminan bien" "ok ok" "$(cat "$OUT/b1.res") $(cat "$OUT/b2.res")"
comprobar "(b) el esperado incluye el cobro (saldo 680)" "680.00" "$(q -c "select esperado from app.arqueo_conteo where org_id='$ORG' and clave = 'cnt-b'")"
comprobar "(b) y el cobro cae dentro de su ventana" "t" "$(q -c "select o.seq <= c.hasta_seq from app.operacion o, app.arqueo_conteo c where o.org_id='$ORG' and o.grupo_id = '$(clave 2)' and c.clave = 'cnt-b'")"
q -c "begin; $(jwt $CON) select public.cerrar_arqueo((select id from app.arqueo_conteo where org_id='$ORG' and clave = 'cnt-b'), 'prueba de concurrencia'); commit;" >/dev/null

# ---------------------------------------------------------------- (c) dos anulaciones a la vez, en orden inverso
A=$(ingreso c1 10); B=$(ingreso c2 20)
sesion c1 "$(anular "'$A','$B'" 3)"
esperar_sleep "prueba de concurrencia"
sesion c2 "$(anular "'$B','$A'" 0)"
esperar_bloqueo "anular_recibos" && ok "(c) la segunda anulación espera a la primera" || fallo "(c) la segunda anulación no esperó"
wait
comprobar "(c) una pasa y la otra falla" "ok fail" "$(cat "$OUT/c1.res") $(cat "$OUT/c2.res")"
grep -q 'ya está anulado' "$OUT/c2.err" && ok "(c) la perdedora recibe «ya está anulado»" || fallo "(c) mensaje inesperado: $(cat "$OUT/c2.err")"
grep -qi 'deadlock' "$OUT/c1.err" "$OUT/c2.err" && fallo "(c) hubo deadlock" || ok "(c) sin deadlock"
comprobar "(c) dos anulaciones, no cuatro" "2" "$(n_anul)"

# ---------------------------------------------------------------- (d) una anulación y un cobro a la vez
D1=$(ingreso d1 15)
sesion d1 "$(anular "'$D1'" 3)"
esperar_sleep "prueba de concurrencia"
sesion d2 "$(cobro 3 3 "$SEM" 0)"
esperar_bloqueo "cobrar_hojas" && ok "(d) el cobro espera a la anulación" || fallo "(d) el cobro no esperó"
wait
comprobar "(d) pasan las dos" "ok ok" "$(cat "$OUT/d1.res") $(cat "$OUT/d2.res")"
D2=$(ingreso d2 25)
sesion d3 "$(cobro 4 4 "$SEM" 3)"
esperar_sleep "$(clave 4)"
sesion d4 "$(anular "'$D2'" 0)"
esperar_bloqueo "anular_recibos" && ok "(d) la anulación espera al cobro" || fallo "(d) la anulación no esperó"
wait
comprobar "(d) pasan las dos, en el otro orden" "ok ok" "$(cat "$OUT/d3.res") $(cat "$OUT/d4.res")"
grep -qi 'deadlock' "$OUT"/d*.err && fallo "(d) hubo deadlock" || ok "(d) sin deadlock"

# ---------------------------------------------------------------- (e) doble clic en el conteo
sesion e1 "$(conteo cnt-e 3)"
esperar_sleep "cnt-e"
sesion e2 "$(conteo cnt-e 0)"
esperar_bloqueo "cnt-e" && ok "(e) el segundo clic espera al primero" || fallo "(e) el segundo clic no esperó"
wait
comprobar "(e) ambas terminan bien" "ok ok" "$(cat "$OUT/e1.res") $(cat "$OUT/e2.res")"
comprobar "(e) devuelven el mismo conteo" "$(grep '^{' "$OUT/e1.out")" "$(grep '^{' "$OUT/e2.out")"
comprobar "(e) un solo conteo con esa clave" 1 "$(q -c "select count(*) from app.arqueo_conteo where org_id='$ORG' and clave = 'cnt-e'")"

# ---------------------------------------------------------------- final
cuadre() { q -c "select s.ops || '/' || s.mayor from app.caja k cross join lateral (select
    (select coalesce(sum((case o.sentido when 'entrada' then o.total else -o.total end) * (case when o.revierte_a is null then 1 else -1 end)), 0)
       from app.operacion o where o.org_id = k.org_id and o.caja_id = k.id and exists (select 1 from app.asiento a where a.org_id = o.org_id and a.operacion_id = o.id)) as ops,
    (select coalesce(sum(l.debe - l.haber), 0) from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id where l.org_id = k.org_id and c.codigo = k.cuenta_codigo) as mayor) s
  where k.org_id = '$ORG'"; }
RES=$(cuadre)
comprobar "(final) caja = mayor" "${RES%%/*}" "${RES##*/}"
comprobar "(final) sin operaciones pendientes de asiento" 0 "$(q -c "select count(*) from app.operacion_pendiente where org_id='$ORG'")"
comprobar "(final) los seq de la caja son únicos" 0 "$(q -c "select count(*) - count(distinct seq) from app.operacion where org_id='$ORG'")"

if [ "$FALLOS" -gt 0 ]; then echo "FALLARON $FALLOS comprobaciones"; exit 1; fi
echo "OK: arqueo y anulación bajo concurrencia"
