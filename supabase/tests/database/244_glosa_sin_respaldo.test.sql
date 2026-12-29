-- «sin respaldo» escrito en el respaldo no se lee dos veces en la glosa.
begin;
select plan(6);

select is(app.respaldo_frase('Factura 123'), ', respaldo Factura 123', 'un respaldo normal');
select is(app.respaldo_frase('Sin  RESPALDO.'), ', sin respaldo', 'sin respaldo, con mayúsculas, espacios y punto');
select is(app.respaldo_frase('sin respaldo del banco'), ', respaldo sin respaldo del banco', 'con algo más, es un respaldo como cualquier otro');
select is(app.respaldo_frase(null) || app.respaldo_frase(''), '', 'sin nada escrito no se dice nada');
select is((select count(*)::int from pg_proc where oid in ('app.glosa_operacion(app.operacion)'::regprocedure,
  'public.reclasificar_obligacion(text,jsonb)'::regprocedure, 'public.ajustar_existencia(text,jsonb)'::regprocedure)
  and prosrc like '%app.respaldo_frase(v_resp%'), 3, 'las tres glosas pasan por la misma frase');
select ok(not has_function_privilege('authenticated', 'app.respaldo_frase(text)', 'execute'), 'no se llama desde fuera');

select * from finish();
rollback;
