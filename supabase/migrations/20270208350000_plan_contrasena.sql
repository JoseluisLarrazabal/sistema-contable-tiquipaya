-- «Plan de cuentas», parte 2 (docs/plan-modulo-plan-cuentas.md): con un plan activo, cambiar el plan pide la contraseña de quien lo cambia y
-- abre los cambios por 10 minutos. El permiso lo da SOLO el servidor (service_role) después de comprobar la contraseña; la base lo exige en
-- app.bloquear_plan, por donde pasa toda función que cambia un plan, y en crear_plan. Sin plan activo no se exige: la carga inicial no cambia.
-- Además: copiar el plan actual a un borrador y quitar una cuenta de un borrador, para armar un plan a mano.

create table app.permiso_plan (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  user_id uuid not null references auth.users (id),
  vence_en timestamptz not null,
  cerrado_en timestamptz,
  cierre text check (cierre in ('cerrado', 'vencido')),
  created_at timestamptz not null default now(),
  check ((cerrado_en is null) = (cierre is null))
);
create index permiso_plan_abierto on app.permiso_plan (org_id, user_id, vence_en) where cerrado_en is null;
alter table app.permiso_plan enable row level security;
revoke all on app.permiso_plan from public, anon, authenticated;
create trigger no_borrar before delete on app.permiso_plan for each row execute function app.no_borrar();
alter table app.permiso_plan enable always trigger no_borrar;
select app.auditar_tabla('app.permiso_plan');
comment on table app.permiso_plan is 'bitacora:{"modulo":"Plan de cuentas y fondos","nombre":"permiso para cambiar el plan","registro":["user_id"]}';

create function app.exigir_permiso_plan() returns void
language plpgsql set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  if exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null)
     and not exists (select 1 from app.permiso_plan x
                     where x.org_id = v_org and x.user_id = auth.uid() and x.cerrado_en is null and x.vence_en > clock_timestamp()) then
    raise exception 'Los cambios del plan de cuentas están cerrados: escribe tu contraseña en «Cambiar el plan» y vuelve a guardar. No se guardó nada.'
      using errcode = 'P0001', hint = 'clave_plan';
  end if;
end $$;
revoke execute on function app.exigir_permiso_plan() from public, anon, authenticated;

-- Última versión: 20261211150000_plan_cuentas.sql, más el permiso.
create or replace function app.bloquear_plan(p_plan_id uuid) returns app.plan_cuentas
language plpgsql set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan app.plan_cuentas;
begin
  select * into v_plan from app.plan_cuentas p
  where p.id = p_plan_id and p.org_id = v_org for update;
  if not found then
    raise exception 'plan de cuentas no encontrado' using errcode = 'P0002';
  end if;
  perform app.exigir_permiso_plan();
  return v_plan;
end $$;

create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de la contraseña del plan («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;
-- crear_plan no pasa por bloquear_plan: todavía no hay fila que bloquear.
select pg_temp.parchar('public.crear_plan(text, text)'::regprocedure, $a$perform app.exigir_rol('ADM', 'CON');$a$,
  $d$perform app.exigir_rol('ADM', 'CON');
  perform app.exigir_permiso_plan();$d$);
-- El tope de intentos es el de «Cambiar clave»: ahora también lo gasta abrir los cambios del plan, y el texto lo dice.
select pg_temp.parchar('public.reservar_intento_clave()'::regprocedure, 'demasiados intentos de cambiar la contraseña: espera una hora',
  'demasiados intentos con tu contraseña: espera una hora');
select pg_temp.parchar('app.bitacora_fila(uuid, text, jsonb, app.audit_log)'::regprocedure, $a$when 'CLAVE_PROPIA_INTENTO' then 'Intentó cambiar su contraseña'$a$,
  $d$when 'CLAVE_PROPIA_INTENTO' then 'Escribió su contraseña actual (para cambiarla o para abrir el plan)'$d$);
drop function pg_temp.parchar(regprocedure, text, text);

-- La llama el servidor con la clave de servicio, después de comprobar la contraseña de p_user_id. Actúa como esa persona: el rol, la
-- organización y la bitácora salen de ella.
create function public.otorgar_permiso_plan(p_user_id uuid) returns timestamptz
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid;
  v_antes text := current_setting('request.jwt.claims', true);
  v_vence timestamptz := clock_timestamp() + interval '10 minutes';
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_user_id, 'role', 'authenticated')::text, true);
  perform app.exigir_rol('ADM', 'CON');
  v_org := app.org_actual(); -- ya con la sesión de p_user_id
  update app.permiso_plan set cerrado_en = vence_en, cierre = 'vencido'
  where org_id = v_org and user_id = p_user_id and cerrado_en is null and vence_en <= clock_timestamp();
  insert into app.permiso_plan (org_id, user_id, vence_en) values (v_org, p_user_id, v_vence);
  perform set_config('request.jwt.claims', coalesce(v_antes, ''), true);
  return v_vence;
end $$;
revoke execute on function public.otorgar_permiso_plan(uuid) from public, anon, authenticated;
grant execute on function public.otorgar_permiso_plan(uuid) to service_role;

-- {exige, hasta, segundos}: hasta y segundos, nulos si los cambios están cerrados.
create function public.permiso_plan() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hasta timestamptz;
begin
  perform app.exigir_rol('ADM', 'CON');
  select max(x.vence_en) into v_hasta from app.permiso_plan x
  where x.org_id = v_org and x.user_id = auth.uid() and x.cerrado_en is null and x.vence_en > statement_timestamp();
  return jsonb_build_object(
    'exige', exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null),
    'hasta', v_hasta, 'segundos', ceil(extract(epoch from v_hasta - statement_timestamp()))::int);
end $$;

-- Cierra los permisos abiertos de quien llama. Uno cuyo plazo ya pasó queda anotado como vencido.
create function public.cerrar_permiso_plan() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  update app.permiso_plan set cerrado_en = least(clock_timestamp(), vence_en),
    cierre = case when vence_en <= clock_timestamp() then 'vencido' else 'cerrado' end
  where org_id = v_org and user_id = auth.uid() and cerrado_en is null;
end $$;

-- Un borrador con las mismas cuentas del plan que rige (o, si ninguno rige todavía, del que va a regir): mismos códigos, así las cajas, las
-- deudas, el ahorro, el inventario, los activos y las reglas siguen encontrando las suyas.
create function public.copiar_plan(p_codigo text, p_nombre text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_de uuid;
  v_id uuid;
  v_n int;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_hoy := app.hoy(v_org);
  select p.id into v_de from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null
  order by p.vigente_desde > v_hoy, abs(p.vigente_desde - v_hoy) limit 1;
  if v_de is null then
    raise exception 'no hay un plan activo para copiar: empieza uno vacío' using errcode = 'P0001';
  end if;
  v_id := public.crear_plan(p_codigo, p_nombre);
  perform app.bloquear_plan(v_de); -- nadie cambia el original mientras se copia
  foreach v_n in array array[1, 2, 3, 5, 7] loop -- el grupo antes que lo de dentro
    insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff, activa)
    select v_org, v_id, c.codigo, c.nombre, c.naturaleza, c.clase, c.imputable, c.requiere_auxiliar, c.moneda, c.rubro_eeff, c.activa
    from app.cuenta c where c.org_id = v_org and c.plan_id = v_de and length(c.codigo) = v_n;
  end loop;
  return v_id;
end $$;

-- Solo en borrador: en un plan activo una cuenta se apaga, no se quita (lo vuelve a comprobar app.cuenta_validar).
create function public.quitar_cuenta(p_cuenta_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_plan app.plan_cuentas;
  v_c app.cuenta;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_c from app.cuenta c where c.id = p_cuenta_id and c.org_id = v_org;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
  v_plan := app.bloquear_plan(v_c.plan_id);
  if v_plan.vigente_desde is not null then
    raise exception 'una cuenta de un plan activo no se quita: se apaga' using errcode = 'P0001';
  end if;
  if exists (select 1 from app.cuenta h where h.org_id = v_org and h.padre_id = p_cuenta_id) then
    raise exception 'la cuenta % tiene cuentas dentro: quítalas primero', v_c.codigo using errcode = 'P0001';
  end if;
  delete from app.cuenta where id = p_cuenta_id and org_id = v_org;
  if not found then
    raise exception 'cuenta no encontrada' using errcode = 'P0002';
  end if;
end $$;

revoke execute on function
  public.permiso_plan(), public.cerrar_permiso_plan(), public.copiar_plan(text, text), public.quitar_cuenta(uuid)
from public, anon;
grant execute on function
  public.permiso_plan(), public.cerrar_permiso_plan(), public.copiar_plan(text, text), public.quitar_cuenta(uuid)
to authenticated;

-- Activar un plan incompleto: antes solo se miraban reglas, cajas y deudas. «otras» son las demás cuentas que el sistema usa (depreciación,
-- arqueo, cierre, inventario, traspasos…) y que el plan no tiene encendidas y de detalle, sin repetir las ya listadas.
-- Última versión: 20261231200000_obligaciones.sql. Se agrega 'otras'.
create or replace function app.sin_resolver(p_org uuid, p_plan uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  with base as (select jsonb_build_object(
    'reglas', coalesce((
      select jsonb_agg(jsonb_build_object('concepto', k.codigo, 'sentido', r.sentido, 'moneda', r.moneda, 'cuenta', l.cuenta_codigo)
                       order by k.codigo, r.sentido, r.moneda, l.cuenta_codigo)
      from app.regla_contable r
      join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
      join app.regla_linea l on l.org_id = r.org_id and l.regla_id = r.id
      where r.org_id = p_org and l.cuenta_codigo is not null and r.reemplazada_en is null
        and r.vigente_desde = (select max(q.vigente_desde) from app.regla_contable q
                               where q.org_id = r.org_id and q.concepto_id = r.concepto_id and q.sentido = r.sentido and q.reemplazada_en is null
                                 and q.moneda is not distinct from r.moneda)
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = l.cuenta_codigo
                        and c.imputable and c.activa)), '[]'::jsonb),
    'cajas', coalesce((
      select jsonb_agg(jsonb_build_object('caja', k.codigo, 'cuenta', k.cuenta_codigo) order by k.codigo)
      from app.caja k
      where k.org_id = p_org
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = k.cuenta_codigo
                        and c.imputable and c.activa and c.moneda = k.moneda)), '[]'::jsonb),
    -- Cuentas de deuda que el plan no tiene, o no sirven, o cambian la moneda de sus deudas: desde ahí no se cobran ni se pagan.
    'deudas', coalesce((
      select jsonb_agg(jsonb_build_object('cuenta', d.cuenta_codigo, 'tipo', d.tipo) order by d.cuenta_codigo)
      from app.cuenta_deuda d
      where d.org_id = p_org
        and not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = d.cuenta_codigo
                        and c.imputable and c.activa
                        and not exists (select 1 from app.obligacion o where o.org_id = p_org and o.cuenta_codigo = d.cuenta_codigo and o.moneda <> c.moneda))),
      '[]'::jsonb)) as j)
  select b.j || jsonb_build_object('otras', coalesce((
      select jsonb_agg(jsonb_build_object('cuenta', u.codigo, 'usos', u.usos) order by u.codigo)
      from (select x.codigo, string_agg(x.uso, ', ' order by x.uso) as usos from app.cuentas_usos(p_org, null) x group by x.codigo) u
      where not exists (select 1 from app.cuenta c where c.org_id = p_org and c.plan_id = p_plan and c.codigo = u.codigo and c.imputable and c.activa)
        and not exists (select 1 from jsonb_array_elements((b.j -> 'reglas') || (b.j -> 'cajas') || (b.j -> 'deudas')) y where y ->> 'cuenta' = u.codigo)),
    '[]'::jsonb))
  from base b
$$;
