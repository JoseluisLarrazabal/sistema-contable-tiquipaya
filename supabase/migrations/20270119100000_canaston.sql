-- CAN-01: requisitos y entrega del Canastón (contadora, 22-dic; docs/plan-canaston.md).
-- Lo reciben hoja de ruta y radiomóvil con el mínimo de semanas y con el titular al día: cuota sindical y Pro-Canastón de esa gestión
-- pagados (por socio) y ninguna multa pendiente. Camionetas y volquetas no.

-- ---------------------------------------------------------------- el requisito del concepto
-- Aparte de «uso»: un concepto con uso no se cobra en Otros ingresos. Varios conceptos pueden tener el mismo requisito.
alter table app.concepto add column requisito text constraint concepto_requisito_valor check (requisito in ('cuota_sindical', 'pro_canaston', 'multa'));

create function app.concepto_requisito_validar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.requisito is not null and (new.uso is not null or new.naturaleza not in ('ingreso_libre', 'ingreso_restringido')) then
    raise exception 'el concepto % es un requisito del Canastón: tiene que ser un ingreso sin uso especial. Quítale primero el requisito', new.codigo
      using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.concepto_requisito_validar() from public, anon, authenticated;
create trigger concepto_requisito_validar before insert or update on app.concepto for each row execute function app.concepto_requisito_validar();

create or replace view public.v_conceptos with (security_invoker = true) as
  select c.id, c.codigo, c.nombre, c.naturaleza, c.serie, f.codigo as fondo, c.exige_persona, c.activo,
         c.importe_libre, c.roles_habilitados,
         (select t.precio from app.tarifa t where t.org_id = c.org_id and t.concepto_id = c.id and not c.importe_libre
            and t.vigente_desde <= h.hoy order by t.vigente_desde desc limit 1) as precio_vigente,
         case when (select app.rol_actual()) in ('ADM', 'CON') then exists (
           select 1 from app.regla_contable r where r.reemplazada_en is null and r.org_id = c.org_id and r.concepto_id = c.id and r.vigente_desde <= h.hoy) end as tiene_regla,
         c.uso,
         c.precio_estable,
         c.requisito
  from app.concepto c
  left join app.centro_costo f on f.org_id = c.org_id and f.id = c.centro_costo_id
  join app.org o on o.id = c.org_id
  cross join lateral (select (now() at time zone o.zona_horaria)::date as hoy) h;

-- ---------------------------------------------------------------- tablas: marcas de pago previo y entregas
-- Ni se editan ni se borran: solo se anulan, una vez y con motivo.
create table app.requisito_previo (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  persona_id uuid not null,
  gestion int not null check (gestion between 2000 and 2200),
  requisito text not null check (requisito in ('cuota_sindical', 'pro_canaston')),
  motivo text not null check (btrim(motivo) <> '' and length(motivo) <= 300),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulado_por uuid references auth.users (id),
  anulado_at timestamptz,
  anulado_motivo text check (btrim(anulado_motivo) <> '' and length(anulado_motivo) <= 300),
  check ((anulado_at is null) = (anulado_motivo is null)),
  unique (org_id, id),
  foreign key (org_id, persona_id) references app.persona (org_id, id)
);
create unique index requisito_previo_vigente on app.requisito_previo (org_id, persona_id, requisito, gestion) where anulado_at is null;

create table app.canaston_entrega (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  vehiculo_id uuid not null,
  gestion int not null check (gestion between 2000 and 2200),
  persona_id uuid not null, -- el titular al entregar
  fecha date not null check (isfinite(fecha)),
  observacion text check (btrim(observacion) <> '' and length(observacion) <= 300),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulado_por uuid references auth.users (id),
  anulado_at timestamptz,
  anulado_motivo text check (btrim(anulado_motivo) <> '' and length(anulado_motivo) <= 300),
  check ((anulado_at is null) = (anulado_motivo is null)),
  unique (org_id, id),
  foreign key (org_id, vehiculo_id) references app.vehiculo (org_id, id),
  foreign key (org_id, persona_id) references app.persona (org_id, id)
);
-- Una entrega por vehículo y gestión, aunque el vehículo cambie de dueño.
create unique index canaston_entrega_vigente on app.canaston_entrega (org_id, vehiculo_id, gestion) where anulado_at is null;

create function app.solo_anular() returns trigger
language plpgsql set search_path = ''
as $$
declare
  v_anulacion constant text[] := array['anulado_por', 'anulado_at', 'anulado_motivo'];
begin
  if tg_op = 'UPDATE' then
    if old.anulado_at is null and new.anulado_at is not null and to_jsonb(new) - v_anulacion = to_jsonb(old) - v_anulacion then
      return new;
    end if;
  end if;
  raise exception 'esto no se edita ni se borra: se anula con motivo' using errcode = 'P0001';
end $$;
revoke execute on function app.solo_anular() from public, anon, authenticated;
create trigger inmutable before update or delete on app.requisito_previo for each row execute function app.solo_anular();
create trigger inmutable_truncar before truncate on app.requisito_previo for each statement execute function app.solo_anular();
create trigger inmutable before update or delete on app.canaston_entrega for each row execute function app.solo_anular();
create trigger inmutable_truncar before truncate on app.canaston_entrega for each statement execute function app.solo_anular();
alter table app.requisito_previo enable always trigger inmutable;
alter table app.requisito_previo enable always trigger inmutable_truncar;
alter table app.canaston_entrega enable always trigger inmutable;
alter table app.canaston_entrega enable always trigger inmutable_truncar;

comment on table app.requisito_previo is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Pago anterior al sistema (Canastón)","registro":["persona_id","gestion","requisito"]}';
comment on table app.canaston_entrega is 'bitacora:{"modulo":"Socios y vehículos","nombre":"Entrega del Canastón","registro":["vehiculo_id","gestion"]}';
select app.auditar_tabla('app.requisito_previo');
select app.auditar_tabla('app.canaston_entrega');

alter table app.requisito_previo enable row level security;
alter table app.canaston_entrega enable row level security;
grant select on app.requisito_previo, app.canaston_entrega to authenticated;
create policy requisito_previo_select on app.requisito_previo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
create policy canaston_entrega_select on app.canaston_entrega for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));

-- ---------------------------------------------------------------- la regla: qué está pagado y qué se debe
-- La única definición de «ya pagó»: un recibo vivo con un concepto de ese requisito, o una marca vigente (recibo null).
create view app.requisito_pagado with (security_invoker = true) as
  select o.org_id, o.persona_id, k.requisito, l.gestion, app.recibo_texto(o.serie, o.numero) as recibo
  from app.operacion o
  join app.operacion_linea l on l.org_id = o.org_id and l.operacion_id = o.id
  join app.concepto k on k.org_id = l.org_id and k.id = l.concepto_id
  where k.requisito in ('cuota_sindical', 'pro_canaston') and l.gestion is not null and o.sentido = 'entrada' and o.revierte_a is null
    and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)
  union all
  select p.org_id, p.persona_id, p.requisito, p.gestion, null
  from app.requisito_previo p where p.anulado_at is null;

create index operacion_persona on app.operacion (org_id, persona_id) where persona_id is not null;

-- Las cuentas que hoy abonan los conceptos de esos requisitos (la regla de entrada vigente de cada uno, por moneda).
create function app.cuentas_de_requisito(p_org uuid, p_requisitos text[]) returns setof text
language sql stable set search_path = ''
as $$
  select l.cuenta_codigo
  from app.concepto k
  cross join lateral (
    select distinct on (r.moneda) r.id from app.regla_contable r
    where r.org_id = k.org_id and r.concepto_id = k.id and r.sentido = 'entrada' and r.reemplazada_en is null and r.vigente_desde <= app.hoy(k.org_id)
    order by r.moneda, r.vigente_desde desc) r
  join app.regla_linea l on l.org_id = k.org_id and l.regla_id = r.id and l.lado = 'haber' and l.cuenta_codigo is not null
  where k.org_id = p_org and k.requisito = any (p_requisitos)
$$;
revoke execute on function app.cuentas_de_requisito(uuid, text[]) from public, anon, authenticated;

-- Las previas no guardan modalidad: solo se ve lo pagado en este sistema.
create function app.otra_modalidad(p_org uuid, p_vehiculo uuid, p_gestion int, p_cobra text) returns boolean
language sql stable set search_path = ''
as $$
  select exists (select 1 from app.kardex_hoja h
                 where p_cobra <> 'hoja' and h.org_id = p_org and h.vehiculo_id = p_vehiculo and h.gestion = p_gestion and h.anulada_por is null)
      or exists (select 1 from app.kardex_cobro c
                 where c.org_id = p_org and c.vehiculo_id = p_vehiculo and c.gestion = p_gestion and c.anulada_por is null
                   and case c.tipo when 'nivelacion' then 'hoja' else c.tipo end <> p_cobra)
$$;
revoke execute on function app.otra_modalidad(uuid, uuid, int, text) from public, anon, authenticated;

-- Multa pendiente, en Bs: deuda por cobrar del socio, con saldo, cuyo asiento de origen abona la cuenta de un concepto de multa.
create function app.multas_pendientes(p_org uuid, p_persona uuid) returns numeric
language sql stable set search_path = ''
as $$
  select coalesce(sum(s.bs), 0)
  from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s
  where d.org_id = p_org and d.persona_id = p_persona and d.tipo = 'cobrar' and s.bs > 0
    and exists (
      select 1 from app.obligacion_movimiento m
      join app.asiento_linea al on al.org_id = m.org_id and al.asiento_id = m.asiento_id and al.haber > 0
      join app.cuenta c on c.org_id = al.org_id and c.id = al.cuenta_id
      join app.regla_linea rl on rl.org_id = c.org_id and rl.cuenta_codigo = c.codigo and rl.lado = 'haber'
      join app.regla_contable r on r.org_id = rl.org_id and r.id = rl.regla_id and r.reemplazada_en is null
      join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id and k.requisito = 'multa'
      where m.org_id = d.org_id and m.obligacion_id = d.id and m.clase = 'origen')
$$;
revoke execute on function app.multas_pendientes(uuid, uuid) from public, anon, authenticated;

-- Lo que el Canastón agrega a cada fila: el titular de hoy y lo suyo (solo hoja de ruta y radiomóvil), y la entrega vigente.
create function app.canaston_fila(p_org uuid, p_vehiculo uuid, p_gestion int, p_cobra text) returns jsonb
language sql stable set search_path = ''
as $$
  select case when p_cobra in ('hoja', 'frecuencia_semanal') then (
           select jsonb_build_object('titular_id', t.id,
             'cuota_pagada', exists (select 1 from app.requisito_pagado x where x.org_id = p_org and x.persona_id = t.id and x.gestion = p_gestion and x.requisito = 'cuota_sindical'),
             'pro_pagado', exists (select 1 from app.requisito_pagado x where x.org_id = p_org and x.persona_id = t.id and x.gestion = p_gestion and x.requisito = 'pro_canaston'),
             'multas', app.multas_pendientes(p_org, t.id))
           from (select (select ti.persona_id from app.titularidad ti where ti.org_id = p_org and ti.vehiculo_id = p_vehiculo and ti.vigente_hasta is null) as id) t)
         else '{}'::jsonb end
      || jsonb_build_object('entrega', (
           select jsonb_build_object('id', e.id, 'fecha', e.fecha, 'usuario', u.email::text, 'persona_id', e.persona_id, 'titular', pe.nombre, 'observacion', e.observacion)
           from app.canaston_entrega e
           join app.persona pe on pe.org_id = e.org_id and pe.id = e.persona_id
           left join auth.users u on u.id = e.creado_por
           where e.org_id = p_org and e.vehiculo_id = p_vehiculo and e.gestion = p_gestion and e.anulado_at is null))
$$;
revoke execute on function app.canaston_fila(uuid, uuid, int, text) from public, anon, authenticated;

-- Candado de «ya pagó»: por socio, requisito y gestión. Va después de la caja y antes de la serie (dos cajas pueden cobrar a la vez).
create function app.bloquear_requisito(p_org uuid, p_persona uuid, p_requisito text, p_gestion int) returns void
language sql set search_path = ''
as $$
  select pg_advisory_xact_lock(hashtextextended('requisito:' || p_org::text || ':' || p_persona::text || ':' || p_requisito || ':' || p_gestion::text, 0))
$$;
revoke execute on function app.bloquear_requisito(uuid, uuid, text, int) from public, anon, authenticated;

create function app.nombre_requisito(p_requisito text) returns text
language sql immutable set search_path = ''
as $$ select case p_requisito when 'cuota_sindical' then 'la cuota sindical' when 'pro_canaston' then 'el Pro-Canastón' end $$;
revoke execute on function app.nombre_requisito(text) from public, anon, authenticated;

-- La gestión que se puede pagar o marcar: la anterior, la en curso o la siguiente.
create function app.exigir_gestion_requisito(p_org uuid, p_gestion int) returns void
language plpgsql stable set search_path = ''
as $$
declare
  v_g int := app.gestion_en_curso(p_org, app.hoy(p_org));
begin
  if p_gestion is null or p_gestion not between v_g - 1 and v_g + 1 then
    raise exception 'la gestión debe ser %, % o %', v_g - 1, v_g, v_g + 1 using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.exigir_gestion_requisito(uuid, int) from public, anon, authenticated;

-- Lo que registrar_ingreso exige de la gestión. Deja tomado el candado hasta el final del cobro.
create function app.exigir_requisito(p_org uuid, p_concepto app.concepto, p_gestion int, p_cantidad numeric, p_persona uuid) returns void
language plpgsql set search_path = ''
as $$
declare
  v_recibo text;
begin
  if p_concepto.requisito is null or p_concepto.requisito = 'multa' then
    if p_gestion is not null then
      raise exception 'el concepto % no lleva gestión: recarga los datos y vuelve a registrar', p_concepto.codigo using errcode = 'P0001', hint = 'recargar';
    end if;
    return;
  end if;
  if p_gestion is null then
    raise exception 'el concepto % pide la gestión que se paga: recarga los datos y vuelve a registrar', p_concepto.codigo using errcode = 'P0001', hint = 'recargar';
  end if;
  if p_cantidad <> 1 then
    raise exception 'se cobra una gestión por recibo: la cantidad es 1' using errcode = 'P0001';
  end if;
  if p_persona is null then
    raise exception '% se cobra a un socio: búscalo por placa o nombre', app.nombre_requisito(p_concepto.requisito) using errcode = 'P0001';
  end if;
  perform app.exigir_gestion_requisito(p_org, p_gestion);
  perform app.bloquear_requisito(p_org, p_persona, p_concepto.requisito, p_gestion);
  select x.recibo into v_recibo from app.requisito_pagado x
  where x.org_id = p_org and x.persona_id = p_persona and x.requisito = p_concepto.requisito and x.gestion = p_gestion limit 1;
  if found then
    raise exception 'este socio ya pagó % de la gestión % (%)', app.nombre_requisito(p_concepto.requisito), p_gestion,
      coalesce('recibo ' || v_recibo, 'marcado como pagado antes del sistema') using errcode = 'P0001';
  end if;
end $$;
revoke execute on function app.exigir_requisito(uuid, app.concepto, int, numeric, uuid) from public, anon, authenticated;

-- Motivo u observación escritos a mano: espacios colapsados, sin caracteres invisibles, hasta 300.
create function app.texto_canaston(p_texto text, p_que text, p_obligatorio boolean) returns text
language plpgsql immutable set search_path = ''
as $$
declare
  v text := nullif(btrim(regexp_replace(normalize(p_texto, nfc), '\s+', ' ', 'g')), '');
begin
  if v is null and p_obligatorio then
    raise exception 'escribe %', p_que using errcode = 'P0001';
  end if;
  if length(v) > 300 or v ~ '[\u0001-\u001F\u007F-\u009F\u061C\u200B-\u200F\u202A-\u202E\u2060\u2066-\u2069\uFEFF\u00AD\u115F\u1160\u3164\uFFA0]' then
    raise exception '%: hasta 300 caracteres, sin caracteres invisibles', p_que using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke execute on function app.texto_canaston(text, text, boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------- funciones públicas
create function public.fijar_requisito_concepto(p_concepto text, p_requisito text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k app.concepto;
  v_n int;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_requisito is not null and p_requisito not in ('cuota_sindical', 'pro_canaston', 'multa') then
    raise exception 'requisito inválido: cuota_sindical, pro_canaston o multa' using errcode = 'P0001';
  end if;
  select * into v_k from app.concepto k where k.org_id = v_org and k.codigo = p_concepto for update;
  if not found then
    raise exception 'concepto % no encontrado', p_concepto using errcode = 'P0002';
  end if;
  -- Cambiarlo con cobros vigentes haría que esos socios dejaran de figurar como pagados (o pasaran a otro requisito).
  if v_k.requisito is distinct from p_requisito and v_k.requisito in ('cuota_sindical', 'pro_canaston') and exists (
       select 1 from app.operacion_linea l join app.operacion o on o.org_id = l.org_id and o.id = l.operacion_id
       where l.org_id = v_org and l.concepto_id = v_k.id and l.gestion is not null and o.revierte_a is null
         and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id)) then
    raise exception 'el concepto % ya tiene cobros vigentes como requisito: no se puede cambiar', p_concepto using errcode = 'P0001';
  end if;
  -- Lo ya cobrado sin gestión no contaría como pagado: esos socios pagarían dos veces.
  if p_requisito in ('cuota_sindical', 'pro_canaston') and v_k.requisito is distinct from p_requisito then
    select count(*) into v_n from app.operacion_linea l join app.operacion o on o.org_id = l.org_id and o.id = l.operacion_id
    where l.org_id = v_org and l.concepto_id = v_k.id and l.gestion is null and o.sentido = 'entrada' and o.revierte_a is null
      and not exists (select 1 from app.operacion a where a.org_id = o.org_id and a.revierte_a = o.id);
    if v_n > 0 then
      raise exception 'el concepto % ya tiene % cobro(s) vigente(s) sin gestión: usa un concepto nuevo o anula esos cobros', p_concepto, v_n using errcode = 'P0001';
    end if;
  end if;
  perform app.fijar_contexto_auditoria(null);
  update app.concepto set requisito = p_requisito where id = v_k.id;
end $$;

create function public.entregar_canaston(p_vehiculo uuid, p_gestion int, p_observacion text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_ini date;
  v_limite date;
  v_ve app.vehiculo;
  v_cobra text;
  v_pers uuid;
  v_obs text;
  v_previa date;
  v_f record;
  v_r jsonb;
  v_falta text[] := array[]::text[];
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_vehiculo is null or p_gestion is null or p_gestion not between 2000 and 2200 then
    raise exception 'indica el vehículo y la gestión (de 2000 a 2200)' using errcode = 'P0001';
  end if;
  v_obs := app.texto_canaston(p_observacion, 'la observación', false);
  -- Con el vehículo bloqueado: dos entregas, una transferencia o una venta de hojas del mismo vehículo se esperan.
  select * into v_ve from app.vehiculo v where v.org_id = v_org and v.id = p_vehiculo for no key update;
  if not found then
    raise exception 'vehículo no encontrado' using errcode = 'P0002';
  end if;
  v_cobra := app.cobra_modalidad(v_ve.modalidad);
  if v_cobra is null or v_cobra not in ('hoja', 'frecuencia_semanal') then
    raise exception 'camionetas y volquetas no reciben Canastón' using errcode = 'P0001';
  end if;
  v_hoy := app.hoy(v_org);
  v_ini := app.inicio_gestion(v_org, p_gestion);
  if v_hoy < v_ini then
    raise exception 'la gestión % empieza el %', p_gestion, to_char(v_ini, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select e.fecha into v_previa from app.canaston_entrega e
  where e.org_id = v_org and e.vehiculo_id = p_vehiculo and e.gestion = p_gestion and e.anulado_at is null;
  if found then
    raise exception 'el Canastón % de este vehículo ya se entregó el %', p_gestion, to_char(v_previa, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  select t.persona_id into v_pers from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null;
  if not found then
    raise exception 'el vehículo no tiene titular vigente' using errcode = 'P0001';
  end if;
  if coalesce(app.vehiculo_alta(v_org, p_vehiculo), v_ini) > v_ini + 363 then
    raise exception 'el vehículo no estaba en el sindicato en la gestión %', p_gestion using errcode = 'P0001';
  end if;

  if not exists (select 1 from app.cuentas_de_requisito(v_org, array['multa'])) then
    raise exception 'configura los conceptos de multa antes de entregar' using errcode = 'P0001';
  end if;

  -- La misma regla de la lista (public.elegibilidad_canaston), a hoy.
  select coalesce((select pg.fecha_limite_regularizacion from app.gestion g join app.parametro_gestion pg on pg.org_id = g.org_id and pg.gestion_id = g.id
                   where g.org_id = v_org and g.anio = p_gestion), app.lunes_de(v_org, p_gestion, 52) + 5) into v_limite;
  select * into v_f from app.faltante_hojas_a(v_org, p_vehiculo, p_gestion, 0, v_hoy, v_limite);
  if v_f.estado = 'sin_datos' then
    v_falta := v_falta || ('cargar las ' || case v_cobra when 'hoja' then 'hojas' else 'semanas' end || ' del sistema anterior');
  elsif v_f.estado = 'revisar' or (not v_f.exento and app.otra_modalidad(v_org, p_vehiculo, p_gestion, v_cobra)) then
    v_falta := v_falta || 'revisar la gestión'::text;
  elsif not v_f.exento and v_f.faltante > 0 then
    v_falta := v_falta || (v_f.faltante || ' ' || case v_cobra when 'hoja' then 'hoja(s)' else 'semana(s)' end);
  end if;
  v_r := app.canaston_fila(v_org, p_vehiculo, p_gestion, v_cobra);
  if not (v_r ->> 'cuota_pagada')::boolean then
    v_falta := v_falta || 'la cuota sindical'::text;
  end if;
  if not (v_r ->> 'pro_pagado')::boolean then
    v_falta := v_falta || 'el Pro-Canastón'::text;
  end if;
  if (v_r ->> 'multas')::numeric > 0 then
    v_falta := v_falta || ('multas por Bs ' || (v_r ->> 'multas'));
  end if;
  if cardinality(v_falta) > 0 then
    raise exception 'no se puede entregar el Canastón %: falta %', p_gestion, array_to_string(v_falta, ', ') using errcode = 'P0001';
  end if;

  perform app.fijar_contexto_auditoria(null);
  insert into app.canaston_entrega (org_id, vehiculo_id, gestion, persona_id, fecha, observacion)
  values (v_org, p_vehiculo, p_gestion, v_pers, v_hoy, v_obs) returning id into v_id;
  return jsonb_build_object('id', v_id, 'fecha', v_hoy, 'gestion', p_gestion);
end $$;

create function public.anular_entrega_canaston(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.texto_canaston(p_motivo, 'el motivo', true);
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.canaston_entrega set anulado_por = auth.uid(), anulado_at = now(), anulado_motivo = v_motivo
  where org_id = v_org and id = p_id and anulado_at is null;
  if not found then
    raise exception 'la entrega no existe o ya está anulada' using errcode = 'P0002';
  end if;
end $$;

-- Lo cobrado antes del sistema, de a varios socios. No crea dinero ni asiento. Quien ya figura como pagado se salta.
create function public.marcar_requisito_previo(p_personas uuid[], p_gestion int, p_requisito text, p_motivo text) returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_ids uuid[];
  v_motivo text;
  v_n int;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_requisito is null or p_requisito not in ('cuota_sindical', 'pro_canaston') then
    raise exception 'se marca la cuota sindical o el Pro-Canastón' using errcode = 'P0001';
  end if;
  if p_personas is null or cardinality(p_personas) not between 1 and 1000 or array_position(p_personas, null) is not null then
    raise exception 'marca de 1 a 1000 socios' using errcode = 'P0001';
  end if;
  v_motivo := app.texto_canaston(p_motivo, 'el motivo', true);
  perform app.exigir_gestion_requisito(v_org, p_gestion);
  -- Como en faltante_hojas_a: si el sistema ya se usaba cuando empezó la gestión, no hay nada «anterior al sistema».
  if (select (o.created_at at time zone o.zona_horaria)::date from app.org o where o.id = v_org) <= app.inicio_gestion(v_org, p_gestion) then
    raise exception 'el sistema ya se usaba cuando empezó la gestión %: se cobra en Otros ingresos', p_gestion using errcode = 'P0001';
  end if;
  select array_agg(distinct x order by x) into v_ids from unnest(p_personas) x;
  if (select count(*) from app.persona p where p.org_id = v_org and p.id = any (v_ids)) <> cardinality(v_ids) then
    raise exception 'socio no encontrado' using errcode = 'P0002';
  end if;
  -- En orden de id: dos marcados a la vez no se cruzan, y un cobro en curso termina antes de mirar.
  perform app.bloquear_requisito(v_org, x, p_requisito, p_gestion) from unnest(v_ids) x;
  perform app.fijar_contexto_auditoria(v_motivo);
  insert into app.requisito_previo (org_id, persona_id, gestion, requisito, motivo)
  select v_org, x, p_gestion, p_requisito, v_motivo from unnest(v_ids) x
  where not exists (select 1 from app.requisito_pagado y
                    where y.org_id = v_org and y.persona_id = x and y.requisito = p_requisito and y.gestion = p_gestion);
  get diagnostics v_n = row_count;
  return v_n;
end $$;

create function public.anular_requisito_previo(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.texto_canaston(p_motivo, 'el motivo', true);
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.requisito_previo set anulado_por = auth.uid(), anulado_at = now(), anulado_motivo = v_motivo
  where org_id = v_org and id = p_id and anulado_at is null;
  if not found then
    raise exception 'la marca no existe o ya está anulada' using errcode = 'P0002';
  end if;
end $$;

-- Para la ventanilla, del socio (o del titular del vehículo): lo que ya pagó de la gestión anterior, la en curso y la siguiente; si la anterior
-- transcurrió con el sistema en uso; las multas que debe como deuda; y si solo tiene vehículos sin Canastón.
create function public.requisitos_del_socio(p_vehiculo uuid default null, p_persona uuid default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_pers uuid;
  v_g int;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_g := app.gestion_en_curso(v_org, app.hoy(v_org));
  v_pers := coalesce((select t.persona_id from app.titularidad t where t.org_id = v_org and t.vehiculo_id = p_vehiculo and t.vigente_hasta is null), p_persona);
  return jsonb_build_object('gestion', v_g,
    'anterior_en_sistema', (select (o.created_at at time zone o.zona_horaria)::date < app.inicio_gestion(v_org, v_g) from app.org o where o.id = v_org),
    'multas', app.multas_pendientes(v_org, v_pers),
    'sin_canaston', (select coalesce(not bool_or(app.cobra_modalidad(ve.modalidad) in ('hoja', 'frecuencia_semanal')), false)
                     from app.titularidad t join app.vehiculo ve on ve.org_id = t.org_id and ve.id = t.vehiculo_id and ve.baja_fecha is null
                     where t.org_id = v_org and t.persona_id = v_pers and t.vigente_hasta is null),
    'pagados', coalesce((
      select jsonb_agg(jsonb_build_object('requisito', x.requisito, 'gestion', x.gestion, 'recibo', x.recibo))
      from app.requisito_pagado x where x.org_id = v_org and x.persona_id = v_pers and x.gestion between v_g - 1 and v_g + 1), '[]'::jsonb));
end $$;

-- Quién falta. La cuota la deben todos los socios (afiliación o vehículo en algún momento de la gestión); el Pro-Canastón, los titulares de
-- hoja de ruta y radiomóvil. Sin gestión pedida, del 28 al 31 de diciembre abre la que termina.
create function public.socios_sin_requisito(p_requisito text, p_gestion int default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_g int;
  v_ini date;
  v_fin date;
  v_res jsonb;
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  if p_requisito is null or p_requisito not in ('cuota_sindical', 'pro_canaston') then
    raise exception 'elige la cuota sindical o el Pro-Canastón' using errcode = 'P0001';
  end if;
  if p_gestion is not null and p_gestion not between 2000 and 2200 then
    raise exception 'la gestión va de 2000 a 2200' using errcode = 'P0001';
  end if;
  v_g := coalesce(p_gestion, least(app.gestion_en_curso(v_org, app.hoy(v_org)), extract(year from app.hoy(v_org))::int));
  v_ini := app.inicio_gestion(v_org, v_g);
  v_fin := app.inicio_gestion(v_org, v_g + 1) - 1;

  with veh as materialized (
    select t.persona_id, ve.modalidad,
           coalesce((select vp.placa from app.vehiculo_placa vp where vp.org_id = v_org and vp.vehiculo_id = ve.id and vp.vigente_hasta is null), ve.codigo) as placa
    from app.titularidad t join app.vehiculo ve on ve.org_id = t.org_id and ve.id = t.vehiculo_id and (ve.baja_fecha is null or ve.baja_fecha >= v_ini)
    where t.org_id = v_org and t.vigente_desde <= v_fin and (t.vigente_hasta is null or t.vigente_hasta >= v_ini)),
  -- Una sola vez: sin estadísticas, mirar la vista por cada socio tardaba decenas de segundos.
  pagados as materialized (
    select distinct x.persona_id from app.requisito_pagado x where x.org_id = v_org and x.requisito = p_requisito and x.gestion = v_g),
  faltan as (
    select pe.id, pe.codigo, pe.nombre, (select string_agg(distinct v.placa, ' · ' order by v.placa) from veh v where v.persona_id = pe.id) as vehiculos
    from app.persona pe
    where pe.org_id = v_org
      and case p_requisito
            when 'cuota_sindical' then exists (select 1 from app.afiliacion a where a.org_id = v_org and a.persona_id = pe.id
                                                 and a.vigente_desde <= v_fin and (a.vigente_hasta is null or a.vigente_hasta >= v_ini))
                                       or exists (select 1 from veh v where v.persona_id = pe.id)
            else exists (select 1 from veh v where v.persona_id = pe.id and v.modalidad in ('hoja_ruta', 'radio_movil')) end
      and not exists (select 1 from pagados x where x.persona_id = pe.id))
  select jsonb_build_object(
    'gestion', v_g, 'requisito', p_requisito, 'gestiones', app.gestiones_para_elegir(v_org, v_g),
    'se_marca', (select (o.created_at at time zone o.zona_horaria)::date > v_ini from app.org o where o.id = v_org)
                and v_g between app.gestion_en_curso(v_org, app.hoy(v_org)) - 1 and app.gestion_en_curso(v_org, app.hoy(v_org)) + 1,
    'socios', coalesce((select jsonb_agg(jsonb_build_object('persona_id', f.id, 'codigo', f.codigo, 'nombre', f.nombre, 'vehiculos', f.vehiculos) order by f.nombre, f.codigo)
                        from faltan f), '[]'::jsonb),
    'marcados', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'codigo', pe.codigo, 'nombre', pe.nombre, 'motivo', p.motivo,
               'fecha', (p.created_at at time zone o.zona_horaria)::date, 'usuario', u.email::text) order by pe.nombre, pe.codigo)
      from app.requisito_previo p
      join app.persona pe on pe.org_id = p.org_id and pe.id = p.persona_id
      join app.org o on o.id = p.org_id
      left join auth.users u on u.id = p.creado_por
      where p.org_id = v_org and p.requisito = p_requisito and p.gestion = v_g and p.anulado_at is null), '[]'::jsonb))
    into v_res;
  return v_res;
end $$;

revoke execute on function
  public.fijar_requisito_concepto(text, text), public.entregar_canaston(uuid, int, text), public.anular_entrega_canaston(uuid, text),
  public.marcar_requisito_previo(uuid[], int, text, text), public.anular_requisito_previo(uuid, text),
  public.requisitos_del_socio(uuid, uuid), public.socios_sin_requisito(text, int)
from public, anon;
grant execute on function
  public.fijar_requisito_concepto(text, text), public.entregar_canaston(uuid, int, text), public.anular_entrega_canaston(uuid, text),
  public.marcar_requisito_previo(uuid[], int, text, text), public.anular_requisito_previo(uuid, text),
  public.requisitos_del_socio(uuid, uuid), public.socios_sin_requisito(text, int)
to authenticated;

-- ---------------------------------------------------------------- cambios puntuales en funciones vigentes (ver 20270110200000_camioneta_mes)
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración del Canastón («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- La lista del Canastón suma a cada vehículo lo que falta del titular y la entrega.
select pg_temp.parchar('public.elegibilidad_canaston(integer, date, uuid)',
  '''motivo'', f.motivo)', '''motivo'', coalesce(f.motivo, case when f.veredicto = ''revisar'' then ''La gestión tiene semanas pagadas con otra modalidad'' end)) || app.canaston_fila(v_org, f.id, v_g, f.cobra)');
-- Semanas pagadas con otra modalidad: se revisa, con la misma función que la entrega.
select pg_temp.parchar('public.elegibilidad_canaston(integer, date, uuid)',
  'then ''exento'' when f.faltante > 0', 'then ''exento'' when app.otra_modalidad(v_org, v.id, v_g, v.cobra) then ''revisar'' when f.faltante > 0');
-- Sin gestión pedida, del 28 al 31 de diciembre abre la que termina.
select pg_temp.parchar('public.elegibilidad_canaston(integer, date, uuid)',
  'v_g := coalesce(p_gestion, app.gestion_en_curso(v_org, v_hoy));', 'v_g := coalesce(p_gestion, least(app.gestion_en_curso(v_org, v_hoy), extract(year from v_hoy)::int));');
select pg_temp.parchar('public.elegibilidad_canaston(integer, date, uuid)',
  '''gestiones'', app.gestiones_para_elegir(v_org, v_g),',
  '''gestiones'', app.gestiones_para_elegir(v_org, v_g), ''multas_configuradas'', exists (select 1 from app.cuentas_de_requisito(v_org, array[''multa''])),');

-- Una cuota registrada como deuda se cobraría en Cuentas sin contar como pagada, y otra vez en la ventanilla.
select pg_temp.parchar('public.crear_obligacion_sin_efectivo(text, jsonb)',
  'v_serie := app.obl_serie(v_org, v_tipo);',
  'if v_tipo = ''cobrar'' and v_contra ->> ''cuenta'' in (select app.cuentas_de_requisito(v_org, array[''cuota_sindical'', ''pro_canaston''])) then
    raise exception ''la cuenta % es de la cuota sindical o del Pro-Canastón: se cobra en Otros ingresos'', v_contra ->> ''cuenta'' using errcode = ''P0001'';
  end if;
  v_serie := app.obl_serie(v_org, v_tipo);');

-- El aviso de posible duplicado no confunde dos gestiones. El texto de antes es el mismo con o sin la migración de cajas.
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  'and (case when v_veh is not null or v_pers is not null then',
  'and l.gestion is not distinct from v_gestion
      and (case when v_veh is not null or v_pers is not null then');

-- Otros ingresos: la gestión que se paga.
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  '''pagador'', ''glosa'', ''respaldo''];', '''pagador'', ''glosa'', ''respaldo'', ''gestion''];');
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  'v_resp text;', 'v_resp text;
  v_gestion int;');
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  'v_fondo_in := nullif(btrim(p_datos ->> ''fondo''), '''');',
  'v_fondo_in := nullif(btrim(p_datos ->> ''fondo''), '''');
  if app.num_json(p_datos -> ''gestion'', ''gestion'', 0) not between 2000 and 2200 then
    raise exception ''la gestión va de 2000 a 2200'' using errcode = ''P0001'';
  end if;
  v_gestion := app.num_json(p_datos -> ''gestion'', ''gestion'', 0);');
-- La clave repetida compara también la gestión.
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  'and l.cantidad = v_cant and l.importe = v_importe', 'and l.cantidad = v_cant and l.importe = v_importe and l.gestion is not distinct from v_gestion');
-- Después de la caja y de la persona, antes de la serie.
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  'v_nom := coalesce(nullif(left(', 'perform app.exigir_requisito(v_org, v_conc, v_gestion, v_cant, v_pers);
  v_nom := coalesce(nullif(left(');
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  '''importe'', v_importe);', '''importe'', v_importe, ''gestion'', v_gestion);');

drop function pg_temp.parchar(regprocedure, text, text);
