-- CEO, 31-dic: los bancos entran en «Ingresos y egresos», con su saldo, lo que entró y lo que salió. Se piden con un tipo nuevo, así la web
-- publicada (que pide «ingresos») y el arqueo siguen igual. El banco de ahorro no entra: es dinero de los socios.
do $do$
declare
  v text := pg_get_functiondef('public.reporte_caja(text,date,date)'::regprocedure);
  r record;
begin
  for r in select * from (values
    ('p_tipo not in (''ingresos'', ''ahorro'')', 'p_tipo not in (''ingresos'', ''ingresos_bancos'', ''ahorro'')'),
    ('where c.org_id = v_org and c.tipo = p_tipo),', 'where c.org_id = v_org and (c.tipo = replace(p_tipo, ''_bancos'', '''')
      or p_tipo = ''ingresos_bancos'' and c.tipo = ''banco'' and c.uso = ''general'')),'),
    ('''tipo'', p_tipo,', '''tipo'', replace(p_tipo, ''_bancos'', ''''),'),
    ('''nombre'', k.nombre, ''moneda'', k.moneda,', '''nombre'', k.nombre, ''moneda'', k.moneda, ''banco'', k.tipo = ''banco'','),
    ('order by k.moneda, k.codigo)', 'order by k.tipo = ''banco'', k.moneda, k.codigo)'),
    -- Cambiar de moneda (dólares de la caja al banco en bolivianos) también es traspaso: cada lado en la suya, no es ingreso ni gasto.
    ('z.moneda = k.moneda and z.id', 'z.id')
  ) as t(antes, despues) loop
    if position(r.antes in v) = 0 then
      raise exception 'reporte_caja cambió: revisar «%»', r.antes;
    end if;
    v := replace(v, r.antes, r.despues);
  end loop;
  execute v;
end $do$;
