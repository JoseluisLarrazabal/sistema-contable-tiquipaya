-- Punto 16 del 31-dic: la frecuencia (radiomóvil y camioneta) se puede pagar por adelantado toda la gestión en curso. Reemplaza el tope del
-- 23-dic (camioneta hasta el fin del mes siguiente; radiomóvil sin adelanto). No cruza de gestión, y se sigue pagando en orden.
create or replace function app.semanas_vendibles(p_org uuid, p_cobra text, p_hoy date)
returns table (lunes date, gestion int, semana int, actual boolean, adelantada boolean)
language sql stable set search_path = ''
as $$
  with c as materialized (select * from app.semanas_cobrables(p_org, p_hoy))
  select x.lunes, x.gestion, x.semana, x.actual,
         coalesce(p_cobra in ('frecuencia_semanal', 'frecuencia_camioneta') and x.lunes > p_hoy - (extract(isodow from p_hoy)::int - 1), false)
  from (
    select c.lunes, c.gestion, c.semana, c.actual from c
    union all
    select l.lunes, a.gestion, n.n, false
    from c a
    cross join generate_series(1, 52) n (n)
    cross join lateral (select app.lunes_de(p_org, a.gestion, n.n) as lunes) l
    where a.actual and p_cobra in ('frecuencia_semanal', 'frecuencia_camioneta') and l.lunes > (select max(c.lunes) from c)
      -- una gestión que termina en enero (calendario puesto a mano) se corta en el 1-ene
      and l.lunes < make_date(a.gestion + 1, 1, 1)) x
$$;

do $$
declare
  v_def text := pg_get_functiondef('app.cobrar'::regproc);
  v_antes text := 'case when v_mod = ''frecuencia_camioneta'' then ''el final del mes siguiente, sin pasar de año''';
begin
  if (length(v_def) - length(replace(v_def, v_antes, ''))) / length(v_antes) <> 1 then
    raise exception 'app.cobrar cambió: revisar la migración de la frecuencia por adelantado';
  end if;
  execute replace(v_def, v_antes, 'case when v_mod in (''frecuencia_semanal'', ''frecuencia_camioneta'') then ''el final de la gestión en curso''');
end $$;
