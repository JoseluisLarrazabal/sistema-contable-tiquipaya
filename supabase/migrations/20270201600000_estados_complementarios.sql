-- EF-03, EF-04 y EF-05 (docs/plan-estados-financieros.md): flujo de efectivo, cambios en el patrimonio y notas. Los dos estados son de solo lectura
-- sobre el libro, con el mismo corte y las mismas reglas de acceso que estados_financieros: CON recibe totales y ADM, además, cuentas.

-- Actividad de lo que movió efectivo, por su contrapartida. Inversión: bienes de uso, intangibles y otros no corrientes, sin los derechos por cobrar.
-- Financiamiento: patrimonio y capital de los préstamos recibidos, a corto (21201) y largo plazo (221). El ahorro de los socios se agrega en la función: es dinero suyo que se devuelve.
-- shortcut: reconoce las cuentas por el código del plan modelo; si el plan cambia de estructura, la actividad pasa a ser un dato de la cuenta.
create function app.flujo_actividad(p_clase app.clase_cuenta, p_codigo text) returns text
language sql immutable set search_path = '' as $$
  select case when p_clase = 'activo' and p_codigo like '12%' and p_codigo not like '122%' then 'inversion'
              when p_clase = 'patrimonio' or (p_clase = 'pasivo' and (p_codigo like '221%' or p_codigo like '21201%')) then 'financiamiento'
              else 'operacion' end
$$;
revoke all on function app.flujo_actividad(app.clase_cuenta, text) from public, anon, authenticated;

-- Asientos de los saldos de apertura y sus anulaciones. El dinero de caja, banco y ahorro entra con un asiento de ingreso por fila: se reconoce por su operación.
create function app.asientos_apertura(p_org uuid) returns setof uuid
language sql stable set search_path = '' as $$
  select a.id from app.asiento a where a.org_id = p_org and a.tipo = 'apertura'
  union
  select a.id from app.operacion o left join app.operacion x on x.org_id = o.org_id and x.id = o.revierte_a
  join app.asiento a on a.org_id = o.org_id and a.operacion_id = o.id
  where o.org_id = p_org and 'apertura' in (o.origen, x.origen)
$$;
revoke all on function app.asientos_apertura(uuid) from public, anon, authenticated;

-- Método directo. Efectivo: las cuentas de las cajas y los bancos. De cada asiento cuenta su efecto neto en el efectivo, así un traspaso entre cajas o a
-- banco no aparece. Ese neto se reparte entre las contrapartidas que lo explican; lo que no movió dinero (una retención, un descuento, el costo de una
-- venta) no entra. La apertura es saldo inicial. El traspaso de plan no es flujo.
create function public.flujo_efectivo(p_corte date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_corte date;
  v_ini date;
  v_det boolean;
  v_inicial numeric;
  v_final numeric;
  v_act jsonb;
  v_var numeric;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_det := app.rol_actual() = 'ADM';
  v_hoy := app.hoy(v_org);
  v_corte := coalesce(p_corte, v_hoy);
  if not isfinite(v_corte) then
    raise exception 'la fecha de corte no es válida' using errcode = 'P0001';
  end if;
  if v_corte > v_hoy then
    raise exception 'la fecha de corte no puede ser posterior a hoy' using errcode = 'P0001';
  end if;
  v_ini := date_trunc('year', v_corte)::date;

  with efe as (
    select c.id from app.cuenta c join app.caja k on k.org_id = c.org_id and k.cuenta_codigo = c.codigo where c.org_id = v_org and c.imputable)
  select coalesce(sum(l.debe - l.haber) filter (where a.fecha < v_ini or a.id in (select app.asientos_apertura(v_org))), 0), coalesce(sum(l.debe - l.haber), 0)
    into v_inicial, v_final
  from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id
  where l.org_id = v_org and a.fecha <= v_corte and l.cuenta_id in (select e.id from efe e);

  with efe as (
    select c.id from app.cuenta c join app.caja k on k.org_id = c.org_id and k.cuenta_codigo = c.codigo where c.org_id = v_org and c.imputable),
  regla as (select l.cuenta_codigo, bool_or(l.importe = 'costo') as costo, bool_or(l.importe = 'diferencia_cambio') as cambio, bool_or(k.uso is not distinct from 'ahorro') as ahorro
            from app.regla_linea l join app.regla_contable r on r.org_id = l.org_id and r.id = l.regla_id join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id
            where l.org_id = v_org and l.cuenta_codigo is not null group by l.cuenta_codigo),
  neto as (
    select a.id, case when o.fecha >= v_ini then -1 else 1 end as sentido, sum(l.debe - l.haber) as v
    from app.asiento a join app.asiento_linea l on l.org_id = a.org_id and l.asiento_id = a.id
    left join app.asiento o on o.org_id = a.org_id and o.id = a.revierte_a
    where a.org_id = v_org and a.fecha between v_ini and v_corte and a.tipo <> 'traspaso_plan' and a.id not in (select app.asientos_apertura(v_org)) and l.cuenta_id in (select e.id from efe e)
    group by a.id, o.fecha having sum(l.debe - l.haber) <> 0),
  linea as (
    select n.id, n.sentido, n.v as neto, l.n, c.id as cuenta_id, l.haber - l.debe as v,
           coalesce(g.costo, false) as de_costo, coalesce(g.cambio, false) as de_cambio, coalesce(g.ahorro, false) and c.clase = 'pasivo' as de_ahorro
    from neto n join app.asiento_linea l on l.org_id = v_org and l.asiento_id = n.id join app.cuenta c on c.org_id = v_org and c.id = l.cuenta_id
    left join regla g on g.cuenta_codigo = c.codigo where l.cuenta_id not in (select e.id from efe e)),
  -- El costo de lo vendido y su salida del inventario se compensan entre sí: no son efectivo. Una compra de material no se compensa y sí entra.
  sin_costo as (
    select x.* from (select t.*, sum(t.v) filter (where t.de_costo) over (partition by t.id) as costo from linea t) x
    where not (x.de_costo and x.costo = 0)),
  -- Solo explican el movimiento las líneas de su mismo signo; las contrarias (retención, descuento) las reducen a prorrata, sin perder centavos. La diferencia
  -- de cambio de un cobro o de un pago es parte de lo cobrado o pagado: solo va aparte cuando es lo único que explica el movimiento.
  propia as (
    select s.*, sum(s.v) over w as acum, sum(s.v) over (partition by s.id) as total
    from (select t.*, bool_and(t.de_cambio) over (partition by t.id) as solo_cambio from sin_costo t where sign(t.v) = sign(t.neto)) s
    where s.solo_cambio or not s.de_cambio window w as (partition by s.id order by s.n)),
  parte as (
    select p.cuenta_id, p.sentido, p.de_ahorro, p.solo_cambio,
           round(p.acum * p.neto / p.total, 2) - round((p.acum - p.v) * p.neto / p.total, 2) as v
    from propia p),
  cta as (
    select case when p.solo_cambio then 'cambio' when p.de_ahorro then 'financiamiento' else app.flujo_actividad(c.clase, c.codigo) end as actividad,
           coalesce(btrim(c.rubro_eeff), 'Sin rubro') as rubro, c.codigo, c.nombre,
           -- Anular un cobro del año resta de lo cobrado; anular uno de un año anterior sí es dinero que sale en este.
           coalesce(sum(p.v) filter (where p.v * p.sentido > 0), 0) as entradas, coalesce(-sum(p.v) filter (where p.v * p.sentido < 0), 0) as salidas
    from parte p join app.cuenta c on c.org_id = v_org and c.id = p.cuenta_id
    group by 1, 2, 3, 4),
  act as (
    select n.actividad, coalesce(sum(t.entradas), 0) as entradas, coalesce(sum(t.salidas), 0) as salidas,
           jsonb_agg(jsonb_build_object('rubro', t.rubro, 'codigo', t.codigo, 'nombre', t.nombre, 'entradas', t.entradas, 'salidas', t.salidas)
                     order by t.codigo collate "C", t.nombre) filter (where t.codigo is not null and (t.entradas <> 0 or t.salidas <> 0)) as cuentas
    from unnest(array['operacion', 'inversion', 'financiamiento', 'cambio']) n (actividad) left join cta t on t.actividad = n.actividad
    group by n.actividad)
  select jsonb_object_agg(a.actividad, jsonb_build_object('entradas', a.entradas, 'salidas', a.salidas, 'neto', a.entradas - a.salidas)
           || case when v_det then jsonb_build_object('cuentas', coalesce(a.cuentas, '[]'::jsonb)) else '{}'::jsonb end), sum(a.entradas - a.salidas)
    into v_act, v_var from act a;

  return v_act || jsonb_build_object('corte', v_corte, 'desde', v_ini, 'inicial', v_inicial, 'variacion', v_var, 'final', v_final,
    'cuadra', v_inicial + v_var = v_final);
end $$;
revoke all on function public.flujo_efectivo(date) from public, anon;
grant execute on function public.flujo_efectivo(date) to authenticated;

-- Saldo inicial (con la apertura del año) + resultado + traslado del cierre + otros movimientos = saldo final, que es el patrimonio del balance.
-- «Resultados sin cerrar» junta las cuentas de ingreso y gasto: su saldo es del patrimonio hasta que el cierre lo traslada.
create function public.cambios_patrimonio(p_corte date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_corte date;
  v_ini date;
  v_det boolean;
  v_filas jsonb;
  v_total jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_det := app.rol_actual() = 'ADM';
  v_hoy := app.hoy(v_org);
  v_corte := coalesce(p_corte, v_hoy);
  if not isfinite(v_corte) then
    raise exception 'la fecha de corte no es válida' using errcode = 'P0001';
  end if;
  if v_corte > v_hoy then
    raise exception 'la fecha de corte no puede ser posterior a hoy' using errcode = 'P0001';
  end if;
  v_ini := date_trunc('year', v_corte)::date;

  with s as (
    select c.clase in ('ingreso', 'gasto') as de_resultado, c.codigo, c.nombre,
           coalesce(sum(l.haber - l.debe) filter (where a.fecha < v_ini or a.id in (select app.asientos_apertura(v_org))), 0) as inicial,
           coalesce(sum(l.haber - l.debe) filter (where a.fecha >= v_ini and a.tipo not in ('cierre', 'traspaso_plan') and a.id not in (select app.asientos_apertura(v_org))), 0) as anio,
           coalesce(sum(l.haber - l.debe) filter (where a.fecha >= v_ini and a.tipo = 'cierre'), 0) as cierre,
           coalesce(sum(l.haber - l.debe) filter (where a.fecha >= v_ini and a.tipo = 'traspaso_plan'), 0) as plan
    from app.asiento_linea l join app.asiento a on a.org_id = l.org_id and a.id = l.asiento_id join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
    where l.org_id = v_org and a.fecha <= v_corte and c.clase in ('patrimonio', 'ingreso', 'gasto')
    group by 1, 2, 3),
  f as (
    -- El mismo código en dos versiones del plan es una fila: su traspaso se compensa.
    select case when not s.de_resultado then s.codigo end as codigo, case when not s.de_resultado then max(s.nombre) end as nombre,
           sum(s.inicial) as inicial, case when s.de_resultado then sum(s.anio) else 0 end as resultado, sum(s.cierre) as cierre,
           sum(s.plan) + case when s.de_resultado then 0 else sum(s.anio) end as otros
    from s group by s.de_resultado, 1)
  select coalesce(jsonb_agg(jsonb_build_object('codigo', f.codigo, 'nombre', f.nombre, 'inicial', f.inicial, 'resultado', f.resultado, 'cierre', f.cierre, 'otros', f.otros, 'final', f.inicial + f.resultado + f.cierre + f.otros)
             order by f.codigo collate "C" nulls last) filter (where f.inicial <> 0 or f.resultado <> 0 or f.cierre <> 0 or f.otros <> 0), '[]'::jsonb),
         jsonb_build_object('inicial', coalesce(sum(f.inicial), 0), 'resultado', coalesce(sum(f.resultado), 0), 'cierre', coalesce(sum(f.cierre), 0),
             'otros', coalesce(sum(f.otros), 0), 'final', coalesce(sum(f.inicial + f.resultado + f.cierre + f.otros), 0))
    into v_filas, v_total from f;

  return v_total || jsonb_build_object('corte', v_corte, 'desde', v_ini) || case when v_det then jsonb_build_object('cuentas', v_filas) else '{}'::jsonb end;
end $$;
revoke all on function public.cambios_patrimonio(date) from public, anon;
grant execute on function public.cambios_patrimonio(date) to authenticated;

-- ---------------------------------------------------------------- notas
create table app.eeff_nota (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  gestion int not null check (gestion between 2000 and 2200),
  orden int not null,
  estado text not null check (estado in ('general', 'balance', 'resultados', 'flujo', 'patrimonio')),
  titulo text not null check (btrim(titulo) <> '' and length(titulo) <= 150),
  texto text not null check (btrim(texto) <> '' and length(texto) <= 6000),
  unique (org_id, gestion, orden)
);
alter table app.eeff_nota enable row level security; -- sin permisos: solo por las funciones de abajo
revoke all on app.eeff_nota from public, anon, authenticated;
select app.auditar_tabla('app.eeff_nota');
comment on table app.eeff_nota is 'bitacora:{"modulo":"Contabilidad","nombre":"Nota a los estados financieros","registro":["titulo"]}';

create function public.notas_eeff(p_gestion int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'numero', n.numero, 'estado', n.estado, 'titulo', n.titulo, 'texto', n.texto) order by n.numero), '[]'::jsonb)
          from (select t.*, row_number() over (order by t.orden) as numero from app.eeff_nota t where t.org_id = v_org and t.gestion = p_gestion) n);
end $$;
revoke all on function public.notas_eeff(int) from public, anon;
grant execute on function public.notas_eeff(int) to authenticated;

-- Sin id crea la nota al final; con id la cambia. El texto conserva sus saltos de línea.
create function public.guardar_nota_eeff(p_gestion int, p_id uuid, p_estado text, p_titulo text, p_texto text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_titulo text;
  v_texto text := btrim(replace(normalize(p_texto, nfc), E'\r\n', E'\n'), E' \n\t');
begin
  perform app.exigir_rol('ADM', 'CON');
  v_titulo := app.obl_texto(to_jsonb(p_titulo), 'el título', 150, true);
  if coalesce(v_texto, '') = '' then
    raise exception 'Escribe el texto de la nota.' using errcode = 'P0001';
  end if;
  if length(v_texto) > 6000 then
    raise exception 'El texto admite hasta 6.000 letras.' using errcode = 'P0001';
  end if;
  perform app.obl_texto(to_jsonb(v_texto), 'el texto', 6000, true); -- sin caracteres de control ni invisibles, como el resto de los textos
  if p_estado is null or p_estado not in ('general', 'balance', 'resultados', 'flujo', 'patrimonio') then
    raise exception 'Elige a qué estado corresponde la nota.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from app.gestion g where g.org_id = v_org and g.anio = p_gestion) then
    raise exception 'La gestión % no está abierta en el sistema.', p_gestion using errcode = 'P0001';
  end if;
  if p_id is null then
    perform pg_advisory_xact_lock(hashtextextended('eeff_nota:' || v_org || ':' || p_gestion, 0));
    insert into app.eeff_nota (org_id, gestion, orden, estado, titulo, texto)
    values (v_org, p_gestion, coalesce((select max(n.orden) from app.eeff_nota n where n.org_id = v_org and n.gestion = p_gestion), 0) + 1, p_estado, v_titulo, v_texto);
    return;
  end if;
  update app.eeff_nota n set estado = p_estado, titulo = v_titulo, texto = v_texto where n.org_id = v_org and n.id = p_id and n.gestion = p_gestion;
  if not found then
    raise exception 'Esa nota ya no existe. Recarga la página.' using errcode = 'P0002';
  end if;
end $$;
revoke all on function public.guardar_nota_eeff(int, uuid, text, text, text) from public, anon;
grant execute on function public.guardar_nota_eeff(int, uuid, text, text, text) to authenticated;

create function public.quitar_nota_eeff(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  delete from app.eeff_nota n where n.org_id = v_org and n.id = p_id;
end $$;
revoke all on function public.quitar_nota_eeff(uuid) from public, anon;
grant execute on function public.quitar_nota_eeff(uuid) to authenticated;
