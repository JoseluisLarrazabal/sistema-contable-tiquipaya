-- FON-01: traspasos entre fondos. El dinero no se mueve de su caja: solo cambia para qué es. Los decide la contadora, que avisa al delegado;
-- se imprime la constancia y firman los dos (Anett, 22 y 24-dic). La autorización no pasa por el sistema.
-- El asiento es uno manual (mismas reglas, numeración y anulación): Debe con el fondo del que sale y Haber con el fondo al que va.
-- Las cuentas las elige Contabilidad: la misma en los dos lados (el resultado no cambia) o un gasto y un ingreso.

create or replace function pg_temp.parchar(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración de traspasos entre fondos («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- ---------------------------------------------------------------- las cuentas del asiento
alter table app.org add column traspaso_fondo_debe text, add column traspaso_fondo_haber text,
  add constraint org_traspaso_fondo_cuentas check ((traspaso_fondo_debe is null) = (traspaso_fondo_haber is null));
create or replace view public.v_ajustes with (security_invoker = true) as
select imprimir_hoja_ruta, delegado_hojas, delegado_ahorro, traspaso_fondo_debe, traspaso_fondo_haber from app.org;

create function public.guardar_cuentas_traspaso_fondo(p_debe text, p_haber text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_cod text;
  v_c app.cuenta;
  v_clases text[] := '{}';
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan_compartido(v_org);
  foreach v_cod in array array[p_debe, p_haber] loop
    select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and c.codigo = v_cod;
    if not found then
      raise exception 'elige las dos cuentas del traspaso, de la lista' using errcode = 'P0001';
    end if;
    if not v_c.imputable or not v_c.activa or v_c.clase not in ('ingreso', 'gasto') or v_c.moneda <> 'BOB' or v_c.requiere_auxiliar
       or app.cuenta_reservada(v_org, v_cod) is not null then
      raise exception 'la cuenta % no sirve para un traspaso entre fondos: tiene que ser de ingreso o gasto, en bolivianos, activa y sin persona', v_cod using errcode = 'P0001';
    end if;
    v_clases := v_clases || v_c.clase::text;
  end loop;
  -- Cualquier otro par bajaría los ingresos o los gastos, o pasaría importes de una cuenta a otra.
  if p_debe <> p_haber and v_clases <> array['gasto', 'ingreso'] then
    raise exception 'usa la misma cuenta en los dos lados, o una de gasto en el Debe y una de ingreso en el Haber' using errcode = 'P0001';
  end if;
  update app.org set traspaso_fondo_debe = p_debe, traspaso_fondo_haber = p_haber where id = v_org;
end $$;
revoke all on function public.guardar_cuentas_traspaso_fondo(text, text) from public, anon;
grant execute on function public.guardar_cuentas_traspaso_fondo(text, text) to authenticated;

select pg_temp.parchar('app.cuenta_usos(uuid,text)', '    union
    select ''el arqueo de caja (faltantes y sobrantes)''', '    union
    select ''los traspasos entre fondos'' from app.org o where o.id = p_org and p_codigo in (o.traspaso_fondo_debe, o.traspaso_fondo_haber)
    union
    select ''el arqueo de caja (faltantes y sobrantes)''');

-- ---------------------------------------------------------------- el traspaso
create table app.traspaso_fondo (
  org_id uuid not null references app.org (id),
  asiento_id uuid primary key references app.asiento_manual (asiento_id),
  desde_id uuid not null,
  hacia_id uuid not null check (hacia_id <> desde_id),
  desde_nombre text not null, -- como se llamaban ese día: la constancia reimpresa dice lo mismo que la firmada
  hacia_nombre text not null,
  importe numeric(18, 2) not null check (importe > 0),
  motivo text not null,
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, desde_id) references app.centro_costo (org_id, id),
  foreign key (org_id, hacia_id) references app.centro_costo (org_id, id)
);
create index traspaso_fondo_org on app.traspaso_fondo (org_id);
alter table app.traspaso_fondo enable row level security;
revoke all on app.traspaso_fondo from public, anon, authenticated;
grant select on app.traspaso_fondo to authenticated;
create policy traspaso_fondo_select on app.traspaso_fondo for select to authenticated
  using (org_id = (select app.org_actual()) and (select app.rol_actual()) in ('ADM', 'CON', 'VEN', 'FIS'));
create trigger inmutable before update or delete on app.traspaso_fondo for each row execute function app.libro_inmutable();
create trigger inmutable_truncar before truncate on app.traspaso_fondo for each statement execute function app.libro_inmutable();
alter table app.traspaso_fondo enable always trigger inmutable;
alter table app.traspaso_fondo enable always trigger inmutable_truncar;
comment on table app.traspaso_fondo is 'bitacora:{"modulo":"Contabilidad","nombre":"Traspaso entre fondos","registro":["desde_id","hacia_id"]}';
select app.auditar_tabla('app.traspaso_fondo');
select pg_temp.parchar('app.bitacora_nombre(uuid,text,text)', 'return case replace(p_clave, ''correcta_id'', ''operacion_id'')',
  'return case regexp_replace(replace(p_clave, ''correcta_id'', ''operacion_id''), ''^(desde|hacia)_id$'', ''centro_costo_id'')');

create view public.v_traspasos_fondo with (security_invoker = true) as
select t.asiento_id, a.numero, a.fecha, d.codigo as desde, t.desde_nombre, h.codigo as hacia, t.hacia_nombre, t.importe, t.motivo,
  exists (select 1 from app.asiento r where r.org_id = t.org_id and r.revierte_a = t.asiento_id) as anulado
from app.traspaso_fondo t
join app.asiento a on a.org_id = t.org_id and a.id = t.asiento_id
join app.centro_costo d on d.org_id = t.org_id and d.id = t.desde_id
join app.centro_costo h on h.org_id = t.org_id and h.id = t.hacia_id;
revoke all on public.v_traspasos_fondo from public, anon, authenticated;
grant select on public.v_traspasos_fondo to authenticated;

-- {desde, hacia, importe, fecha, motivo}. Repetir la misma clave devuelve lo ya registrado, aunque después cambien las cuentas o el nombre de un fondo.
create function public.registrar_traspaso_fondo(p_clave text, p_datos jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_debe text;
  v_haber text;
  v_d app.centro_costo;
  v_h app.centro_costo;
  v_importe numeric;
  v_fecha date;
  v_motivo text;
  v_doc jsonb;
  v_prev record;
begin
  perform app.exigir_rol('ADM', 'CON');
  if p_clave is null or p_clave = '' or length(p_clave) > 70 then
    raise exception 'clave de idempotencia requerida (hasta 70 caracteres)' using errcode = 'P0001';
  end if;
  perform app.obl_claves(p_datos, array['desde', 'hacia', 'importe', 'fecha', 'motivo'], 'el traspaso');
  v_importe := app.num_json(p_datos -> 'importe', 'importe', 2);
  if v_importe is null or v_importe <= 0 or v_importe > 999999999.99 then
    raise exception 'el importe tiene que ser mayor que cero y menor que mil millones' using errcode = 'P0001';
  end if;
  v_fecha := app.obl_fecha(p_datos -> 'fecha', 'fecha');
  if v_fecha is null or v_fecha > app.hoy(v_org) then
    raise exception 'la fecha del traspaso es de hoy o anterior' using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'motivo', 200, true);
  -- El mismo candado que toma después el asiento manual.
  perform pg_advisory_xact_lock(hashtextextended('operacion_clave:' || v_org::text || ':asiento:fondo:' || p_clave, 0));
  select t.*, a.numero, a.creado_por, a.fecha, d.codigo as desde, h.codigo as hacia into v_prev
  from app.asiento_manual m
  join app.traspaso_fondo t on t.org_id = m.org_id and t.asiento_id = m.asiento_id
  join app.asiento a on a.org_id = m.org_id and a.id = m.asiento_id
  join app.centro_costo d on d.org_id = t.org_id and d.id = t.desde_id
  join app.centro_costo h on h.org_id = t.org_id and h.id = t.hacia_id
  where m.org_id = v_org and m.clave = 'fondo:' || p_clave;
  if found then
    if (v_prev.creado_por, v_prev.desde, v_prev.hacia, v_prev.importe, v_prev.fecha, v_prev.motivo)
       is distinct from (auth.uid(), p_datos ->> 'desde', p_datos ->> 'hacia', v_importe, v_fecha, v_motivo) then
      raise exception 'el envío anterior sí quedó registrado, con el asiento N.º %: recarga la página y revísalo antes de registrar otro', v_prev.numero
        using errcode = 'P0001', hint = 'recargar';
    end if;
    return app.asiento_manual_doc(v_org, v_prev.asiento_id);
  end if;
  select o.traspaso_fondo_debe, o.traspaso_fondo_haber into v_debe, v_haber from app.org o where o.id = v_org;
  if v_debe is null then
    raise exception 'antes del primer traspaso, elige las cuentas de su asiento' using errcode = 'P0001';
  end if;
  select * into v_d from app.centro_costo f where f.org_id = v_org and f.codigo = p_datos ->> 'desde';
  select * into v_h from app.centro_costo f where f.org_id = v_org and f.codigo = p_datos ->> 'hacia';
  if v_d.id is null or v_h.id is null then
    raise exception 'elige el fondo del que sale y el fondo al que va' using errcode = 'P0001';
  end if;
  if v_d.id = v_h.id then
    raise exception 'el fondo del que sale y el fondo al que va tienen que ser distintos' using errcode = 'P0001';
  end if;
  v_doc := public.registrar_asiento_manual('fondo:' || p_clave, jsonb_build_object('fecha', v_fecha,
    'glosa', 'Traspaso entre fondos, de ' || v_d.nombre || ' a ' || v_h.nombre || ': ' || v_motivo, 'respaldo', 'Constancia de traspaso entre fondos',
    'lineas', jsonb_build_array(jsonb_build_object('cuenta', v_debe, 'debe', v_importe, 'fondo', v_d.codigo),
                                jsonb_build_object('cuenta', v_haber, 'haber', v_importe, 'fondo', v_h.codigo))));
  insert into app.traspaso_fondo (org_id, asiento_id, desde_id, hacia_id, desde_nombre, hacia_nombre, importe, motivo)
  values (v_org, (v_doc ->> 'asiento_id')::uuid, v_d.id, v_h.id, v_d.nombre, v_h.nombre, v_importe, v_motivo);
  return v_doc;
end $$;
revoke all on function public.registrar_traspaso_fondo(text, jsonb) from public, anon;
grant execute on function public.registrar_traspaso_fondo(text, jsonb) to authenticated;

drop function pg_temp.parchar(regprocedure, text, text, int);
