-- AUX-08: un recibo por cobro y la hoja de ruta aparte (docs/plan-recibo-unico.md). Es un cambio de impresión: no toca operaciones, asientos ni series.

-- ---------------------------------------------------------------- interruptor «Imprimir la hoja de ruta»
-- Ajuste de la organización (app.org ya se audita): encendido; se apaga cuando QUIVO CONTROL reemplace la hoja.
alter table app.org add column imprimir_hoja_ruta boolean not null default true;

create view public.v_ajustes with (security_invoker = true) as select imprimir_hoja_ruta from app.org;
revoke all on public.v_ajustes from public, anon, authenticated;
grant select on public.v_ajustes to authenticated;

create function public.guardar_impresion_hoja(p_activa boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_activa is null then
    raise exception 'indica si se imprime la hoja de ruta' using errcode = 'P0001';
  end if;
  update app.org set imprimir_hoja_ruta = p_activa where id = v_org;
end $$;
revoke execute on function public.guardar_impresion_hoja(boolean) from public, anon;
grant execute on function public.guardar_impresion_hoja(boolean) to authenticated;

-- ---------------------------------------------------------------- qué se imprimió: el recibo o la hoja
-- Con un registro por cada cosa, imprimir el recibo no deja la hoja como ya impresa (ni al revés). Las filas anteriores quedan en null
-- (la tabla es inmutable): hasta hoy lo que se imprimía de una hoja era la hoja, y de lo demás el recibo.
-- Es hoja de ruta la que está en el kardex de hojas: la serie sola no alcanza, porque la nivelación también puede llevar la serie HR.
alter table app.impresion add column hoja boolean;

-- imprimir_recibos sigue igual en permisos y firma; cambia solo el registro y la marca de copia (según app.impresion_hoja, que pone
-- imprimir_hojas dentro de la misma transacción); todos los recibos traen la semana del cobro, para la cabecera del recibo único; y la
-- nivelación de una gestión de hojas (antes, recibo de ingreso) sale marcada como «nivelacion»: es una línea más del RECIBO-COBRO.
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del recibo único («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parchar('public.imprimir_recibos(uuid[])', 'v_org uuid := app.org_actual();',
  'v_org uuid := app.org_actual();
  v_hoja boolean := coalesce(current_setting(''app.impresion_hoja'', true), '''') = ''on'';');
select pg_temp.parchar('public.imprimir_recibos(uuid[])', 'where i.org_id = o.org_id and i.operacion_id = o.id)',
  'where i.org_id = o.org_id and i.operacion_id = o.id and coalesce(i.hoja, o.serie = ''HR''
    and exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)) = v_hoja)');
select pg_temp.parchar('public.imprimir_recibos(uuid[])', '|| case when fr.tipo is not null then',
  '|| jsonb_build_object(''semana_cobro'', so.semana, ''gestion_cobro'', so.gestion)
      || case when fr.tipo is not null then');
select pg_temp.parchar('public.imprimir_recibos(uuid[])',
  'insert into app.impresion (org_id, operacion_id) select v_org, x from unnest(v_ids) x;',
  'insert into app.impresion (org_id, operacion_id, hoja) select v_org, x, v_hoja from unnest(v_ids) x;');
select pg_temp.parchar('public.imprimir_recibos(uuid[])', ' and (c.tipo <> ''nivelacion'' or c.semana is not null)) fr on true', ') fr on true');
drop function pg_temp.parchar(regprocedure, text, text);

-- ultimos_cobros dice además si queda alguna hoja vigente que imprimir (columna nueva: hay que recrearla, y con ella sus permisos).
do $do$
declare
  v_def text := pg_get_functiondef('public.ultimos_cobros(int)'::regprocedure);
  v_par text[];
begin
  foreach v_par slice 1 in array array[
    ['anulado boolean, parcial boolean)', 'anulado boolean, parcial boolean, con_hoja boolean)'],
    ['g.n_anuladas > 0 and g.n_anuladas < g.n', 'g.n_anuladas > 0 and g.n_anuladas < g.n, g.con_hoja'],
    ['count(*) as n
', 'count(*) as n,
           bool_or(o.serie = ''HR'' and x.es_hoja and not x.anulada) as con_hoja
']] loop
    if (length(v_def) - length(replace(v_def, v_par[1], ''))) / length(v_par[1]) <> 1 then
      raise exception 'ultimos_cobros cambió: revisar la migración del recibo único («%»)', v_par[1];
    end if;
    v_def := replace(v_def, v_par[1], v_par[2]);
  end loop;
  drop function public.ultimos_cobros(int);
  execute v_def;
end $do$;
revoke execute on function public.ultimos_cobros(int) from public, anon;
grant execute on function public.ultimos_cobros(int) to authenticated;

-- La hoja de ruta se pide aparte (formulario preimpreso). De los recibos pedidos solo tienen hoja los vigentes que están en el kardex de
-- hojas: el cobro la da únicamente para la semana en curso o la siguiente (las pasadas van sin hoja). Roles, organización y copia los valida imprimir_recibos.
create function public.imprimir_hojas(p_operaciones uuid[]) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN');
  if not (select g.imprimir_hoja_ruta from app.org g where g.id = v_org) then
    raise exception 'La impresión de la hoja de ruta está apagada en Configuración.' using errcode = 'P0001';
  end if;
  select array_agg(o.id order by x.ord) into v_ids
  from unnest(p_operaciones) with ordinality x (id, ord)
  join app.operacion o on o.org_id = v_org and o.id = x.id
  where o.serie = 'HR' and o.revierte_a is null
    and exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
    and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id);
  if v_ids is null then
    raise exception 'Este cobro no tiene hoja de ruta para imprimir.' using errcode = 'P0001';
  end if;
  perform set_config('app.impresion_hoja', 'on', true);
  v_res := public.imprimir_recibos(v_ids);
  perform set_config('app.impresion_hoja', '', true);
  return v_res;
end $$;
revoke execute on function public.imprimir_hojas(uuid[]) from public, anon;
grant execute on function public.imprimir_hojas(uuid[]) to authenticated;
