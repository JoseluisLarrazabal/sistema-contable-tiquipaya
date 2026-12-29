-- Un préstamo no se rinde: solo las deudas de las cuentas que lo dicen. Y se encienden las cuentas apagadas del plan vigente, porque la
-- contadora pidió verlas todas en el asiento manual. No toca asientos ni deudas. docs/plan-obligaciones.md.

-- ---------------------------------------------------------------- 1. qué cuentas rinden
alter table app.cuenta_deuda
  add column rinde boolean not null default false,
  add constraint cuenta_deuda_rinde_cobrar check (not rinde or tipo = 'cobrar');

-- Las de anticipos y fondos a rendir que ya estaban marcadas.
create function app.rinde_inicial() returns void language plpgsql set search_path = '' as $f$
begin
  perform app.fijar_contexto_auditoria('Anticipos y fondos a rendir: sus deudas se rinden, 28-dic-2026');
  update app.cuenta_deuda set rinde = true where tipo = 'cobrar' and cuenta_codigo like '11203%' and not rinde;
end $f$;
revoke all on function app.rinde_inicial() from public, anon, authenticated;
select app.rinde_inicial();

drop function public.marcar_cuenta_deuda(text, text);
create function public.marcar_cuenta_deuda(p_cuenta text, p_tipo text, p_rinde boolean default false) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_c app.cuenta;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_cuenta is null or p_cuenta !~ '^[0-9]+$' or length(p_cuenta) not in (1, 2, 3, 5, 7) or p_tipo is null or p_tipo not in ('cobrar', 'pagar') then
    raise exception 'cuenta de deuda inválida: código de cuenta y tipo (cobrar o pagar) requeridos' using errcode = 'P0001';
  end if;
  if p_rinde and p_tipo <> 'cobrar' then
    raise exception 'solo una cuenta por cobrar puede rendirse' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));
  select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and c.codigo = p_cuenta;
  if not found then
    raise exception 'la cuenta % no existe en el plan de cuentas vigente', p_cuenta using errcode = 'P0002';
  end if;
  if not v_c.imputable or not v_c.activa then
    raise exception 'la cuenta % debe ser imputable y estar activa', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.cuenta_deuda d where d.org_id = v_org and d.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % ya está marcada como cuenta de deudas', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.caja k where k.org_id = v_org and k.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % es de una caja: no puede llevar deudas', p_cuenta using errcode = 'P0001';
  end if;
  if app.cuenta_con_lineas(v_org, p_cuenta) then
    raise exception 'la cuenta % ya tiene líneas en el libro sin deuda: no se marca', p_cuenta using errcode = 'P0001';
  end if;
  -- Una regla viva (la de hoy o una programada) o una retención ya registrada escribirían en ella sin deuda.
  if exists (select 1 from app.regla_contable q join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id
             where q.org_id = v_org and l.cuenta_codigo = p_cuenta and q.reemplazada_en is null
               and app.regla_sin_sucesora(q.org_id, q.concepto_id, q.sentido, q.moneda, q.vigente_desde, app.hoy(v_org))) then
    raise exception 'la cuenta % la usa una regla contable: cambia la regla antes de marcarla', p_cuenta using errcode = 'P0001';
  end if;
  if exists (select 1 from app.operacion_retencion x where x.org_id = v_org and x.cuenta_codigo = p_cuenta) then
    raise exception 'la cuenta % la usa una retención: no se marca', p_cuenta using errcode = 'P0001';
  end if;
  insert into app.cuenta_deuda (org_id, cuenta_codigo, tipo, rinde) values (v_org, p_cuenta, p_tipo, coalesce(p_rinde, false)) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.marcar_cuenta_deuda(text, text, boolean) from public, anon;
grant execute on function public.marcar_cuenta_deuda(text, text, boolean) to authenticated;

create or replace view public.v_cuentas_deuda with (security_invoker = true) as
  select d.cuenta_codigo, d.tipo, c.nombre, c.moneda, d.created_at, d.rinde
  from app.cuenta_deuda d
  join app.org o on o.id = d.org_id
  left join app.cuenta c on c.org_id = d.org_id and c.codigo = d.cuenta_codigo and c.plan_id = (
    select p.id from app.plan_cuentas p
    where p.org_id = d.org_id and p.vigente_desde <= (now() at time zone o.zona_horaria)::date
    order by p.vigente_desde desc limit 1);

-- Se rinde si lo permiten las dos: la cuenta de ahora (lo pasado a préstamos se cobra) y la de la primera de la cadena, que es la que salió
-- de una caja o vino de la apertura (un préstamo no se vuelve rendible al moverlo).
create or replace function app.obl_se_rinde(p_org uuid, p_id uuid) returns boolean language sql stable set search_path = '' as $f$
  with recursive cadena as (
    select m.obligacion_id, m.operacion_id, m.asiento_id from app.obligacion_movimiento m where m.org_id = p_org and m.obligacion_id = p_id and m.clase = 'origen'
    union all
    select o.obligacion_id, o.operacion_id, o.asiento_id from cadena c
    join app.obligacion_movimiento a on a.org_id = p_org and a.asiento_id = c.asiento_id and a.clase = 'aplicacion' and a.clave like 'reclas-ant:%'
    join app.obligacion_movimiento o on o.org_id = p_org and o.obligacion_id = a.obligacion_id and o.clase = 'origen'
  )
  select exists (select 1 from app.obligacion d
    join app.cuenta_deuda k on k.org_id = p_org and k.cuenta_codigo = d.cuenta_codigo and k.rinde
    where d.org_id = p_org and d.id = p_id)
  and exists (select 1 from cadena c
    join app.obligacion d on d.org_id = p_org and d.id = c.obligacion_id
    join app.cuenta_deuda k on k.org_id = p_org and k.cuenta_codigo = d.cuenta_codigo and k.rinde
    where c.operacion_id is not null
      or exists (select 1 from app.asiento s where s.org_id = p_org and s.id = c.asiento_id and s.tipo = 'apertura'))
$f$;

do $do$
declare
  v_def text := pg_get_functiondef('public.rendir_condonar_obligacion(text, jsonb)'::regprocedure);
  v_antes text := 'solo se rinde el dinero entregado de una caja o el saldo de apertura. Se cobra.';
begin
  if position(v_antes in v_def) = 0 then
    raise exception 'no se encontró el aviso de rendir_condonar_obligacion';
  end if;
  execute replace(v_def, v_antes, 'solo se rinde un anticipo o fondo a rendir, entregado de una caja o del saldo de apertura. Se cobra.');
end $do$;

-- ---------------------------------------------------------------- 2. cuentas apagadas
create function app.cuentas_encender() returns void language plpgsql set search_path = '' as $f$
declare
  v_org uuid;
  v_plan uuid;
  v_id uuid;
begin
  perform app.fijar_contexto_auditoria('Todas las cuentas del plan vigente encendidas, a pedido de la contadora, 28-dic-2026');
  for v_org in select o.id from app.org o loop
    -- Sin app.plan_vigente: esa falla si la organización todavía no tiene plan.
    v_plan := (select p.id from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= app.hoy(v_org) order by p.vigente_desde desc limit 1);
    -- Las de movimiento y sus madres, primero las de arriba: una cuenta activa no cuelga de una apagada.
    for v_id in
      select c.id from app.cuenta c
      where c.org_id = v_org and c.plan_id = v_plan and not c.activa and exists (
        select 1 from app.cuenta h where h.org_id = c.org_id and h.plan_id = c.plan_id and h.imputable and not h.activa and starts_with(h.codigo, c.codigo))
      order by length(c.codigo)
    loop
      update app.cuenta set activa = true where id = v_id;
    end loop;
  end loop;
end $f$;
revoke all on function app.cuentas_encender() from public, anon, authenticated;
select app.cuentas_encender();

-- ---------------------------------------------------------------- 3. las cuentas de deudas que estaban apagadas
-- No se podían marcar. Se marcan con las mismas condiciones que exige marcar_cuenta_deuda, y sin rendirse.
create function app.deudas_apagadas_marcar() returns void language plpgsql set search_path = '' as $f$
begin
  perform app.fijar_contexto_auditoria('Cuentas de deudas que no se habían marcado por estar apagadas, 28-dic-2026');
  insert into app.cuenta_deuda (org_id, cuenta_codigo, tipo)
  select o.id, c.codigo, v.tipo
  from app.org o
  join app.cuenta c on c.org_id = o.id and c.plan_id = (
    select p.id from app.plan_cuentas p where p.org_id = o.id and p.vigente_desde <= app.hoy(o.id) order by p.vigente_desde desc limit 1)
  join (values ('1120601', 'cobrar', 'activo'), ('1120603', 'cobrar', 'activo'), ('2110104', 'pagar', 'pasivo')) v (codigo, tipo, clase)
    on v.codigo = c.codigo and v.clase = c.clase::text
  where c.imputable and c.activa
    and not exists (select 1 from app.cuenta_deuda d where d.org_id = o.id and d.cuenta_codigo = c.codigo)
    and not app.es_disponibilidad(o.id, c.codigo)
    and not app.cuenta_con_lineas(o.id, c.codigo)
    and not exists (select 1 from app.regla_contable q join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id
                    where q.org_id = o.id and l.cuenta_codigo = c.codigo and q.reemplazada_en is null
                      and app.regla_sin_sucesora(q.org_id, q.concepto_id, q.sentido, q.moneda, q.vigente_desde, app.hoy(o.id)))
    and not exists (select 1 from app.operacion_retencion x where x.org_id = o.id and x.cuenta_codigo = c.codigo);
end $f$;
revoke all on function app.deudas_apagadas_marcar() from public, anon, authenticated;
select app.deudas_apagadas_marcar();
