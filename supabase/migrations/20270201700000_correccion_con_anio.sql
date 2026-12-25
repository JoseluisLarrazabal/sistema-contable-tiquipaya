-- Los impresos llevan el número con su año («HR-2027-000123»), igual que el Libro Diario. Al indicar el recibo correcto se admite así o sin el año.
create function pg_temp.parchar(p_f regprocedure, p_antes text, p_despues text, p_veces int) returns void language plpgsql as $$
declare v text := pg_get_functiondef(p_f); n int := (length(v) - length(replace(v, p_antes, ''))) / length(p_antes);
begin
  if n <> p_veces then raise exception '%: se esperaban % coincidencias y hay %', p_f, p_veces, n; end if;
  execute replace(v, p_antes, p_despues);
end $$;

select pg_temp.parchar('public.vincular_correccion(uuid, text)', $a$'^([A-Z]{2,6})[ -]*([0-9]{1,12})$'$a$, $b$'^([A-Z]{2,6})[ -]*(?:(2[0-9]{3})-)?([0-9]{1,12})$'$b$, 1);
select pg_temp.parchar('public.vincular_correccion(uuid, text)', 'como sale impreso: HR 000123.', 'como sale impreso: HR-2027-000123.', 1);
select pg_temp.parchar('public.vincular_correccion(uuid, text)', '-- La numeración empieza de nuevo cada año: vale el más reciente con ese número.', '-- La numeración empieza de nuevo cada año: sin el año vale el más reciente con ese número.', 1);
select pg_temp.parchar('public.vincular_correccion(uuid, text)', 'o.numero = v_partes[2]::bigint order by', 'o.numero = v_partes[3]::bigint
    and (v_partes[2] is null or extract(year from o.fecha) = v_partes[2]::int) order by', 1);
select pg_temp.parchar('public.vincular_correccion(uuid, text)', $a$'No hay un recibo %.', app.recibo_texto(v_partes[1], v_partes[2]::bigint)$a$,
  $b$'No hay un recibo %.', concat_ws('-', v_partes[1], v_partes[2], lpad(v_partes[3], greatest(6, length(v_partes[3])), '0'))$b$, 1);

drop function pg_temp.parchar(regprocedure, text, text, int);
