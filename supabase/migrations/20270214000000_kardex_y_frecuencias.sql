-- Kardex, frecuencias y número de móvil (correcciones de la contadora, parte 5; docs/plan-correcciones-contadora.md).
--  1. Condonar una semana de hoja de ruta: la ÚNICA condonación del sistema (CTO, 28-dic). Ni frecuencias, ni derecho al trabajo,
--     ni deudas. La semana deja de deberse, no genera asiento ni recibo, no se cobra mientras esté condonada y no cuenta para el Canastón.
--  2. Lo del sistema anterior (guardar_hojas_previas) queda solo como dato de arranque: ya no sirve para condonar.
--  3. Número de móvil: admite «00» y los que empiezan con S; sale en el kardex, las listas, el recibo y la búsqueda.
--  4. Frecuencias: qué semanas debe y cuáles pagó cada uno.
-- La web publicada sigue funcionando: solo se agregan campos; frecuencias_pendientes() no cambia.

create or replace function pg_temp.cambiar(p_def text, p_viejo text, p_nuevo text) returns text language plpgsql as $$
declare
  v_n int := (length(p_def) - length(replace(p_def, p_viejo, ''))) / length(p_viejo);
begin
  if v_n <> 1 then
    raise exception 'el parche esperaba 1 coincidencia y halló %: %', v_n, p_viejo;
  end if;
  return replace(p_def, p_viejo, p_nuevo);
end $$;
-- Parche por texto sobre la definición vigente: exactamente una coincidencia.
create or replace function pg_temp.parche(p_f regprocedure, p_viejo text, p_nuevo text) returns void language plpgsql as $$
begin
  execute pg_temp.cambiar(pg_get_functiondef(p_f), p_viejo, p_nuevo);
end $$;

-- ---------------------------------------------------------------- condonación
create table app.hoja_condonada (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  gestion int not null check (gestion between 2000 and 2200),
  semana int not null check (semana between 1 and 52),
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 300),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  -- volver a «Sin pagar»: la fila queda, con quién, cuándo y por qué
  anulado_por uuid references auth.users (id),
  anulado_at timestamptz,
  anulado_motivo text check (btrim(anulado_motivo) <> '' and length(anulado_motivo) <= 300),
  check ((anulado_at is null) = (anulado_motivo is null)),
  unique (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id)
);
create unique index hoja_condonada_vigente on app.hoja_condonada (org_id, vehiculo_id, gestion, semana) where anulado_at is null;

alter table app.hoja_condonada enable row level security;
revoke all on app.hoja_condonada from public, anon, authenticated;
grant select on app.hoja_condonada to authenticated;
create policy hoja_condonada_select on app.hoja_condonada for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
-- No se borra ni se edita: solo se anula con motivo.
create trigger inmutable before update or delete on app.hoja_condonada for each row execute function app.solo_anular();
create trigger inmutable_truncar before truncate on app.hoja_condonada for each statement execute function app.solo_anular();
alter table app.hoja_condonada enable always trigger inmutable;
alter table app.hoja_condonada enable always trigger inmutable_truncar;
select app.auditar_tabla('app.hoja_condonada');
comment on table app.hoja_condonada is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Semana de hoja de ruta condonada","registro":["vehiculo_id","gestion","semana"]}';

-- Las condonaciones que valen: vigentes, de un vehículo que hoy compra hojas (si cambió de modalidad no tocan sus frecuencias) y sin recibo.
create view app.semana_condonada with (security_invoker = true) as
  select c.org_id, c.vehiculo_id, c.gestion, c.semana
  from app.hoja_condonada c
  join app.vehiculo v on v.org_id = c.org_id and v.id = c.vehiculo_id and app.cobra_modalidad(v.modalidad) = 'hoja'
  where c.anulado_at is null
    and not exists (select 1 from app.semana_pagada p where p.org_id = c.org_id and p.vehiculo_id = c.vehiculo_id and p.gestion = c.gestion and p.semana = c.semana);
revoke all on app.semana_condonada from public, anon, authenticated;

create function app.hojas_condonadas(p_org uuid, p_vehiculo uuid, p_gestion integer) returns integer
language sql stable set search_path = '' as $$
  select count(*)::int from app.semana_condonada c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion
$$;
revoke all on function app.hojas_condonadas(uuid, uuid, integer) from public, anon, authenticated;

-- Todo cobro por semana termina en el kardex: ahí se rechaza, venga de donde venga.
create function app.condonada_no_se_cobra() returns trigger language plpgsql set search_path = '' as $$
begin
  if exists (select 1 from app.semana_condonada c where c.org_id = new.org_id and c.vehiculo_id = new.vehiculo_id and c.gestion = new.gestion and c.semana = new.semana) then
    raise exception 'la semana % de % está condonada: para cobrarla, Contabilidad la vuelve a «Sin pagar» en el Kardex', new.semana, new.gestion using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function app.condonada_no_se_cobra() from public, anon, authenticated;
create trigger condonada_no_se_cobra before insert on app.kardex_hoja for each row execute function app.condonada_no_se_cobra();
create trigger condonada_no_se_cobra before insert on app.kardex_cobro for each row when (new.semana is not null) execute function app.condonada_no_se_cobra();
alter table app.kardex_hoja enable always trigger condonada_no_se_cobra;
alter table app.kardex_cobro enable always trigger condonada_no_se_cobra;

create function public.condonar_hoja(p_vehiculo uuid, p_gestion integer, p_semana integer, p_condonada boolean, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_veh app.vehiculo;
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_recibo text;
begin
  perform app.exigir_rol('CON');
  if p_vehiculo is null or p_condonada is null or p_gestion is null or p_gestion not between 2000 and 2200 or p_semana is null or p_semana not between 1 and 52 then
    raise exception 'indica el vehículo, la gestión, la semana (1 a 52) y si queda condonada o sin pagar' using errcode = 'P0001';
  end if;
  if v_motivo = '' or length(v_motivo) > 300 then
    raise exception 'escribe el motivo (hasta 300 letras)' using errcode = 'P0001';
  end if;
  -- Los mismos candados que el cobro: el calendario no cambia en medio y un cobro de este vehículo se espera.
  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for no key update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  if not p_condonada then
    update app.hoja_condonada set anulado_at = now(), anulado_por = auth.uid(), anulado_motivo = v_motivo
    where org_id = v_org and vehiculo_id = p_vehiculo and gestion = p_gestion and semana = p_semana and anulado_at is null;
    if not found then
      raise exception 'la semana % de % no está condonada', p_semana, p_gestion using errcode = 'P0001';
    end if;
    return;
  end if;
  if app.cobra_modalidad(v_veh.modalidad) is distinct from 'hoja' then
    raise exception 'solo se condonan semanas de hoja de ruta: las frecuencias no se condonan' using errcode = 'P0001';
  end if;
  v_hoy := app.hoy(v_org);
  if app.lunes_de(v_org, p_gestion, p_semana) > v_hoy then
    raise exception 'la semana % de % todavía no empezó: no se condona', p_semana, p_gestion using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.semanas_en_servicio(v_org, p_gestion, p_vehiculo) s where s.semana = p_semana) then
    raise exception 'el vehículo no estaba en servicio la semana % de %: no la debe', p_semana, p_gestion using errcode = 'P0001';
  end if;
  select app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) into v_recibo
  from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = p_semana;
  if found then
    raise exception 'la semana % de % está pagada (%): no se condona', p_semana, p_gestion, v_recibo using errcode = 'P0001';
  end if;
  -- Una deuda ya registrada lleva su importe fijo: condonar la semana no la bajaría.
  if exists (select 1 from app.deuda_hojas d where d.org_id = v_org and d.vehiculo_id = p_vehiculo and d.gestion = p_gestion and d.anulado_at is null) then
    raise exception 'la gestión % de este vehículo tiene una deuda registrada en «CxC y CxP»: esas semanas no se condonan', p_gestion using errcode = 'P0001';
  end if;
  if exists (select 1 from app.hoja_condonada c where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana = p_semana and c.anulado_at is null) then
    raise exception 'la semana % de % ya está condonada', p_semana, p_gestion using errcode = 'P0001';
  end if;
  if app.otra_modalidad(v_org, p_vehiculo, p_gestion, 'hoja') then
    raise exception 'de la gestión % de este vehículo se pagaron frecuencias: no se condona', p_gestion using errcode = 'P0001';
  end if;
  if p_gestion < app.gestion_en_curso(v_org, v_hoy)
     and exists (select 1 from app.faltante_hojas_a(v_org, p_vehiculo, p_gestion) f where f.estado = 'al_dia') then
    raise exception 'a la gestión % de este vehículo no le falta ninguna hoja: no hay nada que condonar', p_gestion using errcode = 'P0001';
  end if;
  insert into app.hoja_condonada (org_id, vehiculo_id, gestion, semana, motivo) values (v_org, p_vehiculo, p_gestion, p_semana, v_motivo);
end $$;
revoke all on function public.condonar_hoja(uuid, integer, integer, boolean, text) from public, anon;
grant execute on function public.condonar_hoja(uuid, integer, integer, boolean, text) to authenticated;

-- Deja de deberse: descuenta de lo que falta (p_limite null). Para el Canastón (p_limite) no cuenta como pagada.
-- El mínimo que toca (48 o 52) lo siguen decidiendo solo las pagadas.
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'v_falta := greatest(0, v_minimo - v_base - v_hecho);',
  'v_falta := greatest(0, v_minimo - v_base - v_hecho - case when p_limite is null then app.hojas_condonadas(p_org, p_vehiculo, p_gestion) else 0 end);');
-- Gestión pagada con otra modalidad: la condonación baja solo el mínimo de hoja de ruta, aunque hoy el vehículo cobre otra cosa; nunca
-- el de las frecuencias.
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'min(case f when ''hoja'' then v_hoja',
  'min(case f when ''hoja'' then v_hoja - case when p_limite is null then (select count(*)::int from app.hoja_condonada c
                                  where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.anulado_at is null
                                    and not exists (select 1 from app.semana_pagada h where h.org_id = c.org_id and h.vehiculo_id = c.vehiculo_id
                                                    and h.gestion = c.gestion and h.semana = c.semana)) else 0 end');

-- Después de la última gestión del sistema anterior no hay datos que pedir: un vehículo registrado tarde cuenta como 0 compradas
-- (lo que falta se debe y se cobra; en hoja de ruta, además, se puede condonar).
select pg_temp.parche('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'return query select ''sin_datos'', 0, 0, 0, 0, false, 0, 0, null::text;
        return;
      end if;
      return query select ''al_dia'', 0, 0, 0, 0, true, 0, 0, ''El vehículo se registró después de terminar la gestión''::text;
      return;',
  'if p_gestion <= app.ultima_gestion_previa() then
          return query select ''sin_datos'', 0, 0, 0, 0, false, 0, 0, null::text;
          return;
        end if;
      else
        return query select ''al_dia'', 0, 0, 0, 0, true, 0, 0, ''El vehículo se registró después de terminar la gestión''::text;
        return;
      end if;');

-- Quien vuelve no está obligado a pagar las condonadas.
select pg_temp.parche('app.semanas_retorno(uuid,uuid,integer,date)',
  'and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = s.n)',
  'and not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = s.n)
    and not exists (select 1 from app.semana_condonada cd where cd.org_id = p_org and cd.vehiculo_id = p_vehiculo and cd.gestion = p_gestion and cd.semana = s.n)');
select pg_temp.parche('app.semana_52_por_vender(uuid,uuid,integer,date)',
  'and h.semana = 52)',
  'and h.semana = 52)
     and not exists (select 1 from app.semana_condonada cd where cd.org_id = p_org and cd.vehiculo_id = p_vehiculo and cd.gestion = p_gestion and cd.semana = 52)');

-- Ventanilla: la semana condonada viene marcada y no se elige.
select pg_temp.parche('public.cobro_vehiculo(uuid)',
  '|| case when s.adelantada then ''{"adelantada": true}''::jsonb else ''{}''::jsonb end',
  '|| case when s.adelantada then ''{"adelantada": true}''::jsonb else ''{}''::jsonb end
               || case when exists (select 1 from app.semana_condonada cd where cd.org_id = v_org and cd.vehiculo_id = v_veh.id and cd.gestion = s.gestion and cd.semana = s.semana)
                       then ''{"condonada": true}''::jsonb else ''{}''::jsonb end');

-- Kardex del vehículo: estado, quién y por qué, resumen y móvil.
do $$
declare
  v_f constant regprocedure := 'public.kardex_vehiculo(uuid,integer)';
begin
  perform pg_temp.parche(v_f, '''modalidad'', v_veh.modalidad, ''baja_fecha'', v_veh.baja_fecha,',
    '''modalidad'', v_veh.modalidad, ''movil'', v_veh.nro_movil, ''baja_fecha'', v_veh.baja_fecha,');
  perform pg_temp.parche(v_f, 'when vivo.operacion_id is not null then ''comprada''',
    'when vivo.operacion_id is not null then ''comprada''
                when hc.id is not null then ''condonada''');
  perform pg_temp.parche(v_f, 'select s.n, s.lunes, vivo.operacion_id as vivo,',
    'select s.n, s.lunes, vivo.operacion_id as vivo, hc.motivo, hc.creado_por, hc.created_at as condonada_el,');
  perform pg_temp.parche(v_f, 'left join vivas vivo on vivo.semana = s.n',
    'left join vivas vivo on vivo.semana = s.n
    left join app.hoja_condonada hc on v_cobra = ''hoja'' and hc.org_id = v_org and hc.vehiculo_id = v_veh.id and hc.gestion = v_g and hc.semana = s.n and hc.anulado_at is null');
  perform pg_temp.parche(v_f, '''compra'', case when f.vivo is not null then app.kardex_detalle(v_org, f.vivo, v_tz) end,',
    '''compra'', case when f.vivo is not null then app.kardex_detalle(v_org, f.vivo, v_tz) end,
           ''condonacion'', case when f.estado = ''condonada'' then jsonb_build_object(''motivo'', f.motivo, ''usuario'', app.nombre_de(v_org, f.creado_por),
                                                                                  ''fecha'', (f.condonada_el at time zone v_tz)::date) end,');
  perform pg_temp.parche(v_f, '''por_venir'', count(*) filter (where f.estado = ''por_venir''),',
    '''por_venir'', count(*) filter (where f.estado = ''por_venir''), ''condonadas'', count(*) filter (where f.estado = ''condonada''),');
  perform pg_temp.parche(v_f, '''niveladas_tarde'', (select',
    '''condonadas'', app.hojas_condonadas(v_org, v_veh.id, v_g),
                                       ''niveladas_tarde'', (select');
end $$;

-- Semanas sin comprar: las condonadas no lo son y se cuentan aparte.
do $$
declare
  v_f constant regprocedure := 'public.semanas_sin_comprar(integer,uuid,text)';
begin
  perform pg_temp.parche(v_f, 'compras as (',
    'cond as (select c.vehiculo_id, c.semana from app.semana_condonada c where c.org_id = v_org and c.gestion = v_g),
  compras as (');
  perform pg_temp.parche(v_f, 'count(n.semana)::int as regularizadas,',
    'count(n.semana)::int as regularizadas,
           count(cd.semana)::int as condonadas,');
  perform pg_temp.parche(v_f, 'count(*) filter (where k.semana is null)::int as sin_comprar,',
    'count(*) filter (where k.semana is null and cd.semana is null)::int as sin_comprar,');
  perform pg_temp.parche(v_f, 'filter (where k.semana is null) as semanas',
    'filter (where k.semana is null and cd.semana is null) as semanas');
  perform pg_temp.parche(v_f, 'left join regu n on n.vehiculo_id = v.id and n.semana = s.semana',
    'left join regu n on n.vehiculo_id = v.id and n.semana = s.semana
    left join cond cd on cd.vehiculo_id = v.id and cd.semana = s.semana');
  perform pg_temp.parche(v_f, 'having count(*) filter (where k.semana is null) > 0',
    'having count(*) filter (where k.semana is null and cd.semana is null) > 0');
  perform pg_temp.parche(v_f, '''semanas'', to_jsonb(f.semanas))',
    '''semanas'', to_jsonb(f.semanas), ''condonadas'', f.condonadas,
                                    ''movil'', (select m.nro_movil from app.vehiculo m where m.org_id = v_org and m.id = f.id))');
end $$;

select pg_temp.parche('public.elegibilidad_canaston(integer,date,uuid)',
  '|| app.canaston_fila(v_org, f.id, v_g, f.cobra)',
  '|| app.canaston_fila(v_org, f.id, v_g, f.cobra)
                       || jsonb_build_object(''condonadas'', app.hojas_condonadas(v_org, f.id, v_g),
                                             ''movil'', (select m.nro_movil from app.vehiculo m where m.org_id = v_org and m.id = f.id))');

-- ---------------------------------------------------------------- lo del sistema anterior: solo datos de arranque
-- El único sitio donde está el año: el sistema arranca limpio en 2027.
create function app.ultima_gestion_previa() returns integer language sql immutable set search_path = '' as $$ select 2026 $$;
revoke all on function app.ultima_gestion_previa() from public, anon, authenticated;
create function public.ultima_gestion_previa() returns integer language plpgsql stable security definer set search_path = '' as $$
begin
  perform app.exigir_rol('CON');
  return app.ultima_gestion_previa();
end $$;
revoke all on function public.ultima_gestion_previa() from public, anon;
grant execute on function public.ultima_gestion_previa() to authenticated;

select pg_temp.parche('public.guardar_hojas_previas(uuid,integer,integer,boolean,text)',
  'if coalesce(p_exento, false) then',
  'if p_gestion > app.ultima_gestion_previa() then
    raise exception ''lo del sistema anterior se carga solo hasta la gestión %: después, una semana de hoja de ruta se condona en el Kardex y las frecuencias no se condonan'',
      app.ultima_gestion_previa() using errcode = ''P0001'';
  end if;
  if coalesce(p_exento, false) then');

-- ---------------------------------------------------------------- número de móvil
-- «00» y los que empiezan con S («S-11» y «s 11» son S11). Sin ceros delante: 0777 no convive con 777.
create or replace function app.nro_movil(p text) returns text language plpgsql immutable set search_path = '' as $$
declare
  v text := nullif(regexp_replace(upper(btrim(p)), '^S[\s-]*', 'S'), '');
begin
  if v !~ '^(00|S?[1-9][0-9]{0,5})$' then
    raise exception 'el número de móvil va solo en números, sin ceros a la izquierda (también 00, o S y el número: S11)' using errcode = 'P0001';
  end if;
  return v;
end $$;
alter table app.vehiculo drop constraint vehiculo_nro_movil_check;
alter table app.vehiculo add constraint vehiculo_nro_movil_check check (nro_movil ~ '^(00|S?[1-9][0-9]{0,5})$');

-- La búsqueda entiende esos números y devuelve el móvil. Cambia lo que devuelve: hay que volver a crearla.
do $$
declare
  v_def text := pg_get_functiondef('public.buscar_socios(text)'::regprocedure);
begin
  v_def := pg_temp.cambiar(v_def, 'coincidencia text)', 'coincidencia text, nro_movil text)');
  v_def := pg_temp.cambiar(v_def, 'substring(lower(btrim(p_texto)) from ''^(?:m[oó]vil\s*)?([1-9][0-9]{0,5})$'')',
    'upper(regexp_replace(substring(lower(btrim(p_texto)) from ''^(?:m[oó]vil\s*)?(00|(?:s[\s-]*)?[1-9][0-9]{0,5})$''), ''^s[\s-]*'', ''s''))');
  v_def := pg_temp.cambiar(v_def, 'u.placa, u.historica, u.coincidencia' || chr(10), 'u.placa, u.historica, u.coincidencia, ve.nro_movil' || chr(10));
  drop function public.buscar_socios(text);
  execute v_def;
end $$;
revoke all on function public.buscar_socios(text) from public, anon;
grant execute on function public.buscar_socios(text) to authenticated;

select pg_temp.parche('public.imprimir_recibos(uuid[])', '''linea'', li.codigo,', '''linea'', li.codigo, ''movil'', ve.nro_movil,');

-- ---------------------------------------------------------------- frecuencias: qué semanas debe y cuáles pagó cada uno
-- Fechas: el lunes de la semana. Sin p_desde, desde la primera que aparezca; sin p_hasta, hasta hoy. La volqueta paga por año.
create function public.frecuencias_reporte(p_desde date default null, p_hasta date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_hasta date;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  v_hasta := coalesce(p_hasta, v_hoy);
  if p_desde > v_hasta then
    raise exception 'la fecha inicial es posterior a la final' using errcode = 'P0001';
  end if;
  with veh as materialized (
    select ve.id, ve.codigo, ve.modalidad, ve.nro_movil, ve.baja_fecha is null and ve.modalidad in ('radio_movil', 'camioneta', 'volqueta') as activo
    from app.vehiculo ve where ve.org_id = v_org),
  debe as (
    select v.id as vehiculo_id, a.gestion, a.semana, a.lunes as desde, a.lunes as hasta
    from veh v cross join lateral app.frecuencias_atrasadas(v_org, v.id, v_hoy, v_hoy + 7) a
    where v.activo and v.modalidad <> 'volqueta'
    union all
    select v.id, a.gestion, null, app.inicio_gestion(v_org, a.gestion), app.inicio_gestion(v_org, a.gestion) + 363
    from veh v cross join lateral app.anual_debidas(v_org, v.id, v_hoy) a
    where v.activo and v.modalidad = 'volqueta' and a.estado = 'falta' and app.inicio_gestion(v_org, a.gestion) <= v_hoy),
  -- un recibo por fila; semana nula: pagó la gestión por año o por cantidad (lo de antes)
  pago as (
    select c.vehiculo_id, c.operacion_id, c.gestion, c.semana, c.cantidad, c.tipo,
           coalesce(app.lunes_de(v_org, c.gestion, c.semana), app.inicio_gestion(v_org, c.gestion)) as desde,
           coalesce(app.lunes_de(v_org, c.gestion, c.semana), app.inicio_gestion(v_org, c.gestion) + 363) as hasta
    from app.kardex_cobro c
    where c.org_id = v_org and c.anulada_por is null and c.tipo like 'frecuencia%'),
  -- una gestión pasada por revisar (o sin datos) no tiene cuenta de semanas: se dice, para no dar por al día a quien no lo está
  rev as (
    select v.id as vehiculo_id, h.gestion, h.estado, app.inicio_gestion(v_org, h.gestion) as desde
    from veh v cross join lateral app.hojas_debidas(v_org, v.id, app.gestion_en_curso(v_org, v_hoy)) h
    where v.activo and h.estado in ('revisar', 'sin_datos')),
  rev_en as (select * from rev r where r.desde <= v_hasta and (p_desde is null or r.desde + 363 >= p_desde)),
  revisiones as (
    select r.vehiculo_id, jsonb_agg(jsonb_build_object('gestion', r.gestion, 'estado', r.estado) order by r.gestion) as revisar
    from rev_en r group by r.vehiculo_id),
  debe_en as (select * from debe d where d.desde <= v_hasta and (p_desde is null or d.hasta >= p_desde)),
  pago_en as (select * from pago p where p.desde <= v_hasta and (p_desde is null or p.hasta >= p_desde)),
  recibos as (
    select p.vehiculo_id, jsonb_agg(jsonb_build_object('gestion', p.gestion, 'semanas', p.semanas, 'cantidad', p.cantidad, 'anual', p.anual,
             'recibo', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), 'fecha', o.fecha) order by p.gestion, p.primera, o.fecha, o.numero) as pagadas
    from (select x.vehiculo_id, x.operacion_id, x.gestion, array_agg(x.semana order by x.semana) filter (where x.semana is not null) as semanas,
                 sum(x.cantidad)::int as cantidad, bool_or(x.tipo = 'frecuencia_anual') as anual, min(x.desde) as primera
          from pago_en x group by x.vehiculo_id, x.operacion_id, x.gestion) p
    join app.operacion o on o.org_id = v_org and o.id = p.operacion_id
    group by p.vehiculo_id),
  deudas as (
    select d.vehiculo_id, jsonb_agg(jsonb_build_object('gestion', d.gestion, 'semana', d.semana) order by d.gestion, d.semana) as debe
    from debe_en d group by d.vehiculo_id)
  select jsonb_build_object(
           'hoy', v_hoy, 'gestion', app.gestion_en_curso(v_org, v_hoy), 'hasta', v_hasta,
           'desde', coalesce(p_desde, least((select min(desde) from debe_en), (select min(desde) from pago_en),
                                            (select min(desde) from rev_en), app.inicio_gestion(v_org, app.gestion_en_curso(v_org, v_hoy)), v_hasta)),
           'vehiculos', coalesce((select jsonb_agg(jsonb_build_object('vehiculo_id', v.id, 'codigo', v.codigo, 'modalidad', v.modalidad, 'movil', v.nro_movil,
                                    'placa', d.placa, 'titular', d.titular, 'debe', coalesce(a.debe, '[]'::jsonb), 'revisar', coalesce(x.revisar, '[]'::jsonb), 'pagadas', coalesce(r.pagadas, '[]'::jsonb))
                                    order by d.placa, v.codigo)
                                  from veh v
                                  cross join lateral app.vehiculo_datos(v_org, v.id) d
                                  left join deudas a on a.vehiculo_id = v.id
                                  left join recibos r on r.vehiculo_id = v.id
                                  left join revisiones x on x.vehiculo_id = v.id
                                  where v.activo or r.vehiculo_id is not null), '[]'::jsonb))
    into v_res;
  return v_res;
end $$;
revoke all on function public.frecuencias_reporte(date, date) from public, anon;
grant execute on function public.frecuencias_reporte(date, date) to authenticated;

-- Repetir una semana ya pagada de una gestión pasada cae en este mismo rechazo: que también lo diga.
select pg_temp.parche('app.cobrar(text,uuid,uuid,date[],integer,numeric,numeric,integer,numeric,text,text)',
  '(anterior a su alta, cubierta, exenta o de baja)', '(ya pagada, anterior a su alta, cubierta, exenta o de baja)');
