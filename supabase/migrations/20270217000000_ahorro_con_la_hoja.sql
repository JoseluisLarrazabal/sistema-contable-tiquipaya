-- Contadora, puntos 2 y 3 (docs/plan-correcciones-contadora.md, parte 7): no hay ahorro por separado. El ahorro solo entra con la
-- venta de una hoja de ruta (app.cobrar), en su recibo aparte. Lo ya registrado se sigue viendo, anulando, pasando a otro socio y
-- devolviendo igual. No se toca ningún recibo ni se borra historia.

-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create function pg_temp.parche_ahorro(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_f);
  v_n int := (length(v_def) - length(replace(v_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche de % esperaba 1 coincidencia y halló %: %', p_f, v_n, p_viejo;
  end if;
  execute replace(v_def, p_viejo, p_nuevo);
end $$;

-- Siempre false. Solo las pruebas la reemplazan, dentro de su transacción, para crear los ahorros sueltos anteriores a esta regla.
create function app.admite_ahorro_suelto() returns boolean language sql stable set search_path = '' as $$ select false $$;
revoke execute on function app.admite_ahorro_suelto() from public;

-- registrar_ahorro es la única vía que creaba un ahorro sin hoja: registrar_ingreso, el banco, los egresos y las demás ya rechazan su
-- concepto, y el talonario de contingencia pasa por aquí. Va después de la clave: el reintento de uno ya registrado devuelve su recibo.
select pg_temp.parche_ahorro('public.registrar_ahorro(text,jsonb)', '  -- 1) plan (compartido) 2) periodo 3) caja (la bloquea registrar_operacion)', $p$  if not app.admite_ahorro_suelto() then
    raise exception 'El ahorro ya no se registra por separado: se cobra junto con la hoja de ruta, en Cobrar.' using errcode = 'P0001';
  end if;

  -- 1) plan (compartido) 2) periodo 3) caja (la bloquea registrar_operacion)$p$);

select pg_temp.parche_ahorro('app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text)',
  'cobra la hoja sin ahorro. Si corresponde, Contabilidad lo registra en Ahorros con un motivo.', 'cobra la hoja sin ahorro.');

-- Anular también va de la mano: un cobro no puede quedar sin ninguna hoja de ruta (ni sus semanas atrasadas) y con su ahorro vivo.
-- anular_recibos es la única vía que anula un recibo de hoja (las otras anulan aperturas, pases o el propio ahorro). Anular solo el
-- ahorro sigue valiendo. El ahorro pasado a otro socio ya no está en el grupo: se sigue por la clave de corregir_ahorro. Todos los
-- recibos de hoja de un cobro salen de la misma caja, que ya está bloqueada aquí: dos anulaciones a la vez se ponen en fila.
select pg_temp.parche_ahorro('public.anular_recibos(uuid[],text)', '  -- Los asientos al final, con todas las operaciones ya creadas.', $p$  declare
    v_a app.operacion;
    v_ref text;
  begin
    with recursive ah as (
      select o.id from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id and k.tipo = 'ahorro'
      where o.org_id = v_org and o.revierte_a is null and o.grupo_id in (
        -- cobros en los que se anuló una hoja y no queda ninguna viva
        select h.grupo_id from app.operacion h join app.caja c on c.org_id = h.org_id and c.id = h.caja_id and c.tipo <> 'ahorro'
        where h.org_id = v_org and h.id = any (v_ids) and h.grupo_id is not null
          and not exists (select 1 from app.operacion v join app.caja cv on cv.org_id = v.org_id and cv.id = v.caja_id and cv.tipo <> 'ahorro'
            where v.org_id = v_org and v.grupo_id = h.grupo_id and v.revierte_a is null
              and not exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = v.id)))
      union all
      select n.id from ah join app.operacion n on n.org_id = v_org and n.idempotency_key = 'ahorro-corrige:' || ah.id::text
    )
    select o.* into v_a from ah join app.operacion o on o.org_id = v_org and o.id = ah.id
    where not exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = o.id) order by o.seq limit 1;
    if found then
      v_ref := app.recibo_ref(v_a.serie, v_a.numero, v_a.fecha, v_hoy);
      if app.ahorro_saldo(v_org, v_a.persona_id, v_a.moneda) < v_a.total then
        raise exception 'El ahorro va con la hoja y el del recibo % ya se devolvió al socio: anula primero la devolución% y después la hoja junto con el ahorro.',
          v_ref, coalesce((select ' ' || app.recibo_ref(d.serie, d.numero, d.fecha, v_hoy) from app.operacion d
            join app.caja k on k.org_id = d.org_id and k.id = d.caja_id and k.tipo = 'ahorro'
            where d.org_id = v_org and d.persona_id = v_a.persona_id and d.moneda = v_a.moneda and d.sentido = 'salida' and d.revierte_a is null
              and not exists (select 1 from app.operacion x where x.org_id = v_org and x.revierte_a = d.id) order by d.seq desc limit 1), '')
          using errcode = 'P0001';
      end if;
      if v_a.grupo_id is null then
        raise exception 'El ahorro va con la hoja: el recibo % se pasó a otro socio. Anúlalo primero en «Consulta de ahorros» y después la hoja.', v_ref using errcode = 'P0001';
      end if;
      raise exception 'El ahorro va con la hoja: anula también el recibo %.', v_ref using errcode = 'P0001';
    end if;
  end;

  -- Los asientos al final, con todas las operaciones ya creadas.$p$);
