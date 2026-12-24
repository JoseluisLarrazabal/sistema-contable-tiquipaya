-- CAJ-01: una caja de efectivo por responsable y el ahorro al banco a mano (docs/plan-cajas-por-responsable.md).

-- Se reescriben las funciones vigentes por texto, como en inventario: la rama de apertura parcha varias de ellas.
-- El CLI aplica todas las migraciones en una sesión: otra puede tener un parchar con esta firma, así que se reemplaza y se borra al final.
create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de cajas («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- cajas y bancos
drop index app.caja_tipo_moneda_efectivo;
alter table app.caja add column uso text;
alter table app.caja add constraint caja_tipo_moneda unique (org_id, id, tipo, moneda);

-- El banco al que hoy pasa el ahorro, y no los ingresos, es el de ahorros. Después el ahorro deja de pasar solo.
update app.caja b set uso = case when exists (select 1 from app.caja a where a.org_id = b.org_id and a.destino_id = b.id and a.tipo = 'ahorro')
                                  and not exists (select 1 from app.caja i where i.org_id = b.org_id and i.destino_id = b.id and i.tipo = 'ingresos')
                                 then 'ahorro' else 'general' end
where b.tipo = 'banco';
update app.caja set destino_id = null where tipo = 'ahorro' and destino_id is not null;
alter table app.caja add constraint caja_uso check ((tipo = 'banco') = (uso is not null) and coalesce(uso, 'general') in ('general', 'ahorro'));

-- El lado del dinero: el ahorro de los socios no se cruza con lo del sindicato.
create function app.caja_lado(p_caja app.caja) returns text language sql immutable set search_path = ''
as $$ select case p_caja.tipo when 'banco' then p_caja.uso when 'ahorro' then 'ahorro' else 'general' end $$;
revoke execute on function app.caja_lado(app.caja) from public, anon, authenticated;

select pg_temp.parchar('app.caja_destino_validar()',
  $a$if new.destino_id is not null and (new.tipo = 'banco' or$a$,
  $d$if new.tipo = 'banco' and new.uso is null then
    new.uso := 'general';
  end if;
  if new.destino_id is not null and new.tipo = 'ahorro' then
    raise exception 'La caja de ahorro no pasa sola al banco: se deposita con un traspaso al banco de ahorros.' using errcode = 'P0001';
  end if;
  if new.destino_id is not null and (new.tipo = 'banco' or$d$);
select pg_temp.parchar('app.caja_destino_validar()',
  $a$b.tipo = 'banco' and b.moneda = new.moneda)) then$a$,
  $d$b.tipo = 'banco' and b.moneda = new.moneda and b.uso = 'general')) then$d$);

select pg_temp.parchar('app.caja_validar()',
  $a$  return new;$a$,
  $d$  if old.tipo = 'banco' and new.uso is distinct from old.uso
     and (exists (select 1 from app.operacion o where o.org_id = old.org_id and (o.caja_id = old.id or o.caja_destino_id = old.id))
          or exists (select 1 from app.caja c where c.org_id = old.org_id and c.destino_id = old.id)) then
    raise exception 'La cuenta % ya tiene movimientos o recibe el pase del cierre: su uso (general o ahorro) no cambia.', old.codigo using errcode = 'P0001';
  end if;
  return new;$d$);

-- El uso de la cuenta de banco: nuevo parámetro opcional (nulo = general al crear, sin cambio al editar).
select pg_temp.parchar('public.guardar_cuenta_bancaria(text, text, text, text, text, text)',
  'p_cuenta_codigo text)', 'p_cuenta_codigo text, p_uso text DEFAULT NULL::text)');
drop function public.guardar_cuenta_bancaria(text, text, text, text, text, text);
select pg_temp.parchar('public.guardar_cuenta_bancaria(text, text, text, text, text, text, text)',
  $a$  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));$a$,
  $d$  if p_uso is not null and p_uso not in ('general', 'ahorro') then
    raise exception 'El uso de la cuenta de banco es general o ahorro.' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('plan_cuentas:' || v_org::text, 0));$d$);
select pg_temp.parchar('public.guardar_cuenta_bancaria(text, text, text, text, text, text, text)',
  'cuenta_codigo = p_cuenta_codigo where id = v_c.id;', 'cuenta_codigo = p_cuenta_codigo, uso = coalesce(p_uso, uso) where id = v_c.id;');
select pg_temp.parchar('public.guardar_cuenta_bancaria(text, text, text, text, text, text, text)',
  'cuenta_codigo, banco, numero_cuenta)', 'cuenta_codigo, banco, numero_cuenta, uso)');
select pg_temp.parchar('public.guardar_cuenta_bancaria(text, text, text, text, text, text, text)',
  'p_cuenta_codigo, p_banco, p_numero) returning', 'p_cuenta_codigo, p_banco, p_numero, p_uso) returning');
revoke execute on function public.guardar_cuenta_bancaria(text, text, text, text, text, text, text) from public, anon;
grant execute on function public.guardar_cuenta_bancaria(text, text, text, text, text, text, text) to authenticated;

select pg_temp.parchar('public.guardar_caja(text, text, text, text, text)', 'o con ese tipo y moneda, o sobre esa cuenta', 'o sobre esa cuenta contable');

create or replace view public.v_cajas_catalogo with (security_invoker = true) as
  select id, codigo, nombre, tipo, moneda, cuenta_codigo, banco, numero_cuenta, uso from app.caja;

-- ---------------------------------------------------------------- quién usa cada caja
create table app.caja_usuario (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  user_id uuid not null references auth.users (id),
  caja_id uuid not null,
  tipo text not null check (tipo in ('ingresos', 'ahorro')), -- un banco no se asigna
  moneda text not null,
  creado_por uuid default auth.uid(),
  created_at timestamptz not null default now(),
  foreign key (org_id, caja_id, tipo, moneda) references app.caja (org_id, id, tipo, moneda),
  unique (org_id, user_id, tipo, moneda)
);
comment on table app.caja_usuario is 'bitacora:{"modulo":"Cajas y recibos","nombre":"Caja asignada","registro":["user_id","caja_id"]}';

create function app.caja_usuario_validar() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if not exists (select 1 from app.usuario_rol r where r.org_id = new.org_id and r.user_id = new.user_id and r.activo) then
    raise exception 'Solo se asigna una caja a un usuario activo de la organización.' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function app.caja_usuario_validar() from public, anon, authenticated;
create trigger caja_usuario_validar before insert or update on app.caja_usuario for each row execute function app.caja_usuario_validar();
select app.auditar_tabla('app.caja_usuario');

alter table app.caja_usuario enable row level security;
revoke all on app.caja_usuario from public, anon, authenticated;
grant select on app.caja_usuario to authenticated;
create policy caja_usuario_select on app.caja_usuario for select to authenticated
  using (org_id = app.org_actual() and (user_id = auth.uid() or app.rol_actual() in ('ADM', 'CON', 'VEN', 'FIS')));

create view public.v_caja_usuarios with (security_invoker = true) as
  select a.user_id, k.codigo, k.nombre, a.tipo, a.moneda
  from app.caja_usuario a join app.caja k on k.org_id = a.org_id and k.id = a.caja_id;
revoke all on public.v_caja_usuarios from public, anon, authenticated;
grant select on public.v_caja_usuarios to authenticated;

-- La caja de quien llama: la asignada; sin asignación, la única de ese tipo y moneda (así una organización con una por tipo sigue igual).
create function app.caja_propia(p_org uuid, p_tipo text, p_moneda text) returns uuid
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    (select a.caja_id from app.caja_usuario a where a.org_id = p_org and a.user_id = auth.uid() and a.tipo = p_tipo and a.moneda = p_moneda),
    (select (array_agg(k.id))[1] from app.caja k where k.org_id = p_org and k.tipo = p_tipo and k.moneda = p_moneda having count(*) = 1))
$$;
revoke execute on function app.caja_propia(uuid, text, text) from public, anon, authenticated;

-- Para cobrar o pagar. Nulo si no hay ninguna caja (cada operación ya tiene su mensaje de «falta configurar»).
-- El candado compartido impide reasignar entre que se resuelve la caja y el COMMIT.
create function app.caja_de(p_org uuid, p_tipo text, p_moneda text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_id uuid;
begin
  perform pg_advisory_xact_lock_shared(hashtextextended('caja_usuario:' || p_org::text, 0));
  v_id := app.caja_propia(p_org, p_tipo, p_moneda);
  if v_id is null and exists (select 1 from app.caja k where k.org_id = p_org and k.tipo = p_tipo and k.moneda = p_moneda) then
    raise exception 'No tienes una caja de % en % asignada. Pídela a Contabilidad en Configuración, Cajas.',
      p_tipo, case p_moneda when 'BOB' then 'bolivianos' else 'dólares' end using errcode = 'P0001';
  end if;
  return v_id;
end $$;
revoke execute on function app.caja_de(uuid, text, text) from public, anon, authenticated;

create function public.asignar_caja(p_usuario uuid, p_tipo text, p_moneda text, p_caja text default null) returns void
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
  insert into app.caja_usuario (org_id, user_id, caja_id, tipo, moneda) values (v_org, p_usuario, v_caja, p_tipo, p_moneda)
  on conflict (org_id, user_id, tipo, moneda) do update set caja_id = excluded.caja_id;
end $$;
revoke execute on function public.asignar_caja(uuid, text, text, text) from public, anon;
grant execute on function public.asignar_caja(uuid, text, text, text) to authenticated;

create function public.usuarios_de_caja() returns table (id uuid, email text, rol text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');
  -- VEN y FIS no ven usuarios ni roles (docs/plan-roles.md): solo el correo de quien lleva una caja.
  return query
  select r.user_id, u.email::text, case when app.rol_actual() in ('ADM', 'CON') then r.rol::text end
  from app.usuario_rol r join auth.users u on u.id = r.user_id
  where r.org_id = v_org and r.activo and r.rol <> 'FIS'
    and (app.rol_actual() in ('ADM', 'CON') or exists (select 1 from app.caja_usuario a where a.org_id = v_org and a.user_id = r.user_id))
  order by u.email;
end $$;
revoke execute on function public.usuarios_de_caja() from public, anon;
grant execute on function public.usuarios_de_caja() to authenticated;

-- Quién usa la caja de cada quien: avisa si alguien que cobra no tiene caja y hay más de una para elegir.
create function app.sin_caja(p_org uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select string_agg(u.email || ' (' || t.nombre || ')', ', ' order by u.email, t.nombre)
  from app.usuario_rol r
  join auth.users u on u.id = r.user_id
  join (values ('ingresos', 'BOB', 'ingresos Bs', array['CON', 'AUX', 'VEN']),
               ('ahorro', 'BOB', 'ahorro Bs', array['CON', 'AUX', 'SEC']),
               ('ahorro', 'USD', 'ahorro $us', array['CON', 'AUX', 'SEC'])) t (tipo, moneda, nombre, roles) on r.rol::text = any (t.roles)
  where r.org_id = p_org and r.activo
    and (select count(*) from app.caja k where k.org_id = p_org and k.tipo = t.tipo and k.moneda = t.moneda) > 1
    and not exists (select 1 from app.caja_usuario a where a.org_id = p_org and a.user_id = r.user_id and a.tipo = t.tipo and a.moneda = t.moneda)
$$;
revoke execute on function app.sin_caja(uuid) from public, anon, authenticated;

select pg_temp.parchar('public.estado_configuracion()',
  $a$else v_n || ' caja(s) configuradas.' end;$a$,
  $d$else v_n || ' caja(s) configuradas.' end;
  if app.sin_caja(v_org) is not null then
    aviso := true;
    detalle := detalle || ' Sin caja asignada: ' || app.sin_caja(v_org) || '.';
  end if;$d$);

-- ---------------------------------------------------------------- cobrar y pagar: cada quien en su caja
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  $a$where k.org_id = v_org and k.tipo = 'ingresos' and k.moneda = 'BOB';$a$,
  $d$where k.id = (select app.caja_de(v_org, 'ingresos', 'BOB'));$d$);
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  $a$where k.org_id = v_org and k.tipo = 'ahorro' and k.moneda = 'BOB';$a$,
  $d$where k.id = (select app.caja_de(v_org, 'ahorro', 'BOB'));$d$);
-- Hasta hoy la caja compartida serializaba dos cobros del mismo vehículo. Con una caja por cajero lo hace el vehículo.
-- «no key update» y no «update»: otra operación del mismo vehículo inserta con su clave foránea mientras tiene la serie.
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'v.id = p_vehiculo for update;', 'v.id = p_vehiculo for no key update;');
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'v.id = p_vehiculo for share;', 'v.id = p_vehiculo for no key update;');

select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  $a$where k.org_id = v_org and k.tipo = 'ingresos' and k.moneda = 'BOB';$a$,
  $d$where k.id = (select app.caja_de(v_org, 'ingresos', 'BOB'));$d$);
-- El aviso de duplicado mira todas las cajas, y el candado por concepto reemplaza al de la caja compartida.
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  'if not p_aceptar_duplicado then',
  $d$perform pg_advisory_xact_lock(hashtextextended('duplicado:' || v_org::text || ':' || v_conc.id::text, 0));
  if not p_aceptar_duplicado then$d$);
select pg_temp.parchar('public.registrar_ingreso(text, jsonb, boolean)',
  'and o.caja_id = v_caja and l.concepto_id = v_conc.id', $d$and o.moneda = 'BOB' and l.concepto_id = v_conc.id$d$);
select pg_temp.parchar('public.registrar_egreso(text, jsonb, boolean)',
  'if not p_aceptar_duplicado then',
  $d$perform pg_advisory_xact_lock(hashtextextended('duplicado:' || v_org::text || ':' || v_conc.id::text, 0));
  if not p_aceptar_duplicado then$d$);
select pg_temp.parchar('public.registrar_egreso(text, jsonb, boolean)',
  'and o.caja_id = v_caja and l.concepto_id = v_conc.id',
  'and o.moneda = (select z.moneda from app.caja z where z.id = v_caja) and l.concepto_id = v_conc.id');

select pg_temp.parchar('public.registrar_ahorro(text, jsonb)',
  $a$where k.org_id = v_org and k.tipo = 'ahorro' and k.moneda = v_moneda;$a$,
  $d$where k.id = (select app.caja_de(v_org, 'ahorro', v_moneda));$d$);
select pg_temp.parchar('app.inventario_abrir(uuid, date)',
  $a$where k.org_id = p_org and k.tipo = 'ingresos' and k.moneda = 'BOB';$a$,
  $d$where k.id = (select app.caja_de(p_org, 'ingresos', 'BOB'));$d$);

-- La carga de apertura busca «la» caja de ahorro: pasa por la misma función que los cobros.
select pg_temp.parchar('app.apertura_validar(uuid, jsonb)',
  $a$where k.org_id = p_org and k.tipo = 'ahorro' and k.moneda = v_moneda;$a$,
  $d$where k.id = (select app.caja_de(p_org, 'ahorro', v_moneda));$d$);

-- ---------------------------------------------------------------- ahorro e ingresos no se cruzan
-- El ahorro ya no sale solo al cerrar: se mueve a mano entre cajas de ahorro y el banco de ahorros.
select pg_temp.parchar('app.operacion_tesoreria()',
  $a$    -- El ahorro sale a banco solo con el pase del cierre, hacia el destino de su caja (punto 19), y vuelve solo al anular ese pase.
    if (v_ct = 'ahorro' or v_dt = 'ahorro') and new.origen is distinct from 'cierre_pase' and not exists (
         select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = 'cierre_pase') then
      raise exception 'La caja de ahorro no se traspasa: es dinero de los socios en custodia y se guarda separado.' using errcode = 'P0001';
    end if;
$a$, '');
-- La anulación no se revisa: deshace exactamente lo que ya pasó.
select pg_temp.parchar('app.operacion_tesoreria()',
  'if new.tc is not null and new.revierte_a is null then',
  $d$if new.caja_destino_id is not null and new.revierte_a is null
     and (select app.caja_lado(k) from app.caja k where k.id = new.caja_id)
         is distinct from (select app.caja_lado(k) from app.caja k where k.id = new.caja_destino_id) then
    raise exception 'El ahorro es dinero de los socios en custodia: solo se mueve entre cajas de ahorro y el banco de ahorros. No se cruza con la caja de ingresos ni con el banco general.'
      using errcode = 'P0001';
  end if;
  if new.tc is not null and new.revierte_a is null then$d$);
select pg_temp.parchar('public.registrar_traspaso(text, jsonb, boolean)',
  $a$if v_o.tipo = 'ahorro' or v_d.tipo = 'ahorro' then
    raise exception 'La caja de ahorro no se traspasa: es dinero de los socios en custodia y se guarda separado.' using errcode = 'P0001';$a$,
  $d$if app.caja_lado(v_o) <> app.caja_lado(v_d) then
    raise exception 'El ahorro es dinero de los socios en custodia: solo se mueve entre cajas de ahorro y el banco de ahorros. No se cruza con la caja de ingresos ni con el banco general.'
      using errcode = 'P0001';$d$);

-- ---------------------------------------------------------------- arqueo y cierre por caja
-- Para cerrar el día se cuentan las cajas de ingresos; la de ahorro puede contarse, pero no lo frena.
select pg_temp.parchar('app.cierre_cajas(uuid, date, uuid)',
  's.saldo <> 0 or exists (select 1', $d$k.tipo = 'ingresos' and s.saldo <> 0 or k.tipo = 'ingresos' and exists (select 1$d$);
select pg_temp.parchar('public.cierre_configuracion()',
  $a$'moneda', k.moneda, 'destino', b.codigo$a$, $d$'moneda', k.moneda, 'tipo', k.tipo, 'destino', b.codigo$d$);
select pg_temp.parchar('public.cierre_configuracion()',
  $a$'moneda', k.moneda) order by k.codigo)$a$, $d$'moneda', k.moneda, 'uso', k.uso) order by k.codigo)$d$);

-- Responsable de caja: ADM y CON cuentan cualquiera; AUX la suya y la del delegado; SEC la suya de ahorro. VEN no cuenta.
create function app.exigir_contar(p_org uuid, p_caja uuid) returns void
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_rol app.rol := app.rol_actual();
begin
  if v_rol in ('AUX', 'SEC') and exists (select 1 from app.caja k where k.org_id = p_org and k.id = p_caja) and not exists (
       select 1 from app.caja k where k.org_id = p_org and k.id = p_caja and k.tipo <> 'banco'
       and (k.id = app.caja_propia(p_org, k.tipo, k.moneda) and (v_rol = 'AUX' or k.tipo = 'ahorro')
            or v_rol = 'AUX' and exists (select 1 from app.caja_usuario a
                 join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id and r.activo and r.rol = 'VEN'
                 where a.org_id = p_org and a.caja_id = k.id))) then
    raise exception 'Esa caja no está a tu cargo: la cuenta su responsable o Contabilidad.' using errcode = '42501';
  end if;
end $$;
revoke execute on function app.exigir_contar(uuid, uuid) from public, anon, authenticated;

select pg_temp.parchar('public.registrar_conteo(text, uuid, jsonb, text)',
  $a$app.exigir_rol('ADM', 'CON');$a$, $d$app.exigir_rol('ADM', 'CON', 'AUX', 'SEC');$d$);
select pg_temp.parchar('public.registrar_conteo(text, uuid, jsonb, text)',
  'perform 1 from app.caja k where k.org_id = v_org and k.id = p_caja for update;',
  $d$perform pg_advisory_xact_lock_shared(hashtextextended('caja_usuario:' || v_org::text, 0));
  perform app.exigir_contar(v_org, p_caja);
  perform 1 from app.caja k where k.org_id = v_org and k.id = p_caja for update;$d$);
select pg_temp.parchar('public.cerrar_arqueo(uuid, text)',
  $a$app.exigir_rol('ADM', 'CON');$a$, $d$app.exigir_rol('ADM', 'CON', 'AUX', 'SEC');$d$);
select pg_temp.parchar('public.cerrar_arqueo(uuid, text)',
  'insert into app.arqueo (org_id',
  $d$perform app.exigir_contar(v_org, v_c.caja_id);
  insert into app.arqueo (org_id$d$);
select pg_temp.parchar('public.arqueo_datos(uuid)',
  $a$app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');$a$, $d$app.exigir_rol('ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC');
  perform app.exigir_contar(v_org, p_caja);$d$);
select pg_temp.parchar('public.arqueos_anteriores(uuid, integer)',
  $a$app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');$a$, $d$app.exigir_rol('ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC');
  perform app.exigir_contar(v_org, p_caja);$d$);
select pg_temp.parchar('public.arqueo_detalle(uuid)',
  $a$app.exigir_rol('ADM', 'CON', 'VEN', 'FIS');$a$, $d$app.exigir_rol('ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC');$d$);
select pg_temp.parchar('public.arqueo_detalle(uuid)',
  'return v_j;',
  $d$perform app.exigir_contar(v_org, (v_j ->> 'caja_id')::uuid);
  return v_j;$d$);

-- En la caja del delegado, él firma la constancia como quien entrega.
-- shortcut: mira la asignación de hoy, no la del día del conteo; guardarlo en el conteo si el delegado cambia de caja a menudo.
select pg_temp.parchar('app.arqueo_conteo_json(uuid, uuid)',
  $a$'usuario', (select$a$,
  $d$'del_delegado', exists (select 1 from app.caja_usuario a join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id
        where a.org_id = c.org_id and a.caja_id = c.caja_id and r.activo and r.rol = 'VEN'),
    'usuario', (select$d$);

create function public.cajas_arqueo() returns table (id uuid, codigo text, nombre text, tipo text, moneda text)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_rol app.rol := app.rol_actual();
begin
  perform app.exigir_rol('ADM', 'CON', 'VEN', 'FIS', 'AUX', 'SEC');
  return query
  select k.id, k.codigo, k.nombre, k.tipo, k.moneda from app.caja k
  where k.org_id = v_org and k.tipo <> 'banco'
    and (v_rol not in ('AUX', 'SEC')
         or k.id = app.caja_propia(v_org, k.tipo, k.moneda) and (v_rol = 'AUX' or k.tipo = 'ahorro')
         or v_rol = 'AUX' and exists (select 1 from app.caja_usuario a
              join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id and r.activo and r.rol = 'VEN'
              where a.org_id = v_org and a.caja_id = k.id))
  order by k.moneda, k.tipo desc, k.codigo;
end $$;
revoke execute on function public.cajas_arqueo() from public, anon;
grant execute on function public.cajas_arqueo() to authenticated;

-- ---------------------------------------------------------------- reportes: todas las cajas o una
-- Lo entregado de una caja a otra del mismo tipo y moneda entra y sale: la pantalla lo resta al sumar cajas.
select pg_temp.parchar('public.reporte_caja(text, date, date)',
  'a.fecha <= v_p[2]) as anulado,',
  'a.fecha <= v_p[2]) as anulado, exists (select 1 from k z where z.moneda = k.moneda and z.id = case when cm.caja_id = o.caja_id then o.caja_destino_id else o.caja_id end) as entrega,');
select pg_temp.parchar('public.reporte_caja(text, date, date)',
  'as anulaciones_previas
            from m group by m.caja_id)',
  'as anulaciones_previas,
                   coalesce(sum(m.delta) filter (where m.entrega and m.base > 0 and not m.anulado and m.anula is null), 0) as recibidas,
                   -coalesce(sum(m.delta) filter (where m.entrega and m.base < 0 and not m.anulado and m.anula is null), 0) as hechas
            from m group by m.caja_id)');
select pg_temp.parchar('public.reporte_caja(text, date, date)',
  $a$'anulaciones_previas', coalesce(t.anulaciones_previas, 0),$a$,
  $d$'anulaciones_previas', coalesce(t.anulaciones_previas, 0),
          'entregas_recibidas', coalesce(t.recibidas, 0), 'entregas_hechas', coalesce(t.hechas, 0),$d$);

-- El filtro de ingresos por caja viaja en un ajuste de la transacción: así no cambian las firmas que parcha la rama de apertura.
select pg_temp.parchar('app.filas_ingresos(uuid, date, date)',
  $a$and ca.tipo = 'ingresos'$a$,
  $d$and ca.tipo = 'ingresos' and ca.codigo = coalesce(nullif(current_setting('app.reporte_caja', true), ''), ca.codigo)$d$);
do $$
declare
  v_f text;
begin
  foreach v_f in array array['public.reporte_ingresos', 'public.resumen_ingresos'] loop
    perform pg_temp.parchar(to_regprocedure(v_f || '(date, date)'),
      'p_hasta date DEFAULT NULL::date)', 'p_hasta date DEFAULT NULL::date, p_caja text DEFAULT NULL::text)');
    execute format('drop function %s(date, date)', v_f);
    perform pg_temp.parchar(to_regprocedure(v_f || '(date, date, text)'),
      'return app.ingresos_json(',
      $d$perform set_config('app.reporte_caja', coalesce(p_caja, ''), true);
  return app.ingresos_json($d$);
    execute format('revoke execute on function %s(date, date, text) from public, anon', v_f);
    execute format('grant execute on function %s(date, date, text) to authenticated', v_f);
    execute format('alter function %s(date, date, text) volatile', v_f); -- fija el filtro con set_config
  end loop;
end $$;

-- ---------------------------------------------------------------- orden de los candados con varias cajas
-- Antes la caja compartida ordenaba todo esto; ahora cada quien tiene la suya y los cruces se interbloqueaban.

-- Las series de todos los recibos del cobro, de una vez y por código, como las toma anular_recibos.
select pg_temp.parchar('app.cobrar(text, uuid, uuid, date[], integer, numeric, numeric, integer)',
  'v_junto := case when p_uso',
  $d$perform 1 from app.serie s where s.org_id = v_org and s.codigo in (v_con.serie, v_atr.serie, v_aho.serie) order by s.codigo for no key update;
  v_junto := case when p_uso$d$);

-- La asignación antes que la caja: asignar_caja toma la asignación y después la caja (su clave foránea).
select pg_temp.parchar('public.cerrar_arqueo(uuid, text)',
  'perform 1 from app.caja k where k.org_id = v_org and k.id = v_c.caja_id for update;',
  $d$perform pg_advisory_xact_lock_shared(hashtextextended('caja_usuario:' || v_org::text, 0));
  perform 1 from app.caja k where k.org_id = v_org and k.id = v_c.caja_id for update;$d$);
select pg_temp.parchar('public.registrar_apertura(text, jsonb, text)',
  'perform 1 from app.caja k where k.org_id = v_org and exists (',
  $d$perform pg_advisory_xact_lock_shared(hashtextextended('caja_usuario:' || v_org::text, 0));
  perform 1 from app.caja k where k.org_id = v_org and exists ($d$);

-- La caja antes que el vehículo, como en el cobro: vender tomaba el vehículo y después la caja.
select pg_temp.parchar('app.inventario_abrir(uuid, date)',
  $a$app.caja_de(p_org, 'ingresos', 'BOB'));$a$, $d$app.caja_de(p_org, 'ingresos', 'BOB')) for update;$d$);

-- Al crédito no se mueve efectivo: no hace falta caja.
select pg_temp.parchar('public.comprar_articulos(text, jsonb)',
  'v_caja := app.inventario_abrir(v_org, v_hoy);',
  $d$if v_forma = 'contado' then
    v_caja := app.inventario_abrir(v_org, v_hoy);
  else
    perform app.bloquear_plan_compartido(v_org);
    perform app.exigir_periodo_abierto(v_org, v_hoy);
    perform app.plan_vigente(v_org, v_hoy);
  end if;$d$);

-- Anular una nivelación mientras otra caja cobra la gestión siguiente: el cobro lee lo debido con el vehículo tomado.
select pg_temp.parchar('public.anular_recibos(uuid[], text)',
  '-- Las deudas que esas operaciones mueven',
  $d$perform 1 from app.vehiculo v where v.org_id = v_org and v.id in (
    select o.vehiculo_id from app.operacion o where o.org_id = v_org and o.id = any (v_ids)) order by v.id for no key update;
  -- Las deudas que esas operaciones mueven$d$);

drop function pg_temp.parchar(regprocedure, text, text);
