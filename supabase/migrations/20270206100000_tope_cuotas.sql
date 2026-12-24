-- CXC-06: un plan de pagos admite como máximo 10 cuotas (Anett, 24-dic-2026). Las deudas ya registradas con más cuotas no cambian.
do $$
declare
  v_def text := pg_get_functiondef('app.obl_cuotas(jsonb,jsonb,numeric)'::regprocedure);
begin
  if position('not between 1 and 120 then' in v_def) = 0 or position('una lista de 1 a 120' in v_def) = 0 then
    raise exception 'app.obl_cuotas cambió: revisar la migración del tope de cuotas';
  end if;
  execute replace(replace(v_def, 'not between 1 and 120 then', 'not between 1 and 10 then'), 'una lista de 1 a 120', 'una lista de 1 a 10');
end $$;
