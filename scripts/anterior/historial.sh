#!/usr/bin/env bash
# Carga el historial de consulta (movimientos.csv y asientos.csv de preparar.py) en app.anterior_movimiento y app.anterior_asiento.
# Uso: PGPASSWORD=... scripts/anterior/historial.sh CARPETA postgresql://usuario@host:puerto/postgres CODIGO_ORG [--aplicar]
# Reemplaza entero lo que hubiera en esas dos tablas; no toca ninguna otra. Sin --aplicar hace todo y lo revierte. Solo imprime totales.
# La clave va en PGPASSWORD y no en la URL: los argumentos de un comando los ve cualquier usuario de la máquina.
set -euo pipefail
[ $# -ge 3 ] || { sed -n 3p "$0" >&2; exit 2; }
CARPETA=$(realpath "$1"); DB="$2"; ORG="$3"; FIN=rollback
[ "${4:-}" = "--aplicar" ] && FIN=commit
case "$DB" in *:*:*@*) echo "la clave va en PGPASSWORD, no en la URL" >&2; exit 2 ;; esac
for f in movimientos.csv asientos.csv; do [ -s "$CARPETA/$f" ] || { echo "falta $f" >&2; exit 1; }; done
cd "$CARPETA" # \copy no admite variables en la ruta
psql "$DB" -X -q -v ON_ERROR_STOP=1 -v org="$ORG" -v fin="$FIN" -P footer=off <<'SQL'
\set VERBOSITY terse
\set SHOW_CONTEXT never
begin;
set local statement_timeout = 0;
create temp table org on commit drop as select id from app.org where id::text = :'org' or nombre = :'org';
do $$ begin if (select count(*) from org) <> 1 then raise exception 'organización no encontrada'; end if; end $$;
create temp table m (base smallint, tipo text, origen_id int, linea smallint, fecha date, gestion int, serie text, numero text, anulado boolean, nombre text,
  placa text, codigo text, concepto text, detalle text, cantidad numeric, importe numeric, medio text) on commit drop;
\copy m from 'movimientos.csv' with (format csv)
create temp table a (base smallint, origen_id int, fecha date, tipo text, numero text, glosa text, debe numeric, haber numeric, lineas jsonb) on commit drop;
\copy a from 'asientos.csv' with (format csv)
create function pg_temp.letras(t text) returns text language sql immutable as
  $$ select nullif(regexp_replace(translate(upper(regexp_replace(t, '\(.*?\)', '', 'g')), 'ÁÉÍÓÚÜ', 'AEIOUU'), '[^A-ZÑ]', '', 'g'), '') $$;
create function pg_temp.placa(t text) returns text language sql immutable as
  $$ select (regexp_match(regexp_replace(upper(regexp_replace(t, '\(.*?\)', '', 'g')), '[^0-9A-Z]', '', 'g'), '^\d{3,4}[A-Z]{3}$'))[1] $$;
-- Placa o nombre que apunten a más de uno no se enlazan: la línea se encuentra igual por su texto.
create temp table v on commit drop as select pg_temp.placa(p.placa) as k, (array_agg(distinct p.vehiculo_id))[1] as id from app.vehiculo_placa p, org
  where p.org_id = org.id and pg_temp.placa(p.placa) is not null group by 1 having count(distinct p.vehiculo_id) = 1;
create temp table n on commit drop as select pg_temp.letras(p.nombre) as k, (array_agg(p.id))[1] as id from app.persona p, org
  where p.org_id = org.id and pg_temp.letras(p.nombre) is not null group by 1 having count(*) = 1;
delete from app.anterior_movimiento where org_id = (select id from org);
delete from app.anterior_asiento where org_id = (select id from org);
insert into app.anterior_movimiento (org_id, base, tipo, origen_id, linea, fecha, gestion, serie, numero, anulado, nombre, placa, codigo, concepto, detalle,
  cantidad, importe, medio, persona_id, vehiculo_id)
select org.id, m.base, m.tipo, m.origen_id, m.linea, m.fecha, m.gestion, m.serie, m.numero, m.anulado, m.nombre, m.placa, m.codigo, m.concepto, m.detalle,
  m.cantidad, m.importe, m.medio, n.id, v.id
from org cross join m left join v on v.k = pg_temp.placa(m.placa) left join n on n.k = pg_temp.letras(m.nombre)
order by m.fecha, m.base, m.tipo, m.origen_id, m.linea;
insert into app.anterior_asiento (org_id, base, origen_id, fecha, tipo, numero, glosa, debe, haber, lineas) select org.id, a.* from org cross join a order by a.fecha;
select extract(year from fecha)::int as "año", tipo, count(*) filter (where not anulado) as filas, sum(importe) filter (where not anulado) as bs,
  count(*) filter (where anulado) as anuladas, count(vehiculo_id) as "con vehículo", count(persona_id) as "con persona"
from app.anterior_movimiento where org_id = (select id from org) group by 1, 2 order by 1, 2;
select extract(year from fecha)::int as "año", count(*) as asientos, count(*) filter (where debe <> haber) as descuadrados from app.anterior_asiento where org_id = (select id from org) group by 1 order by 1;
:fin;
SQL
[ "$FIN" = commit ] && psql "$DB" -X -q -c "vacuum analyze app.anterior_movimiento, app.anterior_asiento" && echo "Cargado." || echo "Revisado: no se escribió nada (repite con --aplicar)."
