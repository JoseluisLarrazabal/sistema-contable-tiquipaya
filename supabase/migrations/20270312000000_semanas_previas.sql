-- Continuidad (CTO, 2-ene-2027): del 28 al 31-dic-2026 el sistema anterior ya cobró semanas de 2027. Cuentan como pagadas, sin operación de caja,
-- sin recibo de aquí y fuera de los reportes de dinero. Hasta 2026 lo del sistema anterior va por cantidad, en app.hoja_previa.

create table app.semana_previa (
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  gestion int not null check (gestion between 2000 and 2200),
  semana int not null check (semana between 1 and 52),
  fecha date not null,
  recibo text not null check (btrim(recibo) <> ''), -- el número del recibo anterior
  creado_por uuid references auth.users (id) default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (org_id, vehiculo_id, gestion, semana),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id)
);
alter table app.semana_previa enable row level security;
revoke all on app.semana_previa from public, anon, authenticated;
grant select on app.semana_previa to authenticated;
create policy semana_previa_select on app.semana_previa for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
select app.auditar_tabla('app.semana_previa');
comment on table app.semana_previa is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Semana pagada en el sistema anterior","registro":["vehiculo_id","gestion","semana"]}';

-- Sin operacion_id = cobrada en el sistema anterior. Quien necesite la fecha o el recibo de esas usa previa_fecha y previa_recibo.
create or replace view app.semana_pagada with (security_invoker = true) as
  select h.org_id, h.vehiculo_id, h.gestion, h.semana, h.operacion_id, null::date as previa_fecha, null::text as previa_recibo
  from app.kardex_hoja h where h.anulada_por is null
  union all
  select c.org_id, c.vehiculo_id, c.gestion, c.semana, c.operacion_id, null::date, null::text
  from app.kardex_cobro c where c.anulada_por is null and c.semana is not null
  union all
  select p.org_id, p.vehiculo_id, p.gestion, p.semana, null::uuid, p.fecha, p.recibo from app.semana_previa p;

-- Las semanas previas no pasaron por la comprobación de gestiones anteriores: no eximen de ella (quien debe 2026 sigue sin comprar otra de 2027).
create or replace function app.hojas_revisar_anteriores(p_org uuid, p_vehiculo uuid, p_gestion integer)
returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from app.autorizacion_hojas a where a.org_id = p_org and a.vehiculo_id = p_vehiculo)
      or not exists (select 1 from app.semana_pagada h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion
                     and h.operacion_id is not null and not app.es_derecho(p_org, p_vehiculo, app.lunes_de(p_org, h.gestion, h.semana)))
$$;

create or replace function app.primera_gestion(p_org uuid, p_vehiculo uuid)
returns integer language plpgsql stable set search_path = '' as $$
begin
  return (
  select min(x.g)
  from (select hp.gestion as g from app.hoja_previa hp where hp.org_id = p_org and hp.vehiculo_id = p_vehiculo
        union all
        select p.gestion from app.semana_previa p where p.org_id = p_org and p.vehiculo_id = p_vehiculo
        union all
        select h.gestion from app.kardex_hoja h where h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.anulada_por is null
        union all
        select c.gestion from app.kardex_cobro c where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.anulada_por is null) x);
end $$;

-- El resto cambia en pocos puntos: se parcha la definición vigente y cada texto tiene que estar las veces esperadas.
create function pg_temp.parchar_previas(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $f$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de las semanas previas (%)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $f$;

-- Faltante, nivelación y Canastón: una semana previa cuenta como pagada en su fecha.
select pg_temp.parchar_previas('app.faltante_hojas_a(uuid,uuid,integer,integer,date,date)',
  'app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id',
  'app.semana_pagada h left join app.operacion x on x.org_id = h.org_id and x.id = h.operacion_id cross join lateral (select coalesce(x.fecha, h.previa_fecha) as fecha) o', 2);

-- No se vende otra vez.
select pg_temp.parchar_previas('app.kardex_hoja_registrar()',
  'select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
    from app.semana_pagada h join app.operacion o',
  'select coalesce(app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)), ''recibo '' || h.previa_recibo || '' del sistema anterior'') into v_pagada
    from app.semana_pagada h left join app.operacion o');
select pg_temp.parchar_previas('app.kardex_hoja_registrar()',
  'select app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)) into v_pagada
      from app.semana_pagada h join app.operacion o',
  'select coalesce(app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(new.org_id)), ''recibo '' || h.previa_recibo || '' del sistema anterior'') into v_pagada
      from app.semana_pagada h left join app.operacion o');
-- Anular una venta: las previas de una gestión posterior no cuentan, porque con ellas la comprobación de la siguiente compra sigue actuando.
select pg_temp.parchar_previas('app.kardex_hoja_registrar()',
  'and h.vehiculo_id = v_o.vehiculo_id and h.gestion > v_g),',
  'and h.vehiculo_id = v_o.vehiculo_id and h.gestion > v_g and h.operacion_id is not null),');

-- Quien compró en el sistema anterior no «vuelve»: esa fecha cuenta como venta (seq 0, antes que cualquiera de aquí).
select pg_temp.parchar_previas('app.semanas_retorno(uuid,uuid,integer,date)',
  'where app.lunes_de(p_org, p_gestion, m.semana) >= o.fecha - (extract(isodow from o.fecha)::int - 1))',
  'where app.lunes_de(p_org, p_gestion, m.semana) >= o.fecha - (extract(isodow from o.fecha)::int - 1)
    union all
    select p.fecha, 0, null::uuid from app.semana_previa p where p.org_id = p_org and p.vehiculo_id = p_vehiculo and p.gestion = p_gestion)');

select pg_temp.parchar_previas('app.exigir_sin_adelanto(uuid,uuid,text)',
  'app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) as recibo into v
  from app.semana_pagada h join app.operacion o',
  'coalesce(app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), h.previa_recibo || '' del sistema anterior'') as recibo, h.operacion_id is null as previa into v
  from app.semana_pagada h left join app.operacion o');
select pg_temp.parchar_previas('app.exigir_sin_adelanto(uuid,uuid,text)',
  'para cambiar la modalidad hay que anular primero ese recibo'',
      v.semana, v.gestion, v.recibo using',
  'para cambiar la modalidad %'',
      v.semana, v.gestion, v.recibo, case when v.previa then ''Contabilidad tiene que quitar primero esas semanas del sistema anterior''
        else ''hay que anular primero ese recibo'' end using');

select pg_temp.parchar_previas('public.condonar_hoja(uuid,integer,integer,boolean,text)',
  'select app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) into v_recibo
  from app.semana_pagada h join app.operacion o',
  'select coalesce(app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), ''recibo '' || h.previa_recibo || '' del sistema anterior'') into v_recibo
  from app.semana_pagada h left join app.operacion o');

select pg_temp.parchar_previas('public.marcar_derecho_trabajo(uuid,boolean,date,text)',
  'app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy) as recibo into v_p
  from app.semana_pagada h join app.operacion o',
  'coalesce(app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), ''recibo '' || h.previa_recibo || '' del sistema anterior'') as recibo into v_p
  from app.semana_pagada h left join app.operacion o');

select pg_temp.parchar_previas('public.configurar_gestion_hojas(integer,date)',
  'v_ant := app.inicio_gestion(v_org, p_gestion - 1);',
  'if exists (select 1 from app.semana_previa p where p.org_id = v_org and p.gestion = p_gestion) then
    raise exception ''ya hay semanas cobradas en el sistema anterior en la gestión %: el calendario no se cambia'', p_gestion using errcode = ''P0001'';
  end if;
  v_ant := app.inicio_gestion(v_org, p_gestion - 1);');

select pg_temp.parchar_previas('public.semanas_vehiculo(uuid)',
  'app.recibo_texto(o.serie, o.numero), o.created_at',
  'coalesce(app.recibo_texto(o.serie, o.numero), h.previa_recibo),
         coalesce(o.created_at, h.previa_fecha::timestamp at time zone (select g.zona_horaria from app.org g where g.id = v_org))');

-- Cobrar: la previa llega con su recibo anterior y su fecha, marcada como tal.
select pg_temp.parchar_previas('public.cobro_vehiculo(uuid)',
  '''recibo'', app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), ''pagada_el'', o.created_at)
               ||',
  '''recibo'', coalesce(app.recibo_ref(o.serie, o.numero, o.fecha, v_hoy), h.previa_recibo),
               ''pagada_el'', coalesce(to_jsonb(o.created_at), to_jsonb(h.previa_fecha)))
               || case when h.previa_fecha is not null then ''{"previa": true}''::jsonb else ''{}''::jsonb end
               ||');

-- Kardex del vehículo.
select pg_temp.parchar_previas('public.kardex_vehiculo(uuid,integer)',
  'select s.n, s.lunes, vivo.operacion_id as vivo,',
  'select s.n, s.lunes, vivo.operacion_id as vivo, sp.recibo as previa_recibo, sp.fecha as previa_fecha,');
select pg_temp.parchar_previas('public.kardex_vehiculo(uuid,integer)',
  'when vivo.operacion_id is not null then ''comprada''',
  'when vivo.operacion_id is not null or sp.semana is not null then ''comprada''');
select pg_temp.parchar_previas('public.kardex_vehiculo(uuid,integer)',
  'where v_semanal or exists (select 1 from mov m where m.semana = s.n))',
  'left join app.semana_previa sp on sp.org_id = v_org and sp.vehiculo_id = v_veh.id and sp.gestion = v_g and sp.semana = s.n
    where v_semanal or sp.semana is not null or exists (select 1 from mov m where m.semana = s.n))');
select pg_temp.parchar_previas('public.kardex_vehiculo(uuid,integer)',
  '''compra'', case when f.vivo is not null then app.kardex_detalle(v_org, f.vivo, v_tz) end,',
  '''compra'', case when f.vivo is not null then app.kardex_detalle(v_org, f.vivo, v_tz)
                          when f.previa_recibo is not null then jsonb_build_object(''previa'', true, ''recibo'', f.previa_recibo, ''fecha'', f.previa_fecha) end,');

-- Corregir 2026 con semanas previas de 2027: no impiden, porque quien debe 2026 sigue sin comprar otra de 2027.
select pg_temp.parchar_previas('public.guardar_hojas_previas(uuid,integer,integer,boolean,text)',
  'h.vehiculo_id = p_vehiculo and h.gestion > p_gestion;', 'h.vehiculo_id = p_vehiculo and h.gestion > p_gestion and h.operacion_id is not null;');

-- La volqueta paga el año de una vez: si el sistema anterior ya le cobró la gestión siguiente, se anota con 52 (y vuelve a 0 si fue un error).
select pg_temp.parchar_previas('public.guardar_hojas_previas(uuid,integer,integer,boolean,text)',
  'if p_gestion > app.ultima_gestion_previa() then',
  'if p_gestion > app.ultima_gestion_previa() and not coalesce(p_gestion = app.ultima_gestion_previa() + 1
       and (select app.cobra_modalidad(v.modalidad) = ''frecuencia_anual'' from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update)
       and not coalesce(p_exento, false) and btrim(coalesce(p_motivo, '''')) <> ''''
       and (p_hojas = 52 or p_hojas = 0 and exists (select 1 from app.hoja_previa hp where hp.org_id = v_org and hp.vehiculo_id = p_vehiculo and hp.gestion = p_gestion)),
       false) then');

drop function pg_temp.parchar_previas(regprocedure, text, text, int);

-- ============================================================ carga (la hace Contabilidad, como las hojas previas)
create function public.guardar_semanas_previas(p_vehiculo uuid, p_gestion int, p_semanas int[], p_fecha date, p_recibo text, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_recibo text := btrim(coalesce(p_recibo, ''));
  v_veh app.vehiculo;
  v_cobra text;
  v_x record;
begin
  perform app.exigir_rol('CON');
  if p_vehiculo is null or p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica el vehículo y la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  if p_gestion <= app.ultima_gestion_previa() then
    raise exception 'hasta la gestión %, lo del sistema anterior se carga por cantidad, en las hojas previas', app.ultima_gestion_previa() using errcode = 'P0001';
  end if;
  if p_gestion > app.ultima_gestion_previa() + 1 then
    raise exception 'el sistema anterior solo llegó a cobrar semanas de la gestión %', app.ultima_gestion_previa() + 1 using errcode = 'P0001';
  end if;
  if coalesce(cardinality(p_semanas), 0) = 0 or array_ndims(p_semanas) <> 1
     or exists (select 1 from unnest(p_semanas) s where s is null or s not between 1 and 52) then
    raise exception 'indica las semanas cobradas, de 1 a 52' using errcode = 'P0001';
  end if;
  if p_fecha is null or not isfinite(p_fecha) or p_fecha > make_date(app.ultima_gestion_previa(), 12, 31) then
    raise exception 'indica la fecha en que las cobró el sistema anterior (hasta el 31/12/%)', app.ultima_gestion_previa() using errcode = 'P0001';
  end if;
  if v_recibo = '' or length(v_recibo) > 40 then
    raise exception 'indica el número del recibo anterior (hasta 40 letras)' using errcode = 'P0001';
  end if;
  -- Los mismos candados que el cobro: el calendario no cambia en medio y un cobro de este vehículo se espera.
  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  select * into v_veh from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  v_cobra := app.cobra_modalidad(v_veh.modalidad);
  if v_cobra is null or v_cobra = 'frecuencia_anual' then
    raise exception 'solo se cargan semanas de un vehículo que paga por semana' using errcode = 'P0001';
  end if;
  select h.semana, app.recibo_ref(o.serie, o.numero, o.fecha, app.hoy(v_org)) as recibo into v_x
  from app.semana_pagada h join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
  where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.semana = any (p_semanas)
  order by h.semana limit 1;
  if found then
    raise exception 'la semana % de % ya está pagada en este sistema (%)', v_x.semana, p_gestion, v_x.recibo using errcode = 'P0001';
  end if;
  -- Repetir la misma carga no hace nada; con otro recibo u otra fecha no se pisa en silencio.
  select p.semana, p.recibo, p.fecha into v_x from app.semana_previa p
  where p.org_id = v_org and p.vehiculo_id = p_vehiculo and p.gestion = p_gestion and p.semana = any (p_semanas)
    and (p.recibo <> v_recibo or p.fecha <> p_fecha)
  order by p.semana limit 1;
  if found then
    raise exception 'la semana % de % ya está cargada con el recibo % del %: quítala primero', v_x.semana, p_gestion, v_x.recibo,
      to_char(v_x.fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if not exists (select 1 from unnest(p_semanas) s where not exists (select 1 from app.semana_previa p
      where p.org_id = v_org and p.vehiculo_id = p_vehiculo and p.gestion = p_gestion and p.semana = s)) then
    return;
  end if;
  -- Con lo nivelado o una deuda reconocida, sumar semanas contaría dos veces.
  if exists (select 1 from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.semana is null and c.anulada_por is null)
     or exists (select 1 from app.deuda_hojas d where d.org_id = v_org and d.vehiculo_id = p_vehiculo and d.gestion = p_gestion and d.anulado_at is null) then
    raise exception 'el vehículo ya tiene una nivelación o una deuda de la gestión %: anúlala antes de cargar sus semanas', p_gestion using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(p_motivo);
  insert into app.semana_previa (org_id, vehiculo_id, gestion, semana, fecha, recibo)
  select distinct v_org, p_vehiculo, p_gestion, s, p_fecha, v_recibo from unnest(p_semanas) s
  on conflict do nothing;
end $$;

create function public.quitar_semana_previa(p_vehiculo uuid, p_gestion int, p_semana int, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_sig int;
  v_f record;
begin
  perform app.exigir_rol('CON');
  if v_motivo = '' or length(v_motivo) > 300 then
    raise exception 'escribe el motivo (hasta 300 letras)' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock_shared(hashtextextended('calendario_hojas:' || v_org::text, 0));
  perform 1 from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  delete from app.semana_previa p where p.org_id = v_org and p.vehiculo_id = p_vehiculo and p.gestion = p_gestion and p.semana = p_semana;
  if not found then
    raise exception 'la semana % de % no está cargada del sistema anterior', p_semana, p_gestion using errcode = 'P0001';
  end if;
  -- La misma regla que al anular una venta: si ya pagó una gestión posterior, esta no puede quedar sin completar.
  select least(
           (select min(h.gestion) from app.semana_pagada h
            where h.org_id = v_org and h.vehiculo_id = p_vehiculo and h.gestion > p_gestion and h.operacion_id is not null),
           (select min(c.gestion) from app.kardex_cobro c where c.org_id = v_org and c.vehiculo_id = p_vehiculo
            and c.tipo = 'frecuencia_anual' and c.anulada_por is null and c.gestion > p_gestion)) into v_sig;
  if v_sig is not null and not app.hojas_compra_autorizada(v_org, p_vehiculo, p_gestion) then
    select * into v_f from app.faltante_hojas(v_org, p_vehiculo, p_gestion);
    if v_f.estado in ('falta', 'revisar') then
      raise exception 'no se puede quitar: la gestión % quedaría sin completar y ya pagó la %; anula primero esos pagos', p_gestion, v_sig using errcode = 'P0001';
    end if;
  end if;
end $$;

revoke execute on function public.guardar_semanas_previas(uuid, int, int[], date, text, text), public.quitar_semana_previa(uuid, int, int, text) from public, anon;
grant execute on function public.guardar_semanas_previas(uuid, int, int[], date, text, text), public.quitar_semana_previa(uuid, int, int, text) to authenticated;
