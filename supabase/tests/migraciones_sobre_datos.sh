#!/usr/bin/env bash
# Las migraciones del 30-dic (20270304*) se aplican sobre una base que YA tiene cobros, ahorros, una devolución y condonaciones, sin tocarlos.
# BORRA la base local y la deja migrada con esos datos de demostración. Requiere el stack local arriba (pnpm db:start) y psql.
# shortcut: usa semanas de la gestión 2027; con la demo de otra gestión hay que cambiarlas.
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="postgresql://postgres:postgres@127.0.0.1:54522/postgres" # solo la base local
q() { psql "$DB" -v ON_ERROR_STOP=1 -qAt "$@"; }
# $1: letra del usuario de la demo (c1 = Contabilidad). $2: SQL que corre con su sesión, en una transacción.
como() { q -c "begin; select set_config('request.jwt.claims','{\"sub\":\"00000000-0000-4000-8000-0000000000$1\",\"role\":\"authenticated\"}',true); set local role authenticated; $2; commit;" >/dev/null; }
falla() { echo "FALLA: $1" >&2; exit 1; }

pnpm exec supabase db reset --version 20270303000000 >/dev/null 2>&1 || falla "no se pudo dejar la base en 20270303"
[ "$(q -c "select to_regclass('app.ahorro_nivelado') is null")" = t ] || falla "la base ya tenía las migraciones nuevas"
pnpm -s db:demo >/dev/null 2>&1 || falla "no se cargó la demostración"

veh() { q -c "select id from app.vehiculo where codigo = '$1'"; }
titular() { q -c "select persona_id from app.titularidad where vehiculo_id = '$(veh "$1")' and vigente_hasta is null"; }
# Un vehículo de hoja sin la semana 1 pagada: ahí se condona (una vigente y otra ya quitada).
libre=$(q -c "select v.id from app.vehiculo v where app.cobra_modalidad(v.modalidad) = 'hoja' and v.baja_fecha is null
  and not exists (select 1 from app.semana_pagada p where p.vehiculo_id = v.id and p.gestion = 2027 and p.semana = 1) order by v.codigo limit 1")
[ -n "$libre" ] || falla "no hay un vehículo sin la semana 1"
como c1 "select public.condonar_hoja('$libre', 2027, 1, true, 'prueba de migración')"
como c1 "select public.condonar_hoja('$libre', 2027, 1, false, 'prueba de migración')"
como c1 "select public.condonar_hoja('$libre', 2027, 1, true, 'prueba de migración, vigente')"
con_ahorro=$(q -c "select vehiculo_id from app.operacion where serie = 'AH' and sentido = 'entrada' and revierte_a is null and vehiculo_id is not null order by seq limit 1")
persona=$(q -c "select persona_id from app.operacion where serie = 'AH' and sentido = 'entrada' and revierte_a is null and vehiculo_id = '$con_ahorro' order by seq limit 1")
como c1 "select public.registrar_devolucion_ahorro('mig-devuelve', jsonb_build_object('persona_id', '$persona', 'vehiculo_id', '$con_ahorro', 'importe', 5, 'moneda', 'BOB', 'tipo', 'ordinaria'))"

foto() {
  for t in operacion operacion_linea asiento asiento_linea caja_movimiento kardex_hoja hoja_condonada obligacion serie ahorro_habitual; do
    echo "$t $(q -c "select count(*) || ' ' || coalesce(md5(string_agg(x::text, '|' order by x::text)), '-') from app.$t x")"
  done
}
antes=$(foto)
for minimo in "operacion " "kardex_hoja " "hoja_condonada " "caja_movimiento "; do
  grep -q "^${minimo}[1-9]" <<<"$antes" || falla "sin datos en ${minimo}antes de migrar"
done

pnpm exec supabase migration up --local >/dev/null 2>&1 || falla "las migraciones no se aplican sobre los datos"
[ "$(q -c "select count(*) from supabase_migrations.schema_migrations where version like '20270304%'")" = 6 ] || falla "no quedaron las seis"
[ "$(foto)" = "$antes" ] || { diff <(echo "$antes") <(foto) >&2 || true; falla "una migración cambió datos registrados"; }

# Sobre esos datos: el kardex de ahorros cuadra con «Consulta», la firma de cobro que usa la web publicada sigue, y lo nuevo funciona.
como c1 "do \$\$ begin
  if (select count(*) from public.ahorro_por_vehiculo() where saldo > 0) = 0 then raise exception 'sin saldos que comparar'; end if;
  if exists (
    (select x ->> 'persona_id', x ->> 'vehiculo_id', (x ->> 'saldo')::numeric from jsonb_array_elements(public.kardex_ahorros('2027-01-01', greatest(current_date, date '2027-01-01'), 'por_devolver') -> 'filas') x)
    except (select persona_id::text, vehiculo_id::text, saldo from public.ahorro_por_vehiculo() where saldo > 0))
  then raise exception 'el kardex de ahorros no cuadra con Consulta'; end if;
end \$\$"
como c1 "select public.cobrar_hojas('d0000000-0000-4000-8000-0000000000f9', '$libre', array[date '2027-01-04'], null, 90)" || falla "el cobro de la web publicada no pasa"
como c1 "select public.condonar_hoja('$libre', 2027, 52, true, 'por venir, después de migrar')"
echo "OK: las seis migraciones se aplican sobre cobros, ahorros, devolución y condonaciones sin cambiarlos"
