-- Los dólares se arquean solo en la caja en dólares, que pasa a llamarse «Caja general M/E»
-- (Anett en el PR #165, 28-dic-2026; aprobado por el CTO el mismo día). Ver docs/fuentes/arqueo-dolares-2026-12-28.md.
-- Las columnas en dólares de app.arqueo_conteo se quedan: un conteo guardado antes se sigue viendo.
create or replace function app.arqueo_con_dolares(p_caja app.caja) returns boolean language sql immutable set search_path = ''
as $$ select false $$;

do $$
begin
  perform app.fijar_contexto_auditoria('La caja en dólares se llama «Caja general M/E», 28-dic-2026');
  update app.cuenta set nombre = 'Caja general M/E' where codigo = '1110106' and nombre = 'Caja moneda extranjera M/E';
  update app.caja set nombre = 'Caja general M/E' where cuenta_codigo = '1110106' and nombre = 'Caja moneda extranjera M/E';
end $$;
