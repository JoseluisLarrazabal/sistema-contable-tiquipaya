-- Recibo del cobro y ahorro nivelado (CTO, 30-dic).
-- 1) La hoja de ruta ya lleva su precio en el formulario: no se repite en el rollo (recibos_de_grupo y ultimos_cobros).
-- 2) Al nivelar semanas se puede nivelar también su ahorro: es un segundo depósito del mismo cobro, con sus semanas anotadas.
-- La web publicada no manda lo nuevo y sigue igual. Ningún recibo ni asiento registrado cambia.

-- Cuál de los ahorros de un cobro es el nivelado, y de qué semanas. Se escribe una vez, al cobrar. Sin fila: ahorro de siempre.
create table app.ahorro_nivelado (
  org_id uuid not null references app.org (id),
  operacion_id uuid primary key,
  semanas jsonb not null,
  foreign key (org_id, operacion_id) references app.operacion (org_id, id)
);
alter table app.ahorro_nivelado enable row level security;
revoke all on app.ahorro_nivelado from public, anon, authenticated;
create trigger inmutable before delete or update on app.ahorro_nivelado for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.ahorro_nivelado for each statement execute function app.libro_inmutable();
alter table app.ahorro_nivelado enable always trigger inmutable;
alter table app.ahorro_nivelado enable always trigger inmutable_truncar;

-- Reemplaza en la definición vigente. Cada texto debe estar las veces indicadas: si no, la función cambió y hay que revisar.
create or replace function pg_temp.parche(p_def text, p_antes text, p_despues text, p_veces int default 1) returns text language plpgsql as $$
begin
  if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception 'la función cambió: revisar la migración del ahorro nivelado («%»)', p_antes;
  end if;
  return replace(p_def, p_antes, p_despues);
end $$;

-- app.cobrar gana un parámetro: hay que recrearla (dos firmas a la vez serían ambiguas).
do $do$
declare
  d text := pg_get_functiondef('app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text)'::regprocedure);
  -- Hay ahorro, del que sea.
  hay constant text := 'coalesce(p_ahorro, p_ahorro_nivelado) is not null';
begin
  d := pg_temp.parche(d, 'p_caja_ahorro text DEFAULT NULL::text)', 'p_caja_ahorro text DEFAULT NULL::text, p_ahorro_nivelado numeric DEFAULT NULL::numeric)');
  d := pg_temp.parche(d, $a$  if p_precio is not null then
    if v_rol = 'VEN' then$a$, $d$  if p_ahorro_nivelado is not null and (p_uso <> 'hoja' or p_ahorro_nivelado <= 0 or p_ahorro_nivelado <> round(p_ahorro_nivelado, 2) or p_ahorro_nivelado > 9999999999999999.99) then
    raise exception 'el ahorro nivelado debe ser mayor que cero, con hasta 2 decimales' using errcode = 'P0001';
  end if;

  if p_precio is not null then
    if v_rol = 'VEN' then$d$);
  d := pg_temp.parche(d, 'if p_total_esperado - coalesce(p_ahorro, 0) > 999999.99 then',
    'if p_total_esperado - coalesce(p_ahorro, 0) - coalesce(p_ahorro_nivelado, 0) > 999999.99 then');
  -- Repetir la clave: cada ahorro con su importe, el de siempre y el nivelado.
  d := pg_temp.parche(d, $a$             and not exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id)) is distinct from p_ahorro$a$,
    $d$             and not exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id)
             and not exists (select 1 from app.ahorro_nivelado n where n.operacion_id = o.id)) is distinct from p_ahorro
       or (select sum(o.total) from app.ahorro_nivelado n join app.operacion o on o.id = n.operacion_id
           where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null) is distinct from p_ahorro_nivelado$d$);
  d := pg_temp.parche(d, 'if p_ahorro is not null and v_hoy > app.ahorro_cierre(v_org, v_hoy) then', 'if ' || hay || ' and v_hoy > app.ahorro_cierre(v_org, v_hoy) then');
  d := pg_temp.parche(d, $a$        case when v_np > coalesce(p_atrasadas, 0) and p_atrasadas >= 0
             then format('la semana %s de %s ya transcurrió y no lleva hoja; ', v_ss[p_atrasadas + 1], v_gs[p_atrasadas + 1])
             else 'las semanas sin hoja ya no son las que viste; ' end using errcode = 'P0001';
    end if;$a$, $d$        case when v_np > coalesce(p_atrasadas, 0) and p_atrasadas >= 0
             then format('la semana %s de %s ya transcurrió y no lleva hoja; ', v_ss[p_atrasadas + 1], v_gs[p_atrasadas + 1])
             else 'las semanas sin hoja ya no son las que viste; ' end using errcode = 'P0001';
    end if;
    if p_ahorro_nivelado is not null and v_np = 0 then
      raise exception 'el ahorro nivelado va con semanas atrasadas: este cobro no tiene ninguna' using errcode = 'P0001';
    end if;$d$);
  d := pg_temp.parche(d, $a$  if p_ahorro is not null then
    select * into v_ca $a$, $d$  if coalesce(p_ahorro, p_ahorro_nivelado) is not null then
    select * into v_ca $d$);
  d := pg_temp.parche(d, $a$(p_ahorro is not null and k.uso = 'ahorro')$a$, '(' || hay || $d$ and k.uso = 'ahorro')$d$);
  d := pg_temp.parche(d, $a$  if p_ahorro is not null then
    select * into v_aho $a$, $d$  if coalesce(p_ahorro, p_ahorro_nivelado) is not null then
    select * into v_aho $d$);
  d := pg_temp.parche(d, $a$  if p_ahorro is not null then
    if not v_aho.activo then$a$, $d$  if coalesce(p_ahorro, p_ahorro_nivelado) is not null then
    if not v_aho.activo then$d$);
  d := pg_temp.parche(d, $a$             + coalesce(p_ahorro, 0);$a$, $d$             + coalesce(p_ahorro, 0) + coalesce(p_ahorro_nivelado, 0);$d$);
  -- El nivelado es un depósito más, antes que el de la semana actual: sus semanas son las v_np más antiguas.
  d := pg_temp.parche(d, $a$  if p_ahorro is not null then
    -- El recibo de ahorro lleva$a$, $d$  if p_ahorro_nivelado is not null then
    select so.gestion, so.semana into v_g, v_i from app.semana_operativa(v_org, v_hoy) so;
    v_id := app.registrar_operacion(jsonb_build_object(
      'idempotency_key', 'cobro:' || p_clave::text || ':ahorro-niv', 'sentido', 'entrada', 'caja', v_ca.codigo,
      'persona_id', v_titular, 'vehiculo_id', p_vehiculo, 'grupo_id', p_clave,
      'lineas', jsonb_build_array(jsonb_build_object('concepto', v_aho.codigo, 'cantidad', 1, 'importe', p_ahorro_nivelado,
        'semana', v_i, 'gestion', v_g))), false);
    insert into app.ahorro_nivelado (org_id, operacion_id, semanas)
    select v_org, v_id, jsonb_agg(jsonb_build_object('gestion', x.g, 'semana', x.s) order by x.g, x.s) from unnest(v_gs[1:v_np], v_ss[1:v_np]) x (g, s);
    v_ids := v_ids || v_id;
  end if;
  if p_ahorro is not null then
    -- El recibo de ahorro lleva$d$);

  drop function app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text);
  execute d;
end $do$;
revoke execute on function app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text,numeric) from public, anon, authenticated;

drop function public.cobrar_hojas(uuid,uuid,date[],numeric,numeric,integer,numeric,text,text);
create function public.cobrar_hojas(p_clave uuid, p_vehiculo uuid, p_lunes date[], p_ahorro numeric, p_total_esperado numeric, p_atrasadas integer default 0,
  p_precio numeric default null, p_caja text default null, p_caja_ahorro text default null, p_ahorro_nivelado numeric default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN');
  return app.cobrar('hoja', p_clave, p_vehiculo, p_lunes, null, p_ahorro, p_total_esperado, p_atrasadas, p_precio, p_caja, p_caja_ahorro, p_ahorro_nivelado);
end $$;
revoke execute on function public.cobrar_hojas(uuid,uuid,date[],numeric,numeric,integer,numeric,text,text,numeric) from public, anon;
grant execute on function public.cobrar_hojas(uuid,uuid,date[],numeric,numeric,integer,numeric,text,text,numeric) to authenticated;

-- El talonario pasa el nivelado igual que el resto del cobro.
do $do$ begin
  execute pg_temp.parche(pg_get_functiondef('public.registrar_contingencia(date,uuid,text,text,jsonb)'::regprocedure),
    $a$p_args ->> 'p_caja', p_args ->> 'p_caja_ahorro')$a$,
    $d$p_args ->> 'p_caja', p_args ->> 'p_caja_ahorro', (p_args ->> 'p_ahorro_nivelado')::numeric)$d$);

  -- El panel del cobro y el recibo distinguen el nivelado.
  execute pg_temp.parche(pg_get_functiondef('app.cobro_resultado(uuid,uuid)'::regprocedure),
    $a$'anulado', r.anulado, 'semanas', r.semanas, 'unidad', r.unidad)$a$,
    $d$'anulado', r.anulado, 'semanas', r.semanas, 'unidad', r.unidad)
                                  || coalesce((select jsonb_build_object('nivelado', n.semanas) from app.ahorro_nivelado n where n.operacion_id = r.id), '{}'::jsonb)$d$);
  execute pg_temp.parche(pg_get_functiondef('public.imprimir_recibos(uuid[])'::regprocedure),
    $a$|| case when fr.tipo is not null then$a$,
    $d$|| coalesce((select jsonb_build_object('nivelado', n.semanas) from app.ahorro_nivelado n where n.org_id = o.org_id and n.operacion_id = o.id), '{}'::jsonb)
      || case when fr.tipo is not null then$d$);
  execute pg_temp.parche(pg_get_functiondef('public.recibos_anulables(uuid,uuid)'::regprocedure),
    $a$|| coalesce((select ' · semanas ' || $a$,
    $d$|| case when exists (select 1 from app.ahorro_nivelado n where n.operacion_id = o.id) then ' nivelado' else '' end
         || coalesce((select ' · semanas ' || $d$);
end $do$;

-- El recibo en rollo de un cobro no pide las hojas de ruta (salen en su formulario), salvo con la impresión de la hoja apagada.
drop function public.recibos_de_grupo(uuid);
create function public.recibos_de_grupo(p_grupo uuid, p_rollo boolean default false) returns uuid[]
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_sin_hojas boolean;
  v_ids uuid[];
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN', 'FIS');
  v_sin_hojas := p_rollo and (select g.imprimir_hoja_ruta from app.org g where g.id = v_org);
  select array_agg(o.id order by o.serie <> 'HR', o.numero, o.serie, o.id) into v_ids
  from app.operacion o
  where o.org_id = v_org and o.grupo_id = p_grupo and o.revierte_a is null
    and (o.serie in ('HR', 'AH')
         or exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id))
    and not (v_sin_hojas and exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id));
  if v_ids is null then
    raise exception '%', case when v_sin_hojas then 'Este cobro no tiene recibo en rollo: imprime la hoja de ruta.' else 'cobro no encontrado' end using errcode = 'P0002';
  end if;
  return v_ids;
end $$;
revoke execute on function public.recibos_de_grupo(uuid, boolean) from public, anon;
grant execute on function public.recibos_de_grupo(uuid, boolean) to authenticated;

-- ultimos_cobros dice si el cobro tiene algo para el rollo (columna nueva: hay que recrearla).
do $do$
declare
  d text := pg_get_functiondef('public.ultimos_cobros(int)'::regprocedure);
begin
  d := pg_temp.parche(d, 'parcial boolean, con_hoja boolean)', 'parcial boolean, con_hoja boolean, con_rollo boolean)');
  d := pg_temp.parche(d, 'g.n_anuladas > 0 and g.n_anuladas < g.n, g.con_hoja',
    'g.n_anuladas > 0 and g.n_anuladas < g.n, g.con_hoja, g.con_rollo or not (select a.imprimir_hoja_ruta from app.org a where a.id = v_org)');
  d := pg_temp.parche(d, $a$bool_or(o.serie = 'HR' and x.es_hoja and not x.anulada) as con_hoja$a$,
    $d$bool_or(o.serie = 'HR' and x.es_hoja and not x.anulada) as con_hoja,
           bool_or(not x.es_hoja) as con_rollo$d$);
  drop function public.ultimos_cobros(int);
  execute d;
end $do$;
revoke execute on function public.ultimos_cobros(int) from public, anon;
grant execute on function public.ultimos_cobros(int) to authenticated;
