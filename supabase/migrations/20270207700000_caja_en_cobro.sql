-- La caja en el cobro (docs/plan-modulo-plan-cuentas.md, parte 4): una persona puede tener varias cajas del mismo tipo y moneda, una de ellas
-- habitual, y cada cobro puede decir en cuál entra. Quien la comprueba es app.caja_de, por donde pasa todo cobro. Sin caja elegida se usa la
-- habitual, así la web anterior sigue cobrando igual.

create or replace function pg_temp.parche_caja(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de la caja en el cobro («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- varias cajas por persona, una habitual
alter table app.caja_usuario add column habitual boolean not null default true; -- las asignaciones que ya existen quedan habituales
alter table app.caja_usuario alter column habitual set default false;
alter table app.caja_usuario drop constraint caja_usuario_org_id_user_id_tipo_moneda_key;
alter table app.caja_usuario add constraint caja_usuario_una_vez unique (org_id, user_id, caja_id);
create unique index caja_usuario_habitual on app.caja_usuario (org_id, user_id, tipo, moneda) where habitual;

create or replace view public.v_caja_usuarios with (security_invoker = true) as
  select a.user_id, k.codigo, k.nombre, a.tipo, a.moneda, a.habitual
  from app.caja_usuario a join app.caja k on k.org_id = a.org_id and k.id = a.caja_id;

-- La primera de un tipo y moneda es la habitual. Cambiar cuál lo es no vuelve a exigir usuario activo (se puede ordenar la de una baja).
create or replace function app.caja_usuario_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.user_id = old.user_id and new.caja_id = old.caja_id then
    return new;
  end if;
  if not exists (select 1 from app.usuario_rol r where r.org_id = new.org_id and r.user_id = new.user_id and r.activo) then
    raise exception 'Solo se asigna una caja a un usuario activo de la organización.' using errcode = 'P0001';
  end if;
  if tg_op = 'INSERT' and not exists (select 1 from app.caja_usuario a
       where a.org_id = new.org_id and a.user_id = new.user_id and a.tipo = new.tipo and a.moneda = new.moneda and a.habitual) then
    new.habitual := true;
  end if;
  return new;
end $$;

-- Con un recibo del talonario la caja es la de quien cobró, no la de quien lo registra.
create function app.quien_cobra() returns uuid language sql stable set search_path = ''
as $$ select coalesce((app.contingencia() ->> 'usuario')::uuid, auth.uid()) $$;

-- Las cajas en las que una persona puede cobrar: las asignadas; sin asignación, la única de ese tipo y moneda.
create function app.cajas_de_persona(p_org uuid, p_usuario uuid, p_tipo text, p_moneda text) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select a.caja_id from app.caja_usuario a where a.org_id = p_org and a.user_id = p_usuario and a.tipo = p_tipo and a.moneda = p_moneda
  union all
  select (array_agg(k.id))[1] from app.caja k where k.org_id = p_org and k.tipo = p_tipo and k.moneda = p_moneda
    and not exists (select 1 from app.caja_usuario a where a.org_id = p_org and a.user_id = p_usuario and a.tipo = p_tipo and a.moneda = p_moneda)
  having count(*) = 1
$$;

create or replace function app.caja_propia(p_org uuid, p_tipo text, p_moneda text) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select a.caja_id from app.caja_usuario a where a.org_id = p_org and a.user_id = app.quien_cobra() and a.tipo = p_tipo and a.moneda = p_moneda and a.habitual),
    (select (array_agg(k.id))[1] from app.caja k where k.org_id = p_org and k.tipo = p_tipo and k.moneda = p_moneda having count(*) = 1))
$$;
revoke execute on function app.quien_cobra(), app.cajas_de_persona(uuid, uuid, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- el único punto que resuelve y comprueba la caja de un cobro
select pg_temp.parche_caja('app.caja_de(uuid,text,text)', 'p_moneda text)', 'p_moneda text, p_caja text DEFAULT NULL::text)');
drop function app.caja_de(uuid, text, text);
select pg_temp.parche_caja('app.caja_de(uuid,text,text,text)', '  v_id := app.caja_propia(p_org, p_tipo, p_moneda);
', '  if p_caja is not null then
    select k.id into v_id from app.caja k where k.org_id = p_org and k.codigo = p_caja and k.tipo = p_tipo and k.moneda = p_moneda;
    if not found then
      raise exception ''La caja % no es una caja % en %. Recarga la página y vuelve a intentar.'', p_caja,
        case p_tipo when ''ingresos'' then ''general'' else ''de '' || p_tipo end, case p_moneda when ''BOB'' then ''bolivianos'' else ''dólares'' end using errcode = ''P0001'';
    end if;
    if not exists (select 1 from app.cajas_de_persona(p_org, app.quien_cobra(), p_tipo, p_moneda) c where c = v_id) then
      raise exception ''La caja % no está asignada a quien cobra. Recarga la página y vuelve a intentar.'', p_caja using errcode = ''P0001'';
    end if;
    -- Sin plan activo se cobra igual que siempre; con plan, la cuenta de la caja elegida tiene que estar activa.
    -- Un papel del talonario no lo exige: puede ser de antes de un cambio de plan y el dinero ya entró.
    if app.contingencia() is null and exists (select 1 from app.plan_cuentas p where p.org_id = p_org and p.vigente_desde <= app.hoy(p_org))
       and not (select app.cuenta_sirve_de_caja(p_org, k.cuenta_codigo, k.moneda) from app.caja k where k.id = v_id) then
      raise exception ''La caja % está inactiva: su cuenta contable no está activa en el plan. Avisa a Contabilidad.'', p_caja using errcode = ''P0001'';
    end if;
    return v_id;
  end if;
  v_id := app.caja_propia(p_org, p_tipo, p_moneda);
');
revoke execute on function app.caja_de(uuid, text, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- hojas y frecuencias: la caja baja por app.cobrar
select pg_temp.parche_caja('app.cobrar(text,uuid,uuid,date[],int,numeric,numeric,int,numeric)',
  'p_precio numeric DEFAULT NULL::numeric)', 'p_precio numeric DEFAULT NULL::numeric, p_caja text DEFAULT NULL::text, p_caja_ahorro text DEFAULT NULL::text)');
drop function app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int, numeric);
-- Un reintento no cambia de caja: con otra elegida es «otros datos». Sin elegir, devuelve lo registrado.
select pg_temp.parche_caja('app.cobrar(text,uuid,uuid,date[],int,numeric,numeric,int,numeric,text,text)',
  $a$                            from app.cobro_items(v_org, p_uso, p_lunes, p_gestion) x) then$a$,
  $d$                            from app.cobro_items(v_org, p_uso, p_lunes, p_gestion) x)
       or exists (select 1 from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
                  where o.org_id = v_org and o.grupo_id = p_clave and o.revierte_a is null
                    and k.codigo <> case k.tipo when 'ahorro' then p_caja_ahorro else p_caja end) then$d$);
select pg_temp.parche_caja('app.cobrar(text,uuid,uuid,date[],int,numeric,numeric,int,numeric,text,text)',
  $a$app.caja_de(v_org, 'ingresos', 'BOB'));$a$, $d$app.caja_de(v_org, 'ingresos', 'BOB', p_caja));$d$);
select pg_temp.parche_caja('app.cobrar(text,uuid,uuid,date[],int,numeric,numeric,int,numeric,text,text)',
  $a$app.caja_de(v_org, 'ahorro', 'BOB'));$a$, $d$app.caja_de(v_org, 'ahorro', 'BOB', p_caja_ahorro));$d$);
revoke execute on function app.cobrar(text, uuid, uuid, date[], int, numeric, numeric, int, numeric, text, text) from public, anon, authenticated;

select pg_temp.parche_caja('public.cobrar_hojas(uuid,uuid,date[],numeric,numeric,int,numeric)',
  'p_precio numeric DEFAULT NULL::numeric)', 'p_precio numeric DEFAULT NULL::numeric, p_caja text DEFAULT NULL::text, p_caja_ahorro text DEFAULT NULL::text)');
drop function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int, numeric);
select pg_temp.parche_caja('public.cobrar_hojas(uuid,uuid,date[],numeric,numeric,int,numeric,text,text)',
  'p_atrasadas, p_precio);', 'p_atrasadas, p_precio, p_caja, p_caja_ahorro);');
revoke execute on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int, numeric, text, text) from public, anon;
grant execute on function public.cobrar_hojas(uuid, uuid, date[], numeric, numeric, int, numeric, text, text) to authenticated;

do $$
declare
  v_f record;
begin
  for v_f in select * from (values ('nivelar_hojas', 'uuid,uuid,int,numeric,numeric'),
                                   ('cobrar_frecuencias', 'uuid,uuid,date[],numeric,numeric'),
                                   ('cobrar_frecuencia_anual', 'uuid,uuid,int,numeric,numeric')) t (nombre, args) loop
    perform pg_temp.parche_caja(format('public.%s(%s)', v_f.nombre, v_f.args)::regprocedure,
      'p_precio numeric DEFAULT NULL::numeric)', 'p_precio numeric DEFAULT NULL::numeric, p_caja text DEFAULT NULL::text)');
    execute format('drop function public.%s(%s)', v_f.nombre, v_f.args);
    perform pg_temp.parche_caja(format('public.%s(%s,text)', v_f.nombre, v_f.args)::regprocedure, 'p_precio => p_precio);', 'p_precio => p_precio, p_caja => p_caja);');
    execute format('revoke execute on function public.%s(%s,text) from public, anon', v_f.nombre, v_f.args);
    execute format('grant execute on function public.%s(%s,text) to authenticated', v_f.nombre, v_f.args);
  end loop;
end $$;

-- ---------------------------------------------------------------- otros ingresos, ahorro y devolución: la caja va en los datos
select pg_temp.parche_caja('public.registrar_ingreso(text,jsonb,boolean)', $a$'gestion', 'moneda'];$a$, $d$'gestion', 'moneda', 'caja'];$d$);
select pg_temp.parche_caja('public.registrar_ingreso(text,jsonb,boolean)',
  $a$array['fondo', 'pagador', 'glosa', 'respaldo'] loop$a$, $d$array['fondo', 'pagador', 'glosa', 'respaldo', 'caja'] loop$d$);
select pg_temp.parche_caja('public.registrar_ingreso(text,jsonb,boolean)',
  $a$or v_o.serie in ('HR', 'AH', 'EG')$a$,
  $d$or v_o.serie in ('HR', 'AH', 'EG')
       or exists (select 1 from app.caja k where k.id = v_o.caja_id and k.codigo <> p_datos ->> 'caja')$d$);
select pg_temp.parche_caja('public.registrar_ingreso(text,jsonb,boolean)',
  $a$app.caja_de(v_org, 'ingresos', v_mon));$a$, $d$app.caja_de(v_org, 'ingresos', v_mon, p_datos ->> 'caja'));$d$);

select pg_temp.parche_caja('public.registrar_ahorro(text,jsonb)', $a$'moneda', 'motivo'];$a$, $d$'moneda', 'motivo', 'caja'];$d$);
select pg_temp.parche_caja('public.registrar_ahorro(text,jsonb)',
  'or v_prev.caja_destino_id is not null then',
  $d$or v_prev.caja_destino_id is not null
       or exists (select 1 from app.caja k where k.id = v_prev.caja_id and k.codigo <> p_datos ->> 'caja') then$d$);
select pg_temp.parche_caja('public.registrar_ahorro(text,jsonb)',
  $a$app.caja_de(v_org, 'ahorro', v_moneda));$a$, $d$app.caja_de(v_org, 'ahorro', v_moneda, p_datos ->> 'caja'));$d$);

select pg_temp.parche_caja(p.oid, $a$v_perm text[] := array[$a$, $d$v_perm text[] := array['caja', $d$)
from pg_proc p where p.oid = 'public.registrar_devolucion_ahorro(text,jsonb)'::regprocedure;
select pg_temp.parche_caja('public.registrar_devolucion_ahorro(text,jsonb)',
  'or v_prev.total <> v_importe or v_prev.moneda <> v_moneda then',
  $d$or v_prev.total <> v_importe or v_prev.moneda <> v_moneda
       or exists (select 1 from app.caja k where k.id = v_prev.caja_id and k.codigo <> p_datos ->> 'caja') then$d$);
select pg_temp.parche_caja('public.registrar_devolucion_ahorro(text,jsonb)',
  $a$app.caja_de(v_org, 'ahorro', v_moneda)) for update;$a$, $d$app.caja_de(v_org, 'ahorro', v_moneda, p_datos ->> 'caja')) for update;$d$);

-- ---------------------------------------------------------------- material: el reintento ya compara los datos enteros (huella)
select pg_temp.parche_caja('app.inventario_abrir(uuid,date)', 'p_fecha date)', 'p_fecha date, p_caja text DEFAULT NULL::text)');
drop function app.inventario_abrir(uuid, date);
select pg_temp.parche_caja('app.inventario_abrir(uuid,date,text)',
  $a$app.caja_de(p_org, 'ingresos', 'BOB'))$a$, $d$app.caja_de(p_org, 'ingresos', 'BOB', p_caja))$d$);
revoke execute on function app.inventario_abrir(uuid, date, text) from public, anon, authenticated;

select pg_temp.parche_caja('public.vender(text,jsonb)', $a$array['lineas', 'total', 'persona_id', 'vehiculo_id']$a$, $d$array['lineas', 'total', 'persona_id', 'vehiculo_id', 'caja']$d$);
select pg_temp.parche_caja('public.vender(text,jsonb)', 'app.inventario_abrir(v_org, v_hoy);', 'app.inventario_abrir(v_org, v_hoy, p_datos ->> ''caja'');');
select pg_temp.parche_caja('public.comprar_articulos(text,jsonb)', $a$'vencimiento', 'descripcion'], 'la compra'$a$, $d$'vencimiento', 'descripcion', 'caja'], 'la compra'$d$);
select pg_temp.parche_caja('public.comprar_articulos(text,jsonb)', 'app.inventario_abrir(v_org, v_hoy);', 'app.inventario_abrir(v_org, v_hoy, p_datos ->> ''caja'');');
select pg_temp.parche_caja('public.comprar_articulos(text,jsonb)',
  '  v_res := app.inventario_repetida(',
  $d$  if v_forma = 'credito' and p_datos ? 'caja' then
    raise exception 'al crédito no sale dinero de ninguna caja' using errcode = 'P0001';
  end if;
  v_res := app.inventario_repetida($d$);

-- ---------------------------------------------------------------- talonario: la caja elegida pasa a la función de cobro
select pg_temp.parche_caja('public.registrar_contingencia(date,uuid,text,text,jsonb)',
  $a$(p_args ->> 'p_atrasadas')::int, (p_args ->> 'p_precio')::numeric)$a$,
  $d$(p_args ->> 'p_atrasadas')::int, (p_args ->> 'p_precio')::numeric, p_args ->> 'p_caja', p_args ->> 'p_caja_ahorro')$d$);
select pg_temp.parche_caja('public.registrar_contingencia(date,uuid,text,text,jsonb)',
  $a$(p_args ->> 'p_total_esperado')::numeric, (p_args ->> 'p_precio')::numeric)$a$,
  $d$(p_args ->> 'p_total_esperado')::numeric, (p_args ->> 'p_precio')::numeric, p_args ->> 'p_caja')$d$, 3);

-- ---------------------------------------------------------------- arqueo y responsables: todas las cajas de la persona, no una
select pg_temp.parche_caja('app.exigir_contar(uuid,uuid)',
  'k.id = app.caja_propia(p_org, k.tipo, k.moneda)', 'k.id in (select app.cajas_de_persona(p_org, auth.uid(), k.tipo, k.moneda))');
select pg_temp.parche_caja('public.cajas_arqueo()',
  'k.id = app.caja_propia(v_org, k.tipo, k.moneda)', 'k.id in (select app.cajas_de_persona(v_org, auth.uid(), k.tipo, k.moneda))');
select pg_temp.parche_caja('public.ahorro_responsables()',
  $a$max(k.nombre) filter (where k.tipo = 'ingresos') as ingresos, max(k.nombre) filter (where k.tipo = 'ahorro') as ahorro$a$,
  $d$string_agg(k.nombre, ', ' order by k.codigo) filter (where k.tipo = 'ingresos') as ingresos, string_agg(k.nombre, ', ' order by k.codigo) filter (where k.tipo = 'ahorro') as ahorro$d$);
select pg_temp.parche_caja('public.ahorro_responsables()',
  $a$k.id = coalesce(
        (select a.caja_id from app.caja_usuario a where a.org_id = v_org and a.user_id = r.user_id and a.tipo = k.tipo and a.moneda = 'BOB'),
        (select (array_agg(x.id))[1] from app.caja x where x.org_id = v_org and x.tipo = k.tipo and x.moneda = 'BOB' having count(*) = 1))) c$a$,
  $d$k.id in (select app.cajas_de_persona(v_org, r.user_id, k.tipo, 'BOB'))) c$d$);

-- ---------------------------------------------------------------- lo que las pantallas muestran y Configuración cambia
-- Las cajas en las que cobra quien llama (o, con el talonario, quien cobró el papel: solo Administración y Contabilidad preguntan por otro).
create function public.cajas_cobro(p_usuario uuid default null) returns table (codigo text, nombre text, tipo text, moneda text, habitual boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_u uuid := coalesce(p_usuario, auth.uid());
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'SEC', 'VEN');
  if v_u <> auth.uid() and app.rol_actual() not in ('ADM', 'CON') then
    raise exception 'Tu rol no ve las cajas de otra persona.' using errcode = '42501';
  end if;
  return query
  select k.codigo, k.nombre, k.tipo, k.moneda,
         coalesce(k.id = coalesce(
           (select a.caja_id from app.caja_usuario a where a.org_id = v_org and a.user_id = v_u and a.tipo = k.tipo and a.moneda = k.moneda and a.habitual),
           (select (array_agg(x.id))[1] from app.caja x where x.org_id = v_org and x.tipo = k.tipo and x.moneda = k.moneda having count(*) = 1)), false)
  from app.caja k
  where k.org_id = v_org and k.tipo <> 'banco' and k.id in (select app.cajas_de_persona(v_org, v_u, k.tipo, k.moneda))
    and (not exists (select 1 from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde <= app.hoy(v_org))
         or app.cuenta_sirve_de_caja(v_org, k.cuenta_codigo, k.moneda))
  order by k.tipo desc, k.moneda, 5 desc, k.codigo;
end $$;
revoke execute on function public.cajas_cobro(uuid) from public, anon;
grant execute on function public.cajas_cobro(uuid) to authenticated;

-- asignar_caja sigue siendo «usa esta»: queda como única de su tipo y moneda (p_caja nulo las quita todas).
create or replace function public.asignar_caja(p_usuario uuid, p_tipo text, p_moneda text, p_caja text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_caja uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_usuario is null or p_tipo is null or p_tipo not in ('ingresos', 'ahorro') or p_moneda is null or p_moneda not in ('BOB', 'USD') then
    raise exception 'Elige el usuario, el tipo de caja y la moneda.' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('caja_usuario:' || v_org::text, 0));
  if p_caja is null then
    delete from app.caja_usuario a where a.org_id = v_org and a.user_id = p_usuario and a.tipo = p_tipo and a.moneda = p_moneda;
    return;
  end if;
  select k.id into v_caja from app.caja k where k.org_id = v_org and k.codigo = p_caja and k.tipo = p_tipo and k.moneda = p_moneda;
  if not found then
    raise exception 'La caja % no es de % en %.', p_caja, p_tipo, p_moneda using errcode = 'P0001';
  end if;
  if exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = p_usuario and a.caja_id = v_caja) then
    delete from app.caja_usuario a where a.org_id = v_org and a.user_id = p_usuario and a.tipo = p_tipo and a.moneda = p_moneda and a.caja_id <> v_caja;
    update app.caja_usuario a set habitual = true where a.org_id = v_org and a.user_id = p_usuario and a.caja_id = v_caja and not a.habitual;
  else
    delete from app.caja_usuario a where a.org_id = v_org and a.user_id = p_usuario and a.tipo = p_tipo and a.moneda = p_moneda and not a.habitual;
    insert into app.caja_usuario (org_id, user_id, caja_id, tipo, moneda, habitual) values (v_org, p_usuario, v_caja, p_tipo, p_moneda, true)
    on conflict (org_id, user_id, tipo, moneda) where habitual do update set caja_id = excluded.caja_id;
  end if;
end $$;

-- Devuelve el nombre de la caja que quedó como habitual al quitar la que lo era; si no, nulo.
create function public.cambiar_caja_asignada(p_usuario uuid, p_caja text, p_accion text) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_k app.caja;
  v_era boolean;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_usuario is null or p_caja is null or p_accion is null or p_accion not in ('agregar', 'habitual', 'quitar') then
    raise exception 'Elige el usuario y la caja.' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('caja_usuario:' || v_org::text, 0));
  select * into v_k from app.caja k where k.org_id = v_org and k.codigo = p_caja and k.tipo <> 'banco';
  if not found then
    raise exception 'Elige una caja: la cuenta de banco no se asigna.' using errcode = 'P0001';
  end if;
  if p_accion = 'agregar' then
    insert into app.caja_usuario (org_id, user_id, caja_id, tipo, moneda) values (v_org, p_usuario, v_k.id, v_k.tipo, v_k.moneda)
    on conflict (org_id, user_id, caja_id) do nothing;
    return null;
  end if;
  if not exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = p_usuario and a.caja_id = v_k.id) then
    raise exception 'Esa caja no está asignada a ese usuario. Recarga la página.' using errcode = 'P0001';
  end if;
  if p_accion = 'habitual' then
    update app.caja_usuario a set habitual = false
    where a.org_id = v_org and a.user_id = p_usuario and a.tipo = v_k.tipo and a.moneda = v_k.moneda and a.habitual and a.caja_id <> v_k.id;
    update app.caja_usuario a set habitual = true where a.org_id = v_org and a.user_id = p_usuario and a.caja_id = v_k.id and not a.habitual;
    return null;
  end if;
  delete from app.caja_usuario a where a.org_id = v_org and a.user_id = p_usuario and a.caja_id = v_k.id returning a.habitual into v_era;
  -- Si era la habitual y quedan otras, pasa a serlo la primera por código.
  update app.caja_usuario a set habitual = true
  where a.id = (select x.id from app.caja_usuario x join app.caja k on k.org_id = x.org_id and k.id = x.caja_id
                where x.org_id = v_org and x.user_id = p_usuario and x.tipo = v_k.tipo and x.moneda = v_k.moneda order by k.codigo limit 1)
    and not exists (select 1 from app.caja_usuario h
                    where h.org_id = v_org and h.user_id = p_usuario and h.tipo = v_k.tipo and h.moneda = v_k.moneda and h.habitual);
  if v_era then
    return (select k.nombre from app.caja_usuario a join app.caja k on k.org_id = a.org_id and k.id = a.caja_id
            where a.org_id = v_org and a.user_id = p_usuario and a.tipo = v_k.tipo and a.moneda = v_k.moneda and a.habitual);
  end if;
  return null;
end $$;
revoke execute on function public.cambiar_caja_asignada(uuid, text, text) from public, anon;
grant execute on function public.cambiar_caja_asignada(uuid, text, text) to authenticated;

drop function pg_temp.parche_caja(regprocedure, text, text, int);
