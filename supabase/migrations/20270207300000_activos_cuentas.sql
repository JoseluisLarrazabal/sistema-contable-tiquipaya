-- Reglas del CEO para activos fijos, etapa 1: cuentas, candados y categorías (docs/plan-activos-reglas-ceo.md, puntos 1 a 5 y 11).
-- Fuente: docs/fuentes/reglas-activos-ceo-2026-12-26.md.

-- ---------------------------------------------------------------- terrenos y obras en curso
-- Lo decide la cuenta, no el código de la categoría. Devuelve qué es, o null si se puede depreciar.
create function app.cuenta_no_depreciable(p_codigo text) returns text language sql immutable set search_path = '' as $$
  select case when p_codigo like '12301%' then 'un terreno' when p_codigo = '1230303' then 'una obra en curso' end
$$;
revoke all on function app.cuenta_no_depreciable(text) from public, anon, authenticated;

create or replace function app.activo_categoria_terreno() returns trigger
language plpgsql set search_path = ''
as $$
declare
  v_que text := coalesce(app.cuenta_no_depreciable(new.cuenta_activo), case when new.codigo = 'TERRENO' then 'un terreno' end);
begin
  if new.deprecia and v_que is not null then
    raise exception '% no se deprecia: desmarca «Se deprecia» y deja vacías la vida útil y las cuentas de depreciación', v_que using errcode = 'P0001';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- categorías
-- Una categoría que se deprecia puede quedar sin vida útil («Falta completar»): la confirma la contadora.
alter table app.activo_categoria
  drop constraint activo_categoria_vida,
  add constraint activo_categoria_vida check (deprecia or vida_util_anios is null);

-- Cada cuenta de activo con su categoría y su propia acumulada. El gasto sí se repite.
do $$
declare
  v_lista text;
begin
  select string_agg(format('la cuenta %s la comparten %s', x.cuenta, x.quienes), '; ' order by x.cuenta) into v_lista from (
    select k.cuenta, string_agg(format('«%s» (%s)', c.nombre, c.codigo), ' y ' order by c.codigo) as quienes
    from app.activo_categoria c cross join lateral (values ('activo', c.cuenta_activo), ('acumulada', c.cuenta_acumulada)) k (uso, cuenta)
    where k.cuenta is not null group by c.org_id, k.uso, k.cuenta having count(*) > 1) x;
  if v_lista is not null then
    raise exception 'Cada categoría de activo necesita sus propias cuentas: %. Corrígelo en Configuración, Activos fijos, y vuelve a aplicar.', v_lista using errcode = 'P0001';
  end if;
end $$;
create unique index activo_categoria_cuenta_activo on app.activo_categoria (org_id, cuenta_activo) where cuenta_activo is not null;
create unique index activo_categoria_cuenta_acumulada on app.activo_categoria (org_id, cuenta_acumulada) where cuenta_acumulada is not null;

-- ---------------------------------------------------------------- cálculo
create or replace function app.depreciacion_calculo(p_org uuid, p_hasta date) returns table (activo_id uuid, categoria text, acumulada numeric, meses int, importe numeric)
language sql stable set search_path = '' as $$
  select z.id, z.categoria, z.acumulada, least(z.meses, greatest(z.quedan, 1)),
         case when z.meses >= z.quedan then z.saldo else round(z.saldo * z.meses / z.quedan, 2) end
  from (
    select a.id, a.categoria, d.acumulada, a.costo - d.acumulada as saldo,
           ((extract(year from p_hasta) - extract(year from x.desde)) * 12 + extract(month from p_hasta) - extract(month from x.desde) + 1)::int as meses,
           (c.vida_util_anios * 12 - ((extract(year from x.desde) - extract(year from a.fecha_compra)) * 12 + extract(month from x.desde) - extract(month from a.fecha_compra)))::int as quedan
    from app.activo_fijo a
    join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria and c.deprecia and c.vida_util_anios is not null
    join app.activo_depreciado(p_org) d on d.activo_id = a.id
    cross join lateral (select greatest(date_trunc('month', a.fecha_compra)::date, d.hasta + 1) as desde) x
    where a.org_id = p_org and a.estado <> 'baja') z
  where z.meses > 0 and z.saldo > 0 and (z.meses >= z.quedan or round(z.saldo * z.meses / z.quedan, 2) > 0)
$$;

-- Los que tendrían meses por depreciar hasta esa fecha y no se calculan porque les falta la vida útil.
create function app.activo_sin_vida(p_org uuid, p_hasta date) returns setof uuid language sql stable set search_path = '' as $$
  select a.id from app.activo_fijo a
  join app.activo_categoria c on c.org_id = a.org_id and c.codigo = a.categoria and c.deprecia and c.vida_util_anios is null
  join app.activo_depreciado(p_org) d on d.activo_id = a.id
  where a.org_id = p_org and a.estado <> 'baja' and a.fecha_compra <= p_hasta and a.costo > d.acumulada and (d.hasta is null or d.hasta < p_hasta)
$$;
revoke all on function app.activo_sin_vida(uuid, date) from public, anon, authenticated;

-- falta = «vida»: no se calcula; va en la lista solo para avisar.
create or replace function public.depreciacion_previa(p_hasta date) returns table (activo_id uuid, codigo text, nombre text, categoria text, costo numeric, acumulada numeric, meses int, importe numeric, falta text, sin_compra boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return query
    select a.id, a.codigo, a.nombre, c.nombre, a.costo, k.acumulada, k.meses, k.importe,
           case when k.sin_vida then 'vida' when c.cuenta_gasto is null or c.cuenta_activo is null then 'cuentas' when c.fondo is null then 'fondo' end,
           a.asiento_id is null and a.dep_inicial_hasta is null -- puede ser un activo que solo se controla y no está en los libros
    from (select q.activo_id, q.acumulada, q.meses, q.importe, false as sin_vida from app.depreciacion_calculo(v_org, p_hasta) q
          union all
          select s, d.acumulada, 0, 0, true from app.activo_sin_vida(v_org, p_hasta) s join app.activo_depreciado(v_org) d on d.activo_id = s) k
    join app.activo_fijo a on a.org_id = v_org and a.id = k.activo_id
    join app.activo_categoria c on c.org_id = v_org and c.codigo = a.categoria
    order by length(a.codigo), a.codigo;
end $$;

-- ---------------------------------------------------------------- funciones que ya estaban
create or replace function pg_temp.parchar_activos(p_funcion regprocedure, p_antes text, p_despues text) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> 1 then
    raise exception '% cambió: revisar la migración de las cuentas de activos («%»)', p_funcion, left(p_antes, 60);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

select pg_temp.parchar_activos('public.guardar_activo_categoria(jsonb)',
  $a$  if v_deprecia and v_vida is null then
    raise exception 'una categoría que se deprecia necesita la vida útil en años' using errcode = 'P0001';
  end if;
$a$, '');
select pg_temp.parchar_activos('public.guardar_activo_categoria(jsonb)', '  v_fondo text;', '  v_fondo text;
  v_motivo text;
  v_otra record;');
select pg_temp.parchar_activos('public.guardar_activo_categoria(jsonb)', $a$'cuenta_acumulada', 'fondo'], 'la categoría de activo');$a$,
  $d$'cuenta_acumulada', 'fondo', 'motivo'], 'la categoría de activo');$d$);
select pg_temp.parchar_activos('public.guardar_activo_categoria(jsonb)',
  $a$  if not v_deprecia and exists (select 1 from app.activo_fijo a join app.activo_depreciado(v_org) d on d.activo_id = a.id where a.org_id = v_org and a.categoria = v_codigo and d.acumulada > 0) then
    raise exception 'La categoría % tiene activos con depreciación: no puede pasar a no depreciarse.', v_codigo using errcode = 'P0001';
  end if;
$a$, '');
select pg_temp.parchar_activos('public.guardar_activo_categoria(jsonb)',
  '  insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios, cuenta_activo, cuenta_gasto, cuenta_acumulada, fondo)',
  $d$  if v_deprecia and v_vida is null
     and exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_codigo and c.vida_util_anios is not null)
     and exists (select 1 from app.activo_fijo a join app.depreciacion_linea l on l.org_id = a.org_id and l.activo_id = a.id and l.vivo
                 where a.org_id = v_org and a.categoria = v_codigo) then
    raise exception 'La categoría % ya tiene depreciación registrada: la vida útil se puede cambiar, pero no dejar vacía.', v_codigo using errcode = 'P0001';
  end if;
  -- Con activos dentro, «se deprecia» no cambia; y lo que no se deprecia tampoco cambia de cuenta: eso es una reclasificación.
  if exists (select 1 from app.activo_fijo a where a.org_id = v_org and a.categoria = v_codigo and a.estado <> 'baja') then
    if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_codigo and c.deprecia <> v_deprecia) then
      raise exception 'La categoría % tiene activos: no puede pasar de «se deprecia» a «no se deprecia» ni al revés. Crea otra categoría para lo que sea distinto.', v_codigo using errcode = 'P0001';
    end if;
    if exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_codigo and not c.deprecia and c.cuenta_activo <> coalesce(v_activo, '')) then
      raise exception 'La categoría % no se deprecia y ya tiene activos: su cuenta del activo no se cambia. Eso se hace como reclasificación, que todavía no está en el sistema.', v_codigo using errcode = 'P0001';
    end if;
  end if;
  v_motivo := app.obl_texto(p_datos -> 'motivo', 'el motivo del cambio', 200, false);
  if v_motivo is null
     and exists (select 1 from app.activo_categoria c where c.org_id = v_org and c.codigo = v_codigo and c.vida_util_anios <> v_vida)
     and exists (select 1 from app.activo_fijo a join app.depreciacion_linea l on l.org_id = a.org_id and l.activo_id = a.id and l.vivo
                 where a.org_id = v_org and a.categoria = v_codigo) then
    raise exception 'Escribe el motivo del cambio de la vida útil: esta categoría ya tiene depreciación registrada.' using errcode = 'P0001';
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  select c.nombre, case when c.cuenta_activo = v_activo then v_activo else v_acumulada end as cuenta into v_otra
  from app.activo_categoria c
  where c.org_id = v_org and c.codigo <> v_codigo and (c.cuenta_activo = v_activo or c.cuenta_acumulada = v_acumulada) limit 1;
  if found then
    raise exception 'La cuenta % ya es de la categoría «%»: cada categoría lleva su propia cuenta del activo y su propia depreciación acumulada.', v_otra.cuenta, v_otra.nombre using errcode = 'P0001';
  end if;
  insert into app.activo_categoria (org_id, codigo, nombre, deprecia, vida_util_anios, cuenta_activo, cuenta_gasto, cuenta_acumulada, fondo)$d$);

-- Sin vida útil no se sabe cuánto falta depreciar: la baja espera.
select pg_temp.parchar_activos('public.dar_baja_activo(uuid, jsonb)', '    if v_c.cuenta_activo is null or',
  $d$    if exists (select 1 from app.activo_sin_vida(v_org, v_mes) s where s = p_id) then
      raise exception 'A % le falta la vida útil: complétala en Configuración, Activos fijos, y registra la depreciación hasta el % antes de la baja.', v_a.codigo, to_char(v_mes, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
    if v_c.cuenta_activo is null or$d$);

-- El reporte distingue «no se deprecia» de «falta la vida útil».
select pg_temp.parchar_activos('public.reporte_activos(date)', 'c.nombre as categoria_nombre, c.vida_util_anios,', 'c.nombre as categoria_nombre, c.vida_util_anios, c.deprecia,');
select pg_temp.parchar_activos('public.reporte_activos(date)', '''vida'', a.vida_util_anios,', '''vida'', a.vida_util_anios, ''deprecia'', a.deprecia,');
drop function pg_temp.parchar_activos(regprocedure, text, text);

-- ---------------------------------------------------------------- plan de cuentas y categorías del documento
-- En los planes con la estructura del plan modelo (12401 y 62101). Se puede repetir y no cambia ningún código.
create function app.activos_plan_ceo() returns void language plpgsql set search_path = '' as $$
declare
  v_p record;
  v_n record;
  v_c app.cuenta;
  v_id uuid;
begin
  perform app.fijar_contexto_auditoria('Reglas de activos fijos del CEO, 26-dic-2026');
  for v_p in
    select p.org_id, p.id, p.codigo from app.plan_cuentas p
    where (select count(*) from app.cuenta c where c.org_id = p.org_id and c.plan_id = p.id and c.codigo in ('12401', '62101')) = 2
  loop
    for v_n in select * from (values
      ('1240111', 'Depreciación acumulada de obras complementarias Edificio Múltiple', '12401'),
      ('6210108', 'Depreciación de vehículos propios del sindicato', '62101'),
      ('6210109', 'Depreciación de otros activos fijos', '62101')) n (codigo, nombre, padre)
    loop
      select * into v_c from app.cuenta c where c.org_id = v_p.org_id and c.plan_id = v_p.id and c.codigo = v_n.codigo;
      if found then
        if lower(btrim(v_c.nombre)) <> lower(v_n.nombre) or not v_c.imputable then
          raise exception 'En el plan %, la cuenta % ya existe como «%» y debía ser «%». No se cambió nada: revisar esa cuenta antes de seguir.', v_p.codigo, v_n.codigo, v_c.nombre, v_n.nombre using errcode = 'P0001';
        end if;
        continue;
      end if;
      -- Igual que sus hermanas. Nace apagada: se enciende abajo, después de sus grupos.
      insert into app.cuenta (org_id, plan_id, codigo, nombre, naturaleza, clase, imputable, requiere_auxiliar, moneda, rubro_eeff, activa)
      select c.org_id, c.plan_id, v_n.codigo, v_n.nombre, c.naturaleza, c.clase, true, false, c.moneda,
             (select h.rubro_eeff from app.cuenta h where h.org_id = c.org_id and h.plan_id = c.plan_id and h.padre_id = c.id order by h.codigo limit 1), false
      from app.cuenta c where c.org_id = v_p.org_id and c.plan_id = v_p.id and c.codigo = v_n.padre;
    end loop;

    update app.cuenta c set nombre = v.nombre
    from (values
      ('1240101', 'Depreciación acumulada Edificación Lavadero'),
      ('1240102', 'Depreciación acumulada Edificio Múltiple'),
      ('1240103', 'Depreciación acumulada de otras edificaciones'),
      ('1240104', 'Depreciación acumulada de obras complementarias Lavadero'),
      ('1240105', 'Depreciación acumulada de muebles, enseres y equipos de oficina'),
      ('1240106', 'Depreciación acumulada de equipos de computación'),
      ('1240107', 'Depreciación acumulada de equipos de comunicación y radio'),
      ('1240108', 'Depreciación acumulada de maquinaria, herramientas y equipos'),
      ('1240109', 'Depreciación acumulada de vehículos propios del sindicato'),
      ('1240110', 'Depreciación acumulada de otros activos fijos'),
      ('6210101', 'Depreciación de edificaciones'),
      ('6210102', 'Depreciación de obras complementarias'),
      ('6210103', 'Depreciación de muebles, enseres y equipos de oficina'),
      ('6210104', 'Depreciación de equipos de computación'),
      ('6210105', 'Depreciación de equipos de comunicación y radio'),
      ('6210106', 'Depreciación de maquinaria, herramientas y equipos'),
      ('6210107', 'Amortización de intangibles')) v (codigo, nombre)
    where c.org_id = v_p.org_id and c.plan_id = v_p.id and c.codigo = v.codigo and c.imputable and c.nombre <> v.nombre;

    -- Las cuentas de la sección 3 del documento, obras en curso y las de venta y baja, con sus grupos: primero el de arriba.
    for v_id in
      select c.id from app.cuenta c
      where c.org_id = v_p.org_id and c.plan_id = v_p.id and not c.activa and exists (
        select 1 from unnest(array[
          '1230201', '1230202', '1230203', '1230301', '1230302', '1230303', '1230801', '1230802', '1230803', '1230804', '1230805', '1230806',
          '1240101', '1240102', '1240103', '1240104', '1240105', '1240106', '1240107', '1240108', '1240109', '1240110', '1240111',
          '6210101', '6210102', '6210103', '6210104', '6210105', '6210106', '6210108', '6210109', '4310102', '6410106']) e
        where starts_with(e, c.codigo))
      order by length(c.codigo)
    loop
      update app.cuenta set activa = true where id = v_id;
    end loop;
  end loop;

  -- Una categoría por cuenta de activo, con el código de la cuenta, sin vida útil ni fondo: los confirma la contadora.
  insert into app.activo_categoria (org_id, codigo, nombre, deprecia, cuenta_activo, cuenta_gasto, cuenta_acumulada)
  select o.id, v.activo, a.nombre, v.gasto is not null, v.activo, v.gasto, v.acumulada
  from app.org o
  cross join (values
    ('1230101', null, null), ('1230102', null, null), ('1230103', null, null), ('1230303', null, null),
    ('1230201', '6210101', '1240101'), ('1230202', '6210101', '1240102'), ('1230203', '6210101', '1240103'),
    ('1230301', '6210102', '1240104'), ('1230302', '6210102', '1240111'),
    ('1230801', '6210103', '1240105'), ('1230802', '6210104', '1240106'), ('1230803', '6210105', '1240107'),
    ('1230804', '6210106', '1240108'), ('1230805', '6210108', '1240109'), ('1230806', '6210109', '1240110')) v (activo, gasto, acumulada)
  -- El plan vigente hoy y, si todavía no rige ninguno, el próximo ya activado. Con solo borradores no hay categorías.
  join app.cuenta a on a.org_id = o.id and a.codigo = v.activo and a.plan_id = coalesce(
      (select p.id from app.plan_cuentas p where p.org_id = o.id and p.vigente_desde <= app.hoy(o.id) order by p.vigente_desde desc limit 1),
      (select p.id from app.plan_cuentas p where p.org_id = o.id and p.vigente_desde > app.hoy(o.id) order by p.vigente_desde limit 1))
    and a.imputable and a.activa and a.clase = 'activo' and a.naturaleza = 'deudora'
  where (select count(*) from app.cuenta c where c.org_id = o.id and c.plan_id = a.plan_id and c.codigo in ('12401', '62101')) = 2
    and (v.gasto is null or (select count(*) from app.cuenta c where c.org_id = o.id and c.plan_id = a.plan_id and c.codigo in (v.gasto, v.acumulada) and c.imputable and c.activa) = 2)
    -- No se pisa una categoría que ya use esa cuenta.
    and not exists (select 1 from app.activo_categoria c where c.org_id = o.id and (c.cuenta_activo = v.activo or c.cuenta_acumulada = v.acumulada))
  on conflict (org_id, codigo) do nothing;
end $$;
revoke all on function app.activos_plan_ceo() from public, anon, authenticated;

select app.activos_plan_ceo();
