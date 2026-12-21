-- Filas y huella del contenido de cada tabla de app, más auth.users y auth.identities. Salida: tabla|filas|md5. Lo usan el restaurador y la prueba.
select t.s || '.' || t.n as tabla,
  (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', t.s, t.n), false, true, '')))[1]::text as filas,
  (xpath('/row/h/text()', query_to_xml(format('select coalesce(md5(string_agg(x::text, %L order by x::text)), %L) as h from %I.%I x', '|', '-', t.s, t.n), false, true, '')))[1]::text as md5
from (select schemaname as s, tablename as n from pg_tables
      where schemaname = 'app' or (schemaname = 'auth' and tablename in ('users', 'identities'))) t
order by 1;
