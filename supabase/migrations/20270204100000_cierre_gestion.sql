-- CTB-09, CTB-05, EF-33 y EF-32: ajustes y cierre de gestión, revisión y emisión de los estados financieros (docs/plan-cierre-gestion.md).
-- La gestión pasa por: abierta, en ajustes, en revisión, validada y cerrada. Para enviarla a revisión sus doce meses están cerrados, y desde ahí no se
-- reabren: nada puede cambiar lo que se revisa. Para corregir se devuelve a ajustes y la aprobación queda sin efecto.
-- Aprobar guarda una copia fija de los cinco estados; se emite esa copia, no un cálculo nuevo: ni otro rubro ni otra nota la cambian (EF-10).
-- El asiento de cierre salda ingresos y gastos contra el resultado de la gestión. Los demás saldos pasan solos al año siguiente, porque el libro es uno
-- solo: un asiento de apertura con todos ellos los contaría dos veces. Solo se traslada el resultado a los acumulados.

create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración del cierre de gestión («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- etapas
alter table app.gestion add column etapa text not null default 'abierta'
  check (etapa in ('abierta', 'en_ajustes', 'en_revision', 'validada', 'cerrada'));

create function app.etapa_texto(p_etapa text) returns text language sql immutable set search_path = '' as $$
  select case p_etapa when 'abierta' then 'abierta' when 'en_ajustes' then 'en ajustes' when 'en_revision' then 'en revisión' else p_etapa end
$$;
revoke execute on function app.etapa_texto(text) from public, anon, authenticated;

-- El asiento de cierre entra con los doce meses cerrados: solo el que hace cerrar_gestion (validada) y su reversión al reabrir (cerrada).
create function app.exigir_periodo_asiento(p_org uuid, p_fecha date, p_tipo app.tipo_asiento, p_revierte uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_tipo = 'cierre' and exists (select 1 from app.gestion g where g.org_id = p_org and g.fecha_fin = p_fecha
                                     and g.etapa = case when p_revierte is null then 'validada' else 'cerrada' end) then
    return;
  end if;
  perform app.exigir_periodo_abierto(p_org, p_fecha);
end $$;
revoke execute on function app.exigir_periodo_asiento(uuid, date, app.tipo_asiento, uuid) from public, anon, authenticated;
select pg_temp.parchar('app.asiento_validar()', 'perform app.exigir_periodo_abierto(new.org_id, new.fecha);',
  'perform app.exigir_periodo_asiento(new.org_id, new.fecha, new.tipo, new.revierte_a);');
select pg_temp.parchar('app.insertar_asiento(date,app.tipo_asiento,text,uuid,jsonb,uuid)', 'perform app.exigir_periodo_abierto(v_org, p_fecha);',
  'perform app.exigir_periodo_asiento(v_org, p_fecha, p_tipo, p_revierte_a);');

-- Solo el tipo del valor inicial: el revisor de la base lo marcaba y dejaba en rojo las pruebas de GitHub.
select pg_temp.parchar('public.guardar_cuentas_traspaso_fondo(text,text)', 'v_clases text[] := ''{}'';', 'v_clases text[] := array[]::text[];');
-- El cierre salda cada cuenta donde quedó, también si el plan de cuentas cambió durante el año: solo el que hace cerrar_gestion.
select pg_temp.parchar('app.asiento_linea_validar()', 'if not (v_rev or v_a.tipo = ''traspaso_plan'') and v_c.plan_id',
  'if not (v_rev or v_a.tipo = ''traspaso_plan'' or (v_a.tipo = ''cierre'' and exists (
         select 1 from app.gestion g where g.org_id = new.org_id and g.fecha_fin = v_a.fecha and g.etapa = ''validada''))) and v_c.plan_id');

-- Lo que se aprueba es lo que se revisó: el nombre y el rubro de las cuentas salen en los estados.
select pg_temp.parchar('public.renombrar_cuenta(uuid,text,text)', '  perform app.bloquear_plan(v_plan_id);', '  perform app.bloquear_plan(v_plan_id);
  if exists (select 1 from app.gestion g where g.org_id = v_org and g.etapa = ''en_revision'') then
    raise exception ''Hay una gestión en revisión: los nombres y los rubros de las cuentas no cambian hasta que se apruebe o se devuelva a ajustes.'' using errcode = ''P0001'';
  end if;');

-- Orden de candados: el periodo y después su gestión, como en las funciones de abajo.
create function app.periodo_gestion_cerrada() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_g app.gestion;
begin
  select * into v_g from app.gestion g where g.org_id = new.org_id and g.id = new.gestion_id for share;
  if v_g.etapa not in ('abierta', 'en_ajustes') then
    raise exception 'La gestión % está %: sus meses no se reabren. Primero hay que devolverla a ajustes, en Cierre de gestión.', v_g.anio, app.etapa_texto(v_g.etapa)
      using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.periodo_gestion_cerrada() from public, anon, authenticated;
create trigger periodo_gestion_cerrada before update of estado on app.periodo for each row
  when (old.estado = 'cerrado' and new.estado <> 'cerrado') execute function app.periodo_gestion_cerrada();

-- Las notas son parte de lo que se revisa.
create function app.nota_gestion_cerrada() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_f app.eeff_nota := case when tg_op = 'DELETE' then old else new end;
  v_etapa text;
begin
  select g.etapa into v_etapa from app.gestion g where g.org_id = v_f.org_id and g.anio = v_f.gestion for share;
  if v_etapa not in ('abierta', 'en_ajustes') then
    raise exception 'La gestión % está %: sus notas no se cambian. Primero hay que devolverla a ajustes, en Cierre de gestión.', v_f.gestion, app.etapa_texto(v_etapa)
      using errcode = 'P0001';
  end if;
  return v_f;
end $$;
revoke execute on function app.nota_gestion_cerrada() from public, anon, authenticated;
create trigger nota_gestion_cerrada before insert or update or delete on app.eeff_nota for each row execute function app.nota_gestion_cerrada();

-- ---------------------------------------------------------------- cuentas y tipos de ajuste
alter table app.org add column cierre_resultado text, add column cierre_excedente text, add column cierre_deficit text,
  add constraint org_cierre_cuentas check (num_nonnulls(cierre_resultado, cierre_excedente, cierre_deficit) in (0, 3));

create function public.guardar_cuentas_cierre(p_resultado text, p_excedente text, p_deficit text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_cod text;
  v_c app.cuenta;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan_compartido(v_org);
  foreach v_cod in array array[p_resultado, p_excedente, p_deficit] loop
    select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and c.codigo = v_cod;
    if not found then
      raise exception 'elige las tres cuentas del cierre, de la lista' using errcode = 'P0001';
    end if;
    if not v_c.imputable or not v_c.activa or v_c.clase <> 'patrimonio' or v_c.moneda <> 'BOB' or v_c.requiere_auxiliar or app.cuenta_reservada(v_org, v_cod) is not null then
      raise exception 'la cuenta % no sirve para el cierre: tiene que ser de patrimonio, en bolivianos, activa y sin persona', v_cod using errcode = 'P0001';
    end if;
  end loop;
  if p_resultado in (p_excedente, p_deficit) then
    raise exception 'el resultado de la gestión lleva una cuenta distinta de las acumuladas' using errcode = 'P0001';
  end if;
  update app.org set cierre_resultado = p_resultado, cierre_excedente = p_excedente, cierre_deficit = p_deficit where id = v_org;
end $$;

select pg_temp.parchar('app.cuenta_usos(uuid,text)', '    union
    select ''el arqueo de caja (faltantes y sobrantes)''', '    union
    select ''el cierre de gestión'' from app.org o where o.id = p_org and p_codigo in (o.cierre_resultado, o.cierre_excedente, o.cierre_deficit)
    union
    select ''el arqueo de caja (faltantes y sobrantes)''');

-- Los tipos del lineamiento V1.1. Sin fila en app.ajuste_tipo vale lo de aquí: inflación y mantenimiento de valor empiezan apagados.
create function app.ajuste_tipos() returns table (tipo text, orden int, activo boolean) language sql immutable set search_path = '' as $$
  values ('depreciacion', 1, true), ('amortizacion', 2, true), ('cambio', 3, true), ('inventario', 4, true), ('devengamiento', 5, true), ('laboral', 6, true),
         ('incobrables', 7, true), ('reclasificacion', 8, true), ('otro', 9, true), ('valor', 10, false), ('inflacion', 11, false)
$$;
revoke execute on function app.ajuste_tipos() from public, anon, authenticated;

create table app.ajuste_tipo (
  org_id uuid not null references app.org (id),
  tipo text not null,
  activo boolean not null,
  desde date not null,
  motivo text not null,
  primary key (org_id, tipo)
);
alter table app.ajuste_tipo enable row level security;
revoke all on app.ajuste_tipo from public, anon, authenticated;
comment on table app.ajuste_tipo is 'bitacora:{"modulo":"Contabilidad","nombre":"Tipo de ajuste de cierre","registro":["tipo"]}';
select app.auditar_tabla('app.ajuste_tipo');

create function public.guardar_ajuste_tipo(p_tipo text, p_activo boolean, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_activo is null or not exists (select 1 from app.ajuste_tipos() t where t.tipo = p_tipo) then
    raise exception 'ese tipo de ajuste no existe' using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'motivo', 200, true);
  insert into app.ajuste_tipo (org_id, tipo, activo, desde, motivo) values (v_org, p_tipo, p_activo, app.hoy(v_org), v_motivo)
  on conflict (org_id, tipo) do update set activo = excluded.activo, desde = excluded.desde, motivo = excluded.motivo;
end $$;

-- Qué asientos son ajustes de cierre. Los demás cuentan en el balance preliminar.
create table app.ajuste_cierre (
  org_id uuid not null references app.org (id),
  asiento_id uuid primary key,
  tipo text not null,
  foreign key (org_id, asiento_id) references app.asiento (org_id, id)
);
create index ajuste_cierre_org on app.ajuste_cierre (org_id);
alter table app.ajuste_cierre enable row level security;
revoke all on app.ajuste_cierre from public, anon, authenticated;
comment on table app.ajuste_cierre is 'bitacora:{"modulo":"Contabilidad","nombre":"Asiento marcado como ajuste de cierre","registro":["asiento_id","tipo"]}';
select app.auditar_tabla('app.ajuste_cierre');
select pg_temp.parchar('app.bitacora_nombre(uuid,text,text)', '    when ''obligacion_id'' then',
  '    when ''asiento_id'' then (select ''N.º '' || x.numero || '' del '' || to_char(x.fecha, ''DD/MM/YYYY'') from app.asiento x where x.org_id = p_org and x.id = v_id)
    when ''obligacion_id'' then');

select pg_temp.parchar('app.bitacora_texto(text)', '(''cerrado'', ''Cerrado''),', '(''cerrado'', ''Cerrado''), (''abierta'', ''Abierta''), (''validada'', ''Validada''), (''cerrada'', ''Cerrada''),');

-- ---------------------------------------------------------------- lo aprobado y lo emitido
create table app.eeff_version (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  gestion int not null,
  numero int not null,
  firmante text not null,
  matricula text not null,
  aprobada_por uuid not null default auth.uid() references auth.users (id),
  aprobada_en timestamptz not null default now(),
  anulada_en timestamptz, -- se devolvió a ajustes, o se reabrió la gestión, sin haberse emitido
  emitida_por uuid references auth.users (id),
  emitida_en timestamptz,
  unique (org_id, gestion, numero),
  unique (org_id, id),
  foreign key (org_id, gestion) references app.gestion (org_id, anio),
  check ((emitida_por is null) = (emitida_en is null)),
  check (anulada_en is null or emitida_en is null)
);
create unique index eeff_version_espera on app.eeff_version (org_id, gestion) where anulada_en is null and emitida_en is null;
alter table app.eeff_version enable row level security;
revoke all on app.eeff_version from public, anon, authenticated;
comment on table app.eeff_version is 'bitacora:{"modulo":"Contabilidad","nombre":"Estados financieros aprobados","registro":["gestion","numero"]}';
select app.auditar_tabla('app.eeff_version');

-- Aparte y sin bitácora: la contadora lee la bitácora y no debe recibir por ahí el detalle de los estados.
create table app.eeff_contenido (
  org_id uuid not null references app.org (id),
  version_id uuid primary key,
  contenido jsonb not null,
  foreign key (org_id, version_id) references app.eeff_version (org_id, id)
);
create index eeff_contenido_org on app.eeff_contenido (org_id);
alter table app.eeff_contenido enable row level security;
revoke all on app.eeff_contenido from public, anon, authenticated;
create trigger inmutable before update or delete on app.eeff_contenido for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.eeff_contenido for each statement execute function app.libro_inmutable();
alter table app.eeff_contenido enable always trigger inmutable;
alter table app.eeff_contenido enable always trigger inmutable_truncar;

create table app.eeff_observacion (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  gestion int not null,
  texto text not null,
  creada_por uuid not null default auth.uid() references auth.users (id),
  creada_en timestamptz not null default now(),
  respuesta text,
  respondida_en timestamptz,
  resuelta_en timestamptz,
  foreign key (org_id, gestion) references app.gestion (org_id, anio)
);
create index eeff_observacion_gestion on app.eeff_observacion (org_id, gestion);
alter table app.eeff_observacion enable row level security;
revoke all on app.eeff_observacion from public, anon, authenticated;
comment on table app.eeff_observacion is 'bitacora:{"modulo":"Contabilidad","nombre":"Observación a los estados financieros","registro":["gestion","texto"]}';
select app.auditar_tabla('app.eeff_observacion');

create table app.gestion_cierre (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  gestion int not null,
  version_id uuid not null,
  asiento_id uuid,  -- nulo si no hubo ingresos ni gastos
  traslado_id uuid, -- nulo si el resultado fue cero
  cerrada_por uuid not null default auth.uid() references auth.users (id),
  cerrada_en timestamptz not null default now(),
  reabierta_en timestamptz,
  foreign key (org_id, gestion) references app.gestion (org_id, anio),
  foreign key (org_id, version_id) references app.eeff_version (org_id, id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, traslado_id) references app.asiento (org_id, id)
);
create unique index gestion_cierre_vigente on app.gestion_cierre (org_id, gestion) where reabierta_en is null;
alter table app.gestion_cierre enable row level security;
revoke all on app.gestion_cierre from public, anon, authenticated;
comment on table app.gestion_cierre is 'bitacora:{"modulo":"Contabilidad","nombre":"Cierre de gestión","registro":["gestion"]}';
select app.auditar_tabla('app.gestion_cierre');

-- ---------------------------------------------------------------- pasar de etapa
-- Toma los meses y después la gestión, y exige la etapa de la que se parte: repetir un paso ya dado lo dice, sin hacerlo dos veces.
create function app.gestion_tomar(p_org uuid, p_anio int, p_etapas text[]) returns app.gestion
language plpgsql security definer set search_path = '' as $$
declare
  v_g app.gestion;
begin
  perform 1 from app.periodo p join app.gestion g on g.org_id = p.org_id and g.id = p.gestion_id
  where p.org_id = p_org and g.anio = p_anio order by p.fecha_inicio for share of p;
  select * into v_g from app.gestion g where g.org_id = p_org and g.anio = p_anio for update;
  if not found then
    raise exception 'La gestión % no está abierta en el sistema.', p_anio using errcode = 'P0002';
  end if;
  if v_g.etapa <> all (p_etapas) then
    raise exception 'La gestión % está %: ese paso ya no corresponde. Recarga la página.', p_anio, app.etapa_texto(v_g.etapa) using errcode = 'P0001', hint = 'recargar';
  end if;
  return v_g;
end $$;
revoke execute on function app.gestion_tomar(uuid, int, text[]) from public, anon, authenticated;

-- Lo que falta para enviar la gestión a revisión, en frases para la pantalla.
create function app.gestion_faltas(p_org uuid, p_anio int) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare
  v_g app.gestion;
  v_n int;
  v_faltas text[] := array[]::text[];
begin
  select * into v_g from app.gestion g where g.org_id = p_org and g.anio = p_anio;
  if app.hoy(p_org) < v_g.fecha_fin then
    return array[format('La gestión termina el %s.', to_char(v_g.fecha_fin, 'DD/MM/YYYY'))];
  end if;
  select count(*) into v_n from app.gestion g where g.org_id = p_org and g.anio < p_anio and g.etapa <> 'cerrada';
  if v_n > 0 then
    v_faltas := v_faltas || 'Hay una gestión anterior sin cerrar.'::text;
  end if;
  select count(*) into v_n from app.operacion_pendiente o where o.org_id = p_org and o.fecha between v_g.fecha_inicio and v_g.fecha_fin;
  if v_n > 0 then
    v_faltas := v_faltas || (case v_n when 1 then '1 operación no tiene' else v_n || ' operaciones no tienen' end || ' asiento contable.');
  end if;
  select count(*) into v_n from app.periodo p where p.org_id = p_org and p.gestion_id = v_g.id and p.estado <> 'cerrado';
  if v_n > 0 then
    v_faltas := v_faltas || (case v_n when 1 then 'Falta cerrar 1 mes' else format('Faltan cerrar %s meses', v_n) end || ' de la gestión.');
  end if;
  v_n := (public.conciliacion(v_g.fecha_fin) ->> 'diferencias')::int;
  if v_n > 0 then
    v_faltas := v_faltas || (case v_n when 1 then '1 cuenta no coincide' else v_n || ' cuentas no coinciden' end || ' con su detalle de socios, deudas, materiales o cajas.');
  end if;
  return v_faltas;
end $$;
revoke execute on function app.gestion_faltas(uuid, int) from public, anon, authenticated;

create function public.iniciar_ajustes(p_anio int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.gestion;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_g := app.gestion_tomar(v_org, p_anio, array['abierta']);
  if app.hoy(v_org) < v_g.fecha_fin then
    raise exception 'Los ajustes de cierre empiezan el último día de la gestión, el %.', to_char(v_g.fecha_fin, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  update app.gestion set etapa = 'en_ajustes' where id = v_g.id;
end $$;

-- p_tipo nulo: deja de ser un ajuste de cierre.
create function public.marcar_ajuste_cierre(p_asiento uuid, p_tipo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_a app.asiento;
  v_anio int;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_a from app.asiento a where a.org_id = v_org and a.id = p_asiento and a.tipo = 'ajuste' and a.operacion_id is null and a.revierte_a is null;
  if not found then
    raise exception 'Solo un asiento de ajuste se marca como ajuste de cierre.' using errcode = 'P0001';
  end if;
  select g.anio into v_anio from app.gestion g where g.org_id = v_org and v_a.fecha between g.fecha_inicio and g.fecha_fin;
  perform app.gestion_tomar(v_org, v_anio, array['abierta', 'en_ajustes']);
  if p_tipo is null then
    delete from app.ajuste_cierre c where c.org_id = v_org and c.asiento_id = p_asiento;
    return;
  end if;
  if not coalesce((select coalesce(s.activo, t.activo) from app.ajuste_tipos() t left join app.ajuste_tipo s on s.org_id = v_org and s.tipo = t.tipo where t.tipo = p_tipo), false) then
    raise exception 'Ese tipo de ajuste está apagado. Se habilita en Configuración, Cierre de gestión.' using errcode = 'P0001';
  end if;
  insert into app.ajuste_cierre (org_id, asiento_id, tipo) values (v_org, p_asiento, p_tipo)
  on conflict (asiento_id) do update set tipo = excluded.tipo;
end $$;

create function public.enviar_a_revision(p_anio int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.gestion;
  v_faltas text[];
begin
  perform app.exigir_rol('ADM', 'CON');
  v_g := app.gestion_tomar(v_org, p_anio, array['en_ajustes']);
  v_faltas := app.gestion_faltas(v_org, p_anio);
  if v_faltas <> '{}' then
    raise exception 'Todavía no se puede enviar a revisión. %', array_to_string(v_faltas, ' ') using errcode = 'P0001';
  end if;
  update app.gestion set etapa = 'en_revision' where id = v_g.id;
end $$;

create function public.observar_eeff(p_anio int, p_texto text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_texto text;
begin
  perform app.exigir_rol('ADM');
  v_texto := app.obl_texto(to_jsonb(p_texto), 'observación', 1000, true);
  perform app.gestion_tomar(v_org, p_anio, array['en_revision']);
  insert into app.eeff_observacion (org_id, gestion, texto) values (v_org, p_anio, v_texto);
end $$;

create function public.responder_observacion(p_id uuid, p_respuesta text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_r text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_r := app.obl_texto(to_jsonb(p_respuesta), 'respuesta', 1000, true);
  update app.eeff_observacion o set respuesta = v_r, respondida_en = now() where o.org_id = v_org and o.id = p_id and o.resuelta_en is null;
  if not found then
    raise exception 'Esa observación ya está resuelta. Recarga la página.' using errcode = 'P0001', hint = 'recargar';
  end if;
end $$;

create function public.resolver_observacion(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM');
  update app.eeff_observacion o set resuelta_en = now() where o.org_id = v_org and o.id = p_id and o.resuelta_en is null;
  if not found then
    raise exception 'Esa observación ya está resuelta. Recarga la página.' using errcode = 'P0001', hint = 'recargar';
  end if;
end $$;

-- Desde la revisión o ya aprobada: la aprobación queda sin efecto.
create function public.devolver_a_ajustes(p_anio int, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.gestion;
begin
  perform app.exigir_rol('ADM');
  perform set_config('app.motivo', app.obl_texto(to_jsonb(p_motivo), 'motivo', 300, true), true);
  v_g := app.gestion_tomar(v_org, p_anio, array['en_revision', 'validada']);
  update app.eeff_version set anulada_en = now() where org_id = v_org and gestion = p_anio and anulada_en is null and emitida_en is null;
  update app.gestion set etapa = 'en_ajustes' where id = v_g.id;
end $$;

-- Firma una persona, con su nombre y matrícula, no la empresa.
create function public.aprobar_eeff(p_anio int, p_firmante text, p_matricula text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.gestion;
  v_firmante text;
  v_matricula text;
  v_e jsonb;
  v_flujo jsonb;
  v_pat jsonb;
  v_id uuid;
begin
  perform app.exigir_rol('ADM');
  v_firmante := app.obl_texto(to_jsonb(p_firmante), 'nombre de quien firma', 120, true);
  v_matricula := app.obl_texto(to_jsonb(p_matricula), 'matrícula profesional', 40, true);
  v_g := app.gestion_tomar(v_org, p_anio, array['en_revision']);
  if exists (select 1 from app.eeff_observacion o where o.org_id = v_org and o.gestion = p_anio and o.resuelta_en is null) then
    raise exception 'Hay observaciones sin resolver: márcalas como resueltas o devuelve la gestión a ajustes.' using errcode = 'P0001';
  end if;
  v_e := public.estados_financieros(v_g.fecha_fin);
  v_flujo := public.flujo_efectivo(v_g.fecha_fin);
  v_pat := public.cambios_patrimonio(v_g.fecha_fin);
  if not ((v_e ->> 'cuadra')::boolean and (v_flujo ->> 'cuadra')::boolean and (v_pat ->> 'final')::numeric = (v_e #>> '{patrimonio,total}')::numeric) then
    raise exception 'Los estados financieros no cuadran entre sí: no se pueden aprobar. Avisa a soporte.' using errcode = 'P0001';
  end if;
  insert into app.eeff_version (org_id, gestion, numero, firmante, matricula)
  values (v_org, p_anio, coalesce((select max(v.numero) from app.eeff_version v where v.org_id = v_org and v.gestion = p_anio), 0) + 1, v_firmante, v_matricula)
  returning id into v_id;
  insert into app.eeff_contenido (org_id, version_id, contenido) values (v_org, v_id, jsonb_build_object('estados', v_e, 'flujo', v_flujo,
    'patrimonio', v_pat, 'notas', public.notas_eeff(p_anio), 'org', (select o.nombre from app.org o where o.id = v_org)));
  update app.gestion set etapa = 'validada' where id = v_g.id;
end $$;

-- ---------------------------------------------------------------- cierre y apertura
create function app.cuenta_cierre(p_org uuid, p_codigo text, p_fecha date) returns uuid
language plpgsql set search_path = '' as $$
declare
  v_id uuid;
begin
  select c.id into v_id from app.cuenta c where c.org_id = p_org and c.plan_id = app.plan_vigente(p_org, p_fecha) and c.codigo = p_codigo;
  if v_id is null then
    raise exception 'La cuenta % del cierre no está en el plan de cuentas vigente al %. Créala en ese plan o elige otra en Configuración, Cierre de gestión.', p_codigo, to_char(p_fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  return v_id;
end $$;
revoke execute on function app.cuenta_cierre(uuid, text, date) from public, anon, authenticated;

create function public.cerrar_gestion(p_anio int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.gestion;
  v_o app.org;
  v_version uuid;
  v_aprobado numeric;
  v_lineas jsonb;
  v_res numeric;
  v_saldo numeric;
  v_dia date;
  v_asiento uuid;
  v_traslado uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan_compartido(v_org);
  v_g := app.gestion_tomar(v_org, p_anio, array['validada']);
  if app.hoy(v_org) <= v_g.fecha_fin then
    raise exception 'La gestión se cierra desde el %.', to_char(v_g.fecha_fin + 1, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select * into v_o from app.org o where o.id = v_org;
  if v_o.cierre_resultado is null then
    raise exception 'Antes de cerrar, elige las cuentas del cierre en Configuración, Cierre de gestión.' using errcode = 'P0001';
  end if;
  select v.id, (c.contenido #>> '{estados,patrimonio,resultado_gestion}')::numeric + (c.contenido #>> '{estados,patrimonio,resultado_anterior}')::numeric into strict v_version, v_aprobado
  from app.eeff_version v join app.eeff_contenido c on c.org_id = v.org_id and c.version_id = v.id
  where v.org_id = v_org and v.gestion = p_anio and v.anulada_en is null and v.emitida_en is null;

  -- Una línea por cuenta, fondo y persona (si la cuenta la exige), al revés de su saldo.
  -- shortcut: una cuenta de resultado en dólares se salda solo en bolivianos; el plan no tiene ninguna. Si se crea una, llevar también sus dólares.
  select jsonb_agg(jsonb_build_object('n', x.n, 'cuenta_id', x.cuenta_id, 'debe', greatest(-x.saldo, 0), 'haber', greatest(x.saldo, 0), 'centro_costo_id', x.centro_costo_id,
           'persona_id', x.persona_id, 'importe_me', case when x.moneda = 'USD' then 0 end, 'tc', case when x.moneda = 'USD' then 1 end)), -sum(x.saldo)
    into v_lineas, v_res
  from (select l.cuenta_id, c.moneda, l.centro_costo_id, case when c.requiere_auxiliar then l.persona_id end as persona_id, sum(l.debe - l.haber) as saldo,
               row_number() over (order by c.codigo collate "C", l.centro_costo_id, case when c.requiere_auxiliar then l.persona_id end)::int as n
        from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
        where l.org_id = v_org and a.fecha <= v_g.fecha_fin and c.clase in ('ingreso', 'gasto')
        group by l.cuenta_id, c.codigo, c.moneda, l.centro_costo_id, 4 having sum(l.debe - l.haber) <> 0) x;
  v_res := coalesce(v_res, 0);
  if v_res <> v_aprobado then
    raise exception 'El resultado del libro (%) no es el aprobado (%): no se cerró. Avisa a soporte.', v_res, v_aprobado using errcode = 'P0001';
  end if;
  if v_lineas is not null then
    if v_res <> 0 then
      v_lineas := v_lineas || jsonb_build_object('n', jsonb_array_length(v_lineas) + 1, 'debe', greatest(-v_res, 0), 'haber', greatest(v_res, 0), 'cuenta_id',
        app.cuenta_cierre(v_org, v_o.cierre_resultado, v_g.fecha_fin));
    end if;
    v_asiento := app.insertar_asiento(v_g.fecha_fin, 'cierre', 'Cierre de ingresos y gastos de la gestión ' || p_anio, null, v_lineas);
  end if;

  -- Traslado al año siguiente: el 1 de enero o, si enero ya se cerró, el primer día del primer mes abierto. Un mes cerrado no cambia.
  -- Nunca más allá de ese año: el cierre siguiente volvería a trasladar este resultado.
  select coalesce(sum(l.haber - l.debe), 0) into v_saldo
  from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = v_org and a.fecha <= v_g.fecha_fin and c.codigo = v_o.cierre_resultado and c.clase = 'patrimonio';
  if v_saldo <> 0 then
    select min(p.fecha_inicio) into v_dia from app.periodo p
    where p.org_id = v_org and p.fecha_inicio > v_g.fecha_fin and p.fecha_fin <= (v_g.fecha_fin + interval '1 year')::date and p.fecha_inicio <= app.hoy(v_org) and p.estado = 'abierto';
    if v_dia is null then
      raise exception 'No hay un mes abierto de la gestión % para trasladar el resultado: abre esa gestión o reabre uno de sus meses.', p_anio + 1 using errcode = 'P0001';
    end if;
    perform app.cuenta_cierre(v_org, x.codigo, v_dia)
    from (values (v_o.cierre_resultado), (case when v_saldo > 0 then v_o.cierre_excedente else v_o.cierre_deficit end)) x (codigo);
    v_traslado := app.crear_asiento(v_dia, 'apertura', 'Traslado del resultado de la gestión ' || p_anio || ' a resultados acumulados', jsonb_build_array(
      jsonb_strip_nulls(jsonb_build_object('cuenta', v_o.cierre_resultado, 'debe', case when v_saldo > 0 then v_saldo end, 'haber', case when v_saldo < 0 then -v_saldo end)),
      jsonb_strip_nulls(jsonb_build_object('cuenta', case when v_saldo > 0 then v_o.cierre_excedente else v_o.cierre_deficit end,
        'haber', case when v_saldo > 0 then v_saldo end, 'debe', case when v_saldo < 0 then -v_saldo end))));
  end if;
  insert into app.gestion_cierre (org_id, gestion, version_id, asiento_id, traslado_id) values (v_org, p_anio, v_version, v_asiento, v_traslado);
  update app.gestion set etapa = 'cerrada' where id = v_g.id;
end $$;

-- Excepcional: revierte el cierre y su traslado. Lo emitido no cambia; al corregir se aprueba y emite otra versión.
create function public.reabrir_gestion(p_anio int, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.gestion;
  v_c app.gestion_cierre;
  v_motivo text;
  v_dia date;
begin
  perform app.exigir_rol('ADM');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'motivo', 300, true);
  perform app.bloquear_plan_compartido(v_org);
  v_g := app.gestion_tomar(v_org, p_anio, array['cerrada']);
  if exists (select 1 from app.gestion g where g.org_id = v_org and g.anio > p_anio and g.etapa not in ('abierta', 'en_ajustes')) then
    raise exception 'La gestión siguiente ya está en revisión o cerrada: primero hay que devolverla a ajustes.' using errcode = 'P0001';
  end if;
  perform set_config('app.motivo', v_motivo, true);
  select * into strict v_c from app.gestion_cierre c where c.org_id = v_org and c.gestion = p_anio and c.reabierta_en is null for update;
  if v_c.asiento_id is not null then
    perform app.revertir_asiento(v_c.asiento_id, v_g.fecha_fin, 'Reapertura de la gestión ' || p_anio || ': ' || v_motivo);
  end if;
  if v_c.traslado_id is not null then
    select min(greatest(p.fecha_inicio, a.fecha)) into v_dia from app.periodo p join app.asiento a on a.org_id = p.org_id and a.id = v_c.traslado_id
    where p.org_id = v_org and p.fecha_fin >= a.fecha and p.fecha_fin <= (v_g.fecha_fin + interval '1 year')::date and p.fecha_inicio <= app.hoy(v_org) and p.estado = 'abierto';
    if v_dia is null then
      raise exception 'No hay un mes abierto de la gestión % para revertir el traslado del resultado: reabre uno de sus meses.', p_anio + 1 using errcode = 'P0001';
    end if;
    perform app.revertir_asiento(v_c.traslado_id, v_dia, 'Reapertura de la gestión ' || p_anio || ': ' || v_motivo);
  end if;
  update app.gestion_cierre set reabierta_en = now() where id = v_c.id;
  update app.eeff_version set anulada_en = now() where org_id = v_org and gestion = p_anio and anulada_en is null and emitida_en is null;
  update app.gestion set etapa = 'en_ajustes' where id = v_g.id;
end $$;

create function public.emitir_eeff(p_anio int) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
begin
  perform app.exigir_rol('ADM');
  perform app.gestion_tomar(v_org, p_anio, array['cerrada']);
  update app.eeff_version v set emitida_por = auth.uid(), emitida_en = now()
  where v.org_id = v_org and v.gestion = p_anio and v.anulada_en is null and v.emitida_en is null returning v.id into v_id;
  if v_id is null then
    raise exception 'La versión aprobada ya se emitió. Recarga la página.' using errcode = 'P0001', hint = 'recargar';
  end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------- lectura
-- La única salida de los estados definitivos: solo lo emitido y solo para quien los emite.
create function public.eeff_emitido(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_r jsonb;
begin
  perform app.exigir_rol('ADM');
  select c.contenido || jsonb_build_object('gestion', v.gestion, 'numero', v.numero, 'firmante', v.firmante, 'matricula', v.matricula, 'aprobada_en', v.aprobada_en, 'emitida_en', v.emitida_en,
           'reemplazada_por', (select min(z.numero) from app.eeff_version z where z.org_id = v_org and z.gestion = v.gestion and z.numero > v.numero and z.emitida_en is not null))
    into v_r
  from app.eeff_version v join app.eeff_contenido c on c.org_id = v.org_id and c.version_id = v.id
  where v.org_id = v_org and v.id = p_id and v.emitida_en is not null;
  if v_r is null then
    raise exception 'Esos estados financieros no existen o todavía no se emitieron.' using errcode = 'P0002';
  end if;
  return v_r;
end $$;

create function public.cierre_gestion(p_anio int default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_g app.gestion;
  v_o app.org;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  -- Sin año: la gestión más antigua sin cerrar.
  select * into v_g from app.gestion g where g.org_id = v_org and (g.anio = p_anio or p_anio is null and g.etapa <> 'cerrada') order by g.anio limit 1;
  if not found then
    select * into v_g from app.gestion g where g.org_id = v_org order by g.anio desc limit 1;
  end if;
  if v_g.id is null then
    return jsonb_build_object('anio', null, 'anios', '[]'::jsonb);
  end if;
  select * into v_o from app.org o where o.id = v_org;
  return jsonb_build_object(
    'hoy', v_hoy, 'anio', v_g.anio, 'fin', v_g.fecha_fin, 'etapa', v_g.etapa,
    'anios', (select jsonb_agg(g.anio order by g.anio) from app.gestion g where g.org_id = v_org),
    'faltas', case when v_g.etapa in ('abierta', 'en_ajustes') then to_jsonb(app.gestion_faltas(v_org, v_g.anio)) else '[]'::jsonb end,
    'cuentas', v_o.cierre_resultado is not null,
    'tipos', (select jsonb_agg(t.tipo order by t.orden) from app.ajuste_tipos() t left join app.ajuste_tipo s on s.org_id = v_org and s.tipo = t.tipo where coalesce(s.activo, t.activo)),
    -- Los del último día y los ya marcados. Un ajuste de otra fecha se marca desde ese mes si hace falta.
    'ajustes', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'numero', a.numero, 'fecha', a.fecha, 'glosa', a.glosa, 'tipo', c.tipo,
                         'importe', (select sum(l.debe) from app.asiento_linea l where l.org_id = v_org and l.asiento_id = a.id),
                         'anulado', exists (select 1 from app.asiento r where r.org_id = v_org and r.revierte_a = a.id and r.fecha <= v_g.fecha_fin)) order by a.numero), '[]'::jsonb)
                from app.asiento a left join app.ajuste_cierre c on c.org_id = a.org_id and c.asiento_id = a.id
                where a.org_id = v_org and a.tipo = 'ajuste' and a.operacion_id is null and a.revierte_a is null
                  and a.fecha between v_g.fecha_inicio and v_g.fecha_fin and (a.fecha = v_g.fecha_fin or c.tipo is not null)),
    'observaciones', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'texto', o.texto, 'creada_en', o.creada_en, 'respuesta', o.respuesta, 'respondida_en', o.respondida_en, 'resuelta_en', o.resuelta_en)
                               order by o.creada_en, o.id), '[]'::jsonb) from app.eeff_observacion o where o.org_id = v_org and o.gestion = v_g.anio),
    'versiones', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'numero', v.numero, 'firmante', v.firmante, 'matricula', v.matricula, 'aprobada_en', v.aprobada_en,
                           'anulada_en', v.anulada_en, 'emitida_en', v.emitida_en) order by v.numero desc), '[]'::jsonb) from app.eeff_version v where v.org_id = v_org and v.gestion = v_g.anio),
    'cierre', (select jsonb_build_object('cerrada_en', c.cerrada_en,
                        'asiento', (select jsonb_build_object('id', a.id, 'numero', a.numero, 'fecha', a.fecha) from app.asiento a where a.org_id = v_org and a.id = c.asiento_id),
                        'traslado', (select jsonb_build_object('id', a.id, 'numero', a.numero, 'fecha', a.fecha, 'importe', (select sum(l.debe) from app.asiento_linea l where l.org_id = v_org and l.asiento_id = a.id))
                                     from app.asiento a where a.org_id = v_org and a.id = c.traslado_id))
               from app.gestion_cierre c where c.org_id = v_org and c.gestion = v_g.anio and c.reabierta_en is null));
end $$;

-- Balance preliminar, ajustes y balance ajustado por cuenta, en Debe menos Haber. No cuenta el asiento de cierre.
create function public.balance_ajustado(p_anio int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_g app.gestion;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_g from app.gestion g where g.org_id = v_org and g.anio = p_anio;
  if not found then
    raise exception 'La gestión % no está abierta en el sistema.', p_anio using errcode = 'P0002';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('codigo', x.codigo, 'nombre', x.nombre, 'preliminar', x.preliminar, 'debe', x.debe, 'haber', x.haber, 'ajustado', x.preliminar + x.debe - x.haber)
                    order by x.codigo collate "C") filter (where x.preliminar <> 0 or x.debe <> 0 or x.haber <> 0), '[]'::jsonb)
    from (select c.codigo, max(c.nombre) as nombre, coalesce(sum(l.debe - l.haber) filter (where j.asiento_id is null), 0) as preliminar,
                 coalesce(sum(l.debe) filter (where j.asiento_id is not null), 0) as debe, coalesce(sum(l.haber) filter (where j.asiento_id is not null), 0) as haber
          from app.asiento_linea l
          join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
          join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
          left join (app.ajuste_cierre j join app.asiento o on o.org_id = j.org_id and o.id = j.asiento_id and o.fecha >= v_g.fecha_inicio) on j.org_id = a.org_id and j.asiento_id = coalesce(a.revierte_a, a.id)
          where l.org_id = v_org and a.fecha <= v_g.fecha_fin and not (a.tipo = 'cierre' and a.fecha >= v_g.fecha_inicio)
          group by c.codigo) x);
end $$;

create function public.cierre_gestion_configuracion() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return (select jsonb_build_object('resultado', o.cierre_resultado, 'excedente', o.cierre_excedente, 'deficit', o.cierre_deficit,
    'cuentas', (select coalesce(jsonb_agg(jsonb_build_object('codigo', c.codigo, 'nombre', c.nombre) order by c.codigo collate "C"), '[]'::jsonb) from app.cuenta c
                where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and c.clase = 'patrimonio' and c.imputable and c.activa and c.moneda = 'BOB' and not c.requiere_auxiliar),
    'tipos', (select jsonb_agg(jsonb_build_object('tipo', t.tipo, 'activo', coalesce(s.activo, t.activo), 'desde', s.desde, 'motivo', s.motivo) order by t.orden)
              from app.ajuste_tipos() t left join app.ajuste_tipo s on s.org_id = v_org and s.tipo = t.tipo))
    from app.org o where o.id = v_org);
end $$;

do $$
declare
  f regprocedure;
begin
  foreach f in array array['public.guardar_cuentas_cierre(text,text,text)', 'public.guardar_ajuste_tipo(text,boolean,text)', 'public.iniciar_ajustes(int)', 'public.marcar_ajuste_cierre(uuid,text)',
    'public.enviar_a_revision(int)', 'public.observar_eeff(int,text)', 'public.responder_observacion(uuid,text)', 'public.resolver_observacion(uuid)', 'public.devolver_a_ajustes(int,text)',
    'public.aprobar_eeff(int,text,text)', 'public.cerrar_gestion(int)', 'public.reabrir_gestion(int,text)', 'public.emitir_eeff(int)', 'public.eeff_emitido(uuid)', 'public.cierre_gestion(int)',
    'public.balance_ajustado(int)', 'public.cierre_gestion_configuracion()']::regprocedure[] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

drop function pg_temp.parchar(regprocedure, text, text, int);
