-- ROL-06: el delegado solo mira (CEO, 23-dic-2026). Vender hojas y registrar ahorro quedan apagados y Administración los habilita por separado.
-- El control está en app.caja_de, por donde pasa todo cobro: quien no puede cobrar no tiene caja donde hacerlo.

create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración del delegado («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- Ajustes de la organización (app.org ya se audita).
alter table app.org add column delegado_hojas boolean not null default false, add column delegado_ahorro boolean not null default false;
create or replace view public.v_ajustes with (security_invoker = true) as select imprimir_hoja_ruta, delegado_hojas, delegado_ahorro from app.org;

create function app.delegado_cobra(p_tipo text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((select case p_tipo when 'ingresos' then g.delegado_hojas when 'ahorro' then g.delegado_ahorro end
                   from app.org g where g.id = app.org_actual()), false)
$$;

-- El delegado cuenta como AUX al vender hojas, solo si está habilitado (no abre ningún otro concepto).
create or replace function app.rol_habilitado(p_roles app.rol[], p_rol app.rol) returns boolean language sql stable set search_path = '' as
$f$ select p_rol = any (p_roles) or (p_rol = 'VEN' and 'AUX' = any (p_roles) and app.delegado_cobra('ingresos')) $f$;
revoke execute on function app.delegado_cobra(text) from public, anon, authenticated;

-- Se mira a quien cobró: con un papel del talonario no es quien lo registra. Después del candado compartido: apagarlo toma el exclusivo, así que un cobro en curso termina antes y el siguiente ya lo ve apagado.
select pg_temp.parchar('app.caja_de(uuid,text,text)', '  v_id := app.caja_propia(p_org, p_tipo, p_moneda);
', '  if not app.delegado_cobra(p_tipo) and exists (select 1 from app.usuario_rol r where r.org_id = p_org and r.activo and r.rol = ''VEN''
       and r.user_id = coalesce((app.contingencia() ->> ''usuario'')::uuid, auth.uid())) then
    raise exception ''El delegado solo mira: %. Administración puede habilitarlo en Configuración, Cajas.'',
      case p_tipo when ''ahorro'' then ''no registra ahorro'' else ''no vende hojas de ruta'' end using errcode = ''P0001'';
  end if;
  v_id := app.caja_propia(p_org, p_tipo, p_moneda);
');

-- Un papel del talonario a nombre del delegado: solo lo que él puede cobrar en pantalla.
select pg_temp.parchar('public.registrar_contingencia(date,uuid,text,text,jsonb)', '    perform app.exigir_contingencia(v_org, p_fecha);
', '    if p_funcion not in (''cobrar_hojas'', ''registrar_ahorro'')
       and exists (select 1 from app.usuario_rol r where r.org_id = v_org and r.user_id = p_usuario and r.activo and r.rol = ''VEN'') then
      raise exception ''El delegado solo cobra hojas de ruta y ahorro. Elige a quien recibió el dinero.'' using errcode = ''P0001'';
    end if;
    perform app.exigir_contingencia(v_org, p_fecha);
');

-- Ahorro junto a la hoja y ahorro solo: si caja_de lo dejó pasar, está habilitado.
select pg_temp.parchar('app.cobrar(text,uuid,uuid,date[],int,numeric,numeric,int)', 'if v_rol <> ''AUX'' and not (v_rol = any (v_aho.roles_habilitados))',
  'if v_rol not in (''AUX'', ''VEN'') and not (v_rol = any (v_aho.roles_habilitados))');
select pg_temp.parchar('public.registrar_ahorro(text,jsonb)', 'app.exigir_rol(''CON'', ''ADM'', ''AUX'', ''SEC'')', 'app.exigir_rol(''CON'', ''ADM'', ''AUX'', ''SEC'', ''VEN'')');
select pg_temp.parchar('public.registrar_ahorro(text,jsonb)', 'v_rol not in (''AUX'', ''SEC'')', 'v_rol not in (''AUX'', ''SEC'', ''VEN'')');
select pg_temp.parchar('public.ahorro_por_clave(text)', 'app.exigir_rol(''CON'', ''ADM'', ''AUX'', ''SEC'')', 'app.exigir_rol(''CON'', ''ADM'', ''AUX'', ''SEC'', ''VEN'')');

-- Imprime lo que puede cobrar.
select pg_temp.parchar('public.imprimir_recibos(uuid[])', 'else exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
              or exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and c.tipo = ''nivelacion'')',
  'else app.delegado_cobra(''ingresos'') and (exists (select 1 from app.kardex_hoja h where h.org_id = o.org_id and h.operacion_id = o.id)
              or exists (select 1 from app.kardex_cobro c where c.org_id = o.org_id and c.operacion_id = o.id and c.tipo = ''nivelacion''))
              or app.delegado_cobra(''ahorro'') and o.serie = ''AH'' and exists (select 1 from app.caja k where k.org_id = o.org_id and k.id = o.caja_id and k.tipo = ''ahorro'')');

-- El aviso «sin caja asignada» lo cuenta solo para lo que tiene habilitado.
select pg_temp.parchar('app.sin_caja(uuid)', 'array[''CON'', ''AUX'', ''SEC'']', 'array[''CON'', ''AUX'', ''SEC'', ''VEN'']', 2);
select pg_temp.parchar('app.sin_caja(uuid)', 'where r.org_id = p_org and r.activo
', 'where r.org_id = p_org and r.activo
    and (r.rol <> ''VEN'' or exists (select 1 from app.org g where g.id = p_org and case t.tipo when ''ahorro'' then g.delegado_ahorro else g.delegado_hojas end))
');

-- El delegado no suelta una caja con dinero: ni al apagar sus cobros, ni al quitarle la caja, ni al darlo de baja o cambiarle el rol.
-- Una caja compartida con quien maneja dinero no frena: la entrega quien se queda con ella.
create function app.exigir_delegado_sin_dinero(p_org uuid, p_cajas uuid[]) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_cajas text;
begin
  perform pg_advisory_xact_lock(hashtextextended('caja_usuario:' || p_org::text, 0));
  select string_agg(format('%s (%s %s)', k.nombre, case k.moneda when 'BOB' then 'Bs' else '$us' end, replace(app.caja_saldo(p_org, k.id)::text, '.', ',')), ', ' order by k.codigo)
  into v_cajas
  from app.caja k
  where k.org_id = p_org and k.id = any (p_cajas) and app.caja_saldo(p_org, k.id) <> 0
    and exists (select 1 from app.caja_usuario a join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id
                where a.org_id = p_org and a.caja_id = k.id and r.activo and r.rol = 'VEN')
    and not exists (select 1 from app.caja_usuario a join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id
                    where a.org_id = p_org and a.caja_id = k.id and r.activo and r.rol not in ('VEN', 'FIS'));
  if v_cajas is not null then
    raise exception 'El delegado todavía tiene dinero: %. Recíbelo con un traspaso a otra caja o al banco y vuelve a intentarlo.', v_cajas using errcode = 'P0001';
  end if;
end $$;
create function app.delegado_suelta_caja() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if tg_table_name = 'usuario_rol' then
    perform app.exigir_delegado_sin_dinero(old.org_id, (select array_agg(a.caja_id) from app.caja_usuario a where a.org_id = old.org_id and a.user_id = old.user_id));
  elsif exists (select 1 from app.usuario_rol r where r.org_id = old.org_id and r.user_id = old.user_id and r.activo and r.rol = 'VEN') then
    perform app.exigir_delegado_sin_dinero(old.org_id, array[old.caja_id]);
  end if;
  return case tg_op when 'DELETE' then old else new end;
end $$;
revoke execute on function app.exigir_delegado_sin_dinero(uuid, uuid[]), app.delegado_suelta_caja() from public, anon, authenticated;
create trigger delegado_suelta_caja before delete on app.caja_usuario for each row execute function app.delegado_suelta_caja();
create trigger delegado_cambia_caja before update on app.caja_usuario for each row when (old.caja_id <> new.caja_id) execute function app.delegado_suelta_caja();
create trigger delegado_de_baja before update on app.usuario_rol for each row when (old.activo and not new.activo and old.rol = 'VEN') execute function app.delegado_suelta_caja();

create function public.guardar_delegado_cobro(p_hojas boolean, p_ahorro boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM');
  if p_hojas is null or p_ahorro is null then
    raise exception 'Indica si el delegado vende hojas y si registra ahorro.' using errcode = 'P0001';
  end if;
  perform app.exigir_delegado_sin_dinero(v_org, (select array_agg(k.id) from app.org g join app.caja k on k.org_id = g.id
    and (k.tipo = 'ingresos' and g.delegado_hojas and not p_hojas or k.tipo = 'ahorro' and g.delegado_ahorro and not p_ahorro) where g.id = v_org));
  update app.org set delegado_hojas = p_hojas, delegado_ahorro = p_ahorro where id = v_org;
end $$;
revoke execute on function public.guardar_delegado_cobro(boolean, boolean) from public, anon;
grant execute on function public.guardar_delegado_cobro(boolean, boolean) to authenticated;

drop function pg_temp.parchar(regprocedure, text, text, int);
